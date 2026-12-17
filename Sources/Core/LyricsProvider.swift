import Foundation
import CryptoKit

/// Lyrics for the playing track: LRCLIB records (word-timed when available, otherwise line-timed with
/// estimated word timings), cached in memory and on disk.
///
/// Only an answer from LRCLIB is remembered: a failed request is never stored as "not found". A miss is
/// retried after 20 minutes, then 1 h, 3 h and at most every 6 h while it keeps missing; a result found
/// while some request failed is retried after 5 minutes. Records from an older `lookupVersion` (older
/// matching code) are looked up once more, keeping the old lyrics if nothing better turns up.
actor LyricsProvider {
    static let shared = LyricsProvider()

    private let client: LRCLIBClient
    private var memory: [String: Lyrics] = [:]
    private let cacheDir: URL
    private static let lookupVersion = 4

    init(client: LRCLIBClient = LRCLIBClient(), cacheDirectory: URL? = nil) {
        self.client = client
        cacheDir = cacheDirectory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LyricScreen/Lyrics", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
    }

    private struct Stored: Codable {
        var fetched: Date
        var hasWordSync: Bool?
        var instrumental: Bool
        var duration: Double
        var syncedLyrics: String?
        var plainLyrics: String?
        var lyricsfile: String?
        var lookupVersion: Int?
        var explicitSupplement: String?
        var misses: Int?          // consecutive lookups that found nothing
        var incomplete: Bool?     // a request failed during the lookup that produced this record
    }

    /// How long a stored result stays fresh before LRCLIB is asked again.
    private static func ttl(for stored: Stored, lyrics: Lyrics) -> TimeInterval {
        if stored.incomplete == true { return 300 }
        guard lyrics.lines.isEmpty else { return 21_600 }      // unsynced text: look for timed lyrics later
        switch stored.misses ?? 1 {
        case ...1: return 1_200
        case 2: return 3_600
        case 3: return 10_800
        default: return 21_600
        }
    }

    /// Lyrics for `track`, or `.empty`. `retry` refreshes a previous match or miss.
    func lyrics(for track: TrackInfo, retry: Bool = false) async throws -> Lyrics {
        if let personal = PersonalLyrics.lyrics(for: track) { return personal }
        let key = cacheKey(track)
        if !retry, let hit = memory[key] { return hit }
        let stored = readDisk(key) ?? readDisk(legacyCacheKey(track))
        let previous = stored.map { build($0, track: track) }
        if !retry, let stored, let previous {
            let current = stored.lookupVersion == Self.lookupVersion
            if stored.instrumental || previous.timing != .none && stored.incomplete != true && current {
                memory[key] = previous
                return previous
            }
            let ttl = Self.ttl(for: stored, lyrics: previous)
            if current, Date().timeIntervalSince(stored.fetched) < ttl {
                return previous
            }
        }
        do {
            let record = try await client.lookup(artist: track.artist, title: track.title, album: track.album, duration: track.duration)
            try Task.checkCancellation()
            var updated = Stored(fetched: Date(), hasWordSync: record?.hasWordSync, instrumental: record?.instrumental ?? false,
                                 duration: record?.duration ?? track.duration, syncedLyrics: record?.syncedLyrics,
                                 plainLyrics: record?.plainLyrics, lyricsfile: record?.lyricsfile, lookupVersion: Self.lookupVersion,
                                 explicitSupplement: record?.explicitSupplement,
                                 incomplete: record?.incomplete == true ? true : nil)
            var lyrics = build(updated, track: track)
            if lyrics.lines.isEmpty, !updated.instrumental {
                // Consecutive misses of this lookup version, for the backoff.
                let earlier = stored.flatMap { $0.lookupVersion == Self.lookupVersion && $0.syncedLyrics == nil
                    && $0.lyricsfile == nil && $0.plainLyrics == nil && !$0.instrumental ? $0.misses ?? 1 : nil } ?? 0
                updated.misses = earlier + 1
            }
            // Nothing (or, after a failed request, nothing timed) found: keep what an earlier lookup found.
            if !updated.instrumental, let stored, let previous, !previous.lines.isEmpty,
               lyrics.lines.isEmpty || updated.incomplete == true && lyrics.timing == .none && previous.timing != .none {
                updated = stored
                updated.fetched = Date()
                updated.lookupVersion = Self.lookupVersion
                updated.incomplete = record?.incomplete == true ? true : nil
                updated.misses = nil
                lyrics = previous
            }
            writeDisk(key, updated)
            if updated.incomplete != true, updated.instrumental || lyrics.timing != .none { memory[key] = lyrics }
            return lyrics
        } catch {
            try Task.checkCancellation()
            if let previous, !previous.lines.isEmpty { return previous }
            throw error
        }
    }

    private func build(_ s: Stored, track: TrackInfo) -> Lyrics {
        let lyrics = decode(s, track: track)
        if LyricLanguage.isCleanEdition(track.title) || LyricLanguage.isCleanEdition(track.album) { return lyrics }
        return LyricLanguage.restore(lyrics)
    }

    private func decode(_ s: Stored, track: TrackInfo) -> Lyrics {
        if s.instrumental { return Lyrics(lines: [], source: "Instrumental") }
        let duration: Double? = s.duration > 0 ? s.duration : track.duration > 0 ? track.duration : nil
        func resolve(_ lines: [TimedLine]) -> Lyrics {
            let repaired = s.explicitSupplement.map { LyricLanguage.repairing(lines, with: LRC.parse($0).lines) } ?? lines
            return WordTimingEstimator().resolve(repaired, duration: duration)
        }
        if s.hasWordSync == true, let y = s.lyricsfile {
            let lines = Lyricsfile.parse(y).lines
            if lines.contains(where: { !$0.words.isEmpty }) {
                var l = resolve(lines)
                l.source = "LRCLIB"
                return l
            }
        }
        if let lrc = s.syncedLyrics, !lrc.isEmpty {
            var l = resolve(LRC.parse(lrc).lines)
            if l.timing != .none {
                l.source = "LRCLIB"
                return l
            }
        }
        if let plain = s.plainLyrics, !plain.isEmpty {
            // Unsynced: lines with no timing, shown as a static page.
            let lines = plain.split(whereSeparator: \.isNewline).map {
                LyricLine(start: 0, end: 0, text: String($0), words: [], timing: .source)
            }
            return Lyrics(lines: lines, source: "LRCLIB (unsynced)", estimatedDuration: s.duration > 0 ? s.duration : nil)
        }
        return .empty
    }

    // MARK: Disk cache

    private func cacheKey(_ track: TrackInfo) -> String {
        let identity = "\(track.id)\n\(track.artist)\n\(track.title)\n\(track.album)\n\(track.duration)"
        let hash = SHA256.hash(data: Data(identity.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        return "track-\(hash)"
    }

    private func legacyCacheKey(_ track: TrackInfo) -> String {
        let seconds = track.duration.isFinite && (0..<86_400).contains(track.duration) ? Int(track.duration.rounded()) : 0
        let raw = "\(track.artist)|\(track.title)|\(seconds)".lowercased()
        return String(raw.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : "_" }.prefix(120))
    }

    private func readDisk(_ key: String) -> Stored? {
        guard let data = try? Data(contentsOf: cacheDir.appendingPathComponent(key + ".json")) else { return nil }
        return try? JSONDecoder().decode(Stored.self, from: data)
    }

    private func writeDisk(_ key: String, _ s: Stored) {
        if let data = try? JSONEncoder().encode(s) { try? data.write(to: cacheDir.appendingPathComponent(key + ".json"), options: .atomic) }
    }
}
