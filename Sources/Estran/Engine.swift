import AppKit
import EstranCore
import EstranRender
import ServiceManagement

/// Keeps one surface per display that needs drawing. Everything here runs in answer to an event.
@MainActor
final class Engine {
    private(set) var config = Stores.config.load()
    private var surfaces: [String: Surface] = [:]
    private var problems: [String: String] = [:]
    private var shown: [String: Wallpaper] = [:]
    private var loginItemProblem: String?
    private var lastStatus: EngineStatus?
    private let monitor = SystemMonitor()
    private let hotKeys = HotKeyCenter()
    private var observers: [NSObjectProtocol] = []

    func start() {
        Link.observe(.configChanged) { [weak self] _ in self?.reload() }
        Link.observe(.statusRequested) { [weak self] _ in
            self?.lastStatus = nil
            self?.publishStatus()
        }
        Link.observe(.quit) { _ in NSApp.terminate(nil) }

        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.rebuild() } })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.applyPictures() } })

        monitor.onChange = { [weak self] in self?.refresh() }
        monitor.start()
        hotKeys.onPress = { [weak self] action in
            switch action {
            case .togglePause: self?.togglePause()
            case .next: self?.next()
            case .openLibrary: Studio.open()
            }
        }
        reload()
    }

    func stop() {
        surfaces.values.forEach { $0.close() }
        surfaces = [:]
        shown = [:]
        publishStatus()
    }

    // MARK: Commands

    func togglePause() {
        change { $0.isPaused.toggle() }
    }

    func next() {
        let current = NSScreen.main.flatMap { config.assignment(for: $0.estranID)?.wallpaperID }
        guard let wallpaper = Stores.library.load().next(after: current, catalog: Catalog.load()) else { return }
        _ = try? Stores.library.mutate { $0.lastUsed[wallpaper.id] = .now }
        let connected = NSScreen.screens.map(\.estranID)
        let display = config.sameOnAllDisplays ? nil : NSScreen.main?.estranID
        change { $0.assign(Assignment(wallpaperID: wallpaper.id), to: display, connected: connected) }
    }

    private func change(_ body: (inout Config) -> Void) {
        _ = try? Stores.config.mutate(body)
        // Comes back to this process too, and runs reload().
        Link.post(.configChanged)
    }

    // MARK: State

    private func reload() {
        config = Stores.config.load()
        hotKeys.register(config.hotKeys)
        updateLoginItem()
        rebuild()
    }

    /// Matches surfaces to the connected displays and their wallpapers.
    private func rebuild() {
        let library = Stores.library.load()
        let catalog = Catalog.load()
        let screens = NSScreen.screens
        shown = [:]
        problems = [:]

        for screen in screens {
            let id = screen.estranID
            guard let assignment = config.assignment(for: id) else {
                surfaces.removeValue(forKey: id)?.fadeOut()
                restorePicture(on: screen)
                continue
            }
            guard let wallpaper = library.wallpaper(assignment.wallpaperID, catalog: catalog), let url = wallpaper.contentURL() else {
                surfaces.removeValue(forKey: id)?.fadeOut()
                problems[id] = String(localized: "The wallpaper file is missing")
                continue
            }
            shown[id] = wallpaper
            if wallpaper.kind == .still {
                surfaces.removeValue(forKey: id)?.fadeOut()
                continue
            }
            let request = RenderRequest(
                wallpaper: wallpaper, url: url, fit: assignment.fit, volume: config.playsAudio ? config.volume : nil
            )
            if let surface = surfaces[id], surface.request.isSame(as: request) {
                surface.move(to: screen)
                surface.renew()
            } else {
                let old = surfaces[id]
                let surface = Surface(request, on: screen)
                surface.onChange = { [weak self] in self?.monitor.windowsMayHaveChanged() }
                surface.onProblem = { [weak self] message in
                    self?.problems[id] = message
                    self?.publishStatus()
                }
                surfaces[id] = surface
                surface.fadeIn { old?.close() }
            }
        }

        let connected = Set(screens.map(\.estranID))
        for id in surfaces.keys where !connected.contains(id) { surfaces.removeValue(forKey: id)?.close() }
        applyPictures()
        monitor.watchesWindows = !surfaces.isEmpty
        refresh()
    }

    /// Gives every surface its budget for the current conditions.
    private func refresh() {
        for surface in surfaces.values {
            let display = DisplayConditions(visible: surface.isVisible, covered: monitor.covers(surface.screenFrame))
            surface.apply(ResourcePolicy.decide(config, system: monitor.conditions, display: display))
        }
        publishStatus()
    }

    private func publishStatus() {
        let displays = NSScreen.screens.map { screen in
            let id = screen.estranID
            return DisplayStatus(
                id: id, name: screen.localizedName,
                width: Int(screen.frame.width * screen.backingScaleFactor),
                height: Int(screen.frame.height * screen.backingScaleFactor),
                wallpaperID: shown[id]?.id, decision: surfaces[id]?.decision, problem: problems[id]
            )
        }
        let status = EngineStatus(pid: getpid(), displays: displays, loginItemProblem: loginItemProblem)
        guard status != lastStatus else { return }
        lastStatus = status
        Link.post(.status, status: status)
    }

    // MARK: Still pictures

    /// macOS sets a picture for the current Space only, so this runs again when the Space changes.
    private func applyPictures() {
        for screen in NSScreen.screens {
            let id = screen.estranID
            guard let wallpaper = shown[id], wallpaper.kind == .still, let source = wallpaper.contentURL() else { continue }
            do {
                let url = try StillStore.displayable(source, id: wallpaper.id)
                let current = NativePicture.current(on: screen)
                guard current != url else { continue }
                if config.originalPictures[id] == nil, let current {
                    config.originalPictures[id] = current.path
                    try Stores.config.mutate { $0.originalPictures[id] = current.path }
                }
                try NativePicture.apply(url, fit: config.assignment(for: id)?.fit ?? .fill, to: screen)
            } catch {
                problems[id] = error.localizedDescription
            }
        }
    }

    private func restorePicture(on screen: NSScreen) {
        let id = screen.estranID
        guard let path = config.originalPictures[id] else { return }
        if FileManager.default.fileExists(atPath: path) {
            try? NativePicture.apply(URL(filePath: path), fit: .fill, to: screen)
        }
        config.originalPictures[id] = nil
        _ = try? Stores.config.mutate { $0.originalPictures[id] = nil }
    }

    // MARK: Login item

    private func updateLoginItem() {
        loginItemProblem = nil
        let service = SMAppService.mainApp
        do {
            if config.launchesAtLogin, service.status != .enabled {
                try service.register()
            } else if !config.launchesAtLogin, service.status == .enabled {
                try service.unregister()
            }
        } catch {
            loginItemProblem = error.localizedDescription
        }
    }
}

/// Converts pictures the desktop cannot show.
enum StillStore {
    static func displayable(_ url: URL, id: String) throws -> URL {
        guard url.pathExtension.lowercased() == "webp" else { return url }
        // Not in the cache: macOS keeps pointing at this file for as long as it is the wallpaper.
        let converted = Paths.support.appending(path: "Converted/\(id).heic")
        if !FileManager.default.fileExists(atPath: converted.path) {
            guard let image = Importer.downsampled(url, maxPixels: 8192) else { throw ImportError.unreadable(url.lastPathComponent) }
            try Importer.writeHEIC(image, to: converted, quality: 0.95)
        }
        return converted
    }
}

extension RenderRequest {
    /// Renaming or filing a wallpaper must not restart it.
    func isSame(as other: RenderRequest) -> Bool {
        url == other.url && fit == other.fit && volume == other.volume
            && wallpaper.id == other.wallpaper.id && wallpaper.allowsNetwork == other.wallpaper.allowsNetwork
            && wallpaper.interactive == other.wallpaper.interactive && wallpaper.fps == other.wallpaper.fps
    }
}

extension NSScreen {
    /// Stays the same when the display is unplugged and plugged back in.
    var estranID: String {
        let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else { return String(number) }
        return CFUUIDCreateString(nil, uuid) as String
    }
}
