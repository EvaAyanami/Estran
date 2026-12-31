import EstranCore
import SwiftUI

struct LibraryView: View {
    private enum Scope: Hashable { case all, favorites, history }

    @Environment(AppModel.self) private var model
    @State private var search = ""
    @State private var scope = Scope.all
    @State private var kind: WallpaperKind?
    @State private var category: WallpaperCategory?
    @State private var isDropTarget = false

    private var results: [Wallpaper] {
        let base = switch scope {
        case .all: model.library.items
        case .favorites: model.all.filter(model.isFavorite)
        case .history: model.history
        }
        return base.filter { wallpaper in
            (kind == nil || wallpaper.kind == kind)
                && (category == nil || wallpaper.category == category)
                && (search.isEmpty || [wallpaper.name, wallpaper.format, wallpaper.kind.title]
                    .contains { $0.localizedCaseInsensitiveContains(search) })
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 12) {
                    Picker("Show", selection: $scope) {
                        Text("Imported").tag(Scope.all)
                        Text("Favorites").tag(Scope.favorites)
                        Text("History").tag(Scope.history)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    Spacer()
                    Picker("Kind", selection: $kind) {
                        Text("All kinds").tag(WallpaperKind?.none)
                        ForEach(WallpaperKind.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    Picker("Category", selection: $category) {
                        Text("All categories").tag(WallpaperCategory?.none)
                        ForEach(WallpaperCategory.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                if results.isEmpty { empty } else { WallpaperGrid(wallpapers: results) }
            }
            .padding(24)
        }
        .searchable(text: $search, prompt: Text("Name or format"))
        .toolbar {
            if model.isImporting { ProgressView().controlSize(.small) }
            Button("Import", systemImage: "plus") { model.chooseFiles() }.help("Import files or folders")
        }
        .dropDestination(for: URL.self) { urls, _ in
            model.importFiles(urls)
            return true
        } isTargeted: { isDropTarget = $0 }
        .overlay {
            if isDropTarget {
                RoundedRectangle(cornerRadius: 12).strokeBorder(Color.tide, lineWidth: 2).padding(8).allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder private var empty: some View {
        Group {
            if !search.isEmpty {
                ContentUnavailableView.search(text: search)
            } else if scope == .all, model.library.items.isEmpty {
                ContentUnavailableView {
                    Label("Bring in your own wallpapers", systemImage: "square.and.arrow.down")
                } description: {
                    Text("Drop videos, pictures, GIFs, web pages or whole folders here. Files stay where they are.")
                } actions: {
                    Button("Import…") { model.chooseFiles() }
                    Button("See built-in wallpapers") { model.page = .discover }.buttonStyle(.link)
                }
            } else {
                ContentUnavailableView("Nothing here", systemImage: "tray", description: Text("No wallpaper matches these filters"))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 360)
    }
}
