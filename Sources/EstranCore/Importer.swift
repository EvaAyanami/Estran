import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum ImportError: LocalizedError, Equatable {
    case unsupported(String)
    case unreadable(String)
    case missingEntry(String)

    public var errorDescription: String? {
        switch self {
        case .unsupported(let name): String(localized: "\(name) is not a format macOS can play")
        case .unreadable(let name): String(localized: "\(name) could not be read")
        case .missingEntry(let name): String(localized: "The package does not contain \(name)")
        }
    }
}

public enum Importer {
    /// Turns files and folders into wallpapers. A folder is a package, a web page,
    /// an image sequence, or simply a place to look for the rest.
    public static func wallpapers(at urls: [URL]) async -> (found: [Wallpaper], problems: [String]) {
        var found: [Wallpaper] = []
        var problems: [String] = []
        for url in urls {
            if isPlainFolder(url) {
                // Inside a folder, files of other types are expected and skipped silently.
                for file in contents(of: url) {
                    if let item = try? await wallpaper(at: file) { found.append(item) }
                }
            } else {
                do { found.append(try await wallpaper(at: url)) } catch { problems.append(error.localizedDescription) }
            }
        }
        return (found, problems)
    }

    private static func isFolder(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
    }

    private static func contents(of folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles
        )) ?? []).sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    private static func isPlainFolder(_ url: URL) -> Bool {
        guard isFolder(url) else { return false }
        let files = contents(of: url)
        return !files.contains { ["manifest.json", "index.html"].contains($0.lastPathComponent) }
            && !isSequence(files.map(\.lastPathComponent))
    }

    /// Eight or more images that differ only by their number.
    public static func isSequence(_ names: [String]) -> Bool {
        let images = names.filter { UTType(filenameExtension: ($0 as NSString).pathExtension)?.conforms(to: .image) ?? false }
        guard images.count >= 8 else { return false }
        let stems = Set(images.map { name in
            let path = name as NSString
            let stem = path.deletingPathExtension
            let digits = stem.reversed().prefix(while: \.isNumber).count
            return digits == 0 ? name : stem.dropLast(digits) + "." + path.pathExtension.lowercased()
        })
        return stems.count == 1
    }

    public static func frames(in folder: URL) -> [URL] {
        contents(of: folder).filter { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) ?? false }
    }

    static func wallpaper(at url: URL) async throws -> Wallpaper {
        let source = WallpaperSource.file(path: url.path, bookmark: try? url.bookmarkData())
        let name = url.deletingPathExtension().lastPathComponent

        if isFolder(url) {
            if FileManager.default.fileExists(atPath: url.appending(path: "manifest.json").path) {
                return try Manifest.read(from: url).wallpaper(source: source)
            }
            if FileManager.default.fileExists(atPath: url.appending(path: "index.html").path) {
                return Wallpaper(name: name, kind: .web, source: source, entry: "index.html", format: "HTML")
            }
            let images = frames(in: url)
            guard isSequence(images.map(\.lastPathComponent)) else { throw ImportError.unsupported(url.lastPathComponent) }
            var item = Wallpaper(name: name, kind: .animated, source: source, format: String(localized: "Sequence"))
            (item.pixelWidth, item.pixelHeight) = imageSize(images[0])
            item.fps = 24
            item.duration = Double(images.count) / 24
            return item
        }

        let format = url.pathExtension.uppercased()
        guard let type = UTType(filenameExtension: url.pathExtension) else { throw ImportError.unsupported(url.lastPathComponent) }

        if type.conforms(to: .html) {
            // The renderer serves the page's folder, so the entry is the file inside it.
            let folder = url.deletingLastPathComponent()
            return Wallpaper(
                name: name, kind: .web,
                source: .file(path: folder.path, bookmark: try? folder.bookmarkData()),
                entry: url.lastPathComponent, format: "HTML"
            )
        }
        if type.conforms(to: .image) {
            guard let image = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(image) > 0 else {
                throw ImportError.unreadable(url.lastPathComponent)
            }
            let delay = frameDelay(image)
            var item = Wallpaper(name: name, kind: delay == nil ? .still : .animated, source: source, format: format)
            (item.pixelWidth, item.pixelHeight) = imageSize(url)
            if let delay {
                item.fps = 1 / delay
                item.duration = delay * Double(CGImageSourceGetCount(image))
            }
            return item
        }
        if type.conforms(to: .movie) {
            let asset = AVURLAsset(url: url)
            guard let playable = try? await asset.load(.isPlayable), playable,
                  let track = try? await asset.loadTracks(withMediaType: .video).first,
                  let (size, transform, rate) = try? await track.load(.naturalSize, .preferredTransform, .nominalFrameRate)
            else { throw ImportError.unsupported(url.lastPathComponent) }
            let oriented = CGRect(origin: .zero, size: size).applying(transform).size
            var item = Wallpaper(name: name, kind: .video, source: source, format: format)
            item.pixelWidth = Int(abs(oriented.width).rounded())
            item.pixelHeight = Int(abs(oriented.height).rounded())
            item.fps = Double(rate)
            item.duration = try? await asset.load(.duration).seconds
            return item
        }
        throw ImportError.unsupported(url.lastPathComponent)
    }

    private static func imageSize(_ url: URL) -> (Int?, Int?) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return (nil, nil) }
        return (info[kCGImagePropertyPixelWidth] as? Int, info[kCGImagePropertyPixelHeight] as? Int)
    }

    /// Delay of the first frame, or nil for a still image. Counting frames is not enough:
    /// dynamic HEIC wallpapers and multi-page TIFFs hold several images that are not an animation.
    static func frameDelay(_ source: CGImageSource) -> Double? {
        guard CGImageSourceGetCount(source) > 1,
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return nil }
        let dictionaries: [(CFString, CFString)] = [
            (kCGImagePropertyGIFDictionary, kCGImagePropertyGIFDelayTime),
            (kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGDelayTime),
            (kCGImagePropertyWebPDictionary, kCGImagePropertyWebPDelayTime),
            (kCGImagePropertyHEICSDictionary, kCGImagePropertyHEICSDelayTime),
        ]
        for (dictionary, key) in dictionaries {
            if let delay = (info[dictionary] as? [CFString: Any])?[key] as? Double { return max(delay, 0.02) }
        }
        return nil
    }

    /// Decodes an image no larger than needed.
    public static func downsampled(_ url: URL, maxPixels: CGFloat) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ] as CFDictionary)
    }

    public static func writeHEIC(_ image: CGImage, to url: URL, quality: Double = 0.8) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let target = CGImageDestinationCreateWithURL(url as CFURL, UTType.heic.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(target) else { throw CocoaError(.fileWriteUnknown) }
    }
}
