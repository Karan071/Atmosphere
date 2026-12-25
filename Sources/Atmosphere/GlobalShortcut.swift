import Carbon.HIToolbox
import AtmosphereCore

/// Option-Command-P plays or pauses from any app. This Carbon call needs no permission from the user.
@MainActor final class GlobalShortcut {
    static let shared = GlobalShortcut()
    static let key = "globalShortcut"

    private var model: AppModel?
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    func start(_ model: AppModel) {
        self.model = model
        refresh()
    }

    /// Applies the switch in Settings. Returns false if another app already owns the shortcut.
    @discardableResult func refresh() -> Bool {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        guard UserDefaults.standard.bool(forKey: Self.key) else { return true }
        if handler == nil {
            var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                Task { @MainActor in GlobalShortcut.shared.model?.togglePlay() }
                return noErr
            }, 1, &event, nil, &handler)
        }
        return RegisterEventHotKey(UInt32(kVK_ANSI_P), UInt32(optionKey | cmdKey), EventHotKeyID(signature: 0x4154_4D53, id: 1),
                                   GetApplicationEventTarget(), 0, &hotKey) == noErr
    }
}
