import Foundation

// Audio-sync harness: tools/synctest.sh [lyrics.json] [trueLag] [vocalLevel] [seed]
// Synthesises a song from real word timings (a LyricScreen lyrics cache file): a sung tone per word,
// heard at (word time - trueLag) plus per-line and per-word jitter, over drums, bass and chord pads
// whose onsets ignore the words. Runs it through VocalOnsets + LyricAligner exactly as the app does
// and reports each line's measured lag and the song lag against the truth.
let args = CommandLine.arguments
let path = args.count > 1 ? args[1] : NSHomeDirectory() + "/Library/Caches/LyricScreen/Lyrics/the_chainsmokers_roses_223.json"
let trueLag = args.count > 2 ? Double(args[2]) ?? 0.42 : 0.42
let vocalLevel = args.count > 3 ? Float(args[3]) ?? 0.5 : 0.5
var seed = UInt64(args.count > 4 ? Int(args[4]) ?? 7 : 7)
func rnd() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 11) / Double(1 << 53) }

struct Stored: Decodable { let lyricsfile: String?; let syncedLyrics: String? }
let data = try! Data(contentsOf: URL(fileURLWithPath: path))
let stored = try! JSONDecoder().decode(Stored.self, from: data)
let lyrics = stored.lyricsfile.map { WordTimingEstimator().resolve(Lyricsfile.parse($0).lines, duration: 240) } ?? Lyrics.empty
let lines = Array(lyrics.lines.filter { $0.words.count >= 3 }.prefix(14))
guard !lines.isEmpty else { print("no word-timed lines"); exit(1) }

let sr = 48_000.0
let songEnd = (lines.last!.words.last!.end) + 2
let n = Int(songEnd * sr)
var mix = [Float](repeating: 0, count: n)
func add(_ t: Double, _ len: Double, _ f: (Double) -> Float) {
    let a = max(Int(t * sr), 0), b = min(Int((t + len) * sr), n)
    guard a < b else { return }
    for i in a..<b { mix[i] += f(Double(i) / sr - t) }
}
// Accompaniment: 100 BPM drums, bass on beats, pads changing every 2.4 s.
let beat = 0.6
var t = 0.0
var k = 0
while t < songEnd {
    add(t, 0.18) { x in Float(sin(2 * .pi * (120 - 70 * min(x / 0.1, 1)) * x) * exp(-x * 18)) * 0.9 }     // kick
    if k % 2 == 1 { add(t, 0.16) { x in Float((rnd() * 2 - 1) * exp(-x * 22)) * 0.5 } }                  // snare
    add(t + beat / 2, 0.04) { x in Float((rnd() * 2 - 1) * exp(-x * 90)) * 0.25 }                          // hat
    let bassF = [55.0, 61.7, 49.0, 65.4][k / 4 % 4]
    add(t, beat * 0.95) { x in Float(sin(2 * .pi * bassF * x) + 0.4 * sin(4 * .pi * bassF * x)) * 0.25 * Float(min(x / 0.01, 1)) }
    t += beat; k += 1
}
var pt = 0.3
while pt < songEnd {
    let root = [220.0, 246.9, 196.0, 261.6][Int(pt / 2.4) % 4]
    for f in [root, root * 1.26, root * 1.5] {
        add(pt, 2.4) { x in
            var s = 0.0
            for h in 1...5 { s += sin(2 * .pi * f * Double(h) * x) / Double(h * h) }
            return Float(s) * 0.09 * Float(min(x / 0.08, 1))
        }
    }
    pt += 2.4
}
// Voice: each word a sung harmonic tone with vibrato, heard at word time - trueLag + jitter.
for line in lines {
    let lineJitter = (rnd() - 0.5) * 0.12
    for (i, w) in line.words.enumerated() {
        let heard = w.start - trueLag + lineJitter + (rnd() - 0.5) * 0.05
        let next = i + 1 < line.words.count ? line.words[i + 1].start - trueLag + lineJitter : heard + 0.45
        let len = max(min(next - heard - 0.03, 0.6), 0.12)
        let f0 = 190 + rnd() * 210
        add(heard, len + 0.05) { x in
            let env = min(x / 0.025, 1) * (x > len ? max(1 - (x - len) / 0.05, 0) : 1)
            let f = f0 * (1 + 0.012 * sin(2 * .pi * 5.5 * x))
            var s = 0.0
            for h in 1...9 { s += sin(2 * .pi * f * Double(h) * x) * pow(0.72, Double(h - 1)) }
            return Float(s * env) * vocalLevel * 0.35
        }
    }
}

// Analysis, in 480-sample IO buffers like the tap delivers.
let onsets = VocalOnsets(sampleRate: sr)
var track = OnsetTrack()
var i = 0
while i < n {
    let chunk = Array(mix[i..<min(i + 480, n)])
    for f in onsets.push(chunk, host: Double(i) / sr) { track.append(songTime: f.host, value: f.value) }
    i += 480
}
var matches: [LineMatch] = []
var firstKnown: Int?
var worst = 0.0
var held: SongLag?          // like the app: keep the last clear answer
print(String(format: "true lag %+.3f s, vocal level %.2f, %d lines", trueLag, vocalLevel, lines.count))
for (li, line) in lines.enumerated() {
    let starts = line.words.map(\.start)
    guard let m = LyricAligner.score(line: li, starts: starts, weights: starts.map { _ in 1 }, track: track) else { print("  line \(li): no score"); continue }
    matches.append(m)
    if let song = LyricAligner.songLag(matches) {
        held = song
        if firstKnown == nil { firstKnown = li }
        worst = max(worst, abs(song.lag - trueLag))
        var r = m
        LyricAligner.refine(&r, starts: starts, song: song.lag, track: track)
        let words = r.wordLags.compactMap { $0 }
        let wordErr = words.isEmpty ? 0 : words.map { abs($0 - trueLag) }.reduce(0, +) / Double(words.count)
        print(String(format: "  line %2d  song %+.3f (conf %4.1f)  line %@  words %d/%d (mean |err| %.0f ms incl. jitter)", li, song.lag, song.confidence,
                     r.lag.map { String(format: "%+.3f", $0) } ?? "  -   ", words.count, starts.count, wordErr * 1000))
    } else {
        var sum = [Double](repeating: 0, count: LyricAligner.candidates)
        for mm in matches.suffix(16) { for c in sum.indices { sum[c] += mm.curve[c] } }
        let best = sum.indices.max(by: { sum[$0] < sum[$1] })!
        let (med, mad) = LyricAligner.robust(sum)
        let away = 12
        let second = sum.indices.filter { abs($0 - best) > away }.max(by: { sum[$0] < sum[$1] })!
        print(String(format: "  line %2d: not clear: best %+.2f conf %.1f, 2nd %+.2f ratio %.2f; this line peak %+.2f (z %.1f)", li,
              LyricAligner.lag(at: best), (sum[best] - med) / mad, LyricAligner.lag(at: second), (sum[best] - med) / max(sum[second] - med, 1e-6),
              LyricAligner.lag(at: m.curve.indices.max(by: { m.curve[$0] < m.curve[$1] })!), m.curve.max()!))
    }
}
if let s = held {
    print(String(format: "RESULT song lag %+.3f (error %+.0f ms), known from line %d, worst error once known %.0f ms",
                 s.lag, (s.lag - trueLag) * 1000, firstKnown ?? -1, worst * 1000))
} else { print("RESULT song lag not found") }

if ProcessInfo.processInfo.environment["PEAKS"] != nil, let g = track.normalisedGrid(from: lines[0].start - 1.5, to: lines[1].words.last!.start + 0.5) {
    let from = lines[0].start - 1.5
    var peaks: [String] = []
    for i in 1..<(g.count - 1) where g[i] > 3 && g[i] >= g[i - 1] && g[i] >= g[i + 1] { peaks.append(String(format: "%.2f(%.0f)", from + Double(i) * 0.01, g[i])) }
    print("onset peaks:", peaks.joined(separator: " "))
    print("words heard ~:", (lines[0].words + lines[1].words).map { String(format: "%.2f", $0.start - trueLag) }.joined(separator: " "))
    print("track starts", track.start, "count", track.times.count)
}
if ProcessInfo.processInfo.environment["RAW"] != nil {
    let heard = Set(lines[0].words.map { Int((($0.start - trueLag) * 100).rounded()) })
    var row = ""
    for (j, s) in track.times.enumerated() where s >= 11.0 && s < 14.2 {
        let mark = heard.contains(Int((s * 100).rounded())) ? "*" : ""
        row += String(format: "%@%.2f:%.3f ", mark, s, track.values[j])
    }
    print(row)
}
if ProcessInfo.processInfo.environment["DIST"] != nil {
    let v = zip(track.times, track.values).filter { $0.0 > 11 && $0.0 < 30 }.map { $0.1 }.sorted()
    let pct = [0.1, 0.25, 0.5, 0.75, 0.9, 0.95, 0.98, 0.995].map { String(format: "p%.0f=%.4f", $0 * 100, v[Int(Double(v.count - 1) * $0)]) }
    print("dist:", pct.joined(separator: " "), "zeros", v.filter { $0 == 0 }.count, "of", v.count)
    var row = ""
    let heard = Set(lines[0].words.map { Int((($0.start - trueLag) * 100).rounded()) })
    for (j, s) in track.times.enumerated() where s >= 11.2 && s < 13.9 && track.values[j] > 0 {
        row += String(format: "%@%.2f:%.3f ", heard.contains(Int((s * 100).rounded())) ? "*" : "", s, track.values[j]) }
    print(row)
    print("heard:", lines[0].words.map { String(format: "%.2f", $0.start - trueLag) }.joined(separator: " "))
}
