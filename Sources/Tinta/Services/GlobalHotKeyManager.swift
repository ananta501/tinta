import AppKit
import Carbon

/// Registers system-wide global hotkeys (`⌥⇧4` Snap Area, `⌥⇧5` Snap Window) using Apple's Carbon `RegisterEventHotKey` API.
/// Requires ZERO Accessibility permissions and works from any foreground app on macOS.
@MainActor
final class GlobalHotKeyManager {
    static let shared = GlobalHotKeyManager()

    private let storageKey = "tinta.globalHotKeysEnabled.v1"
    private let signature: OSType = 0x5449_4E54 // 'TINT'
    private var eventHandlerRef: EventHandlerRef?
    private var snapAreaHotKeyRef: EventHotKeyRef?
    private var snapWindowHotKeyRef: EventHotKeyRef?

    var onSnapAreaTriggered: (() -> Void)?
    var onSnapWindowTriggered: (() -> Void)?

    private(set) var isEnabled: Bool = true

    private init() {
        if UserDefaults.standard.object(forKey: storageKey) != nil {
            self.isEnabled = UserDefaults.standard.bool(forKey: storageKey)
        } else {
            self.isEnabled = true
        }
    }

    func installIfNeeded() {
        if eventHandlerRef == nil {
            var eventType = EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard),
                eventKind: UInt32(kEventHotKeyPressed)
            )
            InstallEventHandler(
                GetApplicationEventTarget(),
                { _, eventRef, _ -> OSStatus in
                    guard let eventRef else { return OSStatus(eventNotHandledErr) }
                    var hkID = EventHotKeyID()
                    let err = GetEventParameter(
                        eventRef,
                        EventParamName(kEventParamDirectObject),
                        EventParamType(typeEventHotKeyID),
                        nil,
                        MemoryLayout<EventHotKeyID>.size,
                        nil,
                        &hkID
                    )
                    if err == noErr {
                        let triggeredID = hkID.id
                        Task { @MainActor in
                            GlobalHotKeyManager.shared.dispatchHotKey(id: triggeredID)
                        }
                    }
                    return noErr
                },
                1,
                &eventType,
                nil,
                &eventHandlerRef
            )
        }

        if isEnabled {
            registerHotKeys()
        }
    }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: storageKey)
        if enabled {
            registerHotKeys()
        } else {
            unregisterHotKeys()
        }
    }

    private func registerHotKeys() {
        unregisterHotKeys()
        let modifiers = UInt32(optionKey | shiftKey)

        // ⌥⇧4 (kVK_ANSI_4 = 0x15) -> Snap Area / Space for Window
        let areaID = EventHotKeyID(signature: signature, id: 1)
        RegisterEventHotKey(
            UInt32(kVK_ANSI_4),
            modifiers,
            areaID,
            GetApplicationEventTarget(),
            0,
            &snapAreaHotKeyRef
        )

        // ⌥⇧5 (kVK_ANSI_5 = 0x17) -> Snap Window Directly
        let winID = EventHotKeyID(signature: signature, id: 2)
        RegisterEventHotKey(
            UInt32(kVK_ANSI_5),
            modifiers,
            winID,
            GetApplicationEventTarget(),
            0,
            &snapWindowHotKeyRef
        )
    }

    private func unregisterHotKeys() {
        if let ref = snapAreaHotKeyRef {
            UnregisterEventHotKey(ref)
            snapAreaHotKeyRef = nil
        }
        if let ref = snapWindowHotKeyRef {
            UnregisterEventHotKey(ref)
            snapWindowHotKeyRef = nil
        }
    }

    private func dispatchHotKey(id: UInt32) {
        switch id {
        case 1:
            onSnapAreaTriggered?()
        case 2:
            onSnapWindowTriggered?()
        default:
            break
        }
    }
}
