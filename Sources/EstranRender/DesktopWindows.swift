import AppKit
import EstranCore

/// Reads window frames from the window server. Bounds need no permission, unlike titles and contents.
@MainActor
public enum DesktopWindows {
    /// Opaque application windows on screen, in Core Graphics coordinates (origin at the top left).
    public static func frames() -> [CGRect] {
        list().filter { $0.layer == 0 && $0.alpha > 0.95 }.map(\.frame)
    }

    public static func desktopIsFrontmost(at point: NSPoint) -> Bool {
        guard let main = NSScreen.screens.first else { return false }
        let flipped = CGPoint(x: point.x, y: main.frame.maxY - point.y)
        let icons = Int(CGWindowLevelForKey(.desktopIconWindow))
        return list().first { $0.frame.contains(flipped) && $0.alpha > 0 }.map { $0.layer <= icons } ?? true
    }

    private static func list() -> [(frame: CGRect, layer: Int, alpha: Double)] {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[CFString: Any]] ?? []
        return windows.compactMap { window in
            guard let layer = window[kCGWindowLayer] as? Int,
                  let bounds = window[kCGWindowBounds] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds)
            else { return nil }
            return (frame, layer, window[kCGWindowAlpha] as? Double ?? 1)
        }
    }
}
