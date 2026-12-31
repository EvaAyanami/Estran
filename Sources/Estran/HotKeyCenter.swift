import Carbon.HIToolbox
import EstranCore
import Foundation

/// System-wide shortcuts through RegisterEventHotKey: no permission, no event tap.
@MainActor
final class HotKeyCenter {
    var onPress: ((HotKeyAction) -> Void)?
    private var registered: [EventHotKeyRef] = []
    private var current: [String: HotKey] = [:]
    private var handler: EventHandlerRef?

    func register(_ keys: [String: HotKey]) {
        guard keys != current else { return }
        current = keys
        registered.forEach { UnregisterEventHotKey($0) }
        registered = []
        installHandler()
        for (index, action) in HotKeyAction.allCases.enumerated() {
            guard let key = keys[action.rawValue] else { continue }
            var reference: EventHotKeyRef?
            let id = EventHotKeyID(signature: 0x4553_5452, id: UInt32(index))
            RegisterEventHotKey(key.keyCode, key.modifiers, id, GetApplicationEventTarget(), 0, &reference)
            if let reference { registered.append(reference) }
        }
    }

    private func installHandler() {
        guard handler == nil else { return }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            var id = EventHotKeyID()
            GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &id
            )
            guard let context, HotKeyAction.allCases.indices.contains(Int(id.id)) else { return OSStatus(eventNotHandledErr) }
            let center = Unmanaged<HotKeyCenter>.fromOpaque(context).takeUnretainedValue()
            let action = HotKeyAction.allCases[Int(id.id)]
            MainActor.assumeIsolated { center.onPress?(action) }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
}
