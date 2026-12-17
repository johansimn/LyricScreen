import SwiftUI
import AppKit

/// Cables: dozens of stacked industrial, braided, coaxial and fiber-optic cables blanket the frame
/// across overlapping depth strata. As each line approaches, heavy cable bundles physically flex,
/// bow and pile up around the word channels while dense surface cables split open into glowing
/// negative-space gaps shaped cleanly into the letters themselves — bathed from behind by a
/// bright album-lit chassis cavity and electric sparks — before snapping back over the wall.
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
        let layer: Int          // 0 deep truss, 1 heavy parting trunk, 2 tight parting surface bundle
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

        let baseSize: Double = (full ? 98 : 82) * (env.maxContentScale > 1.2 ? 0.94 : 1.0)
        let layout = EffectBuilder.build(
            .aurora, tl, env: env,
            options: .init(baseSize: baseSize, wrap: full ? 0.80 : 0.78, lineSpacing: 1.22,
                           weight: .heavy, postScriptFont: "AvenirNextCondensed-Heavy"),
            spans: { _ in [] }
        )

        var rng = SeededRandom(env.seed, 0xCA81E5)
        let scaleK = max(unit, H > W ? 0.72 : 0.56)

        // 1. Deep diagonal crisscrossing trunk cables spanning screen.
        let trussCount = reduce ? 16 : (low ? 20 : max(full ? 32 : 24, Int((H / 22).rounded())))
        var truss: [StratumCable] = []
        truss.reserveCapacity(trussCount)
        for i in 0..<trussCount {
            let yBase = rng.range(-0.15, 1.15) * H
            let slope = rng.range(-0.34, 0.34) * H
            truss.append(StratumCable(
                y0: yBase - slope,
                y1: yBase + slope,
                sag: rng.range(-0.08, 0.10) * H,
                width: rng.range(12, 24) * scaleK,
                phase: rng.range(0, 6.283),
                speed: rng.range(0.28, 0.72),
                colorSlot: i % 6,
                braided: i % 3 == 0,
                layer: 0,
                clamped: i % 4 == 0,
                clampU: rng.range(0.14, 0.86)
            ))
        }

        // 2. Heavy overlapping horizontal/draped cable trunks that visibly peel open & bunch around active words.
        let trunkCount = reduce ? 22 : (low ? 26 : max(full ? 34 : 28, Int((H / 16).rounded())))
        var trunks: [StratumCable] = []
        trunks.reserveCapacity(trunkCount)
        for i in 0..<trunkCount {
            let frac = (Double(i) + rng.range(-0.22, 0.22)) / Double(max(1, trunkCount - 1))
            let yMid = frac * H
            let tilt = rng.range(-0.055, 0.055) * H
            trunks.append(StratumCable(
                y0: yMid - tilt,
                y1: yMid + tilt,
                sag: rng.range(-0.028, 0.042) * H,
                width: rng.range(14, 26) * scaleK,
                phase: rng.range(0, 6.283),
                speed: rng.range(0.32, 0.85),
                colorSlot: (i * 5 + 1) % 6,
                braided: i % 2 == 0,
                layer: 1,
                clamped: i % 3 == 0,
                clampU: rng.range(0.12, 0.88)
            ))
        }

        // 3. Dense foreground overlapping surface cables covering the full canvas and parting at word cutouts.
        let surfaceCount = reduce ? 28 : (low ? 34 : max(full ? 48 : 38, Int((H / 11.5).rounded())))
        var surface: [StratumCable] = []
        surface.reserveCapacity(surfaceCount)
        for i in 0..<surfaceCount {
            let frac = (Double(i) + rng.range(-0.18, 0.18)) / Double(max(1, surfaceCount - 1))
            let yMid = frac * H
            let tilt = rng.range(-0.035, 0.035) * H
            surface.append(StratumCable(
                y0: yMid - tilt,
                y1: yMid + tilt,
                sag: rng.range(-0.022, 0.030) * H,
                width: rng.range(8, 17) * scaleK,
                phase: rng.range(0, 6.283),
                speed: rng.range(0.42, 0.95),
                colorSlot: (i * 7 + 2) % 6,
                braided: i % 3 != 1,
                layer: 2,
                clamped: i % 5 == 0,
                clampU: rng.range(0.18, 0.82)
            ))
        }

        var wordsByLine: [[CavityWord]] = []
        wordsByLine.reserveCapacity(layout.lines.count)
        for (li, line) in layout.lines.enumerated() {
            var list: [CavityWord] = []
            list.reserveCapacity(line.words.count)
            for (wi, w) in line.words.enumerated() {
                if let shape = layout.shape(line, wi) {
                    list.append(CavityWord(index: wi, word: w, glyphs: shape.glyphs, letters: shape.letters))
                } else {
                    list.append(CavityWord(index: wi, word: w, glyphs: Path(), letters: []))
                }
            }
            let _ = li
            wordsByLine.append(list)
        }

        let firstStart = layout.lines.first?.start ?? 0
        let lastLine = layout.lines.last
        let lastEnd = lastLine.map { max($0.end, $0.lastWordEnd) } ?? 0
        return Prepared(
            layout: layout,
            truss: truss,
            trunks: trunks,
            surface: surface,
            wordsByLine: wordsByLine,
            width: W,
            height: H,
            unit: unit,
            fontSize: layout.fontSize,
            seed: env.seed,
            firstEvent: firstStart - Self.enterLead - 0.3,
            lastEvent: lastEnd + Self.exitTail + 0.4
        )
    }

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas(colorMode: .extendedLinear) { ctx, _ in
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
        let open: Double         // 0..1 opening envelope (appear + sustain - leave)
        let active: Double       // 0..1 vocal spotlight
        let progress: Double     // 0..1 karaoke sweep
        let hit: Double          // 0..1 word ignition flash
        let cWord: CavityWord
        let alpha: Double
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

        // 1. Dark anodized steel chassis & deep copper circuit traces visible inside parted gaps.
        let fullRect = CGRect(x: 0, y: 0, width: W, height: H)
        ctx.fill(Path(fullRect), with: .linearGradient(
            Gradient(colors: [pal.backplane.color, pal.rackDark.color, pal.backplane.color]),
            startPoint: .zero, endPoint: CGPoint(x: W, y: H)))

        // Gather active line/word parting pockets.
        let visible = p.layout.onStage(t, enter: Self.enterLead, exit: Self.exitTail)
        var gaps: [GapAnchor] = []
        for st in visible {
            let line = st.line
            guard line.index < p.wordsByLine.count else { continue }
            let presence = LineHandoff.show(appear: st.appear, leave: st.leave)
            guard presence > 0.004 else { continue }
            let lineShift = reduce ? 0 : st.shift(p.layout.lineHeight * 0.58)
            let leaveClose = clamp01(st.leave * 1.25)

            for cw in p.wordsByLine[line.index] {
                let w = cw.word
                let age = t - w.start
                let emerge = smoothstep(-Self.enterLead, 0.06, age)
                let open = emerge * (1 - Ease.inOutCubic(leaveClose)) * presence
                guard open > 0.004 else { continue }
                let activeEnd = max(w.end, w.start + 0.16)
                let active = smoothstep(-0.08, 0.08, age) * (1 - smoothstep(activeEnd - 0.04, activeEnd + 0.26, t))
                let burst = smoothstep(0, 0.06, age) * exp(-max(0, age) / 0.28)
                let origin = p.layout.origin(line, w, cx: W * 0.5, cy: cy)
                let center = CGPoint(x: origin.x + w.width * 0.5, y: origin.y + lineShift)
                let rect = CGRect(x: origin.x - fs * 0.18, y: center.y - fs * 0.58,
                                  width: w.width + fs * 0.36, height: fs * 1.16)
                gaps.append(GapAnchor(
                    rect: rect, center: center, open: open,
                    active: active * presence, progress: w.progress(at: t),
                    hit: burst * presence, cWord: cw, alpha: presence * emerge
                ))
            }
        }

        // 2. Glowing backlit chassis bed + live radiant illumination inside every open gap!
        drawChassisLight(&ctx, gaps: gaps, W: W, H: H, u: u, fs: fs, t: t, pal: pal, hit: musicHit)

        // 3. Stratum 0: Deep diagonal criss-cross truss cables flexing subtly aside from pockets.
        drawCableWall(&ctx, cables: p.truss, gaps: gaps, W: W, H: H, u: u, t: t, pal: pal,
                      musicHit: musicHit, motion: motion, detail: detail,
                      pushRadius: max(fs * 0.92, 24), pushScale: 0.72, segments: env.lowPower ? 14 : 20)

        // 4. Stratum 1: Heavy braided & matte horizontal cables visibly peeling open and bunching
        //    into thick overlapping shoulders above and below every active word pocket!
        drawCableWall(&ctx, cables: p.trunks, gaps: gaps, W: W, H: H, u: u, t: t, pal: pal,
                      musicHit: musicHit, motion: motion, detail: detail,
                      pushRadius: max(fs * 1.05, 30), pushScale: 1.08, segments: env.lowPower ? 18 : 26)

        // 5. Glowing recessed light bed specifically clipped & radiating behind each letter cavity
        //    before the foreground cable layer punches open the letter shapes.
        drawBacklitLetterWells(&ctx, gaps: gaps, fs: fs, u: u, pal: pal, reduce: reduce)

        // 6. Stratum 2: Dense foreground braided surface cables + physical letter-gap cutouts!
        //    Surface cables run across the stage (flexing softly around pockets and letter bars),
        //    then open clean negative-space gaps (`destinationOut`) carved directly into the word glyphs,
        //    rim-lit with recessed cut rubber shadows and bright glowing light pouring out!
        ctx.drawLayer { layer in
            drawCableWall(&layer, cables: p.surface, gaps: gaps, W: W, H: H, u: u, t: t, pal: pal,
                          musicHit: musicHit, motion: motion, detail: detail,
                          pushRadius: max(fs * 0.68, 20), pushScale: 0.56, segments: env.lowPower ? 20 : 28)

            // Carve the exact parted gaps that form the words cleanly out of the dense surface cable mat.
            for g in gaps {
                let punchScaleY = clamp01(Ease.outCubic(g.open) * 1.12)
                guard punchScaleY > 0.02 else { continue }
                let localGlyphs = g.cWord.glyphs.applying(CGAffineTransform(translationX: -g.cWord.word.width * 0.5, y: 0))

                var rimCtx = layer
                rimCtx.translateBy(x: g.center.x, y: g.center.y)
                rimCtx.scaleBy(x: 1.0, y: punchScaleY)

                // Milled dark chassis pocket & machined anodized bezel hugging every parted cable letter.
                rimCtx.stroke(localGlyphs, with: .color(.black.opacity(0.95 * g.alpha)),
                              style: StrokeStyle(lineWidth: max(2.4, fs * 0.145), lineJoin: .round))
                rimCtx.stroke(localGlyphs, with: .linearGradient(
                    Gradient(colors: [pal.steel.mix(pal.cream, 0.35).alpha(0.70 * g.alpha).color,
                                      pal.copper.alpha(0.45 * g.alpha).color,
                                      pal.steel.alpha(0.55 * g.alpha).color]),
                    startPoint: CGPoint(x: 0, y: -fs * 0.55), endPoint: CGPoint(x: 0, y: fs * 0.55)),
                    style: StrokeStyle(lineWidth: max(1.2, fs * 0.056), lineJoin: .round))
                rimCtx.stroke(localGlyphs, with: .color(pal.hot.mix(pal.cream, 0.42).alpha((0.26 + 0.52 * g.active) * g.alpha).color),
                              style: StrokeStyle(lineWidth: max(0.7, fs * 0.022), lineJoin: .round))

                // Cut open the interior gap through the foreground cable mat so the backlit core shines straight out!
                var punch = layer
                punch.blendMode = .destinationOut
                punch.translateBy(x: g.center.x, y: g.center.y)
                punch.scaleBy(x: 1.0, y: punchScaleY)
                punch.fill(localGlyphs, with: .color(.black.opacity(min(1, g.open * 1.35))))
            }
        }

        // 7. Crisp inner bevel + active glowing sweep rim & electric parting sparks across opened cable gaps!
        drawGapAccentsAndSparks(&ctx, gaps: gaps, fs: fs, u: u, t: t, pal: pal, reduce: reduce)
    }

    // MARK: - Helpers

    @MainActor
    private static func drawChassisLight(_ ctx: inout GraphicsContext, gaps: [GapAnchor], W: Double, H: Double,
                                         u: Double, fs: Double, t: Double, pal: Palette, hit: Double) {
        // Subtle rack grid traces running beneath the cable bed.
        let busCount = 7
        for i in 1..<busCount {
            let y = H * Double(i) / Double(busCount)
            var bus = Path()
            bus.move(to: CGPoint(x: 0, y: y))
            bus.addLine(to: CGPoint(x: W, y: y))
            ctx.stroke(bus, with: .color(pal.steel.alpha(0.10 + 0.06 * hit).color), lineWidth: max(0.7, 1.0 * u))
        }

        // Bright warm glow under every parted word bay.
        ctx.drawLayer { glow in
            glow.blendMode = .plusLighter
            for g in gaps {
                let rx = g.rect.width * 0.72
                let ry = fs * 1.45
                let strength = g.open * (0.26 + 0.34 * g.active + 0.25 * g.hit)
                guard strength > 0.01 else { continue }
                var box = glow
                box.translateBy(x: g.center.x, y: g.center.y)
                box.scaleBy(x: rx, y: ry)
                box.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)), with: .radialGradient(
                    Gradient(colors: [pal.hot.mix(pal.cream, 0.24).alpha(min(1, strength)).color,
                                      pal.second.alpha(min(1, strength * 0.42)).color, .clear]),
                    center: .zero, startRadius: 0, endRadius: 1))
            }
        }
        let _ = t
    }

    @MainActor
    private static func drawBacklitLetterWells(_ ctx: inout GraphicsContext, gaps: [GapAnchor],
                                               fs: Double, u: Double, pal: Palette, reduce: Bool) {
        // Fill the glowing cavity light directly inside each letter opening before Stratum 2 punches over it.
        ctx.drawLayer { underLayer in
            underLayer.blendMode = .plusLighter
            for g in gaps {
                let punchScaleY = clamp01(Ease.outCubic(g.open) * 1.12)
                guard punchScaleY > 0.02 else { continue }
                let localGlyphs = g.cWord.glyphs.applying(CGAffineTransform(translationX: -g.cWord.word.width * 0.5, y: 0))
                var under = underLayer
                under.translateBy(x: g.center.x, y: g.center.y)
                under.scaleBy(x: 1.0, y: punchScaleY)
                under.stroke(localGlyphs, with: .color(pal.hot.alpha((0.20 + 0.34 * g.active + 0.22 * g.hit) * g.open).color),
                             style: StrokeStyle(lineWidth: max(2.0, fs * 0.20), lineJoin: .round))
            }
        }
        for g in gaps {
            let punchScaleY = clamp01(Ease.outCubic(g.open) * 1.12)
            guard punchScaleY > 0.02 else { continue }
            let localGlyphs = g.cWord.glyphs.applying(CGAffineTransform(translationX: -g.cWord.word.width * 0.5, y: 0))
            let unlit = pal.hot.mix(pal.steel, 0.48).alpha(0.74 * g.alpha)
            let lit = pal.cream.mix(pal.hot, 0.18 - 0.12 * g.hit).alpha(min(1, (0.96 + 0.08 * g.active) * g.alpha))

            var wc = ctx
            wc.translateBy(x: g.center.x, y: g.center.y)
            wc.scaleBy(x: 1.0, y: punchScaleY)

            // Deep recessed pocket shadow + precision-milled illuminated hardware letter core.
            let x0 = -g.cWord.word.width * 0.5
            wc.fill(localGlyphs.offsetBy(dx: 0, dy: fs * 0.032), with: .color(.black.opacity(0.55 * g.alpha)))
            FX.wipe(&wc, localGlyphs, x: x0, width: g.cWord.word.width, progress: g.progress,
                    unlit: unlit, lit: lit, feather: max(3, fs * 0.12))

            // Machined top glass highlight & recessed inner filament bezel inside the cutout letters.
            var inner = wc
            inner.clip(to: localGlyphs)
            inner.fill(Path(CGRect(x: x0 - 4, y: -fs * 0.56, width: g.cWord.word.width + 8, height: fs * 0.46)),
                       with: .linearGradient(Gradient(colors: [
                           pal.cream.alpha((0.22 + 0.34 * g.active) * g.alpha).color,
                           .clear,
                       ]), startPoint: CGPoint(x: 0, y: -fs * 0.56), endPoint: CGPoint(x: 0, y: -fs * 0.10)))
            wc.stroke(localGlyphs, with: .color(pal.cream.mix(pal.arc, 0.45).alpha((0.18 + 0.36 * g.active) * g.alpha).color),
                      style: StrokeStyle(lineWidth: max(0.6, fs * 0.018), lineJoin: .round))
            let _ = (u, reduce)
        }
    }

    @MainActor
    private static func drawGapAccentsAndSparks(_ ctx: inout GraphicsContext, gaps: [GapAnchor],
                                                fs: Double, u: Double, t: Double, pal: Palette, reduce: Bool) {
        ctx.drawLayer { spillLayer in
            spillLayer.blendMode = .plusLighter
            for g in gaps {
                let punchScaleY = clamp01(Ease.outCubic(g.open) * 1.12)
                guard punchScaleY > 0.02 else { continue }
                let localGlyphs = g.cWord.glyphs.applying(CGAffineTransform(translationX: -g.cWord.word.width * 0.5, y: 0))
                if g.active > 0.03 || g.hit > 0.03 {
                    var spill = spillLayer
                    spill.translateBy(x: g.center.x, y: g.center.y)
                    spill.scaleBy(x: 1.0, y: punchScaleY)
                    spill.stroke(localGlyphs, with: .color(pal.arc.alpha(min(1, (0.28 * g.active + 0.38 * g.hit) * g.alpha)).color),
                                 style: StrokeStyle(lineWidth: max(0.8, fs * 0.032), lineJoin: .round))
                }
            }
        }

        // Subtle ionized spark flecks along newly parted cable shoulders (no jagged chevrons).
        for g in gaps {
            let age = t - g.cWord.word.start
            if !reduce && age >= -0.06 && age < 0.32 {
                let norm = clamp01((age + 0.06) / 0.38)
                let sparkA = sin(norm * .pi) * g.alpha
                for k in 0..<8 {
                    let (h0, h1, h2) = hash3(g.cWord.index, k, Int(g.cWord.word.start * 10), 0x59A4C)
                    let sx = g.center.x + (h0 - 0.5) * g.cWord.word.width * 0.96
                    let side = k % 2 == 0 ? -1.0 : 1.0
                    let sy = g.center.y + side * fs * (0.44 + 0.22 * h1 + norm * 0.14)
                    let r = max(0.8, (1.1 + 1.5 * h2) * u * (1 - 0.5 * norm))
                    ctx.fill(Path(ellipseIn: CGRect(x: sx - r, y: sy - r, width: r * 2, height: r * 2)),
                             with: .color(pal.arc.alpha(min(1, sparkA * 0.85)).color))
                }
            }
        }
    }

    @MainActor
    private static func drawCableWall(_ ctx: inout GraphicsContext, cables: [StratumCable], gaps: [GapAnchor],
                                      W: Double, H: Double, u: Double, t: Double, pal: Palette,
                                      musicHit: Double, motion: Double, detail: Double,
                                      pushRadius: Double, pushScale: Double, segments: Int) {
        let margin = 44.0
        let span = W + margin * 2

        for (ci, cable) in cables.enumerated() {
            var pts: [CGPoint] = []
            pts.reserveCapacity(segments + 1)
            let idleVib = sin(t * cable.speed + cable.phase) * cable.width * 0.14 * motion
            let sagBase = sin(cable.phase * 1.7 + t * 0.35) * cable.sag

            for s in 0...segments {
                let f = Double(s) / Double(segments)
                let x = -margin + span * f
                let baseY = lerp(cable.y0, cable.y1, f) + sin(f * .pi) * (cable.sag + sagBase * 0.35)
                    + sin(f * 8.0 + t * cable.speed + cable.phase) * (2.6 * u + 1.8 * u * musicHit) * motion
                    + idleVib * sin(f * .pi)

                // Deflect cables physically up or down away from active parted word pockets so heavy
                // cable bundles noticeably bow & stack up around every glowing opened lyric gap!
                var deflectY = 0.0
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
                pts.append(CGPoint(x: x, y: baseY + deflectY))
            }

            let path = smoothOpenPath(pts)
            let w = cable.width
            let baseCol = pal.jacket(cable.colorSlot)
            let tintBoost = 0.08 * musicHit
            let mainCol = baseCol.mix(pal.hot, cable.colorSlot == 2 ? 0.20 + tintBoost : 0.03)
            let hiCol = mainCol.mix(pal.cream, 0.34 + 0.12 * musicHit)

            // 1. Deep contact shadow thrown across underlying cables.
            ctx.stroke(path.offsetBy(dx: 0, dy: max(1.5, w * 0.24)),
                       with: .color(.black.opacity(0.62)),
                       style: StrokeStyle(lineWidth: w * 1.16, lineCap: .round, lineJoin: .round))

            // 2. Matte rubber cylinder core + darker edge shading.
            ctx.stroke(path, with: .color(mainCol.mix(pal.backplane, 0.48).color),
                       style: StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round))
            ctx.stroke(path.offsetBy(dx: 0, dy: -w * 0.07), with: .color(mainCol.color),
                       style: StrokeStyle(lineWidth: max(1.0, w * 0.72), lineCap: .round, lineJoin: .round))

            // 3. Optional braided mesh weave pattern along industrial cables.
            if cable.braided && detail > 0.7 && w > 5.5 {
                ctx.stroke(path, with: .color(.black.opacity(0.24)),
                           style: StrokeStyle(lineWidth: max(0.9, w * 0.68), lineCap: .butt,
                                              dash: [max(2.0, w * 0.34), max(2.0, w * 0.34)],
                                              dashPhase: cable.phase * 12))
            }

            // 4. Crisp upper specular ridge giving true rounded cylindrical cable volume.
            ctx.stroke(path.offsetBy(dx: 0, dy: -w * 0.23),
                       with: .color(hiCol.alpha(0.32 + 0.16 * musicHit).color),
                       style: StrokeStyle(lineWidth: max(0.7, w * 0.16), lineCap: .round, lineJoin: .round))

            // 5. Brushed steel / heat-shrink collar clamp binding select trunks together.
            if cable.clamped && pts.count >= 4 {
                let idx = min(pts.count - 2, max(1, Int(cable.clampU * Double(pts.count - 1))))
                let pA = pts[idx], pB = pts[idx + 1]
                let ang = atan2(pB.y - pA.y, pB.x - pA.x)
                let cw = max(8, w * 0.78), ch = w * 1.24
                var clamp = ctx
                clamp.translateBy(x: pA.x, y: pA.y)
                clamp.rotate(by: .radians(ang))
                let collar = Path(roundedRect: CGRect(x: -cw * 0.5, y: -ch * 0.5, width: cw, height: ch), cornerRadius: cw * 0.22)
                clamp.fill(collar, with: .linearGradient(
                    Gradient(colors: [pal.steel.color, pal.rackDark.color, pal.steel.mix(pal.cream, 0.25).color, pal.rackDark.color]),
                    startPoint: CGPoint(x: 0, y: -ch * 0.5), endPoint: CGPoint(x: 0, y: ch * 0.5)))
                clamp.stroke(collar, with: .color(.black.opacity(0.65)), lineWidth: max(0.7, 1.0 * u))
            }
            let _ = ci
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
