import EstranCore
import EstranRender
import SwiftUI

/// Shown once, in place of the main window, until the last step is confirmed.
/// The left half runs the wallpaper being considered, so choosing is seeing.
struct SetupView: View {
    @Environment(AppModel.self) private var model
    @State private var step = CommandLine.arguments.contains("--setup-language-chosen") ? 1 : 0
    @State private var choice = "builtin.maree.estran"

    private var wallpaper: Wallpaper? { model.wallpaper(choice) ?? model.catalog.first }

    /// The one selected at first comes first, so the selection is in sight.
    private var ordered: [Wallpaper] {
        let first = "builtin.maree.estran"
        return model.catalog.filter { $0.id == first } + model.catalog.filter { $0.id != first }
    }

    var body: some View {
        HStack(spacing: 0) {
            ZStack {
                Color.black
                if let wallpaper, let url = wallpaper.contentURL() {
                    LivePreview(request: RenderRequest(wallpaper: wallpaper, url: url)) { _ in }.id(wallpaper.id)
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 0) {
                ScrollView {
                    Group {
                        switch step {
                        case 0: language
                        case 1: firstWallpaper
                        default: running
                        }
                    }
                    .padding(.horizontal, 32)
                    .padding(.top, 56)
                    .padding(.bottom, 24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                footer
            }
            .frame(width: 440)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .ignoresSafeArea()
        .navigationTitle("")
        .toolbarBackground(.hidden, for: .windowToolbar)
    }

    private func heading(_ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.title).fontWeight(.medium).accessibilityAddTraits(.isHeader)
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 24)
    }

    // MARK: Steps

    private var language: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("Welcome to Estran", "Living wallpapers that stop as soon as nobody can see them")
            LanguagePicker(reopensWith: ["--setup-language-chosen"]).pickerStyle(.radioGroup).labelsHidden().controlSize(.large)
        }
    }

    private var firstWallpaper: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("Choose a first wallpaper", "You can change it at any time, or import your own videos, pictures and web pages")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)], spacing: 16) {
                ForEach(ordered) { wallpaper in
                    Button { choice = wallpaper.id } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Thumbnail(wallpaper: wallpaper)
                                .aspectRatio(16 / 10, contentMode: .fit)
                                .clipShape(.rect(cornerRadius: 8))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 8)
                                        .strokeBorder(choice == wallpaper.id ? Color.tide : .primary.opacity(0.1), lineWidth: choice == wallpaper.id ? 3 : 1)
                                }
                            Text(wallpaper.name).font(.callout)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(choice == wallpaper.id ? .isSelected : [])
                }
            }
        }
    }

    private var running: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("How should it run?", "Wallpapers always stop when the Mac sleeps, is locked, or hides them completely.")
            VStack(alignment: .leading, spacing: 8) {
                profile(.eco, "Eco", "Uses the least energy. Calmer motion, softer detail.")
                profile(.balanced, "Balanced", "Suits most Macs")
                profile(.performance, "Performance", "Full detail and frame rate, best when plugged in")
            }
            .padding(.bottom, 24)
            VStack(alignment: .leading, spacing: 12) {
                Toggle("Use Eco on battery", isOn: Binding(
                    get: { model.config.battery == .economy }, set: { on in model.update { $0.battery = on ? .economy : .same } }
                ))
                Toggle("Open at login", isOn: Binding(
                    get: { model.config.launchesAtLogin }, set: { on in model.update { $0.launchesAtLogin = on } }
                ))
            }
            .padding(.bottom, 24)
            Label("When you close this window, Estran stays in the menu bar", systemImage: "menubar.rectangle")
                .foregroundStyle(.secondary)
        }
    }

    private func profile(_ profile: Profile, _ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        let isSelected = model.config.profile == profile
        return Button { model.update { $0.profile = profile } } label: {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Color.tide : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).fontWeight(.medium)
                    Text(text).font(.callout).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(.primary.opacity(isSelected ? 0.08 : 0.03), in: .rect(cornerRadius: 10))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: Navigation

    private var footer: some View {
        HStack {
            Text("Step \(step + 1) of 3").foregroundStyle(.secondary).monospacedDigit()
            Spacer()
            if step > 0 { Button("Back") { step -= 1 } }
            Button(step == 2 ? "Start" : "Continue") {
                if step < 2 { step += 1 } else { finish() }
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
        }
        .controlSize(.large)
        .padding(.horizontal, 32)
        .padding(.vertical, 20)
        .overlay(alignment: .top) { Divider() }
    }

    private func finish() {
        if let wallpaper { model.apply(wallpaper) }
        model.update { $0.hasFinishedSetup = true }
        model.page = .home
    }
}

struct LanguagePicker: View {
    var reopensWith: [String] = []
    @Environment(AppModel.self) private var model

    var body: some View {
        Picker("Language", selection: Binding(
            get: { AppLanguage.current },
            set: { code in
                guard code != AppLanguage.current else { return }
                AppLanguage.set(code)
                model.reopen(arguments: reopensWith)
            }
        )) {
            Text("Same as the Mac").tag(String?.none)
            ForEach(AppLanguage.all, id: \.code) { language in
                Text(verbatim: language.name).tag(Optional(language.code))
            }
        }
    }
}
