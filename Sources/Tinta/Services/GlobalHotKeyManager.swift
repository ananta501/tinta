import AppKit
import Carbon

/// Represents a configurable global macOS shortcut using Carbon virtual keyCode + modifier flags.
struct HotKeySpec: Codable, Equatable, Sendable {
    var keyCode: UInt32
    var carbonModifiers: UInt32
    var displayLabel: String

    static let defaultSnapFullScreen = HotKeySpec(
        keyCode: UInt32(kVK_ANSI_3),
        carbonModifiers: UInt32(optionKey | shiftKey),
        displayLabel: "⌥⇧3"
    )

    static let defaultSnapArea = HotKeySpec(
        keyCode: UInt32(kVK_ANSI_4),
        carbonModifiers: UInt32(optionKey | shiftKey),
        displayLabel: "⌥⇧4"
    )

    static let defaultSnapWindow = HotKeySpec(
        keyCode: UInt32(kVK_ANSI_5),
        carbonModifiers: UInt32(optionKey | shiftKey),
        displayLabel: "⌥⇧5"
    )

    static func from(event: NSEvent) -> HotKeySpec? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var carbonMods: UInt32 = 0
        var label = ""
        if flags.contains(.control) { carbonMods |= UInt32(controlKey); label += "⌃" }
        if flags.contains(.option)  { carbonMods |= UInt32(optionKey);  label += "⌥" }
        if flags.contains(.shift)   { carbonMods |= UInt32(shiftKey);   label += "⇧" }
        if flags.contains(.command) { carbonMods |= UInt32(cmdKey);     label += "⌘" }

        // Require at least one modifier key so normal typing is never captured globally
        guard carbonMods != 0 else { return nil }
        guard let keyName = keyDisplayName(for: event.keyCode, characters: event.charactersIgnoringModifiers) else {
            return nil
        }
        return HotKeySpec(keyCode: UInt32(event.keyCode), carbonModifiers: carbonMods, displayLabel: label + keyName)
    }

    private static func keyDisplayName(for keyCode: UInt16, characters: String?) -> String? {
        switch Int(keyCode) {
        case kVK_ANSI_0: return "0"
        case kVK_ANSI_1: return "1"
        case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"
        case kVK_ANSI_4: return "4"
        case kVK_ANSI_5: return "5"
        case kVK_ANSI_6: return "6"
        case kVK_ANSI_7: return "7"
        case kVK_ANSI_8: return "8"
        case kVK_ANSI_9: return "9"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        case kVK_Space: return "Space"
        case kVK_Escape, kVK_Return, kVK_Delete, kVK_Tab: return nil
        default:
            if let ch = characters?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
               ch.count == 1 {
                return ch
            }
            return nil
        }
    }
}

/// Registers customizable system-wide global hotkeys (default `⌥⇧4` Snap Area, `⌥⇧5` Snap Window)
/// using Apple's Carbon `RegisterEventHotKey` API. Requires ZERO Accessibility permissions.
@MainActor
final class GlobalHotKeyManager: ObservableObject {
    static let shared = GlobalHotKeyManager()

    private let enabledStorageKey = "tinta.globalHotKeysEnabled.v1"
    private let areaSpecStorageKey = "tinta.hotKey.snapArea.v1"
    private let windowSpecStorageKey = "tinta.hotKey.snapWindow.v1"
    private let screenSpecStorageKey = "tinta.hotKey.snapScreen.v1"
    private let signature: OSType = 0x5449_4E54 // 'TINT'
    private var eventHandlerRef: EventHandlerRef?
    private var snapAreaHotKeyRef: EventHotKeyRef?
    private var snapWindowHotKeyRef: EventHotKeyRef?
    private var snapScreenHotKeyRef: EventHotKeyRef?

    var onSnapAreaTriggered: (() -> Void)?
    var onSnapWindowTriggered: (() -> Void)?
    var onSnapFullScreenTriggered: (() -> Void)?
    var onConfigurationChanged: (() -> Void)?

    @Published private(set) var isEnabled: Bool = true
    @Published private(set) var snapAreaSpec: HotKeySpec = .defaultSnapArea
    @Published private(set) var snapWindowSpec: HotKeySpec = .defaultSnapWindow
    @Published private(set) var snapFullScreenSpec: HotKeySpec = .defaultSnapFullScreen

    private init() {
        if UserDefaults.standard.object(forKey: enabledStorageKey) != nil {
            self.isEnabled = UserDefaults.standard.bool(forKey: enabledStorageKey)
        } else {
            self.isEnabled = true
        }
        if let data = UserDefaults.standard.data(forKey: areaSpecStorageKey),
           let decoded = try? JSONDecoder().decode(HotKeySpec.self, from: data) {
            self.snapAreaSpec = decoded
        }
        if let data = UserDefaults.standard.data(forKey: windowSpecStorageKey),
           let decoded = try? JSONDecoder().decode(HotKeySpec.self, from: data) {
            self.snapWindowSpec = decoded
        }
        if let data = UserDefaults.standard.data(forKey: screenSpecStorageKey),
           let decoded = try? JSONDecoder().decode(HotKeySpec.self, from: data) {
            self.snapFullScreenSpec = decoded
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
        UserDefaults.standard.set(enabled, forKey: enabledStorageKey)
        if enabled {
            registerHotKeys()
        } else {
            unregisterHotKeys()
        }
        onConfigurationChanged?()
    }

    func setSnapAreaSpec(_ spec: HotKeySpec) {
        snapAreaSpec = spec
        if let data = try? JSONEncoder().encode(spec) {
            UserDefaults.standard.set(data, forKey: areaSpecStorageKey)
        }
        if isEnabled { registerHotKeys() }
        onConfigurationChanged?()
    }

    func setSnapWindowSpec(_ spec: HotKeySpec) {
        snapWindowSpec = spec
        if let data = try? JSONEncoder().encode(spec) {
            UserDefaults.standard.set(data, forKey: windowSpecStorageKey)
        }
        if isEnabled { registerHotKeys() }
        onConfigurationChanged?()
    }

    func setSnapFullScreenSpec(_ spec: HotKeySpec) {
        snapFullScreenSpec = spec
        if let data = try? JSONEncoder().encode(spec) {
            UserDefaults.standard.set(data, forKey: screenSpecStorageKey)
        }
        if isEnabled { registerHotKeys() }
        onConfigurationChanged?()
    }

    func resetToDefaults() {
        setSnapAreaSpec(.defaultSnapArea)
        setSnapWindowSpec(.defaultSnapWindow)
        setSnapFullScreenSpec(.defaultSnapFullScreen)
    }

    private func registerHotKeys() {
        unregisterHotKeys()

        let areaID = EventHotKeyID(signature: signature, id: 1)
        RegisterEventHotKey(
            snapAreaSpec.keyCode,
            snapAreaSpec.carbonModifiers,
            areaID,
            GetApplicationEventTarget(),
            0,
            &snapAreaHotKeyRef
        )

        let winID = EventHotKeyID(signature: signature, id: 2)
        RegisterEventHotKey(
            snapWindowSpec.keyCode,
            snapWindowSpec.carbonModifiers,
            winID,
            GetApplicationEventTarget(),
            0,
            &snapWindowHotKeyRef
        )

        let screenID = EventHotKeyID(signature: signature, id: 3)
        RegisterEventHotKey(
            snapFullScreenSpec.keyCode,
            snapFullScreenSpec.carbonModifiers,
            screenID,
            GetApplicationEventTarget(),
            0,
            &snapScreenHotKeyRef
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
        if let ref = snapScreenHotKeyRef {
            UnregisterEventHotKey(ref)
            snapScreenHotKeyRef = nil
        }
    }

    private func dispatchHotKey(id: UInt32) {
        switch id {
        case 1:
            onSnapAreaTriggered?()
        case 2:
            onSnapWindowTriggered?()
        case 3:
            onSnapFullScreenTriggered?()
        default:
            break
        }
    }
}
