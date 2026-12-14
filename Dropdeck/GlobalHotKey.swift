import AppKit
import Carbon.HIToolbox

/// A key plus Carbon modifier flags.
struct KeyCombo: Equatable {
    var keyCode: UInt32
    var modifiers: UInt32

    /// ⌃⌥D opens and closes the panel.
    static let openPanel = KeyCombo(keyCode: UInt32(kVK_ANSI_D), modifiers: UInt32(controlKey | optionKey))

    var displayString: String {
        var result = ""
        if modifiers & UInt32(controlKey) != 0 { result += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { result += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { result += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { result += "⌘" }
        return result + keyName
    }

    private var keyName: String {
        switch Int(keyCode) {
        case kVK_Space: "Space"
        case kVK_ANSI_D: "D"
        default: "#\(keyCode)"
        }
    }
}

/// A system-wide hotkey via Carbon's `RegisterEventHotKey`. It needs no
/// Accessibility permission and works whether or not the app is active.
final class GlobalHotKey {
    private let action: () -> Void
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?

    init?(combo: KeyCombo, action: @escaping () -> Void) {
        self.action = action

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData in
                guard let userData else { return OSStatus(eventNotHandledErr) }
                let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(userData).takeUnretainedValue()
                // Carbon delivers hot key events on the main thread.
                MainActor.assumeIsolated { hotKey.action() }
                return noErr
            },
            1, &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &handlerRef
        )
        guard installStatus == noErr else { return nil }

        let id = EventHotKeyID(signature: OSType(0x4444_4B31) /* 'DDK1' */, id: 1)
        let registerStatus = RegisterEventHotKey(combo.keyCode, combo.modifiers, id,
                                                 GetApplicationEventTarget(), 0, &hotKeyRef)
        guard registerStatus == noErr else {
            NSLog("Dropdeck: could not register hotkey \(combo.displayString) (\(registerStatus))")
            RemoveEventHandler(handlerRef)
            return nil
        }
    }

    func invalidate() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
        hotKeyRef = nil
        handlerRef = nil
    }
}
