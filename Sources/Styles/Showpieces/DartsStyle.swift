import SwiftUI
import AppKit

/// Darts: a steel-tip dart flies smoothly in from the side and buries itself in a proper
/// 20-sector dartboard while the lyric line rides along the side of the dart barrel.
///
/// Each line gets one giant dart. It arcs in from off-screen left, turns into its target
/// (bullseye, triple 20, double 18, and so on), sticks with a small spring recoil, rings the
/// board, throws sparks and pops the score. The words printed on the barrel stay readable in
/// flight and while staked, and light up karaoke-style as they are sung. Previous darts remain
/// as small markers in the board; the score accumulates in the corner.
///
/// Everything is a pure function of song time. Layout, glyph outlines, targets, trajectories
/// and palettes are built once in `prepare()`; every frame evaluates closed-form curves only.
struct DartsStyle: LyricStyle {
    struct DartShot: Sendable {
        let index: Int
        let line: ELine
        let target: CGPoint
        let targetAngle: Double
        let targetRadius: Double
        let sector: Int?              // index into `boardNumbers`, nil for the bull
        let label: String
        let score: Int
        let cumulativeScore: Int
        let flightStart: Double
        let impact: Double
        let exitStart: Double
        let end: Double
        let startPoint: CGPoint
        let control1: CGPoint
        let control2: CGPoint
        let tipLength: Double
        let barrelLength: Double
        let barrelHeight: Double
        let textCenterX: Double
        let textScale: Double
        let accentIndex: Int
    }

    struct DartPalette: Sendable {
        let hot, warm, cool, cream, ink, green, red: RGBA
        let wood, woodDark, floor: RGBA
        let steelLight, steelDark: RGBA
        let wallTop, wallBottom: RGBA
        let bodies: [RGBA]

        init(_ env: StyleEnvironment) {
            let h = env.colors.highlight.alpha(1)
            let second = env.colors.secondary.alpha(1)
            let coverShadow = env.albumBackground?.shadow ?? RGBA(0.035, 0.026, 0.030)
            let coverSurface = env.albumBackground?.surface ?? RGBA(0.075, 0.052, 0.060)
            let coverLight = env.albumBackground?.light ?? RGBA(0.56, 0.50, 0.46)

            hot = h.saturated(0.65, value: 1)
            cool = second.saturated(0.45, value: 0.96)
                .mix(h.hueShifted(0.46).saturated(0.62, value: 1), 0.42)
            warm = h.hueShifted(-0.08).saturated(0.44, value: 1).mix(RGBA(1.0, 0.84, 0.58), 0.34)
            cream = RGBA(0.97, 0.91, 0.79).mix(coverLight, 0.12)
            ink = coverShadow.mix(RGBA(0.022, 0.017, 0.020), 0.48)
            wallTop = coverShadow.mix(coverSurface, 0.56).mix(hot, 0.065).alpha(1)
            wallBottom = coverShadow.mix(coverSurface, 0.26).mix(cool, 0.05).alpha(1)
            wood = RGBA(0.26, 0.145, 0.078).mix(hot, 0.075).alpha(1)
            woodDark = RGBA(0.075, 0.040, 0.026).mix(coverShadow, 0.32).alpha(1)
            floor = coverShadow.mix(woodDark, 0.52).alpha(1)
            steelLight = RGBA(0.86, 0.89, 0.94).mix(coverLight, 0.14)
            steelDark = RGBA(0.20, 0.22, 0.27).mix(coverShadow, 0.20)
            green = RGBA(0.07, 0.52, 0.24).mix(h, 0.26).alpha(1)
            red = RGBA(0.80, 0.09, 0.12).mix(hot, 0.44).alpha(1)
            bodies = [
                hot.mix(cream, 0.10),
                cool.mix(cream, 0.12),
                h.hueShifted(0.14).mix(cool, 0.34).mix(cream, 0.08),
                warm.mix(hot, 0.25)
            ]
        }
    }

    struct Prepared: Sendable {
        let layout: EffectLayout
        let shots: [DartShot]
        let boardCenter: CGPoint
        let boardRadius: Double
        let palette: DartPalette
        let unit: Double
        let width: Double
        let height: Double
        let firstStart: Double
        let lastEnd: Double
        let seed: UInt64
        let reduceMotion: Bool
        let lowPower: Bool
    }

    private struct TargetSpec {
        let sector: Int?
        let radius: Double
        let label: String
        let score: Int
    }

    /// Standard clockwise dartboard order, 20 at the top.
    static let boardNumbers = [20, 1, 18, 4, 13, 6, 10, 15, 2, 17, 3, 19, 7, 16, 8, 11, 14, 9, 12, 5]

    private static let targets: [TargetSpec] = [
        TargetSpec(sector: nil, radius: 0.0, label: "BULLSEYE", score: 50),
        TargetSpec(sector: 0, radius: 0.57, label: "TRIPLE 20", score: 60),
        TargetSpec(sector: 2, radius: 0.96, label: "DOUBLE 18", score: 36),
        TargetSpec(sector: 11, radius: 0.57, label: "TRIPLE 19", score: 57),
        TargetSpec(sector: nil, radius: 0.115, label: "OUTER BULL", score: 25),
        TargetSpec(sector: 13, radius: 0.96, label: "DOUBLE 16", score: 32),
        TargetSpec(sector: 9, radius: 0.57, label: "TRIPLE 17", score: 51),
        TargetSpec(sector: 0, radius: 0.80, label: "SINGLE 20", score: 20),
        TargetSpec(sector: 7, radius: 0.96, label: "DOUBLE 15", score: 30),
        TargetSpec(sector: 2, radius: 0.57, label: "TRIPLE 18", score: 54)
    ]

    static let flightTime = 0.66
    static let impactLead = 0.09
    static let afterglow = 0.42

    // MARK: - Preparation

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let full = env.surface == .fullScreen
        let u = max(min(W / 1512, H / 560, Double(env.maxContentScale)), 0.16)
        let top = Double(env.topInset)
        let availH = max(H - top, 1)
        let pal = DartPalette(env)

        let baseSize: Double = (full ? 47 : 38) * (env.lowPower ? 0.96 : 1.0)
        let layout = EffectBuilder.build(.aurora, tl, env: env,
                                         options: .init(baseSize: baseSize, wrap: full ? 0.38 : 0.40, lineSpacing: 1.12),
                                         spans: { _ in [] })
        let fs = layout.fontSize

        // The board sits on the right; the giant dart lies across the open left side.
        let boardRadius = max(30, min(availH * 0.36, W * 0.125))
        let sideMargin = max(18, min(W * 0.035, 28 * u))
        let boardCenter = CGPoint(x: W - boardRadius - sideMargin, y: top + availH * 0.47)
        let circle = 2 * Double.pi / 20

        var shots: [DartShot] = []
        shots.reserveCapacity(layout.lines.count)
        var cumulative = 0

        for (li, line) in layout.lines.enumerated() {
            guard !line.words.isEmpty else { continue }
            let spec = Self.targets[li % Self.targets.count]
            let angle: Double
            if let sector = spec.sector {
                angle = -.pi / 2 + Double(sector) * circle
            } else {
                angle = -.pi / 2
            }
            let target = CGPoint(x: Double(boardCenter.x) + cos(angle) * boardRadius * spec.radius,
                                 y: Double(boardCenter.y) + sin(angle) * boardRadius * spec.radius)
            cumulative += spec.score

            // Barrel geometry from the wrapped line.
            let maxRowWidth = Self.maxRowWidth(line, layout: layout)
            let blockH = Double(line.rows) * layout.lineHeight
            let pad = fs * 0.56
            let desiredH = max(fs * 1.95, (blockH + pad) / 0.78)
            let maxBarrelH = availH * 0.62
            let barrelH = min(desiredH, maxBarrelH)
            let tipLen = max(7.0, boardRadius * 0.155)
            let tipR = max(2.2, barrelH * 0.095)
            _ = tipR
            let available = max(W * 0.16, Double(target.x) - tipLen - fs * 0.32)
            let desiredLen = max(maxRowWidth + fs * 1.02, fs * 4.2)
            let barrelLen = max(fs * 2.4, min(desiredLen, available))
            let horizontalFit = (barrelLen - fs * 0.98) / max(maxRowWidth, 1)
            let verticalFit = barrelH / max(desiredH, 1)
            let textScale = min(1.0, max(0.35, min(horizontalFit, verticalFit)))
            let textCenterX = -tipLen - barrelLen * 0.5 - barrelH * 0.05

            let impact = line.start - Self.impactLead
            let flightStart = impact - Self.flightTime
            // Launch from the lower left, arc high, and drop nose-first onto the target.
            let start = CGPoint(x: -W * 0.13, y: min(H * 0.94, Double(target.y) + availH * 0.27))
            var c1 = CGPoint(x: Double(target.x) - W * 0.58, y: Double(target.y) - boardRadius * 1.42)
            var c2 = CGPoint(x: Double(target.x) - W * 0.23, y: Double(target.y) - boardRadius * 0.64)
            c1.y = min(max(c1.y, top - availH * 0.10), H * 0.95)
            c2.y = min(max(c2.y, top + availH * 0.04), H * 0.95)
            if env.reduceMotion {
                // Calm the arc under Reduce Motion while keeping the throw readable.
                let l1 = CGPoint(x: Double(start.x) + (Double(target.x) - Double(start.x)) / 3, y: Double(start.y) + (Double(target.y) - Double(start.y)) / 3)
                let l2 = CGPoint(x: Double(start.x) + (Double(target.x) - Double(start.x)) * 2 / 3, y: Double(start.y) + (Double(target.y) - Double(start.y)) * 2 / 3)
                c1 = CGPoint(x: l1.x + (Double(c1.x) - l1.x) * 0.35, y: l1.y + (Double(c1.y) - l1.y) * 0.35)
                c2 = CGPoint(x: l2.x + (Double(c2.x) - l2.x) * 0.35, y: l2.y + (Double(c2.y) - l2.y) * 0.35)
            }

            shots.append(DartShot(index: shots.count, line: line, target: target, targetAngle: angle,
                                  targetRadius: spec.radius, sector: spec.sector, label: spec.label,
                                  score: spec.score, cumulativeScore: cumulative,
                                  flightStart: flightStart, impact: impact, exitStart: impact + 999, end: impact + 999,
                                  startPoint: start, control1: c1, control2: c2,
                                  tipLength: tipLen, barrelLength: barrelLen, barrelHeight: barrelH,
                                  textCenterX: textCenterX, textScale: textScale,
                                  accentIndex: li % pal.bodies.count))
        }

        // Each dart starts pulling away as the next one lands; the final dart stays for the line.
        var resolved: [DartShot] = []
        resolved.reserveCapacity(shots.count)
        for i in shots.indices {
            let s = shots[i]
            let exitStart: Double
            let end: Double
            if i + 1 < shots.count {
                let next = shots[i + 1]
                exitStart = max(next.impact - 0.02, s.impact + 0.14)
                end = exitStart + Self.afterglow
            } else {
                let lineEnd = max(s.line.end, s.line.lastWordEnd)
                exitStart = max(lineEnd + 0.45, s.impact + 0.9)
                end = exitStart + 0.60
            }
            resolved.append(DartShot(index: s.index, line: s.line, target: s.target, targetAngle: s.targetAngle,
                                     targetRadius: s.targetRadius, sector: s.sector, label: s.label,
                                     score: s.score, cumulativeScore: s.cumulativeScore,
                                     flightStart: s.flightStart, impact: s.impact, exitStart: exitStart, end: end,
                                     startPoint: s.startPoint, control1: s.control1, control2: s.control2,
                                     tipLength: s.tipLength, barrelLength: s.barrelLength,
                                     barrelHeight: s.barrelHeight, textCenterX: s.textCenterX,
                                     textScale: s.textScale, accentIndex: s.accentIndex))
        }

        let firstStart = resolved.first?.flightStart ?? 0
        let lastEnd = resolved.last?.end ?? 0
        return Prepared(layout: layout, shots: resolved, boardCenter: boardCenter, boardRadius: boardRadius,
                        palette: pal, unit: u, width: W, height: H, firstStart: firstStart, lastEnd: lastEnd,
                        seed: env.seed, reduceMotion: env.reduceMotion, lowPower: env.lowPower)
    }

    private static func maxRowWidth(_ line: ELine, layout: EffectLayout) -> Double {
        var widest = 0.0
        for row in 0..<max(line.rows, 1) {
            let rowWords = line.words.filter { $0.row == row }
            guard let lo = rowWords.map({ $0.x }).min(), let hi = rowWords.map({ $0.x + $0.width }).max() else { continue }
            widest = max(widest, hi - lo)
        }
        return max(widest, layout.fontSize)
    }

    // MARK: - View and demand

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas(colorMode: .extendedLinear) { ctx, _ in
            Self.draw(&ctx, p, t: t, env: env)
        }
        .clipped()
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        guard !p.shots.isEmpty else { return .idle(until: nil) }
        if t < p.firstStart - 0.05 { return .idle(until: p.firstStart - 0.05) }
        if t > p.lastEnd + 0.05 { return .idle(until: nil) }
        if env.reduceMotion { return .animating(fps: 30) }
        return .animating(fps: env.lowPower ? 60 : 120)
    }

    // MARK: - Drawing

    @MainActor
    private static func draw(_ ctx: inout GraphicsContext, _ p: Prepared, t: Double, env: StyleEnvironment) {
        let W = p.width, H = p.height
        guard W > 1, H > 1 else { return }
        drawBackdrop(&ctx, p, t: t, env: env)
        drawBoard(&ctx, p, t: t, env: env)

        // Staked markers for darts already in the board (the live dart draws on top).
        for shot in p.shots where t >= shot.impact {
            drawStakedMarker(&ctx, p, shot: shot, t: t)
        }

        // Active and settling darts, older first.
        for shot in p.shots {
            guard t >= shot.flightStart - 0.02, t <= shot.end else { continue }
            let exitK = 1 - smoothstep(shot.exitStart, shot.end, t)
            guard exitK > 0.004 else { continue }
            if t < shot.impact {
                drawFlyingShot(&ctx, p, shot: shot, t: t, env: env, alpha: exitK)
            } else {
                drawStuckShot(&ctx, p, shot: shot, t: t, env: env, alpha: exitK)
            }
        }

        // Impact effects on top of the board but behind the foreground vignette.
        for shot in p.shots where t >= shot.impact {
            let age = t - shot.impact
            guard age >= 0, age < 0.85 else { continue }
            drawImpact(&ctx, p, shot: shot, age: age, env: env)
        }

        drawScoreHeader(&ctx, p, t: t, env: env)
        drawForeground(&ctx, p, t: t, env: env)
    }

    // MARK: - Backdrop

    @MainActor
    private static func drawBackdrop(_ ctx: inout GraphicsContext, _ p: Prepared, t: Double, env: StyleEnvironment) {
        let W = p.width, H = p.height, u = p.unit, pal = p.palette
        let top = Double(env.topInset)
        let availH = max(H - top, 1)
        let floorY = top + availH * 0.84

        // Warm, dim darts-hall wall in the album colours.
        let all = Path(CGRect(x: 0, y: 0, width: W, height: H))
        ctx.fill(all, with: .linearGradient(Gradient(stops: [
            .init(color: pal.wallTop.color, location: 0),
            .init(color: pal.wallBottom.color, location: 0.62),
            .init(color: pal.wallBottom.mix(pal.ink, 0.42).color, location: 1)
        ]), startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: H)))

        // Soft amber wash behind the board and a cool counter-glow on the left.
        ctx.fill(Path(CGRect(x: 0, y: 0, width: W, height: H)), with: .radialGradient(
            Gradient(colors: [pal.warm.alpha(0.14).color, pal.hot.alpha(0.05).color, .clear]),
            center: CGPoint(x: p.boardCenter.x - p.boardRadius * 0.15, y: p.boardCenter.y - p.boardRadius * 0.2),
            startRadius: 0, endRadius: p.boardRadius * 3.0))
        ctx.fill(Path(CGRect(x: 0, y: 0, width: W, height: H)), with: .radialGradient(
            Gradient(colors: [pal.cool.alpha(0.07).color, .clear]),
            center: CGPoint(x: W * 0.16, y: H * 0.26), startRadius: 0, endRadius: max(W * 0.42, H * 0.8)))

        // Subtle brick / panel courses on the wall.
        let brick = max(16, 30 * u)
        var courses = Path()
        var row = 0
        var y = top
        while y < floorY {
            courses.move(to: CGPoint(x: 0, y: y))
            courses.addLine(to: CGPoint(x: W, y: y))
            let offset = row % 2 == 0 ? 0.0 : brick
            var x = offset
            while x < W {
                courses.move(to: CGPoint(x: x, y: y))
                courses.addLine(to: CGPoint(x: x, y: min(y + brick * 0.55, floorY)))
                x += brick * 2
            }
            y += brick * 0.55
            row += 1
        }
        ctx.stroke(courses, with: .color(RGBA(1, 1, 1, 0.032).color), lineWidth: max(0.5, 0.8 * u))

        // Dark wood wainscot and skirting.
        let wainscotTop = top + availH * 0.68
        let wainscot = Path(CGRect(x: 0, y: wainscotTop, width: W, height: floorY - wainscotTop))
        ctx.fill(wainscot, with: .linearGradient(Gradient(colors: [pal.wood.alpha(0.55).color, pal.woodDark.alpha(0.85).color]),
                                                 startPoint: CGPoint(x: 0, y: wainscotTop), endPoint: CGPoint(x: 0, y: floorY)))
        var planks = Path()
        let plankStep = max(34, 68 * u)
        var px = 0.0
        while px <= W {
            planks.move(to: CGPoint(x: px, y: wainscotTop))
            planks.addLine(to: CGPoint(x: px, y: floorY))
            px += plankStep
        }
        ctx.stroke(planks, with: .color(pal.woodDark.alpha(0.55).color), lineWidth: max(0.6, 1.0 * u))
        var rail = Path()
        rail.move(to: CGPoint(x: 0, y: wainscotTop))
        rail.addLine(to: CGPoint(x: W, y: wainscotTop))
        ctx.stroke(rail, with: .color(pal.warm.alpha(0.22).color), lineWidth: max(1.0, 1.8 * u))

        // Floor and oche line.
        let floorRect = Path(CGRect(x: 0, y: floorY, width: W, height: H - floorY))
        ctx.fill(floorRect, with: .linearGradient(Gradient(colors: [pal.floor.mix(pal.warm, 0.08).color, pal.ink.color]),
                                                  startPoint: CGPoint(x: 0, y: floorY), endPoint: CGPoint(x: 0, y: H)))
        var floorLines = Path()
        let vanish = CGPoint(x: W * 0.5, y: top + availH * 0.30)
        for i in -6...6 {
            let bx = W * 0.5 + Double(i) * W * 0.18
            floorLines.move(to: CGPoint(x: vanish.x, y: floorY))
            floorLines.addLine(to: CGPoint(x: bx, y: H))
        }
        ctx.stroke(floorLines, with: .color(RGBA(1, 1, 1, 0.045).color), lineWidth: max(0.5, 0.8 * u))
        let ocheY = floorY + (H - floorY) * 0.42
        var oche = Path()
        oche.move(to: CGPoint(x: W * 0.04, y: ocheY))
        oche.addLine(to: CGPoint(x: p.boardCenter.x - p.boardRadius * 1.15, y: ocheY))
        ctx.stroke(oche, with: .color(pal.cream.alpha(0.20).color), style: StrokeStyle(lineWidth: max(1.0, 1.6 * u), lineCap: .round))

        // Pendant lamps over the board and left side, with soft cones of light.
        let lamps: [(x: Double, y: Double, reach: Double, alpha: Double)] = [
            (Double(p.boardCenter.x), top + availH * 0.08, 1.10, 0.15),
            (W * 0.20, top + availH * 0.11, 0.85, 0.075)
        ]
        for (li, lamp) in lamps.enumerated() {
            let cordTop = top - 4
            var cord = Path()
            cord.move(to: CGPoint(x: lamp.x + sin(t * 0.42 + Double(li) * 1.7) * 2.0 * u, y: cordTop))
            cord.addLine(to: CGPoint(x: lamp.x, y: lamp.y))
            ctx.stroke(cord, with: .color(pal.steelDark.alpha(0.70).color), lineWidth: max(0.7, 1.1 * u))
            let shadeW = p.boardRadius * (li == 0 ? 0.52 : 0.40)
            let shadeH = shadeW * 0.42
            var shade = Path()
            shade.move(to: CGPoint(x: lamp.x - shadeW * 0.20, y: lamp.y - shadeH * 0.45))
            shade.addLine(to: CGPoint(x: lamp.x + shadeW * 0.20, y: lamp.y - shadeH * 0.45))
            shade.addLine(to: CGPoint(x: lamp.x + shadeW * 0.50, y: lamp.y + shadeH * 0.55))
            shade.addLine(to: CGPoint(x: lamp.x - shadeW * 0.50, y: lamp.y + shadeH * 0.55))
            shade.closeSubpath()
            ctx.fill(shade, with: .linearGradient(Gradient(colors: [pal.steelDark.mix(pal.wood, 0.35).color, pal.ink.color]),
                                                  startPoint: CGPoint(x: lamp.x, y: lamp.y - shadeH * 0.45),
                                                  endPoint: CGPoint(x: lamp.x, y: lamp.y + shadeH * 0.55)))
            ctx.stroke(shade, with: .color(pal.warm.alpha(0.28).color), lineWidth: max(0.6, 0.9 * u))
            let bulbY = lamp.y + shadeH * 0.52
            ctx.fill(FX.circle(CGPoint(x: lamp.x, y: bulbY), max(2.0, 4.2 * u)),
                     with: .color(pal.cream.mix(pal.warm, 0.35).alpha(0.92).color))
            let coneReach = p.boardRadius * (li == 0 ? 2.8 : 2.2)
            var cone = Path()
            cone.move(to: CGPoint(x: lamp.x - shadeW * 0.34, y: bulbY))
            cone.addLine(to: CGPoint(x: lamp.x + shadeW * 0.34, y: bulbY))
            cone.addLine(to: CGPoint(x: lamp.x + coneReach * 0.72, y: floorY))
            cone.addLine(to: CGPoint(x: lamp.x - coneReach * 0.72, y: floorY))
            cone.closeSubpath()
            ctx.fill(cone, with: .linearGradient(Gradient(colors: [
                pal.warm.alpha(lamp.alpha + 0.02 * sin(t * 1.1 + Double(li) * 2.0)).color,
                pal.warm.alpha(lamp.alpha * 0.35).color,
                pal.warm.alpha(0).color
            ]), startPoint: CGPoint(x: lamp.x, y: bulbY), endPoint: CGPoint(x: lamp.x, y: floorY)))
            ctx.fill(FX.circle(CGPoint(x: lamp.x, y: bulbY), coneReach * 0.18), with: .radialGradient(
                Gradient(colors: [pal.warm.alpha(lamp.alpha * 1.4).color, .clear]),
                center: CGPoint(x: lamp.x, y: bulbY), startRadius: 0, endRadius: coneReach * 0.18))
        }

        // Neon accent rail along the back wall, colour-matched to the album.
        let neonY = top + availH * (env.surface == .fullScreen ? 0.15 : 0.12)
        var neon = Path()
        neon.move(to: CGPoint(x: W * 0.42, y: neonY))
        neon.addLine(to: CGPoint(x: max(W * 0.42, Double(p.boardCenter.x) - Double(p.boardRadius) * 1.34), y: neonY))
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            l.addFilter(.blur(radius: max(3, 7 * u)))
            l.stroke(neon, with: .color(pal.hot.alpha(0.22).color), style: StrokeStyle(lineWidth: max(2, 5 * u), lineCap: .round))
        }
        ctx.stroke(neon, with: .color(pal.hot.mix(pal.cream, 0.35).alpha(0.55).color), style: StrokeStyle(lineWidth: max(1.0, 1.8 * u), lineCap: .round))

        // Dust motes drifting through the lamp light.
        let dustCount = p.reduceMotion ? 0 : (p.lowPower ? 14 : (env.surface == .fullScreen ? 48 : 30))
        if dustCount > 0 {
            var dust = Path()
            for i in 0..<dustCount {
                let (a, b, c) = hash3(i, 17, 29, p.seed)
                let x = a * W + sin(t * (0.15 + 0.2 * c) + b * 8) * 14 * u
                let y = top + ((b + t * (0.012 + 0.018 * c)).truncatingRemainder(dividingBy: 1.0)) * availH * 0.86
                let r = (0.55 + 1.3 * c * c) * max(u, 0.55)
                dust.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            }
            ctx.fill(dust, with: .color(pal.cream.alpha(0.22).color))
        }
    }

    // MARK: - Dartboard

    @MainActor
    private static func drawBoard(_ ctx: inout GraphicsContext, _ p: Prepared, t: Double, env: StyleEnvironment) {
        let u = p.unit, pal = p.palette
        let c = p.boardCenter
        let cx = Double(c.x), cy = Double(c.y)
        let R = p.boardRadius
        let wedge = 2 * Double.pi / 20

        // Hanging shadow and warm halo behind the board.
        ctx.fill(FX.circle(CGPoint(x: cx + 7 * u, y: cy + 12 * u), R * 1.33), with: .color(RGBA(0, 0, 0, 0.42).color))
        ctx.fill(FX.circle(c, R * 1.62), with: .radialGradient(
            Gradient(colors: [pal.warm.alpha(0.15).color, pal.hot.alpha(0.05).color, .clear]),
            center: c, startRadius: R * 0.85, endRadius: R * 1.62))

        // Wooden backing / cabinet ring.
        ctx.fill(FX.circle(c, R * 1.275), with: .linearGradient(
            Gradient(colors: [pal.woodDark.mix(pal.wood, 0.35).color, pal.woodDark.mix(pal.wood, 0.72).color, pal.woodDark.color]),
            startPoint: CGPoint(x: cx - R, y: cy - R), endPoint: CGPoint(x: cx + R, y: cy + R)))
        ctx.stroke(FX.circle(c, R * 1.275), with: .color(pal.steelDark.alpha(0.75).color), lineWidth: max(1.0, 1.8 * u))
        ctx.stroke(FX.circle(c, R * 1.255), with: .color(pal.warm.alpha(0.24).color), lineWidth: max(0.6, 0.9 * u))

        // Black outer rim and neon edge light.
        ctx.fill(FX.circle(c, R * 1.20), with: .color(pal.ink.mix(RGBA(0, 0, 0), 0.22).color))
        ctx.stroke(FX.circle(c, R * 1.205), with: .linearGradient(
            Gradient(colors: [pal.hot.alpha(0.55).color, pal.cool.alpha(0.25).color, pal.hot.alpha(0.30).color]),
            startPoint: CGPoint(x: cx - R, y: cy - R), endPoint: CGPoint(x: cx + R, y: cy + R)),
            lineWidth: max(1.0, 1.8 * u))

        // 20 wedges, double/triple rings, outer/inner bull.
        let darkSector = pal.ink.mix(RGBA(0.13, 0.11, 0.10), 0.55).mix(pal.cool, 0.055)
        let lightSector = pal.cream.mix(pal.cool, 0.075)
        for k in 0..<20 {
            let a = -.pi / 2 + Double(k) * wedge
            let a0 = a - wedge * 0.5, a1 = a + wedge * 0.5
            let base = k % 2 == 0 ? darkSector : lightSector
            ctx.fill(sectorPath(center: c, inner: R * 0.155, outer: R, a0: a0, a1: a1),
                     with: .color(base.color))
            let ringCol = k % 2 == 0 ? pal.red : pal.green
            ctx.fill(sectorPath(center: c, inner: R * 0.545, outer: R * 0.615, a0: a0, a1: a1),
                     with: .color(ringCol.color))
            ctx.fill(sectorPath(center: c, inner: R * 0.925, outer: R, a0: a0, a1: a1),
                     with: .color(ringCol.mix(pal.ink, 0.06).color))
        }
        ctx.fill(FX.circle(c, R * 0.155), with: .color(pal.green.mix(pal.ink, 0.08).color))
        ctx.fill(FX.circle(c, R * 0.075), with: .color(pal.red.mix(pal.hot, 0.10).color))

        // Soft cabinet sheen and edge falloff over the face.
        ctx.fill(FX.circle(c, R), with: .radialGradient(
            Gradient(stops: [
                .init(color: RGBA(1, 0.94, 0.82, 0.10).color, location: 0),
                .init(color: RGBA(0, 0, 0, 0.0).color, location: 0.58),
                .init(color: RGBA(0, 0, 0, 0.38).color, location: 1)
            ]), center: CGPoint(x: cx - R * 0.26, y: cy - R * 0.30), startRadius: 0, endRadius: R * 1.10))

        // Wire spider: radial wires, ring wires, bull wires.
        var wires = Path()
        for k in 0..<20 {
            let a = -.pi / 2 + (Double(k) + 0.5) * wedge
            wires.move(to: CGPoint(x: cx + cos(a) * R * 0.155, y: cy + sin(a) * R * 0.155))
            wires.addLine(to: CGPoint(x: cx + cos(a) * R * 0.998, y: cy + sin(a) * R * 0.998))
        }
        for r in [0.155, 0.545, 0.615, 0.925, 0.998] {
            wires.addEllipse(in: CGRect(x: cx - R * r, y: cy - R * r, width: R * r * 2, height: R * r * 2))
        }
        ctx.stroke(wires, with: .linearGradient(
            Gradient(colors: [pal.steelLight.alpha(0.85).color, pal.steelDark.alpha(0.80).color]),
            startPoint: CGPoint(x: cx - R, y: cy - R), endPoint: CGPoint(x: cx + R, y: cy + R)),
            style: StrokeStyle(lineWidth: max(0.55, 0.95 * u), lineCap: .round, lineJoin: .round))

        // Steel outer bezel.
        ctx.stroke(FX.circle(c, R * 1.005), with: .color(pal.ink.alpha(0.92).color), lineWidth: max(2.0, 3.0 * u))
        ctx.stroke(FX.circle(c, R * 1.005), with: .linearGradient(
            Gradient(colors: [pal.steelLight.alpha(0.85).color, pal.steelDark.alpha(0.75).color]),
            startPoint: CGPoint(x: cx - R, y: cy - R), endPoint: CGPoint(x: cx + R, y: cy + R)),
            lineWidth: max(0.75, 1.1 * u))

        // Numbers around the rim.
        let numberFont = Font.system(size: max(6.5, R * 0.102), weight: .heavy, design: .rounded)
        for k in 0..<20 {
            let a = -.pi / 2 + Double(k) * wedge
            let rr = R * 1.132
            let pt = CGPoint(x: cx + cos(a) * rr, y: cy + sin(a) * rr)
            let num = Text(verbatim: "\(boardNumbers[k])").font(numberFont)
                .foregroundColor(pal.cream.mix(pal.hot, 0.10).color)
            ctx.draw(num, at: pt, anchor: .center)
        }

        // Active target spot on the board (pulses softly until the dart lands).
        if let active = p.shots.last(where: { t >= $0.flightStart - 0.15 && t <= $0.impact + 0.55 }) {
            let landing = smoothstep(active.impact - 0.28, active.impact, t)
            let pulse = 0.55 + 0.45 * sin(t * 5.6)
            let target = active.target
            if let sector = active.sector {
                let a = -.pi / 2 + Double(sector) * wedge
                let wedgePath = sectorPath(center: c, inner: R * 0.155, outer: R, a0: a - wedge * 0.5, a1: a + wedge * 0.5)
                ctx.stroke(wedgePath, with: .color(pal.hot.alpha((0.45 + 0.35 * pulse) * (1 - landing * 0.45)).color),
                           style: StrokeStyle(lineWidth: max(1.2, 2.2 * u), lineJoin: .round))
            }
            let ringR = max(5.0, R * 0.075) * (1 + 0.2 * pulse)
            ctx.stroke(FX.circle(target, ringR), with: .color(pal.cream.alpha(0.55 + 0.25 * pulse).color),
                       style: StrokeStyle(lineWidth: max(1.0, 1.6 * u)))
            ctx.fill(FX.circle(target, max(1.4, 2.4 * u)), with: .color(pal.hot.mix(pal.cream, 0.3).alpha(0.85).color))
        }
    }

    /// Annular sector between radii `inner` and `outer`, from angle `a0` to `a1`.
    private static func sectorPath(center: CGPoint, inner: Double, outer: Double, a0: Double, a1: Double) -> Path {
        let cx = Double(center.x), cy = Double(center.y)
        let steps = 10
        var path = Path()
        for i in 0...steps {
            let a = a0 + (a1 - a0) * Double(i) / Double(steps)
            let pt = CGPoint(x: cx + cos(a) * outer, y: cy + sin(a) * outer)
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        for i in stride(from: steps, through: 0, by: -1) {
            let a = a0 + (a1 - a0) * Double(i) / Double(steps)
            path.addLine(to: CGPoint(x: cx + cos(a) * inner, y: cy + sin(a) * inner))
        }
        path.closeSubpath()
        return path
    }

    // MARK: - Trajectory & darts

    private static func bezier(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint, _ k: Double) -> CGPoint {
        let u = 1 - k
        let w0 = u * u * u, w1 = 3 * u * u * k, w2 = 3 * u * k * k, w3 = k * k * k
        return CGPoint(x: w0 * Double(a.x) + w1 * Double(b.x) + w2 * Double(c.x) + w3 * Double(d.x),
                       y: w0 * Double(a.y) + w1 * Double(b.y) + w2 * Double(c.y) + w3 * Double(d.y))
    }

    private static func flightTip(_ shot: DartShot, progress: Double) -> CGPoint {
        let e = Ease.outCubic(clamp01(progress))
        return bezier(shot.startPoint, shot.control1, shot.control2, shot.target, e)
    }

    @MainActor
    private static func drawFlyingShot(_ ctx: inout GraphicsContext, _ p: Prepared, shot: DartShot, t: Double,
                                       env: StyleEnvironment, alpha: Double) {
        let progress = clamp01((t - shot.flightStart) / max(shot.impact - shot.flightStart, 0.001))
        let eased = Ease.outCubic(progress)
        let tip = flightTip(shot, progress: progress)
        let motion = env.reduceMotion ? 0.32 : 1.0
        let wobble = sin(progress * .pi * 1.6) * 0.045 * (1 - progress)
        let rotation = (-0.42 * (1 - eased) + wobble) * motion
        let pal = p.palette, u = p.unit

        // Soft motion trail: ghost segments behind the tip along the same curve.
        if !env.reduceMotion {
            let back1 = flightTip(shot, progress: progress - 0.035)
            let back2 = flightTip(shot, progress: progress - 0.075)
            let back3 = flightTip(shot, progress: progress - 0.12)
            var trail = Path()
            trail.move(to: back3)
            trail.addLine(to: back2)
            trail.addLine(to: back1)
            trail.addLine(to: tip)
            let col = pal.bodies[shot.accentIndex % pal.bodies.count].mix(pal.cream, 0.28)
            ctx.drawLayer { l in
                l.blendMode = .plusLighter
                l.stroke(trail, with: .color(col.alpha(0.18 * alpha).color),
                         style: StrokeStyle(lineWidth: max(4, shot.barrelHeight * 0.42), lineCap: .round, lineJoin: .round))
                l.addFilter(.blur(radius: max(2.0, 5.0 * u)))
                l.stroke(trail, with: .color(col.alpha(0.24 * alpha).color),
                         style: StrokeStyle(lineWidth: max(6, shot.barrelHeight * 0.55), lineCap: .round, lineJoin: .round))
            }
            // Short speed streaks around the barrel.
            var streaks = Path()
            for k in 0..<5 {
                let (a, b, c) = hash3(k, shot.index, 71, p.seed)
                let off = (b - 0.5) * shot.barrelHeight * 1.25
                let basePt = CGPoint(x: Double(tip.x) - cos(rotation) * shot.tipLength * 0.4,
                                     y: Double(tip.y) - sin(rotation) * shot.tipLength * 0.4 + off)
                let len = shot.tipLength * (1.2 + 1.8 * a)
                streaks.move(to: basePt)
                streaks.addLine(to: CGPoint(x: basePt.x - len, y: basePt.y - 0.04 * len))
                _ = c
            }
            ctx.stroke(streaks, with: .color(pal.cream.alpha(0.20 * alpha * progress).color),
                       style: StrokeStyle(lineWidth: max(0.6, 1.1 * u), lineCap: .round))
        }

        drawDart(&ctx, p, shot: shot, tip: tip, rotation: rotation, alpha: alpha, t: t, env: env)
    }

    @MainActor
    private static func drawStuckShot(_ ctx: inout GraphicsContext, _ p: Prepared, shot: DartShot, t: Double,
                                      env: StyleEnvironment, alpha: Double) {
        let age = max(0, t - shot.impact)
        let motion = env.reduceMotion ? 0.30 : 1.0
        let recoil = -sin(age * 38) * exp(-age * 9.5) * p.layout.fontSize * 0.075 * motion
        let vibrate = sin(age * 30 + 0.4) * exp(-age * 11) * 0.022 * motion
        let tip = CGPoint(x: Double(shot.target.x) + recoil, y: shot.target.y)
        let exitK = Ease.inOutCubic(clamp01((t - shot.exitStart) / max(shot.end - shot.exitStart, 0.01)))
        let slide = exitK * p.layout.fontSize * 0.35
        let finalTip = CGPoint(x: tip.x - slide, y: tip.y - slide * 0.24)
        drawDart(&ctx, p, shot: shot, tip: finalTip, rotation: vibrate - exitK * 0.05, alpha: alpha, t: t, env: env)
    }

    @MainActor
    private static func drawDart(_ ctx: inout GraphicsContext, _ p: Prepared, shot: DartShot, tip: CGPoint,
                                 rotation: Double, alpha: Double, t: Double, env: StyleEnvironment) {
        let u = p.unit, pal = p.palette, layout = p.layout, fs = layout.fontSize
        let tipLen = shot.tipLength
        let bh = shot.barrelHeight
        let barrelLen = shot.barrelLength
        let tailX = -tipLen - barrelLen
        let tailH = bh * 0.78
        let accent = pal.bodies[shot.accentIndex % pal.bodies.count]

        var layer = ctx
        layer.opacity *= alpha
        layer.translateBy(x: tip.x, y: tip.y)
        layer.rotate(by: .radians(rotation))

        // Soft shadow beneath the dart gives it weight in flight and on the board.
        var shadow = layer
        shadow.translateBy(x: 3.5 * u, y: 6.0 * u)
        var shadowShape = Path()
        shadowShape.addRoundedRect(in: CGRect(x: tailX + bh * 0.12, y: -bh * 0.42, width: barrelLen + tipLen * 0.7, height: bh * 0.84),
                                   cornerSize: CGSize(width: bh * 0.30, height: bh * 0.30))
        shadow.fill(shadowShape, with: .color(RGBA(0, 0, 0, 0.32).color))

        // Flight fins at the tail (drawn behind the barrel).
        let finLen = max(fs * 0.9, bh * 0.92)
        let finCol = accent.mix(pal.cream, 0.16)
        var topFin = Path()
        topFin.move(to: CGPoint(x: tailX + bh * 0.16, y: -tailH * 0.40))
        topFin.addLine(to: CGPoint(x: tailX - finLen * 0.58, y: -tailH * 0.50 - finLen * 0.52))
        topFin.addLine(to: CGPoint(x: tailX - finLen * 0.96, y: -tailH * 0.50 - finLen * 0.30))
        topFin.addLine(to: CGPoint(x: tailX - finLen * 0.20, y: -tailH * 0.10))
        topFin.closeSubpath()
        var bottomFin = Path()
        bottomFin.move(to: CGPoint(x: tailX + bh * 0.16, y: tailH * 0.40))
        bottomFin.addLine(to: CGPoint(x: tailX - finLen * 0.58, y: tailH * 0.50 + finLen * 0.52))
        bottomFin.addLine(to: CGPoint(x: tailX - finLen * 0.96, y: tailH * 0.50 + finLen * 0.30))
        bottomFin.addLine(to: CGPoint(x: tailX - finLen * 0.20, y: tailH * 0.10))
        bottomFin.closeSubpath()
        for (fin, top) in [(topFin, true), (bottomFin, false)] {
            layer.fill(fin, with: .linearGradient(
                Gradient(colors: [finCol.mix(pal.cream, 0.25).color, finCol.mix(pal.ink, 0.35).color]),
                startPoint: CGPoint(x: tailX, y: top ? -tailH * 0.3 : tailH * 0.3),
                endPoint: CGPoint(x: tailX - finLen, y: top ? -tailH * 0.5 - finLen * 0.5 : tailH * 0.5 + finLen * 0.5)))
            layer.stroke(fin, with: .color(pal.cream.alpha(0.38).color),
                         style: StrokeStyle(lineWidth: max(0.6, 0.9 * u), lineJoin: .round))
        }
        // Side fin ridge.
        var sideFin = Path()
        sideFin.move(to: CGPoint(x: tailX + bh * 0.10, y: -bh * 0.06))
        sideFin.addLine(to: CGPoint(x: tailX - finLen * 0.82, y: -bh * 0.14))
        sideFin.addLine(to: CGPoint(x: tailX - finLen * 0.86, y: bh * 0.10))
        sideFin.addLine(to: CGPoint(x: tailX + bh * 0.10, y: bh * 0.06))
        sideFin.closeSubpath()
        layer.fill(sideFin, with: .color(finCol.mix(pal.ink, 0.28).color))
        layer.stroke(sideFin, with: .color(pal.cream.alpha(0.26).color), lineWidth: max(0.5, 0.8 * u))

        // Steel tip cone.
        let tipR = max(2.4, bh * 0.085)
        var tipP = Path()
        tipP.move(to: .zero)
        tipP.addLine(to: CGPoint(x: -tipLen, y: -tipR))
        tipP.addLine(to: CGPoint(x: -tipLen, y: tipR))
        tipP.closeSubpath()
        layer.fill(tipP, with: .linearGradient(
            Gradient(colors: [pal.cream.mix(pal.steelLight, 0.35).color, pal.steelLight.color, pal.steelDark.color]),
            startPoint: CGPoint(x: 0, y: -tipR), endPoint: CGPoint(x: -tipLen, y: tipR)))
        layer.stroke(tipP, with: .color(pal.steelDark.alpha(0.75).color), lineWidth: max(0.6, 0.85 * u))
        var tipGlint = Path()
        tipGlint.move(to: CGPoint(x: -tipLen * 0.12, y: -tipR * 0.12))
        tipGlint.addLine(to: CGPoint(x: -tipLen * 0.88, y: -tipR * 0.58))
        layer.stroke(tipGlint, with: .color(pal.cream.alpha(0.80).color), lineWidth: max(0.5, 0.75 * u))

        // Tail cap.
        let capW = max(4.0, bh * 0.26)
        let capRect = CGRect(x: tailX - capW * 0.55, y: -tailH * 0.46, width: capW, height: tailH * 0.92)
        let cap = Path(roundedRect: capRect, cornerRadius: capW * 0.32)
        layer.fill(cap, with: .linearGradient(
            Gradient(colors: [pal.steelLight.color, pal.steelDark.color]),
            startPoint: CGPoint(x: capRect.minX, y: capRect.minY), endPoint: CGPoint(x: capRect.maxX, y: capRect.maxY)))
        layer.stroke(cap, with: .color(pal.ink.alpha(0.6).color), lineWidth: max(0.5, 0.7 * u))

        // Main barrel: tapered rounded body in the album colour for this dart.
        var barrel = Path()
        let tailRound = bh * 0.20
        barrel.move(to: CGPoint(x: tailX + tailRound, y: -tailH * 0.5))
        barrel.addLine(to: CGPoint(x: -tipLen - tailRound, y: -bh * 0.5))
        barrel.addQuadCurve(to: CGPoint(x: -tipLen, y: -bh * 0.5 + tailRound), control: CGPoint(x: -tipLen, y: -bh * 0.5))
        barrel.addLine(to: CGPoint(x: -tipLen, y: bh * 0.5 - tailRound))
        barrel.addQuadCurve(to: CGPoint(x: -tipLen - tailRound, y: bh * 0.5), control: CGPoint(x: -tipLen, y: bh * 0.5))
        barrel.addLine(to: CGPoint(x: tailX + tailRound, y: tailH * 0.5))
        barrel.addQuadCurve(to: CGPoint(x: tailX, y: tailH * 0.5 - tailRound), control: CGPoint(x: tailX, y: tailH * 0.5))
        barrel.addLine(to: CGPoint(x: tailX, y: -tailH * 0.5 + tailRound))
        barrel.addQuadCurve(to: CGPoint(x: tailX + tailRound, y: -tailH * 0.5), control: CGPoint(x: tailX, y: -tailH * 0.5))
        barrel.closeSubpath()
        let bodyTop = accent.mix(pal.cream, 0.32)
        let bodyMid = accent
        let bodyBottom = accent.mix(pal.ink, 0.58)
        layer.fill(barrel, with: .linearGradient(
            Gradient(stops: [
                .init(color: bodyTop.color, location: 0),
                .init(color: bodyMid.color, location: 0.42),
                .init(color: bodyBottom.color, location: 1)
            ]), startPoint: CGPoint(x: 0, y: -bh * 0.5), endPoint: CGPoint(x: 0, y: bh * 0.5)))
        layer.stroke(barrel, with: .color(pal.cream.alpha(0.32).color), lineWidth: max(0.6, 0.9 * u))

        // Upper gloss stripe along the barrel.
        var gloss = Path()
        gloss.addRoundedRect(in: CGRect(x: tailX + bh * 0.45, y: -bh * 0.39, width: max(0, barrelLen - bh * 1.25), height: bh * 0.11),
                             cornerSize: CGSize(width: bh * 0.055, height: bh * 0.055))
        layer.fill(gloss, with: .linearGradient(
            Gradient(colors: [pal.cream.alpha(0.30).color, pal.cream.alpha(0.06).color]),
            startPoint: CGPoint(x: tailX, y: -bh * 0.39), endPoint: CGPoint(x: -tipLen, y: -bh * 0.39)))

        // Grip rings near the tip.
        var grip = Path()
        let ringCount = 5
        let ringStart = -tipLen - bh * 0.30
        let ringGap = max(2.0, bh * 0.105)
        for k in 0..<ringCount {
            let rx = ringStart - Double(k) * ringGap
            guard rx > tailX + bh * 0.65 else { break }
            grip.move(to: CGPoint(x: rx, y: -bh * 0.42))
            grip.addLine(to: CGPoint(x: rx, y: bh * 0.42))
        }
        layer.stroke(grip, with: .color(pal.ink.alpha(0.44).color),
                     style: StrokeStyle(lineWidth: max(1.0, bh * 0.032), lineCap: .round))
        var gripLight = Path()
        for k in 0..<ringCount {
            let rx = ringStart - Double(k) * ringGap - max(1.0, bh * 0.045)
            guard rx > tailX + bh * 0.65 else { break }
            gripLight.move(to: CGPoint(x: rx, y: -bh * 0.40))
            gripLight.addLine(to: CGPoint(x: rx, y: bh * 0.38))
        }
        layer.stroke(gripLight, with: .color(pal.cream.alpha(0.22).color),
                     style: StrokeStyle(lineWidth: max(0.5, bh * 0.014), lineCap: .round))

        // Dark label plate behind the lyric so the words stay crisp over any background.
        let plateLeft = tailX + bh * 0.36
        let plateRight = -tipLen - bh * 0.82
        let plateH = bh * 0.78
        if plateRight > plateLeft + fs {
            let plateRect = CGRect(x: plateLeft, y: -plateH * 0.5, width: plateRight - plateLeft, height: plateH)
            let plate = Path(roundedRect: plateRect, cornerRadius: min(plateH * 0.20, 10 * max(u, 0.5)))
            layer.fill(plate, with: .linearGradient(
                Gradient(stops: [
                    .init(color: RGBA(0.035, 0.028, 0.040, 0.84).color, location: 0),
                    .init(color: RGBA(0.020, 0.016, 0.026, 0.90).color, location: 1)
                ]), startPoint: CGPoint(x: 0, y: plateRect.minY), endPoint: CGPoint(x: 0, y: plateRect.maxY)))
            layer.stroke(plate, with: .color(accent.mix(pal.cream, 0.30).alpha(0.40).color), lineWidth: max(0.7, 1.0 * u))
            // Hairline highlight along the top of the plate.
            var line = Path()
            line.move(to: CGPoint(x: plateRect.minX + plateH * 0.12, y: plateRect.minY + 1.2 * u))
            line.addLine(to: CGPoint(x: plateRect.maxX - plateH * 0.12, y: plateRect.minY + 1.2 * u))
            layer.stroke(line, with: .color(pal.cream.alpha(0.20).color), lineWidth: max(0.5, 0.75 * u))
        }

        // Lyrics on the side of the dart, wiped word by word.
        var textLayer = layer
        textLayer.translateBy(x: shot.textCenterX, y: 0)
        textLayer.scaleBy(x: CGFloat(shot.textScale), y: CGFloat(shot.textScale))
        let unlit = RGBA(1.0, 0.96, 0.90).alpha(0.54)
        let lit = RGBA(1.0, 1.0, 0.98).mix(pal.cream, 0.22)
        let glowCol = pal.hot.mix(pal.cream, 0.28)
        for (wi, w) in shot.line.words.enumerated() {
            let origin = layout.origin(shot.line, w, cx: 0, cy: 0)
            let glyphs = layout.glyphs(shot.line, wi, at: origin)
            guard !glyphs.isEmpty else { continue }
            let progress = t < w.start ? 0 : w.progress(at: t)
            let active = t >= w.start - 0.02 && t <= max(w.end, w.start + 0.16) + 0.12
            FX.wipe(&textLayer, glyphs, x: Double(origin.x), width: w.width, progress: progress,
                    unlit: unlit, lit: lit, glow: active ? glowCol : nil,
                    radius: fs * 0.24, feather: max(2.0, fs * 0.10))
        }
    }

    /// Small dart left stuck in the board for each completed shot.
    @MainActor
    private static func drawStakedMarker(_ ctx: inout GraphicsContext, _ p: Prepared, shot: DartShot, t: Double) {
        let u = p.unit, pal = p.palette, R = p.boardRadius
        let age = max(0, t - shot.impact)
        let target = shot.target
        let pop = 1 + 0.30 * exp(-age * 9.0) * sin(age * 26)
        let length = R * 0.25 * pop
        let angle = shot.targetAngle + 0.95
        let tail = CGPoint(x: Double(target.x) - cos(angle) * length, y: Double(target.y) - sin(angle) * length)
        let accent = pal.bodies[shot.accentIndex % pal.bodies.count]

        // Impact hole.
        ctx.fill(FX.circle(target, max(1.2, R * 0.016)), with: .color(RGBA(0, 0, 0, 0.55).color))
        var shaft = Path()
        shaft.move(to: target)
        shaft.addLine(to: tail)
        ctx.stroke(shaft, with: .color(pal.steelLight.alpha(0.88).color),
                   style: StrokeStyle(lineWidth: max(1.0, R * 0.022), lineCap: .round))
        // Tiny flight.
        let finW = max(2.4, R * 0.050)
        let perp = angle + .pi * 0.5
        var fin = Path()
        fin.move(to: tail)
        fin.addLine(to: CGPoint(x: Double(tail.x) - cos(angle) * finW * 1.5 + cos(perp) * finW * 0.7,
                                y: Double(tail.y) - sin(angle) * finW * 1.5 + sin(perp) * finW * 0.7))
        fin.addLine(to: CGPoint(x: Double(tail.x) - cos(angle) * finW * 1.5 - cos(perp) * finW * 0.7,
                                y: Double(tail.y) - sin(angle) * finW * 1.5 - sin(perp) * finW * 0.7))
        fin.closeSubpath()
        ctx.fill(fin, with: .color(accent.mix(pal.cream, 0.18).alpha(0.92).color))
        ctx.stroke(fin, with: .color(pal.cream.alpha(0.35).color), lineWidth: max(0.5, 0.7 * u))
        ctx.fill(FX.circle(target, max(1.0, R * 0.010)), with: .color(pal.cream.alpha(0.85).color))
    }

    // MARK: - Impact, score, foreground

    @MainActor
    private static func drawImpact(_ ctx: inout GraphicsContext, _ p: Prepared, shot: DartShot, age: Double, env: StyleEnvironment) {
        let u = p.unit, pal = p.palette, R = p.boardRadius
        let target = shot.target
        let motion = env.reduceMotion ? 0.35 : 1.0

        // Board ripple rings expanding from the hit.
        for k in 0..<2 {
            let a = clamp01((age - Double(k) * 0.07) / 0.52)
            guard a > 0, a < 1 else { continue }
            let ease = Ease.outCubic(a)
            let r = R * (0.06 + 0.42 * ease + Double(k) * 0.05)
            let alpha = (1 - a) * (1 - a) * (k == 0 ? 0.80 : 0.45) * motion
            ctx.stroke(FX.circle(target, r), with: .color(pal.hot.mix(pal.cream, 0.45).alpha(alpha).color),
                       style: StrokeStyle(lineWidth: max(0.8, (2.0 - 1.0 * a) * u), lineCap: .round))
        }

        // Bright flash at the point of impact.
        let flash = max(0, 1 - age / 0.30)
        if flash > 0.01 {
            let fr = R * (0.35 + 0.25 * Ease.outCubic(clamp01(age / 0.30)))
            ctx.fill(FX.circle(target, fr), with: .radialGradient(
                Gradient(colors: [pal.cream.alpha(0.55 * flash).color, pal.hot.alpha(0.26 * flash).color, .clear]),
                center: target, startRadius: 0, endRadius: fr))
        }

        // Radial sparks.
        if age < 0.55, !env.reduceMotion {
            let count = env.lowPower ? 10 : 18
            let lifeT = clamp01(age / 0.55)
            let life = 1 - lifeT
            var sparks = Path()
            var hotSparks = Path()
            for i in 0..<count {
                let (a, b, c) = hash3(i, shot.index, 137, p.seed)
                let angle = a * 2 * Double.pi + Double(shot.index) * 0.7
                let speed = R * (0.20 + 0.72 * b)
                let dist = speed * Ease.outCubic(lifeT) + R * 0.04
                let px = Double(target.x) + cos(angle) * dist
                let py = Double(target.y) + sin(angle) * dist + 28 * u * lifeT * lifeT
                let tailDist = max(0, dist - R * (0.06 + 0.10 * c) * (0.5 + lifeT))
                let tail = CGPoint(x: Double(target.x) + cos(angle) * tailDist,
                                   y: Double(target.y) + sin(angle) * tailDist + 28 * u * lifeT * lifeT)
                let head = CGPoint(x: px, y: py)
                let r = max(0.8, (1.8 + 2.0 * c) * u * (0.45 + 0.55 * life))
                let rect = CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)
                if c > 0.45 {
                    hotSparks.addEllipse(in: rect)
                    hotSparks.move(to: tail); hotSparks.addLine(to: head)
                } else {
                    sparks.addEllipse(in: rect)
                    sparks.move(to: tail); sparks.addLine(to: head)
                }
            }
            ctx.drawLayer { l in
                l.blendMode = .plusLighter
                l.fill(sparks, with: .color(pal.hot.alpha(0.72 * life).color))
                l.stroke(sparks, with: .color(pal.hot.alpha(0.50 * life).color), style: StrokeStyle(lineWidth: max(0.6, 1.0 * u), lineCap: .round))
                l.fill(hotSparks, with: .color(pal.cream.alpha(0.86 * life).color))
                l.stroke(hotSparks, with: .color(pal.cream.alpha(0.60 * life).color), style: StrokeStyle(lineWidth: max(0.6, 1.0 * u), lineCap: .round))
            }
        }

        // Score popup: a dark pill above the dart tail, clear of the board and barrel plate.
        if age < 0.86 {
            let pop = Ease.outCubic(clamp01(age / 0.86))
            let fade = 1 - smoothstep(0.48, 0.86, age)
            let rise = pop * p.layout.fontSize * 0.65
            let fontSize = max(10.0, p.layout.fontSize * 0.44)
            let font = LabelKit.font(size: fontSize, weight: .heavy, design: .rounded)
            let text = "+\(shot.score)  \(shot.label)"
            let tracking = 0.6 * u
            let box = LabelKit.path(text, font: font, tracking: tracking).cgPath.boundingBoxOfPath
            let padX = 12 * u, padY = 6 * u
            let pillW = Double(box.width) + padX * 2
            let pillH = Double(box.height) + padY * 2
            let tx = min(max(p.boardCenter.x - p.boardRadius * 1.34, pillW * 0.5 + 12),
                         p.width - pillW * 0.5 - 12)
            let ty = max(Double(env.topInset) + pillH * 0.5 + 10,
                         p.boardCenter.y - p.boardRadius * 0.62 - rise)
            let pill = Path(roundedRect: CGRect(x: tx - pillW * 0.5, y: ty - pillH * 0.5,
                                                width: pillW, height: pillH), cornerRadius: pillH * 0.5)
            var popCtx = ctx
            popCtx.opacity *= fade
            popCtx.fill(pill, with: .color(RGBA(0.035, 0.028, 0.022, 0.84).color))
            popCtx.stroke(pill, with: .color(pal.cream.alpha(0.42).color), lineWidth: max(0.8, 1.2 * u))
            LabelKit.draw(&popCtx, text, font: font, tracking: tracking,
                          color: pal.cream.mix(pal.hot, 0.18),
                          at: CGPoint(x: tx, y: ty), anchor: .center)
        }
    }

    @MainActor
    private static func drawScoreHeader(_ ctx: inout GraphicsContext, _ p: Prepared, t: Double, env: StyleEnvironment) {
        let u = p.unit, pal = p.palette
        let top = Double(env.topInset)
        let shown = p.shots.last(where: { t >= $0.impact })
        let flyingNext = shown == nil ? p.shots.first(where: { t >= $0.flightStart }) : nil
        let score = shown?.cumulativeScore ?? 0
        let dartNo = shown.map { $0.index + 1 } ?? 0
        let label = shown?.label ?? "STEEL TIP"

        let x0 = max(14 * u, 12)
        let y0 = top + max(12 * u, 10)
        let padX = 12 * max(u, 0.7)
        let titleSize = max(7, 10.0 * u)
        let bigSize = max(11, 20.0 * u)
        let subSize = max(7, 9.0 * u)
        let w = max(190 * u, 150)
        let rect = CGRect(x: x0, y: y0, width: w, height: bigSize + subSize + titleSize + 26 * max(u, 0.7))
        let chip = Path(roundedRect: rect, cornerRadius: 12 * max(u, 0.65), style: .continuous)
        ctx.fill(chip, with: .linearGradient(
            Gradient(colors: [RGBA(0.035, 0.028, 0.038, 0.78).color, RGBA(0.022, 0.017, 0.024, 0.88).color]),
            startPoint: CGPoint(x: rect.minX, y: rect.minY), endPoint: CGPoint(x: rect.minX, y: rect.maxY)))
        ctx.stroke(chip, with: .color(pal.hot.mix(pal.cream, 0.25).alpha(0.30).color), lineWidth: max(0.7, 1.0 * u))

        let title = Text(verbatim: "STEEL TIP  ·  DARTS").font(.system(size: titleSize, weight: .semibold, design: .monospaced)).tracking(1.2 * u)
            .foregroundColor(pal.hot.mix(pal.cream, 0.28).color)
        ctx.draw(title, at: CGPoint(x: rect.minX + padX, y: rect.minY + 8 * max(u, 0.7) + titleSize * 0.5), anchor: .leading)

        let scoreText = Text(verbatim: String(format: "SCORE %03d", score)).font(.system(size: bigSize, weight: .heavy, design: .rounded))
            .foregroundColor(pal.cream.color)
        ctx.draw(scoreText, at: CGPoint(x: rect.minX + padX, y: rect.minY + 8 * max(u, 0.7) + titleSize + bigSize * 0.56), anchor: .leading)

        let sub = Text(verbatim: String(format: "DART %02d  ·  %@", dartNo, label)).font(.system(size: subSize, weight: .semibold, design: .monospaced))
            .foregroundColor(pal.cream.alpha(0.68).color)
        ctx.draw(sub, at: CGPoint(x: rect.minX + padX, y: rect.maxY - 9 * max(u, 0.7) - subSize * 0.45), anchor: .leading)
        _ = flyingNext
    }

    @MainActor
    private static func drawForeground(_ ctx: inout GraphicsContext, _ p: Prepared, t: Double, env: StyleEnvironment) {
        let W = p.width, H = p.height, u = p.unit, pal = p.palette
        // Soft vignette keeps the corners quiet while leaving the dart text and board crisp.
        ctx.fill(Path(CGRect(x: 0, y: 0, width: W, height: H)), with: .radialGradient(
            Gradient(stops: [
                .init(color: RGBA(0, 0, 0, 0).color, location: 0),
                .init(color: RGBA(0, 0, 0, 0).color, location: 0.62),
                .init(color: RGBA(0, 0, 0, 0.30).color, location: 0.88),
                .init(color: RGBA(0, 0, 0, 0.50).color, location: 1)
            ]), center: CGPoint(x: W * 0.52, y: H * 0.48), startRadius: min(W, H) * 0.25, endRadius: max(W, H) * 0.70))

        // A couple of slow foreground motes in the light beam.
        if !env.reduceMotion && !p.lowPower {
            var dust = Path()
            for i in 0..<10 {
                let (a, b, c) = hash3(i, 91, 11, p.seed)
                let x = W * (0.05 + 0.90 * a) + sin(t * (0.20 + 0.15 * b) + c * 9) * 10 * u
                let y = (H * 0.96 - ((c + t * (0.025 + 0.03 * a)).truncatingRemainder(dividingBy: 1)) * H * 0.85)
                let r = (0.8 + 1.6 * b) * max(u, 0.5)
                dust.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            }
            ctx.fill(dust, with: .color(pal.warm.alpha(0.20).color))
        }
    }
}
