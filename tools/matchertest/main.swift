// matchertest: LRCLIBClient.lookup against a mocked LRCLIB (no network). Edge cases for the matcher:
// edits vs album versions, generic titles, instrumentals, live/remix versions, failures, missing durations.
//   tools/matchertest.sh
import Foundation

struct Fake: Codable {
    var id: Int; var trackName: String; var artistName: String; var albumName: String?
    var duration: Double?; var instrumental = false; var hasWordSync: Bool? = nil
    var syncedLyrics: String? = nil; var plainLyrics: String? = nil; var lyricsfile: String? = nil
}
func word(_ id: Int, _ t: String, _ a: String, _ al: String, _ d: Double) -> Fake {
    Fake(id: id, trackName: t, artistName: a, albumName: al, duration: d, hasWordSync: true,
         syncedLyrics: "[00:10.00] hello world again now\n[00:20.00] second line here now",
         plainLyrics: "hello world again now\nsecond line here now",
         lyricsfile: "lines:\n  - text: hello\n    start_ms: 10000\n    words:\n      - text: hello\n        start_ms: 10000\n")
}
func line(_ id: Int, _ t: String, _ a: String, _ al: String, _ d: Double) -> Fake {
    Fake(id: id, trackName: t, artistName: a, albumName: al, duration: d,
         syncedLyrics: "[00:10.00] hello world again now\n[00:20.00] second line here now", plainLyrics: "hello world again now")
}
func instrumental(_ id: Int, _ t: String, _ a: String, _ al: String, _ d: Double) -> Fake {
    Fake(id: id, trackName: t, artistName: a, albumName: al, duration: d, instrumental: true)
}

final class Mock: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var search: [Fake] = []
    nonisolated(unsafe) static var exact: Fake? = nil
    nonisolated(unsafe) static var fail: Set<String> = []     // paths that fail
    nonisolated(unsafe) static var requests = 0
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        Mock.requests += 1
        let url = request.url!
        if Mock.fail.contains(url.path) { client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost)); return }
        var status = 200
        var body = Data("[]".utf8)
        if url.path == "/api/get" {
            if let e = Mock.exact { body = try! JSONEncoder().encode(e) } else { status = 404; body = Data("{}".utf8) }
        } else if url.path == "/api/search" {
            body = try! JSONEncoder().encode(Mock.search)
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!,
                            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
}

let config = URLSessionConfiguration.ephemeral
config.protocolClasses = [Mock.self]
let client = LRCLIBClient(session: URLSession(configuration: config))
var failures = 0

enum Want { case none, text, timed(Int), word(Int), instrumental, error }

@MainActor
func check(_ name: String, artist: String, title: String, album: String, duration: Double,
           search: [Fake], exact: Fake? = nil, fail: Set<String> = [], want: Want) async {
    Mock.search = search; Mock.exact = exact; Mock.fail = fail; Mock.requests = 0
    var got = ""
    var ok = false
    do {
        let r = try await client.lookup(artist: artist, title: title, album: album, duration: duration)
        switch (want, r) {
        case (.none, nil): ok = true
        case (.text, let r?): ok = r.timing == 0 && r.hasText && !r.instrumental
        case (.timed(let id), let r?): ok = r.id == id && r.timing > 0
        case (.word(let id), let r?): ok = r.id == id && r.timing == 2
        case (.instrumental, let r?): ok = r.instrumental
        default: ok = false
        }
        got = r.map { "#\($0.id) \($0.trackName) timing \($0.timing)\($0.instrumental ? " instr" : "")\($0.incomplete == true ? " incomplete" : "")" } ?? "nil"
    } catch {
        if case .error = want { ok = true }
        got = "throws \(error)"
    }
    if !ok { failures += 1 }
    print("\(ok ? "ok  " : "FAIL") \(name): \(got) [req \(Mock.requests)]")
}

// Radio edit playing, only the album version exists on the same album: words right, timestamps not.
await check("radio edit vs album version, same album", artist: "Avicii", title: "Levels - Radio Edit", album: "Levels",
            duration: 210, search: [word(1, "Levels", "Avicii", "Levels", 250)], want: .text)
await check("radio edit vs album version, 3 agreeing uploads", artist: "Avicii", title: "Levels - Radio Edit", album: "Single",
            duration: 205, search: [word(1, "Levels", "Avicii", "Levels", 230), word(2, "Levels", "Avicii", "X", 230.5),
                                    word(3, "Levels", "Avicii", "Y", 229.8)], want: .text)
await check("radio edit record exists", artist: "Avicii", title: "Levels - Radio Edit", album: "Levels",
            duration: 210, search: [word(1, "Levels", "Avicii", "Levels", 250), line(2, "Levels (Radio Edit)", "Avicii", "Levels", 209)],
            want: .timed(2))
// Trimmed playback of the album recording (no edit marker): timestamps from the start are kept.
await check("trimmed playback, same album", artist: "RMR", title: "DEALER", album: "DRUGS",
            duration: 180, search: [word(1, "DEALER", "RMR", "DRUGS", 192)], want: .word(1))
// Generic titles recur across releases.
await check("generic 'Intro' other album", artist: "The xx", title: "Intro", album: "xx",
            duration: 128, search: [word(1, "Intro", "The xx", "Coexist", 133)], want: .none)
await check("generic 'Hidden Track' other album", artist: "Band", title: "Hidden Track", album: "A",
            duration: 200, search: [word(1, "Hidden Track", "Band", "B", 205)], want: .none)
await check("generic 'Intro' same album", artist: "The xx", title: "Intro", album: "xx",
            duration: 128, search: [word(1, "Intro", "The xx", "xx", 131)], want: .word(1))
// Versions.
await check("live player, studio record only", artist: "Eagles", title: "Hotel California - Live", album: "Hell Freezes Over",
            duration: 431, search: [word(1, "Hotel California", "Eagles", "Hotel California", 391)], want: .none)
await check("studio player, live album record only", artist: "Eagles", title: "Hotel California", album: "Hotel California",
            duration: 391, search: [word(1, "Hotel California", "Eagles", "Hell Freezes Over [Live]", 392)], want: .text)
await check("studio player prefers studio over live album", artist: "Eagles", title: "Hotel California", album: "Hotel California",
            duration: 391, search: [word(1, "Hotel California", "Eagles", "Hell Freezes Over [Live]", 391),
                                    line(2, "Hotel California", "Eagles", "Greatest Hits", 392)], want: .timed(2))
await check("remix player, original only", artist: "Lil Nas X", title: "Old Town Road - Remix", album: "7",
            duration: 157, search: [word(1, "Old Town Road", "Lil Nas X", "7", 113)], want: .none)
await check("sped up vs (Sped Up Version)", artist: "SZA", title: "Kill Bill - Sped Up", album: "Kill Bill (Sped Up)",
            duration: 134, search: [word(1, "Kill Bill (Sped Up Version)", "SZA", "Kill Bill", 134.5),
                                    word(2, "Kill Bill", "SZA", "SOS", 153)], want: .word(1))
// Instrumentals.
await check("instrumental via /api/get", artist: "Hans Zimmer", title: "Time", album: "Inception",
            duration: 275, search: [], exact: instrumental(9, "Time", "Hans Zimmer", "Inception", 275), want: .instrumental)
await check("instrumental only in search", artist: "Hans Zimmer", title: "Time", album: "Inception",
            duration: 275, search: [instrumental(9, "Time", "Hans Zimmer", "Inception", 275)], want: .none)
await check("instrumental version tag must not match vocal", artist: "Adele", title: "Hello - Instrumental", album: "",
            duration: 295, search: [word(1, "Hello", "Adele", "25", 295)], want: .none)
// Artists.
await check("Simon & Garfunkel vs Paul Simon solo", artist: "Simon & Garfunkel", title: "The Sound of Silence", album: "Sounds of Silence",
            duration: 187, search: [word(1, "The Sound of Silence", "Paul Simon", "Songbook", 187)], want: .none)
await check("wrong artist same title", artist: "Drake", title: "Blinding Lights", album: "",
            duration: 200, search: [word(1, "Blinding Lights", "The Weeknd", "After Hours", 200)], want: .none)
await check("featured credit word beats exact credit line", artist: "Drake", title: "Jimmy Cooks (feat. 21 Savage)", album: "Honestly, Nevermind",
            duration: 218, search: [line(1, "Jimmy Cooks", "Drake", "Honestly, Nevermind", 218),
                                    word(2, "Jimmy Cooks (feat. 21 Savage)", "Drake, 21 Savage", "Honestly, Nevermind", 218.5)], want: .word(2))
await check("video rip word loses to album line", artist: "Calvin Harris & Dua Lipa", title: "One Kiss (with Dua Lipa)", album: "One Kiss",
            duration: 214, search: [line(1, "One Kiss", "Calvin Harris & Dua Lipa", "One Kiss", 214.5),
                                    word(2, "Calvin Harris, Dua Lipa - One Kiss (Official Video)", "Calvin Harris", "X", 219)], want: .timed(1))
await check("video rip word used when it is the only record", artist: "A", title: "Song", album: "X",
            duration: 200, search: [word(2, "Song (Official Music Video)", "A", "Y", 201)], want: .word(2))
await check("player plays the video version: no penalty", artist: "A", title: "Song (Official Video)", album: "X",
            duration: 200, search: [line(1, "Song", "A", "Z", 200), word(2, "Song (Official Video)", "A", "Y", 201)], want: .word(2))
// Durations.
await check("unknown player duration, other album -> text only", artist: "A", title: "Song", album: "X",
            duration: 0, search: [word(1, "Song", "A", "Y", 200)], want: .text)
await check("unknown player duration, same album -> timed", artist: "A", title: "Song", album: "X",
            duration: 0, search: [word(1, "Song", "A", "X", 200)], want: .word(1))
await check("much longer extended mix -> no timestamps", artist: "A", title: "Song", album: "X",
            duration: 200, search: [word(1, "Song", "A", "Y", 300)], want: .none)
await check("record 8 s shorter (edit?) other album -> text", artist: "A", title: "Song", album: "X",
            duration: 200, search: [word(1, "Song", "A", "Y", 190)], want: .text)
// Failures.
await check("all requests fail -> throws", artist: "A", title: "Song", album: "X",
            duration: 200, search: [], fail: ["/api/get", "/api/search"], want: .error)
await check("search fails after exact line match -> incomplete line", artist: "A", title: "Song", album: "X",
            duration: 200, search: [], exact: line(5, "Song", "A", "X", 200), fail: ["/api/search"], want: .timed(5))
await check("nothing anywhere -> nil (not error)", artist: "A", title: "Song", album: "X", duration: 200, search: [], want: .none)

print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
