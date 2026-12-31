import AppKit
import EstranCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let engine = Engine()
    private var menu: StatusMenu?

    func applicationDidFinishLaunching(_ notification: Notification) {
        menu = StatusMenu(engine: engine)
        engine.start()

        let event = NSAppleEventManager.shared().currentAppleEvent
        let openedAtLogin = event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if !openedAtLogin, !CommandLine.arguments.contains("--background") { Studio.open() }
    }

    /// Opening Estran again from the Finder or the Dock brings up its window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        Studio.open()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        engine.stop()
    }
}

/// The window app. It is a separate process so that SwiftUI's memory goes away with the window.
@MainActor
enum Studio {
    static func open() {
        let options = NSWorkspace.OpenConfiguration()
        options.environment = Paths.launchEnvironment
        NSWorkspace.shared.openApplication(at: Paths.studioApp, configuration: options) { _, error in
            if let error { NSLog("Estran could not open its window: %@", error.localizedDescription) }
        }
    }
}
