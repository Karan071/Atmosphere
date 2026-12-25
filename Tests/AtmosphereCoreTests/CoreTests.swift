import Testing
import Foundation
import Observation
import AVFoundation
import AudioGuard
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

@Test func livingMixStaysWithinBounds() {
    for second in stride(from: 0.0, to: 600, by: 3) {
        #expect((0.76...1.24).contains(LivingMix.factor(for: "rain", at: second)))
    }
}

@Test func windDownQuietensSharpSoundsOnly() {
    let start = Date.now
    let timer = SleepTimer(duration: 3600, now: start)
    #expect(timer.windDown(at: start) == 0)
    #expect(timer.windDown(at: start.addingTimeInterval(3300)) == 0.5)
    #expect(timer.windDown(at: start.addingTimeInterval(3600)) == 1)
    #expect(WindDown.factor(for: "birds", progress: 1) < 0.2)
    #expect(WindDown.factor(for: "brownNoise", progress: 1) == 1)
}

@Test func visualsFollowTheSound() {
    var mix = Mix(name: "x", visualID: "rainWindow", layers: [Layer(soundID: "rain", volume: 1)])
    let loud = SceneResponse(layers: mix.layers)
    mix.layers[0].muted = true
    #expect(loud.rain > 1)
    #expect(SceneResponse(layers: mix.layers).rain < 0.5)
    #expect(loud.fire == 1)
}

/// A view that shows the scene must not redraw for each step of a slider, or dragging one freezes the window.
@Test @MainActor func levelsDoNotRedrawTheScene() throws {
    final class Flag: @unchecked Sendable { var raised = false }
    let (app, _) = try model()
    app.start(Catalog.templates[0])
    let scene = Flag(), volume = Flag()
    withObservationTracking { _ = (app.mixName, app.visualID, app.soundIDs, app.isPlaying) } onChange: { scene.raised = true }
    withObservationTracking { _ = app.masterVolume } onChange: { volume.raised = true }
    app.setMaster(0.123)
    var layer = app.mix.layers[0]
    layer.volume = 0.321
    app.update(layer)
    #expect(volume.raised)
    #expect(!scene.raised)
    #expect(app.mix.masterVolume == 0.123)
    #expect(app.mix.layers[0].volume == 0.321)
    app.removeSound(layer.soundID)
    #expect(scene.raised)
}

@Test @MainActor func everySoundInAMixLoads() async throws {
    let (app, engine) = try model()
    let template = try #require(Catalog.templates.max { $0.layers.count < $1.layers.count })
    app.start(template)
    await app.loading?.value
    #expect(engine.layerIDs == Set(template.layers.filter(\.enabled).map(\.soundID)))
    #expect(engine.isPlaying)
}

@Test @MainActor func habitsRememberLevelsAndFavorites() throws {
    let engine = try AudioEngine(manualRendering: true)
    let defaults = UserDefaults(suiteName: URL.temporaryDirectory.appending(path: "test-\(UUID().uuidString)").path)!
    let model = AppModel(container: try Store.container(inMemory: true), engine: engine, defaults: defaults)
    let template = Catalog.templates[0], other = Catalog.templates[1]

    model.start(template)
    #expect(model.habits.isEmpty, "Nothing is learned while the feature is off")

    defaults.set(true, forKey: SmartFeature.habits.rawValue)
    model.start(template)
    model.start(template)
    var layer = model.mix.layers[0]
    layer.volume = 0.11
    model.update(layer)
    model.start(other)
    model.start(template)
    #expect(model.mix.layers[0].volume == 0.11)
    let hour = Calendar.current.component(.hour, from: .now)
    #expect(model.habits.favorite(hour: hour) == .template(template.id))

    model.restoreDefaults()
    model.start(other)
    model.start(template)
    #expect(model.mix.layers == template.layers)
    model.forgetHabits()
    #expect(model.habits.isEmpty)
}

private let recorded = ["rain", "lightRain", "thunder", "wind", "breeze", "waves", "stream", "leaves", "birds",
                        "seagulls", "crickets", "fireplace", "cafe", "train"]

@Test(arguments: recorded)
func recordingsLoopCleanly(id: String) {
    #expect(SoundLibrary.url(for: id) != nil)
    let loop = SoundLibrary.loop(for: id)
    #expect(loop.count == 2)
    for channel in loop {
        #expect(channel.count > Int(55 * Synth.sampleRate))
        var peak: Float = 0, largest: Float = 0, sum: Float = 0, previous = channel[0]
        channel.withUnsafeBufferPointer { samples in
            for s in samples {
                peak = max(peak, abs(s))
                largest = max(largest, abs(s - previous))
                sum += s * s
                previous = s
            }
        }
        #expect(peak <= 0.91)
        #expect((sum / Float(channel.count)).squareRoot() > 0.02)
        #expect(abs(channel.first! - channel.last!) <= largest)
    }
}

@Test func pomodoroRunsItsPhasesInOrder() {
    let start = Date(timeIntervalSince1970: 0)
    var settings = PomodoroSettings()
    settings.rounds = 2
    var timer = PomodoroTimer(settings: settings, now: start)
    #expect(timer.remaining(at: start + 60) == 24 * 60)
    timer.pause(at: start + 60)
    #expect(timer.remaining(at: start + 9999) == 24 * 60)
    timer.resume(at: start + 1000)
    #expect(timer.remaining(at: start + 1060) == 23 * 60)
    var seen: [PomodoroTimer.Phase] = []
    for _ in 0..<4 {
        timer.advance(at: start)
        seen.append(timer.phase)
    }
    #expect(seen == [.shortBreak, .work, .longBreak, .work])
    #expect(timer.round == 1)
}

@Test @MainActor func breaksChangeTheSceneAndWorkRestoresIt() async throws {
    let (app, _) = try model()
    var chimes = 0
    app.chime = { chimes += 1 }
    app.start(Catalog.templates[0])
    var layer = app.mix.layers[0]
    layer.volume = 0.13
    app.update(layer)
    let mix = app.mix, recents = app.recents, now = Date.now
    app.pomodoroSettings.breakScene = .scene(.template(Catalog.templates[3].id))
    app.startPomodoro(now: now)
    app.clockTick(now: now + 24 * 60)
    #expect(app.pomodoro?.phase == .work)
    app.clockTick(now: now + 25 * 60)
    #expect(app.pomodoro?.phase == .shortBreak)
    #expect(app.origin == .template(Catalog.templates[3].id))
    app.clockTick(now: now + 30 * 60)
    #expect(app.mix == mix)
    #expect(app.recents == recents)
    #expect(chimes == 2)

    app.pomodoroSettings.breakScene = .silence
    app.startPomodoro(now: now)
    app.nextPomodoroPhase(now: now)
    #expect(!app.isPlaying)
    app.nextPomodoroPhase(now: now)
    #expect(app.isPlaying)
    app.nextPomodoroPhase(now: now)
    app.stopPomodoro()
    #expect(!app.isPlaying && app.mix == mix)

    // A sleep timer that runs out also ends the focus timer, so nothing starts again later.
    app.startPomodoro(now: now)
    app.startSleepTimer(minutes: 1)
    app.tick(now: .now + 120, elapsed: 0.1)
    #expect(app.pomodoro == nil && !app.isPlaying)
    await app.loading?.value
}

@Test func schedulesFireOnceOnTheirDays() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Asia/Kolkata"))
    func at(_ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second))!
    }
    var schedule = Schedule(scene: .template("rainy-library"))
    schedule.days = [2] // Monday; 28 December 2026 is one.
    #expect(schedule.next(after: at(25, 12, 0), calendar: calendar) == at(28, 7, 0))
    #expect(schedule.isDue(after: at(28, 6, 59, 59), now: at(28, 7, 0), calendar: calendar))
    #expect(!schedule.isDue(after: at(28, 7, 0), now: at(28, 7, 0, 1), calendar: calendar))
    #expect(!schedule.isDue(after: at(29, 6, 59, 59), now: at(29, 7, 0), calendar: calendar))
    #expect(schedule.isDue(after: at(28, 6, 0), now: at(28, 7, 4), calendar: calendar), "A short delay still plays")
    #expect(!schedule.isDue(after: at(28, 1, 0), now: at(28, 10, 0), calendar: calendar), "A start missed while asleep is skipped")
    schedule.days = []
    #expect(schedule.next(after: at(25, 12, 0), calendar: calendar) == nil)
}

@Test @MainActor func scheduledScenesRiseFromSilence() async throws {
    let engine = try AudioEngine(manualRendering: true)
    let defaults = UserDefaults(suiteName: URL.temporaryDirectory.appending(path: "test-\(UUID().uuidString)").path)!
    let app = AppModel(container: try Store.container(inMemory: true), engine: engine, defaults: defaults)
    let parts = Calendar.current.dateComponents([.hour, .minute], from: .now + 120)
    var schedule = Schedule(scene: .template(Catalog.templates[1].id))
    schedule.hour = parts.hour!
    schedule.minute = parts.minute!
    schedule.fadeIn = 10
    app.schedules = [schedule]
    let due = try #require(schedule.next(after: .now))
    app.clockTick(now: due)
    #expect(!app.isPlaying, "Nothing starts while the feature is off")

    defaults.set(true, forKey: SmartFeature.schedules.rawValue)
    app.clockTick(now: due - 1)
    app.clockTick(now: due)
    await app.loading?.value
    #expect(app.isPlaying && app.isWaking)
    #expect(app.origin == schedule.scene)
    #expect(engine.wakeGain < 0.01)
    app.tick(now: due + 300, elapsed: 0.1)
    #expect(engine.wakeGain == 0.25)
    app.tick(now: due + 600, elapsed: 0.1)
    #expect(engine.wakeGain == 1 && !app.isWaking)

    let again = AppModel(container: try Store.container(inMemory: true), engine: try AudioEngine(manualRendering: true), defaults: defaults)
    #expect(again.schedules == [schedule])
}

@Test @MainActor func listeningIsCountedOnlyWhenOnAndPlaying() async throws {
    let defaults = UserDefaults(suiteName: URL.temporaryDirectory.appending(path: "test-\(UUID().uuidString)").path)!
    let app = AppModel(container: try Store.container(inMemory: true), engine: try AudioEngine(manualRendering: true), defaults: defaults)
    let noon = Calendar.current.startOfDay(for: .now) + 12 * 3600
    func listen(from: Double, to: Double) { for s in stride(from: from, through: to, by: 1) { app.tick(now: noon + s, elapsed: 0.1) } }
    app.start(Catalog.templates[0])
    await app.loading?.value
    listen(from: 0, to: 60)
    #expect(app.stats.isEmpty)
    defaults.set(true, forKey: SmartFeature.stats.rawValue)
    listen(from: 100, to: 160)
    listen(from: 4000, to: 4060) // The gap between, as when the Mac sleeps, does not count.
    app.pause()
    listen(from: 4061, to: 4100)
    #expect(abs(app.stats.total - 120) < 1)
    let week = app.stats.recent(7, until: noon)
    #expect(week.count == 7 && week.last?.seconds == app.stats.total)
    app.clearStats()
    #expect(app.stats.isEmpty)
}

@Test @MainActor func sharedMixesRoundTripAndAreChecked() throws {
    let (app, _) = try model()
    var mix = Catalog.templates[0].mix
    mix.name = "Mine"
    mix.layers.append(Layer(soundID: "import-secret"))
    let file = try MixFile(sharing: mix)
    #expect(!String(decoding: try file.data(), as: UTF8.self).contains("import-secret"))
    let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).atmosphere")
    try file.data().write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    #expect(try app.importMix(from: url) == "Mine")
    #expect(try app.importMix(from: url) == "Mine 2")
    #expect(app.presets.first?.mix?.layers == Catalog.templates[0].layers)
    #expect(!app.isPlaying)

    func read(_ json: String) throws -> Mix { try MixFile(data: Data(json.utf8)).mix }
    let layer = #"{"soundID":"rain","volume":99,"enabled":true,"muted":false}"#
    let odd = try read(#"{"version":1,"mix":{"name":"x","visualID":"../../etc","masterVolume":50,"layers":[\#(layer),\#(layer)]}}"#)
    #expect(odd.layers == [Layer(soundID: "rain", volume: 1)])
    #expect(odd.visualID == "abstract" && odd.masterVolume == DefaultConfig.masterVolume)
    #expect(throws: MixFile.Problem.self) { try read("not json") }
    #expect(throws: MixFile.Problem.newer) { try read(#"{"version":2}"#) }
    #expect(throws: MixFile.Problem.empty) { try read(#"{"version":1,"mix":{"name":"x","visualID":"ocean","masterVolume":1,"layers":[]}}"#) }
}

@Test @MainActor func searchSortAndStep() throws {
    #expect(Catalog.search("").count == Catalog.templates.count)
    #expect(Catalog.search("OCEAN").contains { $0.id == "ocean-escape" })
    #expect(Catalog.search("thunder rain").contains { $0.id == "rainy-library" }, "Sounds are searched too")
    #expect(Catalog.search("birds", category: "Sakura").allSatisfy { $0.category == "Sakura" })
    #expect(Catalog.search("zzz").isEmpty)
    let last = Catalog.templates.last!
    #expect(TemplateOrder.favorites.sort(Catalog.templates, favorites: [last.id]).first == last)
    #expect(TemplateOrder.name.sort(Catalog.templates, favorites: []).count == Catalog.templates.count)

    let (app, _) = try model()
    app.start(last)
    app.step(1)
    #expect(app.origin == .template(Catalog.templates[0].id))
    app.step(-1)
    #expect(app.origin == .template(last.id))
}

@Test @MainActor func audioThatDoesNotRespondIsAnErrorNotACrash() async throws {
    // Raises a real AVFAudio exception, because the player belongs to no engine.
    #expect(throws: (any Error).self) { try AudioGuard.play(AVAudioPlayerNode()) }

    let (app, audio) = try model()
    let working = audio.startNode
    audio.startNode = { _ in throw CocoaError(.featureUnsupported) }
    app.start(Catalog.templates[0])
    await app.loading?.value
    #expect(!app.isPlaying && !audio.isPlaying)
    #expect(app.errorMessage != nil)

    audio.startNode = working
    app.play()
    await app.loading?.value
    #expect(app.isPlaying && audio.isPlaying)
    for _ in 0..<40 { app.tick(elapsed: 0.05) }
    #expect(rms(try audio.render(frames: 44_100)) > 0.001, "Sound comes back once the device responds")
}

@Test @MainActor func aSleepTimerThatRanOutWhilePausedDoesNotStopTheNextPlay() async throws {
    let (app, _) = try model()
    app.startSleepTimer(minutes: 0.001)
    app.pause()
    await app.loading?.value
    try await Task.sleep(for: .milliseconds(120))
    app.play()
    await app.loading?.value
    app.tick(elapsed: 0.1)
    #expect(app.isPlaying && app.sleepTimer == nil)
}

@Test @MainActor func damagedPreferencesDoNotStopTheApp() throws {
    let defaults = UserDefaults(suiteName: URL.temporaryDirectory.appending(path: "test-\(UUID().uuidString)").path)!
    for key in ["session", "pomodoro", "schedules", "habits", "listening"] { defaults.set(Data("{broken".utf8), forKey: key) }
    let app = AppModel(container: try Store.container(inMemory: true), engine: try AudioEngine(manualRendering: true), defaults: defaults)
    #expect(app.origin == .template(Catalog.templates[0].id))
    #expect(app.schedules.isEmpty && app.stats.isEmpty && app.pomodoroSettings == PomodoroSettings())
}

@Test @MainActor func unusualAudioFilesImportOrExplainWhyNot() async throws {
    let (app, engine) = try model()
    func file(_ rate: Double, _ channels: AVAudioChannelCount, frames: AVAudioFrameCount) throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).wav")
        let layout = AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | channels)!
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channelLayout: layout)
        let out = try AVAudioFile(forWriting: url, settings: format.settings)
        if frames > 0 {
            let buffer = AVAudioPCMBuffer(pcmFormat: out.processingFormat, frameCapacity: frames)!
            buffer.frameLength = frames
            try out.write(from: buffer)
        }
        return url
    }
    let urls = [try file(8_000, 1, frames: 800), try file(192_000, 2, frames: 4_000), try file(48_000, 6, frames: 4_800), try file(44_100, 1, frames: 1)]
    defer { urls.forEach { try? FileManager.default.removeItem(at: $0) } }
    urls.forEach(app.importSound)
    #expect(app.imports.count == urls.count && app.errorMessage == nil)
    for sound in app.imports { app.addSound(sound.id) }
    app.play()
    await app.loading?.value
    #expect(app.isPlaying)
    #expect(engine.layerIDs.union(app.missing).isSuperset(of: app.imports.map(\.id)), "Each one plays or is marked")

    app.importSound(from: try file(44_100, 1, frames: 0))
    #expect(app.errorMessage != nil)
}

@Test @MainActor func editsAreKeptWhenAnotherSceneIsChosen() async throws {
    let defaults = UserDefaults(suiteName: URL.temporaryDirectory.appending(path: "test-\(UUID().uuidString)").path)!
    let container = try Store.container(inMemory: true)
    let app = AppModel(container: container, engine: try AudioEngine(manualRendering: true), defaults: defaults)
    let scene = AppModel.Origin.template(Catalog.templates[0].id), other = AppModel.Origin.template(Catalog.templates[1].id)
    app.start(scene)
    #expect(!app.isEdited)
    var layer = app.layers[0]
    layer.volume = 0.07
    app.update(layer)
    app.setVisual("ocean")
    let edited = app.mix
    #expect(app.isEdited)

    app.start(scene)
    #expect(app.mix == edited, "Playing the same scene again keeps the edits")
    app.start(other)
    #expect(!app.isEdited)
    let again = AppModel(container: container, engine: try AudioEngine(manualRendering: true), defaults: defaults)
    again.start(scene)
    #expect(again.mix == edited, "Kept after quitting too")
    app.start(scene)
    #expect(app.mix == edited)
    app.restoreDefaults()
    #expect(!app.isEdited && app.layers == Catalog.templates[0].layers)
    app.start(other)
    app.start(scene)
    #expect(!app.isEdited)

    // Your own mixes: renamed while an edit is waiting, then saved.
    app.savePreset(named: "Mine")
    let mine = try #require(app.presets.first)
    app.removeSound(app.layers[0].soundID)
    app.start(other)
    app.rename(mine, to: "Renamed")
    app.start(mine)
    #expect(app.isEdited && app.mixName == "Renamed")
    app.saveChanges()
    #expect(!app.isEdited)
    await app.loading?.value
}

@Test @MainActor func clickingTheScenePlayingPausesIt() async throws {
    let (app, _) = try model()
    let scene = AppModel.Origin.template(Catalog.templates[2].id)
    app.choose(scene)
    #expect(app.isPlaying(scene))
    app.choose(scene)
    #expect(!app.isPlaying && app.origin == scene)
    app.choose(scene)
    #expect(app.isPlaying(scene))
    app.choose(.template(Catalog.templates[3].id))
    #expect(app.isPlaying && !app.isPlaying(scene))
    await app.loading?.value
}

@Test @MainActor func undoAndRedo() async throws {
    let (app, engine) = try model()
    let undo = UndoManager()
    undo.groupsByEvent = false
    app.undoManager = undo
    let first = Catalog.templates[0], before = first.layers
    app.start(first)
    #expect(!undo.canUndo, "Playing the current scene changes nothing")

    app.removeSound(before[0].soundID)
    #expect(undo.undoActionName.hasPrefix("Remove"))
    undo.undo()
    #expect(app.layers == before && !app.isEdited)
    undo.redo()
    #expect(app.layers.count == before.count - 1)
    undo.undo()

    var layer = app.layers[0]
    for step in 1...20 {
        layer.volume = Double(step) / 40
        app.update(layer)
    }
    app.setMaster(0.22)
    undo.undo()
    #expect(app.layers == before, "A slider movement is one step")
    #expect(app.masterVolume == 0.22, "The master volume is left alone")

    app.removeSound(before[0].soundID)
    let edited = app.mix
    app.start(Catalog.templates[1])
    undo.undo()
    #expect(app.origin == .template(first.id) && app.mix == edited && app.isPlaying)
    await app.loading?.value
    #expect(engine.layerIDs == Set(edited.layers.map(\.soundID)))

    // A mix deleted in the meantime comes back as sounds that belong to nothing, not as a crash.
    app.savePreset(named: "Gone")
    app.start(Catalog.templates[1])
    app.delete(try #require(app.presets.first))
    undo.undo()
    #expect(app.origin == .custom && app.layers == edited.layers)
}

@Test @MainActor func editedDoesNotRedrawForEverySliderStep() throws {
    let (app, _) = try model()
    var layer = app.layers[0]
    layer.volume = 0.01
    app.update(layer)
    nonisolated(unsafe) var changed = false
    withObservationTracking { _ = app.isEdited } onChange: { changed = true }
    for step in 2...10 {
        layer.volume = Double(step) / 1000
        app.update(layer)
    }
    #expect(app.isEdited && !changed)
}
