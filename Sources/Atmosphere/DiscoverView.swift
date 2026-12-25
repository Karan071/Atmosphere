import SwiftUI
import AtmosphereCore

struct DiscoverView: View {
    @Environment(AppModel.self) private var model
    @State private var category = "All"
    @State private var query = ""
    @AppStorage("discoverOrder") private var order = TemplateOrder.featured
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

    private var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        let results = order.sort(Catalog.search(query, category: category == "All" ? nil : category), favorites: model.favorites)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if !searching { highlights }
                HStack {
                    categoryPicker
                    Spacer()
                    sortPicker
                }
                if results.isEmpty {
                    ContentUnavailableView {
                        Label("No Results for “\(query)”", systemImage: "magnifyingglass")
                    } description: {
                        Text(category == "All" ? "Try a scene or a sound, such as rain." : "Nothing in \(category) matches.")
                    } actions: {
                        if category != "All" { Button("Search All") { category = "All" } }
                    }
                }
                LazyVGrid(columns: cardColumns, spacing: 24) {
                    ForEach(results) { TemplateCard(template: $0) }
                }
            }
            .padding(24)
            .animation(.spring(duration: 0.45), value: category)
            .animation(.spring(duration: 0.45), value: order)
        }
        .searchable(text: $query, prompt: "Scenes and sounds")
    }

    private var categoryPicker: some View {
        Picker("Category", selection: $category) {
            ForEach(categories, id: \.self) { Text($0) }
        }
        .pickerStyle(.segmented).labelsHidden().fixedSize()
    }

    private var sortPicker: some View {
        Picker("Sort", selection: $order) {
            ForEach(TemplateOrder.allCases, id: \.self) { Text($0.rawValue) }
        }
        .fixedSize()
    }

    @ViewBuilder private var highlights: some View {
        // The featured card follows what is selected, or matches its picture if that is one of the listener's mixes.
        if let featured = Catalog.templates.first(where: { model.origin == .template($0.id) })
            ?? Catalog.templates.first(where: { $0.visualID == model.visualID }) ?? Catalog.templates.first {
            hero(featured).id(featured.id).transition(.opacity)
        }
        if timeSuggestions || habitsOn {
            TimelineView(.everyMinute) { timeline in
                if let suggestion = suggestion(at: timeline.date) {
                    HStack(spacing: 12) {
                        Image(systemName: "sparkles").foregroundStyle(.tint)
                        VStack(alignment: .leading) {
                            Text(suggestion.title).font(.headline)
                            Text(suggestion.reason).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        PlayPauseButton(origin: suggestion.origin)
                    }
                    .padding(14)
                    .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
                }
            }
        }
        let recent = model.recents.filter { model.title(of: $0) != nil }
        if !recent.isEmpty {
            VStack(alignment: .leading) {
                Text("Recently Played").font(.title2.bold())
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(recent, id: \.self) { origin in
                            PlayPauseButton(origin: origin, title: model.title(of: origin))
                        }
                    }
                }
            }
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
                    PlayPauseButton(origin: .template(template.id))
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

/// Plays a scene or mix, or pauses it while it plays. Named after it if `title` is given.
private struct PlayPauseButton: View {
    @Environment(AppModel.self) private var model
    let origin: AppModel.Origin
    var title: String?

    var body: some View {
        let playing = model.isPlaying(origin)
        Button(title ?? (playing ? "Pause" : "Play"), systemImage: playing ? "pause.fill" : "play.fill") { model.choose(origin) }
            .accessibilityLabel("\(playing ? "Pause" : "Play") \(title ?? model.title(of: origin) ?? "")")
    }
}
