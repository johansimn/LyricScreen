import SwiftUI
import AppKit

/// Hyperspace: a warp jump through a dark, storming corridor.
///
/// The camera races down a tunnel of streaking stars and geometric jump gates while the lyric
/// word rides a calm, dark holo-plane in the centre. Words stay large, upright and white-hot:
/// they bank in only a few degrees, never overlap, and ignite with a shockwave, chromatic ghosts
/// and a horizontal lens flare on the frame they are sung. Gates, star streaks, dust, HUD marks
/// and the far nebula all derive from song time; every random value is seeded in `prepare`.
struct HyperspaceStyle: LyricStyle {
    struct Word: Sendable {
        let text: String
        let start: Double
        let end: Double
        let enterStart: Double
        let enterDur: Double
        let exitStart: Double
        let exitDur: Double
        let turnDir: Double
        let fit: Double
        let width: Double
        let seed: Double
    }

    struct Star: Sendable {
        let angle: Double
        let radius: Double
        let phase: Double
        let speed: Double
        let size: Double
        let heat: Double
        let brightness: Double
    }

    struct Prepared: Sendable {
        let words: [Word]
        let stars: [Star]
        let font: Font
        let fontSize: Double
        let unit: Double
        let width: Double
        let height: Double
        let duration: Double
        let seed: UInt64
    }

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let unit = max(min(W / 1512, H / 560, Double(env.maxContentScale)), 0.18)
        let fullBoost = env.surface == .fullScreen ? 1.22 : 1.0
        let fontSize = max(18, min(W * 0.17, H * 0.22, 118 * unit * Double(env.sizeScale) * fullBoost))
        let ns = env.font.nsFont(size: CGFloat(fontSize))
        let font = Font(ns as CTFont)

        var raw: [(text: String, start: Double, end: Double)] = []
        for line in tl.lines {
            if line.words.isEmpty {
                let text = line.displayText
                guard !text.isEmpty else { continue }
                raw.append((text, line.start, max(line.end, line.start + 0.65)))
            } else {
                for word in line.words {
                    let text = word.display.isEmpty ? word.text.trimmingCharacters(in: .whitespaces) : word.display
                    guard !text.isEmpty else { continue }
                    raw.append((text, word.start, max(word.end, word.start + 0.20)))
                }
            }
        }
        raw.sort { $0.start < $1.start }

        // Timed transitions: the held word owns the centre. The gap between word end and next
        // start is split between the old word leaving and the new one arriving, so two titles
        // never sit on top of each other and there is no blank beat between quick words.
        let n = raw.count
        var outStarts = [Double](repeating: 0, count: n)
        var outDurs = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let item = raw[i]
            if i + 1 < n {
                let nextStart = raw[i + 1].start
                let gapNext = max(nextStart - item.end, 0)
                if gapNext >= 0.32 {
                    outDurs[i] = 0.20
                    outStarts[i] = item.end + 0.06
                } else {
                    let d = min(0.16, max(0.06, 0.05 + gapNext * 0.35))
                    outDurs[i] = d
                    outStarts[i] = min(item.end + 0.04, max(item.start + 0.06, nextStart - 0.06 - d))
                }
            } else {
                outDurs[i] = 0.24
                outStarts[i] = item.end + 0.08
            }
        }

        var words: [Word] = []
        words.reserveCapacity(n)
        for (i, item) in raw.enumerated() {
            let gapPrev = i == 0 ? max(item.start, 0.40) : max(item.start - raw[i - 1].end, 0)
            let naturalLead = min(0.28, max(0.06, min(gapPrev, 0.60) * 0.48))
            var enterStart = item.start - naturalLead
            if i > 0 {
                // Begin arriving exactly as the previous word finishes leaving: no overlap,
                // no blank frame between words.
                enterStart = max(enterStart, outStarts[i - 1] + outDurs[i - 1])
            }
            enterStart = min(enterStart, item.start - 0.05)
            let enterDur = min(0.24, max(0.05, item.start - enterStart))
            let width = Double(measure(item.text, ns).width)
            let fit = min(1, (W * 0.82) / max(width, 1))
            let dir = (i % 2 == 0 ? 1.0 : -1.0) * (i % 4 < 2 ? 1.0 : 0.78)
            words.append(Word(text: item.text, start: item.start, end: item.end,
                              enterStart: enterStart, enterDur: enterDur,
                              exitStart: outStarts[i], exitDur: outDurs[i],
                              turnDir: dir, fit: fit, width: width, seed: Double(i) * 1.618))
        }

        var rng = SeededRandom(env.seed, 0x48595045)
        let count = env.reduceMotion ? 72 : (env.surface == .fullScreen ? 230 : 155)
        let stars = (0..<count).map { _ -> Star in
            Star(angle: rng.range(0, 2 * .pi),
                 radius: 0.20 + 1.58 * sqrt(rng.unit()),
                 phase: rng.unit(),
                 speed: rng.range(0.40, 1.0),
                 size: rng.range(0.45, 2.1),
                 heat: rng.unit(),
                 brightness: rng.range(0.40, 1.0))
        }

        return Prepared(words: words, stars: stars, font: font, fontSize: fontSize, unit: unit,
                        width: W, height: H, duration: max(tl.duration, 1), seed: env.seed)
    }

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas { ctx, size in
            draw(p, t: t, env: env, ctx: &ctx, size: size)
        }
        .clipped()
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        guard let first = p.words.first, let last = p.words.last else { return .idle(until: nil) }
        let start = first.enterStart - 0.06
        let end = last.exitStart + last.exitDur + 0.34
        if t < start { return .idle(until: start) }
        if t > end { return .idle(until: nil) }
        if env.reduceMotion { return .animating(fps: 30) }
        return .animating(fps: env.lowPower ? 60 : 120)
    }

    // MARK: - Camera

    private struct Camera {
        let cx, cy, focal, roll, yaw, pitch, stretchX: Double

        func project(_ x: Double, _ y: Double, _ z: Double) -> (point: CGPoint, depth: Double, scale: Double)? {
            let cr = cos(roll), sr = sin(roll)
            let xr = x * cr - y * sr
            let yr = x * sr + y * cr
            let cyaw = cos(yaw), syaw = sin(yaw)
            let x1 = xr * cyaw + z * syaw
            let z1 = -xr * syaw + z * cyaw
            let cp = cos(pitch), sp = sin(pitch)
            let y2 = yr * cp - z1 * sp
            let z2 = yr * sp + z1 * cp
            guard z2 > 0.16 else { return nil }
            let s = focal / z2
            return (CGPoint(x: cx + x1 * s * stretchX, y: cy + y2 * s), z2, s)
        }
    }

    private static func frac(_ x: Double) -> Double { x - floor(x) }
    private static func easeOutCubic(_ x: Double) -> Double { let u = 1 - clamp01(x); return 1 - u * u * u }
    private static func easeInOutCubic(_ x: Double) -> Double {
        let u = clamp01(x)
        return u < 0.5 ? 4 * u * u * u : 1 - pow(-2 * u + 2, 3) / 2
    }
    private static func easeOutBack(_ x: Double) -> Double {
        let u = clamp01(x); let s = 1.12
        let v = u - 1
        return 1 + v * v * ((s + 1) * v + s)
    }

    /// Word-start energy and the current turn balance. Pure function of `t`.
    private static func state(at t: Double, p: Prepared) -> (pulse: Double, turn: Double) {
        var pulse = 0.0, turn = 0.0
        for w in p.words {
            let exitEnd = w.exitStart + w.exitDur
            guard t >= w.enterStart - 0.12, t <= exitEnd + 0.5 else { continue }
            let enter = clamp01((t - w.enterStart) / max(w.enterDur, 0.05))
            let exit = clamp01((t - w.exitStart) / max(w.exitDur, 0.05))
            let residual = 1 - easeOutCubic(enter)
            turn += w.turnDir * (0.90 * residual - 0.46 * easeInOutCubic(exit))
            let age = t - w.start
            if age > -0.08, age < 1.5 {
                pulse += Attack.light(age, tau: 0.065) * exp(-max(age, 0) / 0.42)
            }
        }
        return (min(pulse, 1.8), min(max(turn, -1), 1))
    }

    private static func camera(at t: Double, p: Prepared, env: StyleEnvironment, pulse: Double, turn: Double) -> Camera {
        let motion = env.reduceMotion ? 0.22 : 1.0
        let W = p.width, H = p.height
        let roll = (sin(t * 0.23) * 0.040 + sin(t * 0.57 + 0.8) * 0.012 + turn * 0.060 + sin(t * 2.1) * 0.008 * min(pulse, 1)) * motion
        let yaw = (sin(t * 0.19 + 1.3) * 0.034 - turn * 0.026) * motion
        let pitch = (cos(t * 0.17 + 0.4) * 0.022) * motion
        let top = Double(env.topInset)
        let cx = W * 0.5 + sin(t * 0.16) * W * 0.008 * motion
        let cy = top + (H - top) * 0.50 + cos(t * 0.21) * H * 0.007 * motion
        let focal = min(W, H) * (env.surface == .fullScreen ? 0.64 : 0.58)
        let stretchX = min(1.46, max(1.0, (W / max(H, 1)) / 2.2))
        return Camera(cx: cx, cy: cy, focal: focal, roll: roll, yaw: yaw, pitch: pitch, stretchX: stretchX)
    }

    // MARK: - Drawing

    @MainActor
    private func draw(_ p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext, size: CGSize) {
        let W = Double(size.width), H = Double(size.height)
        guard W > 1, H > 1 else { return }
        let u = p.unit, fs = p.fontSize
        let rect = CGRect(x: 0, y: 0, width: W, height: H)
        let top = Double(env.topInset)
        let center = CGPoint(x: W / 2, y: top + (H - top) * 0.50)
        let white = RGBA(1, 1, 1)
        let ice = RGBA(0.56, 0.82, 1.0)
        let violet = RGBA(0.62, 0.48, 1.0)
        let hot = env.colors.highlight
        let cool = env.colors.secondary
        let reduce = env.reduceMotion
        let detail = reduce ? 0.55 : (env.lowPower ? 0.72 : 1.0)

        let (lyricPulse, turn) = Self.state(at: t, p: p)
        let pulse = env.dynamics.map { min(1, lyricPulse * 0.60 + $0.hit * 0.73 + $0.bass * 0.29) } ?? lyricPulse
        let cam = Self.camera(at: t, p: p, env: env, pulse: pulse, turn: turn)
        let rush = min(1.0, pulse * 0.9 + 0.22 + 0.18 * sin(t * 0.45 + 0.5))

        let deepA = RGBA(0.006, 0.008, 0.026).mix(hot, 0.028)
        let deepB = RGBA(0.030, 0.020, 0.086).mix(violet, 0.050)
        let deepC = RGBA(0.006, 0.014, 0.030).mix(ice, 0.035)

        // Deep-space backdrop.
        ctx.fill(Path(rect), with: .linearGradient(
            Gradient(colors: [deepA.color, deepB.color, deepC.color]),
            startPoint: CGPoint(x: W * 0.15, y: 0), endPoint: CGPoint(x: W * 0.85, y: H)))

        // Slow album-coloured nebula veils.
        let veilCount = reduce ? 3 : 5
        for i in 0..<veilCount {
            let phase = Double(i) * 1.9 + t * (reduce ? 0.012 : 0.028)
            let orbit = 0.24 + 0.055 * Double(i % 3)
            let c = CGPoint(x: W * (0.5 + orbit * cos(phase) + 0.04 * sin(cam.yaw * 3)),
                            y: H * (0.5 + orbit * 0.62 * sin(phase * 0.83 + 0.7)))
            let radius = min(W, H) * (0.56 + 0.08 * Double(i)) * (1 + 0.035 * sin(t * 0.42 + Double(i)))
            let tint = i % 2 == 0 ? hot.mix(violet, 0.34) : ice.mix(hot, 0.32)
            let disc = Path(ellipseIn: CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2))
            ctx.fill(disc, with: .radialGradient(
                Gradient(colors: [tint.alpha(0.105 + 0.035 * pulse).color, cool.alpha(0.035).color, .clear]),
                center: c, startRadius: 0, endRadius: radius))
        }

        // Distant fixed dust gives the void depth before the warp streaks begin.
        let dustCount = reduce ? 34 : (env.surface == .fullScreen ? 110 : 72)
        var dustIce = Path(), dustHot = Path()
        for i in 0..<dustCount {
            let (a, b, c) = hash3(i, 77, 11, p.seed)
            let x = a * W, y = b * H
            let r = (0.45 + 1.0 * c * c) * max(u, 0.7)
            let dot = Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            if c > 0.58 { dustHot.addPath(dot) } else { dustIce.addPath(dot) }
        }
        ctx.fill(dustIce, with: .color(ice.alpha(0.15).color))
        ctx.fill(dustHot, with: .color(hot.mix(white, 0.35).alpha(0.16).color))

        // Jump gates: angular 12-sided rings rushing out of the corridor. Drawn before the
        // stars and before the calm lyric plane so they frame the word instead of crossing it.
        drawGates(p, cam: cam, t: t, env: env, rush: rush, detail: detail, ice: ice, hot: hot, white: white, ctx: &ctx)

        // Warp stars: 3D streaks that radiate from the vanishing point, split into motion trails.
        drawStars(p, cam: cam, t: t, env: env, rush: rush, ice: ice, hot: hot, violet: violet, white: white, detail: detail, ctx: &ctx)

        // A full storm of warp effects around the corridor: plasma ribbons spiralling out of the
        // tunnel throat, speed lines, crystalline debris, lightning arcing along the edges and
        // chromatic flares. All of it stays outside the calm lyric zone.
        drawVortex(p, t: t, env: env, center: center, pulse: pulse, turn: turn, rush: rush, fs: fs,
                   W: W, H: H, ice: ice, hot: hot, violet: violet, white: white, detail: detail, ctx: &ctx)

        // The lens: thin tilted arcs around the calm zone, plus a soft central shadow so the
        // word never fights a bright tunnel throat.
        drawLens(p, cam: cam, t: t, env: env, center: center, pulse: pulse, ice: ice, hot: hot, violet: violet, white: white, reduce: reduce, ctx: &ctx)

        let calmR = min(W * 0.40, max(H * 0.60, fs * 4.4))
        ctx.fill(Path(rect), with: .radialGradient(
            Gradient(colors: [RGBA(0, 0, 0, 0.42).color, RGBA(0, 0, 0, 0.24).color, .clear]),
            center: center, startRadius: 0, endRadius: calmR))

        // Shockwave and lens flare on every word onset, behind the word and the contrast plate.
        for w in p.words {
            let age = t - w.start
            guard age > -0.09, age < 0.72 else { continue }
            let a = smoothstep(-0.09, 0.00, age) * (1 - smoothstep(0.02, 0.72, age))
            guard a > 0.004 else { continue }
            let progress = clamp01((age + 0.09) / 0.81)
            let rx = fs * 1.25 + w.width * 0.28 + progress * W * 0.32
            let ry = fs * 0.92 + progress * H * 0.30
            let ellipse = Path(ellipseIn: CGRect(x: center.x - rx, y: center.y - ry, width: rx * 2, height: ry * 2))
            ctx.stroke(ellipse, with: .color(hot.mix(white, 0.35).alpha(0.42 * a).color),
                       style: StrokeStyle(lineWidth: max(0.8, (1.6 + 2.2 * (1 - progress)) * u), lineCap: .round))
            let rx2 = rx * 1.18, ry2 = ry * 1.18
            let ellipse2 = Path(ellipseIn: CGRect(x: center.x - rx2, y: center.y - ry2, width: rx2 * 2, height: ry2 * 2))
            ctx.stroke(ellipse2, with: .color(ice.alpha(0.18 * a).color),
                       style: StrokeStyle(lineWidth: max(0.5, 1.05 * u), lineCap: .round))

            // Horizontal warp flare through the word.
            let flareHalf = fs * 2.2 + progress * W * 0.30
            var flare = Path()
            flare.move(to: CGPoint(x: center.x - flareHalf, y: center.y))
            flare.addLine(to: CGPoint(x: center.x + flareHalf, y: center.y))
            ctx.stroke(flare, with: .linearGradient(
                Gradient(colors: [.clear, ice.alpha(0.18 * a).color, white.alpha(0.44 * a).color,
                                  hot.alpha(0.24 * a).color, .clear]),
                startPoint: CGPoint(x: center.x - flareHalf, y: center.y),
                endPoint: CGPoint(x: center.x + flareHalf, y: center.y)),
                style: StrokeStyle(lineWidth: max(0.6, (1.0 + 1.4 * (1 - progress)) * u), lineCap: .round))
        }

        // Visible words. Only one holds the stage at a time; old words are drawn first.
        for w in p.words {
            let visibleStart = w.enterStart - 0.02
            let visibleEnd = w.exitStart + w.exitDur + 0.02
            guard t >= visibleStart, t <= visibleEnd else { continue }
            let enter = clamp01((t - w.enterStart) / max(w.enterDur, 0.05))
            let exit = clamp01((t - w.exitStart) / max(w.exitDur, 0.05))
            // Enter is visible from its first frame (scale and roll carry the arrival); only
            // exit fades to zero, handing straight over to the next word.
            let alpha = (0.55 + 0.45 * smoothstep(0.0, 0.45, enter)) * (1 - smoothstep(0.18, 0.92, exit))
            guard alpha > 0.004 else { continue }

            let motion = reduce ? 0.25 : 1.0
            let enterEase = Self.easeOutCubic(enter)
            let exitEase = Self.easeInOutCubic(exit)
            let lit = smoothstep(-0.05, 0.12, t - w.start)
            let scale = w.fit * (0.70 + 0.30 * Self.easeOutBack(enter) - 0.08 * exitEase)
            let roll = w.turnDir * (0.085 * (1 - enterEase) - 0.050 * exitEase) * motion
            let shear = w.turnDir * (0.10 * (1 - enterEase) - 0.06 * exitEase) * motion
            let drop = (1 - enterEase) * fs * 0.10 + exitEase * fs * 0.06
            let wordCenter = CGPoint(x: center.x, y: center.y + drop)

            // Contrast plate: a soft dark ellipse behind the letters keeps the type crisp over
            // any passing star or gate.
            let plateW = w.width * scale * 0.5 + fs * 1.05
            let plateH = fs * 1.02
            let plate = Path(ellipseIn: CGRect(x: wordCenter.x - plateW, y: wordCenter.y - plateH,
                                               width: plateW * 2, height: plateH * 2))
            ctx.fill(plate, with: .radialGradient(
                Gradient(colors: [RGBA(0.005, 0.006, 0.016, 0.80 * alpha).color,
                                  RGBA(0.005, 0.006, 0.016, 0.62 * alpha).color,
                                  RGBA(0.005, 0.006, 0.016, 0.0).color]),
                center: wordCenter, startRadius: fs * 0.15, endRadius: max(plateW, plateH)))

            let text = Text(verbatim: w.text).font(p.font)
            let textWidth = w.width

            ctx.drawLayer { layer in
                layer.translateBy(x: wordCenter.x, y: wordCenter.y)
                layer.rotate(by: .radians(roll))
                layer.concatenate(CGAffineTransform(a: 1, b: CGFloat(shear * 0.12), c: CGFloat(shear), d: 1, tx: 0, ty: 0))
                layer.scaleBy(x: CGFloat(scale), y: CGFloat(scale))

                // Chromatic ghosts exist only during the arrival / departure dash.
                let dash = max(1 - enterEase, exitEase)
                let chroma = dash * dash * fs * 0.075 * motion
                if chroma > 0.35 {
                    let ghostA = alpha * (0.22 + 0.28 * dash)
                    var ca = layer
                    ca.translateBy(x: CGFloat(-chroma), y: 0)
                    ca.draw(text.foregroundStyle(ice.alpha(ghostA).color), at: .zero, anchor: .center)
                    var cb = layer
                    cb.translateBy(x: CGFloat(chroma), y: -CGFloat(chroma * 0.22))
                    cb.draw(text.foregroundStyle(hot.mix(white, 0.2).alpha(ghostA * 0.92).color), at: .zero, anchor: .center)
                }

                // Unlit silhouette, then the ignited white-hot face with one soft halo layer.
                let unlit = cool.mix(ice, 0.34)
                layer.draw(text.foregroundStyle(unlit.alpha(alpha * (0.46 + 0.18 * lit)).color), at: .zero, anchor: .center)

                let glowColor = hot.mix(ice, 0.22).mix(white, 0.35)
                layer.drawLayer { g in
                    g.addFilter(.shadow(color: glowColor.alpha(0.78 * (0.45 + 0.55 * lit)).color, radius: fs * (0.28 + 0.12 * lit)))
                    g.draw(text.foregroundStyle(env.colors.text.mix(white, 0.72).alpha(alpha * (0.55 + 0.42 * lit)).color),
                           at: .zero, anchor: .center)
                }

                // Crisp face pass: pure white enough to read against the warp at any scale.
                layer.draw(text.foregroundStyle(white.mix(env.colors.text, 0.10).alpha(alpha * (0.64 + 0.34 * lit)).color),
                           at: .zero, anchor: .center)

                // Holographic sight line under the title.
                let halfLine = min(W * 0.36, max(textWidth * 0.52, fs * 1.45))
                var rule = Path()
                rule.move(to: CGPoint(x: -halfLine, y: fs * 0.62))
                rule.addLine(to: CGPoint(x: halfLine, y: fs * 0.62))
                layer.stroke(rule, with: .linearGradient(
                    Gradient(colors: [.clear, ice.alpha(alpha * 0.30).color,
                                      white.alpha(alpha * (0.34 + 0.24 * lit)).color,
                                      hot.alpha(alpha * 0.28).color, .clear]),
                    startPoint: CGPoint(x: -halfLine, y: fs * 0.62),
                    endPoint: CGPoint(x: halfLine, y: fs * 0.62)),
                    style: StrokeStyle(lineWidth: max(0.7, 1.05 * u), lineCap: .round))

                // Small sight ticks at either end of the rule.
                for side in [-1.0, 1.0] {
                    var tick = Path()
                    tick.move(to: CGPoint(x: side * halfLine, y: fs * 0.54))
                    tick.addLine(to: CGPoint(x: side * halfLine, y: fs * 0.70))
                    layer.stroke(tick, with: .color(ice.alpha(alpha * 0.34).color),
                                 style: StrokeStyle(lineWidth: max(0.6, 0.9 * u), lineCap: .round))
                }
            }
        }

        // Rim vignette, then the cockpit HUD.
        ctx.fill(Path(rect), with: .radialGradient(
            Gradient(colors: [.clear, .clear, RGBA(0, 0, 0, 0.30).color, RGBA(0, 0, 0, 0.66).color]),
            center: center, startRadius: min(W, H) * 0.30, endRadius: max(W, H) * 0.70))
        drawHUD(p, cam: cam, t: t, env: env, W: W, H: H, center: center, pulse: pulse, ice: ice, hot: hot, white: white, ctx: &ctx)
    }

    // MARK: - Warp stars

    @MainActor
    private func drawStars(_ p: Prepared, cam: Camera, t: Double, env: StyleEnvironment, rush: Double,
                           ice: RGBA, hot: RGBA, violet: RGBA, white: RGBA, detail: Double,
                           ctx: inout GraphicsContext) {
        let u = p.unit
        let W = p.width, H = p.height
        let margin: Double = 90
        let motion = env.reduceMotion ? 0.16 : 1.0
        for s in p.stars {
            let speedScale = (0.34 + 0.52 * s.speed) * (0.76 + 0.38 * rush) * motion
            let flow = Self.frac(s.phase + t * speedScale)
            // 0 = far end of the corridor, 1 = at the camera.
            let zHead = 0.38 + 6.0 * (1 - flow)
            let trail = min(0.20, (0.045 + 0.075 * s.speed) * (0.82 + 0.45 * rush))
            let flowTail = max(0, flow - trail)
            let zTail = 0.38 + 6.0 * (1 - flowTail)
            let xw = cos(s.angle) * s.radius
            let yw = sin(s.angle) * s.radius
            guard let head = cam.project(xw, yw, zHead), let tail = cam.project(xw, yw, zTail) else { continue }
            if (head.point.x < -margin && tail.point.x < -margin) ||
               (head.point.x > W + margin && tail.point.x > W + margin) ||
               (head.point.y < -margin && tail.point.y < -margin) ||
               (head.point.y > H + margin && tail.point.y > H + margin) { continue }

            let fadeIn = smoothstep(0.0, 0.07, flow)
            let fadeOut = 1 - smoothstep(0.88, 0.995, flow)
            let nearK = 1 - smoothstep(0.9, 6.2, zHead)
            let alpha = fadeIn * fadeOut * s.brightness * (0.15 + 0.70 * nearK)
            guard alpha > 0.008 else { continue }
            let tint = ice.mix(hot, s.heat * 0.56).mix(white, 0.10 + 0.12 * nearK)
            let width = max(0.55, (0.42 + 1.10 * s.size) * max(u, 0.55) * (0.50 + 1.05 * nearK))

            var streak = Path()
            streak.move(to: tail.point)
            streak.addLine(to: head.point)
            // Soft outer warp trail on the brightest near stars.
            if nearK > 0.36, s.brightness > 0.54 {
                let violetTint = violet.mix(ice, 0.35)
                ctx.stroke(streak, with: .color(violetTint.alpha(alpha * 0.16).color),
                           style: StrokeStyle(lineWidth: width * 3.0, lineCap: .round))
            }
            ctx.stroke(streak, with: .color(tint.alpha(alpha * 0.88).color),
                       style: StrokeStyle(lineWidth: width, lineCap: .round))
            if nearK > 0.50, s.brightness > 0.50 {
                let coreR = width * (1.10 + 0.55 * nearK)
                let core = Path(ellipseIn: CGRect(x: head.point.x - coreR, y: head.point.y - coreR,
                                                  width: coreR * 2, height: coreR * 2))
                ctx.fill(core, with: .color(white.mix(tint, 0.22).alpha(min(1, alpha * 1.25)).color))
                if nearK > 0.72, s.brightness > 0.72, detail > 0.6 {
                    let arm = width * 4.0
                    var cross = Path()
                    cross.move(to: CGPoint(x: head.point.x - arm, y: head.point.y))
                    cross.addLine(to: CGPoint(x: head.point.x + arm, y: head.point.y))
                    cross.move(to: CGPoint(x: head.point.x, y: head.point.y - arm * 0.55))
                    cross.addLine(to: CGPoint(x: head.point.x, y: head.point.y + arm * 0.55))
                    ctx.stroke(cross, with: .color(tint.alpha(alpha * 0.48).color),
                               style: StrokeStyle(lineWidth: max(0.45, width * 0.42), lineCap: .round))
                }
            }
        }
    }

    // MARK: - Jump gates

    @MainActor
    private func drawGates(_ p: Prepared, cam: Camera, t: Double, env: StyleEnvironment, rush: Double, detail: Double,
                           ice: RGBA, hot: RGBA, white: RGBA, ctx: inout GraphicsContext) {
        let u = p.unit
        let count = env.reduceMotion ? 3 : (env.lowPower ? 4 : 5)
        let flow = env.reduceMotion ? 0.025 : 0.052 + 0.020 * rush
        for i in 0..<count {
            let seed = Double(i) * 1.731
            let phase = Self.frac(Double(i) / Double(count) + t * flow + 0.06)
            let z = 0.52 + 5.8 * (1 - phase)
            let fade = smoothstep(0, 0.12, phase) * (1 - smoothstep(0.74, 1.0, phase))
            guard fade > 0.006 else { continue }
            let nearK = smoothstep(0.35, 1.0, phase)
            let sides = 12
            let baseRadius = 1.42 + 0.08 * sin(seed + t * 0.2)
            let spin = seed * 0.45 + (Double(i % 2 == 0 ? 1 : -1)) * t * 0.055
            let tint = i % 2 == 0 ? ice.mix(white, 0.25) : hot.mix(white, 0.18)

            guard let ring = Self.polygon(cam: cam, radius: baseRadius, z: z, sides: sides, rotation: spin) else { continue }
            let lineW = max(0.55, (0.70 + 2.05 * nearK) * max(u, 0.55))
            if nearK > 0.25 {
                ctx.stroke(ring.path, with: .color(tint.alpha(0.11 * fade).color),
                           style: StrokeStyle(lineWidth: lineW * 4.4, lineJoin: .round))
            }
            ctx.stroke(ring.path, with: .color(tint.alpha((0.23 + 0.28 * nearK) * fade).color),
                       style: StrokeStyle(lineWidth: lineW, lineJoin: .round))

            // Dashed inner ring: half-radius segments that counter-rotate.
            guard let inner = Self.polygon(cam: cam, radius: baseRadius * 0.83, z: z, sides: 24, rotation: -spin * 0.6 + 0.12) else { continue }
            var dashes = Path()
            for k in stride(from: 0, to: 24, by: 2) {
                let a = inner.points[k]
                let b = inner.points[(k + 1) % 24]
                dashes.move(to: a)
                dashes.addLine(to: b)
            }
            ctx.stroke(dashes, with: .color(ice.mix(tint, 0.3).alpha(0.34 * fade * (0.6 + 0.4 * nearK)).color),
                       style: StrokeStyle(lineWidth: max(0.5, lineW * 0.62), lineCap: .round))

            // Luminous nodes on every third corner, biggest on the near gates.
            let nodeR = max(0.8, (1.05 + 1.75 * nearK) * max(u, 0.55))
            var nodes = Path()
            for k in stride(from: 0, to: sides, by: 3) {
                let q = ring.points[k]
                nodes.addEllipse(in: CGRect(x: q.x - nodeR, y: q.y - nodeR, width: nodeR * 2, height: nodeR * 2))
            }
            ctx.fill(nodes, with: .color(white.mix(tint, 0.25).alpha((0.42 + 0.32 * nearK) * fade).color))

            // One broken inner arc gives each gate a sense of machinery spinning.
            if detail > 0.6, let chevron = Self.polygon(cam: cam, radius: baseRadius * 0.94, z: z, sides: 48,
                                                       rotation: spin * 1.6 + seed) {
                let start = Int((seed * 9).rounded()) % 36
                var arc = Path()
                for k in 0...5 {
                    let q = chevron.points[(start + k) % 48]
                    if k == 0 { arc.move(to: q) } else { arc.addLine(to: q) }
                }
                ctx.stroke(arc, with: .color(tint.alpha(0.42 * fade).color),
                           style: StrokeStyle(lineWidth: max(0.7, lineW * 0.9), lineCap: .round, lineJoin: .round))
            }
        }
    }

    private static func polygon(cam: Camera, radius: Double, z: Double, sides: Int, rotation: Double)
        -> (points: [CGPoint], path: Path)? {
        var pts: [CGPoint] = []
        pts.reserveCapacity(sides)
        for k in 0..<sides {
            let a = rotation + 2 * .pi * Double(k) / Double(sides)
            guard let q = cam.project(cos(a) * radius, sin(a) * radius, z) else { return nil }
            pts.append(q.point)
        }
        guard let first = pts.first else { return nil }
        var path = Path()
        path.move(to: first)
        for q in pts.dropFirst() { path.addLine(to: q) }
        path.closeSubpath()
        return (pts, path)
    }

    // MARK: - Lens halo

    private static func ellipseArc(center: CGPoint, rx: Double, ry: Double, from: Double, to: Double,
                                   rotation: Double, steps: Int = 28) -> Path {
        var path = Path()
        let cr = cos(rotation), sr = sin(rotation)
        for i in 0...steps {
            let a = from + (to - from) * Double(i) / Double(steps)
            let x = cos(a) * rx, y = sin(a) * ry
            let pt = CGPoint(x: center.x + x * cr - y * sr, y: center.y + x * sr + y * cr)
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        return path
    }

    @MainActor
    private func drawLens(_ p: Prepared, cam: Camera, t: Double, env: StyleEnvironment, center: CGPoint, pulse: Double,
                          ice: RGBA, hot: RGBA, violet: RGBA, white: RGBA, reduce: Bool, ctx: inout GraphicsContext) {
        let u = p.unit, fs = p.fontSize
        let rx = fs * 3.25 + pulse * fs * 0.16
        let ry = fs * 1.30 + pulse * fs * 0.07
        let baseRot = cam.roll * 0.35 + sin(t * 0.23) * 0.045
        for i in 0..<3 {
            let k = 1 - Double(i) * 0.17
            let rot = baseRot + Double(i) * 0.16
            let ellipse = Self.ellipseArc(center: center, rx: rx * k, ry: ry * k, from: 0, to: 2 * .pi, rotation: rot, steps: 64)
            ctx.stroke(ellipse, with: .color(ice.alpha((0.09 + 0.04 * Double(2 - i)) * (0.8 + 0.4 * min(pulse, 1))).color),
                       style: StrokeStyle(lineWidth: max(0.55, (0.7 + 0.35 * Double(2 - i)) * u)))
            if reduce { continue }
            let arcs = i == 0 ? 3 : 2
            for j in 0..<arcs {
                let speed = (i % 2 == 0 ? 1.0 : -0.78) * (0.22 + 0.12 * Double(j))
                let start = t * speed + Double(j) * (2 * .pi / Double(arcs)) + Double(i) * 0.9
                let span = 0.52 + 0.18 * Double(j)
                let arc = Self.ellipseArc(center: center, rx: rx * k, ry: ry * k, from: start, to: start + span,
                                          rotation: rot, steps: 16)
                let tint = i == 0 && j == 1 ? hot.mix(white, 0.35) : (j == 0 ? ice : violet.mix(white, 0.15))
                ctx.stroke(arc, with: .color(tint.alpha((0.34 - 0.07 * Double(i)) * (0.78 + 0.40 * min(pulse, 1))).color),
                           style: StrokeStyle(lineWidth: max(0.9, (1.20 + 0.55 * Double(arcs - j)) * u), lineCap: .round))
            }
        }
        // Thin aperture ticks on the lens axes.
        var ticks = Path()
        let tickR = fs * 2.10
        for a in [0.0, .pi, .pi / 2, -.pi / 2] {
            let long = (a == 0 || a == .pi)
            let outer = long ? tickR * 1.24 : tickR * 0.78
            let inner = long ? tickR * 1.08 : tickR * 0.69
            ticks.move(to: CGPoint(x: center.x + cos(a) * inner, y: center.y + sin(a) * inner))
            ticks.addLine(to: CGPoint(x: center.x + cos(a) * outer, y: center.y + sin(a) * outer))
        }
        ctx.stroke(ticks, with: .color(ice.alpha(0.22 + 0.10 * min(pulse, 1)).color),
                   style: StrokeStyle(lineWidth: max(0.55, 0.9 * u), lineCap: .round))
    }

    // MARK: - Warp vortex storm

    @MainActor
    private func drawVortex(_ p: Prepared, t: Double, env: StyleEnvironment, center: CGPoint, pulse: Double,
                            turn: Double, rush: Double, fs: Double, W: Double, H: Double,
                            ice: RGBA, hot: RGBA, violet: RGBA, white: RGBA, detail: Double,
                            ctx: inout GraphicsContext) {
        let u = p.unit
        let reduce = env.reduceMotion
        let motion = reduce ? 0.22 : 1.0
        let energy = min(1.8, 0.35 + pulse * 0.95 + abs(turn) * 0.35)
        let minDim = min(W, H)
        let maxDim = max(W, H)
        let calm = max(minDim * 0.36, fs * 3.1)

        // 1. Plasma ribbons: five glowing spiral arms winding out from the tunnel throat.
        let armCount = reduce ? 3 : 5
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            l.addFilter(.blur(radius: 7 * max(u, 0.55)))
            for arm in 0..<armCount {
                let base = Double(arm) * (2 * .pi / Double(armCount)) + t * (0.34 + 0.10 * Double(arm % 2 == 0 ? 1 : -1)) * motion
                var path = Path()
                var first = true
                let steps = 34
                for k in 0...steps {
                    let f = Double(k) / Double(steps)
                    let radius = fs * 2.15 + pow(f, 1.28) * maxDim * 0.72
                    let angle = base + f * 2.1 * (arm % 2 == 0 ? 1 : -1)
                    let x = center.x + cos(angle) * radius * 1.20
                    let y = center.y + sin(angle) * radius * 0.62
                    let pt = CGPoint(x: x, y: y)
                    if first { path.move(to: pt); first = false } else { path.addLine(to: pt) }
                }
                let cols: [Color]
                switch arm % 3 {
                case 0: cols = [hot.alpha(0.0).color, hot.mix(white, 0.25).alpha(0.20 * energy).color, violet.alpha(0.04).color]
                case 1: cols = [ice.alpha(0.0).color, ice.mix(white, 0.3).alpha(0.18 * energy).color, hot.alpha(0.04).color]
                default: cols = [violet.alpha(0.0).color, violet.mix(hot, 0.35).alpha(0.20 * energy).color, ice.alpha(0.03).color]
                }
                l.stroke(path, with: .linearGradient(Gradient(colors: cols), startPoint: center,
                                                     endPoint: CGPoint(x: center.x + CGFloat(cos(base) * maxDim), y: center.y + CGFloat(sin(base) * maxDim * 0.6))),
                         style: StrokeStyle(lineWidth: (2.2 + 3.4 * Double(arm % 2)) * max(u, 0.6), lineCap: .round))
            }
        }

        // 2. Speed lines and ion particles streaking around the frame edges.
        let streakCount = reduce ? 20 : Int((env.lowPower ? 44 : (env.surface == .fullScreen ? 92 : 68)) * detail)
        var streaks = Path()
        var streaksHot = Path()
        for i in 0..<streakCount {
            let (a, b, c) = hash3(i, 13, 91, p.seed)
            let ang = a * 2 * .pi + t * (0.05 + 0.10 * b) * motion
            let flow = Self.frac(b + t * (0.16 + 0.22 * c) * (0.55 + rush * 0.75) * motion)
            let rx = W * 0.5, ry = H * 0.52
            let r0 = 0.48 + 0.30 * flow
            let r1 = r0 + 0.035 + 0.09 * flow * (0.45 + rush * 0.75)
            let c0 = CGPoint(x: center.x + cos(ang) * rx * r0, y: center.y + sin(ang) * ry * r0)
            let c1 = CGPoint(x: center.x + cos(ang) * rx * r1, y: center.y + sin(ang) * ry * r1)
            guard abs(c0.x - center.x) > fs * 2.8 || abs(c0.y - center.y) > fs * 1.6 else { continue }
            var seg = Path(); seg.move(to: c0); seg.addLine(to: c1)
            if c > 0.55 { streaksHot.addPath(seg) } else { streaks.addPath(seg) }
        }
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            l.stroke(streaks, with: .color(ice.alpha((0.20 + 0.26 * min(pulse, 1.4))).color),
                     style: StrokeStyle(lineWidth: max(0.55, 1.0 * u), lineCap: .round))
            l.stroke(streaksHot, with: .color(hot.mix(white, 0.35).alpha((0.22 + 0.34 * min(pulse, 1.4))).color),
                     style: StrokeStyle(lineWidth: max(0.65, 1.25 * u), lineCap: .round))
        }

        // 3. Crystalline warp debris tumbling past in the outer corridor.
        let shardCount = reduce ? 6 : (env.lowPower ? 12 : 20)
        for i in 0..<shardCount {
            let (a, b, c) = hash3(i, 29, 53, p.seed)
            let cycle = Self.frac(b + t * (0.065 + 0.075 * a) * (0.55 + rush * 0.55) * motion)
            let ang = a * 2 * .pi + cycle * (0.55 + 0.35 * c) + t * 0.04 * motion
            let orbit = 0.48 + 0.56 * cycle
            let px = center.x + cos(ang) * W * 0.52 * orbit
            let py = center.y + sin(ang) * H * 0.50 * orbit
            guard px > -40, px < W + 40, py > -40, py < H + 40 else { continue }
            if hypot(px - center.x, py - center.y) < calm * 0.92 { continue }
            let size = (fs * 0.09 + fs * 0.22 * c) * (0.45 + 0.95 * cycle)
            let rot = a * 6.283 + t * (0.55 + 0.8 * b) * motion
            var shard = Path()
            shard.move(to: CGPoint(x: -size * 1.15, y: 0))
            shard.addLine(to: CGPoint(x: -size * 0.15, y: -size * 0.62))
            shard.addLine(to: CGPoint(x: size * 1.30, y: -size * 0.08))
            shard.addLine(to: CGPoint(x: size * 0.20, y: size * 0.68))
            shard.closeSubpath()
            let placed = shard.applying(CGAffineTransform(rotationAngle: rot).translatedBy(x: px, y: py))
            let tint = i % 3 == 0 ? hot.mix(white, 0.25) : (i % 3 == 1 ? ice : violet.mix(white, 0.15))
            let alpha = clamp01(0.20 + 0.62 * cycle) * (0.55 + 0.45 * detail)
            ctx.fill(placed, with: .color(tint.alpha(alpha * 0.70).color))
            ctx.stroke(placed, with: .color(white.mix(tint, 0.25).alpha(alpha * 0.85).color),
                       style: StrokeStyle(lineWidth: max(0.5, 0.75 * u), lineJoin: .round))
            // A short ion tail behind the shard.
            var tail = Path()
            tail.move(to: CGPoint(x: px, y: py))
            tail.addLine(to: CGPoint(x: px - cos(ang) * size * 3.2, y: py - sin(ang) * size * 2.0))
            ctx.stroke(tail, with: .color(tint.alpha(alpha * 0.30).color),
                       style: StrokeStyle(lineWidth: max(0.5, 0.85 * u), lineCap: .round))
        }

        // 4. Lightning arcs jumping between the frame edges on strong word pulses.
        if !reduce, pulse > 0.10 {
            ctx.drawLayer { l in
                l.blendMode = .plusLighter
                l.addFilter(.blur(radius: 3.2 * max(u, 0.6)))
                for arc in 0..<4 {
                    let seed = arc * 97 + 11
                    let (a, b, c) = hash3(seed, 7, 43, p.seed)
                    let topSide = arc % 2 == 0
                    let startX = W * (topSide ? (0.02 + 0.22 * a) : (0.76 + 0.22 * a))
                    let startY = topSide ? Double(env.topInset) + H * (0.08 + 0.20 * b) : H * (0.62 + 0.30 * b)
                    let dirX = topSide ? 1.0 : -1.0
                    var bolt = Path()
                    var x = startX, y = startY
                    bolt.move(to: CGPoint(x: x, y: y))
                    let steps = 6
                    for k in 1...steps {
                        let f = Double(k) / Double(steps)
                        let jitter = (hash3(seed + k, 3, 19, p.seed).0 - 0.5) * minDim * 0.085
                        x = startX + dirX * minDim * 0.16 * f + jitter * 0.4
                        y = startY + (0.5 - c) * minDim * 0.18 * f + jitter
                        bolt.addLine(to: CGPoint(x: x, y: y))
                    }
                    l.stroke(bolt, with: .color(ice.mix(white, 0.55).alpha(min(0.85, 0.42 * pulse)).color),
                             style: StrokeStyle(lineWidth: (1.4 + 1.3 * b) * max(u, 0.6), lineCap: .round, lineJoin: .round))
                    l.stroke(bolt, with: .color(violet.alpha(min(0.65, 0.30 * pulse)).color),
                             style: StrokeStyle(lineWidth: (3.4 + 2.0 * b) * max(u, 0.6), lineCap: .round, lineJoin: .round))
                }
            }
        }

        // 5. Chromatic shock fringes and edge glitch slivers around the lens.
        if pulse > 0.02 {
            let rx = fs * 3.5 + pulse * fs * 0.34
            let ry = fs * 1.42 + pulse * fs * 0.16
            let rot = sin(t * 0.31) * 0.12
            for (k, tint) in [ice, hot, violet].enumerated() {
                let off = (Double(k) - 1.0) * fs * 0.12 * min(pulse, 1.4)
                let fx = Self.ellipseArc(center: CGPoint(x: center.x + off, y: center.y), rx: rx, ry: ry,
                                         from: -.pi, to: .pi, rotation: rot, steps: 58)
                ctx.stroke(fx, with: .color(tint.alpha((0.12 + 0.22 * min(pulse, 1.3)) * (0.7 + 0.15 * Double(k))).color),
                           style: StrokeStyle(lineWidth: max(0.55, 1.0 * u), lineCap: .round))
            }
            // Horizontal lens flare beads along the flare axis.
            for i in 0..<7 {
                let f = Double(i) / 6.0
                let side = i % 2 == 0 ? 1.0 : -1.0
                let dist = fs * (1.7 + 4.2 * f + 1.4 * min(pulse, 1.3))
                let bx = center.x + side * dist
                let r = fs * (0.045 + 0.075 * pow(f, 1.4)) * (0.65 + 0.55 * min(pulse, 1.3))
                let tint = i % 3 == 0 ? hot : (i % 3 == 1 ? ice : violet)
                ctx.fill(FX.circle(CGPoint(x: bx, y: center.y + sin(t * 0.6 + Double(i)) * fs * 0.1),
                                   r * 2.1),
                         with: .radialGradient(Gradient(colors: [tint.alpha(0.34 * min(pulse, 1.3)).color, .clear]),
                                               center: CGPoint(x: bx, y: center.y), startRadius: 0, endRadius: r * 2.1))
                ctx.fill(FX.circle(CGPoint(x: bx, y: center.y), r * 0.5),
                         with: .color(white.mix(tint, 0.3).alpha(0.55 * min(pulse, 1.3)).color))
            }
            // Edge scan glitches, tucked against the left and right edges.
            for g in 0..<6 {
                let (a, b, _) = hash3(g, 41, 63, p.seed)
                let appear = Self.frac(a + t * (0.70 + 0.5 * b))
                guard appear < 0.30 * min(pulse, 1.4) else { continue }
                let wBar = W * (0.045 + 0.11 * b)
                let yBar = Double(env.topInset) + (H - Double(env.topInset)) * (0.18 + 0.66 * hash3(g, 3, 17, p.seed).0)
                let xBar = g % 2 == 0 ? 0.0 : W - wBar
                let tint = g % 3 == 0 ? ice : (g % 3 == 1 ? hot : violet)
                ctx.fill(Path(CGRect(x: xBar, y: yBar, width: wBar, height: max(1.2, 2.2 * u))),
                         with: .linearGradient(Gradient(colors: [tint.alpha(0.34 * min(pulse, 1.4)).color, .clear]),
                                               startPoint: CGPoint(x: xBar, y: yBar), endPoint: CGPoint(x: xBar + wBar, y: yBar)))
            }
        }
    }

    // MARK: - Cockpit HUD

    @MainActor
    private func drawHUD(_ p: Prepared, cam: Camera, t: Double, env: StyleEnvironment, W: Double, H: Double,
                         center: CGPoint, pulse: Double, ice: RGBA, hot: RGBA, white: RGBA, ctx: inout GraphicsContext) {
        let u = p.unit
        let inset = max(14 * u, 12)
        let topY = Double(env.topInset) + inset + max(8 * u, 7)
        let hudColor = ice.mix(white, 0.22)

        // Corner brackets.
        let arm = max(12 * u, 10)
        var brackets = Path()
        for (sx, sy, x, y) in [(1.0, 1.0, inset, topY), (-1.0, 1.0, W - inset, topY),
                               (1.0, -1.0, inset, H - inset), (-1.0, -1.0, W - inset, H - inset)] {
            brackets.move(to: CGPoint(x: x + sx * arm, y: y))
            brackets.addLine(to: CGPoint(x: x, y: y))
            brackets.addLine(to: CGPoint(x: x, y: y + sy * arm * 0.72))
        }
        ctx.stroke(brackets, with: .color(hudColor.alpha(0.30).color),
                   style: StrokeStyle(lineWidth: max(0.7, 1.0 * u), lineCap: .round, lineJoin: .round))

        // Edge range ticks.
        var ticks = Path()
        let tickGap = max(13 * u, 10)
        let midY = center.y
        for k in -3...3 {
            let len = (k == 0 ? 10.0 : 5.5) * max(u, 0.7)
            let y = midY + Double(k) * tickGap
            ticks.move(to: CGPoint(x: inset, y: y))
            ticks.addLine(to: CGPoint(x: inset + len, y: y))
            ticks.move(to: CGPoint(x: W - inset, y: y))
            ticks.addLine(to: CGPoint(x: W - inset - len, y: y))
        }
        ctx.stroke(ticks, with: .color(hudColor.alpha(0.22).color),
                   style: StrokeStyle(lineWidth: max(0.55, 0.8 * u), lineCap: .round))

        // Telemetry text sits in the corners, far from the lyric.
        let font = Font.system(size: max(8, 10.5 * u), weight: .semibold, design: .monospaced)
        let progress = clamp01(t / max(p.duration, 1))
        let jump = String(format: "JUMP %03d  //  WARP %.2fc", Int(progress * 100), 0.62 + 0.31 * min(1.0, 0.4 + pulse * 0.5))
        ctx.draw(Text(jump).font(font).foregroundColor(hudColor.alpha(0.42).color),
                 at: CGPoint(x: inset + arm + 10 * u, y: topY + 2 * u), anchor: .topLeading)
        ctx.draw(Text(String(format: "VECTOR %+.2f", cam.roll)).font(font).foregroundColor(hudColor.alpha(0.32).color),
                 at: CGPoint(x: W - inset - arm - 10 * u, y: topY + 2 * u), anchor: .topTrailing)

        // Bottom progress rail.
        let railW = min(W * 0.24, max(180 * u, 140))
        let railY = H - inset - 2 * u
        var rail = Path()
        rail.move(to: CGPoint(x: center.x - railW / 2, y: railY))
        rail.addLine(to: CGPoint(x: center.x + railW / 2, y: railY))
        ctx.stroke(rail, with: .color(hudColor.alpha(0.18).color),
                   style: StrokeStyle(lineWidth: max(0.6, 0.9 * u), lineCap: .round))
        var active = Path()
        active.move(to: CGPoint(x: center.x - railW / 2, y: railY))
        active.addLine(to: CGPoint(x: center.x - railW / 2 + railW * progress, y: railY))
        ctx.stroke(active, with: .color(hot.mix(white, 0.35).alpha(0.70).color),
                   style: StrokeStyle(lineWidth: max(0.8, 1.35 * u), lineCap: .round))
        let marker = Path(ellipseIn: CGRect(x: center.x - railW / 2 + railW * progress - 2.2 * u, y: railY - 2.2 * u,
                                            width: 4.4 * u, height: 4.4 * u))
        ctx.fill(marker, with: .color(white.alpha(0.86).color))
    }
}
