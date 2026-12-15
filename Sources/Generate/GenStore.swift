import CryptoKit
import Foundation

/// Only finished runs of a known recording are kept. Raw audio is never written.
actor GenStore {
    static let shared = GenStore()
    static let source = "On-device lyrics"

    private struct Recording: Codable {
        let id: String
        let duration: Double
        let words: [GenWord]
        let lines: [SavedLine]?
    }

    private struct SavedLine: Codable {
        var text: String
        var words: [SavedWord]
        var start: Double?
        var end: Double?
    }

    private struct SavedWord: Codable {
        var text: String
        var start: Double
        var end: Double
    }

    private let directory: URL

    init(directory: URL? = nil) {
        self.directory = directory ?? URL.applicationSupportDirectory
            .appending(path: "LyricScreen/GeneratedLyrics", directoryHint: .isDirectory)
    }

    func load(_ track: TrackInfo) -> Lyrics? {
        guard let data = try? Data(contentsOf: file(for: track.id)),
              let recording = try? JSONDecoder().decode(Recording.self, from: data),
              recording.id == track.id,
              abs(recording.duration - track.duration) <= 2 else { return nil }
        if let lines = recording.lines, let saved = Self.lyrics(lines, duration: track.duration) {
            return saved
        }
        let words = Self.validWords(recording.words, duration: track.duration)
        return words.count >= 4 ? Self.lyrics(words) : nil
    }

    /// Old strict full-take rule (kept for tools and compatibility).
    nonisolated static func hasFullCoverage(_ track: TrackInfo, from: Double, through: Double) -> Bool {
        track.duration.isFinite && track.duration >= 8 && from.isFinite && from >= -1 && from <= 3
            && through.isFinite && through >= track.duration - 1.5
    }

    /// Merged, clamped capture intervals in track time.
    nonisolated static func mergedIntervals(_ intervals: [(Double, Double)], duration: Double) -> [(Double, Double)] {
        guard duration.isFinite, duration > 0 else { return [] }
        var clamped: [(Double, Double)] = []
        for (a, b) in intervals where a.isFinite && b.isFinite {
            let lo = max(0, min(duration, min(a, b)))
            let hi = max(0, min(duration, max(a, b)))
            if hi - lo > 0.05 { clamped.append((lo, hi)) }
        }
        clamped.sort { $0.0 < $1.0 }
        var out: [(Double, Double)] = []
        for iv in clamped {
            if let last = out.last, iv.0 <= last.1 + 0.8 {
                out[out.count - 1].1 = max(last.1, iv.1)
            } else {
                out.append(iv)
            }
        }
        return out
    }

    nonisolated static func coveredFraction(_ track: TrackInfo, intervals: [(Double, Double)]) -> Double {
        let duration = track.duration
        guard duration.isFinite, duration > 0 else { return 0 }
        let merged = mergedIntervals(intervals, duration: duration)
        return merged.reduce(0) { $0 + ($1.1 - $1.0) } / duration
    }

    /// A usable recording covers the start and end of the track and misses less than ~12% of it.
    /// A short interruption in the middle therefore keeps the take instead of discarding it; a
    /// take of only one section is still rejected. With reference lyrics, the missed words are
    /// filled from the reference; without them the gap simply has no words.
    nonisolated static func hasUsableCoverage(_ track: TrackInfo, intervals: [(Double, Double)]) -> Bool {
        let duration = track.duration
        guard duration.isFinite, duration >= 8 else { return false }
        let merged = mergedIntervals(intervals, duration: duration)
        guard let first = merged.first, let last = merged.last else { return false }
        let headSlack = max(3.0, min(6.0, duration * 0.04))
        let tailSlack = max(1.5, min(6.0, duration * 0.05))
        guard first.0 <= headSlack, last.1 >= duration - tailSlack else { return false }
        return coveredFraction(track, intervals: merged) >= 0.88
    }

    @discardableResult
    func save(_ words: [GenWord], lines: [LyricLine]? = nil, for track: TrackInfo, from: Double, through: Double) throws -> Bool {
        try save(words, lines: lines, for: track, intervals: [(from, through)])
    }

    @discardableResult
    func save(_ words: [GenWord], lines: [LyricLine]? = nil, for track: TrackInfo, intervals: [(Double, Double)]) throws -> Bool {
        guard Self.hasUsableCoverage(track, intervals: intervals) else { return false }
        let valid = Self.validWords(words, duration: track.duration)
        let savedLines = lines.flatMap { Self.validLines($0, duration: track.duration) }
        let lineWordCount = savedLines?.reduce(0) { $0 + $1.words.count } ?? 0
        guard valid.count >= 4 || lineWordCount >= 4 else { return false }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let recording = Recording(id: track.id, duration: track.duration, words: valid, lines: savedLines)
        try JSONEncoder().encode(recording).write(to: file(for: track.id), options: .atomic)
        return true
    }

    private nonisolated static func validLines(_ input: [LyricLine], duration: Double) -> [SavedLine]? {
        var out: [SavedLine] = []
        var lastStart = -Double.infinity
        var count = 0
        for line in input {
            if line.isBreak {
                out.append(SavedLine(text: "", words: [], start: line.start, end: line.end))
                continue
            }
            var words: [SavedWord] = []
            for var w in line.words {
                guard w.start.isFinite, w.end.isFinite, w.start >= 0, w.start < duration,
                      w.start > lastStart else { continue }
                w.end = min(max(w.end, w.start + 0.02), duration)
                words.append(SavedWord(text: w.text, start: w.start, end: w.end))
                lastStart = w.start
                count += 1
            }
            guard !words.isEmpty else { continue }
            let text = words.map(\.text).joined()
            out.append(SavedLine(text: text, words: words))
        }
        while let last = out.last, last.words.isEmpty { out.removeLast() }
        return count >= 4 ? out : nil
    }

    private nonisolated static func lyrics(_ saved: [SavedLine], duration: Double) -> Lyrics? {
        var lines: [LyricLine] = []
        var total = 0
        for s in saved {
            let words = s.words.map { LyricWord(text: $0.text, start: $0.start, end: min($0.end, duration)) }
            if words.isEmpty {
                let anchor = lines.last.map { max($0.start, $0.words.last?.end ?? $0.end) } ?? 0
                let start = max(anchor, min(duration, s.start ?? anchor))
                let end = max(start, min(duration, s.end ?? start))
                lines.append(LyricLine(start: start, end: end, text: "", words: [], timing: .source))
            } else {
                total += words.count
                lines.append(LyricLine(start: words[0].start, end: words[words.count - 1].end,
                                       text: s.text, words: words, timing: .source))
            }
        }
        guard total >= 4 else { return nil }
        if let first = lines.firstIndex(where: { !$0.isBreak }) {
            lines = Array(lines[first...])
        }
        while let last = lines.last, last.isBreak { lines.removeLast() }
        guard lines.contains(where: { !$0.words.isEmpty }) else { return nil }
        for i in lines.indices.dropLast() { lines[i].end = max(lines[i].start, lines[i + 1].start) }
        if let last = lines.indices.last { lines[last].end = max(lines[last].end, lines[last].start) }
        return Lyrics(lines: lines, source: source,
                      playbackRange: max(0, lines[0].start - 0.1)..<lines[lines.count - 1].end)
    }

    private nonisolated static func validWords(_ input: [GenWord], duration: Double) -> [GenWord] {
        var result: [GenWord] = []
        for var word in input {
            let text = word.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, word.start.isFinite, word.start >= 0, word.start < duration,
                  word.end.isFinite, word.end > word.start,
                  word.start > (result.last?.start ?? -.infinity) else { continue }
            word.text = text
            word.end = min(word.end, duration)
            word.confidence = word.confidence.isFinite ? min(max(word.confidence, 0), 1) : 0
            result.append(word)
        }
        return result
    }

    nonisolated static func lyrics(_ words: [GenWord]) -> Lyrics? {
        guard !words.isEmpty else { return nil }
        let lines = LineSegmenter.lines(words)
        guard let first = lines.first, let last = lines.last else { return nil }
        return Lyrics(lines: lines, source: source, playbackRange: max(0, first.start - 0.1)..<last.end)
    }

    private func file(for id: String) -> URL {
        let name = SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: name + ".json")
    }
}
