import SwiftUI
import SwiftData
import AtmosphereCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppIconController.shared.start()
    }

    // Audio keeps playing from the menu bar after the window closes.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

@main
struct AtmosphereApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @AppStorage("showMenuBar") private var showMenuBar = true
    @State private var model: AppModel

    init() {
        do {
            var startupError: String?
            let container: ModelContainer
            do { container = try Store.container() }
            catch {
                container = try Store.container(inMemory: true)
                startupError = "Your library could not be opened, so changes made now will not be kept. \(error.localizedDescription)"
            }
            let model = AppModel(container: container, engine: try AudioEngine())
            model.errorMessage = startupError
            if UserDefaults.standard.bool(forKey: "resumeOnLaunch") { model.play() }
            _model = State(initialValue: model)
        } catch {
            fatalError("Atmosphere could not start: \(error)")
        }
        // Gives `swift run` a Dock icon and keyboard focus, as the packaged app has.
        DispatchQueue.main.async { NSApp.setActivationPolicy(.regular) }
    }

    var body: some Scene {
        Window("Atmosphere", id: "main") {
            ContentView()
                .environment(model)
                .frame(minWidth: 880, minHeight: 580)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 1120, height: 740)
        .commands {
            CommandMenu("Playback") {
                Button(model.isPlaying ? "Pause" : "Play") { model.togglePlay() }
                    .keyboardShortcut(.return, modifiers: .command)
                Button("Cancel Sleep Timer") { model.cancelSleepTimer() }
                    .disabled(model.sleepTimer == nil)
            }
        }

        MenuBarExtra(isInserted: $showMenuBar) {
            MenuBarView().environment(model)
        } label: {
            Image(systemName: model.isPlaying ? "waveform.circle.fill" : "waveform.circle")
                .accessibilityLabel(model.isPlaying ? "Atmosphere, playing" : "Atmosphere, paused")
        }
        .menuBarExtraStyle(.window)

        Settings { SettingsView().environment(model) }
    }
}
