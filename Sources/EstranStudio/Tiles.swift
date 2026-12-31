import EstranCore
import EstranRender
import SwiftUI

struct Thumbnail: View {
    let wallpaper: Wallpaper?
    var fit = Fit.fill
    @Environment(AppModel.self) private var model
    @State private var image: CGImage?

    var body: some View {
        Color.black.opacity(image == nil ? 0.12 : 1)
            .overlay {
                if let image {
                    let picture = Image(decorative: image, scale: 1).resizable()
                    switch fit {
                    case .fill: picture.scaledToFill()
                    case .fit: picture.scaledToFit()
                    case .stretch: picture
                    }
                }
            }
            .clipped()
            .task(id: "\(wallpaper?.id ?? "")-\(model.thumbnailRevision)") {
                guard let id = wallpaper?.id else { return image = nil }
                let url = Paths.thumbnail(for: id)
                image = await Task.detached { Importer.downsampled(url, maxPixels: 640) }.value
            }
    }
}

/// A grid tile. Clicking opens the preview, everything else is in the context menu.
struct WallpaperTile: View {
    let wallpaper: Wallpaper
    var showsDetails = true
    @Environment(AppModel.self) private var model
    @State private var isHovered = false
    @State private var isRenaming = false
    @State private var isTrashing = false
    @State private var newName = ""

    private var isActive: Bool { model.displays.contains { $0.wallpaperID == wallpaper.id } }

    var body: some View {
        Button { model.previewed = wallpaper } label: {
            VStack(alignment: .leading, spacing: 8) {
                Thumbnail(wallpaper: wallpaper)
                    .aspectRatio(16 / 10, contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 10))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(isActive ? Color.tide : .primary.opacity(isHovered ? 0.3 : 0.1), lineWidth: isActive ? 2 : 1)
                    }
                    .overlay(alignment: .topTrailing) {
                        if isHovered || model.isFavorite(wallpaper) { favoriteButton }
                    }
                if showsDetails {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(wallpaper.name).lineLimit(1)
                        Text(wallpaper.summary).font(.callout).foregroundStyle(.secondary).lineLimit(1).monospacedDigit()
                    }
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(Text(wallpaper.name))
        .accessibilityValue(isActive ? Text("In use") : Text(wallpaper.summary))
        .contextMenu { menu }
        .alert("Rename", isPresented: $isRenaming) {
            TextField("Name", text: $newName)
            Button("Rename") { model.edit(wallpaper) { $0.name = newName } }.disabled(newName.isEmpty)
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Move “\(wallpaper.name)” to the Trash?", isPresented: $isTrashing) {
            Button("Move to Trash", role: .destructive) { model.remove(wallpaper, trashingFile: true) }
        } message: {
            Text("The original file leaves its folder. You can put it back from the Trash.")
        }
    }

    private var favoriteButton: some View {
        Button { model.toggleFavorite(wallpaper) } label: {
            Image(systemName: model.isFavorite(wallpaper) ? "star.fill" : "star")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(.black.opacity(0.45), in: .rect(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .padding(8)
        .accessibilityLabel(model.isFavorite(wallpaper) ? Text("Remove from favorites") : Text("Add to favorites"))
    }

    @ViewBuilder private var menu: some View {
        ApplyItems(wallpaper: wallpaper)
        Divider()
        Button(model.isFavorite(wallpaper) ? "Remove from favorites" : "Add to favorites") { model.toggleFavorite(wallpaper) }
        if !wallpaper.isBuiltin {
            Picker("Category", selection: Binding(
                get: { wallpaper.category },
                set: { category in model.edit(wallpaper) { $0.category = category } }
            )) {
                ForEach(WallpaperCategory.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Button("Rename…") {
                newName = wallpaper.name
                isRenaming = true
            }
            Divider()
            Button("Show in Finder") {
                if let url = wallpaper.contentURL() { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
            Button("Move File…") { model.moveFile(wallpaper) }
            Divider()
            Button("Remove from Library") { model.remove(wallpaper) }
            // A web page's source is the whole folder around it, too much to throw away from here.
            if wallpaper.kind != .web { Button("Move File to Trash…") { isTrashing = true } }
        }
    }
}

/// Menu entries that set a wallpaper on all displays or on one of them.
struct ApplyItems: View {
    let wallpaper: Wallpaper
    var onApply: () -> Void = {}
    @Environment(AppModel.self) private var model

    var body: some View {
        Button(model.displays.count > 1 ? "Set on All Displays" : "Set as Wallpaper") {
            model.apply(wallpaper)
            onApply()
        }
        if model.displays.count > 1 {
            ForEach(model.displays) { display in
                Button("Set on \(display.name)") {
                    model.apply(wallpaper, to: display.id)
                    onApply()
                }
            }
        }
    }
}

struct WallpaperGrid: View {
    let wallpapers: [Wallpaper]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 200, maximum: 320), spacing: 20)], alignment: .leading, spacing: 24) {
            ForEach(wallpapers) { WallpaperTile(wallpaper: $0) }
        }
    }
}

/// A live renderer inside the window, running only while it is on screen.
struct LivePreview: NSViewRepresentable {
    let request: RenderRequest
    var onProblem: (String) -> Void

    @MainActor final class Holder {
        var renderer: (any WallpaperRenderer)?
    }

    func makeCoordinator() -> Holder { Holder() }

    func makeNSView(context: Context) -> NSView {
        let renderer = Renderers.make(request)
        renderer.onProblem = { message in DispatchQueue.main.async { onProblem(message) } }
        context.coordinator.renderer = renderer
        renderer.run(RenderBudget(fps: 30, scale: 0.75, maxVideoHeight: 1080))
        return renderer.view
    }

    func updateNSView(_ view: NSView, context: Context) {}

    static func dismantleNSView(_ view: NSView, coordinator: Holder) {
        coordinator.renderer?.unload()
    }
}
