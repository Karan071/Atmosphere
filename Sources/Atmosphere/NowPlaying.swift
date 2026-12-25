import AppKit
import MediaPlayer
import AtmosphereCore

/// Media keys, headphone buttons and the Now Playing panel in Control Center.
@MainActor final class NowPlaying {
    static let shared = NowPlaying()
    static let key = "mediaKeys"
    static var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    private var model: AppModel?
    private var targets: [(MPRemoteCommand, Any)] = []

    func start(_ model: AppModel) {
        self.model = model
        refresh()
        observe()
    }

    /// Applies the switch in Settings.
    func refresh() {
        if Self.isOn { connect() } else { disconnect() }
        update()
    }

    private func observe() {
        withObservationTracking {
            _ = (model?.isPlaying, model?.mixName, model?.visualID)
        } onChange: {
            // Fires just before the change, so read the new values on the next turn.
            Task { @MainActor in
                self.update()
                self.observe()
            }
        }
    }

    private func connect() {
        guard targets.isEmpty else { return }
        let center = MPRemoteCommandCenter.shared()
        func add(_ command: MPRemoteCommand, _ action: @escaping @MainActor @Sendable (AppModel) -> Void) {
            command.isEnabled = true
            // The system may call this from any thread.
            targets.append((command, command.addTarget { @Sendable _ in
                Task { @MainActor in NowPlaying.shared.model.map(action) }
                return .success
            }))
        }
        add(center.playCommand) { $0.play() }
        add(center.pauseCommand) { $0.pause() }
        add(center.togglePlayPauseCommand) { $0.togglePlay() }
        add(center.nextTrackCommand) { $0.step(1) }
        add(center.previousTrackCommand) { $0.step(-1) }
    }

    private func disconnect() {
        for (command, target) in targets {
            command.removeTarget(target)
            command.isEnabled = false
        }
        targets = []
    }

    private func update() {
        let center = MPNowPlayingInfoCenter.default()
        guard Self.isOn, let model else {
            center.nowPlayingInfo = nil
            center.playbackState = .stopped
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: model.mixName,
            MPMediaItemPropertyArtist: "Atmosphere",
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyPlaybackRate: model.isPlaying ? 1.0 : 0.0,
        ]
        let scene = model.visualID
        if SceneImages.cached(scene, large: false) == nil {
            // Comes back with the picture once it is decoded.
            Task { if await SceneImages.load(scene, large: false) != nil, model.visualID == scene { update() } }
        }
        if let image = SceneImages.cached(scene, large: false)?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            info[MPMediaItemPropertyArtwork] = Self.artwork(image)
        }
        center.nowPlayingInfo = info
        center.playbackState = model.isPlaying ? .playing : .paused
    }

    /// Outside the main actor, because the system asks for the picture on its own thread.
    private nonisolated static func artwork(_ image: CGImage) -> MPMediaItemArtwork {
        let size = CGSize(width: image.width, height: image.height)
        return MPMediaItemArtwork(boundsSize: size) { _ in NSImage(cgImage: image, size: size) }
    }
}
