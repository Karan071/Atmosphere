import SwiftUI
import AtmosphereCore

enum Destination: String, CaseIterable, Identifiable {
    case discover = "Discover", studio = "Studio", visuals = "Visuals", saved = "Saved", about = "About"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .discover: "sparkles"
        case .studio: "slider.horizontal.3"
        case .visuals: "photo.on.rectangle"
        case .saved: "heart"
        case .about: "info.circle"
        }
    }
}

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    @State private var destination: Destination = .discover
    @State private var immersive = false
    @AppStorage(WelcomeView.key) private var welcomeSeen = false

    var body: some View {
        Group {
            if immersive {
                PlayerView(close: { immersive = false }, openStudio: {
                    destination = .studio
                    immersive = false
                })
                .transition(.opacity)
            } else {
                NavigationSplitView {
                    List(Destination.allCases, selection: Binding(get: { destination }, set: { destination = $0 ?? destination })) { item in
                        Label(item.rawValue, systemImage: item.symbol).tag(item)
                    }
                    .navigationSplitViewColumnWidth(190)
                    .safeAreaInset(edge: .bottom) {
                        SettingsLink { Label("Settings", systemImage: "gear") }
                            .buttonStyle(.borderless)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                    }
                } detail: {
                    Group {
                        switch destination {
                        case .discover: DiscoverView()
                        case .studio: StudioView()
                        case .visuals: VisualsView()
                        case .saved: SavedView()
                        case .about: Form { AboutSections() }.formStyle(.grouped)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    // Content scrolls underneath the floating bar.
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        NowPlayingBar { immersive = true }
                    }
                    .navigationTitle(destination.rawValue)
                }
            }
        }
        .animation(.easeInOut(duration: 0.4), value: immersive)
        .tint(sceneTint(model.visualID))
        .sheet(isPresented: Binding(get: { !welcomeSeen }, set: { if !$0 { welcomeSeen = true } })) {
            WelcomeView {
                welcomeSeen = true
                if !model.isPlaying { model.play() }
            }
        }
        .onChange(of: undoManager, initial: true) { model.undoManager = undoManager }
        .onOpenURL { url in
            guard url.isFileURL else { return }
            MixSharing.open([url], into: model)
            destination = .saved
        }
        .alert("Atmosphere", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK") {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

private struct NowPlayingBar: View {
    @Environment(AppModel.self) private var model
    let openPlayer: () -> Void
    @State private var width = 0.0

    var body: some View {
        bar(compact: width < (model.pomodoro == nil ? 900 : 960))
            .controlSize(.large)
            .padding(12)
            .glassPanel(cornerRadius: 22)
            .padding(12)
            .readWidth($width)
    }

    private func bar(compact: Bool) -> some View {
        HStack(spacing: compact ? 10 : 16) {
            Button(action: openPlayer) {
                SceneView(id: model.visualID).frame(width: 64, height: 40).clipShape(.rect(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open player")
            PlayButton()
            VStack(alignment: .leading) {
                Text(model.mixName).font(.headline).lineLimit(1)
                Text(model.status).font(.caption).foregroundStyle(.secondary)
            }
            .frame(minWidth: 110, alignment: .leading)
            Spacer(minLength: 0)
            MasterVolume().frame(width: compact ? 110 : 180)
            FocusMenu()
            SleepTimerMenu()
            Button("Immerse", systemImage: "arrow.up.left.and.arrow.down.right", action: openPlayer)
                .iconOnly(compact)
        }
    }
}
