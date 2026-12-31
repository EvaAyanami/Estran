import AppKit
import EstranCore

/// Shows a picture in previews. On the desktop, macOS draws stills itself: see NativePicture.
public final class StaticWallpaperRenderer: WallpaperRenderer {
    public let view: NSView
    public var onProblem: ((String) -> Void)?
    private let url: URL
    private let content = CALayer()

    init(_ request: RenderRequest) {
        url = request.url
        content.contentsGravity = request.fit.contentsGravity
        content.masksToBounds = true
        view = LayerView(content)
    }

    public func run(_ budget: RenderBudget) {
        guard content.contents == nil else { return }
        content.contents = Importer.downsampled(url, maxPixels: max(view.bounds.width, view.bounds.height, 640) * 2)
        if content.contents == nil { onProblem?(ImportError.unreadable(url.lastPathComponent).localizedDescription) }
    }

    public func pause() {}
    public func unload() { content.contents = nil }
}

/// The desktop picture macOS draws with no help from Estran.
@MainActor
public enum NativePicture {
    public static func current(on screen: NSScreen) -> URL? {
        NSWorkspace.shared.desktopImageURL(for: screen)
    }

    public static func apply(_ url: URL, fit: Fit, to screen: NSScreen) throws {
        let scaling: NSImageScaling = fit == .stretch ? .scaleAxesIndependently : .scaleProportionallyUpOrDown
        try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [
            .imageScaling: scaling.rawValue,
            .allowClipping: fit == .fill,
        ])
    }
}
