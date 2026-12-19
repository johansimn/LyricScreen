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
        /// Which way its streaks run (0 or 1).
        let group: Int
    }

    struct GlassLetter: Sendable {
        let lead: Path          // outlines of all its shards (the lead came)
        let glyph: Path         // its outline (the heavier border came)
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
        /// Its glass split by streak direction.
        let groups: [Path]
        let lead: Path
        let glyphs: Path
        let minX: Double, maxX: Double, y: Double
        let letters: Range<Int>
        var sweep0: Double = 0, sweep1: Double = 0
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

    /// A speck of dust drifting through the nave; it only shows where a shaft lights it.
    struct Mote: Sendable {
        let u: Double, v: Double
        let phase: Double, speed: Double, size: Double
        let wander: Double
    }

    struct Span: Sendable {
        let from: Double
        let to: Double
    }

    struct Palette: Sendable {
        /// The six glasses (primary, secondary, partner, gold, pale, accent) as they look lit.
        let jewels: [RGBA]
        /// The same glasses as linear transmittance (r, g, b per jewel), for the light model.
        let trans: [Double]
        /// How often each glass is cut into the lyrics.
        let weights: [Double]
        /// The light behind the glass and the stone it falls on, linear.
        let sun: [Double]
        let stone: [Double]
        let gold, white, lead, pewter, highlight: RGBA

        init(_ env: StyleEnvironment) {
            let hi = env.colors.highlight.alpha(1)
            let bg = env.albumBackground
            var js: [RGBA]
            if let bg {
                // Matched to the album: its hue leads, an analogue deepens it, a classic partner
                // (cobalt for warm covers, ruby for cool ones), silver-stain gold, a pale glass tinted
                // by the cover's light and one accent complete the window.
                let album = bg.light.alpha(1).saturated(0.5, value: 1)
                var ha = Self.hue(album)
                let warm = ha < 0.17 || ha > 0.80
                // Glass has its own gamut: greens fire towards emerald, yellows towards amber.
                if ha > 0.17 && ha < 0.47 { ha += (0.37 - ha) * 0.45 }
                if ha > 0.11 && ha <= 0.17 { ha += (0.10 - ha) * 0.5 }
                let primary = RGBA.hsv(ha, 0.88, 0.88)
                let secondary = RGBA.hsv(Self.wrap(ha + 0.06), 0.92, 0.74)
                let partner = warm ? RGBA(0.12, 0.30, 0.95) : RGBA(0.90, 0.10, 0.20)
                let gold = RGBA(1.0, 0.72, 0.18).mix(album, 0.18)
                let pale = RGBA(0.95, 0.93, 0.86).mix(bg.light.alpha(1), 0.32)
                let accent = RGBA.hsv(Self.wrap(ha + 0.36), 0.70, 0.78)
                js = [primary, secondary, partner, gold, pale, accent]
            } else {
                // The classic window: cobalt and ruby, emerald, pot-metal yellow, white and violet,
                // nudged towards the chosen highlight.
                let tint = hi.saturated(0.45, value: 1)
                js = [RGBA(0.12, 0.30, 0.98), RGBA(0.92, 0.10, 0.20), RGBA(0.10, 0.66, 0.38),
                      RGBA(1.0, 0.70, 0.16), RGBA(0.94, 0.92, 0.84), RGBA(0.58, 0.28, 0.90)].map { $0.mix(tint, 0.16) }
            }
            var tr: [Double] = []
            for j in js { tr += [pow(j.r, 2.2), pow(j.g, 2.2), pow(j.b, 2.2)] }
            trans = tr
            weights = [0.30, 0.22, 0.13, 0.16, 0.07, 0.12]
            var sunC = RGBA(1.0, 0.93, 0.80)
            if let bg {
                let l = bg.light.alpha(1)
                let m = max(l.r, l.g, l.b, 0.01)
                sunC = sunC.mix(RGBA(l.r / m, l.g / m, l.b / m), 0.25)
            }
            sun = [sunC.r, sunC.g, sunC.b]
            var stoneC = RGBA(0.62, 0.58, 0.53)
            if let bg {
                let s = bg.surface.alpha(1)
                let m = max(s.r, s.g, s.b, 0.01)
                stoneC = stoneC.mix(RGBA(s.r / m * 0.62, s.g / m * 0.62, s.b / m * 0.62), 0.30)
            }
            stone = [pow(stoneC.r, 2.2), pow(stoneC.g, 2.2), pow(stoneC.b, 2.2)]
            let light = RGBA(1, 0.98, 0.93).mix(env.colors.text.alpha(1), 0.20)
            white = light
            highlight = hi
            gold = RGBA(1.0, 0.82, 0.50).mix(hi, 0.30)
            lead = RGBA(0.028, 0.026, 0.034)
            pewter = RGBA(0.70, 0.70, 0.74)
            var lit: [RGBA] = []
            for j in 0..<6 { lit.append(Self.light(tr, sun, j, 1.0)) }
            jewels = lit
        }

        static func wrap(_ h: Double) -> Double { h - h.rounded(.down) }

        static func hue(_ c: RGBA) -> Double {
            let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b), d = mx - mn
            guard d > 0 else { return 0 }
            var h: Double
            if mx == c.r { h = (c.g - c.b) / d } else if mx == c.g { h = (c.b - c.r) / d + 2 } else { h = (c.r - c.g) / d + 4 }
            h /= 6
            return h < 0 ? h + 1 : h
        }

        /// The film curve of the nave (GlassNave.lut) for one channel.
        @inline(__always) static func film(_ x: Double) -> Double { pow(1 - exp(-max(x, 0) * 1.08), 1 / 2.2) }

        /// Glass j lit from behind with brightness b: transmittance times light, tone-mapped, so a
        /// blazing pane saturates towards white while deep glass keeps its colour.
        @inline(__always) static func light(_ tr: [Double], _ sun: [Double], _ j: Int, _ b: Double) -> RGBA {
            // Cast glass is thick: its colour runs deeper than the jewel's (tr^1.3, as in the nave).
            let k = max(b, 0) * 2.5
            return RGBA(film((pow(tr[j * 3], 1.3) * 0.94 + 0.018) * k * sun[0]),
                        film((pow(tr[j * 3 + 1], 1.3) * 0.94 + 0.018) * k * sun[1]),
                        film((pow(tr[j * 3 + 2], 1.3) * 0.94 + 0.018) * k * sun[2]))
        }

        @inline(__always) func shade(_ j: Int, _ b: Double) -> RGBA { Self.light(trans, sun, j, b) }
    }

    struct Prepared: Sendable {
        let lines: [GlassLine]
        let enters: [Double]
        let busy: [Span]
        let plate: CGImage?
        let shafts: CGImage?
        /// The shafts' radiance (linear, 3 floats per cell) for the dust.
        let field: [Float]
        let fieldW: Int, fieldH: Int
        let fieldScale: Double
        /// Antique-glass texture tiles, one per streak direction.
        let tex: [CGImage]
        let texSize: Double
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
        let seed = Self.songSeed(layout)
        let cx = W * 0.5
        let cy = top + h * (full ? 0.56 : 0.57)

        var cutCache: [String: Cut] = [:]
        let baseline = (layout.ascent - layout.descent) / 2
        let caretFont = Self.caretFont(fontEnv, size: fs)
        var lines: [GlassLine] = []
        lines.reserveCapacity(layout.lines.count)
        let weights = pal.weights

        for (li, line) in layout.lines.enumerated() {
            var rng = SeededRandom(seed, UInt64(li &* 7919 &+ 0x57A1))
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
                // Per letter, per cell: the glass it cuts from the glyph (none, one or a few pieces).
                let cut: Cut
                if let cached = cutCache[w.text] {
                    cut = cached
                } else {
                    cut = Self.cutWord(w.text, shape.letters, font: caretFont, baseline: baseline, fs: fs,
                                       seed: seed, lowPower: env.lowPower)
                    cutCache[w.text] = cut
                }
                var sparkles: [CGPoint] = []
                var wx0 = Double.infinity, wx1 = -Double.infinity
                for (lk, letter) in shape.letters.enumerated() {
                    let lStart = enter + Double(k) * stagger
                    var lead = Path()
                    // Each letter draws from its own stream, so a letter cut into a different number
                    // of cells (font metrics differ a little between platforms) changes only itself.
                    var lrng = SeededRandom(seed, UInt64(li &* 7919 &+ 0x57A1) &+ UInt64(k + 1) &* 0x100000001b3)
                    var perm = Self.weightedOrder(weights, rng: &lrng)
                    if perm.isEmpty { perm = [0] }
                    let box = cut.boxes[lk].offsetBy(dx: o.x, dy: o.y)
                    for (ci, cell) in cut.cells[lk].enumerated() {
                        // Pivot on the cell's part of the letter box, as Flutter does.
                        let bounds = cell.bounds.offsetBy(dx: o.x, dy: o.y)
                        let cb = bounds.intersection(box.insetBy(dx: -1, dy: -1))
                        let pivot = cb.isNull || cb.isEmpty ? CGPoint(x: bounds.midX, y: bounds.midY) : CGPoint(x: cb.midX, y: cb.midY)
                        if ci == 0 {
                            let sb = cb.isNull ? bounds : cb
                            sparkles.append(CGPoint(x: sb.minX + sb.width * 0.3, y: sb.minY + sb.height * 0.3))
                        }
                        let jewel = perm[ci % perm.count]

                        // Fly in from a ring around the word, a little from above, spiralling into place.
                        let outward = atan2(pivot.y - cy + fs * 0.2, (pivot.x - cx) * 0.45)
                        let ang = outward + lrng.range(-1.25, 1.25)
                        let dist = fs * lrng.range(2.0, 4.2)
                        let fromX = cos(ang) * dist
                        let fromY = -abs(sin(ang)) * dist * 0.85 - fs * 0.30

                        // Break outward from the impact and fall.
                        let side = (pivot.x - impact.x) / lineWidth
                        let fallDelay = abs(pivot.x - impact.x) / lineWidth * 0.14 + lrng.range(0, 0.05)
                        let vx = (side * 150 + lrng.range(-55, 55)) * unit
                        let vy = lrng.range(-100, 60) * unit
                        let flipRate = lrng.range(5, 10) * (lrng.unit() < 0.5 ? -1 : 1)
                        let delay = lrng.range(0, Self.shardJitter)
                        let fromRot = lrng.range(-3.0, 3.0), fromScale = lrng.range(0.30, 0.62)
                        let swirl = lrng.range(-1.3, 1.3)
                        let spin = lrng.range(-4.5, 4.5)
                        let glints = lrng.unit() < 0.45
                        let group = lrng.unit() < 0.5 ? 0 : 1
                        for comp in cell.pieces {
                            let path = comp.offsetBy(dx: o.x, dy: o.y)
                            lead.addPath(path)
                            shards.append(Shard(path: path, pivot: pivot, jewel: jewel,
                                                letter: letters.count, delay: delay, fromX: fromX, fromY: fromY,
                                                fromRot: fromRot, fromScale: fromScale, swirl: swirl,
                                                fallDelay: fallDelay, vx: vx, vy: vy, spin: spin, flipRate: flipRate,
                                                glints: glints, group: group))
                        }
                    }
                    wx0 = min(wx0, o.x + letter.x0)
                    wx1 = max(wx1, o.x + letter.x1)
                    letters.append(GlassLetter(lead: lead, glyph: letter.path.offsetBy(dx: o.x, dy: o.y),
                                               x0: o.x + letter.x0, x1: o.x + letter.x1,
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
                var groups = [Path(), Path()]
                var lead = Path()
                var minX = Double.infinity, maxX = -Double.infinity
                for s in shards where s.letter >= r0 && s.letter < r1 {
                    jewels[s.jewel].addPath(s.path)
                    groups[s.group].addPath(s.path)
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
                rows.append(GlassRow(jewels: jewels, groups: groups, lead: lead, glyphs: glyphs,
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

        // The nave, baked once per canvas and palette; dust that glints only in the shafts.
        let baked = GlassNave.bake(GlassNave.Input(width: W, height: H, top: top, unit: unit, lowPower: env.lowPower,
                                                   jewels: pal.trans, sun: pal.sun, stone: pal.stone, textY: cy))
        let tex = Self.textures(lowPower: env.lowPower)
        var motes: [Mote] = []
        var mrng = SeededRandom(seed, 0xD057)
        let moteCount = env.lowPower ? 0 : (env.surface == .preview ? 60 : (full ? 260 : 190))
        for _ in 0..<moteCount {
            motes.append(Mote(u: mrng.unit(), v: mrng.unit(), phase: mrng.range(0, 6.283), speed: mrng.range(0.5, 1.6),
                              size: mrng.range(0.55, 1.7) * max(unit, 0.5), wander: mrng.range(6, 22)))
        }
        return Prepared(lines: lines, enters: lines.map(\.enter), busy: busy,
                        plate: GlassNave.image(baked.plate, baked.plateW, baked.plateH),
                        shafts: GlassNave.image(baked.shaft, baked.fieldW, baked.fieldH),
                        field: baked.field, fieldW: baked.fieldW, fieldH: baked.fieldH, fieldScale: baked.fieldScale,
                        tex: tex.compactMap { $0 }, texSize: fs * 1.15,
                        motes: motes, palette: pal,
                        fontSize: fs, unit: unit, width: W, height: H, seed: seed)
    }

    /// The style's own seed, from the words and their onsets as laid out (the Flutter port computes
    /// the same from the same words), so both platforms cut and colour the same glass.
    static func songSeed(_ layout: EffectLayout) -> UInt64 {
        var h: UInt64 = 0x51A1E5
        for line in layout.lines {
            for w in line.words {
                h = (h ^ fnv(w.text)) &* 0x100000001b3
                h ^= UInt64(bitPattern: Int64((w.start * 1000).rounded()))
            }
        }
        return h
    }

    /// FNV-1a over UTF-16 code units (Dart's `fxStableHash`).
    static func fnv(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        for c in s.utf16 { h = (h ^ UInt64(c)) &* 0x100000001b3 }
        return h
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

    /// Splits a letter's ink box into a few convex cells with straight cuts and intersects each with
    /// the letter's outline: per cell, the pieces of glass it cuts (often one, none outside the ink,
    /// a few where the cell spans separate strokes). Done once per distinct word.
    private static func cut(_ letter: Path, box: CGRect, wanted: Int, fs: Double, lowPower: Bool,
                            rng: inout SeededRandom) -> [Cell] {
        let glyph = letter.cgPath
        var out: [Cell] = []
        for cell in Self.cells(box, wanted: wanted, fs: fs, lowPower: lowPower, rng: &rng) {
            let poly = CGMutablePath()
            poly.addLines(between: cell)
            poly.closeSubpath()
            let piece = glyph.intersection(poly, using: .winding)
            var comps: [Path] = []
            if !piece.isEmpty {
                for comp in piece.componentsSeparated(using: .winding) {
                    let b = comp.boundingBoxOfPath
                    if b.isNull || b.width * b.height < 2 { continue }
                    comps.append(Path(comp))
                }
            }
            out.append(Cell(bounds: polyBounds(cell), pieces: comps))
        }
        return out
    }

    struct Cell: Sendable {
        let bounds: CGRect   // the cut polygon's bounds
        let pieces: [Path]   // the glass it cuts from the glyph
    }

    struct Cut: Sendable {
        let boxes: [CGRect]  // per letter, its estimated ink box
        let cells: [[Cell]]
    }

    /// The word's glass: each letter's ink box is estimated from its caret advances (as Flutter
    /// measures them, so both lay their cuts out on the same box), cut into cells.
    static func cutWord(_ text: String, _ letters: [Letter], font: NSFont, baseline: Double, fs: Double,
                        seed: UInt64, lowPower: Bool) -> Cut {
        var rng = SeededRandom(seed ^ fnv(text), 0xC07)
        let attr = NSAttributedString(string: text, attributes: [.font: font])
        let line = CTLineCreateWithAttributedString(attr)
        var spans: [(String, Double, Double)] = []
        var offset = 0
        var x = 0.0
        for ch in text {
            let end = offset + String(ch).utf16.count
            let x1 = max(x, Double(CTLineGetOffsetForStringIndex(line, end, nil)))
            if !ch.isWhitespace { spans.append((String(ch), x, x1)) }
            x = x1
            offset = end
        }
        var boxes: [CGRect] = []
        var cells: [[Cell]] = []
        for (i, letter) in letters.enumerated() {
            let box = spans.count == letters.count
                ? inkBox(spans[i].0, spans[i].1, spans[i].2, baseline, fs) : letter.path.boundingRect
            boxes.append(box)
            let ch = spans.count == letters.count ? spans[i].0 : ""
            cells.append(cut(letter.path, box: box, wanted: wantedCells(ch, box, fs), fs: fs, lowPower: lowPower, rng: &rng))
        }
        return Cut(boxes: boxes, cells: cells)
    }

    /// How many cells a letter is cut into: its box height times a nominal width for its kind of
    /// character, so the count does not hang on font metrics (glyph_fx.dart measures a little wider).
    static func wantedCells(_ ch: String, _ box: CGRect, _ fs: Double) -> Int {
        let c = ch.utf16.first.map(Int.init) ?? 0
        let em: Double
        if ch.isEmpty {
            em = box.width / max(fs, 1)
        } else if "iljtfrI1!.,:;'|".contains(ch) {
            em = 0.32
        } else if "mwMW".contains(ch) || c > 0x2E80 {
            em = 0.85
        } else if (c >= 0x41 && c <= 0x5A) || (c >= 0x30 && c <= 0x39) {
            em = 0.68
        } else {
            em = 0.52
        }
        return Int((box.height / max(fs, 1) * em / 0.085).rounded())
    }

    /// The font EffectBuilder lays the words out in (black weight), for caret offsets.
    static func caretFont(_ env: StyleEnvironment, size: Double) -> NSFont {
        let fs = CGFloat(size)
        switch env.font {
        case .sfPro:
            return .systemFont(ofSize: fs, weight: .black)
        case .sfRounded:
            let f = NSFont.systemFont(ofSize: fs, weight: .black)
            return f.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: fs) } ?? f
        case .newYork:
            let f = NSFont.systemFont(ofSize: fs, weight: .black)
            return f.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: fs) } ?? f
        default:
            return env.font.nsFont(size: fs, bold: true)
        }
    }

    /// The ink box of `ch` between advance x0...x1 (word-local, y down from the band's middle),
    /// estimated from its character class: glyph_fx.dart `glyphInkBox`, so that both platforms lay
    /// their cuts out on the same box.
    static func inkBox(_ ch: String, _ x0: Double, _ x1: Double, _ baseline: Double, _ fs: Double) -> CGRect {
        let capH = 0.71 * fs, xH = 0.53 * fs, desc = 0.21 * fs
        let c = ch.utf16.first.map(Int.init) ?? 0
        let adv = max(x1 - x0, 0)
        var l = x0 + adv * 0.06, r = x1 - adv * 0.06
        var top: Double, bottom = baseline
        let isUpper = c >= 0x41 && c <= 0x5A, isLower = c >= 0x61 && c <= 0x7A, isDigit = c >= 0x30 && c <= 0x39
        if ch.trimmingCharacters(in: .whitespaces).isEmpty { return CGRect(x: x0, y: baseline, width: 0, height: 0) }
        if isUpper || isDigit {
            top = baseline - capH
            if ch == "Q" { bottom = baseline + desc * 0.45 }
            if ch == "J" { bottom = baseline + desc * 0.15 }
        } else if isLower {
            top = baseline - ("bdfhklt".contains(ch) || "ij".contains(ch) ? capH * 1.02 : xH)
            if "gjpqy".contains(ch) { bottom = baseline + desc }
        } else if ".,".contains(ch) {
            top = baseline - 0.16 * fs
            if ch == "," { bottom = baseline + 0.12 * fs }
            l = x0 + adv * 0.18
            r = x1 - adv * 0.18
        } else if "'\"‘’“”`´".contains(ch) {
            top = baseline - capH
            bottom = baseline - capH * 0.6
        } else if "-–—".contains(ch) {
            top = baseline - 0.34 * fs
            bottom = baseline - 0.22 * fs
        } else if "!?&%#@$()[]{}/\\|".contains(ch) {
            top = baseline - capH
            if "()[]{}|".contains(ch) { bottom = baseline + desc * 0.8 }
        } else if c > 0x2E80 {
            top = baseline - 0.80 * fs
            bottom = baseline + 0.08 * fs
        } else {
            top = baseline - capH
            if (c >= 0x00DF && c <= 0x024F) || (c >= 0x0430 && c <= 0x045F) { top = baseline - capH * 0.92 }
        }
        return CGRect(x: l, y: top, width: max(l, r) - l, height: bottom - top)
    }

    /// Convex cells covering `box` (padded to take in serifs and overshoot): the biggest cell is split
    /// by a diagonal line (never along a stem or a bar, so no slivers there) until there are enough.
    /// Identical numbers in stained_glass_style.dart `_cut`.
    private static func cells(_ box: CGRect, wanted: Int, fs: Double, lowPower: Bool, rng: inout SeededRandom) -> [[CGPoint]] {
        let pad = max(2.0, fs * 0.06)
        guard box.width > 0.5, box.height > 0.5 else {
            return [[CGPoint(x: box.minX - pad, y: box.minY - pad), CGPoint(x: box.maxX + pad, y: box.minY - pad),
                     CGPoint(x: box.maxX + pad, y: box.maxY + pad), CGPoint(x: box.minX - pad, y: box.maxY + pad)]]
        }
        let target = lowPower ? min(3, max(2, wanted)) : max(2, min(5, wanted))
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
            let slant = rng.range(-1, 1)
            let a = (cb.height > cb.width ? 0.0 : Double.pi / 2) + (slant < 0 ? -1 : 1) * (0.38 + 0.42 * abs(slant))
            let n = CGPoint(x: -sin(a), y: cos(a))
            let (l, r) = split(cell, p0, n)
            guard l.count >= 3, r.count >= 3, polyArea(l) > best * 0.18, polyArea(r) > best * 0.18 else { continue }
            cells[idx] = l
            cells.append(r)
        }
        return cells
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

    // MARK: - Antique glass texture

    /// Tileable antique-glass texture (identical bytes in the Flutter port, stained_glass_nave.dart),
    /// premultiplied: black where the glass is thicker (long streaks and mottling), white where thin
    /// streaks and the rims of seed bubbles let more light through. `vertical` turns the streaks a
    /// quarter turn.
    static func textureBytes(_ n: Int, vertical: Bool) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: n * n * 4)
        func pnoise(_ x: Double, _ y: Double, _ px: Int, _ py: Int, _ salt: Int) -> Double {
            let fx = x.rounded(.down), fy = y.rounded(.down)
            let ix = Int(fx), iy = Int(fy)
            let u = x - fx, v = y - fy
            let su = u * u * (3 - 2 * u), sv = v * v * (3 - 2 * v)
            func h(_ a: Int, _ b: Int) -> Double { GlassNave.hash(((a % px) + px) % px, ((b % py) + py) % py, salt) }
            let a = h(ix, iy), b = h(ix + 1, iy), c = h(ix, iy + 1), d = h(ix + 1, iy + 1)
            return a + (b - a) * su + (c - a) * sv + (a - b - c + d) * su * sv
        }
        let cell = 9.0
        let cols = max(Int((Double(n) / cell).rounded(.down)), 1)
        for j in 0..<n {
            for i in 0..<n {
                let a = Double(vertical ? j : i) / Double(n), b = Double(vertical ? i : j) / Double(n)
                let streak = pnoise(a * 3, b * 22, 3, 22, 71)
                let mottle = pnoise(a * 5, b * 5, 5, 5, 73)
                let fine = pnoise(a * 13, b * 13, 13, 13, 75)
                let t = 0.55 * streak + 0.30 * mottle + 0.15 * fine
                let dark = max(0, min(0.24, (t - 0.46) * 0.8))
                var l = max(0, min(0.20, (0.40 - t) * 0.75))
                // Seed bubbles: a bright rim, a darker heart.
                let gx = (Double(i) / cell).rounded(.down), gy = (Double(j) / cell).rounded(.down)
                let hb = GlassNave.hash(Int(gx) % cols, Int(gy) % cols, 77)
                if hb < 0.22 {
                    let bx = (gx + 0.3 + 0.4 * GlassNave.hash(Int(gx), Int(gy), 78)) * cell
                    let by = (gy + 0.3 + 0.4 * GlassNave.hash(Int(gx), Int(gy), 79)) * cell
                    let r = 0.9 + 2.2 * hb / 0.22
                    let dx = Double(i) + 0.5 - bx, dy = Double(j) + 0.5 - by
                    let d = (dx * dx + dy * dy).squareRoot()
                    if d < r + 0.8 { l += 0.55 * (1 - GlassNave.smooth(0, 0.9, abs(d - r * 0.8))) }
                }
                // Black at `dark` under white at `lite`, as one premultiplied pixel.
                let lite = max(0, min(1, l * 0.85))
                let alpha = 1 - (1 - dark) * (1 - lite)
                let o = (j * n + i) * 4
                let v = UInt8(lite * 255)
                out[o] = v; out[o + 1] = v; out[o + 2] = v
                out[o + 3] = UInt8(alpha * 255)
            }
        }
        return out
    }

    static func textures(lowPower: Bool) -> [CGImage?] {
        let n = lowPower ? 64 : 128
        return [false, true].map { GlassNave.alphaImage(textureBytes(n, vertical: $0), n, n) }
    }

    // MARK: - View & demand

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas { ctx, _ in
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
        // Dust, drifting clouds and the shafts breathing between words.
        return .animating(fps: env.lowPower ? 20 : 30)
    }

    // MARK: - Frame

    /// How strongly the sun shines through at t (0...1): clouds drift across it now and then.
    static func sunlight(_ t: Double, reduce: Bool) -> Double {
        guard !reduce else { return 0.55 }
        let a = sin(t * 0.23 + 0.7) * cos(t * 0.071 + 0.3)
        let b = sin(t * 0.137 + 2.1)
        return 0.5 + 0.35 * a + 0.15 * b
    }

    /// The shafts' radiance at a point (bilinear), for the dust.
    static func field(_ p: Prepared, _ x: Double, _ y: Double) -> (Double, Double, Double) {
        guard p.fieldW > 1, p.fieldH > 1 else { return (0, 0, 0) }
        return p.field.withUnsafeBufferPointer { b in
            GlassNave.bilinear(b.baseAddress!, p.fieldW, p.fieldH, x * p.fieldScale, y * p.fieldScale)
        }
    }

    @MainActor
    private static func draw(_ ctx: inout GraphicsContext, p: Prepared, t: Double, env: StyleEnvironment) {
        let W = p.width, H = p.height
        let reduce = env.reduceMotion
        let full = CGRect(x: 0, y: 0, width: W, height: H)

        if let plate = p.plate {
            ctx.draw(Image(decorative: plate, scale: 1).interpolation(.high), in: full)
        } else {
            ctx.fill(Path(full), with: .color(RGBA(0.02, 0.018, 0.024).color))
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

        // Song energy from recent word onsets lifts the light a little (not with Reduce Motion,
        // whose frames sleep between words).
        var energy = 0.0
        if !reduce {
            for l in onStage {
                for w in l.words where w.start <= t && t - w.start < 2.5 {
                    let age = t - w.start
                    energy += smoothstep(0, 0.06, age) * exp(-age / 0.55)
                }
            }
            if let dyn = env.dynamics { energy = max(energy, dyn.level * 0.9 + dyn.hit * 0.4) }
            energy = min(energy, 1.2)
        }

        var add = ctx
        add.blendMode = .plusLighter
        // The air only moves while the stage is awake (demand sleeps before and after the song).
        let ta = min(max(t, (p.lines.first?.enter ?? 0) - 0.05), (p.lines.last?.gone ?? 0) + 0.1)
        let light = sunlight(ta, reduce: reduce)
        if let shafts = p.shafts {
            var s = add
            s.opacity = min(1, 0.70 + 0.30 * light + 0.10 * min(energy, 1))
            s.draw(Image(decorative: shafts, scale: 1).interpolation(.high), in: full)
        }
        if !env.lowPower { drawDust(&add, p: p, t: ta, light: 0.6 + 0.4 * light, reduce: reduce) }

        for line in onStage {
            drawLine(line, p: p, t: t, env: env, ctx: &ctx, add: &add)
        }
    }

    /// Dust rising slowly through the nave, invisible in the dark, glinting in the colour of the
    /// shaft it drifts through as it tumbles.
    @MainActor
    private static func drawDust(_ add: inout GraphicsContext, p: Prepared, t: Double, light: Double, reduce: Bool) {
        let W = p.width, H = p.height, u = p.unit
        for m in p.motes {
            let rise = reduce ? 0 : t * m.speed * 3.2 * u
            var y = m.v * H - rise
            y -= (y / H).rounded(.down) * H
            let drift = reduce ? 0 : sin(t * 0.21 * m.speed + m.phase) * m.wander * u + sin(t * 0.53 + m.phase * 3) * 2.5 * u
            let x = m.u * W + drift
            let (fr, fg, fb) = field(p, x, y)
            let lum = 0.2126 * fr + 0.7152 * fg + 0.0722 * fb
            guard lum > 0.003 else { continue }
            let tw = reduce ? 0.55 : pow(0.5 + 0.5 * sin(t * (1.3 + m.speed * 2.2) + m.phase * 2), 3)
            let b = min(1, lum * 16) * (0.18 + 0.82 * tw) * light
            guard b > 0.025 else { continue }
            let mx = max(fr, fg, fb, 1e-5)
            let c = RGBA(fr / mx, fg / mx, fb / mx).mix(RGBA(1, 1, 1), 0.5)
            let r = m.size * (0.75 + 0.45 * tw)
            add.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(c.alpha(b).color))
        }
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

    /// Antique glass over panes: thicker streaks darken it, thin streaks and the rims of seed
    /// bubbles let more light through. Each group of pieces has its streaks turned its own way.
    @MainActor
    private static func texture(_ ctx: inout GraphicsContext, groups: [Path], p: Prepared, alpha: Double) {
        guard p.tex.count == 2 else { return }
        let n = Double(p.tex[0].width)
        let scale = p.texSize / n
        let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
        for (g, path) in groups.enumerated() where !path.isEmpty {
            let origin = CGPoint(x: g == 0 ? 0 : p.texSize * 0.37, y: g == 0 ? 0 : p.texSize * 0.61)
            var c = ctx
            c.opacity = alpha
            c.fill(path, with: .tiledImage(Image(decorative: p.tex[g], scale: 1), origin: origin, sourceRect: unit, scale: scale))
        }
    }

    /// The glass darkens towards its cames; heavy cames border each letter, lighter ones run between
    /// its pieces, and a dull sheen catches along their upper side.
    @MainActor
    private static func leadGlass(_ ctx: inout GraphicsContext, glass: Path, cuts: Path, outline: Path, fs: Double,
                                  pal: Palette, alpha: Double) {
        let lw = max(0.9, fs * 0.030)
        let round = { (w: Double) in StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round) }
        var edge = ctx
        edge.clip(to: glass)
        edge.stroke(cuts, with: .color(Color.black.opacity(0.10 * alpha)), style: round(lw * 2.6))
        ctx.stroke(outline, with: .color(pal.lead.alpha(alpha).color), style: round(max(1.1, fs * 0.044)))
        ctx.stroke(cuts, with: .color(pal.lead.alpha(alpha).color), style: round(lw))
        var sheen = ctx
        sheen.translateBy(x: -fs * 0.004, y: -fs * 0.007)
        sheen.stroke(cuts, with: .color(pal.pewter.alpha(0.15 * alpha).color), style: round(max(0.4, fs * 0.008)))
        sheen.translateBy(x: -fs * 0.003, y: -fs * 0.006)
        sheen.stroke(outline, with: .color(pal.pewter.alpha(0.12 * alpha).color), style: round(max(0.4, fs * 0.009)))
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

        // Halation: light spilling around the word being sung, and a faint one around lit glass.
        for w in L.words where t >= w.start - 0.05 {
            let active = smoothstep(w.start - 0.05, w.start + 0.08, t) * (1 - smoothstep(w.end, w.end + 0.5, t))
            let lit = smoothstep(w.start, w.end + 0.3, t)
            let a = 0.16 * active + 0.05 * lit
            guard a > 0.002 else { continue }
            let rx = (w.x1 - w.x0) * 0.5 + fs * 0.9, ry = fs * 0.95
            let c = CGPoint(x: (w.x0 + w.x1) / 2, y: w.y)
            var halo = add
            halo.translateBy(x: c.x, y: c.y)
            halo.scaleBy(x: rx, y: ry)
            halo.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                      with: .radialGradient(Gradient(colors: [pal.highlight.mix(pal.gold, 0.4).alpha(a).color, .clear]),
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
                texture(&ctx, groups: row.groups, p: p, alpha: 1)
                leadGlass(&ctx, glass: row.glyphs, cuts: row.lead, outline: row.glyphs, fs: fs, pal: pal, alpha: 1)
                sweepThrough(row, row.glyphs, t: t, fs: fs, pal: pal, add: &add)
            }
            drawSung(L, p: p, t: t, reduce: reduce, add: &add)
            return
        }

        // Building: gather landed shards per row and colour, flying shards per colour.
        let nJ = pal.jewels.count
        var landed = [[Path]](repeating: [Path](repeating: Path(), count: nJ), count: L.rows.count)
        var landedAll = [Path](repeating: Path(), count: L.rows.count)
        var landedGroups = [[Path]](repeating: [Path(), Path()], count: L.rows.count)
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
                landedGroups[ri][s.group].addPath(s.path)
                if !reduce && t - (t0 + flight) < 0.08 { flash.addPath(s.path) }
            } else {
                let tf = flightTransform(s, e)
                flying[s.jewel].addPath(s.path, transform: tf)
                rim.addPath(s.path, transform: tf)
            }
        }
        // Lead traced around each landed letter, with a bright solder point at its tip.
        var leads = [Path](repeating: Path(), count: L.rows.count)
        var outlines = [Path](repeating: Path(), count: L.rows.count)
        var sparks = Path()
        for (i, lt) in L.letters.enumerated() {
            let land = lt.start + shardJitter + flight
            let f = (t - land) / leadTrace
            if f <= 0 { continue }
            if f >= 1 || reduce {
                leads[rowOf[i]].addPath(lt.lead)
                outlines[rowOf[i]].addPath(lt.glyph)
            } else {
                let part = lt.lead.trimmedPath(from: 0, to: f)
                leads[rowOf[i]].addPath(part)
                outlines[rowOf[i]].addPath(lt.glyph.trimmedPath(from: 0, to: f))
                if let tip = part.currentPoint {
                    sparks.addPath(star(tip, fs * 0.11))
                }
            }
        }
        let fade = reduce ? smoothstep(L.enter, L.enter + 0.45, t) : 1
        for (ri, row) in L.rows.enumerated() {
            let stops = rowStops(row, L, bright)
            fillRow(&ctx, jewels: landed[ri], row: row, stops: stops, pal: pal, alpha: fade)
            texture(&ctx, groups: landedGroups[ri], p: p, alpha: fade)
            leadGlass(&ctx, glass: landedAll[ri], cuts: leads[ri], outline: outlines[ri], fs: fs, pal: pal, alpha: fade)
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
