import Foundation

public enum Profile: String, Codable, CaseIterable, Sendable { case eco, balanced, performance }
public enum BatteryBehavior: String, Codable, CaseIterable, Sendable { case same, economy, suspend }
public enum FullScreenBehavior: String, Codable, CaseIterable, Sendable { case thatDisplay, allDisplays }
public enum Quality: String, Codable, CaseIterable, Sendable { case automatic, reduced, full }
public enum Fit: String, Codable, CaseIterable, Sendable { case fill, fit, stretch }

public enum HotKeyAction: String, Codable, CaseIterable, Sendable { case togglePause, next, openLibrary }

public struct HotKey: Codable, Hashable, Sendable {
    public var keyCode: UInt32
    /// Carbon modifier mask, the form RegisterEventHotKey takes.
    public var modifiers: UInt32
    public var label: String

    public init(keyCode: UInt32, modifiers: UInt32, label: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.label = label
    }

    /// Control, Option and Command with P, N and L, keyed by action.
    public static let defaults: [String: HotKey] = [
        HotKeyAction.togglePause.rawValue: HotKey(keyCode: 35, modifiers: 0x1900, label: "⌃⌥⌘P"),
        HotKeyAction.next.rawValue: HotKey(keyCode: 45, modifiers: 0x1900, label: "⌃⌥⌘N"),
        HotKeyAction.openLibrary.rawValue: HotKey(keyCode: 37, modifiers: 0x1900, label: "⌃⌥⌘L"),
    ]
}

public struct Assignment: Codable, Hashable, Sendable {
    public var wallpaperID: String
    public var fit: Fit

    public init(wallpaperID: String, fit: Fit = .fill) {
        self.wallpaperID = wallpaperID
        self.fit = fit
    }
}

public struct Config: Codable, Equatable, Sendable {
    public var hasFinishedSetup = false
    public var sameOnAllDisplays = true
    public var shared: Assignment?
    public var perDisplay: [String: Assignment] = [:]
    /// Desktop picture found before Estran set its own, by display.
    public var originalPictures: [String: String] = [:]

    public var isPaused = false
    public var profile = Profile.balanced
    public var managesPower = true
    public var battery = BatteryBehavior.economy
    public var fullScreen = FullScreenBehavior.thatDisplay
    public var suspendsWhenCovered = true
    public var frameCap: Int?
    public var quality = Quality.automatic
    public var playsAudio = false
    public var volume = 0.5
    public var makesLightVariants = true
    public var cacheLimitMB = 2048
    public var launchesAtLogin = false
    public var hotKeys = HotKey.defaults

    public init() {}

    /// Missing keys keep their default, so a file written by another version still loads.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ value: inout T) throws {
            if let found = try c.decodeIfPresent(T.self, forKey: key) { value = found }
        }
        try read(.hasFinishedSetup, &hasFinishedSetup)
        try read(.sameOnAllDisplays, &sameOnAllDisplays)
        shared = try c.decodeIfPresent(Assignment.self, forKey: .shared)
        try read(.perDisplay, &perDisplay)
        try read(.originalPictures, &originalPictures)
        try read(.isPaused, &isPaused)
        try read(.profile, &profile)
        try read(.managesPower, &managesPower)
        try read(.battery, &battery)
        try read(.fullScreen, &fullScreen)
        try read(.suspendsWhenCovered, &suspendsWhenCovered)
        frameCap = try c.decodeIfPresent(Int.self, forKey: .frameCap)
        try read(.quality, &quality)
        try read(.playsAudio, &playsAudio)
        try read(.volume, &volume)
        try read(.makesLightVariants, &makesLightVariants)
        try read(.cacheLimitMB, &cacheLimitMB)
        try read(.launchesAtLogin, &launchesAtLogin)
        try read(.hotKeys, &hotKeys)
    }

    public func assignment(for display: String) -> Assignment? {
        sameOnAllDisplays ? shared : perDisplay[display]
    }

    /// `display` nil targets every connected display.
    public mutating func assign(_ assignment: Assignment?, to display: String?, connected: [String]) {
        if sameOnAllDisplays, let display, connected.count > 1 {
            // Choosing one display breaks the link; the others keep what they were showing.
            for other in connected where other != display { perDisplay[other] = shared }
            sameOnAllDisplays = false
        }
        if sameOnAllDisplays { shared = assignment }
        for target in display.map({ [$0] }) ?? connected { perDisplay[target] = assignment }
    }

    public var assignedIDs: Set<String> {
        Set((sameOnAllDisplays ? [shared].compactMap(\.self) : Array(perDisplay.values)).map(\.wallpaperID))
    }
}

public struct Library: Codable, Equatable, Sendable {
    public var items: [Wallpaper] = []
    public var favorites: Set<String> = []
    public var lastUsed: [String: Date] = [:]

    public init() {}

    public func wallpaper(_ id: String, catalog: [Wallpaper]) -> Wallpaper? {
        items.first { $0.id == id } ?? catalog.first { $0.id == id }
    }

    /// Favorites when there are at least two, otherwise everything.
    public func next(after current: String?, catalog: [Wallpaper]) -> Wallpaper? {
        let all = items + catalog
        let favored = all.filter { favorites.contains($0.id) }
        let pool = favored.count > 1 ? favored : all
        guard let index = pool.firstIndex(where: { $0.id == current }) else { return pool.first }
        return pool[(index + 1) % pool.count]
    }
}
