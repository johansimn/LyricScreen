import Foundation

// Offline timing tests for the real-time volatile lyric decoder (no Speech framework needed):
//   tools/livetest.sh
//
// Checks that new words follow the audio clock (including after a pause), bursts spread over the
// recent window, earlier words stay fixed, revisions keep prefix times, and finals reset cleanly.

var checks = 0, failures = 0
func check(_ ok: Bool, _ what: String) {
    checks += 1
    if !ok {
        failures += 1
        print("FAIL  \(what)")
    }
}
func fmt(_ x: Double) -> String { String(format: "%.3f", x) }

func word(_ text: String, _ start: Double) -> String { "\(text)@\(fmt(start))" }

// 1. First word and a word after a long pause follow the audio clock.
var a = VolatileTracker()
let first = a.update(text: "hello", rangeStart: 0.2, fedSeconds: 0.5)
check(first.count == 1 && first[0].text == "hello", "first volatile word is decoded")
if let w = first.first {
    check(abs(w.start - 0.32) < 1e-6, "first word start \(fmt(w.start)) should be 0.320 (fed 0.5 - lag 0.18)")
    check(w.end > w.start && w.end - w.start >= VolatileTracker.minWordDuration, "first word has a positive duration")
}
let afterPause = a.update(text: "hello world", rangeStart: 0.2, fedSeconds: 3.0)
check(afterPause.count == 2, "second word appended after a pause")
if afterPause.count == 2 {
    check(afterPause[0] == first[0], "earlier word stays unchanged")
    check(afterPause[1].start > 2.5, "word after a 2.5 s pause starts near the new audio (\(fmt(afterPause[1].start)), not glued to the old word)")
    check(afterPause[1].start <= 3.0, "new word is not placed after the fed audio")
}
let repeated = a.update(text: "hello world", rangeStart: 0.2, fedSeconds: 3.2)
check(repeated == afterPause, "repeated partial transcript does not move words")

// 2. A burst after a pause spreads over the recent window and ends near fed - lag.
var b = VolatileTracker()
_ = b.update(text: "one", rangeStart: 0.1, fedSeconds: 0.3)
let burst = b.update(text: "one two three four", rangeStart: 0.1, fedSeconds: 2.0)
check(burst.count == 4, "burst decoded all words")
if burst.count == 4 {
    check(burst[0].start == 0.12, "word before the burst is untouched")
    for i in 1..<burst.count {
        check(burst[i].start > burst[i - 1].start, "burst word \(i) starts after the previous word (\(word(burst[i].text, burst[i].start)))")
    }
    check(burst[1].start > 1.0, "first burst word follows the current audio (\(fmt(burst[1].start)))")
    check(burst[3].start > 1.7 && burst[3].start <= 2.0, "last burst word lands near fed - lag (\(fmt(burst[3].start)))")
}

// 3. A large burst stays monotonic and inside the fed audio.
var c = VolatileTracker()
let manyText = (1...15).map { "w\($0)" }.joined(separator: " ")
let many = c.update(text: manyText, rangeStart: 0.0, fedSeconds: 1.0)
check(many.count == 15, "large burst keeps every word")
if many.count == 15 {
    for i in 1..<many.count {
        check(many[i].start > many[i - 1].start, "large burst word \(i) is monotonic")
    }
    check(many.last!.start <= 1.0, "large burst does not run past the fed audio (\(fmt(many.last!.start)))")
    check(many[0].start >= 0, "large burst does not start before zero")
}

// 4. Prefix revisions keep earlier word times, punctuation/case updates text in place, and a
// truncated tail is removed.
var d = VolatileTracker()
let l1 = d.update(text: "I love", rangeStart: 0.2, fedSeconds: 0.6)
let l2 = d.update(text: "I really love", rangeStart: 0.2, fedSeconds: 1.1)
check(l2.count == 3 && l2.map(\.text) == ["I", "really", "love"], "inserted word decoded in order")
if l1.count == 2 && l2.count == 3 {
    check(l2[0].start == l1[0].start && l2[0].end == l1[0].end, "matched prefix word keeps its times")
    check(l2[2].start <= 1.1 && l2[2].start > 0.7, "revised tail follows the audio clock (\(fmt(l2[2].start)))")
}
let l3 = d.update(text: "I really love!", rangeStart: 0.2, fedSeconds: 1.2)
check(l3.count == 3 && l3.map(\.text) == ["I", "really", "love!"], "punctuation revision updates text")
if l2.count == 3 && l3.count == 3 {
    check(l3[1].start == l2[1].start && l3[2].start == l2[2].start, "text revision keeps word times")
}
let l4 = d.update(text: "I really", rangeStart: 0.2, fedSeconds: 1.3)
check(l4.count == 2 && l4.map(\.text) == ["I", "really"], "shrunk partial removes its cut tail")
if l4.count == 2 && l2.count == 3 {
    check(l4[0].start == l2[0].start && l4[1].start == l2[1].start, "remaining words keep their times after truncation")
}

// 5. Short beam fragments do not erase a real word.
var e = VolatileTracker()
let w1 = e.update(text: "lullaby", rangeStart: 0.3, fedSeconds: 0.6)
let w2 = e.update(text: "l", rangeStart: 0.3, fedSeconds: 0.65)
check(w2.count == 1 && w2[0].text == "lullaby", "beam shortening keeps the longer word")
if let a = w1.first, let b = w2.first {
    check(a.start == b.start && a.end == b.end, "beam shortening keeps its times")
}

// 6. A final resets the volatile window; the next phrase starts after the final end.
var f = VolatileTracker()
_ = f.update(text: "old words", rangeStart: 0.0, fedSeconds: 1.0)
f.reset(through: 4.0)
check(f.lastFinalEnd == 4.0, "reset records final end")
let next = f.update(text: "new line", rangeStart: 3.9, fedSeconds: 4.5)
check(next.count == 2 && next.map(\.text) == ["new", "line"], "next phrase decodes after final")
if let w = next.first {
    check(w.start >= 4.0, "next phrase starts at or after the final end (\(fmt(w.start)))")
    check(w.start <= 4.5, "next phrase starts before the fed audio")
}

// 7. Unknown range start and empty transcript are safe.
var g = VolatileTracker()
g.reset(through: 2.0)
let unknown = g.update(text: "word", rangeStart: .nan, fedSeconds: 3.0)
check(unknown.count == 1 && unknown[0].start >= 2.0 && unknown[0].start <= 3.0, "NaN range start falls back to final end")
let empty = g.update(text: "   ", rangeStart: 2.0, fedSeconds: 3.1)
check(empty.isEmpty, "empty partial returns no words")

// 8. Steady streaming: every earlier word stays fixed and starts always increase.
var h = VolatileTracker()
let stream = ["one", "two", "three", "four", "five", "six"]
var previous: [GenWord] = []
for n in 1...stream.count {
    let fed = 0.45 + Double(n - 1) * 0.5
    let out = h.update(text: stream.prefix(n).joined(separator: " "), rangeStart: 0.1, fedSeconds: fed)
    check(out.count == n, "stream step \(n) has \(n) words")
    for i in 0..<min(previous.count, out.count) {
        check(out[i].start == previous[i].start && out[i].end == previous[i].end, "stream word \(i) stays fixed at step \(n)")
    }
    for i in 1..<out.count {
        check(out[i].start > out[i - 1].start, "stream word \(i) moves forward at step \(n)")
    }
    if let last = out.last {
        check(last.start <= fed + 1e-9, "stream latest word is not in the future at step \(n)")
    }
    previous = out
}

// MARK: - Speech result post-processing: final words and transcript timing

// 14. Final word filter drops very low-confidence words and long low-confidence filler runs.
var finalEnd = -0.5
let filtered = FinalWords.filter([
    GenWord(text: "hello", start: 1.0, end: 1.2, confidence: 0.9),
    GenWord(text: "noise", start: 1.3, end: 1.4, confidence: 0.05),
    GenWord(text: "like", start: 1.5, end: 1.6, confidence: 0.2),
    GenWord(text: "like", start: 1.7, end: 1.8, confidence: 0.25),
    GenWord(text: "like", start: 1.9, end: 2.0, confidence: 0.15),
    GenWord(text: "like", start: 2.1, end: 2.2, confidence: 0.3),
    GenWord(text: "world", start: 2.3, end: 2.5, confidence: 0.8)
], after: &finalEnd)
check(filtered.map(\.text) == ["hello", "world"], "final filter removes low-confidence noise and filler runs")
check(abs(finalEnd - (2.3 + 0.01)) < 1e-9, "final filter tracks the last emitted word start")

// 15. Real repeated lyrics with enough confidence stay; short low-confidence repeats stay too.
var repeatEnd = -0.5
let repeats = FinalWords.filter([
    GenWord(text: "la", start: 0.2, end: 0.3, confidence: 0.8),
    GenWord(text: "la", start: 0.4, end: 0.5, confidence: 0.8),
    GenWord(text: "la", start: 0.6, end: 0.7, confidence: 0.8),
    GenWord(text: "la", start: 0.8, end: 0.9, confidence: 0.8),
    GenWord(text: "oh", start: 1.0, end: 1.1, confidence: 0.2),
    GenWord(text: "oh", start: 1.2, end: 1.3, confidence: 0.2),
    GenWord(text: "oh", start: 1.4, end: 1.5, confidence: 0.2)
], after: &repeatEnd)
check(repeats.map(\.text) == ["la", "la", "la", "la", "oh", "oh", "oh"], "final filter keeps sung repeats")

// 16. Final filter drops words overlapping the previous final and clamps late-but-overlapping starts.
var overlapEnd = 1.0
let overlaps = FinalWords.filter([
    GenWord(text: "stale", start: 0.5, end: 0.8, confidence: 0.9),
    GenWord(text: "edge", start: 0.95, end: 1.05, confidence: 0.9),
    GenWord(text: "next", start: 1.005, end: 1.2, confidence: 0.9)
], after: &overlapEnd)
check(overlaps.map(\.text) == ["edge", "next"], "final filter drops stale overlap and keeps edge words")
if overlaps.count == 2 {
    check(overlaps[0].start == 1.0 && overlaps[0].end == 1.05, "edge word is clamped to the previous final end")
    check(overlaps[1].start == 1.01 && overlaps[1].end == 1.2, "next word start is clamped monotonic")
}

// 17. TranscriptTiming splits timed runs into words, keeps punctuation, and times un-timed runs.
let timed = TranscriptTiming.words([
    .init(text: "Hello world", range: 1.0..<2.0, confidence: 0.9),
    .init(text: ",", range: nil, confidence: 0.9),
    .init(text: "again", range: 2.5..<3.0, confidence: 0.8)
], in: 1.0..<3.2)
check(timed.map(\.text) == ["Hello", "world,", "again"], "timed runs keep punctuation with the previous word")
if timed.count == 3 {
    check(abs(timed[0].start - 1.0) < 1e-9 && abs(timed[0].end - 1.5) < 1e-9, "long word gets proportional time")
    check(abs(timed[1].start - 1.5) < 1e-9 && abs(timed[1].end - 2.0) < 1e-9, "short word gets proportional time")
    check(timed[2].start >= 2.0, "pending punctuation does not push the next run backward")
}
let untimed = TranscriptTiming.words([
    .init(text: "bare", range: nil, confidence: 0.7),
    .init(text: "words", range: nil, confidence: 0.7)
], in: 4.0..<5.0)
check(untimed.map(\.text) == ["bare", "words"], "un-timed trailing words are still emitted")
if untimed.count == 2 {
    check(untimed[0].start >= 4.0 && untimed[1].end <= 5.0 && untimed[0].start < untimed[1].start, "un-timed words fit inside the result range")
}
let zeroRange = TranscriptTiming.words([.init(text: "nothing", range: 1.0..<1.0, confidence: 1)], in: 1.0..<2.0)
check(zeroRange.count == 1 && zeroRange[0].start == 1.0 && zeroRange[0].end == 2.0,
      "zero-duration timed fragment falls back to the result span")
let noFragments = TranscriptTiming.words([], in: 1.0..<2.0)
check(noFragments.isEmpty, "empty transcript has no words")

// MARK: - LiveCaptions: volatile drafts and final repairs

@MainActor func liveCaptionTests() {
    // 9. Volatile words settle in place when the final arrives (same IDs, now confirmed).
    let c1 = LiveCaptions()
    let draft = [GenWord(text: "hello", start: 0.5, end: 0.65), GenWord(text: "world", start: 0.7, end: 0.9)]
    check(c1.append(draft, at: 1.0, final: false), "volatile caption is accepted")
    let draftIDs = c1.lines.flatMap(\.words).map(\.id)
    check(c1.lines.flatMap(\.words).count == 2, "volatile caption shows two words")
    let settled = [GenWord(text: "hello", start: 0.52, end: 0.66), GenWord(text: "world", start: 0.72, end: 0.9)]
    check(c1.append(settled, at: 1.05, final: true), "final caption updates the visible line")
    let c1Words = c1.lines.flatMap(\.words)
    check(c1Words.count == 2 && c1Words.map(\.id) == draftIDs, "final keeps the same visible word slots (no duplicates)")
    check(c1Words.allSatisfy(\.confirmed), "final confirms visible words")
    if let first = c1Words.first {
        check(first.audio.start == 0.52, "final replaces provisional audio times")
    }

    // 10. A volatile draft cannot overwrite a confirmed word.
    let c2 = LiveCaptions()
    _ = c2.append([GenWord(text: "hello", start: 0.5, end: 0.7)], at: 1.0, final: true)
    let changed = c2.append([GenWord(text: "hello,", start: 0.52, end: 0.72)], at: 1.1, final: false)
    let confirmed = c2.lines.flatMap(\.words).first
    check(!changed, "volatile draft matching a confirmed word reports no change")
    check(confirmed?.text == "hello", "volatile draft does not change confirmed punctuation")
    check(confirmed?.audio.start == 0.5, "volatile draft does not change confirmed audio time")
    check(confirmed?.confirmed == true, "confirmed word stays confirmed")
    let repaired = c2.append([GenWord(text: "hello!", start: 0.51, end: 0.71)], at: 1.2, final: true)
    let fixed = c2.lines.flatMap(\.words).first
    check(repaired && fixed?.text == "hello!" && fixed?.audio.start == 0.51, "a final result can still repair a confirmed word")

    // 11. A final recovers an omitted word in the middle without replaying the line.
    let c3 = LiveCaptions()
    _ = c3.append([GenWord(text: "hello", start: 0.5, end: 0.65), GenWord(text: "world", start: 0.8, end: 0.95)], at: 1.0)
    _ = c3.append([GenWord(text: "hello", start: 0.5, end: 0.65), GenWord(text: "beautiful", start: 0.7, end: 0.8),
                   GenWord(text: "world", start: 0.84, end: 0.96)], at: 1.1, final: true)
    let c3Words = c3.lines.flatMap(\.words)
    check(c3Words.map(\.text) == ["hello", "beautiful", "world"], "final inserts an omitted word in order")
    check(c3Words.allSatisfy(\.confirmed), "inserted word is confirmed with the final")

    // 12. A truncated volatile draft removes its provisional tail; repeats do not duplicate.
    let c4 = LiveCaptions()
    _ = c4.append([GenWord(text: "one", start: 0.5, end: 0.65), GenWord(text: "two", start: 0.7, end: 0.85),
                   GenWord(text: "three", start: 0.9, end: 1.05)], at: 1.1)
    let repeatOK = c4.append([GenWord(text: "one", start: 0.5, end: 0.65), GenWord(text: "two", start: 0.7, end: 0.85)], at: 1.2)
    check(repeatOK, "shrunk volatile draft updates the line")
    check(c4.lines.flatMap(\.words).map(\.text) == ["one", "two"], "provisional tail is removed without duplicates")

    // 12b. Consecutive omitted words inserted by a final keep their incoming order.
    let c6 = LiveCaptions()
    _ = c6.append([GenWord(text: "start", start: 0.5, end: 0.65), GenWord(text: "end", start: 0.95, end: 1.1)], at: 1.2)
    _ = c6.append([GenWord(text: "start", start: 0.5, end: 0.65), GenWord(text: "one", start: 0.68, end: 0.78),
                   GenWord(text: "two", start: 0.8, end: 0.9), GenWord(text: "end", start: 0.95, end: 1.1)], at: 1.3, final: true)
    let c6Words = c6.lines.flatMap(\.words)
    check(c6Words.map(\.text) == ["start", "one", "two", "end"], "final inserts two omitted words in order")
    check(c6Words.allSatisfy(\.confirmed), "both inserted words are confirmed")

    // 12c. A batch of overdue words is caught up inside a short window.
    let c7 = LiveCaptions()
    _ = c7.append([GenWord(text: "one", start: 0.2, end: 0.35), GenWord(text: "two", start: 0.45, end: 0.6),
                   GenWord(text: "three", start: 0.7, end: 0.85)], at: 5.0)
    let c7Words = c7.lines.flatMap(\.words)
    check(c7Words.count == 3, "overdue batch shows every word")
    if c7Words.count == 3 {
        check(c7Words[0].start >= 5.0 && c7Words[2].start <= 5.10, "overdue batch starts now and finishes inside 0.1 s")
        check(c7Words[0].start < c7Words[1].start && c7Words[1].start < c7Words[2].start, "overdue batch keeps display order")
    }

    // 13. A long audio gap starts a new caption line, scheduled at the arrival time.
    let c5 = LiveCaptions()
    _ = c5.append([GenWord(text: "one", start: 0.5, end: 0.65)], at: 1.0)
    _ = c5.append([GenWord(text: "two", start: 3.5, end: 3.65)], at: 3.6)
    check(c5.lines.count == 2, "long gap starts a new caption line")
    if let last = c5.lines.last?.words.last {
        check(last.start >= 3.6 - 1e-9, "overdue word starts at the arrival time, not in the past")
        check(last.start <= 3.7, "overdue word starts promptly")
    }
}

// MARK: - Simulated speech stream (tracker + caption queue)

struct TestLCG {
    var state: UInt64
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(1 << 53)
    }
}

@MainActor func speechStreamSimulation() {
    let hostOrigin = 2000.0
    let outputLatency = 0.20
    let lead = 0.05
    let heardAt = hostOrigin + outputLatency - lead
    let pool = ["we", "were", "dancing", "in", "the", "dark", "love", "light",
                "ooh", "yeah", "la", "night", "falling", "stars", "hold", "on"]
    let captions = LiveCaptions()
    var tracker = VolatileTracker()
    var rng = TestLCG(state: 0x5EED1234)
    var previousEnd = 0.2
    var draftCount = 0

    func placed(_ words: [GenWord]) -> [GenWord] {
        words.map { GenWord(text: $0.text, start: heardAt + $0.start, end: heardAt + $0.end, confidence: $0.confidence) }
    }
    func invariants(_ stage: String) {
        let all = captions.lines.flatMap(\.words)
        let ids = all.map(\.id)
        check(Set(ids).count == ids.count, "\(stage): word IDs are unique")
        check(captions.lines.count <= 4, "\(stage): visible lines are bounded (got \(captions.lines.count))")
        var lastAudio = -Double.infinity
        var lastLineStart = -Double.infinity
        for (li, line) in captions.lines.enumerated() {
            check(!line.words.isEmpty, "\(stage): line \(li) is not empty")
            if let first = line.words.first {
                check(line.start == first.start, "\(stage): line \(li) starts at its first word")
            }
            check(line.start >= lastLineStart, "\(stage): line \(li) is ordered after the previous line")
            lastLineStart = line.start
            for (wi, word) in line.words.enumerated() {
                check(word.start.isFinite && word.end.isFinite && word.end > word.start,
                      "\(stage): word \(li)/\(wi) has a finite positive display span")
                check(word.audio.start.isFinite && word.audio.end > word.audio.start,
                      "\(stage): word \(li)/\(wi) has finite audio times")
                check(word.audio.start >= lastAudio - 1e-9,
                      "\(stage): word \(li)/\(wi) audio time is ordered (\(fmt(word.audio.start)) after \(fmt(lastAudio)))")
                lastAudio = word.audio.start
            }
        }
    }

    let phraseCount = 24
    for phraseIndex in 0..<phraseCount {
        let pause = 0.5 + rng.next() * 1.5
        let phraseStart = previousEnd + pause
        let count = 3 + Int(rng.next() * 2.999) // 3...5 words; keeps the phrase inside the 4 s window
        var words: [GenWord] = []
        var t = phraseStart + 0.1
        for _ in 0..<count {
            let text = pool[Int(rng.next() * Double(pool.count)) % pool.count]
            let dur = 0.18 + rng.next() * 0.12
            words.append(GenWord(text: text, start: t, end: t + dur, confidence: 0.8))
            t += dur + 0.10 + rng.next() * 0.25
        }
        let phraseEnd = words.last!.end
        let finalThrough = phraseEnd + 0.45

        var fed = phraseStart + 0.12
        var stepCount = 0
        while fed <= phraseEnd + 0.35 {
            let revealed = words.filter { $0.start + 0.18 <= fed }
            if !revealed.isEmpty {
                var texts = revealed.map(\.text)
                let r = rng.next()
                if texts.count >= 3 && r < 0.10 {
                    texts.removeLast() // partial retraction/truncation
                } else if texts.count >= 2 && r < 0.27 {
                    texts[texts.count - 1] = texts.last == "ooh" ? "yeah" : "ooh" // wrong draft
                } else if let last = texts.last, last.count >= 3, r < 0.42 {
                    texts[texts.count - 1] = String(last.prefix(max(1, last.count / 2))) // beam shortening
                }
                let partial = texts.joined(separator: " ")
                let now = hostOrigin + fed + 0.05
                let tracked = tracker.update(text: partial, rangeStart: phraseStart, fedSeconds: fed)
                check(!tracked.isEmpty, "phrase \(phraseIndex) step \(stepCount): tracker returned words")
                for (i, word) in tracked.enumerated() where i < words.count {
                    check(abs(word.start - words[i].start) < 1.0,
                          "phrase \(phraseIndex) step \(stepCount): word \(i) start \(fmt(word.start)) stays near true \(fmt(words[i].start))")
                    check(word.start <= fed + 0.05,
                          "phrase \(phraseIndex) step \(stepCount): word \(i) is not ahead of fed audio")
                }
                if !tracked.isEmpty {
                    let ok = captions.append(placed(tracked), at: now, final: false)
                    check(ok || stepCount > 0, "phrase \(phraseIndex) step \(stepCount): caption accepted draft")
                }
                invariants("phrase \(phraseIndex) step \(stepCount) volatile")
                draftCount += 1
                stepCount += 1
            }
            fed += 0.22
        }

        // Final result: true words and times. It must settle the visible phrase exactly.
        tracker.reset(through: finalThrough)
        let finalNow = hostOrigin + finalThrough + 0.10
        let accepted = captions.append(placed(words), at: finalNow, final: true)
        check(accepted, "phrase \(phraseIndex): final caption accepted")
        invariants("phrase \(phraseIndex) final")

        let lo = heardAt + phraseStart - 0.2
        let hi = heardAt + phraseEnd + 0.7
        let shown = captions.lines.flatMap(\.words).filter {
            $0.confirmed && $0.audio.start >= lo && $0.audio.start <= hi
        }
        check(shown.map(\.text) == words.map(\.text),
              "phrase \(phraseIndex): final shows exact words once\n  want \(words.map(\.text))\n  got  \(shown.map(\.text))")
        check(shown.allSatisfy(\.confirmed), "phrase \(phraseIndex): phrase words are confirmed")
        previousEnd = finalThrough
    }
    print("livetest simulation: \(phraseCount) phrases, \(draftCount) volatile drafts settled")
}

MainActor.assumeIsolated {
    let staged = LiveCaptions()
    _ = staged.append([GenWord(text: "two", start: 98.2, end: 98.5), GenWord(text: "lights", start: 98.6, end: 98.9)], at: 100)
    let live = staged.styleLines(host: 100, songTime: 17.4)
    check(live.first?.text == "two lights" && abs((live.first?.start ?? 0) - 17.4) < 0.001, "live effects start on arrival")
    check(staged.styleLines(host: 106, songTime: 23.4).isEmpty, "earlier phrase expires")
    _ = staged.append([GenWord(text: "back", start: 106.2, end: 106.6)], at: 107)
    check(staged.styleLines(host: 107, songTime: 24.4).last?.text == "back", "resume live style after silence")
    liveCaptionTests()
    speechStreamSimulation()
}

print(failures == 0 ? "livetest: \(checks) checks passed" : "livetest: \(failures) of \(checks) checks FAILED")
exit(failures == 0 ? 0 : 1)
