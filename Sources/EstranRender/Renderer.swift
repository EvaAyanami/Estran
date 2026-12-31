import AppKit
import EstranCore

/// One engine, one view. The engine never draws before `run` and never after `pause`.
@MainActor
public protocol WallpaperRenderer: AnyObject {
    var view: NSView { get }
    /// Called when the content cannot be shown, with a message for the user.
    var onProblem: ((String) -> Void)? { get set }

    /// Starts or continues within `budget`. Calling it again with another budget adapts in place.
    func run(_ budget: RenderBudget)
    /// Stops all work and keeps the resources, to resume at once.
    func pause()
    /// Frees decoders, textures and processes. A later `run` builds them again.
    func unload()
}

public struct RenderRequest: Sendable {
    public var wallpaper: Wallpaper
    public var url: URL
    public var fit: Fit
    /// nil keeps audio off and leaves the audio hardware alone.
    public var volume: Double?

    public init(wallpaper: Wallpaper, url: URL, fit: Fit = .fill, volume: Double? = nil) {
        self.wallpaper = wallpaper
        self.url = url
        self.fit = fit
        self.volume = volume
    }
}

@MainActor
public enum Renderers {
    /// The only place that maps a kind to an engine. A new engine is one type and one line here.
    public static func make(_ request: RenderRequest) -> any WallpaperRenderer {
        switch request.wallpaper.kind {
        case .still: StaticWallpaperRenderer(request)
        case .video: VideoWallpaperRenderer(request)
        case .animated: AnimatedWallpaperRenderer(request)
        case .web: WebWallpaperRenderer(request)
        case .generative: MetalWallpaperRenderer(request)
        }
    }
}

extension Fit {
    var contentsGravity: CALayerContentsGravity {
        switch self {
        case .fill: .resizeAspectFill
        case .fit: .resizeAspect
        case .stretch: .resize
        }
    }
}

/// View backed by a layer it does not draw itself.
final class LayerView: NSView {
    init(_ layer: CALayer) {
        super.init(frame: .zero)
        self.layer = layer
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}
