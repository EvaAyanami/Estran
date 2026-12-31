import CoreGraphics
import Foundation
import Testing
@testable import EstranCore

struct PolicyTests {
    private let balanced = RenderDecision.running(ResourcePolicy.budget(for: .balanced))

    private func decide(
        _ change: (inout Config, inout SystemConditions, inout DisplayConditions) -> Void
    ) -> RenderDecision {
        var config = Config(), system = SystemConditions(), display = DisplayConditions()
        change(&config, &system, &display)
        return ResourcePolicy.decide(config, system: system, display: display)
    }

    @Test func runsTheProfileOnPower() {
        #expect(decide { _, _, _ in } == balanced)
    }

    @Test func savesOnBatteryLowPowerAndHeat() {
        let eco = RenderDecision.running(ResourcePolicy.budget(for: .eco))
        #expect(decide { _, system, _ in system.onBattery = true } == eco)
        #expect(decide { _, system, _ in system.lowPowerMode = true } == eco)
        #expect(decide { _, system, _ in system.hot = true } == eco)
        #expect(decide { config, system, _ in config.battery = .suspend; system.onBattery = true } == RenderDecision.suspended(.battery))
        #expect(decide { config, system, _ in config.battery = .same; system.onBattery = true } == balanced)
    }

    @Test func leavesTheProfileAloneWhenNotManaged() {
        let decision = decide { config, system, _ in
            config.managesPower = false
            config.battery = .suspend
            system.onBattery = true
            system.hot = true
        }
        #expect(decision == balanced)
    }

    @Test func alwaysStopsWhenNobodyCanSee() {
        for managed in [true, false] {
            #expect(decide { c, s, _ in c.managesPower = managed; s.asleep = true } == RenderDecision.suspended(.asleep))
            #expect(decide { c, s, _ in c.managesPower = managed; s.locked = true } == RenderDecision.suspended(.locked))
            #expect(decide { c, _, d in c.managesPower = managed; d.visible = false } == RenderDecision.suspended(.hidden))
        }
    }

    @Test func fullScreenAndCoveredFollowTheSettings() {
        #expect(decide { c, s, _ in c.fullScreen = .allDisplays; s.fullScreenSomewhere = true } == RenderDecision.suspended(.fullScreen))
        #expect(decide { _, s, _ in s.fullScreenSomewhere = true } == balanced)
        #expect(decide { _, _, d in d.covered = true } == RenderDecision.suspended(.covered))
        #expect(decide { c, _, d in c.suspendsWhenCovered = false; d.covered = true } == balanced)
    }

    @Test func capsNeverRaiseTheFrameRate() {
        guard case .running(let low) = decide({ c, _, _ in c.frameCap = 15 }),
              case .running(let high) = decide({ c, _, _ in c.frameCap = 60 })
        else { return #expect(Bool(false)) }
        #expect(low.fps == 15)
        #expect(high.fps == 30)
    }
}

struct CoverageTests {
    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    @Test func tiledWindowsCountTogether() {
        let left = CGRect(x: 0, y: 0, width: 958, height: 1080), right = CGRect(x: 962, y: 0, width: 958, height: 1080)
        #expect(Coverage.isCovered(screen, by: [left, right]))
        #expect(!Coverage.isCovered(screen, by: [left]))
        #expect(!Coverage.isCovered(screen, by: []))
    }

    @Test func otherDisplaysDoNotCount() {
        #expect(!Coverage.isCovered(screen, by: [screen.offsetBy(dx: 1920, dy: 0)]))
    }
}

struct ConfigTests {
    @Test func choosingOneDisplayKeepsTheOthers() {
        var config = Config()
        config.shared = Assignment(wallpaperID: "a")
        config.assign(Assignment(wallpaperID: "b"), to: "two", connected: ["one", "two"])
        #expect(config.assignment(for: "one")?.wallpaperID == "a")
        #expect(config.assignment(for: "two")?.wallpaperID == "b")
        config.assign(Assignment(wallpaperID: "c"), to: nil, connected: ["one", "two"])
        #expect(config.assignedIDs == ["c"])
    }

    @Test func readsFilesFromOtherVersions() throws {
        let old = #"{"profile":"eco","somethingFromTheFuture":1}"#
        let config = try JSONDecoder().decode(Config.self, from: Data(old.utf8))
        #expect(config.profile == .eco)
        #expect(config.cacheLimitMB == 2048)
        #expect(try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config)) == config)
    }

    @Test func nextPrefersFavoritesAndWraps() {
        var library = Library()
        library.items = ["a", "b", "c"].map { Wallpaper(id: $0, name: $0, kind: .still, source: .builtin($0), format: "") }
        #expect(library.next(after: "c", catalog: [])?.id == "a")
        library.favorites = ["a", "c"]
        #expect(library.next(after: "a", catalog: [])?.id == "c")
        #expect(Library().next(after: nil, catalog: []) == nil)
    }
}

struct StoreTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    @Test func concurrentChangesAreAllKept() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = JSONStore(folder.appending(path: "numbers.json"), fallback: [Int]())
        try await withThrowingTaskGroup(of: Void.self) { group in
            for number in 0..<40 { group.addTask { try store.mutate { $0.append(number) } } }
            try await group.waitForAll()
        }
        #expect(store.load().sorted() == Array(0..<40))
    }

    @Test func unreadableFilesAreSetAside() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "config.json")
        try Data("not json".utf8).write(to: url)
        try JSONStore(url, fallback: [1]).mutate { $0.append(2) }
        let saved: [Int] = JSONStore(url, fallback: []).load()
        #expect(saved == [1, 2])
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(names.contains { $0.contains("damaged") })
    }
}

struct ImportTests {
    private func temporary() throws -> URL {
        let url = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func picture(_ url: URL) throws {
        let context = CGContext(data: nil, width: 64, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        try Importer.writeHEIC(#require(context?.makeImage()), to: url)
    }

    @Test func recognisesSequences() {
        #expect(Importer.isSequence((1...12).map { "frame_\($0).png" }))
        #expect(!Importer.isSequence((1...5).map { "frame_\($0).png" }))
        #expect(!Importer.isSequence(["beach.jpg", "city.jpg", "a.png", "b.png", "c.png", "d.png", "e.png", "f.png"]))
    }

    @Test func importsWhatIsInAFolder() async throws {
        let folder = try temporary()
        defer { try? FileManager.default.removeItem(at: folder) }
        try picture(folder.appending(path: "still.heic"))
        try Data("text".utf8).write(to: folder.appending(path: "notes.txt"))
        let page = folder.appending(path: "page")
        try FileManager.default.createDirectory(at: page, withIntermediateDirectories: true)
        try Data("<p>".utf8).write(to: page.appending(path: "index.html"))

        let result = await Importer.wallpapers(at: [folder])
        #expect(Set(result.found.map(\.kind)) == [.still, .web])
        #expect(result.problems.isEmpty)
        #expect(result.found.first { $0.kind == .still }?.pixelWidth == 64)
        #expect(await Importer.wallpapers(at: [folder.appending(path: "notes.txt")]).problems.count == 1)
    }

    @Test func followsAFileThatMoved() async throws {
        let folder = try temporary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let old = folder.appending(path: "old.heic"), new = folder.appending(path: "new.heic")
        try picture(old)
        let item = try #require(await Importer.wallpapers(at: [old]).found.first)
        try FileManager.default.moveItem(at: old, to: new)
        #expect(item.contentURL()?.lastPathComponent == "new.heic")
        try FileManager.default.removeItem(at: new)
        #expect(item.contentURL() == nil)
    }

    @Test func packagesCannotPointOutside() throws {
        let folder = try temporary()
        defer { try? FileManager.default.removeItem(at: folder) }
        let manifest = #"{"name":"x","kind":"web","entry":"../../../../etc/hosts","network":true}"#
        try Data(manifest.utf8).write(to: folder.appending(path: "manifest.json"))
        #expect(throws: ImportError.self) { try Manifest.read(from: folder) }
    }
}

struct LightVariantTests {
    private func video(_ height: Int, _ fps: Double) -> Wallpaper {
        var item = Wallpaper(name: "v", kind: .video, source: .builtin("v"), format: "MOV")
        item.pixelHeight = height
        item.fps = fps
        return item
    }

    @Test func onlyHeavyVideosNeedOne() {
        let url = URL(filePath: "/tmp/v.mov"), balanced = ResourcePolicy.budget(for: .balanced)
        #expect(LightVariant(video(1080, 29.97), source: url, budget: balanced) == nil)
        #expect(LightVariant(video(2160, 60), source: url, budget: ResourcePolicy.budget(for: .performance)) == nil)
        let light = LightVariant(video(2160, 60), source: url, budget: balanced)
        #expect(light?.height == 1440)
        #expect(light?.fps == 30)
        #expect(LightVariant(video(1080, 60), source: url, budget: balanced)?.height == 1080)
    }
}
