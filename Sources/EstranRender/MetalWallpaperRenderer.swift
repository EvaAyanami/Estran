import AppKit
import EstranCore
import Metal
import QuartzCore

/// Draws a `.metal` file that defines `fragment float4 wallpaper(...)` over the whole display.
public final class MetalWallpaperRenderer: WallpaperRenderer {
    public var view: NSView { metalView }
    public var onProblem: ((String) -> Void)?
    private let metalView = MetalView()
    private let url: URL
    private let interactive: Bool
    private var pipeline: MTLRenderPipelineState?
    private var queue: MTLCommandQueue?
    private var link: CADisplayLink?
    private var preparing: Task<Void, Never>?
    private var budget: RenderBudget?

    init(_ request: RenderRequest) {
        url = request.url
        interactive = request.wallpaper.interactive
        metalView.onWindowChange = { [weak self] in self?.startLink() }
    }

    public func run(_ budget: RenderBudget) {
        guard budget != self.budget || link == nil else { return }
        self.budget = budget
        metalView.renderScale = budget.scale
        if pipeline != nil { return startLink() }
        guard preparing == nil else { return }
        let url = url
        preparing = Task { [weak self] in
            do {
                let prepared = try await ShaderProgram.prepare(url)
                guard let self, !Task.isCancelled else { return }
                self.preparing = nil
                self.pipeline = prepared.pipeline
                self.queue = prepared.queue
                self.metalView.metalLayer.device = prepared.queue.device
                self.startLink()
            } catch is CancellationError {
            } catch {
                self?.preparing = nil
                self?.onProblem?(error.localizedDescription)
            }
        }
    }

    private func startLink() {
        guard let budget, pipeline != nil, metalView.window != nil else { return }
        if link == nil {
            // Tied to the view, the link follows its display and stops when the display goes away.
            let created = metalView.displayLink(target: self, selector: #selector(draw))
            created.add(to: .main, forMode: .common)
            link = created
        }
        let rate = Float(budget.fps)
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
    }

    @objc private func draw() {
        autoreleasepool {
            let layer = metalView.metalLayer
            guard let pipeline, let buffer = queue?.makeCommandBuffer(), layer.drawableSize.width > 0,
                  let drawable = layer.nextDrawable()
            else { return }
            var frame = FrameUniforms(size: layer.drawableSize, time: SceneClock.now, pointer: pointer())
            ShaderProgram.encode(&frame, pipeline: pipeline, target: drawable.texture, buffer: buffer)
            buffer.present(drawable)
            buffer.commit()
        }
    }

    /// Read once per frame, so moving the mouse adds no event handling.
    private func pointer() -> SIMD2<Float> {
        guard interactive, let window = metalView.window, metalView.bounds.width > 0 else { return .init(-1, -1) }
        let point = metalView.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        guard metalView.bounds.contains(point) else { return .init(-1, -1) }
        return .init(Float(point.x / metalView.bounds.width), Float(1 - point.y / metalView.bounds.height))
    }

    public func pause() {
        preparing?.cancel()
        preparing = nil
        link?.invalidate()
        link = nil
        budget = nil
    }

    public func unload() {
        pause()
        pipeline = nil
        queue = nil
        metalView.resetLayer()
    }
}

/// All displays read the same clock, so a scene shown on two of them stays in step.
enum SceneClock {
    private static let start = CACurrentMediaTime()
    /// Restarts every four hours, before 32-bit floats get too coarse for smooth motion.
    static var now: Float { Float((CACurrentMediaTime() - start).truncatingRemainder(dividingBy: 14_400)) }
}

/// Matches `struct Frame` in the shader prelude.
struct FrameUniforms {
    var resolution: SIMD2<Float>
    var pointer: SIMD2<Float>
    var time: Float
    var padding: Float = 0

    init(size: CGSize, time: Float, pointer: SIMD2<Float>) {
        resolution = .init(Float(size.width), Float(size.height))
        self.pointer = pointer
        self.time = time
    }
}

private final class MetalView: NSView {
    private(set) var metalLayer = MetalView.makeLayer()
    var onWindowChange: (() -> Void)?
    var renderScale = 1.0 { didSet { if oldValue != renderScale { resize() } } }

    init() {
        super.init(frame: .zero)
        layer = metalLayer
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private static func makeLayer() -> CAMetalLayer {
        let layer = CAMetalLayer()
        layer.pixelFormat = .bgra8Unorm
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer.framebufferOnly = true
        // Two buffers instead of three: a third of the memory, for latency nobody sees on a wallpaper.
        layer.maximumDrawableCount = 2
        layer.isOpaque = true
        return layer
    }

    /// Drawables are only returned to the system with their layer.
    func resetLayer() {
        metalLayer = Self.makeLayer()
        layer = metalLayer
        resize()
    }

    private func resize() {
        let scale = (window?.backingScaleFactor ?? 1) * renderScale
        metalLayer.contentsScale = scale
        metalLayer.drawableSize = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        resize()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        resize()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        resize()
        onWindowChange?()
    }
}
