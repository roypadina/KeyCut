@preconcurrency import Carbon
import Foundation
import KeyCutCore

/// KeyCut's global hotkeys (open the quick list, open the Shortcuts window), Carbon hot keys like Roy's other apps.
/// Each has an id; one event handler routes a press to the matching action.
final class GlobalShortcutManager: @unchecked Sendable {
    nonisolated(unsafe) static weak var activeManager: GlobalShortcutManager?

    private var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    private var eventHandler: EventHandlerRef?
    private let handler: @MainActor (UInt32) -> Void

    init(handler: @escaping @MainActor (UInt32) -> Void) {
        self.handler = handler
        Self.activeManager = self
        installHandler()
    }

    deinit {
        hotKeyRefs.values.forEach { UnregisterEventHotKey($0) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
    }

    /// Registers `combo` under `id` (nil = none). False when macOS refused it (usually: another app already owns it).
    @discardableResult
    func set(_ combo: KeyCombo?, id: UInt32 = 1) -> Bool {
        if let ref = hotKeyRefs.removeValue(forKey: id) { UnregisterEventHotKey(ref) }
        guard let combo else { return true }
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(combo.keyCode), Self.carbonModifiers(combo.modifiers),
                                         EventHotKeyID(signature: 0x4B435554, id: id),  // 'KCUT'
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        hotKeyRefs[id] = ref
        return true
    }

    private func installHandler() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { _, event, _ in
            var hotKeyID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            let id = hotKeyID.id
            Task { @MainActor in GlobalShortcutManager.activeManager?.handler(id) }
            return noErr
        }
        InstallEventHandler(GetApplicationEventTarget(), callback, 1, &eventType, nil, &eventHandler)
    }

    static func carbonModifiers(_ modifiers: KeyCombo.Modifiers) -> UInt32 {
        var value: UInt32 = 0
        if modifiers.contains(.command) { value |= UInt32(cmdKey) }
        if modifiers.contains(.option) { value |= UInt32(optionKey) }
        if modifiers.contains(.control) { value |= UInt32(controlKey) }
        if modifiers.contains(.shift) { value |= UInt32(shiftKey) }
        return value
    }
}
