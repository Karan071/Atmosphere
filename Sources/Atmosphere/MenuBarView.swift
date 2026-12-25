import SwiftUI
import AtmosphereCore

struct MenuBarView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @AppStorage("menuExpanded") private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SceneView(id: model.mix.visualID).frame(width: 56, height: 40).clipShape(.rect(cornerRadius: 6))
                VStack(alignment: .leading) {
                    Text(model.mix.name).font(.headline).lineLimit(1)
                    Text(model.isWaking ? "Fading in" : model.isPlaying ? "Playing" : "Paused").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                PlayButton()
            }
            MasterVolume()
            FocusMenu()
            Menu("Switch Atmosphere") {
                if !model.presets.isEmpty {
                    Section("My Atmospheres") {
                        ForEach(model.presets) { preset in Button(preset.name) { model.start(preset) } }
                    }
                }
                Section("Templates") {
                    ForEach(Catalog.templates) { template in Button(template.name) { model.start(template) } }
                }
            }
            DisclosureGroup("Sounds and Sleep Timer", isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(model.mix.layers.filter(\.enabled)) { LayerRow(layer: $0, compact: true) }
                    SleepTimerMenu()
                }
                .padding(.top, 8)
            }
            Divider()
            HStack {
                Button("Open Atmosphere") {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 320)
    }
}
