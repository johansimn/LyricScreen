import Foundation

struct TrackInfo: Equatable, Sendable {
    let id: String
    let title: String
    let artist: String
    let album: String
    let duration: Double
}

// Offline checks for the pure auto-lyrics logic: transcript timing, onset snapping, line
// segmentation, reference-lyrics alignment, and generated-lyrics store coverage/saving.
//   tools/gentest.sh

var failures = 0
func check(_ ok: Bool, _ name: String, _ detail: @autoclosure () -> String = "") {
    if ok { print("ok   \(name)") } else { failures += 1; print("FAIL \(name) \(detail())") }
}
func near(_ a: Double, _ b: Double, _ tol: Double = 0.02) -> Bool { abs(a - b) <= tol }

// 1. TranscriptTiming keeps untimed fragments even when they have no empty gap.
do {
    let frags: [TranscriptTiming.Fragment] = [
        .init(text: "hello", range: 0.0..<0.5, confidence: 0.9),
        .init(text: "beautiful", range: nil, confidence: 0.8),
        .init(text: "world", range: 0.5..<1.0, confidence: 0.9),
        .init(text: "again", range: nil, confidence: 0.7),
    ]
    let ws = TranscriptTiming.words(frags, in: 0..<1.2)
    check(ws.map(\.text) == ["hello", "beautiful", "world", "again"], "untimed fragments preserved", "\(ws.map(\.text))")
    check(zip(ws, ws.dropFirst()).allSatisfy { $0.start < $1.start && $0.end > $0.start }, "timed words strictly ordered",
          "\(ws.map { "\($0.start)-\($0.end)" })")
    check(ws.last.map { $0.end <= 1.2 + 0.001 } ?? false, "timed words stay in the result range")
}

// 2. OnsetSnapper picks an onset near a late recognizer start and keeps order.
do {
    var curve = OnsetCurve()
    for k in 0..<400 { curve.append(time: Double(k) * 0.01, value: (k % 50 == 20 || k % 50 == 36) ? 1 : 0) }
    let words = [GenWord(text: "one", start: 1.05, end: 1.3), GenWord(text: "two", start: 1.62, end: 1.9)]
    let snapped = OnsetSnapper.snap(words, onsets: curve, window: 0.25)
    check(near(snapped[0].start, 1.20, 0.03) && near(snapped[1].start, 1.70, 0.03),
          "onset snap moves words onto peaks", "\(snapped.map(\.start))")
    check(snapped[0].end <= snapped[1].start, "snapped words do not overlap")
}

// 3. Paragraph/section headers and punctuation are filtered from reference lyrics.
let reference = [
    "[Verse 1]",
    "Midnight city lights, they call my name!",
    "I hear the echo in the rain.",
    "",
    "[Chorus: Singer]",
    "We are running through the neon night,",
    "Hold on tight until the morning light.",
    "We are running through the neon night,",
    "Oh-oh, we never fade away...",
]
let ref = GenReference(lines: reference)
check(ref?.lines.count == 6, "section headers dropped from reference", "lines \(ref?.lines.count ?? -1)")
check(ref?.lines.first?.text == "Midnight city lights, they call my name!", "reference line text preserved")

// 4. Reference aligner: recognized words have errors, omissions and extra ad-libs. Output must use
// the reference spelling/punctuation/line breaks and keep recognized anchor times.
do {
    let recognized = [
        GenWord(text: "midnite", start: 1.00, end: 1.35),
        GenWord(text: "city", start: 1.40, end: 1.70),
        GenWord(text: "lights", start: 1.75, end: 2.20),
        // "they call my name" omitted (sung quietly)
        GenWord(text: "I", start: 4.00, end: 4.15),
        GenWord(text: "hear", start: 4.20, end: 4.45),
        GenWord(text: "the", start: 4.50, end: 4.60),
        GenWord(text: "echo", start: 4.65, end: 5.00),
        GenWord(text: "in", start: 5.05, end: 5.15),
        GenWord(text: "the", start: 5.20, end: 5.30),
        GenWord(text: "rain", start: 5.35, end: 5.80),
        GenWord(text: "we", start: 7.00, end: 7.20),
        GenWord(text: "are", start: 7.25, end: 7.40),
        GenWord(text: "running", start: 7.45, end: 7.95),
        GenWord(text: "through", start: 8.00, end: 8.25),
        GenWord(text: "the", start: 8.30, end: 8.40),
        GenWord(text: "neon", start: 8.45, end: 8.80),
        GenWord(text: "nite", start: 8.85, end: 9.20),
        GenWord(text: "hold", start: 10.00, end: 10.30),
        GenWord(text: "on", start: 10.35, end: 10.50),
        GenWord(text: "tight", start: 10.55, end: 10.90),
        GenWord(text: "until", start: 10.95, end: 11.30),
        GenWord(text: "the", start: 11.35, end: 11.45),
        GenWord(text: "morning", start: 11.50, end: 11.95),
        GenWord(text: "light", start: 12.00, end: 12.40),
        GenWord(text: "we", start: 14.50, end: 14.65),
        GenWord(text: "are", start: 14.70, end: 14.85),
        GenWord(text: "running", start: 14.90, end: 15.35),
        GenWord(text: "through", start: 15.40, end: 15.60),
        GenWord(text: "the", start: 15.65, end: 15.75),
        GenWord(text: "neon", start: 15.80, end: 16.10),
        GenWord(text: "night", start: 16.15, end: 16.60),
        GenWord(text: "oh", start: 18.00, end: 18.25),
        GenWord(text: "oh", start: 18.30, end: 18.50),
        GenWord(text: "we", start: 18.80, end: 18.95),
        GenWord(text: "never", start: 19.00, end: 19.30),
        GenWord(text: "fade", start: 19.35, end: 19.70),
        GenWord(text: "away", start: 19.75, end: 20.20),
    ]
    let out = ReferenceAligner.timed(reference: reference, recognized: recognized, duration: 24)
    check(out != nil, "reference aligner accepts a good transcript")
    if let out {
        let texts = out.lines.filter { !$0.isBreak }.map(\.text)
        check(texts == [
            "Midnight city lights, they call my name!",
            "I hear the echo in the rain.",
            "We are running through the neon night,",
            "Hold on tight until the morning light.",
            "We are running through the neon night,",
            "Oh-oh, we never fade away...",
        ], "aligned lines use exact reference words", "\(texts)")
        let all = out.lines.flatMap(\.words)
        check(all.count == ref?.tokenCount, "all reference words retained", "\(all.count) vs \(ref?.tokenCount ?? -1)")
        let midnight = all.first { $0.text.hasPrefix("Midnight") }
        let nite = out.lines.filter { !$0.isBreak }[2].words.last
        check(midnight.map { near($0.start, 1.0, 0.05) } ?? false, "fuzzy word anchors recognized timing", "\(String(describing: midnight))")
        check(nite.map { near($0.start, 8.85, 0.05) && $0.text == "night," } ?? false, "canonical spelling replaces misheard word", "\(String(describing: nite))")
        let omitted = out.lines.filter { !$0.isBreak }[0].words.suffix(4).map(\.start)
        check(zip(omitted, omitted.dropFirst()).allSatisfy { $0 < $1 }, "omitted words keep order", "\(omitted)")
        check(zip(all, all.dropFirst()).allSatisfy { $0.start < $1.start && $0.end > $0.start }, "aligned words are monotonic and positive")
        check(all.allSatisfy { $0.start >= 0 && $0.end <= 24.001 }, "aligned words stay inside the track")
        check(out.anchors >= 25, "most recognized words became anchors", "\(out.anchors)")
    }
}

// 4b. CJK references split per character and align with CJK words.
do {
    let cjkRef = ["[Verse]", "東京の夜を歩いてる"]
    let cjkWords = [
        GenWord(text: "東京", start: 1.0, end: 1.4),
        GenWord(text: "の", start: 1.5, end: 1.7),
        GenWord(text: "夜", start: 1.8, end: 2.0),
        GenWord(text: "を", start: 2.1, end: 2.2),
        GenWord(text: "歩いてる", start: 2.3, end: 3.1),
    ]
    let out = ReferenceAligner.timed(reference: cjkRef, recognized: cjkWords, duration: 10)
    check(out?.lines.filter { !$0.isBreak }.first?.text == "東京の夜を歩いてる", "CJK reference alignment preserves text")
    check(out?.lines.filter { !$0.isBreak }.first?.words.first.map { near($0.start, 1.0, 0.05) } ?? false,
          "CJK chars get subdivided anchor times")
}

// 5. Reference aligner rejects unrelated/barely-heard transcripts instead of inventing timings.
do {
    let junk = (0..<8).map { GenWord(text: "la", start: Double($0) * 0.4, end: Double($0) * 0.4 + 0.2) }
    check(ReferenceAligner.timed(reference: reference, recognized: junk, duration: 24) == nil,
          "reference aligner rejects low-match transcript")
    check(ReferenceAligner.timed(reference: reference, recognized: [], duration: 24) == nil,
          "reference aligner rejects empty transcript")
}

// 6. Coverage accepts a mid-song interruption but not a partial capture.
do {
    let track = TrackInfo(id: "t", title: "T", artist: "A", album: "", duration: 200)
    check(GenStore.hasUsableCoverage(track, intervals: [(0, 200)]), "full take is usable")
    check(GenStore.hasUsableCoverage(track, intervals: [(0, 90), (95, 200)]), "take with a 5 s gap is usable")
    check(!GenStore.hasUsableCoverage(track, intervals: [(0, 70), (95, 200)]), "take with a 25 s gap is rejected")
    check(!GenStore.hasUsableCoverage(track, intervals: [(0, 100)]), "half a take is rejected")
    check(!GenStore.hasUsableCoverage(track, intervals: [(30, 200)]), "missing intro is rejected")
    check(!GenStore.hasUsableCoverage(track, intervals: [(0, 150)]), "missing ending is rejected")
    check(abs(GenStore.coveredFraction(track, intervals: [(0, 90), (95, 200)]) - 0.975) < 0.002,
          "coverage fraction counts only audio captured")
}

// 7. Store round-trip keeps saved reference line breaks and text.
do {
    let dir = FileManager.default.temporaryDirectory.appending(path: "gentest-\(UUID().uuidString)", directoryHint: .isDirectory)
    let track = TrackInfo(id: "roundtrip", title: "T", artist: "A", album: "", duration: 30)
    let words = [
        GenWord(text: "hello", start: 1, end: 1.3), GenWord(text: "world", start: 1.4, end: 1.8),
        GenWord(text: "second", start: 4, end: 4.3), GenWord(text: "line", start: 4.4, end: 4.8),
    ]
    let lines = [
        LyricLine(start: 1, end: 2.4, text: "hello world", words: [LyricWord(text: "hello ", start: 1, end: 1.3), LyricWord(text: "world", start: 1.4, end: 1.8)], timing: .source),
        LyricLine(start: 2.4, end: 4, text: "", words: [], timing: .source),
        LyricLine(start: 4, end: 5.4, text: "second line", words: [LyricWord(text: "second ", start: 4, end: 4.3), LyricWord(text: "line", start: 4.4, end: 4.8)], timing: .source),
    ]
    let store = GenStore(directory: dir)
    do {
        let saved = try await store.save(words, lines: lines, for: track, intervals: [(0, 30)])
        check(saved, "store saves a usable take")
        let loaded = await store.load(track)
        check(loaded?.lines.filter { !$0.isBreak }.map(\.text) == ["hello world", "second line"], "saved lines round-trip")
        check(loaded?.lines.count == 3 && loaded?.lines[1].isBreak == true && near(loaded?.lines[1].start ?? -1, 2.4, 0.001),
              "saved instrumental break keeps its place", "\(String(describing: loaded?.lines.map { ($0.start, $0.isBreak) }))")
        check(loaded?.lines.first?.words.first?.text == "hello ", "trailing word spaces survive round-trip")
        let rejected = try await store.save(words, lines: lines, for: track, intervals: [(0, 5)])
        check(!rejected, "store rejects an unusable partial take")
    } catch { check(false, "store round-trip threw", "\(error)") }
    try? FileManager.default.removeItem(at: dir)
}

// 8. No-reference fallback segmentation still works and splits on terminal punctuation.
do {
    let words = [
        GenWord(text: "hello", start: 0, end: 0.4), GenWord(text: "world.", start: 0.5, end: 0.9),
        GenWord(text: "next", start: 1.2, end: 1.5), GenWord(text: "line", start: 1.6, end: 2.0),
    ]
    let lines = LineSegmenter.lines(words)
    check(lines.count == 2 && lines[0].text == "hello world." && lines[1].text == "next line", "fallback segmentation keeps lines",
          "\(lines.map(\.text))")
}

// Unsynced lyrics must drive a style without changing the provider's original data.
do {
    let ref = GenReference(lines: [" [Verse 1] ", "Look up", "   ", "Over the other side", "夜空"])!
    let lines = ref.estimatedLines(duration: 42)
    let words = lines.flatMap(\.words)
    check(lines.map(\.text) == ["Look up", "Over the other side", "夜空"], "display estimate skips headers and blanks")
    check(lines.allSatisfy { $0.timing == .estimated && !$0.words.isEmpty }, "every line animates")
    check(zip(words, words.dropFirst()).allSatisfy { $0.end <= $1.start + 0.00001 && $0.start < $0.end },
          "word estimates are monotonic and seekable")
    check(words.first!.start > 0 && words.last!.end <= 42, "estimate stays inside track")
    check(ref.estimatedLines(duration: .nan).isEmpty && ref.estimatedLines(duration: 0).isEmpty, "no invented track length")
    check(GenReference(lines: [" ", "[Verse 1]"]) == nil, "empty reference has no display stage")
    check(GenReference(lines: ["only"])?.estimatedLines(duration: 5).first?.words.count == 1, "one word still animates")
}

// Provided lyrics must keep the stage visible with timed words across the entire track.
do {
    let track = TrackInfo(id: "spotify:track:3C4rPkAvQh6NYkabvKu4Vv", title: "Tostitos", artist: "blackten", album: "", duration: 81.014)
    let personal = PersonalLyrics.lyrics(for: track)
    check(personal != nil, "provided lyrics match track")
    if let personal {
        check(personal.playbackRange == nil, "provided lyrics keep full-song effect playback without clipping intro/outro")
        check(!personal.lines.isEmpty && personal.lines.allSatisfy { !$0.words.isEmpty }, "provided lyrics supply timed words")
    }
}

if failures > 0 { print("\n\(failures) FAILED"); exit(1) }
print("\nALL PASSED")
