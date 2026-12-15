import SwiftUI
import AppKit

/// Cables: every word is assembled from thick braided cables. A loose, sagging tangle
/// appears first, then its strands pull taut and route into the strokes of a crisp
/// architectural 5x7 letter grid. Words lock with a small spark and a pressure clamp;
/// the finished line stays lit until the next line pulls its cables back into a tangle.
///
/// The painting is a pure function of song time. Layouts, glyph strokes, tangled control
/// points and clamps are all built once in `prepare`.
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
    }

    struct CableWord: Sendable {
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

    struct CableLine: Sendable {
        let enter: Double
        let exit: Double
        let center: CGPoint
        let words: [CableWord]
    }

    struct BackCable: Sendable {
        let p0: CGPoint
        let c1: CGPoint
        let c2: CGPoint
        let p3: CGPoint
        let width: Double
        let phase: Double
        let speed: Double
        let hot: Bool
    }

    struct Prepared: Sendable {
        let lines: [CableLine]
        let backCables: [BackCable]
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

        var cableLines: [CableLine] = []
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
            let desired = max(6.5, min(W / 46, H / 38) * Double(env.sizeScale))
            var cell = desired
            var rows: [[LyricWord]] = []
            var rowWidths: [Double] = []
            for _ in 0..<7 {
                rows = []; rowWidths = []
                var current: [LyricWord] = []
                var currentWidth = 0.0
                let gap = cell * 2.4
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
            let gap = cell * 2.4
            var builtWords: [CableWord] = []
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
                        // Horizontal cable runs.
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
                        // Vertical cable runs make the uprights of the letters.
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
                    builtWords.append(CableWord(text: w.text.trimmingCharacters(in: .whitespacesAndNewlines),
                                                start: w.start, end: w.end, center: center,
                                                origin: CGPoint(x: x, y: y), width: ww, height: height,
                                                cell: cell, runs: runs, activeGlow: center))
                    x += ww + gap
                    wordCounter += 1
                }
            }
            cableLines.append(CableLine(enter: enter, exit: safeExit,
                                        center: CGPoint(x: W / 2, y: lineCY + totalH / 2), words: builtWords))
        }

        // Loose conduit cables that live behind the lyric, kept subtle so the words own the stage.
        var back: [BackCable] = []
        var rng = SeededRandom(env.seed, 0xCAB1E5)
        let count = env.reduceMotion ? 3 : (env.lowPower || env.surface == .preview ? 5 : 9)
        for i in 0..<count {
            let y = H * (i % 3 == 0 ? rng.range(0.12, 0.3) : rng.range(0.68, 0.92))
            let p0 = CGPoint(x: -W * 0.05, y: y + rng.range(-0.08, 0.08) * H)
            let p3 = CGPoint(x: W * 1.05, y: y + rng.range(-0.12, 0.12) * H)
            let c1 = CGPoint(x: W * rng.range(0.2, 0.42), y: y + rng.range(-0.24, 0.24) * H)
            let c2 = CGPoint(x: W * rng.range(0.58, 0.82), y: y + rng.range(-0.24, 0.24) * H)
            back.append(BackCable(p0: p0, c1: c1, c2: c2, p3: p3,
                                  width: max(1.1, rng.range(2.2, 6.0) * unit),
                                  phase: rng.range(0, 6.28), speed: rng.range(0.11, 0.25), hot: i % 4 == 0))
        }

        return Prepared(lines: cableLines, backCables: back, unit: unit, fontSize: fontSize, canvas: env.canvas)
    }

    private func makeRun(a: CGPoint, b: CGPoint, rng: inout SeededRandom, cell: Double,
                         wordCenter: CGPoint, wordStart: Double, runIndex: Int,
                         W: Double, H: Double, unit: Double) -> Run {
        let spreadX = W * (0.22 + 0.10 * rng.unit())
        let spreadY = H * (0.18 + 0.09 * rng.unit())
        let tA = CGPoint(x: wordCenter.x + rng.range(-spreadX, spreadX),
                         y: wordCenter.y + rng.range(-spreadY, spreadY))
        let tB = CGPoint(x: wordCenter.x + rng.range(-spreadX, spreadX),
                         y: wordCenter.y + rng.range(-spreadY, spreadY))
        let tC1 = CGPoint(x: wordCenter.x + rng.range(-spreadX, spreadX),
                          y: wordCenter.y + rng.range(-spreadY * 1.3, spreadY * 1.3))
        let tC2 = CGPoint(x: wordCenter.x + rng.range(-spreadX, spreadX),
                          y: wordCenter.y + rng.range(-spreadY * 1.3, spreadY * 1.3))
        let delay = Double(runIndex % 7) * Self.stagger + rng.range(0, 0.09)
        let width = max(1.06, (cell * 0.155 + 0.54) * max(unit, 0.45))
        return Run(a: a, b: b, tangleA: tA, tangleB: tB, tangleC1: tC1, tangleC2: tC2,
                   delay: delay, width: width, wobble: rng.range(-1, 1) * cell * 0.38,
                   seed: rng.range(0, 6.28), endpoint: runIndex % 5 == 0)
    }

    // MARK: View & demand

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas(colorMode: .extendedLinear) { ctx, _ in
            drawBackCables(p, t: t, env: env, ctx: &ctx)
            let current = activeLine(p, at: t)
            if current > 0 { draw(p.lines[current - 1], p: p, t: t, env: env, ctx: &ctx) }
            if current >= 0 { draw(p.lines[current], p: p, t: t, env: env, ctx: &ctx) }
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

    private func drawBackCables(_ p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let u = max(p.unit, 0.5)
        let calm = env.reduceMotion || env.lowPower
        let ice = RGBA(0.42, 0.72, 1.0)
        let accent = env.colors.highlight
        for (i, c) in p.backCables.enumerated() {
            let sway = calm ? 0 : sin(t * c.speed * 2.1 + c.phase) * 10 * u
            let sway2 = calm ? 0 : cos(t * c.speed * 1.6 + c.phase * 1.7) * 8 * u
            var path = Path()
            path.move(to: c.p0)
            path.addCurve(to: c.p3,
                          control1: CGPoint(x: c.c1.x, y: c.c1.y + sway),
                          control2: CGPoint(x: c.c2.x, y: c.c2.y + sway2))
            let base = (i % 2 == 0 ? ice : env.colors.secondary).mix(accent, c.hot ? 0.34 : 0.12)
            ctx.stroke(path, with: .color(base.alpha(0.045).color),
                       style: StrokeStyle(lineWidth: c.width * 2.2, lineCap: .round))
            ctx.stroke(path, with: .color(base.alpha(0.18).color),
                       style: StrokeStyle(lineWidth: c.width, lineCap: .round))
            ctx.stroke(path, with: .color(base.mix(RGBA(1, 1, 1), 0.35).alpha(0.16).color),
                       style: StrokeStyle(lineWidth: max(0.55, c.width * 0.22), lineCap: .round,
                                          dash: [c.width * 0.7, c.width * 1.4], dashPhase: t * 1.8 + c.phase))
        }
    }

    private func draw(_ line: CableLine, p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let enterK = smoothstep(line.enter - 0.06, line.enter + 0.28, t)
        let exitK = smoothstep(line.exit, line.exit + Self.exitTime, t)
        guard t >= line.enter - 0.08, t <= line.exit + Self.exitTime + 0.08 else { return }
        let fade = enterK * (1 - exitK)
        guard fade > 0.004 else { return }
        let u = max(p.unit, 0.45)
        let calm = env.reduceMotion || env.lowPower
        let c = env.colors
        let cold = c.secondary.mix(c.text, 0.22)
        let hot = c.highlight
        let white = RGBA(1, 1, 1)
        let lineShift = 20.0 * Ease.inOutCubic(exitK) * u
        let scale = 1.0 - 0.035 * Ease.inOutCubic(exitK)
        let lineCenter = line.center

        // Soft light pooled behind each word so the cable letters stay legible over album art.
        for w in line.words {
            let pre = smoothstep(w.start - 0.62, w.start - 0.35, t)
            let lit = smoothstep(w.start - 0.05, w.start + 0.25, t)
            let halo = pre * (0.35 + 0.65 * lit) * fade
            guard halo > 0.01 else { continue }
            let center = CGPoint(x: lineCenter.x + (w.center.x - lineCenter.x) * scale,
                                 y: lineCenter.y + (w.center.y - lineCenter.y) * scale + lineShift)
            let radius = max(w.width * 0.66 * scale, w.cell * 7)
            ctx.fill(Self.disc(center, radius),
                     with: .radialGradient(Gradient(colors: [hot.alpha(0.11 * halo).color,
                                                             hot.alpha(0.035 * halo).color, .clear]),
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
            let wordCX = lineCenter.x + (w.center.x - lineCenter.x) * scale
            let wordCY = lineCenter.y + (w.center.y - lineCenter.y) * scale + lineShift
            let origin = CGPoint(x: wordCX - w.width * scale / 2, y: wordCY - w.height * scale / 2)

            // Local transform: map stored target coordinates into the current line transform.
            func tx(_ q: CGPoint) -> CGPoint {
                let rx = lineCenter.x + (q.x - lineCenter.x) * scale
                let ry = lineCenter.y + (q.y - lineCenter.y) * scale + lineShift
                return CGPoint(x: rx, y: ry)
            }

            let baseCol = cold.mix(c.text, 0.35 + 0.65 * lit)
            let cableCol = baseCol.mix(hot, 0.18 + 0.36 * active)
            let glowCol = hot.mix(c.text, 0.10 + 0.28 * lit)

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

                var path = Path()
                path.move(to: start)
                path.addCurve(to: end, control1: cp1, control2: cp2)

                let wK = run.width * (0.72 + 0.28 * progress) * max(scale, 0.5)
                let glowA = (0.07 + 0.20 * lit + 0.12 * active) * wordFade * (0.35 + 0.65 * progress)
                // A dark jacket and cool under-glow give depth on bright album art.
                ctx.stroke(path, with: .color(RGBA(0, 0, 0, 0.34 * wordFade).color),
                           style: StrokeStyle(lineWidth: wK + 2.2, lineCap: .round))
                ctx.stroke(path, with: .color(glowCol.alpha(glowA).color),
                           style: StrokeStyle(lineWidth: wK * 3.1, lineCap: .round))
                ctx.stroke(path, with: .color(cableCol.alpha((0.50 + 0.50 * progress) * wordFade).color),
                           style: StrokeStyle(lineWidth: wK, lineCap: .round))
                ctx.stroke(path, with: .color(white.alpha((0.22 + 0.34 * lit + 0.16 * active) * wordFade).color),
                           style: StrokeStyle(lineWidth: max(0.55, wK * 0.27), lineCap: .round))
                if !calm && wK > 0.9 {
                    ctx.stroke(path, with: .color(RGBA(0.02, 0.03, 0.05, 0.36 * wordFade).color),
                               style: StrokeStyle(lineWidth: wK * 0.48, lineCap: .butt,
                                                  dash: [wK * 0.48, wK * 0.72],
                                                  dashPhase: run.seed + t * 0.6))
                }
                // Sparks right as the strand locks into its letter stroke.
                let lockAge = t - (base + run.delay + Self.assemblyTime)
                if !calm, lockAge > 0, lockAge < 0.42 {
                    let s = sin(clamp01(lockAge / 0.42) * .pi)
                    let sparkCenter = Self.mixP(start, end, 0.5)
                    for k in 0..<4 {
                        let angle = run.seed + Double(k) * 1.9 + lockAge * 4
                        let reach = (2.5 + Double(k) * 2.2) * u * (1 + lockAge * 2.2)
                        let sp = CGPoint(x: sparkCenter.x + cos(angle) * reach * 2.1,
                                         y: sparkCenter.y + sin(angle) * reach * 1.4)
                        ctx.fill(Self.disc(sp, max(0.5, (1.35 - Double(k) * 0.16) * u)),
                                 with: .color(glowCol.mix(white, 0.55).alpha(0.86 * s * wordFade).color))
                    }
                }
            }

            // Pressure clamps and a compact plug at each end of the word once it is assembled.
            if lit > 0.02 && exitK < 0.7 {
                let clampAlpha = lit * fade * (1 - exitK)
                let left = CGPoint(x: origin.x - cell * 1.0, y: wordCY)
                let right = CGPoint(x: origin.x + w.width * scale + cell * 1.0, y: wordCY)
                for (side, point) in [(0, left), (1, right)] {
                    let cw = cell * 2.1, ch = cell * 2.7
                    let rect = CGRect(x: point.x - cw / 2, y: point.y - ch / 2, width: cw, height: ch)
                    let pth = Path(roundedRect: rect, cornerRadius: cell * 0.52)
                    ctx.fill(pth, with: .color(RGBA(0.04, 0.06, 0.08, 0.92 * clampAlpha).color))
                    ctx.stroke(pth, with: .color(hot.mix(c.text, 0.35).alpha(0.72 * clampAlpha).color),
                               lineWidth: max(0.72, cell * 0.12))
                    for k in 0..<2 {
                        let py = rect.minY + rect.height * (k == 0 ? 0.31 : 0.69)
                        let pr = max(0.8, cell * 0.15)
                        let px = point.x + (side == 0 ? -cw * 0.18 : cw * 0.18)
                        ctx.fill(Self.disc(CGPoint(x: px, y: py), pr),
                                 with: .color(hot.mix(white, 0.2).alpha(0.88 * clampAlpha).color))
                    }
                }
            }
        }
    }
}
