import AppKit
import EstranCore
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var cacheMB = 0.0
    @State private var volume = 0.5

    private func bind<T>(_ path: WritableKeyPath<Config, T> & Sendable) -> Binding<T> {
        Binding(get: { model.config[keyPath: path] }, set: { value in
            model.update { $0[keyPath: path] = value }
            model.prepareLightVariants()
        })
    }

    var body: some View {
        Form {
            Section {
                LanguagePicker(reopensWith: ["--settings"])
                Toggle("Open at login", isOn: bind(\.launchesAtLogin))
                if let problem = model.status?.loginItemProblem { Text(problem).foregroundStyle(.red) }
            }
            Section("Rendering") {
                Picker("Profile", selection: bind(\.profile)) {
                    Text("Eco").tag(Profile.eco)
                    Text("Balanced").tag(Profile.balanced)
                    Text("Performance").tag(Profile.performance)
                }
                .pickerStyle(.segmented)
                Text(profileSummary).foregroundStyle(.secondary).monospacedDigit()
                Picker("Frame rate limit", selection: bind(\.frameCap)) {
                    Text("Set by the profile").tag(Int?.none)
                    ForEach([10, 15, 24, 30, 60], id: \.self) { Text("\($0) fps").tag(Optional($0)) }
                }
                Picker("Quality", selection: bind(\.quality)) {
                    Text("Set by the profile").tag(Quality.automatic)
                    Text("Reduced").tag(Quality.reduced)
                    Text("Full").tag(Quality.full)
                }
            }
            Section("Energy") {
                Toggle(isOn: bind(\.managesPower)) {
                    Text("Adapt to power and heat")
                    Text("Uses the Eco profile in Low Power Mode or when the Mac runs hot")
                }
                Picker("On battery", selection: bind(\.battery)) {
                    Text("Keep the profile").tag(BatteryBehavior.same)
                    Text("Use Eco").tag(BatteryBehavior.economy)
                    Text("Stop wallpapers").tag(BatteryBehavior.suspend)
                }
                .disabled(!model.config.managesPower)
            }
            Section("Automatic stop") {
                Toggle(isOn: bind(\.suspendsWhenCovered)) {
                    Text("Stop when windows cover the desktop")
                    Text("Even if a sliver stays visible behind the menu bar or the Dock")
                }
                Picker("When an app is full screen", selection: bind(\.fullScreen)) {
                    Text("Stop on that display").tag(FullScreenBehavior.thatDisplay)
                    Text("Stop on all displays").tag(FullScreenBehavior.allDisplays)
                }
                Text("Wallpapers always stop when the Mac sleeps, is locked, or hides them completely.").foregroundStyle(.secondary)
            }
            Section("Sound") {
                Toggle("Play the sound of videos", isOn: bind(\.playsAudio))
                if model.config.playsAudio {
                    // Saved on release: every saved change restarts the video.
                    Slider(value: $volume, in: 0...1) { Text("Volume") } onEditingChanged: { isEditing in
                        if !isEditing { bind(\.volume).wrappedValue = volume }
                    }
                    .onAppear { volume = model.config.volume }
                }
            }
            Section("Storage") {
                Toggle(isOn: bind(\.makesLightVariants)) {
                    Text("Make light copies of heavy videos")
                    Text("A 4K video is converted once to the size the profile needs. The original is not changed.")
                }
                Picker("Cache limit", selection: bind(\.cacheLimitMB)) {
                    ForEach([512, 1024, 2048, 5120, 10240], id: \.self) { Text(size(Double($0))).tag($0) }
                }
                LabeledContent("Light copies") {
                    Text(size(cacheMB)).monospacedDigit()
                    Button("Clear") {
                        model.clearCache()
                        cacheMB = Cache.sizeMB()
                    }
                    .disabled(cacheMB == 0)
                }
            }
            Section("Keyboard shortcuts") {
                recorder("Pause or resume", .togglePause)
                recorder("Next wallpaper", .next)
                recorder("Open Estran", .openLibrary)
            }
        }
        .formStyle(.grouped)
        .task(id: model.lightJob == nil) { cacheMB = Cache.sizeMB() }
    }

    private func size(_ megabytes: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(megabytes * 1_048_576), countStyle: .memory)
    }

    private var profileSummary: String {
        let budget = ResourcePolicy.budget(for: model.config.profile)
        let video = budget.maxVideoHeight.map { String(localized: "video up to \(String($0))p") } ?? String(localized: "original video")
        return String(localized: "Up to \(budget.fps) fps, scenes at \(Int(budget.scale * 100)) % resolution, \(video)")
    }

    private func recorder(_ title: LocalizedStringKey, _ action: HotKeyAction) -> some View {
        LabeledContent(title) {
            HotKeyRecorder(key: Binding(
                get: { model.config.hotKeys[action.rawValue] },
                set: { key in
                    model.update { config in
                        // One combination, one action.
                        config.hotKeys = config.hotKeys.filter { $0.value.label != key?.label }
                        config.hotKeys[action.rawValue] = key
                    }
                }
            ))
        }
    }
}

/// Click, then press a combination. Escape cancels, Delete removes the shortcut.
private struct HotKeyRecorder: View {
    @Binding var key: HotKey?
    @State private var monitor: Any?

    var body: some View {
        Button { monitor == nil ? record() : stop() } label: {
            Text(monitor != nil ? String(localized: "Press keys") : key?.label ?? String(localized: "None"))
                .monospacedDigit()
                .frame(minWidth: 88)
        }
        .onDisappear(perform: stop)
    }

    private func record() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            switch event.keyCode {
            case 53: stop()
            case 51 where flags.isEmpty:
                key = nil
                stop()
            default:
                // Without one of these, the shortcut would swallow a normal keystroke in every app.
                guard !flags.isDisjoint(with: [.command, .option, .control]) else { return nil }
                key = HotKey(keyCode: UInt32(event.keyCode), modifiers: carbon(flags), label: label(event, flags))
                stop()
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func carbon(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        (flags.contains(.command) ? 0x100 : 0) | (flags.contains(.shift) ? 0x200 : 0)
            | (flags.contains(.option) ? 0x800 : 0) | (flags.contains(.control) ? 0x1000 : 0)
    }

    private func label(_ event: NSEvent, _ flags: NSEvent.ModifierFlags) -> String {
        let symbols: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        let named: [UInt16: String] = [36: "↩", 48: "⇥", 49: "␣", 123: "←", 124: "→", 125: "↓", 126: "↑"]
        let character = named[event.keyCode] ?? event.charactersIgnoringModifiers?.uppercased() ?? "?"
        return symbols.filter { flags.contains($0.0) }.map(\.1).joined() + character
    }
}
