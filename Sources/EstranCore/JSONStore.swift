import Foundation

/// A JSON file shared by the engine and the window app. Changes happen under a file lock
/// on the latest contents, so one process never overwrites what the other just saved.
public struct JSONStore<Value: Codable & Sendable>: Sendable {
    let url: URL
    let fallback: Value

    public init(_ url: URL, fallback: Value) {
        self.url = url
        self.fallback = fallback
    }

    public func load() -> Value {
        (try? read()) ?? fallback
    }

    private func read() throws -> Value? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(Value.self, from: Data(contentsOf: url))
    }

    @discardableResult
    public func mutate(_ change: (inout Value) -> Void) throws -> Value {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let lock = open(url.path + ".lock", O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard lock >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        defer { close(lock) }
        guard flock(lock, LOCK_EX) == 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }

        var value = fallback
        do {
            value = try read() ?? fallback
        } catch is DecodingError {
            // Keep the unreadable file so nothing is lost.
            let aside = url.appendingPathExtension("damaged-\(Int(Date.now.timeIntervalSince1970))")
            try FileManager.default.moveItem(at: url, to: aside)
        }
        change(&value)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(value).write(to: url, options: .atomic)
        return value
    }
}

public enum Stores {
    public static let config = JSONStore(Paths.support.appending(path: "config.json"), fallback: Config())
    public static let library = JSONStore(Paths.support.appending(path: "library.json"), fallback: Library())
}
