import Foundation

/// Finds the best lyric record for the recording reported by the player.
///
/// Strategy: the exact signature (`/api/get`) first; then catalog searches (`/api/search`, which returns
/// full records including word-timed Lyricsfiles) with progressively looser queries until a timed match
/// turns up. Every candidate is ranked against the player's metadata:
///   - the title must be the same song (credits, remaster/edition notes and decorations ignored) and the
///     same version (live / remix / sped up / acoustic ... must agree);
///   - an artist the player reports must be credited on the record;
///   - the duration decides whether timestamps can be used: close (tier 0/1), playback shorter than a
///     recording that the album or many duplicate uploads confirm (tier 2), or text only (tier 3).
/// Among usable records of the same version (not a live album or a music-video rip), word timing beats line
/// timing and then the exact artist credit, explicit wording (when the player's edition is not marked clean),
/// release metadata, agreement with other uploads and the duration gap.
/// A missing record is distinct from a service failure: if any request failed and nothing usable was
/// found, `lookup` throws instead of reporting "not found".
actor LRCLIBClient {
    struct Record: Decodable, Sendable {
        var id: Int
        var trackName: String
        var artistName: String
        var albumName: String?
        var duration: Double?
        var instrumental: Bool
        var hasWordSync: Bool?
        var syncedLyrics: String?
        var plainLyrics: String?
        var lyricsfile: String?
        var explicitSupplement: String? = nil
        /// Set when a request failed during the lookup, so a better record may exist: callers should not
        /// remember this result for long.
        var incomplete: Bool? = nil

        var timing: Int {
            if hasWordSync == true, lyricsfile?.isEmpty == false { return 2 }
            return syncedLyrics?.isEmpty == false ? 1 : 0
        }

        var hasText: Bool { timing > 0 || plainLyrics?.isEmpty == false }

        var hasExplicitLyrics: Bool {
            let timed = timing == 2 ? lyricsfile : syncedLyrics
            return LyricLanguage.hasExplicitWords(timed ?? plainLyrics ?? "")
        }

        var timedLines: [TimedLine] {
            if timing == 2, let lyricsfile { return Lyricsfile.parse(lyricsfile).lines }
            return syncedLyrics.map { LRC.parse($0).lines } ?? []
        }

        /// The same record with its timestamps removed (used when only the words can be trusted).
        var textOnly: Record? {
            var copy = self
            if copy.plainLyrics?.isEmpty != false {
                copy.plainLyrics = timedLines.map(\.text).filter { !$0.isEmpty }.joined(separator: "\n")
            }
            copy.hasWordSync = false
            copy.lyricsfile = nil
            copy.syncedLyrics = nil
            return copy.hasText ? copy : nil
        }
    }

    /// A bad row should not discard the other results in the same response.
    private struct SearchHit<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
    }

    private let base = URL(string: "https://lrclib.net")!
    private let session: URLSession
    private var notBefore = Date.distantPast

    init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.httpAdditionalHeaders = ["User-Agent": "LyricScreen/1.0 (https://github.com/johansimn)"]
            config.timeoutIntervalForRequest = 8
            config.timeoutIntervalForResource = 15
            self.session = URLSession(configuration: config)
        }
    }

    // MARK: Lookup

    func lookup(artist: String, title: String, album: String, duration: Double) async throws -> Record? {
        let match = RecordingMatch(artist: artist, title: title, album: album, duration: duration)
        let preferExplicit = !LyricLanguage.isCleanEdition(title) && !LyricLanguage.isCleanEdition(album)
        var pool: [Int: Record] = [:]
        var exactID: Int?
        var failure: Error?

        if duration.isFinite, duration > 0, duration < 86_400 {
            var signature = [("track_name", title), ("artist_name", artist),
                             ("duration", String(Int(duration.rounded())))]
            if !album.isEmpty { signature.append(("album_name", album)) }
            do {
                if let exact: Record = try await get("/api/get", signature) {
                    if exact.instrumental { return exact }
                    if exact.timing == 2, !preferExplicit || exact.hasExplicitLyrics { return exact }
                    pool[exact.id] = exact
                    exactID = exact.id
                }
            } catch {
                try Task.checkCancellation()
                failure = error
            }
        }

        let queries = Self.searchQueries(artist: artist, title: title)
        for (index, query) in queries.enumerated() {
            do {
                let records: [Record] = try await search("/api/search", query)
                for record in records where pool[record.id] == nil { pool[record.id] = record }
            } catch {
                try Task.checkCancellation()
                failure = error
                break
            }
            // Stop as soon as more queries could not do better: a close word-timed match, or (after the
            // two main queries) any timed match whose timestamps are usable.
            guard let best = choose(pool, exactID: exactID, match: match, preferExplicit: preferExplicit) else { continue }
            if best.record.timing == 2, best.rank.tier <= 1 { break }
            if index >= 1, best.record.timing > 0 { break }
        }

        if let best = choose(pool, exactID: exactID, match: match, preferExplicit: preferExplicit) {
            var record = best.record
            // A failed request may have hidden a better (timed) record; a close word-timed one cannot be beaten.
            if failure != nil, !(record.timing == 2 && best.rank.tier <= 1) { record.incomplete = true }
            if preferExplicit, record.timing > 0, !record.hasExplicitLyrics,
               let supplement = explicitSupplement(Array(pool.values), for: record, matching: match) {
                record.explicitSupplement = supplement
            }
            return record
        }
        if let failure { throw failure }
        return nil
    }

    private struct Choice {
        var record: Record
        var rank: RecordingMatch.Rank
    }

    private func choose(_ pool: [Int: Record], exactID: Int?, match: RecordingMatch, preferExplicit: Bool) -> Choice? {
        let records = pool.values.filter { !$0.instrumental }
        // How many uploads of this song share each duration: duplicates of the canonical recording
        // agree with each other, while clips, edits and mis-tagged uploads scatter.
        let durations = records.compactMap { record -> Double? in
            guard let d = record.duration, d > 0, match.identity(title: record.trackName, artist: record.artistName) != nil else { return nil }
            return d
        }
        func support(_ duration: Double?) -> Int {
            guard let duration, duration > 0 else { return 0 }
            return durations.filter { abs($0 - duration) <= 1.5 }.count
        }

        let ranked = records.compactMap { candidate -> (record: Record, rank: RecordingMatch.Rank, key: [Double])? in
            guard candidate.hasText else { return nil }
            let agreeing = support(candidate.duration)
            let consensus = agreeing >= 3 && agreeing * 10 >= durations.count * 4
            guard var rank = match.rank(title: candidate.trackName, artist: candidate.artistName, album: candidate.albumName,
                                        duration: candidate.duration, consensus: consensus) else {
                // The signature endpoint matched this record itself; trust it as a close match.
                guard candidate.id == exactID else { return nil }
                return (candidate, RecordingMatch.Rank(tier: 0, artistPenalty: 0, metadata: 0, versionPenalty: 0,
                                                       editPenalty: 0, gap: 0, sameAlbum: true), [])
            }
            var record = candidate
            if rank.tier == 3 {
                guard let text = candidate.textOnly else { return nil }
                record = text
            }
            if candidate.id == exactID { rank.metadata = min(rank.metadata, 0) }
            return (record, rank, [])
        }.map { item -> (record: Record, rank: RecordingMatch.Rank, key: [Double]) in
            let r = item.rank, record = item.record
            let key: [Double] = [
                record.timing > 0 ? 0 : 1,                                   // timed before text only
                r.tier <= 1 ? 0 : r.tier == 2 ? 1 : 2,                      // close duration before trimmed playback
                Double(r.versionPenalty),                                    // e.g. a "[Live]" album or a video rip
                Double(r.editPenalty),                                       // radio edit vs album version
                Double(-record.timing),                                      // word timing before line timing
                Double(r.artistPenalty),                                     // the player's exact artist credit
                preferExplicit && !record.hasExplicitLyrics ? 1 : 0,         // uncensored wording
                Double(r.tier),
                Double(r.metadata),                                          // same album, exact title
                Double(-min(support(item.record.duration), 6)),              // agrees with other uploads
                r.gap.isFinite ? r.gap : 1_000,
                Double(record.id),
            ]
            return (record, r, key)
        }
        guard let best = ranked.min(by: { $0.key.lexicographicallyPrecedes($1.key) }) else { return nil }
        return Choice(record: best.record, rank: best.rank)
    }

    private func explicitSupplement(_ records: [Record], for original: Record, matching match: RecordingMatch) -> String? {
        let lines = original.timedLines
        return records.compactMap { record -> (lrc: String, replacements: Int)? in
            guard record.id != original.id, let lrc = record.syncedLyrics, record.hasExplicitLyrics,
                  !LyricLanguage.isCleanEdition(record.trackName), !LyricLanguage.isCleanEdition(record.albumName ?? ""),
                  let rank = match.rank(title: record.trackName, artist: record.artistName, album: record.albumName,
                                        duration: record.duration, consensus: false),
                  rank.tier <= 1, rank.versionPenalty == 0, rank.gap <= 10 else { return nil }
            let repaired = LyricLanguage.repairing(lines, with: LRC.parse(lrc).lines)
            let changed = zip(lines, repaired).filter { $0.text != $1.text }.count
            return changed > 0 ? (lrc, changed) : nil
        }.max { $0.replacements < $1.replacements }?.lrc
    }

    /// Catalog queries, most specific first. Duplicates are dropped.
    static func searchQueries(artist: String, title: String) -> [[(String, String)]] {
        let core = titleVariants(title).last ?? title          // no credits / remaster notes
        let primary = primaryArtist(artist)
        let credited = titleVariants(title, keepingCredits: true).last ?? title
        let plain = TitleKey.bareTitle(title)                   // no parentheses or " - " suffixes at all
        var queries: [[(String, String)]] = [
            [("track_name", core), ("artist_name", artist)],
            [("q", "\(core) \(primary)")],
        ]
        if primary != artist { queries.append([("track_name", core), ("artist_name", primary)]) }
        if credited != core { queries.append([("track_name", credited), ("artist_name", primary)]) }
        if !plain.isEmpty, plain != core { queries.append([("track_name", plain), ("artist_name", primary)]) }
        var seen = Set<String>()
        return queries.filter { seen.insert($0.map { "\($0.0)=\($0.1.lowercased())" }.joined(separator: "&")).inserted }
    }

    // MARK: Matching

    private struct RecordingMatch {
        struct Rank {
            var tier: Int            // 0/1 close duration, 2 trimmed playback of a confirmed recording, 3 text only
            var artistPenalty: Int   // 0 same credit, 1 the player's artist is one of several credited
            var metadata: Int        // 4 other album, 2 other title spelling
            var versionPenalty: Int  // the record's album names a version the player's track does not, or a video rip
            var editPenalty: Int     // one side is an edit (radio / single edit), the other not, and lengths differ
            var gap: Double
            var sameAlbum: Bool
        }

        struct Identity {
            var titleExact: Bool
            var artistPenalty: Int
            var titleTags: Set<String>
        }

        let title: TitleKey
        let artist: ArtistKey
        let album: String
        let albumTags: Set<String>
        let duration: Double
        let isEdit: Bool
        let isVideo: Bool

        init(artist: String, title: String, album: String, duration: Double) {
            self.title = TitleKey(title)
            self.artist = ArtistKey(artist)
            self.album = LRCLIBClient.matchKey(album)
            albumTags = TitleKey(album).tags
            self.duration = duration
            isEdit = Self.mentionsEdit(title)
            isVideo = Self.mentionsVideo(title)
        }

        static func mentionsVideo(_ text: String) -> Bool {
            text.range(of: #"\b(?:official\s+(?:music\s+)?video|music\s+video|video\s+oficial|clip\s+officiel)\b|[\(\[]\s*m/?v\s*[\)\]]"#,
                       options: [.regularExpression, .caseInsensitive]) != nil
        }

        static func mentionsEdit(_ text: String) -> Bool {
            text.range(of: #"\bedit\b"#, options: [.regularExpression, .caseInsensitive]) != nil   // not "edition"
        }

        /// Same song and version by a credited artist, regardless of release and duration.
        func identity(title otherTitle: String, artist otherArtist: String) -> Identity? {
            guard !title.base.isEmpty, !artist.full.isEmpty, let artistPenalty = artist.compare(ArtistKey(otherArtist)) else { return nil }
            let other = TitleKey(otherTitle, artist: otherArtist)
            guard title.base == other.base || !title.variants.isDisjoint(with: other.variants),
                  TitleKey.compatible(title.tags, other.tags) else { return nil }
            return Identity(titleExact: title.full == other.full, artistPenalty: artistPenalty, titleTags: other.tags)
        }

        func rank(title otherTitle: String, artist otherArtist: String, album otherAlbum: String?, duration other: Double?,
                  consensus: Bool) -> Rank? {
            guard let identity = identity(title: otherTitle, artist: otherArtist) else { return nil }
            let sameAlbum = !album.isEmpty && album == LRCLIBClient.matchKey(otherAlbum ?? "")
            let metadata = (sameAlbum ? 0 : 4) + (identity.titleExact ? 0 : 2)
            let recordAlbumTags = TitleKey(otherAlbum ?? "").tags
            // Music-video rips often carry an intro or skit, so their timestamps can be offset from the track.
            let video = !isVideo && (Self.mentionsVideo(otherTitle) || Self.mentionsVideo(otherAlbum ?? ""))
            let albumVersionMismatch = !sameAlbum && !recordAlbumTags.isEmpty
                && !TitleKey.compatible(recordAlbumTags, title.tags.union(albumTags))
            let versionPenalty = (albumVersionMismatch ? 1 : 0) + (video ? 1 : 0)
            // Generic titles ("Intro", "Interlude") recur across one artist's releases.
            let generic = TitleKey.genericTitles.contains(title.base)
            let recordIsEdit = Self.mentionsEdit(otherTitle) || Self.mentionsEdit(otherAlbum ?? "")
            func make(_ tier: Int, _ gap: Double) -> Rank? {
                if generic, !sameAlbum, tier > 0 { return nil }
                // One side is an edit (radio / single edit) and the lengths differ: the difference is the cut
                // itself, so the record's timestamps drift against the player. The words are still right.
                let editMismatch = isEdit != recordIsEdit && !(gap <= 2.5)
                return Rank(tier: editMismatch || albumVersionMismatch ? 3 : tier, artistPenalty: identity.artistPenalty, metadata: metadata,
                            versionPenalty: versionPenalty, editPenalty: editMismatch ? 1 : 0,
                            gap: gap, sameAlbum: sameAlbum)
            }

            guard let other, other.isFinite, other > 0, duration.isFinite, duration > 0 else {
                return make(sameAlbum || consensus ? 1 : 3, .infinity)
            }
            let signed = other - duration     // positive: the record is longer than the player's track
            let gap = abs(signed)
            if gap <= 2.5 { return make(0, gap) }
            // Uploads are often a few seconds longer than what the player reports (rounding, padding,
            // a longer fade). Shorter uploads are more often edits.
            let longer = min(10, max(5, duration * 0.05)), shorter = min(8, max(5, duration * 0.025))
            if signed > 0 ? signed <= longer : gap <= shorter { return make(1, gap) }
            // Spotify Mix can report a much shorter playback duration for the same recording. Use its
            // timestamps only when the album or agreeing duplicate uploads confirm the recording.
            if signed > 0, gap <= min(45, other * 0.30), sameAlbum || consensus && gap <= other * 0.15 {
                return make(2, gap)
            }
            // Same song and version but a different cut: the words are still right.
            if sameAlbum || gap <= max(20, duration * 0.20) { return make(3, gap) }
            return nil
        }
    }

    /// A title reduced for comparison: `base` without credits, release notes or decorations, and the
    /// version tags (live, remix, sped up ...) that must agree between two recordings.
    struct TitleKey {
        let full: String
        let base: String
        let tags: Set<String>
        let variants: Set<String>

        static let genericTitles: Set<String> = ["intro", "outro", "interlude", "skit", "prelude", "untitled", "bonus", "hiddentrack"]   // matchKey form

        private static let versionWord = try! NSRegularExpression(pattern:
            #"\b(?:live|remix(?:ed)?|rmx|mix|acoustic|unplugged|sped\s*up|speed\s*up|slowed|reverb|nightcore|instrumental|karaoke|a\s*cappella|acapella|demo|extended|cover|rework|bootleg|vip|flip|orchestral|stripped|piano|8d|take\s*\d+|outtake|rehearsal|session|chopped|screwed|reprise|interlude|intro|outro|skit|pt\.?\s*\d+|part\s*(?:\d+|[ivx]+|one|two|three))\b"#,
            options: .caseInsensitive)
        private static let tagNoise = #"\b(?:version|ver|audio|official|video|lyrics?|visuali[sz]er|original mix)\b"#

        init(_ title: String, artist: String? = nil) {
            var text = TitleKey.decode(title)
            // "Artist - Title" uploads (video rips) carry the artist in the title.
            if let artist, let dash = text.range(of: " - "),
               ArtistKey(artist).compare(ArtistKey(String(text[..<dash.lowerBound]))) != nil {
                text = String(text[dash.upperBound...])
            }
            let (bare, segments) = TitleKey.split(text)
            full = LRCLIBClient.matchKey(text)
            let b = LRCLIBClient.matchKey(bare)
            base = b.isEmpty ? full : b
            tags = Set(segments.compactMap(TitleKey.tag))
            variants = Set(LRCLIBClient.titleVariants(text).map(LRCLIBClient.matchKey))
        }

        static func compatible(_ a: Set<String>, _ b: Set<String>) -> Bool {
            func covered(_ x: String, by ys: Set<String>) -> Bool { ys.contains { $0 == x || $0.contains(x) || x.contains($0) } }
            return a.allSatisfy { covered($0, by: b) } && b.allSatisfy { covered($0, by: a) }
        }

        /// The title without any parenthesised part or " - " suffix, for searching.
        static func bareTitle(_ title: String) -> String {
            split(decode(title)).bare.trimmingCharacters(in: .whitespaces)
        }

        private static func decode(_ s: String) -> String {
            s.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&#39;", with: "'")
                .replacingOccurrences(of: "&quot;", with: "\"")
        }

        /// Splits "Name (a) [b] - c - d" into "Name" and ["a", "b", "c", "d"].
        private static func split(_ title: String) -> (bare: String, segments: [String]) {
            var rest = title
            var segments: [String] = []
            if let dash = rest.range(of: " - ") {
                segments += rest[dash.upperBound...].components(separatedBy: " - ")
                rest = String(rest[..<dash.lowerBound])
            }
            let group = try! NSRegularExpression(pattern: #"[\(\[]([^\(\)\[\]]*)(?:[\)\]]|$)"#)
            while let m = group.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)),
                  let whole = Range(m.range, in: rest), let inner = Range(m.range(at: 1), in: rest) {
                segments.append(String(rest[inner]))
                rest.removeSubrange(whole)
            }
            // Expand segments that themselves hold groups, e.g. "Sped Up Version (Audio)".
            return (rest, segments.map { $0.replacingOccurrences(of: #"[\(\)\[\]]"#, with: " ", options: .regularExpression) })
        }

        private static func tag(_ segment: String) -> String? {
            let folded = segment.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            if folded.range(of: #"\boriginal mix\b"#, options: .regularExpression) != nil { return nil }
            if folded.range(of: #"^\s*(?:feat\.?|ft\.?|featuring|with|prod\.?)\s"#, options: .regularExpression) != nil { return nil }
            guard versionWord.firstMatch(in: folded, range: NSRange(folded.startIndex..., in: folded)) != nil else { return nil }
            let cleaned = folded.replacingOccurrences(of: tagNoise, with: " ", options: .regularExpression)
            let key = LRCLIBClient.matchKey(cleaned)
            return key.isEmpty ? nil : key
        }
    }

    /// Artist credits: the whole credit, the individual names and the first (primary) name.
    struct ArtistKey {
        let full: String
        let names: Set<String>
        let primary: String

        init(_ artist: String) {
            full = LRCLIBClient.matchKey(artist)
            let separator = #"\s*(?:,|;|&|/|\s+x\s+|\s+(?:feat\.?|ft\.?|featuring|with)\s+)\s*"#
            let parts = artist.replacingOccurrences(of: "&amp;", with: "&")
                .replacingOccurrences(of: separator, with: "\u{1F}", options: [.regularExpression, .caseInsensitive])
                .components(separatedBy: "\u{1F}").map(LRCLIBClient.matchKey).filter { !$0.isEmpty }
            names = Set(parts)
            primary = parts.first ?? full
        }

        /// 0: the same credit; 1: one side's primary artist is credited on the other; nil: unrelated.
        func compare(_ other: ArtistKey) -> Int? {
            guard !full.isEmpty, !other.full.isEmpty else { return nil }
            if full == other.full || names == other.names { return 0 }
            if other.names.contains(primary) || names.contains(other.primary) { return 1 }
            return nil
        }
    }

    static func matchKey(_ value: String) -> String {
        let folded = value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        return String(folded.filter { $0.isLetter || $0.isNumber })
    }

    /// Drop credits and release annotations. Keep remix, live, acoustic and edit markers.
    static func titleVariants(_ title: String, keepingCredits: Bool = false) -> [String] {
        var variants = [title]
        let pattern = #"\s+-\s+(?:\d{4}\s+)?(?:(?:digital(?:ly)?\s+)?remaster(?:ed)?(?:\s+version)?(?:\s+\d{4})?|lost tapes\s+\d{4}|single version|album version|mono|stereo|bonus track)\s*$"#
        var core = title.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        let explicitTag = #"(?:\s+-\s+explicit(?: version)?|\s*[\(\[]explicit(?: version)?[\)\]])\s*$"#
        core = core.replacingOccurrences(of: explicitTag, with: "", options: [.regularExpression, .caseInsensitive])
        if !keepingCredits {
            let credits = #"\s*[\(\[](?:feat\.?|ft\.?|featuring|with)\s+[^\)\]]+[\)\]]"#
            core = core.replacingOccurrences(of: credits, with: "", options: [.regularExpression, .caseInsensitive])
        }
        core = core.trimmingCharacters(in: .whitespaces)
        if !core.isEmpty, core != title { variants.append(core) }
        return variants
    }

    static func primaryArtist(_ artist: String) -> String {
        let separator = #"\s*(?:,|;|&|\s+x\s+|\s+/\s+|\s+(?:feat\.?|ft\.?|featuring)\s+)\s*"#
        guard let range = artist.range(of: separator, options: [.regularExpression, .caseInsensitive]) else { return artist }
        return String(artist[..<range.lowerBound])
    }

    // MARK: HTTP

    private func search<Value: Decodable>(_ path: String, _ query: [(String, String)]) async throws -> [Value] {
        let hits: [SearchHit<Value>] = try await get(path, query) ?? []
        let decoded = hits.compactMap(\.value)
        if !hits.isEmpty, decoded.isEmpty { throw URLError(.cannotParseResponse) }
        return decoded
    }

    private func get<T: Decodable>(_ path: String, _ query: [(String, String)]) async throws -> T? {
        var comps = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { comps.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) } }
        for _ in 0..<3 {
            let wait = notBefore.timeIntervalSinceNow
            if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
            try Task.checkCancellation()
            notBefore = Date().addingTimeInterval(0.25)
            let (data, response) = try await session.data(from: comps.url!)
            guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            switch http.statusCode {
            case 200: return try JSONDecoder().decode(T.self, from: data)
            case 404: return nil
            case 429, 503:
                let retryAfter = Double(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 5
                let delay = max(retryAfter, 1) * Double.random(in: 1.0...1.3)
                notBefore = max(notBefore, Date().addingTimeInterval(delay))
                if delay > 5 { throw URLError(.resourceUnavailable) }
            default: throw URLError(.badServerResponse)
            }
        }
        throw URLError(.timedOut)
    }
}
