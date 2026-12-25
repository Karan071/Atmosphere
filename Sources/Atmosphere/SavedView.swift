import SwiftUI
import AtmosphereCore

struct SavedView: View {
    @Environment(AppModel.self) private var model
    @State private var renaming: PresetRecord?
    @State private var name = ""
    @State private var deleting: PresetRecord?

    var body: some View {
        let favorites = Catalog.templates.filter { model.favorites.contains($0.id) }
        Group {
            if favorites.isEmpty && model.presets.isEmpty {
                ContentUnavailableView("Nothing Saved Yet", systemImage: "heart",
                    description: Text("Favorite a template in Discover, or save your own mix in Studio."))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if !model.presets.isEmpty {
                            Text("My Atmospheres").font(.title2.bold())
                            LazyVGrid(columns: cardColumns, spacing: 24) {
                                ForEach(model.presets) { preset in card(preset) }
                            }
                        }
                        if !favorites.isEmpty {
                            Text("Favorites").font(.title2.bold())
                            LazyVGrid(columns: cardColumns, spacing: 24) {
                                ForEach(favorites) { TemplateCard(template: $0) }
                            }
                        }
                    }
                    .padding(24)
                }
            }
        }
        .alert("Rename Preset", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { preset in
            TextField("Name", text: $name)
            Button("Rename") { model.rename(preset, to: name) }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete this preset?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { preset in
            Button("Delete “\(preset.name)”", role: .destructive) { model.delete(preset) }
        }
    }

    @ViewBuilder private func card(_ preset: PresetRecord) -> some View {
        if let mix = preset.mix {
            MixCard(mix: mix, subtitle: "Custom atmosphere", origin: .preset(preset.id), play: { model.start(preset) }) {
                Menu {
                    Button("Rename…") {
                        name = preset.name
                        renaming = preset
                    }
                    Button("Duplicate") { model.duplicate(preset) }
                    Button("Export…") { MixSharing.export(mix) }
                    Button("Delete…", role: .destructive) { deleting = preset }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Options for \(preset.name)")
            }
        }
    }
}
