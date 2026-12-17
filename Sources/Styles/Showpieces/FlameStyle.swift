import SwiftUI
import AppKit
import CoreText

/// Flame: each lyric line burns above a full-width live fire bed and a roaring wall of side
/// flames. Large, widely spaced words stay crisp and white-hot in a protected reading corridor,
/// while layered teardrop tongues, licking side columns, smoke, heat ribbons, streaks of embers
/// and word-ignition jets fill the whole stage. The 120 bpm beat and every sung word drive the
/// fire's height and brightness. Nothing crosses the safe gap under the words, so no flame eats
/// the letters.
///
/// Pure function of song time. Layout, glyph outlines, colours and every particle are built once
/// or derived from closed-form hash functions, so there is no per-frame state and every seek
/// renders the same picture. Blur is limited to one far-fire layer and one text-bloom layer.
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
        let wordGap: Double
        let unit: Double
        let seed: UInt64
        let lowPower: Bool
        let reduceMotion: Bool
    }

    static let enterLead = 0.44       // line pre-heats before its first word
    static let exitTail = 1.0         // embers and smoke after a line hands off
    static let beatBPM = 120.0

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let unit = max(min(W / 1512, H / 560, Double(env.maxContentScale)), 0.18)
        let fontSize = max(12, (90 * unit * Double(env.sizeScale)).rounded())
        let ns = env.font.nsFont(size: fontSize)
        let ascent = Double(ns.ascender)
        let descent = Double(-ns.descender)
        let space = Double(measure(" ", ns).width)
        // Airier word spacing than the plain space glyph, so the fire never crowds the words.
        let wordGap = max(space * 1.08, fontSize * 0.34)
        let lineHeight = fontSize * 1.34
        let maxRow = W * (env.surface == .fullScreen ? 0.85 : 0.81)

        var lines: [FlameLine] = []
        lines.reserveCapacity(tl.lines.count)
        var outlineCache: [String: Path] = [:]

        for (li, line) in tl.lines.enumerated() {
            guard !line.words.isEmpty else { continue }
            let widths = line.words.map { Double(measure($0.text, ns).width) }
            // Greedy wrap, then each row is centred. The generous wrap keeps rows readable.
            var rows: [[Int]] = [[]]
            var rowWidth = 0.0
            for (i, w) in widths.enumerated() {
                let add = rows[rows.count - 1].isEmpty ? w : w + wordGap
                if rowWidth + add > maxRow, !rows[rows.count - 1].isEmpty {
                    rows.append([i]); rowWidth = w
                } else {
                    rows[rows.count - 1].append(i); rowWidth += add
                }
            }
            var placed = [FlameWord](repeating: FlameWord(word: line.words[0], text: "", path: Path(),
                                                         width: 0, x: 0, row: 0), count: line.words.count)
            for (r, row) in rows.enumerated() {
                let total = row.map { widths[$0] }.reduce(0, +) + wordGap * Double(max(row.count - 1, 0))
                var x = -total / 2
                for i in row {
                    let w = line.words[i]
                    let path = outlineCache[w.text] ?? Self.flameOutline(w.text, font: ns, ascent: ascent, descent: descent)
                    outlineCache[w.text] = path
                    placed[i] = FlameWord(word: w, text: w.display, path: path, width: widths[i], x: x, row: r)
                    x += widths[i] + wordGap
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
                        ascent: ascent, descent: descent, lineHeight: lineHeight, wordGap: wordGap,
                        unit: unit, seed: env.seed, lowPower: env.lowPower, reduceMotion: env.reduceMotion)
    }

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas(colorMode: .extendedLinear) { ctx, _ in
            guard !p.lines.isEmpty else { return }
            let current = Self.lineOnStage(p, t: t)
            guard current >= 0 else { return }
            let line = p.lines[current]
            let beat = env.dynamics.map { 0.65 * $0.hit + 0.35 * $0.bass } ?? Self.beatPulse(t, anchor: line.start)
            let motion = env.reduceMotion ? 0.24 : 1.0
            let detail = env.reduceMotion ? 0.36 : (p.lowPower ? 0.58 : 1.0)
            let geo = Self.layout(line, p: p, env: env, t: t, isPrevious: false)

            Self.drawBackdrop(p, line: line, geo: geo, t: t, env: env, beat: beat, motion: motion, detail: detail, ctx: &ctx)
            Self.drawFireWall(p, geo: geo, t: t, env: env, beat: beat, motion: motion, detail: detail, ctx: &ctx)
            Self.drawForegroundBed(p, geo: geo, t: t, env: env, beat: beat, motion: motion, detail: detail, ctx: &ctx)

            // The previous line lifts away while the next one ignites, so two large lines never
            // sit on top of one another for long.
            if current > 0 {
                let prev = p.lines[current - 1]
                if t < prev.exit + Self.exitTail {
                    let pg = Self.layout(prev, p: p, env: env, t: t, isPrevious: true)
                    Self.drawLine(prev, geo: pg, p: p, t: t, env: env, beat: beat, motion: motion,
                                  detail: detail, isPrevious: true, ctx: &ctx)
                }
            }
            Self.drawLine(line, geo: geo, p: p, t: t, env: env, beat: beat, motion: motion,
                          detail: detail, isPrevious: false, ctx: &ctx)
            Self.drawForegroundSparks(p, geo: geo, t: t, env: env, beat: beat, motion: motion, detail: detail, ctx: &ctx)

            // The window stage lays its white title and family label over the bottom-left of the
            // preview; keep that corner smoky so the header stays legible over the white-hot fire.
            if env.surface == .preview && p.width >= 900 {
                ctx.drawLayer { l in
                    l.translateBy(x: 0, y: p.height)
                    l.scaleBy(x: 1, y: 0.36)
                    let reach = max(620 * max(p.unit, 0.8), p.height * 1.20)
                    let rect = CGRect(x: 0, y: -reach, width: reach, height: reach)
                    l.fill(Path(rect), with: .radialGradient(Gradient(stops: [
                        .init(color: RGBA(0.02, 0.01, 0.01, 0.86).color, location: 0),
                        .init(color: RGBA(0.02, 0.01, 0.01, 0.70).color, location: 0.42),
                        .init(color: RGBA(0.02, 0.01, 0.01, 0.30).color, location: 0.74),
                        .init(color: RGBA(0.02, 0.01, 0.01, 0).color, location: 1),
                    ]), center: .zero, startRadius: 0, endRadius: reach))
                }
            }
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
        let active = line.words.contains { w in
            t >= w.word.start - 0.20 && t <= w.word.end + 0.35
        }
        if active { return .animating(fps: env.lowPower || env.reduceMotion ? 60 : 120) }
        return .animating(fps: env.lowPower || env.reduceMotion ? 24 : 60)
    }

    // MARK: - Timing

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

    /// Smooth 120 bpm pulse, phase-locked to the line start.
    @inline(__always) static func beatPulse(_ t: Double, anchor: Double) -> Double {
        let beats = (t - anchor) * (beatBPM / 60.0)
        let wave = 0.5 + 0.5 * cos(2 * Double.pi * beats)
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

    // MARK: - Stage geometry

    /// The readable text block and the clear gap between it and any flame tip.
    struct SceneLayout {
        let W, H: Double
        let top, fs, unit, halfGlyph, lineHeight: Double
        let centerX, cy: Double
        let rows: Int
        let enter, exit: Double
        let isPrevious: Bool
        let textLeft, textRight, textTop, textBottom: Double
        let safeBottom: Double       // no flame tip may rise above this line
        let floorY: Double

        func rowY(_ row: Int) -> Double {
            cy + (Double(row) - Double(rows - 1) / 2) * lineHeight
        }
    }

    static func layout(_ line: FlameLine, p: Prepared, env: StyleEnvironment, t: Double, isPrevious: Bool) -> SceneLayout {
        let top = Double(env.topInset)
        let usableH = max(p.height - top, 1)
        let baseCy = top + usableH * 0.425
        let enter = smoothstep(line.enter, line.enter + 0.44, t)
        let exit: Double
        if isPrevious {
            // Hand over promptly: the outgoing line starts lifting as the next one pre-heats and
            // clears before the new line settles, so two large lines never print on top of one another.
            let start = max(line.lastWordEnd, line.exit - Self.enterLead)
            let end = max(start + 0.22, line.exit - 0.14)
            exit = smoothstep(start, end, t)
        } else {
            exit = smoothstep(line.exit - 0.08, line.exit + Self.exitTail * 0.78, t)
        }
        // Lift the old line well clear of the incoming one; bring the new line in from below.
        let shift = isPrevious ? -Ease.outCubic(exit) * p.lineHeight * 1.05
                             : (1 - enter) * p.lineHeight * 0.26 - exit * p.lineHeight * 0.32
        let cy = baseCy + shift
        let halfGlyph = (p.ascent + p.descent) * 0.5
        var minX = Double.infinity, maxX = -Double.infinity
        for w in line.words {
            minX = min(minX, Double(w.x))
            maxX = max(maxX, Double(w.x + w.width))
        }
        if !minX.isFinite { minX = -p.fontSize; maxX = p.fontSize }
        let centerX = p.width / 2
        let rowTop = cy - Double(line.rows - 1) / 2 * p.lineHeight
        let rowBottom = cy + Double(line.rows - 1) / 2 * p.lineHeight
        let pad = p.fontSize * 0.16
        let textLeft = centerX + minX - pad
        let textRight = centerX + maxX + pad
        let textTop = rowTop - halfGlyph - p.fontSize * 0.04
        let textBottom = rowBottom + halfGlyph + p.fontSize * 0.10
        let floorY = p.height * 0.975
        return SceneLayout(W: p.width, H: p.height, top: top, fs: p.fontSize, unit: p.unit,
                           halfGlyph: halfGlyph, lineHeight: p.lineHeight, centerX: centerX, cy: cy,
                           rows: line.rows, enter: enter, exit: exit, isPrevious: isPrevious,
                           textLeft: textLeft, textRight: textRight, textTop: textTop, textBottom: textBottom,
                           safeBottom: textBottom + p.fontSize * 0.34, floorY: floorY)
    }

    // MARK: - Atmosphere

    static func drawBackdrop(_ p: Prepared, line: FlameLine, geo: SceneLayout, t: Double, env: StyleEnvironment,
                             beat: Double, motion: Double, detail: Double, ctx: inout GraphicsContext) {
        let W = p.width, H = p.height, u = p.unit
        let c = env.colors
        let hot = RGBA(1.0, 0.95, 0.84).mix(c.text, 0.14)
        let amber = RGBA(1.0, 0.52, 0.16).mix(c.highlight, 0.34)
        let ember = RGBA(1.0, 0.23, 0.10).mix(c.highlight, 0.22)
        let deep = RGBA(0.10, 0.035, 0.02).mix(c.secondary, 0.12)
        let smoke = RGBA(0.13, 0.085, 0.075).mix(c.secondary, 0.24)

        // Deep, smoky stage that still lets the album wallpaper tint show through at the top.
        ctx.fill(Path(CGRect(x: 0, y: 0, width: W, height: H)),
                 with: .linearGradient(Gradient(stops: [
                    .init(color: RGBA(0.015, 0.012, 0.020, 0.34).color, location: 0),
                    .init(color: deep.alpha(0.24).color, location: 0.56),
                    .init(color: deep.alpha(0.48).color, location: 1),
                 ]), startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: H)))

        // Huge warm furnace glow across the lower stage; the beat pushes it up and out.
        let furnaceC = CGPoint(x: W * 0.5, y: H * 0.86)
        let furnaceR = max(W, H) * (0.72 + 0.035 * beat)
        ctx.fill(Path(CGRect(x: 0, y: 0, width: W, height: H)),
                 with: .radialGradient(Gradient(stops: [
                    .init(color: amber.alpha((0.24 + 0.10 * beat) * c.highlight.a).color, location: 0),
                    .init(color: ember.alpha(0.16 + 0.05 * beat).color, location: 0.30),
                    .init(color: ember.alpha(0.045).color, location: 0.62),
                    .init(color: ember.alpha(0).color, location: 1),
                 ]), center: furnaceC, startRadius: 0, endRadius: furnaceR))

        // A dark elliptical veil behind the lyric block keeps the words clean over the glow and
        // visually pulls them forward from the fire.
        let blockCenter = CGPoint(x: (geo.textLeft + geo.textRight) / 2, y: (geo.textTop + geo.textBottom) / 2)
        let veilW = max(geo.textRight - geo.textLeft + p.fontSize * 2.0, p.fontSize * 4)
        let veilH = max(geo.textBottom - geo.textTop + p.fontSize * 1.4, p.fontSize * 2.8)
        let veil = CGRect(x: blockCenter.x - veilW / 2, y: blockCenter.y - veilH / 2, width: veilW, height: veilH)
        ctx.drawLayer { l in
            l.addFilter(.blur(radius: max(14, 30 * p.unit)))
            l.fill(Path(ellipseIn: veil.insetBy(dx: veilW * 0.08, dy: veilH * 0.10)),
                    with: .color(RGBA(0.025, 0.015, 0.015, 0.44).color))
        }

        // Slow smoke plumes in the upper corners, made from soft radial gradients (no blur pass).
        let plumes = p.reduceMotion ? 2 : (p.lowPower ? 3 : 5)
        for i in 0..<plumes {
            let a = hashUnit(i, 3, 17, p.seed)
            let b = hashUnit(i, 4, 18, p.seed)
            let x = W * (0.04 + 0.92 * a) + sin(t * (0.12 + 0.09 * b) + a * 8) * W * 0.045 * motion
            let y = geo.top + H * (0.04 + 0.26 * b) - sin(t * 0.17 + b * 5) * H * 0.02 * motion
            let rx = p.fontSize * (2.3 + 3.0 * a) * (0.75 + 0.25 * motion)
            let ry = p.fontSize * (1.6 + 2.2 * b)
            let rect = CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2)
            ctx.fill(Path(ellipseIn: rect), with: .radialGradient(Gradient(colors: [
                smoke.alpha(0.13 + 0.07 * a).color, smoke.alpha(0.05).color, smoke.alpha(0).color,
            ]), center: CGPoint(x: x, y: y), startRadius: 0, endRadius: max(rx, ry)))
        }

        // Broad heat shimmer ribbons hugging the fire line.
        let ribbons = p.reduceMotion ? 2 : (p.lowPower ? 3 : 5)
        for i in 0..<ribbons {
            let k = Double(i + 1)
            let baseY = H * (0.62 + 0.072 * k)
            var band = Path()
            band.move(to: CGPoint(x: -W * 0.04, y: baseY))
            let steps = 30
            for s in 1...steps {
                let x = -W * 0.04 + W * 1.08 * Double(s) / Double(steps)
                let phase = Double(s) / Double(steps) * 2 * Double.pi * (1.25 + 0.17 * k)
                let y = baseY + sin(phase + t * (0.46 + 0.08 * k) + k * 1.5) * H * 0.020 * motion
                    + sin(phase * 2.2 - t * 0.31 + k * 2.1) * H * 0.008 * motion
                band.addLine(to: CGPoint(x: x, y: y))
            }
            let alpha = (0.10 + 0.045 * beat) * (i % 2 == 0 ? 1.0 : 0.72)
            ctx.stroke(band, with: .linearGradient(Gradient(colors: [
                .clear, amber.alpha(alpha).color, hot.alpha(alpha * 0.55).color, ember.alpha(alpha * 0.7).color, .clear,
            ]), startPoint: CGPoint(x: 0, y: baseY), endPoint: CGPoint(x: W, y: baseY)),
                       style: StrokeStyle(lineWidth: (1.1 + 0.65 * k) * max(u, 0.65), lineCap: .round))
        }

        // Wide, soft smoke drifts around the bottom corners.
        for i in 0..<4 {
            let side: Double = i % 2 == 0 ? 0.08 : 0.92
            let h = hashUnit(i, 29, 31, p.seed)
            let x = W * side + sin(t * 0.22 + h * 7) * W * 0.05 * motion
            let y = H * (0.86 + 0.06 * h)
            let rx = p.fontSize * (2.8 + 1.6 * h)
            let ry = p.fontSize * (0.9 + 0.5 * h)
            let rect = CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2)
            ctx.fill(Path(ellipseIn: rect), with: .radialGradient(Gradient(colors: [
                smoke.alpha(0.20).color, smoke.alpha(0.07).color, smoke.alpha(0).color,
            ]), center: CGPoint(x: x, y: y), startRadius: 0, endRadius: max(rx, ry)))
        }

        // Ambient embers drift up across the whole stage, behind the fire wall.
        drawAmbientEmbers(p, t: t, env: env, beat: beat, motion: motion, detail: detail, front: false, ctx: &ctx)
    }

    static func drawAmbientEmbers(_ p: Prepared, t: Double, env: StyleEnvironment, beat: Double,
                                  motion: Double, detail: Double, front: Bool, ctx: inout GraphicsContext) {
        let W = p.width, H = p.height
        let c = env.colors
        let hot = RGBA(1.0, 0.95, 0.84).mix(c.text, 0.14)
        let amber = RGBA(1.0, 0.54, 0.17).mix(c.highlight, 0.34)
        let ember = RGBA(1.0, 0.22, 0.10).mix(c.highlight, 0.22)
        let count = Int((front ? 30.0 : 74.0) * detail)
        guard count > 0 else { return }
        var buckets = [Path](repeating: Path(), count: 3)
        for i in 0..<count {
            let salt = front ? 700 : 600
            let a = hashUnit(i, salt + 1, 11, p.seed)
            let b = hashUnit(i, salt + 2, 12, p.seed)
            let c2 = hashUnit(i, salt + 3, 13, p.seed)
            let period = 3.0 + 4.2 * a
            let speed = front ? (0.80 + 0.45 * b) : (0.42 + 0.38 * b)
            let raw = t * speed * (front ? 1 : 0.85 + 0.15 * motion) + c2 * period
            let age = raw.truncatingRemainder(dividingBy: period)
            let life = age / period
            let x0 = W * (front ? (0.02 + 0.96 * b) : (0.02 + 0.96 * a))
            let x = x0 + sin(t * (0.22 + 0.34 * c2) + a * 19) * W * (front ? 0.055 : 0.035) * motion
            let y = H * (0.99 - 1.04 * life) + sin(t * 0.42 + c2 * 11) * 8 * p.unit * motion
            let fade = sin(.pi * clamp01(life)) * (0.42 + 0.46 * c2) * (0.68 + 0.32 * beat)
            guard fade > 0.015 else { continue }
            let r = (front ? 0.75 + 2.25 * c2 * c2 : 0.55 + 1.65 * c2 * c2) * max(p.unit, 0.55) * (front ? 1.0 : 0.88)
            let bucket = min(2, Int(fade * 3))
            let px = max(-10, min(W + 10, x)), py = max(-10, min(H + 10, y))
            buckets[bucket].addEllipse(in: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2))
            if c2 > (front ? 0.62 : 0.70) {
                let dx = sin(t * (1.1 + a) + c2 * 9) * r * (front ? 1.7 : 1.0)
                buckets[bucket].addLines([CGPoint(x: px + dx, y: py + r * (front ? 3.4 : 2.6)), CGPoint(x: px, y: py)])
            }
        }
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            for (i, path) in buckets.enumerated() where !path.isEmpty {
                let col = [ember, amber, hot][i]
                l.fill(path, with: .color(col.alpha((front ? 0.36 : 0.26) + 0.16 * Double(i)).color))
            }
        }
    }

    // MARK: - Fire wall and foreground bed

    /// The highest a flame tip at `x` may reach: tall outside the lyric block, held below the
    /// protected gap under the words.
    @inline(__always) static func clearanceHeight(x: Double, geo: SceneLayout, env: StyleEnvironment, p: Prepared, baseY: Double) -> Double {
        let margin = geo.fs * 0.62
        let inside = x > geo.textLeft - margin && x < geo.textRight + margin
        let tipLimit = inside ? geo.safeBottom : geo.top + geo.fs * 0.12
        return max(0, baseY - tipLimit)
    }

    static func drawFireWall(_ p: Prepared, geo: SceneLayout, t: Double, env: StyleEnvironment,
                             beat: Double, motion: Double, detail: Double, ctx: inout GraphicsContext) {
        let W = p.width, H = p.height, fs = p.fontSize, m = motion
        let c = env.colors
        let hot = RGBA(1.0, 0.96, 0.86).mix(c.text, 0.14)
        let amber = RGBA(1.0, 0.54, 0.17).mix(c.highlight, 0.34)
        let ember = RGBA(1.0, 0.23, 0.10).mix(c.highlight, 0.22)
        let rose = RGBA(1.0, 0.31, 0.23).mix(c.secondary, 0.16)
        let floorY = geo.floorY

        var farOuter = Path(), farMid = Path(), farCore = Path()
        var nearOuter = Path(), nearMid = Path(), nearCore = Path()
        var scratch = Path()

        // Main wall: a dense row of flames across the whole canvas. Flames behind the lyric
        // block are capped below the safe gap; side and corner flames are huge.
        let wallCount = max(9, Int((W / (fs * 0.52)) * detail))
        for i in 0..<wallCount {
            let h1 = hashUnit(i, 11, 1, p.seed)
            let h2 = hashUnit(i, 12, 2, p.seed)
            let h3 = hashUnit(i, 13, 3, p.seed)
            let x = -fs * 0.45 + (W + fs * 0.9) * (Double(i) + 0.5 + (h1 - 0.5) * 0.55) / Double(wallCount)
            let baseY = floorY + fs * (0.05 + 0.10 * h3)
            let maxH = clearanceHeight(x: x, geo: geo, env: env, p: p, baseY: baseY)
            guard maxH > fs * 0.16 else { continue }
            let beatLift = 0.86 + 0.28 * beat
            let body = (0.36 + 0.58 * pow(h2, 0.72)) * beatLift
            let tall = min(maxH, maxH * body + fs * 0.44 * beat * h3)
            let flick = 1 + m * (0.16 * sin(t * (3.1 + 2.6 * h1) + h2 * 17)
                + 0.085 * sin(t * (6.4 + 2.0 * h3) + h1 * 11)
                + 0.045 * cos(t * (10.2 + h2 * 3.0) + h3 * 7))
            let height = max(fs * 0.36, tall * flick * 1.12)
            let sway = sin(t * (1.8 + 1.8 * h2) + h3 * 13) * fs * (0.16 + 0.22 * h1) * m
                + sin(t * 4.4 + h1 * 8) * fs * 0.065 * m + beat * fs * 0.06 * (h3 - 0.5)
            let width = fs * (0.26 + 0.26 * h1) * (0.88 + 0.24 * beat)
            addFlame(&farOuter, &farMid, &farCore, base: CGPoint(x: x, y: baseY), width: width,
                     height: height, sway: sway, seed: h1, hot: false)

            // A smaller licking companion breaks up the rhythm of the wall.
            let side = (h3 > 0.5 ? 1.0 : -1.0) * width * (0.75 + 0.35 * h2)
            let sx = x + side
            let sMax = clearanceHeight(x: sx, geo: geo, env: env, p: p, baseY: baseY)
            if sMax > fs * 0.22 {
                let sHeight = min(sMax, height * (0.48 + 0.34 * h2) + fs * 0.1 * beat)
                let sSway = -sway * 0.52 + sin(t * (2.2 + 1.7 * h3) + h1 * 7) * fs * 0.08 * m
                addFlame(&farOuter, &farMid, &scratch, base: CGPoint(x: sx, y: baseY + fs * 0.02), width: width * 0.62,
                         height: sHeight, sway: sSway, seed: h3, hot: false)
            }
        }

        // Hero columns at the far left and right of the lyric block: the big framing fire.
        let margin = fs * 0.62
        let leftEnd = geo.textLeft - margin
        let rightStart = geo.textRight + margin
        let heroBase = floorY + fs * 0.06
        for side in 0..<2 {
            let zoneStart = side == 0 ? max(-fs * 0.15, 0) : rightStart
            let zoneEnd = side == 0 ? leftEnd : min(W + fs * 0.15, W)
            let zone = zoneEnd - zoneStart
            guard zone > fs * 0.34 else { continue }
            let count = p.reduceMotion ? 1 : (zone > fs * 1.2 ? 3 : 2)
            for k in 0..<count {
                let h1 = hashUnit(side, 71 + k, 41, p.seed)
                let h2 = hashUnit(side, 72 + k, 42, p.seed)
                let h3 = hashUnit(side, 73 + k, 43, p.seed)
                let frac = (Double(k) + 0.5 + (h1 - 0.5) * 0.35) / Double(count)
                let x = zoneStart + zone * frac
                let maxH = clearanceHeight(x: x, geo: geo, env: env, p: p, baseY: heroBase)
                guard maxH > fs * 0.5 else { continue }
                let height = maxH * (0.62 + 0.34 * h2) * (0.84 + 0.30 * beat)
                    * (1 + m * 0.085 * sin(t * (2.0 + 1.3 * h1) + h2 * 14))
                let sway = sin(t * (1.15 + 0.9 * h2) + h3 * 9 + Double(side)) * fs * (0.26 + 0.20 * h1) * m
                    + (side == 0 ? -1 : 1) * fs * 0.12 * (1 + 0.3 * beat)
                let width = fs * (0.34 + 0.20 * h1) * (0.90 + 0.16 * beat)
                addFlame(&farOuter, &farMid, &farCore, base: CGPoint(x: x, y: heroBase), width: width,
                         height: height, sway: sway, seed: h1, hot: true)
            }
        }

        // Colour depth: a cool blue gas root under the orange body and a hot white seam right at
        // the floor. This keeps the fire from reading as flat orange and makes the white-hot
        // flames pop.
        let blue = RGBA(0.20, 0.50, 1.0).mix(c.highlight, 0.08)
        let whiteHot = RGBA(1.0, 0.97, 0.90)
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            let rootRect = CGRect(x: 0, y: floorY - fs * 0.28, width: W, height: H - (floorY - fs * 0.28))
            l.fill(Path(rootRect), with: .linearGradient(Gradient(stops: [
                .init(color: blue.alpha(0).color, location: 0),
                .init(color: blue.alpha(0.16 + 0.08 * beat).color, location: 0.40),
                .init(color: RGBA(0.55, 0.75, 1.0).alpha(0.26 + 0.12 * beat).color, location: 0.72),
                .init(color: blue.alpha(0.05).color, location: 1),
            ]), startPoint: CGPoint(x: 0, y: rootRect.minY), endPoint: CGPoint(x: 0, y: rootRect.maxY)))
            l.addFilter(.blur(radius: max(1.2, fs * 0.06)))
            var seam = Path()
            seam.move(to: CGPoint(x: 0, y: floorY + fs * 0.04))
            seam.addLine(to: CGPoint(x: W, y: floorY + fs * 0.04))
            l.stroke(seam, with: .color(whiteHot.alpha(0.30 + 0.14 * beat).color),
                     style: StrokeStyle(lineWidth: max(1.2, fs * 0.055), lineCap: .round))
        }
        // A wide red-orange furnace glow behind the whole wall, pumping with the beat.
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            l.addFilter(.blur(radius: max(8, fs * 0.55)))
            let furnace = Path(ellipseIn: CGRect(x: -W * 0.10, y: geo.top + (H - geo.top) * 0.34,
                                                 width: W * 1.20, height: (H - geo.top) * 0.95))
            l.fill(furnace, with: .radialGradient(Gradient(stops: [
                .init(color: ember.alpha(0.16 + 0.10 * beat).color, location: 0),
                .init(color: amber.alpha(0.10 + 0.07 * beat).color, location: 0.55),
                .init(color: ember.alpha(0).color, location: 1),
            ]), center: CGPoint(x: W * 0.5, y: H * 0.92), startRadius: 0, endRadius: max(W * 0.62, H * 0.8)))
        }

        // Far fire: one soft additive layer across the whole wall.
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            l.addFilter(.blur(radius: max(2.0, fs * (p.lowPower ? 0.13 : 0.19))))
            l.fill(farOuter, with: .linearGradient(Gradient(stops: [
                .init(color: ember.alpha(0.48 * (0.8 + 0.3 * beat)).color, location: 0),
                .init(color: amber.alpha(0.56 * (0.8 + 0.3 * beat)).color, location: 0.42),
                .init(color: hot.alpha(0.52).color, location: 0.72),
                .init(color: amber.alpha(0).color, location: 1),
            ]), startPoint: CGPoint(x: 0, y: H), endPoint: CGPoint(x: 0, y: geo.top - fs * 0.2)))
        }
        // Crisp inner tongues and white-hot cores.
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            l.fill(farMid, with: .linearGradient(Gradient(stops: [
                .init(color: hot.alpha(0.58 + 0.12 * beat).color, location: 0),
                .init(color: amber.alpha(0.52 + 0.10 * beat).color, location: 0.48),
                .init(color: rose.alpha(0.0).color, location: 1),
            ]), startPoint: CGPoint(x: 0, y: H), endPoint: CGPoint(x: 0, y: geo.top - fs * 0.1)))
            l.fill(farCore, with: .linearGradient(Gradient(stops: [
                .init(color: hot.alpha(0.72).color, location: 0),
                .init(color: amber.alpha(0.46).color, location: 0.55),
                .init(color: amber.alpha(0).color, location: 1),
            ]), startPoint: CGPoint(x: 0, y: H), endPoint: CGPoint(x: 0, y: geo.top + fs * 0.5)))
        }

        // Near fire: a crisp, brighter bed along the bottom edge, kept below the safe gap.
        let nearCount = max(10, Int((W / (fs * 0.46)) * detail))
        for i in 0..<nearCount {
            let h1 = hashUnit(i, 21, 51, p.seed)
            let h2 = hashUnit(i, 22, 52, p.seed)
            let h3 = hashUnit(i, 23, 53, p.seed)
            let x = -fs * 0.2 + (W + fs * 0.4) * (Double(i) + 0.5 + (h1 - 0.5) * 0.5) / Double(nearCount)
            let baseY = H + fs * (0.12 + 0.10 * h3)
            let maxH = clearanceHeight(x: x, geo: geo, env: env, p: p, baseY: baseY)
            guard maxH > fs * 0.22 else { continue }
            let body = (0.28 + 0.42 * pow(h2, 0.8)) * (0.90 + 0.24 * beat)
            let flick = 1 + m * (0.14 * sin(t * (3.2 + 2.1 * h1) + h2 * 13) + 0.06 * sin(t * 6.4 + h3 * 9))
            let height = min(maxH, maxH * body * flick + fs * 0.18 * beat)
            let sway = sin(t * (1.8 + 1.4 * h2) + h3 * 11) * fs * (0.14 + 0.16 * h1) * m
                + beat * fs * 0.04 * (h2 - 0.5)
            let width = fs * (0.16 + 0.15 * h1) * (0.86 + 0.22 * beat)
            addFlame(&nearOuter, &nearMid, &nearCore, base: CGPoint(x: x, y: baseY), width: width,
                     height: height, sway: sway, seed: h1, hot: true)
        }
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            l.fill(nearOuter, with: .linearGradient(Gradient(stops: [
                .init(color: ember.alpha(0.42).color, location: 0),
                .init(color: amber.alpha(0.56).color, location: 0.46),
                .init(color: amber.alpha(0).color, location: 1),
            ]), startPoint: CGPoint(x: 0, y: H), endPoint: CGPoint(x: 0, y: geo.top + fs * 0.5)))
            l.fill(nearMid, with: .linearGradient(Gradient(stops: [
                .init(color: hot.alpha(0.72).color, location: 0),
                .init(color: amber.alpha(0.50).color, location: 0.48),
                .init(color: rose.alpha(0).color, location: 1),
            ]), startPoint: CGPoint(x: 0, y: H), endPoint: CGPoint(x: 0, y: geo.top + fs * 0.5)))
            l.fill(nearCore, with: .linearGradient(Gradient(stops: [
                .init(color: hot.alpha(0.86).color, location: 0),
                .init(color: amber.alpha(0.44).color, location: 0.55),
                .init(color: amber.alpha(0).color, location: 1),
            ]), startPoint: CGPoint(x: 0, y: H), endPoint: CGPoint(x: 0, y: geo.top + fs * 0.8)))
        }
        // Bright blue-white roots licking up through the nearest tongues, plus a line of white-hot
        // sparks right on the fire bed.
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            let rootH = fs * (0.58 + 0.22 * beat)
            l.fill(Path(CGRect(x: 0, y: H - rootH, width: W, height: rootH)), with: .linearGradient(Gradient(stops: [
                .init(color: blue.alpha(0).color, location: 0),
                .init(color: blue.alpha(0.08 + 0.04 * beat).color, location: 0.35),
                .init(color: blue.alpha(0.22 + 0.08 * beat).color, location: 0.68),
                .init(color: whiteHot.alpha(0.40 + 0.14 * beat).color, location: 1),
            ]), startPoint: CGPoint(x: 0, y: H - rootH), endPoint: CGPoint(x: 0, y: H)))
            var embers = Path()
            let emberCount = p.reduceMotion ? 12 : Int(56 * detail)
            for i in 0..<emberCount {
                let a = hashUnit(i, 311, 7, p.seed)
                let b = hashUnit(i, 312, 9, p.seed)
                let c2 = hashUnit(i, 313, 11, p.seed)
                let rise = (t * (0.28 + 0.45 * a) + c2).truncatingRemainder(dividingBy: 1)
                let x = W * a + sin(t * 0.8 + c2 * 12) * fs * 0.5
                let y = H * (1.0 - 0.42 * b) - rise * fs * (0.25 + 0.75 * b)
                let r = max(0.55, fs * (0.008 + 0.014 * c2) * (0.7 + 0.5 * sin(.pi * rise)))
                embers.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            }
            l.fill(embers, with: .color(whiteHot.alpha(0.50 + 0.20 * beat).color))
            l.fill(embers, with: .color(amber.alpha(0.30).color))
        }
    }

    static func drawForegroundBed(_ p: Prepared, geo: SceneLayout, t: Double, env: StyleEnvironment,
                                  beat: Double, motion: Double, detail: Double, ctx: inout GraphicsContext) {
        let W = p.width, H = p.height, fs = p.fontSize, u = p.unit
        let c = env.colors
        let amber = RGBA(1.0, 0.55, 0.17).mix(c.highlight, 0.34)
        let ember = RGBA(1.0, 0.24, 0.10).mix(c.highlight, 0.22)
        // A low ember horizon glows along the bottom edge, making the fire bed feel grounded.
        let horizon = CGPoint(x: W / 2, y: H + fs * 0.12)
        let glowRect = CGRect(x: 0, y: H - fs * 1.08, width: W, height: fs * 1.45)
        ctx.fill(Path(glowRect), with: .linearGradient(Gradient(stops: [
            .init(color: ember.alpha(0).color, location: 0),
            .init(color: ember.alpha(0.20 + 0.08 * beat).color, location: 0.58),
            .init(color: amber.alpha(0.32 + 0.10 * beat).color, location: 1),
        ]), startPoint: CGPoint(x: 0, y: glowRect.minY), endPoint: CGPoint(x: 0, y: glowRect.maxY)))
        // A handful of bright ember sparks sitting right above the bed.
        let sparks = Int((p.reduceMotion ? 6.0 : (p.lowPower ? 14.0 : 30.0)) * detail)
        var sparkPath = Path()
        for i in 0..<sparks {
            let a = hashUnit(i, 41, 91, p.seed)
            let b = hashUnit(i, 42, 92, p.seed)
            let c2 = hashUnit(i, 43, 93, p.seed)
            let x = W * (0.02 + 0.96 * a) + sin(t * (0.8 + b) + c2 * 8) * fs * 0.18 * motion
            let lift = (b * 0.8 + 0.05) * fs * (0.8 + 0.4 * beat)
            let y = H - lift + sin(t * 1.9 + a * 10) * fs * 0.04 * motion
            let r = fs * (0.012 + 0.022 * c2 * c2)
            sparkPath.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
        }
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            l.fill(sparkPath, with: .color(amber.alpha(0.48 + 0.14 * beat).color))
        }
        _ = (u, horizon)
    }

    static func drawForegroundSparks(_ p: Prepared, geo: SceneLayout, t: Double, env: StyleEnvironment,
                                     beat: Double, motion: Double, detail: Double, ctx: inout GraphicsContext) {
        let fs = p.fontSize
        let c = env.colors
        let hot = RGBA(1.0, 0.95, 0.84).mix(c.text, 0.14)
        let amber = RGBA(1.0, 0.54, 0.17).mix(c.highlight, 0.34)
        let count = Int((p.reduceMotion ? 8.0 : (p.lowPower ? 16.0 : 42.0)) * detail)
        guard count > 0 else { return }
        var path = Path()
        for i in 0..<count {
            let a = hashUnit(i, 91, 131, p.seed)
            let b = hashUnit(i, 92, 132, p.seed)
            let c2 = hashUnit(i, 93, 133, p.seed)
            let period = 1.8 + 2.4 * a
            let age = (t * (0.75 + 0.45 * b) + c2 * period).truncatingRemainder(dividingBy: period)
            let life = age / period
            // Keep sparks off the letter cores: bias them to the sides and above/below the block.
            let side = a < 0.5 ? 0.0 : 1.0
            let x = geo.W * (0.02 + 0.96 * (side == 0 ? c2 : 0.52 + 0.46 * c2))
                + sin(t * 0.9 + a * 12) * fs * 0.35 * motion
            let y = geo.H * (0.92 - 1.02 * life) + sin(t * 1.3 + b * 9) * fs * 0.12 * motion
            let fade = sin(.pi * life) * (0.55 + 0.35 * c2) * (0.75 + 0.25 * beat)
            guard fade > 0.02 else { continue }
            let r = fs * (0.012 + 0.022 * c2 * c2) * (0.7 + 0.5 * fade)
            path.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            if c2 > 0.68 {
                path.addLines([CGPoint(x: x - sin(t + a * 7) * r * 1.6, y: y + r * 3.8), CGPoint(x: x, y: y)])
            }
        }
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            l.fill(path, with: .color(hot.alpha(0.42).color))
            l.fill(path, with: .color(amber.alpha(0.26).color))
        }
    }

    /// Adds one tongue to the far, mid and (optional) core paths. Height is positive; the tip sits
    /// `height` above the base, with a curl and lateral sway.
    @inline(__always) static func addFlame(_ outer: inout Path, _ mid: inout Path, _ core: inout Path,
                                           base: CGPoint, width: Double, height: Double, sway: Double,
                                           seed: Double, hot: Bool) {
        let tip = CGPoint(x: base.x + sway, y: base.y - height)
        addTongue(&outer, base: base, width: width * 1.38, tip: tip, lean: sway * 0.38, curl: width * 0.42)
        addTongue(&mid, base: CGPoint(x: base.x, y: base.y + width * 0.08), width: width * 0.78,
                  tip: CGPoint(x: base.x + sway * 0.80, y: base.y - height * 0.86),
                  lean: sway * 0.22, curl: width * 0.20)
        addTongue(&core, base: CGPoint(x: base.x, y: base.y + width * 0.16), width: width * 0.42,
                  tip: CGPoint(x: base.x + sway * 0.58, y: base.y - height * (hot ? 0.66 : 0.56)),
                  lean: sway * 0.12, curl: width * 0.10)
        _ = seed
    }

    // MARK: - Words, fire jets and embers

    static func drawLine(_ line: FlameLine, geo: SceneLayout, p: Prepared, t: Double, env: StyleEnvironment,
                         beat: Double, motion: Double, detail: Double, isPrevious: Bool, ctx: inout GraphicsContext) {
        let opacity = geo.enter * (1 - geo.exit) * (isPrevious ? 0.72 : 1.0) * (1 - 0.10 * geo.exit)
        guard opacity > 0.008 else { return }

        let c = env.colors
        let fs = p.fontSize
        let hot = RGBA(1.0, 0.97, 0.90).mix(c.text, 0.14)
        let amber = RGBA(1.0, 0.56, 0.20).mix(c.highlight, 0.35)
        let ember = RGBA(1.0, 0.23, 0.11).mix(c.highlight, 0.22)
        let rose = RGBA(1.0, 0.30, 0.22).mix(c.secondary, 0.18)
        let unlit = c.text.mix(c.secondary, 0.58).alpha(0.34)
        let halfGlyph = geo.halfGlyph
        let centerX = geo.centerX
        let cy = geo.cy
        let scale = 1.0 + 0.025 * geo.enter - 0.025 * geo.exit

        var g = ctx
        g.opacity = opacity
        g.translateBy(x: centerX, y: cy)
        g.scaleBy(x: scale, y: scale)
        g.translateBy(x: -centerX, y: -cy)

        let energy = (0.42 + 0.58 * beat) * geo.enter * (1 - geo.exit)

        // A soft warm lining behind the whole row makes the glyph edges glow against the fire.
        let blockCenter = CGPoint(x: centerX, y: cy)
        let lineW = max(geo.textRight - geo.textLeft, fs * 2.4)
        let haloR = max(lineW * 0.62, fs * 3.8)
        g.fill(Path(ellipseIn: CGRect(x: blockCenter.x - haloR, y: blockCenter.y - haloR * 0.42,
                                      width: haloR * 2, height: haloR * 0.84)),
               with: .radialGradient(Gradient(stops: [
                    .init(color: amber.alpha(0.16 + 0.07 * energy).color, location: 0),
                    .init(color: ember.alpha(0.055 + 0.03 * energy).color, location: 0.5),
                    .init(color: ember.alpha(0).color, location: 1),
               ]), center: blockCenter, startRadius: 0, endRadius: haloR))

        // Word ignition jets and embers: all stay below the lyric block or at its word edges.
        var jetOuter = Path(), jetMid = Path(), wordEmbers = [Path](repeating: Path(), count: 3)
        let wordJetBase = max(geo.textBottom + fs * 0.16, geo.floorY - fs * 0.06)
        let jetLimit = geo.safeBottom + fs * 0.04
        for (wi, w) in line.words.enumerated() {
            guard t >= w.word.start - 0.24 else { continue }
            let heat = Self.wordHeat(word: w.word, t: t, lineEnd: line.exit)
            guard heat > 0.02 else { continue }
            let burst = Self.ignitionBurst(word: w.word, t: t)
            let ox = centerX + w.x
            let oy = geo.rowY(w.row)
            let intensity = heat * (0.30 + 0.70 * burst) * (isPrevious ? 0.45 : 1.0)
            let jetCount = p.reduceMotion ? 2 : (p.lowPower ? 3 : 5)
            for k in 0..<jetCount {
                let h1 = hashUnit(line.index, wi, 300 + k, p.seed)
                let h2 = hashUnit(line.index, wi, 330 + k, p.seed)
                let h3 = hashUnit(line.index, wi, 360 + k, p.seed)
                let uPos = (Double(k) + 0.5 + (h1 - 0.5) * 0.5) / Double(jetCount)
                // Flanking jets sit just outside the word edges; middle jets sit under the block.
                let flank = k == 0 ? -fs * 0.22 : (k == 1 ? w.width + fs * 0.22 : -fs * 0.10 + (w.width + fs * 0.20) * uPos)
                let x = ox + flank
                let baseY = wordJetBase + fs * (0.06 + 0.12 * h3)
                let maxH = max(0, baseY - jetLimit)
                guard maxH > fs * 0.12 else { continue }
                let flare = (0.24 + 0.48 * burst + 0.20 * heat) * (0.80 + 0.42 * beat)
                let height = min(maxH, fs * (0.30 + 0.60 * h2) * flare * (1 + 0.12 * sin(t * (4.0 + 2.3 * h1) + h2 * 9)))
                let sway = sin(t * (3.4 + 2.1 * h2) + h3 * 12) * fs * (0.10 + 0.10 * h1) * motion
                let width = fs * (0.10 + 0.10 * h1) * (0.7 + 0.5 * intensity)
                addTongue(&jetOuter, base: CGPoint(x: x, y: baseY), width: width * 1.25,
                          tip: CGPoint(x: x + sway, y: baseY - height), lean: sway * 0.3, curl: width * 0.3)
                addTongue(&jetMid, base: CGPoint(x: x, y: baseY + width * 0.08), width: width * 0.72,
                          tip: CGPoint(x: x + sway * 0.75, y: baseY - height * 0.82), lean: sway * 0.2, curl: width * 0.14)
            }
            // Upward ember stream from the word's fire below the block.
            let emberCount = p.reduceMotion ? 5 : (p.lowPower ? 10 : 20)
            for k in 0..<emberCount {
                let h1 = hashUnit(line.index, wi, 400 + k, p.seed)
                let h2 = hashUnit(line.index, wi, 450 + k, p.seed)
                let h3 = hashUnit(line.index, wi, 500 + k, p.seed)
                let period = 1.35 + 1.75 * h1
                let elapsed = max(0.0, t - w.word.start + 0.12)
                let age = (elapsed + h2 * period).truncatingRemainder(dividingBy: period)
                let life = clamp01(age / period)
                let spawnX = ox + w.width * (0.04 + 0.92 * h3) + (h1 - 0.5) * fs * 0.12
                let drift = sin(age * (1.25 + 1.65 * h2) + h1 * 15 + Double(wi)) * fs * (0.13 + 0.18 * h2) * motion
                let x = spawnX + drift * (0.35 + life)
                let y = (oy + halfGlyph + fs * 0.02) - age * fs * (0.62 + 0.62 * h2)
                    + cos(age * 1.6 + h3 * 9) * fs * 0.05 * motion
                let fade = sin(.pi * life) * (0.62 + 0.32 * burst) * (0.55 + 0.45 * heat)
                guard fade > 0.02 else { continue }
                let r = fs * (0.010 + 0.022 * h1 * h1) * (0.8 + 0.5 * burst)
                let bucket = min(2, Int(fade * 3))
                wordEmbers[bucket].addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                if h3 > 0.58 {
                    let tail = CGPoint(x: x + drift * 0.50, y: y + fs * (0.10 + 0.13 * h2))
                    wordEmbers[bucket].addLines([tail, CGPoint(x: x, y: y)])
                }
            }
        }
        if !jetOuter.isEmpty {
            g.drawLayer { l in
                l.blendMode = .plusLighter
                l.fill(jetOuter, with: .linearGradient(Gradient(stops: [
                    .init(color: ember.alpha(0.42 * (0.8 + 0.3 * beat)).color, location: 0),
                    .init(color: amber.alpha(0.54 * (0.8 + 0.3 * beat)).color, location: 0.48),
                    .init(color: amber.alpha(0).color, location: 1),
                ]), startPoint: CGPoint(x: 0, y: geo.floorY), endPoint: CGPoint(x: 0, y: jetLimit - fs)))
                l.fill(jetMid, with: .linearGradient(Gradient(stops: [
                    .init(color: hot.alpha(0.78).color, location: 0),
                    .init(color: amber.alpha(0.50).color, location: 0.50),
                    .init(color: rose.alpha(0.0).color, location: 1),
                ]), startPoint: CGPoint(x: 0, y: geo.floorY), endPoint: CGPoint(x: 0, y: jetLimit - fs)))
            }
        }

        // One bloom layer for all glyphs that have begun burning.
        var bloomPath = Path()
        for w in line.words {
            let ox = centerX + w.x
            let oy = geo.rowY(w.row)
            let lit = smoothstep(w.word.start - 0.12, w.word.start + 0.05, t)
            if lit > 0.01 {
                bloomPath.addPath(w.path.offsetBy(dx: ox, dy: oy))
            }
        }
        if !bloomPath.isEmpty, !p.reduceMotion {
            g.drawLayer { l in
                l.blendMode = .plusLighter
                l.addFilter(.blur(radius: max(1.4, fs * 0.15)))
                l.fill(bloomPath, with: .color(amber.alpha(0.46 + 0.16 * beat).color))
            }
        }

        // Crisp text: dark shadow for contrast, then karaoke fill.
        for w in line.words {
            let w0 = w.word
            let ox = centerX + w.x
            let oy = geo.rowY(w.row)
            let wordPath = w.path.offsetBy(dx: ox, dy: oy)
            let lit = smoothstep(w0.start - 0.12, w0.start + 0.05, t)
            let progress = lit <= 0 ? 0 : clamp01((t - w0.start + 0.08) / max(w0.end - w0.start, 0.12))
            let burst = Self.ignitionBurst(word: w0, t: t)
            let heat = Self.wordHeat(word: w0, t: t, lineEnd: line.exit)

            // Contact shadow keeps letters separated from the flames behind them.
            g.fill(wordPath.offsetBy(dx: 0, dy: fs * 0.045), with: .color(.black.opacity(0.42)))
            g.fill(wordPath, with: .color(unlit.color))

            if progress >= 0.999 {
                let gradient = Gradient(stops: [
                    .init(color: hot.color, location: 0),
                    .init(color: hot.mix(amber, 0.20 + 0.12 * beat).color, location: 0.44),
                    .init(color: c.highlight.mix(amber, 0.42).color, location: 1),
                ])
                g.fill(wordPath, with: .linearGradient(gradient, startPoint: CGPoint(x: ox + w.width * 0.5, y: oy + halfGlyph),
                                                       endPoint: CGPoint(x: ox + w.width * 0.5, y: oy - halfGlyph)))
                g.fill(wordPath, with: .color(RGBA(1, 0.985, 0.95).alpha(0.30 + 0.12 * heat).color))
                // Thin hot rim adds a clean embossed edge without a blur pass.
                g.stroke(wordPath, with: .color(RGBA(1, 0.93, 0.75).alpha(0.22 + 0.10 * heat).color),
                         style: StrokeStyle(lineWidth: max(0.6, fs * 0.018), lineJoin: .round))
            } else if progress > 0.001 {
                let edge = ox - fs * 0.10 + (w.width + fs * 0.20) * progress
                let yTop = oy - halfGlyph - fs * 0.42
                let yHeight = (halfGlyph + fs * 0.42) * 2
                g.clipToLayer { mask in
                    mask.fill(Path(CGRect(x: ox - fs * 0.14, y: yTop, width: max(0, edge - (ox - fs * 0.14)), height: yHeight)),
                              with: .color(.white))
                }
                g.fill(wordPath, with: .linearGradient(Gradient(stops: [
                    .init(color: hot.color, location: 0),
                    .init(color: hot.mix(amber, 0.22).color, location: 0.48),
                    .init(color: c.highlight.mix(amber, 0.44).color, location: 1),
                ]), startPoint: CGPoint(x: ox, y: oy + halfGlyph), endPoint: CGPoint(x: ox, y: oy - halfGlyph)))
                // Burning wick at the karaoke edge, drawn with a radial gradient instead of blur.
                let wx = max(ox, min(ox + w.width, edge))
                let wr = fs * (0.16 + 0.07 * burst)
                let wickRect = CGRect(x: wx - wr, y: oy - halfGlyph * 0.9 - wr * 1.7,
                                      width: wr * 2, height: halfGlyph * 1.8 + wr * 3.4)
                g.fill(Path(ellipseIn: wickRect), with: .radialGradient(Gradient(colors: [
                    RGBA(1, 0.98, 0.90).alpha(0.82).color, amber.alpha(0.38).color, amber.alpha(0).color,
                ]), center: CGPoint(x: wx, y: oy), startRadius: 0, endRadius: max(wr * 1.8, halfGlyph)))
            }

            // Word ignition ring sits around the word, not over the fire.
            if burst > 0.02, !p.reduceMotion, !isPrevious {
                let ringAge = t - w0.start
                if ringAge >= 0, ringAge < 0.42 {
                    let r = fs * (0.24 + 1.15 * Ease.outCubic(ringAge / 0.42))
                    let ringAlpha = (1 - smoothstep(0.20, 0.42, ringAge)) * 0.30
                    let ringRect = CGRect(x: ox + w.width * 0.5 - r, y: oy - r * 0.62, width: r * 2, height: r * 1.24)
                    g.stroke(Path(ellipseIn: ringRect), with: .color(amber.alpha(ringAlpha).color),
                             lineWidth: max(0.8, fs * 0.030))
                }
            }
        }

        // Embers from the words, in front of the text, kept small and warm.
        g.drawLayer { l in
            l.blendMode = .plusLighter
            for (i, path) in wordEmbers.enumerated() where !path.isEmpty {
                let col = [rose, amber, hot][i]
                l.fill(path, with: .color(col.alpha(0.34 + 0.20 * Double(i)).color))
            }
        }
    }

    /// Adds one sinuous, licking fire tongue (multi-inflection S-flame + optional forked wisp)
    /// so silhouettes dance dynamically like roaring fire instead of uniform teardrops.
    @inline(__always) static func addTongue(_ path: inout Path, base: CGPoint, width: Double, tip: CGPoint,
                                             lean: Double, curl: Double) {
        let left = CGPoint(x: base.x - width, y: base.y)
        let right = CGPoint(x: base.x + width, y: base.y)
        let dy = tip.y - base.y
        let shoulderY = base.y + dy * 0.28
        let waistY = base.y + dy * 0.56
        let neckY = base.y + dy * 0.80
        let waistL = CGPoint(x: base.x - width * 0.48 + lean * 0.45 - curl * 0.25, y: waistY)
        let waistR = CGPoint(x: base.x + width * 0.48 + lean * 0.45 + curl * 0.20, y: waistY)
        path.move(to: left)
        path.addCurve(to: waistL,
                      control1: CGPoint(x: left.x - width * 0.44 + lean * 0.35, y: shoulderY),
                      control2: CGPoint(x: waistL.x - width * 0.26, y: waistY - dy * 0.12))
        path.addCurve(to: tip,
                      control1: CGPoint(x: waistL.x + curl * 0.55, y: neckY),
                      control2: CGPoint(x: tip.x - width * 0.22 + curl * 0.70, y: tip.y - dy * 0.08))
        path.addCurve(to: waistR,
                      control1: CGPoint(x: tip.x + width * 0.20 + curl * 0.35, y: tip.y - dy * 0.08),
                      control2: CGPoint(x: waistR.x + curl * 0.25, y: neckY))
        path.addCurve(to: right,
                      control1: CGPoint(x: waistR.x + width * 0.28, y: waistY - dy * 0.12),
                      control2: CGPoint(x: right.x + width * 0.42 + lean * 0.25, y: shoulderY))
        path.addQuadCurve(to: left, control: CGPoint(x: base.x, y: base.y + width * 0.36))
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
