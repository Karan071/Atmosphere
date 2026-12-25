import Foundation

/// Procedural, seamlessly looping stereo ambiences. No recordings are bundled.
public enum Synth {
    public static let sampleRate = 44_100.0

    /// Returns two channels of samples whose end flows into their start.
    public static func loop(for id: String, seconds: Double = 24) -> [[Float]] {
        let count = Int(seconds * sampleRate)
        return (0..<2).map { channel in
            var rng = SeededRNG(seed: seed(id) &+ UInt64(channel) &* 7919)
            var out = bed(id, count: count, channel: channel, rng: &rng)
            addEvents(id, to: &out, channel: channel, rng: &rng)
            normalize(&out, rms: loudness(id))
            return out
        }
    }

    private static func seed(_ id: String) -> UInt64 {
        id.utf8.reduce(1_469_598_103_934_665_603) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
    }

    private static func loudness(_ id: String) -> Float {
        switch id {
        case "birds", "seagulls", "crickets": 0.06
        case "roomTone", "breeze": 0.08
        case "thunder": 0.1
        default: 0.13
        }
    }

    /// Continuous material. It is rendered long, then the tail is crossfaded into the head.
    private static func bed(_ id: String, count: Int, channel: Int, rng: inout SeededRNG) -> [Float] {
        let fade = Int(sampleRate * 2)
        let total = count + fade
        let length = Double(count) / sampleRate
        var out = [Float](repeating: 0, count: total)
        var low = OnePole(), low2 = OnePole(), high = OnePole()
        var brown: Float = 0

        // Snap a frequency to a whole number of cycles per loop, so tones and swells stay in phase.
        func snap(_ hz: Double) -> Double { (hz * length).rounded() / length }
        func sine(_ hz: Double, _ t: Double, _ phase: Double = 0) -> Float {
            Float(sin(2 * .pi * snap(hz) * t + phase))
        }
        let skew = Double(channel) * 0.9

        for i in 0..<total {
            let t = Double(i) / sampleRate
            let white = rng.bipolar()
            brown = (brown + white * 0.02) * 0.998
            var s: Float = 0
            switch id {
            case "rain":
                s = high.highPass(low.lowPass(white, 6000), 400) * 0.8 + brown * 0.3
            case "lightRain":
                s = high.highPass(low.lowPass(white, 4500), 900) * 0.4
            case "wind", "breeze":
                let gust = 0.55 + 0.3 * sine(0.09, t, skew) + 0.15 * sine(0.23, t, 1 + skew)
                let cutoff = (id == "wind" ? 250 : 500) + 500 * Double(gust * gust)
                s = low2.lowPass(low.lowPass(white, cutoff), cutoff) * (0.3 + gust)
            case "waves":
                let swell = max(0, sine(0.11, t, skew * 0.4))
                let crash = pow(swell, 3)
                s = low.lowPass(white, 300 + 2500 * Double(crash)) * (0.12 + crash) + brown * (0.25 + 0.3 * swell)
            case "stream":
                let ripple = 0.7 + 0.3 * sine(3.1, t, skew) * sine(1.7, t)
                s = high.highPass(low.lowPass(white, 2200), 500) * ripple
            case "leaves":
                let rustle = 0.3 + 0.7 * pow(abs(sine(0.17, t, skew) * sine(0.29, t)), 0.7)
                s = high.highPass(low.lowPass(white, 7000), 2500) * rustle
            case "brownNoise": s = brown
            case "roomTone": s = low.lowPass(brown, 400) + low2.lowPass(white, 1200) * 0.04
            case "cabin":
                s = low.lowPass(brown, 250) + sine(58, t) * 0.12 + sine(117, t) * 0.04
            case "train":
                s = low.lowPass(brown, 500) * (0.9 + 0.1 * sine(1.5, t)) + high.highPass(white, 3000) * 0.02
            case "fireplace": s = low.lowPass(brown, 600) * (0.7 + 0.3 * sine(0.7, t, skew))
            case "cafe":
                // Band-limited noise with syllable-rate movement reads as distant chatter.
                let talk = 0.5 + 0.25 * sine(2.3, t, skew) * sine(0.41, t) + 0.25 * sine(3.7, t, 2 * skew) * sine(0.19, t)
                s = high.highPass(low.lowPass(white, 900), 250) * talk + brown * 0.2
            case "drone":
                for (n, hz) in [55.0, 82.5, 110.0, 164.8].enumerated() {
                    s += sine(hz + Double(channel) * 0.25, t) * (0.6 + 0.4 * sine(0.05 * Double(n + 1), t)) / Float(n + 1)
                }
            case "synthPad":
                let chords = [[220.0, 261.63, 329.63], [174.61, 220.0, 261.63], [196.0, 246.94, 293.66], [164.81, 196.0, 246.94]]
                let position = t.truncatingRemainder(dividingBy: length) / length * 4
                let index = Int(position) % 4
                let blend = Float(max(0, (position - floor(position) - 0.7) / 0.3))
                for (chord, gain) in [(chords[index], 1 - blend), (chords[(index + 1) % 4], blend)] {
                    for hz in chord {
                        s += (sine(hz, t) + sine(hz * 1.004, t, skew) * 0.7 + sine(hz / 2, t) * 0.5) * gain
                    }
                }
                s = low.lowPass(s, 1400) * 0.15
            case "thunder": s = brown * 0.02
            default: s = 0  // Purely event-based sounds.
            }
            out[i] = s
        }

        // Equal-power crossfade of the overhang into the start makes the seam continuous.
        for i in 0..<fade {
            let x = Float(i) / Float(fade)
            out[i] = out[i] * sin(x * .pi / 2) + out[count + i] * cos(x * .pi / 2)
        }
        out.removeLast(fade)
        return out
    }

    /// Discrete sounds. Writes wrap around the buffer, so an event can straddle the loop point.
    private static func addEvents(_ id: String, to out: inout [Float], channel: Int, rng: inout SeededRNG) {
        let count = out.count
        let seconds = Double(count) / sampleRate

        func event(at start: Int, duration: Double, _ sample: (Double, inout SeededRNG) -> Float) {
            let n = Int(duration * sampleRate)
            for i in 0..<n {
                out[(start + i) % count] += sample(Double(i) / sampleRate, &rng)
            }
        }
        func scatter(perSecond: Double, _ body: (Int) -> Void) {
            for _ in 0..<max(1, Int(seconds * perSecond)) { body(Int(rng.unit() * Double(count))) }
        }
        func chirp(at start: Int, from f0: Double, to f1: Double, duration: Double, gain: Float) {
            var phase = 0.0
            event(at: start, duration: duration) { t, _ in
                let x = t / duration
                phase += 2 * .pi * (f0 + (f1 - f0) * x) / sampleRate
                return Float(sin(phase) * sin(.pi * x)) * gain
            }
        }
        func click(at start: Int, decay: Double, cutoff: Double, gain: Float) {
            var filter = OnePole()
            event(at: start, duration: decay * 5) { t, rng in
                filter.lowPass(rng.bipolar(), cutoff) * Float(exp(-t / decay)) * gain
            }
        }

        switch id {
        case "rain", "lightRain":
            scatter(perSecond: id == "rain" ? 60 : 22) { click(at: $0, decay: 0.002, cutoff: 5000, gain: Float(rng.unit()) * 0.5) }
        case "fireplace":
            scatter(perSecond: 7) { click(at: $0, decay: 0.001 + 0.006 * rng.unit(), cutoff: 7000, gain: Float(pow(rng.unit(), 3)) * 2.5) }
        case "stream":
            scatter(perSecond: 14) {
                let f = 500 + 900 * rng.unit()
                chirp(at: $0, from: f, to: f * 1.6, duration: 0.03, gain: 0.08)
            }
        case "birds":
            scatter(perSecond: 0.45) { start in
                let base = 2200 + 2500 * rng.unit()
                let gain = Float(0.15 + 0.5 * rng.unit())
                for note in 0..<(2 + Int(rng.unit() * 4)) {
                    chirp(at: start + note * 5200, from: base, to: base * (0.75 + 0.6 * rng.unit()), duration: 0.07, gain: gain)
                }
            }
        case "seagulls":
            scatter(perSecond: 0.17) { start in
                let base = 1100 + 300 * rng.unit()
                for note in 0..<3 {
                    chirp(at: start + note * 17_000, from: base * 1.35, to: base, duration: 0.3, gain: 0.3)
                }
            }
        case "crickets":
            let f = channel == 0 ? 4300.0 : 4700.0
            let period = Int(sampleRate * seconds / (seconds * 1.3).rounded())
            for start in stride(from: 0, to: count, by: period) {
                for pulse in 0..<4 {
                    chirp(at: start + pulse * 1900, from: f, to: f, duration: 0.028, gain: 0.3)
                }
            }
        case "train":
            let period = Int(sampleRate * seconds / (seconds / 1.3).rounded())
            for start in stride(from: 0, to: count, by: period) {
                for offset in [0, 7000, 22_000, 29_000] {
                    click(at: start + offset, decay: 0.018, cutoff: 900, gain: 1.4)
                }
            }
        case "cafe":
            scatter(perSecond: 0.5) {
                let f = 1800 + 2000 * rng.unit()
                chirp(at: $0, from: f, to: f, duration: 0.09, gain: Float(rng.unit()) * 0.08)
            }
        case "thunder":
            scatter(perSecond: 0.09) { start in
                var a = OnePole(), b = OnePole()
                let gain = Float(2 + 3 * rng.unit())
                event(at: start, duration: 6) { t, rng in
                    let envelope = Float(min(t / 0.4, 1) * exp(-t / 1.6))
                    return b.lowPass(a.lowPass(rng.bipolar(), 160), 160) * envelope * gain
                }
            }
        default: break
        }
    }

    private static func normalize(_ samples: inout [Float], rms target: Float) {
        var sum: Float = 0, peak: Float = 0
        for s in samples {
            sum += s * s
            peak = max(peak, abs(s))
        }
        let rms = (sum / Float(samples.count)).squareRoot()
        guard rms > 0, peak > 0 else { return }
        let gain = min(target / rms, 0.9 / peak)
        for i in samples.indices { samples[i] *= gain }
    }
}

struct OnePole {
    private var state: Float = 0
    mutating func lowPass(_ input: Float, _ cutoff: Double) -> Float {
        let a = Float(min(1, 2 * .pi * cutoff / Synth.sampleRate))
        state += a * (input - state)
        return state
    }
    mutating func highPass(_ input: Float, _ cutoff: Double) -> Float { input - lowPass(input, cutoff) }
}

public struct SeededRNG: Sendable {
    private var state: UInt64
    public init(seed: UInt64) { state = seed | 1 }
    public mutating func unit() -> Double {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return Double(state >> 11) / Double(1 << 53)
    }
    public mutating func bipolar() -> Float { Float(unit() * 2 - 1) }
}
