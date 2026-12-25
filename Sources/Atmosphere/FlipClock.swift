import SwiftUI
import AtmosphereCore

/// The running focus or sleep timer as a flip clock, drawn over the picture in the player.
struct TimerClock: View {
    static let opacityKey = "clockOpacity"
    static let defaultOpacity = 0.6

    @Environment(AppModel.self) private var model
    @AppStorage(opacityKey) private var opacity = defaultOpacity
    let cardHeight: Double

    /// The focus timer wins when both are running, since the sleep button shows its own countdown.
    @MainActor static func isShown(for model: AppModel) -> Bool { model.pomodoro != nil || model.sleepTimer != nil }

    private var caption: String {
        guard let timer = model.pomodoro else { return "Sleep timer" }
        if timer.isPaused { return "\(timer.phase.rawValue) · Paused" }
        return "\(timer.phase.rawValue) · Round \(timer.round) of \(timer.settings.rounds)"
    }

    var body: some View {
        let seconds = Int(model.pomodoro != nil ? model.pomodoroRemaining : model.sleepRemaining)
        VStack(spacing: cardHeight * 0.14) {
            FlipClock(seconds: seconds, cardHeight: cardHeight)
            Text(caption)
                .font(.system(size: max(cardHeight * 0.12, 13), weight: .semibold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.7), radius: 4)
        }
        // Fades as one picture, so the halves of a card do not show through each other.
        .compositingGroup()
        .opacity(opacity)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(caption)
        .accessibilityValue(Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide)))
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityHidden(opacity == 0)
    }
}

/// Sets how strongly the flip clock shows. At 0 it is hidden.
struct ClockOpacitySlider: View {
    @AppStorage(TimerClock.opacityKey) private var opacity = TimerClock.defaultOpacity

    var body: some View {
        HStack(spacing: 8) {
            Slider(value: $opacity, in: 0...1).labelsHidden().accessibilityLabel("Clock opacity")
            Text(opacity, format: .percent.precision(.fractionLength(0)))
                .monospacedDigit().foregroundStyle(.secondary).frame(width: 42, alignment: .trailing)
        }
    }
}

private struct FlipClock: View {
    let seconds: Int
    let cardHeight: Double

    var body: some View {
        let hours = seconds / 3600
        let pairs = (hours > 0 ? [hours] : []) + [seconds / 60 % 60, seconds % 60]
        HStack(spacing: cardHeight * 0.1) {
            // Counted from the right, so minutes and seconds keep their cards when the hours drop away.
            ForEach(Array(pairs.enumerated()).map { (place: pairs.count - $0.offset, value: $0.element) }, id: \.place) { pair in
                HStack(spacing: cardHeight * 0.05) {
                    FlipDigit(digit: pair.value / 10, height: cardHeight)
                    FlipDigit(digit: pair.value % 10, height: cardHeight)
                }
                if pair.place > 1 {
                    VStack(spacing: cardHeight * 0.18) {
                        ForEach(0..<2, id: \.self) { _ in Circle().frame(width: cardHeight * 0.075) }
                    }
                    .foregroundStyle(.white.opacity(0.9))
                    .shadow(color: .black.opacity(0.6), radius: 3)
                }
            }
        }
    }
}

/// One card. Changing `digit` drops the top half to reveal the new number.
private struct FlipDigit: View {
    let digit: Int
    let height: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var old: Int
    @State private var new: Int
    @State private var flips = 0

    init(digit: Int, height: Double) {
        self.digit = digit
        self.height = height
        _old = State(initialValue: digit)
        _new = State(initialValue: digit)
    }

    var body: some View {
        FlipCard(old: old, new: new, height: height, flips: flips, position: Double(flips))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.5), value: flips)
            .onChange(of: digit) {
                old = new
                new = digit
                flips += 1
            }
    }
}

private struct FlipCard: View, Animatable {
    let old: Int
    let new: Int
    let height: Double
    /// Flips started. `position` animates up to it, so the gap between them is the part still to fall.
    let flips: Int
    var position: Double

    nonisolated var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        let progress = min(max(1 - (Double(flips) - position), 0), 1)
        ZStack {
            VStack(spacing: 0) {
                half(new, top: true)
                half(progress < 1 ? old : new, top: false)
            }
            VStack(spacing: 0) {
                if progress < 0.5 {
                    half(old, top: true)
                        .overlay(shade(progress))
                        .rotation3DEffect(.degrees(-180 * progress), axis: (1, 0, 0), anchor: .bottom, perspective: 0.4)
                    Color.clear.frame(height: height / 2)
                } else if progress < 1 {
                    Color.clear.frame(height: height / 2)
                    half(new, top: false)
                        .overlay(shade(1 - progress))
                        .rotation3DEffect(.degrees(180 * (1 - progress)), axis: (1, 0, 0), anchor: .top, perspective: 0.4)
                }
            }
            Rectangle().fill(.black.opacity(0.75)).frame(height: max(height * 0.014, 1))
        }
        // `position` is already animated. Without this, SwiftUI also cross-fades the flaps and the numbers ghost.
        .transaction { $0.animation = nil }
        .frame(width: height * 0.7, height: height)
        .shadow(color: .black.opacity(0.45), radius: height * 0.06, y: height * 0.03)
    }

    /// A flap darkens as it turns edge-on.
    private func shade(_ amount: Double) -> some View { Color.black.opacity(amount * 0.9) }

    private func half(_ digit: Int, top: Bool) -> some View {
        let radius = height * 0.09
        return Text("\(digit)")
            .font(.system(size: height * 0.82, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white)
            .frame(width: height * 0.7, height: height)
            .background(LinearGradient(colors: [Color(white: 0.22), Color(white: 0.1)], startPoint: .top, endPoint: .bottom))
            .frame(height: height / 2, alignment: top ? .top : .bottom)
            .clipShape(.rect(topLeadingRadius: top ? radius : 0, bottomLeadingRadius: top ? 0 : radius,
                             bottomTrailingRadius: top ? 0 : radius, topTrailingRadius: top ? radius : 0))
    }
}
