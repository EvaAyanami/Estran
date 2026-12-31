import Foundation

public enum SuspendReason: String, Codable, Sendable {
    case paused, asleep, locked, battery, fullScreen, hidden, covered
}

/// What a renderer may spend.
public struct RenderBudget: Codable, Equatable, Sendable {
    public var fps: Int
    /// Fraction of the display's native pixels drawn by the Metal engine.
    public var scale: Double
    /// Tallest video decoded, nil for the original file.
    public var maxVideoHeight: Int?

    public init(fps: Int, scale: Double, maxVideoHeight: Int?) {
        self.fps = fps
        self.scale = scale
        self.maxVideoHeight = maxVideoHeight
    }
}

public enum RenderDecision: Codable, Equatable, Sendable {
    case suspended(SuspendReason)
    case running(RenderBudget)
}

/// Facts about the whole Mac.
public struct SystemConditions: Equatable, Sendable {
    public var asleep = false
    public var locked = false
    public var onBattery = false
    public var lowPowerMode = false
    public var hot = false
    public var fullScreenSomewhere = false
    public init() {}
}

/// Facts about one display.
public struct DisplayConditions: Equatable, Sendable {
    public var visible = true
    public var covered = false
    public init(visible: Bool = true, covered: Bool = false) {
        self.visible = visible
        self.covered = covered
    }
}

/// Decides what each display may draw. Pure, so every row of the table is tested.
public enum ResourcePolicy {
    public static func budget(for profile: Profile) -> RenderBudget {
        switch profile {
        case .eco: RenderBudget(fps: 20, scale: 0.5, maxVideoHeight: 1080)
        case .balanced: RenderBudget(fps: 30, scale: 0.75, maxVideoHeight: 1440)
        case .performance: RenderBudget(fps: 60, scale: 1, maxVideoHeight: nil)
        }
    }

    public static func activeProfile(_ config: Config, _ system: SystemConditions) -> Profile {
        guard config.managesPower else { return config.profile }
        let saving = system.lowPowerMode || system.hot || (system.onBattery && config.battery == .economy)
        return saving ? .eco : config.profile
    }

    public static func decide(
        _ config: Config, system: SystemConditions, display: DisplayConditions
    ) -> RenderDecision {
        if system.asleep { return .suspended(.asleep) }
        if system.locked { return .suspended(.locked) }
        if config.isPaused { return .suspended(.paused) }
        if config.managesPower, system.onBattery, config.battery == .suspend { return .suspended(.battery) }
        if system.fullScreenSomewhere, config.fullScreen == .allDisplays { return .suspended(.fullScreen) }
        if !display.visible { return .suspended(.hidden) }
        if display.covered, config.suspendsWhenCovered { return .suspended(.covered) }

        var budget = budget(for: activeProfile(config, system))
        if let cap = config.frameCap { budget.fps = min(budget.fps, cap) }
        switch config.quality {
        case .automatic: break
        case .reduced: budget.scale = 0.5; budget.maxVideoHeight = min(budget.maxVideoHeight ?? 1080, 1080)
        case .full: budget.scale = 1; budget.maxVideoHeight = nil
        }
        return .running(budget)
    }
}

public struct WindowShape: Sendable {
    public var frame: CGRect
    public init(frame: CGRect) { self.frame = frame }
}

public enum Coverage {
    /// Samples a grid rather than computing exact unions: tiled windows count together,
    /// and a few pixels of gap between them do not matter.
    public static func isCovered(_ area: CGRect, by windows: [CGRect], threshold: Double = 0.97) -> Bool {
        let relevant = windows.filter { $0.intersects(area) }
        guard !relevant.isEmpty, area.width > 0, area.height > 0 else { return false }
        let columns = 40, rows = 25
        var hits = 0
        for row in 0..<rows {
            for column in 0..<columns {
                let point = CGPoint(
                    x: area.minX + (Double(column) + 0.5) / Double(columns) * area.width,
                    y: area.minY + (Double(row) + 0.5) / Double(rows) * area.height
                )
                if relevant.contains(where: { $0.contains(point) }) { hits += 1 }
            }
        }
        return Double(hits) >= threshold * Double(columns * rows)
    }
}
