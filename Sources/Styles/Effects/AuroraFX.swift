import AppKit
import SwiftUI

// MARK: - Aurora

private struct AuroraSkyKey: Hashable {
    let fullScreen: Bool
    let width: Int
    let height: Int
    let top: Int
    let seed: UInt64
    let lowerR: Int
    let lowerG: Int
    let lowerB: Int
    let upperR: Int
    let upperG: Int
    let upperB: Int
    let hotR: Int
    let hotG: Int
    let hotB: Int
    let nightR: Int
    let nightG: Int
    let nightB: Int
}

private enum AuroraSkyCache {
    private static let lock = NSLock()
    private static var entries: [(AuroraSkyKey, CGImage)] = []

    static func image(key: AuroraSkyKey, _ render: () -> CGImage?) -> CGImage? {
        lock.lock()
        if let hit = entries.first(where: { $0.0 == key })?.1 {
            lock.unlock()
            return hit
        }
        lock.unlock()
        guard let built = render() else { return nil }
        lock.lock()
        if entries.first(where: { $0.0 == key }) == nil {
            if entries.count >= 4 { entries.removeFirst() }
            entries.append((key, built))
        }
        lock.unlock()
        return built
    }
}

/// Northern lights, after long-exposure photographs, coloured entirely by the current album or manual
/// Color match palette. Each curtain is a folded sheet seen from below: rays are spaced evenly along
/// the sheet, so where it folds towards you they bunch and the light piles up, the way real curtains
/// brighten in their folds. Every ray has the sharp, hot lower border, the falloff up its length and
/// a shift from the primary album colour to a companion colour taken from the album's secondary or
/// background tones. Rays thicken and dim on their own slow pulses; each sung word swells the curtain
/// above it. A few crisp stars sit in an album-tinted night sky; the line is set beneath, each word
/// filling with light as it is sung.
enum AuroraFX {
    static let options = EffectBuilder.Options(baseSize: 52, wrap: 0.72, lineSpacing: 1.3)
    static func spans(_ d: EffectLayoutDraft) -> [EffectSpan] {
        EffectTiming.standard(d, enter: 0.55, wordAfter: 1.4, exit: 0.7)
    }

    static func draw(_ p: EffectLayout, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let W = p.W, H = p.H, u = p.unit
        let top = Double(env.topInset)
        let sky = H - top
        let tm = env.reduceMotion ? 0 : t          // scenery clock (still under Reduce Motion)
        let pal = AuroraPalette(colors: env.colors, background: env.albumBackground)
        // Keep the scene alive on battery, but spend the saved time on more rays and ice.
        let detail = env.reduceMotion ? 0.52 : (env.lowPower ? 0.74 : 1.0)
        let lyricEnergy = EffectTiming.energy(p, at: t, decay: env.dynamics == nil ? 0.72 : 0.39)
        let beatEnergy = env.dynamics.map {
            min(1.55, 0.27 * lyricEnergy + 0.56 * $0.bass + 0.98 * $0.hit + 0.16 * $0.level)
        } ?? lyricEnergy
        let surge = 1 + 0.62 * min(beatEnergy, 1.7)

        // Static night sky and stars cached once per track/canvas so 120 Hz frames only draw curtains and lyrics.
        let night = pal.night
        let skyKey = AuroraSkyKey(
            fullScreen: env.surface == .fullScreen,
            width: Int(W.rounded()), height: Int(H.rounded()), top: Int(top.rounded()),
            seed: p.seed,
            lowerR: Int((pal.lower.r * 255).rounded()),
            lowerG: Int((pal.lower.g * 255).rounded()),
            lowerB: Int((pal.lower.b * 255).rounded()),
            upperR: Int((pal.upper.r * 255).rounded()),
            upperG: Int((pal.upper.g * 255).rounded()),
            upperB: Int((pal.upper.b * 255).rounded()),
            hotR: Int((pal.hot.r * 255).rounded()),
            hotG: Int((pal.hot.g * 255).rounded()),
            hotB: Int((pal.hot.b * 255).rounded()),
            nightR: Int((night.r * 255).rounded()),
            nightG: Int((night.g * 255).rounded()),
            nightB: Int((night.b * 255).rounded())
        )
        if let plate = AuroraSkyCache.image(key: skyKey, { makeSkyPlate(p, top: top, sky: sky, fullScreen: env.surface == .fullScreen, night: night, pal: pal) }) {
            ctx.draw(Image(decorative: plate, scale: 1), in: CGRect(x: 0, y: 0, width: W, height: H))
        } else {
            if env.surface == .fullScreen {
                let horizon = night.mix(pal.lower, 0.12)
                let midSky = night.mix(pal.upper, 0.10)
                ctx.fill(Path(CGRect(x: 0, y: 0, width: W, height: H)),
                         with: .linearGradient(Gradient(stops: [.init(color: night.alpha(0.88).color, location: 0),
                                                                .init(color: midSky.alpha(0.78).color, location: 0.45),
                                                                .init(color: horizon.alpha(0.66).color, location: 0.78),
                                                                .init(color: night.alpha(0.74).color, location: 1)]),
                                               startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: H)))
            }
            drawStars(p, top: top, sky: sky, pal: pal, ctx: &ctx)
        }

        drawHorizonHaze(p, top: top, sky: sky, t: tm, pal: pal, detail: detail, energy: beatEnergy, ctx: &ctx)
        drawTwinkles(p, top: top, sky: sky, t: tm, detail: detail, energy: beatEnergy, pal: pal, ctx: &ctx)

        // Sung words swell the curtain above them; the swell spreads out along it and fades.
        var pulses: [(x: Double, a: Double, sigma: Double)] = []
        for s in p.onStage(t, enter: 0.55, exit: 0.7) {
            for w in s.line.words {
                let age = t - w.start
                guard age > 0, age < 1.35 else { continue }
                let a = Attack.light(age, tau: 0.04) * exp(-age / 0.68) * smoothstep(1.35, 0.95, age)
                pulses.append((W / 2 + w.x + w.width / 2, a * 1.35, (120 + 560 * age) * u))
            }
        }

        // Curtains, back to front: a far haze sheet, a low distant one, then the main sheet.
        let curtains = [
            Curtain(hem: 0.63, height: 0.12, gain: 0.32, spacing: 10.5, rho: 0.20, salt: 3, phase: 4.2),
            Curtain(hem: 0.55, height: 0.17, gain: 0.5, spacing: 7.5, rho: 0.3, salt: 2, phase: 2.1),
            Curtain(hem: 0.43, height: 0.36, gain: 1.0, spacing: 6.0, rho: 0.45, salt: 1, phase: 0),
        ]
        var built: [BuiltCurtain] = []
        for c in curtains {
            built.append(build(c, p, top: top, sky: sky, t: tm, pulses: pulses, pal: pal,
                               beatEnergy: beatEnergy, detail: detail))
        }

        // Diffuse sheet light and bloom: the continuous sheets and hem, widely blurred.
        // Each curtain has its own place in the colour spectrum (violet, cyan-pink, green-to-magenta),
        // and the whole sky lifts on every sung word.
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            l.addFilter(.blur(radius: 10 * u))
            for (ci, (c, b)) in zip(curtains, built).enumerated() {
                let cols = pal.segSets[ci % pal.segSets.count]
                l.fill(b.hem, with: .color(pal.hemColors[ci % pal.hemColors.count].alpha(0.65 * surge * c.gain * pal.gain).color))
                for (k, band) in b.sheet.enumerated() {
                    l.fill(band, with: .color(cols[min(k + 1, cols.count - 1)].alpha([0.28, 0.16, 0.09][k] * surge * c.gain * pal.gain).color))
                }
            }
        }
        // Crisp rays and hot hems composited with additive glow directly (Pass 1 already supplies wide atmospheric bloom).
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            for (ci, (c, b)) in zip(curtains, built).enumerated() {
                let cols = pal.segSets[ci % pal.segSets.count]
                let hemCol = pal.hemColors[ci % pal.hemColors.count]
                let fringeCol = pal.fringeColors[ci % pal.fringeColors.count]
                for seg in 0..<Seg.count {
                    for lv in 0..<Seg.levels {
                        l.fill(b.rays[seg * Seg.levels + lv], with: .color(cols[seg].alpha(min(1, Seg.alpha[seg] * Seg.level[lv] * surge * c.gain * pal.gain)).color))
                    }
                }
                l.fill(b.fringe, with: .color(fringeCol.alpha(min(1, 0.24 * surge * c.gain * pal.gain)).color))
                l.fill(b.hem, with: .color(hemCol.alpha(min(1, 0.72 * surge * c.gain * pal.gain)).color))
                l.stroke(b.filaments, with: .color(cols[0].alpha(min(1, 0.15 * surge * c.gain * pal.gain)).color),
                         style: StrokeStyle(lineWidth: max(0.55, 0.8 * u), lineCap: .round))
            }
        }

        // Beat surge: bright ripples of colour race along the curtains when words land.
        if beatEnergy > 0.02 {
            ctx.drawLayer { l in
                l.blendMode = .plusLighter
                l.addFilter(.blur(radius: 14 * u))
                for (ci, (c, b)) in zip(curtains, built).enumerated() {
                    let col = pal.hemColors[ci % pal.hemColors.count]
                    l.fill(b.hem, with: .color(col.alpha(0.17 * min(beatEnergy, 1.7) * c.gain).color))
                }
                for k in 0..<3 {
                    let cols = pal.segSets[k % pal.segSets.count]
                    let yBase = top + sky * (0.56 + 0.06 * Double(k))
                    var wave = Path()
                    var first = true
                    for step in 0...40 {
                        let x = W * Double(step) / 40
                        let yy = yBase + sin(Double(step) * 0.34 + t * (1.7 + 0.4 * Double(k)) + Double(k) * 1.9) * sky * (0.035 + 0.02 * min(beatEnergy, 1.5))
                        if first { wave.move(to: CGPoint(x: x, y: yy)); first = false } else { wave.addLine(to: CGPoint(x: x, y: yy)) }
                    }
                    l.stroke(wave, with: .color(cols[2].alpha(0.12 * min(beatEnergy, 1.7)).color),
                             style: StrokeStyle(lineWidth: (2.2 + 2.0 * Double(k)) * u, lineCap: .round))
                }
            }
        }

        // A low aurora veil sits behind the words, so the text feels inside the light rather than
        // pasted on top of it. It is deliberately soft: the glyphs stay the sharpest thing on screen.
        let cy = p.centreY(env, at: 0.72)
        // A soft dark pocket behind the lyric block keeps both sung and unsung words legible
        // even when a bright multi-colour curtain passes directly behind them.
        ctx.drawLayer { l in
            l.addFilter(.blur(radius: 26 * u))
            l.fill(Path(ellipseIn: CGRect(x: W * 0.10, y: cy - p.lineHeight * 1.05,
                                          width: W * 0.80, height: p.lineHeight * 2.10)),
                    with: .color(pal.night.mix(RGBA(0, 0, 0), 0.35).alpha(0.34).color))
        }
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            l.addFilter(.blur(radius: 26 * u))
            let veil = Path(ellipseIn: CGRect(x: W * 0.08, y: cy - p.lineHeight * 1.35,
                                              width: W * 0.84, height: p.lineHeight * 2.7))
            l.fill(veil, with: .radialGradient(Gradient(colors: [pal.glow.alpha(0.12 + 0.16 * beatEnergy).color,
                                                                  pal.lower.alpha(0.05 + 0.04 * beatEnergy).color,
                                                                  pal.upper.alpha(0.02 * beatEnergy).color,
                                                                  pal.glow.alpha(0).color]),
                                               center: CGPoint(x: W / 2, y: cy), startRadius: 0, endRadius: W * (0.46 + 0.05 * min(beatEnergy, 1.5))))
        }

        // Ice crystals: a few behind the curtains, a few in front of the words for depth.
        drawIce(p, top: top, sky: sky, t: tm, detail: detail, pal: pal, foreground: false, ctx: &ctx)
        var glows: [(Path, Double, Double, Double)] = []   // glyphs, clip edge, left, amount
        for s in p.onStage(t, enter: 0.55, exit: 0.7) {
            let alpha = s.presence
            guard alpha > 0.002 else { continue }
            let rise = s.shift(p.lineHeight * 0.95)
            for (wi, w) in s.line.words.enumerated() {
                var o = p.origin(s.line, w, cx: W / 2, cy: cy)
                o.y += rise
                let glyphs = p.glyphs(s.line, wi, at: o)
                let age = t - w.start
                let on = Attack.light(age)
                let feather = max(4, 9 * u)
                // The lit edge leads by a feather as the word begins, so its first letter catches light
                // on the very frame it is sung, then sweeps the word over its sung duration.
                let edge = o.x + w.width * w.progress(at: t) + feather * on
                // Contact shadow below the glyphs so thin letters hold their edge over the curtains.
                ctx.fill(glyphs.offsetBy(dx: 0, dy: p.fontSize * 0.045),
                         with: .color(.black.opacity(0.58 * alpha)))
                wipe(&ctx, glyphs, x: o.x, edge: edge, feather: feather, lit: on > 0,
                     unlit: env.colors.secondary.mix(env.colors.text, 0.62).alpha(alpha),
                     litColor: env.colors.text.mix(RGBA(1, 1, 1), 0.18).alpha(alpha))
                if on > 0 {
                    // A thin aurora rim keeps the letter edge crisp against the moving curtains.
                    ctx.stroke(glyphs, with: .color(pal.hot.alpha(min(1, (0.22 + 0.22 * min(beatEnergy, 1.5)) * on * alpha)).color),
                               style: StrokeStyle(lineWidth: max(0.7, (1.05 + 0.35 * min(beatEnergy, 1.5)) * u), lineJoin: .round))
                    let g = on * (0.22 + 0.78 * exp(-age / 0.5)) * alpha * (0.9 + 0.25 * min(beatEnergy, 1.5))
                    if g > 0.01 { glows.append((glyphs, edge, o.x, g)) }
                }
            }
        }
        // One bloom for every lit word, in the aurora's light.
        if !glows.isEmpty {
            ctx.drawLayer { l in
                l.blendMode = .plusLighter
                l.addFilter(.blur(radius: p.fontSize * 0.22))
                for (path, edge, x0, g) in glows {
                    var c = l
                    c.clip(to: Path(CGRect(x: x0 - 50, y: -1e5, width: edge - x0 + 50, height: 2e5)))
                    c.fill(path, with: .color(pal.glow.mix(pal.hot, 0.25 + 0.25 * min(beatEnergy, 1.5)).alpha(min(1, 0.5 * g * surge)).color))
                }
            }
        }
        drawIce(p, top: top, sky: sky, t: tm, detail: detail, pal: pal, foreground: true, ctx: &ctx)
    }

    // MARK: Atmosphere

    /// A soft, warm horizon band under the curtains. It gives the sky depth and stops the aurora
    /// from looking like it floats on a flat black rectangle.
    private static func drawHorizonHaze(_ p: EffectLayout, top: Double, sky: Double, t: Double,
                                        pal: AuroraPalette, detail: Double, energy: Double, ctx: inout GraphicsContext) {
        let surge = 1 + 0.55 * min(energy, 1.6)
        let W = p.W, u = p.unit
        let y = top + sky * 0.66
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            l.addFilter(.blur(radius: 24 * u))
            let band = Path(CGRect(x: -W * 0.1, y: y, width: W * 1.2, height: sky * 0.24))
            l.fill(band, with: .linearGradient(Gradient(stops: [
                .init(color: pal.lower.alpha(0.0).color, location: 0),
                .init(color: pal.lower.alpha(min(1, 0.14 * surge * detail)).color, location: 0.42),
                .init(color: pal.upper.alpha(min(1, 0.07 * surge * detail)).color, location: 0.72),
                .init(color: pal.lower.alpha(0.0).color, location: 1),
            ]), startPoint: CGPoint(x: 0, y: y), endPoint: CGPoint(x: 0, y: y + sky * 0.24)))
        }
        // A second, very wide band breathes slowly with the scene.
        let breathe = 0.5 + 0.5 * sin(t * 0.09 + 1.7)
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            l.addFilter(.blur(radius: 42 * u))
            l.fill(Path(ellipseIn: CGRect(x: W * 0.12, y: y - sky * 0.04, width: W * 0.76, height: sky * 0.14)),
                   with: .color(pal.glow.alpha((0.025 + 0.025 * breathe) * surge * detail).color))
        }
    }

    /// A handful of brighter stars that breathe, layered over the cached static sky plate.
    private static func drawTwinkles(_ p: EffectLayout, top: Double, sky: Double, t: Double,
                                     detail: Double, energy: Double, pal: AuroraPalette, ctx: inout GraphicsContext) {
        let W = p.W, u = p.unit
        let count = Int(Double(p.W > 900 ? 26 : 16) * detail)
        guard count > 0 else { return }
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            for i in 0..<count {
                let (a, b, c) = hash3(i, 8, 41, p.seed)
                let x = a * W
                let y = top + sky * (0.08 + 0.52 * b)
                let phase = t * (0.35 + 0.55 * c) + a * 6.283 + b * 3.1
                let tw = pow(max(0, sin(phase)), 7)
                guard tw > 0.015 else { continue }
                let r = (0.55 + 1.15 * c * c) * u
                let cool = RGBA(0.82, 0.90, 1).mix(pal.hot, 0.32)
                let warm = RGBA(1, 0.92, 0.82).mix(pal.upper, 0.30)
                let col = (b < 0.55 ? cool : warm).alpha(min(1, 0.55 * tw * detail * (1 + 0.45 * min(energy, 1.5))))
                l.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(col.color))
                // A tiny four-point glint on the brightest stars.
                if tw > 0.55 {
                    let arm = r * 4.2
                    var glint = Path()
                    glint.move(to: CGPoint(x: x - arm, y: y)); glint.addLine(to: CGPoint(x: x + arm, y: y))
                    glint.move(to: CGPoint(x: x, y: y - arm)); glint.addLine(to: CGPoint(x: x, y: y + arm))
                    l.stroke(glint, with: .color(col.alpha(0.35 * tw).color), style: StrokeStyle(lineWidth: max(0.45, 0.6 * u), lineCap: .round))
                }
            }
        }
    }

    /// Slow ice crystals / snow motes. They drift sideways with the upper-air wind, catch the
    /// aurora's colour, and give the scene a foreground and background plane.
    private static func drawIce(_ p: EffectLayout, top: Double, sky: Double, t: Double,
                                detail: Double, pal: AuroraPalette, foreground: Bool, ctx: inout GraphicsContext) {
        let W = p.W, u = p.unit
        let count = Int(Double(foreground ? 26 : 44) * detail)
        guard count > 0, sky > 1 else { return }
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            for i in 0..<count {
                let (a, b, c) = hash3(i, foreground ? 9 : 4, 23, p.seed)
                let speed = (foreground ? 0.020 : 0.010) + 0.014 * c
                let drift = Double(foreground ? 12 : 7) * u * (0.4 + c)
                var x = a * W + sin(t * (0.10 + 0.08 * b) + c * 6.283) * drift + t * 5 * u * (0.2 + c)
                x = x.truncatingRemainder(dividingBy: W)
                if x < 0 { x += W }
                var y = top + (b * sky + t * speed * sky).truncatingRemainder(dividingBy: sky)
                if y < top { y += sky }
                let r = (foreground ? 0.75 : 0.45) * (0.55 + 1.5 * c * c) * u
                let alpha = (foreground ? 0.26 : 0.14) * (0.45 + 0.55 * a) * detail
                let col = RGBA(0.78, 0.90, 1.0).mix(pal.lower, 0.34).alpha(alpha)
                l.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(col.color))
                if foreground, c > 0.72 {
                    // A few close crystals get a soft halo, like out-of-focus snow.
                    let halo = r * 4.5
                    l.fill(Path(ellipseIn: CGRect(x: x - halo, y: y - halo, width: halo * 2, height: halo * 2)),
                           with: .radialGradient(Gradient(colors: [col.alpha(0.10).color, col.alpha(0).color]),
                                                 center: CGPoint(x: x, y: y), startRadius: 0, endRadius: halo))
                }
            }
        }
    }

    // MARK: Stars

    private static func makeSkyPlate(_ p: EffectLayout, top: Double, sky: Double, fullScreen: Bool, night: RGBA, pal: AuroraPalette) -> CGImage? {
        let W = p.W, H = p.H, u = p.unit
        guard W > 1, H > 1, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let scale = min(2.0, 3072.0 / max(W, 1))
        let pxW = max(1, Int((W * scale).rounded()))
        let pxH = max(1, Int((H * scale).rounded()))
        guard let cg = CGContext(data: nil, width: pxW, height: pxH, bitsPerComponent: 8, bytesPerRow: 0,
                                 space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        cg.translateBy(x: 0, y: CGFloat(pxH))
        cg.scaleBy(x: CGFloat(pxW) / W, y: -CGFloat(pxH) / H)

        if fullScreen {
            let horizon = night.mix(pal.lower, 0.12)
            let midSky = night.mix(pal.upper, 0.10)
            let colors: [CGColor] = [
                CGColor(srgbRed: night.r, green: night.g, blue: night.b, alpha: 0.88),
                CGColor(srgbRed: midSky.r, green: midSky.g, blue: midSky.b, alpha: 0.78),
                CGColor(srgbRed: horizon.r, green: horizon.g, blue: horizon.b, alpha: 0.66),
                CGColor(srgbRed: night.r, green: night.g, blue: night.b, alpha: 0.74),
            ]
            let locs: [CGFloat] = [0, 0.45, 0.78, 1]
            if let grad = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locs) {
                cg.drawLinearGradient(grad, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: H), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
        }

        var faint = [CGMutablePath](repeating: CGMutablePath(), count: 4)
        for p in faint.indices { faint[p] = CGMutablePath() }
        let count = Int(min(220, max(40, W * sky / 5200)))
        for i in 0..<count {
            let (a, b, c) = hash3(i, 3, 71, p.seed)
            let (m, tint, _) = hash3(i, 5, 13, p.seed)
            let y = top + sky * 0.64 * b
            let fade = 1 - smoothstep(0.35, 0.64, b)
            let mag = m * m * m
            let r = max(0.45, (0.5 + 1.25 * mag) * u)
            let x = a * W
            if mag > 0.55 && c > 0.4 {
                let cool = RGBA(0.82, 0.88, 1).mix(pal.hot, 0.34)
                let warm = RGBA(1, 0.93, 0.82).mix(pal.upper, 0.32)
                let col = (tint < 0.5 ? cool : warm).alpha(fade)
                let halo = r * 3.2
                let clear = CGColor(srgbRed: col.r, green: col.g, blue: col.b, alpha: 0)
                let peak = CGColor(srgbRed: col.r, green: col.g, blue: col.b, alpha: 0.22 * fade)
                if let grad = CGGradient(colorsSpace: space, colors: [peak, clear] as CFArray, locations: [0, 1]) {
                    cg.drawRadialGradient(grad, startCenter: CGPoint(x: x, y: y), startRadius: 0,
                                          endCenter: CGPoint(x: x, y: y), endRadius: halo, options: [])
                }
                cg.setFillColor(red: col.r, green: col.g, blue: col.b, alpha: 0.95 * fade)
                cg.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            } else {
                let lv = min(3, Int((mag * 0.6 + c * 0.4) * 4 * fade))
                faint[lv].addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            }
        }
        for (lv, path) in faint.enumerated() {
            cg.setFillColor(red: 0.9, green: 0.93, blue: 1, alpha: 0.22 + 0.17 * Double(lv))
            cg.addPath(path)
            cg.fillPath()
        }
        return cg.makeImage()
    }

    private static func drawStars(_ p: EffectLayout, top: Double, sky: Double, pal: AuroraPalette, ctx: inout GraphicsContext) {
        let W = p.W, u = p.unit
        // Magnitudes: most stars faint, a handful bright. Fixed in the sky (no twinkle).
        var faint = [Path](repeating: Path(), count: 4)
        var bright: [(CGPoint, Double, RGBA)] = []
        let count = Int(min(220, max(40, W * sky / 5200)))
        for i in 0..<count {
            let (a, b, c) = hash3(i, 3, 71, p.seed)
            let (m, tint, _) = hash3(i, 5, 13, p.seed)
            let y = top + sky * 0.64 * b
            let fade = 1 - smoothstep(0.35, 0.64, b)     // extinction towards the horizon
            let mag = m * m * m
            let r = max(0.45, (0.5 + 1.25 * mag) * u)
            let x = a * W
            if mag > 0.55 && c > 0.4 {
                let cool = RGBA(0.82, 0.88, 1).mix(pal.hot, 0.34)
                let warm = RGBA(1, 0.93, 0.82).mix(pal.upper, 0.32)
                let col = tint < 0.5 ? cool : warm
                bright.append((CGPoint(x: x, y: y), r, col.alpha(fade)))
            } else {
                let lv = min(3, Int((mag * 0.6 + c * 0.4) * 4 * fade))
                faint[lv].addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            }
        }
        for (lv, path) in faint.enumerated() {
            ctx.fill(path, with: .color(RGBA(0.9, 0.93, 1).alpha(0.22 + 0.17 * Double(lv)).color))
        }
        for (c, r, col) in bright {
            let halo = r * 3.2
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - halo, y: c.y - halo, width: halo * 2, height: halo * 2)),
                     with: .radialGradient(Gradient(colors: [col.alpha(0.22).color, col.alpha(0).color]),
                                           center: c, startRadius: 0, endRadius: halo))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(col.alpha(0.95).color))
        }
    }

    // MARK: Curtains

    private struct Curtain {
        let hem: Double       // lower border, as a fraction of the sky's height
        let height: Double    // ray length, as a fraction of the sky's height
        let gain: Double
        let spacing: Double   // ray spacing along the sheet, in units
        let rho: Double       // foreshortening of the folds (how much they swing the hem up and down)
        let salt: Int
        let phase: Double
    }

    private enum Seg {
        /// Each ray, from its lower border up: the hot border, the bright band, the transition, the crown.
        static let count = 4
        static let frac: [Double] = [0, 0.07, 0.27, 0.56, 1.0]
        static let alpha: [Double] = [0.7, 0.42, 0.2, 0.09]
        /// Rays are dealt one of three fixed intensities (some rays are simply brighter).
        static let levels = 3
        static let level: [Double] = [0.4, 0.68, 1.0]
    }

    private struct BuiltCurtain {
        var rays: [Path]      // [segment * levels + level]
        var hem: Path
        var fringe: Path
        var sheet: [Path]     // diffuse body, nested bands from the hem up
        var filaments: Path   // fine vertical structure inside the rays
    }

    private static func build(_ c: Curtain, _ p: EffectLayout, top: Double, sky: Double, t: Double,
                              pulses: [(x: Double, a: Double, sigma: Double)], pal: AuroraPalette,
                              beatEnergy: Double, detail: Double) -> BuiltCurtain {
        let W = p.W, u = p.unit
        let y0 = top + sky * c.hem
        let H0 = sky * c.height
        let ds = max(c.spacing * u / max(detail, 0.5), 1.1)
        let seed = p.seed &+ UInt64(c.salt) &* 0x9E37_79B9
        // Fold modes along the sheet: (amplitude, wavelength, speed) in canvas widths. The sum of
        // amplitude x wavenumber stays below 1, so the sheet never crosses itself on screen.
        let modes: [(Double, Double, Double)] = [(0.042, 0.62, 0.012), (0.0115, 0.24, -0.03), (0.0017, 0.09, 0.055)]

        var rays = [Path](repeating: Path(), count: Seg.count * Seg.levels)
        var hemTop: [CGPoint] = []
        var hemBottom: [CGPoint] = []
        var fringe: [CGPoint] = []
        var fringeBottom: [CGPoint] = []
        var base: [CGPoint] = []
        var tops = [[CGPoint]](repeating: [], count: 3)
        var filaments = Path()
        let s0 = -0.1 * W
        let n = min(Int(1.2 * W / ds), 2400)
        hemTop.reserveCapacity(n); hemBottom.reserveCapacity(n)

        for i in 0..<n {
            let (j1, r2, r3) = hash3(i, c.salt, 31, p.seed)
            let (r4, r5, _) = hash3(i, c.salt, 37, p.seed)
            let s = s0 + (Double(i) + 0.85 * (j1 - 0.5)) * ds
            var x = s
            var yh = y0
            for (k, m) in modes.enumerated() {
                let kappa = 2 * Double.pi / (m.1 * W)
                let th = kappa * (s - m.2 * W * t) + c.phase * Double(k + 1) + Double(c.salt) * 1.3
                x += m.0 * W * sin(th)
                yh -= m.0 * W * c.rho * cos(th)
            }
            // The arc bows down towards the ends of the sky and breathes slowly.
            let sx = s / W - 0.5
            yh += sky * 0.06 * sx * sx * 4 + 5 * u * sin(s / W * 7.1 + t * 0.23 + c.phase)

            // Brightness: patches drift along the curtain, each ray pulses on its own, words swell it.
            let patch = smoothstep(0.12, 0.88, valueNoise(s / W * 3.4 - t * 0.045 + Double(c.salt) * 7.7, seed: seed))
            let flick = valueNoise(t * (0.32 + 0.3 * r5) + Double(i) * 17.31, seed: seed &+ 99)
            var swell = 0.0
            for q in pulses { let d = (x - q.x) / q.sigma; swell += q.a * exp(-d * d) }
            // A travelling beat wave lifts the curtain in a visible pulse from left to right.
            let beatWave = 0.5 + 0.5 * sin(s / W * 9.0 - t * 2.6 + Double(c.salt) * 1.4)
            let env = 0.18 + 0.82 * patch
            let bright = env * (0.45 + 0.85 * flick * flick)
                * (1 + 1.65 * swell + 0.78 * beatEnergy * (0.55 + 0.65 * beatWave))

            // Perspective: where the fold swings towards you (hem higher on screen) the rays are longer.
            let persp = min(max(1 + 1.6 * (y0 - yh) / sky, 0.6), 1.5)
            let h = H0 * (0.42 + 0.78 * r2) * persp * (0.75 + 0.25 * env)
                * (1 + 0.38 * swell + 0.42 * beatEnergy * (0.55 + 0.65 * beatWave))
            let w = (1.6 + 5.5 * r3 * r3) * u * min(bright, 2.2) * (1 + 0.35 * min(beatEnergy, 1.5))

            // The diffuse body: bands whose heights follow the light (bright patches stand taller).
            let hb = H0 * persp * (0.35 + 0.65 * env) * (1 + 0.3 * swell + 0.22 * beatEnergy)
            base.append(CGPoint(x: x, y: yh + 0.5 * u))
            for (k, f) in [0.12, 0.38, 0.8].enumerated() { tops[k].append(CGPoint(x: x, y: yh - hb * f * (0.6 + 0.4 * min(bright, 1.4)))) }

            // Hem: a continuous lower border whose thickness follows the light above it.
            let bb = min(bright, 1.6)
            let th = (0.15 + 1.4 * bb * bb) * u
            hemTop.append(CGPoint(x: x, y: yh - th))
            hemBottom.append(CGPoint(x: x, y: yh + 0.4 * u))
            fringe.append(CGPoint(x: x, y: yh + 0.4 * u))
            fringeBottom.append(CGPoint(x: x, y: yh + (0.4 + 2.6 * min(bright, 1.4)) * u))

            guard w > 0.12 else { continue }
            // Rays lean slightly towards the zenith (they follow the converging field lines).
            let lean = -(x - W / 2) / W * 0.10
            let lv = r4 < 0.45 ? 0 : (r4 < 0.85 ? 1 : 2)
            for seg in 0..<Seg.count {
                let ya = yh - h * Seg.frac[seg], yb = yh - h * Seg.frac[seg + 1]
                let xa = x + lean * h * Seg.frac[seg], xb = x + lean * h * Seg.frac[seg + 1]
                // The crown tapers to nothing so each ray fades out instead of ending.
                let wa = seg == Seg.count - 1 ? w : w
                let wb = seg == Seg.count - 1 ? w * 0.15 : w
                rays[seg * Seg.levels + lv].addLines([CGPoint(x: xa - wa / 2, y: ya), CGPoint(x: xb - wb / 2, y: yb),
                                                     CGPoint(x: xb + wb / 2, y: yb), CGPoint(x: xa + wa / 2, y: ya)])
                rays[seg * Seg.levels + lv].closeSubpath()
            }
            // Fine field-aligned filaments inside the broad rays: the vertical structure that makes
            // a real curtain read as light through atmosphere, not a flat ribbon.
            if i % 2 == 0 {
                let fx = x + lean * h * 0.30
                filaments.move(to: CGPoint(x: fx, y: yh - 0.4 * u))
                filaments.addLine(to: CGPoint(x: fx + lean * h * 0.58, y: yh - h * 0.94))
            }
        }
        var hem = Path()
        hem.addLines(hemTop + hemBottom.reversed())
        hem.closeSubpath()
        var fr = Path()
        fr.addLines(fringe + fringeBottom.reversed())
        fr.closeSubpath()
        var sheet: [Path] = []
        for k in 0..<3 {
            var b = Path()
            b.addLines(tops[k] + base.reversed())
            b.closeSubpath()
            sheet.append(b)
        }
        return BuiltCurtain(rays: rays, hem: hem, fringe: fr, sheet: sheet, filaments: filaments)
    }

    // MARK: Text

    /// The word unlit, then lit up to `edge` with a soft feathered edge.
    private static func wipe(_ ctx: inout GraphicsContext, _ path: Path, x: Double, edge: Double, feather: Double, lit: Bool,
                             unlit: RGBA, litColor: RGBA) {
        let done = edge - feather >= x + path.boundingRect.width + 1
        if !done { ctx.fill(path, with: .color(unlit.color)) }
        guard lit else { return }
        var l = ctx
        if !done {
            l.clipToLayer { m in
                m.fill(Path(CGRect(x: x - feather * 2, y: -1e5, width: edge - x + feather * 3, height: 2e5)),
                       with: .linearGradient(Gradient(colors: [.white, .clear]),
                                             startPoint: CGPoint(x: edge - feather, y: 0), endPoint: CGPoint(x: edge + feather, y: 0)))
            }
        }
        l.fill(path, with: .color(litColor.color))
    }
}

// MARK: - Palette

/// The aurora's colours from the album's highlight. The album hue plays the bright lower band (the
/// role of the 557.7 nm oxygen green); the crown leans towards magenta-red (the 630 nm oxygen red),
/// interpolated around the hue wheel at full saturation so the transition never turns muddy.
/// Aurora colours built from the active Color match palette: the album highlight is the primary
/// curtain, and the strongest distinct tone from the lyric secondary, album light or album surface
/// becomes the companion curtain. No fixed rainbow is mixed in, so an album's own colours fill the
/// sky, curtains, hems, bloom and ice. Neutral artwork stays a soft silver aurora.
private struct AuroraPalette {
    let lower: RGBA
    let hot: RGBA
    let upper: RGBA
    let fringe: RGBA
    let glow: RGBA
    let night: RGBA
    let seg: [RGBA]
    let segSets: [[RGBA]]
    let hemColors: [RGBA]
    let fringeColors: [RGBA]
    let gain: Double

    init(colors: LyricColors, background: AlbumBackground?) {
        let highlight = RGBA(colors.highlight.r, colors.highlight.g, colors.highlight.b, 1)
        let secondary = RGBA(colors.secondary.r, colors.secondary.g, colors.secondary.b, 1)
        let bgLight = background.map { RGBA($0.light.r, $0.light.g, $0.light.b, 1) }
        let bgSurface = background.map { RGBA($0.surface.r, $0.surface.g, $0.surface.b, 1) }
        let shadow = background.map { RGBA($0.shadow.r, $0.shadow.g, $0.shadow.b, 1) } ?? RGBA(0.02, 0.03, 0.07)

        let hsvH = hsvOf(highlight)
        let hsvS = hsvOf(secondary)
        let bgHsv = [bgLight, bgSurface].compactMap { $0 }.map { hsvOf($0) }
        var primaryHue = hsvH.0
        var primarySat = hsvH.1
        if primarySat < 0.12 {
            if let pick = bgHsv.first(where: { $0.1 >= 0.12 }) {
                primaryHue = pick.0
                primarySat = pick.1
            } else if hsvS.1 >= 0.12 {
                primaryHue = hsvS.0
                primarySat = hsvS.1
            } else {
                primaryHue = 0.58
                primarySat = 0.12
            }
        }
        let colorful = primarySat >= 0.22 || hsvS.1 >= 0.22 || bgHsv.contains(where: { $0.1 >= 0.22 })
        let lowerSat = colorful ? min(max(primarySat, 0.62), 0.94) : 0.12

        // Prefer the album's own secondary or background colour for the companion curtain.
        var companionHue: Double?
        var companionBaseSat = 0.0
        var bestScore = -1.0
        var candidates: [(Double, Double, Double)] = [hsvS]
        candidates.append(contentsOf: bgHsv)
        for candidate in candidates {
            let h = candidate.0, s = candidate.1, v = candidate.2
            let diff = abs(hueDelta(primaryHue, h))
            let score = s * (0.55 + 0.75 * diff) + 0.10 * v + (diff > 0.04 ? 0.08 : 0)
            if s >= 0.10 && score > bestScore {
                bestScore = score
                companionHue = h
                companionBaseSat = s
            }
        }
        if companionHue == nil {
            let shift = primaryHue < 0.5 ? 0.14 : -0.14
            companionHue = hueLerp(primaryHue, wrap(primaryHue + shift), 1.0)
            companionBaseSat = colorful ? max(primarySat * 0.82, 0.58) : 0.08
        }
        let cHue = companionHue ?? wrap(primaryHue + 0.14)
        let companionSat = colorful ? min(max(companionBaseSat, 0.58), 0.90) : 0.10

        let lowerC = RGBA.hsv(primaryHue, lowerSat, 1.0)
        let upperC = RGBA.hsv(cHue, companionSat, 0.95)
        let hotC = lowerC.mix(RGBA(1, 1, 1), 0.42)
        let fringeC = RGBA.hsv(cHue, min(max(companionSat * 0.95, 0.42), 0.90), 0.92)
        let glowC = lowerC.mix(upperC, 0.30).mix(RGBA(1, 1, 1), 0.22)

        let mid = RGBA.hsv(hueLerp(primaryHue, cHue, 0.50), (lowerSat + companionSat) * 0.5, 0.97)
        let whiteHot = RGBA(1, 0.98, 1.0).mix(hotC, 0.20)
        let segC = [hotC, lowerC, lowerC.mix(mid, 0.55), mid.mix(upperC, 0.58)]

        // Three curtains cut from the same album colours: companion, blend and main sheet.
        let sets = [
            [whiteHot, upperC.mix(lowerC, 0.35), RGBA.hsv(cHue, min(companionSat + 0.06, 1), 0.82), upperC.mix(whiteHot, 0.25)],
            [whiteHot, lowerC.mix(RGBA(1, 1, 1), 0.08), lowerC.mix(upperC, 0.42), upperC.mix(lowerC, 0.25)],
            segC,
        ]
        let hems = [
            upperC.mix(whiteHot, 0.25),
            lowerC.mix(upperC, 0.45),
            lowerC.mix(whiteHot, 0.20),
        ]
        let fringes = [
            upperC,
            upperC.mix(lowerC, 0.35),
            upperC.mix(whiteHot, 0.18),
        ]

        let base = shadow.mix(RGBA(0.004, 0.006, 0.012), 0.55)
        let tint = RGBA.hsv(cHue, 0.55, 0.10)
        var sky = base.mix(tint, 0.42)
        if sky.luminance > 0.10 { sky = sky.mix(RGBA(0.004, 0.006, 0.012), 0.55) }

        lower = lowerC
        hot = hotC
        upper = upperC
        fringe = fringeC
        glow = glowC
        night = sky
        seg = segC
        segSets = sets
        hemColors = hems
        fringeColors = fringes
        gain = min(max(pow(0.62 / max(lowerC.luminance, 0.12), 0.5), 0.8), 1.5)
    }
}

private func wrap(_ h: Double) -> Double { h - floor(h) }

/// Signed shortest hue difference from a to b, in turns (-0.5...0.5).
private func hueDelta(_ a: Double, _ b: Double) -> Double {
    var d = wrap(b - a)
    if d > 0.5 { d -= 1 }
    return d
}

/// Hue interpolation that avoids passing through the yellow-olive band (0.12...0.24) when it can,
/// since a dim yellow over a night sky reads as mud.
private func hueLerp(_ a: Double, _ b: Double, _ f: Double) -> Double {
    let short = hueDelta(a, b)
    let long = short > 0 ? short - 1 : short + 1
    func crossesOlive(_ d: Double) -> Bool {
        var k = 1
        while k < 20 {
            let x = wrap(a + d * Double(k) / 20)
            if x > 0.12 && x < 0.24 { return true }
            k += 1
        }
        return false
    }
    let d = crossesOlive(short) && !crossesOlive(long) ? long : short
    return wrap(a + d * f)
}

private func hsvOf(_ c: RGBA) -> (Double, Double, Double) {
    let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b), d = mx - mn
    var h = 0.0
    if d > 0 {
        if mx == c.r { h = (c.g - c.b) / d } else if mx == c.g { h = (c.b - c.r) / d + 2 } else { h = (c.r - c.g) / d + 4 }
        h /= 6; if h < 0 { h += 1 }
    }
    return (h, mx == 0 ? 0 : d / mx, mx)
}
