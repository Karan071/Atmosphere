import SwiftUI
import AtmosphereCore

struct DiscoverView: View {
    @Environment(AppModel.self) private var model
    @State private var category = "All"

    private var categories: [String] {
        ["All"] + Catalog.templates.map(\.category).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // The featured card follows what is selected.
                if let featured = Catalog.templates.first(where: { $0.visualID == model.mix.visualID }) ?? Catalog.templates.first {
                    hero(featured).id(featured.id).transition(.opacity)
                }
                let recent = model.recents.filter { model.title(of: $0) != nil }
                if !recent.isEmpty {
                    VStack(alignment: .leading) {
                        Text("Recently Played").font(.title2.bold())
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(recent, id: \.self) { origin in
                                    Button(model.title(of: origin) ?? "", systemImage: "play.fill") { model.start(origin) }
                                }
                            }
                        }
                    }
                }
                Picker("Category", selection: $category) {
                    ForEach(categories, id: \.self) { Text($0) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                LazyVGrid(columns: cardColumns, spacing: 24) {
                    ForEach(Catalog.templates.filter { category == "All" || $0.category == category }) {
                        TemplateCard(template: $0)
                    }
                }
            }
            .padding(24)
            .animation(.spring(duration: 0.45), value: category)
        }
    }

    private func hero(_ template: Template) -> some View {
        SceneView(id: template.visualID, animated: true)
            .frame(height: 280)
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("FEATURED").font(.caption.bold()).opacity(0.85).shadow(color: .black, radius: 3)
                    Text(template.name).font(.largeTitle.bold())
                    Text(template.summary)
                    Button("Play", systemImage: "play.fill") { model.start(template) }
                        .controlSize(.large)
                        .prominentGlassButton()
                }
                .foregroundStyle(.white)
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom))
            }
            .clipShape(.rect(cornerRadius: 16))
    }
}
