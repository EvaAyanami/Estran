import AVFoundation
import AppKit
import EstranCore
import WebKit

@MainActor
public enum Thumbnailer {
    /// Writes a 640-pixel preview to the cache. Does nothing when there already is one.
    public static func make(for wallpaper: Wallpaper) async throws {
        let target = Paths.thumbnail(for: wallpaper.id)
        guard !FileManager.default.fileExists(atPath: target.path) else { return }
        guard let url = wallpaper.contentURL() else { throw ImportError.unreadable(wallpaper.name) }
        guard let image = try await image(for: wallpaper, url: url) else { throw ImportError.unreadable(wallpaper.name) }
        try Importer.writeHEIC(image, to: target)
    }

    private static func image(for wallpaper: Wallpaper, url: URL) async throws -> CGImage? {
        switch wallpaper.kind {
        case .still:
            return Importer.downsampled(url, maxPixels: 640)
        case .animated:
            let first = wallpaper.entry == nil ? Importer.frames(in: url).first : nil
            return Importer.downsampled(first ?? url, maxPixels: 640)
        case .video:
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 640, height: 640)
            let middle = CMTime(seconds: (wallpaper.duration ?? 0) / 3, preferredTimescale: 600)
            return try await generator.image(at: middle).image
        case .generative:
            return try await ShaderProgram.snapshot(url, width: 640, height: 400, time: 12).image
        case .web:
            return try await webImage(for: wallpaper, url: url)
        }
    }

    private static func webImage(for wallpaper: Wallpaper, url: URL) async throws -> CGImage? {
        let renderer = WebWallpaperRenderer(RenderRequest(wallpaper: wallpaper, url: url))
        renderer.view.frame = NSRect(x: 0, y: 0, width: 1280, height: 800)
        // WebKit only runs animations in a window that is on screen, so this one is there, all but transparent.
        let window = NSWindow(contentRect: renderer.view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0.01
        window.ignoresMouseEvents = true
        window.level = .floating
        window.contentView = renderer.view
        window.orderFrontRegardless()
        renderer.run(ResourcePolicy.budget(for: .balanced))
        defer {
            renderer.unload()
            window.close()
        }
        try await Task.sleep(for: .seconds(3))
        guard let web = renderer.view.subviews.first as? WKWebView else { return nil }
        let configuration = WKSnapshotConfiguration()
        configuration.snapshotWidth = 640
        return try await web.takeSnapshot(configuration: configuration).cgImage(forProposedRect: nil, context: nil, hints: nil)
    }
}

/// GPU time of one frame, for the benchmark command.
public func measureShader(_ url: URL, width: Int, height: Int) async throws -> Double {
    var times: [Double] = []
    for index in 0..<5 {
        times.append(try await ShaderProgram.snapshot(url, width: width, height: height, time: Float(10 + index)).gpuSeconds)
    }
    return times.sorted()[2]
}
