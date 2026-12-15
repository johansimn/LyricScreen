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
        let words = Self.validWords(recording.words, duration: track.duration)
        return words.count >= 4 ? Self.lyrics(words) : nil
    }

    nonisolated static func hasFullCoverage(_ track: TrackInfo, from: Double, through: Double) -> Bool {
        track.duration.isFinite && track.duration >= 8 && from.isFinite && from >= -1 && from <= 3
            && through.isFinite && through >= track.duration - 1.5
    }

    func save(_ words: [GenWord], for track: TrackInfo, from: Double, through: Double) throws {
        guard Self.hasFullCoverage(track, from: from, through: through) else { return }
        let words = Self.validWords(words, duration: track.duration)
        guard words.count >= 4 else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let recording = Recording(id: track.id, duration: track.duration, words: words)
        try JSONEncoder().encode(recording).write(to: file(for: track.id), options: .atomic)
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
