import Foundation

/// The optional features. All run on this Mac, and all are off until switched on.
public enum SmartFeature: String, CaseIterable, Sendable {
    case livingMix = "smartLivingMix"
    case reactiveVisuals = "smartReactiveVisuals"
    case timeSuggestions = "smartTimeSuggestions"
    case habits = "smartHabits"
    case sleepWindDown = "smartSleepWindDown"
    case pomodoro = "focusPomodoro"
    case schedules = "focusSchedules"
    case stats = "focusStats"
}

/// Slow drift in layer levels, so a loop does not feel like a loop.
public enum LivingMix {
    /// A multiplier between 0.76 and 1.24. Each sound drifts on its own cycle.
    public static func factor(for soundID: String, at time: TimeInterval) -> Double {
        let seed = Double(soundID.unicodeScalars.reduce(0) { $0 + Int($1.value) })
        let slow = sin(time * 2 * .pi / (47 + seed.truncatingRemainder(dividingBy: 23)) + seed)
        let slower = sin(time * 2 * .pi / (113 + seed.truncatingRemainder(dividingBy: 41)) + seed * 1.7)
        return 1 + 0.16 * slow + 0.08 * slower
    }
}

/// Sounds with sudden or high-pitched detail, quietened first as a sleep timer runs out.
public enum WindDown {
    static let sharp: Set<String> = ["birds", "seagulls", "thunder", "crickets", "cafe", "train", "fireplace", "leaves"]

    /// `progress` runs from 0 to 1 across the wind-down.
    public static func factor(for soundID: String, progress: Double) -> Double {
        sharp.contains(soundID) ? 1 - 0.85 * min(max(progress, 0), 1) : 1
    }
}

public enum TimeOfDay {
    /// The template category that suits an hour from 0 to 23.
    public static func category(hour: Int) -> String {
        switch hour {
        case 5..<9: "Nature"
        case 9..<13: "Study"
        case 13..<18: "Work"
        case 18..<22: "Relax"
        default: "Sleep"
        }
    }
}

/// What the listener tends to do. Stored only in the app's preferences.
public struct Habits: Codable, Equatable, Sendable {
    /// Starts per scene, grouped into three-hour slots of the day.
    var starts: [Int: [AppModel.Origin: Int]] = [:]
    /// Layer levels the listener changed, by template.
    var levels: [String: [Layer]] = [:]

    public var isEmpty: Bool { starts.isEmpty && levels.isEmpty }

    mutating func record(_ origin: AppModel.Origin, hour: Int) {
        starts[hour / 3, default: [:]][origin, default: 0] += 1
    }

    /// The scene started most often around this hour, once it has been chosen at least twice.
    public func favorite(hour: Int) -> AppModel.Origin? {
        starts[hour / 3]?.filter { $0.value >= 2 }.max { $0.value < $1.value }?.key
    }
}

/// How strongly each part of a picture should move, given what is audible. 1 is the scene as designed.
public struct SceneResponse: Equatable, Sendable {
    public var rain = 1.0, wind = 1.0, fire = 1.0, water = 1.0, birds = 1.0

    public init() {}

    public init(layers all: [Layer]) {
        func strength(_ ids: Set<String>) -> Double {
            let layers = all.filter { ids.contains($0.soundID) }
            guard !layers.isEmpty else { return 1 }
            let loudest = layers.map { $0.enabled ? $0.effectiveVolume : 0 }.max() ?? 0
            return 0.3 + 1.4 * loudest
        }
        rain = strength(["rain", "lightRain", "thunder"])
        wind = strength(["wind", "breeze", "leaves"])
        fire = strength(["fireplace"])
        water = strength(["waves", "stream"])
        birds = strength(["birds", "seagulls"])
    }
}
