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
    }

    public private(set) var mix: Mix
    public private(set) var origin: Origin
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

    @ObservationIgnored private let engine: AudioEngine
    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let container: ModelContainer
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var cache: [String: [[Float]]] = [:]
    @ObservationIgnored private var ticker: Timer?
    @ObservationIgnored private var lastTick = Date.now
    @ObservationIgnored private var activity: NSObjectProtocol?
    @ObservationIgnored public private(set) var loading: Task<Void, Never>?

    public init(container: ModelContainer, engine: AudioEngine, defaults: UserDefaults = .standard) {
        self.container = container
        self.engine = engine
        self.defaults = defaults
        context = container.mainContext
        let session = defaults.data(forKey: "session").flatMap { try? JSONDecoder().decode(Session.self, from: $0) }
        let first = Catalog.templates.first
        mix = session?.mix ?? first?.mix ?? Mix(name: "Untitled", visualID: "abstract")
        origin = session?.origin ?? first.map { .template($0.id) } ?? .custom
        recents = session?.recents ?? []
        habits = defaults.data(forKey: "habits").flatMap { try? JSONDecoder().decode(Habits.self, from: $0) } ?? Habits()
        // Lowers a level saved under the louder default, once. What the listener sets afterwards is kept.
        if !defaults.bool(forKey: "quieterDefaultApplied") {
            mix.masterVolume = min(mix.masterVolume, DefaultConfig.masterVolume)
            defaults.set(true, forKey: "quieterDefaultApplied")
        }
        reload()
    }

    // MARK: Transport

    public func play() {
        isPlaying = true
        if sleepTimer == nil { engine.sleepGain = 1 }
        sync()
    }

    public func pause() {
        isPlaying = false
        engine.pause()
        endActivity()
        startTicking()
    }

    public func togglePlay() { isPlaying ? pause() : play() }

    public func start(_ template: Template) {
        var mix = template.mix
        if isOn(.habits), let levels = habits.levels[template.id] { mix.layers = levels }
        open(mix, as: .template(template.id))
    }

    public func start(_ preset: PresetRecord) {
        guard let mix = preset.mix else { return errorMessage = "“\(preset.name)” could not be read." }
        open(mix, as: .preset(preset.id))
    }

    public func start(_ origin: Origin) {
        switch origin {
        case .template(let id): Catalog.templates.first { $0.id == id }.map(start)
        case .preset(let id): presets.first { $0.id == id }.map(start)
        case .custom: break
        }
    }

    public func title(of origin: Origin) -> String? {
        switch origin {
        case .template(let id): Catalog.templates.first { $0.id == id }?.name
        case .preset(let id): presets.first { $0.id == id }?.name
        case .custom: nil
        }
    }

    private func open(_ new: Mix, as newOrigin: Origin) {
        // The master volume is the listener's, not the preset's: keep it across switches.
        let master = mix.masterVolume
        mix = new
        mix.masterVolume = master
        origin = newOrigin
        recents = [newOrigin] + recents.filter { $0 != newOrigin }.prefix(5)
        if isOn(.habits) {
            habits.record(newOrigin, hour: Calendar.current.component(.hour, from: .now))
            saveHabits()
        }
        play()
    }

    // MARK: Mixing

    public func setMaster(_ volume: Double) {
        mix.masterVolume = volume
        engine.masterVolume = Float(volume)
        startTicking()
        persist()
    }

    public func setVisual(_ id: String) {
        mix.visualID = id
        persist()
    }

    public func addSound(_ id: String) {
        if let index = mix.layers.firstIndex(where: { $0.soundID == id }) {
            mix.layers[index].enabled = true
        } else {
            mix.layers.append(Layer(soundID: id))
        }
        sync()
    }

    public func removeSound(_ id: String) {
        mix.layers.removeAll { $0.soundID == id }
        sync()
    }

    public func update(_ layer: Layer) {
        guard let index = mix.layers.firstIndex(where: { $0.soundID == layer.soundID }) else { return }
        let toggled = mix.layers[index].enabled != layer.enabled
        mix.layers[index] = layer
        if toggled {
            sync()
        } else {
            engine.setVolume(Float(layer.effectiveVolume), for: layer.soundID)
            startTicking()
            persist()
        }
    }

    public func restoreDefaults() {
        guard case .template(let id) = origin, let template = Catalog.templates.first(where: { $0.id == id }) else { return }
        mix = template.mix
        sync()
    }

    public func info(for soundID: String) -> SoundInfo {
        if let info = Catalog.sound(soundID) { return info }
        let name = imports.first { $0.id == soundID }?.name ?? "Missing sound"
        return SoundInfo(id: soundID, name: name, symbol: "music.note")
    }

    /// Makes the engine match `mix`, synthesizing any built-in sound off the main thread first.
    private func sync() {
        persist()
        engine.masterVolume = Float(mix.masterVolume)
        let previous = loading
        loading = Task {
            await previous?.value
            let needed = mix.layers.filter { $0.enabled && Catalog.sound($0.soundID) != nil && cache[$0.soundID] == nil }
            for id in needed.map(\.soundID) {
                cache[id] = await Task.detached(priority: .userInitiated) { SoundLibrary.loop(for: id) }.value
            }
            apply()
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
            } else if let samples = cache[layer.soundID] {
                do { try engine.add(layer.soundID, source: .samples(samples), volume: volume) }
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
            beginActivity()
            startTicking()
        } catch {
            isPlaying = false
            errorMessage = "Audio could not start: \(error.localizedDescription)"
        }
    }

    // MARK: Smart features

    public func isOn(_ feature: SmartFeature) -> Bool { defaults.bool(forKey: feature.rawValue) }

    public func forgetHabits() {
        habits = Habits()
        saveHabits()
    }

    private func saveHabits() {
        defaults.set(try? JSONEncoder().encode(habits), forKey: "habits")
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

    /// One step of fades and the sleep timer.
    public func tick(now: Date = .now, elapsed: Double) {
        if let timer = sleepTimer {
            engine.sleepGain = timer.gain(at: now)
            let remaining = timer.remaining(at: now).rounded(.up)
            if remaining != sleepRemaining { sleepRemaining = remaining }
            if remaining == 0 {
                sleepTimer = nil
                pause()
            }
        }
        shapeLayers(now: now)
        engine.advance(by: elapsed)
        if engine.isSettled {
            engine.sleepGain = 1
            ticker?.invalidate()
            ticker = nil
        }
    }

    private func startTicking() {
        guard ticker == nil else { return }
        lastTick = .now
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let now = Date.now
                let elapsed = min(now.timeIntervalSince(self.lastTick), 0.1)
                self.lastTick = now
                self.tick(now: now, elapsed: elapsed)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    /// Stops App Nap from stalling fades while audio plays with no window open.
    private func beginActivity() {
        guard activity == nil else { return }
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Playing ambient audio")
    }

    private func endActivity() {
        activity.map(ProcessInfo.processInfo.endActivity)
        activity = nil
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
        mix.name = record.name
        persist()
    }

    /// Writes the current mix back into the preset it came from.
    public func saveChanges() {
        guard case .preset(let id) = origin, let preset = presets.first(where: { $0.id == id }) else { return }
        preset.mix = mix
        save()
    }

    public func rename(_ preset: PresetRecord, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != preset.name else { return }
        preset.name = unique(trimmed)
        if origin == .preset(preset.id) { mix.name = preset.name }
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
        context.delete(sound)
        save()
    }

    private func unique(_ name: String) -> String {
        let base = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "My Atmosphere" : name.trimmingCharacters(in: .whitespacesAndNewlines)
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
        defaults.set(try? JSONEncoder().encode(Session(mix: mix, origin: origin, recents: recents)), forKey: "session")
    }
}
