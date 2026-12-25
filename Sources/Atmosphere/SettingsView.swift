import SwiftUI
import ServiceManagement
import AtmosphereCore

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("showMenuBar") private var showMenuBar = true
    @AppStorage("resumeOnLaunch") private var resumeOnLaunch = false
    @AppStorage("animationsEnabled") private var animationsEnabled = true
    @AppStorage("sleepFade") private var sleepFade = 20.0
    @AppStorage(SmartFeature.livingMix.rawValue) private var livingMix = false
    @AppStorage(SmartFeature.reactiveVisuals.rawValue) private var reactiveVisuals = false
    @AppStorage(SmartFeature.timeSuggestions.rawValue) private var timeSuggestions = false
    @AppStorage(SmartFeature.habits.rawValue) private var learnHabits = false
    @AppStorage(SmartFeature.sleepWindDown.rawValue) private var sleepWindDown = false
    @AppStorage("settingsTab") private var tab = "General"
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        TabView(selection: $tab) {
            page("General", "gear") {
                Section("Startup") {
                    Toggle("Open Atmosphere at login", isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin))
                    Toggle("Resume playback when the app opens", isOn: $resumeOnLaunch)
                }
                Section("Menu Bar") {
                    Toggle("Show menu bar icon", isOn: $showMenuBar)
                }
            }

            page("Audio", "speaker.wave.2") {
                Section {
                    Picker("Sleep timer fade-out", selection: $sleepFade) {
                        ForEach([10.0, 20, 60, 180], id: \.self) { Text("\(Int($0)) seconds").tag($0) }
                    }
                } footer: {
                    note("Atmosphere plays through the output selected in System Settings.")
                }
            }

            page("Visuals", "photo") {
                Section {
                    Toggle("Animate scenes", isOn: $animationsEnabled)
                } footer: {
                    note("Reduce Motion in System Settings always takes priority.")
                }
            }

            page("Intelligence", "sparkles") {
                Section {
                    feature("Living mix", "Sound levels drift slowly, so loops feel less repetitive.", $livingMix)
                    feature("Reactive visuals", "Rain, petals, fire and water follow your sound levels.", $reactiveVisuals)
                    feature("Time-of-day suggestions", "Discover offers a scene that suits the hour.", $timeSuggestions)
                    feature("Learn my habits", "Remembers your levels and what you play when.", $learnHabits)
                    feature("Smart sleep timer", "Quietens birds, thunder and other sharp sounds first.", $sleepWindDown)
                } footer: {
                    note("Everything here runs on this Mac.")
                }
                Section {
                    LabeledContent("Learned habits") {
                        Button("Forget") { model.forgetHabits() }
                            .disabled(model.habits.isEmpty)
                    }
                }
            }

            page("Storage", "internaldrive") {
                Section("Library") {
                    LabeledContent("Saved presets", value: "\(model.presets.count)")
                    LabeledContent("Imported sounds", value: "\(model.imports.count)")
                    LabeledContent("Location") {
                        Button("Show in Finder") { NSWorkspace.shared.open(Store.directory) }
                    }
                }
            }

            page("Privacy", "hand.raised") {
                Section("Your Data") {
                    Text("Atmosphere has no accounts, analytics or network features.")
                    Text("Your presets and learned habits stay on this Mac.")
                    Text("Imported audio is referenced where it is, never copied or uploaded.")
                }
            }

            page("Icon", "app.badge") {
                IconSettings()
            }

            page("About", "info.circle") {
                AboutSections()
            }
        }
        .frame(width: 540, height: 440)
    }

    /// Every tab shares one layout: grouped rows, starting at the top, with the same margins.
    private func page(_ title: String, _ symbol: String, @ViewBuilder content: () -> some View) -> some View {
        Form(content: content)
            .formStyle(.grouped)
            .tabItem { Label(title, systemImage: symbol) }
            .tag(title)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func feature(_ title: String, _ detail: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title)
            Text(detail)
        }
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            model.errorMessage = "Could not change the login item: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
