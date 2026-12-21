import AppKit
import Carbon

enum ShortcutModifiers: String, CaseIterable, Identifiable {
    case standard = "Command + Option + Shift"
    case alternative = "Command + Control + Option"
    case commandOnly = "Command (common app conflicts)"
    var id: String { rawValue }
    var carbon: UInt32 {
        switch self {
        case .standard: return UInt32(cmdKey | optionKey | shiftKey)
        case .alternative: return UInt32(cmdKey | controlKey | optionKey)
        case .commandOnly: return UInt32(cmdKey)
        }
    }
    var cocoa: NSEvent.ModifierFlags {
        switch self {
        case .standard: return [.command, .option, .shift]
        case .alternative: return [.command, .control, .option]
        case .commandOnly: return [.command]
        }
    }
    var symbols: String {
        switch self {
        case .standard: return "⌥⇧⌘"
        case .alternative: return "⌃⌥⌘"
        case .commandOnly: return "⌘"
        }
    }
}

@MainActor final class WindowShortcuts {
    static let signature: OSType = 0x524F564C // ROVL
    private var handler: EventHandlerRef?
    private var showKey: EventHotKeyRef?
    private var hideKey: EventHotKeyRef?
    var onShow: (() -> Void)?
    var onHide: (() -> Void)?

    func register(_ modifiers: ShortcutModifiers) -> String {
        unregister()
        var specification = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var hotKey = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &hotKey)
            guard result == noErr, hotKey.signature == WindowShortcuts.signature else { return OSStatus(eventNotHandledErr) }
            // Carbon dispatches application events on the main run loop.
            MainActor.assumeIsolated {
                let owner = Unmanaged<WindowShortcuts>.fromOpaque(context).takeUnretainedValue()
                switch hotKey.id {
                case 1: owner.onShow?()
                case 2: owner.onHide?()
                default: break
                }
            }
            return noErr
        }, 1, &specification, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else { return "Shortcut handler unavailable (\(status)). Use the app menu to show or hide."
        }
        let showStatus = RegisterEventHotKey(UInt32(kVK_ANSI_D), modifiers.carbon,
            EventHotKeyID(signature: Self.signature, id: 1), GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &showKey)
        let hideStatus = RegisterEventHotKey(UInt32(kVK_ANSI_R), modifiers.carbon,
            EventHotKeyID(signature: Self.signature, id: 2), GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &hideKey)
        guard showStatus == noErr, hideStatus == noErr else {
            unregister()
            return "Shortcuts could not be reserved (show: \(showStatus), hide: \(hideStatus)). Choose another combination or use the menu."
        }
        return "Registered: \(modifiers.symbols)D shows · \(modifiers.symbols)R hides. Other apps or restricted sessions can still intercept shortcuts."
    }

    func unregister() {
        if let showKey { UnregisterEventHotKey(showKey) }
        if let hideKey { UnregisterEventHotKey(hideKey) }
        if let handler { RemoveEventHandler(handler) }
        showKey = nil
        hideKey = nil
        handler = nil
    }
}
