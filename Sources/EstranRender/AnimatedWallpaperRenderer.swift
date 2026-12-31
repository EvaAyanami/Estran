import AppKit
import EstranCore
import ImageIO
import IOSurface

/// GIF, APNG, animated WebP, HEICS and image sequences. One decoded frame in memory at a time.
public final class AnimatedWallpaperRenderer: WallpaperRenderer {
    public let view: NSView
    public var onProblem: ((String) -> Void)?
    private let request: RenderRequest
    private let content = CALayer()
    private var index = 0
    private var isRunning = false
    /// Invalidates callbacks that belong to an earlier run.
    private var generation = 0

    private var frames: [URL] = []
    private var timer: Timer?
    private var isDecoding = false
    private var interval = 0.0

    init(_ request: RenderRequest) {
        self.request = request
        content.contentsGravity = request.fit.contentsGravity
        content.masksToBounds = true
        content.actions = ["contents": NSNull()]
        view = LayerView(content)
    }

    public func run(_ budget: RenderBudget) {
        let wanted = 1 / min(request.wallpaper.fps ?? 24, Double(budget.fps))
        if isRunning, wanted == interval { return }
        pause()
        isRunning = true
        interval = wanted
        generation += 1
        let isSequence = (try? request.url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
        isSequence ? runSequence() : runFile()
    }

    private func runFile() {
        let current = generation
        var shownAt = 0.0
        let options = [kCGImageAnimationStartIndex: index, kCGImageAnimationLoopCount: kCFNumberPositiveInfinity!] as CFDictionary
        let status = CGAnimateImageAtURLWithBlock(request.url as CFURL, options) { [weak self] index, image, stop in
            // ImageIO calls back on the run loop that started the animation, the main one.
            let keepGoing = MainActor.assumeIsolated { () -> Bool in
                guard let self, self.isRunning, self.generation == current else { return false }
                let now = CACurrentMediaTime()
                self.index = index
                if now - shownAt >= self.interval * 0.9 {
                    self.content.contents = Self.surface(image)
                    shownAt = now
                }
                return true
            }
            if !keepGoing { stop.pointee = true }
        }
        if status != noErr { onProblem?(ImportError.unreadable(request.url.lastPathComponent).localizedDescription) }
    }

    private func runSequence() {
        if frames.isEmpty { frames = Importer.frames(in: request.url) }
        guard !frames.isEmpty else {
            onProblem?(ImportError.unreadable(request.url.lastPathComponent).localizedDescription)
            return
        }
        let step = max(1, Int((interval * (request.wallpaper.fps ?? 24)).rounded()))
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.showNext(step) }
        }
        timer.tolerance = interval * 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func showNext(_ step: Int) {
        // A slow disk drops frames instead of queueing them.
        guard !isDecoding else { return }
        isDecoding = true
        let url = frames[index % frames.count]
        index = (index + step) % frames.count
        let pixels = max(view.bounds.width, view.bounds.height) * (view.window?.backingScaleFactor ?? 1)
        let current = generation
        Task.detached(priority: .utility) { [weak self] in
            let frame = Importer.downsampled(url, maxPixels: max(pixels, 64)).flatMap(Self.surface)
            await MainActor.run {
                guard let self else { return }
                self.isDecoding = false
                if self.generation == current, self.isRunning, let frame { self.content.contents = frame }
            }
        }
    }

    /// Core Animation redraws images it cannot use directly, and Core Graphics then caches every copy:
    /// over 100 MB for a short sequence. A surface in the display's own format avoids both.
    private nonisolated static func surface(_ image: CGImage) -> IOSurface? {
        let properties: [IOSurfacePropertyKey: any Sendable] = [
            .width: image.width, .height: image.height, .bytesPerElement: 4, .pixelFormat: kCVPixelFormatType_32BGRA,
        ]
        guard let surface = IOSurface(properties: properties), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        surface.lock(options: [], seed: nil)
        defer { surface.unlock(options: [], seed: nil) }
        guard let context = CGContext(
            data: surface.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: surface.bytesPerRow, space: space,
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        ) else { return nil }
        let area = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.clear(area)
        context.draw(image, in: area)
        return surface
    }

    public func pause() {
        isRunning = false
        interval = 0
        timer?.invalidate()
        timer = nil
    }

    public func unload() {
        pause()
        content.contents = nil
        frames = []
    }
}
