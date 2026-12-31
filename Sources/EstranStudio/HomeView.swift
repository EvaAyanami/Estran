import EstranCore
import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var selected: String?

    private var display: DisplayStatus? {
        model.displays.first { $0.id == selected } ?? model.displays.first
    }
    private var wallpaper: Wallpaper? { model.wallpaper(display?.wallpaperID) }

    /// Recent wallpapers first, then favorites, then the built-in ones.
    private var suggestions: [Wallpaper] {
        var seen: Set<String> = [wallpaper?.id ?? ""]
        let favorites = model.all.filter(model.isFavorite)
        return (model.history + favorites + model.catalog).filter { seen.insert($0.id).inserted }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                VStack(alignment: .leading, spacing: 16) {
                    DesktopPreview(display: display, wallpaper: wallpaper, fit: fit)
                        .frame(maxWidth: .infinity, maxHeight: 340)
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(wallpaper?.name ?? String(localized: "No wallpaper yet")).font(.title2).fontWeight(.medium)
                            StateLabel(display: display)
                        }
                        Spacer()
                        if model.displays.count > 1 { displayPicker }
                        if wallpaper != nil {
                            Button(model.config.isPaused ? "Resume" : "Pause") { model.update { $0.isPaused.toggle() } }
                        }
                        Button("Change") { model.page = model.library.items.isEmpty ? .discover : .library }
                            .buttonStyle(.borderedProminent)
                    }
                    .controlSize(.large)
                }
                if let pid = model.status?.pid {
                    UsageView(pid: pid, isWeb: model.displays.contains { model.wallpaper($0.wallpaperID)?.kind == .web })
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text("Switch to").font(.headline)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 5), spacing: 12) {
                        ForEach(suggestions.prefix(5)) { wallpaper in
                            Button { model.apply(wallpaper, to: model.config.sameOnAllDisplays ? nil : display?.id) } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Thumbnail(wallpaper: wallpaper)
                                        .aspectRatio(16 / 10, contentMode: .fit)
                                        .clipShape(.rect(cornerRadius: 8))
                                    Text(wallpaper.name).font(.callout).lineLimit(1)
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .help("Set as Wallpaper")
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 1040)
            .frame(maxWidth: .infinity)
        }
    }

    private var fit: Fit { display.flatMap { model.config.assignment(for: $0.id)?.fit } ?? .fill }

    private var displayPicker: some View {
        Picker("Display", selection: Binding(get: { display?.id }, set: { selected = $0 })) {
            ForEach(model.displays) { Text($0.name).tag(Optional($0.id)) }
        }
        .labelsHidden()
        .fixedSize()
    }
}

/// The display drawn to its real proportions, with the wallpaper placed as it is on the desktop.
struct DesktopPreview: View {
    let display: DisplayStatus?
    let wallpaper: Wallpaper?
    var fit = Fit.fill
    var isSelected = false

    private var ratio: CGFloat {
        guard let display, display.height > 0 else { return 16 / 10 }
        return CGFloat(display.width) / CGFloat(display.height)
    }

    @ViewBuilder private var screen: some View {
        if wallpaper == nil {
            ZStack {
                Color(nsColor: .underPageBackgroundColor)
                Waterline(swell: 0).stroke(.tertiary, style: StrokeStyle(lineWidth: 2, lineCap: .round)).frame(width: 96, height: 12)
            }
        } else {
            Thumbnail(wallpaper: wallpaper, fit: fit)
        }
    }

    var body: some View {
        screen
            .clipShape(.rect(cornerRadius: 8))
            .padding(6)
            .background(.black, in: .rect(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(isSelected ? Color.tide : .primary.opacity(0.15), lineWidth: isSelected ? 2 : 1)
            }
            .aspectRatio(ratio, contentMode: .fit)
            .accessibilityElement()
            .accessibilityLabel(Text("Desktop preview"))
            .accessibilityValue(Text(wallpaper?.name ?? ""))
    }
}

/// What the engine costs right now, sampled only while this view is on screen.
private struct UsageView: View {
    let pid: pid_t
    let isWeb: Bool
    @State private var last: ProcessUsage?
    @State private var cpu: Double?
    @State private var power: Double?
    @State private var gpu: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 0) {
                figure("Memory", last.map { format($0.footprintMB, digits: 1) + " " + String(localized: "MB") })
                figure("CPU", cpu.map { format($0, digits: 1) + " %" })
                // The kernel attributes no energy on Intel.
                if let power, power > 0 { figure("Power", format(power, digits: 0) + " mW") }
                if let gpu { figure("GPU, all apps", format(gpu, digits: 0) + " %") }
            }
            if isWeb {
                Text("Web wallpapers also use WebKit processes, which macOS counts separately.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .task(id: pid) {
            last = nil
            while !Task.isCancelled {
                if let now = ProcessUsage(pid: pid) {
                    if let last {
                        cpu = now.cpuPercent(since: last)
                        power = now.milliwatts(since: last)
                    }
                    last = now
                }
                gpu = systemGPUPercent()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func format(_ value: Double, digits: Int) -> String {
        value.formatted(.number.precision(.fractionLength(digits)))
    }

    private func figure(_ label: LocalizedStringKey, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.callout).foregroundStyle(.secondary)
            Text(value ?? "–").font(.title2).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
