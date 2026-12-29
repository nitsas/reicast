import AppKit
import Carbon
import Foundation
import ReicastCore

public enum HotKeyStatus: Equatable {
    case registered(displayString: String)
    case conflict(displayString: String)
    case failed(OSStatus)
}

/// Carbon `RegisterEventHotKey` global shortcut manager.
/// Crucially, this Apple API requires ZERO Accessibility / Input Monitoring permissions
/// and cannot inspect any other keystrokes on the system (unlike global event-tap hooks or global NSEvent monitors).
@MainActor
public final class HotKeyManager {
    public var onTrigger: (() -> Void)?
    public var onStatusChange: ((HotKeyStatus) -> Void)?

    private(set) public var status: HotKeyStatus = .failed(-1) {
        didSet {
            if status != oldValue {
                onStatusChange?(status)
            }
        }
    }

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var currentKeyCode: UInt32 = ReicastPreferences.carbonSpaceKeyCode
    private var currentModifiers: UInt32 = ReicastPreferences.carbonCmdModifier

    public init() {
        installCarbonHandler()
    }

    public func register(keyCode: UInt32, carbonModifiers: UInt32) {
        unregister()
        currentKeyCode = keyCode
        currentModifiers = carbonModifiers

        let display = Self.formatShortcut(keyCode: keyCode, carbonModifiers: carbonModifiers)
        let hotKeyID = EventHotKeyID(signature: OSType(0x52454943), id: 1) // 'REIC'
        var ref: EventHotKeyRef?

        let err = RegisterEventHotKey(
            keyCode,
            carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )

        if err == noErr, let ref {
            self.hotKeyRef = ref
            self.status = .registered(displayString: display)
        } else if err == OSStatus(eventHotKeyExistsErr) {
            self.status = .conflict(displayString: display)
        } else {
            self.status = .failed(err)
        }
    }

    public func retryCurrentRegistration() {
        register(keyCode: currentKeyCode, carbonModifiers: currentModifiers)
    }

    public func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
    }

    private func installCarbonHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                if status == noErr && hotKeyID.signature == OSType(0x52454943) {
                    let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                    DispatchQueue.main.async {
                        manager.onTrigger?()
                    }
                    return noErr
                }
                return OSStatus(eventNotHandledErr)
            },
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )
    }

    // MARK: - Modifier & Key Formatting Helpers

    public static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var mods: UInt32 = 0
        if flags.contains(.control) { mods |= UInt32(controlKey) }
        if flags.contains(.option)  { mods |= UInt32(optionKey) }
        if flags.contains(.shift)   { mods |= UInt32(shiftKey) }
        if flags.contains(.command) { mods |= UInt32(cmdKey) }
        return mods
    }

    public static func formatShortcut(keyCode: UInt32, carbonModifiers: UInt32) -> String {
        var out = ""
        if (carbonModifiers & UInt32(controlKey)) != 0 { out += "⌃" }
        if (carbonModifiers & UInt32(optionKey)) != 0  { out += "⌥" }
        if (carbonModifiers & UInt32(shiftKey)) != 0   { out += "⇧" }
        if (carbonModifiers & UInt32(cmdKey)) != 0     { out += "⌘" }
        out += keyName(for: keyCode)
        return out
    }

    public static func keyName(for keyCode: UInt32) -> String {
        switch Int(keyCode) {
        case kVK_Space: return "Space"
        case kVK_Return: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Delete: return "⌫"
        case kVK_Escape: return "⎋"
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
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
        case kVK_ANSI_Slash: return "/"
        case kVK_ANSI_Period: return "."
        case kVK_ANSI_Comma: return ","
        case kVK_ANSI_Semicolon: return ";"
        case kVK_ANSI_Grave: return "`"
        default: return "Key(\(keyCode))"
        }
    }
}
