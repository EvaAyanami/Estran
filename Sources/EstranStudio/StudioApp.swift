import AppKit
import EstranCore
import SwiftUI

@main
struct StudioApp: App {
    @NSApplicationDelegateAdaptor private var delegate: StudioDelegate
    @State private var model = AppModel.shared

    var body: some Scene {
        Window("Estran", id: "main") {
            RootView()
                .environment(model)
                .tint(.tide)
                .frame(minWidth: 820, minHeight: 560)
        }
        .defaultSize(width: 1120, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Import…") { model.chooseFiles() }.keyboardShortcut("o")
            }
            CommandGroup(before: .toolbar) {
                ForEach(Array(Page.allCases.enumerated()), id: \.element) { index, page in
                    Button(page.title) { model.page = page }
                        .keyboardShortcut(KeyEquivalent(Character(String(index + 1))))
                }
                Divider()
            }
            CommandGroup(after: .appTermination) {
                Button("Quit and Stop Wallpapers") {
                    Link.post(.quit)
                    NSApp.terminate(nil)
                }
                .keyboardShortcut("q", modifiers: [.command, .option])
            }
        }
    }
}

/// The process ends with its window, unless a light copy is still being written.
@MainActor
final class StudioDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppModel.shared.start()
    }

    /// Files opened from the Finder or dropped on the Dock icon.
    func application(_ application: NSApplication, open urls: [URL]) {
        AppModel.shared.importFiles(urls)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        AppModel.shared.lightJob == nil
    }
}
