import Foundation

// Pure timing logic of the lyrics generator: recognized words -> onset-snapped words -> lyric lines.
// No audio, no Speech framework, no main actor: tools/gentest runs this exact code offline.

/// One recognized word. `start`/`end` are in whatever timeline the caller works in (the transcriber
/// emits capture seconds; the generator maps them to source song time before segmenting).
struct GenWord: Codable, Sendable, Equatable {
    var text: String          // as recognized, punctuation kept, no surrounding spaces
    var start: Double
    var end: Double
    var confidence: Double = 1
}

/// Converts recognizer fragments to monotonic word cues, including fragments with no time attribute.
enum TranscriptTiming {
    struct Fragment {
        let text: String
        let range: Range<Double>?
        let confidence: Double
    }

    static func words(_ fragments: [Fragment], in result: Range<Double>) -> [GenWord] {
        let fallbackStep = 0.14
        var words: [GenWord] = []
        var pending: [Fragment] = []
        var cursor = result.lowerBound
        var index = 0
        while index < fragments.count {
            let fragment = fragments[index]
            index += 1
            guard let range = fragment.range else { pending.append(fragment); continue }
            var start = max(cursor, range.lowerBound)
            if start > cursor {
                append(pending, start: cursor, end: start, to: &words)
                pending.removeAll(keepingCapacity: true)
                cursor = start
            } else if !pending.isEmpty {
                // Untimed words with no gap before this run: give them a short ordered slot
                // instead of dropping them, and keep the timed run after them.
                let span = min(max(0.05, fallbackStep * Double(pending.count)), max(0.05, result.upperBound - cursor - 0.02))
                append(pending, start: cursor, end: cursor + span, to: &words)
                pending.removeAll(keepingCapacity: true)
                cursor += span
                start = max(start, cursor)
            }
            pending.append(fragment)
            while index < fragments.count, fragments[index].range == range {
                pending.append(fragments[index])
                index += 1
            }
            let next = fragments[index...].first(where: { $0.range != nil })?.range?.lowerBound
            let upper: Double
            if range.upperBound > start {
                upper = max(range.upperBound, start + fallbackStep)
            } else if next == nil {
                // A single zero-duration run falls back to the whole result span.
                upper = max(start + 0.04, result.upperBound)
            } else {
                upper = start + fallbackStep
            }
            let end = next.map { min(max(start + 0.04, upper), max(start + 0.04, $0)) } ?? upper
            append(pending, start: start, end: max(end, start + 0.04), to: &words)
            pending.removeAll(keepingCapacity: true)
            cursor = max(cursor, max(end, start + 0.04))
        }
        if !pending.isEmpty {
            let span = min(fallbackStep * Double(pending.count), max(0.05, result.upperBound - cursor))
            append(pending, start: cursor, end: max(cursor + 0.04, cursor + span), to: &words)
        }
        return words
    }

    private static func append(_ fragments: [Fragment], start: Double, end: Double, to words: inout [GenWord]) {
        let tokens = fragments.flatMap { fragment in
            fragment.text.split(whereSeparator: \.isWhitespace).map { part in
                (text: String(part), confidence: fragment.confidence,
                 punctuation: part.unicodeScalars.allSatisfy { CharacterSet.punctuationCharacters.contains($0) })
            }
        }
        let weight = tokens.reduce(0) { $0 + ($1.punctuation ? 0 : $1.text.count) }
        let displayWeight = max(weight, 1)
        let span = max(end - start, 0.04)
        let secondsPerCharacter = span / Double(displayWeight)
        var time = start
        for token in tokens {
            if token.punctuation {
                if !words.isEmpty { words[words.count - 1].text += token.text }
            } else {
                let next = time + secondsPerCharacter * Double(token.text.count)
                if next > time {
                    words.append(GenWord(text: token.text, start: time, end: min(end, next), confidence: token.confidence))
                    time = next
                }
            }
        }
    }
}

/// The vocal-onset curve (VocalOnsets frames, ~100 per second) in the words' timeline.
struct OnsetCurve: Sendable {
    private(set) var times: [Double] = []
    private(set) var values: [Float] = []

    mutating func append(time: Double, value: Float) {
        // Frames arrive in order; a reset of the detector can repeat a little time: keep it monotonic.
        if let last = times.last, time <= last { return }
        times.append(time)
        values.append(value)
    }

    /// Drop frames before `time` (memory bound for long sessions).
    mutating func trim(before time: Double) {
        let i = index(atOrAfter: time)
        guard i > 0 else { return }
        times.removeFirst(i)
        values.removeFirst(i)
    }

    var isEmpty: Bool { times.isEmpty }
    var end: Double { times.last ?? -.infinity }

    func index(atOrAfter t: Double) -> Int {
        var lo = 0, hi = times.count
        while lo < hi { let mid = (lo + hi) / 2; if times[mid] < t { lo = mid + 1 } else { hi = mid } }
        return lo
    }

    /// Largest value in [a, b].
    func maximum(_ a: Double, _ b: Double) -> Float {
        var m: Float = 0
        var i = index(atOrAfter: a)
        while i < times.count, times[i] <= b { m = max(m, values[i]); i += 1 }
        return m
    }

    /// Local maxima (strictly above the frames 20 ms either side) in [a, b]. Peak times are refined
    /// to sub-frame resolution with the vertex of the parabola through the peak and its neighbours.
    func peaks(_ a: Double, _ b: Double) -> [(time: Double, value: Float)] {
        var out: [(Double, Float)] = []
        var i = max(index(atOrAfter: a), 2)
        while i < times.count - 2, times[i] <= b {
            let v = values[i]
            if v > 0, v >= values[i - 1], v >= values[i - 2], v > values[i + 1], v >= values[i + 2] {
                var t = times[i]
                if v > values[i - 1], v > values[i + 1] {
                    let va = Double(values[i - 1]), vb = Double(v), vc = Double(values[i + 1])
                    let denom = va - 2 * vb + vc
                    if denom < -1e-9 {
                        let delta = min(max(0.5 * (va - vc) / denom, -0.5), 0.5)
                        t += delta * (times[i + 1] - times[i - 1]) / 2
                    }
                }
                out.append((t, v))
            }
            i += 1
        }
        return out
    }
}

enum OnsetSnapper {
    /// Recognizer word starts sit on a ~60 ms grid and are off by up to ~0.3 s (gentest: median
    /// ~0.1 s early, p95 ~0.3 s), more than half a word, so snapping each word to its nearest onset
    /// alone often grabs the neighbour's. Instead the words are aligned to the vocal-onset peaks as
    /// a sequence (Viterbi): each word takes one clear peak within `window` of its biased start, or
    /// none (keeps its own time); starts strictly increase, at least `minGap` apart, no peak used
    /// twice. Cost per word: (dt / sigma)^2 / 2 minus log of the peak's relative strength; "none"
    /// costs a constant. `after`: the previous word's start (results are snapped one by one).
    /// Each end follows its start's shift and never passes the next word's start.
    static func snap(_ words: [GenWord], onsets: OnsetCurve, window: Double = 0.25, bias: Double = 0,
                     after: Double = -.infinity, sigma: Double = 0.12, minGap: Double = 0.06) -> [GenWord] {
        guard !words.isEmpty else { return words }
        let noneCost = 2.2
        struct Cand { var time: Double; var cost: Double }
        var cands: [[Cand]] = []
        for w in words {
            let s = w.start + bias
            var list = [Cand(time: s, cost: noneCost)]
            if !onsets.isEmpty, window > 0 {
                let context = onsets.maximum(s - 1.5, s + 1.5)
                let floor = max(0.25 * context, 1e-4)
                for p in onsets.peaks(s - window, s + window) where p.value >= floor {
                    let z = (p.time - s) / sigma
                    list.append(Cand(time: p.time, cost: 0.5 * z * z - log(Double(p.value / context))))
                }
            }
            cands.append(list)
        }
        // DP: best[i][k] = least total cost with word i at candidate k.
        var best: [[Double]] = [], from: [[Int]] = []
        for i in words.indices {
            var row = [Double](repeating: .infinity, count: cands[i].count)
            var back = [Int](repeating: -1, count: cands[i].count)
            for (k, c) in cands[i].enumerated() {
                if i == 0 {
                    if c.time >= after + minGap || k == 0 { row[k] = c.cost }
                    continue
                }
                for (j, p) in cands[i - 1].enumerated() where best[i - 1][j] < .infinity {
                    // "none" candidates may sit closer (they are shifted into order afterwards).
                    let ok = c.time >= p.time + minGap || (k == 0 && c.time > p.time - 0.5)
                    if ok, best[i - 1][j] + c.cost < row[k] { row[k] = best[i - 1][j] + c.cost; back[k] = j }
                }
                if row[k] == .infinity, k == 0 {      // never strand: "none" always reachable
                    let j = best[i - 1].indices.min { best[i - 1][$0] < best[i - 1][$1] }!
                    row[k] = best[i - 1][j] + c.cost; back[k] = j
                }
            }
            best.append(row); from.append(back)
        }
        var pick = [Int](repeating: 0, count: words.count)
        pick[words.count - 1] = best[words.count - 1].indices.min { best[words.count - 1][$0] < best[words.count - 1][$1] }!
        for i in stride(from: words.count - 1, to: 0, by: -1) { pick[i - 1] = max(from[i][pick[i]], 0) }

        var out = words
        for i in out.indices {
            let start = cands[i][pick[i]].time
            let shift = start - words[i].start
            out[i].start = start
            out[i].end = max(words[i].end + shift, start + 0.06)
        }
        if out[0].start < after + 0.04 { out[0].start = after + 0.04; out[0].end = max(out[0].end, out[0].start + 0.06) }
        for i in out.indices.dropFirst() where out[i].start < out[i - 1].start + 0.04 {
            out[i].start = out[i - 1].start + 0.04
            out[i].end = max(out[i].end, out[i].start + 0.06)
        }
        for i in out.indices.dropLast() where out[i].end > out[i + 1].start {
            out[i].end = max(out[i + 1].start, out[i].start + 0.02)
        }
        return out
    }
}

enum LineSegmenter {
    struct Rules: Sendable {
        var pause = 0.5            // a silence this long between words ends a line
        var heldGap = 1.1          // start-to-start this long (a held note / breath) also ends one
        var maxWords = 8
        var minWordsForComma = 3
        var breakAfter = 3.5       // an instrumental gap this long gets an empty (break) line
    }

    /// Lyric lines in the words' timeline. Deterministic and local: appending words never changes
    /// lines that end more than `maxWords` words before the end, so re-segmenting a growing list
    /// keeps earlier lines stable.
    static func lines(_ words: [GenWord], rules: Rules = Rules()) -> [LyricLine] {
        var groups: [[GenWord]] = []
        var current: [GenWord] = []
        for w in words where !w.text.isEmpty {
            if let last = current.last {
                let gap = w.start - last.end
                let interval = w.start - last.start
                let punct = last.text.last.map { ".!?;:…".contains($0) } ?? false
                let comma = last.text.last.map { ",—–".contains($0) } ?? false
                if gap > rules.pause || interval > rules.heldGap || punct || (comma && current.count >= rules.minWordsForComma) {
                    groups.append(current); current = []
                }
            }
            current.append(w)
            if current.count > rules.maxWords {
                // Too long: split at the most natural point among words 4...maxWords (the longest
                // start-to-start step, a comma counting extra), the rest starts the next line.
                var bestK = rules.maxWords, bestScore = -Double.infinity
                for k in max(rules.maxWords / 2, 1)...rules.maxWords {
                    var score = current[k].start - current[k - 1].start
                    if current[k - 1].text.last.map({ ",—–".contains($0) }) ?? false { score += 0.5 }
                    if score > bestScore { bestScore = score; bestK = k }
                }
                groups.append(Array(current[..<bestK]))
                current = Array(current[bestK...])
            }
        }
        if !current.isEmpty { groups.append(current) }

        var lines: [LyricLine] = []
        for (gi, g) in groups.enumerated() {
            let ws = g.enumerated().map { j, w in
                LyricWord(text: j + 1 < g.count ? w.text + " " : w.text, start: w.start, end: w.end)
            }
            let text = ws.map(\.text).joined()
            let nextStart = gi + 1 < groups.count ? groups[gi + 1][0].start : nil
            let lastEnd = g.last!.end
            if let prev = lines.last, !prev.isBreak, let prevEnd = prev.words.last?.end, g[0].start - prevEnd > rules.breakAfter {
                lines.append(LyricLine(start: prevEnd + 0.6, end: g[0].start, text: "", words: [], timing: .source))
            }
            let end = nextStart.map { min($0, max(lastEnd + 0.6, $0 - rules.breakAfter)) } ?? lastEnd + 0.6
            lines.append(LyricLine(start: g[0].start, end: max(end, lastEnd), text: text, words: ws, timing: .source))
        }
        // A line is current until the next one starts (a break line takes over in long gaps).
        for i in lines.indices.dropLast() { lines[i].end = lines[i + 1].start }
        return lines
    }
}

/// Word-error rate and alignment helpers (harness and diagnostics).
enum WordMatch {
    static func normalize(_ s: String) -> String {
        let folded = s.lowercased().folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
        return String(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == "'" }
            .map(Character.init)).replacingOccurrences(of: "'", with: "")
    }

    /// Levenshtein alignment of reference and hypothesis tokens: (substitutions + deletions +
    /// insertions) and the matched index pairs (equal tokens only).
    static func align(_ ref: [String], _ hyp: [String]) -> (errors: Int, pairs: [(Int, Int)]) {
        let r = ref.map(normalize), h = hyp.map(normalize)
        let n = r.count, m = h.count
        var d = [[Int]](repeating: [Int](repeating: 0, count: m + 1), count: n + 1)
        for i in 0...n { d[i][0] = i }
        for j in 0...m { d[0][j] = j }
        if n > 0 && m > 0 {
            for i in 1...n { for j in 1...m {
                d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (r[i - 1] == h[j - 1] ? 0 : 1))
            } }
        }
        var pairs: [(Int, Int)] = []
        var i = n, j = m
        while i > 0 && j > 0 {
            if d[i][j] == d[i - 1][j - 1] + (r[i - 1] == h[j - 1] ? 0 : 1) {
                if r[i - 1] == h[j - 1] { pairs.append((i - 1, j - 1)) }
                i -= 1; j -= 1
            } else if d[i][j] == d[i - 1][j] + 1 { i -= 1 } else { j -= 1 }
        }
        return (d[n][m], pairs.reversed())
    }
}
