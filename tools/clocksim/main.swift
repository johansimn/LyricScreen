import AppKit
import IOKit.ps
import QuartzCore

// Clock simulator: tools/clocksim.sh [profile|all|bench|demand] [seconds] [seed]
//
// Drives the real LyricsClock with synthetic player readings and a 120 Hz display, then reports what a
// viewer of the lock screen would see:
//   rate      instantaneous song-time rate between displayed frames (1.000 = perfect), min / max,
//             and how many times per minute it changes (> 0.2 %): speed wobble
//   jump      largest per-frame deviation from the nominal advance (ms of song time)
//   back      displayed frames whose song time went backwards (lit words flicker back), outside seeks
//   flicker   backward crossings of a 0.3 s word grid (a lit word un-lighting)
//   sync      |displayed song time - true song time| at the frame's presentation time, max / p95 / mean,
//             in steady state (3 s after each seek / pause / resume excluded)
// Profiles: spotify (ms precision, Apple Event latency jitter, outliers, stale readings),
//           music (same, less player jitter), musicwhole (positions floored to whole seconds),
//           clean (no jitter at all). Each run: 600 s with 80 ppm audio-clock drift, a forward seek,
//           a backward seek, a pause / resume, a 0.35 s buffering stall reported as "playing" and a restart.
// `bench` times the per-frame power-source query and album-art colour extraction on this machine.
// `demand` prints how long each style asks for each frame rate over the preview sample.
// Build with -D BASELINE to drive the clock API before this change.

let args = CommandLine.arguments
let mode = args.count > 1 ? args[1] : "all"
let duration = args.count > 2 ? Double(args[2]) ?? 600 : 600
let debugSync = ProcessInfo.processInfo.environment["DEBUG"] != nil
let seedArg = args.count > 3 ? UInt64(args[3]) ?? 7 : 7

struct Profile {
    var name: String
    var playerSigma = 0.008       // player-side Gaussian error (s)
    var staleRate = 0.03          // fraction of readings that report a stale position (behind)
    var staleRange = 0.08...0.20
    var quantum = 0.001           // reported position resolution (s)
    var floorQuantum = false      // whole-second floor instead of rounding
    var jitter = true             // Apple Event round-trip jitter and outliers
    var drift = 80e-6             // audio clock vs host clock
}

let profiles: [Profile] = [
    Profile(name: "spotify"),
    Profile(name: "music", playerSigma: 0.004),
    Profile(name: "musicwhole", playerSigma: 0.004, quantum: 1, floorQuantum: true),
    Profile(name: "clean", playerSigma: 0, staleRate: 0, jitter: false),
]

struct Rand {
    var r: SeededRandom
    mutating func u() -> Double { r.unit() }
    mutating func range(_ a: Double, _ b: Double) -> Double { a + (b - a) * r.unit() }
    mutating func gauss() -> Double {
        let u1 = max(r.unit(), 1e-12), u2 = r.unit()
        return sqrt(-2 * log(u1)) * cos(2 * .pi * u2)
    }
}

/// The true player: piecewise segments of (host start, position at start, advancing?, reported state).
struct Truth {
    struct Seg { var host: Double; var pos: Double; var advancing: Bool; var reportedPlaying: Bool; var kind: String }
    var segs: [Seg] = []
    let drift: Double

    func seg(at h: Double) -> Seg {
        var lo = 0, hi = segs.count
        while lo < hi { let m = (lo + hi) / 2; if segs[m].host <= h { lo = m + 1 } else { hi = m } }
        return segs[max(lo - 1, 0)]
    }
    func position(at h: Double) -> Double {
        let s = seg(at: h)
        return s.advancing ? s.pos + (h - s.host) * (1 + drift) : s.pos
    }
    mutating func add(_ h: Double, pos: Double? = nil, advancing: Bool, reported: Bool, kind: String) {
        let p = pos ?? position(at: h)
        segs.append(Seg(host: h, pos: p, advancing: advancing, reportedPlaying: reported, kind: kind))
    }
}

struct SimResult {
    var rateMin = Double.infinity, rateMax = -Double.infinity
    var rateChangesPerMin = 0.0
    var maxJumpMs = 0.0
    var backSteps = 0, maxBackMs = 0.0
    var flicker = 0
    var syncMax = 0.0, syncP95 = 0.0, syncMean = 0.0
    var snaps = 0, confirms = 0
}

@MainActor
func simulate(_ p: Profile, seconds: Double, seed: UInt64) -> SimResult {
    var rnd = Rand(r: SeededRandom(seed, 99))
    let P = 1.0 / 120
    let start = 1000.0                       // host time of the first frame
    let end = start + seconds

    // Scenario, scaled to the run length.
    var truth = Truth(drift: p.drift)
    truth.add(start - 5, pos: 30, advancing: true, reported: true, kind: "start")
    let f = seconds / 600
    let seekFwd = start + 200 * f, seekBack = start + 300 * f
    let pauseAt = start + 400 * f, resumeAt = pauseAt + 10
    let stallAt = start + 450 * f, restartAt = start + 550 * f
    truth.add(seekFwd, pos: truth.position(at: seekFwd) + 40, advancing: true, reported: true, kind: "seek+40")
    truth.add(seekBack, pos: truth.position(at: seekBack) - 25, advancing: true, reported: true, kind: "seek-25")
    truth.add(pauseAt, advancing: false, reported: false, kind: "pause")
    truth.add(resumeAt, advancing: true, reported: true, kind: "resume")
    truth.add(stallAt, advancing: false, reported: true, kind: "stall")
    truth.add(stallAt + 0.35, advancing: true, reported: true, kind: "stall end")
    truth.add(restartAt, pos: 0.2, advancing: true, reported: true, kind: "restart")
    let events = truth.segs.map(\.host).filter { $0 > start }
    let notified: [Double] = [pauseAt, resumeAt]   // players post a distributed notification on play / pause

    let clock = LyricsClock()
    clock.perceptualLead = 0
#if !BASELINE
    let frame = FrameTime()
#endif

    // Polls: the 1 s repeating timer (tolerance 0.2 s), notification polls, confirmation polls.
    var polls: [Double] = stride(from: start - 3, to: end, by: 1.0).map { $0 + rnd.range(0, 0.2) }
    polls += notified.map { $0 + 0.03 }
    polls.sort()
    struct Reading { var apply: Double; var pos: Double; var playing: Bool; var host: Double; var u: Double }
    var pending: [Reading] = []
    var inFlightUntil = -Double.infinity

    func makeReading(at s: Double) -> Reading {
        func rtt() -> Double {
            guard p.jitter else { return 0.006 }
            let x = rnd.u()
            if x < 0.03 { return rnd.range(0.10, 0.40) }       // occasional Apple Event stall
            if x < 0.12 { return rnd.range(0.03, 0.08) }
            return rnd.range(0.004, 0.024)
        }
        let r1 = rtt()                                 // player state
        let sent = s + r1
        let r2 = rtt()                                 // position
        let sampled = sent + r2 * (p.jitter ? rnd.range(0.25, 0.9) : 0.5)   // the player answers late in the round trip
        let stamp = sent + r2 / 2
        let seg = truth.seg(at: sampled)
        var pos = truth.position(at: sampled) + p.playerSigma * rnd.gauss()
        if p.staleRate > 0, rnd.u() < p.staleRate { pos -= rnd.range(p.staleRange.lowerBound, p.staleRange.upperBound) }
        pos = p.floorQuantum ? floor(pos / p.quantum) * p.quantum : (pos / p.quantum).rounded() * p.quantum
        let apply = sent + r2 + rtt() + rnd.range(0.0005, 0.003)   // track id, then the hop to main
        return Reading(apply: apply, pos: max(pos, 0), playing: seg.reportedPlaying, host: stamp, u: r2 / 2)
    }

    // Displayed frames: what the glass shows at each vsync = the last value committed (published + 2 ms) before it.
    var published: [(commit: Double, t: Double)] = []
    var shown: [(host: Double, t: Double)] = []
    var snaps = 0, confirms = 0
    var nextPoll = 0
    var k = Int((start / P).rounded(.up))
    var res = SimResult()

    while Double(k) * P < end {
        let callback = Double(k) * P + rnd.range(0.0002, 0.0015)
        // Readings that land on the main thread before this frame's callback.
        while nextPoll < polls.count, polls[nextPoll] < callback {
            let s = polls[nextPoll]; nextPoll += 1
            if s < inFlightUntil { continue }          // NowPlaying skips a poll while one is in flight
            let r = makeReading(at: s)
            inFlightUntil = r.apply
            pending.append(r)
        }
        pending.sort { $0.apply < $1.apply }
        while let r = pending.first, r.apply < callback {
            pending.removeFirst()
#if BASELINE
            let before = clock.anchor
            clock.ingest(position: r.pos, playing: r.playing, atHost: r.host)
            // NowPlaying.syncClock -> clockDidJump -> FrameDriver.reevaluate() -> publish(CACurrentMediaTime())
            if clock.anchor.rate != before.rate || clock.anchor.slewEnd == clock.anchor.hostTime {
                snaps += 1
                clock.publish(atHost: r.apply)
                published.append((r.apply + 0.002, clock.frameTime))
            }
#else
            let result = clock.ingest(position: r.pos, playing: r.playing, atHost: r.host, uncertainty: r.u, now: r.apply)
            switch result {
            case .snapped: snaps += 1
            case .needsConfirmation:
                confirms += 1
                let at = r.apply + NowPlaying.confirmDelay
                if at >= inFlightUntil { polls.insert(at, at: nextPoll); polls[nextPoll...].sort() }
            default: break
            }
#endif
        }
        let target = Double(k + 1) * P
#if BASELINE
        clock.publish(atHost: target)
        published.append((callback + 0.002, clock.frameTime))
#else
        frame.publish(clock, atHost: target)
        published.append((callback + 0.002, frame.t))
#endif
        k += 1
    }

    // Presentation: for vsync v, the latest commit at or before it.
    var j = 0
    var latest = published.first?.t ?? 0
    var v = Int((start / P).rounded(.up)) + 1
    while Double(v) * P < end - P {
        let vh = Double(v) * P
        while j < published.count, published[j].commit <= vh { latest = published[j].t; j += 1 }
        shown.append((vh, latest))
        v += 1
    }

    // Metrics.
    func nearEvent(_ h: Double, within w: Double) -> Bool { events.contains { h >= $0 && h < $0 + w } }
    var errs: [Double] = []
    var lastDebug = -Double.infinity
    var lastRate: Double?
    var changes = 0
    var playingSeconds = 0.0
    for i in 1..<shown.count {
        let (h0, s0) = shown[i - 1], (h1, s1) = shown[i]
        let seg = truth.seg(at: h1)
        let d = s1 - s0
        let seekish = abs(d) > 1.0 || nearEvent(h1, within: 0.02) && abs(d - (h1 - h0)) > 0.3
        if seekish { lastRate = nil; continue }
        if d < -1e-9 {
            res.backSteps += 1
            res.maxBackMs = max(res.maxBackMs, -d * 1000)
            if floor(s1 / 0.3) < floor(s0 / 0.3) { res.flicker += 1 }
        }
        guard seg.advancing || seg.reportedPlaying, truth.seg(at: h0).host == seg.host else { lastRate = nil; continue }
        playingSeconds += h1 - h0
        let rate = d / (h1 - h0)
        res.rateMin = min(res.rateMin, rate); res.rateMax = max(res.rateMax, rate)
        if let lr = lastRate, abs(rate - lr) > 0.002 { changes += 1 }
        lastRate = rate
        if debugSync, abs(d - (h1 - h0)) > 0.01 {
            print(String(format: "  jump %+.1f ms at %.3f s (segment '%@' since %.2f s)", (d - (h1 - h0)) * 1000, h1 - start, seg.kind, seg.host - start))
        }
        res.maxJumpMs = max(res.maxJumpMs, abs(d - (h1 - h0)) * 1000)
        if !nearEvent(h1, within: 3), seg.advancing {
            let e = abs(s1 - truth.position(at: h1))
            errs.append(e)
            if debugSync, e > 0.05, h1 - lastDebug > 0.5 {
                lastDebug = h1
                print(String(format: "  sync %.0f ms at %.2f s (segment '%@' since %.2f s), shown %.3f true %.3f", e * 1000, h1 - start, seg.kind, seg.host - start, s1, truth.position(at: h1)))
            }
        }
    }
    res.rateChangesPerMin = Double(changes) / max(playingSeconds / 60, 1e-9)
    errs.sort()
    if !errs.isEmpty {
        res.syncMax = errs.last!
        res.syncP95 = errs[Int(Double(errs.count - 1) * 0.95)]
        res.syncMean = errs.reduce(0, +) / Double(errs.count)
    }
    res.snaps = snaps; res.confirms = confirms
    return res
}

func report(_ p: Profile, _ r: SimResult) {
    print(String(format: "%-11@ rate %.4f..%.4f  changes %5.1f/min  jump %5.2f ms  back %3d (max %5.1f ms)  flicker %2d  sync max %5.1f p95 %5.1f mean %5.1f ms  snaps %d confirms %d",
                 p.name, r.rateMin, r.rateMax, r.rateChangesPerMin, r.maxJumpMs, r.backSteps, r.maxBackMs, r.flicker,
                 r.syncMax * 1000, r.syncP95 * 1000, r.syncMean * 1000, r.snaps, r.confirms))
}

@MainActor func bench() {
    func time(_ n: Int, _ body: () -> Void) -> Double {
        let t0 = CACurrentMediaTime(); for _ in 0..<n { body() }; return (CACurrentMediaTime() - t0) / Double(n) * 1e6
    }
    let ac = time(2000) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return }
        _ = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue()
    }
    let lpm = time(2000) { _ = ProcessInfo.processInfo.isLowPowerModeEnabled }
    print(String(format: "power source query (old per-frame fpsCeiling): %.1f us per call; isLowPowerModeEnabled %.2f us", ac, lpm))

    // A 640 x 640 JPEG like Spotify's cover art.
    let side = 640
    var px = [UInt8](repeating: 255, count: side * side * 4)
    var g = SeededRandom(5)
    for y in 0..<side { for x in 0..<side {
        let n = g.unit() * 0.15, i = (y * side + x) * 4
        px[i] = UInt8(min(255, (Double(x) / 640 * 0.8 + n) * 255)); px[i + 1] = UInt8(min(255, (0.3 + n) * 255))
        px[i + 2] = UInt8(Double(y) / 640 * 255)
    } }
    let ctx = CGContext(data: &px, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85])!
    var colors: LyricColors?
    let art = time(20) { colors = AlbumColors.colors(from: NSImage(data: jpeg)!) }
    print(String(format: "album colours, NSImage path (old, ran on main): %.2f ms per 640 px cover (%d KB) -> %@", art / 1000, jpeg.count / 1024, colors.map { "\($0.highlight)" } ?? "nil"))
    let art2 = time(20) { colors = AlbumColors.colors(from: jpeg) }
    print(String(format: "album colours, ImageIO thumbnail path (new, off main): %.2f ms -> %@", art2 / 1000, colors.map { "\($0.highlight)" } ?? "nil"))
}

@MainActor func demandReport() {
    let tl = LyricsTimeline(songID: "style-preview", lines: StyleSample.lyrics.lines, duration: StyleSample.length)
    var env = StyleEnvironment(canvas: CGSize(width: 1512, height: 560))
    env.seed = stableHash(tl.songID)
    print("share of the preview sample at each demanded frame rate (sampled every 2 ms):")
    for id in StyleID.allCases {
        let stage = PreparedStage.make(id, tl, env)
        var buckets: [String: Int] = [:]
        var n = 0
        for i in 0..<Int(StyleSample.length / 0.002) {
            let t = Double(i) * 0.002
            let key: String
            switch stage.demand(at: t, env: env) {
            case .idle: key = "idle"
            case .animating(let f): key = "\(Int(f))"
            }
            buckets[key, default: 0] += 1; n += 1
        }
        let order = ["120", "60", "30", "24", "20", "10", "idle"]
        let line = (order + buckets.keys.filter { !order.contains($0) }.sorted()).compactMap { k in
            buckets[k].map { String(format: "%@ %4.1f%%", k, Double($0) / Double(n) * 100) }
        }.joined(separator: "  ")
        print(String(format: "  %-16@ %@", id.rawValue, line))
    }
}

MainActor.assumeIsolated {
    switch mode {
    case "bench": bench()
    case "demand": demandReport()
    default:
        let chosen = mode == "all" ? profiles : profiles.filter { $0.name == mode }
        if chosen.isEmpty { print("profiles: \(profiles.map(\.name).joined(separator: " ")) | all | bench | demand"); exit(2) }
#if BASELINE
        print("clock: BASELINE")
#else
        print("clock: current")
#endif
        for p in chosen {
            var worst = SimResult()
            let seeds: [UInt64] = [seedArg, seedArg + 1, seedArg + 2]
            for s in seeds {
                let r = simulate(p, seconds: duration, seed: s)
                if s == seedArg { worst = r } else {
                    worst.rateMin = min(worst.rateMin, r.rateMin); worst.rateMax = max(worst.rateMax, r.rateMax)
                    worst.rateChangesPerMin = max(worst.rateChangesPerMin, r.rateChangesPerMin)
                    worst.maxJumpMs = max(worst.maxJumpMs, r.maxJumpMs)
                    worst.backSteps += r.backSteps; worst.maxBackMs = max(worst.maxBackMs, r.maxBackMs)
                    worst.flicker += r.flicker
                    worst.syncMax = max(worst.syncMax, r.syncMax); worst.syncP95 = max(worst.syncP95, r.syncP95)
                    worst.syncMean = max(worst.syncMean, r.syncMean)
                    worst.snaps += r.snaps; worst.confirms += r.confirms
                }
            }
            report(p, worst)
        }
        print("(worst of 3 seeds for rates / jump / sync; back steps, flicker, snaps and confirms summed over the 3 runs)")
    }
}
