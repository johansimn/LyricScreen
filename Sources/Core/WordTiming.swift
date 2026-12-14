import Foundation

/// Turns line-timed lyrics into word-timed ones.
///
/// Each word gets a weight (syllables + a little for length); punctuation adds a pause after the
/// word. The line's time window (its start to the next line's start) is shared out by weight, the
/// last word getting a large bonus (held note + breath), but never slower than 1.2x the song's
/// median pace: when a line is followed by a long instrumental gap the words are sung at a normal
/// pace and the last word then holds (stays lit) until the next line. Nearby lines provide the
/// pace, so a slow chorus and a fast verse can use different caps. Dense lines can use shorter slots.
struct WordTimingEstimator {
    var minWord = 0.12           // s
    var maxUnit = 0.55           // s per weight unit, absolute ceiling
    var maxLastFill = 0.9        // s, the last word's fill completes by then and the word stays lit
    var capFactor = 1.1          // ceiling relative to the local median unit
    var lastWordBonus = 3.0      // extra units for the line-final word: its held note + the breath after it
    var singFraction = 1.0       // share of the window shared out (tuned: the last-word bonus already covers the breath)
    var lastWordBonusWithEnd = 1.0   // the same, when the line's real end is known
    var defaultLastLine = 6.0    // s, window of the last line when nothing else bounds it

    func resolve(_ lines: [TimedLine], duration: Double?) -> Lyrics {
        // Windows: a line ends at its explicit end or where the next line (or gap marker) starts.
        let windows: [(Double, Double)] = lines.indices.map { i in
            let s = lines[i].start
            let next = i + 1 < lines.count ? lines[i + 1].start : (duration ?? s + defaultLastLine)
            return (s, max(s + 0.05, min(next, lines[i].end.map { max($0, s + 0.05) } ?? next)))
        }
        let tokens = lines.map { Self.tokenize($0.text) }
        // Seconds per unit for each usable line. Use the song-wide median as a fallback.
        let rates = lines.indices.map { i -> Double? in
            guard i + 1 < lines.count, !tokens[i].isEmpty, lines[i].words.isEmpty else { return nil }
            let u = units(tokens[i], lastBonus: lines[i].end == nil ? lastWordBonus : lastWordBonusWithEnd)
            return u > 0 ? (windows[i].1 - windows[i].0) * singFraction / u : nil
        }
        let allRates = rates.compactMap { $0 }.sorted()
        let songPace = allRates.isEmpty ? 0.3 : allRates[allRates.count / 2]

        var out: [LyricLine] = []
        for (i, l) in lines.enumerated() {
            let lineEnd = i + 1 < lines.count ? lines[i + 1].start : windows[i].1
            if !l.words.isEmpty {      // source word timing: only fill an unstamped first word
                var words = l.words
                if words[0].start.isNaN { words[0].start = l.start }
                out.append(LyricLine(start: l.start, end: lineEnd, text: l.text, words: words, timing: .source))
                continue
            }
            let neighbours = max(0, i - 7)...min(lines.count - 1, i + 7)
            let localRates = neighbours.compactMap { index in
                index != i && tokens[index].count >= 2 ? rates[index] : nil
            }.sorted()
            let pace = localRates.isEmpty ? songPace : localRates[localRates.count / 2]
            let cap = min(maxUnit, pace * capFactor)
            let words = distribute(tokens[i], from: windows[i].0, to: windows[i].1, cap: cap,
                                   fraction: l.end == nil ? singFraction : 1,
                                   lastBonus: l.end == nil ? lastWordBonus : lastWordBonusWithEnd)
            out.append(LyricLine(start: l.start, end: lineEnd, text: l.text, words: words,
                                 timing: words.isEmpty ? .source : .estimated))
        }
        return Lyrics(lines: out)
    }

    // MARK: Distribution

    struct Token { var text: String; var weight: Double; var pause: Double }

    private func units(_ t: [Token], lastBonus: Double) -> Double {
        t.enumerated().reduce(0) { $0 + $1.element.weight + ($1.offset < t.count - 1 ? $1.element.pause : 0) } + lastBonus
    }

    /// `fraction` < 1 leaves a breath at the end of the window; pass 1 when `end` is where the
    /// singing really stops (an explicit end, or the end of vocal activity found in the audio).
    func distribute(_ tokens: [Token], from start: Double, to end: Double, cap: Double, fraction: Double, lastBonus: Double) -> [LyricWord] {
        guard !tokens.isEmpty else { return [] }
        let n = tokens.count
        var weights = tokens.map(\.weight)
        weights[n - 1] += lastBonus
        let pauses = tokens.indices.map { $0 < n - 1 ? tokens[$0].pause : 0 }
        let total = weights.reduce(0, +) + pauses.reduce(0, +)
        let window = end - start
        let unit = min(window * fraction / total, cap)
        // Durations at that unit, then lift short words to minWord, taking the time from the others.
        var dur = weights.map { $0 * unit }
        var gap = pauses.map { $0 * unit }
        let singable = min(window, unit * total)
        if Double(n) * minWord >= singable {
            dur = Array(repeating: singable / Double(n), count: n); gap = Array(repeating: 0, count: n)
        } else {
            let pauseTime = gap.reduce(0, +)
            var budget = singable - pauseTime
            if budget < Double(n) * minWord {   // squeeze the pauses first
                let scale = max(0, (singable - Double(n) * minWord) / max(pauseTime, 1e-9))
                gap = gap.map { $0 * scale }; budget = singable - gap.reduce(0, +)
            }
            var fixed = Set<Int>()
            while true {   // water-filling: at most n passes
                let free = dur.indices.filter { !fixed.contains($0) }
                let freeBudget = budget - Double(fixed.count) * minWord
                let freeWeight = free.reduce(0) { $0 + weights[$1] }
                for k in free { dur[k] = weights[k] / freeWeight * freeBudget }
                let short = free.filter { dur[$0] < minWord }
                if short.isEmpty { break }
                for k in short { fixed.insert(k); dur[k] = minWord }
            }
        }
        var t = start, words: [LyricWord] = []
        for k in 0..<n {
            let fill = k == n - 1 ? min(dur[k], max(minWord, maxLastFill)) : dur[k]
            words.append(LyricWord(text: tokens[k].text, start: t, end: t + fill))
            t += dur[k] + gap[k]
        }
        return words
    }

    // MARK: Tokens and weights

    /// Splits a line into display tokens (trailing spaces kept). CJK / kana / Hangul are split per
    /// character since they are written without spaces and are roughly one syllable each.
    static func tokenize(_ line: String) -> [Token] {
        var raw: [String] = []
        var current = ""
        for ch in line {
            if ch == " " { current.append(ch); continue }
            if current.last == " " || (isCJK(ch) && !current.isEmpty) { raw.append(current); current = "" }
            current.append(ch)
            if isCJK(ch) { raw.append(current); current = "" }
        }
        if !current.isEmpty { raw.append(current) }
        // Merge stray punctuation-only tokens ("—", "...") into the previous word.
        var merged: [String] = []
        for r in raw {
            if r.contains(where: { $0.isLetter || $0.isNumber }) || merged.isEmpty { merged.append(r) }
            else { merged[merged.count - 1] += r }
        }
        var inParens = false
        return merged.map { text in
            let core = text.trimmingCharacters(in: .whitespaces)
            if core.hasPrefix("(") { inParens = true }
            var w = syllables(core) + 0.25 + 0.04 * Double(core.filter(\.isLetter).count)
            if interjections.contains(core.lowercased().filter(\.isLetter)) { w += 0.8 }
            if inParens { w *= 0.8 }          // backing vocals / ad-libs are usually quick
            if core.hasSuffix(")") { inParens = false }
            return Token(text: text, weight: w, pause: pause(after: core))
        }
    }

    static let interjections: Set<String> = ["oh", "ooh", "oooh", "ah", "ahh", "aah", "whoa", "woah", "yeah", "hey",
                                             "la", "na", "mm", "mmm", "uh", "ay", "ayy", "eh", "baby"]

    static func pause(after word: String) -> Double {
        guard let last = word.last(where: { !$0.isLetter && !$0.isNumber && $0 != "'" && $0 != ")" && $0 != "\"" })
                ?? word.last else { return 0 }
        switch last {
        case ",": return 0.6
        case ".", "!", "?", ";", ":", "。", "！", "？": return word.hasSuffix("...") ? 0.8 : 1.0
        case "…", "—", "–", "-": return 0.8
        case "、", "，": return 0.6
        default: return 0
        }
    }

    static func isCJK(_ ch: Character) -> Bool {
        guard let v = ch.unicodeScalars.first?.value else { return false }
        return (0x3040...0x30FF).contains(v) || (0x3400...0x9FFF).contains(v) || (0xAC00...0xD7AF).contains(v)
            || (0xF900...0xFAFF).contains(v)
    }

    /// English-leaning syllable count; also a fair proxy for other Latin-script languages.
    static func syllables(_ word: String) -> Double {
        let cjk = word.filter(isCJK).count
        if cjk > 0 { return Double(cjk) }
        let digits = word.filter(\.isNumber).count
        let w = Array(word.lowercased().folding(options: .diacriticInsensitive, locale: nil).filter { $0.isLetter })
        if w.isEmpty { return digits > 0 ? Double(digits) * 1.5 : 0.5 }
        func vowel(_ i: Int) -> Bool { "aeiouy".contains(w[i]) && !(w[i] == "y" && i == 0) }
        var count = 0
        for i in w.indices where vowel(i) && (i == 0 || !vowel(i - 1)) { count += 1 }
        let s = String(w)
        // Vowel pairs that are two syllables (li-on, vi-de-o), except -tion/-sion/-cial/-cious.
        for pair in ["ia", "io", "eo", "iu", "uo", "ua"] {
            var r = s.startIndex..<s.endIndex
            while let f = s.range(of: pair, range: r) {
                let prev = f.lowerBound > s.startIndex ? s[s.index(before: f.lowerBound)] : " "
                if !"tscx".contains(prev) { count += 1 }
                r = f.upperBound..<s.endIndex
            }
        }
        // Silent endings: "love", "times", "loved" (but not "little", "kisses", "wanted").
        if count > 1 {
            let n = w.count
            if s.hasSuffix("e"), !s.hasSuffix("le") || (n > 2 && "aeiou".contains(w[n - 3])),
               !s.hasSuffix("ee"), !s.hasSuffix("ie"), !s.hasSuffix("ye") { count -= 1 }
            else if s.hasSuffix("es"), n > 2, !"sxzhcg".contains(w[n - 3]), !"aeiou".contains(w[n - 3]) { count -= 1 }
            else if s.hasSuffix("ed"), n > 2, !"td".contains(w[n - 3]) { count -= 1 }
        }
        return Double(max(1, count))
    }
}

// MARK: Optional refinement from vocal onsets

/// Snaps estimated word starts to detected vocal onsets (from the audio tap) with a small dynamic
/// program: each word either takes an onset near its estimate (cost grows with the distance) or
/// keeps its estimate (fixed penalty). Order is preserved and words stay >= minWord apart.
/// Unsnapped words are then re-spaced between their snapped neighbours.
struct OnsetRefiner {
    var sigma = 0.15          // s, how far we trust the estimate
    var maxShift = 0.5        // s, never move a word further than this
    var skipCost = 4.0        // cost of leaving a word where the estimator put it (snap if within 2 sigma)
    var minWord = 0.10

    func refine(_ line: LyricLine, onsets allOnsets: [Double]) -> LyricLine {
        guard line.timing == .estimated, line.words.count > 1 else { return line }
        let onsets = allOnsets.filter { $0 >= line.start - maxShift && $0 < line.end }
        guard !onsets.isEmpty else { return line }
        let n = line.words.count, m = onsets.count
        let est = line.words.map(\.start)
        // best[i][j]: min cost for words 0..<i where the last snapped onset index is j-1 (j=0: none yet).
        let inf = Double.infinity
        var best = Array(repeating: Array(repeating: inf, count: m + 1), count: n + 1)
        var from = Array(repeating: Array(repeating: (-1, -1), count: m + 1), count: n + 1)   // (prev j, chosen onset or -1)
        best[0][0] = 0
        for i in 0..<n {
            for j in 0...m where best[i][j] < inf {
                // Keep the estimate (only if it is after the last snapped onset).
                if j == 0 || est[i] >= onsets[j - 1] + minWord, best[i][j] + skipCost < best[i + 1][j] {
                    best[i + 1][j] = best[i][j] + skipCost; from[i + 1][j] = (j, -1)
                }
                // Snap to a later onset.
                for k in j..<m {
                    if j > 0 && onsets[k] < onsets[j - 1] + minWord { continue }
                    let d = abs(onsets[k] - est[i])
                    if d > maxShift { if onsets[k] > est[i] { break } else { continue } }
                    let c = best[i][j] + (d / sigma) * (d / sigma)
                    if c < best[i + 1][k + 1] { best[i + 1][k + 1] = c; from[i + 1][k + 1] = (j, k) }
                }
            }
        }
        guard var j = best[n].indices.min(by: { best[n][$0] < best[n][$1] }), best[n][j] < inf else { return line }
        var snapped = [Double?](repeating: nil, count: n)
        for i in stride(from: n, to: 0, by: -1) {
            let (pj, k) = from[i][j]
            if k >= 0 { snapped[i - 1] = onsets[k] }
            j = pj
        }
        // Rebuild starts: anchors are snapped words plus the line start/end; interpolate the rest.
        var starts = est
        var anchors: [(Int, Double)] = [(-1, line.start - 0.0001)]
        for i in 0..<n { if let s = snapped[i] { starts[i] = s; anchors.append((i, s)) } }
        anchors.append((n, line.words[n - 1].end))
        for a in 0..<(anchors.count - 1) {
            let (i0, t0) = anchors[a], (i1, t1) = anchors[a + 1]
            guard i1 - i0 > 1 else { continue }
            let e0 = i0 >= 0 ? est[i0] : line.start, e1 = i1 < n ? est[i1] : line.words[n - 1].end
            for i in (i0 + 1)..<i1 {   // linear map of the estimate between the two anchors
                let f = e1 > e0 ? (est[i] - e0) / (e1 - e0) : Double(i - i0) / Double(i1 - i0)
                starts[i] = (i0 >= 0 ? t0 : line.start) + f * (t1 - (i0 >= 0 ? t0 : line.start))
            }
        }
        var out = line
        for i in 0..<n {
            out.words[i].start = starts[i]
            out.words[i].end = i + 1 < n ? max(starts[i] + minWord, starts[i + 1]) : max(line.words[i].end, starts[i] + minWord)
        }
        out.timing = .refined
        return out
    }
}
