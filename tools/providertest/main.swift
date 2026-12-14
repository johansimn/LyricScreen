// LyricsProvider cache policy test with a mocked LRCLIB (no network):
//   network failure -> throws, nothing written; miss -> stored with misses=1, served from disk within TTL;
//   stale lookupVersion miss -> looked up again; failure after a found record -> old lyrics kept.
import Foundation

struct TrackInfo: Equatable, Sendable {
    var id: String; var title: String; var artist: String; var album: String; var duration: Double; var artworkURL: URL?
}

enum Mode { case fail, empty, found }
nonisolated(unsafe) var mode: Mode = .empty
nonisolated(unsafe) var requests = 0

let record = """
{"id":1,"trackName":"Song","artistName":"Artist","albumName":"Album","duration":200,"instrumental":false,
 "plainLyrics":"hello world\\nsecond line","syncedLyrics":"[00:10.00] hello world\\n[00:15.00] second line\\n[00:20.00] "}
"""

final class Mock: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        requests += 1
        let path = request.url!.path
        if mode == .fail { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)); return }
        var status = 200
        var body = Data("[]".utf8)
        if path == "/api/get" { status = 404; body = Data("{}".utf8) }
        if mode == .found { if path == "/api/get" { status = 200; body = Data(record.utf8) } else { body = Data("[\(record)]".utf8) } }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!,
                            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
}

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok   " : "FAIL ", what); if !ok { failures += 1 } }

let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("providertest-\(getpid())")
try? FileManager.default.removeItem(at: dir)
let config = URLSessionConfiguration.ephemeral
config.protocolClasses = [Mock.self]
func provider() -> LyricsProvider { LyricsProvider(client: LRCLIBClient(session: URLSession(configuration: config)), cacheDirectory: dir) }
func files() -> [URL] { (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] }
func json() -> [String: Any] { files().first.flatMap { try? JSONSerialization.jsonObject(with: Data(contentsOf: $0)) as? [String: Any] } ?? [:] }
func rewrite(_ change: (inout [String: Any]) -> Void) {
    var j = json(); change(&j)
    try! JSONSerialization.data(withJSONObject: j).write(to: files().first!)
}

let track = TrackInfo(id: "spotify:track:x", title: "Song", artist: "Artist", album: "Album", duration: 198)

// 1. Network failure: throws, nothing cached.
mode = .fail
do { _ = try await provider().lyrics(for: track); check(false, "failure throws") } catch { check(true, "failure throws (\(error))") }
check(files().isEmpty, "failure writes nothing to disk")

// 2. Miss: stored with misses = 1, version 4; second call within TTL makes no request.
mode = .empty
let miss = try await provider().lyrics(for: track)
check(miss.lines.isEmpty, "miss returns empty")
check(json()["misses"] as? Int == 1 && json()["lookupVersion"] as? Int == 4, "miss stored with misses=1, lookupVersion 4: \(json()["misses"] ?? "nil")")
requests = 0
_ = try await provider().lyrics(for: track)
check(requests == 0, "miss served from disk within TTL (requests \(requests))")

// 3. Miss older than 20 min: looked up again, misses -> 2. Then failure on retry: throws, miss record untouched.
rewrite { $0["fetched"] = (Date().timeIntervalSinceReferenceDate - 1_300) }
requests = 0
_ = try await provider().lyrics(for: track)
check(requests > 0 && json()["misses"] as? Int == 2, "expired miss retried, misses=2 (requests \(requests))")
rewrite { $0["fetched"] = (Date().timeIntervalSinceReferenceDate - 1_300) }
requests = 0
_ = try await provider().lyrics(for: track)
check(requests == 0, "second miss honours the 1 h backoff (requests \(requests))")
rewrite { $0["fetched"] = (Date().timeIntervalSinceReferenceDate - 4_000) }
mode = .fail
do { _ = try await provider().lyrics(for: track); check(false, "failure after miss throws") } catch { check(true, "failure after miss throws") }
check(json()["misses"] as? Int == 2, "failure does not touch the stored miss")

// 4. Stale-version miss (fresh timestamp): looked up again once.
rewrite { $0["lookupVersion"] = 3; $0["fetched"] = Date().timeIntervalSinceReferenceDate }
mode = .found
let found = try await provider().lyrics(for: track)
check(found.timing != .none && json()["lookupVersion"] as? Int == 4 && json()["misses"] == nil, "old-version miss retried and found")

// 5. Found + later failure: cached record served without network; stale-version record + failure keeps old lyrics.
mode = .fail
requests = 0
let again = try await provider().lyrics(for: track)
check(again.timing != .none && requests == 0, "found record served from disk")
rewrite { $0["lookupVersion"] = 3 }
let kept = try await provider().lyrics(for: track)
check(kept.timing != .none, "old-version record + network failure keeps old lyrics")
check(json()["lookupVersion"] as? Int == 3, "failure does not rewrite the record")

// 6. Old-version found record, new lookup finds nothing: old lyrics kept.
mode = .empty
let keptOnMiss = try await provider().lyrics(for: track)
check(keptOnMiss.timing != .none && json()["lookupVersion"] as? Int == 4, "old record kept when re-lookup misses")

try? FileManager.default.removeItem(at: dir)
print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
