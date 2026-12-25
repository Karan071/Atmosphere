import SwiftUI
import UniformTypeIdentifiers
import AtmosphereCore

/// Apart from the page, so that moving one slider does not rebuild the page and its menus.
private struct LayerRows: View {
    @Environment(AppModel.self) private var model
    var body: some View { ForEach(model.layers) { LayerRow(layer: $0) } }
}

struct StudioView: View {
    @Environment(AppModel.self) private var model
    @State private var naming = false
    @State private var name = ""
    @State private var importing = false

    var body: some View {
        Form {
            Section {
                MasterVolume()
            } header: {
                Text("Master Volume")
            }
            Section {
                if model.soundIDs.isEmpty {
                    Text("Add a sound to start building your atmosphere.").foregroundStyle(.secondary)
                }
                LayerRows()
            } header: {
                HStack {
                    Text("Layers · \(model.mixName)")
                    Spacer()
                    addMenu
                }
            }
            if !model.imports.isEmpty {
                Section("Your Audio") {
                    ForEach(model.imports) { sound in
                        HStack {
                            let available = sound.url != nil
                            Label(sound.name, systemImage: available ? "music.note" : "exclamationmark.triangle.fill")
                            if !available { Text("File missing").font(.caption).foregroundStyle(.yellow) }
                            Spacer()
                            Button("Add") { model.addSound(sound.id) }.disabled(!available)
                            Button("Forget") { model.removeImport(sound) }
                                .help("Removes it from Atmosphere. The file stays on your Mac.")
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .toolbar {
            Button("Import Audio", systemImage: "square.and.arrow.down") { importing = true }
            if case .template = model.origin {
                Button("Restore Defaults", systemImage: "arrow.counterclockwise") { model.restoreDefaults() }
            }
            if case .preset = model.origin {
                Button("Save Changes", systemImage: "checkmark") { model.saveChanges() }
            }
            Button("Save Preset", systemImage: "plus.square.on.square") {
                name = "My \(model.mixName)"
                naming = true
            }
            .disabled(model.soundIDs.isEmpty)
        }
        .alert("Save Preset", isPresented: $naming) {
            TextField("Name", text: $name)
            Button("Save") { model.savePreset(named: name) }
            Button("Cancel", role: .cancel) {}
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            urls.forEach(model.importSound)
        }
    }

    private var addMenu: some View {
        let used = Set(model.soundIDs)
        return Menu("Add Sound", systemImage: "plus") {
            ForEach(Catalog.sounds.filter { !used.contains($0.id) }) { sound in
                Button(sound.name, systemImage: sound.symbol) { model.addSound(sound.id) }
            }
            Divider()
            ForEach(model.imports.filter { !used.contains($0.id) && $0.url != nil }) { sound in
                Button(sound.name, systemImage: "music.note") { model.addSound(sound.id) }
            }
            Button("Import Audio…") { importing = true }
        }
        .fixedSize()
    }
}
