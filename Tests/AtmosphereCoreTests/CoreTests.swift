import Testing
import Foundation
import AVFoundation
@testable import AtmosphereCore

private func rms(_ samples: [Float]) -> Float {
    (samples.reduce(0) { $0 + $1 * $1 } / Float(max(samples.count, 1))).squareRoot()
}

private func tone(_ amplitude: Float, frames: Int = 44_100) -> [[Float]] {
    let channel = (0..<frames).map { amplitude * Float(sin(2 * .pi * 441 * Double($0) / 44_100)) }
    return [channel, channel]
}

@MainActor private func settle(_ engine: AudioEngine) {
    for _ in 0..<40 { engine.advance(by: 0.05) }
}

@MainActor private func model() throws -> (AppModel, AudioEngine) {
    let engine = try AudioEngine(manualRendering: true)
    let defaults = UserDefaults(suiteName: URL.temporaryDirectory.appending(path: "test-\(UUID().uuidString)").path)!
    return (AppModel(container: try Store.container(inMemory: true), engine: engine, defaults: defaults), engine)
}

@Test func templatesAreCompleteAndValid() {
    #expect(Catalog.templates.count == 17)
    let scenes = Set(Catalog.scenes.map(\.id))
    for scene in scenes { #expect(Catalog.sceneURL(scene) != nil) }
    for template in Catalog.templates {
        #expect(scenes.contains(template.visualID))
        #expect(template.layers.count >= 2)
        for layer in template.layers { #expect(Catalog.sound(layer.soundID) != nil) }
    }
}

@Test(arguments: Catalog.sounds.map(\.id))
func everySoundIsAudibleBoundedAndSeamless(id: String) {
    let loop = Synth.loop(for: id, seconds: 12)
    for channel in loop {
        #expect(channel.allSatisfy { $0.isFinite && abs($0) <= 0.91 })
        #expect(rms(channel) > 0.005)
        // The jump across the loop point is no bigger than the jumps inside the loop.
        let largest = zip(channel, channel.dropFirst()).map { abs($1 - $0) }.max()!
        #expect(abs(channel.first! - channel.last!) <= largest)
    }
}

@Test @MainActor func layersMixAndVolumesAreIndependent() throws {
    let engine = try AudioEngine(manualRendering: true)
    for id in ["a", "b", "c"] { try engine.add(id, source: .samples(tone(0.1)), volume: 1) }
    engine.masterVolume = 1
    try engine.play()
    settle(engine)
    let all = rms(try engine.render(frames: 44_100))
    engine.setVolume(0, for: "a")
    settle(engine)
    let two = rms(try engine.render(frames: 44_100))
    #expect(engine.volume(of: "b") == 1)
    #expect(abs(two / all - 2.0 / 3.0) < 0.05)
    engine.masterVolume = 0.5
    settle(engine)
    #expect(abs(rms(try engine.render(frames: 44_100)) / two - 0.5) < 0.05)
}

@Test @MainActor func limiterPreventsClipping() throws {
    let engine = try AudioEngine(manualRendering: true)
    for id in ["a", "b", "c", "d"] { try engine.add(id, source: .samples(tone(0.8)), volume: 1) }
    engine.masterVolume = 1
    try engine.play()
    settle(engine)
    _ = try engine.render(frames: 44_100)
    #expect(try engine.render(frames: 44_100).map(abs).max()! <= 1.02)
}

@Test @MainActor func pauseFadesOutThenStops() throws {
    let engine = try AudioEngine(manualRendering: true)
    try engine.add("a", source: .samples(tone(0.2)), volume: 1)
    try engine.play()
    settle(engine)
    engine.pause()
    engine.advance(by: 0.1)
    #expect(!engine.isSettled)
    settle(engine)
    #expect(engine.isSettled)
}

@Test func sleepTimerFadesToZero() {
    let now = Date(timeIntervalSince1970: 0)
    let timer = SleepTimer(duration: 60, fade: 20, now: now)
    #expect(timer.gain(at: now) == 1)
    #expect(timer.gain(at: now + 50) == 0.5)
    #expect(timer.gain(at: now + 61) == 0)
    #expect(timer.remaining(at: now + 61) == 0)
}

@Test @MainActor func sleepTimerStopsPlayback() async throws {
    let (app, _) = try model()
    app.startSleepTimer(minutes: 1)
    await app.loading?.value
    #expect(app.isPlaying)
    app.tick(now: .now + 120, elapsed: 0.1)
    #expect(!app.isPlaying)
    #expect(app.sleepTimer == nil)
}

@Test @MainActor func presetsSaveRestoreRenameDuplicateDelete() async throws {
    let (app, engine) = try model()
    let template = Catalog.templates[2]
    app.start(template)
    var layer = app.mix.layers[0]
    layer.volume = 0.12
    app.update(layer)
    app.savePreset(named: "Mine")
    let saved = try #require(app.presets.first)

    app.start(Catalog.templates[0])
    app.start(saved)
    await app.loading?.value
    #expect(app.mix.layers[0].volume == 0.12)
    #expect(engine.layerIDs == Set(template.layers.map(\.soundID)))
    #expect(Catalog.templates[2].layers[0].volume != 0.12)

    app.rename(saved, to: "Renamed")
    app.duplicate(saved)
    #expect(app.presets.map(\.name) == ["Renamed", "Renamed Copy"])
    app.delete(saved)
    #expect(app.presets.count == 1)
    #expect(app.origin == .custom)
}

@Test @MainActor func visualChangeLeavesAudioAlone() async throws {
    let (app, engine) = try model()
    app.start(Catalog.templates[4])
    await app.loading?.value
    let layers = engine.layerIDs
    app.setVisual("forest")
    #expect(app.isPlaying)
    #expect(engine.layerIDs == layers)
}

@Test @MainActor func importedAudioPlaysAndSurvivesGoingMissing() async throws {
    let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).wav")
    do {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4410)!
        buffer.frameLength = 4410
        try file.write(from: buffer)
    }
    let (app, engine) = try model()
    app.importSound(from: url)
    let imported = try #require(app.imports.first)
    app.addSound(imported.id)
    await app.loading?.value
    #expect(engine.contains(imported.id))

    try FileManager.default.removeItem(at: url)
    app.removeSound(imported.id)
    await app.loading?.value
    for _ in 0..<40 { app.tick(elapsed: 0.05) }
    app.addSound(imported.id)
    await app.loading?.value
    #expect(app.missing == [imported.id])

    app.importSound(from: URL.temporaryDirectory.appending(path: "nope.txt"))
    #expect(app.errorMessage != nil)
}
