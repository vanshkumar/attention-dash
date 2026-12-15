import Carbon.HIToolbox

/// Register just the focus shortcut. No keyboard monitor or foreground window is needed.
@MainActor
final class FocusHotKey {
    private static let keyID = EventHotKeyID(signature: 0x4144464B, id: 1) // ADFK
    private var registration: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var isDown = false
    private let onToggle: @MainActor () -> Void

    init?(onToggle: @escaping @MainActor () -> Void) {
        self.onToggle = onToggle
        let target = GetApplicationEventTarget()
        let modifiers = UInt32(cmdKey | optionKey | shiftKey)
        // Fail visibly if the shortcut is taken instead of toggling two apps at once.
        guard RegisterEventHotKey(UInt32(kVK_ANSI_F), modifiers, Self.keyID, target,
                                  UInt32(kEventHotKeyExclusive), &registration) == noErr else { return nil }

        let events = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let result = InstallEventHandler(target, { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  id.signature == FocusHotKey.keyID.signature, id.id == FocusHotKey.keyID.id
            else { return OSStatus(eventNotHandledErr) }
            let key = Unmanaged<FocusHotKey>.fromOpaque(context).takeUnretainedValue()
            let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            // Carbon delivers events for the application target on its main event loop.
            MainActor.assumeIsolated {
                guard key.isDown != pressed else { return }
                key.isDown = pressed
                if pressed { key.onToggle() }
            }
            return noErr
        }, events.count, events, context, &handler)
        guard result == noErr else { return nil }
    }

    isolated deinit {
        if let handler { RemoveEventHandler(handler) }
        if let registration { UnregisterEventHotKey(registration) }
    }
}
