import SwiftUI
import AppKit

/// Snakes (registered as the Cables style): a deep pit of snakes writhes across the frame.
/// Every word is then assembled by a knot of snakes that slither out of the pit, coil and
/// straighten into the strokes of a crisp architectural 5x7 letter grid. Each letter stroke is
/// a living snake with a tapered tail, banded scales, a rounded head with eyes and a flicking
/// forked tongue. Words lock with a small spark; the finished line stays lit and faintly alive
/// until the next line lets its snakes unwind back into the pit.
///
/// The painting is a pure function of song time. Layouts, glyph strokes, lairs of tangled
/// control points and snake colour slots are all built once in `prepare`.
struct CablesStyle: LyricStyle {
    struct Run: Sendable {
        let a: CGPoint
        let b: CGPoint
        let tangleA: CGPoint
        let tangleB: CGPoint
        let tangleC1: CGPoint
        let tangleC2: CGPoint
        let delay: Double
        let width: Double
        let wobble: Double
        let seed: Double
        let endpoint: Bool
        let colorSlot: Int
    }

    struct SnakeWord: Sendable {
        let text: String
        let start: Double
        let end: Double
        let center: CGPoint
        let origin: CGPoint
        let width: Double
        let height: Double
        let cell: Double
        let runs: [Run]
        let activeGlow: CGPoint
    }

    struct SnakeLine: Sendable {
        let enter: Double
        let exit: Double
        let center: CGPoint
        let words: [SnakeWord]
    }

    struct PitSnake: Sendable {
        let p0: CGPoint
        let c1: CGPoint
        let c2: CGPoint
        let p3: CGPoint
        let width: Double
        let phase: Double
        let speed: Double
        let colorSlot: Int
        let front: Bool
        // Precomputed in prepare so no per-frame divisions or allocations are needed.
        let waves: Double
        let waveSpeed: Double
    }

    struct Prepared: Sendable {
        let lines: [SnakeLine]
        let pitSnakes: [PitSnake]
        let unit: Double
        let fontSize: Double
        let canvas: CGSize
    }

    static let enterLead = 0.55
    static let assemblyTime = 0.54
    static let stagger = 0.024
    static let exitTime = 0.62

    // MARK: Glyph map (5 x 7 cells)

    private static let glyphs: [Character: [String]] = [
        "A": ["01110", "10001", "10001", "11111", "10001", "10001", "10001"],
        "B": ["11110", "10001", "10001", "11110", "10001", "10001", "11110"],
        "C": ["01111", "10000", "10000", "10000", "10000", "10000", "01111"],
        "D": ["11110", "10001", "10001", "10001", "10001", "10001", "11110"],
        "E": ["11111", "10000", "10000", "11110", "10000", "10000", "11111"],
        "F": ["11111", "10000", "10000", "11110", "10000", "10000", "10000"],
        "G": ["01111", "10000", "10000", "10000", "10011", "10001", "01111"],
        "H": ["10001", "10001", "10001", "11111", "10001", "10001", "10001"],
        "I": ["11111", "00100", "00100", "00100", "00100", "00100", "11111"],
        "J": ["00111", "00010", "00010", "00010", "00010", "10010", "01100"],
        "K": ["10001", "10010", "10100", "11000", "10100", "10010", "10001"],
        "L": ["10000", "10000", "10000", "10000", "10000", "10000", "11111"],
        "M": ["10001", "11011", "10101", "10101", "10001", "10001", "10001"],
        "N": ["10001", "11001", "10101", "10011", "10001", "10001", "10001"],
        "O": ["01110", "10001", "10001", "10001", "10001", "10001", "01110"],
        "P": ["11110", "10001", "10001", "11110", "10000", "10000", "10000"],
        "Q": ["01110", "10001", "10001", "10001", "10101", "10010", "01101"],
        "R": ["11110", "10001", "10001", "11110", "10100", "10010", "10001"],
        "S": ["01111", "10000", "10000", "01110", "00001", "00001", "11110"],
        "T": ["11111", "00100", "00100", "00100", "00100", "00100", "00100"],
        "U": ["10001", "10001", "10001", "10001", "10001", "10001", "01110"],
        "V": ["10001", "10001", "10001", "10001", "10001", "01010", "00100"],
        "W": ["10001", "10001", "10001", "10101", "10101", "11011", "10001"],
        "X": ["10001", "10001", "01010", "00100", "01010", "10001", "10001"],
        "Y": ["10001", "10001", "01010", "00100", "00100", "00100", "00100"],
        "Z": ["11111", "00001", "00010", "00100", "01000", "10000", "11111"],
        "0": ["01110", "10001", "10011", "10101", "11001", "10001", "01110"],
        "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
        "2": ["01110", "10001", "00001", "00010", "00100", "01000", "11111"],
        "3": ["11110", "00001", "00001", "01110", "00001", "00001", "11110"],
        "4": ["00010", "00110", "01010", "10010", "11111", "00010", "00010"],
        "5": ["11111", "10000", "11110", "00001", "00001", "10001", "01110"],
        "6": ["00110", "01000", "10000", "11110", "10001", "10001", "01110"],
        "7": ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
        "8": ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
        "9": ["01110", "10001", "10001", "01111", "00001", "00010", "01100"],
        "-": ["00000", "00000", "00000", "11111", "00000", "00000", "00000"],
        "'": ["00100", "00100", "00000", "00000", "00000", "00000", "00000"],
        "!": ["00100", "00100", "00100", "00100", "00100", "00000", "00100"],
        "?": ["01110", "10001", "00001", "00110", "00100", "00000", "00100"],
        ".": ["00000", "00000", "00000", "00000", "00000", "00110", "00110"],
        ",": ["00000", "00000", "00000", "00000", "00110", "00110", "00100"],
        ":": ["00000", "00110", "00110", "00000", "00110", "00110", "00000"],
        "/": ["00001", "00001", "00010", "00100", "01000", "10000", "10000"],
        "&": ["01100", "10010", "10100", "01000", "10101", "10010", "01101"],
    ]

    private static let fallbackGlyph = ["11111", "10001", "10001", "10001", "10001", "10001", "11111"]

    static func glyph(for ch: Character) -> [String] {
        glyphs[ch] ?? fallbackGlyph
    }

    private static func glyphs(for word: String) -> [Character] {
        let upper = word.uppercased()
        let chars = Array(upper).filter { $0 != " " && $0 != "\t" }
        return chars.isEmpty ? ["?"] : chars
    }

    private static func columns(for word: String) -> Int {
        let n = glyphs(for: word).count
        return max(1, n * 5 + max(0, n - 1))
    }

    private static func wordCell(_ word: String, cell: Double) -> Double {
        Double(columns(for: word)) * cell
    }

    // MARK: Prepare

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let unit = max(min(W / 1512, H / 560, Double(env.maxContentScale)), 0.16)
        let fontSize = max(8, (34 * unit * Double(env.sizeScale)).rounded())
        let safeTop = Double(env.topInset) + 18
        let safeH = max(120, H - safeTop - 20)
        let contentW = W * (env.surface == .fullScreen ? 0.84 : 0.86)

        var snakeLines: [SnakeLine] = []
        for (li, line) in tl.lines.enumerated() {
            let words = line.words.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            guard !words.isEmpty else { continue }
            let nextStart = li + 1 < tl.lines.count ? tl.lines[li + 1].start : Double.infinity
            let enter = line.start - Self.enterLead
            let lastEnd = words.last?.end ?? line.start
            let naturalExit = max(line.end, lastEnd + 0.55)
            let exit = nextStart.isFinite ? min(nextStart - Self.enterLead, naturalExit) : naturalExit
            let safeExit = max(exit, line.start + 0.2)

            // Choose a cell size that keeps the block letters large, then wrap into up to
            // three rows when a line is long. Long words scale down instead of clipping.
            let desired = max(6.5, min(W / 42, H / 30) * Double(env.sizeScale))
            var cell = desired
            var rows: [[LyricWord]] = []
            var rowWidths: [Double] = []
            for _ in 0..<7 {
                rows = []; rowWidths = []
                var current: [LyricWord] = []
                var currentWidth = 0.0
                let gap = cell * 3.2
                for w in words {
                    let ww = Self.wordCell(w.text, cell: cell)
                    let add = current.isEmpty ? ww : gap + ww
                    if !current.isEmpty && currentWidth + add > contentW {
                        rows.append(current); rowWidths.append(currentWidth)
                        current = [w]; currentWidth = ww
                    } else {
                        current.append(w); currentWidth += add
                    }
                }
                if !current.isEmpty { rows.append(current); rowWidths.append(currentWidth) }
                let totalH = Double(rows.count) * 7 * cell + Double(max(0, rows.count - 1)) * cell * 1.8
                if rows.count <= 3 && totalH <= safeH * 0.76 { break }
                cell *= 0.88
            }
            let totalH = Double(rows.count) * 7 * cell + Double(max(0, rows.count - 1)) * cell * 1.8
            let lineCY = safeTop + max(safeH * 0.12, (safeH - totalH) * 0.46)
            let gap = cell * 3.2
            var builtWords: [SnakeWord] = []
            var wordCounter = 0
            for (ri, row) in rows.enumerated() {
                let rowW = rowWidths[ri]
                var x = (W - rowW) / 2
                let y = lineCY + Double(ri) * (7 * cell + cell * 1.8)
                for w in row {
                    let chars = Self.glyphs(for: w.text)
                    let cols = Double(chars.count * 5 + max(0, chars.count - 1))
                    let ww = cols * cell
                    let height = 7 * cell
                    let center = CGPoint(x: x + ww / 2, y: y + height / 2)
                    var runs: [Run] = []
                    var seed = SeededRandom(env.seed, UInt64(li * 97 + wordCounter * 13 + 7))
                    var colCursor = 0
                    var runIndex = 0
                    for ch in chars {
                        let rowsOfGlyph = Self.glyph(for: ch)
                        let rowChars = rowsOfGlyph.map { Array($0) }
                        let gx = x + Double(colCursor) * cell
                        let gy = y
                        // Horizontal runs: one snake for each unbroken run of lit cells.
                        for r in 0..<7 {
                            let rowString = rowChars[r]
                            var c = 0
                            while c < 5 {
                                if rowString[c] == "1" {
                                    let c0 = c
                                    while c < 5 && rowString[c] == "1" { c += 1 }
                                    let c1 = c - 1
                                    let a = CGPoint(x: gx + Double(c0) * cell, y: gy + (Double(r) + 0.5) * cell)
                                    let b = CGPoint(x: gx + Double(c1 + 1) * cell, y: a.y)
                                    runs.append(self.makeRun(a: a, b: b, rng: &seed, cell: cell, wordCenter: center,
                                                        wordStart: w.start, runIndex: runIndex, W: W, H: H, unit: unit))
                                    runIndex += 1
                                } else { c += 1 }
                            }
                        }
                        // Vertical runs make the uprights of the letters.
                        for c in 0..<5 {
                            var r = 0
                            while r < 7 {
                                if rowChars[r][c] == "1" {
                                    let r0 = r
                                    while r < 7 && rowChars[r][c] == "1" { r += 1 }
                                    let r1 = r - 1
                                    let a = CGPoint(x: gx + (Double(c) + 0.5) * cell, y: gy + Double(r0) * cell)
                                    let b = CGPoint(x: a.x, y: gy + Double(r1 + 1) * cell)
                                    runs.append(self.makeRun(a: a, b: b, rng: &seed, cell: cell, wordCenter: center,
                                                        wordStart: w.start, runIndex: runIndex, W: W, H: H, unit: unit))
                                    runIndex += 1
                                } else { r += 1 }
                            }
                        }
                        colCursor += 5 + 1
                    }
                    builtWords.append(SnakeWord(text: w.text.trimmingCharacters(in: .whitespacesAndNewlines),
                                                start: w.start, end: w.end, center: center,
                                                origin: CGPoint(x: x, y: y), width: ww, height: height,
                                                cell: cell, runs: runs, activeGlow: center))
                    x += ww + gap
                    wordCounter += 1
                }
            }
            snakeLines.append(SnakeLine(enter: enter, exit: safeExit,
                                        center: CGPoint(x: W / 2, y: lineCY + totalH / 2), words: builtWords))
        }

        // The snake pit: a huge heap of serpents crossing, looping and sliding over one another
        // in layers. Some run horizontally, some plunge diagonally or vertically, and every one
        // slithers on its own clock. A few sit in the foreground along the top and bottom edges;
        // the rest stay behind the letters and are kept translucent so the letter snakes read first.
        var pit: [PitSnake] = []
        var rng = SeededRandom(env.seed, 0xCAB1E5)
        let calm = env.reduceMotion
        // A hella dense living pit: nearly double the previous count in every tier. The extra
        // snakes use precomputed wave timing and cheap strokes for thin background bodies, so
        // the full-screen tangle stays smooth at 120 fps.
        let count = calm ? 96 : (env.lowPower ? 240 : (env.surface == .preview ? 360 : 560))
        for i in 0..<count {
            let front = !calm && i % 6 == 2
            var p0: CGPoint, p3: CGPoint, c1: CGPoint, c2: CGPoint
            if front {
                // Foreground snakes hug the top and bottom edges. Some bring their heads right
                // into the frame so the eyes and flicking tongues stay visible.
                let topEdge = ((i / 6) % 2) == 0
                let baseY = H * (topEdge ? rng.range(-0.05, 0.13) : rng.range(0.87, 1.05))
                let endIn = rng.unit() < 0.55
                p0 = CGPoint(x: -W * 0.08, y: baseY + rng.range(-0.07, 0.07) * H)
                let endX = W * (endIn ? rng.range(0.26, 0.84) : 1.08)
                p3 = CGPoint(x: endX, y: baseY + rng.range(-0.07, 0.07) * H)
                let sag = topEdge ? H * rng.range(0.02, 0.12) : -H * rng.range(0.02, 0.12)
                c1 = CGPoint(x: W * rng.range(0.12, 0.34), y: baseY + sag + rng.range(-0.05, 0.05) * H)
                c2 = CGPoint(x: endIn ? min(endX - W * 0.10, W * rng.range(0.30, 0.62)) : W * rng.range(0.58, 0.84),
                             y: baseY + sag + rng.range(-0.05, 0.05) * H)
            } else {
                let style = rng.unit()
                if style < 0.58 {
                    // Long horizontal snakes winding across the whole frame; some keep their head
                    // inside the view so the pit reads as living snakes, not abstract cables.
                    let y0 = H * rng.range(0.02, 0.98), y1 = H * rng.range(0.02, 0.98)
                    let endIn = rng.unit() < 0.36
                    p0 = CGPoint(x: -W * rng.range(0.04, 0.14), y: y0)
                    let endX = W * (endIn ? rng.range(0.50, 0.97) : rng.range(1.04, 1.14))
                    p3 = CGPoint(x: endX, y: y1)
                    let swing = H * rng.range(0.12, 0.38)
                    c1 = CGPoint(x: W * rng.range(0.14, 0.36), y: (y0 * 0.4 + y1 * 0.2) + rng.range(-swing, swing))
                    c2 = CGPoint(x: endIn ? endX - W * rng.range(0.18, 0.36) : W * rng.range(0.58, 0.84),
                                 y: (y1 * 0.4 + y0 * 0.2) + rng.range(-swing, swing))
                } else if style < 0.86 {
                    // Diagonal runs that knot the pit into crossing braids.
                    let up = rng.unit() < 0.5
                    let endIn = rng.unit() < 0.34
                    let y0 = H * (up ? rng.range(0.55, 1.06) : rng.range(-0.06, 0.45))
                    let y1 = H * (up ? rng.range(-0.06, 0.45) : rng.range(0.55, 1.06))
                    p0 = CGPoint(x: -W * rng.range(0.04, 0.12), y: y0)
                    let endX = W * (endIn ? rng.range(0.52, 0.97) : rng.range(1.04, 1.12))
                    p3 = CGPoint(x: endX, y: y1)
                    c1 = CGPoint(x: W * rng.range(0.22, 0.44), y: y0 + (y1 - y0) * rng.range(0.02, 0.42) + rng.range(-0.14, 0.14) * H)
                    c2 = CGPoint(x: endIn ? endX - W * rng.range(0.18, 0.36) : W * rng.range(0.56, 0.78),
                                 y: y0 + (y1 - y0) * rng.range(0.58, 0.98) + rng.range(-0.14, 0.14) * H)
                } else {
                    // Near-vertical drops threaded through the heap.
                    let endIn = rng.unit() < 0.34
                    let x0 = W * rng.range(0.02, 0.98), x1 = W * rng.range(0.02, 0.98)
                    p0 = CGPoint(x: x0, y: -H * rng.range(0.06, 0.16))
                    let endY = endIn ? H * rng.range(0.54, 0.97) : H * rng.range(1.06, 1.16)
                    p3 = CGPoint(x: x1, y: endY)
                    let swing = W * rng.range(0.05, 0.20)
                    c1 = CGPoint(x: x0 + rng.range(-swing, swing), y: H * rng.range(0.08, 0.34))
                    c2 = CGPoint(x: x1 + rng.range(-swing, swing),
                                 y: endIn ? endY - H * rng.range(0.18, 0.34) : H * rng.range(0.52, 0.8))
                }
            }
            let width = max(1.25, (front ? rng.range(4.0, 8.8) : rng.range(1.4, 5.0)) * max(unit, 0.55))
            let length = hypot(p3.x - p0.x, p3.y - p0.y) * 1.12
            let waves = min(13.0, max(2.6, length / (155 * max(unit, 0.55))))
            let speed = rng.range(0.09, 0.32)
            pit.append(PitSnake(p0: p0, c1: c1, c2: c2, p3: p3, width: width,
                                  phase: rng.range(0, 6.28), speed: speed,
                                  colorSlot: Int(rng.next() % 7), front: front,
                                  waves: waves, waveSpeed: 2.2 + speed * 17.0))
        }

        return Prepared(lines: snakeLines, pitSnakes: pit, unit: unit, fontSize: fontSize, canvas: env.canvas)
    }

    private func makeRun(a: CGPoint, b: CGPoint, rng: inout SeededRandom, cell: Double,
                         wordCenter: CGPoint, wordStart: Double, runIndex: Int,
                         W: Double, H: Double, unit: Double) -> Run {
        let spreadX = W * (0.10 + 0.10 * rng.unit())
        let spreadY = H * (0.08 + 0.08 * rng.unit())
        let tA = CGPoint(x: wordCenter.x + rng.range(-spreadX, spreadX),
                         y: wordCenter.y + rng.range(-spreadY, spreadY))
        let tB = CGPoint(x: wordCenter.x + rng.range(-spreadX, spreadX),
                         y: wordCenter.y + rng.range(-spreadY, spreadY))
        let tC1 = CGPoint(x: wordCenter.x + rng.range(-spreadX * 0.85, spreadX * 0.85),
                          y: wordCenter.y + rng.range(-spreadY * 1.1, spreadY * 1.1))
        let tC2 = CGPoint(x: wordCenter.x + rng.range(-spreadX * 0.85, spreadX * 0.85),
                          y: wordCenter.y + rng.range(-spreadY * 1.1, spreadY * 1.1))
        let delay = Double(runIndex % 10) * 0.032 + rng.range(0, 0.10)
        let width = max(1.4, (cell * 0.24 + 0.60) * max(unit, 0.45))
        return Run(a: a, b: b, tangleA: tA, tangleB: tB, tangleC1: tC1, tangleC2: tC2,
                   delay: delay, width: width, wobble: rng.range(-1, 1) * cell * 0.38,
                   seed: rng.range(0, 6.28), endpoint: runIndex % 5 == 0,
                   colorSlot: (runIndex * 2 + Int(rng.next() % 5)) % 7)
    }

    // MARK: View & demand

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas(colorMode: .extendedLinear) { ctx, _ in
            drawPitSnakes(p, t: t, env: env, front: false, ctx: &ctx)
            let current = activeLine(p, at: t)
            if current > 0 { draw(p.lines[current - 1], p: p, t: t, env: env, ctx: &ctx) }
            if current >= 0 { draw(p.lines[current], p: p, t: t, env: env, ctx: &ctx) }
            drawPitSnakes(p, t: t, env: env, front: true, ctx: &ctx)
        }
        .clipped()
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        guard let first = p.lines.first else { return .idle(until: nil) }
        if t < first.enter - 0.08 { return .idle(until: first.enter - 0.08) }
        if let last = p.lines.last, t > last.exit + Self.exitTime + 0.08 { return .idle(until: nil) }
        let fast = p.lines.contains { line in
            (t >= line.enter - 0.1 && t <= line.enter + 0.75) ||
            (t >= line.exit - 0.05 && t <= line.exit + Self.exitTime) ||
            line.words.contains { w in
                let base = w.start - 0.42
                return t >= base && t <= base + Self.assemblyTime + 0.44
            }
        }
        if env.reduceMotion { return .animating(fps: fast ? 30 : 20) }
        if env.lowPower { return .animating(fps: fast ? 60 : 24) }
        return .animating(fps: fast ? 120 : 30)
    }

    private func activeLine(_ p: Prepared, at t: Double) -> Int {
        var lo = 0, hi = p.lines.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if p.lines[mid].enter <= t { lo = mid + 1 } else { hi = mid }
        }
        return lo - 1
    }

    // MARK: Drawing helpers

    private static func mixP(_ a: CGPoint, _ b: CGPoint, _ k: Double) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)
    }

    private static func offsetP(_ p: CGPoint, _ dx: Double, _ dy: Double) -> CGPoint {
        CGPoint(x: p.x + dx, y: p.y + dy)
    }

    private static func disc(_ c: CGPoint, _ r: Double) -> Path {
        Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
    }

    // MARK: - Snake geometry and colour

    private struct SnakeSample {
        let point: CGPoint
        let tangent: CGPoint
    }

    private struct SnakeShape {
        let samples: [SnakeSample]
        let ribbon: Path       // tapered closed body outline
        let center: Path       // centre line for scales / dorsal stripe
        let head: CGPoint
        let headTangent: CGPoint
    }

    /// Album-matched snake palette: the highlight anchors the hot end, its hue neighbours supply
    /// banded companions, and the album's secondary / neutral tones give cool, distant snakes.
    private static func opaque(_ color: RGBA) -> RGBA { RGBA(color.r, color.g, color.b, 1) }

    private static func snakePalette(_ env: StyleEnvironment) -> [RGBA] {
        let c = env.colors
        let h = opaque(c.highlight)
        let s = opaque(c.secondary).saturated(0.45, value: 0.96).mix(opaque(c.text), 0.12)
        let white = RGBA(1, 1, 1)
        let sun = h.hueShifted(0.075).saturated(0.70, value: 1).mix(white, 0.06)
        let coral = h.hueShifted(-0.065).saturated(0.66, value: 1).mix(RGBA(1.0, 0.32, 0.22), 0.20)
        let ice = RGBA(0.42, 0.72, 1.0).mix(s, 0.30).mix(h, 0.10)
        let gold = h.mix(RGBA(1.0, 0.82, 0.35), 0.30)
        let violet = h.hueShifted(0.71).saturated(0.58, value: 0.98).mix(RGBA(0.58, 0.36, 1.0), 0.22)
        return [h, sun, coral, ice, gold, s, violet]
    }

    /// Sample a cubic Bézier into a slithering body: endpoints stay locked while the middle
    /// carries a travelling sine wave perpendicular to the path, so the snake never misses the
    /// letter stroke it is forming. Returns a tapered closed ribbon, centreline and head tangent.
    private static func snakeShape(start: CGPoint, c1: CGPoint, c2: CGPoint, end: CGPoint,
                                   width: Double, steps: Int, phase: Double, time: Double,
                                   waveAmp: Double, waves: Double, waveSpeed: Double) -> SnakeShape {
        let n = max(4, steps)
        var pts: [SnakeSample] = []
        pts.reserveCapacity(n + 1)
        for i in 0...n {
            let u = Double(i) / Double(n)
            let iu = 1 - u
            let bx = iu * iu * iu * start.x + 3 * iu * iu * u * c1.x + 3 * iu * u * u * c2.x + u * u * u * end.x
            let by = iu * iu * iu * start.y + 3 * iu * iu * u * c1.y + 3 * iu * u * u * c2.y + u * u * u * end.y
            var tx = 3 * iu * iu * (c1.x - start.x) + 6 * iu * u * (c2.x - c1.x) + 3 * u * u * (end.x - c2.x)
            var ty = 3 * iu * iu * (c1.y - start.y) + 6 * iu * u * (c2.y - c1.y) + 3 * u * u * (end.y - c2.y)
            let tl = hypot(tx, ty)
            if tl > 0.0001 { tx /= tl; ty /= tl } else { tx = 1; ty = 0 }
            let env = pow(max(0.0, sin(.pi * u)), 0.85)
            let wave = sin(u * waves * 2 * .pi - time * waveSpeed + phase)
                + 0.34 * sin(u * waves * 4.9 * .pi + time * waveSpeed * 1.57 + phase * 2.1)
            let off = env * waveAmp * wave
            let nx = -ty, ny = tx
            pts.append(SnakeSample(point: CGPoint(x: bx + nx * off, y: by + ny * off),
                                   tangent: CGPoint(x: tx, y: ty)))
        }
        let half = width * 0.5
        var left: [CGPoint] = [], right: [CGPoint] = []
        left.reserveCapacity(n + 1); right.reserveCapacity(n + 1)
        var center = Path()
        for (i, smp) in pts.enumerated() {
            let u = Double(i) / Double(n)
            // Pointed tail -> full body -> slight neck where the head takes over.
            let profile = (0.08 + 0.92 * smoothstep(0.0, 0.24, u)) * (1 - 0.14 * smoothstep(0.88, 1.0, u))
            let r = half * profile
            let nx = -smp.tangent.y, ny = smp.tangent.x
            left.append(CGPoint(x: smp.point.x + nx * r, y: smp.point.y + ny * r))
            right.append(CGPoint(x: smp.point.x - nx * r, y: smp.point.y - ny * r))
            if i == 0 { center.move(to: smp.point) } else { center.addLine(to: smp.point) }
        }
        var ribbon = Path()
        ribbon.move(to: left[0])
        for q in left.dropFirst() { ribbon.addLine(to: q) }
        for q in right.reversed() { ribbon.addLine(to: q) }
        ribbon.closeSubpath()
        let last = pts[pts.count - 1]
        return SnakeShape(samples: pts, ribbon: ribbon, center: center,
                          head: last.point, headTangent: last.tangent)
    }

    /// Rounded snake head with a lit crown, slit-pupil eyes and a flicking forked tongue.
    /// Drawn in a local space where +x runs along the head tangent.
    private static func drawSnakeHead(_ ctx: inout GraphicsContext, at point: CGPoint, tangent: CGPoint,
                                      width: Double, body: RGBA, highlight: RGBA, tongue: RGBA,
                                      white: RGBA, alpha: Double, time: Double, phase: Double,
                                      flick: Double, detail: Bool) {
        guard alpha > 0.008, width > 0.25 else { return }
        let a = min(1, alpha)
        let headLen = width * 1.16
        let headW = width * 1.02
        let angle = atan2(tangent.y, tangent.x)
        let center = CGPoint(x: point.x - tangent.x * headLen * 0.22,
                             y: point.y - tangent.y * headLen * 0.22)
        var l = ctx
        l.translateBy(x: center.x, y: center.y)
        l.rotate(by: .radians(angle))
        let headRect = CGRect(x: -headLen * 0.5, y: -headW * 0.5, width: headLen, height: headW)
        let headPath = Path(ellipseIn: headRect)
        l.stroke(headPath, with: .color(RGBA(0, 0, 0, 0.46 * a).color),
                 style: StrokeStyle(lineWidth: max(0.9, width * 0.20)))
        l.fill(headPath, with: .color(body.mix(highlight, 0.10).alpha(a).color))
        // Lit crown and jaw edge make the head read as rounded instead of a flat dot.
        l.fill(Path(ellipseIn: CGRect(x: -headLen * 0.34, y: -headW * 0.38, width: headLen * 0.72, height: headW * 0.34)),
               with: .color(highlight.alpha(0.32 * a).color))
        l.stroke(Path(ellipseIn: headRect.insetBy(dx: headW * 0.05, dy: headW * 0.05)),
                 with: .color(highlight.mix(white, 0.35).alpha(0.26 * a).color),
                 style: StrokeStyle(lineWidth: max(0.40, width * 0.07)))
        if detail, width >= 1.05 {
            let eyeR = max(0.42, width * 0.105)
            for side in [-1.0, 1.0] {
                let eye = CGPoint(x: headLen * 0.09, y: side * headW * 0.26)
                l.fill(Self.disc(eye, eyeR * 1.45), with: .color(RGBA(0.02, 0.015, 0.01, 0.62 * a).color))
                l.fill(Self.disc(eye, eyeR), with: .color(RGBA(1.0, 0.86, 0.38, a).color))
                var slit = Path()
                slit.move(to: CGPoint(x: eye.x + eyeR * 0.06, y: eye.y - eyeR * 0.74))
                slit.addLine(to: CGPoint(x: eye.x + eyeR * 0.06, y: eye.y + eyeR * 0.74))
                l.stroke(slit, with: .color(RGBA(0.04, 0.025, 0.015, 0.92 * a).color),
                         style: StrokeStyle(lineWidth: max(0.34, eyeR * 0.42), lineCap: .round))
            }
        }
        // Forked tongue flicks out of the snout. It stays in front of the head in local space.
        let baseX = headLen * 0.44
        let ext = width * (0.42 + 1.45 * flick)
        let sway = sin(time * 6.4 + phase * 2.3) * width * 0.15 * (0.4 + 0.6 * flick)
        if ext > width * 0.25 {
            let fork = width * 0.48
            var tonguePath = Path()
            tonguePath.move(to: CGPoint(x: baseX, y: 0))
            tonguePath.addLine(to: CGPoint(x: baseX + ext, y: sway))
            tonguePath.addLine(to: CGPoint(x: baseX + ext + fork, y: sway - width * 0.25))
            tonguePath.move(to: CGPoint(x: baseX + ext, y: sway))
            tonguePath.addLine(to: CGPoint(x: baseX + ext + fork, y: sway + width * 0.25))
            l.stroke(tonguePath,
                     with: .color(tongue.alpha(min(1, (0.50 + 0.40 * flick) * a)).color),
                     style: StrokeStyle(lineWidth: max(0.52, width * 0.17), lineCap: .round, lineJoin: .round))
        }
    }

    // MARK: - Background snake pit

    private func drawPitSnakes(_ p: Prepared, t: Double, env: StyleEnvironment, front: Bool,
                               ctx: inout GraphicsContext) {
        let u = max(p.unit, 0.5)
        let calm = env.reduceMotion
        let low = env.lowPower
        let palette = Self.snakePalette(env)
        let accent = Self.opaque(env.colors.highlight)
        let white = RGBA(1, 1, 1)
        let tongueCol = accent.hueShifted(-0.12).saturated(0.76, value: 1).mix(RGBA(1.0, 0.30, 0.42), 0.38)
        var energy = 0.0
        for line in p.lines {
            guard t >= line.enter - 0.2, t <= line.exit + Self.exitTime + 2.0 else { continue }
            for w in line.words where w.start <= t && t - w.start < 2.0 {
                let age = t - w.start
                energy += smoothstep(0, 0.09, age) * exp(-age / 0.35)
            }
        }
        energy = 1.6 * (1 - exp(-energy / 1.6))
        for (i, c) in p.pitSnakes.enumerated() where c.front == front {
            // The whole lair keeps its old slow sway, then a faster travelling slither runs down
            // every body so the pile is never still.
            let swayAmp = (front ? 13.0 : 9.0) * u
            let sway = calm ? 0 : sin(t * c.speed * 2.1 + c.phase) * swayAmp
            let sway2 = calm ? 0 : cos(t * c.speed * 1.6 + c.phase * 1.7) * swayAmp * 0.82
            let swing3 = calm ? 0 : sin(t * c.speed * 3.1 + c.phase * 2.3) * swayAmp * 0.32
            let c1 = CGPoint(x: c.c1.x + swing3, y: c.c1.y + sway)
            let c2 = CGPoint(x: c.c2.x - swing3, y: c.c2.y + sway2)
            let thick = front || c.width >= 2.5 * max(u, 0.55)
            let amp = (front ? 1.05 : 0.84) * max(4.2 * u, c.width * 1.05) * (calm ? 0.20 : 1.0)
            // Thin background bodies use far fewer samples so the 560-snake pit stays light at 120 fps.
            let steps = calm ? 8 : (front ? 20 : (thick ? 12 : 8))
            let shape = Self.snakeShape(start: c.p0, c1: c1, c2: c2, end: c.p3, width: c.width,
                                        steps: steps, phase: c.phase, time: t, waveAmp: amp, waves: c.waves,
                                        waveSpeed: c.waveSpeed)
            var base = palette[c.colorSlot % palette.count].mix(accent, 0.08 + 0.12 * min(energy, 1.2))
            if !front { base = base.mix(RGBA(0.015, 0.02, 0.045), 0.16) }
            let layerK = front ? 0.92 : 0.82
            let dim = (low ? 0.76 : 1.0) * layerK
            let bodyA = min(1, (front ? 0.46 : 0.25) * dim * (0.86 + 0.24 * min(energy, 1.2)))
            // Thin background snakes skip the most expensive layers; front snakes and wider
            // bodies keep the full outline, bands, scales and detailed head.
            if thick {
                // Dark outline separates crossing snakes against one another.
                ctx.stroke(shape.ribbon, with: .color(RGBA(0, 0, 0, 0.38 * dim).color),
                           style: StrokeStyle(lineWidth: max(0.85, c.width * 0.22), lineJoin: .round))
            }
            // Soft coloured spill on front snakes and a third of the background bodies.
            if front || i % 3 == 0 {
                ctx.stroke(shape.center, with: .color(base.alpha((0.045 + 0.03 * min(energy, 1.2)) * dim).color),
                           style: StrokeStyle(lineWidth: c.width * 2.5, lineCap: .round, lineJoin: .round))
            }
            // Tapered body with album-matched skin.
            ctx.fill(shape.ribbon, with: .color(base.alpha(bodyA).color))
            // Bright dorsal streak.
            ctx.stroke(shape.center, with: .color(base.mix(white, 0.28).alpha(bodyA * 0.46).color),
                       style: StrokeStyle(lineWidth: max(0.5, c.width * 0.20), lineCap: .round, lineJoin: .round))
            if thick {
                // Dark bands travelling slowly down the body.
                ctx.stroke(shape.center, with: .color(RGBA(0.02, 0.02, 0.035, 0.42 * bodyA).color),
                           style: StrokeStyle(lineWidth: max(0.55, c.width * 0.68), lineCap: .butt,
                                              dash: [max(1.3, c.width * 0.52), max(1.7, c.width * 0.70)],
                                              dashPhase: -(c.phase * 3 + t * (calm ? 0 : (1.1 + c.speed * 2.2)))))
                // Scale diamonds / spine spots.
                ctx.stroke(shape.center, with: .color(base.mix(white, 0.55).alpha(bodyA * 0.40).color),
                           style: StrokeStyle(lineWidth: max(0.42, c.width * 0.34), lineCap: .round,
                                              dash: [max(0.55, c.width * 0.16), max(2.2, c.width * 0.86)],
                                              dashPhase: -(c.phase * 5 + t * (calm ? 0 : 0.9))))
            }
            // A bright pulse races along some bodies when a word lands.
            if !calm, (front || i % 9 == 0), energy > 0.05 {
                ctx.stroke(shape.center, with: .color(accent.mix(white, 0.45).alpha(0.30 * min(energy, 1.3) * layerK).color),
                           style: StrokeStyle(lineWidth: max(0.65, c.width * 0.18), lineCap: .round,
                                              dash: [max(1.4, c.width * 1.5), max(6, c.width * 7.0)],
                                              dashPhase: -(t * 46.0 + c.phase * 3.0)))
            }
            // Front snakes all show their heads; background snakes show every fourth head (matching
            // the batched Dart renderer) so hundreds of bodies stay fast while the pit feels alive.
            if thick || i % 4 == 0 {
                let flick = calm ? 0.20 : pow(max(0, sin(t * (4.2 + c.speed * 9.0) + c.phase * 1.9)), 2.2)
                Self.drawSnakeHead(&ctx, at: shape.head, tangent: shape.headTangent, width: c.width,
                                   body: base.mix(accent, 0.10), highlight: base.mix(white, 0.58),
                                   tongue: tongueCol, white: white, alpha: min(1, bodyA * 1.75),
                                   time: t, phase: c.phase, flick: flick,
                                   detail: thick || c.width >= 1.35 * max(u, 0.55))
            }
        }
    }

    private func draw(_ line: SnakeLine, p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let enterK = smoothstep(line.enter - 0.06, line.enter + 0.28, t)
        let exitK = smoothstep(line.exit, line.exit + Self.exitTime, t)
        guard t >= line.enter - 0.08, t <= line.exit + Self.exitTime + 0.08 else { return }
        let fade = enterK * (1 - exitK)
        guard fade > 0.004 else { return }
        let u = max(p.unit, 0.45)
        let calm = env.reduceMotion || env.lowPower
        let c = env.colors
        let cold = Self.opaque(c.secondary).mix(Self.opaque(c.text), 0.22)
        let hot = Self.opaque(c.highlight)
        let white = RGBA(1, 1, 1)
        let lineCenter = line.center
        let lineShift = 20.0 * Ease.inOutCubic(exitK) * u
        let bandH = max(210.0, Double(p.canvas.height) * 0.54)
        let bandTop = lineCenter.y - bandH * 0.5
        ctx.fill(Path(CGRect(x: 0, y: bandTop, width: Double(p.canvas.width), height: bandH)),
                 with: .linearGradient(
                    Gradient(colors: [RGBA(0.01, 0.014, 0.028, 0).color,
                                      RGBA(0.01, 0.014, 0.028, 0.46 * fade).color,
                                      RGBA(0.01, 0.014, 0.028, 0.46 * fade).color,
                                      RGBA(0.01, 0.014, 0.028, 0).color]),
                    startPoint: CGPoint(x: 0, y: bandTop),
                    endPoint: CGPoint(x: 0, y: bandTop + bandH)))
        let scale = 1.0 - 0.035 * Ease.inOutCubic(exitK)

        // Soft light pooled behind each word so the snake letters stay legible over the pit.
        for w in line.words {
            let pre = smoothstep(w.start - 0.62, w.start - 0.35, t)
            let lit = smoothstep(w.start - 0.05, w.start + 0.25, t)
            let halo = pre * (0.35 + 0.65 * lit) * fade
            guard halo > 0.01 else { continue }
            let center = CGPoint(x: lineCenter.x + (w.center.x - lineCenter.x) * scale,
                                 y: lineCenter.y + (w.center.y - lineCenter.y) * scale + lineShift)
            let radius = max(w.width * 0.66 * scale, w.cell * 7)
            ctx.fill(Self.disc(center, radius),
                     with: .radialGradient(Gradient(colors: [RGBA(0, 0, 0, 0.44 * halo).color,
                                                             RGBA(0, 0, 0, 0.18 * halo).color, .clear]),
                                           center: center, startRadius: 0, endRadius: radius))
        }
        _ = cold

        for w in line.words {
            let base = w.start - 0.42
            let appear = smoothstep(w.start - 0.64, w.start - 0.38, t)
            guard appear > 0.004 else { continue }
            let lit = smoothstep(w.start - 0.06, w.start + 0.25, t)
            let active = smoothstep(w.start - 0.06, w.start + 0.10, t) *
                (1 - smoothstep(max(w.end, w.start + 0.14) - 0.03, max(w.end, w.start + 0.14) + 0.25, t))
            let wordFade = appear * fade
            let cell = w.cell * scale
            // Local transform: map stored target coordinates into the current line transform.
            func tx(_ q: CGPoint) -> CGPoint {
                let rx = lineCenter.x + (q.x - lineCenter.x) * scale
                let ry = lineCenter.y + (q.y - lineCenter.y) * scale + lineShift
                return CGPoint(x: rx, y: ry)
            }

            let palette = Self.snakePalette(env)
            let glowCol = hot.mix(c.text, 0.10 + 0.28 * lit)
            let tongueCol = hot.hueShifted(-0.12).saturated(0.76, value: 1).mix(RGBA(1.0, 0.30, 0.42), 0.38)

            for run in w.runs {
                let local = clamp01((t - base - run.delay) / Self.assemblyTime)
                let assembled = Ease.outCubic(local)
                let exitLocal = clamp01((t - line.exit - run.delay * 0.35) / (Self.exitTime * 0.72))
                let progress = assembled * (1 - Ease.inOutCubic(exitLocal))
                let a = tx(run.a), b = tx(run.b)
                let ta = tx(run.tangleA), tb = tx(run.tangleB)
                let tc1 = tx(run.tangleC1), tc2 = tx(run.tangleC2)
                let start = Self.mixP(ta, a, progress)
                let end = Self.mixP(tb, b, progress)
                let lineC1 = CGPoint(x: a.x + (b.x - a.x) / 3, y: a.y + (b.y - a.y) / 3)
                let lineC2 = CGPoint(x: a.x + (b.x - a.x) * 2 / 3, y: a.y + (b.y - a.y) * 2 / 3)
                let c1 = Self.mixP(tc1, lineC1, progress)
                let c2 = Self.mixP(tc2, lineC2, progress)
                let sag = (1 - progress) * Double(progress) * 4 * run.wobble * (calm ? 0.25 : 1)
                let swayY = progress > 0.97 && !calm ? sin(t * 1.8 + run.seed) * 0.35 * u * progress : 0
                let cp1 = CGPoint(x: c1.x, y: c1.y + sag + swayY)
                let cp2 = CGPoint(x: c2.x, y: c2.y - sag + swayY)

                let wK = run.width * (0.72 + 0.28 * progress) * max(scale, 0.5)
                let snakeBase = palette[run.colorSlot % palette.count]
                    .mix(hot, 0.08 + 0.16 * lit + 0.18 * active)
                    .mix(cold, 0.06)
                let bodyCol = snakeBase.mix(white, 0.04 + 0.14 * lit + 0.08 * active)
                let highlight = bodyCol.mix(white, 0.28)
                let glowA = (0.07 + 0.20 * lit + 0.12 * active) * wordFade * (0.35 + 0.65 * progress)

                // Slither: a big travelling sine wave while the snake is still loose in the pit,
                // settling to a tiny living quiver once it has straightened into the letter stroke.
                let slitherAmp = (1 - progress) * cell * (calm ? 0.16 : 0.46)
                    + progress * cell * (calm ? 0.012 : 0.034)
                let waves = 1.45 + 0.75 * (0.5 + 0.5 * sin(run.seed * 1.7))
                let snake = Self.snakeShape(start: start, c1: cp1, c2: cp2, end: end, width: wK,
                                            steps: calm ? 10 : 15, phase: run.seed, time: t,
                                            waveAmp: slitherAmp, waves: waves,
                                            waveSpeed: 3.0 + 1.4 * (0.5 + 0.5 * cos(run.seed)))

                // Dark outline, soft glow, tapered body, dorsal highlight, then snake bands.
                ctx.stroke(snake.ribbon, with: .color(RGBA(0, 0, 0, 0.42 * wordFade).color),
                           style: StrokeStyle(lineWidth: max(1.0, wK * 0.20), lineJoin: .round))
                ctx.stroke(snake.center, with: .color(glowCol.alpha(glowA).color),
                           style: StrokeStyle(lineWidth: wK * 3.0, lineCap: .round, lineJoin: .round))
                ctx.fill(snake.ribbon, with: .color(bodyCol.alpha((0.74 + 0.26 * progress) * wordFade).color))
                ctx.stroke(snake.center,
                           with: .color(highlight.alpha((0.16 + 0.18 * lit + 0.10 * active) * wordFade).color),
                           style: StrokeStyle(lineWidth: max(0.55, wK * 0.20), lineCap: .round, lineJoin: .round))
                if wK > 0.75 {
                    // Dark cross-bands and bright scale spots make the stroke read as living skin.
                    ctx.stroke(snake.center, with: .color(RGBA(0.02, 0.02, 0.035, 0.28 * wordFade).color),
                               style: StrokeStyle(lineWidth: max(0.55, wK * 0.58), lineCap: .butt,
                                                  dash: [max(1.0, wK * 0.42), max(1.2, wK * 0.86)],
                                                  dashPhase: -(run.seed + t * (calm ? 0 : 1.35))))
                    ctx.stroke(snake.center, with: .color(highlight.alpha(0.22 * wordFade).color),
                               style: StrokeStyle(lineWidth: max(0.42, wK * 0.24), lineCap: .round,
                                                  dash: [max(0.55, wK * 0.12), max(1.8, wK * 1.10)],
                                                  dashPhase: -(run.seed * 2.1 + t * (calm ? 0 : 0.85))))
                }

                // Rounded head, slit eyes and a forked tongue flicking as the snake works into place.
                let flick = calm ? 0.22 : pow(max(0, sin(t * (5.2 + 0.8 * cos(run.seed)) + run.seed * 2.7)), 2.2)
                let headAlpha = (0.72 + 0.28 * progress) * wordFade
                Self.drawSnakeHead(&ctx, at: snake.head, tangent: snake.headTangent, width: wK * 1.22,
                                   body: bodyCol, highlight: highlight, tongue: tongueCol, white: white,
                                   alpha: headAlpha, time: t, phase: run.seed, flick: flick,
                                   detail: wK > 0.85 * max(u, 0.45))

                // Sparks right as the snake locks into its letter stroke.
                let lockAge = t - (base + run.delay + Self.assemblyTime)
                if !calm, lockAge > 0, lockAge < 0.42 {
                    let s = sin(clamp01(lockAge / 0.42) * .pi)
                    let mid = snake.samples[snake.samples.count / 2].point
                    for k in 0..<4 {
                        let angle = run.seed + Double(k) * 1.9 + lockAge * 4
                        let reach = (2.5 + Double(k) * 2.2) * u * (1 + lockAge * 2.2)
                        let sp = CGPoint(x: mid.x + cos(angle) * reach * 2.1,
                                         y: mid.y + sin(angle) * reach * 1.4)
                        ctx.fill(Self.disc(sp, max(0.5, (1.35 - Double(k) * 0.16) * u)),
                                 with: .color(glowCol.mix(white, 0.55).alpha(0.86 * s * wordFade).color))
                    }
                }
            }
        }
    }
}
