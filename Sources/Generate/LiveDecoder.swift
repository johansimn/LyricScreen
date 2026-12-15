import Foundation

/// Cleaning for final recognizer results. Final words are confirmed lyric cues, so this drops
/// isolated low-confidence tokens, long low-confidence filler repeats, and words that overlap an
/// earlier final. Kept words are shifted forward to stay monotonic. It is Foundation-only so
/// `tools/livetest` can exercise it offline.
enum FinalWords {
    /// `lastEnd` is the start of the last emitted final word plus a small step. It is updated in
    /// place so calls for consecutive final results stay ordered.
    static func filter(_ words: [GenWord], after lastEnd: inout Double) -> [GenWord] {
        guard !words.isEmpty else { return [] }
        var kept: [GenWord] = []
        kept.reserveCapacity(words.count)
        var i = 0
        while i < words.count {
            let norm = VolatileTracker.cleanNorm(words[i].text)
            var j = i + 1
            while j < words.count && !norm.isEmpty && VolatileTracker.cleanNorm(words[j].text) == norm {
                j += 1
            }
            let runLen = j - i
            let runMaxConf = words[i..<j].map(\.confidence).max() ?? 1
            if runLen >= 4 && runMaxConf < 0.34 {
                i = j
                continue
            }
            for k in i..<j {
                let w = words[k]
                if w.confidence < 0.08 { continue }
                kept.append(w)
            }
            i = j
        }
        var out: [GenWord] = []
        out.reserveCapacity(kept.count)
        for w in kept {
            if w.start < lastEnd - 0.12 { continue }
            let clampedStart = max(w.start, lastEnd)
            let clampedEnd = max(clampedStart + 0.035, w.end)
            let adjusted = GenWord(text: w.text, start: clampedStart, end: clampedEnd, confidence: w.confidence)
            out.append(adjusted)
            lastEnd = adjusted.start + 0.01
        }
        return out
    }
}

/// Real-time decoder for volatile recognizer text. It aligns each partial transcript against the
/// active utterance, keeps already shown words stable, and stamps newly revealed words near the
/// audio that was just fed. It is Foundation-only so `tools/livetest` can exercise it offline.
struct VolatileTracker {
    /// How far behind the newest fed audio a newly revealed word is placed.
    static let recognitionLag = 0.18
    /// Bounds for spacing newly revealed words (seconds).
    static let minGap = 0.05
    static let maxGap = 0.26
    /// Spacing used when exactly one new word is revealed; also its estimated duration basis.
    static let singleGap = 0.14
    static let minWordDuration = 0.085
    static let maxWordDuration = 0.22

    var lastFinalEnd = 0.0
    private var tracked: [GenWord] = []

    mutating func reset(through end: Double) {
        lastFinalEnd = max(lastFinalEnd, end)
        tracked.removeAll(keepingCapacity: true)
    }

    static func cleanNorm(_ s: String) -> String {
        String(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    /// Updates the decoder with one volatile result. `rangeStart` and `fedSeconds` use the same
    /// audio timeline; words already returned keep their times, and new words are placed in the
    /// recent decoder window ending near `fedSeconds - recognitionLag`.
    mutating func update(text: String, rangeStart: Double, fedSeconds: Double) -> [GenWord] {
        let tokens = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !tokens.isEmpty else { return [] }
        let fed = fedSeconds.isFinite ? max(0, fedSeconds) : max(0, lastFinalEnd)
        let finiteStart = rangeStart.isFinite ? rangeStart : lastFinalEnd
        let anchor = max(lastFinalEnd, finiteStart)

        // When there is no tracked context yet, ignore a stale range start from long ago.
        let recentFloor = tracked.isEmpty ? max(anchor, fed - 1.05) : anchor

        // Longest matching/revising prefix against tracked tokens.
        var matchCount = 0
        while matchCount < tracked.count && matchCount < tokens.count {
            let oldTok = tracked[matchCount].text
            let newTok = tokens[matchCount]
            let a = Self.cleanNorm(oldTok), b = Self.cleanNorm(newTok)
            if a == b || (!a.isEmpty && !b.isEmpty && (a.hasPrefix(b) || b.hasPrefix(a))) {
                // Ignore spurious intermediate beam shortening like "lullaby" -> "l"
                if !(a.hasPrefix(b) && b.count < a.count && oldTok.count >= 3 && matchCount + 1 == tokens.count) {
                    tracked[matchCount].text = newTok
                }
                matchCount += 1
            } else {
                break
            }
        }
        if matchCount < tracked.count {
            tracked.removeSubrange(matchCount..<tracked.count)
        }

        let newCount = tokens.count - tracked.count
        guard newCount > 0 else { return tracked }

        // Newly revealed words belong near the audio that just arrived. After a pause this starts
        // at the current audio clock instead of staying glued to the previous word's end, and a
        // burst is spread back over the recent window ending at that clock.
        let floor = tracked.last?.end ?? recentFloor
        let audioTarget = fed - Self.recognitionLag
        let target = max(floor, min(max(audioTarget, anchor), max(fed, 0)))
        let gap: Double
        if newCount > 1 {
            let room = max(0, target - floor)
            gap = min(Self.maxGap, max(Self.minGap, room / Double(newCount - 1)))
        } else {
            gap = Self.singleGap
        }
        var cursor = max(floor, target - gap * Double(newCount - 1))
        for k in tracked.count..<tokens.count {
            let duration = max(Self.minWordDuration, min(gap * 0.86, Self.maxWordDuration))
            tracked.append(GenWord(text: tokens[k], start: cursor, end: cursor + duration, confidence: 0.72))
            cursor += gap
        }
        return tracked
    }
}
