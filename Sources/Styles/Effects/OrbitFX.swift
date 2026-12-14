import SwiftUI

// MARK: - Orbit

/// A small solar system seen from slightly above the orbital plane, in true perspective.
///
/// The song's words are planets travelling one orbit, in order, like a carousel: the word being sung
/// sits at the front (nearest, largest), the words just sung recede to the left and round the back,
/// the next ones wait on the right. Each word arrives at the front exactly on its start time (the
/// turn eases in and lands at rest on that frame) and stays there while it is sung; its letters
/// light one after another in step with the voice. Lines don't swap: the orbit just keeps turning,
/// so a change of line never hides or delays a word.
///
/// The assets are built like a space visualisation rather than a filter: a limb-darkened sun with a
/// hint of granulation and an inverse-square corona; planets lit by that sun from where they really
/// are (crescents in front, gibbous behind, with terminator, night side, atmospheric rim and a small
/// specular); a fine orbit line that is thicker and brighter in front and passes behind the sun;
/// a sparse starfield that fades out towards the edges of the stage.
enum OrbitFX {
    static let options = EffectBuilder.Options(baseSize: 44, wrap: 50)

    /// Angle between neighbouring words on the orbit, and how many words either side stay visible.
    static let step = 2 * Double.pi / 7
    static let window = 3.5
    /// Line visibility: in before the line starts, out after it ends.
    static let gateIn = (from: 1.2, to: 0.35)
    static let gateOut = 0.6
    /// How long a sung word's bloom lingers after its end.
    static let glowOut = 0.45

    /// Duration of the turn that brings a word to the front: it ends exactly at the word's start.
    @inline(__always) static func turn(_ prevStart: Double?, _ start: Double) -> Double {
        guard let prevStart else { return 0.5 }
        return min(max((start - prevStart) * 0.6, 0.12), 0.45)
    }

    static func spans(_ d: EffectLayoutDraft) -> [EffectSpan] {
        var out: [EffectSpan] = []
        var prev: Double?
        for l in d.lines {
            out.append(EffectSpan(from: l.start - gateIn.from - 0.02, to: l.start - gateIn.to + 0.02, fps: 120))
            for w in l.words {
                let T = turn(prev, w.start)
                out.append(EffectSpan(from: w.start - T - 0.02, to: max(w.end + glowOut, w.start + pulseLife) + 0.04, fps: 120))
                prev = w.start
            }
            out.append(EffectSpan(from: l.end - 0.02, to: l.end + gateOut + 0.02, fps: 120))
        }
        return out
    }

    static func gate(_ l: ELine, _ t: Double) -> Double {
        smoothstep(l.start - gateIn.from, l.start - gateIn.to, t) * (1 - smoothstep(l.end, l.end + gateOut, t))
    }

    static let pulseLife = 0.75

    struct Item {
        let z: Double; let th: Double; let pt: CGPoint; let f: Double
        let line: ELine; let k: Int; let w: EWord; let vis: Double; let current: Bool
    }

    // MARK: Drawing

    static func draw(_ p: EffectLayout, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let u = p.unit, fs = p.fontSize
        let top = Double(env.topInset)
        let availH = p.H - top
        let full = env.surface == .fullScreen

        // Camera: the orbit's semi-axis, the elevation above its plane, and a mild perspective.
        let D = 3.4
        let a = p.W * 0.3
        let sinE = min(0.4, 0.3 * availH / (a * 1.4))
        let cosE = (1 - sinE * sinE).squareRoot()
        let cx = p.W / 2, cy = top + availH * 0.5
        let sunC = CGPoint(x: cx, y: cy)
        let fFront = D / (D - cosE), fBack = D / (D + cosE)

        func project(_ th: Double) -> (CGPoint, Double) {
            let f = D / (D - sin(th) * cosE)
            return (CGPoint(x: cx + a * f * cos(th), y: cy + a * f * sin(th) * sinE), f)
        }

        let pal = Palette(env)
        let R = max(2.5, min(30 * u, a * sinE * 0.22))

        // Where the carousel is: the global index of the word at the front (fractional while turning).
        let lines = p.lines
        let iL = p.line(at: t)
        let jLo = max(0, iL - 2), jHi = min(lines.count - 1, max(iL, 0) + 2)
        var base = [Int](repeating: 0, count: lines.count > 0 ? jHi + 2 : 0)
        var g0 = 0
        for j in 0..<max(jLo, 0) { g0 += lines[j].words.count }
        if !lines.isEmpty, jLo <= jHi {
            var g = g0
            for j in jLo...jHi { base[j - jLo] = g; g += lines[j].words.count }
        }
        func prevStart(_ j: Int, _ k: Int) -> Double? {
            if k > 0 { return lines[j].words[k - 1].start }
            var jj = j - 1
            while jj >= 0 { if let w = lines[jj].words.last { return w.start }; jj -= 1 }
            return nil
        }
        var pos: Double = -1
        if !lines.isEmpty, jLo <= jHi {
            let j0 = max(iL, 0)
            pos = Double(base[j0 - jLo]) - 1
            for j in j0...min(j0 + 1, lines.count - 1) {
                for (k, w) in lines[j].words.enumerated() {
                    let T = turn(prevStart(j, k), w.start)
                    pos += Ease.inOutCubic((t - (w.start - T)) / T)
                }
            }
        }

        // Words to draw, and the sun's pulse from recent onsets.
        var items: [Item] = []
        var ringA = 0.0
        var pulse = 0.0
        if !lines.isEmpty, jLo <= jHi {
            for j in jLo...jHi {
                let l = lines[j]
                let lg = gate(l, t)
                if abs(j - iL) <= 1 { ringA = max(ringA, lg) }
                for (k, w) in l.words.enumerated() {
                    let age = t - w.start
                    if age > 0, age < pulseLife { pulse += Attack.light(age, tau: 0.04) * (1 - smoothstep(0.05, pulseLife, age)) }
                    guard lg > 0.002 else { continue }
                    let d = Double(base[j - jLo] + k) - pos
                    let vis = lg * (1 - smoothstep(window - 1, window, abs(d)))
                    guard vis > 0.002 else { continue }
                    let th = .pi / 2 - d * step
                    let (pt, f) = project(th)
                    items.append(Item(z: sin(th), th: th, pt: pt, f: f, line: l, k: k, w: w, vis: vis,
                                      current: j == iL || (age >= 0 && t < w.end + glowOut)))
                }
            }
        }
        pulse = min(pulse, 1.3)

        // MARK: Stars (static, faded towards the stage edges and near the sun)
        drawStars(p, env: env, sunC: sunC, R: R, ctx: &ctx, strength: full ? 1 : 0.7)

        // MARK: Orbit, far half
        let ringW = max(0.45, 0.62 * u)
        let backY = cy - a * fBack * sinE, frontY = cy + a * fFront * sinE
        func ringShading(_ alpha: Double) -> GraphicsContext.Shading {
            .linearGradient(Gradient(colors: [pal.ring.alpha(0.07 * alpha).color, pal.ring.alpha(0.16 * alpha).color,
                                              pal.ring.alpha(0.42 * alpha).color]),
                            startPoint: CGPoint(x: cx, y: backY), endPoint: CGPoint(x: cx, y: frontY))
        }
        if ringA > 0.002 {
            ctx.fill(ribbon(from: .pi, to: 2 * .pi, n: 48, project: project, width: { ringW * $0 }), with: ringShading(ringA))
        }

        let labelInfo = LabelGeometry(fs: fs, fFront: fFront, fBack: fBack)
        var glows: [(Path, Double)] = []
        func drawItem(_ it: Item) {
            drawPlanet(it, p: p, pal: pal, sinE: sinE, cosE: cosE, t: t, project: project,
                       info: labelInfo, ctx: &ctx, glows: &glows)
        }
        let sorted = items.sorted { $0.z < $1.z }
        for it in sorted where it.z < 0 { drawItem(it) }

        // MARK: Sun
        drawSun(sunC, R: R, pal: pal, pulse: pulse, seed: p.seed, ctx: &ctx)

        // MARK: Orbit, near half, then the near planets
        if ringA > 0.002 {
            ctx.fill(ribbon(from: 0, to: .pi, n: 48, project: project, width: { ringW * $0 }), with: ringShading(ringA))
        }
        for it in sorted where it.z >= 0 { drawItem(it) }

        // MARK: Bloom on the letters being sung (one layer)
        if !glows.isEmpty {
            ctx.drawLayer { l in
                l.blendMode = .plusLighter
                l.addFilter(.blur(radius: fs * 0.22))
                for (path, g) in glows { l.fill(path, with: .color(pal.bloom.alpha(0.55 * g).color)) }
            }
        }
    }

    // MARK: - Palette

    struct Palette {
        let sun: RGBA, sunCore: RGBA, sunLimb: RGBA, corona: RGBA, bloom: RGBA
        let ring: RGBA, lit: RGBA, unlit: RGBA, hue: Double, sat: Double
        init(_ env: StyleEnvironment) {
            let h = env.colors.highlight
            let (hh, ss, _) = hsv(h)
            // A grey cover has no hue to give the star: use a warm, sunlike white.
            let star = ss < 0.1 ? RGBA(1, 0.80, 0.55) : RGBA.hsv(hh, min(max(ss, 0.55), 0.85), 1)
            hue = ss < 0.1 ? 0.09 : hh
            sat = ss
            sun = star
            sunCore = star.mix(RGBA(1, 1, 1), 0.88)
            sunLimb = RGBA.hsv(ss < 0.1 ? 0.06 : hh, min(max(ss, 0.55), 0.85) * 1.1 > 1 ? 1 : min(max(ss, 0.55), 0.85) * 1.1, 0.78)
            corona = star.mix(RGBA(1, 1, 1), 0.25)
            bloom = star.mix(RGBA(1, 1, 1), 0.35)
            ring = env.colors.text.mix(star, 0.25)
            lit = env.colors.text
            unlit = env.colors.secondary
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
        // One continuous outline (outer edge out, inner edge back). addLines would start a second
        // subpath, and each open half would be filled across its chord: straight stray lines.
        var path = Path()
        guard let first = outer.first else { return path }
        path.move(to: first)
        for q in outer.dropFirst() { path.addLine(to: q) }
        for q in inner.reversed() { path.addLine(to: q) }
        path.closeSubpath()
        return path
    }

    struct LabelGeometry { let fs: Double; let fFront: Double; let fBack: Double }

    // MARK: - Planet and label

    static func albedo(_ pal: Palette, _ a: Double, _ b: Double) -> RGBA {
        // Mostly the cover's hue family, muted like real planetary surfaces; now and then a cool
        // complementary world for contrast.
        let comp = b < 0.22
        let h = (pal.hue + (comp ? 0.5 + (a - 0.5) * 0.1 : (a - 0.5) * 0.18) + 2).truncatingRemainder(dividingBy: 1)
        let s = pal.sat < 0.1 ? 0.06 + 0.06 * b : 0.2 + 0.28 * b
        return RGBA.hsv(h, s, 0.72 + 0.24 * a)
    }

    static func drawPlanet(_ it: Item, p: EffectLayout, pal: Palette, sinE: Double, cosE: Double, t: Double,
                           project: (Double) -> (CGPoint, Double), info: LabelGeometry,
                           ctx: inout GraphicsContext, glows: inout [(Path, Double)]) {
        let fs = info.fs, u = p.unit
        let near = clamp01((it.f - info.fBack) / (info.fFront - info.fBack))
        let (h1, h2, h3) = hash3(it.line.index, it.k, 31, p.seed)
        let pr = max(1.1, fs * 0.13 * it.f * (0.8 + 0.4 * h1))
        let body = albedo(pal, h2, h3)
        let pt = it.pt
        let vis = it.vis

        // Orbit trail: the stretch of orbit it just travelled, fading behind it.
        let ringW = max(0.45, 0.62 * u)
        let (tail, _) = project(it.th - 0.62)
        ctx.fill(ribbon(from: it.th - 0.62, to: it.th, n: 12, project: project, width: { ringW * 1.7 * $0 }),
                 with: .linearGradient(Gradient(colors: [body.mix(RGBA(1, 1, 1), 0.5).alpha(0).color,
                                                         body.mix(RGBA(1, 1, 1), 0.5).alpha(0.55 * vis * (0.4 + 0.6 * near)).color]),
                                       startPoint: tail, endPoint: pt))

        // Light from the sun, in view space (x right, y up, z towards the viewer).
        let Lx = -cos(it.th), Ly = sin(it.th) * sinE, Lz = -sin(it.th) * cosE
        let dx = Lx, dy = -Ly                            // on screen (y down)
        let dl = (dx * dx + dy * dy).squareRoot()
        let c = Lz                                       // > 0: lit face towards us (gibbous)
        let circle = FX.circle(pt, pr)

        // Night side: the albedo barely lifted by starlight.
        ctx.fill(circle, with: .color(RGBA(body.r * 0.07 + 0.015, body.g * 0.07 + 0.02, body.b * 0.07 + 0.035, vis).color))

        // Day side: limb on the sun's side, closed by the terminator (a half ellipse).
        if dl > 1e-3 {
            let ux = dx / dl, uy = dy / dl, vx = -uy, vy = ux
            var lit = Path()
            let n = pr > 6 ? 18 : 10
            for i in 0...n {
                let al = -Double.pi / 2 + Double.pi * Double(i) / Double(n)
                let q = CGPoint(x: pt.x + pr * (cos(al) * ux + sin(al) * vx), y: pt.y + pr * (cos(al) * uy + sin(al) * vy))
                if i == 0 { lit.move(to: q) } else { lit.addLine(to: q) }
            }
            for i in 0...n {
                let be = Double.pi / 2 - Double.pi * Double(i) / Double(n)
                lit.addLine(to: CGPoint(x: pt.x + pr * (-c * cos(be) * ux + sin(be) * vx), y: pt.y + pr * (-c * cos(be) * uy + sin(be) * vy)))
            }
            lit.closeSubpath()
            let sub = CGPoint(x: pt.x + pr * dx, y: pt.y + pr * dy)
            ctx.fill(lit, with: .radialGradient(Gradient(stops: [
                .init(color: body.mix(RGBA(1, 1, 1), 0.18).alpha(vis).color, location: 0),
                .init(color: body.alpha(vis).color, location: 0.32),
                .init(color: body.mix(RGBA(0, 0, 0), 0.45).alpha(vis).color, location: 0.68),
                .init(color: body.mix(RGBA(0, 0, 0), 0.82).alpha(vis).color, location: 1)]),
                center: sub, startRadius: 0, endRadius: pr * 2))

            // Atmosphere: a thin rim on the lit limb; backlit worlds scatter light all round.
            if pr > 1.8 {
                let atm = body.mix(RGBA(0.75, 0.88, 1), 0.35).mix(RGBA(1, 1, 1), 0.3)
                let lw = max(0.5, pr * 0.15)
                ctx.stroke(FX.circle(pt, pr - lw * 0.4), with: .linearGradient(
                    Gradient(colors: [atm.alpha(0.9 * vis).color, atm.alpha(0).color]),
                    startPoint: CGPoint(x: pt.x + ux * pr, y: pt.y + uy * pr), endPoint: CGPoint(x: pt.x - ux * pr * 0.1, y: pt.y - uy * pr * 0.1)),
                    lineWidth: lw)
                let back = clamp01((-c - 0.35) / 0.65)
                if back > 0.01 {
                    ctx.stroke(FX.circle(pt, pr + lw * 0.25), with: .color(atm.alpha(0.32 * back * back * vis).color), lineWidth: lw * 0.8)
                }
            }
            // Specular: where the half vector meets the sphere.
            let hx = Lx, hy = Ly, hz = Lz + 1
            let hl = max((hx * hx + hy * hy + hz * hz).squareRoot(), 1e-6)
            let spec = pow((1 + c) / 2, 1.5)
            if pr > 3, spec > 0.02 {
                let sp = CGPoint(x: pt.x + pr * 0.8 * hx / hl, y: pt.y - pr * 0.8 * hy / hl)
                let sr = max(0.8, pr * 0.24)
                ctx.fill(FX.circle(sp, sr), with: .radialGradient(Gradient(colors: [RGBA(1, 1, 1, 0.55 * spec * vis).color, RGBA(1, 1, 1, 0).color]),
                                                                center: sp, startRadius: 0, endRadius: sr))
            }
        } else if c > 0 {
            ctx.fill(circle, with: .color(body.alpha(vis).color))
        }

        // The label above its planet: size and strength from depth.
        guard let shape = p.shape(it.line, it.k) else { return }
        let w = it.w
        let visW = shape.letters.last?.x1 ?? w.width
        let sz = 0.46 + 0.54 * pow(near, 1.25)
        let alpha = (0.26 + 0.74 * pow(near, 1.5)) * vis * (it.current ? 1 : 0.7)
        let lc = CGPoint(x: pt.x, y: pt.y - pr - fs * sz * 0.6)
        let T = CGAffineTransform(translationX: lc.x, y: lc.y).scaledBy(x: sz, y: sz).translatedBy(x: -visW / 2, y: 0)
        let age = t - w.start
        let dur = max(w.end - w.start, 0.1)
        let glow = Attack.light(age) * (1 - smoothstep(w.end, w.end + glowOut, t)) * vis
        if age <= 0 {
            ctx.fill(shape.glyphs.applying(T), with: .color(pal.unlit.alpha(alpha).color))
        } else if t > w.end + 0.25 {
            let path = shape.glyphs.applying(T)
            ctx.fill(path, with: .color(pal.lit.alpha(alpha).color))
            if glow > 0.004 { glows.append((path, glow)) }
        } else {
            // Letter by letter, in step with the voice: each one strikes on its own onset.
            for letter in shape.letters {
                let onset = w.start + dur * 0.88 * (letter.x0 / max(visW, 1))
                let lv = Attack.light(t - onset, tau: 0.03)
                let path = letter.path.applying(T)
                ctx.fill(path, with: .color(pal.unlit.mix(pal.lit, lv).alpha(alpha).color))
                if lv * glow > 0.004 { glows.append((path, lv * glow)) }
            }
        }
    }

    // MARK: - Sun

    static func drawSun(_ c: CGPoint, R: Double, pal: Palette, pulse: Double, seed: UInt64, ctx: inout GraphicsContext) {
        // Corona: inverse-square falloff from the limb, plus a faint wide scatter. Additive light.
        var l = ctx
        l.blendMode = .plusLighter
        let outer = R * 14
        let gain = 0.62 * (1 + 0.22 * pulse)
        func corona(_ r: Double) -> Double {
            let x = R / max(r, R)
            return 0.86 * pow(x, 2.6) + 0.14 * x - (0.86 * pow(R / outer, 2.6) + 0.14 * R / outer)
        }
        var stops: [Gradient.Stop] = []
        for i in 0...16 {
            let x = pow(Double(i) / 16, 1.8)
            stops.append(.init(color: pal.corona.alpha(gain * max(corona(x * outer), 0)).color, location: x))
        }
        l.fill(FX.circle(c, outer), with: .radialGradient(Gradient(stops: stops), center: c, startRadius: 0, endRadius: outer))

        // Photosphere: limb darkening (hotter, whiter centre; cooler, deeper limb).
        var disc: [Gradient.Stop] = []
        for i in 0...10 {
            let x = sin(Double(i) / 10 * .pi / 2)
            let mu = (1 - x * x).squareRoot()
            let I = 1 - 0.58 * (1 - mu) - 0.2 * (1 - mu) * (1 - mu)
            disc.append(.init(color: pal.sunLimb.mix(pal.sunCore, pow(max(I, 0), 1.6)).color, location: x))
        }
        ctx.fill(FX.circle(c, R), with: .radialGradient(Gradient(stops: disc), center: c, startRadius: 0, endRadius: R))

        // Granulation: a hint of cells, foreshortened towards the limb.
        if R >= 9 {
            var cells = Path()
            let n = min(130, Int(R * R * 0.13))
            for i in 0..<n {
                let (a, b, s) = hash3(i, 3, 17, seed)
                let rr = 0.9 * sqrt(a), ang = b * 2 * .pi
                let mu = (1 - rr * rr).squareRoot()
                let size = R * 0.07 * (0.6 + 0.8 * s)
                let px = c.x + R * rr * cos(ang), py = c.y + R * rr * sin(ang)
                // Squash along the radius as the surface tilts away.
                let rot = CGAffineTransform(translationX: px, y: py).rotated(by: ang).scaledBy(x: max(mu, 0.3), y: 1)
                cells.addEllipse(in: CGRect(x: -size, y: -size, width: size * 2, height: size * 2), transform: rot)
            }
            ctx.fill(cells, with: .color(pal.sunLimb.mix(RGBA(0, 0, 0), 0.15).alpha(0.11).color))
        }

        // Halation: the brightest light spreads a little past its edge.
        l.fill(FX.circle(c, R * 1.9), with: .radialGradient(Gradient(stops: [
            .init(color: pal.sunCore.alpha(0.22 * (1 + 0.2 * pulse)).color, location: 0),
            .init(color: pal.sun.alpha(0.16 * (1 + 0.2 * pulse)).color, location: 0.5),
            .init(color: pal.sun.alpha(0).color, location: 1)]), center: c, startRadius: 0, endRadius: R * 1.9))
    }

    // MARK: - Stars

    static func drawStars(_ p: EffectLayout, env: StyleEnvironment, sunC: CGPoint, R: Double, ctx: inout GraphicsContext, strength: Double) {
        let n = min(260, Int(p.W * p.H / 6000))
        guard n > 4 else { return }
        var paths = [Path(), Path(), Path()]
        let cx = p.W / 2
        let m = max(p.unit, 0.7)
        for i in 0..<n {
            let (a, b, c) = hash3(i, 7, 91, p.seed)
            let (d, e, _) = hash3(i, 8, 91, p.seed)
            let x = a * p.W, y = b * p.H
            let nx = (x - cx) / (p.W * 0.5), ny = (y - sunC.y) / (p.H * 0.5)
            let edge = 1 - smoothstep(0.5, 0.98, (nx * nx + ny * ny).squareRoot())
            let ds = ((x - sunC.x) * (x - sunC.x) + (y - sunC.y) * (y - sunC.y)).squareRoot()
            let fade = edge * smoothstep(R * 3, R * 7, ds)
            guard d < fade else { continue }
            let mag = c * c * c
            let k = mag > 0.42 ? 2 : mag > 0.1 ? 1 : 0
            let r = (0.42 + 0.55 * mag + 0.1 * e) * m
            paths[k].addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
        }
        let tint = [RGBA(0.80, 0.86, 1), RGBA(0.90, 0.93, 1), RGBA(1, 0.97, 0.92)]
        let alpha = [0.20, 0.38, 0.7]
        for k in 0..<3 { ctx.fill(paths[k], with: .color(tint[k].alpha(alpha[k] * strength).color)) }
    }
}
