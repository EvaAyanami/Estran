import EstranCore
import SwiftUI

extension Color {
    /// Deep water on light backgrounds, shallow water on dark ones.
    static let tide = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.42, green: 0.74, blue: 0.72, alpha: 1)
            : NSColor(srgbRed: 0.07, green: 0.40, blue: 0.44, alpha: 1)
    })
    static let sand = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.85, green: 0.74, blue: 0.58, alpha: 1)
            : NSColor(srgbRed: 0.60, green: 0.44, blue: 0.24, alpha: 1)
    })
}

/// The app's one signature: a waterline that swells while a wallpaper runs and lies flat when it is stopped.
struct Waterline: Shape {
    var swell: Double
    var animatableData: Double {
        get { swell }
        set { swell = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for step in 0...80 {
            let x = Double(step) / 80
            let y = rect.midY + sin(x * .pi * 5) * rect.height * 0.42 * swell
            let point = CGPoint(x: rect.minX + x * rect.width, y: y)
            step == 0 ? path.move(to: point) : path.addLine(to: point)
        }
        return path
    }
}

struct StateLabel: View {
    let display: DisplayStatus?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isRunning: Bool {
        if case .running = display?.decision { true } else { false }
    }

    var body: some View {
        HStack(spacing: 8) {
            Waterline(swell: isRunning ? 1 : 0)
                .stroke(isRunning ? Color.tide : .secondary, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .frame(width: 32, height: 12)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: isRunning)
                .accessibilityHidden(true)
            Text(text)
                .foregroundStyle(display?.problem == nil ? Color.secondary : .red)
                .monospacedDigit()
        }
    }

    private var text: String {
        guard let display else { return String(localized: "Starting the engine") }
        if let problem = display.problem { return problem }
        guard display.wallpaperID != nil else { return String(localized: "No wallpaper") }
        switch display.decision {
        case nil: return String(localized: "Drawn by macOS, the engine is idle")
        case .running(let budget): return String(localized: "Running, up to \(budget.fps) fps")
        case .suspended(let reason): return reason.text
        }
    }
}

extension SuspendReason {
    var text: String {
        switch self {
        case .paused: String(localized: "Paused")
        case .asleep: String(localized: "Stopped while the display sleeps")
        case .locked: String(localized: "Stopped while the Mac is locked")
        case .battery: String(localized: "Stopped on battery")
        case .fullScreen: String(localized: "Stopped, an app is full screen")
        case .hidden, .covered: String(localized: "Stopped, windows cover the desktop")
        }
    }
}

extension Page {
    var title: LocalizedStringKey {
        switch self {
        case .home: "Home"
        case .library: "Library"
        case .discover: "Discover"
        case .displays: "Displays"
        case .settings: "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .home: "house"
        case .library: "square.grid.2x2"
        case .discover: "safari"
        case .displays: "display"
        case .settings: "gearshape"
        }
    }
}

extension WallpaperKind {
    var title: String {
        switch self {
        case .still: String(localized: "Picture")
        case .video: String(localized: "Video")
        case .animated: String(localized: "Animation")
        case .web: String(localized: "Web")
        case .generative: String(localized: "Generative")
        }
    }
}

extension WallpaperCategory {
    var title: String {
        switch self {
        case .minimal: String(localized: "Minimal")
        case .abstract: String(localized: "Abstract")
        case .nature: String(localized: "Nature")
        case .technology: String(localized: "Technology")
        case .other: String(localized: "Unsorted")
        }
    }
}

extension Fit {
    var title: LocalizedStringKey {
        switch self {
        case .fill: "Fill"
        case .fit: "Fit"
        case .stretch: "Stretch"
        }
    }
}

extension Wallpaper {
    /// One quiet line: kind, size, frame rate.
    var summary: String {
        var parts = [kind.title]
        if let pixelWidth, let pixelHeight { parts.append("\(pixelWidth) × \(pixelHeight)") }
        if let fps, kind == .video || kind == .animated {
            parts.append(String(localized: "\(Int(fps.rounded())) fps"))
        }
        if interactive, pixelWidth == nil { parts.append(String(localized: "Follows the pointer")) }
        return parts.joined(separator: " · ")
    }
}
