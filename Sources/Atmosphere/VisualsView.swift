import SwiftUI
import AtmosphereCore

struct VisualsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("animationsEnabled") private var animationsEnabled = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var category = "All"
    @State private var preview: SceneInfo?
    @State private var hovered: String?

    private var categories: [String] {
        ["All"] + Catalog.scenes.map(\.category).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Picker("Category", selection: $category) {
                        ForEach(categories, id: \.self) { Text($0) }
                    }
                    .frame(width: 240)
                    Spacer()
                    Picker("Mode", selection: $animationsEnabled) {
                        Text("Static").tag(false)
                        Text("Animated").tag(true)
                    }
                    .pickerStyle(.segmented).fixedSize()
                    .disabled(reduceMotion)
                }
                if reduceMotion {
                    Text("Reduce Motion is on in System Settings, so scenes are shown as still images.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                LazyVGrid(columns: cardColumns, spacing: 20) {
                    ForEach(Catalog.scenes.filter { category == "All" || $0.category == category }) { scene in
                        card(scene)
                    }
                }
            }
            .padding(24)
            .animation(.spring(duration: 0.45), value: category)
        }
        .sheet(item: $preview) { scene in
            VStack(spacing: 12) {
                SceneView(id: scene.id, animated: true).frame(width: 640, height: 400)
                HStack {
                    Text(scene.name).font(.headline)
                    Spacer()
                    Button("Close", role: .cancel) { preview = nil }.keyboardShortcut(.cancelAction)
                    Button("Set as Current") {
                        model.setVisual(scene.id)
                        preview = nil
                    }
                    .keyboardShortcut(.defaultAction)
                }
                .padding([.horizontal, .bottom])
            }
        }
    }

    private func card(_ scene: SceneInfo) -> some View {
        let selected = model.mix.visualID == scene.id
        return VStack(alignment: .leading, spacing: 6) {
            Button { model.setVisual(scene.id) } label: {
                SceneView(id: scene.id, animated: hovered == scene.id)
                    .aspectRatio(1.6, contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? Color.accentColor : .clear, lineWidth: 3))
            }
            .buttonStyle(.plain)
            .contentShape(.rect(cornerRadius: 12))
            .hoverLift(Binding(get: { hovered == scene.id }, set: { hovered = $0 ? scene.id : nil }))
            .accessibilityLabel("Use \(scene.name)")
            .accessibilityAddTraits(selected ? .isSelected : [])
            HStack {
                Text(scene.name).font(.headline)
                Spacer()
                Button("Preview") { preview = scene }.buttonStyle(.link)
            }
        }
    }
}
