import Foundation

public enum Paths {
    public static let engineID = "app.estran.Estran"
    public static let studioID = "app.estran.Estran.Studio"

    /// ESTRAN_HOME isolates tests and benchmarks from the real library.
    private static let override = ProcessInfo.processInfo.environment["ESTRAN_HOME"].map { URL(filePath: $0) }

    public static let support = override ?? .applicationSupportDirectory.appending(path: "Estran")
    public static let cache = override?.appending(path: "Cache") ?? .cachesDirectory.appending(path: engineID)
    public static let thumbnails = cache.appending(path: "Thumbnails")
    public static let lightVariants = cache.appending(path: "Light")

    /// Estran.app, whether called from the engine or from the helper nested in Contents/Helpers.
    public static let mainApp: URL = {
        let bundle = Bundle.main.bundleURL
        let parent = bundle.deletingLastPathComponent()
        guard parent.lastPathComponent == "Helpers" else { return bundle }
        return parent.deletingLastPathComponent().deletingLastPathComponent()
    }()

    public static let studioApp = mainApp.appending(path: "Contents/Helpers/Estran.app")

    /// Passed on when one process opens the other, so an isolated copy stays isolated.
    public static let launchEnvironment = ProcessInfo.processInfo.environment.filter { $0.key.hasPrefix("ESTRAN_") }

    public static func thumbnail(for id: String) -> URL {
        thumbnails.appending(path: id + ".heic")
    }
}
