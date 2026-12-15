import SwiftUI
import AppKit

/// Hyperspace: a wormhole voyage where every lyric word arrives as a huge, front-facing title.
/// The whole tunnel banks and rolls into each turn, stars streak past in 3D, rings and spokes
/// twist through the album palette, and the incoming word ignites in white-hot light before it
/// settles. Pure function of song time: geometry is deterministic and cached in prepare().
struct HyperspaceStyle: LyricStyle {
    struct Word: Sendable {
        let text: String
        let start: Double
        let end: Double
        let nextStart: Double?
        let turnDir: Double
        let fit: Double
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
        let firstStart: Double
        let lastEnd: Double
    }

    static let enterLead = 0.48
    static let enterTime = 0.52
    static let exitTime = 0.34

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let unit = max(min(W / 1512, H / 560, Double(env.maxContentScale)), 0.18)
        let fontSize = max(18, min(W * 0.17, H * 0.21, 112 * unit * Double(env.sizeScale)))
        let ns = env.font.nsFont(size: CGFloat(fontSize))
        let font = Font(ns as CTFont)

        // Flatten the song into one sequence of big word turns. A line with only plain text
        // still becomes one turn, so the style is useful even without word timing.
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

        var words: [Word] = []
        words.reserveCapacity(raw.count)
        for (i, item) in raw.enumerated() {
            let next = i + 1 < raw.count ? raw[i + 1].start : nil
            let width = Double(measure(item.text, ns).width)
            let fit = min(1, (W * 0.84) / max(width, 1))
            let dir = (i % 2 == 0 ? 1.0 : -1.0) * (i % 4 < 2 ? 1.0 : 0.82)
            words.append(Word(text: item.text, start: item.start, end: item.end,
                              nextStart: next, turnDir: dir, fit: fit, seed: Double(i) * 1.618))
        }

        var rng = SeededRandom(env.seed, 0x48595045)
        let count = env.reduceMotion ? 90 : (env.surface == .fullScreen ? 220 : 140)
        let stars = (0..<count).map { _ -> Star in
            Star(angle: rng.range(0, 2 * .pi),
                 radius: 0.22 + 1.60 * sqrt(rng.unit()),
                 phase: rng.unit(),
                 speed: rng.range(0.075, 0.185),
                 size: rng.range(0.50, 2.25),
                 heat: rng.unit(),
                 brightness: rng.range(0.42, 1.0))
        }

        let firstStart = raw.first?.start ?? 0
        let lastEnd = raw.map(\.end).max() ?? 0
        return Prepared(words: words, stars: stars, font: font, fontSize: fontSize, unit: unit,
                        width: W, height: H, firstStart: firstStart, lastEnd: lastEnd)
    }

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas { ctx, size in
            draw(p, t: t, env: env, ctx: &ctx, size: size)
        }
        .clipped()
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        guard !p.words.isEmpty else { return .idle(until: nil) }
        if t < p.firstStart - Self.enterLead - 0.10 { return .idle(until: p.firstStart - Self.enterLead - 0.10) }
        if t > p.lastEnd + Self.exitTime + 0.65 { return .idle(until: nil) }
        if env.reduceMotion { return .animating(fps: 30) }
        return .animating(fps: env.lowPower ? 60 : 120)
    }

    // MARK: - Camera and timing

    private struct Camera {
        let cx, cy, focal, roll, yaw, pitch: Double

        func project(_ x: Double, _ y: Double, _ z: Double) -> (point: CGPoint, depth: Double)? {
            let cr = cos(roll), sr = sin(roll)
            let xr = x * cr - y * sr
            let yr = x * sr + y * cr
            let cyaw = cos(yaw), syaw = sin(yaw)
            let x1 = xr * cyaw + z * syaw
            let z1 = -xr * syaw + z * cyaw
            let cp = cos(pitch), sp = sin(pitch)
            let y2 = yr * cp - z1 * sp
            let z2 = yr * sp + z1 * cp
            guard z2 > 0.14 else { return nil }
            let s = focal / z2
            return (CGPoint(x: cx + x1 * s, y: cy + y2 * s), z2)
        }
    }

    private static func frac(_ x: Double) -> Double { x - floor(x) }
    private static func easeOutCubic(_ x: Double) -> Double { let u = 1 - clamp01(x); return 1 - u * u * u }
    private static func easeInOutCubic(_ x: Double) -> Double {
        let u = clamp01(x)
        return u < 0.5 ? 4 * u * u * u : 1 - pow(-2 * u + 2, 3) / 2
    }
    private static func easeOutBack(_ x: Double) -> Double {
        let u = clamp01(x); let s = 1.30
        let v = u - 1
        return 1 + v * v * ((s + 1) * v + s)
    }
    private static func exitStart(_ w: Word) -> Double {
        let natural = w.nextStart.map { max(w.end - 0.10, min(w.end + 0.42, $0 - 0.24)) } ?? (w.end + 0.38)
        return max(w.start + 0.13, natural)
    }

    /// The camera banks into each word's arrival, then settles front-facing while it is sung.
    private static func camera(at t: Double, p: Prepared, env: StyleEnvironment, wordPulse: inout Double) -> Camera {
        let motion = env.reduceMotion ? 0.22 : 1.0
        var roll = 0.0, yaw = 0.0, pitch = 0.0
        for w in p.words {
            let enterStart = w.start - enterLead
            guard t >= enterStart - 0.08, t <= w.end + 0.85 else { continue }
            let enter = clamp01((t - enterStart) / enterTime)
            let exitT = exitStart(w)
            let exit = easeInOutCubic((t - exitT) / exitTime)
            let residual = 1 - easeOutCubic(enter)
            let bounce = sin(min(enter, 1) * .pi) * 0.08
            roll += w.turnDir * (0.98 * residual - 0.52 * exit) * motion
            yaw += w.turnDir * (-0.36 * residual + 0.22 * exit) * motion
            pitch += (w.turnDir * 0.13 * residual + bounce * (w.turnDir > 0 ? -1 : 1)) * motion
            wordPulse += max(residual, sin(min(exit, 1) * .pi) * 0.7)
        }
        // Slow orbital drift keeps the tunnel alive between words without fighting the turns.
        roll += sin(t * 0.34) * 0.055 * motion
        yaw += sin(t * 0.22 + 1.3) * 0.040 * motion
        pitch += cos(t * 0.19 + 0.4) * 0.028 * motion

        let W = p.width, H = p.height
        let focal = min(W, H) * 0.58
        let baseX = W * 0.5
        let baseY = H * 0.5 + (env.topInset > 0 ? Double(env.topInset) * 0.06 : 0)
        let shiftX = -sin(yaw) * focal * 0.62
        let shiftY = sin(pitch) * focal * 0.46
        return Camera(cx: baseX + shiftX, cy: baseY + shiftY, focal: focal,
                      roll: min(max(roll, -1.08), 1.08),
                      yaw: min(max(yaw, -0.44), 0.44),
                      pitch: min(max(pitch, -0.30), 0.30))
    }

    // MARK: - Drawing

    @MainActor
    private func draw(_ p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext, size: CGSize) {
        let W = Double(size.width), H = Double(size.height)
        guard W > 1, H > 1 else { return }
        let unit = p.unit
        let rect = CGRect(x: 0, y: 0, width: W, height: H)
        let white = RGBA(1, 1, 1)
        let ice = RGBA(0.64, 0.84, 1.0)
        let hot = env.colors.highlight
        let cool = env.colors.secondary
        let deepA = RGBA(0.010, 0.011, 0.035).mix(hot, 0.035)
        let deepB = RGBA(0.028, 0.022, 0.082).mix(hot, 0.08)
        let deepC = RGBA(0.008, 0.012, 0.024).mix(ice, 0.035)

        // Deep-space backdrop: the tunnel lives in the album's own night, not a flat black box.
        ctx.fill(Path(rect), with: .linearGradient(
            Gradient(colors: [deepA.color, deepB.color, deepC.color]),
            startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: W, y: H)))

        var pulse = 0.0
        let cam = Self.camera(at: t, p: p, env: env, wordPulse: &pulse)
        pulse = min(pulse, 1.8)

        // Nebula haze drifting behind the tunnel.
        let hazeCount = env.reduceMotion ? 3 : 5
        for i in 0..<hazeCount {
            let phase = Double(i) * 1.7 + t * (env.reduceMotion ? 0.015 : 0.040)
            let orbit = 0.24 + 0.05 * Double(i % 3)
            let c = CGPoint(x: W * (0.5 + orbit * cos(phase) + 0.05 * sin(cam.yaw)),
                            y: H * (0.5 + orbit * sin(phase * 0.83 + 0.7) + 0.04 * sin(cam.pitch)))
            let radius = min(W, H) * (0.52 + 0.085 * Double(i)) * (1 + 0.035 * sin(t * 0.5 + Double(i)))
            let tint = i % 2 == 0 ? hot.mix(cool, 0.25) : ice.mix(hot, 0.35)
            let disc = Path(ellipseIn: CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2))
            ctx.fill(disc, with: .radialGradient(
                Gradient(colors: [tint.alpha(0.115 + 0.035 * pulse).color, cool.alpha(0.045).color, .clear]),
                center: c, startRadius: 0, endRadius: radius))
        }

        // Long guide filaments: parallel lines down the throat make the roll and bank obvious.
        let filamentCount = env.reduceMotion ? 8 : 16
        for i in 0..<filamentCount {
            let angle = Double(i) * 2 * .pi / Double(filamentCount) + t * 0.055
            let radius = 1.34 + 0.10 * sin(Double(i) * 2.1 + t * 0.4)
            let far = cam.project(cos(angle) * radius, sin(angle) * radius, 6.1)
            let near = cam.project(cos(angle) * radius, sin(angle) * radius, 0.95)
            guard let far, let near else { continue }
            var path = Path()
            path.move(to: far.point)
            path.addLine(to: near.point)
            let tint = i % 3 == 0 ? hot : ice
            ctx.stroke(path, with: .linearGradient(
                Gradient(colors: [tint.alpha(0.0).color, tint.alpha(0.24).color, tint.alpha(0.42).color]),
                startPoint: far.point, endPoint: near.point),
                style: StrokeStyle(lineWidth: max(0.55, 1.05 * unit), lineCap: .round))
        }

        // Tunnel rings, far to near. Each ring has a moving open seam so the camera roll reads.
        struct Ring { let z: Double; let index: Int; let fade: Double; let spin: Double }
        var rings: [Ring] = []
        let ringCount = env.reduceMotion ? 7 : 10
        let flow = env.reduceMotion ? 0.035 : 0.115
        for i in 0..<ringCount {
            let u = Self.frac(Double(i) / Double(ringCount) + t * flow)
            let z = 0.68 + (1 - u) * 6.0
            let fade = smoothstep(0.0, 0.08, u) * (1 - smoothstep(0.83, 1.0, u))
            rings.append(Ring(z: z, index: i, fade: fade, spin: Double(i) * 0.91 + t * 0.28))
        }
        rings.sort { $0.z > $1.z }
        for ring in rings where ring.fade > 0.005 {
            let radius = 1.34 + 0.075 * sin(Double(ring.index) * 1.8 + t * 0.8)
            let tint = hot.mix(cool, 0.38 + 0.28 * sin(Double(ring.index) * 1.3 + 1.1))
            let nearK = 1 - smoothstep(0.8, 4.8, ring.z)
            let alpha = ring.fade * (0.30 + 0.56 * nearK)
            let width = max(0.65, (1.25 + 2.1 * nearK) * unit)
            // Two arcs with seams give each ring a deliberate, rotating geometry.
            for arc in 0..<2 {
                let span = arc == 0 ? 4.35 : 1.05
                let start = ring.spin + Double(arc) * 4.55
                var path = Path()
                var started = false
                let segments = arc == 0 ? 46 : 14
                for j in 0...segments {
                    let a = start + span * Double(j) / Double(segments)
                    guard let q = cam.project(cos(a) * radius, sin(a) * radius, ring.z) else {
                        started = false; continue
                    }
                    if !started { path.move(to: q.point); started = true } else { path.addLine(to: q.point) }
                }
                if started {
                    ctx.stroke(path, with: .color(tint.alpha(alpha * 0.16).color),
                               style: StrokeStyle(lineWidth: width * 5.8, lineCap: .round))
                    ctx.stroke(path, with: .color(tint.alpha(alpha * 0.34).color),
                               style: StrokeStyle(lineWidth: width * 2.3, lineCap: .round))
                    ctx.stroke(path, with: .color(white.mix(tint, 0.62).alpha(alpha).color),
                               style: StrokeStyle(lineWidth: width, lineCap: .round))
                }
            }
        }

        // Star streaks: deterministic 3D rays that accelerate toward the lens.
        for star in p.stars {
            let u = Self.frac(star.phase + t * star.speed * (env.reduceMotion ? 0.26 : 1.0))
            let zNear = 0.34 + (1 - u) * 6.65
            let zFar = zNear + 0.34 + (1 - u) * 0.72
            let x = cos(star.angle) * star.radius
            let y = sin(star.angle) * star.radius
            guard let near = cam.project(x, y, zNear), let far = cam.project(x, y, zFar) else { continue }
            let depthFade = smoothstep(0.0, 0.10, u) * (1 - smoothstep(0.80, 1.0, u))
            guard depthFade > 0.005 else { continue }
            let nearK = smoothstep(0.48, 1.0, u)
            let tint = ice.mix(hot, star.heat * 0.62)
            let alpha = depthFade * star.brightness * (0.36 + 0.58 * nearK)
            let width = max(0.55, (0.7 + 1.45 * star.size) * unit * (0.55 + 1.25 * nearK))
            var path = Path()
            path.move(to: far.point)
            path.addLine(to: near.point)
            ctx.stroke(path, with: .color(tint.alpha(alpha * 0.78).color),
                       style: StrokeStyle(lineWidth: width, lineCap: .round))
            if nearK > 0.42, star.brightness > 0.55 {
                let coreR = width * (1.4 + 1.5 * nearK)
                let glowR = coreR * 4.2
                let core = near.point
                ctx.fill(Path(ellipseIn: CGRect(x: core.x - glowR, y: core.y - glowR, width: glowR * 2, height: glowR * 2)),
                         with: .radialGradient(
                            Gradient(colors: [tint.alpha(alpha * 0.44).color, tint.alpha(alpha * 0.12).color, .clear]),
                            center: core, startRadius: 0, endRadius: glowR))
                ctx.fill(Path(ellipseIn: CGRect(x: core.x - coreR, y: core.y - coreR, width: coreR * 2, height: coreR * 2)),
                         with: .color(white.mix(tint, 0.22).alpha(min(1, alpha * 1.15)).color))
            }
        }

        // The wormhole's white-hot throat.
        if let throat = cam.project(0, 0, 2.05) {
            let c = throat.point
            let r = min(W, H) * (0.24 + 0.025 * sin(t * 3.0) + 0.045 * pulse)
            let disc = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
            ctx.fill(disc, with: .radialGradient(
                Gradient(colors: [white.alpha(0.86).color, white.mix(hot, 0.42).alpha(0.66).color,
                                  hot.alpha(0.26).color, .clear]),
                center: c, startRadius: 0, endRadius: r))
            // Thin lens streak through the singularity.
            var streak = Path()
            streak.move(to: CGPoint(x: c.x - r * 1.8, y: c.y))
            streak.addLine(to: CGPoint(x: c.x + r * 1.8, y: c.y))
            ctx.stroke(streak, with: .linearGradient(
                Gradient(colors: [.clear, white.alpha(0.42 + 0.16 * pulse).color, .clear]),
                startPoint: CGPoint(x: c.x - r * 1.8, y: c.y),
                endPoint: CGPoint(x: c.x + r * 1.8, y: c.y)),
                style: StrokeStyle(lineWidth: max(0.7, 1.2 * unit), lineCap: .round))
        }

        // Foreground rim light: a bright arc clipped to the near edge of the lens.
        contextRimLight(&ctx, cam: cam, t: t, W: W, H: H, unit: unit, hot: hot, white: white, pulse: pulse, env: env)

        // Word turns. Draw older exiting words first, current/next on top.
        let center = CGPoint(x: cam.cx, y: cam.cy)
        for w in p.words {
            let enterStart = w.start - Self.enterLead
            let exitT = Self.exitStart(w)
            guard t >= enterStart - 0.05, t <= exitT + Self.exitTime + 0.30 else { continue }
            let enter = clamp01((t - enterStart) / Self.enterTime)
            let exit = Self.easeInOutCubic((t - exitT) / Self.exitTime)
            let enterEase = Self.easeOutCubic(enter)
            let alpha = smoothstep(0.0, 0.36, enter) * (1 - smoothstep(0.0, 0.84, exit))
            guard alpha > 0.006 else { continue }
            let motion = env.reduceMotion ? 0.25 : 1.0
            let lit = smoothstep(-0.05, 0.12, t - w.start)
            let wordRoll = w.turnDir * (0.86 * (1 - enterEase) - 0.43 * exit) * motion
                + sin(t * 0.40 + w.seed) * 0.012 * motion
            let shear = w.turnDir * (0.34 * (1 - enterEase) - 0.16 * exit) * motion
            let scale = (0.64 + 0.36 * Self.easeOutBack(enter) - 0.14 * exit) * w.fit
            let lift = (1 - enterEase) * 0.08 + exit * 0.05
            let renderScale = scale * (1 + lift)

            ctx.drawLayer { layer in
                layer.translateBy(x: center.x, y: center.y)
                layer.rotate(by: .radians(wordRoll))
                layer.concatenate(CGAffineTransform(a: 1, b: CGFloat(shear * 0.20), c: CGFloat(shear), d: 1, tx: 0, ty: 0))
                layer.scaleBy(x: CGFloat(renderScale), y: CGFloat(renderScale * (1 - 0.06 * abs(shear))))

                let text = Text(verbatim: w.text).font(p.font)
                let chroma = (1 - enterEase + exit) * 0.020 * W * motion

                // Chromatic fringe appears only during the bank, then vanishes as the word faces us.
                if chroma > 0.35 {
                    let fringeA = alpha * (0.26 + 0.26 * (1 - enterEase))
                    var ca = layer
                    ca.translateBy(x: -CGFloat(chroma), y: 0)
                    ca.draw(text.foregroundStyle(ice.alpha(fringeA).color), at: .zero, anchor: .center)
                    var cb = layer
                    cb.translateBy(x: CGFloat(chroma), y: 0)
                    cb.draw(text.foregroundStyle(hot.alpha(fringeA * 0.92).color), at: .zero, anchor: .center)
                }

                // Unlit silhouette first, then the ignited word with a white-hot halo.
                layer.draw(text.foregroundStyle(cool.mix(ice, 0.35).alpha(alpha * 0.48).color), at: .zero, anchor: .center)

                layer.drawLayer { g in
                    g.addFilter(.shadow(color: hot.alpha(alpha * (0.48 + 0.42 * lit)).color,
                                        radius: p.fontSize * 0.30))
                    g.addFilter(.shadow(color: cool.alpha(alpha * (0.26 + 0.22 * lit)).color,
                                        radius: p.fontSize * 0.62))
                    g.draw(text.foregroundStyle(env.colors.text.mix(white, 0.62).alpha(alpha * (0.42 + 0.58 * lit)).color),
                           at: .zero, anchor: .center)
                }

                // A crisp face pass keeps every letter readable over the glow.
                layer.draw(text.foregroundStyle(white.alpha(alpha * (0.30 + 0.64 * lit)).color),
                           at: .zero, anchor: .center)

                // Subtle ruled line under the title, like a cockpit sight.
                let lineW = max(p.fontSize * 1.9, 74 * p.unit)
                var rule = Path()
                rule.move(to: CGPoint(x: -lineW / 2, y: p.fontSize * 0.63))
                rule.addLine(to: CGPoint(x: lineW / 2, y: p.fontSize * 0.63))
                layer.stroke(rule, with: .linearGradient(
                    Gradient(colors: [.clear, hot.mix(white, 0.55).alpha(alpha * (0.34 + 0.30 * lit)).color, .clear]),
                    startPoint: CGPoint(x: -lineW / 2, y: p.fontSize * 0.63),
                    endPoint: CGPoint(x: lineW / 2, y: p.fontSize * 0.63)),
                    style: StrokeStyle(lineWidth: max(0.7, 1.15 * p.unit), lineCap: .round))
            }
        }

        // Vignette ties the tunnel to the screen and keeps the word plane dominant.
        let vignette = Path(rect)
        ctx.fill(vignette, with: .radialGradient(
            Gradient(colors: [.clear, .clear, RGBA(0, 0, 0, 0.44).color, RGBA(0, 0, 0, 0.82).color]),
            center: CGPoint(x: W * 0.5, y: H * 0.5),
            startRadius: min(W, H) * 0.22, endRadius: max(W, H) * 0.72))
    }

    @MainActor
    private func contextRimLight(_ ctx: inout GraphicsContext, cam: Camera, t: Double, W: Double, H: Double,
                                 unit: Double, hot: RGBA, white: RGBA, pulse: Double, env: StyleEnvironment) {
        // A near-camera crescent: bright enough to read as white-hot edge light, never covering the word.
        let radius = 1.34
        let z = 0.79
        let phase = t * 0.34 + 0.5
        var path = Path()
        var started = false
        for j in 0...44 {
            let a = phase + Double(j) * 0.14
            guard let q = cam.project(cos(a) * radius, sin(a) * radius, z) else { started = false; continue }
            if !started { path.move(to: q.point); started = true } else { path.addLine(to: q.point) }
        }
        guard started else { return }
        let alpha = env.reduceMotion ? 0.22 : 0.28 + 0.10 * pulse
        ctx.stroke(path, with: .color(white.alpha(alpha * 0.20).color),
                   style: StrokeStyle(lineWidth: max(5, 20 * unit), lineCap: .round))
        ctx.stroke(path, with: .color(white.alpha(alpha * 0.62).color),
                   style: StrokeStyle(lineWidth: max(1.2, 2.4 * unit), lineCap: .round))
        ctx.stroke(path, with: .color(hot.mix(white, 0.35).alpha(alpha * 0.46).color),
                   style: StrokeStyle(lineWidth: max(2.8, 7.0 * unit), lineCap: .round))
    }
}
