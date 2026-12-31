// Runs the built app against a throwaway library and measures it.
//   swift run -c release EstranBench build/Estran.app [--seconds 5] [--only name,name]
//   swift run -c release EstranBench shaders Resources/Wallpapers
import AppKit
import EstranCore
import EstranRender

setvbuf(stdout, nil, _IOLBF, 0)
var arguments = Array(CommandLine.arguments.dropFirst())
@MainActor func option(_ name: String) -> String? {
    guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else { return nil }
    defer { arguments.removeSubrange(index...(index + 1)) }
    return arguments[index + 1]
}
let seconds = Double(option("--seconds") ?? "") ?? 5
let only = option("--only")?.split(separator: ",").map(String.init)
guard let target = arguments.first else {
    print("usage: EstranBench <Estran.app> | shaders <folder>")
    exit(2)
}

if target == "shaders" {
    let folders = try FileManager.default.contentsOfDirectory(at: URL(filePath: arguments[1]), includingPropertiesForKeys: nil)
    for folder in folders.sorted(by: { $0.path < $1.path }) {
        let shader = folder.appending(path: "shader.metal")
        guard FileManager.default.fileExists(atPath: shader.path) else { continue }
        let hd = try await measureShader(shader, width: 1920, height: 1080) * 1000
        let retina = try await measureShader(shader, width: 3456, height: 2234) * 1000
        print(folder.lastPathComponent.padding(toLength: 22, withPad: " ", startingAt: 0),
              String(format: "%6.2f ms 1920x1080  %6.2f ms 3456x2234", hd, retina))
    }
    exit(0)
}

// Set before anything reads Paths. One folder per selection, so two runs do not share state.
let home = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appending(path: "estran-bench" + (only.map { "-" + $0.joined(separator: "-") } ?? "").replacingOccurrences(of: " ", with: ""))
try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
setenv("ESTRAN_HOME", home.path, 1)
let app = URL(filePath: target).standardizedFileURL
setenv("ESTRAN_WALLPAPERS", app.appending(path: "Contents/Resources/Wallpapers").path, 1)

struct Scenario {
    var name: String
    var wallpaper: Wallpaper?
    var profile = Profile.balanced
    var pausesAfterStart = false
}

func media(_ name: String, _ make: (URL) async throws -> Void) async throws -> Wallpaper {
    let url = home.appending(path: name)
    if !FileManager.default.fileExists(atPath: url.path) { try await make(url) }
    guard let item = await Importer.wallpapers(at: [url]).found.first else { throw ImportError.unreadable(name) }
    return item
}

async let hd = media("1080p30.mov") { try await TestMedia.video($0, width: 1920, height: 1080, fps: 30, seconds: 6, codec: .h264) }
async let uhd = media("2160p60.mov") { try await TestMedia.video($0, width: 3840, height: 2160, fps: 60, seconds: 6, codec: .hevc) }
async let gif = media("animation.gif") { try TestMedia.gif($0, width: 960, height: 540, frames: 40) }
let catalog = Catalog.load()
func builtin(_ id: String) -> Wallpaper? { catalog.first { $0.id == "builtin.\(id).estran" } }

let fourK = try await uhd
if let url = fourK.contentURL(), let light = LightVariant(fourK, source: url, budget: ResourcePolicy.budget(for: .balanced)), !light.exists {
    try await light.make { _ in }
}

var scenarios = [
    Scenario(name: "no wallpaper", wallpaper: nil),
    Scenario(name: "metal light", wallpaper: builtin("derive")),
    Scenario(name: "metal heavy", wallpaper: builtin("encre")),
    Scenario(name: "video 1080p30", wallpaper: try await hd),
    Scenario(name: "video 4K60 light copy", wallpaper: fourK),
    Scenario(name: "video 4K60 original", wallpaper: fourK, profile: .performance),
    Scenario(name: "gif 960x540", wallpaper: try await gif),
    Scenario(name: "web canvas", wallpaper: builtin("courants")),
    Scenario(name: "metal, stopped 32 s", wallpaper: builtin("encre"), pausesAfterStart: true),
    Scenario(name: "video, stopped 32 s", wallpaper: try await hd, pausesAfterStart: true),
]
if let only { scenarios = scenarios.filter { scenario in only.contains { scenario.name.contains($0) } } }

/// Processes macOS starts on behalf of an app, found by comparing before and after.
func helpers() -> Set<pid_t> {
    var pids = [pid_t](repeating: 0, count: 8192)
    let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
    return Set(pids.prefix(max(count, 0)).filter { pid in
        var name = [CChar](repeating: 0, count: 256)
        proc_name(pid, &name, 256)
        let text = String(decoding: name.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
        return text.hasPrefix("com.apple.WebKit") || text.hasPrefix("VTDecoderXPCSer")
    })
}

@MainActor final class Inbox { var status: EngineStatus? }
let inbox = Inbox()
Link.observe(.status) { inbox.status = $0 }

print("scenario                 ready   memory   helpers    cpu   power  wakeups   gpu(all)  state")
for scenario in scenarios {
    _ = try Stores.library.mutate { library in
        library = Library()
        if let wallpaper = scenario.wallpaper, !wallpaper.isBuiltin { library.items = [wallpaper] }
    }
    _ = try Stores.config.mutate { config in
        config = Config()
        config.profile = scenario.profile
        config.managesPower = false
        config.suspendsWhenCovered = false
        config.hotKeys = [:]
        config.shared = scenario.wallpaper.map { Assignment(wallpaperID: $0.id) }
    }
    inbox.status = nil
    let before = helpers()
    let process = Process()
    process.executableURL = app.appending(path: "Contents/MacOS/Estran")
    process.arguments = ["--background"]
    let launched = Date.now
    try process.run()
    while inbox.status == nil, Date.now.timeIntervalSince(launched) < 10 { try await Task.sleep(for: .milliseconds(10)) }
    let ready = Date.now.timeIntervalSince(launched)

    try await Task.sleep(for: .seconds(3))
    if scenario.pausesAfterStart {
        _ = try Stores.config.mutate { $0.isPaused = true }
        Link.post(.configChanged)
        try await Task.sleep(for: .seconds(32))
    }
    guard let start = ProcessUsage(pid: process.processIdentifier) else {
        print(scenario.name, "the engine stopped")
        continue
    }
    var gpu: [Double] = []
    let sampling = Date.now
    while Date.now.timeIntervalSince(sampling) < seconds {
        try await Task.sleep(for: .milliseconds(500))
        if let value = systemGPUPercent() { gpu.append(value) }
    }
    guard let end = ProcessUsage(pid: process.processIdentifier) else { continue }
    let extra = helpers().subtracting(before).compactMap { ProcessUsage(pid: $0)?.footprintMB }.reduce(0, +)
    let state = switch inbox.status?.displays.first?.decision {
    case .running(let budget): "running \(budget.fps) fps"
    case .suspended(let reason): "stopped (\(reason.rawValue))"
    case nil: "idle"
    }
    print(
        scenario.name.padding(toLength: 22, withPad: " ", startingAt: 0),
        String(
            format: "%6.2f s %5.1f MB %6.1f MB %5.1f %% %4.0f mW %6.1f/s %7.0f %%  ",
            ready, end.footprintMB, extra, end.cpuPercent(since: start), end.milliwatts(since: start),
            Double(end.wakeups - start.wakeups) / end.at.timeIntervalSince(start.at), gpu.reduce(0, +) / Double(max(gpu.count, 1))
        ) + state + (inbox.status?.displays.first?.problem.map { " " + $0 } ?? "")
    )
    process.terminate()
    process.waitUntilExit()
}
