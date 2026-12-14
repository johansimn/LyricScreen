import Foundation

/// A partial transcript supplied by the listener for this specific recording.
enum PersonalLyrics {
    static let source = "Provided lyrics"

    static func lyrics(for track: TrackInfo) -> Lyrics? {
        let spotifyID = "spotify:track:3C4rPkAvQh6NYkabvKu4Vv"
        let name = track.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let artist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matchesRelease = name == "tostitos" && ["blackten", "blackt3n"].contains(artist)
            && (track.duration == 0 || abs(track.duration - 81.014) <= 3)
        guard track.id == spotifyID || matchesRelease else { return nil }

        // The listener places the first line between 7 and 8 seconds into the track.
        let firstLineStart = 7.5
        let previewStart = firstLineStart - tostitos[0].0
        let lyricEnd = previewStart + 31.15
        let lines = tostitos.map { TimedLine(start: previewStart + $0.0, end: nil, text: $0.1, words: []) }
        var lyrics = WordTimingEstimator().resolve(lines, duration: lyricEnd)
        lyrics.source = source
        lyrics.playbackRange = (lines[0].start - 0.12)..<(lyricEnd + 0.3)
        return lyrics
    }

    private static let tostitos: [(Double, String)] = [
        (0.62, "i be higher than a kite"),
        (2.79, "these bitches don’t know, these bitches take flight"),
        (4.47, "i grab me a fire, take off in a night"),
        (6.40, "i drive a rover, no range on the sight"),
        (8.21, "my bruddas take chance, my bros have skellys"),
        (10.27, "give me a scythe and i cut in the deli"),
        (11.88, "my dog so dumb i rub on his belly"),
        (13.99, "closing my eye remind me of fetty"),
        (16.27, "i’m at the pump, getting some gas"),
        (18.05, "smoking tha za, stuck in trance"),
        (19.91, "bitches so dumb, stuck in tha stance"),
        (21.76, "i talk on a mic, now i got fans"),
        (23.58, "i got these fans and these bands,"),
        (25.49, "i’m at the top while you smell like some pants"),
        (27.34, "smoking the za got me smelling insane"),
        (29.18, "weed in my brain i be taking too sane"),
    ]
}
