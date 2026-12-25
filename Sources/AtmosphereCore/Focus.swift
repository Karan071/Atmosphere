import Foundation

/// What to play when a focus phase begins.
public enum SceneChoice: Codable, Hashable, Sendable {
    case keep, silence
    case scene(AppModel.Origin)
}

public struct PomodoroSettings: Codable, Equatable, Sendable {
    public var work = 25
    public var shortBreak = 5
    public var longBreak = 15
    /// Work sessions before a long break.
    public var rounds = 4
    public var workScene = SceneChoice.keep
    public var breakScene = SceneChoice.keep
    public var chime = true

    public init() {}
}

/// Alternating work and breaks. Works from dates, so a slow or paused clock cannot make it drift.
public struct PomodoroTimer: Equatable, Sendable {
    public enum Phase: String, Sendable {
        case work = "Focus", shortBreak = "Short Break", longBreak = "Long Break"
    }

    public let settings: PomodoroSettings
    public private(set) var phase = Phase.work
    /// Counts work sessions from 1 up to `settings.rounds`.
    public private(set) var round = 1
    private var end: Date
    private var held: TimeInterval?

    public init(settings: PomodoroSettings, now: Date = .now) {
        self.settings = settings
        end = now
        end = now + length
    }

    private var length: TimeInterval {
        let minutes = switch phase {
        case .work: settings.work
        case .shortBreak: settings.shortBreak
        case .longBreak: settings.longBreak
        }
        return Double(max(minutes, 1)) * 60
    }

    public var isPaused: Bool { held != nil }

    public func remaining(at now: Date) -> TimeInterval { held ?? max(0, end.timeIntervalSince(now)) }

    public mutating func pause(at now: Date) {
        if held == nil { held = remaining(at: now) }
    }

    public mutating func resume(at now: Date) {
        guard let held else { return }
        end = now + held
        self.held = nil
    }

    /// Starts the next phase now, even if the last one ended while the Mac slept.
    public mutating func advance(at now: Date) {
        if phase == .work {
            phase = round >= settings.rounds ? .longBreak : .shortBreak
        } else {
            round = phase == .longBreak ? 1 : round + 1
            phase = .work
        }
        held = nil
        end = now + length
    }
}

/// Starts a scene at a set time on chosen days.
public struct Schedule: Codable, Identifiable, Equatable, Sendable {
    /// A start missed by longer than this, such as while the Mac slept, is skipped.
    static let grace: TimeInterval = 300

    public var id = UUID()
    public var enabled = true
    public var hour = 7
    public var minute = 0
    /// 1 is Sunday, as in `Calendar`.
    public var days = Set(1...7)
    public var scene: AppModel.Origin
    /// Minutes to rise from silence. 0 starts at the usual volume.
    public var fadeIn = 0

    public init(scene: AppModel.Origin) { self.scene = scene }

    public func next(after date: Date, calendar: Calendar = .current) -> Date? {
        days.compactMap {
            calendar.nextDate(after: date, matching: DateComponents(hour: hour, minute: minute, second: 0, weekday: $0),
                              matchingPolicy: .nextTime)
        }.min()
    }

    /// True if a start fell after `last` and no later than `now`, and is still fresh.
    func isDue(after last: Date, now: Date, calendar: Calendar = .current) -> Bool {
        guard enabled, let start = next(after: max(last, now - Self.grace), calendar: calendar) else { return false }
        return start <= now
    }
}

/// The wake-up fade-in.
public struct Rise: Equatable, Sendable {
    let start: Date
    let duration: TimeInterval

    init(minutes: Int, now: Date) {
        start = now
        duration = Double(minutes) * 60
    }

    /// Squared, because the ear hears a straight line as loud almost at once.
    func gain(at now: Date) -> Float {
        let x = min(max(now.timeIntervalSince(start) / duration, 0), 1)
        return Float(x * x)
    }
}

/// Seconds listened per day. Kept only in the app's preferences.
public struct ListeningStats: Codable, Equatable, Sendable {
    public struct Day: Identifiable, Sendable {
        public let date: Date
        public let seconds: TimeInterval
        public var id: Date { date }
    }

    static let daysKept = 366
    private var days: [String: TimeInterval] = [:]

    public init() {}

    public var isEmpty: Bool { days.isEmpty }
    public var total: TimeInterval { days.values.reduce(0, +) }

    private static func key(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    mutating func add(_ seconds: TimeInterval, on date: Date, calendar: Calendar = .current) {
        days[Self.key(date, calendar), default: 0] += seconds
        if days.count > Self.daysKept, let oldest = days.keys.min() { days[oldest] = nil }
    }

    /// The last `count` days, oldest first, including days with nothing played.
    public func recent(_ count: Int, until date: Date = .now, calendar: Calendar = .current) -> [Day] {
        (0..<count).reversed().compactMap { back in
            calendar.date(byAdding: .day, value: -back, to: calendar.startOfDay(for: date)).map {
                Day(date: $0, seconds: days[Self.key($0, calendar)] ?? 0)
            }
        }
    }
}
