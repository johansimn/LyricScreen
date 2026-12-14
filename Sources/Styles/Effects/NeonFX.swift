import SwiftUI
import AppKit
import CoreText

// MARK: - Neon

/// A two-row neon sign, built like the real thing.
///
///   tubes    every letter is one glass tube of constant diameter bent along the letter's centre line
///            (the hairline skeleton of SF Rounded Ultralight, stroked to the tube's width), not the
///            outline of a heavy letter, so it reads as bent glass rather than a text filter;
///   glass    unlit tubes are clear glass: two thin bright walls (Fresnel at grazing angles), an almost
///            invisible body and a specular streak from a light above-left; the glass picks up a tint
///            of whatever is lit nearby;
///   light    a lit tube is saturated colour at its walls and white-hot along its axis; light leaves it
///            in three falloffs (a tight bloom, a halo, and the wash on the wall behind, which together
///            approximate inverse-square falloff), only where the tube is bright;
///   rows     lines alternate between the two rows of the sign, like a karaoke screen: the next line is
///            already there as unlit glass, so a line change never moves or hides anything being sung.
///
/// Timing: a letter strikes the frame the voice reaches it (letters strike left to right across the
/// word's sung duration, the first one on the word's start) and is at 90% within ~40 ms. The strike
/// has a short ionisation flash and flutter, never a delay. When the next line starts, the old row
/// powers down letter by letter and its glass is swapped for the line after next.
enum NeonFX {
    static let options = EffectBuilder.Options(baseSize: 64, wrap: 0.78, lineSpacing: 1.3, rounded: true)

    // MARK: Schedule (shared by spans and draw)

    static let glassFade = 0.45
    /// When a line's glass appears in its row: once the line two before it (same row) has powered down,
    /// and always before the line starts.
    static func glassIn(_ lines: [ELine], _ j: Int) -> Double {
        let natural = j >= 2 ? lines[j - 2].end + 0.28 : lines[0].start - 1.4
        return min(natural, lines[j].start - glassFade - 0.08)
    }
    /// When a line powers down: when it stops being current.
    static func off(_ l: ELine) -> Double { l.end }

    static func spans(_ d: EffectLayoutDraft) -> [EffectSpan] {
        var out: [EffectSpan] = []
        for (j, l) in d.lines.enumerated() {
            let a = glassIn(d.lines, j)
            out.append(EffectSpan(from: a - 0.02, to: a + glassFade + 0.02, fps: 60))
            for w in l.words { out.append(EffectSpan(from: w.start - 0.03, to: w.end + 0.26, fps: 120)) }
            out.append(EffectSpan(from: off(l) - 0.03, to: off(l) + 0.62, fps: 120))
        }
        return out
    }

    // MARK: Light curves

    /// Ignition: on from the frame the letter is reached (Attack.light), with a brief flutter of the
    /// gas as it strikes (dips of 10-28%, over within ~90 ms). Never delays the onset.
    static func ignite(_ age: Double, key: (Int, Int, Int), seed: UInt64, calm: Bool) -> Double {
        guard age > 0 else { return 0 }
        let on = Attack.light(age, tau: 0.014)
        guard !calm, age < 0.1 else { return on }
        let (a, c, e) = hash3(key.0, key.1, 911 + key.2, seed)
        func bump(_ x: Double) -> Double { let u = max(0, 1 - abs(x)); return u * u * (3 - 2 * u) }
        let d1 = (0.1 + 0.18 * a) * bump((age - (0.03 + 0.02 * c)) / 0.013)
        let d2 = e < 0.45 ? 0.12 * bump((age - 0.072) / 0.01) : 0
        return on * (1 - d1 - d2)
    }

    /// The bright flash of a striking tube (white in the core), gone within 0.22 s.
    static func flash(_ age: Double) -> Double {
        guard age > 0, age < 0.22 else { return 0 }
        return Attack.light(age, tau: 0.01) * (1 - smoothstep(0.02, 0.22, age))
    }

    /// Power-down: a quick decay with one gasp, from `o` seconds after the letter's cut.
    static func powerDown(_ o: Double) -> Double {
        guard o > 0 else { return 1 }
        let fall = 1 - smoothstep(0, 0.16, o)
        let gasp = 1 - 0.55 * max(0, 1 - abs(o - 0.035) / 0.018)
        return max(0, fall * gasp)
    }

    // MARK: Tubes

    struct Tube { let path: Path; let x0: Double; let x1: Double }

    /// The word's letters as hairline centre lines (SF Rounded Ultralight), left edge at x = 0,
    /// sharing the layout's baseline. Shaping a short word costs a few microseconds.
    static func tubes(_ text: String, _ font: CTFont, ascent: Double, descent: Double, track: Double) -> [Tube] {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        let baseline = (ascent - descent) / 2
        var out: [Tube] = []
        var k = 0.0
        for run in (CTLineGetGlyphRuns(line) as? [CTRun]) ?? [] {
            let n = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: n)
            var pos = [CGPoint](repeating: .zero, count: n)
            CTRunGetGlyphs(run, CFRange(location: 0, length: n), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: n), &pos)
            let runFont = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
            for i in 0..<n {
                defer { k += 1 }
                guard let g = CTFontCreatePathForGlyph(runFont, glyphs[i], nil) else { continue }
                var m = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: pos[i].x + k * track, ty: baseline)
                guard let placed = g.copy(using: &m) else { continue }
                let box = placed.boundingBoxOfPath
                guard !box.isNull, box.width > 0 else { continue }
                out.append(Tube(path: Path(placed), x0: box.minX, x1: box.maxX))
            }
        }
        return out
    }

    static func skeletonFont(_ size: Double) -> CTFont {
        let base = NSFont.systemFont(ofSize: size, weight: .ultraLight)
        let f = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        return f as CTFont
    }

    /// The tube's colour: the album's highlight as a gas colour (saturated, full value). Greys become
    /// a warm "snow white" tube rather than an arbitrary hue.
    static func gas(_ c: RGBA) -> RGBA {
        let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b)
        let s = mx > 0 ? (mx - mn) / mx : 0
        let vivid = c.saturated(0.78, value: 1)
        return RGBA(1, 0.9, 0.78).mix(vivid, smoothstep(0.06, 0.2, s))
    }

    // MARK: Drawing

    static func draw(_ p: EffectLayout, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let n = p.lines.count
        guard n > 0 else { return }
        let fs = p.fontSize
        let D = max(1.3, fs * 0.075)                 // tube diameter
        let font = skeletonFont(fs)
        let stem = fs * 0.024                        // the skeleton's own hairline width
        let track = fs * 0.03
        let neon = gas(env.colors.highlight)
        let deep = neon.saturated(0.92, value: 1)    // halos are the purest colour
        let warm = neon.mix(RGBA(1, 1, 1), 0.55)
        let core = neon.mix(RGBA(1, 1, 1), 0.9)
        let glassTint = RGBA(env.colors.text.r, env.colors.text.g, env.colors.text.b)

        // Rows of the sign.
        let maxRows = Double(p.lines.map(\.rows).max() ?? 1)
        let cy = p.centreY(env)
        let half = p.lineHeight * maxRows / 2 + fs * 0.1
        func rowCentre(_ j: Int) -> Double { cy + (j % 2 == 0 ? -half : half) }
        // Full screen: a bigger sign (the layout is sized for the lock screen band).
        if env.surface == .fullScreen {
            var widest = 1.0
            for l in p.lines { for w in l.words { widest = max(widest, 2 * abs(w.x), 2 * abs(w.x + w.width)) } }
            let tall = 2 * half + p.lineHeight * maxRows
            let k = max(1, min(1.32, p.W * 0.86 / widest, (p.H - Double(env.topInset)) * 0.62 / tall))
            ctx.translateBy(x: p.W / 2, y: cy)
            ctx.scaleBy(x: k, y: k)
            ctx.translateBy(x: -p.W / 2, y: -cy)
        }

        let i = p.line(at: t)
        let range = i < 0 ? 0...min(n - 1, 1) : max(0, i - 3)...min(n - 1, i + 2)

        var steady = Path()                                  // fully lit letters, drawn in one go
        var steadyCount = 0
        var striking: [(Path, Double, Double)] = []          // (letter, brightness, flash)
        var glass: [(Path, Double, Double)] = []             // (line's tubes, alpha, tint from lit neighbours)
        var far: [(CGPoint, Double, Double)] = []            // (centre of a lit line, half extent, light)

        for j in range {
            let l = p.lines[j]
            let a = glassIn(p.lines, j), cut = off(l)
            guard t >= a, t < cut + 0.62 else { continue }
            let g = smoothstep(a, a + glassFade, t) * (1 - smoothstep(cut + 0.12, cut + 0.55, t))
            var all = Path()
            var litSum = 0.0, count = 0.0, lx0 = Double.infinity, lx1 = -Double.infinity
            let y = rowCentre(j)
            for (wi, w) in l.words.enumerated() {
                guard let shape = p.shape(l, wi), let h0 = shape.letters.first?.x0, let h1 = shape.letters.last?.x1 else { continue }
                let ts = tubes(w.text, font, ascent: p.ascent, descent: p.descent, track: track)
                guard let l0 = ts.first?.x0, let l1 = ts.last?.x1 else { continue }
                let o = p.origin(l, w, cx: p.W / 2, cy: y)
                let dx = o.x + (h0 + h1) / 2 - (l0 + l1) / 2
                let span = max(l1 - l0, 1), dur = max(w.end - w.start, 0.1)
                for (li, tube) in ts.enumerated() {
                    let path = tube.path.offsetBy(dx: dx, dy: o.y)
                    all.addPath(path)
                    count += 1
                    let strike = w.start + 0.9 * dur * (tube.x0 - l0) / span
                    let age = t - strike
                    guard age > 0 else { continue }
                    let cutAt = cut + 0.24 * clamp01((dx + tube.x0 - p.W * 0.1) / max(p.W * 0.8, 1))
                    let b = ignite(age, key: (j, wi, li), seed: p.seed, calm: env.reduceMotion) * powerDown(t - cutAt)
                    let f = flash(age)
                    guard b > 0.004 else { continue }
                    litSum += b
                    lx0 = min(lx0, dx + tube.x0); lx1 = max(lx1, dx + tube.x1)
                    if b > 0.997, f < 0.003 { steady.addPath(path); steadyCount += 1 } else { striking.append((path, b, f)) }
                }
            }
            if g > 0.003 { glass.append((all, g, count > 0 ? litSum / count : 0)) }
            if litSum > 0.01 { far.append((CGPoint(x: (lx0 + lx1) / 2, y: y), (lx1 - lx0) / 2, litSum / 8)) }
        }

        let round = { (w: Double) in StrokeStyle(lineWidth: max(w, 0.01), lineCap: .round, lineJoin: .round) }

        // 1. Glass: a soft contact shadow on the wall, two thin bright walls (Fresnel), a faint body,
        //    and a specular streak from a light above-left.
        if !glass.isEmpty {
            ctx.drawLayer { l in
                l.addFilter(.blur(radius: max(0.8, D * 0.7)))
                for (path, g, _) in glass {
                    l.stroke(path.offsetBy(dx: D * 0.3, dy: D * 0.85), with: .color(RGBA(0, 0, 0, 0.32 * g).color), style: round(D * 1.1))
                }
            }
            let wall = max(0.5, D * 0.11)
            ctx.drawLayer { l in
                for (path, g, tint) in glass {
                    let c = glassTint.mix(neon, 0.4 * tint)
                    l.stroke(path, with: .color(c.alpha(0.26 * g).color), style: round(D))
                }
                l.blendMode = .destinationOut
                for (path, _, _) in glass { l.stroke(path, with: .color(.black), style: round(D - 2 * wall)) }
                l.blendMode = .normal
                for (path, g, tint) in glass {
                    let c = glassTint.mix(neon, 0.4 * tint)
                    l.stroke(path, with: .color(c.alpha(0.06 * g).color), style: round(D - 2 * wall))
                    l.fill(path.offsetBy(dx: -D * 0.17, dy: -D * 0.24), with: .color(c.mix(RGBA(1, 1, 1), 0.5).alpha(0.55 * g).color))
                }
            }
        }
        guard steadyCount > 0 || !striking.isEmpty else { return }

        // 2. Light leaving the tubes: wall wash, halo, tight bloom (blurred, additive).
        func light(radius: Double, width: Double, alpha: Double, _ color: RGBA) {
            ctx.drawLayer { l in
                l.blendMode = .plusLighter
                l.addFilter(.blur(radius: radius))
                if steadyCount > 0 { l.stroke(steady, with: .color(color.alpha(alpha).color), style: round(width)) }
                for (path, b, f) in striking {
                    l.stroke(path, with: .color(color.alpha(min(1, alpha * b * (1 + 0.6 * f))).color), style: round(width))
                }
            }
        }
        // The far field: the whole wall picks up the sign's colour, falling off like 1/(1 + (r/r0)^2).
        if !far.isEmpty {
            let radii: [Double] = [0, 0.08, 0.18, 0.32, 0.5, 0.72, 1]
            let end: Double = 1 / (1 + pow(1.0 / 0.22, 2.0))
            let stops: [Gradient.Stop] = radii.map { (r: Double) -> Gradient.Stop in
                let f: Double = 1 / (1 + pow(r / 0.22, 2.0))
                return Gradient.Stop(color: deep.alpha((f - end) / (1 - end)).color, location: CGFloat(r))
            }
            for (c, ext, amount) in far {
                let R = fs * 3.2
                var l = ctx
                l.blendMode = .plusLighter
                l.opacity = min(1, amount) * 0.16
                l.translateBy(x: c.x, y: c.y)
                l.scaleBy(x: max(1, ext / R + 0.55), y: 1)
                l.fill(Path(ellipseIn: CGRect(x: -R, y: -R, width: 2 * R, height: 2 * R)),
                       with: .radialGradient(Gradient(stops: stops), center: .zero, startRadius: 0, endRadius: R))
            }
        }
        light(radius: fs * 0.8, width: fs * 0.3, alpha: 0.3, deep)
        light(radius: fs * 0.24, width: D * 2.4, alpha: 0.5, deep)
        light(radius: D * 0.85, width: D * 1.5, alpha: 0.85, neon)

        // 3. The tubes: saturated at the walls, white-hot along the axis.
        func tube(_ path: Path, _ b: Double, _ f: Double) {
            ctx.stroke(path, with: .color(neon.mix(warm, 0.5 * f).alpha(b).color), style: round(D))
            ctx.stroke(path, with: .color(warm.mix(core, 0.6 * f).alpha(b).color), style: round(D * 0.58))
            let hot = core.mix(RGBA(1, 1, 1), 0.5 + 0.5 * f).alpha(b)
            ctx.fill(path, with: .color(hot.color))
            ctx.stroke(path, with: .color(hot.color), style: round(max(0.01, D * 0.26 - stem)))
        }
        if steadyCount > 0 { tube(steady, 1, 0) }
        for (path, b, f) in striking { tube(path, b, f) }
    }
}
