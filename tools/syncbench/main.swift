import Foundation

// Audio-sync benchmark: tools/syncbench.sh [songs] [seedsPerSong] [scenario...]
//
// Like tools/synctest, but over many real word timings (the LyricScreen lyrics caches that carry a
// Lyricsfile) and seeds, with the impairments real songs have: a systematic player lead (the lag
// is drawn from N(mean, 0.2) around -0.3 s), quiet and legato singing (words without an onset),
// sung backing lines and keys that the lyrics don't know about, singer phrasing off the lyric
// data, and line-timed lyrics (word times estimated by WordTimingEstimator, weighted like the app).
// Each song is played through VocalOnsets + LyricAligner line by line as AudioSync does (scores,
// song lag after every new line, the "keep the held lag unless more lines agree" rule).
//
// Scenarios: normal (vocals at realistic levels), quiet (vocals ~20 dB down), none (no vocals:
// every lock is a false lock), shifted (true lags around 0.0 while the prior says -0.31).
// Compile with -D BASELINE to run the original aligner (no prior).

let args = CommandLine.arguments
let songCount = args.count > 1 ? Int(args[1]) ?? 40 : 40
let seedsPerSong = args.count > 2 ? Int(args[2]) ?? 2 : 2
let scenarios = args.count > 3 ? Array(args[3...]) : ["normal", "quiet", "none", "shifted"]
let env = ProcessInfo.processInfo.environment
let maxLines = Int(env["LINES"] ?? "") ?? 24
let priorMean = Double(env["PRIOR"] ?? "") ?? -0.31
let verbose = env["VERBOSE"] != nil
// Impairment knobs (defaults calibrated so the baseline resembles the real sync log).
let keysChance = Double(env["KEYS"] ?? "") ?? 0.2
let backingLevel = Float(env["BACKING"] ?? "") ?? 0.4
let legatoChance = Double(env["LEGATO"] ?? "") ?? 0.2
let lineTimedChance = Double(env["LINETIMED"] ?? "") ?? 0.6
let vocalScale = Float(env["VOCAL"] ?? "") ?? 1
let jitterScale = Double(env["JITTER"] ?? "") ?? 0.35

#if !BASELINE
// Aligner tuning from the environment (defaults: the app's values).
if let v = Double(env["SLOPE"] ?? "") { LyricAligner.evidenceSlope = v }
if let v = Double(env["CAP"] ?? "") { LyricAligner.evidenceCap = v }
if let v = Double(env["FLOOR"] ?? "") { LyricAligner.evidenceFloor = v }
if let v = Double(env["WEIGHT"] ?? "") { LyricAligner.evidenceWeight = v }
if let v = Double(env["K"] ?? "") { LyricAligner.lockFactor = v }
if let v = Double(env["MASS"] ?? "") { LyricAligner.lockMass = v }
if let v = Double(env["DELAY"] ?? "") { LyricAligner.onsetDelay = v }
if let v = Int(env["CONFIRM"] ?? "") { LyricAligner.confirmLines = v }
if let v = Double(env["ALIAS"] ?? "") { LyricAligner.aliasRatio = v }
let priorSigma = Double(env["PSIGMA"] ?? "") ?? LagPrior.defaultSigma
let usePrior: LagPrior? = env["NOPRIOR"] != nil ? nil : LagPrior(mean: priorMean, sigma: priorSigma)
#endif

struct RNG {
    var s: UInt64
    init(_ seed: UInt64) { s = seed &* 0x9E3779B97F4A7C15 &+ 0x2545F4914F6CDD1D; for _ in 0..<4 { _ = next() } }
    mutating func next() -> Double { s = s &* 6364136223846793005 &+ 1442695040888963407; return Double(s >> 11) / Double(1 << 53) }
    mutating func gauss() -> Double { let u = max(next(), 1e-12), v = next(); return sqrt(-2 * log(u)) * cos(2 * .pi * v) }
    mutating func range(_ a: Double, _ b: Double) -> Double { a + (b - a) * next() }
    mutating func chance(_ p: Double) -> Bool { next() < p }
}

// MARK: Songs

struct Stored: Decodable { let lyricsfile: String? }
let dir = NSHomeDirectory() + "/Library/Caches/LyricScreen/Lyrics"
let files = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasSuffix(".json") }.sorted()
var songs: [(name: String, lines: [TimedLine])] = []
for f in files {
    guard let data = FileManager.default.contents(atPath: dir + "/" + f),
          let s = try? JSONDecoder().decode(Stored.self, from: data), let lf = s.lyricsfile else { continue }
    let parsed = Lyricsfile.parse(lf)
    guard !parsed.instrumental else { continue }
    let sung = parsed.lines.filter { $0.words.count >= 3 }
    guard sung.count >= 8 else { continue }
    songs.append((f, parsed.lines))
}
// Spread the picks over the whole (alphabetical) catalogue.
if let only = env["SONG"] { songs = songs.filter { $0.name.contains(only) } }
let picked: [(name: String, lines: [TimedLine])] = songs.isEmpty ? [] :
    (0..<min(songCount, songs.count)).map { songs[$0 * songs.count / min(songCount, songs.count)] }
guard !picked.isEmpty else { print("no word-timed lyrics caches in \(dir)"); exit(1) }

// MARK: One simulated play

// DUMP=1: histograms of line-curve values at the true lag vs. away from it (calibrates the aligner).
let dump = env["DUMP"] != nil
let calOffset = Double(env["CALOFF"] ?? "") ?? 0   // where the "true" histogram is taken, relative to the true lag
let histLock = NSLock()
var histTrue = [Int](repeating: 0, count: 64), histAway = [Int](repeating: 0, count: 64)
var profile = [Double](repeating: 0, count: 61), profileN = 0
var erp = [Double](repeating: 0, count: 41), erpN = 0
@Sendable func bin(_ c: Double) -> Int { min(max(Int(((c + 4) / 0.25).rounded(.down)), 0), 63) }

struct Outcome {
    var trueLag = 0.0
    var scoredLines = 0          // sung lines (>= 3 words) heard
    var firstLock: Int?          // sung-line index at which the song lag was first clear
    var firstLag: Double?
    var finalLag: Double?
    var nearLines = 0            // lines whose own peak is within 80 ms of the truth
    var peakLines = 0            // lines with a score
}

func simulate(song: [TimedLine], scenario: String, seed: UInt64) -> Outcome {
    var r = RNG(seed)
    let mean = scenario == "shifted" ? 0.0 : -0.3
    let trueLag = min(max(mean + 0.2 * r.gauss(), -1.0), 1.0)
    let vocal: Float
    switch scenario {
    case "none": vocal = 0
    case "quiet": vocal = Float(r.range(0.03, 0.06))
    default: vocal = Float(r.range(0.12, 0.45)) * vocalScale
    }
    let lineTimed = r.chance(lineTimedChance)

    // Song section: first sung line, up to maxLines sung lines.
    guard let firstIdx = song.firstIndex(where: { $0.words.count >= 3 }) else { return Outcome() }
    var section: [TimedLine] = []
    var sungCount = 0
    for l in song[firstIdx...] {
        section.append(l)
        if l.words.count >= 3 { sungCount += 1 }
        if sungCount >= maxLines { break }
    }
    // What the aligner sees: the source word times, or words estimated from line times.
    let shown: [LyricLine]
    if lineTimed {
        let stripped = section.map { TimedLine(start: $0.start, end: nil, text: $0.text, words: []) }
        shown = WordTimingEstimator().resolve(stripped, duration: nil).lines
    } else {
        shown = WordTimingEstimator().resolve(section, duration: nil).lines
    }

    let sr = 48_000.0
    let t0 = max(0, section[0].start - 3)
    let tEnd = (section.last!.words.last?.end ?? section.last!.start + 3) + 2.5
    let n = Int((tEnd - t0) * sr)
    var mix = [Float](repeating: 0, count: n)
    func add(_ t: Double, _ len: Double, _ f: (Double) -> Float) {
        let a = max(Int((t - t0) * sr), 0), b = min(Int((t + len - t0) * sr), n)
        guard a < b else { return }
        for i in a..<b { mix[i] += f(t0 + Double(i) / sr - t) }
    }

    // Accompaniment: drums, bass, pads; keys whose notes ignore the words.
    let beat = 60 / r.range(80, 130)
    var t = t0 + r.range(0, beat)
    var k = 0
    var hatSeed = RNG(seed ^ 0xABCDEF)
    while t < tEnd {
        add(t, 0.18) { x in Float(sin(2 * .pi * (120 - 70 * min(x / 0.1, 1)) * x) * exp(-x * 18)) * 0.9 }
        if k % 2 == 1 { add(t, 0.16) { x in Float((hatSeed.next() * 2 - 1) * exp(-x * 22)) * 0.5 } }
        add(t + beat / 2, 0.04) { x in Float((hatSeed.next() * 2 - 1) * exp(-x * 90)) * 0.25 }
        let bassF = [55.0, 61.7, 49.0, 65.4][k / 4 % 4]
        add(t, beat * 0.95) { x in Float(sin(2 * .pi * bassF * x) + 0.4 * sin(4 * .pi * bassF * x)) * 0.25 * Float(min(x / 0.01, 1)) }
        // Keys: a plucked harmonic note on some eighths (pitched onsets in the vocal band).
        for e in 0..<2 where r.chance(keysChance) {
            let f = 220 * pow(2, Double(Int(r.range(0, 24))) / 12)
            add(t + Double(e) * beat / 2, 0.5) { x in
                var s = 0.0
                for h in 1...6 { s += sin(2 * .pi * f * Double(h) * x) * pow(0.6, Double(h - 1)) }
                return Float(s * exp(-x * 6) * min(x / 0.005, 1)) * 0.07
            }
        }
        t += beat; k += 1
    }
    var pt = t0 + 0.3
    let bar = beat * 4
    while pt < tEnd {
        let root = [220.0, 246.9, 196.0, 261.6][Int((pt - t0) / bar) % 4]
        for f in [root, root * 1.26, root * 1.5] {
            add(pt, bar) { x in
                var s = 0.0
                for h in 1...5 { s += sin(2 * .pi * f * Double(h) * x) / Double(h * h) }
                return Float(s) * 0.09 * Float(min(x / 0.08, 1))
            }
        }
        pt += bar
    }

    func sing(at heard: Double, length len: Double, f0: Double, attack: Double, level: Float) {
        add(heard, len + 0.03) { x in
            let env = min(x / attack, 1) * (x > len ? max(1 - (x - len) / 0.03, 0) : 1)
            let f = f0 * (1 + 0.012 * sin(2 * .pi * 5.5 * x))
            var s = 0.0
            for h in 1...9 { s += sin(2 * .pi * f * Double(h) * x) * pow(0.72, Double(h - 1)) }
            return Float(s * env) * level * 0.35
        }
    }

    if vocal > 0 {
        // Lead: the true (source) word times, heard at word time - trueLag, plus phrasing.
        let songF = r.range(170, 300)
        for line in section where !line.words.isEmpty {
            let lineJitter = 0.06 * jitterScale * r.gauss()
            var f0 = songF
            var i = 0
            while i < line.words.count {
                let w = line.words[i]
                let heard = w.start - trueLag + lineJitter + 0.04 * jitterScale * r.gauss()
                // Legato run: the next word(s) continue this note without a new onset.
                var j = i + 1
                while j < line.words.count && r.chance(legatoChance) { j += 1 }
                let endWord = line.words[j - 1]
                let next = j < line.words.count ? line.words[j].start - trueLag + lineJitter : endWord.end - trueLag + lineJitter
                // A consonant / breath dip before the next onset (none inside a legato run).
                let len = max(min(next - heard - r.range(0.05, 0.1), 0.9), 0.1)
                f0 = songF * pow(2, Double(Int(r.range(-4, 6))) / 12)
                sing(at: heard, length: len, f0: f0, attack: r.range(0.015, 0.09), level: vocal * Float(r.range(0.7, 1.15)))
                i = j
            }
        }
        // Backing vocals / ad-libs at times unrelated to the lyrics.
        var bt = t0 + r.range(1, 4)
        while backingLevel > 0 && bt < tEnd {
            sing(at: bt, length: r.range(0.2, 0.7), f0: songF * pow(2, Double(Int(r.range(-5, 8))) / 12),
                 attack: r.range(0.02, 0.1), level: vocal * backingLevel)
            bt += r.range(0.6, 3.0)
        }
    }

    // Analysis in 480-sample buffers, like the tap; each sung line is scored as soon as the
    // audio covers it (the track keeps only ~2 minutes), then the song lag, like AudioSync.
    var out = Outcome()
    out.trueLag = trueLag
    var matches: [LineMatch] = []
    var held: SongLag?
    let sung = shown.enumerated().filter { $0.element.words.count >= 3 }
    var nextLine = 0
    let onsets = VocalOnsets(sampleRate: sr)
    var track = OnsetTrack()
    var i = 0
    while i < n && nextLine < sung.count {
        let chunk = Array(mix[i..<min(i + 480, n)])
        for f in onsets.push(chunk, host: t0 + Double(i) / sr) { track.append(songTime: f.host, value: f.value) }
        i += 480
        while nextLine < sung.count, let last = sung[nextLine].element.words.last?.start,
              track.end >= last + LyricAligner.padding || i >= n {
            let (li, line) = sung[nextLine]
            let sungIndex = nextLine
            nextLine += 1
            out.scoredLines = sungIndex + 1
            let starts = line.words.map(\.start)
            let weights = line.words.indices.map { $0 == 0 || line.timing == .source ? 1.0 : 0.4 }
            guard let m = LyricAligner.score(line: li, starts: starts, weights: weights, track: track) else {
                if env["DEBUG"] != nil { print(String(format: "    line %2d no score", sungIndex)) }
                continue
            }
            out.peakLines += 1
            if let best = m.curve.indices.max(by: { m.curve[$0] < m.curve[$1] }) {
                if abs(LyricAligner.lag(at: best) - trueLag) <= 0.08 { out.nearLines += 1 }
                if env["DEBUG"] != nil { print(String(format: "    line %2d peak %+.2f z %.1f (true %+.2f, z at true %.1f) %@", sungIndex, LyricAligner.lag(at: best), m.curve[best], trueLag,
                                                      m.curve[Int(((trueLag + LyricAligner.range) / LyricAligner.step).rounded())], line.timing == .source ? "src" : "est")) }
            }
            if dump {
                let ti = Int(((trueLag + calOffset + LyricAligner.range) / LyricAligner.step).rounded())
                histLock.lock()
                histTrue[bin(m.curve[ti])] += 1
                for c in m.curve.indices where abs(c - ti) > 15 { histAway[bin(m.curve[c])] += 1 }
                if ti - 30 >= 0 && ti + 30 < m.curve.count { for d in -30...30 { profile[d + 30] += m.curve[ti + d] }; profileN += 1 }
                histLock.unlock()
            }
            matches.append(m)
            #if BASELINE
            let song = LyricAligner.songLag(matches)
            #else
            let song = LyricAligner.songLag(matches, prior: usePrior)
            #endif
            guard let song else { continue }
            if let h = held, abs(h.lag - song.lag) > 0.16, song.lines <= h.lines { continue }
            held = song
            if out.firstLock == nil {
                out.firstLock = sungIndex; out.firstLag = song.lag
                #if !BASELINE
                if env["FEAT"] != nil { print(String(format: "FEAT %@ wrong %d err %+.3f dprior %+.3f mass %.2f conf %.1f support %d considered %d line %d",
                    scenario, abs(song.lag - trueLag) > 0.15 ? 1 : 0, song.lag - trueLag, song.lag - priorMean, song.mass, song.confidence, song.lines, song.considered, sungIndex)) }
                #endif
            }
            if verbose { print(String(format: "    line %2d lock %+.3f conf %.1f lines %d (true %+.3f)", sungIndex, song.lag, song.confidence, song.lines, trueLag)) }
        }
    }
    out.finalLag = held?.lag
    if dump, vocal > 0 {
        // Event-related average of the raw onset curve around each sung word (truth: start - trueLag).
        var acc = [Double](repeating: 0, count: 41); var cnt = 0
        for line in section { for w in line.words {
            let h = w.start - trueLag
            guard let g = track.normalisedGrid(from: h - 0.2, to: h + 0.2), g.count == 41 else { continue }
            for d in 0..<41 { acc[d] += Double(g[d]) }; cnt += 1 } }
        histLock.lock(); for d in 0..<41 { erp[d] += acc[d] }; erpN += cnt; histLock.unlock()
    }
    return out
}

// MARK: Run

func pct(_ xs: [Double], _ p: Double) -> Double {
    guard !xs.isEmpty else { return .nan }
    let s = xs.sorted()
    return s[min(Int((Double(s.count - 1) * p).rounded()), s.count - 1)]
}

#if BASELINE
print("aligner: BASELINE (no prior)")
#else
print(usePrior == nil ? "aligner: Bayes, flat prior" : String(format: "aligner: Bayes, prior N(%+.2f, %.2f) K %.0f mass %.2f w %.2f confirm %d delay %.3f", priorMean, priorSigma, LyricAligner.lockFactor, LyricAligner.lockMass, LyricAligner.evidenceWeight, LyricAligner.confirmLines, LyricAligner.onsetDelay))
#endif
print("\(picked.count) songs x \(seedsPerSong) seeds, up to \(maxLines) sung lines each")
for scenario in scenarios {
    let jobs = picked.count * seedsPerSong
    var results = [Outcome](repeating: Outcome(), count: jobs)
    let lock = NSLock()
    let started = Date()
    DispatchQueue.concurrentPerform(iterations: jobs) { j in
        let song = picked[j / seedsPerSong]
        let salt = UInt64(scenario.unicodeScalars.reduce(0) { $0 &* 31 &+ Int($1.value) })
        let o = simulate(song: song.lines, scenario: scenario, seed: UInt64(j) &* 7919 &+ salt)
        lock.lock(); results[j] = o; lock.unlock()
        if verbose { print(String(format: "  %@ seed %d: true %+.3f first %@ final %@", song.name, j % seedsPerSong, o.trueLag,
                                  o.firstLag.map { String(format: "%+.3f@%d", $0, o.firstLock!) } ?? "-", o.finalLag.map { String(format: "%+.3f", $0) } ?? "-")) }
    }
    let locked = results.filter { $0.firstLock != nil }
    let firstErr = locked.map { abs($0.firstLag! - $0.trueLag) }
    let finalErr = locked.map { abs($0.finalLag! - $0.trueLag) }
    let wrong = locked.filter { abs($0.firstLag! - $0.trueLag) > 0.15 || abs($0.finalLag! - $0.trueLag) > 0.15 }.count
    let linesTo = locked.map { Double($0.firstLock! + 1) }
    let near = Double(results.map(\.nearLines).reduce(0, +)) / Double(max(results.map(\.peakLines).reduce(0, +), 1))
    // Error while nothing is locked: the offset applied at song start (prior, or 0 in the baseline).
    #if BASELINE
    let startErr = results.map { abs($0.trueLag) }
    #else
    let startErr = results.map { abs((usePrior == nil ? 0 : priorMean) - $0.trueLag) }
    #endif
    let allErr = zip(results, startErr).map { o, e in o.finalLag.map { abs($0 - o.trueLag) } ?? e }
    print("[\(scenario)] \(jobs) plays (\(String(format: "%.0f", Date().timeIntervalSince(started))) s)")
    print(String(format: "  lock rate %.1f%% (%d/%d)   wrong/false locks %d (%.1f%%)   lines own-peak within 80 ms %.0f%%",
                 100 * Double(locked.count) / Double(jobs), locked.count, jobs, wrong, 100 * Double(wrong) / Double(jobs), 100 * near))
    if !locked.isEmpty {
        print(String(format: "  sung lines until lock: p50 %.0f  p90 %.0f   |error| first lock p50 %.0f p95 %.0f max %.0f ms   final p50 %.0f p95 %.0f max %.0f ms",
                     pct(linesTo, 0.5), pct(linesTo, 0.9), pct(firstErr, 0.5) * 1000, pct(firstErr, 0.95) * 1000, (firstErr.max() ?? 0) * 1000,
                     pct(finalErr, 0.5) * 1000, pct(finalErr, 0.95) * 1000, (finalErr.max() ?? 0) * 1000))
    }
    if !locked.isEmpty {
        let signed = locked.map { $0.finalLag! - $0.trueLag }
        print(String(format: "  signed error (final - true): p50 %+.0f ms   |error| over ALL plays incl. unlocked (final offset): p50 %.0f p95 %.0f ms", pct(signed, 0.5) * 1000,
                     pct(allErr, 0.5) * 1000, pct(allErr, 0.95) * 1000))
    }
    print(String(format: "  |error| before any lock (song-start offset): p50 %.0f p95 %.0f ms", pct(startErr, 0.5) * 1000, pct(startErr, 0.95) * 1000))
}

if dump {
    let nt = Double(histTrue.reduce(0, +)), na = Double(histAway.reduce(0, +))
    print("mean line curve around the true lag (lag offset ms: value)")
    for d in stride(from: -30, through: 30, by: 3) { print(String(format: "  %+4d: %.2f", d * 10, profile[d + 30] / Double(max(profileN, 1)))) }
    print("mean onset curve around sung words (ms: value)")
    for d in stride(from: 0, to: 41, by: 2) { print(String(format: "  %+4d: %.2f", d * 10 - 200, erp[d] / Double(max(erpN, 1)))) }
    print("c-bin  p(true)  p(away)  log-LR")
    for b in 0..<64 where histTrue[b] + histAway[b] > 0 {
        let pt = Double(histTrue[b]) / nt, pa = Double(histAway[b]) / na
        print(String(format: "%5.2f  %.4f  %.5f  %+.2f  (%d true)", -4 + Double(b) * 0.25, pt, pa, log(max(pt, 1e-9) / max(pa, 1e-9)), histTrue[b]))
    }
}
