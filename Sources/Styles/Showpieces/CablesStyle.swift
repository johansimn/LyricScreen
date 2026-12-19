import SwiftUI
import AppKit

/// Cables: a wall of stacked industrial, braided and coaxial cables across overlapping depth
/// strata, all lit by one work light from above that falls off toward the edges. The lyrics lie
/// in the wall: every word is moulded in cream rubber in the user's font, shaded like the
/// cables' jackets (a dark rounded rim, a darker lower edge, a gloss line along the top), resting
/// on the deep trunks that run behind it and casting a contact shadow onto them. The surface
/// bundle and the binder cables lie over the lettering: they part around each word as it arrives,
/// bunch up against its row and close over it as it goes. Sung letters light up from inside and
/// spill warm light onto the jackets around them.
struct CablesStyle: LyricStyle {
    struct StratumCable: Sendable {
        let y0: Double
        let y1: Double
        let sag: Double
        let width: Double
        let phase: Double
        let speed: Double
        let colorSlot: Int
        let braided: Bool
        let clamped: Bool
        let clampU: Double
    }

    struct CavityWord: Sendable {
        let index: Int
        let word: EWord
        let glyphs: Path        // origin at (0, 0) vertical centre, left edge x = 0
        let letters: [Letter]
    }

    struct Prepared: Sendable {
        let layout: EffectLayout
        let truss: [StratumCable]
        let trunks: [StratumCable]
        let surface: [StratumCable]
        let binders: [StratumCable]
        let wordsByLine: [[CavityWord]]
        let width: Double
        let height: Double
        let unit: Double
        let fontSize: Double
        let seed: UInt64
        let firstEvent: Double
        let lastEvent: Double
    }

    struct Palette {
        let backplane, rackDark, steel, rubber, slate, copper: RGBA
        let hot, second, cream, arc: RGBA
        /// The lyric cable's jacket: cream insulation, lightly tinted by the lyric colour.
        let jacket: RGBA
        /// The jacket before its word is sung: unpowered, a little greyer.
        let unlit: RGBA
        /// The jacket lit from inside as a word is sung.
        let glowing: RGBA

        init(_ env: StyleEnvironment) {
            let h = env.colors.highlight.alpha(1)
            let s = env.colors.secondary.alpha(1)
            let sh = env.albumBackground?.shadow ?? RGBA(0.015, 0.018, 0.028)
            let su = env.albumBackground?.surface ?? RGBA(0.045, 0.055, 0.075)
            backplane = sh.mix(RGBA(0.010, 0.012, 0.020), 0.72).alpha(1)
            rackDark = sh.mix(RGBA(0.022, 0.026, 0.036), 0.65).alpha(1)
            steel = su.mix(RGBA(0.24, 0.27, 0.34), 0.56).alpha(1)
            rubber = RGBA(0.075, 0.085, 0.105).mix(sh, 0.30).alpha(1)
            slate = RGBA(0.14, 0.17, 0.22).mix(su, 0.35).alpha(1)
            copper = RGBA(0.68, 0.40, 0.22).mix(h, 0.24).alpha(1)
            hot = h.saturated(0.70, value: 1.0)
            second = (s.luminance < 0.16 ? h.hueShifted(0.36) : s).saturated(0.62, value: 0.98)
            cream = RGBA(0.98, 0.96, 0.92)
            arc = hot.mix(cream, 0.48)
            let text = env.colors.text.alpha(1)
            jacket = RGBA(0.90, 0.88, 0.83).mix(text, 0.30).mix(env.albumBackground?.light ?? cream, 0.08)
            unlit = jacket.mix(RGBA(0.36, 0.36, 0.38), 0.24)
            glowing = cream.mix(hot, 0.30)
        }

        func jacket(_ slot: Int) -> RGBA {
            switch slot % 6 {
            case 0: return rubber
            case 1: return slate
            case 2: return hot.mix(rubber, 0.42)
            case 3: return second.mix(rubber, 0.46)
            case 4: return copper.mix(rubber, 0.40)
            default: return steel.mix(rubber, 0.52)
            }
        }
    }

    static let enterLead = 0.58
    static let exitTail = 0.78

    // MARK: - Preparation

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let unit = max(min(W / 1512, H / 560, Double(env.maxContentScale)), 0.18)
        let full = env.surface == .fullScreen
        let low = env.lowPower
        let reduce = env.reduceMotion

        let baseSize: Double = (full ? 84 : 76) * (env.maxContentScale > 1.2 ? 0.94 : 1.0)
        let layout = EffectBuilder.build(
            .aurora, tl, env: env,
            options: .init(baseSize: baseSize, wrap: full ? 0.80 : 0.78, lineSpacing: 1.34),
            spans: { _ in [] }
        )

        var rng = SeededRandom(env.seed, 0xCA81E5)
        let scaleK = max(unit, H > W ? 0.72 : 0.56)

        // 1. Deep diagonal crisscrossing trunk cables spanning screen.
        let trussCount = reduce ? 16 : (low ? 20 : max(full ? 32 : 24, Int(min(H / 22, 34).rounded())))
        var truss: [StratumCable] = []
        truss.reserveCapacity(trussCount)
        for i in 0..<trussCount {
            let yBase = rng.range(-0.15, 1.15) * H
            let slope = rng.range(-0.34, 0.34) * H
            truss.append(StratumCable(
                y0: yBase - slope, y1: yBase + slope, sag: rng.range(-0.08, 0.10) * H,
                width: rng.range(12, 24) * scaleK, phase: rng.range(0, 6.283), speed: rng.range(0.28, 0.72),
                colorSlot: i % 6, braided: i % 3 == 0, clamped: i % 4 == 0, clampU: rng.range(0.14, 0.86)))
        }

        // 2. Heavy overlapping horizontal trunks that bow and bunch around the words.
        let trunkCount = reduce ? 22 : (low ? 26 : max(full ? 34 : 28, Int(min(H / 16, 44).rounded())))
        var trunks: [StratumCable] = []
        trunks.reserveCapacity(trunkCount)
        for i in 0..<trunkCount {
            let frac = (Double(i) + rng.range(-0.22, 0.22)) / Double(max(1, trunkCount - 1))
            let yMid = frac * H
            let tilt = rng.range(-0.055, 0.055) * H
            trunks.append(StratumCable(
                y0: yMid - tilt, y1: yMid + tilt, sag: rng.range(-0.028, 0.042) * H,
                width: rng.range(14, 26) * scaleK, phase: rng.range(0, 6.283), speed: rng.range(0.32, 0.85),
                colorSlot: (i * 5 + 1) % 6, braided: i % 2 == 0, clamped: i % 3 == 0, clampU: rng.range(0.12, 0.88)))
        }

        // 3. Dense surface cables covering the canvas and parting around the words.
        let surfaceCount = reduce ? 28 : (low ? 34 : max(full ? 48 : 38, Int(min(H / 11.5, 60).rounded())))
        var surface: [StratumCable] = []
        surface.reserveCapacity(surfaceCount)
        for i in 0..<surfaceCount {
            let frac = (Double(i) + rng.range(-0.18, 0.18)) / Double(max(1, surfaceCount - 1))
            let yMid = frac * H
            let tilt = rng.range(-0.035, 0.035) * H
            surface.append(StratumCable(
                y0: yMid - tilt, y1: yMid + tilt, sag: rng.range(-0.022, 0.030) * H,
                width: rng.range(8, 17) * scaleK, phase: rng.range(0, 6.283), speed: rng.range(0.42, 0.95),
                colorSlot: (i * 7 + 2) % 6, braided: i % 3 != 1, clamped: i % 5 == 0, clampU: rng.range(0.18, 0.82)))
        }

        // 4. Binder cables gathered in the lyric band: they wrap tightly over and under each word.
        let fs = layout.fontSize
        let cy = layout.centreY(env, at: 0.50)
        let binderCount = reduce ? 8 : (low ? 6 : 12)
        var binders: [StratumCable] = []
        binders.reserveCapacity(binderCount)
        for i in 0..<binderCount {
            let side = i % 2 == 0 ? -1.0 : 1.0
            let rank = Double(i / 2)
            let yMid = cy + side * fs * (0.30 + 0.34 * rank + rng.range(-0.10, 0.10))
            let tilt = rng.range(-0.018, 0.018) * H
            binders.append(StratumCable(
                y0: yMid - tilt, y1: yMid + tilt, sag: rng.range(-0.012, 0.016) * H,
                width: rng.range(6, 12) * scaleK, phase: rng.range(0, 6.283), speed: rng.range(0.40, 0.90),
                colorSlot: (i * 5 + 3) % 6, braided: i % 3 == 0, clamped: i % 4 == 1, clampU: rng.range(0.15, 0.85)))
        }

        var wordsByLine: [[CavityWord]] = []
        wordsByLine.reserveCapacity(layout.lines.count)
        for line in layout.lines {
            var list: [CavityWord] = []
            list.reserveCapacity(line.words.count)
            for (wi, w) in line.words.enumerated() {
                if let shape = layout.shape(line, wi) {
                    list.append(CavityWord(index: wi, word: w, glyphs: shape.glyphs, letters: shape.letters))
                } else {
                    list.append(CavityWord(index: wi, word: w, glyphs: Path(), letters: []))
                }
            }
            wordsByLine.append(list)
        }

        let firstStart = layout.lines.first?.start ?? 0
        let lastLine = layout.lines.last
        let lastEnd = lastLine.map { max($0.end, $0.lastWordEnd) } ?? 0
        return Prepared(layout: layout, truss: truss, trunks: trunks, surface: surface, binders: binders,
                        wordsByLine: wordsByLine, width: W, height: H, unit: unit, fontSize: layout.fontSize,
                        seed: env.seed, firstEvent: firstStart - Self.enterLead - 0.3, lastEvent: lastEnd + Self.exitTail + 0.4)
    }

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas { ctx, _ in
            Self.draw(&ctx, p: p, t: t, env: env)
        }
        .frame(width: env.canvas.width, height: env.canvas.height)
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        guard !p.layout.lines.isEmpty else { return .idle(until: nil) }
        if t < p.firstEvent { return .idle(until: p.firstEvent) }
        if t > p.lastEvent { return .idle(until: nil) }
        return .animating(fps: env.reduceMotion ? 30 : (env.lowPower ? 60 : 120))
    }

    // MARK: - Scene

    private struct GapAnchor {
        let rect: CGRect         // padded word pocket rectangle
        let center: CGPoint
        let origin: CGPoint      // the word's left edge on its vertical centre
        let open: Double         // 0..1 opening envelope (appear + sustain - leave)
        let active: Double       // 0..1 vocal spotlight
        let progress: Double     // 0..1 karaoke sweep
        let hit: Double          // 0..1 word ignition flash
        let cWord: CavityWord
        let alpha: Double
    }

    /// One row of words on screen: the cables lying over it keep clear of its letters.
    private struct Band {
        let y: Double
        var lo: Double
        var hi: Double
        let reach: Double
        var gaps: [Int]
        var mid: Double { (lo + hi) * 0.5 }
    }

    /// A visible line's words, for the lettering.
    private struct LineStage {
        let line: ELine
        let presence: Double
        let shift: Double
        let gaps: [GapAnchor]
    }

    @MainActor
    private static func draw(_ ctx: inout GraphicsContext, p: Prepared, t: Double, env: StyleEnvironment) {
        let W = p.width, H = p.height, u = p.unit
        let pal = Palette(env)
        let reduce = env.reduceMotion
        let motion = reduce ? 0.25 : 1.0
        let detail = env.lowPower ? 0.68 : 1.0
        let dyn = env.dynamics ?? VisualDynamics()
        let lyricEnergy = min(1.4, EffectTiming.energy(p.layout, at: t, decay: 0.28))
        let musicHit = max(dyn.hit * 1.15 + dyn.bass * 0.45, lyricEnergy * 0.72) * motion
        let fs = p.fontSize
        let cy = p.layout.centreY(env, at: 0.50)

        // 1. Dark anodized steel chassis behind the wall.
        let fullRect = CGRect(x: 0, y: 0, width: W, height: H)
        ctx.fill(Path(fullRect), with: .linearGradient(
            Gradient(colors: [pal.backplane.color, pal.rackDark.color, pal.backplane.color]),
            startPoint: .zero, endPoint: CGPoint(x: W, y: H)))

        // Gather the visible lines and their word pockets.
        let visible = p.layout.onStage(t, enter: Self.enterLead, exit: Self.exitTail)
        var gaps: [GapAnchor] = []
        var stages: [LineStage] = []
        for st in visible {
            let line = st.line
            guard line.index < p.wordsByLine.count else { continue }
            let presence = LineHandoff.show(appear: st.appear, leave: st.leave)
            guard presence > 0.004 else { continue }
            let lineShift = reduce ? 0 : st.shift(p.layout.lineHeight * 0.58)
            let leaveClose = clamp01(st.leave * 1.25)
            var lineGaps: [GapAnchor] = []
            for cw in p.wordsByLine[line.index] {
                let w = cw.word
                let age = t - w.start
                let emerge = smoothstep(-Self.enterLead, 0.06, age)
                let open = emerge * (1 - Ease.inOutCubic(leaveClose)) * presence
                guard open > 0.004 else { continue }
                let activeEnd = max(w.end, w.start + 0.16)
                let active = smoothstep(-0.08, 0.08, age) * (1 - smoothstep(activeEnd - 0.04, activeEnd + 0.26, t))
                let burst = smoothstep(0, 0.06, age) * exp(-max(0, age) / 0.28)
                var origin = p.layout.origin(line, w, cx: W * 0.5, cy: cy)
                origin.y += lineShift
                let center = CGPoint(x: origin.x + w.width * 0.5, y: origin.y)
                let rect = CGRect(x: origin.x - fs * 0.18, y: center.y - fs * 0.58, width: w.width + fs * 0.36, height: fs * 1.16)
                lineGaps.append(GapAnchor(rect: rect, center: center, origin: origin, open: open,
                                          active: active * presence, progress: w.progress(at: t),
                                          hit: burst * presence, cWord: cw, alpha: presence * emerge))
            }
            gaps += lineGaps
            stages.append(LineStage(line: line, presence: presence, shift: lineShift, gaps: lineGaps))
        }

        // 2. Rack traces and the warm light gathered in each opened bay.
        drawRackTraces(&ctx, W: W, H: H, u: u, pal: pal, hit: musicHit)

        // Rows of words, for the cables that lie over them.
        var bands: [Band] = []
        for (gi, g) in gaps.enumerated() {
            if let k = bands.firstIndex(where: { abs($0.y - g.center.y) < 1 }) {
                bands[k].gaps.append(gi)
                bands[k].lo = min(bands[k].lo, g.rect.minX)
                bands[k].hi = max(bands[k].hi, g.rect.maxX)
            } else {
                bands.append(Band(y: g.center.y, lo: g.rect.minX, hi: g.rect.maxX, reach: max(48 * u, fs * 0.9), gaps: [gi]))
            }
        }
        bands.sort { $0.y < $1.y }

        // 3. The wall, back to front: diagonal truss, heavy trunks, the surface bundle and the
        //    binders, each bowing away from the word pockets.
        let seg = env.lowPower
        drawCableWall(&ctx, cables: p.truss, gaps: gaps, W: W, u: u, t: t, pal: pal, musicHit: musicHit, motion: motion,
                      detail: detail, pushRadius: max(fs * 0.92, 24), pushScale: 0.72, segments: seg ? 14 : 20, depth: 0.62)
        drawCableWall(&ctx, cables: p.trunks, gaps: gaps, W: W, u: u, t: t, pal: pal, musicHit: musicHit, motion: motion,
                      detail: detail, pushRadius: max(fs * 0.95, 28), pushScale: 0.30, segments: seg ? 18 : 26, depth: 0.36)
        // The work light over the lyric band falls off toward the edges of the wall.
        drawFalloff(&ctx, W: W, H: H, cy: cy, fs: fs, strength: 1)
        // The surface bundle's shade on the deeper cables in each pocket, and the bay's warm light.
        drawPocketShade(&ctx, gaps: gaps, fs: fs)
        drawBayLight(&ctx, gaps: gaps, fs: fs, pal: pal)

        // 4. The lettering lies in the wall: cream rubber on the trunks, under the surface bundle,
        //    which parts around each word as it arrives and closes over it as it goes.
        for stage in stages {
            drawLine(&ctx, stage: stage, t: t, env: env, pal: pal, fs: fs, u: u)
        }
        drawCableWall(&ctx, cables: p.surface, gaps: gaps, W: W, u: u, t: t, pal: pal, musicHit: musicHit, motion: motion,
                      detail: detail, pushRadius: max(fs * 0.76, 22), pushScale: 1, segments: seg ? 20 : 28, depth: 0.08,
                      fs: fs, bands: bands)
        drawCableWall(&ctx, cables: p.binders, gaps: gaps, W: W, u: u, t: t, pal: pal, musicHit: musicHit, motion: motion,
                      detail: detail, pushRadius: max(fs * 0.80, 22), pushScale: 1, segments: seg ? 22 : 32, depth: 0,
                      fs: fs, bands: bands)
        drawFalloff(&ctx, W: W, H: H, cy: cy, fs: fs, strength: 0.8)

        // 5. The sung letters throw their light on the jackets around them.
        drawSpill(&ctx, gaps: gaps, fs: fs, pal: pal)
    }

    /// The work light's falloff: clear over the lyric band, darker toward the top, bottom and sides.
    @MainActor
    private static func drawFalloff(_ ctx: inout GraphicsContext, W: Double, H: Double, cy: Double, fs: Double, strength: Double) {
        var falloff = ctx
        falloff.translateBy(x: W * 0.5, y: cy)
        falloff.scaleBy(x: W * 0.78, y: max(H * 0.56, fs * 2.2))
        let a = strength
        falloff.fill(Path(CGRect(x: -2, y: -2, width: 4, height: 4)), with: .radialGradient(
            Gradient(stops: [.init(color: RGBA(0, 0, 0, 0).color, location: 0), .init(color: RGBA(0, 0, 0, 0.05 * a).color, location: 0.30),
                             .init(color: RGBA(0, 0, 0, 0.34 * a).color, location: 0.55), .init(color: RGBA(0, 0, 0, 0.56 * a).color, location: 1)]),
            center: .zero, startRadius: 0, endRadius: 1.8))
    }

    // MARK: - Light in the bays

    /// Bus traces on the chassis, seen between the deep cables.
    @MainActor
    private static func drawRackTraces(_ ctx: inout GraphicsContext, W: Double, H: Double, u: Double, pal: Palette, hit: Double) {
        for i in 1..<7 {
            let y = H * Double(i) / 7
            var bus = Path()
            bus.move(to: CGPoint(x: 0, y: y))
            bus.addLine(to: CGPoint(x: W, y: y))
            ctx.stroke(bus, with: .color(pal.steel.alpha(0.10 + 0.06 * hit).color), lineWidth: max(0.7, 1.0 * u))
        }
    }

    /// The warm light gathered in each opened bay, on the deep cables behind the word.
    @MainActor
    private static func drawBayLight(_ ctx: inout GraphicsContext, gaps: [GapAnchor], fs: Double, pal: Palette) {
        ctx.drawLayer { glow in
            glow.blendMode = .plusLighter
            for g in gaps {
                let strength = g.open * (0.16 + 0.26 * g.active + 0.20 * g.hit)
                guard strength > 0.01 else { continue }
                var box = glow
                box.translateBy(x: g.center.x, y: g.center.y)
                box.scaleBy(x: g.rect.width * 0.72, y: fs * 1.45)
                box.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)), with: .radialGradient(
                    Gradient(colors: [pal.hot.mix(pal.cream, 0.24).alpha(min(1, strength)).color,
                                      pal.second.alpha(min(1, strength * 0.42)).color, pal.second.alpha(0).color]),
                    center: .zero, startRadius: 0, endRadius: 1))
            }
        }
    }

    /// The surface bundle's shadow on the deeper cables seen through a word's pocket.
    @MainActor
    private static func drawPocketShade(_ ctx: inout GraphicsContext, gaps: [GapAnchor], fs: Double) {
        for g in gaps {
            let a = 0.62 * g.open
            guard a > 0.01 else { continue }
            var box = ctx
            box.translateBy(x: g.center.x, y: g.center.y)
            box.scaleBy(x: g.rect.width * 0.62 + fs * 0.6, y: fs * 1.05)
            box.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)), with: .radialGradient(
                Gradient(stops: [.init(color: RGBA(0.01, 0.01, 0.015, a).color, location: 0),
                                 .init(color: RGBA(0.01, 0.01, 0.015, a * 0.8).color, location: 0.55),
                                 .init(color: RGBA(0.01, 0.01, 0.015, 0).color, location: 1)]),
                center: .zero, startRadius: 0, endRadius: 1))
        }
    }

    /// Warm light thrown by the glowing letters onto the cables around them (after the wall).
    @MainActor
    private static func drawSpill(_ ctx: inout GraphicsContext, gaps: [GapAnchor], fs: Double, pal: Palette) {
        ctx.drawLayer { glow in
            glow.blendMode = .plusLighter
            for g in gaps {
                let lit = g.open * (0.10 * smoothstep(0, 0.3, g.progress) + 0.22 * g.active + 0.18 * g.hit)
                guard lit > 0.01 else { continue }
                var box = glow
                box.translateBy(x: g.center.x, y: g.center.y + fs * 0.08)
                box.scaleBy(x: g.rect.width * 0.62 + fs * 0.5, y: fs * 1.05)
                box.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)), with: .radialGradient(
                    Gradient(colors: [pal.hot.mix(pal.cream, 0.35).alpha(min(1, lit)).color,
                                      pal.hot.alpha(min(1, lit * 0.35)).color, pal.hot.alpha(0).color]),
                    center: .zero, startRadius: 0, endRadius: 1))
            }
        }
    }

    // MARK: - Lettering

    /// A word's glyphs where they lie now: each word rises out of the wall as its pocket opens,
    /// from slightly sunk (smaller, lower, its shadow tight under it) to lying proud of the cables.
    private static func rise(_ g: GapAnchor) -> Double { Ease.outCubic(clamp01(g.open * 1.15)) }
    private static func scale(_ g: GapAnchor, reduce: Bool) -> Double { reduce ? 1 : 0.94 + 0.06 * rise(g) }
    private static func placement(_ g: GapAnchor, fs: Double, reduce: Bool) -> CGAffineTransform {
        let s = scale(g, reduce: reduce)
        let dy = (1 - rise(g)) * fs * 0.06
        return CGAffineTransform(translationX: g.center.x, y: g.center.y + dy).scaledBy(x: s, y: s)
            .translatedBy(x: -g.cWord.word.width * 0.5, y: 0)
    }

    /// A line in cream rubber: a contact shadow on the cables below, the light bleeding from the
    /// sung letters, and the jacket lit from inside to the singing's edge and shaded like the
    /// cables (light from above: a dark rim, a darker lower edge, a gloss line along the top).
    @MainActor
    private static func drawLine(_ outer: inout GraphicsContext, stage: LineStage, t: Double, env: StyleEnvironment,
                                 pal: Palette, fs: Double, u: Double) {
        let gaps = stage.gaps
        guard !gaps.isEmpty else { return }
        let reduce = env.reduceMotion
        let paths = gaps.map { $0.cWord.glyphs.applying(placement($0, fs: fs, reduce: reduce)) }
        var bounds = CGRect.null
        for g in gaps { bounds = bounds.union(g.rect) }
        bounds = bounds.insetBy(dx: -fs * 0.6, dy: -fs * 0.6)
        // Every layer here stays within the line's bounds (keeps the blurs small).
        var ctx = outer
        ctx.clip(to: Path(bounds))

        // Contact shadow and ambient occlusion on the bed below (light from above).
        ctx.drawLayer { sh in
            sh.addFilter(.blur(radius: fs * 0.18))
            for (g, path) in zip(gaps, paths) {
                sh.fill(path.offsetBy(dx: 0, dy: fs * 0.10 * rise(g)), with: .color(RGBA(0, 0, 0, 0.50 * g.alpha).color))
            }
        }
        ctx.drawLayer { sh in
            sh.addFilter(.blur(radius: fs * 0.05))
            for (g, path) in zip(gaps, paths) {
                sh.fill(path.offsetBy(dx: 0, dy: fs * (0.02 + 0.05 * rise(g))), with: .color(RGBA(0, 0, 0, 0.70 * g.alpha).color))
            }
        }

        // Light from inside the sung letters bleeds out around them.
        ctx.drawLayer { glow in
            glow.blendMode = .plusLighter
            glow.addFilter(.blur(radius: fs * 0.16))
            for (g, path) in zip(gaps, paths) {
                let lit = (0.26 * g.active + 0.40 * g.hit) * g.alpha
                guard lit > 0.01 else { continue }
                glow.fill(path, with: .color(pal.hot.alpha(min(1, lit)).color))
            }
        }

        ctx.drawLayer { letters in
            for (g, path) in zip(gaps, paths) {
                let unlit = pal.unlit.alpha(g.alpha)
                let lit = pal.glowing.mix(RGBA(1, 1, 1), 0.10 * g.hit).alpha(g.alpha)
                let s = scale(g, reduce: reduce)
                let x0 = g.center.x - g.cWord.word.width * 0.5 * s
                FX.wipe(&letters, path, x: x0, width: g.cWord.word.width * s, progress: g.progress,
                        unlit: unlit, lit: lit, feather: max(3, fs * 0.12))
            }
            // Rubber shading, kept inside the letters by the inverse of the lettering.
            letters.blendMode = .sourceAtop
            var lettering = Path()
            for path in paths { lettering.addPath(path) }
            var inverse = Path(bounds)
            inverse.addPath(lettering)
            let eo = FillStyle(eoFill: true)
            // The jacket's sheen: lighter on top, falling off below.
            for g in gaps {
                let r = CGRect(x: g.rect.minX, y: g.center.y - fs * 0.40, width: g.rect.width, height: fs * 0.80)
                letters.fill(Path(r), with: .linearGradient(
                    Gradient(stops: [.init(color: RGBA(1, 1, 1, 0.10).color, location: 0),
                                     .init(color: RGBA(1, 1, 1, 0).color, location: 0.40),
                                     .init(color: RGBA(0.12, 0.08, 0.06, 0.22).color, location: 1)]),
                    startPoint: CGPoint(x: 0, y: r.minY), endPoint: CGPoint(x: 0, y: r.maxY)))
            }
            // Rounded edges: a dark rim all round, deeper on the lower edges.
            letters.drawLayer { shade in
                shade.addFilter(.blur(radius: fs * 0.032))
                shade.fill(inverse, with: .color(RGBA(0.10, 0.07, 0.05, 0.50).color), style: eo)
            }
            letters.drawLayer { shade in
                shade.addFilter(.blur(radius: fs * 0.040))
                shade.translateBy(x: 0, y: -fs * 0.045)
                shade.fill(inverse, with: .color(RGBA(0.08, 0.05, 0.04, 0.62).color), style: eo)
            }
            // A gloss line just inside the top edges.
            letters.drawLayer { gloss in
                gloss.addFilter(.blur(radius: fs * 0.012))
                var band = gloss
                band.translateBy(x: 0, y: fs * 0.048)
                band.fill(inverse, with: .color(RGBA(1, 1, 1, 0.60).color), style: eo)
                gloss.blendMode = .destinationIn
                gloss.translateBy(x: 0, y: fs * 0.014)
                gloss.fill(lettering, with: .color(.white))
            }
        }
    }

    // MARK: - Cables

    /// One cable's jacket as a lit cylinder: a contact shadow on whatever lies beneath, a dark rim,
    /// the body brightening toward the top, a diagonal weave on braided sleeves, and a glossy
    /// specular line. `depth` (0...1) darkens the cables lying deeper in the wall.
    @MainActor
    private static func strokeCableBody(_ ctx: inout GraphicsContext, _ path: Path, w: Double, col base: RGBA,
                                        braided: Bool, phase: Double, hit: Double, depth: Double) {
        func style(_ width: Double) -> StrokeStyle {
            StrokeStyle(lineWidth: max(0.5, width), lineCap: .round, lineJoin: .round)
        }
        let black = RGBA(0, 0, 0)
        let col = base.mix(black, depth * 0.50)
        ctx.stroke(path.offsetBy(dx: 0, dy: w * 0.26), with: .color(RGBA(0, 0, 0, 0.40).color), style: style(w * 1.22))
        ctx.stroke(path, with: .color(col.mix(black, 0.58).color), style: style(w))
        ctx.stroke(path.offsetBy(dx: 0, dy: -w * 0.07), with: .color(col.color), style: style(w * 0.70))
        // The lit upper band and the weave only show on the cables nearer the light.
        guard depth < 0.5 else {
            ctx.stroke(path.offsetBy(dx: 0, dy: -w * 0.24), with: .color(RGBA(1, 1, 1, (0.30 + 0.12 * hit) * (1 - 0.5 * depth)).color), style: style(w * 0.08))
            return
        }
        ctx.stroke(path.offsetBy(dx: 0, dy: -w * 0.15), with: .color(col.mix(RGBA(1, 1, 1), 0.15 + 0.06 * hit).color), style: style(w * 0.30))
        if braided, w > 5.5 {
            // Woven sleeve: fine diagonal ribs, dark in the weave.
            let rib = max(2.2, w * 0.30)
            let x0 = phase * 12
            ctx.stroke(path, with: .linearGradient(
                Gradient(stops: [.init(color: RGBA(0, 0, 0, 0.24).color, location: 0), .init(color: RGBA(0, 0, 0, 0.24).color, location: 0.5),
                                 .init(color: RGBA(0, 0, 0, 0).color, location: 0.5), .init(color: RGBA(0, 0, 0, 0).color, location: 1)]),
                startPoint: CGPoint(x: x0, y: 0), endPoint: CGPoint(x: x0 + rib * 1.8, y: rib * 0.9), options: .repeat),
                style: StrokeStyle(lineWidth: w * 0.78, lineCap: .butt, lineJoin: .round))
        }
        ctx.stroke(path.offsetBy(dx: 0, dy: -w * 0.24), with: .color(RGBA(1, 1, 1, (0.30 + 0.12 * hit) * (1 - 0.5 * depth)).color), style: style(w * 0.08))
    }

    @MainActor
    private static func drawCableWall(_ ctx: inout GraphicsContext, cables: [StratumCable], gaps: [GapAnchor],
                                      W: Double, u: Double, t: Double, pal: Palette,
                                      musicHit: Double, motion: Double, detail: Double,
                                      pushRadius: Double, pushScale: Double, segments: Int, depth: Double,
                                      fs: Double = 0, bands: [Band] = []) {
        let oneSide = !bands.isEmpty
        let margin = 44.0
        let span = W + margin * 2
        for cable in cables {
            var pts: [CGPoint] = []
            pts.reserveCapacity(segments + 1)
            let idleVib = sin(t * cable.speed + cable.phase) * cable.width * 0.14 * motion
            let sagBase = sin(cable.phase * 1.7 + t * 0.35) * cable.sag
            func base(_ f: Double) -> Double {
                lerp(cable.y0, cable.y1, f) + sin(f * .pi) * (cable.sag + sagBase * 0.35)
                    + sin(f * 8.0 + t * cable.speed + cable.phase) * (2.6 * u + 1.8 * u * musicHit) * motion
                    + idleVib * sin(f * .pi)
            }
            // Cables lying over the words keep to one side of each row of words (the side they
            // are on at its middle) and clear its letters, bunching up against it.
            let sides: [Double] = oneSide ? bands.map { base(($0.mid + margin) / span) >= $0.y ? 1.0 : -1.0 } : []
            for s in 0...segments {
                let f = Double(s) / Double(segments)
                let x = -margin + span * f
                let baseY = base(f)
                var deflectY = 0.0
                if oneSide {
                    var y = baseY
                    for (bi, band) in bands.enumerated() {
                        var h = 0.0, hit = 0.0
                        for gi in band.gaps {
                            let g = gaps[gi]
                            let out = abs(x - g.center.x) - g.rect.width * 0.5 + fs * 0.12
                            let k = (1 - smoothstep(0, band.reach, out)) * g.open
                            if k > h { h = k; hit = g.hit }
                        }
                        guard h > 0.001 else { continue }
                        let sign = sides[bi]
                        let clear = (sign < 0 ? fs * 0.47 : fs * 0.66) + cable.width * 0.5
                        let o = sign * (y - band.y)
                        let pushed = o >= 2 * clear ? o : clear + 0.5 * abs(o) * (o >= 0 ? 1 : 0.5)
                        y = band.y + sign * (o + (pushed + 0.10 * clear * hit - o) * h * pushScale)
                    }
                    deflectY = y - baseY
                } else {
                    // Deeper cables bow up or down away from each opened word pocket.
                    for g in gaps {
                        let dxWord = abs(x - g.center.x)
                        let halfW = g.rect.width * 0.5 + 48 * u
                        if dxWord < halfW {
                            let hx = 1 - smoothstep(halfW * 0.42, halfW, dxWord)
                            let dy = baseY - g.center.y
                            let ady = abs(dy)
                            if ady < pushRadius * 1.55 {
                                let sign = dy >= 0 ? 1.0 : -1.0
                                let fall = exp(-pow(ady / max(1, pushRadius), 2.0) * 0.85)
                                let bump = (pushRadius * 0.86 + cable.width * 0.45) * pushScale * fall * hx * g.open * (1 + 0.12 * g.hit)
                                deflectY += sign * bump
                            }
                        }
                    }
                }
                pts.append(CGPoint(x: x, y: baseY + deflectY))
            }

            let path = smoothOpenPath(pts)
            let w = cable.width
            let baseCol = pal.jacket(cable.colorSlot)
            let mainCol = baseCol.mix(pal.hot, cable.colorSlot == 2 ? 0.20 + 0.08 * musicHit : 0.03)
            strokeCableBody(&ctx, path, w: w, col: mainCol, braided: cable.braided && detail > 0.7,
                            phase: cable.phase, hit: musicHit, depth: depth)

            // Brushed steel collar clamping select cables.
            if cable.clamped && pts.count >= 4 {
                let idx = min(pts.count - 2, max(1, Int(cable.clampU * Double(pts.count - 1))))
                let pA = pts[idx], pB = pts[idx + 1]
                let ang = atan2(pB.y - pA.y, pB.x - pA.x)
                let cw = max(8, w * 0.78), ch = w * 1.24
                var clamp = ctx
                clamp.translateBy(x: pA.x, y: pA.y)
                clamp.rotate(by: .radians(ang))
                let collar = Path(roundedRect: CGRect(x: -cw * 0.5, y: -ch * 0.5, width: cw, height: ch), cornerRadius: cw * 0.22)
                clamp.fill(collar.offsetBy(dx: 0, dy: w * 0.22), with: .color(RGBA(0, 0, 0, 0.40).color))
                clamp.fill(collar, with: .linearGradient(
                    Gradient(colors: [pal.steel.mix(pal.cream, 0.30).color, pal.steel.color, pal.rackDark.color, pal.rackDark.mix(RGBA(0, 0, 0), 0.4).color]),
                    startPoint: CGPoint(x: 0, y: -ch * 0.5), endPoint: CGPoint(x: 0, y: ch * 0.5)))
                clamp.stroke(collar, with: .color(RGBA(0, 0, 0, 0.65).color), lineWidth: max(0.7, 1.0 * u))
            }
        }
    }

    private static func smoothOpenPath(_ pts: [CGPoint]) -> Path {
        let n = pts.count
        guard n >= 2 else { return Path() }
        var p = Path()
        p.move(to: pts[0])
        if n == 2 {
            p.addLine(to: pts[1])
            return p
        }
        for i in 0..<(n - 1) {
            let p0 = pts[max(0, i - 1)]
            let p1 = pts[i]
            let p2 = pts[i + 1]
            let p3 = pts[min(n - 1, i + 2)]
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            p.addCurve(to: p2, control1: c1, control2: c2)
        }
        return p
    }
}
