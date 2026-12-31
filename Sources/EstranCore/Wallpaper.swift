import Foundation

public enum WallpaperKind: String, Codable, CaseIterable, Sendable {
    case still, video, animated, web, generative
}

public enum WallpaperCategory: String, Codable, CaseIterable, Sendable {
    case minimal, abstract, nature, technology, other
}

public enum WallpaperSource: Codable, Hashable, Sendable {
    /// Folder name inside the app's own Wallpapers directory.
    case builtin(String)
    /// The user's file stays where it is. The bookmark follows it when it is moved or renamed.
    case file(path: String, bookmark: Data?)
}

public struct Wallpaper: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var kind: WallpaperKind
    public var category: WallpaperCategory
    public var source: WallpaperSource
    /// File to open inside a package or folder, relative to the source.
    public var entry: String?
    public var author: String?
    public var pixelWidth: Int?
    public var pixelHeight: Int?
    public var fps: Double?
    public var duration: Double?
    public var format: String
    public var interactive = false
    public var allowsNetwork = false
    public var addedAt: Date

    public init(
        id: String = UUID().uuidString, name: String, kind: WallpaperKind,
        category: WallpaperCategory = .other, source: WallpaperSource, entry: String? = nil,
        author: String? = nil, format: String, addedAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.category = category
        self.source = source
        self.entry = entry
        self.author = author
        self.format = format
        self.addedAt = addedAt
    }

    public var isBuiltin: Bool {
        if case .builtin = source { true } else { false }
    }

    /// Location of the source on disk, or nil when the file no longer exists.
    public func rootURL() -> URL? {
        switch source {
        case .builtin(let folder):
            return Catalog.directory?.appending(path: folder)
        case .file(let path, let bookmark):
            if FileManager.default.fileExists(atPath: path) { return URL(filePath: path) }
            var stale = false
            guard let bookmark,
                  let url = try? URL(resolvingBookmarkData: bookmark, options: .withoutUI, bookmarkDataIsStale: &stale),
                  FileManager.default.fileExists(atPath: url.path)
            else { return nil }
            return url
        }
    }

    /// File the renderer opens.
    public func contentURL() -> URL? {
        guard let root = rootURL() else { return nil }
        guard let entry else { return root }
        return root.appending(path: entry)
    }
}

/// `manifest.json` of a `.estran` package, the format third parties use to ship a wallpaper.
public struct Manifest: Codable, Sendable {
    public var name: String
    public var kind: WallpaperKind
    public var entry: String
    public var author: String?
    public var category: WallpaperCategory?
    public var interactive: Bool?
    public var network: Bool?

    public static func read(from folder: URL) throws -> Manifest {
        let data = try Data(contentsOf: folder.appending(path: "manifest.json"))
        let manifest = try JSONDecoder().decode(Manifest.self, from: data)
        let entry = folder.appending(path: manifest.entry)
        guard entry.isContained(in: folder), FileManager.default.fileExists(atPath: entry.path) else {
            throw ImportError.missingEntry(manifest.entry)
        }
        return manifest
    }

    func wallpaper(id: String = UUID().uuidString, source: WallpaperSource) -> Wallpaper {
        var wallpaper = Wallpaper(
            id: id, name: name, kind: kind, category: category ?? .other,
            source: source, entry: entry, author: author, format: "Estran"
        )
        wallpaper.interactive = interactive ?? false
        // A package states that it needs the network; only the user can grant it.
        return wallpaper
    }
}

extension URL {
    /// True when the resolved path lies inside `folder`, so `..` and symlinks cannot escape it.
    public func isContained(in folder: URL) -> Bool {
        let base = folder.resolvingSymlinksInPath().standardizedFileURL.path
        let path = resolvingSymlinksInPath().standardizedFileURL.path
        return path == base || path.hasPrefix(base.hasSuffix("/") ? base : base + "/")
    }
}

/// Wallpapers shipped inside the app bundle.
public enum Catalog {
    /// Both the engine and the window app resolve to Estran.app/Contents/Resources/Wallpapers.
    public static let directory: URL? = {
        if let override = ProcessInfo.processInfo.environment["ESTRAN_WALLPAPERS"] {
            return URL(filePath: override)
        }
        return Paths.mainApp.appending(path: "Contents/Resources/Wallpapers")
    }()

    public static func load() -> [Wallpaper] {
        guard let directory,
              let folders = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return [] }
        return folders
            .filter { $0.pathExtension == "estran" }
            .compactMap { folder in
                let name = folder.lastPathComponent
                return try? Manifest.read(from: folder).wallpaper(id: "builtin." + name, source: .builtin(name))
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
