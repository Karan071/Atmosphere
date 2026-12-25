@preconcurrency import AVFoundation
import AudioToolbox
import AudioGuard

/// Multi-layer looping playback with click-free gain ramps.
///
/// Graph: one player node per layer → bus (master, transport and sleep gain) → peak limiter → output.
/// Ramps move only when `advance(by:)` is called, which keeps them deterministic under test.
@MainActor
public final class AudioEngine {
    public enum Source {
        case samples([[Float]])
        /// Used as it is, not copied. Must be in the format `buffer(from:)` makes.
        case buffer(AVAudioPCMBuffer)
        case file(URL)
    }

    private final class Voice {
        let node = AVAudioPlayerNode()
        var buffer: AVAudioPCMBuffer?
        var file: AVAudioFile?
        var gain: Float = 0
        var target: Float = 0
        var removing = false
        var started = false
        var generation = 0
    }

    private let engine = AVAudioEngine()
    private let bus = AVAudioMixerNode()
    private let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter,
        componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
    private nonisolated static let format = AVAudioFormat(standardFormatWithSampleRate: Synth.sampleRate, channels: 2)!
    private var format: AVAudioFormat { Self.format }
    private let manual: Bool
    private var voices: [String: Voice] = [:]
    private var transportGain: Float = 0
    private var configurationObserver: NSObjectProtocol?

    public private(set) var isPlaying = false
    public var masterVolume = Float(DefaultConfig.masterVolume)
    /// Extra attenuation used by the sleep timer.
    public var sleepGain: Float = 1
    /// Extra attenuation used by the wake-up fade-in.
    public var wakeGain: Float = 1

    /// Called when playback stopped by itself, because the audio device changed and would not start again.
    public var onFailure: (Error) -> Void = { _ in }
    /// Starts one player. Replaced in tests, to act as hardware that does not respond.
    var startNode: (AVAudioPlayerNode) throws -> Void = { try AudioGuard.play($0) }

    /// Longest file held in memory; longer ones are streamed from disk.
    private let bufferedSeconds = 120.0

    public init(manualRendering: Bool = false) throws {
        manual = manualRendering
        if manual {
            try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
        }
        engine.attach(bus)
        engine.attach(limiter)
        engine.connect(bus, to: limiter, format: format)
        engine.connect(limiter, to: engine.mainMixerNode, format: format)
        bus.outputVolume = 0
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.recover() }
        }
    }

    public var layerIDs: Set<String> { Set(voices.filter { !$0.value.removing }.keys) }

    public func volume(of id: String) -> Float? { voices[id]?.target }

    public func contains(_ id: String) -> Bool { voices[id].map { !$0.removing } ?? false }

    /// Adds a layer, or does nothing if it is already loaded.
    public func add(_ id: String, source: Source, volume: Float) throws {
        if let voice = voices[id] {
            voice.removing = false
            voice.target = volume
            return
        }
        let voice = Voice()
        let nodeFormat: AVAudioFormat
        switch source {
        case .samples(let channels):
            voice.buffer = try Self.buffer(from: channels)
            nodeFormat = format
        case .buffer(let buffer):
            voice.buffer = buffer
            nodeFormat = format
        case .file(let url):
            let file = try AVAudioFile(forReading: url)
            guard file.length > 0 else { throw CocoaError(.fileReadCorruptFile) }
            nodeFormat = file.processingFormat
            if Double(file.length) / nodeFormat.sampleRate <= bufferedSeconds,
               let buffer = AVAudioPCMBuffer(pcmFormat: nodeFormat, frameCapacity: AVAudioFrameCount(file.length)) {
                try file.read(into: buffer)
                voice.buffer = buffer
            } else {
                voice.file = file
            }
        }
        voice.target = volume
        engine.attach(voice.node)
        do { try AudioGuard.connect(voice.node, to: bus, in: engine, format: nodeFormat) }
        catch {
            engine.detach(voice.node)
            throw error
        }
        voice.node.volume = 0
        voices[id] = voice
        // If this fails, `play()` tries again and reports it.
        if engine.isRunning { try? start(voice) }
    }

    public func setVolume(_ volume: Float, for id: String) { voices[id]?.target = volume }

    /// Fades a layer out; it is detached once silent.
    public func remove(_ id: String) {
        guard let voice = voices[id] else { return }
        if isPlaying {
            voice.removing = true
            voice.target = 0
        } else {
            detach(id)
        }
    }

    /// AVAudioEngine locks internally, so starting it from another thread is safe.
    private struct Starter: @unchecked Sendable {
        let engine: AVAudioEngine
        func start() {
            engine.prepare()
            try? engine.start()
        }
    }

    /// Wakes the audio hardware away from the main thread, which can take a third of a second.
    /// A failure is left for `play()` to report.
    func wake() async {
        guard !engine.isRunning else { return }
        let starter = Starter(engine: engine)
        await Task.detached(priority: .userInitiated) { starter.start() }.value
    }

    public func play() throws {
        if !engine.isRunning {
            engine.prepare()
            try engine.start()
        }
        do { try voices.values.forEach(start) }
        catch {
            // Clean, so that the next attempt starts from the beginning.
            isPlaying = false
            transportGain = 0
            bus.outputVolume = 0
            engine.stop()
            rewind()
            throw error
        }
        isPlaying = true
    }

    public func pause() { isPlaying = false }

    /// True while a fade still has work to do.
    public var isSettled: Bool {
        !isPlaying && transportGain == 0 && !engine.isRunning
    }

    /// True while playing with every level where it should be.
    var isSteady: Bool {
        isPlaying && transportGain == 1 && voices.values.allSatisfy { !$0.removing && $0.gain == $0.target }
    }

    public func advance(by dt: Double) {
        let step = Float(dt / 0.6)
        func approach(_ value: Float, _ target: Float) -> Float {
            value < target ? min(value + step, target) : max(value - step, target)
        }
        transportGain = approach(transportGain, isPlaying ? 1 : 0)
        for (id, voice) in voices {
            voice.gain = approach(voice.gain, voice.target)
            if voice.node.volume != voice.gain { voice.node.volume = voice.gain }
            if voice.removing && voice.gain == 0 { detach(id) }
        }
        let output = transportGain * masterVolume * sleepGain * wakeGain
        if bus.outputVolume != output { bus.outputVolume = output }
        if !isPlaying && transportGain == 0 && engine.isRunning { engine.pause() }
    }

    /// Offline rendering, for tests.
    public func render(frames: Int) throws -> [Float] {
        precondition(manual)
        let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096)!
        var out: [Float] = []
        while out.count < frames, engine.isRunning {
            guard try engine.renderOffline(4096, to: buffer) == .success else { break }
            out += UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
        }
        return out
    }

    nonisolated static func buffer(from channels: [[Float]]) throws -> AVAudioPCMBuffer {
        let frames = channels.first?.count ?? 0
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        buffer.frameLength = AVAudioFrameCount(frames)
        for channel in 0..<2 {
            channels[min(channel, channels.count - 1)].withUnsafeBufferPointer {
                buffer.floatChannelData![channel].update(from: $0.baseAddress!, count: frames)
            }
        }
        return buffer
    }

    private func start(_ voice: Voice) throws {
        guard !voice.started else { return }
        if let buffer = voice.buffer {
            voice.node.scheduleBuffer(buffer, at: nil, options: .loops, completionHandler: nil)
        } else {
            // Keep two passes queued so a streamed file restarts without a gap.
            enqueueFile(voice)
            enqueueFile(voice)
        }
        do { try startNode(voice.node) }
        catch {
            rewind(voice)
            throw error
        }
        voice.started = true
    }

    /// Clears what is queued, so the voice can start afresh.
    private func rewind(_ voice: Voice) {
        voice.generation += 1
        voice.node.stop()
        voice.started = false
    }

    private func rewind() { voices.values.forEach(rewind) }

    private func enqueueFile(_ voice: Voice) {
        guard let file = voice.file else { return }
        let generation = voice.generation
        let token = ObjectIdentifier(voice)
        voice.node.scheduleFile(file, at: nil, completionCallbackType: .dataConsumed) { @Sendable [weak self] _ in
            Task { @MainActor in
                guard let self, let voice = self.voices.values.first(where: { ObjectIdentifier($0) == token }),
                      voice.generation == generation else { return }
                self.enqueueFile(voice)
            }
        }
    }

    private func detach(_ id: String) {
        guard let voice = voices.removeValue(forKey: id) else { return }
        voice.generation += 1
        voice.node.stop()
        engine.detach(voice.node)
    }

    /// The output device changed: the engine has stopped, so rebuild the schedule.
    private func recover() {
        rewind()
        guard isPlaying else { return }
        do { try play() } catch { onFailure(error) }
    }
}
