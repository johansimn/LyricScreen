import Foundation

// The lyric model (LyricWord, LyricLine, Lyrics) lives in Core/Lyrics.swift.

/// Immutable, sanitised lyrics for one song. Everything a style needs to turn a song time into
/// "which line / which word / how far through it" with binary searches, no state.
struct LyricsTimeline: Sendable {
    let songID: String
    let lines: [LyricLine]
    let duration: Double
    let revision: UInt64
    private let lineStarts: [Double]

    init(songID: String, lines raw: [LyricLine], duration: Double, revision: UInt64 = 0) {
        self.songID = songID
        self.revision = revision
        // Display text only: Lyricsfile words keep a trailing space, which styles add back themselves.
        var lines = raw.map { line -> LyricLine in
            var l = line
            l.start = line.start.isFinite ? max(0, line.start) : 0
            l.words = l.words.compactMap { w in
                let text = w.text.trimmingCharacters(in: .whitespaces)
                let start = w.start.isFinite ? max(0, w.start) : l.start
                return text.isEmpty ? nil : LyricWord(text: text, start: start, end: w.end)
            }
            if !l.end.isFinite || l.end < l.start { l.end = max(l.words.last?.start ?? l.start, l.start) + 0.25 }
            return l
        }.filter { !$0.words.isEmpty }.sorted { $0.start < $1.start }
        // Keep source onsets in order and repair missing ends. A short slot must not bleed into
        // the following word, even when words are less than one display frame apart.
        var floor = 0.0
        for li in lines.indices {
            let nextLineStart = li + 1 < lines.count ? lines[li + 1].start : duration
            for wi in lines[li].words.indices {
                var w = lines[li].words[wi]
                w.start = max(w.start, floor)
                let nextStart = wi + 1 < lines[li].words.count ? lines[li].words[wi + 1].start : nextLineStart
                let end = w.end.isFinite ? w.end : min(w.start + 0.35, nextStart)
                let limit = nextStart > w.start ? nextStart : w.start + 0.025
                w.end = min(max(end, w.start + 0.025), limit)
                floor = w.start
                lines[li].words[wi] = w
            }
        }
        self.lines = lines
        self.duration = duration
        self.lineStarts = lines.map(\.start)
    }

    /// Index of the last line whose start (minus `lead`) is <= t, or -1 before the first line.
    func lineIndex(at t: Double, lead: Double = 0) -> Int {
        var lo = 0, hi = lineStarts.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if lineStarts[mid] - lead <= t { lo = mid + 1 } else { hi = mid }
        }
        return lo - 1
    }

    /// Index of the last word in `line` that has started (minus `lead`) by t, or -1.
    func wordIndex(line: Int, at t: Double, lead: Double = 0) -> Int {
        guard lines.indices.contains(line) else { return -1 }
        let words = lines[line].words
        var lo = 0, hi = words.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if words[mid].start - lead <= t { lo = mid + 1 } else { hi = mid }
        }
        return lo - 1
    }

    /// 0 before the word starts, 1 after it ends, linear in between (the "karaoke wipe").
    static func progress(_ w: LyricWord, at t: Double, lead: Double = 0) -> Double {
        clamp01((t - (w.start - lead)) / max(w.end - w.start, 0.001))
    }
}

/// Line-synced lyrics only (no word timings): spread a line over its slot by syllable estimate,
/// so every style still gets per-word times. Long words take longer; punctuation adds a breath.
func synthesizeWords(_ text: String, start: Double, end: Double) -> [LyricWord] {
    let tokens = text.split(whereSeparator: \.isWhitespace).map(String.init)
    guard !tokens.isEmpty else { return [] }
    func syllables(_ s: String) -> Double {
        let vowels = Set("aeiouyAEIOUYàáâäèéêëìíîïòóôöùúûü")
        var count = 0, prevVowel = false
        for ch in s { let v = vowels.contains(ch); if v && !prevVowel { count += 1 }; prevVowel = v }
        let pause = s.last.map { ",.;:!?".contains($0) } == true ? 0.6 : 0
        return Double(max(count, 1)) + pause
    }
    let weights = tokens.map(syllables)
    let total = weights.reduce(0, +)
    let span = max(end - start, 0.2) * 0.92   // leave a small tail before the next line
    var t = start
    return zip(tokens, weights).map { tok, w in
        let d = span * w / total
        defer { t += d }
        return LyricWord(text: tok, start: t, end: t + d)
    }
}
