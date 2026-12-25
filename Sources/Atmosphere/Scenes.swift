import SwiftUI
import AppKit
import ImageIO
import AtmosphereCore

/// A photograph with live weather, light and water. Animation stops when the window cannot be seen.
struct SceneView: View {
    let id: String
    var animated = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("animationsEnabled") private var animationsEnabled = true
    @State private var visible = true
    @State private var photo: ScenePhoto?
    @Environment(AppModel.self) private var model: AppModel?
    @AppStorage(SmartFeature.reactiveVisuals.rawValue) private var reactive = false

    /// Only the scene that is playing follows the sound; other thumbnails stay as designed.
    private var response: SceneResponse {
        guard reactive, let model, model.visualID == id else { return SceneResponse() }
        return SceneResponse(layers: model.layers)
    }

    var body: some View {
        GeometryReader { geometry in
            let large = geometry.size.width > 420
            Group {
                if animated && animationsEnabled && !reduceMotion {
                    TimelineView(.animation(minimumInterval: 1 / 30, paused: !visible)) { timeline in
                        frame(geometry.size, time: timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600))
                    }
                    .background(WindowVisibility(visible: $visible))
                } else {
                    frame(geometry.size, time: nil)
                }
            }
            .task(id: ScenePhoto.Key(id: id, large: large)) {
                let loaded = await SceneImages.load(id, large: large)
                if !Task.isCancelled { photo = loaded }
            }
        }
        .clipped()
        // The picture overflows its frame before clipping, so it must not take clicks itself.
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The right photograph if it is ready, or the other size of it until then.
    private func image(large: Bool) -> NSImage? {
        if let photo, photo.key == ScenePhoto.Key(id: id, large: large) { return photo.image }
        return SceneImages.cached(id, large: large) ?? SceneImages.cached(id, large: !large)
    }

    @ViewBuilder private func frame(_ size: CGSize, time: Double?) -> some View {
        let response = response
        if let image = image(large: size.width > 420), size.width > 0, size.height > 0 {
            let scale = max(size.width / image.size.width, size.height / image.size.height)
            let fill = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let t = time ?? 7
            // A slow push and drift, so even a still photograph feels alive.
            let zoom = time == nil ? 1 : 1.07 + 0.04 * sin(t * 0.045)
            let drift = time == nil ? .zero : CGSize(width: sin(t * 0.031) * size.width * 0.012,
                                                     height: cos(t * 0.027) * size.height * 0.012)
            let sway = time != nil && id == "train" ? sin(t * 7.3) * sin(t * 1.9) * size.height * 0.0025 : 0
            ZStack {
                ZStack {
                    Image(nsImage: image).resizable().interpolation(.high)
                    if time != nil {
                        Canvas { context, canvas in
                            let painter = Painter(context: context, size: canvas, t: t, response: response)
                            if let water = Self.ripples[id] {
                                painter.ripple(image, area: water.area, strength: water.strength * (id == "ocean" || id.hasPrefix("sakura") ? response.water : 1), frequency: water.frequency)
                            }
                            painter.anchored(id)
                        }
                    }
                }
                .frame(width: fill.width, height: fill.height)
                .scaleEffect(zoom)
                .offset(x: drift.width, y: drift.height + sway)
                if time != nil {
                    Canvas { context, canvas in Painter(context: context, size: canvas, t: t, response: response).weather(id) }
                }
            }
            .frame(width: size.width, height: size.height)
        } else {
            Color.black
        }
    }

    /// Water, aurora and heat haze: where each picture moves, how far per 1000 points of width, and how finely.
    private static let ripples: [String: (area: CGRect, strength: Double, frequency: CGSize)] = [
        "ocean": (CGRect(x: -0.2, y: 0.50, width: 1.4, height: 0.7), 3.5, CGSize(width: 0.035, height: 0.11)),
        "abstract": (CGRect(x: -0.2, y: -0.2, width: 1.4, height: 0.82), 7, CGSize(width: 0.012, height: 0.014)),
        "cabin": (CGRect(x: 0.2, y: 0.0, width: 0.52, height: 0.72), 3, CGSize(width: 0.05, height: 0.06)),
        "forest": (CGRect(x: -0.2, y: -0.2, width: 1.4, height: 0.75), 4, CGSize(width: 0.008, height: 0.012)),
        "sakuraPark": (CGRect(x: 0.35, y: 0.74, width: 0.85, height: 0.46), 3, CGSize(width: 0.03, height: 0.13)),
        "sakuraKyoto": (CGRect(x: -0.2, y: 0.70, width: 0.7, height: 0.5), 2.5, CGSize(width: 0.03, height: 0.12)),
        "sakuraNight": (CGRect(x: -0.2, y: 0.80, width: 1.4, height: 0.4), 2, CGSize(width: 0.04, height: 0.14)),
    ]
}

struct ScenePhoto {
    struct Key: Hashable {
        let id: String
        let large: Bool
    }
    let key: Key
    let image: NSImage
}

/// Decodes photographs away from the main thread, so no screen waits for one.
@MainActor enum SceneImages {
    private static var small: [String: NSImage] = [:]
    /// Full-window pictures take about 17 MB each, so only the latest few are kept.
    private static var large: [(id: String, image: NSImage)] = []
    private static var loading: [ScenePhoto.Key: Task<CGImage?, Never>] = [:]

    static func cached(_ id: String, large isLarge: Bool) -> NSImage? {
        isLarge ? large.first { $0.id == id }?.image : small[id]
    }

    static func load(_ id: String, large isLarge: Bool, priority: TaskPriority = .userInitiated) async -> ScenePhoto? {
        let key = ScenePhoto.Key(id: id, large: isLarge)
        if let image = cached(id, large: isLarge) { return ScenePhoto(key: key, image: image) }
        let task = loading[key] ?? Task.detached(priority: priority) { decode(id, large: isLarge) }
        loading[key] = task
        let decoded = await task.value
        loading[key] = nil
        // Another caller may have stored it while this one waited.
        if let image = cached(id, large: isLarge) { return ScenePhoto(key: key, image: image) }
        guard let decoded else { return nil }
        let image = NSImage(cgImage: decoded, size: CGSize(width: decoded.width, height: decoded.height))
        if isLarge { large = Array(([(id, image)] + large).prefix(3)) } else { small[id] = image }
        return ScenePhoto(key: key, image: image)
    }

    /// Prepares every card's picture after launch, one at a time, so grids open complete.
    static func warmUp() async {
        for scene in Catalog.scenes { _ = await load(scene.id, large: false, priority: .utility) }
    }

    private nonisolated static func decode(_ id: String, large: Bool) -> CGImage? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceShouldCacheImmediately: true,
                       kCGImageSourceThumbnailMaxPixelSize: large ? 2560 : 900] as CFDictionary
        guard let url = Catalog.sceneURL(Catalog.scenes.contains { $0.id == id } ? id : "abstract"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options)
    }
}

private struct WindowVisibility: NSViewRepresentable {
    @Binding var visible: Bool

    final class Probe: NSView {
        var onChange: ((Bool) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard let window else { return }
            NotificationCenter.default.addObserver(self, selector: #selector(changed),
                name: NSWindow.didChangeOcclusionStateNotification, object: window)
        }
        @objc private func changed() { onChange?(window?.occlusionState.contains(.visible) ?? false) }
    }

    func makeNSView(context: Context) -> Probe {
        let probe = Probe()
        probe.onChange = { visible = $0 }
        return probe
    }
    func updateNSView(_ nsView: Probe, context: Context) {}
}

private func rgb(_ hex: UInt32, _ opacity: Double = 1) -> Color {
    Color(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255,
          blue: Double(hex & 255) / 255, opacity: opacity)
}

/// Draws one frame of effects. Positions derive from `noise`, so a scene looks the same on every launch.
private struct Painter {
    var context: GraphicsContext
    let size: CGSize
    let t: Double
    var response = SceneResponse()
    var w: Double { size.width }
    var h: Double { size.height }
    var unit: Double { max(min(w, h) / 600, 0.35) }

    func noise(_ i: Int, _ salt: Int = 0) -> Double {
        let x = sin(Double(i) * 12.9898 + Double(salt) * 78.233) * 43758.5453
        return x - x.rounded(.down)
    }

    /// The fractional part, always positive: where something is on its repeating path.
    func cycle(_ value: Double) -> Double { value - value.rounded(.down) }

    func dot(_ x: Double, _ y: Double, _ r: Double, _ color: Color) {
        context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(color))
    }

    /// Redraws part of the photograph in thin slices, each nudged sideways, fading out towards its top and bottom.
    func ripple(_ photo: NSImage, area: CGRect, strength: Double, frequency: CGSize) {
        let picture = context.resolve(Image(nsImage: photo))
        let scale = w / 1000
        let region = CGRect(x: area.minX * w, y: area.minY * h, width: area.width * w, height: area.height * h)
            .intersection(CGRect(origin: .zero, size: size))
        let step = max(region.height / 70, 2), soft = max(region.height * 0.15, 1)
        for y in stride(from: region.minY, to: region.maxY, by: step) {
            let fade = max(0, min(1, (y - region.minY) / soft, (region.maxY - y) / soft))
            let wave = sin(y / scale * frequency.height + t * 1.6) + 0.5 * sin(y / scale * frequency.width * 2 - t * 1.1)
            let shift = wave * strength * scale * fade
            var slice = context
            // Inset so a shifted slice never uncovers the edge of the picture.
            slice.clip(to: Path(CGRect(x: region.minX, y: y, width: region.width, height: step + 0.5)))
            slice.draw(picture, in: CGRect(x: shift - 8 * scale, y: 0, width: w + 16 * scale, height: h))
        }
    }

    /// Light added on top of the photograph.
    func glow(_ x: Double, _ y: Double, _ radius: Double, _ color: Color) {
        var light = context
        light.blendMode = .plusLighter
        let center = CGPoint(x: x * w, y: y * h), r = radius * w
        light.fill(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)),
            with: .radialGradient(Gradient(colors: [color, color.opacity(0)]), center: center, startRadius: 0, endRadius: r))
    }

    func flicker(_ seed: Int) -> Double {
        0.82 + 0.1 * sin(t * 9 + Double(seed)) * sin(t * 5.3 + Double(seed) * 2) + 0.08 * sin(t * 2.1 + Double(seed))
    }

    func twinkle(_ count: Int, x: ClosedRange<Double>, y: ClosedRange<Double>) {
        for i in 0..<count {
            let pulse = pow(max(0, sin(t * (0.6 + noise(i, 3) * 1.4) + noise(i, 4) * 6.28)), 3)
            let px = (x.lowerBound + (x.upperBound - x.lowerBound) * noise(i, 1)) * w
            let py = (y.lowerBound + (y.upperBound - y.lowerBound) * noise(i, 2)) * h
            let r = (0.6 + noise(i, 5)) * unit
            dot(px, py, r * 3, .white.opacity(pulse * 0.12))
            dot(px, py, r, .white.opacity(pulse * 0.9))
        }
    }

    func shootingStar(every period: Double) {
        let index = Int(t / period)
        let progress = cycle(t / period) * period / 1.1
        guard progress < 1 else { return }
        let head = CGPoint(x: w * (0.1 + 0.5 * noise(index, 70) + 0.3 * progress),
                           y: h * (0.05 + 0.25 * noise(index, 71) + 0.18 * progress))
        let tail = CGPoint(x: head.x - 150 * unit, y: head.y - 55 * unit)
        var streak = Path()
        streak.move(to: tail)
        streak.addLine(to: head)
        context.stroke(streak, with: .linearGradient(Gradient(colors: [.clear, .white.opacity(sin(.pi * progress))]),
            startPoint: tail, endPoint: head), lineWidth: 2 * unit)
    }

    /// Embers, fireflies, dust or steam: soft points drifting on a slow path.
    func motes(_ count: Int, x: ClosedRange<Double>, y: ClosedRange<Double>, speed: Double, radius: Double,
               wander: Double = 0.015, color: Color) {
        for i in 0..<count {
            let life = cycle(noise(i, 11) + t * speed * (0.5 + noise(i, 12)))
            let px = x.lowerBound + (x.upperBound - x.lowerBound) * noise(i, 10) + wander * sin(t * (0.5 + noise(i, 14)) + Double(i))
            let py = y.upperBound - (y.upperBound - y.lowerBound) * life + wander * 0.5 * cos(t * 0.8 + Double(i))
            let r = radius * unit * (0.6 + noise(i, 13)), alpha = sin(.pi * life)
            dot(px * w, py * h, r * 3, color.opacity(alpha * 0.18))
            dot(px * w, py * h, r, color.opacity(alpha * 0.85))
        }
    }

    /// Wide, faint banks of fog sliding sideways.
    func mist(y: Double, color: Color, speed: Double) {
        for i in 0..<6 {
            let x = cycle(noise(i, 20) + t * speed * (0.6 + noise(i, 21))) * 1.8 - 0.4
            let centerY = (y + 0.14 * (noise(i, 22) - 0.5)) * h
            var bank = context
            bank.translateBy(x: x * w, y: centerY)
            bank.scaleBy(x: 1, y: 0.28)
            let r = w * (0.18 + 0.14 * noise(i, 23))
            bank.fill(Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)),
                with: .radialGradient(Gradient(colors: [color, color.opacity(0)]), center: .zero, startRadius: 0, endRadius: r))
        }
    }

    func birds(_ count: Int, y: Double, color: Color) {
        for i in 0..<Int(Double(count) * response.birds) {
            let x = cycle(t * 0.018 + Double(i) * 0.035 + noise(i, 80) * 0.03) * 1.5 - 0.25
            let py = (y + 0.05 * noise(i, 81) + 0.008 * sin(t * 0.9 + Double(i))) * h
            let span = (7 + 5 * noise(i, 82)) * unit, flap = sin(t * 6 + Double(i) * 2) * span * 0.55
            var wings = Path()
            wings.move(to: CGPoint(x: x * w - span, y: py - flap))
            wings.addQuadCurve(to: CGPoint(x: x * w, y: py), control: CGPoint(x: x * w - span * 0.4, y: py - span * 0.4))
            wings.addQuadCurve(to: CGPoint(x: x * w + span, y: py - flap), control: CGPoint(x: x * w + span * 0.4, y: py - span * 0.4))
            context.stroke(wings, with: .color(color), lineWidth: 1.6 * unit)
        }
    }

    func rain(_ count: Int, opacity: Double) {
        // Two depths: fine and slow behind, long and quick in front.
        for (layer, (length, speed, width)) in [(14.0, 0.8, 0.8), (30.0, 1.4, 1.5)].enumerated() {
            var path = Path()
            for i in 0..<Int(Double(count) * response.rain) / (layer + 1) {
                let y = cycle(noise(i, 7 + layer) + t * speed * (0.85 + 0.3 * noise(i, 8))) * (h + 80) - 40
                let x = noise(i, 6 + layer * 9) * (w + 60)
                path.move(to: CGPoint(x: x, y: y))
                path.addLine(to: CGPoint(x: x - length * 0.18 * unit, y: y + length * unit))
            }
            context.stroke(path, with: .color(rgb(0xcfe0ff, opacity)), lineWidth: width * unit)
        }
    }

    /// Drops that hang on the glass, then run down leaving a trail.
    func runningDrops(_ count: Int) {
        for i in 0..<Int(Double(count) * response.rain) {
            let progress = cycle(noise(i, 90) + t * (0.04 + 0.06 * noise(i, 91)))
            let fall = progress * progress
            let x = noise(i, 92) * w + sin(fall * 22 + Double(i)) * 4 * unit, y = fall * (h * 1.25) - h * 0.05
            let r = (3 + 4 * noise(i, 93)) * unit
            var trail = Path()
            trail.move(to: CGPoint(x: x, y: y - min(fall * h, 130 * unit)))
            trail.addLine(to: CGPoint(x: x, y: y))
            context.stroke(trail, with: .linearGradient(Gradient(colors: [.clear, .white.opacity(0.28)]),
                startPoint: CGPoint(x: x, y: y - 130 * unit), endPoint: CGPoint(x: x, y: y)), lineWidth: r * 0.7)
            context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2.5)), with: .color(.black.opacity(0.35)))
            dot(x, y + r * 0.7, r * 0.45, .white.opacity(0.85))
        }
    }

    /// Cherry petals in three depths, tumbling in a gusting wind.
    func petals(_ count: Int, tint: UInt32 = 0xffc4d6) {
        var petal = Path()
        petal.move(to: CGPoint(x: 0, y: 1))
        petal.addCurve(to: CGPoint(x: -0.25, y: -1), control1: CGPoint(x: -0.9, y: 0.5), control2: CGPoint(x: -0.95, y: -0.8))
        petal.addLine(to: CGPoint(x: 0, y: -0.65))
        petal.addLine(to: CGPoint(x: 0.25, y: -1))
        petal.addCurve(to: CGPoint(x: 0, y: 1), control1: CGPoint(x: 0.95, y: -0.8), control2: CGPoint(x: 0.9, y: 0.5))
        let gust = sin(t * 0.23) + 0.6 * sin(t * 0.11 + 2)
        let area = min(max(w * h / 700_000, 0.3), 2.2)

        for (depth, (share, radius, speed, blur)) in
                [(0.55, 4.0, 0.035, 0.0), (0.33, 7.5, 0.055, 0.0), (0.12, 17.0, 0.095, 3.0)].enumerated() {
            context.drawLayer { layer in
                if blur > 0 { layer.addFilter(.blur(radius: blur * unit)) }
                for i in 0..<Int(Double(count) * share * area * response.wind) {
                    let n = i + depth * 1000
                    let fall = cycle(noise(n, 100) + t * speed * (0.7 + 0.6 * noise(n, 101)))
                    let x = cycle(noise(n, 102) + fall * 0.25 + t * 0.012 * (1 + noise(n, 103))
                                  + gust * 0.03 + 0.025 * sin(t * 1.1 + Double(n))) * 1.2 - 0.1
                    var one = layer
                    one.translateBy(x: x * w, y: (fall * 1.15 - 0.07) * h)
                    one.rotate(by: .radians(t * (noise(n, 104) - 0.5) * 3 + noise(n, 105) * 6.28))
                    // Squashing one axis reads as the petal flipping over in the air.
                    let flip = cos(t * (1.2 + 2 * noise(n, 106)) + noise(n, 107) * 6.28)
                    let r = radius * unit * (0.75 + 0.5 * noise(n, 108))
                    one.scaleBy(x: r * (0.25 + 0.75 * abs(flip)), y: r)
                    one.fill(petal, with: .linearGradient(
                        Gradient(colors: [rgb(flip > 0 ? 0xfff0f5 : 0xffdbe6, 0.95), rgb(tint, 0.92)]),
                        startPoint: CGPoint(x: 0, y: -1), endPoint: CGPoint(x: 0, y: 1)))
                }
            }
        }
    }

    /// Effects pinned to places in the photograph. Coordinates are fractions of the picture.
    func anchored(_ id: String) {
        switch id {
        case "mountains":
            twinkle(90, x: 0.25...0.85, y: 0...0.55)
            shootingStar(every: 8)
            mist(y: 0.86, color: .white.opacity(0.07), speed: 0.008)
        case "forest":
            mist(y: 0.3, color: rgb(0xe8efc8, 0.22), speed: 0.009)
            mist(y: 0.68, color: rgb(0xdbe6d0, 0.16), speed: -0.006)
            birds(5, y: 0.2, color: .black.opacity(0.55))
        case "meadow":
            birds(6, y: 0.26, color: .black.opacity(0.6))
            motes(45, x: 0...1, y: 0.55...0.98, speed: 0.02, radius: 2.2, wander: 0.03, color: rgb(0xfff08a))
        case "ocean":
            glow(0.47, 0.35, 0.13 + 0.008 * sin(t * 0.8), rgb(0xffc37a, 0.35))
            for i in 0..<60 {
                let y = 0.52 + 0.46 * noise(i, 120)
                let x = 0.47 + (noise(i, 121) - 0.5) * (0.06 + (y - 0.5) * 0.35)
                let shine = pow(max(0, sin(t * (2 + 2 * noise(i, 122)) + noise(i, 123) * 6.28)), 6)
                context.fill(Path(ellipseIn: CGRect(x: x * w, y: y * h, width: 14 * unit, height: 2 * unit)),
                    with: .color(rgb(0xfff0c8, shine * 0.9)))
            }
            birds(4, y: 0.16, color: rgb(0x2a0f0a, 0.7))
        case "nightSky":
            twinkle(220, x: 0...1, y: 0...1)
            shootingStar(every: 4.5)
        case "abstract":
            for i in 0..<3 {
                glow(0.35 + 0.2 * Double(i) + 0.09 * sin(t * 0.21 + Double(i) * 2), 0.3 + 0.06 * cos(t * 0.17 + Double(i)),
                     0.2, rgb(i == 1 ? 0x8a5cff : 0x35f0a0, 0.10 + 0.07 * sin(t * 0.5 + Double(i) * 1.7)))
            }
            twinkle(60, x: 0...1, y: 0...0.55)
            shootingStar(every: 11)
        case "cabin":
            glow(0.45, 0.55, 0.42, rgb(0xff7a1f, 0.20 * flicker(1) * response.fire))
            glow(0.42, 0.72, 0.18, rgb(0xffb347, 0.25 * flicker(4) * response.fire))
            motes(Int(55 * response.fire), x: 0.3...0.62, y: 0.0...0.68, speed: 0.22, radius: 1.5, wander: 0.04, color: rgb(0xffb45a))
        case "library":
            for (i, lamp) in [(0.045, 0.41), (0.40, 0.39), (0.845, 0.25)].enumerated() {
                glow(lamp.0, lamp.1, 0.09, rgb(0xffc978, 0.32 * (0.9 + 0.1 * sin(t * 1.3 + Double(i)))))
            }
            motes(70, x: 0.05...0.8, y: 0.15...0.9, speed: 0.012, radius: 1.3, wander: 0.025, color: rgb(0xfff2cf))
        case "cafe":
            for (i, bulb) in [(0.59, 0.23), (0.635, 0.15), (0.71, 0.02), (0.07, 0.05)].enumerated() {
                glow(bulb.0, bulb.1, 0.11, rgb(0xffa94d, 0.34 * flicker(i * 3)))
            }
            motes(16, x: 0.63...0.67, y: 0.42...0.66, speed: 0.1, radius: 3.5, wander: 0.012, color: .white.opacity(0.35))
            motes(30, x: 0.1...0.9, y: 0.1...0.8, speed: 0.012, radius: 1.1, wander: 0.02, color: rgb(0xffe2b0))
        case "train":
            // Light and shadow sweeping past the window.
            context.drawLayer { layer in
                layer.clip(to: Path(CGRect(x: w * 0.235, y: h * 0.32, width: w * 0.515, height: h * 0.35)))
                for i in 0..<5 {
                    let x = (1 - cycle(t * (0.35 + 0.2 * noise(i, 130)) + noise(i, 131))) * 1.1 * w
                    layer.fill(Path(CGRect(x: x, y: 0, width: (20 + 50 * noise(i, 132)) * unit, height: h)),
                        with: .color((i.isMultiple(of: 2) ? Color.white : .black).opacity(0.14)))
                }
                for i in 0..<40 {
                    let x = (1 - cycle(t * (0.5 + noise(i, 133)) + noise(i, 134))) * w
                    let y = h * (0.32 + 0.35 * noise(i, 135))
                    var streak = Path()
                    streak.move(to: CGPoint(x: x, y: y))
                    streak.addLine(to: CGPoint(x: x + 22 * unit, y: y - 3 * unit))
                    layer.stroke(streak, with: .color(.white.opacity(0.45)), lineWidth: unit)
                }
            }
        case "sakuraNight":
            for (i, lamp) in [(0.19, 0.45), (0.33, 0.72), (0.66, 0.62), (0.81, 0.68)].enumerated() {
                glow(lamp.0, lamp.1, 0.1, rgb(i.isMultiple(of: 2) ? 0xff9ec4 : 0xffd9a0, 0.22 + 0.05 * sin(t * 0.9 + Double(i))))
            }
        case "sakuraPrint":
            for (i, torch) in [(0.175, 0.71), (0.275, 0.72), (0.515, 0.70), (0.68, 0.72)].enumerated() {
                glow(torch.0, torch.1, 0.08, rgb(0xff7a3d, 0.34 * flicker(i * 5)))
                motes(9, x: torch.0 - 0.012...torch.0 + 0.012, y: torch.1 - 0.2...torch.1, speed: 0.2, radius: 1.3,
                      color: rgb(0xff8a3d))
            }
        case "sakuraPark", "sakuraBloom", "sakuraKyoto":
            glow(0.12, 0.05, 0.4 + 0.02 * sin(t * 0.4), rgb(0xfff0d0, 0.16))
        default:
            break
        }
    }

    /// Effects in front of the lens, filling the view whatever the picture's shape.
    func weather(_ id: String) {
        switch id {
        case "rainWindow":
            rain(150, opacity: 0.16)
            runningDrops(28)
        case "library":
            break
        case "sakuraPark": petals(110)
        case "sakuraBloom": petals(170)
        case "sakuraKyoto": petals(90)
        case "sakuraPrint": petals(100, tint: 0xf7a1b5)
        case "sakuraNight":
            rain(70, opacity: 0.14)
            petals(80, tint: 0xff9ebc)
        default:
            break
        }
    }
}
