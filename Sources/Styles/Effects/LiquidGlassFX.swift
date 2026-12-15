import SwiftUI

// MARK: - Liquid Glass

/// A single capsule of liquid glass rides the lyric. It glides from word to word just ahead of the
/// voice and settles on each word exactly as it is sung; a word under the glass is magnified and
/// pulled forward as if seen through a thick lens, while the text outside stays crisp and quiet.
///
/// The glass is built from the things that make Apple's material read as glass rather than a grey
/// box: a soft contact shadow, a pool of album-coloured light thrown under the lower edge, a
/// translucent body that picks up the highlight tint, a bright specular gloss that slides across the
/// top as the lens travels, a hot inner bevel and a thin rim lit from the upper left. Letters light
/// one at a time under the glass in step with the voice, with a narrow beam of light at the leading
/// letter. Everything that moves is a function of song time.
enum LiquidGlassFX {
    static let options = EffectBuilder.Options(baseSize: 58, wrap: 0.70, lineSpacing: 1.46)

    static let enter = 0.55, exit = 0.75
    /// The first word's glass grows in over this long before the word starts.
    private static let leadIn = 0.5
    /// A later line's glass swells in on its first word as that line arrives.
    private static let lineLead = 0.13
    /// The glide from the previous word to the next ends on the next word's start.
    private static let glideMin = 0.16, glideMax = 0.44
    /// Optical magnification inside the glass.
    private static let magnification = 1.12
    /// Padding around a word inside the glass, in font sizes.
    private static let padX = 0.62
    private static let lensHeight = 1.72

    static func spans(_ d: EffectLayoutDraft) -> [EffectSpan] {
        var out: [EffectSpan] = []
        var prev: Double?
        for l in d.lines {
            out.append(EffectSpan(from: l.start - enter - 0.02, to: l.start + 0.12, fps: 120))
            for w in l.words {
                let T = glide(prev, w.start)
                out.append(EffectSpan(from: w.start - T - 0.03, to: max(w.end, w.start + 0.1) + 0.48, fps: 120))
                prev = w.start
            }
            let leaveAt = l.end - enter * 0.5
            out.append(EffectSpan(from: leaveAt - 0.03, to: leaveAt + exit + 0.03, fps: 120))
        }
        return out
    }

    @inline(__always) private static func glide(_ prev: Double?, _ start: Double) -> Double {
        guard let prev else { return leadIn }
        return min(max((start - prev) * 0.55, glideMin), glideMax)
    }

    /// Gentle overshoot at the end of a glide: the glass arrives, rocks forward a hair and settles.
    @inline(__always) private static func travelEase(_ x: Double) -> Double {
        Ease.outBack(clamp01(x), 1.08)
    }

    /// Line hand-off: the arriving line shows once it is nearly settled, and the leaving line is
    /// gone before it arrives, so the two lines never ghost through each other.
    @inline(__always) private static func show(_ s: OnStage) -> Double {
        smoothstep(0.86, 1, s.appear) * (1 - smoothstep(0, 0.10, s.leave))
    }

    // MARK: Geometry

    private struct Spot {
        let line: Int
        let cx, cy, width, height: Double
    }

    private struct Lens {
        let cx, cy, width, height, alpha, travel: Double
        var rect: CGRect {
            CGRect(x: cx - width / 2, y: cy - height / 2, width: width, height: height)
        }
    }

    /// Where the glass is at song time t: between the previous word and the current word while it
    /// glides (ending on the current word's start), and fading with its line as the line leaves.
    private static func lens(_ p: EffectLayout, t: Double, stage: [OnStage], cy: Double, env: StyleEnvironment) -> Lens? {
        let fs = p.fontSize
        let pad = fs * padX
        let height = fs * lensHeight
        func gate(_ line: Int) -> Double {
            for s in stage where s.line.index == line { return show(s) }
            return 0
        }
        func rise(_ line: Int) -> Double {
            for s in stage where s.line.index == line { return s.shift(p.lineHeight * 0.92) }
            return 0
        }

        var previous: Spot?
        var prevStart: Double?
        // `fresh`: the first word of a line. The glass swells in on that word as the line arrives
        // instead of gliding over from the line before, so a fading lens never cuts a hole in the
        // outgoing line and the two lines never share the glass.
        var active: (cur: Spot, prev: Spot?, T: Double, from: Double, first: Bool, fresh: Bool)?
        var activeFrom = -Double.infinity
        var count = 0
        for l in p.lines {
            for (wi, w) in l.words.enumerated() {
                let fresh = wi == 0
                let T = fresh ? (count == 0 ? leadIn : lineLead) : glide(prevStart, w.start)
                let from = w.start - T
                // Centre and size the glass on the inked glyphs (words can carry a trailing space).
                let shape = p.shape(l, wi)
                let x0 = shape?.letters.first?.x0 ?? 0
                let x1 = shape?.letters.last?.x1 ?? w.width
                let glyphW = max(x1 - x0, 1)
                let spot = Spot(line: l.index, cx: p.W / 2 + w.x + (x0 + x1) / 2,
                                cy: p.rowY(l, w.row, cy: cy) + rise(l.index), width: glyphW + 2 * pad, height: height)
                if from <= t, from >= activeFrom {
                    activeFrom = from
                    active = (spot, previous, T, from, count == 0, fresh)
                }
                previous = spot
                prevStart = w.start
                count += 1
            }
        }
        guard let a = active else { return nil }

        let cur = a.cur
        let u = clamp01((t - a.from) / max(a.T, 0.001))
        let e = env.reduceMotion ? smoothstep(0, 1, u) : travelEase(u)
        let from: Spot
        if a.fresh {
            // First word of a line: the glass swells open from a small bead on that word.
            let wK = a.first ? 0.52 : 0.80, hK = a.first ? 0.72 : 0.88
            from = Spot(line: cur.line, cx: cur.cx, cy: cur.cy, width: cur.width * wK, height: cur.height * hK)
        } else if let prev = a.prev {
            from = prev
        } else {
            from = cur
        }
        let w = max(fs * 0.5, lerp(from.width, cur.width, e))
        let h = max(fs * 0.5, lerp(from.height, cur.height, e))
        let alpha: Double
        if a.first {
            alpha = smoothstep(0, 0.55, u) * gate(cur.line)
        } else if a.fresh {
            // Fade in and out with the line.
            alpha = gate(cur.line)
        } else {
            alpha = clamp01(lerp(gate(from.line), gate(cur.line), smoothstep(0, 1, u)))
        }
        guard alpha > 0.002 else { return nil }
        return Lens(cx: lerp(from.cx, cur.cx, e), cy: lerp(from.cy, cur.cy, e), width: w, height: h,
                    alpha: alpha, travel: u)
    }

    // MARK: Drawing

    static func draw(_ p: EffectLayout, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let fs = p.fontSize
        let cy = p.centreY(env)
        let stage = p.onStage(t, enter: enter, exit: exit)
        guard !stage.isEmpty else { return }

        guard let lens = lens(p, t: t, stage: stage, cy: cy, env: env) else {
            drawText(&ctx, p, stage, t: t, env: env, cy: cy, lensed: false)
            return
        }

        let white = RGBA(1, 1, 1)
        let hl = tint(env)
        let rect = lens.rect
        let radius = min(lens.height / 2, lens.width * 0.48)
        let shape = Path(roundedRect: rect, cornerRadius: radius, style: .continuous)

        // 1. Contact shadow below the glass.
        ctx.drawLayer { l in
            l.addFilter(.blur(radius: fs * 0.36))
            let s = Path(roundedRect: rect.offsetBy(dx: 0, dy: fs * 0.19).insetBy(dx: fs * 0.08, dy: 0),
                         cornerRadius: radius, style: .continuous)
            l.fill(s, with: .color(.black.opacity(0.46 * lens.alpha)))
        }

        // 2. Album-coloured light pooling beneath the lower rim: the caustic of a thick lens.
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            l.addFilter(.blur(radius: fs * 0.24))
            l.opacity = lens.alpha
            var g = l
            g.translateBy(x: lens.cx, y: rect.maxY + fs * 0.03)
            g.scaleBy(x: 1, y: 0.3)
            let r = max(lens.width * 0.48, fs * 0.6)
            g.fill(FX.circle(.zero, r), with: .radialGradient(
                Gradient(stops: [.init(color: hl.alpha(0.5).color, location: 0),
                                 .init(color: hl.alpha(0.18).color, location: 0.45),
                                 .init(color: hl.alpha(0).color, location: 1)]),
                center: .zero, startRadius: 0, endRadius: r))
        }

        // 3. A faint halo of scattered light just outside the rim.
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            l.addFilter(.blur(radius: fs * 0.3))
            l.stroke(shape, with: .color(hl.alpha(0.2 * lens.alpha).color), lineWidth: max(1.5, fs * 0.05))
        }

        // 4. Everything outside the glass: crisp text, with the lens area cut out of it so the
        //    magnified copy inside the glass never doubles up with the original. The cut-out is
        //    always fully opaque, even while the lens fades, so the base word never shows beneath
        //    the fading glass.
        var base = ctx
        base.clipToLayer { m in
            m.fill(Path(CGRect(x: -fs * 2, y: -fs * 2, width: p.W + fs * 4, height: p.H + fs * 4)), with: .color(.white))
            m.blendMode = .destinationOut
            m.fill(shape, with: .color(.white))
        }
        drawText(&base, p, stage, t: t, env: env, cy: cy, lensed: false)

        // 5. The glass body. All of it is clipped to the capsule and faded as one by `opacity`.
        var glass = ctx
        glass.clip(to: shape)
        glass.opacity = lens.alpha
        let full = Path(rect)
        glass.fill(full, with: .linearGradient(Gradient(stops: [
            .init(color: white.alpha(0.25).color, location: 0),
            .init(color: hl.alpha(0.11).color, location: 0.46),
            .init(color: white.alpha(0.06).color, location: 1),
        ]), startPoint: CGPoint(x: rect.minX, y: rect.minY), endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))

        // Light caught inside the glass: a cool highlight on the upper left, warm colour low right.
        glass.drawLayer { l in
            l.blendMode = .plusLighter
            l.addFilter(.blur(radius: fs * 0.42))
            l.fill(FX.circle(CGPoint(x: rect.minX + lens.width * 0.2, y: rect.minY + lens.height * 0.24), fs * 0.52),
                   with: .color(white.alpha(0.17).color))
            l.fill(FX.circle(CGPoint(x: rect.maxX - lens.width * 0.18, y: rect.maxY - lens.height * 0.14), fs * 0.58),
                   with: .color(hl.alpha(0.24).color))
        }

        // 6. Refracted lyrics: text magnified about the glass centre.
        var lensed = glass
        lensed.translateBy(x: lens.cx, y: lens.cy)
        lensed.scaleBy(x: magnification, y: magnification)
        lensed.translateBy(x: -lens.cx, y: -lens.cy)
        drawText(&lensed, p, stage, t: t, env: env, cy: cy, lensed: true)

        // 7. The light that does the singing: a narrow beam at the leading letter of the word
        //    under the glass, fading just after the word ends.
        drawVoiceBeam(&glass, p, stage, t: t, env: env, cy: cy, lens: lens)

        // 8. Gloss and rim, drawn last so they sit on the front surface of the glass.
        glass.drawLayer { l in
            l.blendMode = .plusLighter
            l.addFilter(.blur(radius: fs * 0.045))
            let gloss = CGRect(x: rect.minX + lens.width * 0.16, y: rect.minY + lens.height * 0.135,
                               width: lens.width * 0.38, height: fs * 0.105)
            l.fill(Path(roundedRect: gloss, cornerRadius: fs * 0.052, style: .continuous),
                   with: .color(white.alpha(0.36).color))
            // A streak of light that runs along the top edge while the glass travels.
            let k = sin(.pi * clamp01(lens.travel))
            if k > 0.01 {
                let sx = rect.minX + lens.width * (0.1 + 0.8 * clamp01(lens.travel))
                let streak = CGRect(x: sx - fs * 0.3, y: rect.minY + lens.height * 0.13,
                                    width: fs * 0.6, height: fs * 0.09)
                l.fill(Path(roundedRect: streak, cornerRadius: fs * 0.045, style: .continuous),
                       with: .color(hl.mix(white, 0.45).alpha(0.62 * k).color))
            }
        }

        let rimW = max(1.0, fs * 0.03)
        let rimRect = rect.insetBy(dx: rimW * 0.5, dy: rimW * 0.5)
        glass.stroke(Path(roundedRect: rimRect, cornerRadius: max(1, radius - rimW * 0.5), style: .continuous),
                     with: .linearGradient(Gradient(stops: [
                        .init(color: white.alpha(0.94).color, location: 0),
                        .init(color: white.alpha(0.4).color, location: 0.34),
                        .init(color: hl.alpha(0.55).color, location: 0.68),
                        .init(color: white.alpha(0.74).color, location: 1),
                     ]), startPoint: CGPoint(x: rect.minX, y: rect.minY), endPoint: CGPoint(x: rect.maxX, y: rect.maxY)),
                     lineWidth: rimW)
        let bevel = max(1.8, fs * 0.065)
        let inner = rect.insetBy(dx: bevel, dy: bevel)
        if inner.width > 4, inner.height > 4 {
            glass.stroke(Path(roundedRect: inner, cornerRadius: max(1, radius - bevel), style: .continuous),
                         with: .linearGradient(Gradient(colors: [white.alpha(0.26).color, white.alpha(0.025).color,
                                                                 hl.alpha(0.26).color]),
                                               startPoint: CGPoint(x: rect.minX, y: rect.minY),
                                               endPoint: CGPoint(x: rect.maxX, y: rect.maxY)),
                         lineWidth: max(0.7, fs * 0.018))
        }
    }

    // MARK: Light

    private static func tint(_ env: StyleEnvironment) -> RGBA {
        let h = env.colors.highlight
        let mx = max(h.r, h.g, h.b), mn = min(h.r, h.g, h.b)
        let s = mx > 0 ? (mx - mn) / mx : 0
        if s < 0.1 { return RGBA(0.44, 0.68, 1) }
        var hue = 0.0
        let d = mx - mn
        if d > 0 {
            if mx == h.r { hue = (h.g - h.b) / d } else if mx == h.g { hue = (h.b - h.r) / d + 2 } else { hue = (h.r - h.g) / d + 4 }
            hue /= 6
            if hue < 0 { hue += 1 }
        }
        return RGBA.hsv(hue, min(max(s, 0.62), 0.9), 1)
    }

    private static func drawVoiceBeam(_ ctx: inout GraphicsContext, _ p: EffectLayout, _ stage: [OnStage], t: Double,
                                      env: StyleEnvironment, cy: Double, lens: Lens) {
        let fs = p.fontSize
        let hl = tint(env)
        let mag = magnification
        for s in stage {
            let rise = s.shift(p.lineHeight * 0.92)
            for (wi, w) in s.line.words.enumerated() where t >= w.start && t <= w.end + 1.0 {
                let age = t - w.start
                let tail = t - w.end
                let strength = Attack.light(age, tau: 0.03) * (tail <= 0 ? 1 : exp(-tail / 0.22)) * show(s)
                guard strength > 0.01 else { continue }
                let shape = p.shape(s.line, wi)
                let x0 = shape?.letters.first?.x0 ?? 0
                let x1 = shape?.letters.last?.x1 ?? w.width
                let rawX = p.W / 2 + w.x + x0 + (x1 - x0) * w.progress(at: t)
                let rawY = p.rowY(s.line, w.row, cy: cy) + rise
                let x = lens.cx + (rawX - lens.cx) * mag
                let y = lens.cy + (rawY - lens.cy) * mag
                let h = fs * 1.02 * mag
                ctx.drawLayer { l in
                    l.blendMode = .plusLighter
                    l.addFilter(.blur(radius: fs * 0.1))
                    let beam = CGRect(x: x - fs * 0.07, y: y - h / 2, width: fs * 0.14, height: h)
                    l.fill(Path(roundedRect: beam, cornerRadius: fs * 0.07, style: .continuous),
                           with: .color(hl.alpha(0.7 * strength).color))
                    let core = CGRect(x: x - fs * 0.028, y: y - h * 0.45, width: fs * 0.056, height: h * 0.9)
                    l.fill(Path(roundedRect: core, cornerRadius: fs * 0.028, style: .continuous),
                           with: .color(RGBA(1, 1, 1).alpha(0.85 * strength).color))
                }
            }
        }
    }

    // MARK: Text

    private static func drawText(_ ctx: inout GraphicsContext, _ p: EffectLayout, _ stage: [OnStage], t: Double,
                                 env: StyleEnvironment, cy: Double, lensed: Bool) {
        let fs = p.fontSize
        let white = RGBA(1, 1, 1)
        let hl = tint(env)
        let unlit = env.colors.secondary.mix(env.colors.text, 0.12).alpha(0.95)
        let lit = env.colors.text.mix(white, 0.1)
        for s in stage {
            let a = show(s)
            guard a > 0.002 else { continue }
            let rise = s.shift(p.lineHeight * 0.92)
            for (wi, w) in s.line.words.enumerated() {
                guard let shape = p.shape(s.line, wi) else { continue }
                var o = p.origin(s.line, w, cx: p.W / 2, cy: cy)
                o.y += rise
                let dur = max(w.end - w.start, 0.1)
                let span = max(shape.letters.last?.x1 ?? w.width, 1)

                // Freshly sung letters bloom in the album colour inside the glass.
                if lensed, t >= w.start, t <= w.end + 0.9 {
                    var fresh = Path()
                    for letter in shape.letters {
                        let at = w.start + clamp01(letter.x0 / span) * dur * 0.96
                        if Attack.light(t - at, tau: 0.028) > 0.04 {
                            fresh.addPath(letter.path.offsetBy(dx: o.x, dy: o.y))
                        }
                    }
                    if !fresh.isEmpty {
                        let age = t - w.start
                        let k = Attack.light(age, tau: 0.03) * (0.35 + 0.65 * exp(-max(age, 0) / 0.45))
                        ctx.drawLayer { l in
                            l.blendMode = .plusLighter
                            l.addFilter(.blur(radius: fs * 0.2))
                            l.fill(fresh, with: .color(hl.mix(white, 0.2).alpha(0.46 * k).color))
                        }
                    }
                }

                // Letters light one by one in step with the voice.
                for letter in shape.letters {
                    let at = w.start + clamp01(letter.x0 / span) * dur * 0.96
                    let l = Attack.light(t - at, tau: 0.028)
                    let path = letter.path.offsetBy(dx: o.x, dy: o.y)
                    ctx.fill(path, with: .color(unlit.mix(lit, l).alpha(a).color))
                }
            }
        }
    }
}
