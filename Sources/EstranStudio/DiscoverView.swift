import EstranCore
import SwiftUI

/// Built-in wallpapers, as collections.
struct DiscoverView: View {
    private enum Collection: Hashable {
        case all, pointer, category(WallpaperCategory)

        var title: String {
            switch self {
            case .all: String(localized: "All")
            case .pointer: String(localized: "Follows the pointer")
            case .category(let category): category.title
            }
        }
    }

    @Environment(AppModel.self) private var model
    @State private var collection = Collection.all

    private var collections: [Collection] {
        [.all] + WallpaperCategory.allCases
            .filter { category in model.catalog.contains { $0.category == category } }
            .map(Collection.category) + [.pointer]
    }

    private var results: [Wallpaper] {
        switch collection {
        case .all: model.catalog
        case .pointer: model.catalog.filter(\.interactive)
        case .category(let category): model.catalog.filter { $0.category == category }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Picker("Collection", selection: $collection) {
                    ForEach(collections, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                WallpaperGrid(wallpapers: results)
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
