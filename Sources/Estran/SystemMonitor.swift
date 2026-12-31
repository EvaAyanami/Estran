import AppKit
import EstranCore
import EstranRender
import IOKit.ps

/// Turns system notifications into SystemConditions. Nothing is polled.
@MainActor
final class SystemMonitor {
    private(set) var conditions = SystemConditions()
    var onChange: (() -> Void)?
    /// Window positions only matter while something animated is on the desktop.
    var watchesWindows = false { didSet { if oldValue != watchesWindows { updateWindowWatch() } } }

    private var windows: [CGRect] = []
    private var mouseMonitor: Any?
    private var isCheckPending = false
    private var powerSource: CFRunLoopSource?

    func start() {
        let workspace = NSWorkspace.shared.notificationCenter
        on(workspace, NSWorkspace.willSleepNotification) { $0.conditions.asleep = true }
        on(workspace, NSWorkspace.didWakeNotification) { $0.conditions.asleep = false }
        on(workspace, NSWorkspace.screensDidSleepNotification) { $0.conditions.asleep = true }
        on(workspace, NSWorkspace.screensDidWakeNotification) { $0.conditions.asleep = false }
        on(workspace, NSWorkspace.sessionDidResignActiveNotification) { $0.conditions.locked = true }
        on(workspace, NSWorkspace.sessionDidBecomeActiveNotification) { $0.conditions.locked = false }
        // Long-lived names that Apple does not document. Without them, the lock screen still
        // stops rendering because it hides the windows; these only make it immediate.
        let distributed = DistributedNotificationCenter.default()
        on(distributed, .init("com.apple.screenIsLocked")) { $0.conditions.locked = true }
        on(distributed, .init("com.apple.screenIsUnlocked")) { $0.conditions.locked = false }

        on(.default, .NSProcessInfoPowerStateDidChange) { $0.readPower() }
        on(.default, ProcessInfo.thermalStateDidChangeNotification) { $0.readPower() }
        let context = Unmanaged.passUnretained(self).toOpaque()
        powerSource = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<SystemMonitor>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.update { $0.readPower() } }
        }, context)?.takeRetainedValue()
        if let powerSource { CFRunLoopAddSource(CFRunLoopGetMain(), powerSource, .defaultMode) }
        readPower()

        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
                     NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.windowsMayHaveChanged() }
            }
        }
    }

    private func on(_ center: NotificationCenter, _ name: Notification.Name, _ change: @escaping @MainActor (SystemMonitor) -> Void) {
        center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.update(change) }
        }
    }

    private func update(_ change: (SystemMonitor) -> Void) {
        let before = conditions
        change(self)
        if conditions != before { onChange?() }
    }

    private func readPower() {
        let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue()
        let source = info.flatMap { IOPSGetProvidingPowerSourceType($0)?.takeUnretainedValue() as String? }
        conditions.onBattery = source == kIOPMBatteryPowerKey
        conditions.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        conditions.hot = [.serious, .critical].contains(ProcessInfo.processInfo.thermalState)
    }

    // MARK: Windows

    private func updateWindowWatch() {
        if watchesWindows {
            // The end of a click is when a window has been moved, zoomed, closed or minimised.
            mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
                MainActor.assumeIsolated { self?.windowsMayHaveChanged() }
            }
            windowsMayHaveChanged()
        } else {
            if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
            mouseMonitor = nil
            windows = []
            conditions.fullScreenSomewhere = false
        }
    }

    /// Checks once, after the window animation, however many events arrive meanwhile.
    func windowsMayHaveChanged() {
        guard watchesWindows, !isCheckPending else { return }
        isCheckPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self else { return }
            isCheckPending = false
            guard watchesWindows else { return }
            windows = DesktopWindows.frames()
            let screens = NSScreen.screens.map { flip($0.frame) }
            conditions.fullScreenSomewhere = windows.contains { screens.contains($0) }
            onChange?()
        }
    }

    func covers(_ area: NSRect) -> Bool {
        Coverage.isCovered(flip(area), by: windows)
    }

    /// AppKit counts from the bottom of the first display, Core Graphics from its top.
    private func flip(_ rect: NSRect) -> CGRect {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        return CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
    }
}
