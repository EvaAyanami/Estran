import AppKit
import EstranCore
import EstranRender

/// A borderless window between the desktop picture and the desktop icons, with one renderer in it.
@MainActor
final class Surface {
    let request: RenderRequest
    private(set) var decision: RenderDecision?
    private(set) var screenFrame: NSRect
    var onChange: (() -> Void)?
    var onProblem: ((String) -> Void)? { didSet { renderer.onProblem = onProblem } }

    private let window: NSWindow
    private let renderer: any WallpaperRenderer
    private var unloading: DispatchWorkItem?
    private var observer: NSObjectProtocol?

    init(_ request: RenderRequest, on screen: NSScreen) {
        self.request = request
        screenFrame = screen.visibleFrame
        renderer = Renderers.make(request)

        window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        window.ignoresMouseEvents = true
        window.hasShadow = false
        window.animationBehavior = .none
        window.isExcludedFromWindowsMenu = true
        window.canHide = false
        window.setAccessibilityElement(false)

        let container = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        container.wantsLayer = true
        if request.wallpaper.kind == .animated {
            // Transparent animations play over the Mac's own desktop picture.
            window.isOpaque = false
            window.backgroundColor = .clear
        } else {
            window.backgroundColor = .black
            // Stands in while the renderer loads, and after it was unloaded.
            container.layer?.contentsGravity = .resizeAspectFill
            container.layer?.contents = Importer.downsampled(Paths.thumbnail(for: request.wallpaper.id), maxPixels: 640)
        }
        renderer.view.frame = container.bounds
        renderer.view.autoresizingMask = [.width, .height]
        container.addSubview(renderer.view)
        window.contentView = container

        observer = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.onChange?() } }
    }

    var isVisible: Bool { window.occlusionState.contains(.visible) }

    func move(to screen: NSScreen) {
        screenFrame = screen.visibleFrame
        if window.frame != screen.frame { window.setFrame(screen.frame, display: true) }
    }

    func apply(_ decision: RenderDecision) {
        guard decision != self.decision else { return }
        self.decision = decision
        switch decision {
        case .running(let budget):
            unloading?.cancel()
            unloading = nil
            renderer.run(budget)
        case .suspended:
            renderer.pause()
            guard unloading == nil else { return }
            // A short suspension resumes at once. A long one gives the memory back;
            // web pages wait longer because reloading loses their state.
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated { self?.renderer.unload() }
            }
            unloading = work
            let delay: TimeInterval = request.wallpaper.kind == .web ? 120 : 30
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    /// Lets a running renderer pick up files that appeared since, such as a finished light copy.
    func renew() {
        if case .running(let budget) = decision { renderer.run(budget) }
    }

    func fadeIn(then done: @escaping @MainActor () -> Void) {
        window.alphaValue = 0
        window.orderFront(nil)
        animateAlpha(to: 1, then: done)
    }

    func fadeOut() {
        animateAlpha(to: 0) { self.close() }
    }

    private func animateAlpha(to value: CGFloat, then done: @escaping @MainActor () -> Void) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.4
            window.animator().alphaValue = value
        } completionHandler: {
            MainActor.assumeIsolated(done)
        }
    }

    func close() {
        unloading?.cancel()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        renderer.unload()
        window.close()
    }
}
