// lyricprobe: runs LRCLIBClient.lookup over a corpus of Spotify-style track metadata and reports
// coverage, timing kind, match plausibility and cost. HTTP responses (200/404) are cached in
// tools/lyricprobe/cache so reruns do not touch LRCLIB. Real requests are spaced >= 0.5 s.
//
//   tools/lyricprobe.sh [filter]        PROBE_OFFLINE=1 to forbid network, PROBE_VERBOSE=1 for request log
import Foundation
import CryptoKit

// MARK: Corpus

enum Expect { case find, maybe, none }   // none: any result is a wrong match

struct Entry {
    var artist: String
    var title: String
    var album: String
    var trueDuration: Double     // best known recording length (used for the plausibility check)
    var expect: Expect = .find
    var exact = false            // duration is a real player reading: no jitter
    var reported: Double {
        if exact || trueDuration <= 0 { return trueDuration }
        // Deterministic jitter in -6...+3 s, like Spotify's reported lengths vs LRCLIB uploads.
        let h = title.unicodeScalars.reduce(UInt32(7)) { ($0 &* 31) &+ $1.value }
        return (trueDuration + Double(Int(h % 10) - 6) + Double(h % 7) / 10).rounded(toPlaces: 3)
    }
}

extension Double { func rounded(toPlaces p: Int) -> Double { let m = pow(10, Double(p)); return (self * m).rounded() / m } }

func E(_ artist: String, _ title: String, _ album: String, _ d: Double, _ expect: Expect = .find, exact: Bool = false) -> Entry {
    Entry(artist: artist, title: title, album: album, trueDuration: d, expect: expect, exact: exact)
}

let corpus: [Entry] = [
    // Misses reported from the user's cache / logs (real player durations).
    E("Travis Scott", "TELEKINESIS (feat. SZA & Future)", "UTOPIA", 348.838, exact: true),
    E("RMR", "DEALER (feat. Future & Lil Baby)", "DRUGS", 180.16, exact: true),
    E("Tory Lanez", "Someone Else - Lost Tapes 2015", "", 132.876, exact: true),
    E("The Vamps", "Middle of the Night", "Night & Day (Night Edition)", 171.314, exact: true),
    E("SHY", "Too Soon", "", 147.035, exact: true),
    E("rghvarchive", "CALL YOU UP", "", 78.095, .maybe, exact: true),
    E("Drake", "Crew Love", "Take Care (Deluxe)", 199.683, exact: true),
    E("Drake", "Don't Matter To Me (with Michael Jackson)", "Scorpion", 240.786, exact: true),
    E("Drake", "Flight's Booked", "Honestly, Nevermind", 228.24, exact: true),
    E("Drake", "Hours In Silence", "Her Loss", 394.153, exact: true),
    E("Drake", "Slap The City (feat. Qendresa)", "$ome $exy $ongs 4 U", 190.442, exact: true),
    E("Future", "WAIT FOR U (feat. Drake & Tems)", "I NEVER LIKED YOU", 166.616, exact: true),
    E("Post Malone", "Psycho (feat. Ty Dolla $ign)", "beerbongs & bentleys", 204.052, exact: true),
    E("G-Eazy", "Shoot Me Down (feat. Anthony Stewart)", "These Things Happen", 189.203, exact: true),
    E("Metro Boomin", "Self Love (Spider-Man: Across the Spider-Verse) (Metro Boomin & Coi Leray)",
      "METRO BOOMIN PRESENTS SPIDER-MAN: ACROSS THE SPIDER-VERSE (SOUNDTRACK FROM AND INSPIRED BY THE MOTION PICTURE)", 186.956, exact: true),
    E("Lil Yachty", "Oprah's Bank Account (Lil Yachty & DaBaby feat. Drake)", "Lil Boat 3", 202.35, exact: true),
    E("PARTYNEXTDOOR", "Die Trying", "", 189.421, exact: true),
    E("PARTYNEXTDOOR", "Somebody Loves Me", "", 159.098, exact: true),
    E("PARTYNEXTDOOR", "Something About You", "", 216.172, exact: true),
    E("Gunna", "on one tonight", "One of Wun", 87.474, exact: true),
    E("JPEGMAFIA", "either on or off the drugs", "I LAY DOWN MY LIFE FOR YOU", 138.083, exact: true),
    E("Lil Yachty", "A COLD SUNDAY", "A COLD SUNDAY", 103.963, exact: true),
    E("The Chainsmokers", "Roses", "Bouquet", 0, exact: true),
    E("blackt3n", "Sprite", "", 77.252, .maybe, exact: true),
    E("Hitsujibungaku", "more than words", "more than words", 285.887, exact: true),
    E("John Summit", "Where You Are", "Where You Are", 228.57, .maybe, exact: true),
    E("Frost Children", "Afterlife", "SPEED RUN", 166.66, .maybe, exact: true),
    E("ruaen66", "冬天", "", 151.638, .maybe, exact: true),
    E("Lost Kings", "Promises", "", 150.892, .maybe, exact: true),
    E("Madeon", "Fire Away (feat. Slayyyter) - Frost Children Remix", "", 193.514, .maybe, exact: true),

    // Popular hits across eras and genres (durations jittered -6..+3 s).
    E("The Weeknd", "Blinding Lights", "After Hours", 200.04),
    E("Ed Sheeran", "Shape of You", "÷ (Deluxe)", 233.71),
    E("Queen", "Bohemian Rhapsody - Remastered 2011", "A Night At The Opera (2011 Remaster)", 354.32),
    E("The Beatles", "Hey Jude - Remastered 2015", "1 (Remastered)", 425.65),
    E("Michael Jackson", "Billie Jean", "Thriller", 293.83),
    E("Nirvana", "Smells Like Teen Spirit", "Nevermind (Remastered)", 301.92),
    E("Adele", "Rolling in the Deep", "21", 228.09),
    E("Mark Ronson", "Uptown Funk (feat. Bruno Mars)", "Uptown Special", 269.67),
    E("Kendrick Lamar", "HUMBLE.", "DAMN.", 177.0),
    E("Travis Scott", "SICKO MODE", "ASTROWORLD", 312.82),
    E("Billie Eilish", "bad guy", "WHEN WE ALL FALL ASLEEP, WHERE DO WE GO?", 194.09),
    E("Dua Lipa", "Levitating (feat. DaBaby)", "Future Nostalgia", 203.06),
    E("Olivia Rodrigo", "drivers license", "SOUR", 242.01),
    E("Taylor Swift", "Anti-Hero", "Midnights", 200.69),
    E("Taylor Swift", "Shake It Off (Taylor's Version)", "1989 (Taylor's Version)", 219.2),
    E("Taylor Swift", "Love Story (Taylor's Version)", "Fearless (Taylor's Version)", 235.77),
    E("Taylor Swift", "All Too Well (10 Minute Version) (Taylor's Version) (From The Vault)", "Red (Taylor's Version)", 613.03),
    E("Harry Styles", "As It Was", "Harry's House", 167.3),
    E("Miley Cyrus", "Flowers", "Endless Summer Vacation", 200.45),
    E("Luis Fonsi", "Despacito", "VIDA", 229.36),
    E("Luis Fonsi", "Despacito - Remix", "Despacito Feat. Justin Bieber (Remix)", 228.83),
    E("PSY", "Gangnam Style (강남스타일)", "PSY 6 (Six Rules), Part 1", 219.49),
    E("BTS", "Dynamite", "Dynamite (DayTime Version)", 199.05),
    E("The Killers", "Mr. Brightside", "Hot Fuss", 222.07),
    E("Oasis", "Wonderwall - Remastered", "(What's The Story) Morning Glory? (Remastered)", 258.77),
    E("Eagles", "Hotel California - 2013 Remaster", "Hotel California (2013 Remaster)", 391.37),
    E("TOTO", "Africa", "Toto IV", 295.89),
    E("a-ha", "Take On Me", "Hunting High and Low", 225.28),
    E("Guns N' Roses", "Sweet Child O' Mine", "Appetite For Destruction", 356.07),
    E("Eminem", "Lose Yourself - From \"8 Mile\" Soundtrack", "8 Mile (Music From And Inspired By The Motion Picture)", 326.47),
    E("Lady Gaga & Bradley Cooper", "Shallow", "A Star Is Born Soundtrack", 215.73),
    E("Lil Nas X", "Old Town Road (feat. Billy Ray Cyrus) - Remix", "7 EP", 157.07),
    E("Post Malone", "Sunflower - Spider-Man: Into the Spider-Verse", "Hollywood's Bleeding", 157.56),
    E("Shawn Mendes & Camila Cabello", "Señorita", "Shawn Mendes (Deluxe)", 190.8),
    E("Édith Piaf", "La vie en rose", "La vie en rose", 187, .maybe),
    E("Doja Cat", "Kiss Me More (feat. SZA)", "Planet Her", 208.87),
    E("The Kid LAROI", "STAY (with Justin Bieber)", "F*CK LOVE 3: OVER YOU", 141.81),
    E("Drake", "One Dance", "Views", 173.99),
    E("Daft Punk", "Get Lucky (feat. Pharrell Williams and Nile Rodgers) - Radio Edit", "Get Lucky (Radio Edit)", 248.41),
    E("Avicii", "Wake Me Up", "True", 247.43),
    E("David Guetta", "Titanium (feat. Sia)", "Nothing but the Beat 2.0", 245.04),
    E("Major Lazer", "Lean On (feat. MØ & DJ Snake)", "Peace Is The Mission", 176.56),
    E("Glass Animals", "Heat Waves", "Dreamland", 238.81),
    E("Kate Bush", "Running Up That Hill (A Deal With God) - 2018 Remaster", "Hounds of Love (2018 Remaster)", 298.9),
    E("Radiohead", "Creep", "Pablo Honey", 238.64),
    E("Coldplay", "Viva La Vida", "Viva La Vida or Death and All His Friends", 242.37),
    E("Beyoncé", "Crazy In Love (feat. Jay-Z)", "Dangerously In Love", 236.13),
    E("Rihanna", "Umbrella", "Good Girl Gone Bad: Reloaded", 275.99),
    E("Bad Bunny", "DÁKITI", "EL ÚLTIMO TOUR DEL MUNDO", 205.09),
    E("Bad Bunny", "Tití Me Preguntó", "Un Verano Sin Ti", 243.72),
    E("Nena", "99 Luftballons", "99 Luftballons", 232, .maybe),
    E("YOASOBI", "夜に駆ける", "THE BOOK", 261.0),
    E("Kenshi Yonezu", "Lemon", "STRAY SHEEP", 255.6),
    E("Frank Ocean", "Pink + White", "Blonde", 184.52),
    E("Simon & Garfunkel", "The Sound of Silence", "Sounds of Silence", 187.0),
    E("Earth, Wind & Fire", "September", "The Best Of Earth, Wind & Fire Vol. 1", 215.09),
    E("Tyler, The Creator", "EARFQUAKE", "IGOR", 190.07),
    E("Mumford & Sons", "Little Lion Man", "Sigh No More", 245.0),
    E("Florence + The Machine", "Dog Days Are Over", "Lungs", 252.8),
    E("Calvin Harris & Dua Lipa", "One Kiss (with Dua Lipa)", "One Kiss", 214.85),
    E("Daryl Hall & John Oates", "You Make My Dreams (Come True)", "Voices", 190.69),
    E("Queen", "Bohemian Rhapsody - Live Aid", "Bohemian Rhapsody (The Original Soundtrack)", 148.0, .maybe),
    E("Eagles", "Hotel California - Live On MTV, 1994", "Hell Freezes Over", 431.0, .maybe),
    E("SZA", "Kill Bill - Sped Up", "Kill Bill (Sped Up)", 134.0, .maybe),
    E("ROSALÍA", "DESPECHÁ", "MOTOMAMI +", 156.7),
    E("Eslabon Armado, Peso Pluma", "Ella Baila Sola", "DESVELADO", 165.4),
    E("Måneskin", "ZITTI E BUONI", "Teatro d'ira - Vol. I", 194.5),
    E("Stromae", "Alors on danse - Radio Edit", "Cheese", 206.4),
    E("Fleetwood Mac", "Dreams - 2004 Remaster", "Rumours", 257.8),
    E("Led Zeppelin", "Stairway to Heaven - Remaster", "Led Zeppelin IV (Remaster)", 482.83),
    E("David Bowie", "\"Heroes\" - 2017 Remaster", "\"Heroes\" (2017 Remaster)", 371.0),
    E("Whitney Houston", "I Wanna Dance with Somebody (Who Loves Me)", "Whitney", 291.0),
    E("Elvis Presley", "Can't Help Falling in Love", "Blue Hawaii", 182.0),
    E("A$AP Rocky", "F**kin' Problems (feat. Drake, 2 Chainz & Kendrick Lamar)", "LONG.LIVE.A$AP (Deluxe Version)", 233.79),
    E("P!nk", "Just Give Me a Reason (feat. Nate Ruess)", "The Truth About Love", 242.7),
    E("Kesha", "TiK ToK", "Animal", 199.69),
    E("Tiësto", "The Business", "The Business", 164.0),
    E("21 Savage", "a lot", "i am > i was", 288.62),
    E("Lil Baby", "Drip Too Hard (Lil Baby & Gunna)", "Drip Harder", 145.52),
    E("Future", "Mask Off", "FUTURE", 204.6),
    E("Kendrick Lamar", "Not Like Us", "Not Like Us", 274.19),
    E("Playboi Carti", "Magnolia", "Playboi Carti", 181.81),
    E("Metro Boomin", "Creepin' (with The Weeknd & 21 Savage)", "HEROES & VILLAINS", 221.69),

    // More hits, multi-artist credits and versions.
    E("Lewis Capaldi", "Someone You Loved", "Divinely Uninspired To A Hellish Extent", 182.16),
    E("Hozier", "Take Me To Church", "Hozier", 241.69),
    E("Arctic Monkeys", "505", "Favourite Worst Nightmare", 253.59),
    E("Arctic Monkeys", "Do I Wanna Know?", "AM", 272.39),
    E("Linkin Park", "In the End", "Hybrid Theory (Bonus Edition)", 216.88),
    E("Gorillaz", "Feel Good Inc.", "Demon Days", 222.64),
    E("Tame Impala", "The Less I Know The Better", "Currents", 216.32),
    E("Kanye West", "Runaway", "My Beautiful Dark Twisted Fantasy", 547.73),
    E("Green Day", "Basket Case", "Dookie", 181.53),
    E("Rammstein", "Du hast", "Sehnsucht", 234.57),
    E("NewJeans", "Super Shy", "NewJeans 'Super Shy'", 154.0),
    E("KAROL G, Shakira", "TQG", "MAÑANA SERÁ BONITO", 197.93),
    E("Benson Boone", "Beautiful Things", "Fireworks & Rollerblades", 180.03),
    E("Sabrina Carpenter", "Espresso", "Short n' Sweet", 175.46),
    E("Chappell Roan", "Good Luck, Babe!", "Good Luck, Babe!", 218.42),
    E("Lady Gaga, Bruno Mars", "Die With A Smile", "Die With A Smile", 251.67),
    E("Kendrick Lamar, Jay Rock", "Money Trees", "good kid, m.A.A.d city", 386.6),
    E("Mac Miller", "Self Care", "Swimming", 345.13),
    E("Nirvana", "The Man Who Sold The World", "MTV Unplugged In New York", 260.8, .maybe),
    E("The xx", "Intro", "xx", 127.94, .maybe),

    // Must not match: wrong artist for a famous title, or a different song by the right artist.
    E("Drake", "Blinding Lights", "", 200.04, .none),
    E("Nobody Real Band", "Shape of You", "", 233.71, .none),
    E("Ed Sheeran", "Hey Jude", "", 425.65, .none),
    E("Adele", "Bohemian Rhapsody", "", 354.32, .none),
    E("Taylor Swift", "Hotel California", "", 391.37, .none),
    // Paul Simon recorded it solo too (The Paul Simon Song Book), so a match is legitimate.
    E("Paul Simon", "The Sound of Silence", "", 187.0, .maybe),
]

// MARK: HTTP cache + throttle

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
let cacheDir: URL = {
    if let dir = ProcessInfo.processInfo.environment["PROBE_CACHE"] { return URL(fileURLWithPath: dir) }
    return URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("tools/lyricprobe/cache")
}()
try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
let offline = ProcessInfo.processInfo.environment["PROBE_OFFLINE"] == "1"
let verbose = ProcessInfo.processInfo.environment["PROBE_VERBOSE"] == "1"

struct CachedResponse: Codable { var status: Int; var body: Data; var latency: Double; var url: String }

final class Stats: @unchecked Sendable {
    static let shared = Stats()
    private let lock = NSLock()
    private(set) var requests = 0, network = 0
    private(set) var latency = 0.0
    var paths: [String] = []
    func reset() { lock.lock(); requests = 0; network = 0; latency = 0; paths = []; lock.unlock() }
    func add(latency l: Double, network n: Bool, path: String) {
        lock.lock(); requests += 1; network += n ? 1 : 0; latency += max(l, 0.25); paths.append(path); lock.unlock()
    }
}

final class Net: @unchecked Sendable {
    static let shared = Net()
    let queue = DispatchQueue(label: "probe.net")
    var last = Date.distantPast
    let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpAdditionalHeaders = ["User-Agent": "LyricScreen/1.0 (https://github.com/johansimn)"]
        c.timeoutIntervalForRequest = 20
        return URLSession(configuration: c)
    }()

    /// Blocking fetch on the serial queue, >= 0.5 s apart, honouring 429 Retry-After.
    func fetch(_ url: URL) -> Result<(CachedResponse, [String: String]), Error> {
        queue.sync {
            for _ in 0..<4 {
                let wait = 0.5 - Date().timeIntervalSince(last)
                if wait > 0 { Thread.sleep(forTimeInterval: wait) }
                last = Date()
                let sem = DispatchSemaphore(value: 0)
                var out: (Data?, URLResponse?, Error?)
                let start = Date()
                session.dataTask(with: url) { d, r, e in out = (d, r, e); sem.signal() }.resume()
                sem.wait()
                let latency = Date().timeIntervalSince(start)
                if let e = out.2 { return .failure(e) }
                guard let http = out.1 as? HTTPURLResponse else { return .failure(URLError(.badServerResponse)) }
                if http.statusCode == 429 || http.statusCode == 503 {
                    let after = Double(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 10
                    FileHandle.standardError.write("  [429/503] waiting \(after)s\n".data(using: .utf8)!)
                    Thread.sleep(forTimeInterval: max(after, 2))
                    continue
                }
                var headers: [String: String] = [:]
                for (k, v) in http.allHeaderFields { headers["\(k)"] = "\(v)" }
                return .success((CachedResponse(status: http.statusCode, body: out.0 ?? Data(), latency: latency, url: url.absoluteString), headers))
            }
            return .failure(URLError(.resourceUnavailable))
        }
    }
}

func cacheFile(_ url: URL) -> URL {
    let h = SHA256.hash(data: Data(url.absoluteString.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    return cacheDir.appendingPathComponent(h + ".json")
}

final class ProbeProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "lrclib.net" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let file = cacheFile(url)
        let path = url.path + (url.query.map { "?" + ($0.removingPercentEncoding ?? $0) } ?? "")
        // Fault injection: PROBE_FAIL=<substring of the path> answers 500 (or a dropped connection).
        if let fail = ProcessInfo.processInfo.environment["PROBE_FAIL"], !fail.isEmpty, path.contains(fail) {
            Stats.shared.add(latency: 0, network: false, path: "FAIL " + path)
            client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
            return
        }
        if let data = try? Data(contentsOf: file), let cached = try? JSONDecoder().decode(CachedResponse.self, from: data) {
            Stats.shared.add(latency: cached.latency, network: false, path: path)
            if verbose { print("    cache \(cached.status) \(path)") }
            deliver(cached)
            return
        }
        if offline {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        DispatchQueue.global().async { [self] in
            switch Net.shared.fetch(url) {
            case .failure(let error):
                client?.urlProtocol(self, didFailWithError: error)
            case .success(let (response, _)):
                if response.status == 200 || response.status == 404,
                   let data = try? JSONEncoder().encode(response) { try? data.write(to: file, options: .atomic) }
                Stats.shared.add(latency: response.latency, network: true, path: path)
                if verbose { print("    net   \(response.status) \(path) \(String(format: "%.2f", response.latency))s") }
                deliver(response)
            }
        }
    }

    private func deliver(_ r: CachedResponse) {
        let http = HTTPURLResponse(url: request.url!, statusCode: r.status, httpVersion: "HTTP/1.1",
                                   headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: r.body)
        client?.urlProtocolDidFinishLoading(self)
    }
}

// MARK: Plausibility check (independent of the client's matcher)

func fold(_ s: String) -> String {
    s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
}
func alnum(_ s: String) -> String { String(fold(s).filter { $0.isLetter || $0.isNumber }) }
func coreTitle(_ s: String) -> String {
    var t = s.replacingOccurrences(of: #"\s+-\s+.*$"#, with: "", options: .regularExpression)
    t = t.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
    let core = alnum(t)
    return core.isEmpty ? alnum(s) : core
}
func artistParts(_ s: String) -> [String] {
    s.components(separatedBy: CharacterSet(charactersIn: ",&/;+"))
        .flatMap { $0.components(separatedBy: " feat. ") }.flatMap { $0.components(separatedBy: " x ") }
        .map(alnum).filter { !$0.isEmpty } + [alnum(s)]
}
let versionMarkers = ["live", "sped up", "slowed", "acoustic", "remix", "instrumental", "demo", "radio edit", "extended"]
func markers(_ s: String) -> Set<String> {
    let f = fold(s)
    return Set(versionMarkers.filter { f.contains($0) })
}

/// The parenthesised / " - " parts of an album name, where version notes live.
func albumNotes(_ album: String) -> String {
    let re = try! NSRegularExpression(pattern: #"[\(\[][^\)\]]*[\)\]]|\s-\s.*$"#)
    return re.matches(in: album, range: NSRange(album.startIndex..., in: album))
        .compactMap { Range($0.range, in: album).map { String(album[$0]) } }.joined(separator: " ")
}

enum Verdict: String { case ok = "ok", trim = "trim", wrongTitle = "WRONG-TITLE", wrongArtist = "WRONG-ARTIST", wrongDuration = "WRONG-DUR", falseMatch = "FALSE-MATCH", version = "VERSION?" }

func judge(_ e: Entry, _ r: LRCLIBClient.Record) -> Verdict {
    // "Artist - Title" uploads (video rips) carry the credit in the title.
    var recordTitle = r.trackName
    if let dash = recordTitle.range(of: " - "), !Set(artistParts(String(recordTitle[..<dash.lowerBound]))).isDisjoint(with: artistParts(e.artist)) {
        recordTitle = String(recordTitle[dash.upperBound...])
    }
    let a = coreTitle(e.title), b = coreTitle(recordTitle)
    let titleOK = a == b || (min(a.count, b.count) >= 4 && (a.contains(b) || b.contains(a)))
    if !titleOK { return .wrongTitle }
    let qa = Set(artistParts(e.artist)), ra = Set(artistParts(r.artistName))
    let artistOK = !qa.isDisjoint(with: ra) || ra.contains { x in qa.contains { y in x.count >= 3 && y.count >= 3 && (x.contains(y) || y.contains(x)) } }
    if !artistOK { return .wrongArtist }
    if r.timing > 0, let d = r.duration, e.trueDuration > 0 {
        let signed = d - e.trueDuration, gap = abs(signed)
        if gap > max(10, e.trueDuration * 0.06) {
            // A recording longer than a known player reading: Spotify reported trimmed playback.
            // Timestamps from the start still line up; flagged separately, not counted as wrong.
            if e.exact, signed > 0, signed <= e.trueDuration * 0.30 { return .trim }
            return .wrongDuration
        }
    }
    let qm = markers(e.title).subtracting(["radio edit"]), rm = markers(r.trackName + " " + albumNotes(r.albumName ?? "")).subtracting(["radio edit"])
    if r.timing > 0, qm != rm, !(qm.isEmpty && rm == ["remix"] && false) { return .version }
    return .ok
}

// MARK: Run

let filter = CommandLine.arguments.dropFirst().first.map(fold)
let config = URLSessionConfiguration.ephemeral
config.protocolClasses = [ProbeProtocol.self]
config.timeoutIntervalForRequest = 60
config.timeoutIntervalForResource = 120
let client = LRCLIBClient(session: URLSession(configuration: config))

var found = 0, timingCount = [0, 0, 0], wrong = 0, misses: [String] = [], errors = 0
var expectedFind = 0, expectedFound = 0, totalRequests = 0, totalEst = 0.0, totalNet = 0, n = 0
var correctMisses = 0
var wrongList: [String] = [], trims: [String] = []
let selected = corpus.filter { filter == nil || fold("\($0.artist) \($0.title)").contains(filter!) }
for (i, e) in selected.enumerated() {
    Stats.shared.reset()
    let start = Date()
    var line = String(format: "%3d %-58@ ", i + 1, String("\(e.artist) - \(e.title)".prefix(58)) as NSString)
    line += String(format: "%6.1f ", e.reported)
    n += 1
    if e.expect == .find { expectedFind += 1 }
    do {
        let r = try await client.lookup(artist: e.artist, title: e.title, album: e.album, duration: e.reported)
        if e.expect == .none, r == nil { correctMisses += 1 }
        if let r, r.hasText || r.instrumental {
            found += 1
            if e.expect == .find { expectedFound += 1 }
            timingCount[r.timing] += 1
            let judged = judge(e, r)
            let v = e.expect == .none ? Verdict.falseMatch : judged
            if v == .trim { trims.append("\(e.artist) - \(e.title) -> #\(r.id) \(r.trackName) (\(r.duration ?? 0) s vs player \(e.reported))") }
            if v != .ok && v != .trim { wrong += 1; wrongList.append("\(e.artist) - \(e.title) -> \(r.trackName) / \(r.artistName) [\(v.rawValue)]") }
            let kind = r.instrumental ? "instr" : ["plain", "line ", "WORD "][r.timing]
            let gap = r.duration.map { String(format: "%+.1f", $0 - e.reported) } ?? "?"
            line += "\(kind) \(v.rawValue.padding(toLength: 12, withPad: " ", startingAt: 0)) #\(r.id) \(r.trackName) | \(r.artistName) | \(r.albumName ?? "-") | gap \(gap)"
            if r.explicitSupplement != nil { line += " +supp" }
        } else {
            misses.append("\(e.artist) - \(e.title)")
            line += "MISS  " + (e.expect == .maybe ? "(maybe)" : "")
        }
    } catch {
        errors += 1
        line += "ERROR \(error.localizedDescription)"
    }
    let s = Stats.shared
    totalRequests += s.requests; totalEst += s.latency; totalNet += s.network
    line += String(format: "  [req %d, est %.2fs, wall %.2fs]", s.requests, s.latency, Date().timeIntervalSince(start))
    print(line)
    if verbose { for p in s.paths { print("      \(p)") } }
}

print("\n==== SUMMARY ====")
print("lookups: \(n)  found: \(found) (\(String(format: "%.1f", 100 * Double(found) / Double(max(n, 1))))%)  expected-find found: \(expectedFound)/\(expectedFind)  errors: \(errors)")
print("must-not-match probes correctly missed: \(correctMisses)/\(selected.filter { $0.expect == .none }.count)")
print("timing: word \(timingCount[2])  line \(timingCount[1])  plain \(timingCount[0])")
print("flagged (possible wrong match / version): \(wrong)")
for w in wrongList { print("   ! \(w)") }
print("trimmed playback matched to the full recording (timestamps used): \(trims.count)")
for t in trims { print("   ~ \(t)") }
print("misses (\(misses.count)):")
for m in misses { print("   - \(m)") }
print(String(format: "requests/lookup: %.2f  est time/lookup: %.2fs  network requests this run: %d", Double(totalRequests) / Double(max(n, 1)), totalEst / Double(max(n, 1)), totalNet))
