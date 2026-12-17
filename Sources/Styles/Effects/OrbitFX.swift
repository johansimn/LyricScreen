import SwiftUI

// MARK: - Orbit

/// A cinematic orrery seen from above the orbital plane, in true perspective.
///
/// The song's words are worlds travelling a tilted ring, in order: the sung word turns to the front
/// (nearest, largest, crisp) exactly on its start time, the words just sung recede to the left and
/// round the back with depth-of-field, and the next ones wait on the right. Each letter lights in
/// step with the voice. A living star, glittering dust, moons, planet shadows and light trails give
/// the scene depth; the camera tilts and banks gently so the ring feels like a physical object.
enum OrbitFX {
    static let options = EffectBuilder.Options(baseSize: 46, wrap: 50)

    /// Angle between neighbouring words on the orbit, and how many words either side stay visible.
    static let step = 2 * Double.pi / 7
    static let window = 3.15
    /// Line visibility: in before the line starts, out after it ends.
    static let gateIn = (from: 1.2, to: 0.35)
    static let gateOut = 0.6
    /// How long a sung word's bloom lingers after its end.
    static let glowOut = 0.45
    static let pulseLife = 0.75

    /// Duration of the turn that brings a word to the front: it ends exactly at the word's start.
    @inline(__always) static func turn(_ prevStart: Double?, _ start: Double) -> Double {
        guard let prevStart else { return 0.5 }
        return min(max((start - prevStart) * 0.6, 0.12), 0.45)
    }

    static func spans(_ d: EffectLayoutDraft) -> [EffectSpan] {
        // Keep the camera, dust and rings alive for the whole line so the scene never freezes
        // between words, then sleep through instrumental gaps.
        d.lines.map { l in
            let end = max(l.end, l.lastWordEnd + glowOut)
            return EffectSpan(from: l.start - gateIn.from - 0.02, to: end + gateOut + 0.04, fps: 120)
        }
    }

    static func gate(_ l: ELine, _ t: Double) -> Double {
        smoothstep(l.start - gateIn.from, l.start - gateIn.to, t)
            * (1 - smoothstep(l.end, l.end + gateOut, t))
    }

    struct Item {
        let z: Double
        let th: Double
        let pt: CGPoint
        let f: Double
        let line: ELine
        let k: Int
        let w: EWord
        let vis: Double
        let current: Bool
    }

    // MARK: Drawing

    static func draw(_ p: EffectLayout, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let u = p.unit, fs = p.fontSize
        let top = Double(env.topInset)
        let availH = p.H - top
        let full = env.surface == .fullScreen
        let reduce = env.reduceMotion
        let detail = reduce ? 0.55 : (env.lowPower ? 0.72 : 1.0)

        // Camera: a tilted orbital plane with a slow, damped bank. Every position goes through
        // this one projection, so planets, rings, shadows and dust stay locked together.
        let D = 3.25
        let a = p.W * 0.325
        let baseSinE = min(0.42, 0.30 * availH / (a * 1.4))
        let tiltWave = reduce ? 0 : sin(t * 0.25) * 0.028 + sin(t * 0.61) * 0.008
        let sinE = min(0.47, max(0.16, baseSinE + tiltWave))
        let cosE = (1 - sinE * sinE).squareRoot()
        let roll = reduce ? 0 : sin(t * 0.19) * 0.042 + sin(t * 0.47) * 0.011
        let drift = reduce ? 0 : sin(t * 0.16) * p.W * 0.012
        let cx = p.W / 2 + drift
        let cy = top + availH * 0.52
        let cosR = cos(roll), sinR = sin(roll)
        let fFront = D / (D - cosE), fBack = D / (D + cosE)

        func projectR(_ radius: Double, _ th: Double) -> (CGPoint, Double) {
            let f = D / (D - sin(th) * cosE)
            let lx = radius * f * cos(th)
            let ly = radius * f * sin(th) * sinE
            return (CGPoint(x: cx + lx * cosR - ly * sinR, y: cy + lx * sinR + ly * cosR), f)
        }
        func project(_ th: Double) -> (CGPoint, Double) { projectR(a, th) }

        let pal = Palette(env)
        let R = max(2.8, min(34 * u, a * sinE * 0.23))

        // Background: deep space, album-tinted nebula and a twinkling three-layer star field.
        drawNebula(p, env: env, pal: pal, ctx: &ctx, detail: detail)
        drawStars(p, env: env, sunC: CGPoint(x: cx, y: cy), R: R, t: t, detail: detail,
                  ctx: &ctx, strength: full ? 1 : 0.72)

        let lines = p.lines
        guard !lines.isEmpty else { return }
        let iL = p.line(at: t)
        let centre = max(iL, 0)

        // Global word order + cumulative counts, so lines flow into one continuous carousel.
        var base = [Int](repeating: 0, count: lines.count)
        var total = 0
        for j in lines.indices {
            base[j] = total
            total += lines[j].words.count
        }
        func prevStart(_ j: Int, _ k: Int) -> Double? {
            if k > 0 { return lines[j].words[k - 1].start }
            var jj = j - 1
            while jj >= 0 {
                if let w = lines[jj].words.last { return w.start }
                jj -= 1
            }
            return nil
        }

        // Where the carousel is: the global index of the word at the front (fractional while
        // turning). All words before the visible window are fully passed; the next word's turn
        // starts before its onset and lands exactly on it.
        let jStart = max(0, centre - 1)
        let jEnd = min(lines.count - 1, centre + 2)
        var pos = -1 + Double(base[jStart])
        for j in jStart...jEnd {
            for (k, w) in lines[j].words.enumerated() {
                let T = turn(prevStart(j, k), w.start)
                pos += Ease.inOutCubic((t - (w.start - T)) / T)
            }
        }

        let jLo = max(0, centre - 2), jHi = min(lines.count - 1, centre + 2)
        var items: [Item] = []
        var ringA = 0.0
        var pulse = 0.0
        for j in jLo...jHi {
            let l = lines[j]
            let lg = gate(l, t)
            if abs(j - centre) <= 1 { ringA = max(ringA, lg) }
            for (k, w) in l.words.enumerated() {
                let age = t - w.start
                if age > 0, age < pulseLife {
                    pulse += Attack.light(age, tau: 0.04) * (1 - smoothstep(0.05, pulseLife, age))
                }
                guard lg > 0.002 else { continue }
                let d = Double(base[j] + k) - pos
                let vis = lg * (1 - smoothstep(window - 1, window, abs(d)))
                guard vis > 0.002 else { continue }
                let th = .pi / 2 - d * step
                let (pt, f) = project(th)
                items.append(Item(z: sin(th), th: th, pt: pt, f: f, line: l, k: k, w: w,
                                  vis: vis, current: j == iL || (age >= 0 && t < w.end + glowOut)))
            }
        }
        pulse = min(pulse, 1.5)

        // Decorative outer guide ring and inner orrery track: they add depth without competing
        // with the words. They tilt and bank with the main orbit.
        let outerA = ringA * 0.42
        let innerA = ringA * 0.26
        func drawGuideRing(_ radius: Double, alpha: Double, widthScale: Double) {
            guard alpha > 0.002 else { return }
            let w = max(0.35, 0.42 * u) * widthScale
            ctx.fill(ribbon(from: .pi, to: 2 * .pi, n: 56, project: { projectR(radius, $0) }, width: { w * $0 }),
                     with: .color(pal.dust.alpha(0.12 * alpha).color))
            ctx.fill(ribbon(from: 0, to: .pi, n: 56, project: { projectR(radius, $0) }, width: { w * $0 }),
                     with: .color(pal.dust.alpha(0.20 * alpha).color))
        }

        let ringW = max(0.55, 0.72 * u)
        let backY = cy - a * fBack * sinE, frontY = cy + a * fFront * sinE
        func ringShading(_ alpha: Double) -> GraphicsContext.Shading {
            .linearGradient(Gradient(colors: [
                pal.ring.alpha(0.06 * alpha).color,
                pal.ring.alpha(0.17 * alpha).color,
                pal.ring.alpha(0.46 * alpha).color,
            ]), startPoint: CGPoint(x: cx, y: backY), endPoint: CGPoint(x: cx, y: frontY))
        }

        drawGuideRing(a * 1.18, alpha: outerA, widthScale: 0.9)
        drawGuideRing(a * 0.62, alpha: innerA, widthScale: 0.75)

        // Far half of the ring, dusty haze and far worlds.
        if ringA > 0.002 {
            ctx.fill(ribbon(from: .pi, to: 2 * .pi, n: 64, project: project, width: { ringW * $0 }),
                     with: ringShading(ringA))
            drawOrbitDust(p, project: project, pal: pal, ringA: ringA, t: t, detail: detail, ctx: &ctx)
        }

        let sorted = items.sorted { $0.z < $1.z }
        var glows: [(Path, Double)] = []

        func drawItem(_ it: Item) {
            let near = clamp01((it.f - fBack) / (fFront - fBack))
            // Depth of field: distant worlds and labels soften; the front word stays razor sharp.
            let blur = (!reduce && near < 0.4)
                ? fs * 0.055 * pow(1 - near / 0.4, 1.25)
                : 0
            if blur > 0.25 {
                ctx.drawLayer { l in
                    l.addFilter(.blur(radius: blur))
                    drawWorld(it, p: p, pal: pal, sinE: sinE, cosE: cosE, t: t, project: project,
                              projectR: { projectR(a, $0) }, info: LabelGeometry(fs: fs, fFront: fFront, fBack: fBack),
                              detail: detail, ctx: &l, glows: &glows)
                }
            } else {
                drawWorld(it, p: p, pal: pal, sinE: sinE, cosE: cosE, t: t, project: project,
                          projectR: { projectR(a, $0) }, info: LabelGeometry(fs: fs, fFront: fFront, fBack: fBack),
                          detail: detail, ctx: &ctx, glows: &glows)
            }
        }

        for it in sorted where it.z < 0 { drawItem(it) }

        // The star sits in the middle of the orrery, behind the near half of the ring.
        drawSun(CGPoint(x: cx, y: cy), R: R, pal: pal, pulse: pulse, t: t, seed: p.seed,
                reduce: reduce, ctx: &ctx)

        // Near half of the ring, then the near worlds so planets visibly cross in front of it.
        if ringA > 0.002 {
            ctx.fill(ribbon(from: 0, to: .pi, n: 64, project: project, width: { ringW * $0 }),
                     with: ringShading(ringA))
            drawOrbitDust(p, project: project, pal: pal, ringA: ringA * 0.8, t: t, detail: detail, ctx: &ctx)
        }
        for it in sorted where it.z >= 0 { drawItem(it) }

        // Foreground bokeh makes the empty corners feel like a real lens, not a flat canvas.
        drawForegroundDust(p, pal: pal, t: t, detail: detail, reduce: reduce, ctx: &ctx)

        // Bloom on the letters being sung (one additive layer).
        if !glows.isEmpty {
            ctx.drawLayer { l in
                l.blendMode = .plusLighter
                l.addFilter(.blur(radius: fs * 0.24))
                for (path, g) in glows { l.fill(path, with: .color(pal.bloom.alpha(0.58 * g).color)) }
            }
        }
    }

    // MARK: - Palette

    struct Palette {
        let sun: RGBA, sunCore: RGBA, sunLimb: RGBA, corona: RGBA, bloom: RGBA
        let ring: RGBA, lit: RGBA, unlit: RGBA, dust: RGBA, accent: RGBA
        let hue: Double, sat: Double
        init(_ env: StyleEnvironment) {
            let h = env.colors.highlight
            let (hh, ss, _) = hsv(h)
            let star = ss < 0.1 ? RGBA(1, 0.80, 0.55) : RGBA.hsv(hh, min(max(ss, 0.55), 0.85), 1)
            hue = ss < 0.1 ? 0.09 : hh
            sat = ss
            sun = star
            sunCore = star.mix(RGBA(1, 1, 1), 0.82)
            sunLimb = RGBA.hsv(ss < 0.1 ? 0.06 : hh,
                               min(1, min(max(ss, 0.55), 0.85) * 1.12), 0.76)
            corona = star.mix(RGBA(1, 1, 1), 0.22)
            bloom = star.mix(RGBA(1, 1, 1), 0.35)
            ring = env.colors.text.mix(star, 0.28)
            lit = env.colors.text
            unlit = env.colors.secondary
            accent = env.colors.highlight.mix(RGBA(0.75, 0.88, 1), 0.35)
            dust = (env.albumBackground?.light ?? env.colors.highlight).mix(star, 0.35)
        }
    }

    static func hsv(_ c: RGBA) -> (Double, Double, Double) {
        let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b), d = mx - mn
        var h = 0.0
        if d > 0 {
            if mx == c.r { h = (c.g - c.b) / d } else if mx == c.g { h = (c.b - c.r) / d + 2 } else { h = (c.r - c.g) / d + 4 }
            h /= 6; if h < 0 { h += 1 }
        }
        return (h, mx == 0 ? 0 : d / mx, mx)
    }

    // MARK: - Geometry helpers

    /// A band along the projected orbit between two angles, `width(f)` wide at perspective factor f.
    static func ribbon(from th0: Double, to th1: Double, n: Int, project: (Double) -> (CGPoint, Double),
                       width: (Double) -> Double) -> Path {
        var outer: [CGPoint] = [], inner: [CGPoint] = []
        outer.reserveCapacity(n + 1); inner.reserveCapacity(n + 1)
        let eps = 0.002
        for i in 0...n {
            let th = th0 + (th1 - th0) * Double(i) / Double(n)
            let (pt, f) = project(th)
            let (pa, _) = project(th - eps), (pb, _) = project(th + eps)
            var nx = -(pb.y - pa.y), ny = pb.x - pa.x
            let len = max((nx * nx + ny * ny).squareRoot(), 1e-9)
            nx /= len; ny /= len
            let hw = width(f) / 2
            outer.append(CGPoint(x: pt.x + nx * hw, y: pt.y + ny * hw))
            inner.append(CGPoint(x: pt.x - nx * hw, y: pt.y - ny * hw))
        }
        var path = Path()
        guard let first = outer.first else { return path }
        path.move(to: first)
        for q in outer.dropFirst() { path.addLine(to: q) }
        for q in inner.reversed() { path.addLine(to: q) }
        path.closeSubpath()
        return path
    }

    struct LabelGeometry { let fs: Double; let fFront: Double; let fBack: Double }

    static func hash01(_ a: Int, _ b: Int, _ c: Int, _ seed: UInt64) -> Double {
        hash3(a, b, c, seed).0
    }

    // MARK: - Planet and label

    static func albedo(_ pal: Palette, _ a: Double, _ b: Double) -> RGBA {
        let comp = b < 0.22
        let h = (pal.hue + (comp ? 0.5 + (a - 0.5) * 0.1 : (a - 0.5) * 0.18) + 2).truncatingRemainder(dividingBy: 1)
        let s = pal.sat < 0.1 ? 0.06 + 0.06 * b : 0.2 + 0.28 * b
        return RGBA.hsv(h, s, 0.72 + 0.24 * a)
    }

    static func drawWorld(_ it: Item, p: EffectLayout, pal: Palette, sinE: Double, cosE: Double, t: Double,
                          project: (Double) -> (CGPoint, Double), projectR: @escaping (Double) -> (CGPoint, Double),
                          info: LabelGeometry, detail: Double, ctx: inout GraphicsContext,
                          glows: inout [(Path, Double)]) {
        let fs = info.fs, u = p.unit
        let near = clamp01((it.f - info.fBack) / (info.fFront - info.fBack))
        let (h1, h2, h3) = hash3(it.line.index, it.k, 31, p.seed)
        let pr = max(1.25, fs * 0.135 * it.f * (0.8 + 0.45 * h1))
        let body = albedo(pal, h2, h3)
        let pt = it.pt
        let vis = it.vis
        let ringW = max(0.55, 0.72 * u)

        // Orbit light trail: the last stretch of the ring glows behind the world.
        let tailAngle = it.th - (near > 0.55 ? 0.72 : 0.52)
        let (tail, _) = project(tailAngle)
        let trailPath = ribbon(from: tailAngle, to: it.th, n: 14, project: project,
                               width: { ringW * 1.85 * $0 })
        let trailColor = body.mix(RGBA(1, 1, 1), 0.55)
        ctx.fill(trailPath, with: .linearGradient(
            Gradient(colors: [trailColor.alpha(0).color, trailColor.alpha(0.62 * vis * (0.35 + 0.65 * near)).color]),
            startPoint: tail, endPoint: pt))
        if near > 0.45, detail > 0.6 {
            ctx.drawLayer { l in
                l.blendMode = .plusLighter
                l.addFilter(.blur(radius: max(0.8, pr * 0.24)))
                l.fill(trailPath, with: .linearGradient(
                    Gradient(colors: [trailColor.alpha(0).color, trailColor.alpha(0.22 * vis * near).color]),
                    startPoint: tail, endPoint: pt))
            }
        }

        // A soft shadow on the ring under near worlds gives the orbit physical depth.
        if near > 0.3, detail > 0.55 {
            let sw = pr * 3.4, sh = max(1.0, pr * 0.62)
            let sr = CGRect(x: pt.x - sw / 2, y: pt.y - sh / 2, width: sw, height: sh)
            ctx.fill(Path(ellipseIn: sr), with: .radialGradient(
                Gradient(colors: [RGBA(0, 0, 0, 0.42 * vis * near).color, RGBA(0, 0, 0, 0).color]),
                center: pt, startRadius: 0, endRadius: max(sw, sh) / 2))
        }

        // A small moon circles a few near worlds. Its far pass is painted behind the planet;
        // the near pass is painted after the planet's ring below.
        let moonActive = near > 0.35 && pr > 4.5 && h2 > 0.48 && detail > 0.55
        let moonPhase = t * (0.55 + 0.45 * h1) + h3 * 6.283
        let moonRadius = pr * (1.9 + 0.35 * h2)
        let moonPt = CGPoint(x: pt.x + cos(moonPhase) * moonRadius,
                             y: pt.y + sin(moonPhase) * moonRadius * max(0.28, sinE * 1.2) - pr * 0.25)
        let moonR = max(0.65, pr * 0.17)
        func drawMoon() {
            ctx.fill(FX.circle(moonPt, moonR),
                     with: .color(body.mix(RGBA(1, 1, 1), 0.55).alpha(0.86 * vis).color))
            ctx.fill(FX.circle(CGPoint(x: moonPt.x - moonR * 0.25, y: moonPt.y - moonR * 0.3), moonR * 0.45),
                     with: .color(RGBA(1, 1, 1, 0.42 * vis).color))
        }
        if moonActive, sin(moonPhase) < 0 { drawMoon() }

        // Orbit body: world shadow, lit surface, atmosphere and specular highlight.
        let Lx = -cos(it.th), Ly = sin(it.th) * sinE, Lz = -sin(it.th) * cosE
        let dx = Lx, dy = -Ly
        let dl = (dx * dx + dy * dy).squareRoot()
        let c = Lz
        let circle = FX.circle(pt, pr)
        ctx.fill(circle, with: .color(RGBA(body.r * 0.055 + 0.012, body.g * 0.055 + 0.018,
                                          body.b * 0.055 + 0.032, vis).color))
        ctx.stroke(circle, with: .color(body.mix(RGBA(1, 1, 1), 0.15).alpha(0.16 * vis).color),
                   lineWidth: max(0.4, pr * 0.06))

        if dl > 1e-3 {
            let ux = dx / dl, uy = dy / dl, vx = -uy, vy = ux
            var lit = Path()
            let n = pr > 6 ? 20 : 12
            for i in 0...n {
                let al = -Double.pi / 2 + Double.pi * Double(i) / Double(n)
                let q = CGPoint(x: pt.x + pr * (cos(al) * ux + sin(al) * vx),
                                y: pt.y + pr * (cos(al) * uy + sin(al) * vy))
                if i == 0 { lit.move(to: q) } else { lit.addLine(to: q) }
            }
            for i in 0...n {
                let be = Double.pi / 2 - Double.pi * Double(i) / Double(n)
                lit.addLine(to: CGPoint(x: pt.x + pr * (-c * cos(be) * ux + sin(be) * vx),
                                        y: pt.y + pr * (-c * cos(be) * uy + sin(be) * vy)))
            }
            lit.closeSubpath()
            let sub = CGPoint(x: pt.x + pr * dx, y: pt.y + pr * dy)
            ctx.fill(lit, with: .radialGradient(Gradient(stops: [
                .init(color: body.mix(RGBA(1, 1, 1), 0.24).alpha(vis).color, location: 0),
                .init(color: body.alpha(vis).color, location: 0.30),
                .init(color: body.mix(RGBA(0, 0, 0), 0.42).alpha(vis).color, location: 0.68),
                .init(color: body.mix(RGBA(0, 0, 0), 0.84).alpha(vis).color, location: 1),
            ]), center: sub, startRadius: 0, endRadius: pr * 2))

            // Cloud bands / surface texture for worlds large enough to show it.
            if pr > 5.5, detail > 0.6 {
                for band in 0..<3 {
                    let off = (Double(band) - 1) * pr * 0.28 + pr * 0.06 * sin(it.th * 2 + Double(band))
                    let bandRect = CGRect(x: pt.x - pr * 0.85, y: pt.y + off - pr * 0.11,
                                          width: pr * 1.7, height: pr * 0.22)
                    let bandPath = Path(ellipseIn: bandRect)
                    let cloud = body.mix(RGBA(1, 1, 1), band == 1 ? 0.38 : 0.20)
                    ctx.fill(bandPath, with: .color(cloud.alpha((0.12 + 0.05 * Double(band)) * vis).color))
                }
            }

            // Atmosphere: a thin rim on the lit limb; backlit worlds scatter light all round.
            if pr > 1.8 {
                let atm = body.mix(RGBA(0.75, 0.88, 1), 0.35).mix(RGBA(1, 1, 1), 0.3)
                let lw = max(0.5, pr * 0.15)
                ctx.stroke(FX.circle(pt, pr - lw * 0.4), with: .linearGradient(
                    Gradient(colors: [atm.alpha(0.92 * vis).color, atm.alpha(0).color]),
                    startPoint: CGPoint(x: pt.x + ux * pr, y: pt.y + uy * pr),
                    endPoint: CGPoint(x: pt.x - ux * pr * 0.1, y: pt.y - uy * pr * 0.1)),
                    lineWidth: lw)
                let back = clamp01((-c - 0.35) / 0.65)
                if back > 0.01 {
                    ctx.stroke(FX.circle(pt, pr + lw * 0.25),
                               with: .color(atm.alpha(0.34 * back * back * vis).color), lineWidth: lw * 0.8)
                }
            }

            // Specular: where the half vector meets the sphere.
            let hx = Lx, hy = Ly, hz = Lz + 1
            let hl = max((hx * hx + hy * hy + hz * hz).squareRoot(), 1e-6)
            let spec = pow((1 + c) / 2, 1.5)
            if pr > 3, spec > 0.02 {
                let sp = CGPoint(x: pt.x + pr * 0.8 * hx / hl, y: pt.y - pr * 0.8 * hy / hl)
                let sr = max(0.8, pr * 0.25)
                ctx.fill(FX.circle(sp, sr), with: .radialGradient(
                    Gradient(colors: [RGBA(1, 1, 1, 0.68 * spec * vis).color, RGBA(1, 1, 1, 0).color]),
                    center: sp, startRadius: 0, endRadius: sr))
            }
        } else if c > 0 {
            ctx.fill(circle, with: .color(body.alpha(vis).color))
        }

        // A few worlds get a thin tilted ring: a tiny Saturn that sells the orrery scale.
        if h3 > 0.72, near > 0.28, pr > 4.2, detail > 0.55 {
            let tilt = -0.42 + h1 * 0.84
            let ringRect = CGRect(x: pt.x - pr * 1.9, y: pt.y - pr * 0.62, width: pr * 3.8, height: pr * 1.24)
            let ringPath = Path(ellipseIn: ringRect).applying(
                CGAffineTransform(translationX: pt.x, y: pt.y).rotated(by: tilt)
                    .translatedBy(x: -pt.x, y: -pt.y))
            let rc = body.mix(RGBA(1, 1, 1), 0.45)
            var l = ctx
            l.blendMode = .plusLighter
            l.stroke(ringPath, with: .color(rc.alpha(0.48 * vis).color), lineWidth: max(0.5, pr * 0.12))
            l.stroke(Path(ellipseIn: ringRect.insetBy(dx: pr * 0.24, dy: pr * 0.16)).applying(
                CGAffineTransform(translationX: pt.x, y: pt.y).rotated(by: tilt)
                    .translatedBy(x: -pt.x, y: -pt.y)),
                with: .color(rc.alpha(0.24 * vis).color), lineWidth: max(0.35, pr * 0.07))
        }

        if moonActive, sin(moonPhase) >= 0 { drawMoon() }

        // The word label above its world: crisp, shielded from sun glare, and legible in front.
        guard let shape = p.shape(it.line, it.k) else { return }
        let w = it.w
        let visW = shape.letters.last?.x1 ?? w.width
        let sz = (0.50 + 0.62 * pow(near, 0.82)) * (it.current ? 1.12 : 0.94)
        let alpha = (0.14 + 0.86 * pow(near, 1.32)) * vis * (it.current ? 1.0 : 0.82)
        guard alpha > 0.015 else { return }
        let labelY = min(p.H - fs * 0.68, max(fs * 0.62, pt.y - pr - fs * sz * 0.68))
        let lc = CGPoint(x: pt.x, y: labelY)
        let T = CGAffineTransform(translationX: lc.x, y: lc.y)
            .scaledBy(x: sz, y: sz)
            .translatedBy(x: -visW / 2, y: 0)
        let age = t - w.start
        let dur = max(w.end - w.start, 0.1)
        let glow = Attack.light(age) * (1 - smoothstep(w.end, w.end + glowOut, t)) * vis
        // Subtle tether from world to word: reinforces the planet/label relationship.
        if near > 0.3 {
            var tether = Path()
            tether.move(to: CGPoint(x: pt.x, y: pt.y - pr - 2))
            tether.addLine(to: CGPoint(x: lc.x, y: lc.y + fs * sz * 0.42))
            ctx.stroke(tether, with: .linearGradient(
                Gradient(colors: [pal.lit.alpha(0.32 * vis * near).color, pal.lit.alpha(0).color]),
                startPoint: CGPoint(x: pt.x, y: pt.y), endPoint: CGPoint(x: lc.x, y: lc.y)),
                lineWidth: max(0.45, 0.6 * u))
        }
        // Soft seamless deep-space contrast falloff behind foreground labels so solar flare never washes out letters.
        if near > 0.45 {
            let srX = max(visW * sz * 1.05, fs * 2.2)
            let srY = fs * sz * 1.25
            var veil = ctx
            veil.translateBy(x: lc.x, y: lc.y)
            veil.scaleBy(x: srX, y: srY)
            veil.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)), with: .radialGradient(
                Gradient(stops: [
                    .init(color: RGBA(0.01, 0.01, 0.03, 0.34 * near * alpha).color, location: 0),
                    .init(color: RGBA(0.01, 0.01, 0.03, 0.14 * near * alpha).color, location: 0.45),
                    .init(color: RGBA(0.01, 0.01, 0.03, 0).color, location: 1),
                ]), center: .zero, startRadius: 0, endRadius: 1))
        }
        let shadowOffset = max(0.8, fs * 0.042 * sz)
        let shadowPath = shape.glyphs.applying(T).offsetBy(dx: 0, dy: shadowOffset)
        ctx.fill(shadowPath, with: .color(RGBA(0, 0, 0, 0.65 * alpha).color))
        if near > 0.55 {
            ctx.stroke(shape.glyphs.applying(T), with: .color(RGBA(0.01, 0.01, 0.03, 0.50 * alpha).color),
                       style: StrokeStyle(lineWidth: max(0.7, fs * 0.030 * sz), lineJoin: .round))
        }
        if age <= 0 {
            ctx.fill(shape.glyphs.applying(T), with: .color(pal.unlit.alpha(alpha).color))
        } else if t > w.end + 0.25 {
            let path = shape.glyphs.applying(T)
            ctx.fill(path, with: .color(pal.lit.alpha(alpha).color))
            if glow > 0.004 { glows.append((path, glow)) }
        } else {
            for letter in shape.letters {
                let onset = w.start + dur * 0.88 * (letter.x0 / max(visW, 1))
                let lv = Attack.light(t - onset, tau: 0.03)
                let path = letter.path.applying(T)
                ctx.fill(path, with: .color(pal.unlit.mix(pal.lit, lv).alpha(alpha).color))
                if lv * glow > 0.004 { glows.append((path, lv * glow)) }
            }
        }
    }

    /// Backwards-compatible wrapper (existing callers / tests may use the old name).
    static func drawPlanet(_ it: Item, p: EffectLayout, pal: Palette, sinE: Double, cosE: Double, t: Double,
                           project: @escaping (Double) -> (CGPoint, Double), info: LabelGeometry,
                           ctx: inout GraphicsContext, glows: inout [(Path, Double)]) {
        drawWorld(it, p: p, pal: pal, sinE: sinE, cosE: cosE, t: t, project: project,
                  projectR: { project($0) }, info: info, detail: 1, ctx: &ctx, glows: &glows)
    }

    // MARK: - Sun

    static func drawSun(_ c: CGPoint, R: Double, pal: Palette, pulse: Double, t: Double, seed: UInt64,
                        reduce: Bool, ctx: inout GraphicsContext) {
        let live = 1 + 0.16 * min(max(pulse, 0), 1.4)
        let core = pal.sunCore
        let warm = pal.sun
        let limb = pal.sunLimb
        var additive = ctx
        additive.blendMode = .plusLighter

        // Broad atmospheric halo: a smooth radial falloff that reaches zero before its edge.
        let haloR = R * 9.0
        let edgeFall = pow(R / haloR, 2.4)
        var haloStops: [Gradient.Stop] = []
        for i in 0...20 {
            let x = Double(i) / 20
            let q = max(R / max(x * haloR, R), R / haloR)
            let f = max(0, (pow(q, 2.4) - edgeFall) / max(1 - edgeFall, 1e-5))
            haloStops.append(.init(color: warm.alpha(0.20 * live * f).color, location: x))
        }
        additive.fill(FX.circle(c, haloR), with: .radialGradient(Gradient(stops: haloStops),
                                                                 center: c, startRadius: 0, endRadius: haloR))

        // Tight inner bloom hugging the limb.
        let bloomR = R * 3.2
        additive.fill(FX.circle(c, bloomR), with: .radialGradient(Gradient(stops: [
            .init(color: core.alpha(0.52 * live).color, location: 0),
            .init(color: warm.alpha(0.30 * live).color, location: 0.34),
            .init(color: warm.alpha(0.09 * live).color, location: 0.68),
            .init(color: warm.alpha(0).color, location: 1),
        ]), center: c, startRadius: 0, endRadius: bloomR))

        // Solar wisps: soft, short filaments lifting off the limb, never hard rings.
        if !reduce, R > 6 {
            additive.drawLayer { l in
                l.blendMode = .plusLighter
                l.addFilter(.blur(radius: max(0.8, R * 0.22)))
                for i in 0..<4 {
                    let (a, b, s) = hash3(i, 19, 7, seed)
                    let start = t * (0.08 + 0.05 * a) + b * 6.283
                    let span = 0.5 + 0.5 * s
                    var arc = Path()
                    arc.addArc(center: c, radius: R * (1.05 + 0.07 * b), startAngle: .radians(start),
                               endAngle: .radians(start + span), clockwise: false)
                    let col = pal.corona.mix(limb, 0.35).alpha(0.20 + 0.10 * min(max(pulse, 0), 1.4))
                    l.stroke(arc, with: .color(col.color),
                             style: StrokeStyle(lineWidth: max(0.8, R * 0.07), lineCap: .round))
                }
            }
        }

        // Controlled tapered rays. Each fades to nothing at its tip; there is no anamorphic bar.
        if !reduce, R > 5 {
            let rayCount = 10
            for i in 0..<rayCount {
                let (a, b, c3) = hash3(i, 5, 29, seed)
                let angle = Double(i) / Double(rayCount) * 2 * .pi + t * 0.028 + (a - 0.5) * 0.24
                let long = i % 2 == 0
                let length = R * ((long ? 4.2 : 2.6) + (b - 0.5) * 1.1 + 0.45 * min(max(pulse, 0), 1.4))
                let base = R * 1.04
                let spread = 0.035 + 0.02 * c3
                func polar(_ r: Double, _ da: Double) -> CGPoint {
                    CGPoint(x: c.x + cos(angle + da) * r, y: c.y + sin(angle + da) * r)
                }
                var ray = Path()
                ray.move(to: polar(base, -spread))
                ray.addQuadCurve(to: polar(length, 0), control: polar(base + (length - base) * 0.42, -spread * 0.55))
                ray.addQuadCurve(to: polar(base, spread), control: polar(base + (length - base) * 0.42, spread * 0.55))
                ray.closeSubpath()
                let rayAlpha = (0.16 + 0.07 * min(max(pulse, 0), 1.4)) * (long ? 1.0 : 0.72)
                additive.fill(ray, with: .linearGradient(
                    Gradient(colors: [core.alpha(rayAlpha).color, warm.alpha(0).color]),
                    startPoint: c, endPoint: polar(length, 0)))
            }
        }

        // Photosphere: a soft limb that melts into the corona instead of a cut-out white disc.
        let discR = R * 1.07
        let discStops: [(Double, RGBA)] = [
            (0.00, core),
            (0.22, core.mix(warm, 0.35)),
            (0.46, warm.mix(limb, 0.20)),
            (0.72, warm.mix(limb, 0.62)),
            (0.86, limb),
            (0.93, limb.alpha(0.65)),
            (1.00, limb.alpha(0)),
        ]
        let disc = discStops.map { Gradient.Stop(color: $0.1.color, location: $0.0) }
        ctx.fill(FX.circle(c, discR), with: .radialGradient(Gradient(stops: disc),
                                                             center: c, startRadius: 0, endRadius: discR))

        // Granulation: a faint hint of cells, kept inside the limb so the edge stays clean.
        if R >= 8 {
            var cells = Path()
            let n = min(110, Int(R * R * 0.10))
            for i in 0..<n {
                let (a, b, s) = hash3(i, 3, 17, seed)
                let rr = 0.82 * sqrt(a), ang = b * 2 * .pi
                let mu = (1 - rr * rr).squareRoot()
                let size = R * 0.06 * (0.6 + 0.8 * s)
                let px = c.x + R * rr * cos(ang), py = c.y + R * rr * sin(ang)
                let rot = CGAffineTransform(translationX: px, y: py).rotated(by: ang)
                    .scaledBy(x: max(mu, 0.3), y: 1)
                cells.addEllipse(in: CGRect(x: -size, y: -size, width: size * 2, height: size * 2), transform: rot)
            }
            ctx.fill(cells, with: .color(limb.mix(RGBA(0, 0, 0), 0.15).alpha(0.09).color))
        }

        // Warm inner light, kept gentle so the centre stays luminous rather than clipped white.
        additive.fill(FX.circle(c, R * 0.72), with: .radialGradient(Gradient(stops: [
            .init(color: core.alpha(0.26 * live).color, location: 0),
            .init(color: core.alpha(0).color, location: 1),
        ]), center: c, startRadius: 0, endRadius: R * 0.72))
    }

    // MARK: - Space, stars and dust

    static func drawNebula(_ p: EffectLayout, env: StyleEnvironment, pal: Palette,
                           ctx: inout GraphicsContext, detail: Double) {
        let W = p.W, H = p.H
        let spots: [(Double, Double, RGBA, Double)] = [
            (0.18, 0.22, pal.dust, 0.18),
            (0.82, 0.28, pal.accent, 0.15),
            (0.50, 0.85, pal.sun, 0.10),
            (0.10, 0.78, pal.dust, 0.09),
        ]
        for (i, s) in spots.enumerated() where detail > 0.4 || i < 2 {
            let c = CGPoint(x: W * s.0 + sin(Double(i) * 2.1) * W * 0.03,
                            y: H * s.1 + cos(Double(i) * 1.7) * H * 0.02)
            let radius = max(W, H) * (0.42 + 0.12 * Double(i % 2))
            let a = s.3 * detail
            ctx.fill(FX.circle(c, radius), with: .radialGradient(Gradient(stops: [
                .init(color: s.2.alpha(a).color, location: 0),
                .init(color: s.2.alpha(a * 0.42).color, location: 0.42),
                .init(color: s.2.alpha(0).color, location: 1),
            ]), center: c, startRadius: 0, endRadius: radius))
        }
        // Soft nebula cloud strokes, like intergalactic dust lanes.
        if detail > 0.6 {
            ctx.drawLayer { l in
                l.blendMode = .plusLighter
                l.addFilter(.blur(radius: max(8, min(W, H) * 0.035)))
                for i in 0..<3 {
                    let (a, b, c) = hash3(i, 23, 9, p.seed)
                    var lane = Path()
                    let y0 = H * (0.2 + 0.6 * a)
                    lane.move(to: CGPoint(x: -W * 0.1, y: y0))
                    lane.addCurve(to: CGPoint(x: W * 1.1, y: y0 + H * (b - 0.5) * 0.3),
                                  control1: CGPoint(x: W * 0.3, y: y0 - H * (0.1 + 0.15 * c)),
                                  control2: CGPoint(x: W * 0.65, y: y0 + H * (0.08 + 0.12 * b)))
                    l.stroke(lane, with: .color(pal.dust.alpha(0.055 * detail).color),
                             style: StrokeStyle(lineWidth: max(2, 16 * (0.5 + c)), lineCap: .round))
                }
            }
        }
    }

    static func drawStars(_ p: EffectLayout, env: StyleEnvironment, sunC: CGPoint, R: Double, t: Double,
                          detail: Double, ctx: inout GraphicsContext, strength: Double) {
        let n = Int(Double(min(320, Int(p.W * p.H / 5200))) * detail)
        guard n > 4 else { return }
        var paths = [Path(), Path(), Path(), Path()]
        var glints: [(CGPoint, Double, Int)] = []
        let cx = p.W / 2
        let m = max(p.unit, 0.7)
        for i in 0..<n {
            let (a, b, c) = hash3(i, 7, 91, p.seed)
            let (d, e, f) = hash3(i, 8, 91, p.seed)
            let x = a * p.W, y = b * p.H
            let nx = (x - cx) / (p.W * 0.5), ny = (y - sunC.y) / (p.H * 0.5)
            let edge = 1 - smoothstep(0.5, 0.98, (nx * nx + ny * ny).squareRoot())
            let ds = ((x - sunC.x) * (x - sunC.x) + (y - sunC.y) * (y - sunC.y)).squareRoot()
            let fade = edge * smoothstep(R * 2.5, R * 6.5, ds)
            guard d < fade else { continue }
            let mag = c * c * c
            let twinkle = 0.55 + 0.45 * pow(max(0, sin(t * (0.35 + 0.75 * f) + a * 6.283 + b * 2.3)), 5)
            let k = mag > 0.42 ? 2 : mag > 0.1 ? 1 : 0
            let r = (0.38 + 0.55 * mag + 0.10 * e) * m
            let path = FX.circle(CGPoint(x: x, y: y), r * (0.72 + 0.28 * twinkle))
            paths[k].addPath(path)
            if mag > 0.52, twinkle > 0.52, detail > 0.5 { glints.append((CGPoint(x: x, y: y), r, k)) }
        }
        let tint = [RGBA(0.80, 0.86, 1), RGBA(0.92, 0.95, 1), RGBA(1, 0.97, 0.92)]
        let alpha = [0.20, 0.38, 0.72]
        for k in 0..<3 { ctx.fill(paths[k], with: .color(tint[k].alpha(alpha[k] * strength).color)) }
        if !glints.isEmpty {
            ctx.drawLayer { l in
                l.blendMode = .plusLighter
                for (pt, r, k) in glints {
                    let arm = max(1.5, r * 5.5)
                    var g = Path()
                    g.move(to: CGPoint(x: pt.x - arm, y: pt.y)); g.addLine(to: CGPoint(x: pt.x + arm, y: pt.y))
                    g.move(to: CGPoint(x: pt.x, y: pt.y - arm)); g.addLine(to: CGPoint(x: pt.x, y: pt.y + arm))
                    l.stroke(g, with: .color(tint[k].alpha(0.42 * strength).color),
                             style: StrokeStyle(lineWidth: max(0.45, r * 0.5), lineCap: .round))
                    l.fill(FX.circle(pt, r * 0.55), with: .color(RGBA(1, 1, 1, 0.55 * strength).color))
                }
            }
        }
    }

    static func drawOrbitDust(_ p: EffectLayout, project: (Double) -> (CGPoint, Double), pal: Palette,
                              ringA: Double, t: Double, detail: Double, ctx: inout GraphicsContext) {
        let count = Int(76 * detail)
        guard count > 4, ringA > 0.003 else { return }
        var motes = [Path(), Path()]
        for i in 0..<count {
            let (a, b, c) = hash3(i, 12, 47, p.seed)
            let th = a * 2 * .pi
            let (pt, f) = project(th)
            let alpha = ringA * (0.14 + 0.46 * c * c) * (0.5 + 0.5 * sin(t * (0.3 + c) + b * 6.283))
            guard alpha > 0.02 else { continue }
            let r = (0.45 + 1.1 * c * c) * max(p.unit, 0.65) * f
            let path = FX.circle(pt, r)
            motes[c > 0.62 ? 1 : 0].addPath(path)
            _ = alpha
        }
        ctx.fill(motes[0], with: .color(pal.dust.alpha(0.22 * ringA).color))
        ctx.fill(motes[1], with: .color(pal.lit.alpha(0.50 * ringA).color))
    }

    static func drawForegroundDust(_ p: EffectLayout, pal: Palette, t: Double, detail: Double,
                                   reduce: Bool, ctx: inout GraphicsContext) {
        guard detail > 0.56, !reduce else { return }
        let count = Int(14 * detail)
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            for i in 0..<count {
                let (a, b, c) = hash3(i, 31, 13, p.seed)
                let x = (a * p.W + t * (2 + 3 * b) * max(p.unit, 0.5)).truncatingRemainder(dividingBy: max(p.W, 1))
                let y = (b * p.H - t * (1.5 + 2.5 * c) * max(p.unit, 0.5)).truncatingRemainder(dividingBy: max(p.H, 1))
                let px = x < 0 ? x + p.W : x, py = y < 0 ? y + p.H : y
                let r = max(1.2, (2.2 + 4.5 * c * c) * max(p.unit, 0.8))
                let col = pal.dust.mix(pal.lit, a > 0.5 ? 0.45 : 0.15)
                l.fill(FX.circle(CGPoint(x: px, y: py), r), with: .radialGradient(
                    Gradient(colors: [col.alpha(0.16 * c).color, col.alpha(0).color]),
                    center: CGPoint(x: px, y: py), startRadius: 0, endRadius: r))
            }
        }
    }
}
