import SwiftUI
import AppKit

/// An original, procedurally drawn environment. Animation stops when the window cannot be seen.
struct SceneView: View {
    let id: String
    var animated = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("animationsEnabled") private var animationsEnabled = true
    @State private var visible = true

    var body: some View {
        Group {
            if animated && animationsEnabled && !reduceMotion {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: !visible)) { timeline in
                    canvas(time: timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600))
                }
                .background(WindowVisibility(visible: $visible))
            } else {
                canvas(time: 7)
            }
        }
        .accessibilityHidden(true)
    }

    private func canvas(time: Double) -> some View {
        Canvas { context, size in
            Painter(context: context, size: size, t: time).draw(id)
        }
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

/// Draws one frame. Positions derive from `noise`, so a scene looks the same on every launch.
private struct Painter {
    var context: GraphicsContext
    let size: CGSize
    let t: Double
    var w: Double { size.width }
    var h: Double { size.height }
    var unit: Double { min(w, h) / 600 }

    func noise(_ i: Int, _ salt: Int = 0) -> Double {
        let x = sin(Double(i) * 12.9898 + Double(salt) * 78.233) * 43758.5453
        return x - x.rounded(.down)
    }

    func fill(_ path: Path, _ color: Color) { context.fill(path, with: .color(color)) }

    func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ color: Color, radius: Double = 0) {
        fill(Path(roundedRect: CGRect(x: x * w, y: y * h, width: width * w, height: height * h), cornerRadius: radius * unit), color)
    }

    func dot(_ x: Double, _ y: Double, _ r: Double, _ color: Color) {
        fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), color)
    }

    func sky(_ colors: [Color]) {
        context.fill(Path(CGRect(origin: .zero, size: size)),
            with: .linearGradient(Gradient(colors: colors), startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
    }

    func glow(_ x: Double, _ y: Double, _ radius: Double, _ color: Color) {
        let center = CGPoint(x: x * w, y: y * h)
        let r = radius * max(w, h)
        context.fill(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)),
            with: .radialGradient(Gradient(colors: [color, color.opacity(0)]), center: center, startRadius: 0, endRadius: r))
    }

    func ridge(base: Double, height: Double, peaks: Int, salt: Int, color: Color) {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: h))
        for i in 0...peaks * 2 {
            let lift = i.isMultiple(of: 2) ? 0.2 * noise(i, salt) : 0.5 + 0.5 * noise(i, salt)
            path.addLine(to: CGPoint(x: w * Double(i) / Double(peaks * 2), y: h * (base - height * lift)))
        }
        path.addLine(to: CGPoint(x: w, y: h))
        fill(path, color)
    }

    func stars(_ count: Int, below: Double) {
        for i in 0..<count {
            let twinkle = 0.35 + 0.65 * abs(sin(t * (0.2 + noise(i, 3)) + noise(i, 4) * 6))
            dot(noise(i, 1) * w, noise(i, 2) * h * below, (0.5 + noise(i, 5)) * unit * 1.2, .white.opacity(twinkle * 0.8))
        }
    }

    func rain(_ count: Int, in rect: CGRect, opacity: Double) {
        var path = Path()
        for i in 0..<count {
            let speed = 0.7 + noise(i, 8) * 0.6
            let y = (noise(i, 7) + t * speed).truncatingRemainder(dividingBy: 1)
            let x = rect.minX + noise(i, 6) * rect.width
            let top = rect.minY + y * rect.height
            path.move(to: CGPoint(x: x, y: top))
            path.addLine(to: CGPoint(x: x - 3 * unit, y: min(top + 18 * unit, rect.maxY)))
        }
        context.stroke(path, with: .color(rgb(0xbfd4ff, opacity)), lineWidth: unit)
    }

    /// Embers, fireflies, leaves or steam: small dots drifting on a slow path.
    func motes(_ count: Int, x: ClosedRange<Double>, y: ClosedRange<Double>, speed: Double, radius: Double, color: Color) {
        let spanX = x.upperBound - x.lowerBound, spanY = y.upperBound - y.lowerBound
        for i in 0..<count {
            let progress = (noise(i, 11) + t * speed * (0.5 + noise(i, 12))).truncatingRemainder(dividingBy: 1)
            let life = progress < 0 ? progress + 1 : progress
            let px = x.lowerBound + spanX * noise(i, 10) + 0.015 * sin(t * 0.7 + Double(i))
            dot(px * w, (y.upperBound - spanY * life) * h, radius * unit * (0.6 + noise(i, 13)), color.opacity(sin(.pi * life)))
        }
    }

    func pine(_ x: Double, _ base: Double, _ height: Double, _ color: Color, sway: Double) {
        let tall = height * h, foot = base * h, cx = x * w
        for tier in 0..<3 {
            let top = foot - tall * (1 - Double(tier) * 0.22)
            let bottom = foot - tall * (0.45 - Double(tier) * 0.22)
            let half = tall * (0.14 + Double(tier) * 0.05)
            var path = Path()
            path.move(to: CGPoint(x: cx + sway * (3 - Double(tier)) * unit, y: top))
            path.addLine(to: CGPoint(x: cx + half, y: bottom))
            path.addLine(to: CGPoint(x: cx - half, y: bottom))
            fill(path, color)
        }
    }

    func fire(_ x: Double, _ y: Double, _ scale: Double) {
        let flicker = 0.9 + 0.1 * sin(t * 9) * sin(t * 5.3)
        glow(x, y - 0.04, 0.38 * flicker, rgb(0xff8a3d, 0.38))
        for (i, color) in [rgb(0xd9481c), rgb(0xff8c2b), rgb(0xffd66b)].enumerated() {
            for tongue in 0..<3 {
                let shrink = 1 - Double(i) * 0.27
                let base = CGPoint(x: x * w + Double(tongue - 1) * 28 * unit * scale * shrink, y: y * h)
                let tall = (95 + 25 * sin(t * (4 + Double(tongue)) + Double(i))) * unit * scale * shrink * (tongue == 1 ? 1.25 : 0.8)
                let half = 26 * unit * scale * shrink
                let lean = sin(t * 3 + Double(tongue * 2 + i)) * 12 * unit * scale
                var path = Path()
                path.move(to: CGPoint(x: base.x - half, y: base.y))
                path.addQuadCurve(to: CGPoint(x: base.x + lean, y: base.y - tall), control: CGPoint(x: base.x - half, y: base.y - tall * 0.45))
                path.addQuadCurve(to: CGPoint(x: base.x + half, y: base.y), control: CGPoint(x: base.x + half, y: base.y - tall * 0.45))
                fill(path, color)
            }
        }
        motes(18, x: x - 0.06...x + 0.06, y: y - 0.3...y - 0.05, speed: 0.25, radius: 1.6, color: rgb(0xffb45a))
    }

    func window(_ x: Double, _ y: Double, _ width: Double, _ height: Double, frame: Color) {
        let rect = CGRect(x: x * w, y: y * h, width: width * w, height: height * h)
        context.fill(Path(rect), with: .linearGradient(Gradient(colors: [rgb(0x0b1a33), rgb(0x27476b)]),
            startPoint: CGPoint(x: rect.midX, y: rect.minY), endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
        rain(Int(width * 140), in: rect, opacity: 0.45)
        context.stroke(Path(rect), with: .color(frame), lineWidth: 10 * unit)
        box(x + width / 2 - 0.003, y, 0.006, height, frame)
        box(x, y + height * 0.42, width, 0.01, frame)
    }

    func draw(_ id: String) {
        switch id {
        case "mountains":
            sky([rgb(0x050a1f), rgb(0x1b2a52), rgb(0x4a4d7a)])
            stars(140, below: 0.6)
            glow(0.76, 0.2, 0.16, rgb(0xdfe6ff, 0.35))
            dot(0.76 * w, 0.2 * h, 26 * unit, rgb(0xf4f1e4))
            ridge(base: 0.82, height: 0.38, peaks: 4, salt: 1, color: rgb(0x2b3560))
            ridge(base: 0.9, height: 0.3, peaks: 6, salt: 2, color: rgb(0x1a2244))
            ridge(base: 1.0, height: 0.2, peaks: 9, salt: 3, color: rgb(0x0b1026))
        case "forest":
            sky([rgb(0x8fc3c9), rgb(0xd9e6c3), rgb(0xf3e2b0)])
            glow(0.3, 0.3, 0.4, rgb(0xfff3c4, 0.8))
            for (row, color) in [rgb(0x7ea58a), rgb(0x47735c), rgb(0x1f4636)].enumerated() {
                for i in 0..<18 {
                    pine((Double(i) + noise(i, row)) / 17, 0.74 + Double(row) * 0.14,
                         0.26 + 0.1 * noise(i, row + 20) + Double(row) * 0.04, color, sway: sin(t * 0.8 + Double(i)))
                }
                box(0, 0.73 + Double(row) * 0.14, 1, 0.3, color)
            }
            motes(40, x: 0...1, y: 0.2...0.9, speed: -0.04, radius: 2.5, color: rgb(0xf6e7a1))
        case "meadow":
            sky([rgb(0x2a2356), rgb(0x9a4f73), rgb(0xf0a35e)])
            stars(40, below: 0.3)
            glow(0.5, 0.68, 0.3, rgb(0xffd08a, 0.8))
            ridge(base: 0.8, height: 0.1, peaks: 3, salt: 4, color: rgb(0x3b2a4a))
            box(0, 0.78, 1, 0.22, rgb(0x1c1a2c))
            var grass = Path()
            for i in 0..<220 {
                let x = noise(i, 30) * w, foot = h * (0.8 + 0.2 * noise(i, 31))
                grass.move(to: CGPoint(x: x, y: foot))
                grass.addLine(to: CGPoint(x: x + sin(t * 1.3 + x / 90) * 8 * unit, y: foot - (18 + 40 * noise(i, 32)) * unit))
            }
            context.stroke(grass, with: .color(rgb(0x14121f)), lineWidth: 2 * unit)
            motes(30, x: 0...1, y: 0.55...0.95, speed: 0.03, radius: 2.2, color: rgb(0xf9f08a))
        case "ocean":
            sky([rgb(0x27486e), rgb(0xd98d6a), rgb(0xf6c58a)])
            glow(0.62, 0.5, 0.3, rgb(0xffe2ae, 0.9))
            dot(0.62 * w, 0.5 * h, 40 * unit, rgb(0xffedc7))
            for band in 0..<7 {
                let depth = Double(band) / 6
                var path = Path()
                path.move(to: CGPoint(x: 0, y: h))
                for step in 0...60 {
                    let x = Double(step) / 60
                    let swell = sin(x * (14 - 6 * depth) + t * (0.5 + depth * 0.6) + Double(band) * 1.7)
                    path.addLine(to: CGPoint(x: x * w, y: h * (0.56 + depth * 0.36 + swell * (0.004 + 0.016 * depth))))
                }
                path.addLine(to: CGPoint(x: w, y: h))
                fill(path, Color(.sRGB, red: 0.18 - 0.14 * depth, green: 0.38 - 0.24 * depth, blue: 0.5 - 0.24 * depth))
            }
        case "rainWindow":
            sky([rgb(0x0a1224), rgb(0x1e3350), rgb(0x2d4057)])
            for i in 0..<28 {
                let color = [rgb(0xffc46b), rgb(0x6bc7ff), rgb(0xff7a90)][i % 3]
                glow(noise(i, 40), 0.55 + 0.4 * noise(i, 41), 0.025 + 0.035 * noise(i, 42), color.opacity(0.45))
            }
            rain(260, in: CGRect(origin: .zero, size: size), opacity: 0.4)
            for i in 0..<90 {
                dot(noise(i, 43) * w, noise(i, 44) * h, (1 + 2.5 * noise(i, 45)) * unit, .white.opacity(0.18))
            }
            box(0.495, 0, 0.01, 1, rgb(0x05080f))
            box(0, 0.93, 1, 0.07, rgb(0x05080f))
        case "nightSky":
            sky([rgb(0x02030d), rgb(0x0d1238), rgb(0x2a2050)])
            glow(0.3, 0.35, 0.3, rgb(0x6d4bd1, 0.3))
            glow(0.55, 0.5, 0.25, rgb(0x2b8fb8, 0.22))
            stars(320, below: 0.95)
            let phase = t.truncatingRemainder(dividingBy: 9) / 9
            if phase < 0.12 {
                let x = w * (0.2 + phase * 4), y = h * (0.1 + phase * 1.6)
                var streak = Path()
                streak.move(to: CGPoint(x: x, y: y))
                streak.addLine(to: CGPoint(x: x - 70 * unit, y: y - 28 * unit))
                context.stroke(streak, with: .color(.white.opacity(0.7)), lineWidth: 1.5 * unit)
            }
            ridge(base: 1.02, height: 0.16, peaks: 5, salt: 6, color: rgb(0x05060f))
        case "cabin":
            sky([rgb(0x24140f), rgb(0x3a2014)])
            for i in 0..<9 { box(0, Double(i) * 0.09, 1, 0.004, rgb(0x140a06, 0.8)) }
            window(0.08, 0.14, 0.22, 0.32, frame: rgb(0x5a3520))
            box(0.42, 0.3, 0.44, 0.52, rgb(0x6b4a3a), radius: 8)
            box(0.4, 0.28, 0.48, 0.05, rgb(0x8a5a38), radius: 4)
            box(0.5, 0.46, 0.28, 0.36, rgb(0x0d0605), radius: 30)
            box(0, 0.82, 1, 0.18, rgb(0x1c0f0a))
            box(0.56, 0.775, 0.16, 0.025, rgb(0x3d2213), radius: 8)
            fire(0.64, 0.79, 1)
        case "library":
            sky([rgb(0x17120f), rgb(0x2a1e18)])
            for side in [0.0, 0.72] {
                for shelf in 0..<6 {
                    let y = 0.04 + Double(shelf) * 0.16
                    var x = side + 0.01
                    var i = shelf * 31 + Int(side * 100)
                    while x < side + 0.26 {
                        let width = 0.008 + 0.012 * noise(i, 50), height = 0.09 + 0.045 * noise(i, 51)
                        box(x, y + 0.14 - height, width, height, [rgb(0x7c3b32), rgb(0x3e5c58), rgb(0x8a6a3a), rgb(0x40466b), rgb(0x5b3f56)][Int(noise(i, 52) * 5)], radius: 2)
                        x += width + 0.002
                        i += 1
                    }
                    box(side, y + 0.14, 0.28, 0.018, rgb(0x4a2f20))
                }
            }
            window(0.34, 0.08, 0.32, 0.62, frame: rgb(0x3b2a20))
            box(0, 0.84, 1, 0.16, rgb(0x241710))
            glow(0.24, 0.72, 0.28, rgb(0xffc978, 0.45))
            box(0.237, 0.72, 0.006, 0.12, rgb(0xb58b4c))
            box(0.21, 0.69, 0.06, 0.035, rgb(0x2f7a5f), radius: 12)
        case "cafe":
            sky([rgb(0x2b1a2a), rgb(0x46263a)])
            window(0.12, 0.2, 0.76, 0.46, frame: rgb(0x6d4632))
            for i in 0..<5 {
                let x = 0.14 + Double(i) * 0.18, swing = sin(t * 0.7 + Double(i)) * 0.005
                box(x + 0.012, 0, 0.002, 0.11, rgb(0x120a10))
                glow(x + 0.013 + swing, 0.15, 0.12, rgb(0xffb066, 0.45))
                box(x - 0.008 + swing, 0.11, 0.042, 0.085, rgb(0xe8763f), radius: 22)
            }
            box(0, 0.76, 1, 0.24, rgb(0x2a1812))
            box(0, 0.76, 1, 0.012, rgb(0x8a5a3c))
            for x in [0.3, 0.66] {
                box(x, 0.71, 0.055, 0.06, rgb(0xe9dcc6), radius: 8)
                motes(14, x: x + 0.01...x + 0.045, y: 0.52...0.7, speed: 0.12, radius: 4, color: .white.opacity(0.3))
            }
        case "train":
            sky([rgb(0x151a2b), rgb(0x232a40)])
            let view = CGRect(x: w * 0.08, y: h * 0.14, width: w * 0.84, height: h * 0.54)
            context.drawLayer { layer in
                layer.clip(to: Path(roundedRect: view, cornerRadius: 34 * unit))
                let scene = Painter(context: layer, size: size, t: t)
                scene.sky([rgb(0x0c1533), rgb(0x5a4a7c), rgb(0xd28a70)])
                scene.stars(50, below: 0.35)
                scene.ridge(base: 0.66, height: 0.2, peaks: 4, salt: 8, color: rgb(0x262a4d))
                scene.box(0, 0.6, 1, 0.4, rgb(0x12142a))
                for (speed, count, tall) in [(0.05, 14, 0.12), (0.22, 7, 0.22)] {
                    for i in 0..<count {
                        let x = 1.1 - (Double(i) / Double(count) * 1.2 + t * speed).truncatingRemainder(dividingBy: 1.2)
                        scene.pine(x, 0.68, tall * (0.7 + 0.6 * noise(i, 60)), rgb(0x0b0d1c), sway: 0)
                    }
                }
            }
            context.stroke(Path(roundedRect: view, cornerRadius: 34 * unit), with: .color(rgb(0x6a5540)), lineWidth: 14 * unit)
            box(0, 0.76, 1, 0.24, rgb(0x3a1f28))
            box(0.06, 0.73, 0.3, 0.27, rgb(0x6e2f3c), radius: 30)
            box(0.64, 0.73, 0.3, 0.27, rgb(0x6e2f3c), radius: 30)
            box(0.42, 0.79, 0.16, 0.025, rgb(0x8a6a4a), radius: 4)
        default:
            sky([rgb(0x07071a), rgb(0x14142e)])
            let colors = [rgb(0x3fd6c2), rgb(0x6a5cff), rgb(0xd45cae), rgb(0x2b8cff), rgb(0x57e08a)]
            for (i, color) in colors.enumerated() {
                let phase = Double(i) * 1.9
                glow(0.5 + 0.36 * sin(t * 0.07 + phase), 0.5 + 0.3 * cos(t * 0.09 + phase * 1.3), 0.36, color.opacity(0.38))
            }
        }
    }
}
