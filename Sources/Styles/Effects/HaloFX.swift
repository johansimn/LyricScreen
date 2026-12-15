import SwiftUI

// MARK: - Halo

/// A living ribbon of light around every word, in the spirit of Apple's glowing assistant aura.
///
/// Each word waits in quiet type. On the frame it is sung a comet of light appears at the edge of
/// the word and draws a ribbon around it in step with the voice, completing the loop as the word
/// ends. A second, thinner ribbon drifts the other way for depth. The ribbons are lit by a
/// multi-colour gradient that starts from the album's highlight and sweeps through warm pink and
/// violet into blue, so the halo belongs to the cover while keeping the shifting, polychromatic
/// glow that makes the effect feel alive. The comet keeps circling after the word is done, a soft
/// colour wash breathes behind the line, and a faint ripple leaves each word at its onset.
enum HaloFX {
    static let options = EffectBuilder.Options(baseSize: 54, wrap: 0.66, lineSpacing: 1.68)

    static let enter = 0.55, exit = 0.75
    /// How fast a finished ribbon's lights turn, in radians per second.
    private static let spinRate = 0.55

    static func spans(_ d: EffectLayoutDraft) -> [EffectSpan] {
        EffectTiming.standard(d, enter: enter, wordAfter: 0.85, exit: exit)
    }

    /// Line hand-off: the arriving line shows once it is nearly settled, and the leaving line fades
    /// over the first part of its exit, so the two lines never ghost through each other.
    @inline(__always) private static func show(_ s: OnStage) -> Double {
        smoothstep(0.86, 1, s.appear) * (1 - smoothstep(0, 0.36, s.leave))
    }

    // MARK: Palette

    private struct Palette {
        let stops: [RGBA]
        let accent, pink, violet, blue, hot: RGBA

        init(_ env: StyleEnvironment) {
            let h = env.colors.highlight
            let mx = max(h.r, h.g, h.b), mn = min(h.r, h.g, h.b)
            let sat = mx > 0 ? (mx - mn) / mx : 0
            let base: RGBA
            if sat < 0.12 {
                base = RGBA.hsv(0.61, 0.86, 1)                    // a grey cover gets Apple blue
            } else {
                let d = mx - mn
                var hue = 0.0
                if d > 0 {
                    if mx == h.r { hue = (h.g - h.b) / d } else if mx == h.g { hue = (h.b - h.r) / d + 2 } else { hue = (h.r - h.g) / d + 4 }
                    hue /= 6
                    if hue < 0 { hue += 1 }
                }
                base = RGBA.hsv(hue, min(max(sat, 0.78), 0.92), 1)
            }
            accent = base
            pink = RGBA.hsv(0.91, 0.8, 1)
            violet = RGBA.hsv(0.75, 0.76, 1)
            blue = RGBA.hsv(0.57, 0.84, 1)
            hot = RGBA(1, 1, 1)
            // One full turn, ending where it started so the ribbon is seamless.
            stops = [base, base.mix(pink, 0.58), pink.mix(violet, 0.62), violet.mix(blue, 0.62),
                     blue.mix(base, 0.38), base]
        }
    }

    // MARK: Rings

    private struct Ring {
        let center: CGPoint
        let rx, ry, tilt, start, sweep, width, alpha, head: Double
    }

    static func draw(_ p: EffectLayout, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let fs = p.fontSize
        let cy = p.centreY(env)
        let stage = p.onStage(t, enter: enter, exit: exit)
        guard !stage.isEmpty else { return }
        let pal = Palette(env)
        let motion = env.reduceMotion ? 0.0 : 1.0

        // 1. The colour wash behind the lyrics: a wide soft pool under the current line, plus a
        //    brighter pocket of light behind whichever word is being sung.
        var wash = ctx
        wash.blendMode = .plusLighter
        for s in stage {
            let dy = s.shift(p.lineHeight * 0.9)
            var g = wash
            g.opacity = 0.58 * show(s)
            g.translateBy(x: p.W / 2, y: cy + dy)
            g.scaleBy(x: 1.9, y: 0.82)
            let R = fs * 4.3
            g.fill(FX.circle(.zero, R), with: .radialGradient(Gradient(stops: [
                .init(color: pal.accent.alpha(0.21).color, location: 0),
                .init(color: pal.pink.alpha(0.11).color, location: 0.4),
                .init(color: pal.blue.alpha(0.05).color, location: 0.68),
                .init(color: pal.blue.alpha(0).color, location: 1),
            ]), center: .zero, startRadius: 0, endRadius: R))

            for (wi, w) in s.line.words.enumerated() {
                let age = t - w.start
                guard age >= 0, age < w.end - w.start + 0.9 else { continue }
                var o = p.origin(s.line, w, cx: p.W / 2, cy: cy)
                o.y += dy
                let k = Attack.light(age, tau: 0.03) * (0.55 + 0.45 * exp(-age / 0.5)) * show(s)
                guard k > 0.01 else { continue }
                let shape = p.shape(s.line, wi)
                let gx0 = shape?.letters.first?.x0 ?? 0
                let gx1 = shape?.letters.last?.x1 ?? w.width
                let c = CGPoint(x: o.x + (gx0 + gx1) / 2, y: o.y)
                let rr = fs * 2.0
                wash.fill(FX.circle(c, rr), with: .radialGradient(Gradient(stops: [
                    .init(color: pal.accent.mix(pal.pink, 0.35).alpha(0.22 * k).color, location: 0),
                    .init(color: pal.violet.alpha(0.08 * k).color, location: 0.5),
                    .init(color: pal.blue.alpha(0).color, location: 1),
                ]), center: c, startRadius: 0, endRadius: rr))
            }
        }

        // 2. Build every ribbon on stage.
        var rings: [Ring] = []
        for s in stage {
            let pres = show(s)
            guard pres > 0.002 else { continue }
            let dy = s.shift(p.lineHeight * 0.9)
            for (wi, w) in s.line.words.enumerated() {
                let age = t - w.start
                guard age >= 0 else { continue }
                let dur = max(w.end - w.start, 0.1)
                let shape = p.shape(s.line, wi)
                let gx0 = shape?.letters.first?.x0 ?? 0
                let gx1 = shape?.letters.last?.x1 ?? w.width
                let seg = max(gx1 - gx0, 1)
                var o = p.origin(s.line, w, cx: p.W / 2, cy: cy)
                o.y += dy
                let center = CGPoint(x: o.x + (gx0 + gx1) / 2, y: o.y + fs * 0.01)
                let (h1, h2, h3) = hash3(s.line.index, wi, 41, p.seed)

                // Once sung, a ring settles to a quieter orbit; it leaves with its line.
                let settle = 1 - 0.56 * smoothstep(w.end + 0.15, w.end + 1.05, t)
                let fresh = 0.72 + 0.28 * exp(-max(age - dur, 0) / 0.55)
                let rx = max(seg / 2 + fs * 0.36, fs * 0.62) * (0.98 + 0.05 * h3)
                let ry = fs * (0.56 + 0.06 * h2)
                let tilt = (h1 - 0.5) * 0.34
                let start = .pi + (h3 - 0.5) * 0.6 + Double(s.line.index) * 0.7
                let spin = motion * (t - w.start) * spinRate * (0.76 + 0.36 * h3)

                // Primary comet: draws itself around the word as it is sung, then keeps circling.
                let eased = Ease.inOutCubic(w.progress(at: t))
                let headK = Attack.light(age, tau: 0.02) * pres * (0.55 * settle + 0.45 * fresh)
                rings.append(Ring(center: center, rx: rx, ry: ry, tilt: tilt, start: start + spin, sweep: eased,
                                  width: max(1.3, fs * 0.07) * fresh, alpha: pres * settle, head: headK))

                // Counter-ribbon: thinner, tilted the other way, turning against the first.
                let a2 = pres * Attack.light(age, tau: 0.14) * 0.56 * settle
                if a2 > 0.004 {
                    let spin2 = -motion * (t - w.start) * spinRate * (0.55 + 0.3 * h1) + 1.3 * h2
                    rings.append(Ring(center: center, rx: rx * 1.09 + fs * 0.04, ry: ry * 1.16 + fs * 0.03,
                                      tilt: -tilt * 0.9 + (h2 - 0.5) * 0.16, start: start + 2.2 + spin2, sweep: 1,
                                      width: max(0.8, fs * 0.033), alpha: a2, head: 0))
                }

                // Ripple released on the word's onset.
                if age < 0.75 {
                    let e = Ease.outCubic(age / 0.75)
                    let ra = pres * Attack.light(age, tau: 0.02) * (1 - smoothstep(0, 0.75, age)) * 0.5
                    if ra > 0.004 {
                        rings.append(Ring(center: center, rx: rx * (1 + 0.42 * e), ry: ry * (1 + 0.52 * e),
                                          tilt: tilt * 0.6, start: start, sweep: 1,
                                          width: max(0.8, fs * 0.03), alpha: ra, head: 0))
                    }
                }
            }
        }

        // 3. The diffuse glow of the ribbons, one additive blurred layer for all of them.
        if !rings.isEmpty {
            ctx.drawLayer { l in
                l.blendMode = .plusLighter
                l.addFilter(.blur(radius: fs * 0.24))
                for ring in rings { paint(ring, pal: pal, glow: true, ctx: &l) }
            }
            var crisp = ctx
            crisp.blendMode = .plusLighter
            for ring in rings { paint(ring, pal: pal, glow: false, ctx: &crisp) }
        }

        // 4. Text: quiet until sung, then lit letter by letter with a short white-hot flash.
        let unlit = env.colors.secondary.mix(env.colors.text, 0.14).alpha(0.95)
        let lit = env.colors.text.mix(pal.hot, 0.14)
        var touch = Path(), flashPath = Path()
        for s in stage {
            let a = show(s)
            guard a > 0.002 else { continue }
            let dy = s.shift(p.lineHeight * 0.9)
            for (wi, w) in s.line.words.enumerated() {
                guard let shape = p.shape(s.line, wi) else { continue }
                var o = p.origin(s.line, w, cx: p.W / 2, cy: cy)
                o.y += dy
                let dur = max(w.end - w.start, 0.1)
                let span = max(shape.letters.last?.x1 ?? w.width, 1)
                for letter in shape.letters {
                    let at = w.start + 0.94 * dur * clamp01(letter.x0 / span)
                    let age = t - at
                    let l = Attack.light(age, tau: 0.028)
                    let flash = age > 0 ? l * exp(-age / 0.32) : 0
                    let col = unlit.mix(lit, l).mix(pal.hot, 0.28 * flash)
                    let glyph = letter.path.offsetBy(dx: o.x, dy: o.y)
                    ctx.fill(glyph, with: .color(col.alpha(a).color))
                    if l * a > 0.05 { touch.addPath(glyph) }
                    if flash * a > 0.16 { flashPath.addPath(glyph) }
                }
            }
        }
        if !touch.isEmpty {
            ctx.drawLayer { l in
                l.blendMode = .plusLighter
                l.addFilter(.blur(radius: fs * 0.2))
                l.fill(touch, with: .color(pal.accent.mix(pal.hot, 0.5).alpha(0.18).color))
            }
        }
        if !flashPath.isEmpty {
            ctx.drawLayer { l in
                l.blendMode = .plusLighter
                l.addFilter(.blur(radius: fs * 0.42))
                l.fill(flashPath, with: .color(pal.pink.mix(pal.hot, 0.35).alpha(0.28).color))
            }
        }
    }

    // MARK: Ribbon painting

    private static func paint(_ ring: Ring, pal: Palette, glow: Bool, ctx: inout GraphicsContext) {
        let a = clamp01(ring.alpha * (glow ? 0.62 : 1))
        guard a > 0.003 else { return }
        var c = ctx
        c.translateBy(x: ring.center.x, y: ring.center.y)
        c.rotate(by: .radians(ring.tilt))
        c.opacity = a
        let path = arc(rx: ring.rx, ry: ring.ry, start: ring.start, fraction: ring.sweep)
        guard !path.isEmpty else { return }
        let gradient = Gradient(colors: pal.stops.map { $0.color })
        c.stroke(path, with: .conicGradient(gradient, center: .zero, angle: .radians(ring.start)),
                 style: StrokeStyle(lineWidth: ring.width * (glow ? 2.2 : 1), lineCap: .round, lineJoin: .round))

        // The comet's head: a white-hot point with a short halo, riding the leading end of the arc.
        guard ring.head > 0.015, !glow else { return }
        let ang = ring.start + 2 * .pi * clamp01(ring.sweep)
        let pt = CGPoint(x: cos(ang) * ring.rx, y: sin(ang) * ring.ry)
        let r = max(1.1, ring.width * 1.25)
        let halo = r * 3.8
        let hk = clamp01(ring.head)
        c.fill(FX.circle(pt, halo), with: .radialGradient(Gradient(stops: [
            .init(color: pal.hot.alpha(hk).color, location: 0),
            .init(color: pal.accent.alpha(0.8 * hk).color, location: 0.28),
            .init(color: pal.pink.alpha(0.28 * hk).color, location: 0.62),
            .init(color: pal.pink.alpha(0).color, location: 1),
        ]), center: pt, startRadius: 0, endRadius: halo))
        c.fill(FX.circle(pt, r * 0.56), with: .color(pal.hot.alpha(0.55 + 0.45 * hk).color))
    }

    /// An elliptical arc swept clockwise from `start`; a full ellipse once `fraction` reaches one.
    private static func arc(rx: Double, ry: Double, start: Double, fraction: Double) -> Path {
        let f = clamp01(fraction)
        guard f > 0.0005 else { return Path() }
        if f >= 0.999 {
            return Path(ellipseIn: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2))
        }
        var path = Path()
        let n = max(3, Int((58 * f).rounded(.up)))
        for i in 0...n {
            let a = start + 2 * .pi * f * Double(i) / Double(n)
            let pt = CGPoint(x: cos(a) * rx, y: sin(a) * ry)
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        return path
    }
}
