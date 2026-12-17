import SwiftUI
import AppKit

/// Curved lancets and jewel bands form a rose window. Each syllable sends
/// a wave through the panes. The tracery is prepared once per surface.
struct StainedGlassStyle: LyricStyle {
    struct Shard: Sendable {
        let path: Path
        let center: CGPoint
        let slot: Int
        let tone: Double
        let bias: Double
    }

    struct Glint: Sendable {
        let x: Double
        let y: Double
        let phase: Double
        let size: Double
        let tone: Double
    }

    struct Beam: Sendable {
        let angle: Double
        let halfWidth: Double
        let phase: Double
        let speed: Double
        let tone: Int
        let strength: Double
    }

    struct Mote: Sendable {
        let x: Double
        let y: Double
        let phase: Double
        let speed: Double
        let size: Double
        let tone: Double
    }

    struct Palette: Sendable {
        let shadow, surface, light, primary, secondary, rose, teal, gold, white, deep: RGBA
        let jewels: [RGBA]

        init(_ env: StyleEnvironment) {
            let h = env.colors.highlight.alpha(1).saturated(0.62, value: 1)
            let rawSecond = env.colors.secondary.alpha(1)
            let bg = env.albumBackground
            let sh = (bg?.shadow ?? RGBA(0.035, 0.030, 0.060)).alpha(1)
            let su = (bg?.surface ?? RGBA(0.085, 0.070, 0.130)).alpha(1)
            let li = (bg?.light ?? RGBA(0.52, 0.47, 0.62)).alpha(1)
            let second = rawSecond.luminance < 0.16
                ? h.hueShifted(0.42).saturated(0.58, value: 0.98)
                : rawSecond.saturated(0.55, value: 1)
            shadow = sh
            surface = su
            light = li
            primary = h
            secondary = second
            rose = h.hueShifted(-0.075).saturated(0.60, value: 1)
            teal = second.hueShifted(0.06).saturated(0.55, value: 1)
            gold = RGBA(1.0, 0.83, 0.45).mix(h, 0.24)
            white = RGBA(0.985, 0.965, 0.925)
            deep = RGBA(0.008, 0.009, 0.028).mix(sh, 0.085)
            jewels = [RGBA(0.11,0.28,0.98).mix(h,0.20), RGBA(0.03,0.87,0.88).mix(second,0.20),
                      RGBA(0.96,0.055,0.24).mix(rose,0.30), RGBA(0.66,0.22,1).mix(h,0.32),
                      RGBA(1,0.65,0.12).mix(gold,0.27), RGBA(0.05,0.71,0.43).mix(second,0.30)]
        }
    }

    struct MosaicPane: Sendable {
        let path: Path
        let center: CGPoint
        let slot: Int
        let xNorm: Double
        let tone: Double
    }

    struct WordMosaic: Sendable {
        let panes: [MosaicPane]
        let leadPath: Path
    }

    struct Prepared: Sendable {
        let layout: EffectLayout
        let wordMosaics: [[WordMosaic]]
        let palette: Palette
        let shards: [Shard]
        let dimPaths: [Path]
        let leadPath: Path
        let rings: [Path]
        let beams: [Beam]
        let motes: [Mote]
        let glints: [Glint]
        let width: Double
        let height: Double
        let unit: Double
        let center: CGPoint
        let radius: Double
        let fontSize: Double
        let seed: UInt64
    }

    static let enterLead = 0.55
    static let exitTail = 0.95

    // MARK: - Preparation

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let full = env.surface == .fullScreen
        let unit = max(min(W / 1512, H / 560, Double(env.maxContentScale)), 0.18)
        let top = Double(env.topInset)
        let center = CGPoint(x: W * 0.5, y: top + (H - top) * 0.52)
        let dx = max(center.x, W - center.x)
        let dy = max(center.y, H - center.y)
        let radius = sqrt(dx * dx + dy * dy) * 1.06
        let palette = Palette(env)

        // Sculpted heavy Roman serif cathedral typography built from diagonal jewel-cut stained glass.
        var fontEnv = env
        if fontEnv.font == .sfPro { fontEnv.font = .newYork }
        let base: Double = full ? 98 : 82
        let layout = EffectBuilder.build(.aurora, tl, env: fontEnv,
                                         options: .init(baseSize: base, wrap: 0.76, lineSpacing: 1.18, weight: .black),
                                         spans: { _ in [] })

        // Build per-word Gothic diamond & lancet mosaic cells + diagonal leaded cames.
        let fsLayout = layout.fontSize
        var wordMosaics: [[WordMosaic]] = []
        wordMosaics.reserveCapacity(layout.lines.count)
        for line in layout.lines {
            var list: [WordMosaic] = []
            list.reserveCapacity(line.words.count)
            for (wi, w) in line.words.enumerated() {
                let shape = layout.shape(line, wi)
                var panes: [MosaicPane] = []
                var leads = Path()
                let totalW = max(1, w.width)
                let halfH = fsLayout * 0.58
                let letters = shape?.letters ?? []
                if letters.isEmpty {
                    var fullQuad = Path()
                    fullQuad.addRect(CGRect(x: 0, y: -halfH, width: totalW, height: halfH * 2))
                    panes.append(MosaicPane(path: fullQuad, center: CGPoint(x: totalW * 0.5, y: 0), slot: wi % 6, xNorm: 0.5, tone: 0.7))
                } else {
                    for (li, letter) in letters.enumerated() {
                        let x0 = letter.x0 - fsLayout * 0.04
                        let x1 = letter.x1 + fsLayout * 0.04
                        let (ha, hb, hc) = hash3(line.index, wi * 29 + li, 0x91A5, env.seed)
                        let midX = x0 + (x1 - x0) * (0.36 + 0.28 * ha)
                        let midY = (hb - 0.5) * halfH * 0.52
                        let apex = CGPoint(x: midX + (hc - 0.5) * (x1 - x0) * 0.26, y: -halfH)
                        let nadir = CGPoint(x: midX - (hc - 0.5) * (x1 - x0) * 0.26, y: halfH)
                        let tlCorner = CGPoint(x: x0, y: -halfH)
                        let trCorner = CGPoint(x: x1, y: -halfH)
                        let blCorner = CGPoint(x: x0, y: halfH)
                        let brCorner = CGPoint(x: x1, y: halfH)
                        let leftShoulder = CGPoint(x: x0, y: midY - halfH * (0.28 + 0.16 * ha))
                        let rightShoulder = CGPoint(x: x1, y: midY - halfH * (0.22 + 0.16 * hc))
                        let leftKnee = CGPoint(x: x0, y: midY + halfH * (0.26 + 0.14 * hb))
                        let rightKnee = CGPoint(x: x1, y: midY + halfH * (0.22 + 0.16 * ha))
                        let centerPt = CGPoint(x: midX, y: midY)
                        // Diagonal faceted diamond & lancet panes inside each letterform (no boxy grid!).
                        let polys: [[CGPoint]] = [
                            [tlCorner, apex, leftShoulder],
                            [apex, centerPt, leftShoulder],
                            [apex, trCorner, rightShoulder],
                            [apex, rightShoulder, centerPt],
                            [leftShoulder, centerPt, leftKnee],
                            [rightShoulder, rightKnee, centerPt],
                            [leftKnee, centerPt, nadir, blCorner],
                            [centerPt, rightKnee, brCorner, nadir],
                        ]
                        for (qi, pts) in polys.enumerated() {
                            var p = Path()
                            p.move(to: pts[0])
                            for pt in pts.dropFirst() { p.addLine(to: pt) }
                            p.closeSubpath()
                            leads.addPath(p)
                            let box = p.boundingRect
                            let slot = (li * 2 + qi * 3 + wi) % 6
                            panes.append(MosaicPane(path: p, center: CGPoint(x: box.midX, y: box.midY),
                                                    slot: slot, xNorm: clamp01(box.midX / totalW),
                                                    tone: 0.40 + 0.60 * hash3(li, qi, line.index, env.seed).0))
                        }
                    }
                }
                list.append(WordMosaic(panes: panes, leadPath: leads))
            }
            wordMosaics.append(list)
        }

        var rng = SeededRandom(env.seed, 0x57A1ED)
        var shards = [Shard](), glints = [Glint]()
        var dimPaths = Array(repeating: Path(), count: palette.jewels.count)
        var leadPath = Path(), rings = [Path]()
        let bounds = CGRect(x: 0, y: 0, width: W, height: H)
        let rose = min(W * 0.46, H * 0.61)
        let petals = 12
        let step = 2 * Double.pi / Double(petals)

        func polar(_ r: Double, _ angle: Double) -> CGPoint {
            CGPoint(x: center.x + cos(angle) * r * rose, y: center.y + sin(angle) * r * rose)
        }
        func add(_ path: Path, _ slot: Int, main: Bool = false) {
            let box = path.boundingRect
            guard box.intersects(bounds) else { return }
            let c = CGPoint(x: box.midX, y: box.midY)
            let bias = hypot(c.x - center.x, c.y - center.y) / max(1, radius)
            let tone = rng.range(0.25, 1)
            dimPaths[slot].addPath(path)
            leadPath.addPath(path)
            if main { rings.append(path) }
            shards.append(Shard(path: path, center: c, slot: slot, tone: tone, bias: bias))
        }

        // Each band is a closed annulus. Both adjacent panels use exactly
        // the same arc, so no background bleeds through the lead.
        func band(_ inner: Double, _ outer: Double, _ n: Int, _ colors: [Int], _ offset: Double = 0) {
            for i in 0..<n {
                let a = offset + Double(i) * 2 * .pi / Double(n)
                let b = offset + Double(i + 1) * 2 * .pi / Double(n)
                var glass = Path()
                glass.move(to: polar(inner, a))
                glass.addLine(to: polar(outer, a))
                glass.addArc(center: center, radius: outer * rose, startAngle: .radians(a), endAngle: .radians(b), clockwise: false)
                glass.addLine(to: polar(inner, b))
                if inner > 0 {
                    glass.addArc(center: center, radius: inner * rose, startAngle: .radians(b), endAngle: .radians(a), clockwise: true)
                }
                glass.closeSubpath()
                add(glass, colors[i % colors.count])
            }
        }
        band(0, 0.25, 12, [0, 3])
        band(0.25, 0.32, 36, [4, 2, 4, 1, 0, 1])
        band(0.32, 0.91, petals, [0, 3], -step / 2)
        band(0.91, 0.965, 72, [1, 0, 1, 4, 2, 4])
        band(0.965, 1.055, 48, [2, 3, 0, 3], step / 8)
        band(1.055, 1.64, 24, [0,3,0,5], -step / 4)
        band(1.64, 1.73, 72, [4,2,4,1,0,1])
        if radius > 1.73 * rose {
            band(1.73, max(2.50, radius / max(1, rose) + 0.1), 48, [0, 3, 0, 2, 0, 5])
        }
        for r in [0.25, 0.32, 0.91, 0.965, 1.055, 1.64, 1.73] {
            let d = rose * r
            rings.append(Path(ellipseIn: CGRect(x: center.x-d, y: center.y-d, width: 2*d, height: 2*d)))
        }

        func lancet(_ base: Double, _ top: Double, _ width: Double, _ angle: Double, _ slot: Int, _ strong: Bool) {
            let a = polar(base, angle), b = polar(top, angle)
            let span = top - base
            let left = polar(base + span * 0.45, angle - width)
            let right = polar(base + span * 0.45, angle + width)
            var path = Path()
            path.move(to: a)
            path.addCurve(to: b, control1: left, control2: polar(top - span * 0.20, angle - width))
            path.addCurve(to: a, control1: polar(top - span * 0.20, angle + width), control2: right)
            path.closeSubpath()
            add(path, slot, main: strong)
        }
        for i in 0..<petals {
            let angle = Double(i) * step
            let even = i.isMultiple(of: 2)
            lancet(0.32, 0.91, step * 0.52, angle, even ? 2 : 1, true)
            lancet(0.39, 0.85, step * 0.33, angle, even ? 4 : 5, false)
            lancet(0.45, 0.78, step * 0.155, angle, even ? 2 : 1, false)
            lancet(0.59, 0.90, step * 0.12, angle + step / 2, 4, false)
            lancet(0, 0.25, step * 0.47, angle, even ? 1 : 4, false)
            for k in 0..<2 {
                let side = angle + step * 0.5 * Double(k)
                lancet(1.055, 1.64, step * 0.285, side, k == 0 ? 2 : 1, true)
                lancet(1.13, 1.56, step * 0.17, side, k == 0 ? 4 : 0, false)
                let v = polar(1.005, side)
                let r = rose * 0.028
                add(Path(ellipseIn: CGRect(x: v.x - r, y: v.y - r, width: r*2, height: r*2)), k == 0 ? 4 : 1)
            }
            for r in [0.32, 0.91, 1.055, 1.64] {
                let v = polar(r, angle)
                if bounds.contains(v) {
                    glints.append(Glint(x: v.x, y: v.y, phase: rng.range(0, 2 * .pi), size: rng.range(1,2.2), tone: rng.unit()))
                }
            }
        }
        // Sunbeams radiating from the centre of the rose window.
        let beamCount = env.reduceMotion ? 3 : (env.lowPower ? 4 : 6)
        var beams: [Beam] = []
        beams.reserveCapacity(beamCount)
        for i in 0..<beamCount {
            let angle = Double(i) / Double(beamCount) * 2 * .pi + rng.range(-0.20, 0.20)
            beams.append(Beam(angle: angle,
                              halfWidth: rng.range(0.050, 0.105),
                              phase: rng.range(0, 2 * .pi),
                              speed: rng.range(0.14, 0.34),
                              tone: i % 3,
                              strength: rng.range(0.62, 1.0)))
        }

        // Dust caught in the light.
        let moteCount = env.surface == .preview ? 20 : (env.lowPower ? 18 : (env.reduceMotion ? 14 : 38))
        var motes: [Mote] = []
        motes.reserveCapacity(moteCount)
        for _ in 0..<moteCount {
            motes.append(Mote(x: rng.range(0.04, 0.96), y: rng.range(0.04, 0.96),
                              phase: rng.range(0, 2 * .pi), speed: rng.range(0.16, 0.52),
                              size: rng.range(0.55, 1.85), tone: rng.unit()))
        }

        return Prepared(layout: layout, wordMosaics: wordMosaics, palette: palette, shards: shards, dimPaths: dimPaths,
                        leadPath: leadPath, rings: rings, beams: beams, motes: motes, glints: glints,
                        width: W, height: H, unit: unit, center: center, radius: radius,
                        fontSize: layout.fontSize, seed: env.seed)
    }

    // MARK: - View & demand

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas(colorMode: .extendedLinear) { ctx, _ in
            Self.draw(&ctx, p: p, t: t, env: env)
        }
        .frame(width: env.canvas.width, height: env.canvas.height)
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        guard let first = p.layout.lines.first, let last = p.layout.lines.last else { return .idle(until: nil) }
        if t < first.start - Self.enterLead { return .idle(until: first.start - Self.enterLead) }
        if t > last.end + Self.exitTail { return .idle(until: nil) }
        let idx = p.layout.line(at: t, lead: Self.enterLead)
        guard idx >= 0, idx < p.layout.lines.count else {
            return .idle(until: p.layout.lines.first { $0.start - Self.enterLead > t }.map { $0.start - Self.enterLead })
        }
        let line = p.layout.lines[idx]
        let active = line.words.contains { t >= $0.start - 0.22 && t <= $0.end + 0.42 }
        if active { return .animating(fps: env.reduceMotion ? 30 : (env.lowPower ? 60 : 120)) }
        return .animating(fps: env.reduceMotion ? 24 : (env.lowPower ? 30 : 60))
    }

    // MARK: - Frame

    private struct WordLight {
        let line: ELine
        let wordIndex: Int
        let word: EWord
        let origin: CGPoint
        let center: CGPoint
        let presence: Double
        let heat: Double
        let burst: Double
        let active: Double
        let age: Double
        let progress: Double
        let shift: Double
    }

    @MainActor
    private static func draw(_ ctx: inout GraphicsContext, p: Prepared, t: Double, env: StyleEnvironment) {
        let W = p.width, H = p.height, u = max(p.unit, 0.55)
        let pal = p.palette
        let reduce = env.reduceMotion
        let motion = reduce ? 0.30 : 1.0
        let cy = p.center.y
        let dyn = env.dynamics ?? VisualDynamics()
        let beat = min(1.25, max(EffectTiming.energy(p.layout, at: t, decay: 0.22), dyn.hit * 0.90 + dyn.bass * 0.45))
        let energy = min(1.65, max(EffectTiming.energy(p.layout, at: t, decay: 0.44), dyn.level * 1.15))

        // Visible lyric lines (oldest first) and the per-word light state used by both the glass
        // and the glyphs.
        var visible: [OnStage] = []
        var lights: [[WordLight]] = []
        for st in p.layout.onStage(t, enter: Self.enterLead, exit: Self.exitTail) {
            let line = st.line
            let presence = LineHandoff.show(appear: st.appear, leave: st.leave)
            let shift = reduce ? 0 : st.shift(p.layout.lineHeight * 0.42)
            var rowLights: [WordLight] = []
            rowLights.reserveCapacity(line.words.count)
            for (wi, w) in line.words.enumerated() {
                let o = p.layout.origin(line, w, cx: W * 0.5, cy: cy)
                let origin = CGPoint(x: o.x, y: o.y + shift)
                let center = CGPoint(x: origin.x + w.width * 0.5, y: origin.y)
                let age = t - w.start
                let ignite = Attack.light(age, tau: 0.037)
                let keep = 0.52 + 0.48 * exp(-max(age, 0) / 1.2)
                let burst = ignite * exp(-max(age, 0) / 0.34)
                let active = smoothstep(-0.08, 0.06, age) *
                    (1 - smoothstep(max(w.end, w.start + 0.16), max(w.end, w.start + 0.16) + 0.26, t))
                rowLights.append(WordLight(
                    line: line, wordIndex: wi, word: w, origin: origin, center: center,
                    presence: presence, heat: ignite * keep * presence, burst: burst * presence,
                    active: active * presence, age: age, progress: w.progress(at: t), shift: shift
                ))
            }
            visible.append(st)
            lights.append(rowLights)
        }

        // 1. Deep stone / dark glass ground.
        let fullRect = CGRect(x: 0, y: 0, width: W, height: H)
        ctx.fill(Path(fullRect), with: .linearGradient(
            Gradient(colors: [pal.deep.color, pal.shadow.mix(pal.surface, 0.32).color, pal.deep.color]),
            startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: H)))

        // Soft cathedral backlight behind the rose: rich backlit jewel glow that breathes with beats.
        let backR = max(W, H) * (0.62 + 0.045 * beat + 0.035 * min(energy, 1.2))
        ctx.fill(Path(fullRect), with: .radialGradient(
            Gradient(colors: [pal.gold.mix(pal.white, 0.28).alpha(0.24 + 0.12 * beat + 0.08 * energy).color,
                              pal.primary.alpha(0.18 + 0.10 * beat + 0.06 * energy).color,
                              pal.secondary.alpha(0.09 + 0.05 * beat).color, .clear]),
            center: p.center, startRadius: 0, endRadius: backR))

        // Deep cobalt shadows and transmitted cathedral sunlight.
        let detail = env.lowPower ? 0.84 : 1.0
        for (slot,path) in p.dimPaths.enumerated() {
            let jewel = pal.jewels[slot]
            ctx.fill(path, with: .color(pal.deep.mix(jewel, 0.48).color))
        }
        let waves = lights.flatMap { $0 }.filter { $0.age >= -0.05 && $0.age < 1.35 && $0.presence > 0.005 }
        for shard in p.shards {
            var lit = 0.0
            for l in waves {
                let r = hypot(shard.center.x - l.center.x, shard.center.y - l.center.y) / max(1, p.radius)
                let elapsed = l.age - r * 0.48
                if elapsed >= 0 {
                    let intensity = Attack.light(elapsed, tau: 0.038) * exp(-elapsed / 0.34)
                    let sustained = 0.36 * l.active * exp(-r * 3.8)
                    lit = max(lit, l.presence * max(intensity, sustained) * (1 - smoothstep(1.02, 1.35, l.age)))
                }
            }
            let radialWash = max(0, 1 - shard.bias * 1.15) * (0.14 + 0.16 * beat)
            let totalLit = min(1.0, lit * 0.92 + radialWash)
            let jewel = pal.jewels[shard.slot]
            let core = jewel.mix(pal.white, 0.16 + totalLit * 0.56).mix(pal.gold, totalLit * 0.14)
            let glass = pal.deep.mix(jewel, 0.52 + 0.32 * totalLit)
            let box = shard.path.boundingRect
            let start = CGPoint(x: box.minX, y: box.minY)
            let end = CGPoint(x: box.maxX, y: box.maxY)
            let luminance = (0.72 + 0.24 * shard.tone - 0.22 * shard.bias + 0.52 * totalLit) * detail
            let middle = glass.mix(core, min(1, luminance))
            ctx.fill(shard.path, with: .linearGradient(Gradient(colors: [
                glass.color, middle.color, glass.mix(core, min(1, 0.46 + totalLit * 0.58)).color, glass.color
            ]), startPoint: start, endPoint: end))
        }

        // 4. Cathedral sunbeams pouring radially through the glass.
        let beamTones = [pal.primary, pal.secondary, pal.gold]
        let beamAlpha = (0.12 + 0.13 * beat + 0.08 * energy) * (env.lowPower ? 0.78 : 1.0)
        ctx.drawLayer { rays in
            rays.blendMode = .plusLighter
            for beam in p.beams {
                let a = beam.angle + (reduce ? 0 : sin(t * beam.speed + beam.phase) * 0.16) * motion
                let spread = beam.halfWidth * (1.28 + 0.14 * beat)
                let len = p.radius * 1.48
                let mid = CGPoint(x: p.center.x + cos(a) * len, y: p.center.y + sin(a) * len)
                let tipL = CGPoint(x: p.center.x + cos(a - spread) * len, y: p.center.y + sin(a - spread) * len)
                let tipR = CGPoint(x: p.center.x + cos(a + spread) * len, y: p.center.y + sin(a + spread) * len)
                var path = Path()
                path.move(to: p.center)
                path.addLine(to: tipL)
                path.addLine(to: tipR)
                path.closeSubpath()
                let tone = beamTones[beam.tone % beamTones.count]
                let a0 = beamAlpha * beam.strength * (reduce ? 0.72 : 1.0)
                rays.fill(path, with: .linearGradient(
                    Gradient(colors: [tone.mix(pal.white, 0.34).alpha(min(1, a0 * 1.15)).color,
                                      tone.alpha(a0 * 0.50).color, .clear]),
                    startPoint: p.center, endPoint: mid))
            }
        }

        // 5. Lead came, structural rose rings, then dancing dust motes and glints.
        ctx.stroke(p.leadPath, with: .color(pal.deep.alpha(0.95).color),
                   style: StrokeStyle(lineWidth: max(1.2, 2.95 * u), lineCap: .round, lineJoin: .round))
        for ring in p.rings {
            ctx.stroke(ring, with: .color(pal.deep.alpha(0.94).color),
                       style: StrokeStyle(lineWidth: max(2.2, 6.6 * u)))
            ctx.stroke(ring, with: .color(pal.gold.mix(pal.white, 0.45).alpha(0.41 + 0.14 * beat + 0.08 * energy).color),
                       style: StrokeStyle(lineWidth: max(0.6, 1.25 * u)))
        }
        // Thin metallic bevel over the lead catches the beat.
        ctx.stroke(p.leadPath, with: .color(pal.white.alpha(0.035 + 0.075 * beat + 0.04 * energy).color),
                   style: StrokeStyle(lineWidth: max(0.45, 0.7 * u)))

        if !reduce {
            for mote in p.motes {
                let driftX = sin(t * mote.speed + mote.phase) * W * 0.045 * motion
                let driftY = cos(t * mote.speed * 0.82 + mote.phase * 1.3) * H * 0.035 * motion
                let x = mote.x * W + driftX
                let y = mote.y * H + driftY
                let tw = 0.45 + 0.55 * pow(max(0, sin(t * (0.8 + mote.speed) + mote.phase * 2.1)), 2.0)
                let tone = beamTones[Int(mote.tone * Double(beamTones.count - 1) + 0.5) % beamTones.count]
                let r = mote.size * u * (0.82 + 0.28 * tw)
                let a = (0.16 + 0.50 * energy + 0.20 * beat) * tw * motion
                ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                         with: .color(tone.mix(pal.white, 0.5).alpha(min(1, a)).color))
            }
        }

        for glint in p.glints {
            let tw = 0.5 + 0.5 * sin(t * (1.1 + glint.tone * 0.8) + glint.phase)
            let a = (0.16 + 0.46 * tw + 0.34 * beat + 0.22 * energy) * (reduce ? 0.6 : 1.0)
            let glowR = (2.4 + 3.4 * tw) * glint.size * u
            let tone = beamTones[Int(glint.tone * 2.99) % beamTones.count].mix(pal.white, 0.55)
            ctx.fill(Path(ellipseIn: CGRect(x: glint.x - glowR, y: glint.y - glowR,
                                            width: glowR * 2, height: glowR * 2)),
                     with: .radialGradient(Gradient(colors: [tone.alpha(min(1, a * 0.55)).color, .clear]),
                                           center: CGPoint(x: glint.x, y: glint.y), startRadius: 0, endRadius: glowR))
            if tw > 0.48 && !reduce {
                let arm = (2.2 + 4.2 * tw) * glint.size * u
                var cross = Path()
                cross.move(to: CGPoint(x: glint.x - arm, y: glint.y))
                cross.addLine(to: CGPoint(x: glint.x + arm, y: glint.y))
                cross.move(to: CGPoint(x: glint.x, y: glint.y - arm))
                cross.addLine(to: CGPoint(x: glint.x, y: glint.y + arm))
                ctx.stroke(cross, with: .color(tone.alpha(min(1, a * 0.72)).color),
                           style: StrokeStyle(lineWidth: max(0.45, 0.72 * u), lineCap: .round))
            }
        }

        // 6. Dark vignette pulls the eye to the lit glass and keeps the words crisp.
        ctx.fill(Path(fullRect), with: .radialGradient(
            Gradient(stops: [
                .init(color: .clear, location: 0.42),
                .init(color: pal.deep.alpha(0.32).color, location: 0.78),
                .init(color: pal.deep.alpha(0.68).color, location: 1.0),
            ]), center: p.center, startRadius: 0, endRadius: max(W, H) * 0.78))

        // 7. Focused cathedral sunbeams aiming from the rose heart onto active words, tying the window
        //    lighting directly into the stained-glass letters (drawn with soft radial shafts + halos).
        let flatLights = lights.flatMap { $0 }
        let litWords = flatLights.filter { ($0.active > 0.04 || $0.burst > 0.04) && $0.presence > 0.01 }
        for l in litWords {
            let s = min(1, l.active * 0.22 + l.burst * 0.30) * l.presence
            let dx = l.center.x - p.center.x, dy = l.center.y - p.center.y
            let baseAng = atan2(dy, dx)
            let span = max(0.22, min(0.55, l.word.width / max(40, hypot(dx, dy) + 120)))
            let len = max(hypot(dx, dy) + p.fontSize * 3.5, p.radius * 0.85)
            var cone = Path()
            cone.move(to: p.center)
            cone.addLine(to: CGPoint(x: p.center.x + cos(baseAng - span) * len, y: p.center.y + sin(baseAng - span) * len))
            cone.addLine(to: CGPoint(x: p.center.x + cos(baseAng + span) * len, y: p.center.y + sin(baseAng + span) * len))
            cone.closeSubpath()
            ctx.fill(cone, with: .radialGradient(
                Gradient(colors: [pal.gold.mix(pal.white, 0.35).alpha(min(1, s * 0.54)).color,
                                  pal.primary.alpha(min(1, s * 0.28)).color, .clear]),
                center: p.center, startRadius: 0, endRadius: len))
        }

        // 8. Words crafted out of faceted backlit cathedral stained glass & soldered lead cames.
        let fs = p.fontSize
        var glows: [(Path, RGBA, Double)] = []
        for si in 0..<lights.count {
            let st = visible[si]
            let lineLights = lights[si]
            guard !lineLights.isEmpty else { continue }
            let presence = LineHandoff.show(appear: st.appear, leave: st.leave)
            guard presence > 0.004 else { continue }
            let lineMosaics = st.line.index < p.wordMosaics.count ? p.wordMosaics[st.line.index] : []

            // Soft cathedral stone halo preserves lead contrast while keeping rose petals luminous.
            let blockW = max(lineLights.reduce(0.0) { max($0, $1.word.x + $1.word.width) } + fs * 1.8, fs * 4.5)
            let blockH = fs * 0.72 + Double(st.line.rows) * p.layout.lineHeight * 0.52
            var pool = ctx
            pool.translateBy(x: W * 0.5, y: cy + lineLights[0].shift)
            pool.scaleBy(x: blockW, y: blockH)
            pool.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                      with: .radialGradient(Gradient(colors: [pal.deep.alpha(0.76 * presence).color, .clear]),
                                            center: .zero, startRadius: 0.25, endRadius: 1))

            // Caustic halos behind each lit stained-glass word.
            for l in lineLights {
                let strength = l.burst * 0.32 + l.active * 0.14
                guard strength > 0.01 else { continue }
                let haloRx = max(l.word.width * 0.95, fs * 2.1)
                let haloRy = fs * 1.35
                let litCol = pal.primary.mix(pal.white, 0.25 + 0.18 * l.active)
                var halo = ctx
                halo.translateBy(x: l.center.x, y: l.center.y)
                halo.scaleBy(x: haloRx, y: haloRy)
                halo.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                          with: .radialGradient(Gradient(colors: [litCol.alpha(min(1, strength * 0.50)).color,
                                                                  pal.gold.alpha(min(1, strength * 0.22)).color, .clear]),
                                                center: .zero, startRadius: 0, endRadius: 1))
            }

            for l in lineLights {
                let alpha = l.presence
                guard alpha > 0.004 else { continue }
                let w = l.word
                let enterRise = smoothstep(-0.46, 0.06, l.age)
                let springPop = Ease.spring(l.age + 0.14, response: 0.32, damping: 0.54)
                let scale = reduce ? 1 : min(1.075, max(0.88, 0.88 + 0.12 * springPop + 0.042 * l.active))
                let centerX = l.center.x
                let centerY = l.center.y + (reduce ? 0 : (1 - enterRise) * fs * 0.14)
                var glyphs = p.layout.glyphs(l.line, l.wordIndex, at: l.origin)
                let tf = CGAffineTransform(translationX: centerX, y: centerY)
                    .scaledBy(x: scale, y: scale)
                    .translatedBy(x: -centerX, y: -centerY)
                glyphs = glyphs.applying(tf)

                // Deep cathedral architectural lead drop shadow + sculpted dark outer lead frame.
                ctx.fill(glyphs.offsetBy(dx: 0, dy: fs * 0.060),
                         with: .color(pal.deep.alpha(0.84 * alpha).color))
                ctx.stroke(glyphs, with: .color(pal.deep.alpha(0.99 * alpha).color),
                           style: StrokeStyle(lineWidth: max(2.2, fs * 0.118), lineJoin: .round))

                let on = smoothstep(-0.16, 0.07, l.age)
                let mosaic = l.wordIndex < lineMosaics.count ? lineMosaics[l.wordIndex] : nil

                var inside = ctx
                inside.clip(to: glyphs)

                if let mosaic {
                    let wordPlace = CGAffineTransform(translationX: l.origin.x, y: l.origin.y)
                    let fullTf = wordPlace.concatenating(tf)
                    // Dramatic transition: moonlit alabaster-jewel cathedral glass -> blazing backlit sunlit radiance!
                    for pane in mosaic.panes {
                        let cellLit = on * clamp01((l.progress * 1.18 - pane.xNorm * 0.52 + 0.14) / 0.42)
                        let baseJewel = pal.jewels[pane.slot % pal.jewels.count]
                        let dormant = baseJewel.mix(pal.white, 0.30 + 0.16 * pane.tone).mix(pal.deep, 0.16)
                        let glowing = baseJewel.mix(pal.white, 0.68 + 0.16 * l.active + 0.12 * l.burst)
                            .mix(pal.gold, 0.24 + 0.12 * l.active)
                        let cellCol = dormant.mix(glowing, min(1, 0.18 * on + 0.82 * cellLit))
                        let transformedPane = pane.path.applying(fullTf)
                        inside.fill(transformedPane, with: .color(cellCol.mix(pal.white, 0.22 * cellLit).alpha(alpha).color))
                    }
                    // Internal soldered lead cames dividing faceted crystal shards INSIDE every letter!
                    let leads = mosaic.leadPath.applying(fullTf)
                    inside.stroke(leads, with: .color(pal.deep.alpha(0.90 * alpha).color),
                                  style: StrokeStyle(lineWidth: max(0.85, fs * 0.022), lineJoin: .round))
                    inside.stroke(leads, with: .color(pal.gold.mix(pal.white, 0.45).alpha((0.24 + 0.42 * on) * alpha).color),
                                  style: StrokeStyle(lineWidth: max(0.40, fs * 0.009), lineJoin: .round))
                } else {
                    let dormantCol = pal.deep.mix(pal.primary, 0.44).alpha(alpha)
                    let glowingCol = pal.primary.mix(pal.white, 0.82).alpha(alpha)
                    FX.wipe(&inside, glyphs, x: centerX - w.width * scale * 0.5, width: w.width * scale,
                            progress: l.progress, unlit: dormantCol, lit: glowingCol, feather: max(4, fs * 0.15))
                }

                // Bright backlit top specular glaze across active cathedral glass letters.
                if on > 0.01 {
                    let specBar = CGRect(x: centerX - w.width * scale * 0.52, y: centerY - fs * scale * 0.58,
                                         width: w.width * scale * 1.04, height: fs * scale * 0.48)
                    inside.fill(Path(specBar), with: .linearGradient(
                        Gradient(colors: [pal.white.alpha((0.30 + 0.24 * l.active) * on * alpha).color, .clear]),
                        startPoint: CGPoint(x: centerX, y: specBar.minY),
                        endPoint: CGPoint(x: centerX, y: specBar.maxY)))
                }

                // Outer pewter/gold lead bevel edge catching moonlight & cathedral backlight.
                ctx.stroke(glyphs, with: .color(pal.gold.mix(pal.white, 0.55).alpha(min(1, (0.34 + 0.42 * l.active + 0.24 * l.burst) * alpha)).color),
                           style: StrokeStyle(lineWidth: max(0.65, fs * 0.024), lineJoin: .round))

                let glowStrength = (l.burst * 0.58 + l.active * 0.20) * alpha
                if glowStrength > 0.012 {
                    glows.append((glyphs, pal.primary.mix(pal.white, 0.55).mix(pal.gold, 0.22), glowStrength))
                }

                // Gentle golden star sparkles fanning off ignited glass letters.
                if !reduce, l.age >= 0, l.age < 0.68 {
                    let a = clamp01(l.age / 0.68)
                    let fade = (1 - a) * (1 - a) * alpha
                    let scaledWidth = w.width * scale
                    let reach = Ease.outCubic(a) * max(scaledWidth * 0.58, fs * 1.15)
                    for k in 0..<8 {
                        let (ha, hb, hc) = hash3(k, l.wordIndex + l.line.index * 17, 151, p.seed)
                        let ang = Double(k) * 2 * .pi / 8.0 + ha * 0.5 + Double(l.line.index) * 0.3
                        let dist = reach * (0.55 + 0.45 * hb)
                        let p0 = CGPoint(x: centerX + cos(ang) * dist, y: centerY + sin(ang) * dist * 0.70)
                        let pr = (k % 3 == 0 ? 0.18 : 0.10) * fs * 0.18 * (0.6 + 0.6 * hc)
                        ctx.fill(Path(ellipseIn: CGRect(x: p0.x - pr, y: p0.y - pr, width: pr * 2, height: pr * 2)),
                                 with: .color(pal.gold.mix(pal.white, 0.55).alpha(min(1, fade * 0.85)).color))
                    }
                }
            }
        }

        // One deterministic soft backlit bloom pass keeps cathedral glass glowing cleanly across CPU and GPU.
        if !glows.isEmpty && !env.lowPower && !reduce {
            ctx.drawLayer { layer in
                layer.blendMode = .plusLighter
                for (path, color, amount) in glows {
                    let litCol = color.mix(pal.white, 0.20)
                    layer.stroke(path, with: .color(litCol.alpha(min(1, 0.16 * amount)).color),
                                 style: StrokeStyle(lineWidth: max(4, fs * 0.28), lineJoin: .round))
                    layer.stroke(path, with: .color(litCol.alpha(min(1, 0.26 * amount)).color),
                                 style: StrokeStyle(lineWidth: max(2, fs * 0.12), lineJoin: .round))
                }
            }
        }
    }
}
