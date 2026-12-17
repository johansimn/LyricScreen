import SwiftUI
import AppKit
import CoreText

/// Web: each lyric line is spun as a living silk orb web. Every word shoots a braided radial
/// strand from the hub, lands at its tip and becomes a bright node; the sectors between landed
/// strands fill with sagging capture silk, dew and a soft wind. The web breathes, twangs when a
/// word lands, and lifts away as the next line is spun.
///
/// Pure function of song time: layout, glyph outlines, dew and motes are built once in prepare();
/// every frame is closed-form in t, and demand() lets the stage sleep between words.
struct WebStyle: LyricStyle {
    struct Spoke: Sendable {
        let angle: Double
        let length: Double
        let appear: Double               // song time the strand shoots out
        let word: Int?                   // index into Web.words, nil = silent frame strand
        let rungs: [Double]              // capture-thread radii, fraction of length, inner -> outer
    }
    struct Dew: Sendable {
        let p: CGPoint
        let r: Double
        let phase: Double
        let tint: Double
    }
    struct Mote: Sendable {
        let p: CGPoint
        let r: Double
        let phase: Double
        let tint: Double
    }
    struct Web: Sendable {
        let center: CGPoint
        let radius: Double
        let spokes: [Spoke]
        let words: [LyricWord]
        let starts: [Double]
        let labelSizes: [CGSize]
        let glyphs: [Path]               // silk letter outlines behind the labels
        let glyphWidths: [Double]
        let dew: [Dew]
        let enter: Double, exit: Double  // visibility window (exit = next line's enter)
        let phase: Double                // per-web wind phase
    }
    struct Prepared: Sendable {
        let webs: [Web]
        let font: Font
        let fontSize: Double
        let eventTimes: [Double]         // every strand/rung/label start, sorted (for demand)
        let starts: [Double]
        let silk: [Path]
        let motes: [Mote]
        let haze: CGImage?
    }

    static let shoot = 0.24              // strand flight time
    static let rungStagger = 0.045
    static let rungDraw = 0.14
    static let exitTime = 0.6

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let immersive = env.surface == .fullScreen
        let detail = env.lowPower ? 0.58 : 1.0
        let unit = max(min(env.canvas.width / 1512, env.canvas.height / 560, env.maxContentScale), 0.25)
        let size = max(9, (34 * unit * env.sizeScale).rounded())
        let ns = env.font.nsFont(size: size)
        let W = env.canvas.width, H = env.canvas.height
        var webs: [Web] = []
        var events: [Double] = []
        for (li, line) in tl.lines.enumerated() {
            var rng = SeededRandom(env.seed, UInt64(li) + 1)
            let n = line.words.count
            let count = max(n, Int((immersive ? 15 : 10) * detail))
            let base = -Double.pi / 2   // Lock word 0 cleanly to 12 o'clock (unmistakable clockwise start)
            let step = 2 * Double.pi / Double(count)
            // Word k sits clockwise on spoke slot(k); silent strands fill the gaps around it.
            let slots = (0..<n).map { Int((Double($0) * Double(count) / Double(n)).rounded(.down)) }
            var wordAt = [Int?](repeating: nil, count: count)
            for (k, s) in slots.enumerated() { wordAt[s] = k }
            let radius = min(W, H) * (immersive ? 0.34 : 0.30) * env.sizeScale.clamped(0.6, 1.33)
            let enter = line.start - 0.5
            var spokes: [Spoke] = []
            for j in 0..<count {
                let isWord = wordAt[j] != nil
                let angleJitter = (isWord && wordAt[j] == 0) ? 0.0 : rng.range(isWord ? -0.10 : -0.22, isWord ? 0.10 : 0.22) * step
                let angle = base + Double(j) * step + angleJitter
                let length = radius * rng.range(0.84, 1.08)
                let appear = wordAt[j].map { line.words[$0].start - Self.shoot } ?? (enter + 0.05 * Double(j))
                let ringCount = max(5, Int((immersive ? 13 : 8) * detail))
                let rungs = (0..<ringCount).map { m in
                    0.26 + 0.66 * Double(m) / Double(max(ringCount - 1, 1)) + rng.range(-0.025, 0.025)
                }
                spokes.append(Spoke(angle: angle, length: length, appear: appear, word: wordAt[j], rungs: rungs))
                events.append(appear)
            }
            events += line.words.map(\.end)          // glow decay after each word
            var exit = li + 1 < tl.lines.count ? tl.lines[li + 1].start - 0.5 : line.end + 4
            // The last web lifts away before the song ends (the demo loops: no cut at the wrap).
            let lastEnd = line.words.last?.end ?? line.start
            if li + 1 == tl.lines.count, tl.duration > lastEnd { exit = max(min(exit, tl.duration - Self.exitTime), lastEnd) }
            let center = CGPoint(x: W / 2 + rng.range(-0.05, 0.05) * W, y: H * 0.47 + rng.range(-0.04, 0.04) * H)
            let sizes = line.words.map { w -> CGSize in
                let m = measure(w.text, ns); return CGSize(width: m.width, height: m.ascent + m.descent)
            }
            let glyphs: [Path] = []
            let glyphWidths: [Double] = []
            var dew: [Dew] = []
            // Dew sits where capture silk meets radial silk, plus a few beads along the radials.
            for j in 0..<count {
                let a = spokes[j], b = spokes[(j + 1) % count]
                for (k, (ra, rb)) in zip(a.rungs, b.rungs).enumerated() where (j + k) % 2 == 0 {
                    let pa = CGPoint(x: cos(a.angle) * ra * a.length, y: sin(a.angle) * ra * a.length)
                    let pb = CGPoint(x: cos(b.angle) * rb * b.length, y: sin(b.angle) * rb * b.length)
                    let mid = (pa + pb) * 0.5
                    let sag = mid * (-0.07 - 0.015 * sin(Double(j) + Double(k)))
                    for f in [0.27, 0.63] {
                        let q = pa + (pb - pa) * f + sag * (1 - abs(f - 0.5) * 2)
                        dew.append(Dew(p: q, r: rng.range(0.7, 1.9), phase: rng.range(0, 6.28), tint: rng.unit()))
                    }
                }
                for f in [0.34, 0.71] {
                    let q = CGPoint(x: cos(a.angle) * a.length * f, y: sin(a.angle) * a.length * f)
                    dew.append(Dew(p: q, r: rng.range(0.55, 1.45), phase: rng.range(0, 6.28), tint: rng.unit()))
                }
            }
            webs.append(Web(center: center, radius: radius, spokes: spokes, words: line.words, starts: line.words.map(\.start),
                            labelSizes: sizes, glyphs: glyphs, glyphWidths: glyphWidths, dew: dew,
                            enter: enter, exit: exit, phase: rng.range(0, 6.28)))
            events.append(exit)
        }
        var silk = Array(repeating: Path(), count: 3)
        var rng = SeededRandom(env.seed, 0x53494C4B)
        for i in 0..<max(8, Int((immersive ? 76 : 23) * detail)) {
            let rise = rng.range(-0.48, 1.38) * H
            let drift = rng.range(-0.66, 0.66) * H
            silk[i % 3].move(to: CGPoint(x: -W * 0.07, y: rise))
            silk[i % 3].addCurve(to: CGPoint(x: W * 1.07, y: rise + drift),
                                 control1: CGPoint(x: W * 0.16, y: rise - rng.range(0.10, 0.62) * H),
                                 control2: CGPoint(x: W * 0.72, y: rise + drift + rng.range(0.16, 0.84) * H))
        }
        var moteRng = SeededRandom(env.seed, 0x4D4F5445)
        let motes = (0..<max(12, Int((immersive ? 92 : 34) * detail))).map { _ in
            Mote(p: CGPoint(x: moteRng.range(0, W), y: moteRng.range(0, H)),
                 r: moteRng.range(0.45, 1.7) * max(unit, 0.5),
                 phase: moteRng.range(0, 6.28), tint: moteRng.unit())
        }
        let haze = NebulaTexture.make(size: env.canvas, seed: env.seed ^ 0xEB551, accent: env.colors.highlight)
        return Prepared(webs: webs, font: Font(ns as CTFont), fontSize: size, eventTimes: events.sorted(),
                        starts: webs.map(\.enter), silk: silk, motes: motes, haze: haze)
    }

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas(colorMode: .extendedLinear) { ctx, _ in
            if let haze = p.haze {
                var fog = ctx
                fog.opacity = 0.61
                fog.draw(Image(decorative: haze, scale: 1), in: CGRect(origin: .zero, size: env.canvas))
            }
            // A soft moonlit pool behind the web, so the silk has atmosphere to sit in.
            let glowCenter = CGPoint(x: env.canvas.width * 0.5, y: env.canvas.height * 0.46)
            let glowR = min(env.canvas.width, env.canvas.height) * 0.62
            ctx.fill(Path(ellipseIn: CGRect(x: glowCenter.x - glowR, y: glowCenter.y - glowR,
                                            width: glowR * 2, height: glowR * 2)),
                     with: .radialGradient(Gradient(colors: [env.colors.highlight.alpha(0.075).color,
                                                             env.colors.secondary.alpha(0.035).color, .clear]),
                                           center: glowCenter, startRadius: 0, endRadius: glowR))
            for (i, filaments) in p.silk.enumerated() {
                var ribbon = ctx
                let k = Double(i + 1)
                if !env.reduceMotion { ribbon.translateBy(x: 16 * sin(t * 0.19 + k), y: 31 * cos(t * 0.23 + k)) }
                let cool = RGBA(0.46, 0.72, 0.98).mix(env.colors.highlight, k * 0.17)
                let hot = RGBA(0.87, 0.45, 0.85).mix(env.colors.highlight, 0.41)
                let ramp = Gradient(colors: [.clear, cool.alpha(0.22).color, hot.alpha(0.26).color, .clear])
                ribbon.stroke(filaments, with: .linearGradient(ramp, startPoint: .zero,
                                                                endPoint: CGPoint(x: env.canvas.width, y: env.canvas.height * 0.44)),
                              lineWidth: 0.32 + 0.20 * k)
            }
            Self.drawMotes(p.motes, t: t, env: env, ctx: &ctx)
            let current = PhoneKit.lastIndex(p.starts, atOrBefore: t)
            if current > 0 { Self.draw(p.webs[current - 1], p: p, t: t, env: env, ctx: &ctx) }
            if current >= 0 { Self.draw(p.webs[current], p: p, t: t, env: env, ctx: &ctx) }
        }
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        // Fast while a strand, rung or label is in motion; 30 fps for the wind sway; sleep otherwise.
        let busyWindow = max(Self.shoot + 0.2 + 8 * Self.rungStagger + Self.rungDraw, 0.95)
        let i = Self.lowerBound(p.eventTimes, t - busyWindow)
        if i < p.eventTimes.count, p.eventTimes[i] <= t { return .animating(fps: 120) }
        let visible = p.webs.contains { t >= $0.enter && t < $0.exit + Self.exitTime }
        if visible && !env.reduceMotion { return .animating(fps: 30) }
        return .idle(until: i < p.eventTimes.count ? p.eventTimes[i] : nil)
    }

    // MARK: Drawing

    static func draw(_ web: Web, p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        guard t >= web.enter, t < web.exit + Self.exitTime else { return }
        let c = env.colors
        let m = env.reduceMotion ? 0.0 : 1.0
        var g = ctx
        // Enter: grow from 0.9. Exit: lift, shrink and fade as the next web starts.
        let enterK = Ease.outCubic((t - web.enter) / 0.5)
        let exitK = Ease.inOutCubic((t - web.exit) / exitTime)
        let scale = (0.9 + 0.1 * enterK) * (1 - 0.08 * exitK)
        let sway = m * 0.018 * sin(2 * Double.pi * t / 6.1 + web.phase)
        g.translateBy(x: web.center.x, y: web.center.y - 36 * exitK)
        g.rotate(by: .radians(sway))
        g.scaleBy(x: scale, y: scale)
        g.opacity = enterK * (1 - exitK)

        let spokes = web.spokes
        let n = spokes.count
        let frost = c.text.mix(RGBA(0.46, 0.74, 0.93), 0.38)
        let thread = frost.mix(c.highlight, 0.20)
        let violet = RGBA(0.53, 0.42, 1).mix(c.highlight, 0.31)
        let mistR = web.radius * 1.25
        g.fill(Path(ellipseIn: CGRect(x: -mistR, y: -mistR, width: mistR * 2, height: mistR * 2)),
               with: .radialGradient(Gradient(colors: [frost.alpha(0.14).color, c.highlight.alpha(0.055).color, .clear]),
                                     center: .zero, startRadius: 0, endRadius: mistR))
        func dir(_ a: Double) -> CGPoint { CGPoint(x: cos(a), y: sin(a)) }
        func grown(_ s: Spoke) -> Double { Ease.outBack((t - s.appear) / shoot, 1.1) }

        // 1. Capture threads: a sector fills once both of its strands have landed. All rungs go in
        // one path and one stroke call.
        var rungs = Path()
        for j in 0..<n {
            let a = spokes[j], b = spokes[(j + 1) % n]
            let ready = max(a.appear, b.appear) + shoot
            guard t > ready else { continue }
            for (k, (ra, rb)) in zip(a.rungs, b.rungs).enumerated() {   // outer rung first, like a real spider
                let local = (t - ready - Double(a.rungs.count - 1 - k) * rungStagger) / rungDraw
                guard local > 0 else { continue }
                let pa = dir(a.angle) * (ra * a.length), pb = dir(b.angle) * (rb * b.length)
                // Sag toward the hub, plus a little wind.
                let mid = (pa + pb) * 0.5
                let sag = mid * (-0.07 - m * 0.015 * sin(t * 1.7 + Double(j) + web.phase))
                let ctl = mid + sag
                let e = Ease.outCubic(local)
                // Draw the quad curve up to e (de Casteljau split), so the thread is spun, not faded in.
                let q1 = pa + (ctl - pa) * e, q2 = ctl + (pb - ctl) * e
                let end = q1 + (q2 - q1) * e
                rungs.move(to: pa); rungs.addQuadCurve(to: end, control: q1)
            }
        }
        // A dark silk shadow gives the web depth before the lit threads go over it.
        g.stroke(rungs, with: .color(.black.opacity(0.28)), lineWidth: 3.4)
        var back = g
        back.scaleBy(x: 1.18, y: 0.81)
        back.rotate(by: .radians(-0.24 + m * sin(t * 0.32) * 0.09))
        back.translateBy(x: web.radius * 0.10, y: web.radius * 0.31)
        back.stroke(rungs, with: .color(violet.alpha(0.56).color), lineWidth: 0.82)
        back.scaleBy(x: 0.74, y: 1.58)
        back.translateBy(x: -web.radius * 0.27, y: -web.radius * 0.31)
        back.stroke(rungs, with: .color(frost.alpha(0.32).color), lineWidth: 0.71)
        g.stroke(rungs, with: .color(c.highlight.alpha(0.17).color), lineWidth: 4.2)
        g.stroke(rungs, with: .conicGradient(Gradient(colors: [thread.alpha(0.28).color, frost.alpha(0.61).color,
                                                               c.highlight.alpha(0.85).color, thread.alpha(0.28).color]),
                                             center: .zero, angle: .radians(web.phase + m * t * 0.28)), lineWidth: 1.12)
        // A fine specular filament offset from the main silk catches the light.
        var sheen = g
        sheen.translateBy(x: 0.55, y: -0.45)
        sheen.stroke(rungs, with: .color(frost.alpha(0.24).color), lineWidth: 0.42)

        if m > 0 {
            let active = PhoneKit.lastIndex(web.starts, atOrBefore: t)
            if active >= 0 {
                let age = t - web.words[active].start
                if age < 1.1 { ripple(spokes: spokes, radius: web.radius, age: age, phase: web.phase, accent: c.highlight, ice: frost, ctx: &g) }
            }
        }

        // 2. Radial strands. A word's strand shoots out, twangs, and burns bright while sung.
        let hub = 0.07
        for s in spokes where t >= s.appear {
            let e = grown(s)
            let d = dir(s.angle)
            let from = d * (s.length * hub), to = d * (s.length * e)
            let age = t - s.appear - shoot
            let twang = age > 0 ? 9 * exp(-age / 0.2) * sin(2 * Double.pi * 10 * age) * m : 0
            let normal = CGPoint(x: -d.y, y: d.x)
            let wind = m * 1.8 * sin(t * 0.9 + s.angle * 3.1 + web.phase)
            var path = Path()
            path.move(to: from)
            path.addQuadCurve(to: to, control: (from + to) * 0.5 + normal * (twang + wind))
            var lit = 0.0
            if let k = s.word {
                let w = web.words[k]
                lit = t <= w.end ? onset(w, t) : 1 - smoothstep(w.end, w.end + 0.8, t)
            }
            let col = thread.alpha(s.word == nil ? 0.45 : 0.85).mix(c.highlight, lit)
            // Shadow, braided body, then a thin specular edge.
            g.stroke(path, with: .color(.black.opacity(0.34)), lineWidth: 3.2)
            if lit > 0.01 {
                var gl = g
                gl.addFilter(.shadow(color: c.highlight.alpha(0.8 * lit).color, radius: 6))
                gl.stroke(path, with: .color(col.color), lineWidth: 1.2 + 1.0 * lit)
            } else {
                g.stroke(path, with: .color(col.alpha(0.66).color), lineWidth: s.word == nil ? 0.9 : 1.2)
            }
            var braid = g
            braid.translateBy(x: normal.x * 0.62, y: normal.y * 0.62)
            braid.stroke(path, with: .color(frost.alpha(0.28 + 0.28 * lit).color), lineWidth: 0.42)
            // Anchor knot at the tip, with a short silk tail toward the label.
            if let k = s.word, t >= s.appear + shoot * 0.75 {
                let knot = to
                let r = 1.7 + 1.4 * lit
                g.fill(Path(ellipseIn: CGRect(x: knot.x - r, y: knot.y - r, width: r * 2, height: r * 2)),
                       with: .color(frost.mix(c.highlight, 0.5).alpha(0.72).color))
                var tail = Path()
                tail.move(to: knot)
                tail.addQuadCurve(to: knot + d * (p.fontSize * 0.42),
                                  control: knot + d * (p.fontSize * 0.2) + normal * (2.2 * sin(t * 1.3 + Double(k))))
                g.stroke(tail, with: .color(thread.alpha(0.42).color), lineWidth: 0.62)
            }
            if m > 0, let k = s.word {
                let w = web.words[k]
                let k = (t - w.start + 0.20) / 0.56
                if k > 0, k < 1 {
                    let travel = Ease.outCubic(k)
                    let spark = d * (s.length * (0.08 + travel * 0.92))
                    let tail = d * (s.length * max(0.04, 0.82 * travel))
                    let strength = sin(k * .pi)
                    var trail = Path()
                    trail.addLines([tail, spark])
                    g.stroke(trail, with: .linearGradient(Gradient(colors: [.clear, c.highlight.alpha(strength).color]),
                                                          startPoint: tail, endPoint: spark),
                             style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
                    let r: CGFloat = 2.2
                    g.fill(Path(ellipseIn: CGRect(x: spark.x - r, y: spark.y - r, width: r * 2, height: r * 2)),
                           with: .color(frost.mix(c.highlight, 0.44).alpha(strength).color))
                }
            }
        }

        // 3. Hub: a tight little spiral, spun as the web appears.
        var hubPath = Path()
        let turns = 2.5, hubR = web.radius * 0.07
        let hubK = clamp01((t - web.enter) / 0.6)
        let hubU = 48 * hubK                       // spun continuously: the last segment grows too
        if hubU > 1 {
            let steps = Int(hubU.rounded(.up))
            for i in 0...steps {
                let u = min(Double(i), hubU) / 48
                let pt = dir(u * turns * 2 * Double.pi) * (hubR * (0.2 + 0.8 * u))
                i == 0 ? hubPath.move(to: pt) : hubPath.addLine(to: pt)
            }
            g.stroke(hubPath, with: .color(thread.alpha(0.7).color), lineWidth: 0.8)
        }

        // 4. Dew: beads on the threads, glinting as the light moves.
        for bead in web.dew {
            let glint = m > 0 ? pow(max(0, sin(t * 2.3 + bead.phase)), 9) : 0.35
            let r = bead.r * (0.82 + 0.5 * glint)
            let tint = frost.mix(c.highlight, bead.tint * 0.55 + glint * 0.35)
            g.fill(Path(ellipseIn: CGRect(x: bead.p.x - r, y: bead.p.y - r, width: r * 2, height: r * 2)),
                   with: .color(tint.alpha(0.34 + 0.58 * glint).color))
            if glint > 0.72 {
                var cross = Path()
                cross.addLines([CGPoint(x: bead.p.x - r * 2.2, y: bead.p.y), CGPoint(x: bead.p.x + r * 2.2, y: bead.p.y)])
                cross.move(to: CGPoint(x: bead.p.x, y: bead.p.y - r * 2.7)); cross.addLine(to: CGPoint(x: bead.p.x, y: bead.p.y + r * 2.7))
                g.stroke(cross, with: .color(frost.alpha(glint * 0.62).color), lineWidth: 0.8)
            }
        }

        // 5. Words at the strand tips (clean obsidian backing + Constellation-style hero sizing:
        //    newest word pops BIGGEST & brightest, earlier words shrink neatly clockwise around the web).
        var wordDraws: [(tip: CGPoint, word: LyricWord, width: Double, scale: Double, alpha: Double, glow: Double, col: RGBA, isOrigin: Bool)] = []
        for s in spokes {
            guard let k = s.word, t >= s.appear + shoot * 0.55 else { continue }
            let w = web.words[k]
            let d = dir(s.angle)
            let age = t - w.start
            let nextStart = k + 1 < web.words.count ? min(web.words[k + 1].start, web.exit) : web.exit
            let handoffOut = k + 1 < web.words.count ? smoothstep(nextStart - 0.04, nextStart + 0.20, t) : 0.0
            let isNewest = 1.0 - handoffOut
            let pop = env.reduceMotion ? 1.0 : Ease.spring(max(0, age) + 0.08, response: 0.28, damping: 0.58)
            let olderScale = max(0.62, 0.74 - 0.025 * Double(max(0, web.words.count - 1 - k)))
            let dynScale = (isNewest * (1.36 * (0.76 + 0.24 * pop)) + handoffOut * olderScale)
                .clamped(0.60, 1.44)

            let rawTip = d * (s.length * grown(s) + p.fontSize * (0.58 + 0.22 * isNewest))
            let labelW = Double(web.labelSizes[k].width)
            let half = min(env.canvas.width * 0.44, labelW * dynScale * 0.52 + 12)
            let left = half - web.center.x
            let right = env.canvas.width - web.center.x - half
            let vPad = p.fontSize * (0.68 + 0.24 * isNewest)
            let top = max(env.topInset + vPad, vPad) - web.center.y
            let bottom = env.canvas.height - web.center.y - vPad
            let tip = CGPoint(x: (rawTip.x + d.x * half * 0.44).clamped(left, right),
                              y: (rawTip.y + d.y * p.fontSize * 0.24).clamped(top, bottom))
            let appear = smoothstep(s.appear + shoot * 0.55, s.appear + shoot + 0.08, t)
            let on = onset(w, t)
            let glow = on * isNewest
            let col = c.text.mix(c.highlight, t < w.end ? 0.30 + 0.70 * on : 0.25 * isNewest)
            wordDraws.append((tip: tip, word: w, width: labelW, scale: dynScale,
                              alpha: appear * (0.66 + 0.34 * isNewest),
                              glow: glow, col: col, isOrigin: k == 0))
        }
        for item in wordDraws.sorted(by: { $0.scale < $1.scale }) {
            var gt = g
            gt.opacity = g.opacity * item.alpha
            // Subtle silk origin anchor dot on Word 0 so the clockwise start is crystal clear.
            if item.isOrigin {
                let originDot = CGPoint(x: item.tip.x, y: item.tip.y - p.fontSize * item.scale * 0.68)
                gt.fill(Path(ellipseIn: CGRect(x: originDot.x - 3.5, y: originDot.y - 3.5, width: 7, height: 7)),
                        with: .color(c.highlight.alpha(0.75 * item.alpha).color))
            }
            // Dark radial contrast halo behind the word for effortless readability over cobwebs & nebula.
            let scrimRx = max(p.fontSize * 1.55, item.width * 0.70) * item.scale
            let scrimRy = p.fontSize * 0.74 * item.scale
            var scrim = gt
            scrim.translateBy(x: item.tip.x, y: item.tip.y)
            scrim.scaleBy(x: scrimRx, y: scrimRy)
            scrim.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                       with: .radialGradient(Gradient(colors: [.black.opacity(0.60), .clear]),
                                             center: .zero, startRadius: 0.1, endRadius: 1))

            gt.translateBy(x: item.tip.x, y: item.tip.y)
            gt.scaleBy(x: item.scale, y: item.scale)
            gt.addFilter(.shadow(color: .black.opacity(0.92), radius: 2.6, y: 1.5))
            if item.glow > 0.01 {
                gt.addFilter(.shadow(color: c.highlight.alpha(0.75 * item.glow).color, radius: p.fontSize * 0.24))
            }
            gt.draw(Text(item.word.text).font(p.font).foregroundStyle(item.col.color), at: .zero, anchor: .center)
        }
    }

    private static func drawMotes(_ motes: [Mote], t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let ice = RGBA(0.64, 0.86, 1.0)
        let rose = RGBA(1.0, 0.58, 0.8).mix(env.colors.highlight, 0.22)
        for mote in motes {
            let drift: Double = env.reduceMotion ? 0 : 1
            let x = Double(mote.p.x) + sin(t * 0.21 + mote.phase) * 7 * drift
            let y = Double(mote.p.y) + cos(t * 0.17 + mote.phase * 1.3) * 5 * drift
            let pulse: Double = env.reduceMotion ? 0.55 : 0.5 + 0.5 * sin(t * 1.1 + mote.phase)
            let tint = ice.mix(rose, mote.tint)
            let r = mote.r * (0.7 + 0.6 * pulse)
            let center = CGPoint(x: x, y: y)
            ctx.fill(Path(ellipseIn: CGRect(x: x - r * 3, y: y - r * 3, width: r * 6, height: r * 6)),
                     with: .radialGradient(Gradient(colors: [tint.alpha(0.18 * pulse).color, .clear]),
                                           center: center, startRadius: 0, endRadius: r * 3))
            ctx.fill(Path(ellipseIn: CGRect(x: x - r * 0.5, y: y - r * 0.5, width: r, height: r)),
                     with: .color(tint.alpha(0.38 + 0.42 * pulse).color))
        }
    }

    private static func ripple(spokes: [Spoke], radius: Double, age: Double, phase: Double,
                               accent: RGBA, ice: RGBA, ctx g: inout GraphicsContext) {
        let travel = Ease.outCubic(age / 1.08)
        let pulse = smoothstep(0, 0.09, age) * (1 - smoothstep(0.28, 1.08, age))
        for front in 0..<3 {
            let reach = max(0.05, travel - Double(front) * 0.14)
            let pts = spokes.map { s in
                CGPoint(x: cos(s.angle), y: sin(s.angle)) * (s.length * reach)
            }
            var wave = Path()
            wave.move(to: pts[0])
            for i in 0..<pts.count {
                let a = pts[i], b = pts[(i + 1) % pts.count]
                wave.addQuadCurve(to: b, control: (a + b) * (0.54 + 0.035 * sin(phase + Double(i) * 2.7 - age * 18)))
            }
            let glow = accent.mix(ice, 0.26 + Double(front) * 0.29)
            let alpha = pulse * (1 - Double(front) * 0.23)
            g.stroke(wave, with: .color(glow.alpha(alpha * 0.23).color), lineWidth: 9)
            g.stroke(wave, with: .conicGradient(Gradient(colors: [ice.alpha(alpha * 0.88).color,
                glow.alpha(alpha * 0.5).color, .white.opacity(alpha), ice.alpha(alpha * 0.88).color]), center: .zero),
                     style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
        }
        for i in 0..<29 {
            let a = Double(i) * 2.3999 + phase
            let reach = radius * travel * (0.48 + 0.18 * sin(Double(i) * 12.1))
            let center = CGPoint(x: cos(a) * reach, y: sin(a) * reach)
            let r = (0.9 + 1.3 * abs(sin(Double(i) + phase))) * (1 - age * 0.45)
            g.fill(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)),
                   with: .color(ice.alpha(pulse * 0.82).color))
        }
    }

    /// 0 -> 1 across a word's onset (100 ms, centred on it), clamped so very short words still peak.
    static func onset(_ w: LyricWord, _ t: Double) -> Double {
        let h = min(0.05, max((w.end - w.start) / 2, 0.005))
        return smoothstep(w.start - h, w.start + h, t)
    }

    static func lowerBound(_ a: [Double], _ x: Double) -> Int {
        var lo = 0, hi = a.count
        while lo < hi { let m = (lo + hi) / 2; if a[m] < x { lo = m + 1 } else { hi = m } }
        return lo
    }

    /// The word's letters as one vector path, for the fine silk outline behind each label.
    static func glyphPath(_ text: String, _ font: NSFont) -> (path: Path, width: Double) {
        let attr = NSAttributedString(string: text, attributes: [.font: font])
        let line = CTLineCreateWithAttributedString(attr)
        var path = Path()
        var width: Double = 0
        guard let runs = CTLineGetGlyphRuns(line) as? [CTRun] else { return (path, 0) }
        for run in runs {
            let count = CTRunGetGlyphCount(run)
            guard count > 0 else { continue }
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRangeMake(0, count), &glyphs)
            CTRunGetPositions(run, CFRangeMake(0, count), &positions)
            let attrs = CTRunGetAttributes(run) as NSDictionary
            let runFont = attrs[kCTFontAttributeName as String] as? NSFont ?? font
            for i in 0..<count {
                guard let glyph = CTFontCreatePathForGlyph(runFont, glyphs[i], nil) else { continue }
                path.addPath(Path(glyph).applying(CGAffineTransform(translationX: positions[i].x, y: positions[i].y)))
            }
            width += CTRunGetTypographicBounds(run, CFRangeMake(0, count), nil, nil, nil)
        }
        return (path, width)
    }
}

extension CGPoint {
    static func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: CGPoint, k: Double) -> CGPoint { CGPoint(x: a.x * k, y: a.y * k) }
}

extension CGFloat {
    func clamped(_ a: CGFloat, _ b: CGFloat) -> CGFloat { Swift.min(Swift.max(self, a), b) }
}
