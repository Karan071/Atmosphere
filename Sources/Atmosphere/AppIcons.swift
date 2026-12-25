import SwiftUI
import AppKit

/// The icons the listener can pick. Each is drawn in code and has a light and a dark version.
enum AppIconStyle: String, CaseIterable, Identifiable {
    case sunset, sakura, waveform, headphones

    var id: Self { self }
    var name: String { rawValue.capitalized }

    static let key = "appIcon"

    static var selected: AppIconStyle {
        UserDefaults.standard.string(forKey: key).flatMap(AppIconStyle.init) ?? .sunset
    }

    func image(dark: Bool) -> NSImage {
        NSImage(size: NSSize(width: 1024, height: 1024), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.scaleBy(x: rect.width / 1024, y: rect.height / 1024)
            IconPainter(c: context, dark: dark).draw(self)
            return true
        }
    }
}

/// Keeps the Dock icon matched to the chosen style and the system appearance.
@MainActor final class AppIconController {
    static let shared = AppIconController()
    private var observation: NSKeyValueObservation?

    func start() {
        observation = NSApp.observe(\.effectiveAppearance) { _, _ in
            Task { @MainActor in AppIconController.shared.apply() }
        }
        apply()
    }

    func apply() {
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        NSApp.applicationIconImage = AppIconStyle.selected.image(dark: dark)
    }
}

struct IconSettings: View {
    @AppStorage(AppIconStyle.key) private var selection = AppIconStyle.sunset.rawValue

    var body: some View {
        Section {
            HStack(spacing: 12) {
                ForEach(AppIconStyle.allCases) { style in tile(style) }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        } header: {
            Text("App Icon")
        } footer: {
            Text("Each icon switches between its light and dark version with your Mac’s appearance. The Dock shows your choice while Atmosphere is running; Finder keeps the original.")
                .font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func tile(_ style: AppIconStyle) -> some View {
        let chosen = selection == style.rawValue
        return Button {
            selection = style.rawValue
            AppIconController.shared.apply()
        } label: {
            VStack(spacing: 6) {
                ForEach([false, true], id: \.self) { dark in
                    VStack(spacing: 0) {
                        Image(nsImage: style.image(dark: dark)).resizable().frame(width: 72, height: 72)
                        Text(dark ? "Dark" : "Light").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Text(style.name).font(.headline)
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .background(chosen ? Color.accentColor.opacity(0.18) : .clear, in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(chosen ? Color.accentColor : .clear, lineWidth: 2))
            .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(style.name) icon")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// Draws on a 1024-point canvas with the origin at the bottom left.
private struct IconPainter {
    let c: CGContext
    let dark: Bool

    func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }

    /// Picks the colour for the current appearance.
    func pick(_ light: UInt32, _ night: UInt32) -> CGColor { color(dark ? night : light) }

    func gradient(_ colors: [CGColor]) -> CGGradient {
        CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors as CFArray, locations: nil)!
    }

    func sky(_ colors: [CGColor]) {
        c.drawLinearGradient(gradient(colors), start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100),
                             options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    func glow(_ center: CGPoint, _ radius: CGFloat, _ tint: CGColor) {
        c.drawRadialGradient(gradient([tint, tint.copy(alpha: 0)!]), startCenter: center, startRadius: 0,
                             endCenter: center, endRadius: radius, options: [])
    }

    func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ fill: CGColor) {
        c.setFillColor(fill)
        c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
    }

    func hill(_ points: [(CGFloat, CGFloat)], _ fill: CGColor) {
        c.beginPath()
        c.move(to: CGPoint(x: 100, y: 100))
        for (x, y) in points { c.addLine(to: CGPoint(x: x, y: y)) }
        c.addLine(to: CGPoint(x: 924, y: 100))
        c.closePath()
        c.setFillColor(fill)
        c.fillPath()
    }

    func waves(_ tint: CGColor, water: CGColor) {
        c.setFillColor(water)
        c.fill(CGRect(x: 100, y: 100, width: 824, height: 275))
        c.setLineCap(.round)
        c.setLineWidth(24)
        for (index, wave) in [(y: 318.0, half: 210.0), (y: 252, half: 150), (y: 190, half: 90)].enumerated() {
            c.beginPath()
            for step in 0...80 {
                let x = 512 - wave.half + wave.half * 2 * Double(step) / 80
                let point = CGPoint(x: x, y: wave.y + 12 * sin((x - 512) / 30))
                if step == 0 { c.move(to: point) } else { c.addLine(to: point) }
            }
            c.setStrokeColor(tint.copy(alpha: 0.95 - 0.27 * Double(index))!)
            c.strokePath()
        }
    }

    /// A notched cherry petal pointing away from the centre of the flower.
    func petal(at center: CGPoint, angle: CGFloat, length: CGFloat, _ fill: CGColor) {
        c.saveGState()
        c.translateBy(x: center.x, y: center.y)
        c.rotate(by: angle)
        let w = length * 0.62
        c.beginPath()
        c.move(to: .zero)
        c.addCurve(to: CGPoint(x: -length * 0.16, y: length), control1: CGPoint(x: -w, y: length * 0.25), control2: CGPoint(x: -w, y: length * 0.95))
        c.addLine(to: CGPoint(x: 0, y: length * 0.84))
        c.addLine(to: CGPoint(x: length * 0.16, y: length))
        c.addCurve(to: .zero, control1: CGPoint(x: w, y: length * 0.95), control2: CGPoint(x: w, y: length * 0.25))
        c.setFillColor(fill)
        c.fillPath()
        c.restoreGState()
    }

    func draw(_ style: AppIconStyle) {
        let shape = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                           cornerWidth: 186, cornerHeight: 186, transform: nil)
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.35))
        c.addPath(shape)
        c.setFillColor(pick(0xe8ecf8, 0x1b1f4a))
        c.fillPath()
        c.restoreGState()
        c.addPath(shape)
        c.clip()

        switch style {
        case .sunset:
            sky(dark ? [color(0x141a45), color(0x5b3f86), color(0xf29a6b)] : [color(0x8fc4f2), color(0xffd9c2), color(0xffc58a)])
            glow(CGPoint(x: 512, y: 540), 330, color(0xffd9a0, 0.85))
            circle(512, 540, 128, pick(0xffffff, 0xfff1d2))
            hill([(100, 470), (285, 610), (455, 440), (560, 430), (750, 590), (924, 455)], pick(0x9c8fc4, 0x3a2f68))
            hill([(100, 390), (230, 450), (400, 370), (650, 370), (800, 440), (924, 390)], pick(0x6d78ad, 0x211f4c))
            waves(pick(0xffffff, 0xffd9a0), water: pick(0x3f6ea8, 0x12163a))
        case .sakura:
            sky(dark ? [color(0x1c1030), color(0x4a1f47), color(0x8a3a62)] : [color(0xfff4f7), color(0xffd6e3), color(0xffb3cb)])
            let center = CGPoint(x: 512, y: 520)
            glow(center, 420, color(0xffd1e0, dark ? 0.35 : 0.8))
            for i in 0..<5 {
                petal(at: center, angle: CGFloat(i) * 2 * .pi / 5, length: 270, pick(0xf0749c, 0xffb7ce))
            }
            circle(center.x, center.y, 62, pick(0xfff0c2, 0xc2426f))
            for i in 0..<5 {
                let angle = CGFloat(i) * 2 * .pi / 5 + .pi / 5
                circle(center.x + 100 * cos(angle), center.y + 100 * sin(angle), 17, pick(0xfff0c2, 0x8c2350))
            }
            petal(at: CGPoint(x: 215, y: 235), angle: -0.9, length: 110, pick(0xf0749c, 0xff9dbd))
            petal(at: CGPoint(x: 800, y: 780), angle: 2.2, length: 90, pick(0xf0749c, 0xff9dbd))
        case .waveform:
            sky(dark ? [color(0x0b1030), color(0x1c1a55), color(0x3a2a78)] : [color(0xf2f0ff), color(0xdfe4ff), color(0xc7d2ff)])
            glow(CGPoint(x: 512, y: 512), 420, color(dark ? 0x7a5cff : 0xffffff, dark ? 0.45 : 0.9))
            // Rounded bars of a sound wave, shading from violet to teal.
            let heights: [CGFloat] = [130, 270, 420, 560, 360, 250, 120]
            let tints: [(UInt32, UInt32)] = [(0x7b4fe0, 0xc49bff), (0x6a58e8, 0xab9fff), (0x4d68ee, 0x8ab0ff),
                                             (0x3480e8, 0x72c4ff), (0x1f97d4, 0x66d8f5), (0x17a8b8, 0x63e6dc), (0x17b39c, 0x6df0c4)]
            for (i, height) in heights.enumerated() {
                let bar = CGRect(x: 512 - 290 + CGFloat(i) * 88, y: 512 - height / 2, width: 52, height: height)
                c.addPath(CGPath(roundedRect: bar, cornerWidth: 26, cornerHeight: 26, transform: nil))
                c.setFillColor(pick(tints[i].0, tints[i].1))
                c.fillPath()
            }
        case .headphones:
            sky(dark ? [color(0x10252b), color(0x123c44), color(0x1d5a5c)] : [color(0xfff6ea), color(0xffe3c2), color(0xffcb9a)])
            glow(CGPoint(x: 512, y: 480), 400, color(dark ? 0x5fe0c8 : 0xffffff, dark ? 0.3 : 0.85))
            let ink = pick(0x3b2a4a, 0xf4f1e4)
            c.setStrokeColor(ink)
            c.setLineWidth(56)
            c.setLineCap(.round)
            c.addArc(center: CGPoint(x: 512, y: 490), radius: 245, startAngle: 0, endAngle: .pi, clockwise: false)
            c.strokePath()
            for x in [222.0, 682.0] {
                c.addPath(CGPath(roundedRect: CGRect(x: x, y: 290, width: 120, height: 250), cornerWidth: 58, cornerHeight: 58, transform: nil))
            }
            c.setFillColor(ink)
            c.fillPath()
            // A small wave between the ear cups: what you are listening to.
            c.setStrokeColor(pick(0xe0734a, 0x6df0c4))
            c.setLineWidth(30)
            for (i, height) in [70.0, 160, 230, 160, 70].enumerated() {
                let x = 512 - 116 + Double(i) * 58
                c.move(to: CGPoint(x: x, y: 415 - height / 2))
                c.addLine(to: CGPoint(x: x, y: 415 + height / 2))
            }
            c.strokePath()
        }
    }
}
