import SwiftUI

// MARK: - Prism

/// Light through glass. A line waits as dispersed light: each word is its own seven spectral images,
/// offset along one axis the way a prism spreads white light (red bent least, violet most), summed
/// additively so where they overlap the light is white and only the edges carry colour. As the voice
/// reaches each letter its images converge into one sharp, white-hot letter (light on the frame the
/// letter is sung; the refraction resolves a beat later), bloom gathers only around that hot light,
/// and the light passing through the sung letter leaves the glass as a soft spectral fan cast behind
/// the line. Sung words cool to the text colour; leaving lines defocus back into spectrum.
enum PrismFX {
    static let options = EffectBuilder.Options(baseSize: 56, wrap: 0.76, lineSpacing: 1.45)

    private static let enter = 0.5
    private static let exit = 0.6
    /// A sung word cools from white-hot to the text colour between these times after its end.
    private static let coolFrom = 0.25, coolTo = 1.2

    static func spans(_ d: EffectLayoutDraft) -> [EffectSpan] {
        var out: [EffectSpan] = []
        for l in d.lines {
            out.append(EffectSpan(from: l.start - enter - 0.02, to: l.start + 0.05, fps: 120))
            for w in l.words {
                out.append(EffectSpan(from: w.start - 0.04, to: max(w.end, w.start + 0.1) + coolTo + 0.05, fps: 120))
            }
            let leaveAt = l.end - enter * 0.5
            out.append(EffectSpan(from: leaveAt - 0.02, to: leaveAt + exit + 0.02, fps: 120))
        }
        return out
    }

    static func draw(_ p: EffectLayout, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let stage = p.onStage(t, enter: enter, exit: exit)
        guard !stage.isEmpty else { return }
        let fs = p.fontSize
        let cy = p.centreY(env)
        let text = env.colors.text.alpha(1)
        let hot = RGBA(1, 1, 1).mix(text, 0.12)
        let restCore = text.alpha(0.13)
        let restLight = 0.42
        let restSpread = fs * 0.05
        var add = ctx
        add.blendMode = .plusLighter

        // Placed lines.
        struct Placed { let s: OnStage; let rise: Double; let spread: Double }
        let placed = stage.map { s -> Placed in
            let defocus = 1 + 2.4 * (1 - Ease.outCubic(s.appear)) + 3.2 * Ease.inOutCubic(s.leave)
            return Placed(s: s, rise: s.shift(p.lineHeight * 0.85), spread: restSpread * defocus)
        }

        // 1. The refracted fan behind the line, from the point where the voice is.
        var beams: [(apex: CGPoint, k: Double, age: Double)] = []
        for pl in placed {
            for (wi, w) in pl.s.line.words.enumerated() where t >= w.start {
                let fade = 1 - smoothstep(-0.02, 0.42, t - w.end)
                guard fade > 0, let shape = p.shape(pl.s.line, wi) else { continue }
                let age = t - w.start
                let k = Attack.light(age) * (0.62 + 0.38 * exp(-age / 0.3)) * fade * pl.s.presence
                guard k > 0.01 else { continue }
                let o = p.origin(pl.s.line, w, cx: p.W / 2, cy: cy)
                let lastX = shape.letters.last?.x1 ?? w.width
                let firstX = shape.letters.first?.x0 ?? 0
                let edge = min(max(w.width * w.progress(at: t), firstX), lastX)
                beams.append((CGPoint(x: o.x + edge, y: o.y + pl.rise + fs * 0.06), k, age))
            }
        }
        beams = Array(beams.suffix(2))
        for b in beams { fan(&add, apex: b.apex, k: b.k, fs: fs, size: p.size) }

        // 2. The words: dispersed glass that converges letter by letter.
        var bloom: [(Path, Double)] = []
        for pl in placed {
            let s = pl.s, a = s.presence
            guard a > 0.003 else { continue }
            for (wi, w) in s.line.words.enumerated() {
                guard let shape = p.shape(s.line, wi) else { continue }
                var o = p.origin(s.line, w, cx: p.W / 2, cy: cy)
                o.y += pl.rise
                let dur = max(w.end - w.start, 0.1)
                let cool = smoothstep(coolFrom, coolTo, t - w.end)
                if t < w.start {
                    // Unsung: the word as dispersed light.
                    glass(&ctx, &add, shape.glyphs, at: o, core: restCore.alpha(a), light: restLight * a, spread: pl.spread)
                } else if t - w.end >= coolTo {
                    // Sung and cooled: the text colour, sharp; defocusing again only as the line leaves.
                    let lv = s.leave
                    glass(&ctx, &add, shape.glyphs, at: o, core: text.alpha(a * (1 - 0.55 * lv)), light: 0.4 * lv * a, spread: pl.spread)
                } else {
                    for letter in shape.letters {
                        let age = t - (w.start + letter.x0 / w.width * dur)
                        let lit = Attack.light(age)
                        let focus = age <= 0 ? 1 : exp(-age / 0.09)
                        let core = restCore.mix(hot.mix(text, cool), lit)
                        // The refraction flashes as the light arrives, then resolves into the letter.
                        let light = restLight * (1 - lit) + lit * 0.9 * exp(-max(age, 0) / 0.22)
                        glass(&ctx, &add, letter.path, at: o, core: core.alpha(a), light: light * a, spread: pl.spread * focus)
                        let heat = lit * (0.3 + 0.7 * exp(-max(age, 0) / 0.4)) * (1 - cool) * a
                        if heat > 0.01 { bloom.append((letter.path.offsetBy(dx: o.x, dy: o.y), heat)) }
                    }
                }
            }
        }

        // 3. Bloom only where the light is hot: a tight core halo and a wide, faint scatter.
        if !bloom.isEmpty {
            let tight = RGBA(1, 1, 1).mix(env.colors.highlight.alpha(1), 0.25)
            let wideBase = env.albumBackground?.light.alpha(1).mix(env.colors.highlight.alpha(1), 0.5) ?? env.colors.highlight.alpha(1)
            let wide = wideBase.saturated(0.45, value: 1).mix(RGBA(1, 1, 1), 0.25)
            add.drawLayer { l in
                l.addFilter(.blur(radius: fs * 0.09))
                for (path, h) in bloom { l.fill(path, with: .color(tight.alpha(0.5 * h).color)) }
            }
            add.drawLayer { l in
                l.addFilter(.blur(radius: fs * 0.5))
                for (path, h) in bloom { l.fill(path, with: .color(wide.alpha(0.3 * h).color)) }
            }
        }

        // 4. The caustic: a pinpoint where the light leaves the glass.
        if let b = beams.last { glint(&add, at: b.apex, k: b.k * (0.55 + 0.45 * exp(-b.age / 0.25)), fs: fs) }
    }

    // MARK: - Light

    /// Approximate sRGB of 650, 610, 585, 550, 510, 470, 435 nm.
    private static let spectrum: [RGBA] = [
        RGBA(1.0, 0.08, 0.0), RGBA(1.0, 0.42, 0.0), RGBA(1.0, 0.80, 0.0), RGBA(0.55, 1.0, 0.0),
        RGBA(0.0, 1.0, 0.55), RGBA(0.0, 0.55, 1.0), RGBA(0.45, 0.0, 1.0),
    ]
    /// The same bands weighted per channel so the seven sum to exactly white: converged light is white.
    private static let bands: [RGBA] = {
        let r = spectrum.map(\.r).reduce(0, +), g = spectrum.map(\.g).reduce(0, +), b = spectrum.map(\.b).reduce(0, +)
        return spectrum.map { RGBA($0.r / r, $0.g / g, $0.b / b) }
    }()
    /// Deviation of each band (Cauchy-like: the short wavelengths bend increasingly more).
    private static let deviation: [Double] = [-1.0, -0.7, -0.45, -0.16, 0.18, 0.56, 1.0]
    /// The dispersion axis, shared by the letter fringes and the fan (light from the upper left).
    private static let axis = CGVector(dx: cos(0.33), dy: sin(0.33))

    /// A glyph path as glass: a faint body plus its seven spectral images, offset along the
    /// dispersion axis by `spread` and added together.
    private static func glass(_ ctx: inout GraphicsContext, _ add: inout GraphicsContext, _ path: Path, at o: CGPoint,
                              core: RGBA, light: Double, spread: Double) {
        if core.a > 0.003 { ctx.fill(path.offsetBy(dx: o.x, dy: o.y), with: .color(core.color)) }
        guard light > 0.004 else { return }
        if spread < 0.2 {
            add.fill(path.offsetBy(dx: o.x, dy: o.y), with: .color(RGBA(1, 1, 1, light).color))
            return
        }
        for k in 0..<7 {
            let d = deviation[k] * spread
            add.fill(path.offsetBy(dx: o.x + axis.dx * d, dy: o.y + axis.dy * d), with: .color(bands[k].alpha(light).color))
        }
    }

    /// The dispersed beam leaving the sung letter: a narrow fan in true spectral order (red bent
    /// least), widening and dimming with distance, plus the faint white beam coming in.
    private static func fan(_ ctx: inout GraphicsContext, apex: CGPoint, k: Double, fs: Double, size: CGSize) {
        let length = min(fs * 7.5, size.width * 0.45)
        let theta = 0.33 + 0.12           // the beam is deviated a little past the dispersion axis
        let half = 0.075                  // angular half-width of the visible spectrum (rad)
        let inAngle = Double.pi + 0.14     // the white beam arrives from the upper left
        let turn = 2 * Double.pi
        func at(_ a: Double) -> Double { (a.truncatingRemainder(dividingBy: turn) + turn).truncatingRemainder(dividingBy: turn) / turn }
        var stops: [Gradient.Stop] = [.init(color: .clear, location: 0)]
        // Fan: soft edges, red outermost on the side of least deviation.
        let fanStops: [(Double, RGBA, Double)] = [
            (-1.5, RGBA(1, 0, 0), 0), (-1.0, spectrum[0], 0.45), (-0.66, spectrum[1], 0.75), (-0.33, spectrum[2], 0.85),
            (0.0, spectrum[3], 0.85), (0.33, spectrum[4], 0.8), (0.66, spectrum[5], 0.85), (1.0, spectrum[6], 0.55), (1.5, RGBA(0.4, 0, 1), 0),
        ]
        for (f, c, al) in fanStops { stops.append(.init(color: c.alpha(al).color, location: at(theta + f * half))) }
        let beamHalf = 0.012
        stops.append(.init(color: .clear, location: at(inAngle - beamHalf * 2)))
        stops.append(.init(color: RGBA(1, 1, 1, 0.5).color, location: at(inAngle)))
        stops.append(.init(color: .clear, location: at(inAngle + beamHalf * 2)))
        stops.append(.init(color: .clear, location: 1))

        let box = CGRect(x: apex.x - length, y: apex.y - length, width: length * 2, height: length * 2)
        var c = ctx
        c.opacity = 0.26 * k
        c.drawLayer { l in
            l.fill(Path(box), with: .conicGradient(Gradient(stops: stops), center: apex, angle: .zero))
            // Falloff with distance: no light at the apex itself (the glint covers it), fading out.
            l.blendMode = .destinationIn
            l.fill(Path(box), with: .radialGradient(Gradient(stops: [
                .init(color: .clear, location: 0), .init(color: .white, location: 0.05),
                .init(color: .white.opacity(0.55), location: 0.3), .init(color: .clear, location: 1),
            ]), center: apex, startRadius: 0, endRadius: length))
        }
    }

    /// A small specular point with a short, faint horizontal flare.
    private static func glint(_ ctx: inout GraphicsContext, at c: CGPoint, k: Double, fs: Double) {
        guard k > 0.01 else { return }
        let r = fs * 0.5
        ctx.fill(FX.circle(c, r), with: .radialGradient(Gradient(stops: [
            .init(color: RGBA(1, 1, 1, 0.9 * k).color, location: 0), .init(color: RGBA(1, 1, 1, 0.35 * k).color, location: 0.08),
            .init(color: RGBA(1, 0.97, 0.92, 0.08 * k).color, location: 0.35), .init(color: .clear, location: 1),
        ]), center: c, startRadius: 0, endRadius: r))
        let fw = fs * 1.8, fh = fs * 0.035
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - fw, y: c.y - fh, width: fw * 2, height: fh * 2)),
                 with: .linearGradient(Gradient(stops: [
                    .init(color: .clear, location: 0), .init(color: RGBA(1, 1, 1, 0.3 * k).color, location: 0.5), .init(color: .clear, location: 1),
                 ]), startPoint: CGPoint(x: c.x - fw, y: c.y), endPoint: CGPoint(x: c.x + fw, y: c.y)))
    }
}
