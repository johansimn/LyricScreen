import Foundation

// Checks LagPrior.learned against the stored per-song measurements (read-only):
// tools/priortest.sh [syncDir]   (default ~/Library/Caches/LyricScreen/Sync)
// Also a leave-one-out test: for each song, the prior learned from the others vs. its own lag.
struct Entry: Decodable { let global: Double? }
let dir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : NSHomeDirectory() + "/Library/Caches/LyricScreen/Sync"
let names = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasSuffix(".json") && !$0.hasPrefix("_") }.sorted()
var lags: [Double] = []
for n in names {
    guard let d = FileManager.default.contents(atPath: dir + "/" + n), let e = try? JSONDecoder().decode(Entry.self, from: d), let g = e.global else { continue }
    lags.append(g)
}
print("\(lags.count) songs:", lags.sorted().map { String(format: "%+.2f", $0) }.joined(separator: " "))
guard let all = LagPrior.learned(from: lags.map { ($0, 1) }) else { print("no prior"); exit(0) }
print(String(format: "learned prior: mean %+.3f sigma %.3f from %d songs (outliers dropped: %d)", all.prior.mean, all.prior.sigma, all.songs, lags.count - all.songs))
for k in [1, 2, 3, 5, 10] where k <= lags.count {
    let p = LagPrior.learned(from: lags.prefix(k).map { ($0, 1) })!
    print(String(format: "  after %2d songs: mean %+.3f sigma %.3f", k, p.prior.mean, p.prior.sigma))
}
// Leave-one-out: start-of-song error with the prior vs. with 0.
var errPrior: [Double] = [], errZero: [Double] = []
for i in lags.indices {
    var others = lags; others.remove(at: i)
    let p = LagPrior.learned(from: others.map { ($0, 1) })!.prior
    errPrior.append(abs(p.mean - lags[i])); errZero.append(abs(lags[i]))
}
func pct(_ xs: [Double], _ q: Double) -> Double { let s = xs.sorted(); return s[min(Int((Double(s.count - 1) * q).rounded()), s.count - 1)] }
print(String(format: "leave-one-out |start error|: prior p50 %.0f p90 %.0f ms   vs. 0: p50 %.0f p90 %.0f ms",
             pct(errPrior, 0.5) * 1000, pct(errPrior, 0.9) * 1000, pct(errZero, 0.5) * 1000, pct(errZero, 0.9) * 1000))
