import Foundation

// Stand-ins for app types that Clock.swift names but these tests do not exercise.
struct LyricsTimeline: Sendable {}
struct AlbumBackground: Sendable, Hashable {}
enum FrameRateLimit: Sendable {
    case infinite
    var fps: Float? { nil }
}
@MainActor final class AppSettings {
    static let shared = AppSettings()
    var frameRateLimit: FrameRateLimit = .infinite
}
final class SyncLog: @unchecked Sendable {
    static let shared: SyncLog? = nil
    func write(_ s: String) {}
}

private var checks = 0
private var failures: [String] = []

private func check(_ condition: Bool, _ message: String) {
    checks += 1
    if !condition { failures.append(message) }
}

private func near(_ a: Double, _ b: Double, _ tolerance: Double) -> Bool {
    abs(a - b) <= tolerance
}

@MainActor
private func testAnchor() {
    let anchor = PlaybackAnchor(songTime: 10, hostTime: 100, rate: 1, slewRate: 1.1, slewEnd: 102)
    check(near(anchor.songTime(atHost: 101), 11.1, 1e-9), "anchor: slew rate")
    check(near(anchor.songTime(atHost: 103), 13.2, 1e-9), "anchor: settled rate")
    check(near(anchor.settledSongTime(atHost: 101), 11.2, 1e-9), "anchor: settled projection")
    check(near(anchor.hostTime(forSong: 13.2) ?? -1, 103, 1e-9), "anchor: inverse time")
    let paused = PlaybackAnchor(songTime: 10, hostTime: 100, rate: 0)
    check(paused.songTime(atHost: 200) == 10, "anchor: paused time")
    check(paused.hostTime(forSong: 10) == nil, "anchor: paused inverse")
}

@MainActor
private func testClockDeadbandAndSlew() {
    let clock = LyricsClock()
    clock.perceptualLead = 0
    check(clock.ingest(position: 10, playing: true, atHost: 100, now: 100) == .snapped, "clock: initial snap")
    check(clock.ingest(position: 11.02, playing: true, atHost: 101, now: 101) == .unchanged, "clock: dead band")
    check(clock.ingest(position: 12.10, playing: true, atHost: 102, now: 102) == .pending, "clock: first out-of-band read")
    check(clock.ingest(position: 13.10, playing: true, atHost: 103, now: 103) == .slewing, "clock: confirmed small correction")
    check(clock.anchor.rate == 1 && clock.anchor.slewRate > 1, "clock: correction advances")
    check(near(clock.songTime(atHost: 106), 16.1, 0.02), "clock: correction converges")
}

@MainActor
private func testClockOutlier() {
    let clock = LyricsClock()
    _ = clock.ingest(position: 10, playing: true, atHost: 100, now: 100)
    _ = clock.ingest(position: 11, playing: true, atHost: 101, now: 101)
    let epoch = clock.epoch
    check(clock.ingest(position: 11.5, playing: true, atHost: 102, now: 102) == .pending, "clock: outlier held")
    let contradictory = clock.ingest(position: 13.0, playing: true, atHost: 103, now: 103)
    check(contradictory == .unchanged || contradictory == .pending, "clock: contradictory read does not confirm")
    check(clock.epoch == epoch, "clock: outlier did not snap")
    _ = clock.ingest(position: 14.0, playing: true, atHost: 104, now: 104)
    check(clock.epoch == epoch, "clock: normal read resumes without a snap")
}

@MainActor
private func testSeekConfirmation() {
    let clock = LyricsClock()
    _ = clock.ingest(position: 10, playing: true, atHost: 100, now: 100)
    _ = clock.ingest(position: 11, playing: true, atHost: 101, now: 101)
    let epoch = clock.epoch
    check(clock.ingest(position: 51, playing: true, atHost: 102, now: 102) == .needsConfirmation, "clock: seek asks for confirmation")
    check(clock.epoch == epoch, "clock: unconfirmed seek does not snap")
    check(clock.ingest(position: 51.05, playing: true, atHost: 102.08, now: 102.08) == .snapped, "clock: confirmed seek snaps")
    check(clock.epoch == epoch + 1, "clock: seek increments epoch")
    check(near(clock.anchor.songTime, 51.05, 1e-9), "clock: seek destination")

    let stale = LyricsClock()
    _ = stale.ingest(position: 10, playing: true, atHost: 100, now: 100)
    _ = stale.ingest(position: 11, playing: true, atHost: 101, now: 101)
    let staleEpoch = stale.epoch
    check(stale.ingest(position: 51, playing: true, atHost: 102, now: 102) == .needsConfirmation, "clock: stale seek held")
    check(stale.ingest(position: 21, playing: true, atHost: 102.08, now: 102.08) == .needsConfirmation, "clock: contradictory seek held")
    check(stale.epoch == staleEpoch, "clock: contradictory seek does not snap")
}

@MainActor
private func testWholeSecondSeek() {
    let clock = LyricsClock()
    _ = clock.ingest(position: 10, playing: true, atHost: 100, now: 100)
    _ = clock.ingest(position: 11, playing: true, atHost: 101, now: 101)
    _ = clock.ingest(position: 12, playing: true, atHost: 102, now: 102)
    check(clock.ingest(position: 52, playing: true, atHost: 103, now: 103) == .needsConfirmation, "whole-second: seek held")
    check(clock.ingest(position: 52, playing: true, atHost: 103.08, now: 103.08) == .snapped, "whole-second: seek snaps")
    check(near(clock.anchor.songTime, 52.25, 1e-9), "whole-second: snap uses a quarter-second bias")
}

@MainActor
private func testPauseResume() {
    let clock = LyricsClock()
    _ = clock.ingest(position: 10, playing: true, atHost: 100, now: 100)
    _ = clock.ingest(position: 11, playing: true, atHost: 101, now: 101)
    check(clock.ingest(position: 11.1, playing: false, atHost: 101.5, now: 101.5) == .stopped, "clock: pause")
    let frozen = clock.songTime(atHost: 102)
    check(clock.ingest(position: 11.1, playing: false, atHost: 102, now: 102) == .unchanged, "clock: paused hold")
    check(near(clock.songTime(atHost: 103), frozen, 1e-9), "clock: paused time does not advance")
    check(clock.ingest(position: 11.4, playing: true, atHost: 102.5, now: 102.5) == .started, "clock: resume")
    check(clock.anchor.rate == 1, "clock: resume runs")
}

@MainActor
private func testSyncOffsetEasing() {
    let clock = LyricsClock()
    _ = clock.ingest(position: 0, playing: true, atHost: 100, now: 100)
    clock.setSyncOffset(0.3, immediate: true, now: 100)
    clock.setSyncOffset(0.6, now: 100)
    let a = clock.syncOffset(atHost: 100.1)
    let b = clock.syncOffset(atHost: 101)
    let c = clock.syncOffset(atHost: 104)
    check(a > 0.3 && a < 0.6, "sync: offset eases in")
    check(b > a && b < 0.6, "sync: offset advances")
    check(near(c, 0.6, 1e-9), "sync: offset reaches target")
    check(clock.syncTarget == 0.6, "sync: target")
}

@MainActor
private func testFrameTimeMonotonic() {
    let clock = LyricsClock()
    let frame = FrameTime()
    _ = clock.ingest(position: 10, playing: true, atHost: 100, now: 100)
    frame.publish(clock, atHost: 100)
    let first = frame.t
    _ = clock.ingest(position: 9.5, playing: true, atHost: 101, now: 101)
    _ = clock.ingest(position: 9.5, playing: true, atHost: 102, now: 102)
    frame.publish(clock, atHost: 102)
    check(frame.t >= first, "frame: no backward step within an epoch")
}

private func testPeakOffset() {
    check(near(LyricAligner.peakOffset([0.0, 1, 0], at: 1), 0, 1e-9), "aligner: symmetric peak")
    check(near(LyricAligner.peakOffset([0.0, 1, 0.5], at: 1), 1.0 / 6.0, 1e-9), "aligner: sub-step peak")
    check(LyricAligner.peakOffset([1.0, 0, 1], at: 1) == 0, "aligner: valley is not a peak")
}

private func testAlignerSynthetic() {
    let words = [2.0, 2.37, 2.91, 3.44, 4.02]
    let trueLag = 0.22
    var track = OnsetTrack()
    var t = 0.0
    while t <= 6.0 {
        var value: Float = 0
        for start in words {
            let heard = start - trueLag + LyricAligner.onsetDelay
            let d = abs(t - heard)
            if d < 0.005 { value = max(value, Float(1 - d / 0.005)) }
        }
        track.append(songTime: t, value: value)
        t += OnsetTrack.step
    }
    check(LyricAligner.score(line: 0, starts: words, weights: words.map { _ in 1 }, track: track) != nil,
          "aligner: synthetic line scores")
    let peak = Int(((trueLag + LyricAligner.range) / LyricAligner.step).rounded())
    var curve = [Double](repeating: 0, count: LyricAligner.candidates)
    curve[peak] = 3
    var match = LineMatch(line: 0, curve: curve)
    LyricAligner.refine(&match, starts: words, song: trueLag, track: track)
    check(match.lag.map { near($0, trueLag, 0.02) } ?? false, "aligner: refined line lag")
    let wordErrors = match.wordLags.compactMap { $0 }.map { abs($0 - trueLag) }
    check(!wordErrors.isEmpty, "aligner: word lags found")
    check(wordErrors.allSatisfy { $0 < 0.02 }, "aligner: refined word lags")
}

@MainActor
private func run() -> Int32 {
    testAnchor()
    testClockDeadbandAndSlew()
    testClockOutlier()
    testSeekConfirmation()
    testWholeSecondSeek()
    testPauseResume()
    testSyncOffsetEasing()
    testFrameTimeMonotonic()
    testPeakOffset()
    testAlignerSynthetic()
    if failures.isEmpty {
        print("timingtest: \(checks) checks passed")
        return 0
    }
    for failure in failures { print("FAIL \(failure)") }
    print("timingtest: \(failures.count) of \(checks) checks failed")
    return 1
}

exit(MainActor.assumeIsolated { run() })
