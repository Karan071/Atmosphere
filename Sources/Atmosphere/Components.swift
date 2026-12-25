import SwiftUI
import AtmosphereCore

extension AppModel {
    /// The line under the name in the player bar and the menu bar.
    var status: String {
        let state = isWaking ? "Fading in" : isPlaying ? "Playing" : "Paused"
        return isEdited ? "\(state) · Edited" : state
    }
}

struct PlayButton: View {
    @Environment(AppModel.self) private var model
    var size: Double = 34

    var body: some View {
        Button { model.togglePlay() } label: {
            Image(systemName: model.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                .resizable().frame(width: size, height: size)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.isPlaying ? "Pause" : "Play")
        .help(model.isPlaying ? "Pause" : "Play")
    }
}

struct MasterVolume: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "speaker.fill").foregroundStyle(.secondary)
            Slider(value: Binding(get: { model.masterVolume }, set: { model.setMaster($0) }), in: 0...1)
                .labelsHidden()
                .accessibilityLabel("Master volume")
            Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
        }
    }
}

struct SleepTimerMenu: View {
    @Environment(AppModel.self) private var model
    @State private var custom = false
    @State private var minutes = 20

    static func format(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }

    var body: some View {
        Menu {
            ForEach(SleepTimer.presets, id: \.self) { value in
                Button("\(value) minutes") { model.startSleepTimer(minutes: Double(value)) }
            }
            Button("Custom…") { custom = true }
            if model.sleepTimer != nil {
                Divider()
                Button("Cancel Timer") { model.cancelSleepTimer() }
            }
        } label: {
            Label(model.sleepTimer == nil ? "Sleep" : Self.format(model.sleepRemaining), systemImage: "moon.zzz")
                .monospacedDigit()
        }
        .fixedSize()
        .help("Sleep timer")
        .popover(isPresented: $custom) {
            HStack {
                Stepper("\(minutes) min", value: $minutes, in: 1...720, step: 5)
                Button("Start") {
                    model.startSleepTimer(minutes: Double(minutes))
                    custom = false
                }
            }
            .padding()
        }
    }
}

struct LayerRow: View {
    @Environment(AppModel.self) private var model
    let layer: Layer
    var compact = false

    private func binding<Value>(_ keyPath: WritableKeyPath<Layer, Value>) -> Binding<Value> {
        Binding(get: { layer[keyPath: keyPath] }, set: {
            var copy = layer
            copy[keyPath: keyPath] = $0
            model.update(copy)
        })
    }

    var body: some View {
        let info = model.info(for: layer.soundID)
        let missing = model.missing.contains(layer.soundID)
        HStack(spacing: 10) {
            Image(systemName: missing ? "exclamationmark.triangle.fill" : info.symbol)
                .frame(width: 22)
                .foregroundStyle(missing ? .yellow : .primary)
                .help(missing ? "This file is missing or cannot be read." : info.name)
            Text(info.name).frame(width: compact ? 90 : 130, alignment: .leading).lineLimit(1)
            Slider(value: binding(\.volume), in: 0...1)
                .disabled(!layer.enabled || layer.muted)
                .labelsHidden()
                .accessibilityLabel("\(info.name) volume")
            if !compact {
                Text(layer.volume, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit().foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
            }
            Button { binding(\.muted).wrappedValue.toggle() } label: {
                Image(systemName: layer.muted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 20)
            }
            .buttonStyle(.borderless)
            .disabled(!layer.enabled)
            .accessibilityLabel(layer.muted ? "Unmute \(info.name)" : "Mute \(info.name)")
            if !compact {
                Toggle("Enable \(info.name)", isOn: binding(\.enabled)).labelsHidden().toggleStyle(.switch).controlSize(.mini)
                Button { model.removeSound(layer.soundID) } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Remove \(info.name)")
            }
        }
    }
}

/// Artwork with a title, used by Discover and Saved.
struct MixCard<Actions: View>: View {
    @Environment(AppModel.self) private var model
    let mix: Mix
    let subtitle: String
    let origin: AppModel.Origin
    @ViewBuilder var actions: Actions
    @State private var hovering = false

    var body: some View {
        let current = model.isPlaying(origin)
        VStack(alignment: .leading, spacing: 8) {
            Button { model.choose(origin) } label: {
                SceneView(id: mix.visualID, animated: hovering || current)
                    .aspectRatio(1.6, contentMode: .fit)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: current ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 30)).foregroundStyle(.white).shadow(radius: 4).padding(10)
                            .contentTransition(.symbolEffect(.replace))
                            .scaleEffect(hovering ? 1.15 : 1)
                    }
                    .clipShape(.rect(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(current ? Color.accentColor : .clear, lineWidth: 3))
            }
            .buttonStyle(.plain)
            .contentShape(.rect(cornerRadius: 12))
            .hoverLift($hovering)
            .accessibilityLabel("\(current ? "Pause" : "Play") \(mix.name)")
            .accessibilityValue(current ? "Playing" : "")
            HStack(alignment: .firstTextBaseline) {
                Text(mix.name).font(.headline)
                Spacer()
                actions
            }
            Text(subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
            Text(mix.layers.map { model.info(for: $0.soundID).name }.joined(separator: " · "))
                .font(.caption).foregroundStyle(.tertiary).lineLimit(1)
        }
    }
}

struct FavoriteButton: View {
    @Environment(AppModel.self) private var model
    let template: Template

    var body: some View {
        let favorite = model.favorites.contains(template.id)
        Button { model.toggleFavorite(template.id) } label: {
            Image(systemName: favorite ? "heart.fill" : "heart").foregroundStyle(favorite ? .pink : .secondary)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(favorite ? "Remove \(template.name) from favorites" : "Add \(template.name) to favorites")
    }
}

struct TemplateCard: View {
    @Environment(AppModel.self) private var model
    let template: Template

    var body: some View {
        MixCard(mix: template.mix, subtitle: template.summary, origin: .template(template.id)) {
            FavoriteButton(template: template)
        }
    }
}

let cardColumns = [GridItem(.adaptive(minimum: 230), spacing: 20, alignment: .top)]

extension View {
    /// Liquid Glass on macOS 26 and later, a translucent material before that.
    @ViewBuilder func glassPanel(cornerRadius: CGFloat) -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
        } else {
            background(.ultraThinMaterial, in: .rect(cornerRadius: cornerRadius))
        }
    }

    /// Keeps `width` at the width this view is given. Bars use it to pick their compact form; `ViewThatFits` would
    /// build and measure both forms again on every layout.
    func readWidth(_ width: Binding<Double>) -> some View {
        frame(maxWidth: .infinity)
            .onGeometryChange(for: Double.self) { $0.size.width } action: { width.wrappedValue = $0 }
    }

    /// Shows just the symbol when space is short. The title stays for VoiceOver.
    @ViewBuilder func iconOnly(_ compact: Bool) -> some View {
        if compact { labelStyle(.iconOnly) } else { self }
    }

    @ViewBuilder func prominentGlassButton() -> some View {
        if #available(macOS 26, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent)
        }
    }
}

private struct HoverLift: ViewModifier {
    @Binding var hovering: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(hovering && !reduceMotion ? 1.03 : 1)
            .shadow(color: .black.opacity(hovering ? 0.45 : 0), radius: 14, y: 8)
            .animation(.spring(duration: 0.35, bounce: 0.3), value: hovering)
            .onHover { hovering = $0 }
    }
}

extension View {
    func hoverLift(_ hovering: Binding<Bool>) -> some View { modifier(HoverLift(hovering: hovering)) }
}

/// Sakura scenes turn the controls pink.
func sceneTint(_ visualID: String) -> Color? {
    visualID.hasPrefix("sakura") ? Color(.sRGB, red: 0.95, green: 0.45, blue: 0.64) : nil
}
