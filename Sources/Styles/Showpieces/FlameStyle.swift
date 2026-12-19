import SwiftUI
import AppKit
import CoreText

/// Flame: each lyric line hangs in the dark above a real fire. A bed of glowing coals runs along
/// the bottom; out of it rise turbulent flame sheets coloured like a flame really is (a pale
/// yellow-white core at the root, orange bodies, deep red tips), their outlines pushed by noise
/// that travels up the flame, so tongues lick, neck and tear off as flamelets that shrink and die.
/// Brightness and height flicker on several time scales, smoke rises off the tips, sparks fly up
/// cooling from yellow to red, and the firelight lights the words from below.
///
/// The lyrics feed the fire: a sung word heats like metal (white-hot as it is sung, cooling to a
/// warm glow), its letters lick with small flames, the fire under it flares and throws sparks, and
/// every new line arrives with a surge. Flames stay below a clear gap under the words and rise
/// tall only beside them.
///
/// Pure function of song time. Layout and glyph outlines are built once; every flame, spark and
/// puff of smoke is a closed-form function of time and hashes, so every seek renders the same
/// picture. Blur is limited to the fire's glow and body, the sung words' glow and the veil.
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
        let fire: Double           // size of the fire: the room between the words and the bottom
        let seed: UInt64
        let lowPower: Bool
        let reduceMotion: Bool
    }

    static let enterLead = 0.44       // line pre-heats before its first word
    static let exitTail = 1.0         // the fire dies down after the last line
    static let igniteLead = 1.0       // the fire catches this long before the first line arrives
    static let igniteTime = 1.6       // and takes this long to reach full height
    static let wordLife = 1.8         // a sung word's flare and sparks
    static let surgeLife = 2.6        // a new line's surge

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
        let top = Double(env.topInset)
        let room = H - (top + max(H - top, 1) * 0.425 + (ascent + descent) * 0.5 + fontSize * 0.44)
        return Prepared(lines: lines, starts: starts, width: W, height: H, fontSize: fontSize,
                        ascent: ascent, descent: descent, lineHeight: lineHeight, wordGap: wordGap,
                        unit: unit, fire: max(fontSize * 0.8, room / 2.6), seed: env.seed, lowPower: env.lowPower,
                        reduceMotion: env.reduceMotion)
    }

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas { ctx, _ in
            Self.draw(p, t: t, env: env, ctx: &ctx)
        }
        .frame(width: env.canvas.width, height: env.canvas.height)
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        guard let last = p.lines.last else { return .idle(until: nil) }
        let start = Self.fireStart(p)
        if t < start { return .idle(until: start) }
        if t > last.exit + Self.exitTail { return .idle(until: nil) }
        // The fire burns (and changes every frame) all the way through; words and surges ask for more.
        let slow = env.lowPower || env.reduceMotion
        return .animating(fps: Self.lively(p, t: t) ? (slow ? 60 : 120) : (slow ? 24 : 60))
    }

    // MARK: - Timing

    static func fireStart(_ p: Prepared) -> Double { max(0, (p.lines.first?.enter ?? 0) - igniteLead) }

    /// The line whose words are on stage (it entered and has not yet finished leaving), or -1.
    static func lineOnStage(_ p: Prepared, t: Double) -> Int {
        let i = lastEntered(p, t: t)
        guard i >= 0, t <= p.lines[i].exit + exitTail else { return -1 }
        return i
    }

    /// The last line that has entered by t, or -1.
    static func lastEntered(_ p: Prepared, t: Double) -> Int {
        guard !p.lines.isEmpty, t >= p.lines[0].enter else { return -1 }
        var lo = 0, hi = p.lines.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if p.lines[mid].enter <= t { lo = mid + 1 } else { hi = mid }
        }
        return lo - 1
    }

    /// Words being sung or flaring, or a line's surge, at t.
    static func lively(_ p: Prepared, t: Double) -> Bool {
        let i = lastEntered(p, t: t)
        guard i >= 0 else { return false }
        for j in max(0, i - 1)...i {
            let l = p.lines[j]
            if let s0 = l.words.first?.word.start, t >= s0 - 0.2, t <= s0 + surgeLife { return true }
            for w in l.words where t >= w.word.start - 0.2 && t <= max(w.word.end, w.word.start + wordLife) { return true }
        }
        return false
    }

    /// Fire strength: catches before the first line, calms a little in long gaps, dies after the last.
    static func fireLevel(_ p: Prepared, t: Double) -> (grow: Double, level: Double) {
        guard let first = p.lines.first, let last = p.lines.last else { return (0, 0) }
        let start = fireStart(p)
        let grow = smoothstep(start, max(start + igniteTime, first.enter + 0.4), t) * (1 - smoothstep(last.exit, last.exit + exitTail, t))
        var level = grow
        let i = lastEntered(p, t: t)
        if i >= 0, i + 1 < p.lines.count {
            let gap = smoothstep(p.lines[i].exit, p.lines[i].exit + 1.5, t) * (1 - smoothstep(p.lines[i + 1].enter - 0.8, p.lines[i + 1].enter, t))
            level *= 1 - 0.3 * gap
        }
        return (grow, level)
    }

    /// Firelight flicker on several time scales (about 0.78...1.02).
    static func flicker(_ tt: Double, seed: UInt64) -> Double {
        0.78 + 0.12 * valueNoise(tt * 0.7, seed: seed &+ 11) + 0.07 * valueNoise(tt * 2.3 + 4.1, seed: seed &+ 12)
            + 0.05 * valueNoise(tt * 6.1 + 9.7, seed: seed &+ 13)
    }

    struct Flare { let x: Double; let sigma: Double; let a: Double }

    struct Activity {
        var flares: [Flare] = []
        var surge = 0.0
        func flare(at x: Double) -> Double {
            var s = 0.0
            for f in flares {
                let d = (x - f.x) / f.sigma
                s += f.a * exp(-d * d)
            }
            return s
        }
    }

    /// Lyric timing drives the fire: each sung word flares it locally, each line opens with a surge.
    static func activity(_ p: Prepared, t: Double) -> Activity {
        var a = Activity()
        let i = lastEntered(p, t: t)
        guard i >= 0 else { return a }
        for j in max(0, i - 1)...i {
            let l = p.lines[j]
            for w in l.words {
                let age = t - w.word.start
                guard age > 0, age < wordLife else { continue }
                let k = Attack.light(age, tau: 0.05) * exp(-age / 0.55) * smoothstep(wordLife, wordLife * 0.6, age)
                a.flares.append(Flare(x: p.width / 2 + w.x + w.width / 2, sigma: p.fontSize * 0.9 + w.width * 0.5, a: k))
            }
            guard let s0 = l.words.first?.word.start else { continue }
            let age = t - s0
            if age > 0, age < surgeLife {
                let gap = j > 0 ? s0 - p.lines[j - 1].lastWordEnd : 4
                let strength = 0.6 + 0.4 * smoothstep(0.3, 3, gap)
                a.surge += strength * Attack.light(age, tau: 0.1) * exp(-age / 0.9) * smoothstep(surgeLife, surgeLife * 0.55, age)
            }
        }
        return a
    }

    // MARK: - Stage geometry

    /// The readable text block of a line, as it moves on and off stage.
    struct SceneLayout {
        let W, H: Double
        let top, fs, unit, halfGlyph, lineHeight: Double
        let centerX, cy: Double
        let rows: Int
        let enter, exit: Double
        let isPrevious: Bool
        let textLeft, textRight, textTop, textBottom: Double

        func rowY(_ row: Int) -> Double {
            cy + (Double(row) - Double(rows - 1) / 2) * lineHeight
        }
    }

    static func baseCenterY(_ p: Prepared, env: StyleEnvironment) -> Double {
        let top = Double(env.topInset)
        return top + max(p.height - top, 1) * 0.425
    }

    static func layout(_ line: FlameLine, p: Prepared, env: StyleEnvironment, t: Double, isPrevious: Bool) -> SceneLayout {
        let top = Double(env.topInset)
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
        let cy = baseCenterY(p, env: env) + shift
        let halfGlyph = (p.ascent + p.descent) * 0.5
        let (minX, maxX) = extent(line, p: p)
        let centerX = p.width / 2
        let rowTop = cy - Double(line.rows - 1) / 2 * p.lineHeight
        let rowBottom = cy + Double(line.rows - 1) / 2 * p.lineHeight
        let pad = p.fontSize * 0.16
        return SceneLayout(W: p.width, H: p.height, top: top, fs: p.fontSize, unit: p.unit,
                           halfGlyph: halfGlyph, lineHeight: p.lineHeight, centerX: centerX, cy: cy,
                           rows: line.rows, enter: enter, exit: exit, isPrevious: isPrevious,
                           textLeft: centerX + minX - pad, textRight: centerX + maxX + pad,
                           textTop: rowTop - halfGlyph - p.fontSize * 0.04,
                           textBottom: rowBottom + halfGlyph + p.fontSize * 0.10)
    }

    static func extent(_ line: FlameLine, p: Prepared) -> (Double, Double) {
        var minX = Double.infinity, maxX = -Double.infinity
        for w in line.words {
            minX = min(minX, w.x)
            maxX = max(maxX, w.x + w.width)
        }
        if !minX.isFinite { minX = -p.fontSize; maxX = p.fontSize }
        return (minX, maxX)
    }

    /// The clear gap under the words that no flame tip crosses, and its span.
    struct Corridor { var left, right, bottom: Double }

    static func settledCorridor(_ line: FlameLine, p: Prepared, env: StyleEnvironment) -> Corridor {
        let (minX, maxX) = extent(line, p: p)
        let halfGlyph = (p.ascent + p.descent) * 0.5
        let rowBottom = baseCenterY(p, env: env) + Double(line.rows - 1) / 2 * p.lineHeight
        let pad = p.fontSize * 0.16
        return Corridor(left: p.width / 2 + minX - pad, right: p.width / 2 + maxX + pad,
                        bottom: rowBottom + halfGlyph + p.fontSize * 0.10 + p.fontSize * 0.34)
    }

    /// The corridor eases from one line's text block to the next one's as the new line arrives.
    static func corridor(_ p: Prepared, t: Double, env: StyleEnvironment) -> Corridor {
        let i = max(lastEntered(p, t: t), 0)
        let cur = settledCorridor(p.lines[i], p: p, env: env)
        guard i > 0 else { return cur }
        let prev = settledCorridor(p.lines[i - 1], p: p, env: env)
        let k = smoothstep(p.lines[i].enter, p.lines[i].enter + 0.7, t)
        return Corridor(left: prev.left + (cur.left - prev.left) * k, right: prev.right + (cur.right - prev.right) * k,
                        bottom: prev.bottom + (cur.bottom - prev.bottom) * k)
    }

    /// The highest a flame tip at x may reach: just under the gap below the words, tall beside them.
    @inline(__always) static func capY(_ x: Double, _ c: Corridor, p: Prepared, top: Double) -> Double {
        let fs = p.fontSize
        let dx = max(c.left - x, x - c.right, 0)
        let r = smoothstep(fs * 0.35, fs * 2.8, dx)
        let side = top + (p.height - top) * 0.20
        return c.bottom + (min(side, c.bottom) - c.bottom) * r
    }

    // MARK: - Frame

    static func draw(_ p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        guard let last = p.lines.last else { return }
        guard t >= fireStart(p), t <= last.exit + exitTail else { return }
        let pal = FlamePalette(colors: env.colors, background: env.albumBackground)
        let rm = env.reduceMotion
        let tt = rm ? t * 0.3 : t                 // fire time: calm under Reduce Motion
        let detail = p.lowPower ? 0.6 : 1.0
        let (grow, level) = fireLevel(p, t: t)
        let act = activity(p, t: t)
        let light = level * flicker(tt, seed: p.seed) * (1 + 0.22 * act.surge)
        let corridor = corridor(p, t: t, env: env)
        let top = Double(env.topInset)

        let current = lineOnStage(p, t: t)
        var visible: [(FlameLine, SceneLayout)] = []
        if current >= 0 {
            if current > 0 {
                let prev = p.lines[current - 1]
                if t < prev.exit + exitTail { visible.append((prev, layout(prev, p: p, env: env, t: t, isPrevious: true))) }
            }
            let line = p.lines[current]
            visible.append((line, layout(line, p: p, env: env, t: t, isPrevious: false)))
        }

        drawBackdrop(p, top: top, pal: pal, light: light, ctx: &ctx)
        drawSmoke(p, corridor: corridor, top: top, tt: tt, pal: pal, level: level, detail: detail, ctx: &ctx)
        for (line, geo) in visible { drawVeil(line, geo: geo, p: p, pal: pal, ctx: &ctx) }
        // The window stage lays its white title and family label over the bottom-left of the
        // preview: the fire burns low there, and that corner is kept smoky.
        let corner = env.surface == .preview && p.width >= 900 ? max(620 * max(p.unit, 0.8), p.height * 1.20) : 0
        var flames = mainFlames(p, corridor: corridor, top: top, tt: tt, act: act, grow: grow, light: light,
                                detail: detail, motion: !rm, corner: corner)
        if !rm {
            for (line, geo) in visible { flames += wordFlames(line, geo: geo, p: p, t: t, tt: tt) }
        }
        drawFire(p, flames: flames, top: top, pal: pal, light: light, tt: tt, ctx: &ctx)
        drawBed(p, tt: tt, pal: pal, light: light, detail: detail, ctx: &ctx)
        drawSparks(p, t: t, tt: tt, pal: pal, level: level, act: act, visible: visible, detail: detail, rm: rm, ctx: &ctx)
        for (line, geo) in visible { drawLine(line, geo: geo, p: p, t: t, pal: pal, light: light, ctx: &ctx) }
        drawBokeh(p, tt: tt, pal: pal, level: level, rm: rm, ctx: &ctx)

        if corner > 0 {
            ctx.drawLayer { l in
                l.translateBy(x: 0, y: p.height)
                l.scaleBy(x: 1, y: 0.36)
                let reach = corner
                let rect = CGRect(x: 0, y: -reach, width: reach, height: reach)
                l.fill(Path(rect), with: .radialGradient(Gradient(stops: [
                    .init(color: RGBA(0.02, 0.01, 0.01, 0.66).color, location: 0),
                    .init(color: RGBA(0.02, 0.01, 0.01, 0.52).color, location: 0.42),
                    .init(color: RGBA(0.02, 0.01, 0.01, 0.22).color, location: 0.74),
                    .init(color: RGBA(0.02, 0.01, 0.01, 0).color, location: 1),
                ]), center: .zero, startRadius: 0, endRadius: reach))
            }
        }
    }

    // MARK: - Night, smoke and veil

    static func drawBackdrop(_ p: Prepared, top: Double, pal: FlamePalette, light: Double, ctx: inout GraphicsContext) {
        let W = p.width, H = p.height
        ctx.fill(Path(CGRect(x: 0, y: 0, width: W, height: H)), with: .linearGradient(Gradient(stops: [
            .init(color: pal.skyTop.alpha(0.62).color, location: 0),
            .init(color: pal.skyMid.alpha(0.80).color, location: 0.55),
            .init(color: pal.skyLow.alpha(0.92).color, location: 1),
        ]), startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: H)))
        // Firelight in the air, from the fire along the bottom.
        let rx = W * 0.78, ry = max(H - top, 1) * 0.95
        var c = ctx
        c.blendMode = .plusLighter
        c.translateBy(x: W / 2, y: H + p.fire * 0.5)
        c.scaleBy(x: 1, y: ry / rx)
        c.fill(Path(ellipseIn: CGRect(x: -rx, y: -rx, width: rx * 2, height: rx * 2)), with: .radialGradient(Gradient(stops: [
            .init(color: pal.glow.alpha(min(1, 0.30 * light)).color, location: 0),
            .init(color: pal.glow.alpha(min(1, 0.15 * light)).color, location: 0.35),
            .init(color: pal.glow.alpha(min(1, 0.05 * light)).color, location: 0.7),
            .init(color: pal.glow.alpha(0).color, location: 1),
        ]), center: .zero, startRadius: 0, endRadius: rx))
    }

    /// Smoke rising off the flame tips, lit warm from below, cooling grey as it climbs.
    static func drawSmoke(_ p: Prepared, corridor: Corridor, top: Double, tt: Double, pal: FlamePalette, level: Double,
                          detail: Double, ctx: inout GraphicsContext) {
        let W = p.width, H = p.height, fz = p.fire
        let count = Int((p.reduceMotion ? 10.0 : 20.0) * detail)
        let wind = windAt(tt, seed: p.seed)
        for i in 0..<count {
            let (a, b, _) = hash3(i, 91, 5, p.seed)
            let period = 6.0 + 5.0 * a
            let phase = tt + b * period
            let cycle = Int(floor(phase / period))
            let life = (phase - Double(cycle) * period) / period
            let (xr, sr, kr) = hash3(i, cycle, 92, p.seed)
            let x0 = W * (-0.05 + 1.1 * xr)
            let base = H + fz * 0.05
            let y0 = base - (base - capY(x0, corridor, p: p, top: top)) * (0.55 + 0.3 * kr)
            let y = y0 - life * (y0 - top + fz) * 0.95
            let x = x0 + (wind * 2.5 + 0.9 * (valueNoise(life * 1.3 + Double(i) * 2.7, seed: p.seed &+ 93) - 0.5)) * fz * 3 * life
            let r = fz * (0.8 + 2.6 * life) * (0.8 + 0.4 * sr)
            let alpha = 0.12 * pow(sin(.pi * life), 1.5) * level
            guard alpha > 0.003 else { continue }
            let col = pal.smokeLit.mix(pal.smokeHigh, smoothstep(0, 0.7, life))
            // Tall soft puffs that overlap into a rising haze.
            var c = ctx
            c.translateBy(x: x, y: y)
            c.scaleBy(x: 0.8, y: 1.3)
            c.fill(Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)), with: .radialGradient(Gradient(stops: [
                .init(color: col.alpha(alpha).color, location: 0),
                .init(color: col.alpha(alpha * 0.6).color, location: 0.45),
                .init(color: col.alpha(alpha * 0.2).color, location: 0.75),
                .init(color: col.alpha(0).color, location: 1),
            ]), center: .zero, startRadius: 0, endRadius: r))
        }
    }

    /// A soft dark pocket behind a line keeps it readable over the firelit air.
    static func drawVeil(_ line: FlameLine, geo: SceneLayout, p: Prepared, pal: FlamePalette, ctx: inout GraphicsContext) {
        let presence = geo.enter * (1 - geo.exit) * (geo.isPrevious ? 0.8 : 1)
        guard presence > 0.01 else { return }
        let fs = p.fontSize
        let w = max(geo.textRight - geo.textLeft + fs * 1.6, fs * 4)
        let h = max(geo.textBottom - geo.textTop + fs * 1.1, fs * 2.4)
        var c = ctx
        c.addFilter(.blur(radius: max(10, fs * 0.30)))
        c.drawLayer { l in
            l.fill(Path(ellipseIn: CGRect(x: geo.centerX - w / 2, y: (geo.textTop + geo.textBottom) / 2 - h / 2, width: w, height: h)),
                   with: .color(pal.skyTop.alpha(0.42 * presence).color))
        }
    }

    // MARK: - Fire

    /// One flame: a root on the coal bed, a nominal height and the heat that sets its brightness.
    struct Flame {
        let x, base, halfW, height, heat, sway: Double
        let limit: Double          // no part of the flame rises above this y
        let speed, phase: Double
        let seed: UInt64
        let layers: Int            // 2: outer and body only (the far row); 3: with a white core
    }

    @inline(__always) static func windAt(_ tt: Double, seed: UInt64) -> Double {
        (valueNoise(tt * 0.11 + 3.3, seed: seed &+ 9) - 0.5) * 0.16
    }

    /// The fire: a far row of tall, dimmer flames and a near row of shorter, brighter ones.
    static func mainFlames(_ p: Prepared, corridor: Corridor, top: Double, tt: Double, act: Activity, grow: Double,
                           light: Double, detail: Double, motion: Bool, corner: Double) -> [Flame] {
        let W = p.width, H = p.height, fs = p.fontSize, fz = p.fire
        let base = H + fz * 0.05
        let wind = windAt(tt, seed: p.seed)
        var out: [Flame] = []
        let rows: [(spacing: Double, heat: Double, tall: Double, wide: Double, salt: Int, layers: Int)] = [
            (0.62, 0.55, 2.0, 1.2, 1, 2),
            (0.40, 1.0, 1.6, 1.0, 2, 3),
        ]
        for row in rows {
            let step = fz * row.spacing / detail
            let n = Int(ceil((W + fz * 1.2) / step))
            for i in 0..<n {
                let (a, b, c) = hash3(i, row.salt, 71, p.seed)
                let x = -fz * 0.6 + (Double(i) + 0.5 + 0.7 * (a - 0.5)) * step
                let limit = capY(x, corridor, p: p, top: top)
                let cap = base - limit
                guard cap > fs * 0.3 else { continue }
                let fseed = p.seed &+ UInt64(row.salt * 4099 + i) &* 0x9E3779B9
                let group = valueNoise(x / (fz * 2.2) + Double(row.salt) * 3.7, seed: p.seed &+ 50)
                let flick = 0.80 + 0.16 * valueNoise(tt * 0.9 + Double(i) * 1.37, seed: fseed &+ 5)
                    + 0.10 * valueNoise(tt * 2.9 + Double(i) * 2.11, seed: fseed &+ 6) - 0.04
                let flare = act.flare(at: x)
                // Now and then a flame licks up much taller than its neighbours.
                let lick = pow(valueNoise(tt * 0.6 + Double(i) * 3.1, seed: fseed &+ 7), 3)
                var h = cap * row.tall * (0.35 + 0.65 * pow(group, 1.5)) * (0.7 + 0.5 * b) * (flick + 0.6 * lick)
                h *= (motion ? 1 + 0.55 * flare + 0.35 * act.surge : 1) * (0.25 + 0.75 * grow)
                h = cap * 1.05 * tanh(h / (cap * 1.05))
                let calm = corner > 0 ? smoothstep(corner * 0.25, corner, x) : 1
                h *= 0.45 + 0.55 * calm
                let halfW = (fz * 0.10 + 0.13 * h) * (0.75 + 0.5 * c) * row.wide * (1 + 0.15 * flare)
                let shimmer = 0.8 + 0.3 * valueNoise(tt * 2.1 + Double(i) * 1.9, seed: fseed &+ 8)
                let sway = (valueNoise(tt * 0.3 + Double(i) * 0.71, seed: fseed &+ 4) - 0.5) * 0.25 * h + wind * h
                out.append(Flame(x: x, base: base + fz * 0.04 * b, halfW: halfW, height: h,
                                 heat: row.heat * light * shimmer * (1 + 0.6 * flare) * (0.25 + 0.75 * calm), sway: sway, limit: limit,
                                 speed: 2.4 + 0.8 * c, phase: a * 37.1, seed: fseed, layers: row.layers))
            }
        }
        return out
    }

    /// A sung word catches: small flames lick up off the top of its lit letters, then die down.
    static func wordFlames(_ line: FlameLine, geo: SceneLayout, p: Prepared, t: Double, tt: Double) -> [Flame] {
        let presence = geo.enter * (1 - geo.exit)
        guard presence > 0.05 else { return [] }
        let fs = p.fontSize
        var out: [Flame] = []
        for (wi, w) in line.words.enumerated() {
            let age = t - w.word.start
            let dur = max(w.word.end - w.word.start, 0.12)
            guard age > 0, age < dur + 0.9 else { continue }
            let k = Attack.light(age, tau: 0.06) * (1 - smoothstep(dur, dur + 0.9, age)) * presence
            guard k > 0.01 else { continue }
            let ox = geo.centerX + w.x
            let edge = ox + w.width * clamp01(age / dur)
            let oy = geo.rowY(w.row)
            let n = max(1, Int(w.width / (fs * 0.26)))
            for j in 0..<n {
                let (a, b, c) = hash3(line.index * 64 + wi, j, 131, p.seed)
                let x = ox + w.width * (Double(j) + 0.5 + 0.5 * (a - 0.5)) / Double(n)
                guard x < edge else { continue }
                // Flames lick irregularly across the word, hottest just behind the sung edge.
                let lick = smoothstep(0.25, 0.75, valueNoise(tt * 1.3 + Double(j) * 2.7 + Double(wi) * 5.1, seed: p.seed &+ 133))
                let near = 0.45 + 0.55 * exp(-max(0, edge - x) / (fs * 1.5))
                let h = fs * (0.25 + 0.6 * b) * k * lick * near
                guard h > fs * 0.06 else { continue }
                out.append(Flame(x: x, base: oy - geo.halfGlyph * 0.25, halfW: fs * (0.07 + 0.04 * c), height: h,
                                 heat: 0.85 * k, sway: (valueNoise(tt * 0.8 + Double(j), seed: p.seed &+ 132) - 0.5) * 0.3 * h, limit: -1e9,
                                 speed: 3.0 + 0.8 * c, phase: a * 23.3, seed: p.seed &+ UInt64(line.index * 977 + wi * 31 + j) &* 0x2545F491,
                                 layers: 3))
            }
        }
        return out
    }

    /// Positions in each flame's gradient, base (0) to the top of its tallest flamelet (1).
    static let outerStops: [Double] = [0, 0.25, 0.5, 0.72, 0.9, 1]
    static let bodyStops: [Double] = [0, 0.25, 0.5, 0.7]
    static let coreStops: [Double] = [0, 0.12, 0.26, 0.36]

    static func drawFire(_ p: Prepared, flames: [Flame], top: Double, pal: FlamePalette, light: Double, tt: Double,
                         ctx: inout GraphicsContext) {
        let fs = p.fontSize, H = p.height
        let n = p.lowPower ? 14 : 20
        var shapes: [(Flame, Path, Path, Path)] = []
        shapes.reserveCapacity(flames.count)
        var all = Path()
        for f in flames where f.height > fs * 0.05 && f.heat > 0.005 {
            let (o, m, c) = flameShape(f, tt: tt, samples: n)
            shapes.append((f, o, m, c))
            all.addPath(o)
        }
        guard !shapes.isEmpty else { return }

        // Glow: the fire lights the air around it.
        do {
            var c = ctx
            c.blendMode = .plusLighter
            c.addFilter(.blur(radius: p.fire * 0.40))
            c.drawLayer { l in
                l.blendMode = .plusLighter
                l.fill(all, with: .linearGradient(Gradient(stops: [
                    .init(color: pal.orange.alpha(min(1, 0.34 * light)).color, location: 0),
                    .init(color: pal.red.alpha(min(1, 0.20 * light)).color, location: 0.5),
                    .init(color: pal.red.alpha(0).color, location: 1),
                ]), startPoint: CGPoint(x: 0, y: H), endPoint: CGPoint(x: 0, y: top + (H - top) * 0.15)))
            }
        }
        // Flame bodies, softened a little: outer sheet, body, white-yellow core.
        var c = ctx
        c.blendMode = .plusLighter
        c.addFilter(.blur(radius: max(1, p.fire * 0.04)))
        c.drawLayer { l in
            l.blendMode = .plusLighter
            for (f, o, m, core) in shapes {
                let a = CGPoint(x: 0, y: f.base), b = CGPoint(x: 0, y: f.base - f.height * 1.2)
                l.fill(o, with: .linearGradient(Gradient(stops: stops(outerColors(pal, heat: f.heat), outerStops)), startPoint: a, endPoint: b))
                l.fill(m, with: .linearGradient(Gradient(stops: stops(bodyColors(pal, heat: f.heat), bodyStops)), startPoint: a, endPoint: b))
                if f.layers > 2 {
                    l.fill(core, with: .linearGradient(Gradient(stops: stops(coreColors(pal, heat: f.heat), coreStops)), startPoint: a, endPoint: b))
                }
            }
        }
    }

    static func stops(_ colors: [RGBA], _ at: [Double]) -> [Gradient.Stop] {
        zip(colors, at).map { .init(color: $0.color, location: $1) }
    }

    static func outerColors(_ pal: FlamePalette, heat: Double) -> [RGBA] {
        let h = heat
        return [pal.orange.alpha(min(1, 0.42 * h)), pal.orange.mix(pal.red, 0.5).alpha(min(1, 0.42 * h)), pal.red.alpha(min(1, 0.42 * h)),
                pal.deep.alpha(min(1, 0.38 * h)), pal.deep.alpha(min(1, 0.16 * h)), pal.deep.alpha(0)]
    }

    static func bodyColors(_ pal: FlamePalette, heat: Double) -> [RGBA] {
        let h = heat
        return [pal.yellow.mix(pal.orange, 0.35).alpha(min(1, 0.40 * h)), pal.orange.alpha(min(1, 0.32 * h)),
                pal.orange.mix(pal.red, 0.4).alpha(min(1, 0.16 * h)), pal.red.alpha(0)]
    }

    static func coreColors(_ pal: FlamePalette, heat: Double) -> [RGBA] {
        let h = heat
        return [pal.core.alpha(min(1, 0.70 * h)), pal.yellow.alpha(min(1, 0.45 * h)), pal.yellow.alpha(min(1, 0.12 * h)), pal.orange.alpha(0)]
    }

    /// One flame's outlines: its width and centre line are pushed by noise travelling up the flame
    /// (in s - speed * t), so bulges rise, necks form and the tops tear off as separate flamelets.
    static func flameShape(_ f: Flame, tt: Double, samples n: Int) -> (Path, Path, Path) {
        let sMax = 1.2
        var xs = [Double](repeating: 0, count: n), ys = xs, wo = xs, wm = xs, wc = xs
        let wander = 0.5 * f.halfW + 0.16 * f.height
        for j in 0..<n {
            let s = sMax * Double(j) / Double(n - 1)
            let q = s * 2.0 - tt * f.speed
            let m = valueNoise(q + f.phase, seed: f.seed)
            let m2 = valueNoise(q * 2.2 + f.phase * 1.7 - tt * 0.8, seed: f.seed &+ 1)
            let d = (s - 0.15) / 0.18
            let prof = pow(max(0, 1 - s / sMax), 0.7) * (0.85 + 0.4 * exp(-d * d))
            let y = f.base - s * f.height
            // Near its limit the flame thins out to nothing, so no tip crosses the gap under the words.
            let w = f.halfW * (prof * (0.38 + 0.82 * m + 0.22 * m2) - 0.40 * smoothstep(0.35, 1.15, s)
                - 1.6 * smoothstep(f.limit + 0.22 * f.height, f.limit, y))
            let lat = wander * pow(s, 1.2) * (1.5 * (valueNoise(s * 1.2 - tt * 1.5 + f.phase * 2.3, seed: f.seed &+ 2) - 0.5)
                + 0.7 * (valueNoise(s * 3.0 - tt * 3.3 + f.phase * 3.1, seed: f.seed &+ 3) - 0.5))
            xs[j] = f.x + lat + f.sway * pow(s, 1.5)
            ys[j] = y
            wo[j] = w
            wm[j] = w * 0.62 - f.halfW * 0.20 * smoothstep(0.15, 0.7, s)
            wc[j] = w * 0.42 - f.halfW * 0.40 * smoothstep(0.0, 0.5, s)
        }
        let eps = f.halfW * 0.03
        return (runs(xs, ys, wo, eps), runs(xs, ys, wm, eps), runs(xs, ys, wc, eps))
    }

    /// The pieces of a flame where its width is positive, each a smooth closed outline with
    /// pointed ends where the width runs out.
    static func runs(_ xs: [Double], _ ys: [Double], _ ws: [Double], _ eps: Double) -> Path {
        var path = Path()
        let n = ws.count
        func crossing(_ a: Int, _ b: Int) -> CGPoint {
            let f = (eps - ws[a]) / (ws[b] - ws[a])
            return CGPoint(x: xs[a] + (xs[b] - xs[a]) * f, y: ys[a] + (ys[b] - ys[a]) * f)
        }
        var j = 0
        while j < n {
            guard ws[j] > eps else { j += 1; continue }
            let s = j
            while j + 1 < n, ws[j + 1] > eps { j += 1 }
            let e = j
            var pts: [CGPoint] = []
            if s > 0 { pts.append(crossing(s - 1, s)) }
            for k in s...e { pts.append(CGPoint(x: xs[k] - ws[k], y: ys[k])) }
            pts.append(e < n - 1 ? crossing(e + 1, e) : CGPoint(x: xs[e], y: ys[e]))
            for k in stride(from: e, through: s, by: -1) { pts.append(CGPoint(x: xs[k] + ws[k], y: ys[k])) }
            addSmooth(&path, pts)
            j = e + 1
        }
        return path
    }

    /// A closed outline through the midpoints of `pts`, rounded at every point.
    static func addSmooth(_ path: inout Path, _ pts: [CGPoint]) {
        let n = pts.count
        guard n >= 3 else { return }
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        path.move(to: mid(pts[n - 1], pts[0]))
        for i in 0..<n { path.addQuadCurve(to: mid(pts[i], pts[(i + 1) % n]), control: pts[i]) }
        path.closeSubpath()
    }

    // MARK: - Coal bed

    @inline(__always) static func bedTop(_ x: Double, p: Prepared) -> Double {
        let fz = p.fire
        return p.height - fz * (0.10 + 0.12 * valueNoise(x / (fz * 0.5), seed: p.seed &+ 60)
            + 0.05 * valueNoise(x / (fz * 0.17), seed: p.seed &+ 61))
    }

    /// The fuel: a dark bed of coals hiding the flame roots, lit along its top, with coals that glow.
    static func drawBed(_ p: Prepared, tt: Double, pal: FlamePalette, light: Double, detail: Double, ctx: inout GraphicsContext) {
        let W = p.width, H = p.height, fz = p.fire
        let step = max(2, fz * 0.12)
        var ridge: [CGPoint] = []
        var x = -2.0
        while x < W + step { ridge.append(CGPoint(x: x, y: bedTop(x, p: p))); x += step }
        var bed = Path()
        bed.move(to: CGPoint(x: -2, y: H + 2))
        for pt in ridge { bed.addLine(to: pt) }
        bed.addLine(to: CGPoint(x: ridge.last.map { Double($0.x) } ?? W, y: H + 2))
        bed.closeSubpath()
        ctx.fill(bed, with: .color(pal.char.color))
        var rim = Path()
        rim.addLines(ridge)
        var c = ctx
        c.blendMode = .plusLighter
        c.stroke(rim, with: .color(pal.orange.alpha(min(1, 0.40 * light)).color), lineWidth: max(1, fz * 0.03))
        let count = Int(W / (fz * 0.22) * detail)
        for i in 0..<count {
            let (a, b, k) = hash3(i, 61, 3, p.seed)
            let cx = (Double(i) + a) * W / Double(max(count, 1))
            let cy = bedTop(cx, p: p) + fz * (0.03 + 0.10 * b)
            let r = fz * (0.04 + 0.07 * k)
            let n = valueNoise(tt * (0.35 + 0.4 * k) + Double(i) * 1.91, seed: p.seed &+ 62)
            let pulse = 0.35 + 0.65 * n * n
            let col = pal.red.mix(pal.yellow, 0.7 * pulse)
            let alpha = min(1, (0.25 + 0.6 * pulse) * light)
            var q = c
            q.translateBy(x: cx, y: cy)
            q.scaleBy(x: 1.6, y: 1)
            q.fill(Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)), with: .radialGradient(Gradient(stops: [
                .init(color: col.alpha(alpha).color, location: 0),
                .init(color: col.alpha(alpha * 0.4).color, location: 0.5),
                .init(color: col.alpha(0).color, location: 1),
            ]), center: .zero, startRadius: 0, endRadius: r))
        }
    }

    // MARK: - Sparks

    /// Sparks fly up from the fire, drift and curl in the hot air and cool from yellow to red.
    /// A sung word throws a burst of them from the fire under it.
    static func drawSparks(_ p: Prepared, t: Double, tt: Double, pal: FlamePalette, level: Double, act: Activity,
                           visible: [(FlameLine, SceneLayout)], detail: Double, rm: Bool, ctx: inout GraphicsContext) {
        let W = p.width, H = p.height, fz = p.fire
        let wind = windAt(tt, seed: p.seed)
        var buckets = [Path](repeating: Path(), count: 12)     // 3 colours x 2 sizes x 2 brightnesses

        func add(_ i: Int, age: Double, life: Double, x0: Double, y0: Double, v0: Double, vT: Double, vx: Double = 0,
                 big: Bool, fade: Double) {
            guard age > 0, age < life else { return }
            func pos(_ a: Double) -> CGPoint {
                let tau = 0.35
                let y = y0 - (vT * a + (v0 - vT) * tau * (1 - exp(-a / tau)))
                let x = x0 + vx * 0.5 * (1 - exp(-a / 0.5)) + wind * a * fz * 1.6 + fz * 0.9 * (valueNoise(a * 1.1 + Double(i) * 3.3, seed: p.seed &+ 84) - 0.5) * a
                    + fz * 0.12 * sin(a * (3 + 2.5 * Double(i % 7) / 7) + Double(i))
                return CGPoint(x: x, y: y)
            }
            let head = pos(age), tail = pos(max(0, age - 0.022))
            let temp = 1 - age / life
            let alpha = smoothstep(0, 0.06, age) * (1 - smoothstep(life * 0.7, life, age)) * fade
                * (0.75 + 0.25 * sin(age * 23 + Double(i) * 1.7))
            guard alpha > 0.04, head.y > -fz, head.y < H + fz else { return }
            let colour = temp > 0.62 ? 2 : (temp > 0.3 ? 1 : 0)
            let bucket = colour * 4 + (big ? 2 : 0) + (alpha > 0.5 ? 1 : 0)
            buckets[bucket].move(to: tail)
            buckets[bucket].addLine(to: head)
        }

        let ambient = Int((rm ? 20.0 : 56.0) * detail)
        for i in 0..<ambient {
            let (a, b, d) = hash3(i, 81, 7, p.seed)
            let period = 2.2 + 2.6 * a
            let phase = tt + b * period
            let cycle = Int(floor(phase / period))
            let age = phase - Double(cycle) * period
            let (xr, vr, lr) = hash3(i, cycle, 83, p.seed)
            let life = period * (0.35 + 0.4 * lr)
            add(i, age: age, life: life, x0: W * (-0.02 + 1.04 * xr), y0: H - fz * (0.2 + 0.6 * d),
                v0: fz * (2.5 + 3 * vr), vT: fz * (0.5 + 0.7 * d), big: lr > 0.8, fade: level)
        }
        if !rm {
            for (line, geo) in visible {
                let presence = geo.enter * (1 - geo.exit)
                for (wi, w) in line.words.enumerated() {
                    let age = t - w.word.start
                    guard age > 0, age < wordLife else { continue }
                    let count = Int(10 * detail)
                    for k in 0..<count {
                        let (a, b, c) = hash3(line.index * 64 + wi, k, 87, p.seed)
                        let x0 = geo.centerX + w.x + w.width * (-0.1 + 1.2 * a)
                        add(1000 + line.index * 97 + wi * 13 + k, age: age - 0.03 * Double(k % 4), life: wordLife * (0.55 + 0.4 * c),
                            x0: x0, y0: H - fz * (0.5 + 0.9 * b), v0: fz * (5 + 4 * c), vT: fz * (1.2 + 0.8 * b), vx: fz * 2.4 * (a - 0.5),
                            big: c > 0.7, fade: presence)
                    }
                }
            }
        }
        var c = ctx
        c.blendMode = .plusLighter
        let cols = [pal.red, pal.orange, pal.yellow.mix(pal.core, 0.5)]
        for k in 0..<12 where !buckets[k].isEmpty {
            let width = (k / 2) % 2 == 1 ? max(1.2, fz * 0.030) : max(0.8, fz * 0.018)
            c.stroke(buckets[k], with: .color(cols[k / 4].alpha(k % 2 == 1 ? 0.9 : 0.45).color),
                     style: StrokeStyle(lineWidth: width, lineCap: .round))
        }
    }

    /// A few out-of-focus embers drift past close to the viewer, beside the words.
    static func drawBokeh(_ p: Prepared, tt: Double, pal: FlamePalette, level: Double, rm: Bool, ctx: inout GraphicsContext) {
        let W = p.width, H = p.height, fz = p.fire
        let count = rm ? 2 : (p.lowPower ? 3 : 6)
        var c = ctx
        c.blendMode = .plusLighter
        for i in 0..<count {
            let (a, b, k) = hash3(i, 95, 3, p.seed)
            let period = 7.0 + 4.0 * a
            let phase = tt + k * period
            let cycle = Int(floor(phase / period))
            let life = (phase - Double(cycle) * period) / period
            let (xr, _, _) = hash3(i, cycle, 96, p.seed)
            let side = xr < 0.5 ? 0.02 + 0.40 * xr : 0.78 + 0.40 * (xr - 0.5)
            let x = W * side + sin(life * 5 + Double(i)) * fz * 0.4
            let y = H * (1.02 - 0.75 * life)
            let r = fz * (0.07 + 0.10 * b)
            let alpha = 0.30 * sin(.pi * life) * level
            guard alpha > 0.005 else { continue }
            c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .radialGradient(Gradient(stops: [
                .init(color: pal.orange.mix(pal.yellow, 0.4).alpha(alpha).color, location: 0),
                .init(color: pal.orange.alpha(alpha * 0.7).color, location: 0.6),
                .init(color: pal.orange.alpha(0).color, location: 1),
            ]), center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r))
        }
    }

    // MARK: - Words

    /// Heat of a sung word: white-hot while it is sung, cooling to a warm glow after.
    @inline(__always) static func wordHeat(_ w: LyricWord, t: Double) -> Double {
        let on = Attack.light(t - w.start)
        return on * (0.22 + 0.78 * exp(-max(0, t - w.end) / 0.9))
    }

    static func drawLine(_ line: FlameLine, geo: SceneLayout, p: Prepared, t: Double, pal: FlamePalette, light: Double,
                         ctx: inout GraphicsContext) {
        let opacity = geo.enter * (1 - geo.exit) * (geo.isPrevious ? 0.8 : 1)
        guard opacity > 0.008 else { return }
        let fs = p.fontSize, halfGlyph = geo.halfGlyph
        let scale = 1 + 0.02 * geo.enter - 0.02 * geo.exit
        let feather = fs * 0.12

        struct Placed { let w: FlameWord; let path: Path; let ox: Double; let oy: Double; let on: Double
            let edge: Double; let heat: Double; let done: Bool }
        var placed: [Placed] = []
        for w in line.words {
            let ox = geo.centerX + w.x, oy = geo.rowY(w.row)
            let on = Attack.light(t - w.word.start)
            let prog = clamp01((t - w.word.start) / max(w.word.end - w.word.start, 0.12))
            let edge = ox + w.width * prog + feather * on
            placed.append(Placed(w: w, path: w.path.offsetBy(dx: ox, dy: oy), ox: ox, oy: oy, on: on, edge: edge,
                                 heat: wordHeat(w.word, t: t), done: on > 0 && edge - feather >= ox + w.width + 1))
        }

        var g = ctx
        g.opacity = opacity
        g.drawLayer { l in
            l.translateBy(x: geo.centerX, y: geo.cy)
            l.scaleBy(x: scale, y: scale)
            l.translateBy(x: -geo.centerX, y: -geo.cy)

            // The sung letters glow like hot metal.
            var gl = l
            gl.blendMode = .plusLighter
            gl.addFilter(.blur(radius: fs * 0.20))
            gl.drawLayer { q in
                q.blendMode = .plusLighter
                for w in placed where w.on > 0 {
                    var r = q
                    r.clip(to: Path(CGRect(x: w.ox - fs, y: -1e5, width: w.edge - w.ox + fs, height: 2e5)))
                    r.fill(w.path, with: .color(glowColor(pal, heat: w.heat).alpha(min(1, 0.20 + 0.55 * w.heat)).color))
                }
            }
            for w in placed {
                if !w.done { l.fill(w.path, with: .color(pal.unsung.color)) }
                guard w.on > 0 else { continue }
                var m = l
                if !w.done {
                    m.clipToLayer { mask in
                        mask.fill(Path(CGRect(x: w.ox - feather * 2, y: -1e5, width: w.edge - w.ox + feather * 3, height: 2e5)),
                                  with: .linearGradient(Gradient(colors: [.white, .clear]),
                                                        startPoint: CGPoint(x: w.edge - feather, y: 0), endPoint: CGPoint(x: w.edge + feather, y: 0)))
                    }
                }
                m.fill(w.path, with: .color(litColor(pal, heat: w.heat).color))
            }
            // Firelight from below.
            var fl = l
            fl.blendMode = .plusLighter
            for w in placed {
                fl.fill(w.path, with: .linearGradient(Gradient(colors: [pal.firelight.alpha(min(1, 0.34 * light)).color, pal.firelight.alpha(0).color]),
                                                      startPoint: CGPoint(x: 0, y: w.oy + halfGlyph), endPoint: CGPoint(x: 0, y: w.oy - halfGlyph)))
            }
            // The hottest point is the leading edge of the word being sung.
            for w in placed where w.on > 0 && !w.done {
                let e = w.edge - feather
                fl.fill(w.path, with: .linearGradient(Gradient(stops: [
                    .init(color: pal.whiteHot.alpha(0).color, location: 0),
                    .init(color: pal.whiteHot.alpha(0.55 * w.on).color, location: 0.75),
                    .init(color: pal.whiteHot.alpha(0).color, location: 1),
                ]), startPoint: CGPoint(x: e - fs * 0.45, y: 0), endPoint: CGPoint(x: e + feather * 1.6, y: 0)))
            }
        }
    }

    static func litColor(_ pal: FlamePalette, heat: Double) -> RGBA {
        pal.lit.mix(pal.whiteHot, pow(clamp01(heat), 1.6))
    }

    static func glowColor(_ pal: FlamePalette, heat: Double) -> RGBA {
        let h = clamp01(heat)
        return pal.red.mix(pal.orange, h).mix(pal.yellow, h * h * 0.6)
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
}

/// Fire colours (a flame's own, leaning a little to a warm album) and the night around it.
struct FlamePalette {
    let core: RGBA, yellow: RGBA, orange: RGBA, red: RGBA, deep: RGBA
    let glow: RGBA            // firelight in the air
    let firelight: RGBA       // firelight on the words
    let smokeLit: RGBA, smokeHigh: RGBA
    let skyTop: RGBA, skyMid: RGBA, skyLow: RGBA
    let char: RGBA
    let unsung: RGBA, lit: RGBA, whiteHot: RGBA

    init(colors: LyricColors, background: AlbumBackground?) {
        let hl = RGBA(colors.highlight.r, colors.highlight.g, colors.highlight.b)
        var (hue, sat, _) = flameHSV(hl)
        if sat < 0.15, let bg = background {
            for c in [bg.light, bg.surface] {
                let v = flameHSV(RGBA(c.r, c.g, c.b))
                if v.1 >= 0.15 { hue = v.0; sat = v.1; break }
            }
        }
        let pull = (background == nil ? 0.35 : 0.9) * smoothstep(0.12, 0.45, sat)
        func near(_ c: Double, _ w: Double) -> Double { let d = abs(flameHueDelta(hue, c)) / w; return exp(-d * d) }
        let warm = min(1, near(0.07, 0.09) + near(0.0, 0.05))
        let rose = pull * near(0.92, 0.06)
        // Fire stays fire: a warm album only leans its hues a little (redder, yellower or rosier).
        let lean = pull * warm * min(max(flameHueDelta(0.07, hue), -0.06), 0.06)
        func shift(_ c: RGBA, _ k: Double, _ toward: Double) -> RGBA {
            let (h, s, v) = flameHSV(c)
            return RGBA.hsv(flameWrap(h + lean * k - rose * 0.035 * toward), s, v)
        }
        core = RGBA(1.0, 0.95, 0.82)
        yellow = shift(RGBA(1.0, 0.80, 0.38), 0.6, 0)
        orange = shift(RGBA(1.0, 0.50, 0.10), 1.0, 0.4)
        red = shift(RGBA(0.92, 0.24, 0.05), 1.0, 1.0)
        deep = shift(RGBA(0.55, 0.08, 0.03), 1.0, 1.2)
        glow = orange.mix(red, 0.35)
        firelight = RGBA(1.0, 0.62, 0.28).mix(orange, 0.3)

        func toLum(_ c: RGBA, _ l: Double) -> RGBA {
            let cur = max(0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b, 1e-4)
            let k = l / cur
            return RGBA(min(1, c.r * k), min(1, c.g * k), min(1, c.b * k))
        }
        var top = RGBA(0.010, 0.009, 0.016), mid = RGBA(0.030, 0.016, 0.016), low = RGBA(0.080, 0.030, 0.016)
        var high = RGBA(0.16, 0.15, 0.17)
        if let bg = background {
            let sh = RGBA(bg.shadow.r, bg.shadow.g, bg.shadow.b), su = RGBA(bg.surface.r, bg.surface.g, bg.surface.b)
            top = top.mix(toLum(sh.mix(su, 0.4), 0.016), 0.85)
            mid = mid.mix(toLum(su, 0.026), 0.55)
            low = low.mix(toLum(su.mix(orange, 0.5), 0.05), 0.3)
            high = high.mix(toLum(su, 0.15), 0.4)
        }
        skyTop = top; skyMid = mid; skyLow = low
        smokeLit = RGBA(0.36, 0.24, 0.18)
        smokeHigh = high
        char = RGBA(0.035, 0.020, 0.016)
        unsung = colors.text.mix(colors.secondary, 0.7)
        lit = RGBA(1.0, 0.72, 0.40).mix(yellow, 0.25).mix(RGBA(colors.text.r, colors.text.g, colors.text.b), 0.18)
        whiteHot = RGBA(1.0, 0.95, 0.80)
    }
}

private func flameWrap(_ h: Double) -> Double { h - floor(h) }

private func flameHueDelta(_ a: Double, _ b: Double) -> Double {
    var d = flameWrap(b - a)
    if d > 0.5 { d -= 1 }
    return d
}

private func flameHSV(_ c: RGBA) -> (Double, Double, Double) {
    let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b), d = mx - mn
    var h = 0.0
    if d > 0 {
        if mx == c.r { h = (c.g - c.b) / d } else if mx == c.g { h = (c.b - c.r) / d + 2 } else { h = (c.r - c.g) / d + 4 }
        h /= 6
        if h < 0 { h += 1 }
    }
    return (h, mx == 0 ? 0 : d / mx, mx)
}
