import AppKit
import AtmosphereCore

/// Space plays or pauses in every Atmosphere window, except while typing.
@MainActor final class SpaceToPlay {
    static let shared = SpaceToPlay()
    private var monitor: Any?

    func start(_ model: AppModel) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak model] event in
            guard let model, Self.applies(to: event) else { return event }
            if !event.isARepeat { model.togglePlay() }
            return nil
        }
    }

    private static func applies(to event: NSEvent) -> Bool {
        guard event.keyCode == 49, event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]),
              // With keyboard navigation on, Space must press the control that has focus.
              !NSApp.isFullKeyboardAccessEnabled,
              // Alerts, sheets and file panels keep the key for themselves.
              let window = event.window, window.canBecomeMain, !(window is NSPanel),
              window.attachedSheet == nil, window.sheetParent == nil else { return false }
        // A field being edited, including search, types through a text view.
        return !(window.firstResponder is NSText)
    }
}
