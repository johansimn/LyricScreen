import SwiftUI
import AppKit

/// Slime: a glossy, gooey album-coloured takeover. Thick translucent slime oozes across the
/// frame in layered blobs, hanging drips, a breathing bottom puddle and popping bubbles. Each
/// word rises out of the goo as an inflated wet letterform: it wobbles, stretches and springs
/// on the beat, catches white speculars, sags slime drips from its lower edge, and fills with
/// bright wet light as it is sung.
///
/// Everything is a pure function of song time. Word layout, blobs, drips, bubbles and colour
/// slots are built once in `prepare`; every frame uses closed-form motion and batched paths.
struct SlimeStyle: LyricStyle {
    struct Blob: Sendable {
        let x: Double          // normalised canvas x, may sit slightly off-screen
        let y: Double          // normalised canvas y
        let r: Double          // base radius in points
        let phase: Double
        let speed: Double
        let slot: Int
        let depth: Double      // 0 far / soft, 1 near / glossy
    }

    struct Drip: Sendable {
        let x: Double          // normalised canvas x
        let length: Double     // points
        let width: Double      // points
        let phase: Double
        let speed: Double
        let slot: Int
    }

    struct Bubble: Sendable {
        let x: Double
        let y: Double
        let r: Double
        let phase: Double
        let speed: Double
        let slot: Int
    }

    struct Prepared: Sendable {
        let layout: EffectLayout
        let blobs: [Blob]
        let drips: [Drip]
        let bubbles: [Bubble]
        let unit: Double
        let width: Double
        let height: Double
        let seed: UInt64
        let firstEvent: Double
        let lastEvent: Double
        let lowPower: Bool
        let reduceMotion: Bool
    }

    struct Palette {
        let deep, shadow, surface, light: RGBA
        let gooA, gooB, gooMid, gooLight, gooDeep, gooHot, spec, rim, unlit: RGBA

        init(_ env: StyleEnvironment) {
            let h = env.colors.highlight.alpha(1)
            let second = env.colors.secondary.alpha(1)
            let shadowBase = env.albumBackground?.shadow ?? RGBA(0.025, 0.055, 0.042)
            let surfaceBase = env.albumBackground?.surface ?? RGBA(0.055, 0.105, 0.080)
            let albumLight = env.albumBackground?.light ?? RGBA(0.56, 0.68, 0.58)

            // Keep the slime unmistakably album-matched: highlight is the wet body colour,
            // secondary and the cover light tint the shadows, bubbles and rims.
            gooA = h.saturated(0.62, value: 1.0).mix(RGBA(0.25, 1.0, 0.42), 0.06)
            gooB = second.mix(h.hueShifted(0.36), 0.28).saturated(0.55, value: 1.0)
                .mix(surfaceBase, 0.14).alpha(1)
            gooMid = gooA.mix(gooB, 0.42)
            gooLight = gooA.mix(RGBA(0.90, 1.0, 0.82), 0.52).mix(albumLight, 0.18)
            gooHot = gooA.mix(RGBA(1.0, 0.96, 0.55), 0.20).mix(RGBA(1, 1, 1), 0.18)
            gooDeep = shadowBase.mix(gooA, 0.18).mix(RGBA(0.018, 0.070, 0.040), 0.42).alpha(1)
            deep = shadowBase.mix(RGBA(0.012, 0.030, 0.024), 0.48).alpha(1)
            shadow = shadowBase.mix(gooDeep, 0.34).alpha(1)
            surface = surfaceBase.mix(gooB, 0.18).alpha(1)
            light = albumLight.mix(gooLight, 0.34).alpha(1)
            spec = RGBA(1.0, 1.0, 0.965)
            rim = gooLight.mix(spec, 0.35)
            unlit = gooDeep.mix(gooB, 0.32).alpha(1)
        }

        func goo(_ slot: Int) -> RGBA {
            switch slot % 4 {
            case 0: return gooA
            case 1: return gooB
            case 2: return gooMid
            default: return gooHot.mix(gooA, 0.45)
            }
        }
    }

    static let enterLead = 0.55
    static let exitTail = 0.85
    static let bpm = 118.0

    // MARK: - Preparation

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let unit = max(min(W / 1512, H / 560, Double(env.maxContentScale)), 0.18)
        let full = env.surface == .fullScreen
        let low = env.lowPower
        let reduce = env.reduceMotion

        let baseSize: Double = (full ? 58 : 46) * (env.maxContentScale > 1.2 ? 0.94 : 1.0)
        let layout = EffectBuilder.build(
            .aurora, tl, env: env,
            options: .init(baseSize: baseSize, wrap: full ? 0.78 : 0.74, lineSpacing: 1.18),
            spans: { _ in [] }
        )

        var rng = SeededRandom(env.seed, 0x51A1E5)

        // Layered slime blobs: big soft background pools plus a few glossy foreground globs.
        let blobCount = reduce ? 16 : (low ? 20 : (full ? 42 : 30))
        var blobs: [Blob] = []
        blobs.reserveCapacity(blobCount)
        for i in 0..<blobCount {
            let depth = i % 3 == 0 ? rng.range(0.68, 1.0) : rng.range(0.0, 0.62)
            let near = i % 3 == 0
            blobs.append(Blob(
                x: rng.range(-0.08, 1.08),
                y: rng.range(-0.08, 1.08),
                r: (near ? rng.range(48, 128) : rng.range(95, 260)) * max(unit, 0.62),
                phase: rng.range(0, 6.283),
                speed: rng.range(0.55, 1.35),
                slot: i % 4,
                depth: depth
            ))
        }

        // Viscous drips hanging from the top edge.
        let dripCount = reduce ? 8 : (low ? 9 : (full ? 16 : 11))
        var drips: [Drip] = []
        drips.reserveCapacity(dripCount)
        for i in 0..<dripCount {
            drips.append(Drip(
                x: rng.range(0.025, 0.975),
                length: rng.range(0.085, 0.245) * H,
                width: rng.range(9, 25) * max(unit, 0.55),
                phase: rng.range(0, 6.283),
                speed: rng.range(0.55, 1.25),
                slot: i % 4
            ))
        }

        // Floating bubbles and popping beat rings.
        let bubbleCount = reduce ? 10 : (low ? 12 : (full ? 36 : 24))
        var bubbles: [Bubble] = []
        bubbles.reserveCapacity(bubbleCount)
        for i in 0..<bubbleCount {
            bubbles.append(Bubble(
                x: rng.range(0.03, 0.97),
                y: rng.range(0.06, 0.94),
                r: rng.range(3.0, 12.5) * max(unit, 0.58),
                phase: rng.range(0, 6.283),
                speed: rng.range(0.55, 1.5),
                slot: i % 4
            ))
        }

        let firstStart = layout.lines.first?.start ?? 0
        let lastLine = layout.lines.last
        let lastEnd = lastLine.map { max($0.end, $0.lastWordEnd) } ?? 0
        return Prepared(
            layout: layout,
            blobs: blobs,
            drips: drips,
            bubbles: bubbles,
            unit: unit,
            width: W,
            height: H,
            seed: env.seed,
            firstEvent: firstStart - Self.enterLead - 0.45,
            lastEvent: lastEnd + Self.exitTail + 0.65,
            lowPower: low,
            reduceMotion: reduce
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
        let fps: Float = p.reduceMotion ? 30 : (p.lowPower ? 60 : 120)
        return .animating(fps: fps)
    }

    // MARK: - Scene

    @MainActor
    private static func draw(_ ctx: inout GraphicsContext, p: Prepared, t: Double, env: StyleEnvironment) {
        let W = p.width, H = p.height, u = p.unit
        let pal = Palette(env)
        let reduce = p.reduceMotion
        let motion = reduce ? 0.24 : 1.0
        let detail = reduce ? 0.55 : (p.lowPower ? 0.68 : 1.0)
        let layout = p.layout

        let beatPhase = t * (Self.bpm / 60.0) * 2 * .pi
        let beatWave = 0.5 + 0.5 * sin(beatPhase)
        let hit = pow(beatWave, 3.0) * motion
        let energy = min(EffectTiming.energy(layout, at: t, decay: 0.32), 1.6) * motion
        let drive = min(1.25, energy)

        // Deep wet backdrop with an album-coloured pool breathing behind the words.
        let all = Path(CGRect(x: 0, y: 0, width: W, height: H))
        ctx.fill(all, with: .linearGradient(
            Gradient(colors: [pal.deep.color, pal.shadow.color, pal.deep.mix(pal.surface, 0.42).color]),
            startPoint: .zero, endPoint: CGPoint(x: W, y: H)))
        ctx.fill(all, with: .radialGradient(
            Gradient(colors: [pal.gooA.alpha(0.16 + 0.06 * drive + 0.04 * hit).color,
                              pal.gooB.alpha(0.06 + 0.04 * drive).color, .clear]),
            center: CGPoint(x: W * 0.5, y: H * 0.47), startRadius: 0, endRadius: max(W, H) * 0.74))

        // 1. Soft background blobs — overlapping album-coloured pools.
        for blob in p.blobs where blob.depth < 0.66 {
            let cx = W * blob.x + sin(t * 0.19 * blob.speed + blob.phase) * blob.r * 0.24 * motion
            let cy = H * blob.y + cos(t * 0.15 * blob.speed + blob.phase * 1.3) * blob.r * 0.17 * motion
            let pulse = 1 + 0.10 * sin(t * 0.43 * blob.speed + blob.phase * 1.7) * motion
                + 0.17 * hit + 0.11 * drive * blob.depth
            let r = blob.r * pulse
            let col = pal.goo(blob.slot)
            let center = CGPoint(x: cx, y: cy)
            ctx.fill(FX.circle(center, r), with: .radialGradient(
                Gradient(colors: [col.alpha(0.46).color, pal.gooDeep.alpha(0.30).color, col.alpha(0).color]),
                center: center, startRadius: 0, endRadius: r))
        }

        // 2. Hanging top drips with glossy bulbs.
        for (i, drip) in p.drips.enumerated() {
            if !p.lowPower || i < 7 {
                drawDrip(&ctx, drip: drip, W: W, H: H, u: u, t: t, pal: pal,
                         energy: drive, hit: hit, reduce: reduce)
            }
        }

        // 3. Bottom slime puddle with a slow breathing lip.
        drawPuddle(&ctx, W: W, H: H, u: u, t: t, pal: pal, drive: drive, hit: hit, reduce: reduce)

        // 4. Glossy foreground blobs (thick, wet, with speculars).
        for (i, blob) in p.blobs.enumerated() where i % 3 == 0 {
            let cx = W * blob.x + sin(t * 0.17 * blob.speed + blob.phase) * blob.r * 0.20 * motion
            let cy = H * blob.y + cos(t * 0.13 * blob.speed + blob.phase * 1.4) * blob.r * 0.15 * motion
            let pulse = 1 + 0.085 * sin(t * 0.41 * blob.speed + blob.phase) * motion
                + 0.18 * hit + 0.08 * drive
            let rx = blob.r * 1.30 * pulse
            let ry = blob.r * 0.78 * pulse
            let angle = sin(t * 0.16 * blob.speed + blob.phase) * 0.20 * motion + Double(i) * 0.9
            let path = blobPath(center: CGPoint(x: cx, y: cy), rx: rx, ry: ry, rotation: angle)
            let col = pal.goo(blob.slot)
            let hi = CGPoint(x: cx - rx * 0.26, y: cy - ry * 0.34)
            ctx.fill(path, with: .radialGradient(
                Gradient(colors: [pal.gooLight.alpha(0.92).color, col.alpha(0.95).color,
                                  pal.gooMid.alpha(0.94).color, pal.gooDeep.alpha(0.96).color]),
                center: hi, startRadius: 0, endRadius: max(rx, ry) * 1.38))
            ctx.stroke(path, with: .color(pal.gooDeep.alpha(0.58).color),
                       lineWidth: max(1.2, 2.0 * u))
            // Wet crescent and a tiny bubble catch the light.
            let specC = CGPoint(x: cx - rx * 0.34, y: cy - ry * 0.44)
            let specPath = blobPath(center: specC, rx: rx * 0.28, ry: ry * 0.10, rotation: angle - 0.22)
            ctx.fill(specPath, with: .color(pal.spec.alpha((0.42 + 0.20 * hit) * detail).color))
            if detail > 0.8 {
                ctx.fill(FX.circle(CGPoint(x: cx + rx * 0.24, y: cy - ry * 0.28), max(1.2, ry * 0.055)),
                         with: .color(pal.spec.alpha(0.34 + 0.22 * hit).color))
            }
        }

        // 5. Background bubbles.
        drawBubbles(&ctx, p: p, t: t, pal: pal, W: W, H: H, u: u, hit: hit, reduce: reduce, foreground: false)

        // 6. Slime lyrics: wet inflated letters that spring, wobble and drip.
        let visible = layout.onStage(t, enter: Self.enterLead, exit: Self.exitTail)
        let fs = layout.fontSize
        let cy = layout.centreY(env, at: env.surface == .fullScreen ? 0.52 : 0.50)
        for stage in visible {
            let line = stage.line
            let alpha = stage.presence
            guard alpha > 0.004 else { continue }
            let rise = stage.shift(layout.lineHeight * 0.88)

            for (wi, word) in line.words.enumerated() {
                guard let shape = layout.shape(line, wi) else { continue }
                let age = t - word.start
                let enter = smoothstep(-0.42, 0.10, age)
                guard enter > 0.002 else { continue }
                var wordOrigin = layout.origin(line, word, cx: W * 0.5, cy: cy)
                wordOrigin.y += rise
                let wordCenter = CGPoint(x: wordOrigin.x + word.width * 0.5, y: wordOrigin.y)

                let activeEnd = max(word.end, word.start + 0.16)
                let active = smoothstep(-0.06, 0.10, age)
                    * (1 - smoothstep(activeEnd - 0.05, activeEnd + 0.24, t))
                let wordEnergy = smoothstep(0, 0.08, age) * exp(-max(age, 0) / 0.32)
                let spring = Ease.spring(age + 0.045, response: 0.34, damping: 0.52)
                let pop = 1 + 0.075 * active + 0.045 * hit * drive
                let baseScale = (0.62 + 0.38 * spring) * pop
                let scale = min(max(baseScale, 0.42), 1.30)
                let stretch = reduce ? 0
                    : sin(t * 5.3 + Double(wi) * 1.31 + Double(line.index) * 0.7)
                        * (0.026 + 0.030 * active + 0.020 * hit * drive)
                let bob = sin(t * 2.15 + Double(wi) * 1.7 + Double(line.index) * 0.6)
                    * fs * 0.022 * (0.35 + 0.65 * drive) * (reduce ? 0.25 : 1)
                let enterRot = (1 - smoothstep(-0.42, 0.28, age)) * -0.055
                let wobbleRot = reduce ? 0 : sin(t * 2.45 + Double(wi) * 1.9) * 0.017 * (0.35 + 0.65 * drive + 0.5 * active)
                let wordAlpha = alpha * (0.34 + 0.66 * enter)

                // Transform the glyph outlines into word-local coordinates (centre = 0, 0).
                let localGlyphs = shape.glyphs.applying(
                    CGAffineTransform(translationX: -word.width * 0.5, y: 0))

                var wc = ctx
                wc.translateBy(x: wordCenter.x, y: wordCenter.y + bob)
                wc.rotate(by: .radians(enterRot + wobbleRot))
                wc.scaleBy(x: scale * (1 + stretch), y: scale * (1 - stretch))

                // Slime drips sagging from the bottom edge of the word.
                let yBase = fs * 0.30
                let dripN = reduce || p.lowPower ? 2 : 3
                for k in 0..<dripN {
                    let (h0, h1, h2) = hash3(wi, k, line.index + 17, 0x511AE)
                    let dx = (h0 - 0.5) * word.width * 0.80
                    let dw = fs * (0.046 + 0.056 * h2)
                    let len = fs * (0.16 + 0.42 * h1)
                        * (0.46 + 0.54 * min(drive, 1.25) + 0.30 * hit + 0.16 * wordEnergy)
                        * (reduce ? 0.36 : 1.0)
                    drawSlimeDrip(&wc, x: dx, y: yBase, length: len, width: dw, pal: pal,
                                  alpha: wordAlpha * (0.72 + 0.24 * active), wobble: stretch * 4 + (reduce ? 0 : sin(t * 2.8 + h0 * 6.283) * 0.10))
                }

                // Wet glow under the active word.
                if active > 0.02 && detail > 0.62 {
                    wc.drawLayer { glow in
                        glow.addFilter(.shadow(color: pal.gooA.alpha(0.55 * active * wordAlpha).color,
                                               radius: 13 * u * (0.75 + 0.35 * active)))
                        glow.fill(localGlyphs, with: .color(pal.gooA.alpha(0.34 * active * wordAlpha).color))
                    }
                }

                // Dark wet contact shadow.
                var shadowCtx = wc
                shadowCtx.translateBy(x: 0, y: fs * 0.055)
                shadowCtx.fill(localGlyphs, with: .color(.black.opacity(0.42 * wordAlpha)))

                // Gooey body: deep rim, album-tinted gradient, bright top and wet speculars.
                wc.fill(localGlyphs, with: .linearGradient(
                    Gradient(colors: [
                        pal.gooLight.alpha(0.96 * wordAlpha).color,
                        pal.gooA.alpha(0.98 * wordAlpha).color,
                        pal.gooB.alpha(0.96 * wordAlpha).color,
                        pal.gooDeep.alpha(0.98 * wordAlpha).color,
                    ]),
                    startPoint: CGPoint(x: 0, y: -fs * 0.62),
                    endPoint: CGPoint(x: 0, y: fs * 0.62)))
                wc.stroke(localGlyphs, with: .color(pal.gooDeep.alpha(0.78 * wordAlpha).color),
                          style: StrokeStyle(lineWidth: max(1.1, fs * 0.050), lineJoin: .round))

                // Clip to the glyphs for gloss, bubbles and the karaoke light wipe.
                var inside = wc
                inside.clip(to: localGlyphs)

                // Thin bright inner edge along the top of the letters.
                inside.stroke(localGlyphs, with: .color(pal.rim.alpha((0.34 + 0.25 * active) * wordAlpha).color),
                              style: StrokeStyle(lineWidth: max(0.8, fs * 0.024), lineJoin: .round))

                // Big soft specular on the upper-left of the word.
                let glossRect = CGRect(x: -word.width * 0.46, y: -fs * 0.54, width: word.width * 0.92, height: fs * 0.60)
                inside.fill(Path(ellipseIn: glossRect), with: .linearGradient(
                    Gradient(colors: [pal.spec.alpha((0.46 + 0.22 * active + 0.12 * hit) * wordAlpha).color,
                                      pal.gooLight.alpha(0.15 * wordAlpha).color,
                                      pal.spec.alpha(0).color]),
                    startPoint: CGPoint(x: 0, y: -fs * 0.58),
                    endPoint: CGPoint(x: 0, y: -fs * 0.02)))

                // Small trapped bubbles inside the letters.
                let bubbleN = p.lowPower || reduce ? 2 : 4
                for k in 0..<bubbleN {
                    let (b0, b1, b2) = hash3(k, wi + 3, line.index + 41, 0xB0BB1E)
                    let bx = (b0 - 0.5) * word.width * 0.82
                    let by = (b1 - 0.5) * fs * 0.62
                    let br = fs * (0.018 + 0.030 * b2) * (1 + 0.22 * hit * sin(t * 3.0 + b0 * 9))
                    let c = CGPoint(x: bx, y: by)
                    inside.fill(FX.circle(c, br), with: .color(pal.gooLight.alpha(0.28 * wordAlpha).color))
                    inside.stroke(FX.circle(c, br), with: .color(pal.spec.alpha(0.52 * wordAlpha).color),
                                  lineWidth: max(0.6, br * 0.28))
                    inside.fill(FX.circle(CGPoint(x: bx - br * 0.30, y: by - br * 0.32), br * 0.26),
                                with: .color(pal.spec.alpha(0.75 * wordAlpha).color))
                }

                // Karaoke glow: wet bright slime spreads left-to-right as the word is sung.
                let progress = age > 0 ? word.progress(at: t) : 0
                if progress > 0.001 {
                    var lit = inside
                    let edge = -word.width * 0.5 - fs * 0.14
                    let reach = (word.width + fs * 0.28) * progress
                    lit.clip(to: Path(CGRect(x: edge, y: -fs, width: reach, height: fs * 2)))
                    lit.fill(localGlyphs, with: .linearGradient(
                        Gradient(colors: [pal.spec.alpha((0.38 + 0.25 * active) * wordAlpha).color,
                                          pal.gooLight.alpha((0.30 + 0.22 * active) * wordAlpha).color,
                                          pal.gooHot.alpha(0.18 * wordAlpha).color]),
                        startPoint: CGPoint(x: 0, y: -fs * 0.56),
                        endPoint: CGPoint(x: 0, y: fs * 0.58)))
                }

                // Specular glints sitting on top of a few glyph bowls.
                if detail > 0.62 {
                    let gN = p.lowPower ? 1 : 2
                    for k in 0..<gN {
                        let (g0, g1, _) = hash3(wi, k, line.index + 73, 0x61A55)
                        let gx = (g0 - 0.5) * word.width * 0.68
                        let gy = -fs * (0.18 + 0.20 * g1)
                        let gs = fs * (0.055 + 0.035 * g1)
                        inside.fill(blobPath(center: CGPoint(x: gx, y: gy), rx: gs * 1.5, ry: gs * 0.54, rotation: -0.35),
                                    with: .color(pal.spec.alpha((0.62 + 0.22 * active) * wordAlpha).color))
                    }
                }

                // Nova-like ring and slime droplet spray at the moment the word pops in.
                if !reduce && age >= 0 && age < 0.46 {
                    let a = clamp01(age / 0.46)
                    let decay = (1 - a) * (1 - a)
                    let ringR = max(word.width * 0.62, fs * 0.72) * (0.72 + 0.48 * Ease.outCubic(a))
                    ctx.stroke(Path(ellipseIn: CGRect(x: wordCenter.x - ringR, y: wordCenter.y - fs * 0.36,
                                                      width: ringR * 2, height: fs * 0.72)),
                               with: .color(pal.gooLight.alpha((0.50 + 0.35 * active) * decay * wordAlpha).color),
                               lineWidth: max(1.2, fs * 0.038 * (1 - 0.45 * a)))
                    let reach = Ease.outCubic(a) * fs * 1.25
                    for k in 0..<8 {
                        let phase = Double(k) * 2.399963 + Double(wi) * 1.3 + Double(line.index) * 0.4
                        let speed = 0.55 + 0.45 * abs(sin(Double(k) * 1.7 + Double(wi)))
                        let rr = reach * speed
                        let drop = CGPoint(x: wordCenter.x + cos(phase) * rr * 1.15,
                                           y: wordCenter.y + sin(phase) * rr * 0.70 - fs * 0.10)
                        let dr = fs * (k % 3 == 0 ? 0.065 : 0.040) * (1 - 0.45 * a)
                        ctx.fill(FX.circle(drop, dr), with: .color(pal.gooLight.mix(pal.spec, 0.35).alpha((0.86 * decay * wordAlpha)).color))
                    }
                }
            }
        }

        // 7. Foreground bubbles and a few bright drifting slime droplets.
        drawBubbles(&ctx, p: p, t: t, pal: pal, W: W, H: H, u: u, hit: hit, reduce: reduce, foreground: true)
    }

    // MARK: - Slime helpers

    private static func blobPath(center: CGPoint, rx: Double, ry: Double, rotation: Double) -> Path {
        let base = Path(ellipseIn: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2))
        let t = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: rotation)
        return base.applying(t)
    }

    @MainActor
    private static func drawDrip(_ ctx: inout GraphicsContext, drip: Drip, W: Double, H: Double, u: Double,
                                 t: Double, pal: Palette, energy: Double, hit: Double, reduce: Bool) {
        let x = W * drip.x + sin(t * 0.33 * drip.speed + drip.phase) * 11 * u * (reduce ? 0.25 : 1)
        let stretch = 0.50 + 0.18 * sin(t * 0.44 * drip.speed + drip.phase) * (reduce ? 0.3 : 1)
            + 0.32 * min(energy, 1.25) + 0.15 * hit
        let len = drip.length * (reduce ? 0.70 : 1) * stretch
        let w = drip.width * (0.86 + 0.17 * sin(t * 0.57 + drip.phase))
        let bulb = w * 0.47
        let yEnd = len
        let col = pal.goo(drip.slot)
        let wobble = reduce ? 0 : sin(t * 0.9 + drip.phase) * w * 0.10

        var path = Path()
        path.move(to: CGPoint(x: x - w * 0.44, y: -14))
        path.addQuadCurve(to: CGPoint(x: x - w * 0.36 + wobble, y: yEnd * 0.68),
                          control: CGPoint(x: x - w * 0.52, y: yEnd * 0.34))
        path.addCurve(to: CGPoint(x: x - bulb, y: yEnd),
                      control1: CGPoint(x: x - w * 0.40 + wobble, y: yEnd * 0.86),
                      control2: CGPoint(x: x - bulb * 0.94, y: yEnd - bulb * 0.62))
        path.addCurve(to: CGPoint(x: x + bulb, y: yEnd),
                      control1: CGPoint(x: x - bulb, y: yEnd + bulb * 0.94),
                      control2: CGPoint(x: x + bulb, y: yEnd + bulb * 0.94))
        path.addCurve(to: CGPoint(x: x + w * 0.36 + wobble, y: yEnd * 0.68),
                      control1: CGPoint(x: x + bulb * 0.94, y: yEnd - bulb * 0.62),
                      control2: CGPoint(x: x + w * 0.40 + wobble, y: yEnd * 0.86))
        path.addQuadCurve(to: CGPoint(x: x + w * 0.44, y: -14),
                          control: CGPoint(x: x + w * 0.52, y: yEnd * 0.34))
        path.closeSubpath()
        ctx.fill(path, with: .linearGradient(
            Gradient(colors: [col.alpha(0.92).color, pal.gooMid.alpha(0.94).color, pal.gooDeep.alpha(0.96).color]),
            startPoint: CGPoint(x: x, y: 0), endPoint: CGPoint(x: x, y: yEnd + bulb)))
        ctx.stroke(path, with: .color(pal.gooLight.alpha(0.30).color), lineWidth: max(0.8, 1.2 * u))
        // Glossy streak down the stem and a bright dot on the bulb.
        var streak = Path()
        streak.move(to: CGPoint(x: x - w * 0.20, y: yEnd * 0.10 + 8))
        streak.addQuadCurve(to: CGPoint(x: x - bulb * 0.36, y: yEnd - bulb * 0.34),
                            control: CGPoint(x: x - w * 0.22 + wobble, y: yEnd * 0.68))
        ctx.stroke(streak, with: .color(pal.spec.alpha(0.34 + 0.14 * hit).color),
                   style: StrokeStyle(lineWidth: max(1.0, w * 0.12), lineCap: .round))
        ctx.fill(FX.circle(CGPoint(x: x - bulb * 0.28, y: yEnd - bulb * 0.32), max(1.2, bulb * 0.26)),
                 with: .color(pal.spec.alpha(0.66).color))
    }

    @MainActor
    private static func drawPuddle(_ ctx: inout GraphicsContext, W: Double, H: Double, u: Double, t: Double,
                                   pal: Palette, drive: Double, hit: Double, reduce: Bool) {
        let base = H * 0.052
        let amp = H * (0.022 + 0.026 * min(drive, 1.25) + 0.014 * hit) * (reduce ? 0.35 : 1)
        let steps = 28
        var pool = Path()
        pool.move(to: CGPoint(x: 0, y: H))
        for s in 0...steps {
            let x = W * Double(s) / Double(steps)
            let y = H - base - sin(Double(s) * 0.86 + t * 0.62) * amp
                - sin(Double(s) * 0.41 - t * 0.37 + 1.3) * amp * 0.56
            pool.addLine(to: CGPoint(x: x, y: y))
        }
        pool.addLine(to: CGPoint(x: W, y: H))
        pool.closeSubpath()
        ctx.fill(pool, with: .linearGradient(
            Gradient(colors: [pal.gooA.alpha(0.80).color, pal.gooMid.alpha(0.92).color, pal.gooDeep.alpha(0.98).color]),
            startPoint: CGPoint(x: 0, y: H * 0.88), endPoint: CGPoint(x: 0, y: H)))
        var lip = Path()
        lip.move(to: CGPoint(x: 0, y: H - base))
        for s in 1...steps {
            let x = W * Double(s) / Double(steps)
            let y = H - base - sin(Double(s) * 0.86 + t * 0.62) * amp
                - sin(Double(s) * 0.41 - t * 0.37 + 1.3) * amp * 0.56
            lip.addLine(to: CGPoint(x: x, y: y))
        }
        ctx.stroke(lip, with: .color(pal.gooLight.alpha(0.38 + 0.20 * hit).color),
                   style: StrokeStyle(lineWidth: max(1.2, 2.0 * u), lineCap: .round))
        // Wide wet highlight across the puddle.
        ctx.fill(blobPath(center: CGPoint(x: W * 0.34, y: H - base * 0.86), rx: W * 0.18, ry: max(1.6, 3.2 * u),
                          rotation: -0.05),
                 with: .color(pal.spec.alpha(0.18 + 0.12 * hit).color))
        ctx.fill(blobPath(center: CGPoint(x: W * 0.70, y: H - base * 0.48), rx: W * 0.10, ry: max(1.3, 2.6 * u),
                          rotation: 0.04),
                 with: .color(pal.spec.alpha(0.14 + 0.10 * hit).color))
    }

    private static func drawSlimeDrip(_ ctx: inout GraphicsContext, x: Double, y: Double, length: Double,
                                     width: Double, pal: Palette, alpha: Double, wobble: Double) {
        guard length > 0.5, alpha > 0.004 else { return }
        let bulb = width * 0.55
        let end = y + length
        var path = Path()
        path.move(to: CGPoint(x: x - width * 0.45, y: y - width * 0.25))
        path.addQuadCurve(to: CGPoint(x: x - width * 0.32 + wobble, y: end - bulb),
                          control: CGPoint(x: x - width * 0.44 + wobble * 0.3, y: y + length * 0.48))
        path.addCurve(to: CGPoint(x: x - bulb, y: end),
                      control1: CGPoint(x: x - width * 0.32 + wobble, y: end - bulb * 0.50),
                      control2: CGPoint(x: x - bulb * 0.92, y: end - bulb * 0.70))
        path.addCurve(to: CGPoint(x: x + bulb, y: end),
                      control1: CGPoint(x: x - bulb, y: end + bulb * 0.92),
                      control2: CGPoint(x: x + bulb, y: end + bulb * 0.92))
        path.addCurve(to: CGPoint(x: x + width * 0.32 + wobble, y: end - bulb),
                      control1: CGPoint(x: x + bulb * 0.92, y: end - bulb * 0.70),
                      control2: CGPoint(x: x + width * 0.32 + wobble, y: end - bulb * 0.50))
        path.addQuadCurve(to: CGPoint(x: x + width * 0.45, y: y - width * 0.25),
                          control: CGPoint(x: x + width * 0.44 + wobble * 0.3, y: y + length * 0.48))
        path.closeSubpath()
        ctx.fill(path, with: .linearGradient(
            Gradient(colors: [pal.gooLight.alpha(0.72 * alpha).color,
                              pal.gooA.alpha(0.88 * alpha).color,
                              pal.gooB.alpha(0.86 * alpha).color,
                              pal.gooDeep.alpha(0.92 * alpha).color]),
            startPoint: CGPoint(x: x, y: y), endPoint: CGPoint(x: x, y: end + bulb)))
        ctx.fill(FX.circle(CGPoint(x: x - bulb * 0.25, y: end - bulb * 0.22), max(0.6, bulb * 0.28)),
                 with: .color(pal.spec.alpha(0.66 * alpha).color))
    }

    @MainActor
    private static func drawBubbles(_ ctx: inout GraphicsContext, p: Prepared, t: Double, pal: Palette,
                                    W: Double, H: Double, u: Double, hit: Double, reduce: Bool, foreground: Bool) {
        for (i, bubble) in p.bubbles.enumerated() {
            let isForeground = i % 5 == 0
            guard isForeground == foreground else { continue }
            if p.lowPower && i % 2 == 1 { continue }
            let x = W * bubble.x + sin(t * 0.47 * bubble.speed + bubble.phase) * W * 0.016 * (reduce ? 0.25 : 1)
            let y = H * bubble.y + cos(t * 0.34 * bubble.speed + bubble.phase * 1.3) * H * 0.022 * (reduce ? 0.25 : 1)
            let bob = sin(t * 1.4 * bubble.speed + bubble.phase) * bubble.r * 0.16 * (reduce ? 0.2 : 1)
            let r = bubble.r * (foreground ? 1.25 : 0.92)
                * (1 + 0.20 * hit * sin(t * 2.6 + bubble.phase) + 0.08 * hit)
            let c = CGPoint(x: x, y: y + bob)
            let col = pal.goo(bubble.slot)
            ctx.fill(FX.circle(c, r), with: .radialGradient(
                Gradient(colors: [pal.gooLight.alpha(0.42).color, col.alpha(0.22).color, pal.gooDeep.alpha(0.24).color]),
                center: CGPoint(x: c.x - r * 0.25, y: c.y - r * 0.30), startRadius: 0, endRadius: r * 1.25))
            ctx.stroke(FX.circle(c, r), with: .color(pal.gooLight.alpha(0.46 + 0.16 * hit).color),
                       lineWidth: max(0.7, 1.1 * u))
            ctx.fill(FX.circle(CGPoint(x: c.x - r * 0.30, y: c.y - r * 0.32), max(0.6, r * 0.24)),
                     with: .color(pal.spec.alpha(0.72).color))
            // Every third bubble pops a thin ring on the beat.
            if i % 3 == 0 && hit > 0.25 && !reduce {
                let ring = r * (1.25 + 0.95 * hit)
                let a = (hit - 0.25) * 0.95
                ctx.stroke(FX.circle(c, ring), with: .color(pal.gooLight.alpha(a).color),
                           lineWidth: max(0.8, 1.4 * u * (1.15 - 0.5 * hit)))
            }
        }
    }
}
