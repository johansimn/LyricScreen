import SwiftUI
import AppKit
import CoreText

/// Flame: each lyric line is written in white-hot fire. The words sit in a live bed of layered
/// teardrop flames, licking upper tongues, drifting embers, thin smoke and soft bloom; the beat
/// drives every flame's height and brightness, and each word start throws a visible ignition
/// pulse. The letters stay readable because the hottest part of the fire is the glyph itself:
/// white-gold at the core, album-coloured at the edges, with the karaoke edge burning across
/// each word as it is sung. A finished line burns down into embers as the next one ignites.
///
/// Pure function of song time. Layout and glyph outlines are built once in prepare(); all
/// particles are closed-form hash functions of song time, so there is no per-frame state.
struct FlameStyle: LyricStyle {
    struct FlameWord: Sendable {
        let word: LyricWord
        let text: String
        let path: Path
        let width: Double
        let x: Double              // left edge, relative to the row centre
        let row: Int
    }

    struct FlameLine: Sendable {
        let index: Int
        let start: Double
        let end: Double
        let lastWordEnd: Double
        let words: [FlameWord]
        let rows: Int
        let enter: Double
        let exit: Double
    }

    struct Prepared: Sendable {
        let lines: [FlameLine]
        let starts: [Double]
        let width: Double
        let height: Double
        let fontSize: Double
        let ascent: Double
        let descent: Double
        let lineHeight: Double
        let unit: Double
        let seed: UInt64
        let lowPower: Bool
        let reduceMotion: Bool
    }

    static let enterLead = 0.42       // line pre-heats before its first word
    static let exitTail = 1.05        // embers and smoke after a line hands off
    static let beatBPM = 120.0

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let unit = max(min(W / 1512, H / 560, Double(env.maxContentScale)), 0.18)
        let fontSize = max(10, (78 * unit * Double(env.sizeScale)).rounded())
        let ns = env.font.nsFont(size: fontSize)
        let ascent = Double(ns.ascender)
        let descent = Double(-ns.descender)
        let space = Double(measure(" ", ns).width)
        let lineHeight = fontSize * 1.28
        let maxRow = W * (env.surface == .fullScreen ? 0.86 : 0.80)

        var lines: [FlameLine] = []
        lines.reserveCapacity(tl.lines.count)
        var outlineCache: [String: Path] = [:]

        for (li, line) in tl.lines.enumerated() {
            let widths = line.words.map { Double(measure($0.text, ns).width) }
            // Greedy wrap, then each row is centred. Keeping rows balanced avoids orphan words
            // sitting alone while the fire is trying to draw the letterforms.
            var rows: [[Int]] = [[]]
            var rowWidth = 0.0
            for (i, w) in widths.enumerated() {
                let add = rows[rows.count - 1].isEmpty ? w : w + space
                if rowWidth + add > maxRow, !rows[rows.count - 1].isEmpty {
                    rows.append([i]); rowWidth = w
                } else {
                    rows[rows.count - 1].append(i); rowWidth += add
                }
            }
            var placed = [FlameWord](repeating: FlameWord(word: line.words[0], text: "", path: Path(),
                                                         width: 0, x: 0, row: 0), count: line.words.count)
            for (r, row) in rows.enumerated() {
                let total = row.map { widths[$0] }.reduce(0, +) + space * Double(max(row.count - 1, 0))
                var x = -total / 2
                for i in row {
                    let w = line.words[i]
                    let path = outlineCache[w.text] ?? Self.flameOutline(w.text, font: ns, ascent: ascent, descent: descent)
                    outlineCache[w.text] = path
                    placed[i] = FlameWord(word: w, text: w.display, path: path, width: widths[i], x: x, row: r)
                    x += widths[i] + space
                }
            }
            let lastEnd = line.words.last?.end ?? line.start
            var exit = max(line.end, lastEnd + 0.35)
            // Last line: let the fire finish before the song loops instead of cutting off.
            if li + 1 == tl.lines.count, tl.duration > lastEnd {
                exit = max(min(max(exit, lastEnd + 0.2), tl.duration - 0.15), lastEnd)
            }
            lines.append(FlameLine(index: li, start: line.start, end: exit, lastWordEnd: lastEnd,
                                   words: placed, rows: rows.count, enter: line.start - Self.enterLead, exit: exit))
        }

        let starts = lines.map(\.enter)
        return Prepared(lines: lines, starts: starts, width: W, height: H, fontSize: fontSize,
                        ascent: ascent, descent: descent, lineHeight: lineHeight, unit: unit,
                        seed: env.seed, lowPower: env.lowPower, reduceMotion: env.reduceMotion)
    }

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas(colorMode: .extendedLinear) { ctx, _ in
            guard !p.lines.isEmpty else { return }
            let current = Self.lineOnStage(p, t: t)
            guard current >= 0 else { return }
            let beat = Self.beatPulse(t, anchor: p.lines[current].start)
            let m = env.reduceMotion ? 0.32 : 1.0
            let steps = p.lowPower ? 0.55 : (env.surface == .fullScreen ? 1.25 : 1.0)

            Self.drawAtmosphere(p, t: t, env: env, beat: beat, motion: m, ctx: &ctx)

            // The previous line burns down underneath, while the next line pre-heats above it.
            if current > 0 {
                let prev = p.lines[current - 1]
                if t < prev.exit + Self.exitTail {
                    Self.drawLine(prev, p: p, t: t, env: env, beat: beat, motion: m, steps: steps, ctx: &ctx)
                }
            }
            Self.drawLine(p.lines[current], p: p, t: t, env: env, beat: beat, motion: m, steps: steps, ctx: &ctx)
        }
        .frame(width: env.canvas.width, height: env.canvas.height)
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        guard let first = p.lines.first, let last = p.lines.last else { return .idle(until: nil) }
        if t < first.enter { return .idle(until: first.enter) }
        if t > last.exit + Self.exitTail { return .idle(until: nil) }
        let idx = Self.lineOnStage(p, t: t)
        guard idx >= 0 else {
            let next = p.starts.first { $0 > t }
            return .idle(until: next)
        }
        let line = p.lines[idx]
        // Full cadence while a word is igniting or being sung; the living fire still moves at
        // 30 fps between words, and on battery/reduce-motion it relaxes to 24 fps.
        let active = line.words.contains { w in
            t >= w.word.start - 0.20 && t <= w.word.end + 0.35
        }
        if active { return .animating(fps: env.lowPower || env.reduceMotion ? 60 : 120) }
        return .animating(fps: env.lowPower || env.reduceMotion ? 24 : 30)
    }

    // MARK: - Timing

    /// Index of the line whose enter/exit window contains t, or -1 before the first line.
    static func lineOnStage(_ p: Prepared, t: Double) -> Int {
        guard !p.lines.isEmpty, t >= p.lines[0].enter else { return -1 }
        var lo = 0, hi = p.lines.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if p.lines[mid].enter <= t { lo = mid + 1 } else { hi = mid }
        }
        let i = lo - 1
        guard i >= 0, t <= p.lines[i].exit + Self.exitTail else { return -1 }
        return i
    }

    /// Smooth 120 bpm pulse, phase-locked to the line start, so the fire visibly breathes with
    /// the beat without the jump at a wrapped sawtooth.
    @inline(__always) static func beatPulse(_ t: Double, anchor: Double) -> Double {
        let beats = (t - anchor) * (beatBPM / 60.0)
        let phase = 2 * Double.pi * beats
        let wave = 0.5 + 0.5 * cos(phase)
        return wave * wave * wave
    }

    @inline(__always) static func ignitionBurst(word: LyricWord, t: Double) -> Double {
        let age = t - word.start
        guard age >= -0.04 else { return 0 }
        return exp(-max(age, 0) / 0.24) * smoothstep(-0.04, 0.02, age)
    }

    @inline(__always) static func wordHeat(word: LyricWord, t: Double, lineEnd: Double) -> Double {
        let rise = smoothstep(word.start - 0.22, word.start + 0.06, t)
        let fall = 1 - smoothstep(max(word.end, word.start + 0.2), lineEnd + 0.8, t)
        return rise * fall
    }

    // MARK: - Drawing

    static func drawAtmosphere(_ p: Prepared, t: Double, env: StyleEnvironment, beat: Double,
                               motion: Double, ctx: inout GraphicsContext) {
        let c = env.colors
        let W = p.width, H = p.height
        let hot = RGBA(1.0, 0.94, 0.82).mix(c.text, 0.16)
        let amber = RGBA(1.0, 0.50, 0.15).mix(c.highlight, 0.34)
        let ember = RGBA(1.0, 0.22, 0.12).mix(c.highlight, 0.24)
        let center = CGPoint(x: W * 0.5, y: H * 0.56 + sin(t * 0.7) * 3 * motion * p.unit)

        // Wide warm pool behind the words. It swells on the beat.
        let pool = max(W, H) * (0.46 + 0.035 * beat)
        ctx.fill(Path(CGRect(x: 0, y: 0, width: W, height: H)),
                 with: .radialGradient(Gradient(stops: [
                    .init(color: amber.alpha((0.22 + 0.10 * beat) * env.colors.highlight.a).color, location: 0),
                    .init(color: ember.alpha(0.085 + 0.04 * beat).color, location: 0.42),
                    .init(color: ember.alpha(0).color, location: 1),
                 ]), center: center, startRadius: 0, endRadius: pool))

        // Thin heat ribbons: low, wide, translucent bands of warm air that curl behind the fire.
        let ribbonCount = p.lowPower ? 2 : 4
        for i in 0..<ribbonCount {
            let k = Double(i + 1)
            let baseY = H * (0.30 + 0.115 * k)
            var band = Path()
            band.move(to: CGPoint(x: -W * 0.05, y: baseY))
            let steps = 26
            for s in 1...steps {
                let x = -W * 0.05 + W * 1.10 * Double(s) / Double(steps)
                let phase = Double(s) / Double(steps) * 2 * Double.pi * (1.1 + 0.15 * k)
                let y = baseY + sin(phase + t * (0.38 + 0.07 * k) + k * 1.7) * H * 0.026 * motion
                    + sin(phase * 2.3 - t * 0.22 + k) * H * 0.009 * motion
                band.addLine(to: CGPoint(x: x, y: y))
            }
            ctx.stroke(band, with: .linearGradient(Gradient(colors: [.clear, (i % 2 == 0 ? amber : ember).alpha(0.16 + 0.05 * beat).color,
                                                                   RGBA(1, 0.78, 0.50).alpha(0.10).color, .clear]),
                                                   startPoint: CGPoint(x: 0, y: baseY), endPoint: CGPoint(x: W, y: baseY)),
                       style: StrokeStyle(lineWidth: (1.1 + 0.8 * k) * max(p.unit, 0.6), lineCap: .round))
        }

        // Floating ambient embers. They start near the bottom edge and rise across the pool.
        let count = p.reduceMotion ? 8 : (p.lowPower ? 14 : (env.surface == .fullScreen ? 40 : 28))
        var paths = [Path](repeating: Path(), count: 3)
        for i in 0..<count {
            let a = Self.hashUnit(i, 7, 11, p.seed)
            let b = Self.hashUnit(i, 8, 12, p.seed)
            let c2 = Self.hashUnit(i, 9, 13, p.seed)
            let period = 3.4 + 3.8 * a
            let age = (t * (0.65 + 0.35 * motion) + b * period).truncatingRemainder(dividingBy: period)
            let life = age / period
            let x = W * (0.04 + 0.92 * b) + sin(t * (0.34 + 0.25 * c2) + a * 13) * W * 0.030 * motion
            let y = H * (0.94 - 0.94 * life) + sin(t * 0.5 + c2 * 9) * 7 * p.unit * motion
            let fade = sin(.pi * clamp01(life)) * (0.44 + 0.46 * c2) * (0.65 + 0.35 * beat)
            let r = (0.55 + 1.75 * c2 * c2) * max(p.unit, 0.55) * (0.8 + 0.4 * fade)
            if fade <= 0.01 { continue }
            let bucket = min(2, Int(fade * 3))
            paths[bucket].addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            if c2 > 0.72 {
                paths[bucket].addLines([CGPoint(x: x + sin(t * 1.3 + a * 9) * r * 0.5, y: y + r * 3.6),
                                        CGPoint(x: x, y: y)])
            }
        }
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            for (i, path) in paths.enumerated() where !path.isEmpty {
                let col = [ember, amber, hot][i]
                l.fill(path, with: .color(col.alpha(0.30 + 0.18 * Double(i)).color))
            }
        }
    }

    static func drawLine(_ line: FlameLine, p: Prepared, t: Double, env: StyleEnvironment, beat: Double,
                         motion: Double, steps: Double, ctx: inout GraphicsContext) {
        let enter = smoothstep(line.enter, line.enter + 0.48, t)
        let exit = smoothstep(line.exit - 0.08, line.exit + Self.exitTail * 0.86, t)
        let opacity = enter * (1 - exit) * (1 - 0.18 * exit)
        guard opacity > 0.008 else { return }

        let c = env.colors
        let hot = RGBA(1.0, 0.97, 0.90).mix(c.text, 0.17)
        let amber = RGBA(1.0, 0.56, 0.20).mix(c.highlight, 0.37)
        let ember = RGBA(1.0, 0.22, 0.11).mix(c.highlight, 0.23)
        let rose = RGBA(1.0, 0.30, 0.24).mix(c.secondary, 0.20)
        let smoke = RGBA(0.20, 0.11, 0.09).mix(c.secondary, 0.22)
        let unlit = c.text.mix(c.secondary, 0.60).alpha(0.30)

        let cy = p.height * 0.50 - 22 * exit + 18 * (1 - enter)
        let scale = 0.955 + 0.045 * enter - 0.035 * exit
        let centerX = p.width * 0.5
        let halfGlyph = (p.ascent + p.descent) * 0.5

        var g = ctx
        g.opacity = opacity
        g.translateBy(x: centerX, y: cy)
        g.scaleBy(x: scale, y: scale)
        g.translateBy(x: -centerX, y: -cy)

        // A line-level ignition flare: the whole row flashes warmer as each line enters.
        let lineAge = t - line.start
        let lineBurst = lineAge >= -0.04 ? exp(-max(lineAge, 0) / 0.42) * smoothstep(-0.04, 0.04, lineAge) : 0
        let energy = (0.44 + 0.60 * beat + 0.60 * lineBurst) * enter * (1 - exit)

        // Soft line bloom, laid down first so flames and letters sit in front of it.
        let haloR = max(p.width * 0.26, p.fontSize * 5.0)
        let haloCenter = CGPoint(x: centerX, y: cy - p.fontSize * 0.14)
        g.fill(Path(CGRect(x: centerX - haloR, y: cy - haloR, width: haloR * 2, height: haloR * 2)),
               with: .radialGradient(Gradient(stops: [
                    .init(color: amber.alpha(0.20 + 0.09 * energy).color, location: 0),
                    .init(color: ember.alpha(0.065 + 0.035 * energy).color, location: 0.45),
                    .init(color: ember.alpha(0).color, location: 1),
               ]), center: haloCenter, startRadius: 0, endRadius: haloR))

        // 1. Smoke wisps above every word, thin and slow so they do not fog the letters.
        let smokeLayer = p.lowPower ? 2 : 3
        for (wi, w) in line.words.enumerated() {
            guard t >= w.word.start - 0.22 else { continue }
            let wordHeat = Self.wordHeat(word: w.word, t: t, lineEnd: line.exit)
            guard wordHeat > 0.02 else { continue }
            let ox = centerX + w.x
            let oy = cy + (Double(w.row) - Double(line.rows - 1) / 2) * p.lineHeight
            let ageBase = max(0, t - w.word.start)
            for k in 0..<smokeLayer {
                let h1 = Self.hashUnit(line.index, wi, 100 + k, p.seed)
                let h2 = Self.hashUnit(line.index, wi, 110 + k, p.seed)
                let h3 = Self.hashUnit(line.index, wi, 120 + k, p.seed)
                let rise = (ageBase * (0.34 + 0.18 * h1) + h2 * 0.6).truncatingRemainder(dividingBy: 1.75) / 1.75
                let a = sin(.pi * rise) * 0.11 * wordHeat * (1 - exit * 0.8)
                guard a > 0.005 else { continue }
                let sx = ox + w.width * (0.18 + 0.64 * h3) + sin(t * 0.8 + h1 * 12) * p.fontSize * 0.24 * rise * motion
                let sy = oy - halfGlyph - p.fontSize * (0.45 + 1.85 * rise)
                let r = p.fontSize * (0.22 + 0.42 * rise) * (0.8 + 0.4 * h2)
                g.fill(Path(ellipseIn: CGRect(x: sx - r, y: sy - r * 1.45, width: r * 2, height: r * 2.9)),
                       with: .radialGradient(Gradient(colors: [smoke.alpha(a).color, smoke.alpha(0).color]),
                                             center: CGPoint(x: sx, y: sy), startRadius: 0, endRadius: r * 1.8))
            }
        }

        // 2. Flames. Each word gets a row of layered tongues anchored along the top of its glyphs,
        // plus small side licks; they lean with the beat and spring up on every word ignition.
        for (wi, w) in line.words.enumerated() {
            guard t >= w.word.start - 0.24 else { continue }
            let ox = centerX + w.x
            let oy = cy + (Double(w.row) - Double(line.rows - 1) / 2) * p.lineHeight
            let wordHeat = Self.wordHeat(word: w.word, t: t, lineEnd: line.exit)
            guard wordHeat > 0.02 else { continue }
            let burst = Self.ignitionBurst(word: w.word, t: t)
            let baseCount = p.lowPower ? 6 : (env.surface == .fullScreen ? 18 : 13)
            let count = max(4, Int((Double(baseCount) * steps).rounded()))
            let wordEnergy = (0.66 + 0.34 * wordHeat) * (0.72 + 0.48 * beat + 0.62 * burst)

            // Outer fire: soft, wide tongues, drawn additively with blur.
            var outer = Path()
            var inner = Path()
            var tips: [(CGPoint, Double, Double)] = []
            for k in 0..<count {
                let h1 = Self.hashUnit(line.index, wi, 200 + k, p.seed)
                let h2 = Self.hashUnit(line.index, wi, 230 + k, p.seed)
                let h3 = Self.hashUnit(line.index, wi, 260 + k, p.seed)
                let u = (Double(k) + 0.5 + (h1 - 0.5) * 0.65) / Double(count)
                let baseX = ox + w.width * (0.03 + 0.94 * clamp01(u))
                let baseY = oy - halfGlyph * (0.62 + 0.34 * h3) + p.fontSize * 0.06
                let flicker1 = sin(t * (5.2 + 3.4 * h2) + h1 * 21 + Double(line.index) * 1.3)
                let flicker2 = sin(t * (9.1 + 2.0 * h1) + h3 * 17 + 1.7)
                let flick = 1 + motion * (0.15 * flicker1 + 0.065 * flicker2)
                let tall = p.fontSize * (0.58 + 0.66 * h2) * wordEnergy * flick
                let width = p.fontSize * (0.15 + 0.12 * h3) * (0.72 + 0.42 * wordHeat)
                let sway = (sin(t * (2.1 + 1.4 * h3) + h2 * 15) * p.fontSize * 0.12
                    + sin(t * 5.4 + h1 * 9) * p.fontSize * 0.035) * motion + burst * p.fontSize * 0.05 * (h1 - 0.5)
                let tip = CGPoint(x: baseX + sway, y: baseY - tall)
                Self.addTongue(&outer, base: CGPoint(x: baseX, y: baseY), width: width * 1.28, tip: tip,
                               lean: sway * 0.35, curl: width * 0.35)
                Self.addTongue(&inner, base: CGPoint(x: baseX, y: baseY + p.fontSize * 0.06), width: width * 0.68,
                               tip: CGPoint(x: baseX + sway * 0.72, y: baseY - tall * 0.80),
                               lean: sway * 0.22, curl: width * 0.18)
                tips.append((tip, width, h1))
            }
            g.drawLayer { l in
                l.blendMode = .plusLighter
                l.addFilter(.blur(radius: max(1.5, p.fontSize * 0.14)))
                l.fill(outer, with: .linearGradient(Gradient(stops: [
                    .init(color: ember.alpha(0.48 + 0.14 * wordEnergy).color, location: 0),
                    .init(color: amber.alpha(0.60 + 0.12 * wordEnergy).color, location: 0.42),
                    .init(color: amber.alpha(0.0).color, location: 1),
                ]), startPoint: CGPoint(x: 0, y: oy + halfGlyph), endPoint: CGPoint(x: 0, y: oy - p.fontSize * 1.55)))
            }
            // Brighter inner tongues, unblurred for crispness, plus their white-hot cores.
            g.drawLayer { l in
                l.blendMode = .plusLighter
                l.fill(inner, with: .linearGradient(Gradient(stops: [
                    .init(color: hot.alpha(0.86 + 0.12 * wordHeat).color, location: 0),
                    .init(color: amber.alpha(0.72).color, location: 0.48),
                    .init(color: rose.alpha(0.0).color, location: 1),
                ]), startPoint: CGPoint(x: 0, y: oy), endPoint: CGPoint(x: 0, y: oy - p.fontSize * 1.25)))
            }
            // Tiny detached flame tips sparking off the tallest tongues.
            for (tip, width, h) in tips where h > 0.58 {
                let r = max(0.8, width * 0.20)
                g.fill(Path(ellipseIn: CGRect(x: tip.x - r, y: tip.y - r * 1.5, width: r * 2, height: r * 3)), with: .color(hot.alpha(0.42 + 0.3 * wordEnergy).color))
            }
        }

        // 3. Embers: a continuous upward stream from every word, plus a dense burst at ignition.
        var emberBuckets = [Path](repeating: Path(), count: 3)
        for (wi, w) in line.words.enumerated() {
            guard t >= w.word.start - 0.18 else { continue }
            let ox = centerX + w.x
            let oy = cy + (Double(w.row) - Double(line.rows - 1) / 2) * p.lineHeight
            let heat = Self.wordHeat(word: w.word, t: t, lineEnd: line.exit)
            guard heat > 0.01 else { continue }
            let burst = Self.ignitionBurst(word: w.word, t: t)
            let count = p.reduceMotion ? 7 : (p.lowPower ? 14 : Int((28 * steps).rounded()))
            for k in 0..<count {
                let h1 = Self.hashUnit(line.index, wi, 400 + k, p.seed)
                let h2 = Self.hashUnit(line.index, wi, 450 + k, p.seed)
                let h3 = Self.hashUnit(line.index, wi, 500 + k, p.seed)
                let period = 1.45 + 1.65 * h1
                let elapsed = max(0.0, t - w.word.start + 0.15)
                let age = (elapsed + h2 * period).truncatingRemainder(dividingBy: period)
                let life = clamp01(age / period)
                let spawnX = ox + w.width * (0.02 + 0.96 * h3) + (h1 - 0.5) * p.fontSize * 0.14
                let drift = sin(age * (1.3 + 1.7 * h2) + h1 * 15 + Double(wi)) * p.fontSize * (0.16 + 0.22 * h2) * motion
                let x = spawnX + drift * (0.35 + life)
                let y = oy - halfGlyph * 0.45 - age * p.fontSize * (0.48 + 0.55 * h2)
                    + cos(age * 1.7 + h3 * 9) * p.fontSize * 0.05 * motion
                let fade = sin(.pi * life) * (0.70 + 0.30 * burst) * heat
                let r = p.fontSize * (0.018 + 0.034 * h1 * h1) * (0.8 + 0.5 * burst)
                let bucket = min(2, Int(fade * 3))
                if fade < 0.015 { continue }
                emberBuckets[bucket].addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                if h3 > 0.52 {
                    let tail = CGPoint(x: x + drift * 0.55, y: y + p.fontSize * (0.10 + 0.16 * h2))
                    emberBuckets[bucket].addLines([tail, CGPoint(x: x, y: y)])
                }
            }
        }
        g.drawLayer { l in
            l.blendMode = .plusLighter
            for (i, path) in emberBuckets.enumerated() where !path.isEmpty {
                let col = [rose, amber, hot][i]
                l.fill(path, with: .color(col.alpha(0.36 + 0.22 * Double(i)).color))
            }
        }

        // 4. Words: unlit letterforms wait in the fire's shadow; the sung word burns in from the
        // left edge with a white-hot karaoke edge and a tight bloom around the glyphs.
        for w in line.words {
            let w0 = w.word
            let ox = centerX + w.x
            let oy = cy + (Double(w.row) - Double(line.rows - 1) / 2) * p.lineHeight
            let wordPath = w.path.offsetBy(dx: ox, dy: oy)
            let lit = smoothstep(w0.start - 0.12, w0.start + 0.05, t)
            let progress = lit <= 0 ? 0 : clamp01((t - w0.start + 0.08) / max(w0.end - w0.start, 0.12))
            let burst = Self.ignitionBurst(word: w0, t: t)
            let heat = Self.wordHeat(word: w0, t: t, lineEnd: line.exit)

            // Unlit silhouette stays legible against the flames.
            g.fill(wordPath, with: .color(unlit.color))
            if progress >= 0.999 {
                let glowR = p.fontSize * (0.13 + 0.14 * beat + 0.20 * burst)
                g.drawLayer { l in
                    l.blendMode = .plusLighter
                    l.addFilter(.blur(radius: max(1.2, glowR)))
                    l.fill(wordPath, with: .color(amber.alpha(0.68 + 0.25 * heat).color))
                }
                g.fill(wordPath, with: .linearGradient(Gradient(stops: [
                    .init(color: hot.color, location: 0),
                    .init(color: hot.mix(amber, 0.22 + 0.15 * beat).color, location: 0.46),
                    .init(color: c.highlight.mix(amber, 0.46).color, location: 1),
                ]), startPoint: CGPoint(x: ox + w.width * 0.5, y: oy + halfGlyph),
                   endPoint: CGPoint(x: ox + w.width * 0.5, y: oy - halfGlyph)))
                // A white core keeps the letter centres crisp after the warm wash.
                g.fill(wordPath, with: .color(RGBA(1, 0.985, 0.95).alpha(0.30 + 0.12 * heat).color))
            } else if progress > 0.001 {
                let edge = ox - 10 + (w.width + 20) * progress
                let yTop = oy - halfGlyph - p.fontSize * 0.4
                let yHeight = (halfGlyph + p.fontSize * 0.4) * 2
                g.drawLayer { l in
                    l.blendMode = .plusLighter
                    l.addFilter(.blur(radius: max(1.0, p.fontSize * 0.12)))
                    l.clipToLayer { mask in
                        mask.fill(Path(CGRect(x: ox - 12, y: yTop, width: max(0, edge - (ox - 12)), height: yHeight)), with: .color(.white))
                    }
                    l.fill(wordPath, with: .color(amber.alpha(0.55 + 0.2 * heat).color))
                }
                g.clipToLayer { mask in
                    mask.fill(Path(CGRect(x: ox - 12, y: yTop, width: max(0, edge - (ox - 12)), height: yHeight)), with: .color(.white))
                }
                g.fill(wordPath, with: .linearGradient(Gradient(stops: [
                    .init(color: hot.color, location: 0),
                    .init(color: hot.mix(amber, 0.22).color, location: 0.48),
                    .init(color: c.highlight.mix(amber, 0.48).color, location: 1),
                ]), startPoint: CGPoint(x: ox, y: oy + halfGlyph), endPoint: CGPoint(x: ox, y: oy - halfGlyph)))
                // Burning wick at the karaoke edge.
                let wx = max(ox, min(ox + w.width, edge))
                let wr = p.fontSize * (0.10 + 0.05 * burst)
                g.drawLayer { l in
                    l.blendMode = .plusLighter
                    l.addFilter(.blur(radius: max(1, wr * 0.8)))
                    l.fill(Path(ellipseIn: CGRect(x: wx - wr, y: oy - halfGlyph * 0.8 - wr * 1.7,
                                                  width: wr * 2, height: halfGlyph * 1.6 + wr * 3.4)),
                           with: .radialGradient(Gradient(colors: [RGBA(1, 0.98, 0.90).alpha(0.90).color,
                                                                    amber.alpha(0.42).color, amber.alpha(0).color]),
                                                 center: CGPoint(x: wx, y: oy), startRadius: 0, endRadius: max(wr * 1.5, halfGlyph)))
                }
            }
            // Word ignition spark ring at its start, on top of the bloom.
            if burst > 0.02, !p.reduceMotion {
                let ringAge = t - w0.start
                if ringAge >= 0, ringAge < 0.42 {
                    let r = p.fontSize * (0.24 + 1.25 * Ease.outCubic(ringAge / 0.42))
                    let ringAlpha = (1 - smoothstep(0.22, 0.42, ringAge)) * 0.36
                    let ringRect = CGRect(x: ox + w.width * 0.5 - r, y: oy - r * 0.64, width: r * 2, height: r * 1.28)
                    g.stroke(Path(ellipseIn: ringRect), with: .color(amber.alpha(ringAlpha).color), lineWidth: max(0.8, p.fontSize * 0.035))
                }
            }
        }
    }

    /// Adds one curved flame tongue, base at `base`, tip at `tip`. The two flanks bow outward and
    /// curl back to the base so the silhouette reads as a teardrop, not a triangle.
    @inline(__always) static func addTongue(_ path: inout Path, base: CGPoint, width: Double, tip: CGPoint,
                                             lean: Double, curl: Double) {
        let left = CGPoint(x: base.x - width, y: base.y)
        let right = CGPoint(x: base.x + width, y: base.y)
        let shoulderY = base.y + (tip.y - base.y) * 0.30
        let neckY = base.y + (tip.y - base.y) * 0.70
        path.move(to: left)
        path.addCurve(to: tip,
                      control1: CGPoint(x: left.x - width * 0.36 + lean * 0.55, y: shoulderY),
                      control2: CGPoint(x: tip.x - width * 0.42 + curl, y: neckY))
        path.addCurve(to: right,
                      control1: CGPoint(x: tip.x + width * 0.36 + curl * 0.5, y: neckY),
                      control2: CGPoint(x: right.x + width * 0.34 + lean * 0.30, y: shoulderY))
        path.addQuadCurve(to: left, control: CGPoint(x: base.x, y: base.y + width * 0.34))
        path.closeSubpath()
    }

    // MARK: - Glyph outlines

    /// The text's glyph outlines, left edge at x = 0, vertical centre at y = 0 (y down).
    static func flameOutline(_ s: String, font: NSFont, ascent: Double, descent: Double) -> Path {
        let attr = NSAttributedString(string: s, attributes: [.font: font])
        let line = CTLineCreateWithAttributedString(attr)
        let out = CGMutablePath()
        let baseline = (ascent - descent) / 2
        for run in (CTLineGetGlyphRuns(line) as? [CTRun]) ?? [] {
            let count = CTRunGetGlyphCount(run)
            guard count > 0 else { continue }
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
            let runFont = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
            for i in 0..<count {
                guard let glyph = CTFontCreatePathForGlyph(runFont, glyphs[i], nil) else { continue }
                let transform = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: positions[i].x, ty: baseline)
                out.addPath(glyph, transform: transform)
            }
        }
        return Path(out)
    }

    // MARK: - Deterministic noise

    @inline(__always) static func hashUnit(_ a: Int, _ b: Int, _ c: Int, _ seed: UInt64) -> Double {
        var z = seed &+ UInt64(bitPattern: Int64(a)) &* 0x9E3779B97F4A7C15
            &+ UInt64(bitPattern: Int64(b)) &* 0xC2B2AE3D27D4EB4F
            &+ UInt64(bitPattern: Int64(c)) &* 0x165667B19E3779F9
        z = z &+ 0x9E3779B97F4A7C15
        var x = z
        x = (x ^ (x >> 30)) &* 0xBF58476D1CE4E5B9
        x = (x ^ (x >> 27)) &* 0x94D049BB133111EB
        return Double((x ^ (x >> 31)) >> 11) / Double(1 << 53)
    }
}
