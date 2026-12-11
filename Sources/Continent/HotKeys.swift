import AppKit
import Carbon.HIToolbox

/// System-wide keyboard shortcuts, through the Carbon hot key API. Unlike a global event
/// monitor, this needs no Accessibility permission and only sees its own key combination.
@MainActor
enum HotKeys {
    static let clipboardShortcutLabel = "⌃⌥V"

    private static var handler: EventHandlerRef?
    private static var registered: [EventHotKeyRef] = []
    private static var actions: [UInt32: () -> Void] = [:]

    struct RegistrationError: LocalizedError {
        let errorDescription: String?
    }

    /// Control-Option-V opens the shelf.
    static func registerShelfShortcut(_ action: @escaping () -> Void) throws {
        try register(id: 1, keyCode: UInt32(kVK_ANSI_V), modifiers: UInt32(controlKey | optionKey), action: action)
    }

    /// Control-Option-N starts a new note.
    static func registerNewNoteShortcut(_ action: @escaping () -> Void) throws {
        try register(id: 2, keyCode: UInt32(kVK_ANSI_N), modifiers: UInt32(controlKey | optionKey), label: "Control Option N", action: action)
    }

    private static func register(id: UInt32, keyCode: UInt32, modifiers: UInt32, label: String = clipboardShortcutLabel, action: @escaping () -> Void) throws {
        try installHandlerIfNeeded()
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x434E_544E), id: id) // "CNTN"
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetEventDispatcherTarget(), 0, &ref)
        guard status == noErr, let ref else {
            throw RegistrationError(errorDescription: "Couldn't set up the \(label) shortcut. Another app may be using it (error \(status)).")
        }
        registered.append(ref)
        actions[id] = action
    }

    private static func installHandlerIfNeeded() throws {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ in
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID
            )
            guard status == noErr else { return status }
            let id = hotKeyID.id
            DispatchQueue.main.async { MainActor.assumeIsolated { HotKeys.actions[id]?() } }
            return noErr
        }, 1, &spec, nil, &handler)
        guard status == noErr else {
            throw RegistrationError(errorDescription: "Couldn't listen for keyboard shortcuts (error \(status)).")
        }
    }
}
