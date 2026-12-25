import SwiftUI
import AtmosphereCore

struct PlayerView: View {
    @Environment(AppModel.self) private var model
    let close: () -> Void
    let openStudio: () -> Void
    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var overControls = false

    var body: some View {
        ZStack(alignment: .bottom) {
            SceneView(id: model.mix.visualID, animated: true)
                .id(model.mix.visualID)
                .transition(.opacity)
                .ignoresSafeArea()
            controls
                .opacity(controlsVisible ? 1 : 0)
        }
        .animation(.easeInOut(duration: 1), value: model.mix.visualID)
        .animation(.easeInOut(duration: 0.3), value: controlsVisible)
        .onContinuousHover { phase in
            if case .active = phase { reveal() }
        }
        .onTapGesture { reveal() }
        .onAppear { reveal() }
        .onDisappear { hideTask?.cancel() }
    }

    private var summary: String {
        if case .template(let id) = model.origin, let template = Catalog.templates.first(where: { $0.id == id }) {
            return template.summary
        }
        return model.mix.layers.map { model.info(for: $0.soundID).name }.joined(separator: " · ")
    }

    private var controls: some View {
        VStack(spacing: 14) {
            VStack(spacing: 4) {
                Text(model.mix.name).font(.largeTitle.bold())
                Text(summary).foregroundStyle(.secondary)
            }
            HStack(spacing: 18) {
                Button("Back", systemImage: "chevron.left", action: close).keyboardShortcut(.cancelAction)
                PlayButton(size: 46).keyboardShortcut(.space, modifiers: [])
                MasterVolume().frame(width: 180)
                Menu("Atmosphere", systemImage: "square.grid.2x2") {
                    ForEach(Catalog.templates) { template in
                        Button(template.name) { model.start(template) }
                    }
                    if !model.presets.isEmpty { Divider() }
                    ForEach(model.presets) { preset in Button(preset.name) { model.start(preset) } }
                }
                .fixedSize()
                SleepTimerMenu()
                Button("Studio", systemImage: "slider.horizontal.3", action: openStudio)
                Button("Full Screen", systemImage: "arrow.up.left.and.arrow.down.right") {
                    NSApp.keyWindow?.toggleFullScreen(nil)
                }
                .keyboardShortcut("f", modifiers: [.command, .control])
            }
        }
        .padding(20)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: 18))
        .padding(28)
        .onHover { overControls = $0 }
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
