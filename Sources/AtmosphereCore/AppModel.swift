import Foundation
import Observation
import SwiftData
import AVFoundation

/// Playback state and every user action. Shared by the main window and the menu bar.
@MainActor @Observable
public final class AppModel {
    public enum Origin: Codable, Hashable, Sendable {
        case template(String)
        case preset(UUID)
        case custom
    }

    private struct Session: Codable {
        var mix: Mix
        var origin: Origin
        var recents: [Origin]
        var drafts: [Origin: Mix]?
    }

    /// The parts of the mix, observed one by one: a view that shows the scene must not redraw for every step of a
    /// volume slider. Views should read these, and use `mix` only in actions.
    public private(set) var mixName: String
    public private(set) var visualID: String { didSet { updateEdited() } }
    public private(set) var masterVolume: Double
    public private(set) var layers: [Layer] {
        didSet {
            updateSoundIDs()
            updateEdited()
        }
    }
    /// Which sounds are in the mix, in order. Unlike `layers`, unchanged by levels.
    public private(set) var soundIDs: [String] = []
    public private(set) var mix: Mix {
        get { Mix(name: mixName, visualID: visualID, masterVolume: masterVolume, layers: layers) }
        set {
            if mixName != newValue.name { mixName = newValue.name }
            if visualID != newValue.visualID { visualID = newValue.visualID }
            if masterVolume != newValue.masterVolume { masterVolume = newValue.masterVolume }
            if layers != newValue.layers { layers = newValue.layers }
        }
    }
    public private(set) var origin: Origin { didSet { updateEdited() } }
    /// True once the sounds, levels or picture differ from the original. Stored, so a view that shows it does not
    /// redraw for every step of a volume slider.
    public private(set) var isEdited = false
    public private(set) var isPlaying = false
    public private(set) var presets: [PresetRecord] = []
    public private(set) var favorites: Set<String> = []
    public private(set) var imports: [ImportedSound] = []
    public private(set) var recents: [Origin] = []
    public private(set) var sleepTimer: SleepTimer?
    public private(set) var sleepRemaining: TimeInterval = 0
    /// Sounds in the current mix that could not be loaded.
    public private(set) var missing: Set<String> = []
    public var errorMessage: String?
    public private(set) var habits = Habits()
    public private(set) var pomodoro: PomodoroTimer?
    public private(set) var pomodoroRemaining: TimeInterval = 0
    public private(set) var stats = ListeningStats()
    /// True while a scheduled scene is still rising to full volume.
    public private(set) var isWaking = false
    public var pomodoroSettings: PomodoroSettings { didSet { store(pomodoroSettings, "pomodoro") } }
    public var schedules: [Schedule] {
        didSet {
            store(schedules, "schedules")
            updateClock()
        }
    }
    /// Called when a focus phase ends and the chime is on.
    @ObservationIgnored public var chime: () -> Void = {}

    /// Edited scenes and mixes that are not playing now, so that choosing another never loses work.
    @ObservationIgnored private var drafts: [Origin: Mix] = [:]
    /// The window's own, so changes appear in the Edit menu.
    @ObservationIgnored public weak var undoManager: UndoManager?
    @ObservationIgnored private var lastEdit: (name: String, time: Date)?

    @ObservationIgnored private let engine: AudioEngine
    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let container: ModelContainer
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var cache: [String: LoadedLoop] = [:]
    @ObservationIgnored private var ticker: Timer?
    @ObservationIgnored private var lastTick = Date.now
    @ObservationIgnored private var tickInterval = 0.0
    @ObservationIgnored private var clock: Timer?
    @ObservationIgnored private var lastClock = Date.now
    @ObservationIgnored private var rise: Rise?
    /// What was playing before a break changed it.
    @ObservationIgnored private var workSession: (mix: Mix, origin: Origin, playing: Bool)?
    @ObservationIgnored private var lastHeard: Date?
    @ObservationIgnored private var unsavedListening: TimeInterval = 0
    @ObservationIgnored private var activity: NSObjectProtocol?
    @ObservationIgnored public private(set) var loading: Task<Void, Never>?

    public init(container: ModelContainer, engine: AudioEngine, defaults: UserDefaults = .standard) {
        self.container = container
        self.engine = engine
        self.defaults = defaults
        context = container.mainContext
        let session = defaults.data(forKey: "session").flatMap { try? JSONDecoder().decode(Session.self, from: $0) }
        let first = Catalog.templates.first
        var mix = session?.mix ?? first?.mix ?? Mix(name: "Untitled", visualID: "abstract")
        origin = session?.origin ?? first.map { .template($0.id) } ?? .custom
        recents = session?.recents ?? []
        drafts = session?.drafts ?? [:]
        func stored<Value: Decodable>(_ key: String) -> Value? {
            defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
        }
        pomodoroSettings = stored("pomodoro") ?? PomodoroSettings()
        schedules = stored("schedules") ?? []
        habits = stored("habits") ?? Habits()
        stats = stored("listening") ?? ListeningStats()
        // Lowers a level saved under the louder default, once. What the listener sets afterwards is kept.
        if !defaults.bool(forKey: "quieterDefaultApplied") {
            mix.masterVolume = min(mix.masterVolume, DefaultConfig.masterVolume)
            defaults.set(true, forKey: "quieterDefaultApplied")
        }
        mixName = mix.name
        visualID = mix.visualID
        masterVolume = mix.masterVolume
        layers = mix.layers
        soundIDs = mix.layers.map(\.soundID)
        reload()
        updateEdited()
        updateClock()
        engine.onFailure = { [weak self] in self?.audioFailed($0) }
    }

    // MARK: Transport

    public func play() {
        isPlaying = true
        // It ran out while paused, so it must not stop what is starting now.
        if let sleepTimer, sleepTimer.remaining() == 0 { cancelSleepTimer() }
        if sleepTimer == nil { engine.sleepGain = 1 }
        engine.wakeGain = rise?.gain(at: .now) ?? 1
        sync()
    }

    public func pause() {
        isPlaying = false
        endRise()
        engine.pause()
        saveListening()
        updateActivity()
        startTicking()
    }

    public func togglePlay() { isPlaying ? pause() : play() }

    public func start(_ template: Template) { open(resolve(template), as: .template(template.id)) }

    private func resolve(_ template: Template) -> Mix {
        var mix = template.mix
        if isOn(.habits), let levels = habits.levels[template.id] { mix.layers = levels }
        return mix
    }

    public func start(_ preset: PresetRecord) {
        guard let mix = preset.mix else { return errorMessage = "“\(preset.name)” could not be read." }
        open(mix, as: .preset(preset.id))
    }

    /// What a click on a scene or mix does: plays it, or pauses it if it is the one playing.
    public func choose(_ choice: Origin) {
        if isPlaying(choice) { pause() } else { start(choice) }
    }

    public func isPlaying(_ choice: Origin) -> Bool { isPlaying && origin == choice }

    public func start(_ origin: Origin) {
        switch origin {
        case .template(let id): Catalog.templates.first { $0.id == id }.map(start)
        case .preset(let id): presets.first { $0.id == id }.map(start)
        case .custom: break
        }
    }

    /// Plays the template `offset` places from the current one, wrapping round.
    public func step(_ offset: Int) {
        let all = Catalog.templates
        guard !all.isEmpty else { return }
        guard case .template(let id) = origin, let index = all.firstIndex(where: { $0.id == id }) else {
            return start(all[offset > 0 ? 0 : all.count - 1])
        }
        start(all[(index + offset % all.count + all.count) % all.count])
    }

    public func title(of origin: Origin) -> String? {
        switch origin {
        case .template(let id): Catalog.templates.first { $0.id == id }?.name
        case .preset(let id): presets.first { $0.id == id }?.name
        case .custom: nil
        }
    }

    /// Plays a scene the app chose, not the listener, so it is left out of recents and habits.
    private func change(to choice: Origin) {
        switch choice {
        case .template(let id):
            guard let template = Catalog.templates.first(where: { $0.id == id }) else { return }
            load(resolve(template), as: choice)
        case .preset(let id):
            guard let mix = presets.first(where: { $0.id == id })?.mix else { return }
            load(mix, as: choice)
        case .custom: return
        }
        play()
    }

    /// Edits to what is being left are kept, and come back when it is opened again.
    private func load(_ new: Mix, as newOrigin: Origin) {
        guard newOrigin != origin else { return }
        let kept = drafts[newOrigin]
        drafts[origin] = origin != .custom && isEdited ? mix : nil
        put(kept ?? new, as: newOrigin)
        // A mix may have been renamed since it was edited.
        mixName = new.name
    }

    private func put(_ new: Mix, as newOrigin: Origin) {
        // The master volume is the listener's, not the mix's: keep it across switches.
        let master = masterVolume
        mix = new
        mix.masterVolume = master
        origin = newOrigin
        drafts[newOrigin] = nil
    }

    /// The scene or mix as it was made or last saved. Nil if it no longer exists.
    private var original: Mix? {
        switch origin {
        case .template(let id): Catalog.templates.first { $0.id == id }?.mix
        case .preset(let id): presets.first { $0.id == id }?.mix
        case .custom: nil
        }
    }

    private func updateEdited() {
        let edited = original.map { layers != $0.layers || visualID != $0.visualID } ?? false
        if edited != isEdited { isEdited = edited }
    }

    // MARK: Undo

    /// Call before a change. Steps of the same change close together, such as a slider moving, undo as one.
    private func rememberForUndo(_ name: String, continuous: Bool = false) {
        guard let undoManager else { return }
        let now = Date.now
        if continuous, !undoManager.isUndoing, let lastEdit, lastEdit.name == name, now.timeIntervalSince(lastEdit.time) < 1 {
            return self.lastEdit = (name, now)
        }
        lastEdit = continuous ? (name, now) : nil
        let before = mix, from = origin
        undoManager.beginUndoGrouping()
        undoManager.registerUndo(withTarget: self) { app in
            MainActor.assumeIsolated { app.restore(before, as: from, name) }
        }
        undoManager.setActionName(name)
        undoManager.endUndoGrouping()
    }

    private func restore(_ old: Mix, as from: Origin, _ name: String) {
        rememberForUndo(name) // Becomes the redo.
        lastEdit = nil
        let exists = from == .custom || title(of: from) != nil
        if from != origin, origin != .custom { drafts[origin] = isEdited ? mix : nil }
        put(old, as: exists ? from : .custom)
        sync()
    }

    private func open(_ new: Mix, as newOrigin: Origin) {
        if newOrigin != origin { rememberForUndo("Change Scene") }
        load(new, as: newOrigin)
        recents = [newOrigin] + recents.filter { $0 != newOrigin }.prefix(5)
        if isOn(.habits) {
            habits.record(newOrigin, hour: Calendar.current.component(.hour, from: .now))
            saveHabits()
        }
        play()
    }

    // MARK: Mixing

    public func setMaster(_ volume: Double) {
        masterVolume = volume
        engine.masterVolume = Float(volume)
        startTicking()
        persist()
    }

    public func setVisual(_ id: String) {
        guard id != visualID else { return }
        rememberForUndo("Change Picture")
        visualID = id
        persist()
    }

    public func addSound(_ id: String) {
        rememberForUndo("Add \(info(for: id).name)")
        if let index = layers.firstIndex(where: { $0.soundID == id }) {
            layers[index].enabled = true
        } else {
            layers.append(Layer(soundID: id))
        }
        sync()
    }

    public func removeSound(_ id: String) {
        guard soundIDs.contains(id) else { return }
        rememberForUndo("Remove \(info(for: id).name)")
        layers.removeAll { $0.soundID == id }
        sync()
    }

    public func update(_ layer: Layer) {
        guard let index = layers.firstIndex(where: { $0.soundID == layer.soundID }) else { return }
        guard layers[index] != layer else { return }
        let toggled = layers[index].enabled != layer.enabled, sound = info(for: layer.soundID).name
        if layers[index].volume != layer.volume { rememberForUndo("Change \(sound) Level", continuous: true) }
        else { rememberForUndo("Change \(sound)") }
        layers[index] = layer
        if toggled {
            sync()
        } else {
            engine.setVolume(Float(layer.effectiveVolume), for: layer.soundID)
            startTicking()
            persist()
        }
    }

    /// Puts a scene back as it was made, or a mix back as it was last saved.
    public func restoreDefaults() {
        guard isEdited, let original else { return }
        rememberForUndo("Restore Original")
        put(original, as: origin)
        sync()
    }

    public func info(for soundID: String) -> SoundInfo {
        if let info = Catalog.sound(soundID) { return info }
        let name = imports.first { $0.id == soundID }?.name ?? "Missing sound"
        return SoundInfo(id: soundID, name: name, symbol: "music.note")
    }

    private func updateSoundIDs() {
        let ids = layers.map(\.soundID)
        if ids != soundIDs { soundIDs = ids }
    }

    /// Makes the engine match `mix`. Built-in sounds load together, off the main thread, and each joins when ready.
    private func sync() {
        persist()
        engine.masterVolume = Float(mix.masterVolume)
        let previous = loading
        loading = Task {
            await previous?.value
            let needed = mix.layers.filter { $0.enabled && Catalog.sound($0.soundID) != nil && cache[$0.soundID] == nil }
            // Wakes while the sounds load, and is waited for before anything else touches the engine.
            let waking = isPlaying ? Task { await engine.wake() } : nil
            await withTaskGroup(of: (String, LoadedLoop?).self) { group in
                for id in needed.map(\.soundID) {
                    group.addTask(priority: .userInitiated) { (id, SoundLibrary.loaded(id)) }
                }
                for await (id, loop) in group {
                    cache[id] = loop
                    await waking?.value
                    apply()
                }
            }
            await waking?.value
            if needed.isEmpty { apply() }
        }
    }

    private func apply() {
        let wanted = mix.layers.filter(\.enabled)
        for id in engine.layerIDs.subtracting(wanted.map(\.soundID)) { engine.remove(id) }
        var failed: Set<String> = []
        for layer in wanted {
            let volume = Float(layer.effectiveVolume)
            if engine.contains(layer.soundID) {
                engine.setVolume(volume, for: layer.soundID)
            } else if let loop = cache[layer.soundID] {
                do { try engine.add(layer.soundID, source: .buffer(loop.buffer), volume: volume) }
                catch { failed.insert(layer.soundID) }
            } else if let url = imports.first(where: { $0.id == layer.soundID })?.url {
                do { try engine.add(layer.soundID, source: .file(url), volume: volume) }
                catch { failed.insert(layer.soundID) }
            } else if Catalog.sound(layer.soundID) == nil {
                failed.insert(layer.soundID)
            }
        }
        missing = failed
        // Keep memory bounded: drop loops that are no longer in the mix.
        if cache.count > 6 {
            let used = Set(wanted.map(\.soundID))
            cache = cache.filter { used.contains($0.key) }
        }
        guard isPlaying else { return startTicking() }
        do {
            try engine.play()
            updateActivity()
            startTicking()
        } catch {
            audioFailed(error)
        }
    }

    private func audioFailed(_ error: Error) {
        pause()
        errorMessage = "Audio could not start. \(error.localizedDescription)"
    }

    // MARK: Smart features

    public func isOn(_ feature: SmartFeature) -> Bool { defaults.bool(forKey: feature.rawValue) }

    public func forgetHabits() {
        habits = Habits()
        saveHabits()
    }

    private func saveHabits() {
        store(habits, "habits")
    }

    /// Remembers levels that differ from a template, and forgets them once they match it again.
    private func learnLevels() {
        guard isOn(.habits), case .template(let id) = origin,
              let template = Catalog.templates.first(where: { $0.id == id }) else { return }
        let changed = mix.layers == template.layers ? nil : mix.layers
        guard habits.levels[id] != changed else { return }
        habits.levels[id] = changed
        saveHabits()
    }

    /// Nudges layer levels for the living mix and the sleep wind-down. With both off, restores the set levels.
    private func shapeLayers(now: Date) {
        guard isPlaying else { return }
        let living = isOn(.livingMix)
        let progress = isOn(.sleepWindDown) ? sleepTimer?.windDown(at: now) ?? 0 : 0
        for layer in mix.layers where layer.enabled {
            var volume = layer.effectiveVolume * WindDown.factor(for: layer.soundID, progress: progress)
            if living { volume *= LivingMix.factor(for: layer.soundID, at: now.timeIntervalSinceReferenceDate) }
            engine.setVolume(Float(min(volume, 1)), for: layer.soundID)
        }
    }

    // MARK: Sleep timer

    public func startSleepTimer(minutes: Double) {
        guard minutes > 0 else { return }
        let fade = defaults.double(forKey: "sleepFade")
        sleepTimer = SleepTimer(duration: minutes * 60, fade: fade > 0 ? fade : 20)
        sleepRemaining = minutes * 60
        if !isPlaying { play() }
        startTicking()
    }

    public func cancelSleepTimer() {
        sleepTimer = nil
        sleepRemaining = 0
        engine.sleepGain = 1
        startTicking()
    }

    // MARK: Focus

    /// Call after switching a feature on or off in Settings.
    public func featuresChanged() {
        if !isOn(.pomodoro) { stopPomodoro() }
        if !isOn(.stats) { saveListening() }
        updateClock()
    }

    public func startPomodoro(now: Date = .now) {
        workSession = nil
        pomodoro = PomodoroTimer(settings: pomodoroSettings, now: now)
        pomodoroRemaining = pomodoro?.remaining(at: now).rounded(.up) ?? 0
        if case .scene(let scene) = pomodoroSettings.workScene { change(to: scene) } else if !isPlaying { play() }
        updateClock()
    }

    public func togglePomodoroPause(now: Date = .now) {
        guard let paused = pomodoro?.isPaused else { return }
        paused ? pomodoro?.resume(at: now) : pomodoro?.pause(at: now)
        updateClock()
    }

    /// Ends the current phase early, or on time when the clock calls it.
    public func nextPomodoroPhase(now: Date = .now) {
        guard var timer = pomodoro else { return }
        let wasWork = timer.phase == .work
        timer.advance(at: now)
        pomodoro = timer
        pomodoroRemaining = timer.remaining(at: now).rounded(.up)
        if timer.settings.chime { chime() }
        if wasWork {
            guard timer.settings.breakScene != .keep else { return }
            workSession = (mix, origin, isPlaying)
            if case .scene(let scene) = timer.settings.breakScene { change(to: scene) } else { pause() }
        } else {
            restoreWork()
        }
    }

    public func stopPomodoro() {
        guard let timer = pomodoro else { return }
        pomodoro = nil
        pomodoroRemaining = 0
        // Stopping in a break brings the work mix back, but does not start sound that a silent break stopped.
        if timer.phase != .work { restoreWork(resume: isPlaying) }
        updateClock()
    }

    private func restoreWork(resume: Bool = true) {
        guard let session = workSession else { return }
        workSession = nil
        if origin != session.origin, origin != .custom { drafts[origin] = isEdited ? mix : nil }
        put(session.mix, as: session.origin)
        if resume && session.playing { play() } else { sync() }
    }

    /// Runs once a second, but only while a focus timer or a schedule needs it. Playback has its own ticker.
    func clockTick(now: Date = .now) {
        if let timer = pomodoro, !timer.isPaused {
            let remaining = timer.remaining(at: now).rounded(.up)
            if remaining != pomodoroRemaining { pomodoroRemaining = remaining }
            if remaining == 0 { nextPomodoroPhase(now: now) }
        }
        if isOn(.schedules), let due = schedules.last(where: { $0.isDue(after: lastClock, now: now) && title(of: $0.scene) != nil }) {
            cancelSleepTimer()
            // Already playing: switch scenes at the current volume, with no drop to silence.
            if due.fadeIn > 0 && !isPlaying {
                rise = Rise(minutes: due.fadeIn, now: now)
                isWaking = true
            }
            change(to: due.scene)
        }
        lastClock = now
    }

    private func updateClock() {
        let needed = pomodoro?.isPaused == false || (isOn(.schedules) && schedules.contains(where: \.enabled))
        updateActivity()
        guard needed != (clock != nil) else { return }
        clock?.invalidate()
        clock = nil
        guard needed else { return }
        lastClock = .now
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.clockTick() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
    }

    private func endRise() {
        rise = nil
        if isWaking { isWaking = false }
    }

    public func clearStats() {
        stats = ListeningStats()
        unsavedListening = 0
        store(stats, "listening")
    }

    /// Counts real time between ticks, but not a gap such as the Mac sleeping.
    private func countListening(now: Date) {
        guard isPlaying, isOn(.stats) else { return lastHeard = nil }
        if let lastHeard {
            let gap = now.timeIntervalSince(lastHeard)
            if gap > 0 && gap < 5 { unsavedListening += gap }
        }
        lastHeard = now
        if unsavedListening >= 10 { saveListening(now: now) }
    }

    private func saveListening(now: Date = .now) {
        guard unsavedListening > 0 else { return }
        stats.add(unsavedListening, on: now)
        unsavedListening = 0
        store(stats, "listening")
    }

    private func store(_ value: some Encodable, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }

    /// One step of fades and the sleep timer.
    public func tick(now: Date = .now, elapsed: Double) {
        countListening(now: now)
        if let rise {
            engine.wakeGain = rise.gain(at: now)
            if engine.wakeGain >= 1 { endRise() }
        }
        if let timer = sleepTimer {
            engine.sleepGain = timer.gain(at: now)
            let remaining = timer.remaining(at: now).rounded(.up)
            if remaining != sleepRemaining { sleepRemaining = remaining }
            if remaining == 0 {
                sleepTimer = nil
                pause()
                // A later work phase must not start sound again once the listener is asleep.
                stopPomodoro()
            }
        }
        shapeLayers(now: now)
        engine.advance(by: elapsed)
        if engine.isSettled {
            engine.sleepGain = 1
            // Also reached while a scheduled scene is still loading, so keep its fade-in.
            engine.wakeGain = rise?.gain(at: now) ?? 1
            ticker?.invalidate()
            ticker = nil
        }
    }

    /// Nothing is fading or drifting, so there is no need to wake the Mac 30 times a second.
    private var isSteady: Bool {
        engine.isSteady && rise == nil && !isOn(.livingMix)
            && (sleepTimer == nil || engine.sleepGain == 1 && !isOn(.sleepWindDown))
    }

    /// Runs `tick` smoothly while levels move, and twice a second once they are steady.
    private func startTicking(every interval: Double = 1.0 / 30) {
        guard ticker == nil || interval != tickInterval else { return }
        if ticker == nil { lastTick = .now }
        ticker?.invalidate()
        tickInterval = interval
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let now = Date.now
                let elapsed = min(now.timeIntervalSince(self.lastTick), 0.1)
                self.lastTick = now
                self.tick(now: now, elapsed: elapsed)
                if self.ticker != nil { self.startTicking(every: self.isSteady ? 0.5 : 1.0 / 30) }
            }
        }
        timer.tolerance = interval / 10
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    /// Stops App Nap from stalling fades, timers and schedules while no window is open. The Mac can still sleep.
    private func updateActivity() {
        let needed = isPlaying || pomodoro?.isPaused == false || (isOn(.schedules) && schedules.contains(where: \.enabled))
        guard needed != (activity != nil) else { return }
        if needed {
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Playing ambient audio")
        } else {
            activity.map(ProcessInfo.processInfo.endActivity)
            activity = nil
        }
    }

    // MARK: Library

    public func toggleFavorite(_ templateID: String) {
        let existing = (try? context.fetch(FetchDescriptor<FavoriteRecord>()))?.first { $0.templateID == templateID }
        if let existing { context.delete(existing) } else { context.insert(FavoriteRecord(templateID: templateID)) }
        save()
    }

    public func savePreset(named name: String) {
        let record = PresetRecord(name: unique(name), mix: mix)
        context.insert(record)
        save()
        origin = .preset(record.id)
        mixName = record.name
        persist()
    }

    /// Writes the current mix back into the preset it came from.
    public func saveChanges() {
        guard case .preset(let id) = origin, let preset = presets.first(where: { $0.id == id }) else { return }
        preset.mix = mix
        save()
        updateEdited()
    }

    public func rename(_ preset: PresetRecord, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != preset.name else { return }
        preset.name = unique(trimmed)
        if origin == .preset(preset.id) { mixName = preset.name }
        save()
        persist()
    }

    public func duplicate(_ preset: PresetRecord) {
        guard let mix = preset.mix else { return }
        context.insert(PresetRecord(name: unique("\(preset.name) Copy"), mix: mix))
        save()
    }

    public func delete(_ preset: PresetRecord) {
        let removed = Origin.preset(preset.id)
        if origin == removed { origin = .custom }
        recents.removeAll { $0 == removed }
        drafts[removed] = nil
        context.delete(preset)
        save()
        persist()
    }

    public func importSound(from url: URL) {
        do {
            let file = try AVAudioFile(forReading: url)
            guard file.length > 0 else { throw CocoaError(.fileReadCorruptFile) }
            let record = ImportedSound(name: url.deletingPathExtension().lastPathComponent, bookmark: try url.bookmarkData())
            context.insert(record)
            save()
        } catch {
            errorMessage = "“\(url.lastPathComponent)” is not a supported audio file."
        }
    }

    /// Forgets an import. The user's file is left untouched.
    public func removeImport(_ sound: ImportedSound) {
        removeSound(sound.id)
        // Undoing past this would bring back a sound that is gone.
        undoManager?.removeAllActions(withTarget: self)
        context.delete(sound)
        save()
    }

    /// Adds a shared mix to the presets and returns its name there. Playback is left alone.
    @discardableResult
    public func importMix(from url: URL) throws -> String {
        let mix = try MixFile(contentsOf: url).mix
        let record = PresetRecord(name: unique(mix.name), mix: mix)
        context.insert(record)
        save()
        return record.name
    }

    private func unique(_ name: String) -> String {
        let base = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "My Mix" : name.trimmingCharacters(in: .whitespacesAndNewlines)
        let taken = Set(presets.map(\.name))
        var candidate = base
        var n = 2
        while taken.contains(candidate) {
            candidate = "\(base) \(n)"
            n += 1
        }
        return candidate
    }

    private func save() {
        do { try context.save() } catch { errorMessage = "Could not save: \(error.localizedDescription)" }
        reload()
    }

    private func reload() {
        presets = (try? context.fetch(FetchDescriptor<PresetRecord>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        favorites = Set(((try? context.fetch(FetchDescriptor<FavoriteRecord>())) ?? []).map(\.templateID))
        imports = (try? context.fetch(FetchDescriptor<ImportedSound>(sortBy: [SortDescriptor(\.name)]))) ?? []
    }

    private func persist() {
        learnLevels()
        defaults.set(try? JSONEncoder().encode(Session(mix: mix, origin: origin, recents: recents, drafts: drafts)), forKey: "session")
    }
}
