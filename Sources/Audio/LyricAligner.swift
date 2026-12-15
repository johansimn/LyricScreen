import Foundation

/// The singing-onset curve placed on the song's own timeline (the player's position, in seconds).
struct OnsetTrack: Sendable {
    private(set) var times: [Double] = []
    private(set) var values: [Float] = []
    static let step = 0.01

    /// Appends to one continuous segment. Never sample across a seek or a gap in the audio tap.
    mutating func append(songTime s: Double, value: Float) {
        if let last = times.last {
            if s < last - 0.25 || s > last + 0.20 { reset() }
            else if s <= last + 0.001 { return }   // paused / out of order
        }
        times.append(s)
        values.append(value)
        if times.count > 12_000 {                    // keep ~2 minutes
            times.removeFirst(2_000)
            values.removeFirst(2_000)
        }
    }

    mutating func reset() { times.removeAll(keepingCapacity: true); values.removeAll(keepingCapacity: true) }

    var end: Double { times.last ?? -.infinity }
    var start: Double { times.first ?? .infinity }

    /// The curve on a uniform 10 ms grid over [from, to], robustly normalised (0 = typical,
    /// 1 = one MAD-scaled deviation above it), clamped to [0, 8]. nil if the track doesn't cover it.
    func normalisedGrid(from: Double, to: Double) -> [Float]? {
        guard from >= start - 0.05, to <= end + 0.05, to > from else { return nil }
        let count = Int(((to - from) / Self.step).rounded()) + 1
        var grid = [Float](repeating: 0, count: count)
        var j = lowerBound(from)
        for i in 0..<count {
            let s = from + Double(i) * Self.step
            while j + 1 < times.count && times[j + 1] <= s { j += 1 }
            guard j < times.count else { break }
            // Nearest sample (the track is ~100 Hz, like the grid).
            let k = (j + 1 < times.count && abs(times[j + 1] - s) < abs(times[j] - s)) ? j + 1 : j
            grid[i] = values[k]
        }
        // Robust scale that doesn't collapse when most of the curve is exactly 0 (it usually is):
        // the larger of the MAD and the median-to-90th-percentile distance.
        let sorted = grid.sorted()
        let median = sorted[sorted.count / 2]
        let deviations = grid.map { abs($0 - median) }.sorted()
        let p90 = sorted[min(Int(Double(sorted.count - 1) * 0.9), sorted.count - 1)]
        let scale = max(deviations[deviations.count / 2] * 1.4826, p90 - median, 1e-6)
        return grid.map { min(max(($0 - median) / scale, 0), 8) }
    }

    private func lowerBound(_ s: Double) -> Int {
        var lo = 0, hi = times.count
        while lo < hi { let mid = (lo + hi) / 2; if times[mid] < s { lo = mid + 1 } else { hi = mid } }
        return max(lo - 1, 0)
    }
}

/// How one sung line lines up with the singing.
struct LineMatch: Sendable, Equatable {
    let line: Int
    /// Match score for every candidate lag on LyricAligner's grid, robustly normalised.
    let curve: [Double]
    /// Best lag for this line on its own, within ±0.3 s of the song lag (set by `refine`).
    var lag: Double?
    /// Per word: its own lag when a clear onset sits within ±80 ms of where the line puts it.
    var wordLags: [Double?] = []
}

/// The song's lag as all lines so far agree on it.
struct SongLag: Sendable, Equatable {
    /// lyric time - heard time: positive means the lyrics run late relative to the singing.
    let lag: Double
    /// log10 of the Bayes factor for "this song's lyrics sit at a consistent lag".
    let confidence: Double
    /// Lines that favour this lag on their own.
    let lines: Int
    /// Lines the decision looked at.
    var considered = 0
    /// Share of the posterior within ±60 ms of the lag.
    var mass = 1.0
}

/// What the lag is expected to be before listening: the player's learned offset (see PlayerPrior in
/// AudioSync.swift), as a Gaussian with a flat floor so an unusual song can still win.
struct LagPrior: Sendable, Equatable {
    var mean: Double
    var sigma: Double
    /// Share of the prior spread evenly over all candidate lags.
    var floor = 0.15
    static let defaultSigma = 0.3
    static let flat = LagPrior(mean: 0, sigma: .infinity, floor: 1)

    /// log π(L) on LyricAligner's lag grid, normalised to sum to 1.
    func logWeights() -> [Double] {
        let n = LyricAligner.candidates
        var w = [Double](repeating: 0, count: n)
        var sum = 0.0
        for c in 0..<n {
            let z = sigma.isFinite ? (LyricAligner.lag(at: c) - mean) / sigma : 0
            w[c] = exp(-0.5 * z * z)
            sum += w[c]
        }
        let f = min(max(floor, 0), 1)
        return w.map { log((1 - f) * $0 / sum + f / Double(n)) }
    }

    // MARK: Learning the player's offset

    /// What a player's lag is before a song is heard, learned from songs whose lag was measured.
    /// A weighted median (robust to the odd song whose lyrics are timed differently or whose
    /// measurement went wrong), outliers dropped, then shrunk toward `defaultLag` by `pseudoSongs`
    /// so a couple of songs only move it part of the way. `sigma` is the spread between songs plus
    /// the uncertainty of the estimate itself, never below 0.25 s (one song's lyrics can sit a few
    /// hundred ms off the others). nil without any usable sample.
    static let defaultLag = 0.0
    static let pseudoSongs = 2.0

    static func learned(from samples: [(lag: Double, weight: Double)]) -> (prior: LagPrior, songs: Int)? {
        let usable = samples.filter { $0.lag.isFinite && abs($0.lag) <= 1.0 && $0.weight > 0 }
        guard !usable.isEmpty else { return nil }
        let m0 = weightedMedian(usable)
        let s0 = max(1.4826 * weightedMedian(usable.map { (abs($0.lag - m0), $0.weight) }), 0.08)
        let kept = usable.filter { abs($0.lag - m0) <= max(3 * s0, 0.25) }
        let m = weightedMedian(kept)
        let s = min(max(1.4826 * weightedMedian(kept.map { (abs($0.lag - m), $0.weight) }), 0.12), 0.4)
        let w = kept.reduce(0) { $0 + $1.weight }
        let mean = (w * m + pseudoSongs * defaultLag) / (w + pseudoSongs)
        let sigma = min(max((s * s + defaultSigma * defaultSigma * pseudoSongs / (w + pseudoSongs)).squareRoot(), 0.25), 0.4)
        return (LagPrior(mean: mean, sigma: sigma), kept.count)
    }

    static func weightedMedian(_ xs: [(lag: Double, weight: Double)]) -> Double {
        let sorted = xs.sorted { $0.lag < $1.lag }
        let half = sorted.reduce(0) { $0 + $1.weight } / 2
        var acc = 0.0
        for (i, x) in sorted.enumerated() {
            acc += x.weight
            if acc > half + 1e-9 { return x.lag }
            if abs(acc - half) <= 1e-9 { return i + 1 < sorted.count ? (x.lag + sorted[i + 1].lag) / 2 : x.lag }
        }
        return sorted.last?.lag ?? 0
    }
}

/// Lines up lyric word starts against the singing-onset curve. Each sung line scores every candidate
/// lag; the song's lag is where the scores of all lines add up best (different lines have different
/// rhythms, so a false match on one line doesn't repeat on the next while the true lag does). Each
/// line is then refined near that lag, and each word near its line.
enum LyricAligner {
    static let range = 1.2                      // candidate lags: -range ... +range
    static let step = OnsetTrack.step
    static var candidates: Int { Int((2 * range / step).rounded()) + 1 }
    static func lag(at c: Int) -> Double { -range + Double(c) * step }

    /// Sub-step position of a smooth peak between grid points: the vertex of the parabola through
    /// the peak and its two neighbours, clamped to half a step. Keeps the 10 ms grid's low CPU cost
    /// while resolving line and word lags to a few milliseconds.
    static func peakOffset(_ v: [Double], at i: Int) -> Double {
        guard i > 0, i + 1 < v.count else { return 0 }
        let a = v[i - 1], b = v[i], c = v[i + 1]
        let denom = a - 2 * b + c
        guard b > a, b > c, denom < -1e-12 else { return 0 }
        return min(max(0.5 * (a - c) / denom, -0.5), 0.5)
    }

    static func peakOffset(_ v: [Float], at i: Int) -> Double {
        guard i > 0, i + 1 < v.count else { return 0 }
        let a = Double(v[i - 1]), b = Double(v[i]), c = Double(v[i + 1])
        let denom = a - 2 * b + c
        guard b > a, b > c, denom < -1e-12 else { return 0 }
        return min(max(0.5 * (a - c) / denom, -0.5), 0.5)
    }

    /// Audio needed on each side of the line to score all candidate lags.
    static let padding = range + 0.3

    /// How long after a sung word starts the onset curve peaks: the 43 ms analysis window and the
    /// SuperFlux reference two frames back put the steepest rise of log energy ~20-30 ms into a note,
    /// plus half of a sung attack (15-90 ms). Measured on tools/syncbench (onset curve averaged
    /// around sung words peaks at +40...+60 ms; without this every lag came out ~50 ms too negative,
    /// i.e. words lit ~50 ms late). Lyric word times mark where a word starts, so expected onsets
    /// sit this much after them.
    nonisolated(unsafe) static var onsetDelay = 0.04

    /// `starts`: lyric word start times; `weights`: how much each word counts (estimated word times
    /// count less than measured ones).
    static func score(line: Int, starts: [Double], weights: [Double], track: OnsetTrack) -> LineMatch? {
        guard starts.count >= 3, let first = starts.min(), let last = starts.max() else { return nil }
        let from = max(0, first - padding), to = last + padding
        guard let raw = track.normalisedGrid(from: from, to: to) else { return nil }
        // Dilate by ±20 ms: tolerate small onset-detection jitter.
        var grid = raw
        for i in raw.indices {
            var m: Float = 0
            for d in -2...2 where raw.indices.contains(i + d) { m = max(m, raw[i + d]) }
            grid[i] = m
        }
        var scores = [Double](repeating: 0, count: candidates)
        for c in 0..<candidates {
            let lag = lag(at: c)
            var s = 0.0
            for (w, t) in starts.enumerated() {
                let i = Int(((t - lag + onsetDelay - from) / step).rounded())
                // Saturating: "is there an onset here", not "how loud": one big non-vocal onset (a
                // chord change, a drum fill) must not outweigh several matching words.
                if grid.indices.contains(i) { s += weights[w] * Double(min(grid[i], 3)) / 3 }
            }
            scores[c] = s
        }
        let totalWeight = weights.reduce(0, +)
        guard let peak = scores.max(), peak >= max(1.1, totalWeight * 0.40) else { return nil }
        let (median, mad) = robust(scores)
        let scale = max(mad, 0.045 * totalWeight)
        return LineMatch(line: line, curve: scores.map { ($0 - median) / scale })
    }

    // MARK: Song lag (Bayes factor)

    /// Evidence one line's curve value gives for "the song's lag is here" vs "it is elsewhere / there
    /// is no singing": a log likelihood ratio, calibrated on tools/syncbench (curve values at the
    /// true lag vs. away from it, realistic mixes). Capped on both sides: a single line can neither
    /// prove nor veto a lag (non-vocal onsets and near-silent windows give heavy tails).
    nonisolated(unsafe) static var evidenceSlope = 0.45
    nonisolated(unsafe) static var evidenceCap = 1.8
    nonisolated(unsafe) static var evidenceFloor = -0.65
    /// Discount for evidence that is not independent between lines (shared accompaniment).
    nonisolated(unsafe) static var evidenceWeight = 0.82
    /// Lock once the Bayes factor against "no consistent lag" reaches this...
    nonisolated(unsafe) static var lockFactor = 25.0
    /// ...and this much of the posterior lies within ±`lockWidth` of its peak.
    nonisolated(unsafe) static var lockMass = 0.8
    static let lockWidth = 0.06
    /// Evidence ratio the lock's peak needs over the best lag more than 120 ms away.
    nonisolated(unsafe) static var aliasRatio = 4.5
    static let minimumLines = 3
    /// All lines of a play count (a song's lag doesn't drift): a sliding window would break the
    /// martingale argument below. The cap only bounds the work on very long sessions.
    static let maximumLines = 400
    /// The lock must also hold, at the same lag (±40 ms), without the newest `confirmLines` lines:
    /// a chance excursion of the evidence (accompaniment that follows the lyric rhythm for a while)
    /// rarely survives that, a real lag nearly always does.
    nonisolated(unsafe) static var confirmLines = 2

    static func evidence(_ c: Double) -> Double {
        evidenceWeight * min(max(evidenceSlope * c, evidenceFloor), evidenceCap)
    }

    /// The lag all scored lines agree on, once it is clear.
    ///
    /// Each lag L on the grid gets the summed per-line log likelihood ratio Λ(L). With a prior π
    /// over lags (the player's learned offset; flat without one) the Bayes factor of "the lyrics
    /// sit at some lag" against "no lag fits" is B = Σ π(L)·exp(Λ(L)). Under "no lag fits" each
    /// line should supply little evidence. In real mixes, successive lines can share accompaniment,
    /// so the threshold is paired with stability checks and measured false-lock rates rather than
    /// treated as a statistical guarantee. The lock also needs the posterior π(L)·exp(Λ(L))/B to be
    /// concentrated (≥ `lockMass` within ±60 ms of its peak), so two competing peaks never lock.
    /// The prior makes the right peak win sooner when the player behaves like it usually does,
    /// and costs little when it doesn't (a wide Gaussian plus a flat floor).
    static func songLag(_ matches: [LineMatch], prior: LagPrior? = nil) -> SongLag? {
        let use = Array(matches.prefix(maximumLines))
        guard let song = decide(use, prior: prior) else { return nil }
        for k in stride(from: 1, through: confirmLines, by: 1) {
            guard use.count - k >= minimumLines, let earlier = decide(Array(use.dropLast(k)), prior: prior),
                  abs(earlier.lag - song.lag) <= 0.04 else { return nil }
        }
        return song
    }

    private static func decide(_ use: [LineMatch], prior: LagPrior?) -> SongLag? {
        guard use.count >= minimumLines else { return nil }
        var lam = [Double](repeating: 0, count: candidates)
        for m in use where m.curve.count == candidates {
            for c in lam.indices { lam[c] += evidence(m.curve[c]) }
        }
        let logPrior = (prior ?? .flat).logWeights()
        var logJoint = lam
        for c in logJoint.indices { logJoint[c] += logPrior[c] }
        guard let best = logJoint.indices.max(by: { logJoint[$0] < logJoint[$1] }) else { return nil }
        let peak = logJoint[best]
        var total = 0.0
        for v in logJoint { total += exp(v - peak) }
        let logB = peak + log(total)
        let width = Int((lockWidth / step).rounded())
        let lo = max(best - width, 0), hi = min(best + width, candidates - 1)
        var mass = 0.0, mean = 0.0
        for c in lo...hi { let w = exp(logJoint[c] - peak); mass += w; mean += w * lag(at: c) }
        mean /= mass
        mass /= total
        guard logB >= log(lockFactor), mass >= lockMass else { return nil }
        // The prior may pick a peak, but not decide between aliases: the evidence alone must favour
        // this lag over any other more than 120 ms away (a beat or half a beat off) by `aliasRatio`.
        let away = Int((0.12 / step).rounded())
        var other = -Double.infinity
        for c in lam.indices where abs(c - best) > away { other = max(other, lam[c]) }
        let own = lam[lo...hi].max() ?? lam[best]
        let aliasEvidence = own - other
        guard aliasEvidence >= log(aliasRatio) else { return nil }
        // Large moves are where a shared beat most often masquerades as a vocal alignment.
        if let prior, abs(mean - prior.mean) >= 0.38 {
            guard use.count >= 6, logB >= log(45.0), mass >= 0.85, aliasEvidence >= log(4.5) else { return nil }
        }
        // Lines that on their own favour this lag (logged, and used to compare with a held lag).
        let near = Int((0.08 / step).rounded())
        let a = max(best - near, 0), b = min(best + near, candidates - 1)
        let support = use.filter { m in m.curve.count == candidates && (a...b).contains { m.curve[$0] >= 1.5 } }.count
        return SongLag(lag: mean, confidence: logB / log(10), lines: max(support, 1), considered: use.count, mass: mass)
    }

    /// This line's own best lag near the song lag, and each word's near that.
    static func refine(_ m: inout LineMatch, starts: [Double], song: Double, track: OnsetTrack) {
        let lo = max(Int(((song - 0.3 + range) / step).rounded()), 0)
        let hi = min(Int(((song + 0.3 + range) / step).rounded()), candidates - 1)
        guard lo <= hi, let best = (lo...hi).max(by: { m.curve[$0] < m.curve[$1] }), m.curve[best] >= 2.5 else {
            m.lag = nil; m.wordLags = starts.map { _ in nil }; return
        }
        let lineLag = lag(at: best) + peakOffset(m.curve, at: best) * step
        m.lag = lineLag
        guard let first = starts.min(), let last = starts.max() else { return }
        let from = max(0, first - padding)
        guard let raw = track.normalisedGrid(from: from, to: last + padding) else { return }
        m.wordLags = starts.map { t in
            let heard = t - lineLag + onsetDelay   // where its onset peak should be
            let a = max(Int(((heard - 0.08 - from) / step).rounded()), 0)
            let b = min(Int(((heard + 0.08 - from) / step).rounded()), raw.count - 1)
            guard a <= b else { return nil }
            var bestI = -1
            var bestV: Float = 3
            for i in a...b where raw[i] > bestV { bestV = raw[i]; bestI = i }
            guard bestI >= 0 else { return nil }
            let peak = from + (Double(bestI) + peakOffset(raw, at: bestI)) * step
            return t - (peak - onsetDelay)
        }
    }

    static func robust(_ xs: [Double]) -> (median: Double, mad: Double) {
        let sorted = xs.sorted()
        let median = sorted[sorted.count / 2]
        let mad = xs.map { abs($0 - median) }.sorted()[xs.count / 2] * 1.4826
        return (median, max(mad, 1e-6))
    }
}
