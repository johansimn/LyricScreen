import AppKit
import CoreGraphics

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

func roundedRect(_ rect: CGRect, radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func pill(_ centerX: CGFloat, _ centerY: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGPath {
    let rect = CGRect(x: centerX - width / 2, y: centerY - height / 2, width: width, height: height)
    return CGPath(roundedRect: rect, cornerWidth: height / 2, cornerHeight: height / 2, transform: nil)
}

func icon(size: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    ctx.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)

    // Dark obsidian squircle tile matching BeatBorder's exact geometry and palette
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = roundedRect(tile, radius: 185)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: CGColor(gray: 0, alpha: 0.45))
    ctx.addPath(tilePath)
    ctx.setFillColor(color(14, 12, 22))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    let bgGrad = CGGradient(
        colorsSpace: cs,
        colors: [color(29, 22, 48), color(7, 6, 11)] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawLinearGradient(bgGrad, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

    // Subtle ambient glow centered behind the active lyric line
    let ambient = CGGradient(
        colorsSpace: cs,
        colors: [
            color(139, 92, 255, 0.24),
            color(44, 200, 255, 0.12),
            color(7, 6, 11, 0)
        ] as CFArray,
        locations: [0, 0.48, 1]
    )!
    ctx.drawRadialGradient(
        ambient,
        startCenter: CGPoint(x: 512, y: 506), startRadius: 10,
        endCenter: CGPoint(x: 512, y: 506), endRadius: 340,
        options: []
    )
    ctx.restoreGState()

    // Crisp dark tile bevel highlight
    ctx.saveGState()
    ctx.addPath(roundedRect(tile.insetBy(dx: 2, dy: 2), radius: 183))
    ctx.setStrokeColor(color(255, 255, 255, 0.08))
    ctx.setLineWidth(3)
    ctx.strokePath()
    ctx.restoreGState()

    // Minimal dark rounded screen frame (matches BeatBorder's 560x400 proportion)
    let screen = CGRect(x: 212, y: 312, width: 600, height: 400)
    let screenPath = roundedRect(screen, radius: 52)
    ctx.saveGState()
    ctx.addPath(screenPath)
    ctx.setFillColor(color(11, 10, 19, 0.92))
    ctx.fillPath()
    ctx.addPath(screenPath)
    ctx.setStrokeColor(color(255, 255, 255, 0.18))
    ctx.setLineWidth(8)
    ctx.strokePath()
    ctx.restoreGState()

    // Three clean lyric bars inside the screen:
    // Top and bottom muted lines; center active line with BeatBorder-style neon bloom.
    let topLine = pill(512, 600, 270, 34)
    let bottomLine = pill(512, 412, 230, 34)
    ctx.saveGState()
    ctx.addPath(topLine)
    ctx.addPath(bottomLine)
    ctx.setFillColor(color(200, 196, 232, 0.36))
    ctx.fillPath()
    ctx.restoreGState()

    // Active middle lyric bar: multi-pass soft bloom + crisp horizontal gradient fill
    let activeBar = pill(512, 506, 404, 52)
    let neonGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            color(255, 79, 184),
            color(139, 92, 255),
            color(44, 200, 255)
        ] as CFArray,
        locations: [0, 0.5, 1]
    )!

    for (expand, alpha, blur): (CGFloat, CGFloat, CGFloat) in [(26, 0.24, 34), (10, 0.40, 14)] {
        ctx.saveGState()
        let glowRect = CGRect(
            x: 512 - (404 + expand) / 2,
            y: 506 - (52 + expand) / 2,
            width: 404 + expand,
            height: 52 + expand
        )
        let glowPath = roundedRect(glowRect, radius: (52 + expand) / 2)
        ctx.setShadow(offset: .zero, blur: blur, color: color(168, 110, 255, alpha))
        ctx.addPath(glowPath)
        ctx.setFillColor(color(178, 130, 255, alpha))
        ctx.fillPath()
        ctx.restoreGState()
    }

    ctx.saveGState()
    ctx.addPath(activeBar)
    ctx.clip()
    ctx.drawLinearGradient(
        neonGrad,
        start: CGPoint(x: 512 - 202, y: 506),
        end: CGPoint(x: 512 + 202, y: 506),
        options: []
    )
    // Bright white-tinted center highlight for razor-sharp readability at small Dock sizes
    ctx.addPath(pill(512, 506, 396, 42))
    ctx.setFillColor(color(255, 255, 255, 0.16))
    ctx.fillPath()
    ctx.restoreGState()

    return rep
}

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try icon(size: base * scale).representation(using: .png, properties: [:])!
            .write(to: out.appendingPathComponent(name))
    }
}
