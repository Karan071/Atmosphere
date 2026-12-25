// Draws the app icon and writes Assets/AppIcon.icns. Run: swift Scripts/make-icon.swift
import AppKit

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

/// Draws on a 1024-point canvas with the origin at the bottom left.
func draw(_ c: CGContext) {
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)

    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.35))
    c.addPath(shape)
    c.setFillColor(color(0x1b1f4a))
    c.fillPath()
    c.restoreGState()

    c.addPath(shape)
    c.clip()
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    func gradient(_ colors: [CGColor]) -> CGGradient { CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)! }

    c.drawLinearGradient(gradient([color(0x141a45), color(0x5b3f86), color(0xf29a6b)]),
        start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 340), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

    let sun = CGPoint(x: 512, y: 540)
    c.drawRadialGradient(gradient([color(0xffd9a0, 0.85), color(0xffd9a0, 0)]), startCenter: sun, startRadius: 0, endCenter: sun, endRadius: 330, options: [])
    c.setFillColor(color(0xfff1d2))
    c.fillEllipse(in: CGRect(x: sun.x - 128, y: sun.y - 128, width: 256, height: 256))

    c.setFillColor(color(0xffffff, 0.85))
    for (x, y, r) in [(250.0, 790.0, 7.0), (370, 850, 5), (690, 820, 8), (790, 730, 5), (600, 872, 4), (210, 690, 4)] {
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
    hill([(100, 470), (285, 610), (455, 440), (560, 430), (750, 590), (924, 455)], color(0x3a2f68))
    hill([(100, 390), (230, 450), (400, 370), (650, 370), (800, 440), (924, 390)], color(0x211f4c))

    // Water with three waves: the sound of the place.
    c.setFillColor(color(0x12163a))
    c.fill(CGRect(x: 100, y: 100, width: 824, height: 275))
    c.setLineCap(.round)
    for (index, wave) in [(y: 318.0, half: 210.0), (y: 252, half: 150), (y: 190, half: 90)].enumerated() {
        c.beginPath()
        for step in 0...80 {
            let x = 512 - wave.half + wave.half * 2 * Double(step) / 80
            let point = CGPoint(x: x, y: wave.y + 12 * sin((x - 512) / 30))
            if step == 0 { c.move(to: point) } else { c.addLine(to: point) }
        }
        c.setStrokeColor(color(0xffd9a0, 0.95 - 0.27 * Double(index)))
        c.setLineWidth(24)
        c.strokePath()
    }
}

let iconset = FileManager.default.temporaryDirectory.appending(path: "AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let c = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
        draw(c)
        let png = NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
        try png.write(to: iconset.appending(path: "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
    }
}

let iconutil = Process()
iconutil.executableURL = URL(filePath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", "Assets/AppIcon.icns"]
try iconutil.run()
iconutil.waitUntilExit()
exit(iconutil.terminationStatus)
