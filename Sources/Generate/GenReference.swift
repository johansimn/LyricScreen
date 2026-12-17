import Foundation

// Pure reference-lyrics alignment for the on-device generator.
//
// When LRCLIB has plain (unsynchronized) lyrics for a song, those words are right but have no
// timing; the local recognizer has timing but mishears words. This file keeps the reference's
// exact words, spelling, punctuation and line breaks, and takes the timing from the recognized
// words aligned to them as anchors. Missing or misheard words are interpolated between anchors
// at the local singing pace. No audio, Speech framework or main actor: tools/gentest tests it.

enum GenText {
    /// Case-, width- and accent-insensitive comparison form: letters and digits only.
    static func norm(_ s: String) -> String {
        let folded = s.lowercased().folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
        var out = ""
        out.reserveCapacity(folded.count)
        for scalar in folded.unicodeScalars where CharacterSet.alphanumerics.contains(scalar) {
            out.unicodeScalars.append(scalar)
        }
        return out
    }

    static let sectionHeads: Set<String> = [
        "verse", "chorus", "hook", "bridge", "intro", "outro", "pre", "post", "refrain",
        "interlude", "instrumental", "break", "breakdown", "solo", "guitar", "spoken",
        "part", "section", "skit", "drop", "sample", "repeat", "ending",
    ]

    /// `[Verse 1]`, `[Chorus: Artist]`, `(Bridge)` and similar section labels are not sung.
    static func isSectionHeader(_ line: String) -> Bool {
        let s = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.count >= 2, (s.hasPrefix("[") && s.hasSuffix("]")) || (s.hasPrefix("(") && s.hasSuffix(")")) else { return false }
        let inner = s.dropFirst().dropLast().trimmingCharacters(in: .whitespaces).lowercased()
        let head = inner.split(whereSeparator: { $0.isWhitespace || $0 == ":" || $0 == "-" || $0 == "/" }).first.map(String.init) ?? ""
        return sectionHeads.contains(head)
    }

    static let stopWords: Set<String> = [
        "the", "and", "you", "that", "with", "for", "have", "this", "not", "are", "but", "was",
        "all", "they", "from", "your", "when", "what", "out", "can", "like", "just", "know",
        "get", "got", "one", "now", "come", "let", "its", "it's", "don't", "dont", "i'm", "im",
        "gonna", "wanna", "yeah", "oh", "ah", "whoa", "hey", "baby",
    ]

    /// Contextual hints for the recognizer: song metadata plus distinctive reference words.
    /// Ordinary words are left out so the language model is nudged, not overridden.
    static func biasTerms(title: String, artist: String, album: String, reference: [String],
                          limit: Int = 48) -> [String] {
        var terms: [String] = []
        var seen = Set<String>()
        func add(_ raw: String) {
            let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let n = norm(t)
            guard t.count >= 2, t.count <= 48, n.count >= 2, !stopWords.contains(n), seen.insert(n).inserted else { return }
            terms.append(t)
        }
        add(title)
        for part in artist.split(whereSeparator: { ",&/".contains($0) }) { add(String(part)) }
        add(album)
        var counts: [String: (display: String, count: Int)] = [:]
        for line in reference {
            for raw in line.split(whereSeparator: \.isWhitespace) {
                let piece = raw.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
                let n = norm(piece)
                guard piece.count >= 5, n.count >= 4, !stopWords.contains(n) else { continue }
                counts[n, default: (piece, 0)].count += 1
            }
        }
        // Rare words are the most useful hints; keep original spelling.
        let ranked = counts.values.sorted {
            if $0.count != $1.count { return $0.count < $1.count }
            return $0.display.count > $1.display.count
        }
        for entry in ranked where terms.count < limit { add(entry.display) }
        return terms
    }
}

struct GenReference: Sendable {
    struct Token: Sendable {
        var text: String        // display text, trailing space kept (concatenates to the line)
        var norm: String
        var weight: Double      // syllable-ish weight from WordTimingEstimator
        var pause: Double
    }

    struct Line: Sendable {
        var text: String
        var tokens: [Token]
    }

    let lines: [Line]
    let tokens: [Token]
    let lineOfToken: [Int]

    var tokenCount: Int { tokens.count }

    init?(lines raw: [String]) {
        var parsed: [Line] = []
        var flat: [Token] = []
        var owners: [Int] = []
        for rawLine in raw {
            let cleaned = rawLine.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !cleaned.isEmpty, !GenText.isSectionHeader(cleaned) else { continue }
            let rawTokens = WordTimingEstimator.tokenize(cleaned)
            guard !rawTokens.isEmpty else { continue }
            var toks: [Token] = []
            var prefix = ""
            for t in rawTokens {
                let n = GenText.norm(t.text)
                if n.isEmpty {
                    prefix += t.text
                    continue
                }
                toks.append(Token(text: prefix + t.text, norm: n, weight: max(t.weight, 0.4), pause: t.pause))
                prefix = ""
            }
            if !prefix.isEmpty, !toks.isEmpty {
                toks[toks.count - 1].text += prefix
            }
            guard !toks.isEmpty else { continue }
            let lineIndex = parsed.count
            parsed.append(Line(text: cleaned, tokens: toks))
            for t in toks { flat.append(t); owners.append(lineIndex) }
        }
        guard !flat.isEmpty else { return nil }
        lines = parsed
        tokens = flat
        lineOfToken = owners
    }
}

enum ReferenceAligner {
    struct Result: Sendable {
        var lines: [LyricLine]
        var anchors: Int
        var tokenCount: Int
    }

    private struct Atom: Sendable {
        var norm: String
        var start: Double
        var end: Double
    }

    private struct Hit {
        var atom: Int
        var cost: Double
    }

    private struct Anchor {
        var index: Int
        var start: Double
        var end: Double
    }

    /// Aligns reference tokens to recognized words and returns canonical reference lines with
    /// timings from the recognized anchors. Returns nil when too little matches to trust it.
    static func timed(reference: [String], recognized: [GenWord], duration: Double,
                      rules: LineSegmenter.Rules = .init()) -> Result? {
        guard let ref = GenReference(lines: reference), duration.isFinite, duration > 1,
              recognized.count >= 4 else { return nil }
        let atoms = hypAtoms(recognized, duration: duration)
        guard !atoms.isEmpty else { return nil }
        let hits = align(ref.tokens, atoms)
        guard !hits.isEmpty else { return nil }

        let n = ref.tokens.count
        let minAnchors = n <= 8 ? max(2, n / 2) : 4
        let minShare = n <= 12 ? 0.4 : 0.18
        guard hits.count >= minAnchors, Double(hits.count) >= Double(n) * minShare else { return nil }

        var rawAnchors: [Anchor] = []
        for index in 0..<n {
            guard let hit = hits[index] else { continue }
            let atom = atoms[hit.atom]
            let s = atom.start, e = max(atom.end, atom.start + 0.04)
            guard s.isFinite, e.isFinite, s >= 0, s < duration - 0.01 else { continue }
            if let previous = rawAnchors.last, s <= previous.start + 0.025 { continue }
            rawAnchors.append(Anchor(index: index, start: s, end: min(e, duration)))
        }
        guard rawAnchors.count >= minAnchors,
              Double(rawAnchors.count) >= Double(n) * minShare else { return nil }

        // Seconds per syllable-ish weight from the anchored words themselves.
        var rates: [Double] = []
        for a in rawAnchors {
            let d = a.end - a.start
            let w = ref.tokens[a.index].weight
            if d > 0.02, d < 3.5, w > 0 { rates.append(d / w) }
        }
        rates.sort()
        let unit = rates.isEmpty ? 0.34 : min(0.72, max(0.13, rates[rates.count / 2]))

        var starts = [Double?](repeating: nil, count: n)
        var fills = [Double?](repeating: nil, count: n)
        for a in rawAnchors {
            let tok = ref.tokens[a.index]
            let maxDur = max(0.18, min(2.6, tok.weight * unit * 2.2 + 0.18))
            starts[a.index] = a.start
            fills[a.index] = max(0.04, min(a.end - a.start, maxDur))
        }

        func natural(_ i: Int, _ withPause: Bool) -> Double {
            let t = ref.tokens[i]
            return t.weight * unit + (withPause ? t.pause * unit : 0)
        }

        /// Places unanchored tokens in `range`. Large gaps anchor the run to the next word;
        /// ordinary gaps share the window by syllable weight.
        func fill(_ range: Range<Int>, lo: Double, hi: Double, alignEnd: Bool) {
            guard !range.isEmpty else { return }
            var compact = 0.0
            let last = range.upperBound - 1
            for i in range { compact += natural(i, i < last) }
            compact = max(compact, 0.05 * Double(range.count))
            let span = max(0, hi - lo)
            var t = lo
            if span > compact * 1.75 {
                t = alignEnd ? max(lo, hi - compact) : lo
                for i in range {
                    starts[i] = min(max(t, 0), max(0, hi - 0.01))
                    fills[i] = max(0.04, natural(i, i < last))
                    t += natural(i, i < last)
                }
            } else if span > 0.001 {
                var units = 0.0
                for i in range { units += max(0.05, natural(i, i < last)) }
                var spent = 0.0
                for i in range {
                    let w = max(0.05, natural(i, i < last))
                    starts[i] = min(max(lo + span * (spent / units), 0), max(0, hi - 0.01))
                    fills[i] = max(0.02, span * (w / units) * 0.9)
                    spent += w
                }
            } else {
                for i in range {
                    starts[i] = min(max(t, 0), max(0, hi - 0.01))
                    fills[i] = 0.04
                    t += 0.02
                }
            }
        }

        if let first = rawAnchors.first, first.index > 0 {
            fill(0..<first.index, lo: 0, hi: first.start, alignEnd: true)
        }
        if rawAnchors.count >= 2 {
            for k in 0..<(rawAnchors.count - 1) {
                let a = rawAnchors[k], b = rawAnchors[k + 1]
                guard b.index > a.index + 1 else { continue }
                let lo = a.start + (fills[a.index] ?? 0.04)
                fill((a.index + 1)..<b.index, lo: min(lo, b.start), hi: b.start, alignEnd: true)
            }
        }
        if let last = rawAnchors.last, last.index + 1 < n {
            let lo = last.start + (fills[last.index] ?? 0.04)
            fill((last.index + 1)..<n, lo: min(lo, duration), hi: duration, alignEnd: false)
        }

        // Materialize strictly increasing, in-range tokens. Tokens that cannot fit before the
        // end of the track are dropped; they have no timing evidence anyway.
        var placed: [(refIndex: Int, start: Double, end: Double)] = []
        for i in 0..<n {
            guard let raw = starts[i], raw.isFinite else { continue }
            let start = max(raw, (placed.last?.start ?? -0.02) + 0.015)
            guard start >= 0, start < duration - 0.01 else { continue }
            let endCap = min(duration, start + max(0.04, fills[i] ?? 0.08))
            if let last = placed.last, endCap <= last.start + 0.005 { continue }
            placed.append((i, start, endCap))
        }
        guard placed.count >= minAnchors else { return nil }
        for i in placed.indices.dropLast() {
            let nextStart = placed[i + 1].start
            if placed[i].end > nextStart { placed[i].end = max(placed[i].start + 0.02, nextStart) }
        }
        if let last = placed.indices.last {
            placed[last].end = min(duration, max(placed[last].start + 0.04, placed[last].end))
        }

        // Rebuild lines from the reference's own line breaks and punctuation.
        var groups = [[(Int, Double, Double)]](repeating: [], count: ref.lines.count)
        for p in placed {
            let li = ref.lineOfToken[p.refIndex]
            groups[li].append((p.refIndex, p.start, p.end))
        }
        groups = groups.filter { !$0.isEmpty }
        guard !groups.isEmpty else { return nil }

        var lines: [LyricLine] = []
        for g in groups {
            var words: [LyricWord] = []
            words.reserveCapacity(g.count)
            for (k, entry) in g.enumerated() {
                var text = ref.tokens[entry.0].text
                if k == g.count - 1 { text = text.trimmingCharacters(in: .whitespaces) }
                words.append(LyricWord(text: text, start: entry.1, end: entry.2))
            }
            let text = words.map(\.text).joined()
            let firstStart = g[0].1
            let lastEnd = max(g[g.count - 1].2, g[g.count - 1].1 + 0.04)
            if let prev = lines.last, !prev.isBreak, let prevEnd = prev.words.last?.end,
               firstStart - prevEnd > rules.breakAfter {
                lines.append(LyricLine(start: prevEnd + 0.6, end: firstStart, text: "", words: [], timing: .source))
            }
            lines.append(LyricLine(start: firstStart, end: lastEnd + 0.6, text: text, words: words, timing: .source))
        }
        for i in lines.indices.dropLast() { lines[i].end = lines[i + 1].start }
        if let last = lines.indices.last {
            lines[last].end = min(duration, max(lines[last].end, (lines[last].words.last?.end ?? lines[last].start) + 0.6))
        }
        return Result(lines: lines, anchors: rawAnchors.count, tokenCount: n)
    }

    // MARK: Alignment

    private static func isCJK(_ ch: Character) -> Bool {
        guard let v = ch.unicodeScalars.first?.value else { return false }
        return (0x3040...0x30FF).contains(v) || (0x3400...0x9FFF).contains(v) || (0xAC00...0xD7AF).contains(v)
            || (0xF900...0xFAFF).contains(v)
    }

    /// Recognized words as one atom per comparison token. CJK words (written without spaces)
    /// are split per character with the word's time range shared between them, matching how
    /// the reference tokenizer splits CJK lines.
    private static func hypAtoms(_ words: [GenWord], duration: Double) -> [Atom] {
        var atoms: [Atom] = []
        for w in words {
            let s = max(0, w.start)
            let e = min(duration, max(w.end, s + 0.04))
            guard s.isFinite, e.isFinite, e > s, s < duration else { continue }
            let cjk = w.text.filter(isCJK)
            let norm = GenText.norm(w.text)
            guard !norm.isEmpty else { continue }
            if cjk.count >= 2, norm.count == cjk.count {
                let chars = Array(norm)
                let share = (e - s) / Double(chars.count)
                for (k, ch) in chars.enumerated() {
                    atoms.append(Atom(norm: String(ch), start: s + share * Double(k), end: s + share * Double(k + 1)))
                }
            } else {
                atoms.append(Atom(norm: norm, start: s, end: e))
            }
        }
        return atoms
    }

    private static func align(_ ref: [GenReference.Token], _ hyp: [Atom]) -> [Int: Hit] {
        let n = ref.count, m = hyp.count
        guard n > 0, m > 0 else { return [:] }
        let cols = m + 1
        let delCost: Float = 1.0
        let insCost: Float = 0.85
        var dp = [Float](repeating: 0, count: (n + 1) * cols)
        var back = [UInt8](repeating: 0, count: (n + 1) * cols)   // 0 diag, 1 ref deletion (up), 2 hyp insertion (left)
        for i in 1...n { dp[i * cols] = Float(i) * delCost; back[i * cols] = 1 }
        for j in 1...m { dp[j] = Float(j) * insCost; back[j] = 2 }
        for i in 1...n {
            let r = ref[i - 1]
            for j in 1...m {
                let up = dp[(i - 1) * cols + j] + delCost
                let left = dp[i * cols + j - 1] + insCost
                var best = up
                var op: UInt8 = 1
                if left < best { best = left; op = 2 }
                let h = hyp[j - 1]
                var sub: Float?
                if r.norm == h.norm {
                    sub = 0
                } else if let sim = fuzzySimilarity(r.norm, h.norm) {
                    sub = 0.25 + 0.55 * Float(1 - sim)
                }
                if let sub {
                    let diag = dp[(i - 1) * cols + j - 1] + sub
                    if diag <= best { best = diag; op = 0 }
                }
                dp[i * cols + j] = best
                back[i * cols + j] = op
            }
        }
        var hits: [Int: Hit] = [:]
        var i = n, j = m
        while i > 0 || j > 0 {
            if i > 0, j > 0, back[i * cols + j] == 0 {
                let cost = Double(dp[i * cols + j] - dp[(i - 1) * cols + j - 1])
                hits[i - 1] = Hit(atom: j - 1, cost: cost)
                i -= 1; j -= 1
            } else if i > 0, j == 0 || back[i * cols + j] == 1 {
                i -= 1
            } else {
                j -= 1
            }
        }
        return hits
    }

    /// Returns similarity when two words are close enough to be a misheard spelling rather than
    /// unrelated words. Cheap pre-checks keep the full edit distance off almost every pair.
    static func fuzzySimilarity(_ a: String, _ b: String) -> Double? {
        let la = a.count, lb = b.count
        guard la > 0, lb > 0 else { return nil }
        let maxL = max(la, lb)
        if abs(la - lb) > max(2, maxL / 3) { return nil }
        let aa = Array(a), bb = Array(b)
        let firstSame = aa[0] == bb[0], lastSame = aa[la - 1] == bb[lb - 1]
        let contains = a.contains(b) || b.contains(a)
        if !firstSame && !lastSame && !contains && la > 2 && lb > 2 { return nil }
        let chars = Set(bb)
        guard aa.contains(where: { chars.contains($0) }) else { return nil }
        let cutoff = Int(Double(maxL) * 0.45)
        let d = editDistance(aa, bb, cutoff: cutoff)
        if d <= cutoff {
            let sim = 1 - Double(d) / Double(maxL)
            if sim >= 0.62 { return sim }
        }
        // Spellings that sound the same (night/nite, knight/night, thru/through-ish) are the
        // most common mishearings and can differ by more than a typo's edit distance.
        if la >= 3, lb >= 3 {
            let ka = soundKey(a), kb = soundKey(b)
            if ka.count >= 2, ka == kb { return 0.7 }
        }
        return nil
    }

    /// Small English-leaning sound key for fuzzy word matching (silent gh, ph, ck, kn, soft c,
    /// final silent e, doubled letters).
    static func soundKey(_ s: String) -> String {
        let cs = Array(s)
        var out: [Character] = []
        var i = 0
        while i < cs.count {
            let c = cs[i]
            if i + 1 < cs.count {
                let n = cs[i + 1]
                if c == "p" && n == "h" { out.append("f"); i += 2; continue }
                if c == "g" && n == "h" { i += 2; continue }
                if c == "c" && n == "k" { out.append("k"); i += 2; continue }
                if c == "k" && n == "n" { if i == 0 { out.append("n") }; i += 2; continue }
            }
            if c == "c", i + 1 < cs.count, "eiy".contains(cs[i + 1]) {
                out.append("s"); i += 1; continue
            }
            out.append(c); i += 1
        }
        if out.count > 3, out.last == "e" { out.removeLast() }
        var collapsed: [Character] = []
        for c in out where collapsed.last != c { collapsed.append(c) }
        return String(collapsed)
    }

    private static func editDistance(_ a: [Character], _ b: [Character], cutoff: Int) -> Int {
        let n = a.count, m = b.count
        if abs(n - m) > cutoff { return max(n, m) }
        if n == 0 { return m }
        if m == 0 { return n }
        var prev = Array(0...m)
        var cur = [Int](repeating: 0, count: m + 1)
        for i in 1...n {
            cur[0] = i
            var rowMin = i
            for j in 1...m {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                rowMin = min(rowMin, cur[j])
            }
            if rowMin > cutoff { return max(n, m) }
            swap(&prev, &cur)
        }
        return prev[m]
    }
}

extension GenReference {
    /// Display only. The provider keeps its unsynced text for later alignment with audio.
    func estimatedLines(duration: Double) -> [LyricLine] {
        guard duration.isFinite, duration > 0, !lines.isEmpty else { return [] }
        let intro = min(5.0, duration * 0.035)
        let finish = duration - min(3.0, duration * 0.02)
        let weights = lines.map { line in
            1.5 + line.tokens.reduce(0.0) { $0 + $1.weight + $1.pause }
        }
        let total = weights.reduce(0, +)
        var spent = 0.0
        let estimator = WordTimingEstimator()
        return lines.enumerated().map { index, line in
            let start = intro + (finish - intro) * (spent / total)
            spent += weights[index]
            let end = intro + (finish - intro) * (spent / total)
            let tokens = line.tokens.map { WordTimingEstimator.Token(text: $0.text, weight: $0.weight, pause: $0.pause) }
            let words = estimator.distribute(tokens, from: start, to: end, cap: .infinity,
                                              fraction: 0.97, lastBonus: 1.5)
            return LyricLine(start: start, end: end, text: line.text, words: words, timing: .estimated)
        }
    }
}
