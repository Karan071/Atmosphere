import SwiftUI
import AtmosphereCore

struct PlayerView: View {
    @Environment(AppModel.self) private var model
    let close: () -> Void
    let openStudio: () -> Void
    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var overControls = false
    @AppStorage(SmartFeature.pomodoro.rawValue) private var focusOn = false
    @State private var width = 0.0

    var body: some View {
        ZStack(alignment: .bottom) {
            SceneView(id: model.visualID, animated: true)
                .id(model.visualID)
                .transition(.opacity)
                .ignoresSafeArea()
            if TimerClock.isShown(for: model) {
                GeometryReader { geometry in
                    // Sits in the space above the controls, and stays when they fade away.
                    let room = max(geometry.size.height - 215, 120)
                    TimerClock(cardHeight: min(room * 0.5, geometry.size.width * 0.15, 240))
                        .position(x: geometry.size.width / 2, y: room / 2 + 10)
                }
                .transition(.opacity)
            }
            controls
                .opacity(controlsVisible ? 1 : 0)
        }
        .animation(.easeInOut(duration: 1), value: model.visualID)
        .animation(.easeInOut(duration: 0.3), value: controlsVisible)
        .animation(.easeInOut(duration: 0.4), value: TimerClock.isShown(for: model))
        .onContinuousHover { phase in
            if case .active = phase { reveal() }
        }
        .onTapGesture { reveal() }
        .readWidth($width)
        .onAppear { reveal() }
        .onDisappear { hideTask?.cancel() }
    }

    private var summary: String {
        if case .template(let id) = model.origin, let template = Catalog.templates.first(where: { $0.id == id }) {
            return template.summary
        }
        return model.soundIDs.map { model.info(for: $0).name }.joined(separator: " · ")
    }

    private var controls: some View {
        VStack(spacing: 14) {
            VStack(spacing: 4) {
                Text(model.mixName).font(.largeTitle.bold())
                Text(summary).foregroundStyle(.secondary)
            }
            buttons(compact: width < (focusOn ? 1200 : 1040))
        }
        .padding(20)
        .controlSize(.large)
        .glassPanel(cornerRadius: 26)
        .padding(28)
        .onHover { overControls = $0 }
    }

    private func buttons(compact: Bool) -> some View {
        HStack(spacing: compact ? 10 : 18) {
            Button("Back", systemImage: "chevron.left", action: close).keyboardShortcut(.cancelAction).iconOnly(compact)
            PlayButton(size: 46).keyboardShortcut(.space, modifiers: [])
            MasterVolume().frame(width: compact ? 110 : 180)
            Menu("Atmosphere", systemImage: "square.grid.2x2") {
                ForEach(Catalog.templates) { template in
                    Button(template.name) { model.start(template) }
                }
                if !model.presets.isEmpty { Divider() }
                ForEach(model.presets) { preset in Button(preset.name) { model.start(preset) } }
            }
            .fixedSize()
            FocusMenu()
            SleepTimerMenu()
            Button("Studio", systemImage: "slider.horizontal.3", action: openStudio).iconOnly(compact)
            Button("Full Screen", systemImage: "arrow.up.left.and.arrow.down.right") {
                NSApp.keyWindow?.toggleFullScreen(nil)
            }
            .keyboardShortcut("f", modifiers: [.command, .control])
            .iconOnly(compact)
        }
    }

    private func reveal() {
        controlsVisible = true
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(3.5))
            if !Task.isCancelled && !overControls && !NSWorkspace.shared.isVoiceOverEnabled {
                controlsVisible = false
                NSCursor.setHiddenUntilMouseMoves(true)
            }
        }
    }
}
