import AVFoundation
import AppKit
import EstranCore

/// One decoder per file, whatever the number of displays showing it.
@MainActor
final class Playback {
    private static var live: [URL: WeakBox] = [:]
    private struct WeakBox { weak var value: Playback? }

    let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    private var watchers: Set<ObjectIdentifier> = []
    private let hasAudio: Bool

    static func shared(_ url: URL, volume: Double?) -> Playback {
        live = live.filter { $0.value.value != nil }
        if let found = live[url]?.value, found.hasAudio == (volume != nil) {
            found.player.volume = Float(volume ?? 0)
            return found
        }
        let created = Playback(volume: volume)
        live[url] = WeakBox(value: created)
        return created
    }

    private init(volume: Double?) {
        hasAudio = volume != nil
        player.volume = Float(volume ?? 0)
        player.isMuted = volume == nil
        // Without this, a playing wallpaper would keep the display awake forever.
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.allowsExternalPlayback = false
    }

    var isLoaded: Bool { looper != nil }

    func load(_ url: URL) async throws {
        let original = AVURLAsset(url: url)
        var asset: AVAsset = original
        if !hasAudio {
            // Leaving the audio track out means the audio device is never opened.
            let (tracks, duration) = try await (original.loadTracks(withMediaType: .video), original.load(.duration))
            guard let track = tracks.first else { throw ImportError.unreadable(url.lastPathComponent) }
            let transform = try await track.load(.preferredTransform)
            let silent = AVMutableComposition()
            let copy = silent.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
            try copy?.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: track, at: .zero)
            copy?.preferredTransform = transform
            asset = silent
        }
        guard looper == nil else { return }
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 1
        looper = AVPlayerLooper(player: player, templateItem: item)
    }

    /// Plays while at least one display needs it.
    func setActive(_ active: Bool, for owner: AnyObject) {
        if active { watchers.insert(ObjectIdentifier(owner)) } else { watchers.remove(ObjectIdentifier(owner)) }
        if watchers.isEmpty { player.pause() } else if player.rate == 0 { player.play() }
    }
}

/// Files up to 4K are decoded by the media engine through AVFoundation and VideoToolbox.
public final class VideoWallpaperRenderer: WallpaperRenderer {
    public let view: NSView
    public var onProblem: ((String) -> Void)?
    private let request: RenderRequest
    private let playerLayer = AVPlayerLayer()
    private var playback: Playback?
    private var playing: URL?
    private var loading: Task<Void, Never>?

    init(_ request: RenderRequest) {
        self.request = request
        playerLayer.videoGravity = switch request.fit {
        case .fill: .resizeAspectFill
        case .fit: .resizeAspect
        case .stretch: .resize
        }
        view = LayerView(playerLayer)
    }

    public func run(_ budget: RenderBudget) {
        let variant = LightVariant(request.wallpaper, source: request.url, budget: budget)
        let url = variant.flatMap { $0.exists ? $0.url : nil } ?? request.url
        if url == playing, let playback {
            playback.setActive(true, for: self)
            return
        }
        unload()
        let playback = Playback.shared(url, volume: request.volume)
        self.playback = playback
        playing = url
        playerLayer.player = playback.player
        loading = Task { [weak self] in
            do {
                if !playback.isLoaded { try await playback.load(url) }
                guard let self, !Task.isCancelled else { return }
                playback.setActive(true, for: self)
            } catch {
                self?.onProblem?(error.localizedDescription)
            }
        }
    }

    public func pause() {
        loading?.cancel()
        playback?.setActive(false, for: self)
        // A load cancelled halfway has to start over.
        if playback?.isLoaded == false { unload() }
    }

    public func unload() {
        loading?.cancel()
        playback?.setActive(false, for: self)
        playerLayer.player = nil
        playback = nil
        playing = nil
    }
}
