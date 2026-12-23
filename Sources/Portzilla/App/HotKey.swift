import Carbon.HIToolbox

/// A keyboard shortcut that works in every app. Carbon's API is still the only one
/// that does this without asking for the Accessibility permission.
@MainActor
final class HotKey {
    private static var action: (() -> Void)?
    private var reference: EventHotKeyRef?

    /// Registers Control-Option-P. Returns nil when another app already uses it.
    init?(action: @escaping () -> Void) {
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            MainActor.assumeIsolated { HotKey.action?() }
            return noErr
        }, 1, &pressed, nil, nil)
        guard installed == noErr else { return nil }

        let id = EventHotKeyID(signature: 0x505A_4C41, id: 1)
        let registered = RegisterEventHotKey(UInt32(kVK_ANSI_P), UInt32(controlKey | optionKey), id,
                                             GetApplicationEventTarget(), 0, &reference)
        guard registered == noErr else { return nil }
        Self.action = action
    }
}
