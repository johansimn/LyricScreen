import SwiftUI
import AppKit

/// Codestyle: the lyric is typed out as code under a blinking red block cursor.
///
/// Each lyric line becomes one statement in a small made-up "lyric script":
///     let city = "lights are calling out my name"
///     sing("Every window burning like a flame")
///     hold.on("hold on")
///     heart += "like a wave and a hurricane"
///     return "Singing to the moon above the crowd"
/// The template is picked per line from the song seed (never twice in a row). The lyric words keep
/// their order; the code around them is typed in a quick burst just before the next word starts.
/// The characters of each word appear evenly across the word's sung duration.
///
/// Everything is laid out in prepare(): glyph reveal times, soft wraps, rows, colour runs, and the
/// eased scroll as SettledSteps. view() is a binary search per visible row plus one Text draw each.
struct CodestyleStyle: LyricStyle {
    typealias Prepared = CodestyleEngine.Prepared

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        CodestyleEngine.prepare(tl, env: env, symbols: false)
    }

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        CodestyleEngine.view(p, at: t, env: env)
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        CodestyleEngine.demand(p, at: t, env: env)
    }
}

/// Shared by Codestyle and Codestyle Visual (which adds inline SF Symbol chips).
enum CodestyleEngine {
    // MARK: Model

    enum Kind: UInt8, Sendable { case keyword, punct, callee, lyric, chip, space }

    struct Glyph: Sendable {
        var ch: Character
        var kind: Kind
        var word: Int              // lyric word index in the line, -1 for code around it
        var reveal: Double = .nan  // song time the character is typed
        var x: Double = 0          // from the row's code origin
        var w: Double = 0          // drawn advance (0 for a space that ends a wrapped row)
        var full: Double = 0       // natural advance
        var row: Int = 0           // row within the line (soft wraps)
    }

    /// A maximal stretch of a row with one colour rule, pre-joined for drawing.
    struct Run: Sendable {
        let from: Int, to: Int
        let kind: Kind
        let word: Int
        let text: String
    }

    struct Row: Sendable {
        let from: Int, to: Int
        let runs: [Run]
        let event: Double          // when the caret first enters this row
    }

    struct Chip: Sendable { let glyph: Int; let word: Int; let symbol: String }

    struct Line: Sendable {
        let number: Int
        let newline: Double        // caret moves to this line's first row
        let firstRow: Int
        let glyphs: [Glyph]
        let reveals: [Double]      // glyphs[i].reveal, for binary search
        let rows: [Row]
        let words: [LyricWord]
        let wordCut: [Double]      // when the next word starts (ends this word's highlight)
        let chips: [Chip]
        let ghostFrom: Double      // "waiting" dots on the empty line (intro, instrumental gaps)
        let ghostTo: Double
    }

    struct Prepared: Sendable {
        let lines: [Line]
        let rowLine: [Int]         // global row -> line index
        let scroll: SettledSteps   // first visible row
        let grow: SettledSteps     // rows the panel is tall
        let caretRow: SettledSteps // global caret row (current-line band)
        let newlines: [Double]
        let font: Font, numFont: Font, glyphFont: Font
        let fontSize: Double, advance: Double, lineH: Double
        let padH: Double, padV: Double
        let numRight: Double       // x of the line numbers' right edge, from panel.minX
        let codeX: Double          // x of the code origin, from panel.minX
        let panelW: Double
        let visRows: Int
        let textDY: Double         // centre the glyph box (not the line box) on the row
        let caretTop: Double, caretH: Double
        let events: [Double]       // discrete changes: reveals, newlines (sorted)
        let animStart: [Double], animEnd: [Double]     // merged windows of continuous motion
        let calmStart: [Double], calmEnd: [Double]     // ghost dots, colour fades (30 fps)
        let blinkStop: Double
        let symbols: Bool
        // Smooth motion (all precomputed; view() stays a pure function of t).
        let fastStart: [Double], fastEnd: [Double]     // big moves (scroll, caret sweep): 120 fps
        let caretT: [Double]       // caret x steps: time, delta, glide duration
        let caretDX: [Double]
        let caretD: [Double]
        let caretX: [Double]       // caret x target after step k (prefix sum)
        let caretX0: Double
        let caretMaxD: Double
        let rowT: [Double]         // caret row changes: time, x and row it leaves (crossfaded)
        let rowOldX: [Double]
        let rowOldRow: [Int]
        let charFade: Double       // a typed character fades in over this
        let motion: Bool           // false under Reduce Motion
    }

    // Tunables
    static let burstRate = 0.034        // s per character of code typed around the words
    static let maxCharTime = 0.2        // a held note does not crawl slower than this per char
    static let gapThreshold = 3.0       // longer silence than this is an instrumental gap
    static let scrollTime = 0.34
    static let dimTime = 0.4
    static let holdLit = 0.25
    static let glowTail = 0.5
    static let popTime = 0.32
    static let charFade = 0.07         // a typed character fades in
    static let charGlide = 0.06        // the caret glides one cell
    static let cutFade = 0.12          // a word's highlight hands over to the next word
    static let blinkFade = 0.1         // the caret blink is a quick fade, not a hard toggle
    static let wakeFade = 0.06         // a blinked-off caret comes back when typing resumes
    static let numFade = 0.15          // a new line number fades in
    static let rowFade = 0.12          // the caret crossfades to a new row
    static let endFade = 0.3           // the caret settles to its dim "song over" state
    static let caretColor = RGBA(1.0, 0.24, 0.27)

    /// Ease with zero velocity at both ends and a quick, early peak (1 - (1-x)^4 (1+4x)). Moves
    /// start gently instead of jumping several pixels in their first frame, and settle softly.
    @inline(__always) static func glide(_ t: Double) -> Double {
        let x = clamp01(t), u = 1 - x
        return 1 - u * u * u * u * (1 + 4 * x)
    }
    static let callees = ["sing", "echo", "hum", "play", "say"]

    // MARK: Statement templates

    struct Tok { let text: String; let kind: Kind; let word: Int }

    /// Lower-case identifier for a word, or nil when the word does not read as one ("we're").
    static func identifier(_ word: String) -> String? {
        let s = word.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ",.;:!?\"'()[]{}\u{2018}\u{2019}\u{201C}\u{201D}\u{2026}-\u{2014}"))
        guard !s.isEmpty, s.count <= 14,
              s.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) }),
              s.first.map({ !$0.isNumber }) == true else { return nil }
        return s
    }

    /// One statement per lyric line. Returns the template id (to avoid repeats) and the tokens.
    static func statement(_ words: [String], rng: inout SeededRandom, avoid: [Int], callee: String) -> (Int, [Tok]) {
        let n = words.count
        let ids = words.prefix(2).map(identifier)
        var options: [(id: Int, weight: Double)] = [(1, 2.2), (4, 1.2)]
        if n >= 2, ids[0] != nil { options += [(0, 3), (3, 1.4)] }
        if n >= 3, ids[0] != nil, ids[1] != nil { options.append((2, 2)) }
        for a in avoid where options.count > 1 { options.removeAll { $0.id == a } }
        let total = options.reduce(0) { $0 + $1.weight }
        var roll = rng.unit() * total
        var pick = options[0].id
        for o in options { if roll < o.weight { pick = o.id; break }; roll -= o.weight }

        func string(from k: Int) -> [Tok] {
            var out = [Tok(text: "\"", kind: .punct, word: -1)]
            for i in k..<n {
                if i > k { out.append(Tok(text: " ", kind: .space, word: -1)) }
                out.append(Tok(text: words[i], kind: .lyric, word: i))
            }
            out.append(Tok(text: "\"", kind: .punct, word: -1))
            return out
        }
        switch pick {
        case 0:   // let city = "lights are calling out my name"
            return (pick, [Tok(text: "let ", kind: .keyword, word: -1), Tok(text: ids[0]!, kind: .lyric, word: 0),
                           Tok(text: " = ", kind: .punct, word: -1)] + string(from: 1))
        case 2:   // hold.on("hold on")
            return (pick, [Tok(text: ids[0]!, kind: .lyric, word: 0), Tok(text: ".", kind: .punct, word: -1),
                           Tok(text: ids[1]!, kind: .lyric, word: 1), Tok(text: "(", kind: .punct, word: -1)]
                          + string(from: 2) + [Tok(text: ")", kind: .punct, word: -1)])
        case 3:   // heart += "like a wave and a hurricane"
            return (pick, [Tok(text: ids[0]!, kind: .lyric, word: 0), Tok(text: " += ", kind: .punct, word: -1)]
                          + string(from: 1))
        case 4:   // return "Singing to the moon above the crowd"
            return (pick, [Tok(text: "return ", kind: .keyword, word: -1)] + string(from: 0))
        default:  // sing("Every window burning like a flame")
            return (1, [Tok(text: callee, kind: .callee, word: -1), Tok(text: "(", kind: .punct, word: -1)]
                       + string(from: 0) + [Tok(text: ")", kind: .punct, word: -1)])
        }
    }

    // MARK: Prepare

    static func prepare(_ tl: LyricsTimeline, env: StyleEnvironment, symbols: Bool) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        // Full band (1512x560) is the reference; smaller canvases scale down, tiles keep a little more.
        let fit = min(env.surface == .fullScreen ? env.maxContentScale : 1, H / 560, W * 1.5 / 1512)
        let fs = max(6, (42 * Double(env.sizeScale) * fit * 2).rounded() / 2)
        let ns = NSFont.monospacedSystemFont(ofSize: fs, weight: .bold)
        let numNS = NSFont.monospacedSystemFont(ofSize: fs * 0.62, weight: .medium)
        let adv = Double(measure("0", ns).width)
        let box = measure("Hg", ns)
        let lineH = (fs * 1.42).rounded()
        let padH = fs * 0.8, padV = fs * 0.42
        let digits = max(2, String(tl.lines.count + 1).count)
        let numW = Double(measure(String(repeating: "0", count: digits), numNS).width)
        let gutter = numW + fs * 0.9
        let panelMax = W - 2 * max(W * 0.06, 10)
        let maxRowW = max(adv * 12, panelMax - 2 * padH - gutter - adv * 1.2)
        let indent = adv * 2
        let visRows = min(5, max(2, Int((H * 0.92 - 2 * padV) / lineH)))
        let matcher = symbols ? SymbolMatcher() : nil

        var widthCache: [Character: Double] = [:]
        func width(_ ch: Character) -> Double {
            if let w = widthCache[ch] { return w }
            let w = Double(measure(String(ch), ns).width)
            widthCache[ch] = w
            return w
        }

        var lines: [Line] = []
        var rowLine: [Int] = []
        var prevDone = -Double.infinity, prevFree = -Double.infinity
        var recent: [Int] = []
        var calls = Int(env.seed % UInt64(callees.count))
        var widest = 0.0

        for (li, lyric) in tl.lines.enumerated() {
            let words = lyric.words
            var rng = SeededRandom(env.seed, UInt64(li) &+ 0xC0DE)
            let (template, toks) = statement(words.map(\.text), rng: &rng, avoid: Array(recent.suffix(2)),
                                             callee: callees[calls % callees.count])
            recent.append(template)
            if template == 1 { calls += 1 }
            let symbolFor = matcher?.symbols(for: words.map(\.text)) ?? []

            // 1. Glyphs (+ a two-column chip after each word that has a symbol).
            var g: [Glyph] = []
            var chips: [Chip] = []
            for (ti, tok) in toks.enumerated() {
                for ch in tok.text {
                    let kind: Kind = (ch == " " && tok.kind != .lyric) ? .space : tok.kind
                    g.append(Glyph(ch: ch, kind: kind, word: tok.word, full: width(ch)))
                }
                let nextIsWord = ti + 1 < toks.count && toks[ti + 1].kind == .lyric
                if tok.kind == .lyric, symbolFor.indices.contains(tok.word), let s = symbolFor[tok.word], !nextIsWord {
                    chips.append(Chip(glyph: g.count, word: tok.word, symbol: s))
                    g.append(Glyph(ch: " ", kind: .chip, word: -1, full: adv * 2))
                }
            }

            // 2. Reveal times. Lyric characters evenly across the word; a chip as its word completes.
            for k in words.indices {
                let w = words[k]
                let idx = g.indices.filter { g[$0].kind == .lyric && g[$0].word == k }
                let m = Double(idx.count)
                let d = min(max(w.end - w.start, 0.03), m * maxCharTime)
                for (j, i) in idx.enumerated() { g[i].reveal = w.start + d * Double(j) / m }
            }
            for c in chips {
                let last = g[c.glyph - 1].reveal
                let next = c.word + 1 < words.count ? words[c.word + 1].start : last + 0.4
                g[c.glyph].reveal = last + min(0.09, max(0, (next - last) * 0.5))
            }
            // Code around the words: a quick burst that finishes as the next word starts.
            let firstWord = g.firstIndex { !$0.reveal.isNaN } ?? 0
            let q0 = Double(firstWord)
            let firstT = g.isEmpty ? lyric.start : g[firstWord].reveal
            var prefixStart = prevDone.isFinite ? max(prevDone + 0.1, firstT - q0 * burstRate) : firstT - q0 * burstRate
            if prefixStart > firstT { prefixStart = firstT }
            var newline: Double
            var ghostFrom = 1.0, ghostTo = 0.0
            if !prevDone.isFinite {
                newline = -1e6
                ghostFrom = -1e6; ghostTo = prefixStart - 0.12
            } else if prefixStart - prevFree > gapThreshold {
                newline = prevFree + 1.0
                ghostFrom = newline + 0.3; ghostTo = prefixStart - 0.12
            } else {
                newline = min(prefixStart, max(prevDone + 0.03, prefixStart - 0.08))
            }
            var i = 0
            while i < g.count {
                guard g[i].reveal.isNaN else { i += 1; continue }
                var j = i
                while j < g.count, g[j].reveal.isNaN { j += 1 }
                let q = Double(j - i)
                if j < g.count {
                    let hi = g[j].reveal
                    let lo = i == 0 ? prefixStart : g[i - 1].reveal + 0.03
                    let start = min(i == 0 ? prefixStart : max(lo, hi - q * burstRate), hi)
                    for k in i..<j { g[k].reveal = start + (hi - start) * Double(k - i) / q }
                } else {
                    let lo = i == 0 ? prefixStart : g[i - 1].reveal
                    for k in i..<j { g[k].reveal = lo + burstRate * Double(k - i + 1) }
                }
                i = j
            }
            var floor = newline + 0.01
            for k in g.indices { g[k].reveal = max(g[k].reveal, floor); floor = g[k].reveal }

            // 3. Soft wrap at spaces (continuation rows indented), balanced so a wrapped line does not
            // leave one orphan word: the narrowest width that still needs the same number of rows.
            var rowStarts = wrap(&g, maxW: maxRowW, indent: indent).rows
            if rowStarts.count > 1 {
                var lo = maxRowW * 0.4, hi = maxRowW
                for _ in 0..<12 {
                    let mid = (lo + hi) / 2
                    var trial = g
                    let r = wrap(&trial, maxW: mid, indent: indent)
                    if r.hard || r.rows.count > rowStarts.count { lo = mid } else { hi = mid }
                }
                rowStarts = wrap(&g, maxW: hi, indent: indent).rows
            }
            for k in g.indices { widest = max(widest, g[k].x + g[k].w) }

            // 4. Rows and colour runs (a space joins the run before it).
            var rows: [Row] = []
            for (r, s) in rowStarts.enumerated() {
                let e = r + 1 < rowStarts.count ? rowStarts[r + 1] : g.count
                var runs: [Run] = []
                var a = s
                while a < e {
                    let kind = g[a].kind, word = g[a].word
                    var b = a + 1
                    if kind != .chip {
                        while b < e, g[b].kind != .chip,
                              (g[b].kind == .space || (g[b].kind == kind && g[b].word == word)) { b += 1 }
                    }
                    runs.append(Run(from: a, to: b, kind: kind, word: word, text: piece(g, a, b)))
                    a = b
                }
                rows.append(Row(from: s, to: e, runs: runs, event: r == 0 ? newline : g[s].reveal))
            }

            let cut = words.indices.map { k in
                k + 1 < words.count ? words[k + 1].start
                    : (li + 1 < tl.lines.count ? tl.lines[li + 1].words.first?.start ?? .infinity : .infinity)
            }
            let firstRow = rowLine.count
            for _ in rows { rowLine.append(lines.count) }
            lines.append(Line(number: li + 1, newline: newline, firstRow: firstRow, glyphs: g, reveals: g.map(\.reveal),
                              rows: rows, words: words, wordCut: cut, chips: chips,
                              ghostFrom: ghostFrom, ghostTo: ghostTo))
            prevDone = g.last?.reveal ?? newline
            prevFree = max(prevDone, words.last?.end ?? prevDone)
        }

        // The song is over: one more empty line, the caret waiting on it.
        let endNewline = prevDone.isFinite ? prevFree + 1.2 : -1e6
        rowLine.append(lines.count)
        lines.append(Line(number: lines.count + 1, newline: endNewline, firstRow: rowLine.count - 1, glyphs: [], reveals: [],
                          rows: [Row(from: 0, to: 0, runs: [], event: endNewline)], words: [], wordCut: [], chips: [],
                          ghostFrom: 1, ghostTo: 0))

        // Scroll: every row entry is a step. The panel grows to visRows, then the text scrolls.
        var times: [Double] = [], scrollV: [Double] = [], growV: [Double] = [], caretV: [Double] = []
        for line in lines {
            for (r, row) in line.rows.enumerated() where row.event > -1e5 {
                let gr = Double(line.firstRow + r)
                times.append(row.event)
                scrollV.append(max(0, gr - Double(visRows) + 1))
                growV.append(min(gr + 1, Double(visRows)))
                caretV.append(gr)
            }
        }
        let motion = !env.reduceMotion
        let dur = motion ? scrollTime : 0.001
        let ease: @Sendable (Double) -> Double = { CodestyleEngine.glide($0) }
        let scroll = SettledSteps(times: times, values: scrollV, initial: 0, duration: dur, ease: ease)
        let grow = SettledSteps(times: times, values: growV, initial: 1, duration: dur, ease: ease)
        let caret = SettledSteps(times: times, values: caretV, initial: 0, duration: dur, ease: ease)

        // Caret x as a sum of eased steps (continuous even when steps overlap): it glides one cell per
        // typed character. A row change (wrap, newline) is a jump that view() crossfades instead.
        let newlines = lines.map(\.newline)
        var stepTimes = newlines.filter { $0 > -1e5 }
        for line in lines { stepTimes += line.reveals }
        stepTimes.sort()
        var cT: [Double] = [], cDX: [Double] = [], cD: [Double] = [], cX: [Double] = []
        var rT: [Double] = [], rOldX: [Double] = [], rOldRow: [Int] = []
        var prevCaret = discreteCaret(lines, newlines, -1e7)
        let caretX0 = prevCaret.x
        let glideD = motion ? charGlide : 0.001
        var lastStep = -Double.infinity
        for st in stepTimes where st > lastStep {
            lastStep = st
            let now = discreteCaret(lines, newlines, st)
            guard now.x != prevCaret.x || now.row != prevCaret.row else { continue }
            if now.row != prevCaret.row {
                rT.append(st)
                rOldX.append(glideSum(cT, cDX, cD, cX, caretX0, glideD, st - 1e-9))
                rOldRow.append(prevCaret.row)
            }
            if now.x != prevCaret.x {
                cT.append(st); cDX.append(now.x - prevCaret.x); cX.append(now.x)
                cD.append(now.row != prevCaret.row ? 1e-6 : glideD)
            }
            prevCaret = now
        }
        let fade = motion ? charFade : 0

        // Demand bookkeeping.
        var events: [Double] = []
        var fast: [(Double, Double)] = []
        var windows: [(Double, Double)] = []
        var calm: [(Double, Double)] = []
        for line in lines {
            if line.newline > -1e5 {
                events.append(line.newline)
                fast.append((line.newline, line.newline + dur))
                windows.append((line.newline, line.newline + max(dur, dimTime, motion ? numFade : 0)))
            }
            events += line.reveals
            for r in line.rows.dropFirst() { fast.append((r.event, r.event + dur)) }
            if motion { for r in line.reveals { windows.append((r, r + fade)) } }
            for (k, w) in line.words.enumerated() {
                let a = w.end + holdLit, b = min(a + glowTail, line.wordCut[k])
                if b > a { calm.append((a, b)) }      // colour fade: 30 fps is plenty
                // The highlight hands over to the next word with a short fade.
                if motion, line.wordCut[k].isFinite, litBase(w, line.wordCut[k]) > 0.02 {
                    windows.append((line.wordCut[k], line.wordCut[k] + cutFade))
                }
            }
            if motion { for c in line.chips { let r = line.glyphs[c.glyph].reveal; windows.append((r, r + popTime)) } }
            if line.ghostTo > line.ghostFrom { calm.append((line.ghostFrom, line.ghostTo)) }
        }
        for k in cT.indices where cD[k] > 0.001 { windows.append((cT[k], cT[k] + cD[k])) }
        events.sort()
        let fastMerged = mergeWindows(fast)
        let merged = mergeWindows(windows)
        let calmMerged = mergeWindows(calm)

        let codeX = padH + gutter
        let panelW = min(panelMax, codeX + widest + padH + adv * 1.2)
        return Prepared(
            lines: lines, rowLine: rowLine, scroll: scroll, grow: grow, caretRow: caret,
            newlines: lines.map(\.newline),
            font: Font(ns as CTFont), numFont: Font(numNS as CTFont),
            glyphFont: .system(size: fs * 0.6, weight: .semibold),
            fontSize: fs, advance: adv, lineH: lineH, padH: padH, padV: padV,
            numRight: padH + numW, codeX: codeX, panelW: panelW, visRows: visRows,
            textDY: 0,
            caretTop: -Double(box.ascent + box.descent) * 0.5, caretH: Double(box.ascent + box.descent),
            events: events, animStart: merged.map(\.0), animEnd: merged.map(\.1),
            calmStart: calmMerged.map(\.0), calmEnd: calmMerged.map(\.1),
            blinkStop: max(tl.duration, endNewline) + 2, symbols: symbols,
            fastStart: fastMerged.map(\.0), fastEnd: fastMerged.map(\.1),
            caretT: cT, caretDX: cDX, caretD: cD, caretX: cX, caretX0: caretX0, caretMaxD: glideD,
            rowT: rT, rowOldX: rOldX, rowOldRow: rOldRow,
            charFade: fade, motion: motion)
    }

    /// Where the caret sits once everything typed by t has settled: x from the code origin and the
    /// global row. (The original, stepping caret; view() glides between these.)
    static func discreteCaret(_ lines: [Line], _ newlines: [Double], _ t: Double) -> (x: Double, row: Int) {
        let cur = max(0, countUpTo(newlines, t, 0, newlines.count) - 1)
        let line = lines[cur]
        let typed = countUpTo(line.reveals, t, 0, line.reveals.count)
        guard typed > 0 else { return (0, line.firstRow) }
        let gl = line.glyphs[typed - 1]
        return (gl.x + gl.w, line.firstRow + gl.row)
    }

    /// The glided caret x (from the code origin) at t.
    static func caretX(_ p: Prepared, _ t: Double) -> Double {
        glideSum(p.caretT, p.caretDX, p.caretD, p.caretX, p.caretX0, p.caretMaxD, t)
    }

    /// x0 plus every step's delta eased over its duration (steps sorted by time, none longer than maxD).
    static func glideSum(_ T: [Double], _ DX: [Double], _ D: [Double], _ X: [Double], _ x0: Double,
                         _ maxD: Double, _ t: Double) -> Double {
        let n = T.count
        let lo = countUpTo(T, t - maxD, 0, n)
        var x = lo > 0 ? X[lo - 1] : x0
        var k = lo
        while k < n, T[k] <= t {
            x += DX[k] * glide((t - T[k]) / D[k])
            k += 1
        }
        return x
    }

    /// Greedy wrap after a space or an opening "(" (a hard break only inside an over-long word).
    /// Sets x, w (a space that ends a row gets no width) and row. Returns the first glyph of each
    /// row and whether a hard break was needed.
    static func wrap(_ g: inout [Glyph], maxW: Double, indent: Double) -> (rows: [Int], hard: Bool) {
        var rowStarts = [0]
        var hard = false
        var x = 0.0, lastBreak = -1        // a row may end after this glyph
        var i = 0
        for k in g.indices { g[k].w = g[k].full }
        while i < g.count {
            let rs = rowStarts[rowStarts.count - 1]
            if x + g[i].w > maxW, i > rs {
                if lastBreak > rs {
                    if g[lastBreak].kind == .space { g[lastBreak].w = 0 }
                    rowStarts.append(lastBreak + 1)
                    x = indent
                    for k in (lastBreak + 1)..<i { g[k].x = x; x += g[k].w }
                } else {
                    rowStarts.append(i)
                    x = indent
                    hard = true
                }
                lastBreak = -1
                continue
            }
            g[i].x = x
            x += g[i].w
            if g[i].kind == .space || (g[i].kind == .punct && g[i].ch == "(") { lastBreak = i }
            i += 1
        }
        for (r, s) in rowStarts.enumerated() {
            let e = r + 1 < rowStarts.count ? rowStarts[r + 1] : g.count
            for k in s..<e { g[k].row = r }
        }
        return (rowStarts, hard)
    }

    static func piece(_ g: [Glyph], _ a: Int, _ b: Int) -> String {
        var s = ""
        for k in a..<b { if g[k].kind == .chip { s += "  " } else { s.append(g[k].ch) } }
        return s
    }

    static func mergeWindows(_ w: [(Double, Double)]) -> [(Double, Double)] {
        var out: [(Double, Double)] = []
        for x in w.sorted(by: { $0.0 < $1.0 }) {
            if let last = out.last, x.0 <= last.1 { out[out.count - 1].1 = max(last.1, x.1) } else { out.append(x) }
        }
        return out
    }

    // MARK: Time queries (pure)

    /// Number of sorted values <= t in a[lo..<hi].
    static func countUpTo(_ a: [Double], _ t: Double, _ lo: Int, _ hi: Int) -> Int {
        var l = lo, h = hi
        while l < h { let m = (l + h) / 2; if a[m] <= t { l = m + 1 } else { h = m } }
        return l - lo
    }

    static func currentLine(_ p: Prepared, _ t: Double) -> Int {
        max(0, countUpTo(p.newlines, t, 0, p.newlines.count) - 1)
    }

    /// 1 from the word's first keystroke until the next word starts (a hard switch, like syntax
    /// colouring); a word held with nothing after it lingers, then fades.
    static func lit(_ line: Line, _ k: Int, _ t: Double) -> Double {
        let w = line.words[k], cut = line.wordCut[k]
        guard t >= w.start else { return 0 }
        let base = 1 - smoothstep(w.end + holdLit, w.end + holdLit + glowTail, t)
        guard t >= cut else { return base }
        // After the next word starts, the highlight hands over in a short fade instead of a cut.
        return base * (1 - smoothstep(cut, cut + cutFade, t))
    }

    /// The word's highlight just before its cut (to know whether the hand-over fade is visible).
    static func litBase(_ w: LyricWord, _ cut: Double) -> Double {
        cut < w.start ? 0 : 1 - smoothstep(w.end + holdLit, w.end + holdLit + glowTail, cut)
    }

    /// Last discrete change at or before t (typing, newline), for the cursor's blink phase.
    static func lastEvent(_ p: Prepared, _ t: Double) -> Double {
        let n = countUpTo(p.events, t, 0, p.events.count)
        return n > 0 ? p.events[n - 1] : -1e6
    }

    /// Blink opacity `since` seconds after the last keystroke: on for 0.5 s, then off/on every 0.5 s,
    /// each switch a short fade (the hard toggle at rest is unchanged).
    static func blink(_ since: Double) -> Double {
        let idle = since - 0.5
        guard idle >= 0 else { return 1 }
        let ph = idle.truncatingRemainder(dividingBy: 1.0)
        return ph < 0.5 ? 1 - smoothstep(0, blinkFade, ph) : smoothstep(0.5, 0.5 + blinkFade, ph)
    }

    /// Caret opacity: blinking while idle; a keystroke brings a blinked-off caret back with a quick fade.
    static func caretAlpha(_ p: Prepared, _ t: Double, env: StyleEnvironment) -> Double {
        if env.reduceMotion { return 1 }
        let a = typingAlpha(p, countUpTo(p.events, t, 0, p.events.count), t, depth: 0)
        let end = smoothstep(p.blinkStop, p.blinkStop + endFade, t)
        return a + (1 - a) * end
    }

    /// Caret opacity at t counting only the first n events: the wake-up fade starts from whatever
    /// the caret showed just before the keystroke, so it is continuous even for quick bursts.
    static func typingAlpha(_ p: Prepared, _ n: Int, _ t: Double, depth: Int) -> Double {
        guard n > 0 else { return blink(t + 1e6) }
        let last = p.events[n - 1]
        guard t - last < wakeFade, n > 1, depth < 4 else { return blink(t - last) }
        let before = typingAlpha(p, n - 1, last, depth: depth + 1)
        return before + (1 - before) * smoothstep(0, wakeFade, t - last)
    }

    // MARK: Demand

    static func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        let f = countUpTo(p.fastStart, t, 0, p.fastStart.count) - 1
        if f >= 0, t < p.fastEnd[f] { return .animating(fps: 120) }
        let a = countUpTo(p.animStart, t, 0, p.animStart.count) - 1
        if a >= 0, t < p.animEnd[a] { return .animating(fps: 60) }
        // Something starts within a 30 fps frame: wake at its rate now, so it is not shown late.
        if f + 1 < p.fastStart.count, p.fastStart[f + 1] - t < 1.0 / 30 { return .animating(fps: 120) }
        if a + 1 < p.animStart.count, p.animStart[a + 1] - t < 1.0 / 30 { return .animating(fps: 60) }
        let c = countUpTo(p.calmStart, t, 0, p.calmStart.count) - 1
        if c >= 0, t < p.calmEnd[c], !env.reduceMotion { return .animating(fps: 30) }
        var next = Double.infinity
        let e = countUpTo(p.events, t, 0, p.events.count)
        if e < p.events.count { next = min(next, p.events[e]) }
        if f + 1 < p.fastStart.count { next = min(next, p.fastStart[f + 1]) }
        if a + 1 < p.animStart.count { next = min(next, p.animStart[a + 1]) }
        if c + 1 < p.calmStart.count { next = min(next, p.calmStart[c + 1]) }
        if !env.reduceMotion, t < p.blinkStop + endFade {
            let last = lastEvent(p, t)
            // Inside a blink fade, the wake-up fade or the final settle: the caret is fading.
            if t - last < wakeFade || t >= p.blinkStop { return .animating(fps: 60) }
            let idle = t - last - 0.5
            if idle >= 0, idle.truncatingRemainder(dividingBy: 0.5) < blinkFade { return .animating(fps: 60) }
        }
        if !env.reduceMotion, t <= p.blinkStop {
            let last = lastEvent(p, t)
            let idle = t - last - 0.5
            let toggle = idle < 0 ? last + 0.5 : last + 0.5 + ((idle / 0.5).rounded(.down) + 1) * 0.5
            next = min(next, toggle, p.blinkStop + 0.001)
        }
        return .idle(until: next.isFinite ? next : nil)
    }

    // MARK: Drawing

    @MainActor
    static func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas(rendersAsynchronously: false) { ctx, size in
            draw(p, t: t, env: env, ctx: &ctx, size: size)
        }
    }

    static func draw(_ p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext, size: CGSize) {
        let c = env.colors
        let scroll = p.scroll.value(at: t)
        let rowsNow = p.grow.value(at: t)
        let caretF = p.caretRow.value(at: t)
        let fs = p.fontSize, lineH = p.lineH

        // Panel: compact, centred, translucent.
        let panelH = rowsNow * lineH + 2 * p.padV
        let panel = CGRect(x: (size.width - p.panelW) / 2, y: (size.height - panelH) / 2, width: p.panelW, height: panelH)
        let shape = Path(roundedRect: panel, cornerRadius: fs * 0.42, style: .continuous)
        ctx.fill(shape, with: .color(.black.opacity(0.30)))
        ctx.stroke(shape, with: .color(.white.opacity(0.09)), lineWidth: 1)

        var g = ctx
        g.clip(to: shape)
        let top = panel.minY + p.padV
        func yOf(_ row: Double) -> Double { top + (row - scroll + 0.5) * lineH }
        let codeX = panel.minX + p.codeX

        // Current-line band.
        g.fill(Path(CGRect(x: panel.minX, y: yOf(caretF) - lineH / 2, width: panel.width, height: lineH)),
               with: .color(c.text.alpha(0.055).color))

        let cur = currentLine(p, t)
        let keyword = c.secondary.mix(c.text, 0.18)
        let punct = c.secondary
        let callee = c.secondary.mix(c.text, 0.5)
        let numCur = c.text.alpha(0.62), numOld = c.secondary.alpha(0.75)
        let r0 = max(0, Int(scroll.rounded(.down)) - 1)
        let r1 = min(p.rowLine.count - 1, Int((scroll + rowsNow).rounded(.up)))

        func colour(_ kind: Kind, _ line: Line, _ word: Int) -> RGBA {
            switch kind {
            case .lyric: return c.text.mix(c.highlight, lit(line, word, t))
            case .keyword: return keyword
            case .callee: return callee
            default: return punct
            }
        }

        if r0 <= r1 {
            for r in r0...r1 {
                let li = p.rowLine[r]
                guard li <= cur else { break }
                let line = p.lines[li]
                let k = r - line.firstRow
                let row = line.rows[k]
                if k > 0, row.event > t { continue }
                let vis = row.from + countUpTo(line.reveals, t, row.from, row.to)
                // Characters typed less than charFade ago fade in on their own; the rest is one Text.
                let settled = p.charFade > 0 ? row.from + countUpTo(line.reveals, t - p.charFade, row.from, vis) : vis
                let y = yOf(Double(r))
                // Older lines dim; rows leaving the top fade out.
                var alpha = clamp01(Double(r) - scroll + 1)
                var dimK = 0.0
                if li < cur {
                    dimK = smoothstep(p.lines[li + 1].newline, p.lines[li + 1].newline + dimTime, t)
                    alpha *= 1 - dimK * (0.42 + 0.07 * min(max(caretF - Double(r) - 1, 0), 3))
                }
                guard alpha > 0.01 else { continue }
                var rg = g
                rg.opacity = alpha

                if k == 0 {
                    // The number turns from "current" to "old" with the line's dim, and a new one fades in.
                    var numCol = li == cur ? numCur : numOld.mix(numCur, 1 - dimK)
                    if li == cur, p.motion { numCol = numCol.alpha(smoothstep(line.newline, line.newline + numFade, t)) }
                    rg.draw(Text(verbatim: "\(line.number)").font(p.numFont).foregroundStyle(numCol.color),
                            at: CGPoint(x: panel.minX + p.numRight, y: y + fs * 0.06), anchor: .trailing)
                }
                guard vis > row.from else { continue }

                // The row as one Text, coloured by run.
                var text: Text? = nil
                var glows: [(x: Double, s: String, k: Double)] = []
                for run in row.runs where run.from < settled {
                    let s = run.to <= settled ? run.text : piece(line.glyphs, run.from, settled)
                    let col = colour(run.kind, line, run.word)
                    if run.kind == .lyric {
                        let h = lit(line, run.word, t)
                        if h > 0.02 { glows.append((line.glyphs[run.from].x, s, h)) }
                    }
                    let piece = Text(verbatim: s).foregroundStyle(col.color)
                    text = text.map { Text("\($0)\(piece)") } ?? piece
                }
                if let text {
                    rg.draw(text.font(p.font), at: CGPoint(x: codeX + line.glyphs[row.from].x, y: y), anchor: .leading)
                }
                for glow in glows {
                    var gg = rg
                    gg.opacity = alpha * glow.k
                    gg.addFilter(.shadow(color: c.highlight.alpha(0.75).color, radius: fs * 0.28))
                    gg.draw(Text(verbatim: glow.s).font(p.font).foregroundStyle(c.highlight.color),
                            at: CGPoint(x: codeX + glow.x, y: y), anchor: .leading)
                }
                // Freshly typed characters fade in at their cell.
                if settled < vis {
                    for i in settled..<vis {
                        let gl = line.glyphs[i]
                        guard gl.kind != .space, gl.kind != .chip, gl.ch != " " else { continue }
                        let a = smoothstep(0, p.charFade, t - gl.reveal)
                        guard a > 0.004 else { continue }
                        let at = CGPoint(x: codeX + gl.x, y: y)
                        var cg = rg
                        cg.opacity = alpha * a
                        cg.draw(Text(verbatim: String(gl.ch)).font(p.font).foregroundStyle(colour(gl.kind, line, gl.word).color),
                                at: at, anchor: .leading)
                        if gl.kind == .lyric {
                            let h = lit(line, gl.word, t)
                            if h > 0.02 {
                                cg.opacity = alpha * a * h
                                cg.addFilter(.shadow(color: c.highlight.alpha(0.75).color, radius: fs * 0.28))
                                cg.draw(Text(verbatim: String(gl.ch)).font(p.font).foregroundStyle(c.highlight.color),
                                        at: at, anchor: .leading)
                            }
                        }
                    }
                }

                // Inline symbol chips (Codestyle Visual).
                if p.symbols {
                    for chip in line.chips where chip.glyph >= row.from && chip.glyph < vis {
                        drawChip(chip, line: line, p: p, t: t, env: env, ctx: &rg, origin: CGPoint(x: codeX, y: y))
                    }
                }
            }
        }

        // Caret: after the last typed character of the current line, gliding from cell to cell.
        let line = p.lines[cur]
        let typed = countUpTo(line.reveals, t, 0, line.reveals.count)
        let caretRow = line.firstRow + (typed > 0 ? line.glyphs[typed - 1].row : 0)
        let caret = (x: codeX + caretX(p, t), y: yOf(Double(caretRow)))

        // Waiting dots on an empty line (intro, instrumental gap): a slow wave, never a spinner.
        if typed == 0, line.ghostTo > line.ghostFrom, t < line.ghostTo {
            let fade = smoothstep(line.ghostFrom, line.ghostFrom + 0.5, t) * (1 - smoothstep(line.ghostTo - 0.3, line.ghostTo, t))
            if fade > 0.01 {
                for i in 0..<3 {
                    let phase = env.reduceMotion ? 0.5 : 0.5 + 0.5 * sin(2 * Double.pi * (t * 0.7) - Double(i) * 0.9)
                    let rr = fs * (0.075 + 0.02 * phase)
                    let cx = caret.x + p.advance * (1.7 + 0.75 * Double(i))
                    g.fill(Path(ellipseIn: CGRect(x: cx - rr, y: caret.y - rr, width: 2 * rr, height: 2 * rr)),
                           with: .color(c.secondary.mix(c.text, 0.35 * phase).alpha(fade * (0.45 + 0.55 * phase)).color))
                }
            }
        }

        let on = caretAlpha(p, t, env: env)
        if on > 0.004 {
            let ended = env.reduceMotion ? (t > p.blinkStop ? 1 : 0) : smoothstep(p.blinkStop, p.blinkStop + endFade, t)
            func block(_ x: Double, _ y: Double, _ opacity: Double) {
                guard opacity > 0.004 else { return }
                let rect = CGRect(x: x + 1, y: y + p.caretTop, width: p.advance - 1, height: p.caretH)
                var cg = g
                cg.opacity = opacity
                cg.addFilter(.shadow(color: caretColor.alpha(0.7).color, radius: fs * 0.22))
                cg.fill(Path(roundedRect: rect, cornerRadius: fs * 0.06), with: .color(caretColor.color))
            }
            let o = on * (1 - 0.5 * ended)
            // A row change (wrap, newline) crossfades the caret from the row it left to the new one.
            let j = countUpTo(p.rowT, t, 0, p.rowT.count) - 1
            let k = j >= 0 && p.motion ? smoothstep(0, rowFade, t - p.rowT[j]) : 1
            if k < 1 { block(codeX + p.rowOldX[j], yOf(Double(p.rowOldRow[j])), o * (1 - k)) }
            block(caret.x, caret.y, o * k)
        }
    }

    static func drawChip(_ chip: Chip, line: Line, p: Prepared, t: Double, env: StyleEnvironment,
                         ctx: inout GraphicsContext, origin: CGPoint) {
        let gl = line.glyphs[chip.glyph]
        let c = env.colors
        let age = t - gl.reveal
        let pop = env.reduceMotion ? 1 : 0.55 + 0.45 * Ease.outBack(age / popTime, 2.2)
        let h = line.words.indices.contains(chip.word) ? lit(line, chip.word, t) : 0
        let inset = p.advance * 0.14
        let w = gl.w - 2 * inset, hgt = p.fontSize * 0.98
        let center = CGPoint(x: origin.x + gl.x + gl.w / 2, y: origin.y)
        var cg = ctx
        cg.translateBy(x: center.x, y: center.y)
        cg.scaleBy(x: pop, y: pop)
        cg.opacity = smoothstep(0, 0.08, age)
        let r = CGRect(x: -w / 2, y: -hgt / 2, width: w, height: hgt)
        let chipShape = Path(roundedRect: r, cornerRadius: p.fontSize * 0.2, style: .continuous)
        cg.fill(chipShape, with: .color(c.secondary.alpha(0.32).mix(c.highlight.alpha(0.3), h).color))
        cg.stroke(chipShape, with: .color(c.secondary.mix(c.highlight, h).alpha(0.75).color), lineWidth: max(0.5, p.fontSize * 0.03))
        cg.draw(Text(Image(systemName: chip.symbol)).font(p.glyphFont).foregroundStyle(c.text.mix(c.highlight, h).color),
                at: .zero, anchor: .center)
    }
}
