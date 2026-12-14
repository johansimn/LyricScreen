import SwiftUI
import AppKit

/// Branches: the song grows as one long vine. Every lyric line is a new shoot that forks from
/// just behind the tip of the previous one and settles on its own level, so the vine meanders
/// up and down as it travels right. The shoot's tip advances under the words as they are sung
/// (it reaches the end of a word when the word ends), a bud pops at each word's onset, a leaf
/// unfolds beneath it, and a tendril curls at the end of the line. The view pans to follow the
/// growth; older shoots recede to the secondary colour and fade out past the left edge.
///
/// Everything is a closed-form function of song time: growth is piecewise-linear keyframes,
/// pops are closed-form springs, the pan is SettledSteps.
struct BranchesStyle: LyricStyle {
    struct Node: Sendable {
        let word: LyricWord
        let x: Double                 // world x of the bud on the stem
        let labelX: Double            // leading edge of the label
        let baseline: Double          // label baseline (world y; the label sits above the stem)
        let width: Double
        let litUntil: Double          // the highlight starts to fade here
        let leafBase: CGPoint         // world
        let leafAngle: Double         // radians, absolute
        let leafLength: Double
    }
    /// A leaf that is not tied to a word (along the fork).
    struct Leaf: Sendable {
        let base: CGPoint
        let angle: Double
        let length: Double
        let appear: Double
    }
    struct Branch: Sendable {
        let x0: Double, y0: Double    // where it leaves its parent (or the seed)
        let forkX: Double             // where it settles on its own level (its first bud)
        let level: Double, amp: Double, freq: Double, phase: Double
        let tipX: Double              // end of the stem; the tendril curls from here
        let nodes: [Node]
        let leaves: [Leaf]
        let growT: [Double], growX: [Double]   // tip x keyframes (sorted by time)
        let growI: [Double]           // integral of the raw tip curve from growT[0] to growT[i]
        let tendril: [CGPoint]        // offsets from the stem's end
        let curlFrom: Double, curlTo: Double
        let born: Double              // growth starts
        let lastWordEnd: Double
        let dimAt: Double             // the next shoot is born: recede to secondary
        let goneAt: Double            // the shoot after that is born: fade away
        let minX: Double, maxX: Double
    }
    /// Quiet moments (intro, instrumental breaks): three buds breathe on a sprig.
    struct Rest: Sendable { let from: Double, to: Double; let x: Double, y: Double }
    struct Span: Sendable { let from: Double, to: Double; let fps: Float; let breathing: Bool }
    struct Prepared: Sendable {
        let branches: [Branch]
        let rests: [Rest]
        let camera: SettledSteps
        let font: Font
        let fontSize: Double
        let descent: Double
        let spans: [Span]
        let fadeOut: Double
        let fadeLength: Double
    }

    static let fadeOutDuration = 1.8
    static let restMin = 3.0
    static let tipSmooth = 0.06       // half-width (s) of the moving average that rounds the tip's speed changes

    // MARK: Layout

    /// Stem height at world x: the shoot leaves its parent at an angle and eases onto its own
    /// gently undulating level by its first bud.
    @inline(__always)
    static func stemY(_ x0: Double, _ y0: Double, _ forkX: Double, _ level: Double, _ amp: Double,
                      _ freq: Double, _ phase: Double, _ x: Double) -> Double {
        let wave = level + amp * sin(freq * x + phase)
        guard x < forkX else { return wave }
        let u = clamp01((x - x0) / max(forkX - x0, 1))
        let s = 1 - pow(1 - u, 2.4)
        return y0 + (wave - y0) * s
    }
    @inline(__always)
    static func stemY(_ b: Branch, _ x: Double) -> Double {
        stemY(b.x0, b.y0, b.forkX, b.level, b.amp, b.freq, b.phase, x)
    }

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let fit = min(H / 560, W / 1000, env.maxContentScale)
        let fs = max(9, (52 * Double(env.sizeScale) * fit).rounded())
        let ns = env.font.nsFont(size: fs)
        let metrics = measure("Hg", ns)
        let pad = fs * 0.17, space = fs * 0.36, lift = fs * 0.30
        // Two levels the vine alternates between, centred so label-above + leaf-below sits mid-band.
        let block = Double(metrics.ascent) + lift + fs * 0.75          // label top .. leaf bottom
        let delta = max(min(H * 0.34, H - block - fs * 0.6), fs * 1.2)
        let mid = H / 2 + fs * 0.32
        let levels = [mid - delta / 2, mid + delta / 2]
        let lines = tl.lines.filter { !$0.words.isEmpty }
        let n = lines.count
        var rng = SeededRandom(env.seed, 0xB4A9C4)

        // Birth times first: a shoot starts growing a little before its first word, but never
        // before the previous line's last word has had its moment.
        var born: [Double] = []
        for k in 0..<n {
            let first = lines[k].words[0].start
            if k == 0 { born.append(first - 1.0); continue }
            let prevLast = lines[k - 1].words.last!.start
            born.append(min(max(first - 0.75, prevLast + 0.3), first - 0.08))
        }

        var branches: [Branch] = []
        var rests: [Rest] = []
        var lineSteps: [[(Double, Double)]] = []
        var spans: [Span] = []
        var prevJ = 0.0, prevJY = 0.0
        for k in 0..<n {
            let words = lines[k].words
            let level = levels[k % 2] + rng.range(-0.03, 0.03) * H
            let amp = fs * rng.range(0.10, 0.2)
            let freq = 2 * Double.pi / (fs * rng.range(5.5, 8.5))
            let phase = rng.range(0, 2 * Double.pi)
            let x0 = k == 0 ? 0 : prevJ
            let y0 = k == 0 ? level + fs * 1.05 : prevJY
            let forkX = x0 + (k == 0 ? fs * 1.7 : max(fs * 1.7, abs(level - y0) * 0.95))
            func y(_ x: Double) -> Double { Self.stemY(x0, y0, forkX, level, amp, freq, phase, x) }

            // Buds and labels along the stem.
            var xs: [Double] = [], lxs: [Double] = [], ws: [Double] = []
            var x = forkX
            for w in words {
                let ww = Double(measure(w.text, ns).width)
                xs.append(x); lxs.append(x + pad); ws.append(ww)
                x = x + pad + ww + space
            }
            let lastLabelEnd = lxs.last! + ws.last!
            let J = lastLabelEnd + fs * 0.3                  // the next shoot forks here
            let tipX = J + fs * 0.6

            // Growth keyframes: bud j at its onset, the end of its label at its end.
            let nextBorn = k + 1 < n ? born[k + 1] : Double.infinity
            var gt: [Double] = [born[k]], gx: [Double] = [x0]
            for (j, w) in words.enumerated() {
                let nextStart = j + 1 < words.count ? words[j + 1].start : nextBorn - 0.05
                gt.append(w.start); gx.append(xs[j])
                gt.append(max(w.start + 0.03, min(w.end, nextStart - 0.03))); gx.append(lxs[j] + ws[j])
            }
            let lastEnd = gt.last!
            let tJ = max(lastEnd + 0.01, min(lastEnd + 0.3, nextBorn))
            gt.append(tJ); gx.append(J)
            gt.append(tJ + 0.35); gx.append(tipX)
            for i in 1..<gt.count where gt[i] <= gt[i - 1] { gt[i] = gt[i - 1] + 0.001 }
            var gi: [Double] = [0]
            for i in 1..<gt.count { gi.append(gi[i - 1] + Self.segmentIntegral(gx[i - 1], gx[i], gt[i] - gt[i - 1], 1, first: i == 1)) }
            let curlFrom = tJ + 0.35, curlTo = tJ + 1.3

            // Nodes: labels ride just above the highest point of the stem beneath them.
            var nodes: [Node] = []
            for (j, w) in words.enumerated() {
                var top = Double.infinity
                for s in 0...10 { top = min(top, y(lxs[j] - pad + (ws[j] + pad) * Double(s) / 10)) }
                let nextWordStart = j + 1 < words.count ? words[j + 1].start
                    : (k + 1 < n ? lines[k + 1].words[0].start : Double.infinity)
                let bx = xs[j] + fs * 0.14
                let slope = (y(bx + 1) - y(bx - 1)) / 2
                let side = j % 2 == 0 ? 1.0 : -1.0          // lean back, lean forward
                let lean = rng.range(0.5, 0.9)
                let angle = atan(slope) + Double.pi / 2 - side * lean
                nodes.append(Node(word: w, x: xs[j], labelX: lxs[j], baseline: top - lift, width: ws[j],
                                  litUntil: min(nextWordStart, w.end + 1.2),
                                  leafBase: CGPoint(x: bx, y: y(bx)), leafAngle: angle,
                                  leafLength: fs * rng.range(0.62, 0.86)))
            }
            // A pair of leaves where the shoot leaves its parent, unfolding as the tip passes.
            var leaves: [Leaf] = []
            for (u, side) in [(0.38, 1.0), (0.62, -1.0)] {
                let lx = x0 + (forkX - x0) * u
                let slope = (y(lx + 1) - y(lx - 1)) / 2
                let ang = atan2(slope, 1) + side * (Double.pi / 2 - rng.range(0.6, 0.9))
                leaves.append(Leaf(base: CGPoint(x: lx, y: y(lx)), angle: ang, length: fs * rng.range(0.5, 0.7),
                                   appear: born[k] + (words[0].start - born[k]) * (0.15 + 0.5 * u)))
            }

            // Tendril: a tightening curl that turns away from where the next shoot will go.
            let nextUp = k + 1 < n ? levels[(k + 1) % 2] < level : true
            let dir = nextUp ? 1.0 : -1.0
            var tendril: [CGPoint] = [.zero]
            var p = CGPoint.zero
            let theta0 = atan((y(tipX + 1) - y(tipX - 1)) / 2)
            let steps = 30, total = fs * 1.15
            for i in 0..<steps {
                let u = Double(i) / Double(steps)
                let th = theta0 + dir * pow(u, 1.5) * 2.3 * Double.pi
                let len = total / Double(steps) * (1.25 - 0.75 * u)
                p = CGPoint(x: p.x + cos(th) * len, y: p.y + sin(th) * len)
                tendril.append(p)
            }

            let dimAt = nextBorn
            let goneAt = k + 2 < n ? born[k + 2] + 0.4 : Double.infinity
            let minX = x0 - fs, maxX = tipX + fs * 2.2
            branches.append(Branch(x0: x0, y0: y0, forkX: forkX, level: level, amp: amp, freq: freq, phase: phase,
                                   tipX: tipX, nodes: nodes, leaves: leaves, growT: gt, growX: gx, growI: gi, tendril: tendril,
                                   curlFrom: curlFrom, curlTo: curlTo, born: born[k], lastWordEnd: words.last!.end,
                                   dimAt: dimAt, goneAt: goneAt, minX: minX, maxX: maxX))
            prevJ = J; prevJY = y(J)

            // Camera: frame the whole shoot if it fits, else follow the words along it.
            let mL = W * 0.10, mR = W * 0.08, avail = W - mL - mR
            let lo = x0 - (k == 0 ? fs * 0.8 : fs * 0.2), hi = maxX
            var camSteps: [(Double, Double)] = []
            if hi - lo <= avail {
                camSteps.append((born[k] - 0.25, lo - mL - (avail - (hi - lo)) / 2))
            } else {
                var last = lo - mL
                camSteps.append((born[k] - 0.25, last))
                for (j, w) in words.enumerated() where j > 0 {
                    let want = min(max(xs[j] + ws[j] / 2 - W * 0.5, lo - mL), hi + mR - W)
                    if want > last + 1 { camSteps.append((w.start - 0.35, want)); last = want }
                }
                camSteps.append((curlFrom - 0.3, hi + mR - W))
            }
            lineSteps.append(camSteps)

            // When something moves (for demand()).
            spans.append(Span(from: born[k] - 0.3, to: curlTo + 0.2, fps: 60, breathing: false))
            for nd in nodes { spans.append(Span(from: nd.litUntil, to: nd.litUntil + 0.65, fps: 60, breathing: false)) }

            // Rests: the intro, and silences long enough to notice.
            if k == 0 {   // the intro dots fade in from the song's start
                rests.append(Rest(from: 0, to: born[0] + 0.25, x: x0, y: y0))
            } else {
                let gapFrom = branches[k - 1].lastWordEnd, gapTo = born[k]
                if gapTo - gapFrom >= Self.restMin {
                    let b = branches[k - 1]
                    rests.append(Rest(from: gapFrom + 1.4, to: gapTo + 0.25, x: b.tipX + fs * 1.05, y: Self.stemY(b, b.tipX) - fs * 0.1))
                }
            }
        }
        for r in rests { spans.append(Span(from: r.from, to: r.to, fps: 30, breathing: true)) }
        // A line's own pan steps never run past the moment the next line takes the camera.
        var camT: [Double] = [], camV: [Double] = []
        for k in 0..<n {
            let handover = k + 1 < n ? lineSteps[k + 1][0].0 - 0.1 : Double.infinity
            for (i, st) in lineSteps[k].enumerated() where i == 0 || st.0 < handover {
                camT.append(max(st.0, camT.last ?? -Double.infinity)); camV.append(st.1)
            }
        }
        let camDur = env.reduceMotion ? 0.5 : 1.15
        for tm in camT { spans.append(Span(from: tm, to: tm + camDur, fps: 60, breathing: false)) }
        let lastEnd = branches.last?.lastWordEnd ?? 0
        var fadeOut = lastEnd + 3, fadeLength = Self.fadeOutDuration
        if tl.duration > lastEnd {           // gone before the song ends (the demo loops: no cut at the wrap)
            fadeOut = max(min(fadeOut, tl.duration - fadeLength), lastEnd)
            fadeLength = min(fadeLength, max(tl.duration - fadeOut, 0.3))
        }
        spans.append(Span(from: fadeOut, to: fadeOut + fadeLength, fps: 60, breathing: false))
        spans.append(Span(from: 0, to: Self.introFade, fps: 60, breathing: false))

        let camera = SettledSteps(times: camT, values: camV, initial: camV.first ?? 0, duration: camDur)
        return Prepared(branches: branches, rests: rests, camera: camera, font: Font(ns as CTFont), fontSize: fs,
                        descent: Double(metrics.descent), spans: spans.sorted { $0.from < $1.from }, fadeOut: fadeOut,
                        fadeLength: fadeLength)
    }

    // MARK: Frame

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas(rendersAsynchronously: false) { ctx, size in
            Self.draw(p, t: t, env: env, ctx: &ctx, size: size)
        }
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        var fps: Float = 0
        var next: Double? = nil
        for s in p.spans {
            if s.breathing && env.reduceMotion {
                // Without breathing only the fades move.
                for (a, b) in [(s.from, s.from + 0.6), (s.to - 0.6, s.to)] {
                    if t >= a && t < b { fps = max(fps, 60) } else if a > t { next = min(next ?? a, a) }
                }
                continue
            }
            if t >= s.from && t < s.to { fps = max(fps, s.fps) } else if s.from > t { next = min(next ?? s.from, s.from) }
        }
        return fps > 0 ? .animating(fps: fps) : .idle(until: next)
    }

    static let introFade = 0.25

    /// Integral over the first `u` (0...1) of a keyframe segment from a to b lasting d seconds:
    /// linear, or outCubic for the fork (it shoots out, then slows).
    @inline(__always)
    static func segmentIntegral(_ a: Double, _ b: Double, _ d: Double, _ u: Double, first: Bool) -> Double {
        let shape = first ? u + (pow(1 - u, 4) - 1) / 4 : u * u / 2
        return d * (a * u + (b - a) * shape)
    }

    /// Integral of the raw (piecewise) tip curve from growT[0] to t; constant before and after.
    static func tipIntegral(_ b: Branch, _ t: Double) -> Double {
        let T = b.growT, X = b.growX, n = T.count
        guard t > T[0] else { return X[0] * (t - T[0]) }
        guard t < T[n - 1] else { return b.growI[n - 1] + X[n - 1] * (t - T[n - 1]) }
        var lo = 0, hi = n - 1
        while hi - lo > 1 { let m = (lo + hi) / 2; if T[m] <= t { lo = m } else { hi = m } }
        let d = max(T[hi] - T[lo], 1e-6)
        return b.growI[lo] + segmentIntegral(X[lo], X[hi], d, (t - T[lo]) / d, first: lo == 0)
    }

    /// Tip position (world x) of a shoot at time t: the keyframe curve under a short moving average,
    /// so the tip's speed changes are rounded off (no velocity jumps between words) while it still
    /// passes each keyframe on time.
    static func tip(_ b: Branch, _ t: Double) -> Double {
        let h = tipSmooth
        return (tipIntegral(b, t + h) - tipIntegral(b, t - h)) / (2 * h)
    }

    static func draw(_ p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext, size: CGSize) {
        let ending = (1 - smoothstep(p.fadeOut, p.fadeOut + p.fadeLength, t)) * smoothstep(0, introFade, t)
        guard ending > 0.001, !p.branches.isEmpty else { return }
        let cam = p.camera.value(at: t)
        let W = Double(size.width)
        let fs = p.fontSize
        let c = env.colors
        let m = env.reduceMotion ? 0.0 : 1.0

        ctx.drawLayer { layer in
            // Soft edges: older shoots fade out as they scroll past the left edge, long ones fade in
            // at the right. Stepped strips on whole points (no gradient: deterministic pixels).
            let left = W * 0.16, right = W * 0.05
            layer.clipToLayer(opacity: ending) { mask in
                let stripW = max(2.0, (W / 380).rounded())
                mask.fill(Path(CGRect(x: left, y: 0, width: W - left - right, height: size.height)), with: .color(.white))
                var x = 0.0
                while x < left {
                    let a = smoothstep(0, left, x + stripW / 2)
                    mask.fill(Path(CGRect(x: x, y: 0, width: min(stripW, left - x), height: size.height)), with: .color(.white.opacity(a)))
                    x += stripW
                }
                x = W - right
                while x < W {
                    let a = smoothstep(W, W - right, x + stripW / 2)
                    mask.fill(Path(CGRect(x: x, y: 0, width: min(stripW, W - x), height: size.height)), with: .color(.white.opacity(a)))
                    x += stripW
                }
            }

            for b in p.branches where t >= b.born && b.maxX > cam - 10 && b.minX < cam + W + 10 {
                let gone = 1 - smoothstep(b.goneAt, b.goneAt + 1.2, t)
                guard gone > 0.01 else { continue }
                var g = layer
                g.opacity = gone
                drawBranch(b, p: p, t: t, cam: cam, W: W, env: env, m: m, ctx: &g)
            }

            if let r = p.rests.first(where: { t >= $0.from && t < $0.to }) {
                let vis = smoothstep(r.from, r.from + 0.6, t) * (1 - smoothstep(r.to - 0.5, r.to, t))
                for i in 0..<3 {
                    let phase = m * (0.5 + 0.5 * sin(2 * Double.pi * (t / 1.6 - Double(i) * 0.17))) + (1 - m) * 0.5
                    let cx = r.x - cam + Double(i) * fs * 0.36, cy = r.y - Double(i) * fs * 0.1
                    let rad = fs * (0.06 + 0.025 * phase)
                    let col = c.text.mix(c.highlight, 0.35 * phase).alpha(vis * (0.3 + 0.6 * phase))
                    layer.fill(Path(ellipseIn: CGRect(x: cx - rad, y: cy - rad, width: 2 * rad, height: 2 * rad)), with: .color(col.color))
                }
                // The sprig the buds sit on.
                var sprig = Path()
                sprig.move(to: CGPoint(x: r.x - cam - fs * 0.35, y: r.y + fs * 0.12))
                sprig.addQuadCurve(to: CGPoint(x: r.x - cam + fs * 0.72, y: r.y - fs * 0.2),
                                   control: CGPoint(x: r.x - cam + fs * 0.2, y: r.y + fs * 0.12))
                layer.stroke(sprig, with: .color(c.text.alpha(0.3 * vis).color), style: StrokeStyle(lineWidth: max(1, fs * 0.03), lineCap: .round))
            }
        }
    }

    static func drawBranch(_ b: Branch, p: Prepared, t: Double, cam: Double, W: Double, env: StyleEnvironment,
                           m: Double, ctx g: inout GraphicsContext) {
        let fs = p.fontSize
        let c = env.colors
        let tipNow = tip(b, t)
        let grown = min(tipNow, b.tipX)
        let dim = smoothstep(b.dimAt, b.dimAt + 0.8, t)
        let stemCol = c.text.alpha(0.5).mix(c.secondary.alpha(0.7), dim)
        let wBase = fs * 0.11, wTip = fs * 0.03

        // 1. Stem: a filled ribbon, thick where it is old, fine at the growing tip.
        let v0 = max(b.x0, cam - fs), v1 = min(grown, cam + W + fs)
        if v1 > v0 {
            let step = max(2.5, fs * 0.09)
            let count = Int(((v1 - v0) / step).rounded(.up)) + 1
            var leftSide: [CGPoint] = [], rightSide: [CGPoint] = []
            leftSide.reserveCapacity(count); rightSide.reserveCapacity(count)
            for i in 0..<count {
                let x = min(v0 + Double(i) * step, v1)
                let y = stemY(b, x)
                let d = (stemY(b, x + 0.5) - stemY(b, x - 0.5))
                let inv = 1 / (1 + d * d).squareRoot()
                let wdt = (wTip + (wBase - wTip) * smoothstep(0, fs * 5, grown - x)) * 0.5
                // Taper the first few points so the shoot leaves its parent cleanly.
                let born = 0.55 + 0.45 * smoothstep(b.x0, b.x0 + fs * 0.8, x)
                let nx = -d * inv * wdt * born, ny = inv * wdt * born
                leftSide.append(CGPoint(x: x - cam + nx, y: y + ny))
                rightSide.append(CGPoint(x: x - cam - nx, y: y - ny))
            }
            var stem = Path()
            stem.move(to: leftSide[0])
            for q in leftSide.dropFirst() { stem.addLine(to: q) }
            for q in rightSide.reversed() { stem.addLine(to: q) }
            stem.closeSubpath()
            g.fill(stem, with: .color(stemCol.color))
        }

        // 2. Tendril at the end of the line.
        if t > b.curlFrom, b.tipX > cam - fs * 2, b.tipX < cam + W + fs * 2 {
            let k = Ease.outCubic((t - b.curlFrom) / (b.curlTo - b.curlFrom))
            // Curls continuously: whole segments, then the partial last one.
            let f = Double(b.tendril.count - 1) * k
            let whole = min(Int(f), b.tendril.count - 1)
            let o = CGPoint(x: b.tipX - cam, y: stemY(b, b.tipX))
            var curl = Path()
            curl.move(to: o)
            if whole >= 1 { for q in b.tendril[1...whole] { curl.addLine(to: CGPoint(x: o.x + q.x, y: o.y + q.y)) } }
            if whole + 1 < b.tendril.count, f > Double(whole) {
                let a = b.tendril[whole], q = b.tendril[whole + 1], u = f - Double(whole)
                curl.addLine(to: CGPoint(x: o.x + a.x + (q.x - a.x) * u, y: o.y + a.y + (q.y - a.y) * u))
            }
            g.stroke(curl, with: .color(stemCol.color), style: StrokeStyle(lineWidth: wTip * 1.5, lineCap: .round, lineJoin: .round))
        }

        // 3. The growing tip glows while the line is being sung.
        // It lights as the shoot is born and goes out over a few frames, instead of switching.
        let tipGlow = smoothstep(b.born, b.born + 0.1, t) * (1 - smoothstep(b.lastWordEnd + 0.25, b.lastWordEnd + 0.4, t))
            * (1 - smoothstep(b.tipX - fs * 0.3, b.tipX, tipNow))
        if tipGlow > 0.005, tipNow > cam - fs, tipNow < cam + W + fs {
            let r = fs * 0.05
            var gl = g
            gl.opacity = g.opacity * tipGlow
            gl.addFilter(.shadow(color: c.highlight.alpha(0.9).color, radius: fs * 0.16))
            gl.fill(Path(ellipseIn: CGRect(x: tipNow - cam - r, y: stemY(b, tipNow) - r, width: 2 * r, height: 2 * r)),
                    with: .color(c.highlight.color))
        }

        // 4. Leaves along the fork.
        for lf in b.leaves where t > lf.appear {
            let age = t - lf.appear
            let grow = m > 0 ? Ease.outBack(age / 0.7, 1.2) : smoothstep(0, 0.4, age)
            drawLeaf(base: lf.base, angle: lf.angle, length: lf.length * grow, cam: cam, fs: fs,
                     color: c.text.alpha(0.24).mix(c.secondary.alpha(0.45), dim), ctx: &g)
        }

        // 5. Buds, their leaves, and words.
        for nd in b.nodes where t >= nd.word.start - 0.01 {
            guard nd.labelX + nd.width > cam - fs, nd.x < cam + W + fs else { continue }
            let age = t - nd.word.start
            let lit = t < nd.litUntil ? 1.0 : 1 - smoothstep(nd.litUntil, nd.litUntil + 0.6, t)
            let pop = m > 0 ? Ease.outBack(age / 0.4, 2.4) : smoothstep(0, 0.2, age)

            // Leaf: unfolds from the stem below the bud.
            let grow = m > 0 ? Ease.outBack((age - 0.05) / 0.65, 1.3) : smoothstep(0.05, 0.4, age)
            let leafCol = c.text.alpha(0.3).mix(c.highlight.alpha(0.62), lit * 0.8).mix(c.secondary.alpha(0.5), dim)
            drawLeaf(base: nd.leafBase, angle: nd.leafAngle, length: nd.leafLength * grow, cam: cam, fs: fs,
                     color: leafCol, ctx: &g)

            // Bud.
            let bud = CGPoint(x: nd.x - cam, y: stemY(b, nd.x))
            let br = fs * 0.085 * pop
            if br > 0.2 {
                let budCol = c.text.mix(c.highlight, lit).mix(c.secondary, dim)
                var gb = g
                if lit > 0.05 { gb.addFilter(.shadow(color: c.highlight.alpha(0.85 * lit).color, radius: fs * 0.2)) }
                gb.fill(Path(ellipseIn: CGRect(x: bud.x - br, y: bud.y - br, width: 2 * br, height: 2 * br)), with: .color(budCol.color))
            }

            // Word: rises into place on its bud; lights left to right as the tip grows beneath it.
            let appear = smoothstep(-0.01, 0.2, age)
            let rise = (1 - Ease.outCubic(age / 0.35)) * fs * 0.22 * m
            let origin = CGPoint(x: nd.labelX - cam, y: nd.baseline + p.descent + rise)
            let baseCol = c.text.mix(c.secondary, dim)
            var gt = g
            gt.opacity = g.opacity * appear          // keep the shoot's own fade (assigning replaces it)
            gt.draw(Text(verbatim: nd.word.text).font(p.font).foregroundStyle(baseCol.color), at: origin, anchor: .bottomLeading)
            if lit > 0.01 {
                let wipe = clamp01((tipNow - nd.labelX) / max(nd.width, 1))
                if wipe > 0 {
                    var gh = gt
                    gh.opacity = gt.opacity * lit
                    if wipe < 1 {
                        gh.clip(to: Path(CGRect(x: origin.x - fs, y: origin.y - fs * 2, width: fs + nd.width * wipe, height: fs * 3)))
                    }
                    gh.addFilter(.shadow(color: c.highlight.alpha(0.7 * lit).color, radius: fs * 0.2))
                    gh.draw(Text(verbatim: nd.word.text).font(p.font).foregroundStyle(c.highlight.color), at: origin, anchor: .bottomLeading)
                }
            }
        }
    }

    static func drawLeaf(base: CGPoint, angle: Double, length L: Double, cam: Double, fs: Double, color: RGBA,
                         ctx g: inout GraphicsContext) {
        guard L > 0.5 else { return }
        let o = CGPoint(x: base.x - cam, y: base.y)
        let ca = cos(angle), sa = sin(angle)
        func at(_ u: Double, _ v: Double) -> CGPoint {   // leaf space (base at 0, tip at 1) -> screen
            CGPoint(x: o.x + (u * ca - v * sa) * L, y: o.y + (u * sa + v * ca) * L)
        }
        var leaf = Path()
        leaf.move(to: at(0, 0))
        leaf.addCurve(to: at(1, 0), control1: at(0.25, -0.34), control2: at(0.7, -0.26))
        leaf.addCurve(to: at(0, 0), control1: at(0.72, 0.24), control2: at(0.3, 0.3))
        g.fill(leaf, with: .color(color.color))
        var rib = Path(); rib.move(to: at(0.02, 0)); rib.addQuadCurve(to: at(0.86, -0.02), control: at(0.45, 0.04))
        g.stroke(rib, with: .color(color.alpha(1.5).color), lineWidth: max(0.6, fs * 0.014))
    }
}
