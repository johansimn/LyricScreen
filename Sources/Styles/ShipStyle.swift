import SwiftUI
import AppKit
import simd

/// Ship: the whole song is set as a wall of text on a plane in 3D. Each word flies in from the
/// camera and lands in its slot as it is sung; the camera glides row to row and the wall drifts.
///
/// 3D without 3D rendering: the wall is a plane, so world->screen is a homography. Each word is
/// drawn with the *affine* that best matches that homography at the word's centre (its Jacobian).
/// Text stays vector-sharp at every scale and costs one Canvas text draw per visible word.
///
/// Determinism: nothing here is drawn with a gradient. Gradient fills are dithered by the
/// renderer, and the dither of the first frames a process draws differs from later ones, so a
/// gradient scrim made identical times render different pixels depending on render order.
struct ShipStyle: LyricStyle {
    struct Word: Sendable {
        let text: String
        let line: Int
        let start: Double, end: Double, lineEnd: Double
        let recede: Double                   // the line has been replaced: fade to secondary from here
        let u: Double, v: Double            // centre on the wall, points (wall centre column = 0)
        let width: Double                    // advance width, points (for the edge fade)
        let side: Double                     // 0.4...1: how far right of its slot it starts
    }
    /// A stretch with no word in the air (the intro, an instrumental break): three dots breathe
    /// in the slot where the next word will land.
    struct Rest: Sendable {
        let from: Double, to: Double         // visible window (fades included)
        let next: Int                        // word that ends the rest
    }
    struct Prepared: Sendable {
        let words: [Word]
        let rowFirstWord: [Int]              // index of the first word of each row (+ sentinel)
        let rowV: [Double]
        let font: Font
        let fontSize: Double
        let unit: Double                     // fontSize / 48: scales every world-space tunable
        let focusU: SettledSteps
        let focusV: SettledSteps
        let lineChanges: [Double]            // line start times, for the dolly bump
        let flightStarts: [Double]           // sorted, for demand()
        let rests: [Rest]
        let fadeOut: Double                  // song end: the wall dissolves from here
        let fadeLength: Double
        let calm: [(from: Double, to: Double)] // reduce motion: when anything still changes (sorted by from)
    }

    // Tunables (points at 48 pt text, seconds, radians)
    static let flight = 0.34                 // word leaves the camera this long before its onset
    static let approachDepth = 340.0         // how far in front of the wall it starts
    static let focal = 1250.0                // smaller = stronger perspective
    static let restMin = 3.0                 // silences shorter than this get no dots
    static let fadeOutDuration = 1.6

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        // 50 pt on the full lock-screen band, proportionally smaller in the window and the tiles.
        let fit = min(env.canvas.width / 1100, env.canvas.height / 560, env.maxContentScale)
        let size = max(9, (50 * env.sizeScale * fit).rounded())
        let unit = size / 48
        let ns = env.font.nsFont(size: size)
        let lineH = size * 1.16
        let wallW = min(env.canvas.width * 0.78, size * 24)
        let space = measure(" ", ns).width
        var words: [Word] = []
        var rowFirst: [Int] = []
        var rowV: [Double] = []
        var rng = SeededRandom(env.seed, 7)
        // A line recedes once it is over and the next line's first word is in the air.
        let launches = tl.lines.map { $0.words.first.map { $0.start - Self.flight } ?? Double.infinity }
        var nextLaunch = [Double](repeating: .infinity, count: tl.lines.count)
        for li in stride(from: tl.lines.count - 2, through: 0, by: -1) { nextLaunch[li] = min(launches[li + 1], nextLaunch[li + 1]) }
        for (li, line) in tl.lines.enumerated() {
            var x = 0.0
            rowFirst.append(words.count); rowV.append(Double(rowV.count) * lineH)
            for w in line.words {
                let ww = measure(w.text, ns).width
                if x > 0, x + ww > wallW {
                    x = 0
                    rowFirst.append(words.count); rowV.append(Double(rowV.count) * lineH)
                }
                words.append(Word(text: w.text, line: li, start: w.start, end: w.end, lineEnd: line.end,
                                  recede: nextLaunch[li].isFinite ? max(line.end, nextLaunch[li]) + 0.2 : 1e9,
                                  u: x + ww / 2 - wallW / 2, v: rowV.last!, width: ww,
                                  side: rng.range(0.4, 1)))   // always from the reading side
                x += ww + space
            }
        }
        rowFirst.append(words.count)
        // Camera target: rows exactly, words half way (a gentle pan along the row).
        let times = words.map { $0.start - 0.45 }
        let focusU = SettledSteps(times: times, values: words.map { $0.u * 0.5 },
                                  initial: words.first.map { $0.u * 0.5 } ?? 0, duration: 0.9)
        let focusV = SettledSteps(times: times, values: words.map(\.v),
                                  initial: words.first?.v ?? 0, duration: 0.8)
        // Rests: before the first word, and every silence long enough to notice.
        var rests: [Rest] = []
        // The intro dots fade in from the song's start (no pop when playback, or the demo, begins).
        if let first = words.first { rests.append(Rest(from: 0, to: first.start - Self.flight, next: 0)) }
        for k in words.indices.dropFirst() where words[k].start - words[k - 1].end >= Self.restMin {
            rests.append(Rest(from: words[k - 1].end + 1.0, to: words[k].start - Self.flight, next: k))
        }
        let lastEnd = words.map(\.end).max() ?? 0
        var fadeOut = lastEnd + 2.5, fadeLength = Self.fadeOutDuration
        if tl.duration > lastEnd {             // done before the song ends (the demo loops)
            fadeOut = max(min(fadeOut, tl.duration - fadeLength), lastEnd)
            fadeLength = min(fadeLength, max(tl.duration - fadeOut, 0.3))
        }
        // Reduce motion: everything that still changes without the drift, for demand().
        var calm: [(from: Double, to: Double)] = []
        for w in words {
            calm.append((w.start - 0.45, w.start + 0.6))        // focus pan, flight, fade-in, landing
            calm.append((w.end, w.end + 0.9))                   // afterglow
            calm.append((w.recede, w.recede + 1.4))             // recede to secondary
        }
        for l in tl.lines { calm.append((l.start - 0.45, l.start + 0.75)) }   // dolly bump
        for r in rests { calm.append((r.from, r.from + 0.5)); calm.append((r.to - 0.35, r.to)) }
        calm.append((fadeOut, fadeOut + fadeLength))
        calm.sort { $0.from < $1.from }
        return Prepared(words: words, rowFirstWord: rowFirst, rowV: rowV,
                        font: Font(ns as CTFont), fontSize: size, unit: unit,
                        focusU: focusU, focusV: focusV, lineChanges: tl.lines.map(\.start),
                        flightStarts: words.map { $0.start - Self.flight }, rests: rests, fadeOut: fadeOut,
                        fadeLength: fadeLength, calm: calm)
    }

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas(rendersAsynchronously: false) { ctx, size in
            Self.draw(p, t: t, env: env, ctx: &ctx, size: size)
        }
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        guard !p.words.isEmpty, t < p.fadeOut + p.fadeLength else { return .idle(until: nil) }
        // Landing words move fast. flightStarts is sorted: the word in the air is the last launched.
        let k = Self.lowerBound(p.flightStarts, t + 1e-9) - 1
        if k >= 0, t < p.words[k].start + 0.6 { return .animating(fps: 120) }
        if t >= p.fadeOut { return .animating(fps: 60) }
        if env.reduceMotion {                                  // no drift and no breathing: sleep between changes
            var next: Double? = nil
            for span in p.calm {
                if span.from > t { next = span.from; break }
                if t < span.to { return .animating(fps: 60) }
            }
            return .idle(until: next)
        }
        return .animating(fps: 60)                             // drift is slow; 60 is plenty
    }

    // MARK: Camera

    struct Camera {
        let rot: simd_double3x3
        let dist: Double
        let f: Double
        let center: CGPoint

        /// World point relative to the focus -> camera space -> screen, plus the 2x2 Jacobian
        /// of the projection w.r.t. wall (u, v) at that point, as a CGAffineTransform.
        func place(du: Double, dv: Double, dz: Double) -> CGAffineTransform? {
            let p = rot * SIMD3(du, dv, dz) + SIMD3(0, 0, dist)
            guard p.z > dist * 0.05 else { return nil }
            let c0 = rot.columns.0, c1 = rot.columns.1
            let iz2 = f / (p.z * p.z)
            return CGAffineTransform(
                a: (c0.x * p.z - p.x * c0.z) * iz2, b: (c0.y * p.z - p.y * c0.z) * iz2,
                c: (c1.x * p.z - p.x * c1.z) * iz2, d: (c1.y * p.z - p.y * c1.z) * iz2,
                tx: center.x + f * p.x / p.z, ty: center.y + f * p.y / p.z)
        }
    }

    static func camera(_ p: Prepared, t: Double, env: StyleEnvironment, size: CGSize) -> Camera {
        let m = env.reduceMotion ? 0.0 : 1.0
        let tau = 2 * Double.pi
        // Incommensurate periods: the drift never visibly repeats.
        let yaw = -0.08 + m * (0.20 * sin(tau * t / 23) + 0.05 * sin(tau * t / 11.3 + 1.1))
        let pitch = 0.13 + m * (0.08 * sin(tau * t / 29 + 0.4))
        let roll = m * 0.025 * sin(tau * t / 19 + 2)
        // Dolly back a little through each line change and return (sin^2 bump over 1.2 s: it leaves
        // and returns with zero velocity, and bumps of close lines merge instead of cutting off).
        var rest = 1.0
        var li = lowerBound(p.lineChanges, t + 0.45 + 1e-9) - 1
        while li >= 0 {
            let x = (t - (p.lineChanges[li] - 0.45)) / 1.2
            if x >= 1 { break }
            let s = sin(Double.pi * x)
            rest *= 1 - s * s
            li -= 1
        }
        let bump = 1 - rest
        let f = focal * p.unit
        let dist = f * (1 + m * 0.035 * sin(tau * t / 17)) * (1 + 0.07 * bump)
        let rot = rotZ(roll) * rotX(pitch) * rotY(yaw)
        return Camera(rot: rot, dist: dist, f: f, center: CGPoint(x: size.width / 2, y: size.height * 0.56))
    }

    static func rotX(_ a: Double) -> simd_double3x3 {
        simd_double3x3(rows: [SIMD3(1, 0, 0), SIMD3(0, cos(a), -sin(a)), SIMD3(0, sin(a), cos(a))])
    }
    static func rotY(_ a: Double) -> simd_double3x3 {
        simd_double3x3(rows: [SIMD3(cos(a), 0, sin(a)), SIMD3(0, 1, 0), SIMD3(-sin(a), 0, cos(a))])
    }
    static func rotZ(_ a: Double) -> simd_double3x3 {
        simd_double3x3(rows: [SIMD3(cos(a), -sin(a), 0), SIMD3(sin(a), cos(a), 0), SIMD3(0, 0, 1)])
    }

    // MARK: Drawing

    static func draw(_ p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext, size: CGSize) {
        guard !p.words.isEmpty else { return }
        let ending = 1 - smoothstep(p.fadeOut, p.fadeOut + p.fadeLength, t)
        guard ending > 0.001 else { return }
        let cam = camera(p, t: t, env: env, size: size)
        let fu = p.focusU.value(at: t), fv = p.focusV.value(at: t)
        let c = env.colors
        let u = p.unit

        // Every word fades out before it reaches an edge of the band, so the wall never looks cut.
        let edgeY = size.height * 0.17, edgeX = size.width * 0.07
        func edgeFade(_ xf: CGAffineTransform, halfW: Double) -> Double {
            let hx = abs(xf.a) * halfW + abs(xf.c) * p.fontSize * 0.5
            let hy = abs(xf.b) * halfW + abs(xf.d) * p.fontSize * 0.5
            return smoothstep(hy * 0.6, hy * 0.6 + edgeY, xf.ty) * smoothstep(hy * 0.6, hy * 0.6 + edgeY, size.height - xf.ty)
                * smoothstep(hx * 0.8, hx * 0.8 + edgeX, xf.tx) * smoothstep(hx * 0.8, hx * 0.8 + edgeX, size.width - xf.tx)
        }

        // Cull to rows near the focus (binary search on row v).
        let reach = size.height * 0.9 + p.fontSize * 2
        let firstRow = max(lowerBound(p.rowV, fv - reach) - 1, 0)
        let lastRow = min(lowerBound(p.rowV, fv + reach), p.rowV.count - 1)
        let launched = lowerBound(p.flightStarts, t + 1e-9) - 1
        let currentLine = launched >= 0 ? p.words[launched].line : -1

        if firstRow <= lastRow {
            for wi in p.rowFirstWord[firstRow]..<p.rowFirstWord[lastRow + 1] {
                let w = p.words[wi]
                let launch = w.start - flight
                guard t >= launch else { continue }               // not yet thrown
                if w.line > currentLine + 1 { continue }

                // Flight: closed-form spring, overshoots slightly into the wall and settles.
                let age = t - launch
                let e = env.reduceMotion ? smoothstep(0, flight, age) : Ease.spring(age, response: 0.46, damping: 0.62)
                let dz = -approachDepth * u * (1 - e)
                // Comes in from the camera (perspective alone pulls it toward the screen centre), a
                // little from the right so it never covers the word before it.
                // Shrinking (u, v) by the depth ratio cancels perspective parallax, so the word grows
                // and shrinks in place instead of swinging out over its neighbours.
                let k = (cam.dist + dz) / cam.dist
                let du = (w.u - fu) * k + w.side * 40 * u * (1 - e)
                let dv = (w.v - fv) * k - 24 * u * (1 - e)
                guard var xf = cam.place(du: du, dv: dv, dz: dz) else { continue }
                if !env.reduceMotion { xf = CGAffineTransform(rotationAngle: w.side * 0.12 * (1 - e)).concatenating(xf) }

                // Colour: lit while sung, settles to text, earlier lines recede to secondary. All of it
                // is continuous in t: the afterglow keeps decaying across a line change.
                let afterglow = 1 - smoothstep(w.end, w.end + 0.9, t)
                let col = c.text.mix(c.highlight, t < w.start ? 1 : afterglow)
                    .mix(c.secondary, smoothstep(w.recede, w.recede + 1.4, t))
                let alpha = smoothstep(0, 0.12, age) * edgeFade(xf, halfW: w.width / 2) * ending
                guard alpha > 0.01 else { continue }

                var g = ctx
                g.concatenate(xf)
                g.opacity = alpha
                if afterglow > 0.02 {
                    g.addFilter(.shadow(color: c.highlight.alpha(0.75 * afterglow).color, radius: p.fontSize * 0.22))
                }
                g.draw(Text(w.text).font(p.font).foregroundStyle(col.color), at: .zero, anchor: .center)
            }
        }

        drawRest(p, t: t, env: env, cam: cam, fu: fu, fv: fv, ctx: &ctx, fade: edgeFade)
    }

    /// Three dots breathing, one after another, on the wall where the next word will land.
    static func drawRest(_ p: Prepared, t: Double, env: StyleEnvironment, cam: Camera, fu: Double, fv: Double,
                         ctx: inout GraphicsContext, fade: (CGAffineTransform, Double) -> Double) {
        guard let rest = p.rests.first(where: { t >= $0.from && t < $0.to }) else { return }
        let vis = smoothstep(rest.from, rest.from + 0.5, t) * (1 - smoothstep(rest.to - 0.35, rest.to - 0.02, t))
        guard vis > 0.01 else { return }
        let w = p.words[rest.next]
        let left = w.u - w.width / 2                         // the slot's leading edge
        let r = p.fontSize * 0.075
        for i in 0..<3 {
            let du = left + r + Double(i) * p.fontSize * 0.34 - fu
            guard let xf = cam.place(du: du, dv: w.v - fv + p.fontSize * 0.08, dz: 0) else { continue }
            let phase = env.reduceMotion ? 0.5 : 0.5 + 0.5 * sin(2 * Double.pi * (t / 1.5 - Double(i) * 0.16))
            let a = vis * (0.3 + 0.55 * phase) * fade(xf, p.fontSize)
            let s = r * (0.85 + 0.25 * phase)
            var g = ctx
            g.concatenate(xf)
            g.fill(Path(ellipseIn: CGRect(x: -s, y: -s, width: 2 * s, height: 2 * s)), with: .color(env.colors.text.alpha(a).color))
        }
    }

    static func lowerBound(_ a: [Double], _ x: Double) -> Int {
        var lo = 0, hi = a.count
        while lo < hi { let m = (lo + hi) / 2; if a[m] < x { lo = m + 1 } else { hi = m } }
        return lo
    }
}
