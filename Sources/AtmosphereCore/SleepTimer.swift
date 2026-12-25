import Foundation

public struct SleepTimer: Equatable, Sendable {
    public static let presets = [15, 30, 45, 60, 90]
    public let end: Date
    public let fade: TimeInterval
    public let duration: TimeInterval

    public init(duration: TimeInterval, fade: TimeInterval = 20, now: Date = .now) {
        end = now.addingTimeInterval(duration)
        self.duration = duration
        self.fade = min(fade, duration)
    }

    public func remaining(at now: Date = .now) -> TimeInterval { max(0, end.timeIntervalSince(now)) }

    /// 0 until the last third (at most ten minutes), then rises to 1 at the end.
    public func windDown(at now: Date = .now) -> Double {
        let window = min(duration / 3, 600)
        return window > 0 ? max(0, 1 - remaining(at: now) / window) : 0
    }

    /// 1 until the fade window, then falls linearly to 0.
    public func gain(at now: Date = .now) -> Float {
        fade > 0 ? Float(min(1, remaining(at: now) / fade)) : (remaining(at: now) > 0 ? 1 : 0)
    }
}
