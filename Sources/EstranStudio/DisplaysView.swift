import EstranCore
import SwiftUI

struct DisplaysView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Toggle(isOn: Binding(get: { model.config.sameOnAllDisplays }, set: { setSame($0) })) {
                    Text("Same wallpaper on all displays")
                    Text("Displays that show the same video share one decoder")
                }
                .toggleStyle(.switch)
                ForEach(model.displays) { display in
                    Divider()
                    row(display)
                }
            }
            .padding(24)
            .frame(maxWidth: 880, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private func row(_ display: DisplayStatus) -> some View {
        let assignment = model.config.assignment(for: display.id)
        let target = model.config.sameOnAllDisplays ? nil : display.id
        return HStack(alignment: .top, spacing: 24) {
            DesktopPreview(display: display, wallpaper: model.wallpaper(display.wallpaperID), fit: assignment?.fit ?? .fill)
                .frame(width: 320, height: 220, alignment: .topLeading)
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(display.name).font(.title3).fontWeight(.medium)
                    Text("\(String(display.width)) × \(String(display.height))").foregroundStyle(.secondary).monospacedDigit()
                }
                StateLabel(display: display)
                Picker("Wallpaper", selection: Binding(
                    get: { assignment?.wallpaperID },
                    set: { id in
                        if let wallpaper = model.wallpaper(id) { model.apply(wallpaper, to: target) } else { model.clear(target) }
                    }
                )) {
                    Text("None").tag(String?.none)
                    Divider()
                    ForEach(model.all) { Text($0.name).tag(Optional($0.id)) }
                }
                if let assignment {
                    Picker("Placement", selection: Binding(
                        get: { assignment.fit },
                        set: { fit in
                            model.update {
                                $0.assign(
                                    Assignment(wallpaperID: assignment.wallpaperID, fit: fit),
                                    to: target, connected: model.displays.map(\.id)
                                )
                            }
                        }
                    )) {
                        ForEach(Fit.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .frame(maxWidth: 360, alignment: .leading)
        }
    }

    private func setSame(_ same: Bool) {
        let main = model.displays.first?.id ?? ""
        model.update { config in
            if same {
                config.shared = config.perDisplay[main] ?? config.shared
            } else {
                for display in model.displays { config.perDisplay[display.id] = config.shared }
            }
            config.sameOnAllDisplays = same
        }
        model.prepareLightVariants()
    }
}
