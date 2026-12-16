import SwiftUI
import AppKit

/// Cooking: a stylised night kitchen where the song cooks a steak dinner from start to finish.
/// The lyric timeline drives five clean stages: seasoning a raw steak on a wooden board, searing
/// and flipping it in a cast-iron pan, slicing it on a board, plating it with sauce and sides,
/// and finally serving a full steak dinner with wine, candle, steam and sparkle.
///
/// Everything is a pure function of song time. Layout, glyph outlines, palette and timing are
/// prepared once; every ingredient, flame, knife sweep, steam wisp and crossfade is closed-form
/// in `t`. Lyrics live in a dark caption plate near the bottom and stay crisp and readable.
struct CookingStyle: LyricStyle {
    // MARK: - Palette

    struct Palette: Sendable {
        let hot, cool, neon, cream, white: RGBA
        let steel, steelDark, iron, ironLight: RGBA
        let bgTop, bgMid, bgBottom, tile, tileLine: RGBA
        let counterTop, counterBottom, counterEdge: RGBA
        let woodTop, woodBottom, woodEdge: RGBA
        let boardTop, boardBottom: RGBA
        let meatRaw, meatRawDark, meatPink, meatCrust, meatCrustDark, fat: RGBA
        let butter, flame, asparagus, asparagusTip, tomato, potato, sauce, wine: RGBA

        init(_ env: StyleEnvironment) {
            let h = env.colors.highlight.alpha(1)
            let second = env.colors.secondary.alpha(1)
            let shadow = env.albumBackground?.shadow ?? RGBA(0.04, 0.03, 0.04)
            let surface = env.albumBackground?.surface ?? RGBA(0.08, 0.06, 0.075)
            let albumLight = env.albumBackground?.light ?? RGBA(0.58, 0.50, 0.46)
            let mx = max(h.r, h.g, h.b), mn = min(h.r, h.g, h.b)
            let sat = mx > 0 ? (mx - mn) / mx : 0
            hot = sat < 0.16 ? RGBA(1.0, 0.58, 0.26) : h.saturated(0.64, value: 1)
            cool = h.hueShifted(0.42).saturated(0.58, value: 1).mix(second.saturated(0.42, value: 1), 0.36)
            neon = hot.mix(cool, 0.36)
            cream = RGBA(0.97, 0.91, 0.80).mix(albumLight, 0.12)
            white = RGBA(1.0, 0.985, 0.96)
            steel = RGBA(0.62, 0.66, 0.70).mix(albumLight, 0.20)
            steelDark = RGBA(0.15, 0.17, 0.20).mix(shadow, 0.32)
            iron = RGBA(0.070, 0.076, 0.088).mix(shadow, 0.28)
            ironLight = RGBA(0.21, 0.23, 0.26).mix(steel, 0.22)
            bgTop = shadow.mix(RGBA(0.022, 0.018, 0.028), 0.30).alpha(1)
            bgMid = shadow.mix(surface, 0.55).mix(hot, 0.035).alpha(1)
            bgBottom = shadow.mix(RGBA(0.025, 0.018, 0.02), 0.42).alpha(1)
            tile = RGBA(0.085, 0.095, 0.11).mix(surface, 0.30).alpha(1)
            tileLine = RGBA(0.20, 0.21, 0.23).mix(albumLight, 0.16)
            counterTop = RGBA(0.15, 0.115, 0.095).mix(surface, 0.34).mix(hot, 0.05).alpha(1)
            counterBottom = RGBA(0.038, 0.030, 0.030).mix(shadow, 0.25).alpha(1)
            counterEdge = RGBA(0.055, 0.042, 0.038).mix(shadow, 0.25)
            woodTop = RGBA(0.49, 0.31, 0.17).mix(hot, 0.14)
            woodBottom = RGBA(0.25, 0.14, 0.075).mix(shadow, 0.14)
            woodEdge = RGBA(0.12, 0.070, 0.042)
            boardTop = RGBA(0.40, 0.26, 0.155).mix(albumLight, 0.06)
            boardBottom = RGBA(0.19, 0.115, 0.07)
            meatRaw = RGBA(0.78, 0.21, 0.23).mix(hot, 0.08)
            meatRawDark = RGBA(0.47, 0.085, 0.11)
            meatPink = RGBA(0.94, 0.43, 0.44).mix(hot, 0.08)
            meatCrust = RGBA(0.35, 0.175, 0.085).mix(hot, 0.12)
            meatCrustDark = RGBA(0.16, 0.070, 0.038)
            fat = RGBA(0.96, 0.85, 0.67)
            butter = RGBA(1.0, 0.83, 0.36)
            flame = RGBA(1.0, 0.55, 0.17).mix(hot, 0.30)
            asparagus = RGBA(0.255, 0.46, 0.16).mix(cool, 0.10)
            asparagusTip = RGBA(0.38, 0.61, 0.21)
            tomato = RGBA(0.90, 0.19, 0.12).mix(hot, 0.16)
            potato = RGBA(0.96, 0.90, 0.78).mix(cream, 0.25)
            sauce = RGBA(0.34, 0.12, 0.055).mix(hot, 0.22)
            wine = RGBA(0.40, 0.035, 0.085)
        }
    }

    struct Prepared: Sendable {
        let layout: EffectLayout
        let palette: Palette
        let unit: Double
        let width: Double
        let height: Double
        let firstStart: Double?
        let lastEnd: Double
        let reduceMotion: Bool
        let lowPower: Bool

        var seed: UInt64 { layout.seed }
    }

    static let stageLabels = ["SEASON", "SEAR", "SLICE", "PLATE", "SERVE"]
    static let enterLead = 0.85
    static let exitTail = 1.35

    // MARK: - Prepare

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let u = max(min(W / 1512, H / 560, Double(env.maxContentScale)), 0.16)
        let full = env.surface == .fullScreen
        let base = full ? 42.0 : max(23.0, min(35.0, H * 0.063))
        let layout = EffectBuilder.build(.aurora, tl, env: env,
                                         options: .init(baseSize: base, wrap: full ? 0.70 : 0.76,
                                                        lineSpacing: 1.14),
                                         spans: { _ in [] })
        let firstStart = layout.lines.first.map(\.start)
        let lastEnd = layout.lines.last.map { max($0.end, $0.lastWordEnd) } ?? 0
        return Prepared(layout: layout, palette: Palette(env), unit: u, width: W, height: H,
                        firstStart: firstStart, lastEnd: lastEnd,
                        reduceMotion: env.reduceMotion, lowPower: env.lowPower)
    }

    // MARK: - View & demand

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas(colorMode: .extendedLinear) { ctx, _ in
            Self.draw(&ctx, p, t: t, env: env)
        }
        .frame(width: env.canvas.width, height: env.canvas.height)
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        guard let first = p.firstStart else { return .idle(until: nil) }
        if t < first - Self.enterLead { return .idle(until: first - Self.enterLead) }
        if t > p.lastEnd + Self.exitTail { return .idle(until: nil) }
        if env.reduceMotion { return .animating(fps: 30) }
        return .animating(fps: env.lowPower ? 60 : 120)
    }

    // MARK: - Stage clock

    /// Stage clock in 0...5. Line 0 starts the seasoning; the last line finishes the plated
    /// dinner. Each lyric line advances the recipe proportionally, so the cooking always
    /// progresses with the words rather than a fixed timer.
    private static func stagePosition(_ p: Prepared, at t: Double) -> Double {
        let lines = p.layout.lines
        guard !lines.isEmpty else { return 0 }
        if t < lines[0].start - 0.45 { return 0 }
        let raw = p.layout.line(at: t, lead: 0)
        let idx = min(max(raw, 0), lines.count - 1)
        let line = lines[idx]
        let nextStart: Double = idx + 1 < lines.count
            ? lines[idx + 1].start
            : max(p.lastEnd + 0.45, line.start + 0.8)
        let span = max(nextStart - line.start, 0.8)
        var local = clamp01((t - line.start) / span)
        if idx == lines.count - 1 {
            let endAt = max(line.end, line.lastWordEnd)
            local = clamp01((t - line.start) / max(endAt - line.start, 0.8))
        }
        let progress = (Double(idx) + local) / Double(lines.count)
        return clamp01(progress) * 5.0
    }

    private static func sceneScale(_ p: Prepared, env: StyleEnvironment, availH: Double) -> Double {
        let full = env.surface == .fullScreen
        let fit = min(p.width / 1512, availH / 560, Double(env.maxContentScale))
        return max(0.40, fit * (full ? 1.26 : 1.0) * Double(env.sizeScale))
    }

    // MARK: - Master draw

    @MainActor
    private static func draw(_ ctx: inout GraphicsContext, _ p: Prepared, t: Double, env: StyleEnvironment) {
        let W = p.width, H = p.height
        guard W > 1, H > 1 else { return }
        let u = max(p.unit, 0.5)
        let top = Double(env.topInset)
        let availH = max(H - top, 1)
        let k = sceneScale(p, env: env, availH: availH)
        let pal = p.palette
        let motion = env.reduceMotion ? 0.20 : 1.0
        let energy = min(EffectTiming.energy(p.layout, at: t, decay: 0.42), 1.7)
        let stagePos = stagePosition(p, at: t)
        let counterY = top + availH * 0.635
        let surfaceY = counterY + availH * 0.032
        let captionTop = top + availH * 0.72

        drawKitchen(&ctx, p, t: t, env: env, k: k, top: top, availH: availH,
                    counterY: counterY, captionTop: captionTop, energy: energy, motion: motion)

        let prepW = 1 - smoothstep(0.62, 1.15, stagePos)
        let searW = smoothstep(0.62, 1.12, stagePos) * (1 - smoothstep(1.60, 2.18, stagePos))
        let sliceW = smoothstep(1.62, 2.12, stagePos) * (1 - smoothstep(2.60, 3.15, stagePos))
        let plateW = smoothstep(2.60, 3.12, stagePos)

        if prepW > 0.008 {
            ctx.drawLayer { l in
                l.opacity = prepW
                l.translateBy(x: 0, y: (1 - prepW) * 10 * k)
                drawSeasoning(&l, p: p, t: t, k: k, cx: W * 0.5, surfaceY: surfaceY,
                              energy: energy, motion: motion, q: clamp01(stagePos / 0.9))
            }
        }
        if searW > 0.008 {
            ctx.drawLayer { l in
                l.opacity = searW
                l.translateBy(x: 0, y: (1 - searW) * 9 * k)
                drawSear(&l, p: p, t: t, k: k, cx: W * 0.5, surfaceY: surfaceY,
                         energy: energy, motion: motion,
                         q: clamp01((stagePos - 0.95) / 1.05))
            }
        }
        if sliceW > 0.008 {
            ctx.drawLayer { l in
                l.opacity = sliceW
                l.translateBy(x: 0, y: (1 - sliceW) * 9 * k)
                drawSlice(&l, p: p, t: t, k: k, cx: W * 0.5, surfaceY: surfaceY,
                          energy: energy, motion: motion,
                          q: clamp01((stagePos - 2.0) / 1.0))
            }
        }
        if plateW > 0.008 {
            let q = clamp01((stagePos - 2.85) / 1.40)
            let finalQ = smoothstep(3.95, 4.55, stagePos)
            ctx.drawLayer { l in
                l.opacity = plateW
                l.translateBy(x: 0, y: (1 - plateW) * 10 * k)
                drawPlated(&l, p: p, t: t, env: env, k: k, cx: W * 0.5,
                           surfaceY: surfaceY, energy: energy, motion: motion,
                           q: q, finalQ: finalQ)
            }
        }

        drawStageHUD(&ctx, p: p, env: env, top: top, stagePos: stagePos, t: t, energy: energy)
        drawCaptionBand(&ctx, p: p, t: t, env: env, top: top, availH: availH)
        drawVignette(&ctx, W: W, H: H, top: top)
        _ = (u, captionTop, pal)
    }

    // MARK: - Kitchen backdrop

    private static func drawKitchen(_ ctx: inout GraphicsContext, _ p: Prepared, t: Double,
                                    env: StyleEnvironment, k: Double, top: Double, availH: Double,
                                    counterY: Double, captionTop: Double, energy: Double,
                                    motion: Double) {
        let W = p.width, H = p.height, u = max(p.unit, 0.5)
        let pal = p.palette
        let full = Path(CGRect(x: 0, y: 0, width: W, height: H))

        // Deep kitchen wall.
        ctx.fill(full, with: .linearGradient(
            Gradient(stops: [.init(color: pal.bgTop.color, location: 0),
                             .init(color: pal.bgMid.color, location: 0.46),
                             .init(color: pal.bgBottom.color, location: 1)]),
            startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: W * 0.25, y: H)))

        // Warm album-tinted glow behind the pass.
        let glowC = CGPoint(x: W * 0.5, y: top + availH * 0.34)
        let glowR = max(W, H) * 0.56
        ctx.fill(full, with: .radialGradient(
            Gradient(colors: [pal.hot.alpha(0.15 + 0.05 * min(energy, 1.5)).color,
                              pal.cool.alpha(0.055).color, .clear]),
            center: glowC, startRadius: 0, endRadius: glowR))

        // Subway-tile backsplash with soft grout lines and a few glossy tiles.
        var grout = Path()
        let tileH = max(12, 24 * k)
        let tileW = max(28, 58 * k)
        var row = 0
        var ty = top + tileH * 0.25
        while ty < counterY {
            grout.move(to: CGPoint(x: 0, y: ty))
            grout.addLine(to: CGPoint(x: W, y: ty))
            let offset = row % 2 == 0 ? 0.0 : tileW * 0.5
            var tx = -offset + W.truncatingRemainder(dividingBy: tileW) * 0.0
            let startX = offset.truncatingRemainder(dividingBy: tileW)
            tx = startX
            while tx < W {
                grout.move(to: CGPoint(x: tx, y: ty - tileH))
                grout.addLine(to: CGPoint(x: tx, y: ty - 0.001))
                tx += tileW
            }
            ty += tileH
            row += 1
        }
        ctx.stroke(grout, with: .color(pal.tileLine.alpha(0.30).color), lineWidth: max(0.5, 0.8 * k))
        // Soft tile sheen across the middle rows.
        ctx.fill(Path(CGRect(x: 0, y: top, width: W, height: max(1, counterY - top))),
                 with: .linearGradient(Gradient(colors: [pal.tile.alpha(0.20).color,
                                                           pal.tile.alpha(0.0).color,
                                                           pal.hot.alpha(0.035).color]),
                                       startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: counterY)))
        // A handful of highlight tiles.
        for (i, fx) in [0.08, 0.23, 0.39, 0.62, 0.77, 0.91].enumerated() {
            let tx = W * fx
            let yy = top + tileH * (1.0 + Double(i % 4) * 1.3)
            let rect = CGRect(x: tx, y: yy, width: tileW * 0.92, height: tileH * 0.82)
            ctx.fill(Path(roundedRect: rect, cornerRadius: 2 * k),
                     with: .linearGradient(Gradient(colors: [pal.white.alpha(0.055).color, .clear]),
                                           startPoint: CGPoint(x: rect.minX, y: rect.minY),
                                           endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
        }

        // Hanging utensil rail on the left wall and a copper pan silhouette on the right.
        let railY = top + availH * 0.24
        let railW = W * 0.13
        var rail = Path()
        rail.move(to: CGPoint(x: W * 0.035, y: railY)); rail.addLine(to: CGPoint(x: W * 0.035 + railW, y: railY))
        ctx.stroke(rail, with: .color(pal.steel.alpha(0.30).color), lineWidth: max(1.0, 2.0 * k))
        for i in 0..<4 {
            let hx = W * 0.045 + railW * Double(i) / 3.4
            let utensilLen = (36 + Double((i * 7) % 4) * 10) * k
            var utensil = Path()
            utensil.move(to: CGPoint(x: hx, y: railY))
            utensil.addLine(to: CGPoint(x: hx + Double(i % 2 == 0 ? 1 : -1) * 3 * k, y: railY + utensilLen))
            ctx.stroke(utensil, with: .color(pal.steel.alpha(0.34).color), lineWidth: max(0.9, 1.8 * k))
            let head = CGRect(x: hx - 6 * k, y: railY + utensilLen, width: 12 * k, height: 15 * k)
            ctx.fill(Path(ellipseIn: head), with: .color(pal.steel.alpha(0.28).color))
        }
        let panC = CGPoint(x: W * 0.895, y: top + availH * 0.22)
        ctx.fill(FX.circle(panC, 31 * k), with: .radialGradient(
            Gradient(colors: [pal.hot.alpha(0.34).color, pal.hot.mix(pal.steelDark, 0.55).alpha(0.55).color, pal.steelDark.alpha(0.55).color]),
            center: CGPoint(x: panC.x - 9 * k, y: panC.y - 10 * k), startRadius: 0, endRadius: 34 * k))
        ctx.stroke(FX.circle(panC, 31 * k), with: .color(pal.white.alpha(0.22).color), lineWidth: max(1.0, 1.8 * k))
        ctx.stroke(FX.circle(panC, 22 * k), with: .color(pal.hot.mix(pal.steelDark, 0.45).alpha(0.55).color), lineWidth: max(0.8, 1.2 * k))
        var panHandle = Path()
        panHandle.move(to: CGPoint(x: panC.x + 27 * k, y: panC.y - 7 * k))
        panHandle.addLine(to: CGPoint(x: panC.x + 76 * k, y: panC.y - 26 * k))
        ctx.stroke(panHandle, with: .color(pal.steelDark.mix(pal.steel, 0.35).alpha(0.72).color),
                   style: StrokeStyle(lineWidth: max(2.0, 5.0 * k), lineCap: .round))

        // Pendant lamps at the sides with warm pools of light.
        for (i, fx) in [0.13, 0.87, 0.70].enumerated() {
            let lx = W * fx
            let lampY = top + availH * (i == 2 ? 0.105 : 0.135)
            let cord = Path { p in
                p.move(to: CGPoint(x: lx, y: top))
                p.addLine(to: CGPoint(x: lx, y: lampY - 16 * k))
            }
            ctx.stroke(cord, with: .color(pal.steelDark.mix(pal.white, 0.18).alpha(0.72).color), lineWidth: max(0.8, 1.3 * k))
            let flick = 0.86 + 0.14 * sin(t * (1.1 + 0.25 * Double(i)) + Double(i) * 1.7) * motion
            let shadeW = (i == 2 ? 36.0 : 44.0) * k
            var shade = Path()
            shade.move(to: CGPoint(x: lx - 7 * k, y: lampY - 16 * k))
            shade.addLine(to: CGPoint(x: lx + 7 * k, y: lampY - 16 * k))
            shade.addLine(to: CGPoint(x: lx + shadeW, y: lampY + 8 * k))
            shade.addQuadCurve(to: CGPoint(x: lx - shadeW, y: lampY + 8 * k), control: CGPoint(x: lx, y: lampY + 20 * k))
            shade.closeSubpath()
            ctx.fill(shade, with: .linearGradient(Gradient(colors: [pal.steel.mix(pal.hot, 0.24).color,
                                                                      pal.steelDark.mix(shadowMix(pal), 0.25).color]),
                                                   startPoint: CGPoint(x: lx - shadeW, y: lampY), endPoint: CGPoint(x: lx + shadeW, y: lampY + 12 * k)))
            ctx.stroke(shade, with: .color(pal.white.alpha(0.24).color), lineWidth: max(0.7, 1.1 * k))
            let poolR = (i == 2 ? 90.0 : 115.0) * k
            let poolC = CGPoint(x: lx, y: lampY + 26 * k)
            ctx.fill(FX.circle(poolC, poolR), with: .radialGradient(
                Gradient(colors: [pal.butter.alpha(0.16 * flick).color, pal.hot.alpha(0.05 * flick).color, .clear]),
                center: poolC, startRadius: 0, endRadius: poolR))
            ctx.fill(Path(ellipseIn: CGRect(x: lx - shadeW * 0.62, y: lampY + 6 * k, width: shadeW * 1.24, height: 9 * k)),
                     with: .color(pal.white.mix(pal.butter, 0.55).alpha(0.78 * flick).color))
        }

        // Neon accent strip under the tile line, pulsing with the lyric energy.
        let stripY = counterY - max(6 * k, 3)
        let stripCol = pal.neon
        for (w, a) in [(10.0, 0.10), (4.5, 0.24), (1.6, 0.86)] {
            var strip = Path()
            strip.move(to: CGPoint(x: W * 0.04, y: stripY))
            strip.addLine(to: CGPoint(x: W * 0.96, y: stripY))
            ctx.stroke(strip, with: .color(stripCol.alpha(min(1, a * (0.72 + 0.25 * min(energy, 1.5)))).color),
                       style: StrokeStyle(lineWidth: max(0.7, w * k), lineCap: .round))
        }

        // Counter slab: top plane, front edge and a wet sheen.
        let counterRect = CGRect(x: 0, y: counterY, width: W, height: max(1, H - counterY))
        ctx.fill(Path(counterRect), with: .linearGradient(
            Gradient(stops: [.init(color: pal.counterTop.color, location: 0),
                             .init(color: pal.counterBottom.color, location: 0.55),
                             .init(color: pal.counterBottom.mix(RGBA(0, 0, 0), 0.25).color, location: 1)]),
            startPoint: CGPoint(x: 0, y: counterY), endPoint: CGPoint(x: 0, y: H)))
        // Top surface highlight.
        ctx.fill(Path(CGRect(x: 0, y: counterY, width: W, height: max(2, (H - counterY) * 0.16))),
                 with: .linearGradient(Gradient(colors: [pal.hot.alpha(0.12).color, pal.cream.alpha(0.025).color, .clear]),
                                       startPoint: CGPoint(x: W * 0.5, y: counterY), endPoint: CGPoint(x: W * 0.5, y: counterY + 48 * k)))
        var lip = Path()
        lip.move(to: CGPoint(x: 0, y: counterY))
        lip.addLine(to: CGPoint(x: W, y: counterY))
        ctx.stroke(lip, with: .color(pal.cream.alpha(0.24).color), lineWidth: max(1.0, 2.0 * k))
        // Counter grain / stone strokes.
        var counterGrain = Path()
        for i in 0..<5 {
            let yy = counterY + (H - counterY) * (0.34 + 0.11 * Double(i))
            counterGrain.move(to: CGPoint(x: W * (0.04 + 0.08 * Double(i % 3)), y: yy))
            counterGrain.addQuadCurve(to: CGPoint(x: W * (0.86 + 0.03 * Double(i % 2)), y: yy + 3 * k),
                                      control: CGPoint(x: W * 0.5, y: yy - 5 * k))
        }
        ctx.stroke(counterGrain, with: .color(pal.white.alpha(0.055).color), lineWidth: max(0.6, 1.0 * k))

        // Soft dark scrim behind the caption plate so the lyrics sit on a calm stage.
        ctx.fill(Path(CGRect(x: 0, y: captionTop - 8 * k, width: W, height: max(1, H - captionTop + 8 * k))),
                 with: .linearGradient(Gradient(colors: [.clear, RGBA(0, 0, 0, 0.34).color]),
                                       startPoint: CGPoint(x: 0, y: captionTop - 8 * k), endPoint: CGPoint(x: 0, y: H)))
        _ = u
    }

    private static func shadowMix(_ pal: Palette) -> RGBA {
        pal.bgBottom
    }

    // MARK: - Stage 1: Seasoning

    private static func drawSeasoning(_ ctx: inout GraphicsContext, p: Prepared, t: Double, k: Double,
                                      cx: Double, surfaceY: Double, energy: Double, motion: Double,
                                      q: Double) {
        let pal = p.palette, u = max(p.unit, 0.5)
        let boardW = 430 * k, boardH = 138 * k
        let boardRect = CGRect(x: cx - boardW / 2, y: surfaceY - boardH, width: boardW, height: boardH)
        drawBoard(&ctx, rect: boardRect, k: k, pal: pal, handleLeft: true)

        let steakC = CGPoint(x: boardRect.midX + 10 * k, y: boardRect.midY - 8 * k)
        let sw = 228 * k, sh = 98 * k
        let settle = 0.94 + 0.06 * Ease.outBack(clamp01(q * 2.0))
        let w = sw * settle, h = sh * settle

        // Contact shadow.
        ctx.fill(Path(ellipseIn: CGRect(x: steakC.x - w * 0.58, y: steakC.y + h * 0.28,
                                        width: w * 1.16, height: h * 0.62)),
                 with: .radialGradient(Gradient(colors: [RGBA(0, 0, 0, 0.52).color, .clear]),
                                       center: CGPoint(x: steakC.x, y: steakC.y + h * 0.58),
                                       startRadius: 0, endRadius: w * 0.62))

        // Fat rim then the raw beef.
        let rimPath = steakPath(center: steakC, w: w * 1.07, h: h * 1.13)
        ctx.fill(rimPath, with: .linearGradient(Gradient(colors: [pal.fat.color, pal.fat.mix(pal.meatRaw, 0.28).color]),
                                                startPoint: CGPoint(x: steakC.x - w * 0.5, y: steakC.y - h * 0.5),
                                                endPoint: CGPoint(x: steakC.x + w * 0.5, y: steakC.y + h * 0.5)))
        ctx.stroke(rimPath, with: .color(pal.fat.mix(RGBA(1, 1, 1), 0.25).alpha(0.5).color),
                   lineWidth: max(0.8, 1.3 * k))

        let beef = steakPath(center: steakC, w: w, h: h)
        ctx.fill(beef, with: .linearGradient(
            Gradient(stops: [.init(color: pal.meatRaw.mix(RGBA(1, 1, 1), 0.10).color, location: 0),
                             .init(color: pal.meatRaw.color, location: 0.45),
                             .init(color: pal.meatRawDark.color, location: 1)]),
            startPoint: CGPoint(x: steakC.x - w * 0.22, y: steakC.y - h * 0.5),
            endPoint: CGPoint(x: steakC.x + w * 0.22, y: steakC.y + h * 0.5)))

        // Marbling and a wet sheen, clipped to the meat.
        var meatClip = ctx
        meatClip.clip(to: beef)
        var marbling = Path()
        for i in 0..<5 {
            let f = (Double(i) + 0.5) / 5.0
            let y0 = steakC.y - h * 0.42 + h * 0.84 * f
            marbling.move(to: CGPoint(x: steakC.x - w * 0.52, y: y0 + h * 0.08))
            marbling.addCurve(to: CGPoint(x: steakC.x + w * 0.52, y: y0 - h * 0.06),
                              control1: CGPoint(x: steakC.x - w * 0.18, y: y0 - h * 0.20),
                              control2: CGPoint(x: steakC.x + w * 0.14, y: y0 + h * 0.18))
        }
        meatClip.stroke(marbling, with: .color(pal.fat.alpha(0.42).color),
                        style: StrokeStyle(lineWidth: max(1.0, 2.2 * k), lineCap: .round))
        let sheen = CGPoint(x: steakC.x - w * 0.16, y: steakC.y - h * 0.20)
        meatClip.fill(Path(ellipseIn: CGRect(x: sheen.x - w * 0.22, y: sheen.y - h * 0.16,
                                             width: w * 0.44, height: h * 0.32)),
                      with: .radialGradient(Gradient(colors: [pal.white.alpha(0.24).color, .clear]),
                                            center: sheen, startRadius: 0, endRadius: w * 0.24))

        // Pepper and salt specks settle on the steak as q rises.
        let speckCount = p.reduceMotion ? 10 : 28
        var specksDark = Path(), specksLight = Path()
        for i in 0..<speckCount {
            let (a, b, c) = hash3(i, 17, 3, p.seed)
            guard c < 0.15 + 0.85 * clamp01(q * 1.4) else { continue }
            let pt = CGPoint(x: steakC.x + (a - 0.5) * w * 0.86,
                             y: steakC.y + (b - 0.5) * h * 0.74)
            let r = max(0.55, (0.9 + 1.3 * c) * max(k, 0.7))
            if i % 3 == 0 { specksLight.addEllipse(in: CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)) }
            else { specksDark.addEllipse(in: CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)) }
        }
        meatClip.fill(specksDark, with: .color(pal.meatCrustDark.alpha(0.74).color))
        meatClip.fill(specksLight, with: .color(pal.cream.alpha(0.82).color))

        // Falling salt and cracked pepper from above.
        let fallCount = p.reduceMotion ? 6 : (p.lowPower ? 14 : 30)
        for i in 0..<fallCount {
            let (a, b, c) = hash3(i, 29, 11, p.seed)
            let period = 0.95 + 0.75 * a
            let age = (t * (0.55 + 0.40 * b) + c * period).truncatingRemainder(dividingBy: period)
            let life = age / period
            let px = steakC.x + (a - 0.5) * w * 0.96 + sin(age * 3.0 + c * 9.0) * 5 * k * motion
            let py = steakC.y - h * 1.55 + life * h * 1.65
            let fade = sin(.pi * life) * (0.35 + 0.65 * q)
            guard fade > 0.02 else { continue }
            let r = max(0.7, (1.3 + 1.5 * c) * max(k, 0.6))
            let col = i % 3 == 0 ? pal.cream : pal.meatCrustDark
            ctx.fill(FX.circle(CGPoint(x: px, y: py), r), with: .color(col.alpha(fade * 0.88).color))
        }

        // Butter pat, garlic cloves and a rosemary sprig on the board.
        let butterC = CGPoint(x: boardRect.minX + boardW * 0.215, y: boardRect.midY + 22 * k)
        var butterCtx = ctx
        butterCtx.translateBy(x: butterC.x, y: butterC.y)
        butterCtx.rotate(by: .radians(-0.18))
        let butterRect = CGRect(x: -23 * k, y: -15 * k, width: 46 * k, height: 30 * k)
        butterCtx.fill(Path(roundedRect: butterRect.offsetBy(dx: 0, dy: 4 * k), cornerRadius: 5 * k),
                       with: .color(RGBA(0, 0, 0, 0.28).color))
        butterCtx.fill(Path(roundedRect: butterRect, cornerRadius: 5 * k),
                       with: .linearGradient(Gradient(colors: [pal.butter.mix(pal.white, 0.25).color, pal.butter.mix(pal.hot, 0.20).color]),
                                             startPoint: CGPoint(x: butterRect.minX, y: butterRect.minY),
                                             endPoint: CGPoint(x: butterRect.maxX, y: butterRect.maxY)))
        butterCtx.stroke(Path(roundedRect: butterRect, cornerRadius: 5 * k), with: .color(pal.white.alpha(0.35).color),
                         lineWidth: max(0.7, 1.1 * k))
        drawGarlic(&ctx, at: CGPoint(x: boardRect.minX + boardW * 0.305, y: boardRect.minY + boardH * 0.26),
                   s: 12 * k, rotation: -0.2, pal: pal)
        drawGarlic(&ctx, at: CGPoint(x: boardRect.minX + boardW * 0.255, y: boardRect.minY + boardH * 0.20),
                   s: 10 * k, rotation: 0.35, pal: pal)
        drawRosemary(&ctx, at: CGPoint(x: boardRect.maxX - boardW * 0.17, y: boardRect.minY + boardH * 0.25),
                     s: 50 * k, angle: -0.30 + 0.02 * sin(t * 0.7) * motion, color: pal.asparagus, pal: pal)

        // Tiny sparkle when the seasoning lands.
        if q > 0.1, !p.reduceMotion {
            for i in 0..<5 {
                let (a, b, c) = hash3(i, 41, 5, p.seed)
                let tw = pow(max(0, sin(t * (1.5 + 1.2 * a) + c * 6.283)), 5)
                guard tw > 0.05 else { continue }
                let pt = CGPoint(x: steakC.x + (a - 0.5) * w * 1.05, y: steakC.y + (b - 0.5) * h * 1.0)
                sparkle(&ctx, at: pt, r: (3.0 + 3.0 * c) * k * (0.7 + 0.4 * tw), alpha: 0.55 * tw * q, color: pal.cream)
            }
        }
        _ = (energy, u)
    }

    // MARK: - Stage 2: Sear & flip in the pan

    private static func drawSear(_ ctx: inout GraphicsContext, p: Prepared, t: Double, k: Double,
                                 cx: Double, surfaceY: Double, energy: Double, motion: Double,
                                 q: Double) {
        let pal = p.palette
        let panC = CGPoint(x: cx - 14 * k, y: surfaceY - 88 * k)
        let rx = 186 * k, ry = 104 * k
        let beat = 0.5 + 0.5 * sin(t * 3.0)

        // Burner glow under the pan and stove ring.
        let glowC = CGPoint(x: panC.x, y: panC.y + ry * 0.62)
        let glowR = rx * 1.22
        ctx.fill(Path(ellipseIn: CGRect(x: glowC.x - glowR, y: glowC.y - glowR * 0.42,
                                        width: glowR * 2, height: glowR * 0.84)),
                 with: .radialGradient(Gradient(colors: [pal.flame.alpha(0.34 + 0.16 * min(energy, 1.5) + 0.10 * beat).color,
                                                          pal.hot.alpha(0.10).color, .clear]),
                                       center: glowC, startRadius: 0, endRadius: glowR))
        ctx.stroke(Path(ellipseIn: CGRect(x: panC.x - rx * 1.14, y: panC.y - ry * 0.84,
                                          width: rx * 2.28, height: ry * 1.92)),
                   with: .color(pal.flame.alpha(0.20 + 0.14 * beat + 0.10 * min(energy, 1.5)).color),
                   style: StrokeStyle(lineWidth: max(1.2, 2.6 * k), dash: [6 * k, 9 * k], dashPhase: t * 18 * motion))

        // Pan handle, extending right.
        let handleStart = CGPoint(x: panC.x + rx * 0.86, y: panC.y - 10 * k)
        let handleEnd = CGPoint(x: panC.x + rx + 138 * k, y: panC.y - 30 * k)
        var handle = Path()
        handle.move(to: handleStart)
        handle.addLine(to: handleEnd)
        ctx.stroke(handle, with: .color(RGBA(0, 0, 0, 0.34).color),
                   style: StrokeStyle(lineWidth: 30 * k, lineCap: .round))
        ctx.stroke(handle, with: .linearGradient(
            Gradient(colors: [pal.ironLight.color, pal.iron.color, pal.steelDark.color]),
            startPoint: handleStart, endPoint: handleEnd),
            style: StrokeStyle(lineWidth: 26 * k, lineCap: .round))
        ctx.stroke(handle, with: .color(pal.steel.alpha(0.38).color),
                   style: StrokeStyle(lineWidth: max(0.8, 1.6 * k), lineCap: .round))
        let holeP = CGPoint(x: handleEnd.x - 16 * k, y: handleEnd.y + 2 * k)
        ctx.fill(FX.circle(holeP, 6 * k), with: .color(pal.bgBottom.alpha(0.92).color))
        ctx.stroke(FX.circle(holeP, 6 * k), with: .color(pal.steel.alpha(0.45).color), lineWidth: max(0.7, 1.2 * k))

        // Pan contact shadow and cast-iron body.
        ctx.fill(Path(ellipseIn: CGRect(x: panC.x - rx * 1.04, y: panC.y - ry * 0.72,
                                        width: rx * 2.08, height: ry * 1.92)),
                 with: .color(RGBA(0, 0, 0, 0.44).color))
        let panOuter = Path(ellipseIn: CGRect(x: panC.x - rx, y: panC.y - ry, width: rx * 2, height: ry * 2))
        ctx.fill(panOuter, with: .linearGradient(
            Gradient(stops: [.init(color: pal.ironLight.mix(pal.steel, 0.32).color, location: 0),
                             .init(color: pal.iron.color, location: 0.42),
                             .init(color: pal.iron.mix(RGBA(0, 0, 0), 0.30).color, location: 1)]),
            startPoint: CGPoint(x: panC.x, y: panC.y - ry), endPoint: CGPoint(x: panC.x, y: panC.y + ry)))
        ctx.stroke(panOuter, with: .linearGradient(
            Gradient(colors: [pal.steel.mix(pal.white, 0.25).alpha(0.60).color, pal.steelDark.alpha(0.15).color]),
            startPoint: CGPoint(x: panC.x - rx, y: panC.y - ry), endPoint: CGPoint(x: panC.x + rx, y: panC.y + ry)),
            lineWidth: max(1.1, 2.2 * k))
        let panFloor = Path(ellipseIn: CGRect(x: panC.x - rx * 0.86, y: panC.y - ry * 0.82,
                                              width: rx * 1.72, height: ry * 1.64))
        ctx.fill(panFloor, with: .linearGradient(
            Gradient(colors: [pal.iron.mix(pal.steelDark, 0.35).color, pal.iron.mix(RGBA(0, 0, 0), 0.22).color]),
            startPoint: CGPoint(x: panC.x, y: panC.y - ry * 0.8), endPoint: CGPoint(x: panC.x, y: panC.y + ry * 0.8)))
        ctx.stroke(panFloor, with: .color(pal.steel.alpha(0.20).color), lineWidth: max(0.8, 1.4 * k))

        // Butter / pan jus pool with lazy bubbles.
        let poolRect = CGRect(x: panC.x - rx * 0.64, y: panC.y - ry * 0.22,
                              width: rx * 1.28, height: ry * 0.74)
        ctx.fill(Path(ellipseIn: poolRect), with: .radialGradient(
            Gradient(colors: [pal.butter.alpha(0.62 + 0.08 * beat).color, pal.hot.alpha(0.34).color, pal.sauce.alpha(0.34).color, .clear]),
            center: CGPoint(x: panC.x, y: panC.y + ry * 0.12), startRadius: 0, endRadius: rx * 0.68))
        for i in 0..<7 {
            let (a, b, c) = hash3(i, 7, 23, p.seed)
            let rawPhase = t * (0.45 + 0.55 * c) + a
            let phase = rawPhase - floor(rawPhase)
            let pop = pow(max(0, sin(phase * .pi)), 2.0)
            let bp = CGPoint(x: panC.x + (a - 0.5) * rx * 1.05, y: panC.y + ry * 0.06 + (b - 0.5) * ry * 0.42)
            let r = (1.4 + 3.4 * b) * k * (0.45 + 0.75 * pop)
            ctx.fill(FX.circle(bp, r), with: .color(pal.butter.mix(pal.white, 0.28).alpha(0.45 + 0.45 * pop).color))
            ctx.stroke(FX.circle(bp, r), with: .color(pal.white.alpha(0.30 * pop).color), lineWidth: max(0.5, 0.8 * k))
        }

        // Steak and its smooth mid-stage flip.
        let flipP = clamp01((q - 0.40) / 0.24)
        let flipE = Ease.inOutCubic(flipP)
        let air = sin(flipE * .pi)
        let steakW = 158 * k, steakH = 84 * k
        let steakC = CGPoint(x: panC.x, y: panC.y - 4 * k - air * 118 * k)
        let sear = clamp01(0.10 + 0.90 * smoothstep(0.04, 0.62, q))
        let topCol = pal.meatRaw.mix(pal.meatCrust, sear)
        let edgeCol = pal.meatRawDark.mix(pal.meatCrustDark, sear)

        // Flip motion trail.
        if air > 0.02 || (flipP > 0 && flipP < 1) {
            var trail = Path()
            trail.move(to: CGPoint(x: panC.x - steakW * 0.28, y: panC.y - 2 * k))
            trail.addQuadCurve(to: CGPoint(x: panC.x + steakW * 0.20, y: panC.y - 2 * k),
                               control: CGPoint(x: panC.x, y: panC.y - air * 140 * k - 18 * k))
            ctx.stroke(trail, with: .linearGradient(Gradient(colors: [pal.hot.alpha(0).color, pal.hot.mix(pal.white, 0.35).alpha(0.46 * air + 0.12).color, pal.hot.alpha(0).color]),
                                                    startPoint: CGPoint(x: panC.x - steakW * 0.3, y: panC.y), endPoint: CGPoint(x: panC.x + steakW * 0.24, y: panC.y - 30 * k)),
                       style: StrokeStyle(lineWidth: max(1.2, 2.8 * k), lineCap: .round, dash: [8 * k, 7 * k], dashPhase: -t * 40 * motion))
        }

        // Steak shadow inside the pan (fades as it leaves the surface).
        let shadowScale = 1 - 0.42 * air
        ctx.fill(Path(ellipseIn: CGRect(x: panC.x - steakW * 0.56 * shadowScale,
                                        y: panC.y + steakH * 0.08,
                                        width: steakW * 1.12 * shadowScale,
                                        height: steakH * 0.76)),
                 with: .radialGradient(Gradient(colors: [RGBA(0, 0, 0, 0.48 * (1 - 0.45 * air)).color, .clear]),
                                       center: CGPoint(x: panC.x, y: panC.y + steakH * 0.42),
                                       startRadius: 0, endRadius: steakW * 0.58))

        var steakCtx = ctx
        steakCtx.translateBy(x: steakC.x, y: steakC.y)
        steakCtx.rotate(by: .radians(flipE * .pi * 0.92))
        let rim = steakPath(center: .zero, w: steakW * 1.07, h: steakH * 1.14)
        steakCtx.fill(rim, with: .linearGradient(Gradient(colors: [pal.fat.mix(topCol, 0.35).color, pal.fat.mix(edgeCol, 0.25).color]),
                                                 startPoint: CGPoint(x: -steakW * 0.5, y: -steakH * 0.5),
                                                 endPoint: CGPoint(x: steakW * 0.5, y: steakH * 0.5)))
        let body = steakPath(center: .zero, w: steakW, h: steakH)
        steakCtx.fill(body, with: .linearGradient(
            Gradient(stops: [.init(color: topCol.mix(pal.hot, 0.14).color, location: 0),
                             .init(color: topCol.color, location: 0.50),
                             .init(color: edgeCol.color, location: 1)]),
            startPoint: CGPoint(x: -steakW * 0.25, y: -steakH * 0.55),
            endPoint: CGPoint(x: steakW * 0.20, y: steakH * 0.55)))
        var clip = steakCtx
        clip.clip(to: body)
        // Sear marks grow in as the crust forms.
        if sear > 0.06 {
            var marks = Path()
            for i in 0..<4 {
                let x0 = -steakW * 0.34 + Double(i) * steakW * 0.20
                marks.move(to: CGPoint(x: x0, y: -steakH * 0.52))
                marks.addLine(to: CGPoint(x: x0 + steakW * 0.16, y: steakH * 0.52))
            }
            clip.stroke(marks, with: .color(pal.meatCrustDark.alpha(0.68 * sear).color),
                        style: StrokeStyle(lineWidth: max(1.4, 5.0 * k), lineCap: .round))
            // Glistening butter baste on the seared surface.
            clip.stroke(marks, with: .color(pal.butter.alpha(0.22 * sear).color),
                        style: StrokeStyle(lineWidth: max(0.6, 1.4 * k), lineCap: .round))
        }
        let gloss = CGPoint(x: -steakW * 0.12, y: -steakH * 0.20)
        clip.fill(Path(ellipseIn: CGRect(x: gloss.x - steakW * 0.25, y: gloss.y - steakH * 0.16,
                                         width: steakW * 0.5, height: steakH * 0.32)),
                  with: .radialGradient(Gradient(colors: [pal.white.alpha(0.20 + 0.16 * sear).color, .clear]),
                                        center: gloss, startRadius: 0, endRadius: steakW * 0.28))
        steakCtx.stroke(body, with: .color(pal.meatCrustDark.alpha(0.55).color),
                        style: StrokeStyle(lineWidth: max(0.9, 1.6 * k), lineJoin: .round))

        // Rosemary and garlic in the pan, nudged around the rim.
        drawRosemary(&ctx, at: CGPoint(x: panC.x - rx * 0.42, y: panC.y - ry * 0.26),
                     s: 34 * k, angle: 0.75, color: pal.asparagus, pal: pal)
        drawGarlic(&ctx, at: CGPoint(x: panC.x + rx * 0.40, y: panC.y + ry * 0.20),
                   s: 10 * k, rotation: 0.5, pal: pal)

        // Butter-baste spoon sweeping in at the end of the sear.
        let baste = smoothstep(0.55, 0.68, q) * (1 - smoothstep(0.90, 1.0, q))
        if baste > 0.01 {
            let spoonBase = CGPoint(x: panC.x + rx * 0.58 + sin(t * 2.1) * 8 * k * motion,
                                    y: panC.y - ry * 0.78 - cos(t * 2.1) * 5 * k * motion)
            var stream = Path()
            stream.move(to: spoonBase)
            stream.addQuadCurve(to: CGPoint(x: panC.x + steakW * 0.10, y: panC.y + 4 * k),
                                control: CGPoint(x: spoonBase.x - 22 * k, y: spoonBase.y - 18 * k))
            ctx.stroke(stream, with: .linearGradient(Gradient(colors: [pal.butter.mix(pal.white, 0.25).alpha(0.78 * baste).color, pal.butter.alpha(0.40 * baste).color, .clear]),
                                                     startPoint: spoonBase, endPoint: CGPoint(x: panC.x, y: panC.y + 6 * k)),
                       style: StrokeStyle(lineWidth: max(1.8, 5.0 * k * baste), lineCap: .round))
            var spoonCtx = ctx
            spoonCtx.translateBy(x: spoonBase.x, y: spoonBase.y)
            spoonCtx.rotate(by: .radians(-0.72 + 0.12 * sin(t * 2.1) * motion))
            var handle = Path()
            handle.move(to: CGPoint(x: 0, y: 0))
            handle.addLine(to: CGPoint(x: 66 * k, y: -30 * k))
            spoonCtx.stroke(handle, with: .color(pal.steel.mix(pal.white, 0.18).alpha(0.88 * baste).color),
                            style: StrokeStyle(lineWidth: max(2.0, 5.2 * k), lineCap: .round))
            let bowl = Path(ellipseIn: CGRect(x: -15 * k, y: -11 * k, width: 30 * k, height: 22 * k))
            spoonCtx.fill(bowl, with: .linearGradient(Gradient(colors: [pal.steel.mix(pal.white, 0.32).alpha(0.92 * baste).color, pal.steelDark.alpha(0.92 * baste).color]),
                                                      startPoint: CGPoint(x: -15 * k, y: -11 * k), endPoint: CGPoint(x: 15 * k, y: 11 * k)))
            spoonCtx.fill(Path(ellipseIn: CGRect(x: -11 * k, y: -7 * k, width: 22 * k, height: 13 * k)),
                          with: .color(pal.butter.alpha(0.68 * baste).color))
            spoonCtx.stroke(bowl, with: .color(pal.white.alpha(0.38 * baste).color), lineWidth: max(0.7, 1.2 * k))
        }

        // Small flames licking around the pan edge.
        let flameCount = p.reduceMotion ? 4 : (p.lowPower ? 6 : 10)
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            for i in 0..<flameCount {
                let (a, b, c) = hash3(i, 61, 13, p.seed)
                let ang = Double.pi * 0.18 + a * Double.pi * 0.90     // around the lower rim
                let fx = panC.x + cos(ang) * rx * 0.98
                let fy = panC.y + sin(ang) * ry * 0.88 + 6 * k
                let flick = 0.78 + 0.22 * sin(t * (5.0 + 3.0 * b) + c * 6.283) * motion
                let fh = (20 + 24 * b) * k * (0.72 + 0.56 * energy) * flick
                let fw = (12 + 10 * c) * k
                let sway = sin(t * (3.5 + 2.5 * a) + c * 5) * 7 * k * motion
                let outer = flameTonguePath(base: CGPoint(x: fx, y: fy), width: fw, height: fh, sway: sway)
                l.fill(outer, with: .linearGradient(
                    Gradient(colors: [pal.hot.alpha(0.78).color, pal.flame.alpha(0.68).color, pal.flame.alpha(0.0).color]),
                    startPoint: CGPoint(x: fx, y: fy), endPoint: CGPoint(x: fx + sway, y: fy - fh)))
                let inner = flameTonguePath(base: CGPoint(x: fx, y: fy - 1 * k), width: fw * 0.52, height: fh * 0.66, sway: sway * 0.62)
                l.fill(inner, with: .linearGradient(
                    Gradient(colors: [pal.white.alpha(0.85).color, pal.butter.alpha(0.55).color, pal.butter.alpha(0).color]),
                    startPoint: CGPoint(x: fx, y: fy), endPoint: CGPoint(x: fx + sway * 0.6, y: fy - fh * 0.7)))
            }
        }

        // Rising sizzle sparks and steam.
        let sparkCount = p.reduceMotion ? 6 : (p.lowPower ? 14 : 28)
        var hotSparks = Path(), warmSparks = Path()
        for i in 0..<sparkCount {
            let (a, b, c) = hash3(i, 71, 19, p.seed)
            let period = 0.75 + 0.75 * a
            let age = (t * (0.65 + 0.45 * b) + c * period).truncatingRemainder(dividingBy: period)
            let life = age / period
            let px = panC.x + (a - 0.5) * rx * 1.55 + sin(age * 4.0 + c * 8.0) * 8 * k * motion
            let py = panC.y + ry * 0.24 - life * (ry * 1.55 + 36 * k)
            let fade = sin(.pi * life) * (0.55 + 0.35 * b)
            guard fade > 0.02 else { continue }
            let r = (1.0 + 1.8 * c) * max(k, 0.6) * (0.6 + 0.4 * fade)
            let pt = CGPoint(x: px, y: py)
            if i % 3 == 0 { warmSparks.addEllipse(in: CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)) }
            else { hotSparks.addEllipse(in: CGRect(x: pt.x - r * 0.8, y: pt.y - r * 0.8, width: r * 1.6, height: r * 1.6)) }
        }
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            l.fill(hotSparks, with: .color(pal.butter.mix(pal.white, 0.35).alpha(0.70).color))
            l.fill(warmSparks, with: .color(pal.hot.alpha(0.55).color))
        }
        drawSteam(&ctx, x: panC.x - rx * 0.12, baseY: panC.y - ry * 0.72,
                  height: 102 * k, width: 74 * k, t: t, motion: motion,
                  color: pal.cream, alpha: 0.18 + 0.07 * min(energy, 1.5), phase: 0.4)
        drawSteam(&ctx, x: panC.x + rx * 0.20, baseY: panC.y - ry * 0.66,
                  height: 84 * k, width: 56 * k, t: t, motion: motion,
                  color: pal.cream, alpha: 0.13 + 0.05 * min(energy, 1.5), phase: 2.1)

        // Flip glint pops on the steak when it lands.
        if flipP > 0.92 {
            sparkle(&ctx, at: CGPoint(x: panC.x + steakW * 0.18, y: panC.y - steakH * 0.45),
                    r: 9 * k, alpha: 0.55 * sin(clamp01((flipP - 0.92) / 0.08) * .pi), color: pal.white)
        }
    }

    // MARK: - Stage 3: Slicing

    private static func drawSlice(_ ctx: inout GraphicsContext, p: Prepared, t: Double, k: Double,
                                  cx: Double, surfaceY: Double, energy: Double, motion: Double,
                                  q: Double) {
        let pal = p.palette
        let boardW = 486 * k, boardH = 138 * k
        let boardRect = CGRect(x: cx - boardW / 2, y: surfaceY - boardH, width: boardW, height: boardH)
        drawBoard(&ctx, rect: boardRect, k: k, pal: pal, handleLeft: true)

        let n = 5
        let sliceW = 48 * k, sliceH = 102 * k, gap = 7 * k
        let centerY = boardRect.midY - 8 * k
        let cutProgress = clamp01(q / 0.82)
        let knifeFront = cutProgress * Double(n)

        // Soft shadow beneath the steak.
        ctx.fill(Path(ellipseIn: CGRect(x: cx - 145 * k, y: centerY + sliceH * 0.22,
                                        width: 290 * k, height: sliceH * 0.68)),
                 with: .radialGradient(Gradient(colors: [RGBA(0, 0, 0, 0.46).color, .clear]),
                                       center: CGPoint(x: cx, y: centerY + sliceH * 0.62),
                                       startRadius: 0, endRadius: 160 * k))

        for i in 0..<n {
            let idxOff = Double(i) - Double(n - 1) / 2
            let cutAt = Double(i) + 0.72
            let sliceCut = smoothstep(cutAt - 0.32, cutAt + 0.24, knifeFront)
            let sx = cx + idxOff * (sliceW + gap) + idxOff * sliceCut * 10 * k
            let sy = centerY - abs(idxOff) * sliceCut * 3 * k
            let angle = idxOff * 0.070 * sliceCut
            var l = ctx
            l.translateBy(x: sx, y: sy)
            l.rotate(by: .radians(angle))
            let rect = CGRect(x: -sliceW / 2, y: -sliceH / 2, width: sliceW, height: sliceH)
            let shape = Path(roundedRect: rect, cornerRadius: sliceW * 0.24, style: .continuous)

            // Crust body.
            l.fill(shape, with: .linearGradient(
                Gradient(stops: [.init(color: pal.meatCrust.mix(pal.hot, 0.10).color, location: 0),
                                 .init(color: pal.meatCrust.color, location: 0.48),
                                 .init(color: pal.meatCrustDark.color, location: 1)]),
                startPoint: CGPoint(x: -sliceW / 2, y: -sliceH / 2),
                endPoint: CGPoint(x: sliceW / 2, y: sliceH / 2)))
            l.stroke(shape, with: .color(pal.fat.mix(pal.meatCrust, 0.20).alpha(0.72).color),
                     lineWidth: max(1.0, 2.2 * k))

            var clip = l
            clip.clip(to: shape)
            // Sear stripes across the top crust.
            var marks = Path()
            for m in 0..<3 {
                let yy = -sliceH * 0.28 + Double(m) * sliceH * 0.16
                marks.move(to: CGPoint(x: -sliceW * 0.52, y: yy + sliceW * 0.18))
                marks.addLine(to: CGPoint(x: sliceW * 0.52, y: yy - sliceW * 0.16))
            }
            clip.stroke(marks, with: .color(pal.meatCrustDark.alpha(0.54).color),
                        style: StrokeStyle(lineWidth: max(1.0, 2.6 * k), lineCap: .round))

            if sliceCut > 0.02 {
                // The cut face: rosy interior with a thin crust edge, revealed as the knife passes.
                let innerRect = rect.insetBy(dx: sliceW * 0.16, dy: sliceH * 0.17)
                let inner = Path(roundedRect: innerRect, cornerRadius: sliceW * 0.20, style: .continuous)
                clip.fill(inner, with: .linearGradient(
                    Gradient(stops: [.init(color: pal.meatPink.mix(pal.hot, 0.08).alpha(sliceCut).color, location: 0),
                                     .init(color: pal.meatRaw.mix(pal.meatPink, 0.35).alpha(sliceCut).color, location: 0.55),
                                     .init(color: pal.meatPink.mix(pal.meatCrust, 0.25).alpha(sliceCut).color, location: 1)]),
                    startPoint: CGPoint(x: 0, y: innerRect.minY),
                    endPoint: CGPoint(x: 0, y: innerRect.maxY)))
                clip.stroke(inner, with: .color(pal.meatCrustDark.alpha(0.58 * sliceCut).color),
                            lineWidth: max(0.8, 1.5 * k))
                // Fine marbling and a moist glint inside the cut face.
                var grain = Path()
                for g in 0..<3 {
                    let yy = innerRect.minY + innerRect.height * (0.28 + 0.20 * Double(g))
                    grain.move(to: CGPoint(x: innerRect.minX + innerRect.width * 0.16, y: yy + 3 * k))
                    grain.addQuadCurve(to: CGPoint(x: innerRect.maxX - innerRect.width * 0.14, y: yy - 2 * k),
                                       control: CGPoint(x: innerRect.midX, y: yy - 5 * k))
                }
                clip.stroke(grain, with: .color(pal.fat.alpha(0.42 * sliceCut).color),
                            style: StrokeStyle(lineWidth: max(0.7, 1.2 * k), lineCap: .round))
                var glint = Path()
                glint.move(to: CGPoint(x: innerRect.minX + innerRect.width * 0.22, y: innerRect.minY + innerRect.height * 0.20))
                glint.addQuadCurve(to: CGPoint(x: innerRect.minX + innerRect.width * 0.30, y: innerRect.minY + innerRect.height * 0.44),
                                   control: CGPoint(x: innerRect.minX + innerRect.width * 0.20, y: innerRect.minY + innerRect.height * 0.32))
                clip.stroke(glint, with: .color(pal.white.alpha(0.34 * sliceCut).color),
                            style: StrokeStyle(lineWidth: max(0.8, 1.8 * k), lineCap: .round))
            } else {
                // Uncut top: glossy seared crust.
                clip.fill(Path(ellipseIn: CGRect(x: -sliceW * 0.30, y: -sliceH * 0.36, width: sliceW * 0.60, height: sliceH * 0.24)),
                          with: .radialGradient(Gradient(colors: [pal.white.alpha(0.14).color, .clear]),
                                                center: CGPoint(x: 0, y: -sliceH * 0.24), startRadius: 0, endRadius: sliceW * 0.4))
            }
        }

        // Chef's knife sweeping left to right across the steak.
        if q < 0.96 {
            let kf = min(Double(n) - 0.0001, max(0, knifeFront))
            let ti = min(n - 1, Int(floor(kf)))
            let local = clamp01(kf - Double(ti))
            let sliceX = cx + (Double(ti) - Double(n - 1) / 2) * (sliceW + gap)
            let lift = smoothstep(0.86, 0.96, q) * 74 * k
            let plunge = sin(local * .pi) * 12 * k
            let drawSide = local < 0.5 ? -1.0 : 1.0
            let knifeX = sliceX + drawSide * sliceW * (1.0 - abs(local - 0.5) * 2.0) * 0.75
            let knifeY = centerY - sliceH * 0.40 - lift + plunge
            let knifeAlpha = smoothstep(0.0, 0.05, q) * (1 - smoothstep(0.90, 0.96, q))
            var kl = ctx
            kl.opacity = knifeAlpha
            kl.translateBy(x: knifeX + 8 * k, y: knifeY)
            kl.rotate(by: .radians(-0.24 + 0.12 * sin(local * .pi) * drawSide))

            // Wide chef's blade.
            var blade = Path()
            blade.move(to: CGPoint(x: -34 * k, y: -104 * k))
            blade.addLine(to: CGPoint(x: 22 * k, y: -98 * k))
            blade.addCurve(to: CGPoint(x: 10 * k, y: 56 * k),
                           control1: CGPoint(x: 27 * k, y: -26 * k), control2: CGPoint(x: 24 * k, y: 28 * k))
            blade.addQuadCurve(to: CGPoint(x: -32 * k, y: 44 * k), control: CGPoint(x: -2 * k, y: 55 * k))
            blade.closeSubpath()
            kl.fill(blade, with: .linearGradient(
                Gradient(colors: [pal.steel.mix(pal.white, 0.32).color, pal.steel.color,
                                  pal.steelDark.mix(pal.steel, 0.35).color]),
                startPoint: CGPoint(x: -34 * k, y: -104 * k), endPoint: CGPoint(x: 22 * k, y: 56 * k)))
            kl.stroke(blade, with: .color(pal.white.alpha(0.55).color), lineWidth: max(0.8, 1.4 * k))
            // Bright cutting edge.
            var edge = Path()
            edge.move(to: CGPoint(x: -32 * k, y: 43 * k))
            edge.addQuadCurve(to: CGPoint(x: 9 * k, y: 55 * k), control: CGPoint(x: -10 * k, y: 55 * k))
            edge.addLine(to: CGPoint(x: 21 * k, y: -40 * k))
            kl.stroke(edge, with: .color(pal.white.alpha(0.80).color), style: StrokeStyle(lineWidth: max(0.9, 1.8 * k), lineCap: .round))
            // Bolster and wooden handle.
            kl.fill(Path(roundedRect: CGRect(x: -25 * k, y: -124 * k, width: 48 * k, height: 18 * k), cornerRadius: 4 * k),
                    with: .color(pal.steelDark.mix(pal.steel, 0.45).color))
            let handleRect = CGRect(x: -23 * k, y: -186 * k, width: 44 * k, height: 68 * k)
            kl.fill(Path(roundedRect: handleRect, cornerRadius: 13 * k, style: .continuous),
                    with: .linearGradient(Gradient(colors: [pal.woodTop.mix(pal.steelDark, 0.28).color, pal.woodEdge.color]),
                                          startPoint: CGPoint(x: handleRect.minX, y: handleRect.minY),
                                          endPoint: CGPoint(x: handleRect.maxX, y: handleRect.maxY)))
            kl.stroke(Path(roundedRect: handleRect, cornerRadius: 13 * k, style: .continuous),
                      with: .color(pal.cream.alpha(0.28).color), lineWidth: max(0.7, 1.1 * k))
            for rv in 0..<3 {
                let ry = handleRect.minY + 15 * k + Double(rv) * 16 * k
                kl.fill(FX.circle(CGPoint(x: -1 * k, y: ry), 3.2 * k), with: .color(pal.steel.mix(pal.white, 0.32).color))
            }
            // A quick glint running down the blade.
            let rawGlint = t * 1.6
            let glintP = rawGlint - floor(rawGlint)
            if glintP < 0.55 {
                var gl = Path()
                let gx = -22 * k + 38 * k * glintP / 0.55
                gl.move(to: CGPoint(x: gx, y: -82 * k))
                gl.addLine(to: CGPoint(x: gx + 9 * k, y: 28 * k))
                kl.stroke(gl, with: .color(pal.white.alpha(0.30 * sin(glintP / 0.55 * .pi)).color),
                          style: StrokeStyle(lineWidth: max(0.8, 2.0 * k), lineCap: .round))
            }
        }

        // A few pepper crumbs and a small sparkle on the fresh cut.
        var crumbs = Path()
        for i in 0..<14 {
            let (a, b, c) = hash3(i, 17, 37, p.seed)
            let pt = CGPoint(x: cx + (a - 0.5) * 310 * k, y: centerY + sliceH * 0.42 + b * 18 * k)
            let r = (1.0 + 1.2 * c) * max(k, 0.6)
            crumbs.addEllipse(in: CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2))
        }
        ctx.fill(crumbs, with: .color(pal.meatCrustDark.alpha(0.62).color))
        if q > 0.1, q < 0.92, !p.reduceMotion {
            let tw = pow(max(0, sin(t * 5.0)), 4)
            if tw > 0.05 {
                sparkle(&ctx, at: CGPoint(x: cx + 26 * k, y: centerY - sliceH * 0.35),
                        r: 6.5 * k, alpha: 0.5 * tw, color: pal.white)
            }
        }
        _ = (energy, motion)
    }

    // MARK: - Stages 4 & 5: Plating to full steak dinner

    private static func drawPlated(_ ctx: inout GraphicsContext, p: Prepared, t: Double,
                                   env: StyleEnvironment, k: Double, cx: Double, surfaceY: Double,
                                   energy: Double, motion: Double, q: Double, finalQ: Double) {
        let pal = p.palette
        let W = p.width
        let plateC = CGPoint(x: cx, y: surfaceY - 86 * k)
        let rx = 190 * k, ry = 98 * k

        // Plate shadow and foot.
        ctx.fill(Path(ellipseIn: CGRect(x: plateC.x - rx * 1.08, y: plateC.y + ry * 0.28,
                                        width: rx * 2.16, height: ry * 1.02)),
                 with: .radialGradient(Gradient(colors: [RGBA(0, 0, 0, 0.50).color, .clear]),
                                       center: CGPoint(x: plateC.x, y: plateC.y + ry * 0.72),
                                       startRadius: 0, endRadius: rx * 1.12))
        let plateRect = CGRect(x: plateC.x - rx, y: plateC.y - ry, width: rx * 2, height: ry * 2)
        ctx.fill(Path(ellipseIn: plateRect.offsetBy(dx: 0, dy: 7 * k)),
                 with: .color(pal.steelDark.mix(pal.cream, 0.35).alpha(0.65).color))
        let platePath = Path(ellipseIn: plateRect)
        ctx.fill(platePath, with: .linearGradient(
            Gradient(stops: [.init(color: pal.cream.mix(pal.white, 0.42).color, location: 0),
                             .init(color: pal.cream.mix(pal.cool, 0.09).color, location: 0.50),
                             .init(color: pal.steel.mix(pal.cream, 0.58).color, location: 1)]),
            startPoint: CGPoint(x: plateC.x - rx, y: plateC.y - ry),
            endPoint: CGPoint(x: plateC.x + rx, y: plateC.y + ry)))
        ctx.stroke(platePath, with: .linearGradient(
            Gradient(colors: [pal.white.alpha(0.72).color, pal.steel.alpha(0.22).color]),
            startPoint: CGPoint(x: plateC.x - rx, y: plateC.y - ry),
            endPoint: CGPoint(x: plateC.x + rx, y: plateC.y + ry)),
            lineWidth: max(1.0, 2.0 * k))
        // Accent rim line.
        let rimInset = plateRect.insetBy(dx: 9 * k, dy: 7 * k)
        ctx.stroke(Path(ellipseIn: rimInset), with: .color(pal.neon.alpha(0.34).color),
                   style: StrokeStyle(lineWidth: max(0.8, 1.4 * k), dash: [18 * k, 8 * k], dashPhase: t * 6 * motion))
        // Inner well.
        let wellRect = plateRect.insetBy(dx: rx * 0.17, dy: ry * 0.19)
        let well = Path(ellipseIn: wellRect)
        ctx.fill(well, with: .linearGradient(
            Gradient(colors: [pal.cream.mix(pal.steel, 0.16).alpha(0.78).color,
                              pal.cream.mix(pal.white, 0.30).color]),
            startPoint: CGPoint(x: plateC.x, y: wellRect.minY),
            endPoint: CGPoint(x: plateC.x, y: wellRect.maxY)))
        ctx.stroke(well, with: .color(pal.steel.mix(pal.cool, 0.18).alpha(0.36).color),
                   lineWidth: max(0.7, 1.2 * k))

        // Sauce swoosh drawn across the plate.
        let sauceQ = smoothstep(0.02, 0.38, q)
        if sauceQ > 0.01 {
            var swoosh = Path()
            swoosh.move(to: CGPoint(x: plateC.x - rx * 0.58, y: plateC.y + ry * 0.22))
            swoosh.addCurve(to: CGPoint(x: plateC.x + rx * 0.56, y: plateC.y + ry * 0.12),
                            control1: CGPoint(x: plateC.x - rx * 0.22, y: plateC.y + ry * 0.66),
                            control2: CGPoint(x: plateC.x + rx * 0.22, y: plateC.y - ry * 0.38))
            let trimmed = swoosh.trimmedPath(from: 0, to: sauceQ)
            var sctx = ctx
            sctx.clip(to: well)
            sctx.stroke(trimmed, with: .color(pal.sauce.alpha(0.88).color),
                        style: StrokeStyle(lineWidth: max(2.0, 10 * k), lineCap: .round))
            sctx.stroke(trimmed, with: .color(pal.hot.alpha(0.28).color),
                        style: StrokeStyle(lineWidth: max(0.8, 2.2 * k), lineCap: .round))
            sctx.stroke(trimmed, with: .color(pal.hot.mix(pal.white, 0.35).alpha(0.30).color),
                        style: StrokeStyle(lineWidth: max(0.6, 1.2 * k), lineCap: .round, dash: [10 * k, 14 * k], dashPhase: -8 * k))
            _ = env
        }

        // Sides settle in as the plate comes together.
        let sidesQ = clamp01(smoothstep(0.22, 0.68, q))
        if sidesQ > 0.01 {
            let pop = Ease.outBack(sidesQ)
            // Asparagus fan on the left.
            drawAsparagus(&ctx, at: CGPoint(x: plateC.x - rx * 0.52, y: plateC.y - ry * 0.04),
                          s: 0.92 * k * (0.55 + 0.45 * pop), rotation: -0.18 * pop,
                          alpha: clamp01(sidesQ * 1.4), t: t, pal: pal)
            // Potato puree quenelle at the upper right.
            drawPotato(&ctx, at: CGPoint(x: plateC.x + rx * 0.38, y: plateC.y - ry * 0.34),
                       s: k * (0.5 + 0.5 * pop), rotation: 0.25, alpha: clamp01(sidesQ * 1.4), pal: pal)
            // Cherry tomatoes at the lower right.
            drawTomato(&ctx, at: CGPoint(x: plateC.x + rx * 0.52, y: plateC.y + ry * 0.26),
                       s: k * (0.55 + 0.45 * pop), alpha: clamp01(sidesQ * 1.4), pal: pal)
            drawTomato(&ctx, at: CGPoint(x: plateC.x + rx * 0.40, y: plateC.y + ry * 0.42),
                       s: k * 0.86 * (0.55 + 0.45 * pop), alpha: clamp01(sidesQ * 1.4), pal: pal)
        }

        // Steak slices fan onto the plate, each flying in with a small arc.
        let n = 5
        let sliceW = 60 * k, sliceH = 106 * k
        for i in 0..<n {
            let delay = Double(i) * 0.045
            let sq = smoothstep(0.04 + delay, 0.50 + delay, q)
            guard sq > 0.01 else { continue }
            let idxOff = Double(i) - Double(n - 1) / 2
            let e = Ease.outCubic(sq)
            let from = CGPoint(x: plateC.x - rx * 1.35, y: plateC.y + ry * 0.62)
            let tx = plateC.x + idxOff * 19 * k + 2 * k
            let ty = plateC.y + ry * 0.04 - abs(idxOff) * 2.5 * k
            let pos = CGPoint(x: from.x + (tx - from.x) * e,
                              y: from.y + (ty - from.y) * e - sin(e * .pi) * 32 * k)
            let rot = (1 - e) * -0.55 + idxOff * 0.115 * e
            let sc = 0.90 + 0.10 * e
            var l = ctx
            l.translateBy(x: pos.x, y: pos.y)
            l.rotate(by: .radians(rot))
            l.scaleBy(x: sc, y: sc)
            l.opacity = clamp01(sq * 1.8)
            let rect = CGRect(x: -sliceW / 2, y: -sliceH / 2, width: sliceW, height: sliceH)
            let shape = Path(roundedRect: rect, cornerRadius: sliceW * 0.24, style: .continuous)
            // Contact shadow directly under the slice on the plate.
            if e > 0.7 {
                l.fill(Path(ellipseIn: CGRect(x: -sliceW * 0.56, y: sliceH * 0.32,
                                              width: sliceW * 1.12, height: sliceH * 0.28)),
                       with: .color(RGBA(0, 0, 0, 0.28 * clamp01((e - 0.7) / 0.3)).color))
            }
            l.fill(shape, with: .linearGradient(
                Gradient(stops: [.init(color: pal.meatCrust.mix(pal.hot, 0.10).color, location: 0),
                                 .init(color: pal.meatCrust.color, location: 0.45),
                                 .init(color: pal.meatCrustDark.color, location: 1)]),
                startPoint: CGPoint(x: -sliceW / 2, y: -sliceH / 2),
                endPoint: CGPoint(x: sliceW / 2, y: sliceH / 2)))
            l.stroke(shape, with: .color(pal.fat.mix(pal.meatCrust, 0.22).alpha(0.76).color),
                     lineWidth: max(1.0, 2.2 * k))
            var clip = l
            clip.clip(to: shape)
            let innerRect = rect.insetBy(dx: sliceW * 0.16, dy: sliceH * 0.17)
            let inner = Path(roundedRect: innerRect, cornerRadius: sliceW * 0.20, style: .continuous)
            clip.fill(inner, with: .linearGradient(
                Gradient(stops: [.init(color: pal.meatPink.mix(pal.hot, 0.10).color, location: 0),
                                 .init(color: pal.meatRaw.mix(pal.meatPink, 0.38).color, location: 0.55),
                                 .init(color: pal.meatPink.mix(pal.meatCrust, 0.22).color, location: 1)]),
                startPoint: CGPoint(x: 0, y: innerRect.minY),
                endPoint: CGPoint(x: 0, y: innerRect.maxY)))
            clip.stroke(inner, with: .color(pal.meatCrustDark.alpha(0.56).color), lineWidth: max(0.8, 1.5 * k))
            // Juicy glint.
            var glint = Path()
            glint.move(to: CGPoint(x: innerRect.minX + innerRect.width * 0.24, y: innerRect.minY + innerRect.height * 0.20))
            glint.addQuadCurve(to: CGPoint(x: innerRect.minX + innerRect.width * 0.32, y: innerRect.minY + innerRect.height * 0.46),
                               control: CGPoint(x: innerRect.minX + innerRect.width * 0.20, y: innerRect.minY + innerRect.height * 0.34))
            clip.stroke(glint, with: .color(pal.white.alpha(0.36).color),
                        style: StrokeStyle(lineWidth: max(0.8, 1.8 * k), lineCap: .round))
            // Sear bands on the crust outside the cut face.
            var marks = Path()
            for m in 0..<2 {
                let yy = sliceH * 0.40 + Double(m) * 4 * k
                marks.move(to: CGPoint(x: -sliceW * 0.36, y: yy))
                marks.addLine(to: CGPoint(x: sliceW * 0.36, y: yy))
            }
            clip.stroke(marks, with: .color(pal.meatCrustDark.alpha(0.45).color), lineWidth: max(0.8, 1.6 * k))
            // Landing highlight.
            if sq > 0.8 {
                sparkle(&l, at: CGPoint(x: idxOff * 3 * k, y: -sliceH * 0.32), r: 4.5 * k,
                        alpha: 0.35 * sin(clamp01((sq - 0.8) / 0.2) * .pi), color: pal.white)
            }
        }

        // Garnish and extra sauce dots once the slices have landed.
        let garnishQ = smoothstep(0.45, 0.78, q)
        if garnishQ > 0.01 {
            let gc = ctx
            _ = gc
            drawRosemary(&ctx, at: CGPoint(x: plateC.x - 4 * k, y: plateC.y - ry * 0.58),
                         s: 28 * k * garnishQ, angle: -0.12, color: pal.asparagus, pal: pal)
            for i in 0..<6 {
                let ang = 0.35 + Double(i) * 0.42
                let rr = 0.24 + 0.13 * Double(i % 3)
                let pt = CGPoint(x: plateC.x + cos(ang) * rx * rr, y: plateC.y + sin(ang) * ry * rr)
                let r = (2.2 + Double(i % 2) * 1.5) * k * garnishQ
                ctx.fill(FX.circle(pt, r), with: .color(pal.sauce.alpha(0.80 * garnishQ).color))
                ctx.fill(FX.circle(CGPoint(x: pt.x - r * 0.25, y: pt.y - r * 0.25), r * 0.30),
                         with: .color(pal.white.alpha(0.35 * garnishQ).color))
            }
        }

        // Wine glass and candle slide in as the finale lands.
        if finalQ > 0.01 {
            let slide = (1 - Ease.outCubic(finalQ)) * 16 * k
            let glassX = min(W - 44 * k, plateC.x + rx + 86 * k)
            let candleX = max(44 * k, plateC.x - rx - 92 * k)
            drawCandle(&ctx, at: CGPoint(x: candleX, y: surfaceY + slide), k: k, t: t,
                       alpha: clamp01(finalQ * 1.3), energy: energy, motion: motion, pal: pal)
            drawWine(&ctx, at: CGPoint(x: glassX, y: surfaceY + slide), k: k, t: t,
                     alpha: clamp01(finalQ * 1.3), motion: motion, pal: pal)

            // Gentle sparkle around the plated dinner.
            if !env.reduceMotion {
                for i in 0..<8 {
                    let (a, b, c) = hash3(i, 91, 7, p.seed)
                    let tw = pow(max(0, sin(t * (1.2 + 0.9 * a) + c * 6.283)), 4)
                    guard tw > 0.04 else { continue }
                    let pt = CGPoint(x: plateC.x + cos(a * 6.283 + 0.4) * rx * (0.86 + 0.24 * b),
                                     y: plateC.y - ry * 0.25 - b * ry * 0.85)
                    sparkle(&ctx, at: pt, r: (3.2 + 3.6 * c) * k, alpha: 0.55 * tw * finalQ, color: pal.cream)
                }
            }

            // Serif finale caption above the plate.
            let title = "DINNER IS SERVED"
            let titleSize = max(10, 16 * k)
            LabelKit.draw(&ctx, title,
                          font: LabelKit.font(size: titleSize, weight: .bold, design: .serif),
                          tracking: 3.2 * k, color: pal.cream.alpha(0.90 * finalQ),
                          at: CGPoint(x: plateC.x, y: plateC.y - ry - 48 * k + slide), anchor: .center)
            var rule = Path()
            let rw = 70 * k * finalQ
            rule.move(to: CGPoint(x: plateC.x - rw, y: plateC.y - ry - 32 * k + slide))
            rule.addLine(to: CGPoint(x: plateC.x + rw, y: plateC.y - ry - 32 * k + slide))
            ctx.stroke(rule, with: .linearGradient(
                Gradient(colors: [pal.hot.alpha(0).color, pal.hot.alpha(0.75 * finalQ).color, pal.cool.alpha(0.6 * finalQ).color, pal.hot.alpha(0).color]),
                startPoint: CGPoint(x: plateC.x - rw, y: plateC.y - ry - 32 * k),
                endPoint: CGPoint(x: plateC.x + rw, y: plateC.y - ry - 32 * k)),
                style: StrokeStyle(lineWidth: max(0.8, 1.5 * k), lineCap: .round))
        }

        // Steam drifting off the finished plate.
        let steamA = (0.16 + 0.08 * min(energy, 1.5)) * clamp01(0.35 + 0.65 * q)
        drawSteam(&ctx, x: plateC.x - 22 * k, baseY: plateC.y - ry * 0.45, height: 104 * k, width: 62 * k,
                  t: t, motion: motion, color: pal.cream, alpha: steamA, phase: 0.8)
        drawSteam(&ctx, x: plateC.x + 28 * k, baseY: plateC.y - ry * 0.36, height: 88 * k, width: 52 * k,
                  t: t, motion: motion, color: pal.cream, alpha: steamA * 0.82, phase: 2.6)
    }

    // MARK: - Stage HUD

    private static func drawStageHUD(_ ctx: inout GraphicsContext, p: Prepared, env: StyleEnvironment,
                                     top: Double, stagePos: Double, t: Double, energy: Double) {
        let W = p.width, u = max(p.unit, 0.5)
        let pal = p.palette
        let stage = min(4, max(0, Int(floor(stagePos))))
        let labels = Self.stageLabels
        let y = top + max(27 * u, 22)
        let railW = min(W * 0.62, 620 * u)
        let left = (W - railW) * 0.5
        let chipW = railW / Double(labels.count)

        // Corner branding.
        let cornerFont = LabelKit.font(size: max(7, 9.5 * u), weight: .semibold, design: .monospaced)
        LabelKit.draw(&ctx, "CHEF'S TABLE", font: cornerFont, tracking: 1.6 * u,
                      color: pal.cream.alpha(0.42), at: CGPoint(x: max(12 * u, W * 0.045), y: y),
                      anchor: UnitPoint(x: 0, y: 0.5))
        LabelKit.draw(&ctx, "STEAK NIGHT", font: cornerFont, tracking: 1.6 * u,
                      color: pal.cream.alpha(0.42), at: CGPoint(x: min(W - 12 * u, W * 0.955), y: y),
                      anchor: UnitPoint(x: 1, y: 0.5))

        // Connector rail behind the stage labels.
        let railY = y + 17 * u
        var track = Path()
        track.move(to: CGPoint(x: left, y: railY))
        track.addLine(to: CGPoint(x: left + railW, y: railY))
        ctx.stroke(track, with: .color(pal.steel.alpha(0.22).color), lineWidth: max(0.8, 1.2 * u))
        let fillW = railW * clamp01(stagePos / 5.0)
        if fillW > 0.5 {
            var fill = Path()
            fill.move(to: CGPoint(x: left, y: railY))
            fill.addLine(to: CGPoint(x: left + fillW, y: railY))
            ctx.stroke(fill, with: .linearGradient(
                Gradient(colors: [pal.cool.color, pal.neon.color, pal.hot.color]),
                startPoint: CGPoint(x: left, y: railY), endPoint: CGPoint(x: left + railW, y: railY)),
                style: StrokeStyle(lineWidth: max(1.5, 2.2 * u), lineCap: .round))
        }
        let markerP = CGPoint(x: left + fillW, y: railY)
        ctx.fill(FX.circle(markerP, 5.0 * u), with: .color(pal.hot.alpha(0.20 + 0.10 * min(energy, 1.4)).color))
        ctx.fill(FX.circle(markerP, 2.4 * u), with: .color(pal.white.color))

        // Stage chips.
        for i in 0..<labels.count {
            let cx = left + chipW * (Double(i) + 0.5)
            let active = i == stage
            let done = stagePos > Double(i) + 0.72
            let col = active ? pal.hot.mix(pal.white, 0.28) : (done ? pal.cream : pal.steel)
            if active {
                let measureW = max(chipW * 0.78, 58 * u)
                let rect = CGRect(x: cx - measureW * 0.5, y: y - 12 * u, width: measureW, height: 24 * u)
                let pill = Path(roundedRect: rect, cornerRadius: 12 * u, style: .continuous)
                ctx.fill(pill, with: .color(pal.hot.alpha(0.12 + 0.05 * min(energy, 1.4)).color))
                ctx.stroke(pill, with: .color(pal.hot.alpha(0.45).color), lineWidth: max(0.7, 1.1 * u))
            }
            LabelKit.draw(&ctx, labels[i],
                          font: LabelKit.font(size: max(7.5, 10.5 * u), weight: active ? .heavy : .semibold, design: .monospaced),
                          tracking: 1.15 * u, color: col.alpha(active ? 0.98 : (done ? 0.76 : 0.46)),
                          at: CGPoint(x: cx, y: y), anchor: .center)
            // Small node marker on the progress rail.
            let nodeP = CGPoint(x: cx, y: railY)
            let nodeR = active ? 3.2 * u : 2.0 * u
            let nodeCol = active ? pal.hot : (done ? pal.cream : pal.steel)
            ctx.fill(FX.circle(nodeP, nodeR), with: .color(nodeCol.alpha(active ? 0.95 : (done ? 0.72 : 0.40)).color))
        }
        _ = t
    }

    // MARK: - Lyrics caption plate

    @MainActor
    private static func drawCaptionBand(_ ctx: inout GraphicsContext, p: Prepared, t: Double,
                                        env: StyleEnvironment, top: Double, availH: Double) {
        let W = p.width, H = p.height, u = max(p.unit, 0.5)
        let pal = p.palette
        let layout = p.layout
        let bandTop = top + availH * 0.72
        let maxBandW = min(W * 0.92, 1120 * u)
        let bandH = min(max(96 * u, H - bandTop - 8 * u),
                        max(118 * u, layout.lineHeight * 3 + 22 * u))
        let bandRect = CGRect(x: (W - maxBandW) * 0.5, y: bandTop, width: maxBandW, height: bandH)
        let bandPath = Path(roundedRect: bandRect, cornerRadius: 22 * u, style: .continuous)

        // Shadow, plate fill and hairline glow border.
        ctx.fill(Path(roundedRect: bandRect.offsetBy(dx: 0, dy: 6 * u), cornerRadius: 22 * u, style: .continuous),
                 with: .color(RGBA(0, 0, 0, 0.34).color))
        ctx.fill(bandPath, with: .linearGradient(
            Gradient(colors: [pal.bgTop.alpha(0.92).color, pal.bgBottom.alpha(0.88).color]),
            startPoint: CGPoint(x: bandRect.minX, y: bandRect.minY),
            endPoint: CGPoint(x: bandRect.maxX, y: bandRect.maxY)))
        ctx.stroke(bandPath, with: .linearGradient(
            Gradient(stops: [.init(color: pal.hot.alpha(0.42).color, location: 0),
                             .init(color: pal.cool.alpha(0.26).color, location: 0.5),
                             .init(color: pal.white.alpha(0.09).color, location: 1)]),
            startPoint: CGPoint(x: bandRect.minX, y: bandRect.minY),
            endPoint: CGPoint(x: bandRect.maxX, y: bandRect.maxY)),
            lineWidth: max(0.8, 1.25 * u))
        // Warm accent notch at the left edge of the plate.
        let notch = CGRect(x: bandRect.minX + 10 * u, y: bandRect.minY + 18 * u,
                           width: max(2.0, 3.0 * u), height: max(8, bandH - 36 * u))
        ctx.fill(Path(roundedRect: notch, cornerRadius: 1.5 * u),
                 with: .linearGradient(Gradient(colors: [pal.hot.color, pal.cool.alpha(0.55).color]),
                                       startPoint: CGPoint(x: notch.midX, y: notch.minY),
                                       endPoint: CGPoint(x: notch.midX, y: notch.maxY)))

        let inner = bandRect.insetBy(dx: 16 * u, dy: 7 * u)
        var clip = ctx
        clip.clip(to: Path(roundedRect: inner, cornerRadius: 16 * u, style: .continuous))

        let lines = layout.lines
        if !lines.isEmpty {
            let cur = layout.line(at: t, lead: 0.26)
            var drew = false
            if cur >= 0, t <= lines[cur].end + 0.44 {
                let line = lines[cur]
                let enter = smoothstep(line.start - 0.26, line.start - 0.02, t)
                let isLast = cur == lines.count - 1
                let exit: Double = isLast ? smoothstep(line.end - 0.10, line.end + 0.40, t) : 0
                let alpha = enter * (1 - exit)
                if alpha > 0.005 {
                    drew = true
                    let cy = inner.midY + (1 - Ease.outCubic(enter)) * layout.lineHeight * 0.62
                        - exit * layout.lineHeight * 0.55
                    drawLyricLine(&clip, line, p: p, t: t, env: env, cy: cy, alpha: alpha)
                }
                if cur > 0 {
                    let prev = lines[cur - 1]
                    let leaveStart = min(line.start - 0.24, prev.end - 0.03)
                    let leave = smoothstep(leaveStart, leaveStart + 0.32, t)
                    if leave < 0.995 {
                        drew = true
                        let py = inner.midY - Ease.inOutCubic(leave) * layout.lineHeight * 0.82
                        drawLyricLine(&clip, prev, p: p, t: t, env: env, cy: py, alpha: (1 - leave) * 0.62)
                    }
                }
            }
            if !drew {
                // Before the first line and between long breaks: show the next line dimly.
                if let next = lines.first(where: { $0.start > t }) {
                    let text = next.words.map(\.text).joined(separator: " ")
                    let font = LabelKit.font(size: max(11, layout.fontSize * 0.70), weight: .semibold, design: .rounded)
                    LabelKit.draw(&clip, text, font: font, color: env.colors.secondary.alpha(0.42),
                                  at: CGPoint(x: inner.midX, y: inner.midY), anchor: .center)
                }
            }
        } else {
            LabelKit.draw(&clip, "STEAK NIGHT",
                          font: LabelKit.font(size: max(18, 32 * u), weight: .black, design: .serif),
                          tracking: 3 * u, color: pal.cream.alpha(0.92),
                          at: CGPoint(x: inner.midX, y: inner.midY), anchor: .center)
        }
    }

    @MainActor
    private static func drawLyricLine(_ ctx: inout GraphicsContext, _ line: ELine, p: Prepared,
                                      t: Double, env: StyleEnvironment, cy: Double, alpha: Double) {
        let layout = p.layout
        let pal = p.palette
        let cx = p.width * 0.5
        let eAlpha = max(0, alpha)
        for (wi, w) in line.words.enumerated() {
            guard let shape = layout.shape(line, wi) else { continue }
            let origin = layout.origin(line, w, cx: cx, cy: cy)
            let path = shape.glyphs.offsetBy(dx: origin.x, dy: origin.y)
            let progress = w.progress(at: t)
            let age = t - w.start
            let current = t >= w.start - 0.02 && t < w.end + 0.12
            let litBase = current ? env.colors.highlight.mix(pal.white, 0.36)
                : env.colors.text.mix(pal.white, 0.20)
            let lit = litBase.alpha(eAlpha)
            let unlit = env.colors.secondary.alpha(0.46 * eAlpha)
            let glowAmount: Double = age >= 0 ? exp(-age / 0.36) : 0
            let glow: RGBA? = progress > 0 && (current || glowAmount > 0.035)
                ? env.colors.highlight.mix(pal.white, 0.22)
                    .alpha((current ? 0.68 : 0.40) * max(0.28, glowAmount) * eAlpha)
                : nil
            if progress > 0 {
                FX.wipe(&ctx, path, x: origin.x, width: w.width, progress: progress,
                        unlit: unlit, lit: lit, glow: glow,
                        radius: progress < 1 || glow != nil ? layout.fontSize * 0.34 : 0,
                        feather: max(4, layout.fontSize * 0.18))
            } else {
                ctx.fill(path, with: .color(unlit.color))
            }
        }
    }

    // MARK: - Shared helpers

    private static func drawBoard(_ ctx: inout GraphicsContext, rect: CGRect, k: Double,
                                  pal: Palette, handleLeft: Bool) {
        let corner = 16 * k
        // Contact shadow.
        ctx.fill(Path(ellipseIn: CGRect(x: rect.minX - 18 * k, y: rect.maxY - 10 * k,
                                        width: rect.width + 36 * k, height: 30 * k)),
                 with: .radialGradient(Gradient(colors: [RGBA(0, 0, 0, 0.48).color, .clear]),
                                       center: CGPoint(x: rect.midX, y: rect.maxY + 5 * k),
                                       startRadius: 0, endRadius: rect.width * 0.58))
        // Thickness edge.
        ctx.fill(Path(roundedRect: rect.offsetBy(dx: 0, dy: 8 * k), cornerRadius: corner, style: .continuous),
                 with: .color(pal.woodEdge.color))
        // Wood face.
        let face = Path(roundedRect: rect, cornerRadius: corner, style: .continuous)
        ctx.fill(face, with: .linearGradient(
            Gradient(stops: [.init(color: pal.boardTop.mix(pal.woodTop, 0.35).color, location: 0),
                             .init(color: pal.boardTop.color, location: 0.4),
                             .init(color: pal.boardBottom.color, location: 1)]),
            startPoint: CGPoint(x: rect.minX, y: rect.minY),
            endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
        ctx.stroke(face, with: .color(pal.woodTop.mix(pal.cream, 0.22).alpha(0.42).color),
                   lineWidth: max(1.0, 1.6 * k))
        // Grain lines clipped to the board.
        var clip = ctx
        clip.clip(to: face)
        var grain = Path()
        for i in 0..<10 {
            let y0 = rect.minY + rect.height * (0.08 + 0.088 * Double(i))
            grain.move(to: CGPoint(x: rect.minX - 4 * k, y: y0))
            grain.addCurve(to: CGPoint(x: rect.maxX + 4 * k, y: y0 + 2 * k * sin(Double(i) * 1.9)),
                           control1: CGPoint(x: rect.midX - rect.width * 0.22, y: y0 - 4 * k),
                           control2: CGPoint(x: rect.midX + rect.width * 0.24, y: y0 + 5 * k))
        }
        clip.stroke(grain, with: .color(pal.woodEdge.alpha(0.20).color), lineWidth: max(0.6, 1.0 * k))
        // Top gloss.
        clip.fill(Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * 0.34)),
                  with: .linearGradient(Gradient(colors: [pal.white.alpha(0.11).color, .clear]),
                                        startPoint: CGPoint(x: 0, y: rect.minY),
                                        endPoint: CGPoint(x: 0, y: rect.minY + rect.height * 0.34)))
        // Hanging hole.
        let holeC = CGPoint(x: handleLeft ? rect.minX + 27 * k : rect.maxX - 27 * k, y: rect.midY)
        clip.fill(FX.circle(holeC, 8.5 * k), with: .color(pal.bgBottom.alpha(0.94).color))
        clip.stroke(FX.circle(holeC, 8.5 * k), with: .color(pal.woodTop.alpha(0.40).color), lineWidth: max(0.8, 1.5 * k))
    }

    private static func steakPath(center: CGPoint, w: Double, h: Double) -> Path {
        let cx = center.x, cy = center.y
        let l = cx - w * 0.5, r = cx + w * 0.5
        let t = cy - h * 0.5, b = cy + h * 0.5
        var p = Path()
        p.move(to: CGPoint(x: l + w * 0.16, y: t + h * 0.18))
        p.addCurve(to: CGPoint(x: r - w * 0.10, y: t + h * 0.12),
                   control1: CGPoint(x: l + w * 0.40, y: t - h * 0.04),
                   control2: CGPoint(x: r - w * 0.28, y: t - h * 0.02))
        p.addCurve(to: CGPoint(x: r, y: cy + h * 0.08),
                   control1: CGPoint(x: r + w * 0.03, y: t + h * 0.44),
                   control2: CGPoint(x: r + w * 0.02, y: cy - h * 0.04))
        p.addCurve(to: CGPoint(x: r - w * 0.18, y: b - h * 0.08),
                   control1: CGPoint(x: r - w * 0.02, y: b + h * 0.02),
                   control2: CGPoint(x: r - w * 0.08, y: b - h * 0.02))
        p.addCurve(to: CGPoint(x: l + w * 0.20, y: b),
                   control1: CGPoint(x: r - w * 0.42, y: b + h * 0.04),
                   control2: CGPoint(x: l + w * 0.36, y: b + h * 0.03))
        p.addCurve(to: CGPoint(x: l, y: cy + h * 0.05),
                   control1: CGPoint(x: l - w * 0.02, y: b - h * 0.08),
                   control2: CGPoint(x: l - w * 0.03, y: cy + h * 0.16))
        p.addCurve(to: CGPoint(x: l + w * 0.16, y: t + h * 0.18),
                   control1: CGPoint(x: l - w * 0.02, y: t + h * 0.24),
                   control2: CGPoint(x: l + w * 0.02, y: t + h * 0.18))
        p.closeSubpath()
        return p
    }

    private static func flameTonguePath(base: CGPoint, width: Double, height: Double, sway: Double) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: base.x - width * 0.5, y: base.y))
        p.addQuadCurve(to: CGPoint(x: base.x + sway, y: base.y - height),
                       control: CGPoint(x: base.x - width * 0.58 + sway * 0.22, y: base.y - height * 0.56))
        p.addQuadCurve(to: CGPoint(x: base.x + width * 0.5, y: base.y),
                       control: CGPoint(x: base.x + width * 0.58 + sway * 0.36, y: base.y - height * 0.50))
        p.closeSubpath()
        return p
    }

    private static func drawSteam(_ ctx: inout GraphicsContext, x: Double, baseY: Double,
                                  height: Double, width: Double, t: Double, motion: Double,
                                  color: RGBA, alpha: Double, phase: Double) {
        guard alpha > 0.005 else { return }
        for strand in 0..<3 {
            let sx = x + (Double(strand) - 1.0) * width * 0.26
            let local = t * 0.85 + phase + Double(strand) * 1.25
            let hgt = height * (0.72 + 0.28 * (0.5 + 0.5 * sin(local * 0.72 + Double(strand))))
            let sway = width * (0.28 + 0.10 * Double(strand))
            var p = Path()
            p.move(to: CGPoint(x: sx, y: baseY))
            p.addCurve(to: CGPoint(x: sx + sin(local * 1.25) * sway, y: baseY - hgt),
                       control1: CGPoint(x: sx + sin(local) * sway * 1.10 * motion, y: baseY - hgt * 0.34),
                       control2: CGPoint(x: sx - sin(local + 0.85) * sway * 0.85 * motion, y: baseY - hgt * 0.70))
            ctx.stroke(p, with: .linearGradient(
                Gradient(stops: [.init(color: color.alpha(0).color, location: 0),
                                 .init(color: color.alpha(alpha * (strand == 1 ? 1.0 : 0.72)).color, location: 0.42),
                                 .init(color: color.alpha(0).color, location: 1)]),
                startPoint: CGPoint(x: sx, y: baseY), endPoint: CGPoint(x: sx, y: baseY - hgt)),
                style: StrokeStyle(lineWidth: max(1.2, width * (strand == 1 ? 0.115 : 0.08)), lineCap: .round))
        }
    }

    private static func drawRosemary(_ ctx: inout GraphicsContext, at c: CGPoint, s: Double,
                                     angle: Double, color: RGBA, pal: Palette) {
        guard s > 0.1 else { return }
        var l = ctx
        l.translateBy(x: c.x, y: c.y)
        l.rotate(by: .radians(angle))
        let stemCol = color.mix(RGBA(0.12, 0.20, 0.075), 0.35)
        var stem = Path()
        stem.move(to: CGPoint(x: -s, y: 0))
        stem.addQuadCurve(to: CGPoint(x: s, y: 0), control: CGPoint(x: 0, y: -s * 0.18))
        l.stroke(stem, with: .linearGradient(Gradient(colors: [stemCol.mix(pal.woodEdge, 0.25).color, stemCol.color]),
                                             startPoint: CGPoint(x: -s, y: 0), endPoint: CGPoint(x: s, y: 0)),
                 style: StrokeStyle(lineWidth: max(1.0, s * 0.065), lineCap: .round))
        var needles = Path()
        for i in 0..<8 {
            let x = -s * 0.80 + s * 1.60 * Double(i) / 7.0
            let len = s * (0.16 + 0.07 * sin(Double(i) * 1.7 + 0.5))
            for side in [-1.0, 1.0] {
                needles.move(to: CGPoint(x: x, y: -s * 0.02))
                needles.addQuadCurve(to: CGPoint(x: x + side * len * 0.48, y: -len - s * 0.03),
                                     control: CGPoint(x: x + side * len * 0.12, y: -len * 0.55))
            }
        }
        l.stroke(needles, with: .color(color.mix(pal.asparagusTip, 0.30).alpha(0.92).color),
                 style: StrokeStyle(lineWidth: max(0.8, s * 0.048), lineCap: .round))
    }

    private static func drawGarlic(_ ctx: inout GraphicsContext, at c: CGPoint, s: Double,
                                   rotation: Double, pal: Palette) {
        guard s > 0.1 else { return }
        var l = ctx
        l.translateBy(x: c.x, y: c.y)
        l.rotate(by: .radians(rotation))
        let path = Path(ellipseIn: CGRect(x: -s, y: -s * 0.58, width: s * 2, height: s * 1.16))
        l.fill(path, with: .linearGradient(
            Gradient(colors: [pal.cream.mix(pal.white, 0.30).color, pal.fat.mix(pal.meatCrust, 0.28).color]),
            startPoint: CGPoint(x: -s, y: -s * 0.6), endPoint: CGPoint(x: s, y: s * 0.6)))
        l.stroke(path, with: .color(pal.woodEdge.alpha(0.40).color), lineWidth: max(0.6, s * 0.075))
        var crease = Path()
        crease.move(to: CGPoint(x: -s * 0.68, y: 0))
        crease.addQuadCurve(to: CGPoint(x: s * 0.60, y: 0), control: CGPoint(x: 0, y: s * 0.24))
        l.stroke(crease, with: .color(pal.woodEdge.alpha(0.28).color), lineWidth: max(0.5, s * 0.06))
    }

    private static func drawAsparagus(_ ctx: inout GraphicsContext, at base: CGPoint, s: Double,
                                      rotation: Double, alpha: Double, t: Double, pal: Palette) {
        guard alpha > 0.01, s > 0.2 else { return }
        var l = ctx
        l.opacity = alpha
        l.translateBy(x: base.x, y: base.y)
        l.rotate(by: .radians(rotation + 0.02 * sin(t * 1.2)))
        for i in 0..<3 {
            let off = (Double(i) - 1.0) * 6 * s
            let len = (76 - abs(Double(i) - 1.0) * 10) * s
            let yy = off
            var stem = Path()
            stem.move(to: CGPoint(x: -len * 0.5, y: yy))
            stem.addQuadCurve(to: CGPoint(x: len * 0.5, y: yy - 4 * s), control: CGPoint(x: 0, y: yy + 3 * s))
            l.stroke(stem, with: .linearGradient(
                Gradient(colors: [pal.asparagus.mix(RGBA(0, 0, 0), 0.28).color,
                                  pal.asparagus.color, pal.asparagusTip.color]),
                startPoint: CGPoint(x: -len * 0.5, y: yy), endPoint: CGPoint(x: len * 0.5, y: yy - 4 * s)),
                style: StrokeStyle(lineWidth: max(1.8, 5.4 * s), lineCap: .round))
            let tipC = CGPoint(x: len * 0.5, y: yy - 4 * s)
            l.fill(Path(ellipseIn: CGRect(x: tipC.x - 4 * s, y: tipC.y - 4.5 * s, width: 8 * s, height: 10 * s)),
                   with: .color(pal.asparagusTip.mix(pal.hot, 0.18).color))
            var marks = Path()
            for k in 1...4 {
                let mx = -len * 0.5 + len * Double(k) / 5.0
                marks.move(to: CGPoint(x: mx, y: yy - 1.5 * s))
                marks.addLine(to: CGPoint(x: mx + 2 * s, y: yy + 1.3 * s))
            }
            l.stroke(marks, with: .color(pal.asparagus.mix(RGBA(0, 0, 0), 0.42).alpha(0.55).color),
                     lineWidth: max(0.6, 1.0 * s))
        }
    }

    private static func drawPotato(_ ctx: inout GraphicsContext, at c: CGPoint, s: Double,
                                   rotation: Double, alpha: Double, pal: Palette) {
        guard alpha > 0.01, s > 0.2 else { return }
        var l = ctx
        l.opacity = alpha
        l.translateBy(x: c.x, y: c.y)
        l.rotate(by: .radians(rotation))
        let rect = CGRect(x: -34 * s, y: -20 * s, width: 68 * s, height: 40 * s)
        let shape = Path(roundedRect: rect, cornerRadius: 20 * s, style: .continuous)
        l.fill(Path(ellipseIn: rect.offsetBy(dx: 2 * s, dy: 7 * s)),
               with: .color(RGBA(0, 0, 0, 0.28).color))
        l.fill(shape, with: .linearGradient(
            Gradient(colors: [pal.potato.mix(pal.white, 0.42).color, pal.potato.color, pal.potato.mix(pal.steel, 0.22).color]),
            startPoint: CGPoint(x: rect.minX, y: rect.minY), endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
        l.stroke(shape, with: .color(pal.white.alpha(0.45).color), lineWidth: max(0.8, 1.4 * s))
        // Quenelle ridge and swirl.
        var ridge = Path()
        ridge.move(to: CGPoint(x: -25 * s, y: -2 * s))
        ridge.addQuadCurve(to: CGPoint(x: 24 * s, y: 2 * s), control: CGPoint(x: 0, y: -13 * s))
        l.stroke(ridge, with: .color(pal.butter.mix(pal.cream, 0.5).alpha(0.62).color),
                 style: StrokeStyle(lineWidth: max(1.0, 2.2 * s), lineCap: .round))
        var swirl = Path()
        swirl.move(to: CGPoint(x: -17 * s, y: 6 * s))
        swirl.addQuadCurve(to: CGPoint(x: 14 * s, y: 4 * s), control: CGPoint(x: -2 * s, y: 12 * s))
        l.stroke(swirl, with: .color(pal.steel.mix(pal.cream, 0.55).alpha(0.38).color),
                 style: StrokeStyle(lineWidth: max(0.7, 1.3 * s), lineCap: .round))
    }

    private static func drawTomato(_ ctx: inout GraphicsContext, at c: CGPoint, s: Double,
                                   alpha: Double, pal: Palette) {
        guard alpha > 0.01, s > 0.2 else { return }
        var l = ctx
        l.opacity = alpha
        let r = 13 * s
        l.fill(Path(ellipseIn: CGRect(x: c.x - r * 1.10, y: c.y + r * 0.55, width: r * 2.2, height: r * 0.62)),
               with: .color(RGBA(0, 0, 0, 0.30).color))
        let body = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r * 1.05, width: r * 2, height: r * 2.1))
        l.fill(body, with: .radialGradient(
            Gradient(stops: [.init(color: pal.tomato.mix(pal.white, 0.55).color, location: 0),
                             .init(color: pal.tomato.mix(pal.hot, 0.14).color, location: 0.45),
                             .init(color: pal.tomato.mix(RGBA(0, 0, 0), 0.28).color, location: 1)]),
            center: CGPoint(x: c.x - r * 0.34, y: c.y - r * 0.42), startRadius: 0, endRadius: r * 1.35))
        l.stroke(body, with: .color(pal.white.alpha(0.24).color), lineWidth: max(0.6, 1.0 * s))
        // Glossy highlight.
        l.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.58, y: c.y - r * 0.68, width: r * 0.58, height: r * 0.34)),
               with: .color(pal.white.alpha(0.62).color))
        // Green calyx star.
        var calyx = Path()
        for i in 0..<5 {
            let a = -Double.pi * 0.5 + Double(i) * 1.256
            calyx.move(to: CGPoint(x: c.x, y: c.y - r * 0.95))
            calyx.addLine(to: CGPoint(x: c.x + cos(a) * r * 0.46, y: c.y - r * 0.95 + sin(a) * r * 0.26))
        }
        l.stroke(calyx, with: .color(pal.asparagus.mix(pal.asparagusTip, 0.45).color),
                 style: StrokeStyle(lineWidth: max(1.0, 2.0 * s), lineCap: .round))
    }

    private static func drawWine(_ ctx: inout GraphicsContext, at base: CGPoint, k: Double,
                                 t: Double, alpha: Double, motion: Double, pal: Palette) {
        guard alpha > 0.01 else { return }
        var l = ctx
        l.opacity = alpha
        let bowlC = CGPoint(x: base.x, y: base.y - 128 * k)
        // Foot and stem.
        l.fill(Path(ellipseIn: CGRect(x: base.x - 27 * k, y: base.y - 7 * k, width: 54 * k, height: 13 * k)),
               with: .linearGradient(Gradient(colors: [pal.steel.mix(pal.white, 0.35).alpha(0.78).color, pal.steelDark.alpha(0.72).color]),
                                     startPoint: CGPoint(x: base.x - 27 * k, y: base.y), endPoint: CGPoint(x: base.x + 27 * k, y: base.y)))
        let stemTop = bowlC.y + 42 * k
        l.fill(Path(roundedRect: CGRect(x: base.x - 2.4 * k, y: stemTop, width: 4.8 * k,
                                        height: max(1, base.y - 6 * k - stemTop)),
                    cornerRadius: 2.4 * k),
               with: .color(pal.steel.mix(pal.white, 0.20).alpha(0.66).color))
        // Glass bowl.
        var bowl = Path()
        bowl.move(to: CGPoint(x: bowlC.x - 40 * k, y: bowlC.y - 48 * k))
        bowl.addCurve(to: CGPoint(x: bowlC.x, y: bowlC.y + 46 * k),
                      control1: CGPoint(x: bowlC.x - 43 * k, y: bowlC.y + 10 * k),
                      control2: CGPoint(x: bowlC.x - 24 * k, y: bowlC.y + 44 * k))
        bowl.addCurve(to: CGPoint(x: bowlC.x + 40 * k, y: bowlC.y - 48 * k),
                      control1: CGPoint(x: bowlC.x + 24 * k, y: bowlC.y + 44 * k),
                      control2: CGPoint(x: bowlC.x + 43 * k, y: bowlC.y + 10 * k))
        bowl.closeSubpath()
        l.fill(bowl, with: .linearGradient(Gradient(colors: [pal.white.alpha(0.18).color, pal.white.alpha(0.035).color]),
                                           startPoint: CGPoint(x: bowlC.x - 40 * k, y: bowlC.y - 48 * k),
                                           endPoint: CGPoint(x: bowlC.x + 40 * k, y: bowlC.y + 46 * k)))
        // Wine with a gently tilting surface.
        var clip = l
        clip.clip(to: bowl)
        let tilt = sin(t * 1.1) * 1.4 * k * motion
        let level = bowlC.y - 7 * k
        var liquid = Path()
        liquid.move(to: CGPoint(x: bowlC.x - 48 * k, y: level + tilt))
        liquid.addLine(to: CGPoint(x: bowlC.x + 48 * k, y: level - tilt))
        liquid.addLine(to: CGPoint(x: bowlC.x + 48 * k, y: bowlC.y + 54 * k))
        liquid.addLine(to: CGPoint(x: bowlC.x - 48 * k, y: bowlC.y + 54 * k))
        liquid.closeSubpath()
        clip.fill(liquid, with: .linearGradient(
            Gradient(colors: [pal.wine.mix(pal.hot, 0.20).color, pal.wine.color, pal.wine.mix(RGBA(0, 0, 0), 0.30).color]),
            startPoint: CGPoint(x: bowlC.x, y: level), endPoint: CGPoint(x: bowlC.x, y: bowlC.y + 48 * k)))
        clip.fill(Path(ellipseIn: CGRect(x: bowlC.x - 40 * k, y: level - 5 * k, width: 80 * k, height: 10 * k)),
                  with: .color(pal.hot.mix(pal.white, 0.25).alpha(0.36).color))
        l.stroke(bowl, with: .color(pal.white.alpha(0.58).color), lineWidth: max(0.8, 1.5 * k))
        l.stroke(Path(ellipseIn: CGRect(x: bowlC.x - 40 * k, y: bowlC.y - 53 * k, width: 80 * k, height: 12 * k)),
                 with: .color(pal.white.alpha(0.52).color), lineWidth: max(0.8, 1.2 * k))
        var spec = Path()
        spec.move(to: CGPoint(x: bowlC.x - 27 * k, y: bowlC.y - 38 * k))
        spec.addQuadCurve(to: CGPoint(x: bowlC.x - 21 * k, y: bowlC.y + 8 * k),
                          control: CGPoint(x: bowlC.x - 35 * k, y: bowlC.y - 14 * k))
        l.stroke(spec, with: .color(pal.white.alpha(0.42).color),
                 style: StrokeStyle(lineWidth: max(1.0, 2.2 * k), lineCap: .round))
    }

    private static func drawCandle(_ ctx: inout GraphicsContext, at base: CGPoint, k: Double, t: Double,
                                   alpha: Double, energy: Double, motion: Double, pal: Palette) {
        guard alpha > 0.01 else { return }
        var l = ctx
        l.opacity = alpha
        let jarRect = CGRect(x: base.x - 20 * k, y: base.y - 46 * k, width: 40 * k, height: 46 * k)
        l.fill(Path(ellipseIn: CGRect(x: base.x - 26 * k, y: base.y - 6 * k, width: 52 * k, height: 12 * k)),
               with: .color(RGBA(0, 0, 0, 0.30).color))
        l.fill(Path(roundedRect: jarRect, cornerRadius: 8 * k, style: .continuous),
               with: .linearGradient(Gradient(colors: [pal.hot.alpha(0.78).color, pal.hot.mix(pal.wine, 0.35).alpha(0.86).color, pal.hot.mix(RGBA(0, 0, 0), 0.45).alpha(0.88).color]),
                                     startPoint: CGPoint(x: jarRect.minX, y: jarRect.minY),
                                     endPoint: CGPoint(x: jarRect.maxX, y: jarRect.maxY)))
        l.stroke(Path(roundedRect: jarRect, cornerRadius: 8 * k, style: .continuous),
                 with: .color(pal.white.alpha(0.30).color), lineWidth: max(0.7, 1.2 * k))
        l.fill(Path(ellipseIn: CGRect(x: base.x - 19 * k, y: base.y - 53 * k, width: 38 * k, height: 12 * k)),
               with: .color(pal.cream.mix(pal.butter, 0.20).color))
        // Wick.
        var wick = Path()
        wick.move(to: CGPoint(x: base.x, y: base.y - 52 * k))
        wick.addLine(to: CGPoint(x: base.x + 1 * k, y: base.y - 60 * k))
        l.stroke(wick, with: .color(pal.meatCrustDark.color), lineWidth: max(0.8, 1.4 * k))
        // Flame and warm glow.
        let flick = 0.86 + 0.14 * sin(t * 10.5 + 0.7) + 0.10 * min(energy, 1.4)
        let flameBase = CGPoint(x: base.x + sin(t * 3.1) * 1.4 * k * motion, y: base.y - 58 * k)
        let fh = (27 + 6 * flick) * k
        let glowR = 64 * k * (1 + 0.16 * min(energy, 1.4))
        l.fill(FX.circle(CGPoint(x: flameBase.x, y: flameBase.y - fh * 0.45), glowR),
               with: .radialGradient(Gradient(colors: [pal.hot.alpha(0.34 * alpha).color, pal.hot.alpha(0.08 * alpha).color, .clear]),
                                     center: CGPoint(x: flameBase.x, y: flameBase.y - fh * 0.45),
                                     startRadius: 0, endRadius: glowR))
        let fp = flameTonguePath(base: flameBase, width: 13 * k, height: fh, sway: sin(t * 5.1) * 3.0 * k * motion)
        l.fill(fp, with: .linearGradient(
            Gradient(colors: [pal.white.alpha(0.95).color, pal.butter.color, pal.flame.alpha(0.88).color]),
            startPoint: CGPoint(x: flameBase.x, y: flameBase.y), endPoint: CGPoint(x: flameBase.x, y: flameBase.y - fh)))
        l.fill(Path(ellipseIn: CGRect(x: flameBase.x - 3.6 * k, y: flameBase.y - 9 * k, width: 7.2 * k, height: 10 * k)),
               with: .color(RGBA(0.35, 0.55, 1.0).alpha(0.65).color))
    }

    private static func sparkle(_ ctx: inout GraphicsContext, at pt: CGPoint, r: Double,
                                alpha: Double, color: RGBA) {
        guard alpha > 0.01, r > 0.2 else { return }
        var glint = Path()
        glint.move(to: CGPoint(x: pt.x - r * 1.8, y: pt.y))
        glint.addLine(to: CGPoint(x: pt.x + r * 1.8, y: pt.y))
        glint.move(to: CGPoint(x: pt.x, y: pt.y - r * 1.8))
        glint.addLine(to: CGPoint(x: pt.x, y: pt.y + r * 1.8))
        ctx.stroke(glint, with: .color(color.alpha(alpha * 0.70).color),
                   style: StrokeStyle(lineWidth: max(0.7, r * 0.22), lineCap: .round))
        ctx.fill(FX.circle(pt, r * 0.42), with: .color(color.mix(RGBA(1, 1, 1), 0.55).alpha(alpha).color))
        ctx.fill(FX.circle(pt, r * 1.5), with: .radialGradient(
            Gradient(colors: [color.alpha(alpha * 0.24).color, .clear]), center: pt, startRadius: 0, endRadius: r * 1.5))
    }

    private static func drawVignette(_ ctx: inout GraphicsContext, W: Double, H: Double, top: Double) {
        ctx.fill(Path(CGRect(x: 0, y: 0, width: W, height: H)), with: .radialGradient(
            Gradient(colors: [.clear, .clear, RGBA(0, 0, 0, 0.26).color, RGBA(0, 0, 0, 0.44).color]),
            center: CGPoint(x: W * 0.5, y: top + (H - top) * 0.50),
            startRadius: min(W, H) * 0.32, endRadius: max(W, H) * 0.74))
    }
}
