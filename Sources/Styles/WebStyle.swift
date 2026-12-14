import SwiftUI
import AppKit

/// Web: each lyric line is spun as an orb web. Every word shoots a radial strand from the hub
/// and lands at its tip; as soon as two neighbouring strands exist, the sector between them is
/// filled with sagging capture threads, inner to outer. Short lines get silent frame strands so
/// the web still reads as a web. The line's web lifts away as the next one is spun.
struct WebStyle: LyricStyle {
    struct Spoke: Sendable {
        let angle: Double
        let length: Double
        let appear: Double               // song time the strand shoots out
        let word: Int?                   // index into Web.words, nil = silent frame strand
        let rungs: [Double]              // capture-thread radii, fraction of length, inner -> outer
    }
    struct Web: Sendable {
        let center: CGPoint
        let radius: Double
        let spokes: [Spoke]
        let words: [LyricWord]
        let starts: [Double]
        let labelSizes: [CGSize]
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
        let haze: CGImage?
    }

    static let shoot = 0.24              // strand flight time
    static let rungStagger = 0.045
    static let rungDraw = 0.14
    static let exitTime = 0.6

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let immersive = env.surface == .fullScreen
        let unit = max(min(env.canvas.width / 1512, env.canvas.height / 560, env.maxContentScale), 0.25)
        let size = max(9, (34 * unit * env.sizeScale).rounded())
        let ns = env.font.nsFont(size: size)
        let W = env.canvas.width, H = env.canvas.height
        var webs: [Web] = []
        var events: [Double] = []
        for (li, line) in tl.lines.enumerated() {
            var rng = SeededRandom(env.seed, UInt64(li) + 1)
            let n = line.words.count
            let count = max(n, immersive ? 15 : 10)
            let base = -Double.pi / 2 + rng.range(-0.35, 0.35)
            let step = 2 * Double.pi / Double(count)
            // Word k sits on spoke slot(k): spread evenly, silent strands fill the gaps.
            let slots = (0..<n).map { Int((Double($0) * Double(count) / Double(n)).rounded(.down)) }
            var wordAt = [Int?](repeating: nil, count: count)
            for (k, s) in slots.enumerated() { wordAt[s] = k }
            let radius = min(W, H) * (immersive ? 0.34 : 0.30) * env.sizeScale.clamped(0.6, 1.33)
            let enter = line.start - 0.5
            var spokes: [Spoke] = []
            for j in 0..<count {
                let angle = base + Double(j) * step + rng.range(-0.22, 0.22) * step
                let length = radius * rng.range(0.82, 1.1)
                let appear = wordAt[j].map { line.words[$0].start - Self.shoot } ?? (enter + 0.05 * Double(j))
                let ringCount = immersive ? 13 : 8
                let rungs = (0..<ringCount).map { m in 0.26 + 0.66 * Double(m) / Double(ringCount - 1) + rng.range(-0.025, 0.025) }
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
            webs.append(Web(center: center, radius: radius, spokes: spokes, words: line.words, starts: line.words.map(\.start), labelSizes: sizes,
                            enter: enter, exit: exit, phase: rng.range(0, 6.28)))
            events.append(exit)
        }
        var silk = Array(repeating: Path(), count: 3)
        var rng = SeededRandom(env.seed, 0x53494C4B)
        for i in 0..<(immersive ? 76 : 23) {
            let rise = rng.range(-0.48, 1.38) * H
            let drift = rng.range(-0.66, 0.66) * H
            silk[i % 3].move(to: CGPoint(x: -W * 0.07, y: rise))
            silk[i % 3].addCurve(to: CGPoint(x: W * 1.07, y: rise + drift),
                                 control1: CGPoint(x: W * 0.16, y: rise - rng.range(0.10, 0.62) * H),
                                 control2: CGPoint(x: W * 0.72, y: rise + drift + rng.range(0.16, 0.84) * H))
        }
        let haze = immersive ? NebulaTexture.make(size: env.canvas, seed: env.seed ^ 0xEB551, accent: env.colors.highlight) : nil
        return Prepared(webs: webs, font: Font(ns as CTFont), fontSize: size, eventTimes: events.sorted(),
                        starts: webs.map(\.enter), silk: silk, haze: haze)
    }

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas(colorMode: .extendedLinear) { ctx, _ in
            if let haze = p.haze {
                var fog = ctx
                fog.opacity = 0.61
                fog.draw(Image(decorative: haze, scale: 1), in: CGRect(origin: .zero, size: env.canvas))
            }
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
        var dew: [(p: CGPoint, id: Int, k: Double)] = []   // id is stable (sector, rung): beads never re-pick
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
                if local >= 1 { dew.append((pa, j * a.rungs.count + k, smoothstep(1, 1 + 0.12 / rungDraw, local))) }
            }
        }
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
            var path = Path()
            path.move(to: from)
            path.addQuadCurve(to: to, control: (from + to) * 0.5 + normal * twang)
            var lit = 0.0
            if let k = s.word {
                let w = web.words[k]
                lit = t <= w.end ? onset(w, t) : 1 - smoothstep(w.end, w.end + 0.8, t)
            }
            let col = thread.alpha(s.word == nil ? 0.45 : 0.85).mix(c.highlight, lit)
            if lit > 0.01 {
                var gl = g
                gl.addFilter(.shadow(color: c.highlight.alpha(0.8 * lit).color, radius: 6))
                gl.stroke(path, with: .color(col.color), lineWidth: 1.2 + 1.0 * lit)
            } else {
                g.stroke(path, with: .color(col.alpha(0.66).color), lineWidth: s.word == nil ? 0.9 : 1.2)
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

        // 4. Dew: tiny beads on the threads, glinting as the light moves (only while visible).
        for (pt, i, k) in dew where i % 3 == 0 {
            let glint = pow(max(0, sin(t * 2.3 * m + Double(i) * 1.7 + web.phase)), 9)
            let r = (1.3 + 1.2 * glint) * (0.4 + 0.6 * k)
            g.fill(Path(ellipseIn: CGRect(x: pt.x - r, y: pt.y - r, width: 2 * r, height: 2 * r)),
                   with: .color(frost.mix(c.highlight, glint).alpha((0.36 + 0.64 * glint) * k).color))
            if glint > 0.73 {
                var cross = Path()
                cross.addLines([CGPoint(x: pt.x - r * 2.2, y: pt.y), CGPoint(x: pt.x + r * 2.2, y: pt.y)])
                cross.move(to: CGPoint(x: pt.x, y: pt.y - r * 2.7)); cross.addLine(to: CGPoint(x: pt.x, y: pt.y + r * 2.7))
                g.stroke(cross, with: .color(frost.alpha(glint * 0.62 * k).color), lineWidth: 0.8)
            }
        }

        // 5. Words at the strand tips, aligned away from the hub so they never cross the web.
        for s in spokes {
            guard let k = s.word, t >= s.appear + shoot * 0.6 else { continue }
            let w = web.words[k]
            let d = dir(s.angle)
            let rawTip = d * (s.length * grown(s) + p.fontSize * 0.55)
            let half = min(env.canvas.width * 0.45, web.labelSizes[k].width / 2 + 10)
            let left = half - web.center.x
            let right = env.canvas.width - web.center.x - half
            let top = max(env.topInset + p.fontSize, p.fontSize * 0.6) - web.center.y
            let bottom = env.canvas.height - web.center.y - p.fontSize * 0.64
            let tip = CGPoint(x: (rawTip.x + d.x * half * 0.52).clamped(left, right),
                              y: (rawTip.y + d.y * p.fontSize * 0.26).clamped(top, bottom))
            let appear = smoothstep(s.appear + shoot * 0.6, s.appear + shoot + 0.1, t)
            // Lights up and lets go over a few frames instead of switching (colour and glow).
            let on = onset(w, t)
            let glow = on * (1 - smoothstep(w.end, w.end + 0.15, t))
            let col = c.text.mix(c.highlight, t < w.end ? 0.35 + 0.65 * on : 1 - smoothstep(w.end, w.end + 0.9, t))
            var gt = g
            gt.opacity = g.opacity * appear             // keep the web's own enter/exit fade
            gt.addFilter(.shadow(color: .black.opacity(0.83), radius: 2.2))
            if glow > 0.01 { gt.addFilter(.shadow(color: c.highlight.alpha(0.72 * glow).color, radius: p.fontSize * 0.22)) }
            gt.draw(Text(w.text).font(p.font).foregroundStyle(col.color), at: tip, anchor: .center)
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
}

extension CGPoint {
    static func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: CGPoint, k: Double) -> CGPoint { CGPoint(x: a.x * k, y: a.y * k) }
}

extension CGFloat {
    func clamped(_ a: CGFloat, _ b: CGFloat) -> CGFloat { Swift.min(Swift.max(self, a), b) }
}
