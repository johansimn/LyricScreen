import SwiftUI

// MARK: - Rain

/// A night window in the rain, lyrics written behind the glass. The pane is fogged: a faint milky
/// film of condensation scatters whatever light sits behind it, so the coming words glow through it
/// soft and unfocused. As each word is sung a finger wipes the fog away from left to right, in step
/// with the voice: clear dark glass with slightly streaky edges, beads of pushed-aside water lining
/// the stroke, a little ridge of water at the fingertip, and behind it the word in crisp focus,
/// freshly lit letters glowing for a moment.
///
/// On the glass sit real drops. Each is a small lens: a darker body (it shows the scene inverted, so
/// the dark ground below lands on top), a thin dark rim where light is bent away, a bright crescent
/// along the bottom (the light above, refracted down), a tiny specular glint near the top, and a
/// miniature upside-down image of the lit lyric. Every drop clears a small halo in the fog around
/// it. New drops land and settle with a wobble; now and then a heavy one lets go and runs, in fits
/// and starts, wandering left and right, swallowing the drops in its path and leaving a clear trail
/// strewn with leftover droplets that slowly fogs over again.
///
/// Everything is a pure function of song time: drops live in seeded cycles, sliding is a
/// closed-form stick-slip curve, and the wipe follows each word's karaoke progress.
enum RainFX {
    static let options = EffectBuilder.Options(baseSize: 54, wrap: 0.74, lineSpacing: 1.5)
    static let enter = 0.5, exit = 0.8

    static func spans(_ d: EffectLayoutDraft) -> [EffectSpan] {
        EffectTiming.standard(d, enter: enter, wordAfter: 1.6, exit: exit)
    }

    static func draw(_ p: EffectLayout, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let fs = p.fontSize, u = p.unit, W = p.W, H = p.H
        let su = max(u, 0.3)                       // drops keep a legible size on tiny canvases
        let motion = env.reduceMotion ? 0.0 : 1.0
        let colors = env.colors
        let cy = p.centreY(env)
        let white = RGBA(1, 1, 1)
        let haze = env.albumBackground.map { $0.light.mix(white, 0.74) } ?? RGBA(0.92, 0.94, 1.0)
        let dropLight = white.mix(colors.highlight, 0.16)
        let stage = p.onStage(t, enter: enter, exit: exit)

        // ---- The lyric wipes (geometry shared by fog, text and beads) ----
        let pad = fs * 0.32
        let hh0 = (p.ascent + p.descent) * 0.56      // half height of the finger stroke
        var bands: [Band] = []
        var lineLight = 0.0
        var lightWeight = 0.0, lightY = 0.0, lightW = 0.0
        var front: (CGPoint, Double)? = nil          // where the voice is: wipe front, brightness
        for s in stage {
            let line = s.line
            let dy = s.shift(p.lineHeight * 0.85)
            var lit = 0.0, total = 0.0
            for r in 0..<line.rows {
                let idx = line.words.indices.filter { line.words[$0].row == r }
                guard let first = idx.first, let last = idx.last else { continue }
                let y = p.rowY(line, r, cy: cy) + dy
                let left = W / 2 + line.words[first].x - pad
                let right = W / 2 + line.words[last].x + line.words[last].width + pad * 0.6
                var f: Double? = nil
                var freshGlow = 0.0
                for (k, wi) in idx.enumerated() {
                    let w = line.words[wi]
                    total += w.width
                    let age = t - w.start
                    guard age > 0 else { continue }
                    lit += w.width * w.progress(at: t)
                    freshGlow = max(freshGlow, Attack.light(age) * exp(-age / 0.9))
                    let ox = W / 2 + w.x
                    let prevRight = k == 0 ? ox - pad * 0.35 : W / 2 + line.words[idx[k - 1]].x + line.words[idx[k - 1]].width
                    let L = min(fs * 0.62, w.width * 0.55)
                    var e = prevRight + (ox + L - prevRight) * Attack.light(age, tau: 0.03) + (w.width - L) * w.progress(at: t)
                    if k == idx.count - 1 { e += pad * 0.6 * w.progress(at: t) }
                    f = max(f ?? e, e)
                }
                guard let fr = f else { continue }
                let firstAge = t - line.words[first].start
                let b = Band(key: line.index * 16 + r, y: y, left: left, front: fr, right: right,
                             hh: hh0 * Attack.light(firstAge, tau: 0.03), presence: s.presence,
                             fresh: freshGlow, seed: p.seed)
                bands.append(b)
                if s.leave < 0.5 { front = (CGPoint(x: fr, y: y), b.fresh * s.presence) }
            }
            if total > 0, s.presence > 0.01 {
                let share = lit / total
                let l = s.presence * share
                lineLight = max(lineLight, l)
                // Blend the halo centre and width across lines instead of snapping from the old
                // line to the new one when their brightnesses cross.
                let w = l * l
                if w > 1e-6 {
                    lightWeight += w
                    let y = p.rowY(line, 0, cy: cy) + dy + Double(line.rows - 1) * p.lineHeight / 2
                    lightY += w * y
                    let lw = max((line.words.map { $0.x + $0.width }.max() ?? W * 0.3) * 2 * share, fs)
                    lightW += w * lw
                }
            }
        }
        let lightCentre = CGPoint(x: W / 2, y: lightWeight > 1e-6 ? lightY / lightWeight : cy)
        let lineWidth = lightWeight > 1e-6 ? lightW / lightWeight : W * 0.3

        // ---- Drops: settled ones, runners, and what runners leave behind ----
        var drops = DropBatch()
        var trails: [(Path, Double, Double, Double, Double)] = []   // path, width, alpha, yTop, yBottom
        let bandTop = cy - Double(maxRows(p)) * p.lineHeight / 2 - fs * 0.45
        let bandBottom = cy + Double(maxRows(p)) * p.lineHeight / 2 + fs * 0.45
        let bandHalfW = W * options.wrap / 2 + fs * 0.4

        // Runners (computed first: settled drops in their path get swallowed).
        let runnerCount = min(max(Int(W * H / 130_000), 3), 11)
        var runners: [Runner] = []
        for k in 0..<runnerCount {
            let (a, b, c) = hash3(k, 0, 70, p.seed)
            let P = 15 + 7 * a
            let shifted = t + c * P + 3
            let n = floor(shifted / P)
            let tc = shifted - n * P
            let (h1, h2, h3) = hash3(k, Int(n), 71, p.seed)
            let (h4, h5, h6) = hash3(k, Int(n), 72, p.seed)
            var y0 = H * (0.03 + 0.5 * h1)
            let x0 = W * (0.03 + 0.94 * h2)
            if y0 > bandTop - 12 * su, y0 < bandBottom, abs(x0 - W / 2) < bandHalfW { y0 = max(bandTop - 14 * su * (1 + h3), 6 * su) }
            let r0 = (5.2 + 3.6 * h3) * su
            let hold = 0.8 + 3.0 * h4
            let v = H * (0.12 + 0.16 * h5) * motion
            let w1 = 2 * Double.pi * (0.45 + 0.4 * h6), w2 = 2 * Double.pi * (1.2 + 0.8 * b)
            let tau = max(tc - hold, 0)
            // Stick-slip: speed v(1 - a cos w1 t - (1-a) cos w2 t) >= 0, starts from rest, stops now and then.
            let dist = v * (tau - 0.62 * sin(w1 * tau) / w1 - 0.38 * sin(w2 * tau) / w2)
            let speed = v * (1 - 0.62 * cos(w1 * tau) - 0.38 * cos(w2 * tau)) / max(2 * v, 1e-6)
            let lambda = 60 * su, amp = r0 * 0.9
            let sx = Double(k) * 13.7 + n * 3.1
            let path: (Double) -> Double = { y in x0 + amp * 2 * (valueNoise((y - y0) / lambda + sx, seed: p.seed &+ 991) - valueNoise(sx, seed: p.seed &+ 991)) }
            let y = y0 + dist
            let r = r0 * (1 + 0.18 * min(dist / max(H, 1), 1)) * Ease.spring(tc, response: 0.22, damping: 0.55)
            let refog = smoothstep(hold + 2.5, P - 0.3, tc)
            runners.append(Runner(x: path(y), y: y, y0: y0, r: r, speed: tau > 0 ? speed : 0, start: t - tc + hold,
                                  v: v, path: path, refog: refog, sliding: tau > 0 && v > 0))
            if tau > 0, dist > 1, refog < 1 {
                // The trail: clear glass narrower than the drop, older parts re-fogging first.
                var tp = Path()
                let yEnd = min(y - r * 0.4, H + r)
                let step = max(4 * su, 2)
                var yy = y0
                tp.move(to: CGPoint(x: path(yy), y: yy))
                while yy < yEnd { yy = min(yy + step, yEnd); tp.addLine(to: CGPoint(x: path(yy), y: yy)) }
                trails.append((tp, r0 * 0.95, 1 - refog, y0, yEnd))
                // Leftover droplets strewn along the trail.
                var j = 0
                var yy2 = y0 + r0 * 1.5
                while yy2 < yEnd - r * 1.2, j < 60 {
                    let (q1, q2, q3) = hash3(k * 997 + j, Int(n), 73, p.seed)
                    let rr = (0.5 + 1.6 * q1 * q1) * su * (1 - refog * 0.6)
                    if q3 > 0.25 {
                        drops.add(Lens(c: CGPoint(x: path(yy2) + (q2 - 0.5) * r0 * 0.9, y: yy2), r: rr, seed: (q1, q2, q3)), light: dropLight)
                    }
                    yy2 += (6 + 18 * q2) * su
                    j += 1
                }
            }
        }

        // Settled drops: land (with a wobble), sit, slowly evaporate, or get swallowed by a runner.
        let settledCount = min(max(Int(W * H / 6_500), 18), 230)
        for j in 0..<settledCount {
            let (a, b, c) = hash3(j, 0, 30, p.seed)
            let L = 14 + 22 * a
            let shifted = t + b * L
            let n = floor(shifted / L)
            let tc = shifted - n * L
            let (h1, h2, h3) = hash3(j, Int(n), 31, p.seed)
            let x = W * h1, y = H * h2
            if y > bandTop, y < bandBottom, abs(x - W / 2) < bandHalfW { continue }   // keep the lyrics legible
            let big = c > 0.9 ? 1.0 : 0.0
            let r0 = (0.8 + 5.2 * h3 * h3 * h3 + 2.5 * big * h3) * su
            let born = t - tc
            // Swallowed by a runner that passed after it landed.
            var gone = false
            for rn in runners where rn.sliding && rn.y > y + r0 && rn.y0 < y {
                let passAt = rn.start + (y - rn.y0) / max(rn.v, 1)
                if passAt > born, abs(rn.path(y) - x) < rn.r * 0.9 + r0 { gone = true; break }
            }
            if gone { continue }
            let grow = env.reduceMotion ? smoothstep(0, 0.25, tc) : Ease.spring(tc, response: 0.2, damping: 0.5)
            let evap = 1 - smoothstep(L - 3, L, tc)
            let r = r0 * grow * (0.6 + 0.4 * evap) * sqrt(evap)
            guard r > 0.25 else { continue }
            let (g1, g2, g3) = hash3(j, Int(n), 32, p.seed)
            drops.add(Lens(c: CGPoint(x: x, y: y), r: r, seed: (g1, g2, g3)), light: dropLight)
            // A big landing throws a couple of satellites.
            if r0 > 3.2 * su {
                for m in 0..<2 {
                    let (s1, s2, s3) = hash3(j * 7 + m, Int(n), 33, p.seed)
                    let ang = s1 * 2 * .pi, dd = r0 * (1.7 + 1.4 * s2)
                    drops.add(Lens(c: CGPoint(x: x + cos(ang) * dd, y: y + sin(ang) * dd), r: (0.5 + 0.9 * s3) * su * min(grow, 1.2) * evap,
                                   seed: (s3, s1, s2)), light: dropLight)
                }
            }
        }
        for rn in runners where rn.r > 0.3 {
            let s = rn.speed
            var lens = Lens(c: CGPoint(x: rn.x, y: rn.y), r: rn.r, seed: (0.3, 0.6, 0.5))
            lens.top = 0.9 + 0.55 * s
            lens.bottom = 1.04 + 0.08 * s
            lens.taper = 0.12 + 0.4 * s
            drops.add(lens, light: dropLight)
        }

        // Beads pushed aside by the finger, lining the top and bottom of each wipe.
        for b in bands where b.hh > 1 {
            let step = max(fs * 0.085, 2.5)
            var i = 0
            var x = b.left + step * 0.5
            while x < b.front - step * 0.3 && i < 400 {
                for side in [-1.0, 1.0] {
                    let (q1, q2, q3) = hash3(b.key * 1000 + i, side > 0 ? 1 : 0, 40, p.seed)
                    guard q3 > 0.22 else { continue }
                    let edge = b.edge(x, side)
                    let rr = (0.55 + 1.9 * q1 * q1) * su * (0.75 + 0.25 * b.presence)
                    let yy = edge + side * (rr * 0.6 + q2 * 2.4 * su)
                    drops.add(Lens(c: CGPoint(x: x + (q2 - 0.5) * step, y: yy), r: rr * b.presence, seed: (q1, q2, q3)), light: dropLight)
                }
                x += step
                i += 1
            }
        }

        // Inverted miniature of the lit line inside every larger drop.
        drops.reflect(centre: lightCentre, width: lineWidth, amount: lineLight, unit: su)

        // ---- 1. The fogged pane ----
        ctx.drawLayer { f in
            let full = Path(CGRect(x: 0, y: 0, width: W, height: H))
            // A thin, uneven film: denser towards the bottom and the corners.
            f.fill(full, with: .color(haze.alpha(0.05).color))
            f.fill(full, with: .linearGradient(Gradient(colors: [haze.alpha(0).color, haze.alpha(0.045).color]),
                                               startPoint: CGPoint(x: 0, y: H * 0.35), endPoint: CGPoint(x: 0, y: H)))
            f.fill(full, with: .radialGradient(Gradient(colors: [haze.alpha(0).color, haze.alpha(0.04).color]),
                                               center: CGPoint(x: W / 2, y: H * 0.45), startRadius: min(W, H) * 0.35, endRadius: max(W, H) * 0.75))
            for k in 0..<3 {
                let (a, b, c) = hash3(k, 0, 50, p.seed)
                let rr = max(W, H) * (0.18 + 0.2 * c)
                f.fill(full, with: .radialGradient(Gradient(colors: [haze.alpha(0.03).color, haze.alpha(0).color]),
                                                   center: CGPoint(x: W * a, y: H * b), startRadius: 0, endRadius: rr))
            }
            // Light behind the glass scatters in the fog: a wide soft halo around the lit line and
            // a brighter one where the voice is.
            if lineLight > 0.01 {
                var g = f
                g.translateBy(x: lightCentre.x, y: lightCentre.y)
                g.scaleBy(x: 1, y: 0.42)
                let rr = lineWidth * 0.75 + fs * 2
                g.fill(Path(ellipseIn: CGRect(x: -rr, y: -rr, width: rr * 2, height: rr * 2)),
                       with: .radialGradient(Gradient(colors: [colors.highlight.alpha(0.09 * lineLight).color, colors.highlight.alpha(0).color]),
                                             center: .zero, startRadius: 0, endRadius: rr))
            }
            if let (c, e) = front, e > 0.01 {
                let rr = fs * 2.4
                f.fill(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                       with: .radialGradient(Gradient(colors: [colors.highlight.alpha(0.12 * e).color, colors.highlight.alpha(0).color]),
                                             center: c, startRadius: 0, endRadius: rr))
            }
            // The words behind the fog: diffused light, not text.
            var soft = f
            soft.addFilter(.blur(radius: max(fs * 0.075, 1)))
            soft.drawLayer { l in
                for s in stage {
                    let dy = s.shift(p.lineHeight * 0.85)
                    var words = Path()
                    for (wi, w) in s.line.words.enumerated() {
                        var o = p.origin(s.line, w, cx: W / 2, cy: cy)
                        o.y += dy
                        words.addPath(p.glyphs(s.line, wi, at: o))
                    }
                    l.fill(words, with: .color(colors.text.alpha(0.42 * s.presence).color))
                }
            }
            // Condensation beads: the fog's grain.
            let beadCount = min(max(Int(W * H / 1_500), 60), 1_000)
            var beads = Path(), sparks = Path()
            for i in 0..<beadCount {
                let (a, b, c) = hash3(i, 13, 1, p.seed)
                let r = (0.45 + 1.15 * c * c) * su
                let x = a * W, y = b * H
                beads.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                if c > 0.45 { sparks.addRect(CGRect(x: x - r * 0.35, y: y + r * 0.25, width: r * 0.7, height: r * 0.45)) }
            }
            f.fill(beads, with: .color(haze.alpha(0.07).color))
            f.fill(sparks, with: .color(white.alpha(0.2).color))

            // Wiped and run-through glass: the fog is gone there.
            var clear = f
            clear.blendMode = .destinationOut
            clear.addFilter(.blur(radius: max(1.6 * su, 0.8)))
            clear.drawLayer { m in
                for b in bands where b.hh > 0.5 {
                    m.fill(b.outline(), with: .color(.white.opacity(0.86 * b.presence)))   // a finger leaves a trace of haze
                    m.fill(b.streaks(fs: fs), with: .color(.white.opacity(0.4 * b.presence)))
                }
                for tr in trails {
                    m.stroke(tr.0, with: .linearGradient(Gradient(colors: [.white.opacity(0.55 * tr.2), .white.opacity(0.95 * tr.2)]),
                                                         startPoint: CGPoint(x: 0, y: tr.3), endPoint: CGPoint(x: 0, y: tr.4)),
                             style: StrokeStyle(lineWidth: tr.1, lineCap: .round, lineJoin: .round))
                }
                m.fill(drops.halos, with: .color(.white.opacity(0.75)))
            }
        }

        // ---- 2. The sung words through clear glass ----
        let feather = max(fs * 0.12, 2)
        for s in stage {
            let dy = s.shift(p.lineHeight * 0.85)
            for b in bands where b.key / 16 == s.line.index {
                var crisp = Path(), fresh = [(Path, Double)]()
                for (wi, w) in s.line.words.enumerated() where w.row == b.key % 16 && t > w.start {
                    var o = p.origin(s.line, w, cx: W / 2, cy: cy)
                    o.y += dy
                    crisp.addPath(p.glyphs(s.line, wi, at: o))
                    guard let shape = p.shape(s.line, wi) else { continue }
                    let L = min(fs * 0.62, w.width * 0.55), dur = max(w.end - w.start, 0.1)
                    for letter in shape.letters {
                        let tl = w.start + max(0, letter.mid - L) / max(w.width - L, 1) * dur
                        let age = t - tl
                        guard age > 0, age < 2.5 else { continue }
                        let a = Attack.light(age) * exp(-age / 0.55) * (1 - smoothstep(1.9, 2.5, age))
                        if a > 0.0002 { fresh.append((letter.path.offsetBy(dx: o.x, dy: o.y), a)) }
                    }
                }
                var l = ctx
                if b.front < b.right + feather {
                    l.clipToLayer { m in
                        m.fill(Path(CGRect(x: b.left - fs, y: b.y - fs * 2, width: b.front - feather - b.left + fs, height: fs * 4)), with: .color(.white))
                        m.fill(Path(CGRect(x: b.front - feather, y: b.y - fs * 2, width: feather * 2, height: fs * 4)),
                               with: .linearGradient(Gradient(colors: [.white, .clear]), startPoint: CGPoint(x: b.front - feather, y: 0),
                                                     endPoint: CGPoint(x: b.front + feather * 0.6, y: 0)))
                    }
                }
                l.fill(crisp, with: .color(colors.text.alpha(s.presence).color))
                for (path, a) in fresh {
                    l.fill(path, with: .color(colors.highlight.alpha(0.85 * a * s.presence).color))
                }
                // Each letter glows only as much as its own fresh-light envelope, so the bloom
                // fades smoothly as the letter cools down (no shared-threshold pop).
                if !fresh.isEmpty {
                    ctx.drawLayer { g in
                        g.addFilter(.blur(radius: fs * 0.22))
                        for (path, a) in fresh {
                            g.fill(path, with: .color(colors.highlight.alpha(0.55 * a * s.presence).color))
                        }
                    }
                }
                // The fingertip's ridge of water at the front of the stroke.
                let ridge = b.tip()
                ctx.stroke(ridge, with: .color(white.alpha(0.32 * b.presence).color), style: StrokeStyle(lineWidth: max(1.1 * su, 0.6), lineCap: .round))
                ctx.stroke(ridge.offsetBy(dx: -1.2 * su, dy: 0), with: .color(RGBA(0, 0, 0, 0.25 * b.presence).color),
                           style: StrokeStyle(lineWidth: max(0.8 * su, 0.5), lineCap: .round))
            }
        }
        // ---- 3. Drops on the glass, in front of everything ----
        drops.render(&ctx, light: dropLight, highlight: colors.highlight, su: su)
    }

    private static func maxRows(_ p: EffectLayout) -> Int { p.lines.map(\.rows).max() ?? 1 }
}

// MARK: - Wipe geometry

private struct Band {
    let key: Int
    let y: Double
    let left: Double
    let front: Double
    let right: Double
    let hh: Double
    let presence: Double
    let fresh: Double
    let seed: UInt64

    /// The top (side -1) or bottom (+1) edge at x: a hand never wipes a ruler-straight line.
    func edge(_ x: Double, _ side: Double) -> Double {
        let d = x - left
        let drift = (valueNoise(d / (hh * 5) + Double(key) * 1.7, seed: seed &+ 17) - 0.5) * hh * 0.38
        let rough = (valueNoise(d / (hh * 0.7) + Double(key) * 3.1 + (side > 0 ? 40 : 0), seed: seed &+ 29) - 0.5) * hh * 0.24
            + (valueNoise(d / (hh * 0.22) + Double(key) * 7.7 + (side > 0 ? 90 : 0), seed: seed &+ 31) - 0.5) * hh * 0.08
        // The finger lands light and presses in: the stroke starts narrow and widens over its first
        // couple of finger-widths, so it reads as a smear, not a capsule.
        let press = 0.5 + 0.5 * smoothstep(0, hh * 3, d)
        return y + drift + side * (hh * press + rough)
    }

    /// The stroke: rough top and bottom edges, a rounded fingertip at each end.
    func outline() -> Path {
        var p = Path()
        let x1 = max(front, left + 0.5)
        let step = max(hh * 0.45, 2)
        p.move(to: CGPoint(x: left, y: edge(left, -1)))
        var x = left
        while x < x1 { x = min(x + step, x1); p.addLine(to: CGPoint(x: x, y: edge(x, -1))) }
        let top = edge(x1, -1), bottom = edge(x1, 1), mid = (top + bottom) / 2, rr = (bottom - top) / 2
        p.addCurve(to: CGPoint(x: x1 + rr * 0.9, y: mid), control1: CGPoint(x: x1 + rr * 0.5, y: top), control2: CGPoint(x: x1 + rr * 0.9, y: mid - rr * 0.5))
        p.addCurve(to: CGPoint(x: x1, y: bottom), control1: CGPoint(x: x1 + rr * 0.9, y: mid + rr * 0.5), control2: CGPoint(x: x1 + rr * 0.5, y: bottom))
        while x > left { x = max(x - step, left); p.addLine(to: CGPoint(x: x, y: edge(x, 1))) }
        let lt = edge(left, -1), lb = edge(left, 1), lm = (lt + lb) / 2, lr = (lb - lt) / 2
        p.addCurve(to: CGPoint(x: left - lr * 0.8, y: lm), control1: CGPoint(x: left - lr * 0.45, y: lb), control2: CGPoint(x: left - lr * 0.8, y: lm + lr * 0.5))
        p.addCurve(to: CGPoint(x: left, y: lt), control1: CGPoint(x: left - lr * 0.8, y: lm - lr * 0.5), control2: CGPoint(x: left - lr * 0.45, y: lt))
        p.closeSubpath()
        return p
    }

    /// Finger ridges: thin partly-cleared streaks along the top and bottom of the stroke.
    func streaks(fs: Double) -> Path {
        var p = Path()
        for j in 0..<10 {
            let (a, b, c) = hash3(key, j, 45, seed)
            let side: Double = j % 2 == 0 ? -1 : 1
            let x0 = left + fs * (0.1 + 1.2 * a)
            let x1 = front - fs * (0.1 + 0.5 * b)
            guard x1 > x0 + 2 else { continue }
            let off = hh * (0.35 + 0.7 * c) * side
            let th = hh * (0.03 + 0.05 * b)
            p.addRoundedRect(in: CGRect(x: x0, y: y + off - th / 2, width: x1 - x0, height: th), cornerSize: CGSize(width: th / 2, height: th / 2))
        }
        return p
    }

    /// The water ridge pushed ahead of the fingertip.
    func tip() -> Path {
        let x1 = max(front, left + 0.5)
        let top = edge(x1, -1), bottom = edge(x1, 1), mid = (top + bottom) / 2, rr = (bottom - top) / 2
        var p = Path()
        p.move(to: CGPoint(x: x1 + rr * 0.15, y: top + rr * 0.12))
        p.addCurve(to: CGPoint(x: x1 + rr * 0.95, y: mid), control1: CGPoint(x: x1 + rr * 0.6, y: top + rr * 0.1), control2: CGPoint(x: x1 + rr * 0.95, y: mid - rr * 0.45))
        p.addCurve(to: CGPoint(x: x1 + rr * 0.15, y: bottom - rr * 0.12), control1: CGPoint(x: x1 + rr * 0.95, y: mid + rr * 0.45), control2: CGPoint(x: x1 + rr * 0.6, y: bottom - rr * 0.1))
        return p
    }
}

private struct Runner {
    let x: Double, y: Double, y0: Double, r: Double, speed: Double, start: Double, v: Double
    let path: (Double) -> Double
    let refog: Double
    let sliding: Bool
}

// MARK: - Drops

/// One drop's outline: slightly irregular (2nd/3rd harmonics), flatter on top, fuller below; a
/// sliding drop gets a narrow tail on top.
private struct Lens {
    var c: CGPoint
    var r: Double
    var seed: (Double, Double, Double)
    var top = 0.9
    var bottom = 1.05
    var taper = 0.08

    func point(_ th: Double, _ k: Double = 1, inset: Double = 0) -> CGPoint {
        let s = sin(th), co = cos(th)
        let wobble = 1 + 0.06 * (seed.0 - 0.5) * cos(2 * th + seed.1 * 6.28) + 0.05 * (seed.2 - 0.5) * cos(3 * th + seed.0 * 6.28)
        let rr = max(r * k * wobble - inset, 0)
        let sy = s < 0 ? top : bottom
        let wx = s < 0 ? 1 - taper * (-s) * (-s) : 1
        return CGPoint(x: c.x + rr * co * wx, y: c.y + rr * s * sy)
    }
}

private struct DropBatch {
    var body = Path(), ring = Path(), lower = Path(), crescent = Path(), core = Path(), glint = Path(), halos = Path()
    var small = Path(), smallLight = Path(), image = Path()
    var lenses: [Lens] = []

    mutating func add(_ d: Lens, light: RGBA) {
        let r = d.r
        guard r > 0.2 else { return }
        halos.addEllipse(in: CGRect(x: d.c.x - r * 1.45, y: d.c.y - r * 1.35, width: r * 2.9, height: r * 2.75))
        if r < 2.2 {
            // Too small for structure: a dark bead with a bright point low inside it.
            small.addEllipse(in: CGRect(x: d.c.x - r, y: d.c.y - r * 0.95, width: r * 2, height: r * 2))
            smallLight.addEllipse(in: CGRect(x: d.c.x - r * 0.45, y: d.c.y + r * 0.25, width: r * 0.9, height: r * 0.5))
            return
        }
        lenses.append(d)
        let n = r > 7 ? 20 : 14
        closed(&body, n) { d.point($0) }
        // Rim: a thin ring just inside the outline.
        closed(&ring, n) { d.point($0) }
        closed(&ring, n) { d.point($0, inset: max(r * 0.09, 0.7)) }
        // Refracted light filling the lower half of the lens.
        lower.addEllipse(in: CGRect(x: d.c.x - r * 0.62, y: d.c.y + r * 0.02, width: r * 1.24, height: r * 0.78 * d.bottom))
        // The crescent: between the outline and an inset that is thickest at the bottom.
        crescentPath(&crescent, d, thick: 0.26, span: 0.92)
        crescentPath(&core, d, thick: 0.11, span: 0.62)
        // Specular glint, upper left; a second faint one, lower right, on big drops.
        let g = d.point(-2.2, 0.52)
        glint.addEllipse(in: CGRect(x: g.x - r * 0.15, y: g.y - r * 0.09, width: r * 0.3, height: r * 0.19))
        if r > 6 {
            let g2 = d.point(0.55, 0.55)
            glint.addEllipse(in: CGRect(x: g2.x - r * 0.05, y: g2.y - r * 0.04, width: r * 0.1, height: r * 0.08))
        }
    }

    /// Every lens shows the bright line upside down, small, on the far side from where it is.
    mutating func reflect(centre: CGPoint, width: Double, amount: Double, unit: Double) {
        guard amount > 0.01 else { return }
        for d in lenses where d.r > 3.2 {
            let dx = centre.x - d.c.x, dy = centre.y - d.c.y
            let dist = (dx * dx + dy * dy).squareRoot()
            let k = 1 / (dist + 240 * unit)
            let ox = -dx * k * d.r * 0.7, oy = -dy * k * d.r * 1.1
            let len = min(d.r * 1.0, d.r * 1.5 * width / (dist + width + 1)) * amount
            let th = max(d.r * 0.07, 0.6)
            let x = d.c.x + ox, y = d.c.y + oy + d.r * 0.1
            image.addRoundedRect(in: CGRect(x: x - len / 2, y: y - th / 2, width: len, height: th), cornerSize: CGSize(width: th / 2, height: th / 2))
        }
    }

    func render(_ ctx: inout GraphicsContext, light: RGBA, highlight: RGBA, su: Double) {
        ctx.fill(small, with: .color(.black.opacity(0.2)))
        ctx.fill(smallLight, with: .color(light.alpha(0.42).color))
        ctx.fill(body, with: .color(.black.opacity(0.24)))
        ctx.fill(lower, with: .color(light.alpha(0.07).color))
        ctx.fill(ring, with: .color(.black.opacity(0.38)), style: FillStyle(eoFill: true))
        ctx.fill(crescent, with: .color(light.alpha(0.34).color))
        ctx.fill(core, with: .color(light.alpha(0.72).color))
        ctx.fill(image, with: .color(highlight.mix(RGBA(1, 1, 1), 0.35).alpha(0.8).color))
        ctx.fill(glint, with: .color(.white.opacity(0.95)))
    }
}

/// A crescent along the bottom of a lens, `thick` (fraction of r) at its middle, tapering to
/// nothing over `span` of the half turn.
private func crescentPath(_ p: inout Path, _ d: Lens, thick: Double, span: Double) {
    let n = 10
    let a0 = Double.pi / 2 - span * Double.pi / 2, a1 = Double.pi / 2 + span * Double.pi / 2
    var pts: [CGPoint] = []
    for i in 0...n {
        let th = a0 + (a1 - a0) * Double(i) / Double(n)
        pts.append(d.point(th, 0.97))
    }
    for i in stride(from: n, through: 0, by: -1) {
        let th = a0 + (a1 - a0) * Double(i) / Double(n)
        let f = sin(Double(i) / Double(n) * .pi)
        pts.append(d.point(th, 0.97, inset: d.r * thick * f * f))
    }
    p.move(to: pts[0])
    for i in 1..<pts.count - 1 {
        let m = CGPoint(x: (pts[i].x + pts[i + 1].x) / 2, y: (pts[i].y + pts[i + 1].y) / 2)
        p.addQuadCurve(to: m, control: pts[i])
    }
    p.addLine(to: pts[pts.count - 1])
    p.closeSubpath()
}

/// A closed smooth outline through n samples of f(theta) (quadratic B-spline through midpoints).
private func closed(_ p: inout Path, _ n: Int, _ f: (Double) -> CGPoint) {
    var pts: [CGPoint] = []
    pts.reserveCapacity(n)
    for i in 0..<n { pts.append(f(Double(i) / Double(n) * 2 * .pi)) }
    func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
    p.move(to: mid(pts[n - 1], pts[0]))
    for i in 0..<n { p.addQuadCurve(to: mid(pts[i], pts[(i + 1) % n]), control: pts[i]) }
    p.closeSubpath()
}
