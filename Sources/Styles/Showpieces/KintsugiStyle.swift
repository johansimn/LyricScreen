import SwiftUI
import AppKit

/// Kintsugi: golden repair on a hand-thrown ceramic plate. A huge glazed platter fills the
/// stage in album-matched colours. When a word is sung, a web of jagged cracks races outward
/// across the ceramic; molten gold pours into the seams and hardens into glowing veins while the
/// word pops in as gold-leaf porcelain lettering. Each finished line stays veined in gold before
/// it drifts away and heals. Gold dust motes catch the 120 bpm beat and word energy.
///
/// Pure function of song time. Layout, word webs and plate crackle are built once in `prepare`;
/// every frame uses precomputed polylines and closed-form hashes with no per-frame allocation.
struct KintsugiStyle: LyricStyle {
    struct Crack: Sendable {
        let points: [CGPoint]      // relative to the word centre
        let delay: Double
        let width: Double
    }

    struct PlateCrack: Sendable {
        let points: [CGPoint]      // normalised to the plate ellipse, -1...1
        let delay: Double
        let width: Double
    }

    struct Palette: Sendable {
        let bgTop, bgBottom: RGBA
        let ceramicLight, ceramicMid, ceramicDark: RGBA
        let glazeA, glazeB: RGBA
        let goldHot, goldDeep, goldWhite: RGBA
        let porcelain: RGBA
        let dust: RGBA
        let shadow: RGBA
        let highlight: RGBA
        let secondary: RGBA

        init(_ env: StyleEnvironment) {
            let h = env.colors.highlight.alpha(1)
            let second = env.colors.secondary.alpha(1)
            let shadow = env.albumBackground?.shadow ?? RGBA(0.035, 0.030, 0.036)
            let surface = env.albumBackground?.surface ?? RGBA(0.075, 0.060, 0.068)
            let light = env.albumBackground?.light ?? RGBA(0.55, 0.52, 0.54)
            self.highlight = h
            self.secondary = second
            self.shadow = shadow
            bgTop = shadow.mix(RGBA(0.014, 0.012, 0.017), 0.38)
            bgBottom = shadow.mix(RGBA(0.020, 0.015, 0.019), 0.48)
            ceramicDark = shadow.mix(RGBA(0.036, 0.031, 0.034), 0.32).mix(h, 0.12)
            ceramicMid = surface.mix(h, 0.30).mix(second, 0.16).mix(light, 0.10)
            ceramicLight = light.mix(h, 0.36).mix(second, 0.22)
            glazeA = h.mix(RGBA(0.42, 0.26, 0.12), 0.32)
            glazeB = second.mix(RGBA(0.10, 0.16, 0.20), 0.26)
            goldHot = RGBA(1.0, 0.86, 0.48).mix(h, 0.30).saturated(0.62, value: 1.0)
            goldDeep = RGBA(0.72, 0.37, 0.075).mix(second, 0.18)
            goldWhite = RGBA(1.0, 0.965, 0.82)
            porcelain = RGBA(0.95, 0.91, 0.85).mix(light, 0.18)
            dust = h.mix(goldHot, 0.58)
        }
    }

    struct Prepared: Sendable {
        let layout: EffectLayout
        let wordCracks: [[[Crack]]]
        let plateCracks: [PlateCrack]
        let palette: Palette
        let unit: Double
        let width: Double
        let height: Double
        let firstStart: Double?
        let lastEnd: Double
        let reduceMotion: Bool
        let lowPower: Bool
        let seed: UInt64
    }

    static let enterLead = 0.80
    static let exitTail = 0.95
    static let bpm = 120.0

    // MARK: - Preparation

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let unit = max(min(W / 1512, H / 560, Double(env.maxContentScale)), 0.18)
        let baseSize: Double = env.surface == .fullScreen ? 72 : 58
        let layout = EffectBuilder.build(
            .aurora, tl, env: env,
            options: .init(baseSize: baseSize, wrap: 0.72, lineSpacing: 1.16),
            spans: { _ in [] }
        )
        let fs = layout.fontSize
        let seed = env.seed

        // Per-word fracture webs. Deterministic, built once; every crack is a short jagged
        // polyline racing away from the word centre, with occasional forks for a real fracture.
        var wordCracks: [[[Crack]]] = []
        wordCracks.reserveCapacity(layout.lines.count)
        for line in layout.lines {
            var lineCracks: [[Crack]] = []
            lineCracks.reserveCapacity(line.words.count)
            for (wi, w) in line.words.enumerated() {
                let span = max(w.width, fs * 1.05)
                var cracks: [Crack] = []
                let count = env.lowPower ? 8 : (env.reduceMotion ? 7 : 11)
                for k in 0..<count {
                    let (a, b, c) = hash3(line.index, wi, 100 + k, seed)
                    let angle = Double(k) / Double(max(count, 1)) * 2 * .pi + (a - 0.5) * 0.62
                    let startR = span * (0.10 + 0.26 * b)
                    let origin = CGPoint(x: cos(angle) * startR * 0.96, y: sin(angle) * startR * 0.44)
                    let len = span * (0.68 + 1.20 * c) * (k % 3 == 0 ? 1.14 : 0.86)
                    let steps = env.lowPower ? 4 : 5
                    var pts: [CGPoint] = [origin]
                    var dir = angle
                    var x = origin.x, y = origin.y
                    for s in 1...steps {
                        let (ja, jb, _) = hash3(line.index, wi, 200 + k * 7 + s, seed)
                        dir += (ja - 0.5) * 0.64
                        let stepLen = len / Double(steps) * (0.76 + 0.46 * jb)
                        x += cos(dir) * stepLen
                        y += sin(dir) * stepLen * 0.72
                        pts.append(CGPoint(x: x, y: y))
                    }
                    cracks.append(Crack(points: pts, delay: Double(k) * 0.034 + b * 0.075,
                                        width: k % 4 == 0 ? 1.0 : 0.72))
                    if k % 3 == 0, !env.lowPower {
                        let base = pts[min(2, pts.count - 1)]
                        var fa = angle + (b > 0.5 ? 0.64 : -0.64)
                        var fx = base.x, fy = base.y
                        var fpts: [CGPoint] = [base]
                        for s in 1...3 {
                            let (ja, jb, _) = hash3(line.index, wi, 400 + k * 5 + s, seed)
                            fa += (ja - 0.5) * 0.56
                            let sl = len * 0.21 * (0.68 + 0.62 * jb)
                            fx += cos(fa) * sl
                            fy += sin(fa) * sl * 0.74
                            fpts.append(CGPoint(x: fx, y: fy))
                        }
                        cracks.append(Crack(points: fpts, delay: Double(k) * 0.034 + 0.15, width: 0.56))
                    }
                }
                lineCracks.append(cracks)
            }
            wordCracks.append(lineCracks)
        }

        // Faint plate-wide crackle: long thin glaze fractures that predate the song.
        var plateCracks: [PlateCrack] = []
        let plateCount = env.lowPower ? 16 : (env.reduceMotion ? 18 : 28)
        for i in 0..<plateCount {
            let (a, b, c) = hash3(i, 901, 77, seed)
            let angle = a * 2 * .pi
            let r0 = 0.08 + 0.34 * b
            var x = cos(angle) * r0
            var y = sin(angle) * r0 * 0.82
            var dir = angle + (c - 0.5) * 0.8
            var pts: [CGPoint] = [CGPoint(x: x, y: y)]
            let steps = 6
            for s in 1...steps {
                let (ja, jb, _) = hash3(i, 920 + s, 91, seed)
                dir += (ja - 0.5) * 0.55
                let stepLen = (0.14 + 0.20 * b) * (0.76 + 0.42 * jb)
                x += cos(dir) * stepLen
                y += sin(dir) * stepLen * 0.84
                pts.append(CGPoint(x: x, y: y))
            }
            plateCracks.append(PlateCrack(points: pts, delay: (Double(i) / Double(max(plateCount, 1))) * 0.74,
                                          width: i % 5 == 0 ? 1.0 : 0.68))
        }

        let firstStart = layout.lines.first.map { $0.start - Self.enterLead }
        let lastEnd = layout.lines.last?.end ?? 0
        return Prepared(layout: layout, wordCracks: wordCracks, plateCracks: plateCracks,
                        palette: Palette(env), unit: unit, width: W, height: H,
                        firstStart: firstStart, lastEnd: lastEnd,
                        reduceMotion: env.reduceMotion, lowPower: env.lowPower, seed: seed)
    }

    // MARK: - View and demand

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas(colorMode: .extendedLinear) { ctx, _ in
            guard !p.layout.lines.isEmpty else { return }
            let beat = Self.beatPulse(t)
            let motion = env.reduceMotion ? 0.20 : 1.0
            let detail = env.reduceMotion ? 0.38 : (p.lowPower ? 0.62 : 1.0)
            let visible = p.layout.onStage(t, enter: Self.enterLead, exit: Self.exitTail)
            Self.drawBackdrop(&ctx, p: p, env: env, t: t, beat: beat)
            Self.drawPlate(&ctx, p: p, env: env, t: t, beat: beat, motion: motion, detail: detail,
                           visible: visible)
            for s in visible {
                Self.drawLine(s, p: p, env: env, t: t, beat: beat, motion: motion, detail: detail, ctx: &ctx)
            }
            Self.drawDust(&ctx, p: p, env: env, t: t, beat: beat, motion: motion, detail: detail)

            // Keep the window preview's bottom-left title readable over the glow.
            if env.surface == .preview && p.width >= 900 {
                ctx.drawLayer { l in
                    l.translateBy(x: 0, y: p.height)
                    l.scaleBy(x: 1, y: 0.36)
                    let reach = max(620 * max(p.unit, 0.8), p.height * 1.20)
                    let rect = CGRect(x: 0, y: -reach, width: reach, height: reach)
                    l.fill(Path(rect), with: .radialGradient(Gradient(stops: [
                        .init(color: RGBA(0.015, 0.012, 0.016, 0.86).color, location: 0),
                        .init(color: RGBA(0.015, 0.012, 0.016, 0.66).color, location: 0.42),
                        .init(color: RGBA(0.015, 0.012, 0.016, 0.26).color, location: 0.74),
                        .init(color: RGBA(0.015, 0.012, 0.016, 0).color, location: 1),
                    ]), center: .zero, startRadius: 0, endRadius: reach))
                }
            }
        }
        .frame(width: env.canvas.width, height: env.canvas.height)
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        guard let first = p.firstStart else { return .idle(until: nil) }
        if t < first { return .idle(until: first) }
        if t > p.lastEnd + Self.exitTail { return .idle(until: nil) }
        let i = p.layout.line(at: t, lead: 0.25)
        var active = false
        if i >= 0 {
            for j in max(0, i - 1)...i {
                let line = p.layout.lines[j]
                if line.words.contains(where: { t >= $0.start - 0.20 && t <= $0.end + 0.46 }) {
                    active = true
                    break
                }
            }
        }
        if active && !env.reduceMotion { return .animating(fps: env.lowPower ? 60 : 120) }
        return .animating(fps: env.reduceMotion ? 24 : (env.lowPower ? 36 : 60))
    }

    @inline(__always) static func beatPulse(_ t: Double) -> Double {
        let wave = 0.5 + 0.5 * cos(2 * Double.pi * (t * (bpm / 60.0)))
        return wave * wave * wave
    }

    // MARK: - Geometry

    static func plateRect(_ p: Prepared, env: StyleEnvironment) -> CGRect {
        let top = Double(env.topInset)
        let availH = max(p.height - top, 1)
        let cx = p.width * 0.5
        let cy = top + availH * 0.52
        let rx = p.width * 0.475
        let ry = min(availH * 0.475, max(rx * 0.78, availH * 0.30))
        return CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2)
    }

    static func partialPath(points: [CGPoint], progress: Double) -> Path {
        var path = Path()
        guard let first = points.first, progress > 0, points.count > 1 else { return path }
        path.move(to: first)
        let n = points.count - 1
        let q = clamp01(progress)
        let total = Double(n) * q
        let full = min(n, Int(floor(total)))
        if full > 0 {
            for i in 1...full { path.addLine(to: points[i]) }
        }
        if full < n {
            let frac = total - Double(full)
            if frac > 0.001 {
                let a = points[full], b = points[full + 1]
                path.addLine(to: CGPoint(x: a.x + (b.x - a.x) * frac, y: a.y + (b.y - a.y) * frac))
            }
        }
        return path
    }

    // MARK: - Backdrop

    static func drawBackdrop(_ ctx: inout GraphicsContext, p: Prepared, env: StyleEnvironment, t: Double, beat: Double) {
        let W = p.width, H = p.height
        let pal = p.palette
        ctx.fill(Path(CGRect(x: 0, y: 0, width: W, height: H)),
                 with: .linearGradient(Gradient(colors: [pal.bgTop.color, pal.bgBottom.color]),
                                       startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: W, y: H)))
        let rect = plateRect(p, env: env)
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let reach = max(W, H) * 0.78
        ctx.fill(Path(CGRect(x: 0, y: 0, width: W, height: H)),
                 with: .radialGradient(Gradient(stops: [
                    .init(color: pal.highlight.alpha(0.16 + 0.07 * beat).color, location: 0),
                    .init(color: pal.secondary.alpha(0.10 + 0.04 * beat).color, location: 0.48),
                    .init(color: pal.secondary.alpha(0).color, location: 1),
                 ]), center: center, startRadius: 0, endRadius: reach))
    }

    static func drawPlate(_ ctx: inout GraphicsContext, p: Prepared, env: StyleEnvironment, t: Double,
                          beat: Double, motion: Double, detail: Double, visible: [OnStage]) {
        let pal = p.palette
        let rect = plateRect(p, env: env)
        let cx = Double(rect.midX), cy = Double(rect.midY)
        let rx = Double(rect.width) * 0.5, ry = Double(rect.height) * 0.5
        let u = max(p.unit, 0.60)
        let reduce = p.reduceMotion

        // Soft shadow and outer halo under the platter.
        ctx.fill(Path(ellipseIn: rect.insetBy(dx: -rx * 0.035, dy: -ry * 0.075)),
                 with: .radialGradient(Gradient(colors: [pal.shadow.alpha(0.62).color,
                                                          pal.shadow.alpha(0.22).color, .clear]),
                                       center: CGPoint(x: cx, y: cy + ry * 0.07), startRadius: min(rx, ry) * 0.45,
                                       endRadius: max(rx, ry) * 1.22))

        ctx.drawLayer { layer in
            layer.clip(to: Path(ellipseIn: rect))

            // Deep ceramic glaze: lit upper-left, pooling dark toward the lower-right rim.
            layer.fill(Path(rect), with: .radialGradient(Gradient(stops: [
                .init(color: pal.ceramicLight.alpha(0.97).color, location: 0),
                .init(color: pal.ceramicMid.alpha(0.98).color, location: 0.38),
                .init(color: pal.ceramicDark.alpha(0.99).color, location: 0.78),
                .init(color: pal.bgBottom.alpha(1.0).color, location: 1),
            ]), center: CGPoint(x: cx - rx * 0.30, y: cy - ry * 0.38), startRadius: 0,
                endRadius: max(rx, ry) * 1.42))

            // Glaze pools: broad translucent washes in the album colours.
            let pools: [(Double, Double, Double, RGBA)] = [
                (-0.32, -0.24, 0.62, pal.glazeA),
                (0.28, 0.18, 0.70, pal.glazeB),
                (0.04, -0.42, 0.46, pal.highlight),
                (-0.44, 0.34, 0.44, pal.secondary),
            ]
            for (i, pool) in pools.enumerated() {
                let px = cx + pool.0 * rx + (reduce ? 0 : sin(t * 0.11 + Double(i) * 1.7) * rx * 0.018 * motion)
                let py = cy + pool.1 * ry + (reduce ? 0 : cos(t * 0.09 + Double(i) * 1.3) * ry * 0.018 * motion)
                let r = max(rx, ry) * pool.2 * (1 + 0.04 * beat)
                layer.fill(Path(ellipseIn: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)),
                           with: .radialGradient(Gradient(colors: [
                            pool.3.alpha(0.24 + 0.07 * beat).color,
                            pool.3.alpha(0.075).color,
                            pool.3.alpha(0).color,
                           ]), center: CGPoint(x: px, y: py), startRadius: 0, endRadius: r))
            }

            // Wheel-thrown throwing rings: faint concentric ellipses across the clay body.
            if !p.lowPower {
                let rings = 7
                for k in 1...rings {
                    let f = Double(k) / Double(rings + 1)
                    let rr = CGRect(x: cx - rx * f, y: cy - ry * f, width: rx * 2 * f, height: ry * 2 * f)
                    let alpha = (0.030 + 0.022 * Double(k % 2)) * (0.8 + 0.20 * beat)
                    layer.stroke(Path(ellipseIn: rr), with: .color(pal.porcelain.alpha(alpha).color),
                                 style: StrokeStyle(lineWidth: max(0.7, 1.15 * u)))
                }
            }

            // Plate-wide crackle and golden seams that slowly repair over the song.
            let firstStart = p.firstStart ?? -Self.enterLead
            let seal = smoothstep(firstStart - 0.5, p.lastEnd + 0.2, t)
            var darkCrack = Path(), goldCrack = Path()
            for c in p.plateCracks {
                let fullPts = c.points.map { CGPoint(x: cx + Double($0.x) * rx, y: cy + Double($0.y) * ry) }
                var full = Path()
                if let f = fullPts.first {
                    full.move(to: f)
                    for pt in fullPts.dropFirst() { full.addLine(to: pt) }
                }
                darkCrack.addPath(full)
                let q = clamp01((seal - c.delay * 0.55) / 0.55)
                if q > 0.002 {
                    goldCrack.addPath(partialPath(points: fullPts, progress: Ease.outCubic(q)))
                }
            }
            layer.stroke(darkCrack, with: .color(RGBA(0.025, 0.020, 0.020, 0.34).color),
                         style: StrokeStyle(lineWidth: max(0.65, 1.05 * u), lineCap: .round, lineJoin: .round))
            if !goldCrack.isEmpty {
                layer.drawLayer { l in
                    l.blendMode = .plusLighter
                    l.addFilter(.blur(radius: max(1.5, 3.0 * u)))
                    l.stroke(goldCrack, with: .color(pal.goldHot.alpha(0.24 + 0.16 * beat).color),
                             style: StrokeStyle(lineWidth: max(1.5, 2.4 * u), lineCap: .round, lineJoin: .round))
                }
                layer.stroke(goldCrack, with: .color(pal.goldHot.alpha(0.58 + 0.18 * beat).color),
                             style: StrokeStyle(lineWidth: max(0.65, 0.95 * u), lineCap: .round, lineJoin: .round))
            }

            // Glaze specular sheen, upper-left.
            let hx = cx - rx * 0.34, hy = cy - ry * 0.42
            let hr = min(rx, ry) * 0.62
            layer.fill(Path(ellipseIn: CGRect(x: hx - hr, y: hy - hr * 0.62, width: hr * 2, height: hr * 1.24)),
                       with: .radialGradient(Gradient(colors: [
                        pal.porcelain.alpha(0.24 + 0.05 * beat).color,
                        pal.porcelain.alpha(0.07).color,
                        pal.porcelain.alpha(0).color,
                       ]), center: CGPoint(x: hx, y: hy), startRadius: 0, endRadius: hr))
            if !reduce {
                let sweep = sin(t * 0.23) * 0.5 + 0.5
                let sx = cx + rx * (-0.55 + 1.10 * sweep)
                let sr = min(rx, ry) * 0.34
                layer.fill(Path(ellipseIn: CGRect(x: sx - sr * 0.55, y: cy - ry * 0.68, width: sr * 1.1, height: sr * 0.60)),
                           with: .radialGradient(Gradient(colors: [pal.porcelain.alpha(0.08).color, .clear]),
                                                 center: CGPoint(x: sx, y: cy - ry * 0.38), startRadius: 0, endRadius: sr))
            }
        }

        // Outer rim and inner lip catch the light like real stoneware.
        ctx.stroke(Path(ellipseIn: rect), with: .linearGradient(Gradient(stops: [
            .init(color: pal.porcelain.alpha(0.34 + 0.10 * beat).color, location: 0),
            .init(color: pal.highlight.alpha(0.22).color, location: 0.42),
            .init(color: pal.shadow.alpha(0.70).color, location: 1),
        ]), startPoint: CGPoint(x: rect.minX, y: rect.minY), endPoint: CGPoint(x: rect.maxX, y: rect.maxY)),
                   lineWidth: max(2.0, 5.0 * u))
        let inner = rect.insetBy(dx: rx * 0.028, dy: ry * 0.032)
        ctx.stroke(Path(ellipseIn: inner), with: .color(pal.goldHot.alpha(0.20 + 0.06 * beat).color),
                   lineWidth: max(0.8, 1.4 * u))
        _ = (detail, visible.count)
    }

    // MARK: - Lines, cracks and gold-leaf words

    static func drawLine(_ s: OnStage, p: Prepared, env: StyleEnvironment, t: Double, beat: Double,
                         motion: Double, detail: Double, ctx: inout GraphicsContext) {
        let line = s.line
        let lineOpacity = s.presence
        guard lineOpacity > 0.004 else { return }
        let pal = p.palette
        let layout = p.layout
        let W = p.width, H = p.height
        let top = Double(env.topInset)
        let availH = max(H - top, 1)
        let baseCy = top + availH * 0.52
        let cy = baseCy + s.shift(layout.lineHeight * 0.60)
        let cx = W * 0.5
        let fs = layout.fontSize
        let u = max(p.unit, 0.66)
        let reduce = p.reduceMotion
        let plate = plateRect(p, env: env)
        let lineEnergy = min(1.6, EffectTiming.energy(line, at: t, decay: 0.42))

        // Cracks live on the ceramic, so they are clipped to the platter.
        var crackPath = Path()
        if line.index < p.wordCracks.count {
            let byWord = p.wordCracks[line.index]
            for (wi, w) in line.words.enumerated() where wi < byWord.count {
                let o = layout.origin(line, w, cx: cx, cy: cy)
                let wc = CGPoint(x: o.x + w.width * 0.5, y: o.y)
                let age = t - w.start
                let birth = exp(-max(age, 0) / 0.50) * smoothstep(-0.08, 0.05, age)
                let duration = max(0.30, 0.64 - 0.16 * lineEnergy - 0.05 * birth)
                for c in byWord[wi] {
                    let q = clamp01((t - (w.start - 0.12) - c.delay * 0.32) / duration)
                    if q <= 0.002 { continue }
                    let pts = c.points.map { CGPoint(x: wc.x + $0.x, y: wc.y + $0.y) }
                    crackPath.addPath(partialPath(points: pts, progress: Ease.outCubic(q)))
                }
            }
        }
        if !crackPath.isEmpty {
            ctx.drawLayer { layer in
                layer.clip(to: Path(ellipseIn: plate))
                layer.opacity = lineOpacity
                // Molten gold halo in the seams.
                layer.drawLayer { l in
                    l.blendMode = .plusLighter
                    l.addFilter(.blur(radius: max(2.4, 5.2 * u)))
                    l.stroke(crackPath,
                             with: .color(pal.goldHot.alpha(min(1, 0.32 + 0.20 * lineEnergy + 0.12 * beat)).color),
                             style: StrokeStyle(lineWidth: max(2.2, 4.2 * u), lineCap: .round, lineJoin: .round))
                }
                // Deep metal edge, then the bright molten core.
                layer.stroke(crackPath, with: .color(pal.goldDeep.alpha(0.90).color),
                             style: StrokeStyle(lineWidth: max(1.7, 2.7 * u), lineCap: .round, lineJoin: .round))
                layer.stroke(crackPath, with: .linearGradient(Gradient(stops: [
                    .init(color: pal.goldDeep.alpha(0.92).color, location: 0),
                    .init(color: pal.goldHot.alpha(0.98).color, location: 0.48),
                    .init(color: pal.goldWhite.alpha(0.98).color, location: 1),
                ]), startPoint: CGPoint(x: plate.minX, y: plate.minY), endPoint: CGPoint(x: plate.maxX, y: plate.maxY)),
                             style: StrokeStyle(lineWidth: max(0.85, 1.45 * u), lineCap: .round, lineJoin: .round))
            }
        }

        // Words: porcelain before they are sung; gold leaf pops in with a spring scale and flare.
        var sparkPath = Path()
        for (wi, w) in line.words.enumerated() {
            let word = w
            let o = layout.origin(line, w, cx: cx, cy: cy)
            let glyphs = layout.glyphs(line, wi, at: o)
            guard !glyphs.isEmpty else { continue }
            let wc = CGPoint(x: o.x + w.width * 0.5, y: o.y)
            let age = t - word.start
            let appear = smoothstep(word.start - 0.30, word.start + 0.08, t)
            guard appear > 0.002 else { continue }
            let nextStart = wi + 1 < line.words.count ? min(line.words[wi + 1].start, line.end) : line.end
            let active = smoothstep(-0.08, 0.10, age) *
                (1 - smoothstep(max(word.end, word.start + 0.16) - 0.05, max(word.end, word.start + 0.16) + 0.26, t))
            let flare = max(0, exp(-max(age, 0) * 4.9) - 0.045) / 0.955
            let spring = min(max(Ease.spring(age + 0.10, response: 0.44, damping: 0.56), 0), 1.24)
            let scale = 0.56 + 0.44 * spring + 0.060 * flare + 0.025 * active
            _ = nextStart

            // Warm halo behind the active word.
            let haloR = max(w.width * 0.88, fs * 2.6)
            let haloA = (0.08 + 0.24 * active + 0.17 * flare + 0.08 * beat * active) * lineOpacity
            if haloA > 0.01 {
                ctx.fill(Path(ellipseIn: CGRect(x: wc.x - haloR, y: wc.y - haloR * 0.56,
                                                width: haloR * 2, height: haloR * 1.12)),
                         with: .radialGradient(Gradient(colors: [
                            pal.goldHot.alpha(min(1, haloA)).color,
                            pal.highlight.alpha(min(1, haloA * 0.5)).color,
                            pal.highlight.alpha(0).color,
                         ]), center: wc, startRadius: 0, endRadius: haloR))
            }

            let started = smoothstep(-0.08, 0.04, age)
            let progress: Double = age < -0.06 ? 0 : clamp01((t - word.start + 0.05) / max(word.end - word.start, 0.14))

            var g = ctx
            g.opacity = lineOpacity * appear
            g.translateBy(x: wc.x, y: wc.y)
            g.scaleBy(x: scale, y: scale)
            g.translateBy(x: -wc.x, y: -wc.y)

            // Soft contact shadow separates gold from the ceramic.
            g.fill(glyphs.offsetBy(dx: 0, dy: fs * 0.048), with: .color(.black.opacity(0.50)))

            // Unlit porcelain ghost.
            let unlit = pal.porcelain.mix(pal.ceramicDark, 0.22)
            let unlitA = (0.36 + 0.20 * started) * (1 - 0.25 * active)
            g.fill(glyphs, with: .color(unlit.alpha(unlitA).color))

            if progress > 0.001 {
                var l = g
                if progress < 0.999 {
                    let edge = o.x - fs * 0.16 + (w.width + fs * 0.32) * progress
                    l.clipToLayer { mask in
                        mask.fill(Path(CGRect(x: o.x - fs * 0.5, y: o.y - fs * 3,
                                              width: max(0, edge - (o.x - fs * 0.5)), height: fs * 6)),
                                  with: .linearGradient(Gradient(colors: [.white, .white, .clear]),
                                                        startPoint: CGPoint(x: max(o.x - fs * 0.5, edge - fs * 0.22), y: 0),
                                                        endPoint: CGPoint(x: edge + fs * 0.02, y: 0)))
                    }
                }
                // Bloom around the molten word.
                let bloom = (0.18 + 0.36 * active + 0.34 * flare) * (0.86 + 0.22 * beat)
                if bloom > 0.02, !reduce {
                    l.drawLayer { gl in
                        gl.blendMode = .plusLighter
                        gl.addFilter(.blur(radius: max(1.8, fs * 0.16)))
                        gl.fill(glyphs, with: .color(pal.goldHot.alpha(min(1, bloom)).color))
                    }
                }
                // Gold-leaf gradient fill.
                l.fill(glyphs, with: .linearGradient(Gradient(stops: [
                    .init(color: pal.goldWhite.alpha(0.99).color, location: 0),
                    .init(color: pal.goldWhite.mix(pal.goldHot, 0.45).alpha(0.99).color, location: 0.24),
                    .init(color: pal.goldHot.alpha(0.99).color, location: 0.55),
                    .init(color: pal.goldDeep.mix(pal.highlight, 0.34).alpha(0.99).color, location: 1),
                ]), startPoint: CGPoint(x: o.x, y: o.y - fs * 0.55),
                    endPoint: CGPoint(x: o.x + w.width, y: o.y + fs * 0.55)))
                // Bright leaf glint on the top-left face of the letters.
                l.fill(glyphs, with: .color(pal.goldWhite.alpha(min(1, 0.12 + 0.18 * active + 0.12 * beat + 0.20 * flare)).color))
                l.stroke(glyphs, with: .color(pal.goldWhite.mix(pal.goldHot, 0.35).alpha(0.24 + 0.12 * started).color),
                         style: StrokeStyle(lineWidth: max(0.55, fs * 0.018), lineJoin: .round))
            }

            // Gold sparks thrown off the crack birth.
            if !reduce, age >= 0, age < 0.86 {
                let burst = clamp01(age / 0.86)
                let decay = (1 - burst) * (1 - burst) * appear * lineOpacity
                let reach = Ease.outCubic(burst) * max(w.width * 0.95, fs * 2.4)
                let count = max(4, Int(16 * detail))
                for k in 0..<count {
                    let (a, b, c) = hash3(line.index, wi, 600 + k, p.seed)
                    let ang = a * 2 * .pi + Double(wi) * 0.9
                    let dist = reach * (0.35 + 0.65 * b)
                    let px = wc.x + cos(ang) * dist
                    let py = wc.y + sin(ang) * dist * 0.68 + burst * burst * fs * 0.30
                    let pr = max(0.55, (k % 4 == 0 ? 0.135 : 0.070) * fs * (0.8 + 0.5 * c))
                    if decay > 0.02 {
                        sparkPath.addEllipse(in: CGRect(x: px - pr, y: py - pr, width: pr * 2, height: pr * 2))
                    }
                }
            }
        }
        if !sparkPath.isEmpty {
            ctx.drawLayer { l in
                l.blendMode = .plusLighter
                l.opacity = lineOpacity
                l.fill(sparkPath, with: .color(pal.goldWhite.alpha(0.82).color))
                l.fill(sparkPath, with: .color(pal.goldHot.alpha(0.48).color))
            }
        }
        _ = motion
    }

    // MARK: - Gold dust

    static func drawDust(_ ctx: inout GraphicsContext, p: Prepared, env: StyleEnvironment, t: Double,
                         beat: Double, motion: Double, detail: Double) {
        let pal = p.palette
        let rect = plateRect(p, env: env)
        let cx = Double(rect.midX), cy = Double(rect.midY)
        let rx = Double(rect.width) * 0.5, ry = Double(rect.height) * 0.5
        let count = max(8, Int((p.reduceMotion ? 18 : 52) * detail))
        var warm = Path(), bright = Path()
        let field = p.lowPower ? 3.0 : 4.6
        for i in 0..<count {
            let (a, b, c) = hash3(i, 811, 37, p.seed)
            let ang = a * 2 * .pi
            let dist = sqrt(b) * 0.88
            let baseX = cx + cos(ang) * dist * rx
            let baseY = cy + sin(ang) * dist * ry
            let driftT: Double = p.reduceMotion ? 0 : t
            let drift = driftT * motion
            let dxPhase = drift * (0.18 + 0.24 * c) + a * 17
            let dx = sin(dxPhase) * rx * 0.035
            let dyPhase = drift * (0.13 + 0.19 * b) + c * 13
            let fall = (t * 0.02 * field * motion + b).truncatingRemainder(dividingBy: 1)
            let dy = cos(dyPhase) * ry * 0.045 - fall * ry * 0.05
            let twWave = pow(max(0, sin(t * (0.8 + 1.5 * c) + a * 21)), 2.0)
            let twBase = 0.45 + 0.55 * twWave
            let tw: Double = p.reduceMotion ? 0.65 : twBase
            let alpha = (0.20 + 0.42 * c * c) * tw * (0.72 + 0.32 * beat)
            guard alpha > 0.02 else { continue }
            let radiusBase = 0.50 + 1.70 * c * c
            let r = max(0.55, radiusBase * max(p.unit, 0.55))
            let px = min(max(baseX + dx, rect.minX + 4), rect.maxX - 4)
            let py = min(max(baseY + dy, rect.minY + 4), rect.maxY - 4)
            let e = CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)
            if c > 0.62 { bright.addEllipse(in: e) } else { warm.addEllipse(in: e) }
        }
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            l.addFilter(.blur(radius: max(1.2, 2.8 * max(p.unit, 0.55))))
            l.fill(warm, with: .color(pal.dust.alpha(0.34 + 0.12 * beat).color))
            l.fill(bright, with: .color(pal.goldWhite.alpha(0.42 + 0.14 * beat).color))
        }
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            l.fill(warm, with: .color(pal.goldHot.alpha(0.42).color))
            l.fill(bright, with: .color(pal.goldWhite.alpha(0.62).color))
        }
    }
}
