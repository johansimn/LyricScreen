import Observation
import Foundation

/// The display schedule is independent of the saved transcript. Words that arrive after their
/// audio cue get a short entrance starting now. They are never backfilled into an old animation.
@MainActor @Observable
final class LiveCaptions {
    struct Word: Identifiable {
        let id: Int
        var text: String
        let start: Double
        let end: Double
        var audio: GenWord
        var confirmed: Bool
    }

    struct Line: Identifiable {
        let id: Int
        let start: Double
        var words: [Word]
    }

    private(set) var lines: [Line] = []
    @ObservationIgnored private var lastAudioWord: GenWord?
    @ObservationIgnored private var nextWordID = 0
    @ObservationIgnored private var lastVisualStart = -Double.infinity

    func reset() {
        lines = []
        lastAudioWord = nil
        nextWordID = 0
        lastVisualStart = -.infinity
    }

    /// Provisional words appear immediately and revise in place as volatile speech settles.
    /// Finals confirm or repair the visible phrase and recover omitted words without replaying old lines.
    @discardableResult
    func append(_ incoming: [GenWord], at now: Double, final: Bool = false) -> Bool {
        guard now.isFinite, let newest = incoming.last, newest.end.isFinite else { return false }
        let cutoff = max(now - 7, newest.end - 4)
        let valid = incoming.filter { $0.start.isFinite && $0.end.isFinite && $0.end >= cutoff && !$0.text.isEmpty }
        guard !valid.isEmpty else { return false }

        var changed = lines
        var touched = false
        let incomingStart = valid[0].start
        let incomingEnd = valid.last!.start

        // Flatten words into slots, isolating the suffix that can overlap incoming speech.
        var slots: [(line: Int, word: Int)] = []
        for li in changed.indices {
            for wi in changed[li].words.indices { slots.append((li, wi)) }
        }
        let startSlot = slots.firstIndex { slot in
            let w = changed[slot.line].words[slot.word]
            return !w.confirmed || w.audio.end >= incomingStart - 1.2
        } ?? slots.count

        var tailStartIndex = 0
        if startSlot < slots.count {
            let candSlots = Array(slots[startSlot...])
            let candWords = candSlots.map { changed[$0.line].words[$0.word] }
            let plan = Self.align(existing: candWords, incoming: valid, final: final, incomingEnd: incomingEnd)
            tailStartIndex = plan.tailStart

            for (ci, ii) in plan.matches {
                let slot = candSlots[ci]
                let v = valid[ii]
                var existing = changed[slot.line].words[slot.word]
                // A volatile draft may match a confirmed word, but it must not rewrite it.
                // Only a final result can repair a confirmed word's text or audio times.
                if existing.confirmed, !final { continue }
                if existing.text != v.text || (final && !existing.confirmed) { touched = true }
                existing.text = v.text
                existing.audio = v
                if final { existing.confirmed = true }
                changed[slot.line].words[slot.word] = existing
            }

            // Recover omitted incoming words that fell between aligned words without restarting the line.
            if !plan.insertions.isEmpty {
                var offsetByLine: [Int: Int] = [:]
                // Sort by anchor, then by incoming order so consecutive omitted words keep their order.
                let orderedInsertions = plan.insertions.sorted {
                    $0.afterExisting != $1.afterExisting ? $0.afterExisting < $1.afterExisting : $0.incoming < $1.incoming
                }
                for (afterCI, ii) in orderedInsertions {
                    let targetSlot = afterCI >= 0 ? candSlots[afterCI] : candSlots[0]
                    let li = targetSlot.line
                    let insertIndex = afterCI >= 0
                        ? targetSlot.word + 1 + (offsetByLine[li] ?? 0)
                        : targetSlot.word + (offsetByLine[li] ?? 0)
                    let clampedIndex = min(max(insertIndex, 0), changed[li].words.count)
                    let v = valid[ii]
                    let display = Word(id: nextWordID, text: v.text, start: now, end: now + 0.12,
                                       audio: v, confirmed: final)
                    nextWordID += 1
                    changed[li].words.insert(display, at: clampedIndex)
                    offsetByLine[li, default: 0] += 1
                    touched = true
                }
            }

            // Remove stale provisional drafts superseded or consolidated within the aligned span.
            if !plan.deletions.isEmpty {
                if !plan.insertions.isEmpty {
                    let deleteIDs = Set(plan.deletions.map { candWords[$0].id })
                    for li in changed.indices.reversed() {
                        let before = changed[li].words.count
                        changed[li].words.removeAll { !$0.confirmed && deleteIDs.contains($0.id) }
                        if changed[li].words.count != before { touched = true }
                        if changed[li].words.isEmpty { changed.remove(at: li) }
                    }
                } else {
                    var byLine: [Int: IndexSet] = [:]
                    for ci in plan.deletions {
                        let slot = candSlots[ci]
                        byLine[slot.line, default: IndexSet()].insert(slot.word)
                    }
                    for li in changed.indices.reversed() {
                        if let set = byLine[li] {
                            for wi in set.reversed() { changed[li].words.remove(at: wi) }
                            touched = true
                            if changed[li].words.isEmpty { changed.remove(at: li) }
                        }
                    }
                }
            }
        }

        // Synchronize lastAudioWord to the latest word present in changed before appending fresh tail words.
        var lastAudio = changed.last?.words.last?.audio ?? lastAudioWord
        let minNewStart = lastAudio?.start ?? -.infinity
        let fresh: [GenWord] = valid[tailStartIndex...].filter { word in
            // Never append unmatched incoming words that fall strictly before an already-present tail.
            if tailStartIndex == 0, let last = lastAudio, word.start <= last.start + 0.045 { return false }
            guard let last = lastAudio else { return true }
            if word.start < minNewStart - 0.15 { return false }
            let same = Self.normalized(word.text) == Self.normalized(last.text)
            return word.start > last.start + 0.045
                && (word.start >= last.end - (same ? 0.055 : 0.095)
                    || (!same && word.end > last.end + 0.045))
        }
        guard !fresh.isEmpty || touched else {
            lastAudioWord = lastAudio
            return false
        }

        // Catch up quickly after a batch arrives. Use real cues for words still ahead, and space
        // overdue words inside a short window instead of replaying seconds of old motion.
        let overdue = fresh.filter { $0.start < now }.count
        let catchUpStep = min(0.035, 0.10 / Double(max(overdue - 1, 1)))
        var scheduled = 0
        for word in fresh {
            let previous = lastAudio
            if let previous, word.start <= previous.start + 0.035 { continue }
            let target = word.start < now ? now + Double(scheduled) * catchUpStep : word.start
            let start = max(target, lastVisualStart + min(0.03, catchUpStep))
            let duration = min(max(word.end - word.start, 0.09), word.start < now ? 0.16 : 0.65)
            let display = Word(id: nextWordID, text: word.text, start: start, end: start + duration,
                               audio: word, confirmed: final)
            nextWordID += 1
            let breaks = previous.map { prior in
                word.start - prior.end > 0.42 || prior.text.last.map { ".!?…".contains($0) } == true
            } ?? true
            let priorCharacters = changed.last?.words.reduce(0) { $0 + $1.text.count + 1 } ?? 0
            if breaks || (changed.last?.words.count ?? 0) >= 7 || priorCharacters + word.text.count > 31 {
                changed.append(Line(id: display.id, start: start, words: [display]))
            } else if let last = changed.indices.last {
                changed[last].words.append(display)
            }
            lastAudio = word
            lastVisualStart = start
            scheduled += 1
        }
        lastAudioWord = changed.last?.words.last?.audio ?? lastAudio
        // The newest lines are everything the stage can draw. Preserve any current line when
        // a recognizer result queues several short phrases into the near future.
        let current = changed.lastIndex { $0.start <= now } ?? 0
        lines = Array(changed.dropFirst(max(current - 2, 0)))
        return true
    }

    private static func normalized(_ s: String) -> String {
        String(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    private struct AlignPlan {
        var matches: [(existing: Int, incoming: Int)] = []
        var insertions: [(afterExisting: Int, incoming: Int)] = []
        var deletions: [Int] = []
        var tailStart: Int = 0
    }

    private static func compatScore(_ u: Word, _ v: GenWord, final: Bool) -> Double? {
        let normU = normalized(u.text), normV = normalized(v.text)
        let same = u.text.localizedCaseInsensitiveCompare(v.text) == .orderedSame
            || (!normU.isEmpty && normU == normV)
        let dt = abs(u.audio.start - v.start)
        if u.confirmed {
            return (same && dt <= 1.0) ? (10.0 - 0.4 * dt) : nil
        }
        if same && dt <= 2.5 { return 10.0 - 0.4 * dt }
        let prefixRev = !normU.isEmpty && !normV.isEmpty && (normU.hasPrefix(normV) || normV.hasPrefix(normU))
        if prefixRev && dt <= 2.0 { return 6.5 - 0.4 * dt }
        if final && dt <= 2.5 { return 1.5 - 0.4 * dt }
        return nil
    }

    /// Semi-global alignment between visible candidate words and an incoming batch.
    private static func align(existing: [Word], incoming: [GenWord], final: Bool, incomingEnd: Double) -> AlignPlan {
        let M = existing.count, N = incoming.count
        guard M > 0, N > 0 else { return AlignPlan(tailStart: 0) }
        enum Op { case startSkip, del, ins, match }
        let negInf = -1e9
        var dp = [[Double]](repeating: [Double](repeating: negInf, count: N + 1), count: M + 1)
        var back = [[Op]](repeating: [Op](repeating: .startSkip, count: N + 1), count: M + 1)
        for i in 0...M { dp[i][0] = 0; back[i][0] = .startSkip }
        for j in 1...N { dp[0][j] = -1.6 * Double(j); back[0][j] = .ins }

        for i in 1...M {
            let u = existing[i - 1]
            for j in 1...N {
                var bestScore = dp[i][j - 1] - 1.6
                var bestOp = Op.ins
                if !u.confirmed {
                    let s = dp[i - 1][j] - 1.5
                    if s > bestScore { bestScore = s; bestOp = .del }
                }
                if let m = compatScore(u, incoming[j - 1], final: final) {
                    let s = dp[i - 1][j - 1] + m
                    if s > bestScore { bestScore = s; bestOp = .match }
                }
                dp[i][j] = bestScore
                back[i][j] = bestOp
            }
        }

        // Trailing existing words beyond the final aligned index may only be skipped cleanly
        // when they are already confirmed or lie ahead of the incoming batch.
        var bestEnd = (i: M, j: 0, score: negInf)
        for i in 0...M {
            let suffixOK = (i..<M).allSatisfy { k in
                existing[k].confirmed || existing[k].audio.start > incomingEnd + 0.35
            }
            guard suffixOK else { continue }
            for j in 0...N where dp[i][j] > bestEnd.score {
                // Prefer consuming incoming words if scores tie.
                bestEnd = (i, j, dp[i][j])
            }
        }
        guard bestEnd.score > 0.1 else { return AlignPlan(tailStart: 0) }

        var matches: [(Int, Int)] = []
        var insertions: [(Int, Int)] = []
        var deletions: [Int] = []
        var ci = bestEnd.i, cj = bestEnd.j
        while ci > 0 || cj > 0 {
            switch back[ci][cj] {
            case .startSkip:
                ci = 0
            case .match:
                matches.append((ci - 1, cj - 1))
                ci -= 1; cj -= 1
            case .del:
                deletions.append(ci - 1)
                ci -= 1
            case .ins:
                insertions.append((ci - 1, cj - 1))
                cj -= 1
            }
        }
        matches.reverse()
        insertions.reverse()
        deletions.reverse()
        return AlignPlan(matches: matches, insertions: insertions, deletions: deletions, tailStart: bestEnd.j)
    }

    func demand(at time: Double) -> FrameDemand {
        guard let end = lines.flatMap(\.words).map(\.end).max() else { return .idle(until: nil) }
        return time < end + 0.4 ? .animating(fps: 120) : .idle(until: nil)
    }
}

extension LiveCaptions {
    /// Map the small, rolling display schedule to the song clock. Recognition timestamps
    /// can be several seconds old by the time a batch arrives.
    func styleLines(host: Double, songTime: Double) -> [LyricLine] {
        guard host.isFinite, songTime.isFinite else { return [] }
        let origin = songTime - host
        var output: [LyricLine] = []
        for line in lines {
            guard let last = line.words.last, last.end >= host - 4.8 else { continue }
            var words: [LyricWord] = []
            for item in line.words {
                let text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                // Inserted corrections have the current time even when between older words.
                let start = max(0, item.start + origin, (words.last?.start ?? -1) + 0.001)
                words.append(LyricWord(text: text, start: start, end: max(start + 0.025, item.end + origin)))
            }
            guard let first = words.first, let end = words.last?.end else { continue }
            if let prev = output.indices.last { output[prev].end = max(output[prev].start, first.start) }
            output.append(LyricLine(start: first.start, end: end + 4.8,
                                    text: words.map(\.text).joined(separator: " "), words: words, timing: .refined))
        }
        return output
    }
}
