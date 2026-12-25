import SwiftUI
import AtmosphereCore

struct DiscoverView: View {
    @Environment(AppModel.self) private var model
    @State private var category = "All"
    @AppStorage(SmartFeature.timeSuggestions.rawValue) private var timeSuggestions = false
    @AppStorage(SmartFeature.habits.rawValue) private var habitsOn = false

    /// A habit for this hour wins over the general time-of-day suggestion.
    private func suggestion(at date: Date) -> (reason: String, title: String, origin: AppModel.Origin)? {
        let hour = Calendar.current.component(.hour, from: date)
        if habitsOn, let origin = model.habits.favorite(hour: hour), let title = model.title(of: origin) {
            return ("You often play this around now", title, origin)
        }
        guard timeSuggestions else { return nil }
        let category = TimeOfDay.category(hour: hour)
        let matches = Catalog.templates.filter { $0.category == category }
        guard !matches.isEmpty else { return nil }
        // Rotates daily among the templates that suit the hour.
        let template = matches[(Calendar.current.ordinality(of: .day, in: .era, for: date) ?? 0) % matches.count]
        return ("Suggested for this time of day", template.name, .template(template.id))
    }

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
                TimelineView(.everyMinute) { timeline in
                    if let suggestion = suggestion(at: timeline.date) {
                        HStack(spacing: 12) {
                            Image(systemName: "sparkles").foregroundStyle(.tint)
                            VStack(alignment: .leading) {
                                Text(suggestion.title).font(.headline)
                                Text(suggestion.reason).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Play", systemImage: "play.fill") { model.start(suggestion.origin) }
                        }
                        .padding(14)
                        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
                    }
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
