import EstranCore
import EstranRender
import SwiftUI

struct PreviewSheet: View {
    let wallpaper: Wallpaper
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var problem: String?

    /// Reads the saved state, so switches reflect what they just changed.
    private var current: Wallpaper { model.wallpaper(wallpaper.id) ?? wallpaper }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Color.black
                if let problem {
                    Text(problem).foregroundStyle(.white).padding(32)
                } else if let url = current.contentURL() {
                    LivePreview(request: RenderRequest(wallpaper: current, url: url, fit: .fit)) { problem = $0 }
                        .id("\(current.allowsNetwork)-\(current.fps ?? 0)")
                } else {
                    Text("The wallpaper file is missing").foregroundStyle(.white)
                }
            }
            .frame(width: 800, height: 480)

            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(current.name).font(.title2).fontWeight(.medium)
                        Text(details).foregroundStyle(.secondary).monospacedDigit()
                    }
                    Spacer()
                    Button(
                        model.isFavorite(current) ? "Remove from favorites" : "Add to favorites",
                        systemImage: model.isFavorite(current) ? "star.fill" : "star"
                    ) { model.toggleFavorite(current) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                }
                if !current.isBuiltin { options }
                HStack {
                    Spacer()
                    Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                    if model.displays.count > 1 {
                        Menu("Set as Wallpaper") { ApplyItems(wallpaper: current) { dismiss() } }.fixedSize()
                    } else {
                        Button("Set as Wallpaper") {
                            model.apply(current)
                            dismiss()
                        }
                        .keyboardShortcut(.defaultAction)
                    }
                }
            }
            .padding(20)
        }
        .frame(width: 800)
    }

    private var details: String {
        var parts = [current.summary, current.format]
        if let duration = current.duration, duration.isFinite {
            parts.append(Duration.seconds(duration).formatted(.time(pattern: .minuteSecond)))
        }
        if let author = current.author { parts.append(author) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var options: some View {
        if current.kind == .web || current.kind == .generative {
            Toggle("React to the pointer", isOn: Binding(
                get: { current.interactive }, set: { on in model.edit(current) { $0.interactive = on } }
            ))
        }
        if current.kind == .web {
            Toggle(isOn: Binding(get: { current.allowsNetwork }, set: { on in model.edit(current) { $0.allowsNetwork = on } })) {
                Text("Allow this page to use the Internet")
                Text("Off by default. Only turn it on for pages you trust.")
            }
        }
        if current.kind == .animated, current.entry == nil, current.contentURL()?.hasDirectoryPath == true {
            Picker("Speed", selection: Binding(
                get: { Int(current.fps ?? 24) }, set: { fps in model.edit(current) { $0.fps = Double(fps) } }
            )) {
                ForEach([8, 12, 24, 30, 60], id: \.self) { Text("\($0) fps").tag($0) }
            }
            .fixedSize()
        }
    }
}
