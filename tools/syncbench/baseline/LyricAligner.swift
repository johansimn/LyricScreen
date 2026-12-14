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
    let confidence: Double
    let lines: Int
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

    /// Audio needed on each side of the line to score all candidate lags.
    static let padding = range + 0.3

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
                let i = Int(((t - lag - from) / step).rounded())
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

    /// The lag all scored lines agree on, once it is clear: the summed curve's peak must stand out
    /// (confidence) and beat any other peak more than 120 ms away.
    static func songLag(_ matches: [LineMatch]) -> SongLag? {
        let use = matches.suffix(16)
        guard use.count >= 3 else { return nil }     // two lines can agree by chance; three rarely do
        var sum = [Double](repeating: 0, count: candidates)
        for m in use { for c in sum.indices { sum[c] += m.curve[c] } }
        guard let best = sum.indices.max(by: { sum[$0] < sum[$1] }) else { return nil }
        let (median, mad) = robust(sum)
        let confidence = (sum[best] - median) / mad
        let away = Int((0.12 / step).rounded())
        let second = sum.indices.filter { abs($0 - best) > away }.map { sum[$0] }.max() ?? median
        let distinct = (sum[best] - median) / max(second - median, 1e-6)
        guard confidence >= 3, distinct >= 1.25 else { return nil }
        // Support: most lines must agree on their own, not just in sum. With real singing nearly
        // every line peaks near the song's lag; accompaniment lining up with the lyric rhythm by
        // chance (chord changes, drums) gives a sum peak that few single lines share.
        let near = Int((0.08 / step).rounded())
        let lo = max(best - near, 0), hi = min(best + near, candidates - 1)
        let support = use.filter { m in (lo...hi).contains { m.curve[$0] >= 2.5 } }.count
        guard support >= 3, Double(support) >= 0.6 * Double(use.count) else { return nil }
        return SongLag(lag: lag(at: best), confidence: confidence, lines: support)
    }

    /// This line's own best lag near the song lag, and each word's near that.
    static func refine(_ m: inout LineMatch, starts: [Double], song: Double, track: OnsetTrack) {
        let lo = max(Int(((song - 0.3 + range) / step).rounded()), 0)
        let hi = min(Int(((song + 0.3 + range) / step).rounded()), candidates - 1)
        guard lo <= hi, let best = (lo...hi).max(by: { m.curve[$0] < m.curve[$1] }), m.curve[best] >= 2.5 else {
            m.lag = nil; m.wordLags = starts.map { _ in nil }; return
        }
        let lineLag = lag(at: best)
        m.lag = lineLag
        guard let first = starts.min(), let last = starts.max() else { return }
        let from = max(0, first - padding)
        guard let raw = track.normalisedGrid(from: from, to: last + padding) else { return }
        m.wordLags = starts.map { t in
            let heard = t - lineLag
            let a = max(Int(((heard - 0.08 - from) / step).rounded()), 0)
            let b = min(Int(((heard + 0.08 - from) / step).rounded()), raw.count - 1)
            guard a <= b else { return nil }
            var bestI = -1
            var bestV: Float = 3
            for i in a...b where raw[i] > bestV { bestV = raw[i]; bestI = i }
            return bestI >= 0 ? t - (from + Double(bestI) * step) : nil
        }
    }

    static func robust(_ xs: [Double]) -> (median: Double, mad: Double) {
        let sorted = xs.sorted()
        let median = sorted[sorted.count / 2]
        let mad = xs.map { abs($0 - median) }.sorted()[xs.count / 2] * 1.4826
        return (median, max(mad, 1e-6))
    }
}
