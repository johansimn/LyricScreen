import AppKit

// Draws Lockline's app icon into an .iconset: a dark tile, a small lock, and three lyric lines
// with one word lit in the highlight colour. Run by build.sh when the icon is missing.
func icon(size px: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let s = CGFloat(px) / 1024
    ctx.scaleBy(x: s, y: s)

    func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
    }
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0x000000, 0.35))
    ctx.addPath(tilePath); ctx.setFillColor(color(0x0B0A14)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(tilePath); ctx.clip()
    let bg = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [color(0x2B2A55), color(0x0D0C18)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(bg, start: CGPoint(x: 200, y: 924), end: CGPoint(x: 824, y: 100), options: [])
    let glow = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [color(0xF2B54A, 0.45), color(0xF2B54A, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: 470), startRadius: 0, endCenter: CGPoint(x: 512, y: 470), endRadius: 420, options: [])

    // Lock: shackle + body, top centre.
    ctx.setStrokeColor(color(0xFFFFFF, 0.9)); ctx.setLineWidth(26); ctx.setLineCap(.round)
    ctx.addArc(center: CGPoint(x: 512, y: 740), radius: 52, startAngle: 0, endAngle: .pi, clockwise: false)
    ctx.move(to: CGPoint(x: 460, y: 740)); ctx.addLine(to: CGPoint(x: 460, y: 700))
    ctx.move(to: CGPoint(x: 564, y: 740)); ctx.addLine(to: CGPoint(x: 564, y: 700))
    ctx.strokePath()
    ctx.addPath(CGPath(roundedRect: CGRect(x: 430, y: 610, width: 164, height: 112), cornerWidth: 24, cornerHeight: 24, transform: nil))
    ctx.setFillColor(color(0xFFFFFF, 0.9)); ctx.fillPath()

    // Lyric lines: rounded bars, the middle line's second word lit.
    func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ c: CGColor) {
        ctx.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: 54), cornerWidth: 27, cornerHeight: 27, transform: nil))
        ctx.setFillColor(c); ctx.fillPath()
    }
    bar(250, 470, 180, color(0xFFFFFF, 0.92)); bar(450, 470, 330, color(0xF2B54A))
    bar(300, 380, 240, color(0xFFFFFF, 0.35)); bar(560, 380, 160, color(0xFFFFFF, 0.35))
    bar(340, 290, 340, color(0xFFFFFF, 0.18))
    ctx.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try icon(size: base * scale).representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
    }
}
