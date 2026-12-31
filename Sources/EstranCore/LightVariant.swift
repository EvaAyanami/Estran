import AVFoundation
import CryptoKit
import Foundation

/// A smaller HEVC copy of a heavy video, made once and kept in the cache.
/// Capping playback live would still decode every frame and add a compositing pass on top.
public struct LightVariant: Sendable {
    public let source: URL
    public let height: Int
    public let fps: Int
    public let url: URL

    /// nil when the original is already within budget.
    public init?(_ wallpaper: Wallpaper, source: URL, budget: RenderBudget) {
        guard wallpaper.kind == .video, let height = wallpaper.pixelHeight, let rate = wallpaper.fps,
              let maxHeight = budget.maxVideoHeight
        else { return nil }
        // Video under 24 fps stutters, whatever the profile asks from generated scenes.
        let maxFPS = max(budget.fps, 30)
        guard height > maxHeight || rate > Double(maxFPS) * 1.1 else { return nil }
        self.source = source
        self.height = min(height, maxHeight)
        fps = min(Int(rate.rounded()), maxFPS)

        let values = try? source.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let identity = "\(source.path)|\(values?.fileSize ?? 0)|\(values?.contentModificationDate?.timeIntervalSince1970 ?? 0)"
        let digest = SHA256.hash(data: Data(identity.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        url = Paths.lightVariants.appending(path: "\(digest)-\(self.height)p\(fps).mov")
    }

    public var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    /// Renders to a temporary name first, so an interrupted export is never mistaken for a finished one.
    public func make(progress: @escaping @Sendable (Double) -> Void) async throws {
        let asset = AVURLAsset(url: source)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw ImportError.unreadable(source.lastPathComponent) }
        let (size, transform, duration) = try await (track.load(.naturalSize), track.load(.preferredTransform), asset.load(.duration))

        let oriented = CGRect(origin: .zero, size: size).applying(transform)
        let ratio = Double(height) / abs(oriented.height)
        let even = { (value: Double) in (value / 2).rounded() * 2 }

        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
        layer.setTransform(
            transform
                .concatenating(.init(translationX: -oriented.minX, y: -oriented.minY))
                .concatenating(.init(scaleX: ratio, y: ratio)),
            at: .zero
        )
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: duration)
        instruction.layerInstructions = [layer]
        let composition = AVMutableVideoComposition()
        composition.instructions = [instruction]
        composition.renderSize = CGSize(width: even(abs(oriented.width) * ratio), height: Double(height))
        composition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(fps))

        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHEVCHighestQuality) else {
            throw ImportError.unreadable(source.lastPathComponent)
        }
        try FileManager.default.createDirectory(at: Paths.lightVariants, withIntermediateDirectories: true)
        let partial = url.deletingPathExtension().appendingPathExtension("partial.mov")
        try? FileManager.default.removeItem(at: partial)
        session.outputURL = partial
        session.outputFileType = .mov
        session.videoComposition = composition

        nonisolated(unsafe) let running = session
        let watcher = Task {
            while !Task.isCancelled {
                progress(Double(running.progress))
                try await Task.sleep(for: .milliseconds(400))
            }
        }
        defer { watcher.cancel() }
        await withTaskCancellationHandler {
            await withCheckedContinuation { done in running.exportAsynchronously { done.resume() } }
        } onCancel: {
            running.cancelExport()
        }
        guard running.status == .completed else {
            try? FileManager.default.removeItem(at: partial)
            throw running.error ?? CancellationError()
        }
        _ = try FileManager.default.replaceItemAt(url, withItemAt: partial)
    }
}

public enum Cache {
    private static func files() -> [(url: URL, size: Int, used: Date)] {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let found = (try? FileManager.default.contentsOfDirectory(at: Paths.lightVariants, includingPropertiesForKeys: Array(keys))) ?? []
        return found.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: keys) else { return nil }
            return (url, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
        }
    }

    public static func sizeMB() -> Double {
        Double(files().reduce(0) { $0 + $1.size }) / 1_048_576
    }

    /// Drops the oldest light variants until the rest fits. Files in `keeping` stay.
    public static func trim(toMB limit: Int, keeping: Set<URL> = []) {
        var total = files().reduce(0) { $0 + $1.size }
        let kept = Set(keeping.map(\.lastPathComponent))
        for file in files().sorted(by: { $0.used < $1.used }) where total > limit * 1_048_576 {
            guard !kept.contains(file.url.lastPathComponent), !file.url.lastPathComponent.contains(".partial.") else { continue }
            if (try? FileManager.default.removeItem(at: file.url)) != nil { total -= file.size }
        }
    }
}
