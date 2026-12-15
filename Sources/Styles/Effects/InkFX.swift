import SwiftUI

// MARK: - Ink

/// Each sung word is laid down in watercolour as it's sung. A drop lands under the first letter on
/// the frame the word starts and the wash is drawn along under the letters in step with the voice.
/// The blot is one organic contour (fractal noise pinned to the paper, so a settled edge never
/// boils), coloured by thickness the way pigment is (Beer-Lambert: thin wash light, pooled ink
/// dense): a dark coffee-ring rim where the pigment migrates to the edge, a fainter tide line inside
/// it, granulation, a dilute bleed beyond the edge with a few fibre tendrils creeping into the paper,
/// small satellite drops from the landing, and a wet sheen along the top that dries off after the
/// word. Letters over the ink turn to concentrated pigment (or stay paper-white for dark inks),
/// letter by letter at the moment each is sung; any part outside the ink reads as bright ink.
///
/// The upgraded scene adds a real paper sheet (warm stock, fibres, grain and a soft vignette),
/// tapered brush tails from each landing, a moving iridescent film on the wet meniscus, and a
/// slower dry-down that leaves a faint tide mark behind the voice.
enum InkFX {
    static let options = EffectBuilder.Options(baseSize: 54, wrap: 0.74, lineSpacing: 1.5)

    private static let enter = 0.35, exit = 0.85
    /// How long the ink keeps creeping into the paper after landing.
    private static let creep = 2.6
    /// How long after a word ends its surface stays wet (sheen, fibre growth).
    private static let dry = 1.6

    static func spans(_ d: EffectLayoutDraft) -> [EffectSpan] {
        var out = EffectTiming.standard(d, enter: enter, wordAfter: 0.3, exit: exit)
        for l in d.lines {
            for w in l.words {
                let dur = max(w.end - w.start, 0.1)
                // The wash travels with the voice: full rate.
                out.append(EffectSpan(from: w.start - 0.04, to: w.start + dur + 0.45, fps: 120))
                // Then a slow creep and drying.
                out.append(EffectSpan(from: w.start + dur + 0.45, to: w.start + max(creep, dur + dry) + 0.03, fps: 60))
            }
        }
        return out
    }

    static func draw(_ p: EffectLayout, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let fs = p.fontSize
        let ink = Pigment(env)
        let detail = env.lowPower || env.reduceMotion ? 0.55 : 1.0
        Paper(env).draw(&ctx, p: p, detail: detail)
        let cy = p.centreY(env)
        let hair = max(0.5, fs * 0.012)

        for s in p.onStage(t, enter: enter, exit: exit) {
            let fade = 1 - s.leave
            let li = s.line.index
            var origins: [CGPoint] = []
            var blots: [(wi: Int, blot: Blot)] = []
            var union = Path(), fringe = Path(), tide = Path(), hairs = Path(), grains = Path()
            var drops = Path(), dropLights = Path()
            var tails = Path(), tailHalo = Path(), tailDrops = Path(), tailLights = Path()

            for (wi, w) in s.line.words.enumerated() {
                var o = p.origin(s.line, w, cx: p.W / 2, cy: cy)
                o.y += s.shift(p.lineHeight * 0.90)
                origins.append(o)
                guard t - w.start > 0, let shape = p.shape(s.line, wi) else { continue }
                let b = Blot(p, line: li, wi: wi, w: w, first: shape.letters.first, o: o, t: t, leave: s.leave)
                blots.append((wi, b))
                union.addPath(b.body)
                fringe.addPath(b.fringe); tide.addPath(b.tide); hairs.addPath(b.hairs); grains.addPath(b.grains)
                drops.addPath(b.drops); dropLights.addPath(b.dropLights)

                // A tapered brush tail leaves the landing pool and trails away from the first
                // letter. Several bristles at different tensions keep it from reading as a line.
                let age = t - w.start
                let grow = Ease.outCubic(clamp01(age / 0.30))
                let h = hash3(li, wi, 501, p.seed)
                let left = o.x - fs * 0.08
                let tailLen = fs * (0.32 + 0.58 * h.0) * grow
                for bristle in 0..<6 {
                    let y = o.y + (Double(bristle) - 2.5) * fs * 0.034
                    let endX = left - tailLen * (0.62 + 0.38 * h.1)
                    let endY = y + (h.2 - 0.5) * fs * 0.16 + (Double(bristle) - 2.5) * fs * 0.012
                    var path = Path()
                    path.move(to: CGPoint(x: left, y: y))
                    path.addQuadCurve(to: CGPoint(x: endX, y: endY),
                                      control: CGPoint(x: left - tailLen * 0.45, y: y + (h.2 - 0.5) * fs * 0.10))
                    tails.addPath(path)
                }
                let pool = CGRect(x: left - fs * 0.13, y: o.y - fs * 0.10, width: fs * 0.26, height: fs * 0.20)
                tailHalo.addEllipse(in: pool.insetBy(dx: -fs * 0.05, dy: -fs * 0.04))
                tailDrops.addEllipse(in: pool)
                if grow > 0.7 {
                    let glint = CGRect(x: pool.minX + fs * 0.035, y: pool.minY + fs * 0.035,
                                       width: fs * 0.055, height: fs * 0.035)
                    tailLights.addEllipse(in: glint)
                }
            }

            if !blots.isEmpty {
                // Brush tails sit under the wash so the pool reads as the source of the blot.
                ctx.drawLayer { l in
                    l.addFilter(.blur(radius: max(0.8, fs * 0.035)))
                    l.fill(tailHalo, with: .color(ink.dilute.alpha(0.30 * fade).color))
                }
                ctx.stroke(tails, with: .color(ink.body.alpha(0.72 * fade).color),
                           style: StrokeStyle(lineWidth: max(0.7, fs * 0.018), lineCap: .round, lineJoin: .round))
                ctx.stroke(tails, with: .color(ink.rim.alpha(0.22 * fade).color),
                           style: StrokeStyle(lineWidth: max(0.4, fs * 0.006), lineCap: .round))
                ctx.fill(tailDrops, with: .color(ink.dense.alpha(0.92 * fade).color))
                ctx.fill(tailLights, with: .color(.white.opacity(0.55 * fade)))

                // Dilute bleed just beyond the edge, softened by the paper.
                ctx.drawLayer { l in
                    l.addFilter(.blur(radius: max(0.6, fs * 0.028)))
                    l.fill(fringe, with: .color(ink.dilute.alpha(0.30 * fade).color))
                }
                // Fibre tendrils creeping out of the bleed.
                ctx.stroke(hairs, with: .color(ink.dilute.alpha(0.42 * fade).color),
                           style: StrokeStyle(lineWidth: hair, lineCap: .round, lineJoin: .round))
                // The wash: densest where the drop landed, thinner towards the advancing front.
                for (wi, b) in blots {
                    let dryness = smoothstep(s.line.words[wi].end + 0.15, s.line.words[wi].end + 2.4, t)
                    let wash = fade * (1 - 0.18 * dryness)
                    ctx.fill(b.body, with: .linearGradient(
                        Gradient(colors: [ink.dense.alpha(0.96 * wash).color, ink.body.alpha(0.93 * wash).color]),
                        startPoint: CGPoint(x: b.left, y: 0), endPoint: CGPoint(x: b.right, y: 0)))
                }
                var inside = ctx
                inside.clip(to: union)
                // Coffee ring: pigment carried to the edge, falling off inwards.
                inside.drawLayer { l in
                    l.addFilter(.blur(radius: max(0.8, fs * 0.04)))
                    l.stroke(union, with: .color(ink.rim.alpha(0.55 * fade).color), lineWidth: fs * 0.13)
                }
                inside.stroke(union, with: .color(ink.rim.alpha(0.85 * fade).color), lineWidth: max(1.0, fs * 0.026))
                inside.stroke(tide, with: .color(ink.rim.alpha(0.28 * fade).color), lineWidth: max(0.6, fs * 0.014))
                inside.fill(grains, with: .color(ink.grain.alpha(0.34 * fade).color))

                // Wet meniscus: a thin bright lip, a darker inner lip, and a moving iridescent film.
                if blots.contains(where: { $0.blot.wet > 0.01 }) {
                    inside.drawLayer { l in
                        for (_, b) in blots where b.wet > 0.01 {
                            l.fill(b.body, with: .color(.white.opacity(0.30 * b.wet * fade)))
                        }
                        l.blendMode = .destinationOut
                        l.fill(union.offsetBy(dx: fs * 0.01, dy: fs * 0.045), with: .color(.black))
                    }
                    inside.drawLayer { l in
                        l.blendMode = .plusLighter
                        l.fill(union, with: .linearGradient(
                            Gradient(colors: [ink.iridA.alpha(0.10 * fade).color,
                                              ink.iridB.alpha(0.16 * fade).color,
                                              ink.iridA.alpha(0.08 * fade).color]),
                            startPoint: CGPoint(x: 0, y: 0),
                            endPoint: CGPoint(x: p.W, y: p.H)))
                    }
                    inside.stroke(union, with: .color(.white.opacity(0.18 * fade)),
                                  lineWidth: max(0.5, fs * 0.010))
                }
                // Dry-down leaves a faint tide line, so old lines do not look freshly wet.
                let lineDry = smoothstep(s.line.lastWordEnd + 0.2, s.line.lastWordEnd + 2.8, t)
                if lineDry > 0.01 {
                    inside.stroke(union, with: .color(ink.dryEdge.alpha(0.20 * lineDry * fade).color),
                                  lineWidth: max(0.5, fs * 0.012))
                }
                // Satellite drops: little domes with a rim and a glint.
                ctx.fill(drops, with: .color(ink.dense.alpha(0.95 * fade).color))
                ctx.stroke(drops, with: .color(ink.rim.alpha(0.8 * fade).color), lineWidth: max(0.5, fs * 0.012))
                ctx.fill(dropLights, with: .color(.white.opacity(0.7 * fade)))
            }

            // Letters: resting colour until sung; at its moment each letter takes the ink.
            var over = ctx
            over.clip(to: union)
            for (wi, w) in s.line.words.enumerated() {
                guard let shape = p.shape(s.line, wi) else { continue }
                let o = origins[wi]
                let dur = max(w.end - w.start, 0.1)
                let dryness = smoothstep(w.end + 0.15, w.end + 2.4, t)
                for letter in shape.letters {
                    let at = w.start + clamp01(letter.x0 / max(w.width, 1)) * dur * 0.92
                    let lit = Attack.light(t - at)
                    let glyph = letter.path.offsetBy(dx: o.x, dy: o.y)
                    ctx.fill(glyph, with: .color(env.colors.secondary.mix(ink.offInk, lit).alpha(s.appear * fade * (1 - 0.16 * dryness)).color))
                    if t > w.start {
                        over.fill(glyph, with: .color(ink.onInk.alpha((0.55 + 0.45 * lit) * fade * (1 - 0.20 * dryness)).color))
                    }
                }
            }
        }
    }
}

// MARK: - Paper

/// A warm paper stock behind the ink: a soft sheet gradient, deterministic fibres and grain, and a
/// vignette that keeps the words in the light. The paper is static; only the ink moves.
fileprivate struct Paper {
    let base, warm, fibre, grain, shadow, edge: RGBA

    init(_ env: StyleEnvironment) {
        let tint = env.albumBackground?.light ?? env.colors.highlight
        base = RGBA(0.972, 0.952, 0.914).mix(tint, 0.075)
        warm = RGBA(0.905, 0.862, 0.790).mix(tint, 0.10)
        fibre = RGBA(0.48, 0.40, 0.32).mix(tint, 0.12).alpha(0.16)
        grain = RGBA(0.38, 0.30, 0.24).mix(tint, 0.10).alpha(0.13)
        shadow = RGBA(0.12, 0.08, 0.06).alpha(0.30)
        edge = RGBA(0.30, 0.22, 0.16).alpha(0.16)
    }

    func draw(_ ctx: inout GraphicsContext, p: EffectLayout, detail: Double) {
        let full = Path(CGRect(origin: .zero, size: p.size))
        ctx.fill(full, with: .linearGradient(
            Gradient(colors: [base.color, warm.color]),
            startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: p.W, y: p.H)))
        ctx.fill(full, with: .radialGradient(
            Gradient(colors: [RGBA(1, 1, 1, 0.20).color, RGBA(1, 1, 1, 0).color]),
            center: CGPoint(x: p.W * 0.46, y: p.H * 0.40), startRadius: 0, endRadius: max(p.W, p.H) * 0.72))

        // Long, soft paper fibres. Fixed to the sheet, so they never crawl.
        var fibres = Path()
        let fibreCount = Int(92 * detail)
        for i in 0..<fibreCount {
            let h = hash3(i, 0, 17, p.seed)
            let x = h.0 * p.W, y = h.1 * p.H
            let len = p.fontSize * (0.16 + 0.55 * h.2)
            let bend = (h.0 - 0.5) * p.fontSize * 0.16
            var path = Path()
            path.move(to: CGPoint(x: x, y: y))
            path.addQuadCurve(to: CGPoint(x: x + len, y: y + bend),
                              control: CGPoint(x: x + len * 0.5, y: y - bend * 0.6))
            fibres.addPath(path)
        }
        ctx.stroke(fibres, with: .color(fibre.color),
                   style: StrokeStyle(lineWidth: max(0.35, p.fontSize * 0.005), lineCap: .round))

        // Fine tooth in the stock.
        var tooth = Path()
        let grainCount = Int(190 * detail)
        for i in 0..<grainCount {
            let h = hash3(i, 1, 29, p.seed)
            let r = p.fontSize * (0.004 + 0.010 * h.2)
            tooth.addEllipse(in: CGRect(x: h.0 * p.W, y: h.1 * p.H, width: r * 2, height: r * 1.4))
        }
        ctx.fill(tooth, with: .color(grain.color))

        // A soft vignette and a hairline edge keep the sheet from floating.
        ctx.fill(full, with: .radialGradient(
            Gradient(stops: [.init(color: RGBA(0, 0, 0, 0).color, location: 0.52),
                             .init(color: shadow.color, location: 1.0)]),
            center: CGPoint(x: p.W * 0.5, y: p.H * 0.48),
            startRadius: min(p.W, p.H) * 0.28, endRadius: max(p.W, p.H) * 0.78))
        ctx.stroke(full, with: .color(edge.color), lineWidth: max(0.5, p.fontSize * 0.012))
    }
}

// MARK: - Pigment

/// Ink colours by thickness: paper-white light filtered by the pigment `k` times (Beer-Lambert), so
/// a thin wash is pale, pooled ink dense and the hue deepens the way real pigment does.
fileprivate struct Pigment {
    let body, dense, rim, dilute, grain, onInk, offInk, dryEdge, iridA, iridB: RGBA

    init(_ env: StyleEnvironment) {
        let h = env.colors.highlight
        let mx = max(h.r, h.g, h.b), mn = min(h.r, h.g, h.b)
        let sat = mx > 0 ? (mx - mn) / mx : 0
        // A colourless highlight gets a cool neutral wash instead of an arbitrary hue.
        let T = sat < 0.1 ? RGBA(0.86, 0.88, 0.92) : h.saturated(max(sat, 0.45), value: 0.96)
        func layer(_ k: Double, _ paper: Double = 0.97) -> RGBA {
            RGBA(paper * pow(max(T.r, 0.001), k), paper * pow(max(T.g, 0.001), k), paper * pow(max(T.b, 0.001), k))
        }
        body = layer(0.8)
        dense = layer(1.2)
        rim = layer(2.6, 0.9)
        dilute = layer(0.55)
        grain = layer(3.4, 0.75)
        offInk = layer(0.9)
        dryEdge = layer(2.0, 0.82)
        iridA = T.hueShifted(0.07).saturated(0.55, value: 0.98)
        iridB = T.hueShifted(-0.08).saturated(0.55, value: 0.98)
        let deep = layer(6, 0.28)
        let paper = RGBA(0.985, 0.975, 0.955)
        onInk = Pigment.contrast(deep, body) >= Pigment.contrast(paper, body) ? deep : paper
    }

    static func contrast(_ a: RGBA, _ b: RGBA) -> Double {
        func lin(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        func L(_ c: RGBA) -> Double { 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b) }
        let x = L(a), y = L(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
}

// MARK: - Blot geometry

/// One word's blot at time t, in canvas coordinates. The base shape is a wash band from where the
/// drop landed to the current sung position (elliptic ends), whose top and bottom edges vary along
/// the word; its outline is displaced by fractal noise sampled at fixed paper positions, so edges
/// already laid down stay put while the front advances.
fileprivate struct Blot {
    var body = Path(), fringe = Path(), tide = Path(), hairs = Path(), grains = Path()
    var drops = Path(), dropLights = Path()
    var left = 0.0, right = 0.0
    var wet = 0.0

    init(_ p: EffectLayout, line li: Int, wi: Int, w: EWord, first: Letter?, o: CGPoint, t: Double, leave: Double) {
        let fs = p.fontSize
        let age = t - w.start
        let dur = max(w.end - w.start, 0.1)
        let seed = p.seed &+ UInt64(li &* 977 &+ wi &* 131 &+ 17) &* 0x2545F4914F6CDD1D
        // A drop lands at once (most of its spread inside ~80 ms), then creeps outward.
        let land = Attack.light(age, tau: 0.03)
        let creepK = sqrt(clamp01(age / InkFX.creepTime))
        let g = land * (1 + 0.06 * creepK) * (1 + 0.08 * Ease.inOutCubic(leave))
        let amp = min(1, land)
        wet = land * (1 - smoothstep(dur * 0.5, dur + InkFX.dryTime, age))

        // Landing point: under the first letter; the wash runs to the end of the word with the voice.
        let firstMid = first.map { ($0.x0 + $0.x1) / 2 } ?? fs * 0.2
        let xa = min(firstMid, w.width / 2) - fs * 0.05
        let span = max(w.width + fs * 0.08 - xa, 0)
        let xb = xa + span * w.progress(at: t)
        func hTop(_ x: Double) -> Double { fs * (0.5 + 0.1 * (valueNoise(x / (fs * 1.1), seed: seed) * 2 - 1)) * g }
        func hBot(_ x: Double) -> Double { fs * (0.6 + 0.1 * (valueNoise(x / (fs * 0.9) + 31.7, seed: seed) * 2 - 1)) * g }
        let capK = 0.7
        let step = max(1.3, fs * 0.05)

        // Base outline (local coords), clockwise in screen space, with outward normals.
        var base: [(x: Double, y: Double, nx: Double, ny: Double, k: Int)] = []
        base.reserveCapacity(Int((span * 2 + fs * 4) / step) + 16)
        var k = 0
        while true {   // top, left to right
            let x = xa + Double(k) * step
            if x >= xb - 1e-6 { break }
            base.append((x, -hTop(x), 0, -1, k)); k += 1
        }
        base.append((xb, -hTop(xb), 0, -1, -1))
        func cap(_ cx: Double, _ from: Double, _ to: Double) {
            let rt = hTop(cx), rb = hBot(cx)
            let r = max(rt, rb)
            let n = max(6, Int(Double.pi * r * (1 + capK) / 2 / step))
            for i in 1..<n {
                let th = from + (to - from) * Double(i) / Double(n)
                let hy = sin(th) < 0 ? rt : rb
                let rx = hy * capK
                let c = cos(th), sn = sin(th)
                let nx = hy * c, ny = rx * sn, nl = max(hypot(nx, ny), 1e-9)
                base.append((cx + rx * c, hy * sn, nx / nl, ny / nl, -1))
            }
        }
        cap(xb, -.pi / 2, .pi / 2)
        base.append((xb, hBot(xb), 0, 1, -1))
        var kb = Int(((xb - xa) / step).rounded(.up)) - 1
        while kb >= 0 {   // bottom, right to left
            let x = xa + Double(kb) * step
            if x < xb - 1e-6 { base.append((x, hBot(x), 0, 1, 100_000 + kb)) }
            kb -= 1
        }
        cap(xa, .pi / 2, 3 * .pi / 2)

        // Displace: a broad wander, cauliflower scallops (rounded outward, cusped inward), fine tooth.
        let q = 1 / fs
        var bodyPts: [CGPoint] = [], fringePts: [CGPoint] = [], tidePts: [CGPoint] = []
        bodyPts.reserveCapacity(base.count); fringePts.reserveCapacity(base.count)
        let bleed = 0.35 + 0.65 * creepK
        for (i, b) in base.enumerated() {
            let X = b.x * q, Y = b.y * q
            let n1 = noise2(X * 1.3, Y * 1.3, seed)
            let n2 = abs(noise2(X * 3.4 + 7.1, Y * 3.4, seed &+ 1))
            let n3 = noise2(X * 8.5, Y * 8.5, seed &+ 2)
            let n4 = noise2(X * 19, Y * 19, seed &+ 3)
            let d = fs * amp * (0.055 * n1 + 0.06 * (n2 - 0.3) + 0.016 * n3 + 0.007 * n4)
            let px = o.x + b.x + b.nx * d, py = o.y + b.y + b.ny * d
            bodyPts.append(CGPoint(x: px, y: py))
            let sp = max(0, noise2(X * 6 + 3.3, Y * 6, seed &+ 4))
            let e = fs * amp * bleed * (0.025 + 0.11 * sp * sp * sp)
            fringePts.append(CGPoint(x: px + b.nx * e, y: py + b.ny * e))
            if i % 2 == 0 {
                let inset = fs * amp * (0.1 + 0.04 * noise2(X * 2.2, Y * 2.2, seed &+ 5))
                tidePts.append(CGPoint(x: o.x + b.x + b.nx * (d * 0.5 - inset), y: o.y + b.y + b.ny * (d * 0.5 - inset)))
            }
            // Fibre tendrils at fixed spots on the settled top and bottom edges, growing once the
            // wash has reached them.
            if b.k >= 0 {
                let (h1, h2, h3) = hash3(li, wi &* 4096 &+ b.k, 77, p.seed)
                if h1 < 0.075 {
                    let passed = w.start + clamp01((b.x - xa) / max(span, 1)) * dur
                    let grow = sqrt(clamp01((t - passed) / (InkFX.dryTime + 0.4)))
                    let len = fs * (0.05 + 0.17 * h2) * grow * amp
                    if len > 0.4 {
                        let ang = atan2(b.ny, b.nx) + (h3 - 0.5) * 1.1
                        let dx = cos(ang), dy = sin(ang)
                        let s0 = CGPoint(x: px - b.nx * fs * 0.02, y: py - b.ny * fs * 0.02)
                        let bend = (h2 - 0.5) * 0.5
                        hairs.move(to: s0)
                        hairs.addQuadCurve(to: CGPoint(x: px + dx * len, y: py + dy * len),
                                           control: CGPoint(x: px + (dx - dy * bend) * len * 0.5, y: py + (dy + dx * bend) * len * 0.5))
                    }
                }
            }
        }
        closedCurve(bodyPts, into: &body)
        closedCurve(fringePts, into: &fringe)
        if amp > 0.6 { closedCurve(tidePts, into: &tide) }
        left = o.x + xa - fs * 0.3
        right = o.x + xb + fs * 0.4

        // Granulation: pigment settled in the paper's tooth (clipped to the ink when drawn).
        let gw = w.width + fs * 0.9
        let count = min(70, max(8, Int(gw / (fs * 0.06))))
        for i in 0..<count {
            let (a, b, c) = hash3(li, wi &* 4096 &+ i, 91, p.seed)
            let gx = xa - fs * 0.45 + a * gw
            if gx > xb + fs * 0.4 { continue }
            let r = fs * (0.006 + 0.016 * c * c)
            let gy = (b - 0.45) * fs * 1.1
            grains.addEllipse(in: CGRect(x: o.x + gx - r, y: o.y + gy - r * 0.8, width: r * 2, height: r * 1.6))
        }

        // Satellite drops thrown off by the landing.
        let (c0, _, _) = hash3(li, wi, 900, p.seed)
        let n = wi == 0 ? 2 + Int(c0 * 3) : Int(c0 * c0 * 3.2)
        let rt0 = fs * 0.5 * g, rx0 = rt0 * capK
        for i in 0..<n {
            let (a, b, c) = hash3(li, wi, 910 + i, p.seed)
            let th: Double
            if wi == 0 { th = .pi + (a - 0.5) * 2.6 } else { th = (a < 0.5 ? -1 : 1) * .pi / 2 + (b - 0.5) * 1.2 }
            let e = hypot(rx0 * cos(th), rt0 * sin(th))
            let dist = e * (1.12 + 0.9 * b) + fs * 0.04
            let r = fs * (0.012 + 0.05 * pow(c, 2.5)) * land
            guard r > 0.25 else { continue }
            let cx = o.x + xa + cos(th) * dist, cyy = o.y + sin(th) * dist * 0.9
            let rot = CGAffineTransform(translationX: cx, y: cyy).rotated(by: th)
            drops.addPath(Path(ellipseIn: CGRect(x: -r * 1.25, y: -r, width: r * 2.5, height: r * 2)).applying(rot))
            if r > 1.1 {
                dropLights.addEllipse(in: CGRect(x: cx - r * 0.55, y: cyy - r * 0.6, width: r * 0.55, height: r * 0.4))
            }
        }
    }
}

extension InkFX {
    fileprivate static var creepTime: Double { creep }
    fileprivate static var dryTime: Double { dry }
}

// MARK: - Helpers

@inline(__always) fileprivate func lattice(_ x: Int, _ y: Int, _ s: UInt64) -> Double {
    var z = s &+ UInt64(bitPattern: Int64(x)) &* 0x9E3779B97F4A7C15 &+ UInt64(bitPattern: Int64(y)) &* 0xC2B2AE3D27D4EB4F
    z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
    z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
    z ^= z >> 31
    return Double(z >> 11) * (1.0 / 9_007_199_254_740_992.0)
}

/// Smooth 2-D value noise in -1...1 (deterministic).
@inline(__always) fileprivate func noise2(_ x: Double, _ y: Double, _ s: UInt64) -> Double {
    let fx = floor(x), fy = floor(y)
    let ix = Int(fx), iy = Int(fy)
    let u = x - fx, v = y - fy
    let su = u * u * (3 - 2 * u), sv = v * v * (3 - 2 * v)
    let a = lattice(ix, iy, s), b = lattice(ix + 1, iy, s), c = lattice(ix, iy + 1, s), d = lattice(ix + 1, iy + 1, s)
    let top = a + (b - a) * su, bottom = c + (d - c) * su
    return (top + (bottom - top) * sv) * 2 - 1
}

/// A smooth closed curve through the midpoints of a polygon (quadratic B-spline).
fileprivate func closedCurve(_ pts: [CGPoint], into path: inout Path) {
    let n = pts.count
    guard n >= 3 else { return }
    @inline(__always) func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
    path.move(to: mid(pts[n - 1], pts[0]))
    for i in 0..<n { path.addQuadCurve(to: mid(pts[i], pts[(i + 1) % n]), control: pts[i]) }
    path.closeSubpath()
}
