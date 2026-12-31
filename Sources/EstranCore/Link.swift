import Foundation

public struct DisplayStatus: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var width: Int
    public var height: Int
    public var wallpaperID: String?
    /// nil when macOS draws the wallpaper itself and the engine has nothing to run.
    public var decision: RenderDecision?
    public var problem: String?

    public init(id: String, name: String, width: Int, height: Int, wallpaperID: String?, decision: RenderDecision?, problem: String?) {
        self.id = id
        self.name = name
        self.width = width
        self.height = height
        self.wallpaperID = wallpaperID
        self.decision = decision
        self.problem = problem
    }
}

public struct EngineStatus: Codable, Equatable, Sendable {
    public var pid: Int32
    public var displays: [DisplayStatus]
    public var loginItemProblem: String?

    public init(pid: Int32, displays: [DisplayStatus], loginItemProblem: String?) {
        self.pid = pid
        self.displays = displays
        self.loginItemProblem = loginItemProblem
    }
}

/// Messages between the engine and the window app. They only say "look again" or describe state;
/// any local process can post one, so none carries a path or a command with arguments.
public enum Link {
    public enum Message: String, Sendable {
        case configChanged, statusRequested, status, quit
    }

    /// Scopes messages to one data folder, so a test instance never talks to the real one.
    private static let scope = Paths.support.path

    private static func name(_ message: Message) -> Notification.Name {
        Notification.Name("app.estran." + message.rawValue)
    }

    public static func post(_ message: Message, status: EngineStatus? = nil) {
        let payload = status
            .flatMap { try? JSONEncoder().encode($0) }
            .map { ["status": String(decoding: $0, as: UTF8.self)] }
        DistributedNotificationCenter.default().postNotificationName(
            name(message), object: scope, userInfo: payload, deliverImmediately: true
        )
    }

    @MainActor
    public static func observe(_ message: Message, _ handler: @escaping @MainActor (EngineStatus?) -> Void) {
        DistributedNotificationCenter.default().addObserver(forName: name(message), object: scope, queue: .main) { note in
            let status = (note.userInfo?["status"] as? String)
                .flatMap { try? JSONDecoder().decode(EngineStatus.self, from: Data($0.utf8)) }
            MainActor.assumeIsolated { handler(status) }
        }
    }
}
