import AppKit
import EstranCore
import EstranRender
import Observation
import UniformTypeIdentifiers

enum Page: String, CaseIterable, Identifiable {
    case home, library, discover, displays, settings
    var id: Self { self }
}

struct LightJob: Equatable {
    var name: String
    var progress: Double
}

@Observable @MainActor
final class AppModel {
    static let shared = AppModel()

    var page = CommandLine.arguments.contains("--settings") ? Page.settings : .home
    var previewed: Wallpaper?
    var problem: String?
    private(set) var library = Stores.library.load()
    private(set) var config = Stores.config.load()
    private(set) var catalog = Catalog.load()
    private(set) var status: EngineStatus?
    private(set) var lightJob: LightJob?
    private var imports = 0
    var isImporting: Bool { imports > 0 }
    /// Grows when thumbnails were written, so views look for them again.
    private(set) var thumbnailRevision = 0
    private var lightTask: Task<Void, Never>?

    func start() {
        Link.observe(.status) { [weak self] status in self?.status = status }
        Link.observe(.configChanged) { [weak self] _ in
            self?.config = Stores.config.load()
            self?.library = Stores.library.load()
        }
        startEngine()
        Link.post(.statusRequested)
        makeThumbnails(catalog + library.items)
        prepareLightVariants()
    }

    private func startEngine() {
        guard NSRunningApplication.runningApplications(withBundleIdentifier: Paths.engineID).isEmpty else { return }
        let options = NSWorkspace.OpenConfiguration()
        options.arguments = ["--background"]
        options.activates = false
        options.environment = Paths.launchEnvironment
        NSWorkspace.shared.openApplication(at: Paths.mainApp, configuration: options) { _, error in
            guard let message = error?.localizedDescription else { return }
            Task { @MainActor in AppModel.shared.problem = message }
        }
    }

    /// Starts both processes again, for settings macOS only reads at launch.
    func reopen(arguments: [String]) {
        Task {
            lightTask?.cancel()
            Link.post(.quit)
            for _ in 0..<40 where !NSRunningApplication.runningApplications(withBundleIdentifier: Paths.engineID).isEmpty {
                try? await Task.sleep(for: .milliseconds(50))
            }
            let options = NSWorkspace.OpenConfiguration()
            options.createsNewApplicationInstance = true
            options.arguments = arguments
            options.environment = Paths.launchEnvironment
            do {
                _ = try await NSWorkspace.shared.openApplication(at: Paths.studioApp, configuration: options)
                NSApp.terminate(nil)
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    // MARK: Queries

    var all: [Wallpaper] { library.items + catalog }

    var displays: [DisplayStatus] { status?.displays ?? [] }

    func wallpaper(_ id: String?) -> Wallpaper? {
        id.flatMap { library.wallpaper($0, catalog: catalog) }
    }

    func isFavorite(_ wallpaper: Wallpaper) -> Bool { library.favorites.contains(wallpaper.id) }

    var history: [Wallpaper] {
        library.lastUsed.sorted { $0.value > $1.value }.compactMap { wallpaper($0.key) }
    }

    // MARK: Saving

    func update(_ change: (inout Config) -> Void) {
        do {
            config = try Stores.config.mutate(change)
            Link.post(.configChanged)
        } catch {
            problem = error.localizedDescription
        }
    }

    private func updateLibrary(_ change: (inout Library) -> Void) {
        do {
            library = try Stores.library.mutate(change)
            Link.post(.configChanged)
        } catch {
            problem = error.localizedDescription
        }
    }

    // MARK: Wallpapers

    /// `display` nil applies to every display.
    func apply(_ wallpaper: Wallpaper, to display: String? = nil) {
        updateLibrary { $0.lastUsed[wallpaper.id] = .now }
        let target = display ?? displays.first?.id
        let fit = target.flatMap { config.assignment(for: $0)?.fit } ?? .fill
        update { $0.assign(Assignment(wallpaperID: wallpaper.id, fit: fit), to: display, connected: displays.map(\.id)) }
        prepareLightVariants()
    }

    func clear(_ display: String?) {
        update { $0.assign(nil, to: display, connected: displays.map(\.id)) }
    }

    func toggleFavorite(_ wallpaper: Wallpaper) {
        updateLibrary { library in
            if library.favorites.remove(wallpaper.id) == nil { library.favorites.insert(wallpaper.id) }
        }
    }

    /// Changes an imported wallpaper. Built-in ones are read-only.
    func edit(_ wallpaper: Wallpaper, _ change: (inout Wallpaper) -> Void) {
        updateLibrary { library in
            guard let index = library.items.firstIndex(where: { $0.id == wallpaper.id }) else { return }
            change(&library.items[index])
        }
        if previewed?.id == wallpaper.id { previewed = self.wallpaper(wallpaper.id) }
    }

    /// Forgets the wallpaper. The original file is only touched when `trashingFile` is true.
    func remove(_ wallpaper: Wallpaper, trashingFile: Bool = false) {
        if trashingFile {
            guard let url = wallpaper.rootURL() else { return }
            do { try FileManager.default.trashItem(at: url, resultingItemURL: nil) } catch {
                problem = error.localizedDescription
                return
            }
        }
        updateLibrary { library in
            library.items.removeAll { $0.id == wallpaper.id }
            library.favorites.remove(wallpaper.id)
            library.lastUsed[wallpaper.id] = nil
        }
        try? FileManager.default.removeItem(at: Paths.thumbnail(for: wallpaper.id))
        if config.assignedIDs.contains(wallpaper.id) {
            update { config in
                if config.shared?.wallpaperID == wallpaper.id { config.shared = nil }
                config.perDisplay = config.perDisplay.filter { $0.value.wallpaperID != wallpaper.id }
            }
        }
    }

    func moveFile(_ wallpaper: Wallpaper) {
        guard let url = wallpaper.rootURL() else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Move Here")
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let target = folder.appending(path: url.lastPathComponent)
        do {
            try FileManager.default.moveItem(at: url, to: target)
            let bookmark = try? target.bookmarkData()
            edit(wallpaper) { $0.source = .file(path: target.path, bookmark: bookmark) }
        } catch {
            problem = error.localizedDescription
        }
    }

    // MARK: Importing

    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.image, .movie, .html, .folder, UTType(exportedAs: "app.estran.wallpaper")]
        panel.prompt = String(localized: "Import")
        guard panel.runModal() == .OK else { return }
        importFiles(panel.urls)
    }

    func importFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        imports += 1
        Task {
            let result = await Importer.wallpapers(at: urls)
            let known = Set(library.items.map { [$0.contentURL()?.path, $0.name] })
            let new = result.found.filter { !known.contains([$0.contentURL()?.path, $0.name]) }
            if !new.isEmpty { updateLibrary { $0.items.insert(contentsOf: new, at: 0) } }
            imports -= 1
            if !result.problems.isEmpty {
                problem = result.problems.joined(separator: "\n")
            } else if result.found.isEmpty {
                problem = String(localized: "No wallpaper was found there")
            }
            page = .library
            makeThumbnails(new)
        }
    }

    private func makeThumbnails(_ wallpapers: [Wallpaper]) {
        Task {
            for wallpaper in wallpapers {
                let exists = FileManager.default.fileExists(atPath: Paths.thumbnail(for: wallpaper.id).path)
                guard !exists else { continue }
                // A missing thumbnail shows as a neutral tile; the wallpaper itself may still play.
                try? await Thumbnailer.make(for: wallpaper)
                thumbnailRevision += 1
            }
        }
    }

    // MARK: Light copies

    /// Makes the smaller files that the assigned videos need under the current settings, on power and on battery.
    func prepareLightVariants() {
        guard config.makesLightVariants, lightTask == nil else { return }
        var battery = SystemConditions()
        battery.onBattery = true
        let budgets = [SystemConditions(), battery].compactMap { system -> RenderBudget? in
            guard case .running(let budget) = ResourcePolicy.decide(config, system: system, display: .init()) else { return nil }
            return budget
        }
        let variants = config.assignedIDs.compactMap { wallpaper($0) }.flatMap { wallpaper -> [(String, LightVariant)] in
            guard let url = wallpaper.contentURL() else { return [] }
            return budgets.compactMap { LightVariant(wallpaper, source: url, budget: $0) }.map { (wallpaper.name, $0) }
        }
        Cache.trim(toMB: config.cacheLimitMB, keeping: Set(variants.map(\.1.url)))
        guard let (name, variant) = variants.first(where: { !$0.1.exists }) else { return }

        lightJob = LightJob(name: name, progress: 0)
        lightTask = Task {
            var failed = false
            do {
                try await variant.make { progress in
                    Task { @MainActor in
                        if AppModel.shared.lightJob != nil { AppModel.shared.lightJob?.progress = progress }
                    }
                }
                Link.post(.configChanged)
            } catch is CancellationError {
                failed = true
            } catch {
                failed = true
                problem = error.localizedDescription
            }
            lightJob = nil
            lightTask = nil
            // The original keeps playing after a failure; trying again at once would fail the same way.
            if !failed { prepareLightVariants() }
            if lightJob == nil, !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) { NSApp.terminate(nil) }
        }
    }

    func cancelLightJob() {
        lightTask?.cancel()
    }

    func clearCache() {
        Cache.trim(toMB: 0)
        Link.post(.configChanged)
    }
}
