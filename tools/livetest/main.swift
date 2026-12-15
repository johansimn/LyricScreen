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

MainActor.assumeIsolated { liveCaptionTests() }

print(failures == 0 ? "livetest: \(checks) checks passed" : "livetest: \(failures) of \(checks) checks FAILED")
exit(failures == 0 ? 0 : 1)
