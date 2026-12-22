import Carbon.HIToolbox
import Foundation

/// Register just one key combination while the local screens are off.
/// No event tap, keyboard monitoring, or accessibility permission is needed.
final class DisplayRestoreShortcut {
    private static let id = EventHotKeyID(signature: 0x5253_5744, id: 1)
    private var handler: EventHandlerRef?
    private var hotKey: EventHotKeyRef?
    private let restore: () -> Void
    private(set) var key = "9"
    var label: String { "⌃⌥⌘" + key }

    init?(restore: @escaping () -> Void) {
        self.restore = restore
        let target = GetApplicationEventTarget()
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(target, { _, event, context in
            var pressed = EventHotKeyID()
            guard let context, GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &pressed
            ) == noErr, pressed.signature == DisplayRestoreShortcut.id.signature,
               pressed.id == DisplayRestoreShortcut.id.id else { return OSStatus(eventNotHandledErr) }
            let shortcut = Unmanaged<DisplayRestoreShortcut>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { shortcut.restore() }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else { return nil }
        let modifiers = UInt32(controlKey | optionKey | cmdKey)
        for (code, digit) in [(kVK_ANSI_9, "9"), (kVK_ANSI_0, "0")] {
            if RegisterEventHotKey(UInt32(code), modifiers, Self.id, target, 0, &hotKey) == noErr {
                key = digit
                return
            }
        }
        return nil
    }

    deinit {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
    }
}
