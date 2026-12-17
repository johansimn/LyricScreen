import SwiftUI
import AppKit

/// Slime: a viscous, glossy, album-coloured liquid world. Smooth undulating ooze curtains drip
/// from above with stretching taffy filaments and detaching droplets, a deep churning vat
/// ripples along the floor, and organic fluid masses drift with wet specular highlights and
/// suspended bubbles. Lyrics erupt as elastic translucent gel typography with elastic drips
/// and clean spacing as each word swells on the beat.
struct SlimeStyle: LyricStyle {
    struct Glob: Sendable {
        let x: Double
        let y: Double
        let rx: Double
        let ry: Double
        let phase: Double
        let speed: Double
        let slot: Int
        let depth: Double      // 0 far subsurface glow, 1 near glossy mass
        let lobes: Int
        let rot: Double
    }

    struct CurtainDrop: Sendable {
        let x: Double          // normalized 0..1
        let depth: Double      // max curtain sag (points)
        let width: Double      // crown width (points)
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
        let crisp: Bool
    }

    struct Prepared: Sendable {
        let layout: EffectLayout
        let globs: [Glob]
        let drops: [CurtainDrop]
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
        let gooA, gooB, gooMid, gooBright, gooDeep, gooCore, spec, rim: RGBA

        init(_ env: StyleEnvironment) {
            let h = env.colors.highlight.alpha(1)
            let second = env.colors.secondary.alpha(1)
            let shadowBase = env.albumBackground?.shadow ?? RGBA(0.016, 0.042, 0.032)
            let surfaceBase = env.albumBackground?.surface ?? RGBA(0.038, 0.088, 0.068)
            let albumLight = env.albumBackground?.light ?? RGBA(0.54, 0.72, 0.56)

            // Vivid saturated gel hues derived from the album palette without muddy greying.
            gooA = h.saturated(0.76, value: 1.0)
            let altSecond = second.luminance < 0.14 ? h.hueShifted(0.32) : second
            gooB = altSecond.mix(h.hueShifted(0.24), 0.22).saturated(0.68, value: 0.98)
            gooMid = gooA.mix(gooB, 0.44)
            gooBright = gooA.mix(RGBA(0.92, 1.0, 0.86), 0.48).mix(albumLight, 0.12)
            gooCore = gooA.mix(RGBA(1.0, 0.98, 0.78), 0.36)
            gooDeep = shadowBase.mix(gooB, 0.36).mix(RGBA(0.010, 0.045, 0.032), 0.28).alpha(1)
            deep = shadowBase.mix(RGBA(0.008, 0.020, 0.018), 0.55).alpha(1)
            shadow = shadowBase.mix(gooDeep, 0.26).alpha(1)
            surface = surfaceBase.mix(gooB, 0.22).alpha(1)
            light = albumLight.mix(gooBright, 0.36).alpha(1)
            spec = RGBA(1.0, 1.0, 0.975)
            rim = gooBright.mix(spec, 0.44)
        }

        func goo(_ slot: Int) -> RGBA {
            switch slot % 4 {
            case 0: return gooA
            case 1: return gooB
            case 2: return gooMid
            default: return gooCore.mix(gooA, 0.32)
            }
        }
    }

    static let enterLead = 0.42
    static let exitTail = 0.62
    static let bpm = 116.0

    // MARK: - Preparation

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let unit = max(min(W / 1512, H / 560, Double(env.maxContentScale)), 0.18)
        let full = env.surface == .fullScreen
        let low = env.lowPower
        let reduce = env.reduceMotion

        let baseSize: Double = (full ? 90 : 74) * (env.maxContentScale > 1.2 ? 0.94 : 1.0)
        let layout = EffectBuilder.build(
            .aurora, tl, env: env,
            options: .init(baseSize: baseSize, wrap: full ? 0.78 : 0.76, lineSpacing: 1.22,
                           rounded: true, weight: .black),
            spans: { _ in [] }
        )

        var rng = SeededRandom(env.seed, 0x51A1E5)

        // Deep glowing subsurface pools + corner/edge framing organic globs.
        // Positioned mostly toward perimeter and upper/lower thirds so lyrics command center stage.
        let globCount = reduce ? 10 : (low ? 12 : (full ? 22 : 16))
        var globs: [Glob] = []
        globs.reserveCapacity(globCount)
        for i in 0..<globCount {
            let far = i < globCount / 2
            let depth = far ? rng.range(0.08, 0.42) : rng.range(0.65, 1.0)
            let edgeSide = i % 4
            let x: Double
            let y: Double
            if far {
                x = rng.range(0.04, 0.96)
                y = rng.range(0.10, 0.92)
            } else {
                switch edgeSide {
                case 0: x = rng.range(-0.04, 0.24); y = rng.range(0.08, 0.88)
                case 1: x = rng.range(0.76, 1.04); y = rng.range(0.08, 0.88)
                case 2: x = rng.range(0.14, 0.86); y = rng.range(-0.02, 0.18)
                default: x = rng.range(0.14, 0.86); y = rng.range(0.80, 1.02)
                }
            }
            let baseR = (far ? rng.range(130, 290) : rng.range(54, 118)) * max(unit, 0.56)
            globs.append(Glob(
                x: x, y: y,
                rx: baseR * rng.range(0.95, 1.45),
                ry: baseR * rng.range(0.68, 1.05),
                phase: rng.range(0, 6.283),
                speed: rng.range(0.45, 1.15),
                slot: i % 4,
                depth: depth,
                lobes: (i % 3) + 3,
                rot: rng.range(-0.6, 0.6)
            ))
        }

        // Top ceiling drip clusters spaced cleanly across width.
        let dropCount = reduce ? 6 : (low ? 7 : (full ? 12 : 9))
        var drops: [CurtainDrop] = []
        drops.reserveCapacity(dropCount)
        for i in 0..<dropCount {
            let slotX = (Double(i) + 0.25 + rng.range(0.0, 0.55)) / Double(dropCount)
            drops.append(CurtainDrop(
                x: slotX,
                depth: rng.range(0.12, 0.30) * H,
                width: rng.range(18, 42) * max(unit, 0.55),
                phase: rng.range(0, 6.283),
                speed: rng.range(0.48, 1.05),
                slot: i % 4
            ))
        }

        // Rising luminous micro-bubbles across the goo bath.
        let bubbleCount = reduce ? 12 : (low ? 16 : (full ? 42 : 28))
        var bubbles: [Bubble] = []
        bubbles.reserveCapacity(bubbleCount)
        for i in 0..<bubbleCount {
            bubbles.append(Bubble(
                x: rng.range(0.03, 0.97),
                y: rng.range(0.06, 0.94),
                r: rng.range(2.2, 9.5) * max(unit, 0.55),
                phase: rng.range(0, 6.283),
                speed: rng.range(0.45, 1.35),
                slot: i % 4,
                crisp: i % 2 == 0
            ))
        }

        let firstStart = layout.lines.first?.start ?? 0
        let lastLine = layout.lines.last
        let lastEnd = lastLine.map { max($0.end, $0.lastWordEnd) } ?? 0
        return Prepared(
            layout: layout,
            globs: globs,
            drops: drops,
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
        let motion = reduce ? 0.22 : 1.0
        let detail = reduce ? 0.55 : (p.lowPower ? 0.70 : 1.0)
        let layout = p.layout

        let dyn = env.dynamics ?? VisualDynamics()
        let beatPhase = t * (Self.bpm / 60.0) * 2 * .pi
        let metricHit = pow(0.5 + 0.5 * sin(beatPhase), 3.0)
        let lyricEnergy = min(1.5, EffectTiming.energy(layout, at: t, decay: 0.34))
        let hit = min(1.35, max(dyn.hit * 1.10 + dyn.bass * 0.42, metricHit * 0.65 + lyricEnergy * 0.35)) * motion
        let drive = min(1.35, max(lyricEnergy, dyn.level * 1.25)) * motion

        // 1. Deep wet subsurface chamber background + breathing luminescent pool.
        let all = Path(CGRect(x: 0, y: 0, width: W, height: H))
        ctx.fill(all, with: .linearGradient(
            Gradient(colors: [pal.deep.color, pal.shadow.color, pal.deep.mix(pal.surface, 0.48).color]),
            startPoint: .zero, endPoint: CGPoint(x: W * 0.35, y: H)))
        ctx.fill(all, with: .radialGradient(
            Gradient(colors: [pal.gooA.alpha(0.18 + 0.08 * drive + 0.06 * hit).color,
                              pal.gooB.alpha(0.08 + 0.04 * drive).color, .clear]),
            center: CGPoint(x: W * 0.5, y: H * 0.48), startRadius: 0, endRadius: max(W, H) * 0.76))

        // 2. Soft background caustic slime pools (subsurface luminescence).
        for glob in p.globs where glob.depth < 0.55 {
            let cx = W * glob.x + sin(t * 0.21 * glob.speed + glob.phase) * glob.rx * 0.18 * motion
            let cy = H * glob.y + cos(t * 0.17 * glob.speed + glob.phase * 1.3) * glob.ry * 0.16 * motion
            let pulse = 1 + 0.09 * sin(t * 0.48 * glob.speed + glob.phase) * motion + 0.14 * hit
            let r = max(glob.rx, glob.ry) * pulse
            let col = pal.goo(glob.slot)
            let center = CGPoint(x: cx, y: cy)
            ctx.fill(FX.circle(center, r), with: .radialGradient(
                Gradient(colors: [col.alpha(0.32 + 0.10 * hit).color,
                                  pal.gooB.alpha(0.16).color, col.alpha(0).color]),
                center: center, startRadius: 0, endRadius: r))
        }

        // 3. Organic perimeter amorphous slime globs (fluid Catmull-Rom closed lobes with soft glow).
        drawFluidGlobs(&ctx, p: p, t: t, pal: pal, W: W, H: H, u: u, hit: hit, drive: drive, motion: motion, detail: detail)

        // 4. Seamless top ooze curtain canopy with elastic stretched tendrils and falling droplets.
        drawTopCurtain(&ctx, p: p, t: t, pal: pal, W: W, H: H, u: u, hit: hit, drive: drive, motion: motion, reduce: reduce)

        // 5. Dual-layered smooth bottom slime vat with swelling blisters.
        drawBottomVat(&ctx, W: W, H: H, u: u, t: t, pal: pal, drive: drive, hit: hit, motion: motion, reduce: reduce)

        // 6. Soft drifting subsurface bubbles.
        drawBubbles(&ctx, p: p, t: t, pal: pal, W: W, H: H, u: u, hit: hit, motion: motion, foreground: false)

        // 7. Liquid gel lyrics: squash-stretch jelly bounce, elastic spacing, wet stretched tendrils, specular refraction.
        drawLyrics(&ctx, p: p, t: t, env: env, pal: pal, W: W, H: H, u: u, hit: hit, drive: drive, motion: motion, detail: detail, reduce: reduce)

        // 8. Bright foreground specular micro-bubbles & wet screen vignette sheen.
        drawBubbles(&ctx, p: p, t: t, pal: pal, W: W, H: H, u: u, hit: hit, motion: motion, foreground: true)
    }

    // MARK: - Organic Fluid Geometry

    private static func fluidGlobPath(center: CGPoint, rx: Double, ry: Double, rot: Double,
                                      lobes: Int, t: Double, phase: Double, wobbleAmp: Double) -> Path {
        let count = 16
        let cosR = cos(rot), sinR = sin(rot)
        var pts: [CGPoint] = []
        pts.reserveCapacity(count)
        for i in 0..<count {
            let theta = Double(i) / Double(count) * 2 * .pi
            let k1 = Double(lobes)
            let k2 = Double(lobes + 2)
            let mod = 1.0
                + wobbleAmp * sin(k1 * theta + t * 0.92 + phase)
                + wobbleAmp * 0.56 * cos(k2 * theta - t * 0.68 + phase * 1.4)
                + wobbleAmp * 0.28 * sin(2 * theta + t * 0.44 - phase)
            let lx = cos(theta) * rx * mod
            let ly = sin(theta) * ry * mod
            pts.append(CGPoint(x: center.x + lx * cosR - ly * sinR,
                               y: center.y + lx * sinR + ly * cosR))
        }
        return catmullClosedPath(pts)
    }

    private static func catmullClosedPath(_ pts: [CGPoint]) -> Path {
        let n = pts.count
        guard n >= 3 else { return Path() }
        var path = Path()
        path.move(to: pts[0])
        for i in 0..<n {
            let p0 = pts[(i - 1 + n) % n]
            let p1 = pts[i]
            let p2 = pts[(i + 1) % n]
            let p3 = pts[(i + 2) % n]
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            path.addCurve(to: p2, control1: c1, control2: c2)
        }
        path.closeSubpath()
        return path
    }

    @MainActor
    private static func drawFluidGlobs(_ ctx: inout GraphicsContext, p: Prepared, t: Double, pal: Palette,
                                       W: Double, H: Double, u: Double, hit: Double, drive: Double,
                                       motion: Double, detail: Double) {
        for (i, glob) in p.globs.enumerated() where glob.depth >= 0.55 {
            let cx = W * glob.x + sin(t * 0.19 * glob.speed + glob.phase) * glob.rx * 0.22 * motion
            let cy = H * glob.y + cos(t * 0.14 * glob.speed + glob.phase * 1.2) * glob.ry * 0.18 * motion
            let pulse = 1 + 0.08 * sin(t * 0.52 * glob.speed + glob.phase) * motion + 0.15 * hit
            let rx = glob.rx * pulse
            let ry = glob.ry * pulse
            let angle = glob.rot + sin(t * 0.15 * glob.speed + glob.phase) * 0.18 * motion
            let center = CGPoint(x: cx, y: cy)
            let wobble = (0.14 + 0.07 * hit) * motion
            let path = fluidGlobPath(center: center, rx: rx, ry: ry, rot: angle,
                                     lobes: glob.lobes, t: t * glob.speed, phase: glob.phase, wobbleAmp: wobble)
            let col = pal.goo(glob.slot)
            let glowFocus = CGPoint(x: cx - rx * 0.18, y: cy - ry * 0.22)

            // Outer translucent wet glow (plusLighter subsurface bloom) — soft and borderless.
            ctx.drawLayer { aura in
                aura.blendMode = .plusLighter
                aura.fill(path, with: .radialGradient(
                    Gradient(colors: [col.alpha(0.24 + 0.14 * hit).color,
                                      col.alpha(0.08 + 0.05 * hit).color,
                                      .clear]),
                    center: center, startRadius: 0, endRadius: max(rx, ry) * 1.18))
            }

            // Lush depth-graded liquid gel body without hard vector borders.
            ctx.fill(path, with: .radialGradient(
                Gradient(colors: [col.mix(pal.gooBright, 0.34).alpha(0.68).color,
                                  col.alpha(0.62).color,
                                  pal.gooMid.alpha(0.46).color,
                                  pal.gooDeep.alpha(0.18).color]),
                center: glowFocus, startRadius: 0, endRadius: max(rx, ry) * 1.16))

            // Delicate top-left refractive meniscus rim highlight (no full dark outer stroke).
            ctx.stroke(path, with: .linearGradient(
                Gradient(colors: [pal.spec.alpha((0.40 + 0.20 * hit) * detail).color,
                                  pal.gooBright.alpha(0.20).color,
                                  .clear]),
                startPoint: CGPoint(x: cx - rx * 0.72, y: cy - ry * 0.72),
                endPoint: CGPoint(x: cx + rx * 0.45, y: cy + ry * 0.45)),
                lineWidth: max(0.85, 1.45 * u))

            // Soft curved crescent liquid sheen inside upper-left dome.
            if detail > 0.6 {
                let specAngle = angle - 0.32
                let scx = cx - rx * 0.22 * cos(angle) + ry * 0.22 * sin(angle)
                let scy = cy - rx * 0.22 * sin(angle) - ry * 0.22 * cos(angle)
                var arc = Path()
                arc.addArc(center: CGPoint(x: scx, y: scy), radius: min(rx, ry) * 0.36,
                           startAngle: .radians(specAngle - 0.90), endAngle: .radians(specAngle - 0.14), clockwise: false)
                ctx.stroke(arc, with: .color(pal.spec.alpha((0.36 + 0.18 * hit) * detail).color),
                           style: StrokeStyle(lineWidth: max(1.4, min(rx, ry) * 0.085), lineCap: .round))
            }
            let _ = i
        }
    }

    @MainActor
    private static func drawTopCurtain(_ ctx: inout GraphicsContext, p: Prepared, t: Double, pal: Palette,
                                       W: Double, H: Double, u: Double, hit: Double, drive: Double,
                                       motion: Double, reduce: Bool) {
        // Continuous draped ceiling curtain of ooze hanging across y = 0.
        let steps = 40
        let baseCurtain = H * 0.042
        var edgePts: [CGPoint] = []
        edgePts.reserveCapacity(steps + 1)
        for s in 0...steps {
            let xN = Double(s) / Double(steps)
            let x = W * xN
            var sag = baseCurtain
                + H * 0.020 * sin(xN * 9.5 + t * 0.55) * motion
                + H * 0.014 * cos(xN * 16.0 - t * 0.38) * motion
            // Pull canopy downward toward nearby curtain drop centers for true merged neck geometry.
            for (i, drop) in p.drops.enumerated() where !p.lowPower || i < 7 {
                let d = (x - W * drop.x) / max(1, drop.width * 2.2)
                let pull = exp(-d * d)
                let dropWave = 0.5 + 0.5 * sin(t * drop.speed + drop.phase)
                sag += drop.depth * 0.24 * pull * (0.45 + 0.55 * dropWave + 0.22 * hit)
            }
            edgePts.append(CGPoint(x: x, y: sag))
        }

        var canopy = Path()
        canopy.move(to: CGPoint(x: 0, y: -12))
        canopy.addLine(to: edgePts[0])
        for i in 0..<steps {
            let p0 = edgePts[max(0, i - 1)]
            let p1 = edgePts[i]
            let p2 = edgePts[i + 1]
            let p3 = edgePts[min(steps, i + 2)]
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            canopy.addCurve(to: p2, control1: c1, control2: c2)
        }
        canopy.addLine(to: CGPoint(x: W, y: -12))
        canopy.closeSubpath()

        // Draw canopy and tendril silhouettes together in one layer using one continuous top-to-bottom
        // gradient so hanging tendrils melt seamlessly out of the ceiling with zero overlap seams.
        let topGrad = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [pal.gooDeep.color, pal.gooB.color, pal.gooA.color, pal.gooBright.color]),
            startPoint: .zero, endPoint: CGPoint(x: 0, y: H * 0.34))

        struct DropSpec { let tendril: Path; let x, rootY, len, waistY, tipY, topW, neckW, bulbR, sway: Double; let col: RGBA; let uCycle: Double }
        var specs: [DropSpec] = []
        for (i, drop) in p.drops.enumerated() where !p.lowPower || i < 7 {
            let x = W * drop.x
            let col = pal.goo(drop.slot)
            let cycle = reduce ? 0.45 : (t * 0.34 * drop.speed + drop.phase).truncatingRemainder(dividingBy: 3.4)
            let uCycle = clamp01(cycle / 3.4)
            let pullCurve = uCycle < 0.72 ? Ease.outCubic(uCycle / 0.72) : max(0, 1 - (uCycle - 0.72) / 0.28)
            let len = drop.depth * (0.48 + 0.62 * pullCurve + 0.16 * drive + 0.14 * hit)
            let topW = drop.width * (0.95 - 0.18 * pullCurve)
            let neckW = drop.width * (0.26 - 0.14 * pullCurve + 0.04 * hit)
            let bulbR = drop.width * (0.34 + 0.16 * pullCurve)
            let sway = reduce ? 0 : sin(t * 1.15 * drop.speed + drop.phase) * drop.width * 0.28 * pullCurve
            let rootY = baseCurtain * 0.45
            let tipY = rootY + len
            let waistY = rootY + len * 0.56

            var tendril = Path()
            tendril.move(to: CGPoint(x: x - topW, y: 0))
            tendril.addCurve(to: CGPoint(x: x - neckW + sway * 0.45, y: waistY),
                             control1: CGPoint(x: x - topW * 0.75, y: rootY + len * 0.18),
                             control2: CGPoint(x: x - neckW * 1.25 + sway * 0.2, y: rootY + len * 0.40))
            tendril.addCurve(to: CGPoint(x: x - bulbR + sway, y: tipY),
                             control1: CGPoint(x: x - neckW + sway * 0.7, y: tipY - bulbR * 1.25),
                             control2: CGPoint(x: x - bulbR * 0.96 + sway, y: tipY - bulbR * 0.60))
            tendril.addCurve(to: CGPoint(x: x + bulbR + sway, y: tipY),
                             control1: CGPoint(x: x - bulbR + sway, y: tipY + bulbR * 1.05),
                             control2: CGPoint(x: x + bulbR + sway, y: tipY + bulbR * 1.05))
            tendril.addCurve(to: CGPoint(x: x + neckW + sway * 0.45, y: waistY),
                             control1: CGPoint(x: x + bulbR * 0.96 + sway, y: tipY - bulbR * 0.60),
                             control2: CGPoint(x: x + neckW + sway * 0.7, y: tipY - bulbR * 1.25))
            tendril.addCurve(to: CGPoint(x: x + topW, y: 0),
                             control1: CGPoint(x: x + neckW * 1.25 + sway * 0.2, y: rootY + len * 0.40),
                             control2: CGPoint(x: x + topW * 0.75, y: rootY + len * 0.18))
            tendril.closeSubpath()
            specs.append(DropSpec(tendril: tendril, x: x, rootY: rootY, len: len, waistY: waistY, tipY: tipY,
                                  topW: topW, neckW: neckW, bulbR: bulbR, sway: sway, col: col, uCycle: uCycle))
        }

        ctx.drawLayer { layer in
            layer.opacity = 0.92
            layer.fill(canopy, with: topGrad)
            for s in specs {
                layer.fill(s.tendril, with: topGrad)
            }
        }

        // Specular highlights & detached falling droplets on top of the seamless curtain.
        for s in specs {
            var highlight = Path()
            highlight.move(to: CGPoint(x: s.x - s.neckW * 0.45 + s.sway * 0.32, y: max(baseCurtain + 3 * u, s.waistY)))
            highlight.addQuadCurve(to: CGPoint(x: s.x - s.bulbR * 0.42 + s.sway, y: s.tipY + s.bulbR * 0.12),
                                   control: CGPoint(x: s.x - s.bulbR * 0.56 + s.sway * 0.85, y: s.tipY - s.bulbR * 0.3))
            ctx.stroke(highlight, with: .color(pal.spec.alpha(0.36 + 0.18 * hit).color),
                       style: StrokeStyle(lineWidth: max(1.0, s.topW * 0.10), lineCap: .round))
            ctx.fill(FX.circle(CGPoint(x: s.x - s.bulbR * 0.32 + s.sway, y: s.tipY - s.bulbR * 0.18), max(1.4, s.bulbR * 0.30)),
                     with: .color(pal.spec.alpha(0.76).color))

            // Detached falling slime droplet accelerating smoothly after neck snaps (`uCycle >= 0.68`).
            if !reduce && s.uCycle >= 0.68 {
                let fall = (s.uCycle - 0.68) / 0.32
                let dropY = s.tipY + s.bulbR * 1.1 + H * 0.68 * fall * fall
                if dropY < H * 0.96 {
                    let dr = s.bulbR * (0.48 - 0.12 * fall)
                    let stretchY = 1.15 + 1.25 * fall
                    var bead = Path()
                    bead.move(to: CGPoint(x: s.x + s.sway, y: dropY - dr * stretchY * 1.45))
                    bead.addCurve(to: CGPoint(x: s.x + s.sway - dr, y: dropY + dr * 0.25),
                                  control1: CGPoint(x: s.x + s.sway - dr * 0.25, y: dropY - dr * stretchY * 0.7),
                                  control2: CGPoint(x: s.x + s.sway - dr, y: dropY - dr * 0.2))
                    bead.addCurve(to: CGPoint(x: s.x + s.sway + dr, y: dropY + dr * 0.25),
                                  control1: CGPoint(x: s.x + s.sway - dr, y: dropY + dr * 1.05),
                                  control2: CGPoint(x: s.x + s.sway + dr, y: dropY + dr * 1.05))
                    bead.addCurve(to: CGPoint(x: s.x + s.sway, y: dropY - dr * stretchY * 1.45),
                                  control1: CGPoint(x: s.x + s.sway + dr, y: dropY - dr * 0.2),
                                  control2: CGPoint(x: s.x + s.sway + dr * 0.25, y: dropY - dr * stretchY * 0.7))
                    bead.closeSubpath()
                    ctx.fill(bead, with: .radialGradient(
                        Gradient(colors: [pal.gooBright.alpha(0.96).color, s.col.alpha(0.92).color, pal.gooDeep.alpha(0.90).color]),
                        center: CGPoint(x: s.x + s.sway - dr * 0.28, y: dropY - dr * 0.15),
                        startRadius: 0, endRadius: dr * 1.4))
                    ctx.fill(FX.circle(CGPoint(x: s.x + s.sway - dr * 0.28, y: dropY - dr * 0.12), max(1.0, dr * 0.28)),
                             with: .color(pal.spec.alpha(0.82).color))
                }
            }
        }
    }

    @MainActor
    private static func drawBottomVat(_ ctx: inout GraphicsContext, W: Double, H: Double, u: Double, t: Double,
                                      pal: Palette, drive: Double, hit: Double, motion: Double, reduce: Bool) {
        let steps = 36
        func wavePoints(heightFrac: Double, ampScale: Double, speed: Double, phaseOffset: Double) -> [CGPoint] {
            let base = H * heightFrac
            let amp = H * ampScale * (0.65 + 0.55 * min(drive, 1.25) + 0.40 * hit) * (reduce ? 0.35 : 1)
            return (0...steps).map { s in
                let xN = Double(s) / Double(steps)
                let y = H - base
                    - sin(xN * 7.8 + t * speed + phaseOffset) * amp
                    - cos(xN * 13.4 - t * (speed * 0.64) + phaseOffset * 1.7) * amp * 0.48
                return CGPoint(x: W * xN, y: y)
            }
        }

        func fillSmoothWave(_ pts: [CGPoint], colors: [Color], rimAlpha: Double) {
            var pool = Path()
            pool.move(to: CGPoint(x: 0, y: H + 8))
            pool.addLine(to: pts[0])
            var crest = Path()
            crest.move(to: pts[0])
            for i in 0..<steps {
                let p0 = pts[max(0, i - 1)]
                let p1 = pts[i]
                let p2 = pts[i + 1]
                let p3 = pts[min(steps, i + 2)]
                let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
                let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
                pool.addCurve(to: p2, control1: c1, control2: c2)
                crest.addCurve(to: p2, control1: c1, control2: c2)
            }
            pool.addLine(to: CGPoint(x: W, y: H + 8))
            pool.closeSubpath()
            ctx.fill(pool, with: .linearGradient(
                Gradient(colors: colors),
                startPoint: CGPoint(x: 0, y: H * 0.85), endPoint: CGPoint(x: 0, y: H)))
            ctx.stroke(crest, with: .color(pal.rim.alpha(rimAlpha).color),
                       style: StrokeStyle(lineWidth: max(1.4, 2.2 * u), lineCap: .round))
        }

        let backPts = wavePoints(heightFrac: 0.088, ampScale: 0.022, speed: 0.54, phaseOffset: 1.9)
        fillSmoothWave(backPts, colors: [pal.gooB.alpha(0.62).color, pal.gooDeep.alpha(0.88).color], rimAlpha: 0.24 + 0.14 * hit)

        // Swelling blisters erupting smoothly out of the vat surface.
        if !reduce {
            for b in 0..<4 {
                let (h0, h1, _) = hash3(b, 41, 7, 0xB1157)
                let cycle = (t * (0.28 + 0.18 * h1) + h0 * 3.1).truncatingRemainder(dividingBy: 2.8)
                let uB = clamp01(cycle / 2.8)
                let rise = sin(uB * .pi)
                let bx = W * (0.12 + 0.76 * h0)
                let br = (16 + 22 * h1) * max(u, 0.58) * (0.35 + 0.65 * rise) * (1 + 0.24 * hit)
                let baseY = H - H * 0.056
                let dome = Path(ellipseIn: CGRect(x: bx - br * 1.3, y: baseY - br * 0.82 * rise,
                                                  width: br * 2.6, height: br * 1.35))
                ctx.fill(dome, with: .radialGradient(
                    Gradient(colors: [pal.gooCore.alpha(0.82 * rise).color, pal.gooA.alpha(0.85 * rise).color, pal.gooDeep.alpha(0.3).color]),
                    center: CGPoint(x: bx - br * 0.3, y: baseY - br * 0.45 * rise), startRadius: 0, endRadius: br * 1.4))
                ctx.fill(FX.circle(CGPoint(x: bx - br * 0.38, y: baseY - br * 0.38 * rise), max(1.2, br * 0.16)),
                         with: .color(pal.spec.alpha(0.65 * rise).color))
            }
        }

        let frontPts = wavePoints(heightFrac: 0.060, ampScale: 0.019, speed: 0.72, phaseOffset: 0.2)
        fillSmoothWave(frontPts, colors: [pal.gooBright.alpha(0.76).color, pal.gooA.alpha(0.92).color, pal.gooDeep.alpha(0.98).color],
                       rimAlpha: 0.46 + 0.24 * hit)
    }

    // MARK: - Viscous Gel Lyrics

    @MainActor
    private static func drawLyrics(_ ctx: inout GraphicsContext, p: Prepared, t: Double, env: StyleEnvironment,
                                   pal: Palette, W: Double, H: Double, u: Double, hit: Double, drive: Double,
                                   motion: Double, detail: Double, reduce: Bool) {
        let visible = p.layout.onStage(t, enter: Self.enterLead, exit: Self.exitTail)
        let fs = p.layout.fontSize
        let cy = p.layout.centreY(env, at: env.surface == .fullScreen ? 0.51 : 0.50)

        for stage in visible {
            let line = stage.line
            let alpha = stage.presence
            guard alpha > 0.004, !line.words.isEmpty else { continue }
            let rise = stage.shift(p.layout.lineHeight * 1.38)

            struct WordFrame {
                let index: Int
                let word: EWord
                let age: Double
                let enter: Double
                let melt: Double
                let splotchStrength: Double
                let active: Double
                let activeGlow: Double
                let scaleX: Double
                let scaleY: Double
                let rot: Double
                let bob: Double
                let gravityDrop: Double
                let morphWidth: Double
                var shiftX: Double
            }

            let stageMelt = clamp01(stage.leave * 1.55)
            var frames: [WordFrame] = []
            frames.reserveCapacity(line.words.count)
            for (wi, word) in line.words.enumerated() {
                let age = t - word.start
                let enter = smoothstep(-0.48, 0.14, age)
                let melt = reduce ? stage.leave : clamp01(stageMelt - Double(wi) * 0.03)
                let coag = Ease.outCubic(enter)
                let spawnSplotch = sin(clamp01((age + 0.50) / 0.68) * .pi)
                let meltSplotch = sin(melt * .pi)
                let splotchStrength = max(spawnSplotch * 1.08, meltSplotch * 1.15)

                let activeEnd = max(word.end, word.start + 0.16)
                let active = smoothstep(-0.06, 0.09, age) * (1 - smoothstep(activeEnd - 0.05, activeEnd + 0.24, t)) * (1 - melt)
                let wordBurst = smoothstep(0, 0.07, age) * exp(-max(age, 0) / 0.28) * (1 - melt)
                let spring = Ease.spring(age + 0.06, response: 0.34, damping: 0.54)
                let stretch = reduce ? 0 : sin(t * 5.0 + Double(wi) * 1.35 + Double(line.index) * 0.7)
                    * (0.018 + 0.024 * active + 0.016 * hit)

                // Letters visibly coalesce upward out of swollen viscous slime cocoons & melt downward.
                let basePop = 0.62 + 0.38 * spring
                let coagX = 1.28 - 0.28 * coag + 0.32 * Ease.inOutCubic(melt)
                let coagY = (0.58 + 0.42 * coag) * (1 - 0.28 * Ease.inOutCubic(melt))
                let sx = min(1.30, max(0.38, basePop * coagX * (1 + 0.042 * active + 0.025 * hit + stretch * 0.45)))
                let sy = min(1.26, max(0.34, basePop * coagY * (1 + 0.105 * active + 0.045 * hit - stretch * 0.75)))
                let enterRot = reduce ? 0 : (1 - smoothstep(-0.55, 0.24, age)) * -0.048
                let wobbleRot = reduce ? 0 : sin(t * 2.3 + Double(wi) * 1.8) * 0.014 * (0.35 + 0.65 * drive + 0.5 * active)
                let bob = sin(t * 2.1 + Double(wi) * 1.65 + Double(line.index) * 0.6)
                    * fs * 0.018 * (0.35 + 0.65 * drive) * (reduce ? 0.2 : 1)
                let gravityDrop = reduce ? 0 : melt * melt * melt * fs * 0.96
                let morphWidth = ((1 - coag) * 0.56 + Ease.outCubic(melt) * 0.52) * fs
                frames.append(WordFrame(
                    index: wi, word: word, age: age, enter: enter, melt: melt, splotchStrength: splotchStrength,
                    active: active, activeGlow: max(active, wordBurst),
                    scaleX: sx, scaleY: sy, rot: enterRot + wobbleRot, bob: bob,
                    gravityDrop: gravityDrop, morphWidth: morphWidth, shiftX: 0
                ))
            }

            // Gently nudge adjacent words horizontally away from swollen words on the same visual row
            // so even wide active words maintain clean air between letters.
            var i = 0
            while i < frames.count {
                let row = frames[i].word.row
                var j = i + 1
                while j < frames.count && frames[j].word.row == row { j += 1 }
                if j - i > 1 {
                    var extraAfter = Array(repeating: 0.0, count: j - i)
                    for k in i..<(j - 1) {
                        let a = frames[k], b = frames[k + 1]
                        let reachA = a.word.x + a.word.width * (0.5 + 0.5 * a.scaleX) + fs * 0.06
                        let reachB = b.word.x + b.word.width * (0.5 - 0.5 * b.scaleX) - fs * 0.06
                        let overlap = reachA - reachB
                        extraAfter[k - i] = max(0, overlap)
                    }
                    let totalPush = extraAfter.reduce(0, +)
                    var acc = -totalPush * 0.5
                    for k in i..<j {
                        frames[k].shiftX = acc
                        acc += extraAfter[k - i]
                    }
                }
                i = j
            }

            for wf in frames {
                guard wf.enter > 0.002 || wf.splotchStrength > 0.02 else { continue }
                let wi = wf.index
                let word = wf.word
                guard let shape = p.layout.shape(line, wi) else { continue }
                var origin = p.layout.origin(line, word, cx: W * 0.5, cy: cy)
                origin.x += wf.shiftX
                origin.y += rise
                let wordCenter = CGPoint(x: origin.x + word.width * 0.5, y: origin.y + wf.gravityDrop)
                let wordAlpha = alpha * smoothstep(0.0, 0.35, wf.enter) * (1 - Ease.inOutCubic(wf.melt))
                let localGlyphs = shape.glyphs.applying(CGAffineTransform(translationX: -word.width * 0.5, y: 0))

                // Per-letter slime spawn cocoons & elastic umbilical tethers feeding directly into the glyphs!
                // Fade the tethers in as the word approaches so they never snap on a frame early.
                let letters = shape.letters
                let approach = reduce ? 1 : smoothstep(-0.48, -0.32, wf.age)
                if !reduce && approach > 0.002 && (wf.splotchStrength > 0.02 || wf.melt > 0.04 || wf.enter < 0.96) {
                    let tetherGain = max(wf.splotchStrength, max(1 - wf.enter, wf.melt))
                    for (li, letter) in letters.enumerated() {
                        let (ha, hb, _) = hash3(wi, li, line.index + 53, 0x51A1C)
                        let lx = origin.x + letter.mid
                        let ly = wordCenter.y + wf.bob
                        let podRx = max((letter.x1 - letter.x0) * 0.85, fs * 0.36) * (0.50 + 0.65 * tetherGain)
                        let podRy = fs * (0.44 + 0.48 * tetherGain)
                        let anchorFromTop = ha < 0.5
                        let anchorY = anchorFromTop ? H * 0.04 : H * 0.96
                        let anchorX = lx + (hb - 0.5) * fs * 1.15
                        let pullProgress = anchorFromTop ? clamp01(1 - wf.enter * 0.92 + wf.melt * 0.55) : clamp01(wf.melt * 0.95 + (1 - wf.enter) * 0.85)
                        if pullProgress > 0.05 && detail > 0.5 {
                            // Viscous curved slime taffy bridge pulling straight from ceiling/vat goo into the letter.
                            var tendril = Path()
                            let rootHalf = fs * (0.18 + 0.14 * hb) * pullProgress
                            let waistHalf = max(1.6, fs * 0.032 * pullProgress)
                            let cupHalf = podRx * 0.48 * pullProgress
                            let sway = sin(t * 2.2 + ha * 6.28) * fs * 0.14 * motion
                            let midY = (anchorY + ly) * 0.52
                            let midX = (anchorX + lx) * 0.5 + sway
                            tendril.move(to: CGPoint(x: anchorX - rootHalf, y: anchorY))
                            tendril.addCurve(to: CGPoint(x: lx - cupHalf, y: ly),
                                             control1: CGPoint(x: anchorX - rootHalf * 0.35, y: anchorY + (midY - anchorY) * 0.45),
                                             control2: CGPoint(x: midX - waistHalf, y: midY))
                            tendril.addLine(to: CGPoint(x: lx + cupHalf, y: ly))
                            tendril.addCurve(to: CGPoint(x: anchorX + rootHalf, y: anchorY),
                                             control1: CGPoint(x: midX + waistHalf, y: midY),
                                             control2: CGPoint(x: anchorX + rootHalf * 0.35, y: anchorY + (midY - anchorY) * 0.45))
                            tendril.closeSubpath()
                            ctx.stroke(tendril, with: .color(pal.gooDeep.alpha(0.68 * alpha * pullProgress * approach).color),
                                       style: StrokeStyle(lineWidth: max(1.0, fs * 0.035), lineJoin: .round))
                            ctx.fill(tendril, with: .linearGradient(
                                Gradient(colors: [pal.gooA.alpha(0.86 * alpha * pullProgress * approach).color,
                                                  pal.gooBright.mix(pal.gooA, 0.35).alpha(0.92 * alpha * pullProgress * approach).color]),
                                startPoint: CGPoint(x: anchorX, y: anchorY),
                                endPoint: CGPoint(x: lx, y: ly)))
                        }
                        let pod = fluidGlobPath(
                            center: CGPoint(x: lx, y: ly), rx: podRx, ry: podRy,
                            rot: (hb - 0.5) * 0.4, lobes: 4,
                            t: t * 1.3, phase: Double(li) * 2.1 + Double(wi), wobbleAmp: 0.22 * motion
                        )
                        ctx.stroke(pod, with: .color(pal.gooDeep.alpha(0.45 * tetherGain * alpha * approach).color),
                                   style: StrokeStyle(lineWidth: max(1.0, fs * 0.03), lineJoin: .round))
                        ctx.fill(pod, with: .radialGradient(
                            Gradient(colors: [pal.gooBright.mix(pal.gooA, 0.35).alpha(0.66 * tetherGain * alpha * approach).color,
                                              pal.gooA.alpha(0.56 * tetherGain * alpha * approach).color,
                                              pal.gooDeep.alpha(0.18 * tetherGain * alpha * approach).color]),
                            center: CGPoint(x: lx - podRx * 0.22, y: ly - podRy * 0.22),
                            startRadius: 0, endRadius: max(podRx, podRy)))
                    }
                }

                // Whole-word underlying slime birth mass & pool glow.
                if wf.splotchStrength > 0.02 {
                    let sRx = max(word.width * 0.64, fs * 0.92) * (0.58 + 0.52 * wf.splotchStrength)
                    let sRy = fs * 0.72 * (0.52 + 0.58 * wf.splotchStrength)
                    let splotchPath = fluidGlobPath(
                        center: wordCenter, rx: sRx, ry: sRy,
                        rot: Double(wi % 3 - 1) * 0.14, lobes: 5,
                        t: t * 1.15, phase: Double(wi) * 1.9 + Double(line.index) * 0.7, wobbleAmp: 0.18 * motion
                    )
                    ctx.drawLayer { spl in
                        spl.blendMode = .plusLighter
                        spl.fill(splotchPath, with: .radialGradient(
                            Gradient(colors: [pal.gooA.alpha(0.32 * wf.splotchStrength * alpha).color,
                                              pal.gooCore.alpha(0.14 * wf.splotchStrength * alpha).color, .clear]),
                            center: wordCenter, startRadius: 0, endRadius: sRx * 1.1))
                    }
                    ctx.fill(splotchPath, with: .radialGradient(
                        Gradient(colors: [pal.gooBright.alpha(0.42 * wf.splotchStrength * alpha).color,
                                          pal.gooA.alpha(0.34 * wf.splotchStrength * alpha).color,
                                          pal.gooDeep.alpha(0.08 * wf.splotchStrength * alpha).color]),
                        center: CGPoint(x: wordCenter.x - sRx * 0.2, y: wordCenter.y - sRy * 0.2),
                        startRadius: 0, endRadius: sRx * 1.05))
                }

                guard wordAlpha > 0.004 else { continue }

                // Soft warm translucent aura glow behind the active word (plusLighter, normalized unit ellipse).
                if wf.activeGlow > 0.03 {
                    let auraRx = max(word.width * 0.85, fs * 1.35)
                    let auraRy = fs * 1.05
                    ctx.drawLayer { aura in
                        aura.blendMode = .plusLighter
                        aura.translateBy(x: wordCenter.x, y: wordCenter.y + wf.bob)
                        aura.scaleBy(x: auraRx, y: auraRy)
                        aura.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                                  with: .radialGradient(Gradient(colors: [
                                    pal.gooA.alpha(0.28 * wf.activeGlow * wordAlpha).color,
                                    pal.gooCore.alpha(0.10 * wf.activeGlow * wordAlpha).color,
                                    .clear]), center: .zero, startRadius: 0, endRadius: 1))
                    }
                }

                var wc = ctx
                wc.translateBy(x: wordCenter.x, y: wordCenter.y + wf.bob)
                wc.rotate(by: .radians(wf.rot))
                wc.scaleBy(x: wf.scaleX, y: wf.scaleY)

                // Viscous gooey outer morph coat: wraps emerging/melting letters in thick liquid surface tension
                // so words visibly solidify out of slime globs on arrival and liquefy back into blobs on exit.
                if wf.morphWidth > fs * 0.03 {
                    let morphAlpha = wordAlpha * clamp01(wf.morphWidth / (fs * 0.28)) * 0.92
                    wc.stroke(localGlyphs, with: .linearGradient(
                        Gradient(colors: [pal.gooBright.mix(pal.gooCore, 0.26).alpha(morphAlpha).color,
                                          pal.gooA.alpha(morphAlpha).color,
                                          pal.gooDeep.alpha(morphAlpha).color]),
                        startPoint: CGPoint(x: 0, y: -fs * 0.6), endPoint: CGPoint(x: 0, y: fs * 0.6)),
                        style: StrokeStyle(lineWidth: wf.morphWidth, lineCap: .round, lineJoin: .round))
                }

                // Elastic melted slime tendrils stretching down (heavy liquefying runoff on melt).
                let dripN = reduce || p.lowPower ? 2 : 4
                let yAnchor = fs * 0.27
                for k in 0..<dripN {
                    let (h0, h1, h2) = hash3(wi, k, line.index + 17, 0x511AE)
                    let dx = (h0 - 0.5) * word.width * 0.80
                    let topW = fs * (0.065 + 0.065 * h2) * (1 + 0.65 * wf.melt)
                    let sag = fs * (0.20 + 0.46 * h1)
                        * (0.55 + 0.45 * drive + 0.35 * hit + 0.25 * wf.activeGlow + 2.1 * wf.melt + 0.6 * (1 - wf.enter))
                        * (reduce ? 0.35 : 1.0)
                    let sway = reduce ? 0 : sin(t * 2.5 + h0 * 6.28) * fs * 0.045
                    drawLetterDrip(&wc, x: dx, y: yAnchor, length: sag, topWidth: topW,
                                   pal: pal, alpha: wordAlpha * (0.76 + 0.24 * wf.activeGlow), sway: sway)
                }

                // Crisp dark subsurface contact shadow for effortless readability over bright goo.
                var shadowCtx = wc
                shadowCtx.translateBy(x: 0, y: fs * 0.05)
                shadowCtx.fill(localGlyphs, with: .color(.black.opacity(0.48 * wordAlpha)))

                // Deep outline containment + luminous gel interior.
                wc.stroke(localGlyphs, with: .color(pal.gooDeep.alpha(0.86 * wordAlpha).color),
                          style: StrokeStyle(lineWidth: max(1.1, fs * 0.046), lineJoin: .round))
                wc.fill(localGlyphs, with: .linearGradient(
                    Gradient(colors: [
                        pal.gooBright.mix(pal.spec, 0.20).alpha(0.96 * wordAlpha).color,
                        pal.gooA.alpha(0.96 * wordAlpha).color,
                        pal.gooMid.alpha(0.94 * wordAlpha).color,
                        pal.gooDeep.alpha(0.96 * wordAlpha).color,
                    ]),
                    startPoint: CGPoint(x: 0, y: -fs * 0.58),
                    endPoint: CGPoint(x: 0, y: fs * 0.58)))

                // Internal glossy highlight, trapped bubbles, and bright sung liquid fill.
                var inside = wc
                inside.clip(to: localGlyphs)

                // Top-half curved glass meniscus specular inside letters.
                let glossRect = CGRect(x: -word.width * 0.48, y: -fs * 0.56, width: word.width * 0.96, height: fs * 0.56)
                inside.fill(Path(ellipseIn: glossRect), with: .linearGradient(
                    Gradient(colors: [pal.spec.alpha((0.52 + 0.26 * wf.activeGlow) * wordAlpha).color,
                                      pal.gooBright.alpha(0.18 * wordAlpha).color, .clear]),
                    startPoint: CGPoint(x: 0, y: -fs * 0.56), endPoint: CGPoint(x: 0, y: -fs * 0.02)))

                // Karaoke bright neon gel sweep as word is sung.
                let prog = wf.age > 0 ? word.progress(at: t) : 0
                if prog > 0.002 {
                    var lit = inside
                    let edge = -word.width * 0.5 - fs * 0.14
                    let reach = (word.width + fs * 0.28) * prog
                    lit.clip(to: Path(CGRect(x: edge, y: -fs, width: reach, height: fs * 2)))
                    lit.fill(localGlyphs, with: .linearGradient(
                        Gradient(colors: [pal.spec.alpha((0.58 + 0.26 * wf.activeGlow) * wordAlpha).color,
                                          pal.gooCore.alpha((0.46 + 0.28 * wf.activeGlow) * wordAlpha).color,
                                          pal.gooBright.alpha(0.32 * wordAlpha).color]),
                        startPoint: CGPoint(x: 0, y: -fs * 0.56), endPoint: CGPoint(x: 0, y: fs * 0.56)))
                }

                // Trapped air micro-bubbles inside the gel letters.
                let inBubbles = reduce || p.lowPower ? 2 : 5
                for k in 0..<inBubbles {
                    let (b0, b1, b2) = hash3(k, wi + 9, line.index + 43, 0xB0BB1E)
                    let bx = (b0 - 0.5) * word.width * 0.84
                    let by = (b1 - 0.5) * fs * 0.56
                    let br = fs * (0.016 + 0.026 * b2) * (1 + 0.18 * hit)
                    let bc = CGPoint(x: bx, y: by)
                    inside.fill(FX.circle(bc, br), with: .color(pal.gooBright.alpha(0.28 * wordAlpha).color))
                    inside.stroke(FX.circle(bc, br), with: .color(pal.spec.alpha(0.55 * wordAlpha).color),
                                  lineWidth: max(0.5, br * 0.25))
                }

                // Crisp bright top rim highlight around letters.
                wc.stroke(localGlyphs, with: .color(pal.rim.alpha((0.36 + 0.32 * wf.activeGlow) * wordAlpha).color),
                          style: StrokeStyle(lineWidth: max(0.7, fs * 0.020), lineJoin: .round))

                // Organic teardrop slime droplets bursting outward when a word strikes (no flat wireframe ellipse!).
                if !reduce && wf.age >= 0 && wf.age < 0.52 && detail > 0.6 {
                    let a = clamp01(wf.age / 0.52)
                    let fade = (1 - a) * (1 - a) * wordAlpha
                    let reach = Ease.outCubic(a) * max(fs * 1.15, word.width * 0.38)
                    for k in 0..<8 {
                        let (ha, hb, _) = hash3(k, wi + 13, line.index, 0x571A5)
                        let ang = Double(k) * .pi / 4.0 + (ha - 0.5) * 0.45
                        let r = reach * (0.58 + 0.42 * hb)
                        let dx = wordCenter.x + cos(ang) * r * 1.15
                        let dy = wordCenter.y + wf.bob + sin(ang) * r * 0.72 + a * a * fs * 0.35
                        let dr = fs * (k % 3 == 0 ? 0.068 : 0.042) * (1 - 0.42 * a)
                        guard dr > 0.7 else { continue }
                        var drop = Path()
                        let tailX = dx - cos(ang) * dr * 1.9
                        let tailY = dy - sin(ang) * dr * 1.9
                        let px = -sin(ang) * dr * 0.85, py = cos(ang) * dr * 0.85
                        drop.move(to: CGPoint(x: tailX, y: tailY))
                        drop.addQuadCurve(to: CGPoint(x: dx + cos(ang) * dr * 0.9, y: dy + sin(ang) * dr * 0.9),
                                          control: CGPoint(x: dx + px, y: dy + py))
                        drop.addQuadCurve(to: CGPoint(x: tailX, y: tailY),
                                          control: CGPoint(x: dx - px, y: dy - py))
                        drop.closeSubpath()
                        ctx.fill(drop, with: .color(pal.gooCore.mix(pal.gooA, 0.35).alpha(min(1, fade * 0.9)).color))
                        ctx.fill(FX.circle(CGPoint(x: dx, y: dy), max(0.7, dr * 0.32)),
                                 with: .color(pal.spec.alpha(min(1, fade * 0.85)).color))
                    }
                }
            }
        }
    }

    private static func drawLetterDrip(_ ctx: inout GraphicsContext, x: Double, y: Double,
                                       length: Double, topWidth: Double, pal: Palette,
                                       alpha: Double, sway: Double) {
        guard length > 1.0, alpha > 0.004 else { return }
        let neck = topWidth * 0.24
        let bulb = topWidth * 0.56
        let end = y + length
        let mid = y + length * 0.56
        var path = Path()
        path.move(to: CGPoint(x: x - topWidth * 0.95, y: y - topWidth * 0.25))
        path.addCurve(to: CGPoint(x: x - neck + sway * 0.45, y: mid),
                      control1: CGPoint(x: x - topWidth * 0.45, y: y + length * 0.16),
                      control2: CGPoint(x: x - neck * 1.15 + sway * 0.2, y: y + length * 0.38))
        path.addCurve(to: CGPoint(x: x - bulb + sway, y: end),
                      control1: CGPoint(x: x - neck + sway * 0.7, y: end - bulb * 1.15),
                      control2: CGPoint(x: x - bulb * 0.94 + sway, y: end - bulb * 0.55))
        path.addCurve(to: CGPoint(x: x + bulb + sway, y: end),
                      control1: CGPoint(x: x - bulb + sway, y: end + bulb * 1.02),
                      control2: CGPoint(x: x + bulb + sway, y: end + bulb * 1.02))
        path.addCurve(to: CGPoint(x: x + neck + sway * 0.45, y: mid),
                      control1: CGPoint(x: x + bulb * 0.94 + sway, y: end - bulb * 0.55),
                      control2: CGPoint(x: x + neck + sway * 0.7, y: end - bulb * 1.15))
        path.addCurve(to: CGPoint(x: x + topWidth * 0.95, y: y - topWidth * 0.25),
                      control1: CGPoint(x: x + neck * 1.15 + sway * 0.2, y: y + length * 0.38),
                      control2: CGPoint(x: x + topWidth * 0.45, y: y + length * 0.16))
        path.closeSubpath()

        ctx.fill(path, with: .linearGradient(
            Gradient(colors: [pal.gooA.alpha(0.92 * alpha).color,
                              pal.gooBright.alpha(0.88 * alpha).color,
                              pal.gooDeep.alpha(0.92 * alpha).color]),
            startPoint: CGPoint(x: x, y: y), endPoint: CGPoint(x: x + sway, y: end + bulb)))
        ctx.fill(FX.circle(CGPoint(x: x - bulb * 0.28 + sway, y: end - bulb * 0.16), max(0.7, bulb * 0.30)),
                 with: .color(pal.spec.alpha(0.72 * alpha).color))
    }

    @MainActor
    private static func drawBubbles(_ ctx: inout GraphicsContext, p: Prepared, t: Double, pal: Palette,
                                    W: Double, H: Double, u: Double, hit: Double, motion: Double, foreground: Bool) {
        for (i, bubble) in p.bubbles.enumerated() where (i % 3 == 0) == foreground {
            let driftY = ((t * 0.036 * bubble.speed + bubble.phase / 6.283).truncatingRemainder(dividingBy: 1.0))
            let y = H * (1.06 - driftY * 1.16)
            let x = W * bubble.x + sin(t * 0.75 * bubble.speed + bubble.phase) * W * 0.015 * motion
            let pulse = 1 + 0.14 * hit * sin(t * 2.2 + bubble.phase)
            let r = bubble.r * pulse
            let c = CGPoint(x: x, y: y)
            let col = pal.goo(bubble.slot)
            let alpha = (foreground ? 0.48 : 0.26) * sin(clamp01(driftY) * .pi)
            guard alpha > 0.01 else { continue }
            ctx.fill(FX.circle(c, r), with: .color(col.alpha(0.28 * alpha).color))
            if bubble.crisp {
                ctx.stroke(FX.circle(c, r), with: .color(pal.rim.alpha(0.65 * alpha).color),
                           lineWidth: max(0.55, 0.85 * u))
            }
            ctx.fill(FX.circle(CGPoint(x: x - r * 0.32, y: y - r * 0.32), max(0.6, r * 0.26)),
                     with: .color(pal.spec.alpha(0.85 * alpha).color))
        }
    }
}
