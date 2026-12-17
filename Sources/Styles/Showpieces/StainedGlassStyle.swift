import SwiftUI
import AppKit
import CoreText

/// Stained Glass: every word is cut from leaded jewel glass. Shards of ruby, cobalt, amber and
/// emerald spiral in and slot into the letter shapes, molten lead traces around each piece, then
/// light floods through the glass from behind. The sung word blazes as the light passes through it
/// and sung words stay lit. At the end of the line the window cracks and the shards fall away,
/// tumbling and glinting. Behind it all: a dim cathedral nave with a rose window, lancets, a god-ray
/// and drifting dust (baked once). Every frame is a pure function of song time.
struct StainedGlassStyle: LyricStyle {
    /// One piece of glass: part of a letter cut along straight lines, in canvas coordinates.
    struct Shard: Sendable {
        let path: Path
        let pivot: CGPoint
        let jewel: Int
        let letter: Int
        // Entrance: where it flies in from (relative to home), spin, size and a spiral swirl.
        let delay: Double
        let fromX: Double, fromY: Double
        let fromRot: Double, fromScale: Double, swirl: Double
        // Exit: when it breaks loose and how it falls.
        let fallDelay: Double
        let vx: Double, vy: Double
        let spin: Double, flipRate: Double
        let glints: Bool
    }

    struct GlassLetter: Sendable {
        let lead: Path          // outlines of all its shards (the lead came)
        let x0: Double, x1: Double
        let row: Int
        let word: Int
        let start: Double       // when its shards start to fly in
        var ignite: Double = 0  // when the light sweeping the line reaches it
    }

    struct GlassWord: Sendable {
        let start: Double, end: Double
        let x0: Double, x1: Double, y: Double
        let glyphs: Path
        let sparkles: [CGPoint]
        let phase: Double
    }

    struct GlassRow: Sendable {
        /// Settled glass batched per jewel colour, so a held row costs one fill per colour.
        let jewels: [Path]
        let lead: Path
        let glyphs: Path
        let minX: Double, maxX: Double, y: Double
        let letters: Range<Int>
        var sweep0: Double = 0, sweep1: Double = 0
        /// Hand-blown streaks: (location, strength) across the row, slanted.
        var streaks: [Gradient.Stop] = []
    }

    struct Crack: Sendable {
        let path: Path
        let delay: Double
        let grow: Double
    }

    struct GlassLine: Sendable {
        let enter: Double
        let assembled: Double
        let sweepEnd: Double
        let exit: Double
        let gone: Double
        let shards: [Shard]
        let letters: [GlassLetter]
        let words: [GlassWord]
        let rows: [GlassRow]
        let cracks: [Crack]
        let impact: CGPoint
    }

    struct Mote: Sendable {
        let u: Double, v: Double
        let phase: Double, speed: Double, size: Double
        let bright: Bool
    }

    struct Span: Sendable {
        let from: Double
        let to: Double
    }

    struct Palette: Sendable {
        /// Per jewel, the glass colour at each brightness knot (dark, unlit, dim, lit, blazing).
        let knots: [[RGBA]]
        let jewels: [RGBA]
        let gold, white, lead, pewter, highlight: RGBA
        let stoneTop, stoneMid, stoneBottom, stoneLine: RGBA

        static let knotB: [Double] = [0, 0.32, 0.56, 1.0, 1.4]

        init(_ env: StyleEnvironment) {
            let hi = env.colors.highlight.alpha(1)
            let tint = hi.saturated(0.45, value: 1)
            let bg = env.albumBackground
            let base: [RGBA] = [
                RGBA(0.14, 0.34, 0.98),   // cobalt
                RGBA(0.94, 0.13, 0.24),   // ruby
                RGBA(1.00, 0.68, 0.16),   // amber
                RGBA(0.12, 0.74, 0.44),   // emerald
                RGBA(0.64, 0.30, 0.96),   // violet
                RGBA(0.14, 0.74, 0.88),   // aqua
            ]
            var js = base.map { $0.mix(tint, 0.16) }
            if let bg {
                let album = bg.light.alpha(1).saturated(0.45, value: 1)
                js = js.map { $0.mix(album, 0.12) }
            }
            jewels = js
            let light = RGBA(1, 0.98, 0.93).mix(env.colors.text.alpha(1), 0.20)
            white = light
            highlight = hi
            let g = RGBA(1.0, 0.82, 0.50).mix(hi, 0.30)
            gold = g
            let black = RGBA(0.018, 0.016, 0.032)
            knots = js.map { j in
                [j.mix(black, 0.86),
                 j.mix(black, 0.58),
                 j.mix(black, 0.26).mix(light, 0.05),
                 j.mix(light, 0.17),
                 j.mix(light, 0.42).mix(g, 0.10)]
            }
            lead = RGBA(0.028, 0.026, 0.040)
            pewter = RGBA(0.74, 0.74, 0.82)
            let shadow = (bg?.shadow ?? RGBA(0.040, 0.036, 0.075)).alpha(1)
            let surface = (bg?.surface ?? RGBA(0.070, 0.062, 0.115)).alpha(1)
            stoneTop = shadow.mix(RGBA(0.045, 0.042, 0.080), 0.55)
            stoneMid = surface.mix(RGBA(0.050, 0.046, 0.085), 0.55).mix(shadow, 0.35)
            stoneBottom = shadow.mix(RGBA(0.012, 0.011, 0.022), 0.62)
            stoneLine = surface.mix(RGBA(0.30, 0.28, 0.36), 0.45)
        }

        @inline(__always) func shade(_ j: Int, _ b: Double) -> RGBA {
            let k = knots[j]
            let kb = Palette.knotB
            if b <= 0 { return k[0] }
            if b >= kb[4] { return k[4] }
            var i = 0
            while i < 3 && b > kb[i + 1] { i += 1 }
            return k[i].mix(k[i + 1], (b - kb[i]) / (kb[i + 1] - kb[i]))
        }
    }

    struct Prepared: Sendable {
        let lines: [GlassLine]
        let enters: [Double]
        let busy: [Span]
        let plate: CGImage?
        let rose: CGPoint
        let roseR: Double
        let motes: [Mote]
        let palette: Palette
        let fontSize: Double
        let unit: Double
        let width: Double
        let height: Double
        let seed: UInt64
    }

    // Timing (seconds).
    static let enterLead = 0.80      // the first shards fly this long before the line starts
    static let flight = 0.42         // one shard's flight
    static let shardJitter = 0.08    // spread of shard launches within a letter
    static let letterSpread = 0.26   // first to last letter launch across a line
    static let leadTrace = 0.18      // lead traced around a landed letter
    static let sweepTime = 0.34      // the light crossing a freshly built line
    static let exitLead = 1.00       // a line breaks this long before the next one starts
    static let crackTime = 0.13
    static let fallLife = 1.25

    // MARK: - Preparation

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let full = env.surface == .fullScreen
        let top = Double(env.topInset)
        let h = max(H - top, 1)
        let pal = Palette(env)

        // Heavy serif capitals read as carved cathedral lettering; the bold weight leaves room for glass.
        var fontEnv = env
        if fontEnv.font == .sfPro { fontEnv.font = .newYork }
        let layout = EffectBuilder.build(.aurora, tl, env: fontEnv,
                                         options: .init(baseSize: full ? 104 : 86, wrap: 0.78, lineSpacing: 1.22, weight: .black),
                                         spans: { _ in [] })
        let fs = layout.fontSize
        let unit = layout.unit
        let cx = W * 0.5
        let cy = top + h * (full ? 0.56 : 0.57)

        var cutCache: [String: [[Path]]] = [:]
        var lines: [GlassLine] = []
        lines.reserveCapacity(layout.lines.count)
        // Classic window palette: mostly cobalt and ruby with amber, emerald and violet accents.
        let weights: [Double] = [0.27, 0.24, 0.17, 0.13, 0.11, 0.08]

        for (li, line) in layout.lines.enumerated() {
            var rng = SeededRandom(env.seed, UInt64(li &* 7919 &+ 0x57A1))
            let firstStart = line.words.first?.start ?? line.start
            let enter = min(line.start, firstStart) - Self.enterLead
            let nextStart = li + 1 < layout.lines.count ? layout.lines[li + 1].start : Double.infinity
            // Break just before the next line flies in, but let the last word finish if it can.
            var exit = min(nextStart - Self.exitLead, line.lastWordEnd + 4.0)
            if exit < line.lastWordEnd + 0.05 { exit = min(line.lastWordEnd + 0.05, nextStart - 0.55) }
            exit = max(exit, enter + 1.3)

            let letterCount = line.words.indices.reduce(0) { $0 + (layout.shape(line, $1)?.letters.count ?? 0) }
            let stagger = letterCount > 1 ? min(0.045, Self.letterSpread / Double(letterCount - 1)) : 0

            var shards: [Shard] = []
            var letters: [GlassLetter] = []
            var words: [GlassWord] = []
            var k = 0

            // Where the crack starts: the middle of the line.
            let impactWord = max(0, min(line.words.count - 1, line.words.count / 2 + (rng.unit() < 0.5 ? 0 : -1)))
            var impact = CGPoint(x: cx, y: cy)
            if line.words.indices.contains(impactWord) {
                let w = line.words[impactWord]
                let o = layout.origin(line, w, cx: cx, cy: cy)
                impact = CGPoint(x: o.x + w.width * 0.45, y: o.y)
            }
            var lineMinX = Double.infinity, lineMaxX = -Double.infinity
            for (wi, w) in line.words.enumerated() {
                guard let shape = layout.shape(line, wi) else { continue }
                let o = layout.origin(line, w, cx: cx, cy: cy)
                if let l0 = shape.letters.first, let l1 = shape.letters.last {
                    lineMinX = min(lineMinX, o.x + l0.x0)
                    lineMaxX = max(lineMaxX, o.x + l1.x1)
                }
            }
            if !lineMinX.isFinite { lineMinX = cx - 1; lineMaxX = cx + 1 }
            let lineWidth = max(lineMaxX - lineMinX, fs)

            for (wi, w) in line.words.enumerated() {
                guard let shape = layout.shape(line, wi) else { continue }
                let o = layout.origin(line, w, cx: cx, cy: cy)
                let pieces: [[Path]]
                if let cached = cutCache[w.text] {
                    pieces = cached
                } else {
                    var cutRng = SeededRandom(env.seed ^ stableHash(w.text), 0xC07)
                    pieces = shape.letters.map { Self.cut($0.path, fs: fs, lowPower: env.lowPower, rng: &cutRng) }
                    cutCache[w.text] = pieces
                }
                var sparkles: [CGPoint] = []
                var wx0 = Double.infinity, wx1 = -Double.infinity
                for (lk, letter) in shape.letters.enumerated() {
                    let lStart = enter + Double(k) * stagger
                    var lead = Path()
                    var perm = Self.weightedOrder(weights, rng: &rng)
                    if perm.isEmpty { perm = [0] }
                    for (pi, piece) in pieces[lk].enumerated() {
                        let path = piece.offsetBy(dx: o.x, dy: o.y)
                        lead.addPath(path)
                        let box = path.boundingRect
                        let pivot = CGPoint(x: box.midX, y: box.midY)
                        if pi == 0 { sparkles.append(CGPoint(x: box.minX + box.width * 0.3, y: box.minY + box.height * 0.3)) }
                        let jewel = perm[pi % perm.count]

                        // Fly in from a ring around the word, a little from above, spiralling into place.
                        let outward = atan2(pivot.y - cy + fs * 0.2, (pivot.x - cx) * 0.45)
                        let ang = outward + rng.range(-1.25, 1.25)
                        let dist = fs * rng.range(2.0, 4.2)
                        let fromX = cos(ang) * dist
                        let fromY = -abs(sin(ang)) * dist * 0.85 - fs * 0.30

                        // Break outward from the impact and fall.
                        let side = (pivot.x - impact.x) / lineWidth
                        let fallDelay = abs(pivot.x - impact.x) / lineWidth * 0.14 + rng.range(0, 0.05)
                        let vx = (side * 150 + rng.range(-55, 55)) * unit
                        let vy = rng.range(-100, 60) * unit
                        let flipRate = rng.range(5, 10) * (rng.unit() < 0.5 ? -1 : 1)
                        shards.append(Shard(path: path, pivot: pivot, jewel: jewel, letter: letters.count,
                                            delay: rng.range(0, Self.shardJitter),
                                            fromX: fromX, fromY: fromY,
                                            fromRot: rng.range(-3.0, 3.0), fromScale: rng.range(0.30, 0.62),
                                            swirl: rng.range(-1.3, 1.3),
                                            fallDelay: fallDelay, vx: vx, vy: vy,
                                            spin: rng.range(-4.5, 4.5), flipRate: flipRate,
                                            glints: rng.unit() < 0.45))
                    }
                    wx0 = min(wx0, o.x + letter.x0)
                    wx1 = max(wx1, o.x + letter.x1)
                    letters.append(GlassLetter(lead: lead, x0: o.x + letter.x0, x1: o.x + letter.x1,
                                               row: w.row, word: words.count, start: lStart))
                    k += 1
                }
                if !wx0.isFinite { wx0 = o.x; wx1 = o.x + w.width }
                words.append(GlassWord(start: w.start, end: w.end, x0: wx0, x1: wx1, y: o.y,
                                       glyphs: shape.glyphs.offsetBy(dx: o.x, dy: o.y),
                                       sparkles: sparkles, phase: rng.unit()))
            }

            // Rows: settled glass batched per colour.
            var rows: [GlassRow] = []
            var r0 = 0
            while r0 < letters.count {
                let row = letters[r0].row
                var r1 = r0
                while r1 < letters.count && letters[r1].row == row { r1 += 1 }
                var jewels = [Path](repeating: Path(), count: pal.jewels.count)
                var lead = Path()
                var minX = Double.infinity, maxX = -Double.infinity
                for s in shards where s.letter >= r0 && s.letter < r1 {
                    jewels[s.jewel].addPath(s.path)
                }
                for i in r0..<r1 {
                    lead.addPath(letters[i].lead)
                    minX = min(minX, letters[i].x0)
                    maxX = max(maxX, letters[i].x1)
                }
                var glyphs = Path()
                var y = cy
                var seen = Set<Int>()
                for i in r0..<r1 where !seen.contains(letters[i].word) {
                    seen.insert(letters[i].word)
                    glyphs.addPath(words[letters[i].word].glyphs)
                    y = words[letters[i].word].y
                }
                rows.append(GlassRow(jewels: jewels, lead: lead, glyphs: glyphs,
                                     minX: minX, maxX: max(maxX, minX + 1), y: y, letters: r0..<r1))
                r0 = r1
            }

            // Cracks race out from the impact along every row, with short branches.
            var cracks: [Crack] = []
            for row in rows {
                let startX = min(max(impact.x, row.minX), row.maxX)
                let rowDelay = abs(row.y - impact.y) / max(layout.lineHeight, 1) * 0.05
                for dir in [-1.0, 1.0] {
                    let endX = dir < 0 ? row.minX - fs * 0.15 : row.maxX + fs * 0.15
                    let length = abs(endX - startX)
                    guard length > fs * 0.2 else { continue }
                    var path = Path()
                    var p = CGPoint(x: startX, y: row.y + rng.range(-0.12, 0.12) * fs)
                    path.move(to: p)
                    var points: [CGPoint] = []
                    while abs(p.x - startX) < length {
                        let step = fs * rng.range(0.22, 0.48)
                        let nx = p.x + dir * step
                        let ny = row.y + rng.range(-0.30, 0.30) * fs
                        p = CGPoint(x: dir < 0 ? max(nx, endX) : min(nx, endX), y: ny)
                        path.addLine(to: p)
                        points.append(p)
                    }
                    cracks.append(Crack(path: path, delay: rowDelay, grow: Self.crackTime))
                    // Branches.
                    for (pi, q) in points.enumerated() where pi % 2 == 1 {
                        var b = Path()
                        b.move(to: q)
                        var bp = q
                        let up: Double = rng.unit() < 0.5 ? -1 : 1
                        for _ in 0..<2 {
                            bp = CGPoint(x: bp.x + dir * fs * rng.range(0.05, 0.22), y: bp.y + up * fs * rng.range(0.12, 0.26))
                            b.addLine(to: bp)
                        }
                        let along = abs(q.x - startX) / length
                        cracks.append(Crack(path: b, delay: rowDelay + along * Self.crackTime, grow: 0.07))
                    }
                }
            }

            // Once everything is in place, light sweeps the line in reading order, row by row.
            let lastLaunch = enter + Double(max(letterCount - 1, 0)) * stagger
            let assembled = lastLaunch + Self.shardJitter + Self.flight + Self.leadTrace + 0.02
            let sweepStart = lastLaunch + Self.shardJitter + Self.flight + Self.leadTrace * 0.45
            let totalW = max(rows.reduce(0) { $0 + ($1.maxX - $1.minX) }, 1)
            var cum = 0.0
            for ri in rows.indices {
                let rw = rows[ri].maxX - rows[ri].minX
                rows[ri].sweep0 = sweepStart + Self.sweepTime * cum / totalW
                rows[ri].sweep1 = sweepStart + Self.sweepTime * (cum + rw) / totalW
                cum += rw
                for i in rows[ri].letters {
                    let mid = (letters[i].x0 + letters[i].x1) / 2
                    let f = (mid - rows[ri].minX) / max(rw, 1)
                    letters[i].ignite = rows[ri].sweep0 + (rows[ri].sweep1 - rows[ri].sweep0) * f
                }
            }
            for ri in rows.indices {
                let count = max(4, Int((rows[ri].maxX - rows[ri].minX) / (fs * 0.22)))
                var stops: [Gradient.Stop] = []
                for i in 0...count {
                    let a = rng.unit() < 0.45 ? rng.range(0.03, 0.10) : 0
                    stops.append(.init(color: pal.white.alpha(a).color, location: CGFloat(i) / CGFloat(count)))
                }
                rows[ri].streaks = stops
            }
            let sweepEnd = sweepStart + Self.sweepTime
            lines.append(GlassLine(enter: enter, assembled: assembled, sweepEnd: sweepEnd,
                                   exit: exit, gone: exit + Self.fallLife + 0.1,
                                   shards: shards, letters: letters, words: words, rows: rows,
                                   cracks: cracks, impact: impact))
        }

        // Busy spans: building, singing and breaking need full frame rate.
        var busy: [Span] = []
        for l in lines {
            busy.append(Span(from: l.enter - 0.05, to: max(l.assembled, l.sweepEnd) + 0.5))
            for w in l.words { busy.append(Span(from: w.start - 0.08, to: w.end + 0.55)) }
            busy.append(Span(from: l.exit - 0.02, to: l.gone))
        }
        busy.sort { $0.from < $1.from }

        // The nave: a rose window high in the middle, lancets on both sides, dust in the light.
        let rose = CGPoint(x: W * 0.5, y: top + h * 0.12)
        let roseR = min(W * 0.10, h * 0.16)
        let plate = Self.makePlate(W: W, H: H, top: top, rose: rose, roseR: roseR, pal: pal, unit: unit, seed: env.seed)
        var motes: [Mote] = []
        var mrng = SeededRandom(env.seed, 0xD057)
        let moteCount = env.lowPower ? 12 : (env.surface == .preview ? 16 : (full ? 44 : 32))
        for i in 0..<moteCount {
            motes.append(Mote(u: mrng.range(-0.5, 0.5), v: mrng.range(0.05, 1.0),
                              phase: mrng.range(0, 6.283), speed: mrng.range(0.10, 0.32),
                              size: mrng.range(0.7, 1.9) * max(unit, 0.5), bright: i % 4 == 0))
        }

        return Prepared(lines: lines, enters: lines.map(\.enter), busy: busy, plate: plate,
                        rose: rose, roseR: roseR, motes: motes, palette: pal,
                        fontSize: fs, unit: unit, width: W, height: H, seed: env.seed)
    }

    /// Jewel indices in a weighted random order (no repeats).
    private static func weightedOrder(_ weights: [Double], rng: inout SeededRandom) -> [Int] {
        var left = Array(weights.indices)
        var out: [Int] = []
        while !left.isEmpty {
            let total = left.reduce(0) { $0 + weights[$1] }
            var r = rng.unit() * total
            var pick = left.count - 1
            for (i, j) in left.enumerated() {
                r -= weights[j]
                if r <= 0 { pick = i; break }
            }
            out.append(left.remove(at: pick))
        }
        return out
    }

    // MARK: - Cutting glyphs into glass

    /// Splits a letter into a few convex cells with straight cuts and intersects each with the
    /// letter's outline. Done once per distinct word.
    private static func cut(_ letter: Path, fs: Double, lowPower: Bool, rng: inout SeededRandom) -> [Path] {
        let box = letter.boundingRect
        guard !box.isNull, box.width > 0.5, box.height > 0.5 else { return [letter] }
        let area = box.width * box.height
        let wanted = Int((area / (fs * fs * 0.085)).rounded())
        let target = lowPower ? min(3, max(2, wanted)) : max(2, min(6, wanted))
        let pad = 2.0
        var cells: [[CGPoint]] = [[
            CGPoint(x: box.minX - pad, y: box.minY - pad), CGPoint(x: box.maxX + pad, y: box.minY - pad),
            CGPoint(x: box.maxX + pad, y: box.maxY + pad), CGPoint(x: box.minX - pad, y: box.maxY + pad),
        ]]
        var tries = 0
        while cells.count < target && tries < 24 {
            tries += 1
            var idx = 0
            var best = -1.0
            for (i, c) in cells.enumerated() {
                let a = polyArea(c)
                if a > best { best = a; idx = i }
            }
            let cell = cells[idx]
            let cb = polyBounds(cell)
            let c = polyCentroid(cell)
            let p0 = CGPoint(x: c.x + rng.range(-0.18, 0.18) * cb.width, y: c.y + rng.range(-0.18, 0.18) * cb.height)
            let a = (cb.height > cb.width ? 0.0 : Double.pi / 2) + rng.range(-0.62, 0.62)
            let n = CGPoint(x: -sin(a), y: cos(a))
            let (l, r) = split(cell, p0, n)
            guard l.count >= 3, r.count >= 3, polyArea(l) > best * 0.18, polyArea(r) > best * 0.18 else { continue }
            cells[idx] = l
            cells.append(r)
        }
        let glyph = letter.cgPath
        var out: [Path] = []
        for cell in cells {
            let poly = CGMutablePath()
            poly.addLines(between: cell)
            poly.closeSubpath()
            let piece = glyph.intersection(poly, using: .winding)
            if piece.isEmpty { continue }
            for comp in piece.componentsSeparated(using: .winding) {
                let b = comp.boundingBoxOfPath
                if b.isNull || b.width * b.height < 2 { continue }
                out.append(Path(comp))
            }
        }
        return out.isEmpty ? [letter] : out
    }

    private static func split(_ poly: [CGPoint], _ p: CGPoint, _ n: CGPoint) -> ([CGPoint], [CGPoint]) {
        var a: [CGPoint] = [], b: [CGPoint] = []
        for i in poly.indices {
            let cur = poly[i], nxt = poly[(i + 1) % poly.count]
            let dc = (cur.x - p.x) * n.x + (cur.y - p.y) * n.y
            let dn = (nxt.x - p.x) * n.x + (nxt.y - p.y) * n.y
            if dc >= 0 { a.append(cur) }
            if dc <= 0 { b.append(cur) }
            if (dc > 0 && dn < 0) || (dc < 0 && dn > 0) {
                let s = dc / (dc - dn)
                let q = CGPoint(x: cur.x + (nxt.x - cur.x) * s, y: cur.y + (nxt.y - cur.y) * s)
                a.append(q)
                b.append(q)
            }
        }
        return (a, b)
    }

    private static func polyArea(_ p: [CGPoint]) -> Double {
        var s = 0.0
        for i in p.indices {
            let a = p[i], b = p[(i + 1) % p.count]
            s += a.x * b.y - b.x * a.y
        }
        return abs(s) * 0.5
    }

    private static func polyCentroid(_ p: [CGPoint]) -> CGPoint {
        var x = 0.0, y = 0.0
        for q in p { x += q.x; y += q.y }
        let n = Double(max(p.count, 1))
        return CGPoint(x: x / n, y: y / n)
    }

    private static func polyBounds(_ p: [CGPoint]) -> CGRect {
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for q in p { minX = min(minX, q.x); minY = min(minY, q.y); maxX = max(maxX, q.x); maxY = max(maxY, q.y) }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    // MARK: - The nave (baked once)

    private static func makePlate(W: Double, H: Double, top: Double, rose: CGPoint, roseR: Double,
                                  pal: Palette, unit: Double, seed: UInt64) -> CGImage? {
        guard W > 1, H > 1, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let scale = min(2.0, 2048.0 / max(W, H))
        let pxW = max(1, Int((W * scale).rounded())), pxH = max(1, Int((H * scale).rounded()))
        guard let cg = CGContext(data: nil, width: pxW, height: pxH, bitsPerComponent: 8, bytesPerRow: 0,
                                 space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        cg.translateBy(x: 0, y: CGFloat(pxH))
        cg.scaleBy(x: CGFloat(pxW) / W, y: -CGFloat(pxH) / H)

        func col(_ c: RGBA) -> CGColor { CGColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: c.a) }
        func grad(_ cs: [RGBA], _ locs: [CGFloat]) -> CGGradient? {
            CGGradient(colorsSpace: space, colors: cs.map(col) as CFArray, locations: locs)
        }
        let h = H - top
        let u = max(unit, 0.3)
        var rng = SeededRandom(seed, 0xCA7ED)

        // Stone.
        if let g = grad([pal.stoneTop, pal.stoneMid, pal.stoneBottom], [0, 0.55, 1]) {
            cg.drawLinearGradient(g, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: H),
                                  options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        // Faint ashlar courses.
        cg.setStrokeColor(col(pal.stoneLine.alpha(0.05)))
        cg.setLineWidth(max(0.6, 1.0 * u))
        let course = max(16, 44 * u)
        var yy = top + course * 0.5
        var ci = 0
        while yy < H {
            cg.move(to: CGPoint(x: 0, y: yy)); cg.addLine(to: CGPoint(x: W, y: yy))
            var xx = (ci % 2 == 0 ? 0.0 : course * 1.1)
            while xx < W {
                cg.move(to: CGPoint(x: xx, y: yy)); cg.addLine(to: CGPoint(x: xx, y: yy + course))
                xx += course * 2.2
            }
            yy += course
            ci += 1
        }
        cg.strokePath()

        func archPath(_ x0: Double, _ x1: Double, _ yTop: Double, _ yBottom: Double) -> CGPath {
            let w = x1 - x0, xm = (x0 + x1) / 2
            let spring = yTop + w * 0.95
            let p = CGMutablePath()
            p.move(to: CGPoint(x: x0, y: yBottom))
            p.addLine(to: CGPoint(x: x0, y: spring))
            p.addCurve(to: CGPoint(x: xm, y: yTop), control1: CGPoint(x: x0, y: spring - w * 0.55),
                       control2: CGPoint(x: xm - w * 0.20, y: yTop + w * 0.20))
            p.addCurve(to: CGPoint(x: x1, y: spring), control1: CGPoint(x: xm + w * 0.20, y: yTop + w * 0.20),
                       control2: CGPoint(x: x1, y: spring - w * 0.55))
            p.addLine(to: CGPoint(x: x1, y: yBottom))
            p.closeSubpath()
            return p
        }

        // Lancet windows: quarry glazing with jewel medallions, dim, glowing faintly.
        func lancet(_ xc: Double, _ w: Double, _ yTop: Double, _ yBottom: Double, _ dim: Double) {
            let x0 = xc - w / 2, x1 = xc + w / 2
            let arch = archPath(x0, x1, yTop, yBottom)
            cg.saveGState()
            cg.setShadow(offset: .zero, blur: w * 0.9, color: col(pal.gold.mix(pal.jewels[0], 0.55).alpha(0.26 * dim)))
            cg.addPath(arch)
            cg.setFillColor(col(pal.stoneTop))
            cg.fillPath()
            cg.restoreGState()

            cg.saveGState()
            cg.addPath(arch)
            cg.clip()
            if let g = grad([pal.shade(0, 0.62 * dim), pal.shade(0, 0.42 * dim), pal.shade(4, 0.30 * dim)], [0, 0.5, 1]) {
                cg.drawLinearGradient(g, start: CGPoint(x: 0, y: yTop), end: CGPoint(x: 0, y: yBottom), options: [])
            }
            // Medallions down the middle.
            let mr = w * 0.30
            var my = yTop + w * 0.95
            var mi = 0
            while my < yBottom - mr {
                let j = [1, 2, 3, 1, 4, 2][mi % 6]
                let rect = CGRect(x: xc - mr, y: my - mr, width: mr * 2, height: mr * 2)
                cg.setFillColor(col(pal.shade(j, (0.42 + 0.08 * rng.unit()) * dim)))
                cg.fillEllipse(in: rect)
                let inner = rect.insetBy(dx: mr * 0.42, dy: mr * 0.42)
                cg.setFillColor(col(pal.shade(2, 0.46 * dim)))
                cg.fillEllipse(in: inner)
                my += mr * 2.9
                mi += 1
            }
            // Diamond quarries.
            cg.setStrokeColor(col(pal.lead.alpha(0.85)))
            cg.setLineWidth(max(0.6, w * 0.016))
            let step = w * 0.26
            var d = -h
            while d < h * 2 {
                cg.move(to: CGPoint(x: x0, y: yTop + d)); cg.addLine(to: CGPoint(x: x1, y: yTop + d + w * 0.9))
                cg.move(to: CGPoint(x: x1, y: yTop + d)); cg.addLine(to: CGPoint(x: x0, y: yTop + d + w * 0.9))
                d += step
            }
            cg.strokePath()
            // Medallion leads.
            my = yTop + w * 0.95
            cg.setLineWidth(max(0.8, w * 0.026))
            while my < yBottom - mr {
                let rect = CGRect(x: xc - mr, y: my - mr, width: mr * 2, height: mr * 2)
                cg.strokeEllipse(in: rect)
                cg.strokeEllipse(in: rect.insetBy(dx: mr * 0.42, dy: mr * 0.42))
                my += mr * 2.9
            }
            // Iron saddle bars.
            cg.setStrokeColor(col(pal.lead))
            cg.setLineWidth(max(1, w * 0.035))
            var by = yTop + w * 1.2
            while by < yBottom {
                cg.move(to: CGPoint(x: x0, y: by)); cg.addLine(to: CGPoint(x: x1, y: by))
                by += w * 1.15
            }
            cg.strokePath()
            // Daylight is brighter towards the top of the opening.
            if let g = grad([pal.white.alpha(0.16 * dim), pal.white.alpha(0)], [0, 1]) {
                cg.setBlendMode(.plusLighter)
                cg.drawLinearGradient(g, start: CGPoint(x: 0, y: yTop), end: CGPoint(x: 0, y: yTop + (yBottom - yTop) * 0.6), options: [])
                cg.setBlendMode(.normal)
            }
            cg.restoreGState()
            // Stone frame and mullion.
            cg.addPath(arch)
            cg.setStrokeColor(col(pal.stoneMid.mix(pal.stoneLine, 0.25)))
            cg.setLineWidth(max(2, w * 0.10))
            cg.strokePath()
            cg.addPath(arch)
            cg.setStrokeColor(col(pal.stoneLine.alpha(0.22)))
            cg.setLineWidth(max(0.6, w * 0.014))
            cg.strokePath()
        }

        // Light falling from the side windows onto the floor.
        cg.saveGState()
        cg.setBlendMode(.plusLighter)
        for side in [-1.0, 1.0] {
            let xc = W * 0.5 + side * W * 0.43
            let beam = CGMutablePath()
            beam.move(to: CGPoint(x: xc - W * 0.035, y: top + h * 0.18))
            beam.addLine(to: CGPoint(x: xc + W * 0.035, y: top + h * 0.26))
            beam.addLine(to: CGPoint(x: xc - side * W * 0.22, y: H))
            beam.addLine(to: CGPoint(x: xc - side * W * 0.36, y: H))
            beam.closeSubpath()
            cg.saveGState()
            cg.addPath(beam)
            cg.clip()
            if let g = grad([pal.gold.mix(pal.jewels[0], 0.35).alpha(0.075), pal.gold.alpha(0.02), pal.gold.alpha(0)], [0, 0.6, 1]) {
                cg.drawLinearGradient(g, start: CGPoint(x: xc, y: top + h * 0.2), end: CGPoint(x: xc - side * W * 0.3, y: H), options: [])
            }
            cg.restoreGState()
        }
        cg.restoreGState()

        // Windows: tall outer lancets, smaller ones further back.
        let outerW = min(W * 0.07, h * 0.16)
        lancet(W * 0.068, outerW, top + h * 0.10, top + h * 0.82, 0.36)
        lancet(W * 0.932, outerW, top + h * 0.10, top + h * 0.82, 0.36)
        let innerW = outerW * 0.70
        lancet(W * 0.185, innerW, top + h * 0.24, top + h * 0.74, 0.24)
        lancet(W * 0.815, innerW, top + h * 0.24, top + h * 0.74, 0.24)

        // Rose window.
        let R = roseR
        let c = rose
        cg.saveGState()
        cg.setShadow(offset: .zero, blur: R * 0.9, color: col(pal.gold.alpha(0.20)))
        cg.setFillColor(col(pal.stoneTop))
        cg.fillEllipse(in: CGRect(x: c.x - R * 1.04, y: c.y - R * 1.04, width: R * 2.08, height: R * 2.08))
        cg.restoreGState()
        cg.setFillColor(col(pal.shade(0, 0.18)))
        cg.fillEllipse(in: CGRect(x: c.x - R * 0.97, y: c.y - R * 0.97, width: R * 1.94, height: R * 1.94))
        let petals = 12
        var petalPaths: [CGPath] = []
        for i in 0..<petals {
            let a = Double(i) / Double(petals) * 2 * .pi - .pi / 2
            let dir = CGPoint(x: cos(a), y: sin(a)), perp = CGPoint(x: -sin(a), y: cos(a))
            let r0 = R * 0.26, r1 = R * 0.74, hw = R * 0.115
            let A = CGPoint(x: c.x + dir.x * r0, y: c.y + dir.y * r0)
            let B = CGPoint(x: c.x + dir.x * r1, y: c.y + dir.y * r1)
            let m = CGPoint(x: (A.x + B.x) / 2, y: (A.y + B.y) / 2)
            let p = CGMutablePath()
            p.move(to: A)
            p.addQuadCurve(to: B, control: CGPoint(x: m.x + perp.x * hw * 2, y: m.y + perp.y * hw * 2))
            p.addQuadCurve(to: A, control: CGPoint(x: m.x - perp.x * hw * 2, y: m.y - perp.y * hw * 2))
            p.closeSubpath()
            cg.addPath(p)
            cg.setFillColor(col(pal.shade(i % 2 == 0 ? 1 : 0, 0.23)))
            cg.fillPath()
            petalPaths.append(p)
            // Little roundels between the petals.
            let b2 = a + .pi / Double(petals)
            let rc = CGPoint(x: c.x + cos(b2) * R * 0.85, y: c.y + sin(b2) * R * 0.85)
            let rr = R * 0.075
            let rect = CGRect(x: rc.x - rr, y: rc.y - rr, width: rr * 2, height: rr * 2)
            cg.setFillColor(col(pal.shade(i % 3 == 0 ? 3 : 4, 0.22)))
            cg.fillEllipse(in: rect)
            petalPaths.append(CGPath(ellipseIn: rect, transform: nil))
        }
        let hub = CGRect(x: c.x - R * 0.20, y: c.y - R * 0.20, width: R * 0.40, height: R * 0.40)
        cg.setFillColor(col(pal.shade(2, 0.30)))
        cg.fillEllipse(in: hub)
        // Leads.
        cg.setStrokeColor(col(pal.lead))
        cg.setLineWidth(max(0.8, R * 0.018))
        for p in petalPaths { cg.addPath(p) }
        for i in 0..<petals {
            let a = Double(i) / Double(petals) * 2 * .pi - .pi / 2 + .pi / Double(petals)
            cg.move(to: CGPoint(x: c.x + cos(a) * R * 0.22, y: c.y + sin(a) * R * 0.22))
            cg.addLine(to: CGPoint(x: c.x + cos(a) * R * 0.76, y: c.y + sin(a) * R * 0.76))
        }
        cg.strokePath()
        // Stone tracery rings.
        cg.setStrokeColor(col(pal.stoneMid.mix(pal.stoneLine, 0.25)))
        for (r, wdt) in [(0.21, 0.035), (0.77, 0.04), (0.95, 0.05), (1.02, 0.07)] {
            cg.setLineWidth(max(1, R * wdt))
            cg.strokeEllipse(in: CGRect(x: c.x - R * r, y: c.y - R * r, width: R * r * 2, height: R * r * 2))
        }
        // Light through the rose, brightest at the hub.
        cg.saveGState()
        cg.addEllipse(in: CGRect(x: c.x - R, y: c.y - R, width: R * 2, height: R * 2))
        cg.clip()
        cg.setBlendMode(.plusLighter)
        if let g = grad([pal.white.mix(pal.gold, 0.4).alpha(0.13), pal.gold.alpha(0.03), pal.gold.alpha(0)], [0, 0.55, 1]) {
            cg.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: R, options: [])
        }
        cg.restoreGState()

        // Floor: coloured light pools from the windows.
        cg.saveGState()
        cg.setBlendMode(.plusLighter)
        for i in 0..<6 {
            let side: Double = i % 2 == 0 ? -1 : 1
            let px = W * 0.5 + side * W * (0.16 + 0.07 * Double(i / 2)) + rng.range(-0.02, 0.02) * W
            let py = top + h * (0.93 + 0.03 * rng.unit())
            let pr = W * 0.06
            let j = [1, 0, 2, 3, 4, 1][i]
            if let g = grad([pal.jewels[j].alpha(0.08), pal.jewels[j].alpha(0)], [0, 1]) {
                cg.saveGState()
                cg.translateBy(x: px, y: py)
                cg.scaleBy(x: 1, y: 0.28)
                cg.drawRadialGradient(g, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: pr, options: [])
                cg.restoreGState()
            }
        }
        cg.restoreGState()

        // Vignette.
        if let g = grad([RGBA(0, 0, 0, 0), RGBA(0, 0, 0, 0.18), RGBA(0, 0, 0, 0.55)], [0, 0.6, 1]) {
            let vc = CGPoint(x: W * 0.5, y: top + h * 0.5)
            cg.drawRadialGradient(g, startCenter: vc, startRadius: 0, endCenter: vc, endRadius: max(W, H) * 0.72,
                                  options: [.drawsAfterEndLocation])
        }
        return cg.makeImage()
    }

    // MARK: - View & demand

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas(colorMode: .extendedLinear) { ctx, _ in
            Self.draw(&ctx, p: p, t: t, env: env)
        }
        .frame(width: env.canvas.width, height: env.canvas.height)
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        guard let first = p.lines.first, let last = p.lines.last else { return .idle(until: nil) }
        if t < first.enter - 0.05 { return .idle(until: first.enter - 0.05) }
        if t > last.gone + 0.1 { return .idle(until: nil) }
        let fast: Float = env.reduceMotion ? 30 : (env.lowPower ? 60 : 120)
        // Spans are sorted by start; any containing t means motion.
        var next = Double.infinity
        for s in p.busy {
            if s.from > t { next = min(next, s.from); break }
            if t < s.to { return .animating(fps: fast) }
        }
        if env.reduceMotion { return .idle(until: next.isFinite ? next : nil) }
        // Dust and shimmer between words.
        return .animating(fps: env.lowPower ? 20 : 30)
    }

    // MARK: - Frame

    @MainActor
    private static func draw(_ ctx: inout GraphicsContext, p: Prepared, t: Double, env: StyleEnvironment) {
        let W = p.width, H = p.height
        let pal = p.palette
        let reduce = env.reduceMotion

        if let plate = p.plate {
            ctx.draw(Image(decorative: plate, scale: 1), in: CGRect(x: 0, y: 0, width: W, height: H))
        } else {
            ctx.fill(Path(CGRect(x: 0, y: 0, width: W, height: H)), with: .color(pal.stoneBottom.color))
        }

        // Lines on stage, oldest first.
        var onStage: [GlassLine] = []
        var lo = 0, hi = p.enters.count
        while lo < hi { let m = (lo + hi) / 2; if p.enters[m] <= t { lo = m + 1 } else { hi = m } }
        let current = lo - 1
        if current >= 0 {
            for i in max(0, current - 2)...current where t < p.lines[i].gone {
                onStage.append(p.lines[i])
            }
        }

        // Song energy from recent word onsets lifts the window light.
        var energy = 0.0
        for l in onStage {
            for w in l.words where w.start <= t && t - w.start < 2.5 {
                let age = t - w.start
                energy += smoothstep(0, 0.06, age) * exp(-age / 0.55)
            }
        }
        if let dyn = env.dynamics { energy = max(energy, dyn.level * 0.9 + dyn.hit * 0.4) }
        energy = min(energy, 1.2)

        var add = ctx
        add.blendMode = .plusLighter
        drawLightAndDust(&add, p: p, t: t, energy: energy, reduce: reduce, lowPower: env.lowPower)

        for line in onStage {
            drawLine(line, p: p, t: t, env: env, ctx: &ctx, add: &add)
        }
    }

    @MainActor
    private static func drawLightAndDust(_ add: inout GraphicsContext, p: Prepared, t: Double, energy: Double,
                                         reduce: Bool, lowPower: Bool) {
        let W = p.width, H = p.height, pal = p.palette
        let c = p.rose, R = p.roseR
        // The rose breathes with the singing.
        let glowR = R * 1.7
        add.fill(Path(ellipseIn: CGRect(x: c.x - glowR, y: c.y - glowR, width: glowR * 2, height: glowR * 2)),
                 with: .radialGradient(Gradient(colors: [pal.gold.mix(pal.white, 0.3).alpha(0.04 + 0.08 * energy).color,
                                                         pal.gold.alpha(0.025 + 0.03 * energy).color, .clear]),
                                       center: c, startRadius: R * 0.2, endRadius: glowR))
        // A soft god-ray from the rose down through the lyrics.
        let sway = reduce ? 0 : sin(t * 0.11) * W * 0.018
        let pulse = reduce ? 0.0 : 0.012 * sin(t * 0.7)
        var ray = Path()
        ray.move(to: CGPoint(x: c.x - R * 0.55, y: c.y + R * 0.35))
        ray.addLine(to: CGPoint(x: c.x + R * 0.55, y: c.y + R * 0.35))
        ray.addLine(to: CGPoint(x: W * 0.5 + sway + W * 0.25, y: H))
        ray.addLine(to: CGPoint(x: W * 0.5 + sway - W * 0.25, y: H))
        ray.closeSubpath()
        add.fill(ray, with: .linearGradient(Gradient(colors: [pal.gold.mix(pal.white, 0.3).alpha(0.075 + pulse + 0.03 * energy).color,
                                                             pal.gold.alpha(0.03 + 0.012 * energy).color, .clear]),
                                            startPoint: CGPoint(x: c.x, y: c.y + R * 0.35), endPoint: CGPoint(x: W * 0.5 + sway, y: H)))
        guard !lowPower else { return }
        // Dust drifting in the beam.
        var dim = Path(), bright = Path()
        let top = c.y + R * 0.6
        for m in p.motes {
            let fall = reduce ? 0 : t * m.speed * 0.04
            var v = (m.v + fall).truncatingRemainder(dividingBy: 1.0)
            if v < 0 { v += 1 }
            let y = top + (H - top) * v
            let spread = R * 0.55 + (W * 0.25 - R * 0.55) * v
            let x = W * 0.5 + sway * v + m.u * spread * 1.7 + (reduce ? 0 : sin(t * m.speed * 2.1 + m.phase) * 14 * p.unit)
            let tw = reduce ? 0.6 : 0.5 + 0.5 * sin(t * (0.9 + m.speed * 3) + m.phase * 2)
            let r = m.size * (0.7 + 0.5 * tw)
            let rect = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
            if m.bright || tw > 0.8 { bright.addEllipse(in: rect) } else { dim.addEllipse(in: rect) }
        }
        add.fill(dim, with: .color(pal.gold.mix(pal.white, 0.5).alpha(0.18 + 0.10 * energy).color))
        add.fill(bright, with: .color(pal.white.alpha(0.42 + 0.15 * energy).color))
    }

    /// Brightness of each letter's glass: dark while it is built, a flare as light floods through,
    /// dim but readable until sung, lit once sung, blazing while being sung.
    private static func letterBrightness(_ L: GlassLine, t: Double, fs: Double, reduce: Bool) -> [Double] {
        var out = [Double](repeating: 0.56, count: L.letters.count)
        let feather = fs * 0.35
        for (i, lt) in L.letters.enumerated() {
            let a = t - lt.ignite
            let on = smoothstep(-0.02, 0.12, a)
            let flare = reduce ? 0 : smoothstep(-0.03, 0.05, a) * (1 - smoothstep(0.06, 0.42, a))
            var b = 0.42 + (0.62 - 0.42) * on + 0.62 * flare
            let w = L.words[lt.word]
            if t >= w.start {
                let prog = clamp01((t - w.start) / max(w.end - w.start, 0.1))
                let edge = w.x0 - feather + (w.x1 - w.x0 + feather * 2) * prog
                let lit = smoothstep(lt.x0 - feather, lt.x0 + feather, edge)
                let active = 1 - smoothstep(w.end, w.end + 0.45, t)
                let shimmer = reduce ? 0 : 0.05 * sin(t * 1.9 - lt.x0 * 0.02)
                b += ((1.0 - 0.62) + 0.14 * active + shimmer) * lit * max(on, 0.3)
            }
            out[i] = b
        }
        return out
    }

    /// Gradient stops across a row: each letter's brightness held flat over the letter.
    private static func rowStops(_ row: GlassRow, _ L: GlassLine, _ bright: [Double]) -> [(Double, Double)] {
        let span = max(row.maxX - row.minX, 1)
        var out: [(Double, Double)] = []
        out.reserveCapacity(row.letters.count * 2)
        var prev = 0.0
        for i in row.letters {
            let lt = L.letters[i]
            let a = max(prev, min(1, (lt.x0 - row.minX) / span + 0.002))
            let z = max(a, min(1, (lt.x1 - row.minX) / span - 0.002))
            out.append((a, bright[i]))
            out.append((z, bright[i]))
            prev = z
        }
        return out
    }

    @MainActor
    private static func fillRow(_ ctx: inout GraphicsContext, jewels: [Path], row: GlassRow, stops: [(Double, Double)],
                                pal: Palette, alpha: Double) {
        let from = CGPoint(x: row.minX, y: row.y), to = CGPoint(x: row.maxX, y: row.y)
        for (j, path) in jewels.enumerated() where !path.isEmpty {
            let gs = stops.map { Gradient.Stop(color: pal.shade(j, $0.1).alpha(alpha).color, location: CGFloat($0.0)) }
            ctx.fill(path, with: .linearGradient(Gradient(stops: gs), startPoint: from, endPoint: to))
        }
    }

    @MainActor
    private static func glaze(_ ctx: inout GraphicsContext, _ path: Path, y: Double, fs: Double, pal: Palette, alpha: Double) {
        ctx.fill(path, with: .linearGradient(Gradient(stops: [
            .init(color: pal.white.alpha(0.13 * alpha).color, location: 0),
            .init(color: pal.white.alpha(0.04 * alpha).color, location: 0.30),
            .init(color: .clear, location: 0.48),
            .init(color: Color.black.opacity(0.14 * alpha), location: 1),
        ]), startPoint: CGPoint(x: 0, y: y - fs * 0.48), endPoint: CGPoint(x: 0, y: y + fs * 0.42)))
    }

    @MainActor
    private static func streak(_ ctx: inout GraphicsContext, _ path: Path, row: GlassRow, fs: Double) {
        guard !row.streaks.isEmpty, !path.isEmpty else { return }
        ctx.fill(path, with: .linearGradient(Gradient(stops: row.streaks),
                                             startPoint: CGPoint(x: row.minX - fs * 0.3, y: row.y - fs * 0.5),
                                             endPoint: CGPoint(x: row.maxX + fs * 0.3, y: row.y + fs * 0.5)))
    }

    @MainActor
    private static func strokeLead(_ ctx: inout GraphicsContext, _ path: Path, fs: Double, pal: Palette, alpha: Double) {
        ctx.stroke(path, with: .color(pal.lead.alpha(alpha).color),
                   style: StrokeStyle(lineWidth: max(0.9, fs * 0.038), lineCap: .round, lineJoin: .round))
        ctx.stroke(path, with: .color(pal.pewter.alpha(0.20 * alpha).color),
                   style: StrokeStyle(lineWidth: max(0.4, fs * 0.008), lineCap: .round, lineJoin: .round))
    }

    @MainActor
    private static func drawLine(_ L: GlassLine, p: Prepared, t: Double, env: StyleEnvironment,
                                 ctx: inout GraphicsContext, add: inout GraphicsContext) {
        let pal = p.palette
        let fs = p.fontSize
        let reduce = env.reduceMotion
        if t >= L.exit {
            drawBreaking(L, p: p, t: t, env: env, ctx: &ctx, add: &add)
            return
        }
        let bright = letterBrightness(L, t: t, fs: fs, reduce: reduce)

        // Light spilling around the word being sung.
        for w in L.words where t >= w.start - 0.05 && t < w.end + 0.5 {
            let active = smoothstep(w.start - 0.05, w.start + 0.08, t) * (1 - smoothstep(w.end, w.end + 0.5, t))
            let rx = (w.x1 - w.x0) * 0.5 + fs * 0.9, ry = fs * 0.95
            let c = CGPoint(x: (w.x0 + w.x1) / 2, y: w.y)
            var halo = add
            halo.translateBy(x: c.x, y: c.y)
            halo.scaleBy(x: rx, y: ry)
            halo.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                      with: .radialGradient(Gradient(colors: [pal.highlight.mix(pal.gold, 0.4).alpha(0.16 * active).color, .clear]),
                                            center: .zero, startRadius: 0, endRadius: 1))
        }

        // Light crossing the freshly built line: a soft shaft behind the glass ...
        for row in L.rows {
            guard let (bx, k) = sweep(row, t: t), k > 0.01 else { continue }
            var shaft = add
            shaft.translateBy(x: bx, y: row.y)
            shaft.scaleBy(x: fs * 1.25, y: fs * 1.05)
            shaft.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                       with: .radialGradient(Gradient(colors: [pal.gold.mix(pal.white, 0.4).alpha(0.30 * k).color, .clear]),
                                             center: .zero, startRadius: 0, endRadius: 1))
        }

        if t >= L.assembled {
            // Settled: one gradient fill per colour per row.
            for row in L.rows {
                let stops = rowStops(row, L, bright)
                fillRow(&ctx, jewels: row.jewels, row: row, stops: stops, pal: pal, alpha: 1)
                glaze(&ctx, row.glyphs, y: row.y, fs: fs, pal: pal, alpha: 1)
                streak(&ctx, row.glyphs, row: row, fs: fs)
                strokeLead(&ctx, row.lead, fs: fs, pal: pal, alpha: 1)
                sweepThrough(row, row.glyphs, t: t, fs: fs, pal: pal, add: &add)
            }
            drawSung(L, p: p, t: t, reduce: reduce, add: &add)
            return
        }

        // Building: gather landed shards per row and colour, flying shards per colour.
        let nJ = pal.jewels.count
        var landed = [[Path]](repeating: [Path](repeating: Path(), count: nJ), count: L.rows.count)
        var landedAll = [Path](repeating: Path(), count: L.rows.count)
        var flying = [Path](repeating: Path(), count: nJ)
        var rim = Path()
        var flash = Path()
        var rowOf = [Int](repeating: 0, count: L.letters.count)
        for (ri, row) in L.rows.enumerated() { for i in row.letters { rowOf[i] = ri } }
        for s in L.shards {
            let lt = L.letters[s.letter]
            let t0 = lt.start + s.delay
            let e = (t - t0) / flight
            if e <= 0 { continue }
            let ri = rowOf[s.letter]
            if e >= 1 || reduce {
                landed[ri][s.jewel].addPath(s.path)
                landedAll[ri].addPath(s.path)
                if !reduce && t - (t0 + flight) < 0.08 { flash.addPath(s.path) }
            } else {
                let tf = flightTransform(s, e)
                flying[s.jewel].addPath(s.path, transform: tf)
                rim.addPath(s.path, transform: tf)
            }
        }
        // Lead traced around each landed letter, with a bright solder point at its tip.
        var leads = [Path](repeating: Path(), count: L.rows.count)
        var sparks = Path()
        for (i, lt) in L.letters.enumerated() {
            let land = lt.start + shardJitter + flight
            let f = (t - land) / leadTrace
            if f <= 0 { continue }
            if f >= 1 || reduce {
                leads[rowOf[i]].addPath(lt.lead)
            } else {
                let part = lt.lead.trimmedPath(from: 0, to: f)
                leads[rowOf[i]].addPath(part)
                if let tip = part.currentPoint {
                    sparks.addPath(star(tip, fs * 0.11))
                }
            }
        }
        let fade = reduce ? smoothstep(L.enter, L.enter + 0.45, t) : 1
        for (ri, row) in L.rows.enumerated() {
            let stops = rowStops(row, L, bright)
            fillRow(&ctx, jewels: landed[ri], row: row, stops: stops, pal: pal, alpha: fade)
            glaze(&ctx, landedAll[ri], y: row.y, fs: fs, pal: pal, alpha: fade)
            streak(&ctx, landedAll[ri], row: row, fs: fs)
            strokeLead(&ctx, leads[ri], fs: fs, pal: pal, alpha: fade)
            sweepThrough(row, landedAll[ri], t: t, fs: fs, pal: pal, add: &add)
        }
        for (j, path) in flying.enumerated() where !path.isEmpty {
            ctx.fill(path, with: .color(pal.shade(j, 0.46).color))
        }
        if !rim.isEmpty {
            ctx.stroke(rim, with: .color(pal.white.alpha(0.60).color), lineWidth: max(0.5, fs * 0.013))
        }
        if !flash.isEmpty {
            add.stroke(flash, with: .color(pal.white.alpha(0.80).color),
                       style: StrokeStyle(lineWidth: max(0.8, fs * 0.022), lineJoin: .round))
        }
        if !sparks.isEmpty {
            add.fill(sparks, with: .color(pal.gold.mix(pal.white, 0.6).color))
        }
        drawSung(L, p: p, t: t, reduce: reduce, add: &add)
    }

    /// Where the ignition light is on a row (x) and how strong it is, while it crosses.
    private static func sweep(_ row: GlassRow, t: Double) -> (Double, Double)? {
        guard t > row.sweep0 - 0.08, t < row.sweep1 + 0.14 else { return nil }
        let f = (t - row.sweep0) / max(row.sweep1 - row.sweep0, 0.01)
        let k = smoothstep(row.sweep0 - 0.08, row.sweep0, t) * (1 - smoothstep(row.sweep1, row.sweep1 + 0.14, t))
        return (row.minX + (row.maxX - row.minX) * f, k)
    }

    /// ... and a bright band of light passing through the glass itself.
    @MainActor
    private static func sweepThrough(_ row: GlassRow, _ glass: Path, t: Double, fs: Double, pal: Palette,
                                     add: inout GraphicsContext) {
        guard let (bx, k) = sweep(row, t: t), k > 0.01, !glass.isEmpty else { return }
        add.fill(glass, with: .linearGradient(Gradient(stops: [
            .init(color: .clear, location: 0),
            .init(color: pal.gold.alpha(0.24 * k).color, location: 0.62),
            .init(color: pal.white.mix(pal.gold, 0.40).alpha(0.62 * k).color, location: 0.86),
            .init(color: .clear, location: 1),
        ]), startPoint: CGPoint(x: bx - fs * 1.5, y: row.y), endPoint: CGPoint(x: bx + fs * 0.35, y: row.y)))
    }

    @inline(__always)
    private static func flightTransform(_ s: Shard, _ e: Double) -> CGAffineTransform {
        let k = Ease.outCubic(e)
        let rem = 1 - k
        let ang = s.swirl * rem
        let ox = (s.fromX * cos(ang) - s.fromY * sin(ang)) * rem
        let oy = (s.fromX * sin(ang) + s.fromY * cos(ang)) * rem
        let rot = s.fromRot * rem
        let pop = Ease.outBack(e, 1.5)
        let sc = s.fromScale + (1 - s.fromScale) * pop
        return CGAffineTransform(translationX: s.pivot.x + ox, y: s.pivot.y + oy)
            .rotated(by: rot)
            .scaledBy(x: sc, y: sc)
            .translatedBy(x: -s.pivot.x, y: -s.pivot.y)
    }

    /// Light passing through the word being sung, and glints on the sung glass.
    @MainActor
    private static func drawSung(_ L: GlassLine, p: Prepared, t: Double, reduce: Bool, add: inout GraphicsContext) {
        let pal = p.palette, fs = p.fontSize
        var stars = Path()
        for w in L.words where t >= w.start - 0.02 {
            let active = 1 - smoothstep(w.end, w.end + 0.40, t)
            if active > 0.01 {
                let prog = clamp01((t - w.start) / max(w.end - w.start, 0.1))
                let c = CGPoint(x: w.x0 + (w.x1 - w.x0) * prog, y: w.y - fs * 0.05)
                add.fill(w.glyphs, with: .radialGradient(
                    Gradient(colors: [pal.white.mix(pal.gold, 0.55).alpha(0.30 * active).color,
                                      pal.gold.alpha(0.10 * active).color, .clear]),
                    center: c, startRadius: 0, endRadius: fs * 1.25))
            }
            guard !reduce, t > w.end, !w.sparkles.isEmpty else { continue }
            // Occasional glints on sung glass.
            let period = 2.4 + w.phase * 1.6
            let local = (t + w.phase * period).truncatingRemainder(dividingBy: period)
            let life = 0.42
            if local < life {
                let cycle = Int((t + w.phase * period) / period)
                let pick = hash3(cycle, Int(w.phase * 1000), w.sparkles.count, p.seed).0
                let at = w.sparkles[min(w.sparkles.count - 1, Int(pick * Double(w.sparkles.count)))]
                let s = fs * 0.20 * sin(.pi * local / life)
                stars.addPath(star(at, s))
            }
        }
        if !stars.isEmpty { add.fill(stars, with: .color(pal.white.color)) }
    }

    private static func star(_ c: CGPoint, _ s: Double) -> Path {
        var p = Path()
        let k = s * 0.16
        p.move(to: CGPoint(x: c.x, y: c.y - s))
        p.addLine(to: CGPoint(x: c.x + k, y: c.y - k))
        p.addLine(to: CGPoint(x: c.x + s, y: c.y))
        p.addLine(to: CGPoint(x: c.x + k, y: c.y + k))
        p.addLine(to: CGPoint(x: c.x, y: c.y + s))
        p.addLine(to: CGPoint(x: c.x - k, y: c.y + k))
        p.addLine(to: CGPoint(x: c.x - s, y: c.y))
        p.addLine(to: CGPoint(x: c.x - k, y: c.y - k))
        p.closeSubpath()
        return p
    }

    /// The exit: cracks race across the line, then the shards break loose and fall, tumbling,
    /// glinting and losing their light as they leave the window.
    @MainActor
    private static func drawBreaking(_ L: GlassLine, p: Prepared, t: Double, env: StyleEnvironment,
                                     ctx: inout GraphicsContext, add: inout GraphicsContext) {
        let pal = p.palette, fs = p.fontSize, unit = p.unit
        let reduce = env.reduceMotion
        let tau = t - L.exit
        let alpha = reduce ? 1 - smoothstep(0.15, 0.75, tau) : 1 - smoothstep(0.40, 1.05, tau)
        guard alpha > 0.003 else { return }
        let flash = smoothstep(0.0, 0.05, tau) * (1 - smoothstep(0.08, 0.36, tau))
        let b = (reduce ? 1.0 - 0.6 * smoothstep(0.0, 0.6, tau) : 1.0 - 0.62 * smoothstep(0.12, 0.62, tau)) + 0.35 * flash

        let nJ = pal.jewels.count
        var batches = [Path](repeating: Path(), count: nJ)
        var lead = Path()
        var glint = Path()
        let g = 3000 * unit
        let H = p.height
        for s in L.shards {
            let ft = tau - 0.06 - s.fallDelay
            var tf = CGAffineTransform.identity
            if reduce || ft <= 0 {
                if !reduce && tau > 0.03 {
                    // Trembling while the crack spreads.
                    let shake = fs * 0.010 * smoothstep(0.03, 0.08, tau)
                    tf = CGAffineTransform(translationX: shake * sin(tau * 95 + s.spin * 7), y: shake * cos(tau * 83 + s.flipRate))
                }
            } else {
                let dx = s.vx * ft
                let dy = s.vy * ft + 0.5 * g * ft * ft
                if s.pivot.y + dy - fs * 0.8 > H { continue }
                let flip = cos(s.flipRate * ft)
                let sx = abs(flip) < 0.10 ? (flip < 0 ? -0.10 : 0.10) : flip
                tf = CGAffineTransform(translationX: s.pivot.x + dx, y: s.pivot.y + dy)
                    .rotated(by: s.spin * ft)
                    .scaledBy(x: sx, y: 1)
                    .translatedBy(x: -s.pivot.x, y: -s.pivot.y)
                if s.glints && ft > 0.08 && abs(flip) > 0.985 { glint.addPath(s.path, transform: tf) }
            }
            batches[s.jewel].addPath(s.path, transform: tf)
            lead.addPath(s.path, transform: tf)
        }
        for (j, path) in batches.enumerated() where !path.isEmpty {
            ctx.fill(path, with: .color(pal.shade(j, b).alpha(alpha).color))
        }
        ctx.stroke(lead, with: .color(pal.lead.alpha(alpha).color),
                   style: StrokeStyle(lineWidth: max(0.8, fs * 0.034), lineJoin: .round))
        if !glint.isEmpty { add.fill(glint, with: .color(pal.white.alpha(0.75 * alpha).color)) }

        // Bright cracks and the burst of light at the point of impact.
        let crackAlpha = 1 - smoothstep(0.12, 0.30, tau)
        if crackAlpha > 0.01 {
            var cracks = Path()
            for c in L.cracks {
                let f = clamp01((tau - c.delay) / c.grow)
                if f <= 0 { continue }
                cracks.addPath(f < 1 ? c.path.trimmedPath(from: 0, to: f) : c.path)
            }
            add.stroke(cracks, with: .color(pal.gold.alpha(0.45 * crackAlpha).color),
                       style: StrokeStyle(lineWidth: max(1.5, fs * 0.07), lineCap: .round, lineJoin: .round))
            add.stroke(cracks, with: .color(pal.white.alpha(0.95 * crackAlpha).color),
                       style: StrokeStyle(lineWidth: max(0.7, fs * 0.020), lineCap: .round, lineJoin: .round))
            let br = fs * (0.8 + 1.4 * smoothstep(0, 0.2, tau))
            add.fill(Path(ellipseIn: CGRect(x: L.impact.x - br, y: L.impact.y - br, width: br * 2, height: br * 2)),
                     with: .radialGradient(Gradient(colors: [pal.white.alpha(0.55 * flash).color,
                                                             pal.gold.alpha(0.18 * flash).color, .clear]),
                                           center: L.impact, startRadius: 0, endRadius: br))
        }
    }
}
