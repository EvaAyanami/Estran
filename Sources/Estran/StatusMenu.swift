import AppKit
import EstranCore

@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    private let engine: Engine
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let pause = NSMenuItem()

    init(engine: Engine) {
        self.engine = engine
        super.init()
        let image = Bundle.main.url(forResource: "MenuBar", withExtension: "svg").flatMap(NSImage.init(contentsOf:))
        image?.isTemplate = true
        image?.size = NSSize(width: 18, height: 18)
        item.button?.image = image
        item.button?.setAccessibilityLabel("Estran")

        let menu = NSMenu()
        menu.delegate = self
        pause.target = self
        pause.action = #selector(togglePause)
        menu.addItem(entry(String(localized: "Open Estran"), #selector(open)))
        menu.addItem(.separator())
        menu.addItem(pause)
        menu.addItem(entry(String(localized: "Next wallpaper"), #selector(next)))
        menu.addItem(.separator())
        menu.addItem(entry(String(localized: "Quit and stop wallpapers"), #selector(quit)))
        item.menu = menu
    }

    private func entry(_ title: String, _ action: Selector) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
        entry.target = self
        return entry
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        pause.title = engine.config.isPaused ? String(localized: "Resume wallpapers") : String(localized: "Pause wallpapers")
    }

    @objc private func open() { Studio.open() }
    @objc private func togglePause() { engine.togglePause() }
    @objc private func next() { engine.next() }
    @objc private func quit() { NSApp.terminate(nil) }
}
