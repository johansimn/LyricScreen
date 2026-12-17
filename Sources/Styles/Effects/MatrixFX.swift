import SwiftUI

// MARK: - Dot Matrix

/// A physical split-flap departures board set at Tokyo Narita International Airport (NRT). A black
/// anodised chassis with a smoked-glass window holds a lattice of card flaps, each with a hinge seam,
/// pins and a real front/back face. Lyrics are set in a hand-built 5x7 pixel face (descenders,
/// accents; anything it lacks falls back to a sampled glyph), while the airport header and the
/// rotating NRT departures board use a compact 3x5 pixel face with real airlines, destinations,
/// flight numbers, gates, local clock and live ON TIME / BOARDING / GATE CLOSED / DEPARTED /
/// DELAYED / CANCELLED statuses.
///
/// Motion: every letter turns card by card in step with the voice, with a damped overshoot and a
/// tiny mechanical jitter; old lines fold away as the next line flips in. Lit cards have a warm
/// overdriven centre, close halo and wide bloom on the glass. A new line is refreshed by a column
/// scan ending exactly on its first word.
enum MatrixFX {
    static let options = EffectBuilder.Options(baseSize: 64, wrap: 0.84, lineSpacing: 1.22, dotPitch: 0.112, board: false)

    static func spans(_ d: EffectLayoutDraft) -> [EffectSpan] {
        var out: [EffectSpan] = []
        for (i, l) in d.lines.enumerated() {
            let D = Scan.duration(d.lines, i)
            out.append(EffectSpan(from: l.start - D - 0.03, to: l.start + 0.06, fps: 120))
            for w in l.words { out.append(EffectSpan(from: w.start - 0.02, to: max(w.end, w.start + 0.1) + 0.8, fps: 120)) }
            if Scan.clears(d.lines, i) { out.append(EffectSpan(from: l.end - 0.03, to: l.end + Scan.out + 0.06, fps: 120)) }
        }
        return out
    }

    static func draw(_ p: EffectLayout, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        guard let cached = MainActor.assumeIsolated({ MatrixPlateCache.shared.entry(p, env) }) else { return }
        let b = cached.board
        let pal = cached.palette
        ctx.draw(Image(decorative: cached.background, scale: 2), in: cached.rect)
        b.drawDepartures(&ctx, pal, t: t)

        // Every cell is a physical split-flap. Claims are built oldest-to-newest so a new line
        // takes over a cell from the old one; the old face stays visible until its flap turns.
        let claims = b.claims(p, t: t)
        let flipDuration = env.reduceMotion ? 0.10 : 0.18
        var lit = Path()
        var hot = Path()
        var flips: [FlipCell] = []
        for row in 0..<b.rows {
            for col in 0..<b.cols {
                guard let claim = claims[row * b.cols + col] else { continue }
                let now = t >= claim.on && t < claim.off
                let before = (t - flipDuration) >= claim.on && (t - flipDuration) < claim.off
                let change = now ? claim.on : claim.off
                let age = t - change
                let flipping = age >= 0 && age < flipDuration && now != before
                if !now && !flipping { continue }
                let rect = b.flapRect(col: col, row: row)
                if flipping {
                    let progress = clamp01(age / flipDuration)
                    let angle = Double.pi * Ease.outBack(progress)
                    let jitter = (hash3(col, row, Int(t * 60), p.seed).0 - 0.5) * b.pitch * 0.035
                    flips.append(FlipCell(rect: rect, angle: angle, oldLit: before, newLit: now, jitter: jitter))
                } else if now {
                    lit.addRoundedRect(in: rect, cornerSize: CGSize(width: b.pitch * 0.18, height: b.pitch * 0.18))
                    let inset = b.pitch * 0.20
                    hot.addRoundedRect(in: rect.insetBy(dx: inset, dy: inset * 1.25),
                                       cornerSize: CGSize(width: b.pitch * 0.10, height: b.pitch * 0.10))
                }
            }
        }
        b.drawFlaps(&ctx, pal, lit: lit, hot: hot, flips: flips, t: t)
        b.drawGlass(&ctx, pal)
    }
}

// MARK: - Static board cache

/// The chassis and unlit flap grid do not change over a song. Rendering them once into a
/// 2x-resolution plate keeps every 120 fps frame to the moving flaps, light and glass.
@MainActor
private final class MatrixPlateCache {
    static let shared = MatrixPlateCache()

    private struct Key: Hashable {
        let env: StyleEnvironment
        let seed: UInt64
        let fontSize: Double
        let unit: Double
        let textHash: UInt64
    }

    struct Entry {
        let board: Board
        let palette: Palette
        let background: CGImage
        let rect: CGRect
    }

    private var entries: [Key: Entry] = [:]
    private var order: [Key] = []

    func entry(_ p: EffectLayout, _ env: StyleEnvironment) -> Entry? {
        var textHash: UInt64 = 0xcbf29ce484222325
        for line in p.lines {
            for word in line.words { textHash = (textHash ^ stableHash(word.text)) &* 0x100000001b3 }
        }
        let key = Key(env: env, seed: p.seed, fontSize: p.fontSize, unit: p.unit, textHash: textHash)
        if let hit = entries[key] { return hit }
        guard let board = Board.make(p, env) else { return nil }
        let palette = Palette(env)
        let pad = max(36, 86 * p.unit)
        let rect = board.frame.insetBy(dx: -pad, dy: -pad)
        let content = Canvas { ctx, _ in
            ctx.translateBy(x: -rect.minX, y: -rect.minY)
            board.drawChassis(&ctx, palette, unit: p.unit, p: p)
            board.drawFlapGrid(&ctx, palette)
        }
        .frame(width: rect.width, height: rect.height)
        let renderer = ImageRenderer(content: content)
        renderer.proposedSize = .init(width: rect.width, height: rect.height)
        renderer.scale = 2
        guard let raw = renderer.cgImage else { return nil }
        // Materialise the nested plate into a plain bitmap before it is drawn in the live pass.
        // This keeps the first frame identical to every cached frame (and avoids transient
        // interpolation differences from a lazily resolved nested ImageRenderer surface).
        let image: CGImage
        if let bitmap = CGContext(data: nil, width: raw.width, height: raw.height, bitsPerComponent: 8,
                                  bytesPerRow: raw.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            bitmap.draw(raw, in: CGRect(x: 0, y: 0, width: raw.width, height: raw.height))
            image = bitmap.makeImage() ?? raw
        } else {
            image = raw
        }
        let made = Entry(board: board, palette: palette, background: image, rect: rect)
        entries[key] = made
        order.append(key)
        if order.count > 3 { entries[order.removeFirst()] = nil }
        return made
    }
}

// MARK: - Line refresh

private enum Scan {
    static let out = 0.3
    /// The refresh scan of line i: 0.3 s, shortened so it never starts before the previous line's
    /// last word has been sung (it always ends exactly on the line's start).
    static func duration(_ lines: [ELine], _ i: Int) -> Double {
        guard i > 0, let last = lines[i - 1].words.last else { return 0.3 }
        return min(0.3, max(0.06, (lines[i].start - last.start) * 0.5))
    }
    /// A line followed by a long instrumental gap is scanned off at its end (otherwise the next
    /// line's refresh replaces it).
    static func clears(_ lines: [ELine], _ i: Int) -> Bool {
        i + 1 >= lines.count || lines[i].end < lines[i + 1].start - 1e-6
    }
}

// MARK: - Colour

private struct Palette {
    let led: RGBA        // the lit flap face
    let hot: RGBA        // the over-driven centre of a lit flap
    let off: RGBA        // an unlit flap face
    let back: RGBA       // the back of a flap, seen mid-turn
    let edge: RGBA       // the flap's cut edge and hinge shadow
    let frameTop: RGBA, frameBottom: RGBA
    let glass: RGBA
    let screw: RGBA

    init(_ env: StyleEnvironment) {
        let c = env.colors.highlight
        let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b)
        let s = mx > 0 ? (mx - mn) / mx : 0
        var led: RGBA
        if s < 0.16 {
            led = RGBA(1, 0.93, 0.80)                                   // warm white lamps
        } else {
            led = c.saturated(0.55, value: 1)
            let sat = max(led.r, led.g, led.b) - min(led.r, led.g, led.b)
            if sat > 0.92 { led = led.mix(RGBA(1, 1, 1), (sat - 0.92) * 0.6) }   // never neon-pure
        }
        // Dark hues (deep blue, red) still have to read on a black panel.
        let lum = led.luminance
        if lum < 0.42 { led = led.mix(RGBA(1, 1, 1), (0.42 - lum) / (1 - lum)) }
        led.a = 1
        self.led = led
        let tint = RGBA(env.colors.text.r, env.colors.text.g, env.colors.text.b, 1)
        hot = led.mix(tint.mix(RGBA(1, 1, 1), 0.5), 0.62)
        off = RGBA(0.062, 0.061, 0.066).mix(led, 0.035)
        back = RGBA(0.018, 0.018, 0.021).mix(led, 0.018)
        edge = RGBA(0.012, 0.012, 0.014)
        let ambient = env.albumBackground?.light ?? RGBA(0.5, 0.5, 0.52)
        frameTop = RGBA(0.165, 0.165, 0.172).mix(ambient, 0.08)
        frameBottom = RGBA(0.052, 0.052, 0.056).mix(env.albumBackground?.shadow ?? RGBA(0, 0, 0), 0.10)
        glass = RGBA(0.62, 0.68, 0.78).mix(ambient, 0.16)
        screw = RGBA(0.30, 0.30, 0.32).mix(ambient, 0.10)
    }
}

/// One cell's current claim: when it turns on, when it turns off, and which line owns it.
private struct BoardClaim {
    let on: Double
    let off: Double
    let line: Int
}

/// A flap caught mid-turn. `angle` runs 0...pi: old face at 0, new face at pi.
private struct FlipCell {
    let rect: CGRect
    let angle: Double
    let oldLit: Bool
    let newLit: Bool
    let jitter: Double
}

// MARK: - Tokyo Narita (NRT) departures

private struct NRTFlight {
    let code: String
    let city: String
    let short: String
    let iata: String
    let minute: Int
    let gate: String
    let delay: Int
    let cancelled: Bool
}

private enum NRTStatusKind {
    case onTime, boarding, gateClosed, departed, delayed, cancelled
}

private struct NRTDeparture {
    let flight: NRTFlight
    let effective: Int
    let time: String
    let status: String
    let shortStatus: String
    let kind: NRTStatusKind
}

/// A daily departures board for Tokyo Narita (NRT). Times advance with the song clock from 09:41
/// local; recently departed rows drop off, upcoming flights rotate in, and gates close, board and
/// depart at believable times. Delayed and cancelled flights keep their status until they clear.
private enum NRTSchedule {
    static let baseMinute = 9 * 60 + 41

    private static func f(_ code: String, _ city: String, _ short: String, _ iata: String,
                          _ time: String, _ gate: String, delay: Int = 0, cancelled: Bool = false) -> NRTFlight {
        let p = time.split(separator: ":").map { Int($0) ?? 0 }
        let m = (p.first ?? 0) * 60 + (p.count > 1 ? p[1] : 0)
        return NRTFlight(code: code, city: city, short: short, iata: iata, minute: m,
                         gate: gate, delay: delay, cancelled: cancelled)
    }

    static let flights: [NRTFlight] = [
        f("JL 25", "HONG KONG", "HONG KONG", "HKG", "09:25", "94"),
        f("NH 871", "MANILA", "MANILA", "MNL", "09:38", "54"),
        f("KE 704", "SEOUL INCHEON", "SEOUL", "ICN", "09:45", "72"),
        f("OZ 102", "SEOUL INCHEON", "SEOUL", "ICN", "09:50", "81"),
        f("SQ 11", "SINGAPORE", "SINGAPORE", "SIN", "10:00", "42"),
        f("CX 501", "HONG KONG", "HONG KONG", "HKG", "10:05", "63"),
        f("TG 677", "BANGKOK", "BANGKOK", "BKK", "10:15", "91"),
        f("CI 101", "TAIPEI", "TAIPEI", "TPE", "10:20", "27"),
        f("MU 272", "SHANGHAI PUDONG", "SHANGHAI", "PVG", "10:30", "33"),
        f("PR 431", "MANILA", "MANILA", "MNL", "10:35", "64", cancelled: true),
        f("JL 43", "LONDON HEATHROW", "LONDON", "LHR", "10:45", "84", delay: 25),
        f("NH 203", "FRANKFURT", "FRANKFURT", "FRA", "10:55", "76"),
        f("AF 275", "PARIS CDG", "PARIS", "CDG", "11:05", "71"),
        f("BA 6", "LONDON HEATHROW", "LONDON", "LHR", "11:15", "74"),
        f("LH 716", "FRANKFURT", "FRANKFURT", "FRA", "11:25", "77"),
        f("LX 161", "ZURICH", "ZURICH", "ZRH", "11:35", "83"),
        f("UA 78", "NEW YORK JFK", "NEW YORK", "JFK", "11:45", "113"),
        f("DL 120", "LOS ANGELES", "LOS ANGELES", "LAX", "12:00", "112"),
        f("AC 4", "VANCOUVER", "VANCOUVER", "YVR", "12:15", "93"),
        f("HA 457", "HONOLULU", "HONOLULU", "HNL", "12:30", "96"),
        f("EK 319", "DUBAI", "DUBAI", "DXB", "12:45", "62"),
        f("QR 807", "DOHA", "DOHA", "DOH", "13:00", "66"),
        f("TK 53", "ISTANBUL", "ISTANBUL", "IST", "13:15", "68"),
        f("AY 74", "HELSINKI", "HELSINKI", "HEL", "13:30", "82"),
        f("QF 26", "SYDNEY", "SYDNEY", "SYD", "13:45", "71"),
        f("NZ 90", "AUCKLAND", "AUCKLAND", "AKL", "14:00", "77"),
        f("AI 307", "DELHI", "DELHI", "DEL", "14:15", "53"),
        f("KL 862", "AMSTERDAM", "AMSTERDAM", "AMS", "14:30", "65"),
        f("AZ 785", "ROME FIUMICINO", "ROME", "FCO", "14:45", "67"),
        f("NH 106", "LOS ANGELES", "LOS ANGELES", "LAX", "15:05", "111"),
        f("UA 32", "SAN FRANCISCO", "SAN FRANCISCO", "SFO", "16:30", "31"),
        f("DL 166", "SEATTLE", "SEATTLE", "SEA", "16:55", "32"),
        f("JL 62", "LOS ANGELES", "LOS ANGELES", "LAX", "17:05", "112"),
        f("NH 10", "LOS ANGELES", "LOS ANGELES", "LAX", "17:20", "113"),
        f("AA 176", "DALLAS FORT WORTH", "DALLAS", "DFW", "17:30", "35"),
        f("TG 641", "BANGKOK", "BANGKOK", "BKK", "17:45", "92"),
        f("CX 505", "HONG KONG", "HONG KONG", "HKG", "18:05", "64"),
        f("KE 706", "SEOUL INCHEON", "SEOUL", "ICN", "18:20", "73"),
        f("SQ 12", "SINGAPORE", "SINGAPORE", "SIN", "18:30", "43"),
        f("OZ 104", "SEOUL INCHEON", "SEOUL", "ICN", "18:50", "82"),
        f("LH 714", "MUNICH", "MUNICH", "MUC", "20:40", "78"),
        f("AF 293", "PARIS CDG", "PARIS", "CDG", "20:55", "72"),
        f("EK 317", "DUBAI", "DUBAI", "DXB", "21:00", "63"),
        f("QR 809", "DOHA", "DOHA", "DOH", "21:30", "67"),
        f("TK 51", "ISTANBUL", "ISTANBUL", "IST", "21:45", "69"),
    ]

    static let sortedFlights = flights.sorted {
        let a = $0.minute + $0.delay, b = $1.minute + $1.delay
        return a == b ? $0.code < $1.code : a < b
    }

    static func clock(_ minutes: Double) -> String {
        let total = Int(floor(minutes))
        let m = ((total % 1440) + 1440) % 1440
        return timeString(m)
    }

    static func timeString(_ minute: Int) -> String {
        let m = ((minute % 1440) + 1440) % 1440
        let h = m / 60, mm = m % 60
        let digits = Array("0123456789")
        return "\(digits[h / 10])\(digits[h % 10]):\(digits[mm / 10])\(digits[mm % 10])"
    }

    static func nowMinutes(_ t: Double) -> Double { Double(baseMinute) + max(0, t) / 60 }

    static func departure(_ f: NRTFlight, now: Double) -> NRTDeparture {
        let eff = f.minute + f.delay
        let time = timeString(f.cancelled ? f.minute : eff)
        if f.cancelled {
            return NRTDeparture(flight: f, effective: eff, time: time, status: "CANCELLED",
                                shortStatus: "CANCELLED", kind: .cancelled)
        }
        let delta = Double(eff) - now
        if f.delay > 0 && delta > 12 {
            return NRTDeparture(flight: f, effective: eff, time: time, status: "DELAYED",
                                shortStatus: "DELAYED", kind: .delayed)
        }
        if delta > 12 {
            return NRTDeparture(flight: f, effective: eff, time: time, status: "ON TIME",
                                shortStatus: "ON TIME", kind: .onTime)
        }
        if delta > 5 {
            return NRTDeparture(flight: f, effective: eff, time: time, status: "BOARDING",
                                shortStatus: "BOARDING", kind: .boarding)
        }
        if delta > 0 {
            return NRTDeparture(flight: f, effective: eff, time: time, status: "GATE CLOSED",
                                shortStatus: "CLOSED", kind: .gateClosed)
        }
        return NRTDeparture(flight: f, effective: eff, time: time, status: "DEPARTED",
                            shortStatus: "DEPARTED", kind: .departed)
    }

    static func departures(at t: Double) -> (clock: String, rows: [NRTDeparture]) {
        let now = nowMinutes(t)
        let sorted = sortedFlights
        var rows = sorted.filter { Double($0.minute + $0.delay) >= now - 8 }
            .map { departure($0, now: now) }
        if rows.isEmpty {
            rows = sorted.suffix(4).map { f in
                let eff = f.minute + f.delay
                return NRTDeparture(flight: f, effective: eff, time: timeString(eff), status: "DEPARTED",
                                    shortStatus: "DEPARTED", kind: .departed)
            }
        }
        return (clock(now), rows)
    }

    static func colors(_ kind: NRTStatusKind, pal: Palette) -> (ink: RGBA, hot: RGBA) {
        let amber = RGBA(1.0, 0.62, 0.25)
        let red = RGBA(1.0, 0.28, 0.24)
        switch kind {
        case .onTime:
            return (pal.led.alpha(0.62), pal.led.alpha(0.14))
        case .boarding:
            return (pal.led.mix(RGBA(1, 1, 1), 0.18).alpha(0.82), pal.hot.alpha(0.36))
        case .gateClosed:
            let c = pal.hot.mix(amber, 0.28)
            return (c.alpha(0.74), c.alpha(0.24))
        case .departed:
            return (pal.led.mix(RGBA(1, 1, 1), 0.15).alpha(0.42), pal.led.alpha(0.05))
        case .delayed:
            let c = pal.led.mix(amber, 0.55)
            return (c.alpha(0.76), c.alpha(0.28))
        case .cancelled:
            let c = pal.led.mix(red, 0.65)
            return (c.alpha(0.66), c.alpha(0.22))
        }
    }
}

/// Compact 3x5 pixel face for the NRT header, column labels and flight rows. It uses the same
/// physical flap cells as the lyric face so the whole board stays on one grid.
private struct MiniGlyph { let width: Int; let dots: [Dot] }

private enum MiniFont {
    static func glyph(_ s: Unicode.Scalar) -> MiniGlyph? {
        if let g = table[s.value] { return g }
        if s.value >= 97, s.value <= 122, let upper = Unicode.Scalar(s.value - 32) {
            return table[upper.value]
        }
        return nil
    }

    static let space = 2
    static let letterGap = 1

    static func width(_ text: String) -> Int {
        var x = 0
        var any = false
        for s in text.unicodeScalars {
            if s.properties.isWhitespace { x += space; continue }
            guard let g = glyph(s) else { x += 3; continue }
            if any { x += letterGap }
            x += g.width
            any = true
        }
        return x
    }

    static let table: [UInt32: MiniGlyph] = {
        var t: [UInt32: MiniGlyph] = [:]
        func parse(_ spec: String) -> MiniGlyph {
            let rows = spec.split(separator: "/", omittingEmptySubsequences: false)
            var dots: [Dot] = []
            var width = 0
            for (r, row) in rows.enumerated() {
                width = max(width, row.count)
                for (c, ch) in row.enumerated() where ch == "#" { dots.append(Dot(c: c, r: r)) }
            }
            return MiniGlyph(width: width, dots: dots)
        }
        let specs: [(String, String)] = [
            ("A", ".#./#.#/###/#.#/#.#"), ("B", "##./#.#/##./#.#/##."),
            ("C", ".##/#../#../#../.##"), ("D", "##./#.#/#.#/#.#/##."),
            ("E", "###/#../##./#../###"), ("F", "###/#../##./#../#.."),
            ("G", ".##/#../#.#/#.#/.##"), ("H", "#.#/#.#/###/#.#/#.#"),
            ("I", "###/.#./.#./.#./###"), ("J", "..#/..#/..#/#.#/.#."),
            ("K", "#.#/#.#/##./#.#/#.#"), ("L", "#../#../#../#../###"),
            ("M", "#...#/##.##/#.#.#/#...#/#...#"), ("N", "#..#/##.#/#.##/#..#/#..#"),
            ("O", "###/#.#/#.#/#.#/###"), ("P", "##./#.#/##./#../#.."),
            ("Q", "###/#.#/#.#/###/..#"), ("R", "##./#.#/##./#.#/#.#"),
            ("S", ".##/#../.#./..#/##."), ("T", "###/.#./.#./.#./.#."),
            ("U", "#.#/#.#/#.#/#.#/###"), ("V", "#.#/#.#/#.#/#.#/.#."),
            ("W", "#...#/#...#/#.#.#/##.##/#...#"), ("X", "#.#/#.#/.#./#.#/#.#"),
            ("Y", "#.#/#.#/.#./.#./.#."), ("Z", "###/..#/.#./#../###"),
            ("0", "###/#.#/#.#/#.#/###"), ("1", ".#./##./.#./.#./###"),
            ("2", "##./..#/.#./#../###"), ("3", "##./..#/.#./..#/##."),
            ("4", "#.#/#.#/###/..#/..#"), ("5", "###/#../##./..#/##."),
            ("6", ".##/#../###/#.#/###"), ("7", "###/..#/.#./.#./.#."),
            ("8", "###/#.#/###/#.#/###"), ("9", "###/#.#/###/..#/##."),
            (":", "./#/./#/."), ("-", ".../.../###/.../..."),
            (".", "////#"), ("/", "..#/..#/.#./#../#.."),
            (",", "////.#/#."), ("'", "#/#"),
        ]
        for (ch, spec) in specs { t[ch.unicodeScalars.first!.value] = parse(spec) }
        return t
    }()
}

/// Path cache for the fixed header and rotating flight labels. Each label is built as one merged
/// rounded-rect path per drive level, so drawing a frame costs only a few fills.
private final class LegendPathCache {
    static let shared = LegendPathCache()

    private struct Key: Hashable {
        let pitch: Int
        let cols: Int
        let rows: Int
        let col: Int
        let capRow: Int
        let mini: Bool
        let text: String
    }

    private let lock = NSLock()
    private var entries: [Key: (base: Path, hot: Path)] = [:]
    private var order: [Key] = []

    func get(pitch: Double, cols: Int, rows: Int, col: Int, capRow: Int, mini: Bool, text: String,
             build: () -> (base: Path, hot: Path)) -> (base: Path, hot: Path) {
        let key = Key(pitch: Int((pitch * 1000).rounded()), cols: cols, rows: rows,
                      col: col, capRow: capRow, mini: mini, text: text)
        lock.lock()
        if let hit = entries[key] {
            lock.unlock()
            return hit
        }
        lock.unlock()
        let made = build()
        lock.lock()
        if entries[key] == nil {
            entries[key] = made
            order.append(key)
            if order.count > 900 {
                for k in order.prefix(300) { entries[k] = nil }
                order.removeFirst(300)
            }
        }
        lock.unlock()
        return made
    }
}

// MARK: - The board

private struct Board {
    let pitch: Double
    let cols: Int, rows: Int, slots: Int
    let origin: CGPoint          // centre of diode (0, 0)
    let window: CGRect
    let frame: CGRect
    let bezel: Double
    let fallbackPitch: Double    // the builder's sampling pitch (for sampled glyphs)
    let ascent: Double
    let lyricTop: Int            // first row of the lyric zone (below the fixed header)
    let lyricAreaRows: Int       // rows reserved for the lyric slot(s)
    let footerTop: Int           // first row of the fixed destination strip

    static let slotRows = 10     // accent row, 7 cap rows, 2 descender rows
    static let slotStride = 11
    static let margin = 3        // columns kept clear at each side
    static let headerRows = 12   // fixed DEPARTURES header strip
    static let footerRows = 44   // fixed four-row flight strip

    /// The panel is the same for the whole song: sized from the canvas and the longest wrapped line.
    static func make(_ p: EffectLayout, _ env: StyleEnvironment) -> Board? {
        let top = Double(env.topInset)
        let availH = (p.H - top) * 0.9
        let maxW = p.W * (env.surface == .fullScreen ? 0.86 : 0.9)
        // Battery Saver / Reduce Motion use a slightly coarser flap grid, keeping the same crisp
        // 5x7 letters while cutting cell count and per-frame cost by about a third.
        var pitch = p.fontSize * 0.112 * (env.surface == .fullScreen ? 1.22 : 1)
            * ((env.lowPower || env.reduceMotion) ? 1.18 : 1)
        let fb = p.fontSize * (MatrixFX.options.dotPitch ?? 0.112)
        for attempt in 0..<8 {
            let pr = pitch >= 3 ? pitch.rounded() : max(pitch, 1.5)
            let bezel = max((pr * 1.6).rounded(), 3)
            let cols = Int((maxW - bezel * 2) / pr)
            guard cols > 12 else { return nil }
            let slots = min(6, max(1, Layout.maxRows(p, cols: cols - margin * 2, fallbackPitch: fb)))
            let lyricRows = slots * slotStride + 1
            let rows = headerRows + lyricRows + footerRows
            let h = Double(rows) * pr + bezel * 2
            if h <= availH || attempt == 7 || pr <= 1.5 {
                let ww = Double(cols) * pr, wh = Double(rows) * pr
                let cx = p.W / 2, cy = p.centreY(env)
                let win = CGRect(x: (cx - ww / 2).rounded(), y: (cy - wh / 2).rounded(), width: ww, height: wh)
                return Board(pitch: pr, cols: cols, rows: rows, slots: slots,
                             origin: CGPoint(x: win.minX + pr / 2, y: win.minY + pr / 2), window: win,
                             frame: win.insetBy(dx: -bezel, dy: -bezel), bezel: bezel, fallbackPitch: fb, ascent: p.ascent,
                             lyricTop: headerRows, lyricAreaRows: lyricRows, footerTop: headerRows + lyricRows)
            }
            pitch *= 0.88
        }
        return nil
    }

    /// Number of columns a scan starting at `from` has refreshed by t (left to right, constant rate,
    /// the last column on `from + over`).
    func scanned(_ t: Double, from: Double, over: Double) -> Int {
        guard t >= from else { return 0 }
        return min(cols, Int(((t - from) / over * Double(cols)).rounded(.down)))
    }

    func cellCenter(col: Int, row: Int) -> CGPoint {
        CGPoint(x: origin.x + Double(col) * pitch, y: origin.y + Double(row) * pitch)
    }

    func flapRect(col: Int, row: Int) -> CGRect {
        let c = cellCenter(col: col, row: row)
        let w = pitch * 0.78, h = pitch * 0.72
        return CGRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h)
    }

    /// The newest claim for every board cell. Old lines stay claimed until their end so their
    /// flaps can turn off; a newer line overwrites the same cell and keeps it lit.
    func claims(_ p: EffectLayout, t: Double) -> [Int: BoardClaim] {
        let newest = p.line(at: t, lead: 0.3)
        guard newest >= 0 else { return [:] }
        var out: [Int: BoardClaim] = [:]
        for li in max(0, newest - 2)...newest {
            let line = p.lines[li]
            let D = Scan.duration(p.lines, li)
            for pw in Layout.place(p, line, board: self) {
                let word = line.words[pw.word]
                let n = max(pw.width, 1)
                let dur = max(word.end - word.start, 0.1)
                for d in pw.dots {
                    let bc = pw.col + d.c
                    let br = pw.row + d.r
                    guard bc >= 0, bc < cols, br >= 0, br < rows else { continue }
                    let frac = n <= 2 ? 0 : Double(max(0, d.c - 1)) / Double(n - 2)
                    let wordOn = word.start + frac * dur * 0.92
                    let scanOn = line.start - D + D * Double(bc + 1) / Double(cols)
                    out[br * cols + bc] = BoardClaim(on: max(wordOn, scanOn), off: line.end, line: li)
                }
            }
        }
        return out
    }

    // MARK: Chassis

    func drawChassis(_ ctx: inout GraphicsContext, _ pal: Palette, unit u: Double, p: EffectLayout) {
        let hair = max(u, 0.5)
        let outer = Path(roundedRect: frame, cornerRadius: bezel * 1.05, style: .continuous)
        let win = Path(roundedRect: window, cornerRadius: max(pitch * 0.45, 1), style: .continuous)
        // Contact and ambient shadow under the board.
        ctx.drawLayer { l in
            l.addFilter(.shadow(color: .black.opacity(0.62), radius: 26 * u, x: 0, y: 12 * u))
            l.fill(outer, with: .color(.black))
        }
        // Anodised frame, lit from above.
        ctx.fill(outer, with: .linearGradient(Gradient(colors: [pal.frameTop.color, pal.frameBottom.color]),
                                              startPoint: CGPoint(x: 0, y: frame.minY), endPoint: CGPoint(x: 0, y: frame.maxY)))
        // Chamfer catching the light on the top edge, fading down the sides.
        ctx.stroke(Path(roundedRect: frame.insetBy(dx: hair * 0.5, dy: hair * 0.5), cornerRadius: bezel * 1.05 - hair * 0.5, style: .continuous),
                   with: .linearGradient(Gradient(stops: [.init(color: .white.opacity(0.24), location: 0),
                                                          .init(color: .white.opacity(0.055), location: 0.35),
                                                          .init(color: .white.opacity(0.018), location: 1)]),
                                         startPoint: CGPoint(x: 0, y: frame.minY), endPoint: CGPoint(x: 0, y: frame.maxY)),
                   lineWidth: hair)
        // A second, inner chamfer gives the extrusion a real edge.
        ctx.stroke(Path(roundedRect: frame.insetBy(dx: bezel * 0.22, dy: bezel * 0.22), cornerRadius: bezel * 0.82, style: .continuous),
                   with: .color(.black.opacity(0.38)), lineWidth: max(hair * 1.2, 1))
        // The window: a step down into the black housing.
        ctx.fill(win, with: .color(RGBA(0.008, 0.008, 0.010).color))
        ctx.stroke(win, with: .color(.black.opacity(0.92)), lineWidth: 2 * hair)
        // Lower lip of the opening catches a little light.
        ctx.stroke(Path(roundedRect: window.insetBy(dx: -hair * 1.5, dy: -hair * 1.5), cornerRadius: max(pitch * 0.45, 1) + hair * 1.5, style: .continuous),
                   with: .linearGradient(Gradient(colors: [.white.opacity(0), .white.opacity(0.10)]),
                                         startPoint: CGPoint(x: 0, y: window.minY), endPoint: CGPoint(x: 0, y: window.maxY)),
                   lineWidth: hair)
        // Four recessed screws, each with a machined slot and a tiny specular.
        let sr = max(bezel * 0.20, 2.2)
        let inset = bezel * 0.48
        for c in [CGPoint(x: frame.minX + inset, y: frame.minY + inset),
                  CGPoint(x: frame.maxX - inset, y: frame.minY + inset),
                  CGPoint(x: frame.minX + inset, y: frame.maxY - inset),
                  CGPoint(x: frame.maxX - inset, y: frame.maxY - inset)] {
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - sr, y: c.y - sr, width: sr * 2, height: sr * 2)),
                     with: .color(pal.edge.color))
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - sr, y: c.y - sr, width: sr * 2, height: sr * 2)),
                       with: .color(pal.screw.color), lineWidth: max(hair * 0.8, 0.8))
            var slot = Path()
            slot.move(to: CGPoint(x: c.x - sr * 0.55, y: c.y))
            slot.addLine(to: CGPoint(x: c.x + sr * 0.55, y: c.y))
            ctx.stroke(slot, with: .color(.black.opacity(0.72)), lineWidth: max(hair * 0.7, 0.7))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - sr * 0.22, y: c.y - sr * 0.28, width: sr * 0.22, height: sr * 0.22)),
                     with: .color(.white.opacity(0.16)))
        }
        // A shallow machined groove under the glass replaces the old printed watermark; the
        // departures-board labels now live inside the display itself.
        if bezel > 8 {
            let groove = CGRect(x: frame.midX - bezel * 1.6, y: frame.maxY - bezel * 0.56,
                                width: bezel * 3.2, height: max(1.2, bezel * 0.08))
            ctx.fill(Path(roundedRect: groove, cornerRadius: groove.height / 2, style: .continuous),
                     with: .color(.black.opacity(0.32)))
            ctx.stroke(Path(roundedRect: groove.offsetBy(dx: 0, dy: max(0.6, bezel * 0.06)),
                            cornerRadius: groove.height / 2, style: .continuous),
                       with: .color(.white.opacity(0.045)), lineWidth: max(0.4, bezel * 0.025))
        }
    }

    // MARK: Unlit diodes

    func drawLattice(_ ctx: inout GraphicsContext, _ pal: Palette) {
        var rowsPath = Path()
        let x1 = origin.x + Double(cols - 1) * pitch + 0.01
        for r in 0..<rows {
            let y = origin.y + Double(r) * pitch
            rowsPath.move(to: CGPoint(x: origin.x, y: y))
            rowsPath.addLine(to: CGPoint(x: x1, y: y))
        }
        let d = pitch * 0.74
        ctx.stroke(rowsPath, with: .color(pal.off.color), style: StrokeStyle(lineWidth: d, lineCap: .round, dash: [0, pitch]))
        if pitch >= 4 {
            // The dome of each lens picks up a pin-point of room light, upper left.
            ctx.stroke(rowsPath.offsetBy(dx: -pitch * 0.13, dy: -pitch * 0.15), with: .color(.white.opacity(0.075)),
                       style: StrokeStyle(lineWidth: pitch * 0.2, lineCap: .round, dash: [0, pitch]))
        }
        // Shadow of the frame lip falling on the top rows.
        let sh = pitch * 1.4
        ctx.fill(Path(CGRect(x: window.minX, y: window.minY, width: window.width, height: sh)),
                 with: .linearGradient(Gradient(colors: [.black.opacity(0.55), .black.opacity(0)]),
                                       startPoint: CGPoint(x: 0, y: window.minY), endPoint: CGPoint(x: 0, y: window.minY + sh)))
    }

    // MARK: Lit diodes

    static let preview = 0.32     // drive of words waiting to be sung
    static let rest = 0.9        // drive of words already sung

    /// Adds the diodes of `line` in board columns `range` to `groups`, keyed by drive.
    func light(_ p: EffectLayout, _ line: ELine, t: Double, cols range: Range<Int>, scanFrom: Double, scanOver: Double,
               into groups: inout [Int: Path]) {
        let placed = Layout.place(p, line, board: self)
        let r = pitch * 0.37
        for pw in placed {
            let w = line.words[pw.word]
            let n = pw.width
            let dur = max(w.end - w.start, 0.1)
            let settle = smoothstep(w.start + dur, w.start + dur + 0.6, t)
            // Per word column: the moment the karaoke edge reaches it (first two at the onset).
            var drive = [Double](repeating: 0, count: max(n, 1))
            for c in 0..<n {
                let frac = n <= 2 ? 0 : Double(max(0, c - 1)) / Double(n - 2)
                let tc = w.start + frac * dur * 0.92
                let age = t - tc
                if age <= 0 { drive[c] = Board.preview; continue }
                let a = Attack.light(age, tau: 0.03)
                let flash = 0.32 * a * exp(-age / 0.16)
                drive[c] = Board.preview + (1 - Board.preview) * a - (1 - Board.rest) * a * settle + flash
            }
            for d in pw.dots {
                let bc = pw.col + d.c
                guard range.contains(bc) else { continue }
                let br = pw.row + d.r
                guard br >= 0, br < rows else { continue }
                // The refresh scan switches each column on with a 12 ms rise.
                let scanT = scanFrom + scanOver * Double(bc + 1) / Double(cols)
                let v = drive[min(d.c, n - 1)] * Attack.light(t - scanT + 0.012, tau: 0.012)
                guard v > 0.003 else { continue }
                let key = Int((v * 2048).rounded())
                let x = origin.x + Double(bc) * pitch, y = origin.y + Double(br) * pitch
                groups[key, default: Path()].addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            }
        }
    }

    func drawLight(_ ctx: inout GraphicsContext, _ pal: Palette, _ groups: [Int: Path]) {
        guard !groups.isEmpty else { return }
        let levels = groups.keys.sorted().map { (v: Double($0) / 2048, path: groups[$0]!) }
        // Lenses: the diode colour at its drive over the dark lens, then the over-driven centre.
        for g in levels {
            ctx.fill(g.path, with: .color(pal.led.alpha(min(1, 0.32 + 0.78 * g.v) * min(1, g.v * 1.9)).color))
        }
        // Hot centres: the same lenses scaled about their own centres is not expressible on a
        // merged path, so they are drawn as a soft inner glow layer instead.
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            l.addFilter(.blur(radius: pitch * 0.16))
            for g in levels where g.v > 0.4 {
                let k = pow(min((g.v - 0.4) / 0.6, 1.25), 1.6)
                l.fill(g.path, with: .color(pal.hot.alpha(0.55 * k).color))
            }
        }
        // Halo: light scattered in the lens and the glass, close around each diode.
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            l.addFilter(.blur(radius: pitch * 0.55))
            for g in levels where g.v > 0.3 {
                let k = (g.v - 0.3) / 0.7
                l.fill(g.path, with: .color(pal.led.alpha(0.42 * k * k).color))
            }
        }
        // Bloom: a wide, faint falloff only where the light is strong.
        ctx.drawLayer { l in
            l.clip(to: Path(window.insetBy(dx: -pitch, dy: -pitch)))
            l.blendMode = .plusLighter
            l.addFilter(.blur(radius: pitch * 2.2))
            for g in levels where g.v > 0.5 {
                let k = (g.v - 0.5) / 0.5
                l.fill(g.path, with: .color(pal.led.alpha(0.30 * k * k).color))
            }
        }
    }

    // MARK: Physical split-flap grid

    /// Every cell has a physical card face, a horizontal hinge seam and two hinge pins, whether it
    /// is currently claimed or not. One path holds all faces so the whole board draws in a few
    /// passes instead of thousands of individual fills.
    func drawFlapGrid(_ ctx: inout GraphicsContext, _ pal: Palette) {
        let rad = max(0.6, pitch * 0.13)
        var faces = Path()
        var seams = Path()
        var pins = Path()
        for row in 0..<rows {
            for col in 0..<cols {
                let r = flapRect(col: col, row: row)
                faces.addRoundedRect(in: r, cornerSize: CGSize(width: rad, height: rad))
                seams.move(to: CGPoint(x: r.minX + rad, y: r.midY))
                seams.addLine(to: CGPoint(x: r.maxX - rad, y: r.midY))
                if pitch >= 4.5 {
                    let pr = max(0.45, pitch * 0.038)
                    for x in [r.minX + r.width * 0.11, r.maxX - r.width * 0.11] {
                        pins.addEllipse(in: CGRect(x: x - pr, y: r.midY - pr, width: pr * 2, height: pr * 2))
                    }
                }
            }
        }

        let win = Path(roundedRect: window, cornerRadius: max(pitch * 0.45, 1), style: .continuous)
        ctx.fill(win, with: .color(RGBA(0.008, 0.008, 0.011).color))
        // Card faces: cool charcoal at the top, warmer black at the bottom, with album ambient.
        let top = pal.off.mix(RGBA(0.26, 0.26, 0.29), 0.16)
        let bottom = pal.back.mix(RGBA(0, 0, 0), 0.18)
        ctx.fill(faces, with: .linearGradient(
            Gradient(colors: [top.color, pal.off.color, bottom.color]),
            startPoint: CGPoint(x: 0, y: window.minY), endPoint: CGPoint(x: 0, y: window.maxY)))

        // Top edge chamfer on every flap gives the lattice depth without separate fills.
        if pitch >= 3.2 {
            var bevel = Path()
            let inset = max(0.35, pitch * 0.055)
            for row in 0..<rows {
                for col in 0..<cols {
                    let r = flapRect(col: col, row: row).insetBy(dx: inset, dy: inset)
                    bevel.move(to: CGPoint(x: r.minX + rad, y: r.minY))
                    bevel.addLine(to: CGPoint(x: r.maxX - rad, y: r.minY))
                    bevel.move(to: CGPoint(x: r.minX + rad, y: r.maxY))
                    bevel.addLine(to: CGPoint(x: r.maxX - rad, y: r.maxY))
                }
            }
            ctx.stroke(bevel, with: .linearGradient(
                Gradient(colors: [.white.opacity(0.11), .white.opacity(0.035), .black.opacity(0.42)]),
                startPoint: CGPoint(x: 0, y: window.minY), endPoint: CGPoint(x: 0, y: window.maxY)),
                lineWidth: max(0.35, pitch * 0.028))
        }

        ctx.stroke(seams, with: .color(pal.edge.alpha(0.72).color), lineWidth: max(0.4, pitch * 0.045))
        if pitch >= 4.5 {
            ctx.fill(pins, with: .color(.black.opacity(0.55)))
            ctx.stroke(pins, with: .color(.white.opacity(0.08)), lineWidth: max(0.3, pitch * 0.018))
        }

        // Lip shadow from the frame falling onto the top rows.
        let sh = pitch * 2.2
        ctx.fill(Path(CGRect(x: window.minX, y: window.minY, width: window.width, height: sh)),
                 with: .linearGradient(Gradient(colors: [.black.opacity(0.62), .black.opacity(0)]),
                                       startPoint: CGPoint(x: 0, y: window.minY), endPoint: CGPoint(x: 0, y: window.minY + sh)))
        // Fixed board furniture: zone dividers; the live NRT header and flight rows are drawn per
        // frame by drawDepartures so their clock and statuses move without rebuilding the plate.
        drawFurniture(&ctx, pal)
        // Inner edge of the smoked-glass window.
        ctx.stroke(win, with: .color(.black.opacity(0.90)), lineWidth: max(1.2, pitch * 0.20))
    }

    // MARK: Fixed board furniture and live NRT departures

    /// Width in board columns of a fixed 5x7 label. Spaces are two cells wide; letters are one
    /// cell apart, so labels stay compact on any canvas.
    func legendWidth(_ text: String) -> Int {
        var x = 0
        var any = false
        for s in text.unicodeScalars {
            if s.properties.isWhitespace { x += 2; continue }
            guard let g = PixelFont.glyph(s) else { x += 3; continue }
            if any { x += 1 }
            x += g.width
            any = true
        }
        return x
    }

    func legendPath(_ text: String, col: Int, capRow: Int, mini: Bool = false) -> (base: Path, hot: Path) {
        let rad = max(0.6, pitch * 0.13)
        var base = Path(), hot = Path()
        var x = col
        var any = false
        for s in text.unicodeScalars {
            if s.properties.isWhitespace { x += 2; continue }
            let gw: Int
            let dots: [Dot]
            if mini {
                guard let g = MiniFont.glyph(s) else { x += 3; continue }
                gw = g.width
                dots = g.dots
            } else {
                guard let g = PixelFont.glyph(s) else { x += 3; continue }
                gw = g.width
                dots = g.dots
            }
            if any { x += 1 }
            for d in dots {
                let c = x + d.c, r = capRow + d.r
                guard c >= 0, c < cols, r >= 0, r < rows else { continue }
                let rect = flapRect(col: c, row: r)
                base.addRoundedRect(in: rect, cornerSize: CGSize(width: rad, height: rad))
                let inset = pitch * 0.18
                hot.addRoundedRect(in: rect.insetBy(dx: inset, dy: inset * 1.15),
                                   cornerSize: CGSize(width: rad * 0.5, height: rad * 0.5))
            }
            x += gw
            any = true
        }
        return (base, hot)
    }

    func cachedLegendPath(_ text: String, col: Int, capRow: Int, mini: Bool) -> (base: Path, hot: Path) {
        LegendPathCache.shared.get(pitch: pitch, cols: cols, rows: rows, col: col, capRow: capRow,
                                   mini: mini, text: text) {
            self.legendPath(text, col: col, capRow: capRow, mini: mini)
        }
    }

    /// Recessed dividers separate the header, lyric stage and departures strip.
    func drawFurniture(_ ctx: inout GraphicsContext, _ pal: Palette) {
        let sep = max(1.0, pitch * 0.55)
        for y in [window.minY + Double(Board.headerRows) * pitch,
                  window.minY + Double(Board.headerRows + lyricAreaRows) * pitch] {
            let rect = CGRect(x: window.minX + pitch * 0.8, y: y - sep / 2,
                              width: window.width - pitch * 1.6, height: sep)
            ctx.fill(Path(roundedRect: rect, cornerRadius: sep / 2, style: .continuous),
                     with: .color(pal.back.mix(RGBA(0, 0, 0), 0.35).color))
            var glint = Path()
            glint.move(to: CGPoint(x: rect.minX + sep, y: y - sep / 2))
            glint.addLine(to: CGPoint(x: rect.maxX - sep, y: y - sep / 2))
            ctx.stroke(glint, with: .color(pal.led.alpha(0.10).color), lineWidth: max(0.4, pitch * 0.045))
        }
    }

    private enum DepartureMode { case full, short, compact, minimal, card }

    private struct DepartureColumns {
        let mode: DepartureMode
        let codeCol: Int
        let destCol: Int
        let timeCol: Int
        let gateCol: Int
        let statusCol: Int
    }

    private static let nrtCodeW: Int = max(MiniFont.width("FLIGHT"),
        NRTSchedule.flights.map { MiniFont.width($0.code) }.max() ?? 0)
    private static let nrtDestFullW: Int = max(MiniFont.width("DESTINATION"),
        NRTSchedule.flights.map { MiniFont.width($0.city) }.max() ?? 0)
    private static let nrtDestShortW: Int = max(MiniFont.width("DEST"),
        NRTSchedule.flights.map { MiniFont.width($0.short) }.max() ?? 0)
    private static let nrtIataW: Int = max(MiniFont.width("DEST"),
        NRTSchedule.flights.map { MiniFont.width($0.iata) }.max() ?? 0)
    private static let nrtTimeW: Int = max(MiniFont.width("TIME"), MiniFont.width("09:41"))
    private static let nrtGateW: Int = max(MiniFont.width("GATE"),
        NRTSchedule.flights.map { MiniFont.width($0.gate) }.max() ?? 0)
    private static let nrtStatusW: Int = max(MiniFont.width("STATUS"),
        ["ON TIME", "BOARDING", "GATE CLOSED", "DEPARTED", "DELAYED", "CANCELLED"]
            .map { MiniFont.width($0) }.max() ?? 0)

    private func departureColumns() -> DepartureColumns {
        let gap = 3
        let base = Board.margin + 1
        let avail = cols - base - (Board.margin + 1)
        let codeW = Board.nrtCodeW, destFullW = Board.nrtDestFullW, destShortW = Board.nrtDestShortW
        let iataW = Board.nrtIataW, timeW = Board.nrtTimeW, gateW = Board.nrtGateW, statusW = Board.nrtStatusW
        let fullNeed = codeW + destFullW + timeW + gateW + statusW + gap * 4
        let shortNeed = codeW + destShortW + timeW + statusW + gap * 3
        let compactNeed = codeW + iataW + timeW + statusW + gap * 3
        let minimalNeed = iataW + timeW + statusW + gap * 2
        if avail >= fullNeed {
            let d = base + codeW + gap
            let t = d + destFullW + gap
            let g = t + timeW + gap
            return DepartureColumns(mode: .full, codeCol: base, destCol: d, timeCol: t, gateCol: g, statusCol: g + gateW + gap)
        }
        if avail >= shortNeed {
            let d = base + codeW + gap
            let t = d + destShortW + gap
            return DepartureColumns(mode: .short, codeCol: base, destCol: d, timeCol: t, gateCol: -1, statusCol: t + timeW + gap)
        }
        if avail >= compactNeed {
            let d = base + codeW + gap
            let t = d + iataW + gap
            return DepartureColumns(mode: .compact, codeCol: base, destCol: d, timeCol: t, gateCol: -1, statusCol: t + timeW + gap)
        }
        if avail >= minimalNeed {
            let t = base + iataW + gap
            return DepartureColumns(mode: .minimal, codeCol: -1, destCol: base, timeCol: t, gateCol: -1, statusCol: t + timeW + gap)
        }
        return DepartureColumns(mode: .card, codeCol: 0, destCol: 0, timeCol: 0, gateCol: 0, statusCol: 0)
    }

    /// Every frame's header clock and NRT flight strip. Text paths are cached, so at 120 fps this
    /// pass is just a handful of path fills; the clock rolls with song time and flight rows rotate
    /// through NRT's real schedule with live statuses.
    func drawDepartures(_ ctx: inout GraphicsContext, _ pal: Palette, t: Double) {
        let schedule = NRTSchedule.departures(at: t)
        let headerInk = pal.led.mix(RGBA(1, 0.97, 0.88), 0.14).alpha(0.66)
        let headerHot = pal.hot.alpha(0.28)
        let labelInk = pal.led.alpha(0.42)
        let labelHot = pal.led.alpha(0.06)
        let margin = Board.margin
        let avail = cols - 2 * (margin + 1)

        func paintRun(_ text: String, col: Int, row: Int, ink: RGBA, hot: RGBA, mini: Bool) {
            let paths = cachedLegendPath(text, col: col, capRow: row, mini: mini)
            guard !paths.base.isEmpty else { return }
            ctx.fill(paths.base, with: .linearGradient(
                Gradient(colors: [ink.mix(RGBA(1, 1, 1), 0.10).color, ink.mix(RGBA(0, 0, 0), 0.14).color]),
                startPoint: CGPoint(x: 0, y: window.minY), endPoint: CGPoint(x: 0, y: window.maxY)))
            ctx.fill(paths.hot, with: .color(hot.color))
        }

        // Header: Tokyo Narita title, NRT code / departures label and live local clock.
        let title = "TOKYO NARITA"
        let depTitle = "NRT DEPARTURES"
        let clock = schedule.clock
        let local = "LOCAL " + clock
        let codeClock = "NRT " + clock
        let wTitle = legendWidth(title), wDep = legendWidth(depTitle)
        let wClock = legendWidth(clock), wLocal = legendWidth(local), wCodeClock = legendWidth(codeClock)
        if avail >= wTitle + 8 + wDep + 8 + wLocal {
            paintRun(title, col: margin + 1, row: 3, ink: headerInk, hot: headerHot, mini: false)
            paintRun(depTitle, col: (cols - wDep) / 2, row: 3, ink: headerInk, hot: headerHot, mini: false)
            paintRun(local, col: cols - margin - 1 - wLocal, row: 3, ink: headerInk, hot: headerHot, mini: false)
        } else if avail >= wTitle + 4 + wCodeClock {
            paintRun(title, col: margin + 1, row: 3, ink: headerInk, hot: headerHot, mini: false)
            paintRun(codeClock, col: cols - margin - 1 - wCodeClock, row: 3, ink: headerInk, hot: headerHot, mini: false)
        } else if avail >= wDep + 4 + wClock {
            paintRun(depTitle, col: margin + 1, row: 3, ink: headerInk, hot: headerHot, mini: false)
            paintRun(clock, col: cols - margin - 1 - wClock, row: 3, ink: headerInk, hot: headerHot, mini: false)
        } else {
            let miniDep = MiniFont.width(depTitle)
            let miniClock = MiniFont.width(clock)
            let miniNrt = MiniFont.width("NRT")
            if avail >= miniDep + 3 + miniClock {
                paintRun(depTitle, col: margin + 1, row: 4, ink: headerInk, hot: headerHot, mini: true)
                paintRun(clock, col: cols - margin - 1 - miniClock, row: 4, ink: headerInk, hot: headerHot, mini: true)
            } else if avail >= miniNrt + 3 + miniClock {
                paintRun("NRT", col: margin + 1, row: 4, ink: headerInk, hot: headerHot, mini: true)
                paintRun(clock, col: cols - margin - 1 - miniClock, row: 4, ink: headerInk, hot: headerHot, mini: true)
            } else {
                paintRun("NRT", col: max(0, (cols - miniNrt) / 2), row: 4, ink: headerInk, hot: headerHot, mini: true)
            }
        }

        let lay = departureColumns()
        if lay.mode == .card {
            let pool = Array(schedule.rows.prefix(6))
            guard !pool.isEmpty else { return }
            let idx = Int(max(0, t) / 5) % pool.count
            let r = pool[idx]
            let line1 = "\(r.flight.code)  \(r.flight.iata)"
            let line2 = "\(r.time)  G\(r.flight.gate)"
            let line3 = r.shortStatus
            let neutralInk = pal.led.alpha(0.60)
            let neutralHot = pal.led.alpha(0.08)
            let codeInk = pal.led.mix(pal.hot, 0.06).alpha(0.64)
            let st = NRTSchedule.colors(r.kind, pal: pal)
            paintRun(line1, col: max(0, (cols - MiniFont.width(line1)) / 2), row: footerTop + 10,
                     ink: codeInk, hot: pal.led.alpha(0.10), mini: true)
            paintRun(line2, col: max(0, (cols - MiniFont.width(line2)) / 2), row: footerTop + 20,
                     ink: neutralInk, hot: neutralHot, mini: true)
            paintRun(line3, col: max(0, (cols - MiniFont.width(line3)) / 2), row: footerTop + 30,
                     ink: st.ink, hot: st.hot, mini: true)
            return
        }

        // Column labels in the compact face.
        let labelRow = footerTop + 2
        switch lay.mode {
        case .full:
            paintRun("FLIGHT", col: lay.codeCol, row: labelRow, ink: labelInk, hot: labelHot, mini: true)
            paintRun("DESTINATION", col: lay.destCol, row: labelRow, ink: labelInk, hot: labelHot, mini: true)
            paintRun("TIME", col: lay.timeCol, row: labelRow, ink: labelInk, hot: labelHot, mini: true)
            paintRun("GATE", col: lay.gateCol, row: labelRow, ink: labelInk, hot: labelHot, mini: true)
            paintRun("STATUS", col: lay.statusCol, row: labelRow, ink: labelInk, hot: labelHot, mini: true)
        case .short, .compact:
            paintRun("FLIGHT", col: lay.codeCol, row: labelRow, ink: labelInk, hot: labelHot, mini: true)
            paintRun("DEST", col: lay.destCol, row: labelRow, ink: labelInk, hot: labelHot, mini: true)
            paintRun("TIME", col: lay.timeCol, row: labelRow, ink: labelInk, hot: labelHot, mini: true)
            paintRun("STATUS", col: lay.statusCol, row: labelRow, ink: labelInk, hot: labelHot, mini: true)
        case .minimal:
            paintRun("DEST", col: lay.destCol, row: labelRow, ink: labelInk, hot: labelHot, mini: true)
            paintRun("TIME", col: lay.timeCol, row: labelRow, ink: labelInk, hot: labelHot, mini: true)
            paintRun("STATUS", col: lay.statusCol, row: labelRow, ink: labelInk, hot: labelHot, mini: true)
        case .card:
            break
        }

        let rows = Array(schedule.rows.prefix(4))
        for (i, r) in rows.enumerated() {
            let row = footerTop + 11 + i * 8
            let dim = i == rows.count - 1 && rows.count == 4 ? 0.94 : 1.0
            let codeInk = pal.led.mix(pal.hot, 0.06).alpha(0.62 * dim)
            let codeHot = pal.led.alpha(0.10 * dim)
            let neutralInk = pal.led.alpha(0.56 * dim)
            let neutralHot = pal.led.alpha(0.07 * dim)
            let st = NRTSchedule.colors(r.kind, pal: pal)
            switch lay.mode {
            case .full:
                paintRun(r.flight.code, col: lay.codeCol, row: row, ink: codeInk, hot: codeHot, mini: true)
                paintRun(r.flight.city, col: lay.destCol, row: row, ink: neutralInk, hot: neutralHot, mini: true)
                paintRun(r.time, col: lay.timeCol, row: row, ink: neutralInk, hot: neutralHot, mini: true)
                paintRun(r.flight.gate, col: lay.gateCol, row: row, ink: neutralInk, hot: neutralHot, mini: true)
                paintRun(r.status, col: lay.statusCol, row: row, ink: st.ink.alpha(st.ink.a * dim), hot: st.hot.alpha(st.hot.a * dim), mini: true)
            case .short:
                paintRun(r.flight.code, col: lay.codeCol, row: row, ink: codeInk, hot: codeHot, mini: true)
                paintRun(r.flight.short, col: lay.destCol, row: row, ink: neutralInk, hot: neutralHot, mini: true)
                paintRun(r.time, col: lay.timeCol, row: row, ink: neutralInk, hot: neutralHot, mini: true)
                paintRun(r.status, col: lay.statusCol, row: row, ink: st.ink.alpha(st.ink.a * dim), hot: st.hot.alpha(st.hot.a * dim), mini: true)
            case .compact:
                paintRun(r.flight.code, col: lay.codeCol, row: row, ink: codeInk, hot: codeHot, mini: true)
                paintRun(r.flight.iata, col: lay.destCol, row: row, ink: neutralInk, hot: neutralHot, mini: true)
                paintRun(r.time, col: lay.timeCol, row: row, ink: neutralInk, hot: neutralHot, mini: true)
                paintRun(r.status, col: lay.statusCol, row: row, ink: st.ink.alpha(st.ink.a * dim), hot: st.hot.alpha(st.hot.a * dim), mini: true)
            case .minimal:
                paintRun(r.flight.iata, col: lay.destCol, row: row, ink: neutralInk, hot: neutralHot, mini: true)
                paintRun(r.time, col: lay.timeCol, row: row, ink: neutralInk, hot: neutralHot, mini: true)
                paintRun(r.status, col: lay.statusCol, row: row, ink: st.ink.alpha(st.ink.a * dim), hot: st.hot.alpha(st.hot.a * dim), mini: true)
            case .card:
                break
            }
        }
    }

    /// Lit cards, hot centres, halos, wide bloom and every flap currently caught mid-turn.
    func drawFlaps(_ ctx: inout GraphicsContext, _ pal: Palette, lit: Path, hot: Path,
                   flips: [FlipCell], t: Double) {
        if !lit.isEmpty {
            // Ambient spill on the surrounding glass and chassis.
            ctx.drawLayer { l in
                l.blendMode = .plusLighter
                l.addFilter(.blur(radius: pitch * 4.8))
                l.fill(lit, with: .color(pal.led.alpha(0.15).color))
            }
            // Lit card faces. The gradient gives each row the same physical light falloff.
            ctx.fill(lit, with: .linearGradient(
                Gradient(colors: [pal.led.mix(RGBA(1, 1, 1), 0.13).color,
                                  pal.led.color,
                                  pal.led.mix(RGBA(0, 0, 0), 0.22).color]),
                startPoint: CGPoint(x: 0, y: window.minY), endPoint: CGPoint(x: 0, y: window.maxY)))
            // Top edge catches the light, bottom edge stays dark like a real printed card.
            ctx.stroke(lit, with: .color(pal.led.mix(RGBA(1, 1, 1), 0.58).alpha(0.30).color),
                       lineWidth: max(0.4, pitch * 0.026))

            // Hot centre: the overdriven part of the face.
            ctx.drawLayer { l in
                l.blendMode = .plusLighter
                l.addFilter(.blur(radius: max(0.6, pitch * 0.22)))
                l.fill(hot, with: .color(pal.hot.alpha(0.76).color))
            }
            // Close halo in the glass.
            ctx.drawLayer { l in
                l.blendMode = .plusLighter
                l.addFilter(.blur(radius: pitch * 0.68))
                l.fill(lit, with: .color(pal.led.alpha(0.28).color))
            }
            // Wide, faint bloom; only strong light reaches far.
            ctx.drawLayer { l in
                l.clip(to: Path(roundedRect: window.insetBy(dx: -pitch * 2.2, dy: -pitch * 2.2),
                                cornerRadius: max(pitch * 0.5, 1), style: .continuous))
                l.blendMode = .plusLighter
                l.addFilter(.blur(radius: pitch * 3.0))
                l.fill(lit, with: .color(pal.led.alpha(0.21).color))
            }
        }

        for flip in flips { drawFlip(&ctx, pal, flip) }
    }

    /// A card caught mid-turn around its horizontal hinge: the old face folds edge-on, the new face
    /// snaps over with a slight mechanical overshoot, and the edge-on card darkens under its own
    /// shadow. `angle` is 0...pi (old face -> new face).
    private func drawFlip(_ ctx: inout GraphicsContext, _ pal: Palette, _ flip: FlipCell) {
        let rect = flip.rect.offsetBy(dx: flip.jitter, dy: 0)
        let cx = rect.midX, cy = rect.midY
        let angle = flip.angle
        let scaleY = max(0.035, abs(cos(angle)))
        let oldFace = angle <= .pi / 2
        let litFace = oldFace ? flip.oldLit : flip.newLit
        let edgeOn = 1 - scaleY
        let rad = max(0.6, pitch * 0.13)
        let card = Path(roundedRect: rect, cornerRadius: rad, style: .continuous)

        // Contact shadow under the turned card.
        let shadow = rect.offsetBy(dx: 0, dy: pitch * (0.12 + 0.16 * edgeOn))
        ctx.fill(Path(roundedRect: shadow, cornerRadius: rad, style: .continuous),
                 with: .color(.black.opacity(0.42 * edgeOn + 0.10)))

        var l = ctx
        l.translateBy(x: cx, y: cy)
        l.scaleBy(x: 1.0, y: scaleY)
        l.translateBy(x: -cx, y: -cy)

        if litFace {
            let bright = pal.led.mix(RGBA(1, 1, 1), 0.20 * scaleY)
            let low = pal.led.mix(RGBA(0, 0, 0), 0.22 + 0.35 * edgeOn)
            l.fill(card, with: .linearGradient(Gradient(colors: [bright.color, low.color]),
                                               startPoint: CGPoint(x: 0, y: rect.minY), endPoint: CGPoint(x: 0, y: rect.maxY)))
            let hotRect = rect.insetBy(dx: pitch * 0.20, dy: pitch * 0.18)
            l.fill(Path(roundedRect: hotRect, cornerRadius: rad * 0.55, style: .continuous),
                   with: .color(pal.hot.alpha(0.38 + 0.34 * scaleY).color))
        } else {
            let face = pal.off.mix(pal.back, 0.34 + 0.35 * edgeOn)
            l.fill(card, with: .linearGradient(Gradient(colors: [face.mix(RGBA(1, 1, 1), 0.05).color, face.mix(RGBA(0, 0, 0), 0.24).color]),
                                               startPoint: CGPoint(x: 0, y: rect.minY), endPoint: CGPoint(x: 0, y: rect.maxY)))
        }

        // Hinge seam across the middle and the cut edge of the card.
        var seam = Path()
        seam.move(to: CGPoint(x: rect.minX + rad, y: rect.midY))
        seam.addLine(to: CGPoint(x: rect.maxX - rad, y: rect.midY))
        l.stroke(seam, with: .color(.black.opacity(0.62)), lineWidth: max(0.4, pitch * 0.05))
        l.stroke(card, with: .color(litFace ? pal.led.mix(RGBA(1, 1, 1), 0.55).alpha(0.35).color : .black.opacity(0.44)),
                 lineWidth: max(0.4, pitch * 0.028))
    }

    // MARK: Glass

    func drawGlass(_ ctx: inout GraphicsContext, _ pal: Palette) {
        let win = Path(roundedRect: window, cornerRadius: max(pitch * 0.45, 1), style: .continuous)
        ctx.drawLayer { l in
            l.clip(to: win)
            l.blendMode = .plusLighter
            // Broad top sheen over the smoked glass.
            l.fill(Path(window), with: .linearGradient(Gradient(stops: [.init(color: .white.opacity(0.060), location: 0),
                                                                       .init(color: .white.opacity(0.016), location: 0.42),
                                                                       .init(color: .white.opacity(0), location: 0.44)]),
                                                       startPoint: CGPoint(x: 0, y: window.minY), endPoint: CGPoint(x: 0, y: window.maxY)))
            // A diagonal glass reflection streak across the left third.
            var streak = Path()
            streak.move(to: CGPoint(x: window.minX - window.width * 0.05, y: window.minY))
            streak.addLine(to: CGPoint(x: window.minX + window.width * 0.26, y: window.minY))
            streak.addLine(to: CGPoint(x: window.minX + window.width * 0.02, y: window.maxY))
            streak.addLine(to: CGPoint(x: window.minX - window.width * 0.18, y: window.maxY))
            streak.closeSubpath()
            l.fill(streak, with: .linearGradient(Gradient(colors: [pal.glass.alpha(0.11).color, pal.glass.alpha(0.0).color]),
                                                 startPoint: CGPoint(x: window.minX, y: window.minY), endPoint: CGPoint(x: window.maxX, y: window.maxY)))
            // Fine diagonal reflection lines give the glass a real anti-reflective coating feel.
            if pitch >= 3.5 {
                var glints = Path()
                for i in 0..<4 {
                    let x = window.minX + window.width * (0.55 + Double(i) * 0.11)
                    glints.move(to: CGPoint(x: x, y: window.minY))
                    glints.addLine(to: CGPoint(x: x + window.width * 0.30, y: window.maxY))
                }
                l.stroke(glints, with: .color(.white.opacity(0.022)), lineWidth: max(0.5, pitch * 0.03))
            }
        }
        // Subtle corner vignette inside the glass, applied normally so it can darken.
        ctx.drawLayer { l in
            l.clip(to: win)
            l.fill(Path(window), with: .radialGradient(Gradient(colors: [.black.opacity(0), .black.opacity(0.18)]),
                                                       center: CGPoint(x: window.midX, y: window.midY),
                                                       startRadius: min(window.width, window.height) * 0.25,
                                                       endRadius: max(window.width, window.height) * 0.72))
        }
        ctx.stroke(win, with: .color(.black.opacity(0.86)), lineWidth: max(1.0, pitch * 0.16))
        ctx.stroke(Path(roundedRect: window.insetBy(dx: pitch * 0.10, dy: pitch * 0.10),
                        cornerRadius: max(pitch * 0.40, 1), style: .continuous),
                   with: .color(.white.opacity(0.06)), lineWidth: max(0.45, pitch * 0.035))
    }
}

// MARK: - Setting lines in the pixel face

private struct Dot { let c: Int; let r: Int }

private struct PlacedWord {
    let word: Int
    let col: Int        // board column of the word's first column
    let row: Int        // board row of its cap line
    let width: Int
    let dots: [Dot]
}

private enum Layout {
    static let letterGap = 1
    static let wordGap = 3

    /// The word in board dots (relative to its first column and the cap line): the pixel face, or
    /// the font sampled on the lattice when the face lacks a character.
    static func word(_ p: EffectLayout, _ line: ELine, _ wi: Int, fallbackPitch fb: Double) -> (width: Int, dots: [Dot]) {
        let text = line.words[wi].text
        var dots: [Dot] = []
        var x = 0
        var any = false
        for s in text.unicodeScalars {
            if s.properties.isWhitespace { continue }
            guard let g = PixelFont.glyph(s) else { return sampled(p, line, wi, fb) }
            if any { x += letterGap }
            for d in g.dots { dots.append(Dot(c: x + d.c, r: d.r)) }
            x += g.width
            any = true
        }
        return (x, dots)
    }

    static func width(_ p: EffectLayout, _ line: ELine, _ wi: Int, fallbackPitch fb: Double) -> Int {
        var x = 0, any = false
        for s in line.words[wi].text.unicodeScalars {
            if s.properties.isWhitespace { continue }
            guard let g = PixelFont.glyph(s) else { return sampled(p, line, wi, fb).width }
            if any { x += letterGap }
            x += g.width
            any = true
        }
        return x
    }

    static func sampled(_ p: EffectLayout, _ line: ELine, _ wi: Int, _ fb: Double) -> (width: Int, dots: [Dot]) {
        guard let shape = p.shape(line, wi), !shape.points.isEmpty else { return (0, []) }
        let h = p.ascent + p.descent
        let baseRow = Int((p.ascent / fb - 0.5).rounded(.up)) - 1
        var out: [Dot] = []
        var minC = Int.max, maxC = Int.min
        for pt in shape.points {
            let c = Int((pt.x / fb).rounded(.down))
            let r = Int(((pt.y + h / 2) / fb).rounded(.down)) - baseRow + 6
            guard r >= -1, r <= 8 else { continue }
            out.append(Dot(c: c, r: r))
            minC = min(minC, c); maxC = max(maxC, c)
        }
        guard minC <= maxC else { return (0, []) }
        return (maxC - minC + 1, out.map { Dot(c: $0.c - minC, r: $0.r) })
    }

    /// Greedy wrap: the row of each word.
    static func wrap(_ widths: [Int], cols: Int) -> [Int] {
        var rows: [Int] = []
        var row = 0, x = 0
        for w in widths {
            if x > 0, x + wordGap + w > cols { row += 1; x = 0 }
            x += (x > 0 ? wordGap : 0) + w
            rows.append(row)
        }
        return rows
    }

    static func maxRows(_ p: EffectLayout, cols: Int, fallbackPitch fb: Double) -> Int {
        var m = 1
        for line in p.lines where !line.words.isEmpty {
            let widths = line.words.indices.map { width(p, line, $0, fallbackPitch: fb) }
            m = max(m, (wrap(widths, cols: cols).last ?? 0) + 1)
        }
        return m
    }

    /// Every word of a line placed on the board: rows centred horizontally, the block centred
    /// vertically (whole diodes only).
    static func place(_ p: EffectLayout, _ line: ELine, board b: Board) -> [PlacedWord] {
        let words = line.words.indices.map { word(p, line, $0, fallbackPitch: b.fallbackPitch) }
        let rowOf = wrap(words.map(\.width), cols: b.cols - Board.margin * 2)
        let nRows = (rowOf.last ?? 0) + 1
        let block = nRows * Board.slotStride - 1
        let top = b.lyricTop + (b.lyricAreaRows - block) / 2 + 1   // cap line of the first row (row above is accents)
        var rowWidth = [Int](repeating: 0, count: nRows)
        for (i, w) in words.enumerated() { rowWidth[rowOf[i]] += (rowWidth[rowOf[i]] > 0 ? wordGap : 0) + w.width }
        var x = rowWidth.map { (b.cols - $0) / 2 }
        var out: [PlacedWord] = []
        for (i, w) in words.enumerated() {
            let r = rowOf[i]
            out.append(PlacedWord(word: i, col: x[r], row: top + r * Board.slotStride, width: w.width, dots: w.dots))
            x[r] += w.width + wordGap
        }
        return out
    }
}

// MARK: - The pixel face

/// A 5x7 dot-matrix face with 2-row descenders: rows 0...6 from cap line to baseline, 7...8 below,
/// -1 above (accents). Proportional, like the fonts programmed into real destination boards.
private struct PixelGlyph { let width: Int; let dots: [Dot] }

private enum PixelFont {
    static func glyph(_ s: Unicode.Scalar) -> PixelGlyph? { table[s.value] }

    static let table: [UInt32: PixelGlyph] = {
        var t: [UInt32: PixelGlyph] = [:]
        func parse(_ spec: String, rowStart: Int = 0) -> PixelGlyph {
            let rows = spec.split(separator: "/", omittingEmptySubsequences: false)
            var dots: [Dot] = []
            var width = 0
            for (r, row) in rows.enumerated() {
                width = max(width, row.count)
                for (c, ch) in row.enumerated() where ch == "#" { dots.append(Dot(c: c, r: r + rowStart)) }
            }
            return PixelGlyph(width: width, dots: dots)
        }
        let specs: [(String, String)] = [
            ("A", ".###./#...#/#...#/#####/#...#/#...#/#...#"),
            ("B", "####./#...#/#...#/####./#...#/#...#/####."),
            ("C", ".###./#...#/#..../#..../#..../#...#/.###."),
            ("D", "###../#..#./#...#/#...#/#...#/#..#./###.."),
            ("E", "#####/#..../#..../####./#..../#..../#####"),
            ("F", "#####/#..../#..../####./#..../#..../#...."),
            ("G", ".###./#...#/#..../#.###/#...#/#...#/.####"),
            ("H", "#...#/#...#/#...#/#####/#...#/#...#/#...#"),
            ("I", "###/.#./.#./.#./.#./.#./###"),
            ("J", "..###/...#./...#./...#./...#./#..#./.##.."),
            ("K", "#...#/#..#./#.#../##.../#.#../#..#./#...#"),
            ("L", "#..../#..../#..../#..../#..../#..../#####"),
            ("M", "#...#/##.##/#.#.#/#.#.#/#...#/#...#/#...#"),
            ("N", "#...#/#...#/##..#/#.#.#/#..##/#...#/#...#"),
            ("O", ".###./#...#/#...#/#...#/#...#/#...#/.###."),
            ("P", "####./#...#/#...#/####./#..../#..../#...."),
            ("Q", ".###./#...#/#...#/#...#/#.#.#/#..#./.##.#"),
            ("R", "####./#...#/#...#/####./#.#../#..#./#...#"),
            ("S", ".###./#...#/#..../.###./....#/#...#/.###."),
            ("T", "#####/..#../..#../..#../..#../..#../..#.."),
            ("U", "#...#/#...#/#...#/#...#/#...#/#...#/.###."),
            ("V", "#...#/#...#/#...#/#...#/#...#/.#.#./..#.."),
            ("W", "#...#/#...#/#...#/#.#.#/#.#.#/#.#.#/.#.#."),
            ("X", "#...#/#...#/.#.#./..#../.#.#./#...#/#...#"),
            ("Y", "#...#/#...#/.#.#./..#../..#../..#../..#.."),
            ("Z", "#####/....#/...#./..#../.#.../#..../#####"),
            ("a", "//.###./....#/.####/#...#/.####"),
            ("b", "#..../#..../#.##./##..#/#...#/#...#/####."),
            ("c", "//.###./#..../#..../#...#/.###."),
            ("d", "....#/....#/.##.#/#..##/#...#/#...#/.####"),
            ("e", "//.###./#...#/#####/#..../.###."),
            ("f", "..##/.#../.#../####/.#../.#../.#.."),
            ("g", "//.####/#...#/#...#/#...#/.####/....#/.###."),
            ("h", "#..../#..../#.##./##..#/#...#/#...#/#...#"),
            ("i", ".#./.../##./.#./.#./.#./###"),
            ("j", "...#/..../..##/...#/...#/...#/...#/#..#/.##."),
            ("k", "#.../#.../#..#/#.#./##../#.#./#..#"),
            ("l", "##./.#./.#./.#./.#./.#./###"),
            ("m", "//##.#./#.#.#/#.#.#/#.#.#/#.#.#"),
            ("n", "//#.##./##..#/#...#/#...#/#...#"),
            ("o", "//.###./#...#/#...#/#...#/.###."),
            ("p", "//####./#...#/#...#/#...#/####./#..../#...."),
            ("q", "//.####/#...#/#...#/#...#/.####/....#/....#"),
            ("r", "//#.##./##..#/#..../#..../#...."),
            ("s", "//.####/#..../.###./....#/####."),
            ("t", "/.#../####/.#../.#../.#../..##"),
            ("u", "//#...#/#...#/#...#/#..##/.##.#"),
            ("v", "//#...#/#...#/#...#/.#.#./..#.."),
            ("w", "//#...#/#...#/#.#.#/#.#.#/.#.#."),
            ("x", "//#...#/.#.#./..#../.#.#./#...#"),
            ("y", "//#...#/#...#/#...#/#...#/.####/....#/.###."),
            ("z", "//#####/...#./..#../.#.../#####"),
            ("ı", "//##./.#./.#./.#./###"),
            ("ø", "//.###./#..##/#.#.#/##..#/.###."),
            ("Ø", ".####/#..##/#.#.#/#.#.#/#.#.#/##..#/####."),
            ("ç", "//.###./#..../#..../#...#/.###./..#../.##.."),
            ("Ç", ".###./#...#/#..../#..../#..../#...#/.###./..#../.##.."),
            ("ß", ".##../#..#./#.#../#..#./#...#/#...#/#.##."),
            ("Å", "..#../.#.#./..#../.#.#./#...#/#####/#...#/#...#"),
            ("0", ".###./#...#/#..##/#.#.#/##..#/#...#/.###."),
            ("1", ".#./##./.#./.#./.#./.#./###"),
            ("2", ".###./#...#/....#/...#./..#../.#.../#####"),
            ("3", "#####/...#./..#../...#./....#/#...#/.###."),
            ("4", "...#./..##./.#.#./#..#./#####/...#./...#."),
            ("5", "#####/#..../####./....#/....#/#...#/.###."),
            ("6", "..##./.#.../#..../####./#...#/#...#/.###."),
            ("7", "#####/....#/...#./..#../.#.../.#.../.#..."),
            ("8", ".###./#...#/#...#/.###./#...#/#...#/.###."),
            ("9", ".###./#...#/#...#/.####/....#/...#./.##.."),
            (".", "//////#"),
            (",", "//////.#/#."),
            ("!", "#/#/#/#/#//#"),
            ("?", ".###./#...#/....#/...#./..#..//..#.."),
            ("'", "#/#"),
            ("\"", "#.#/#.#"),
            ("-", "///###"),
            ("–", "///#####"),
            ("—", "///#####"),
            (":", "//#///#"),
            (";", "//.#///.#/#."),
            ("(", "..#/.#./#../#../#../.#./..#"),
            (")", "#../.#./..#/..#/..#/.#./#.."),
            ("[", "##/#./#./#./#./#./##"),
            ("]", "##/.#/.#/.#/.#/.#/##"),
            ("&", ".##../#..#./#.#../.#.../#.#.#/#..#./.##.#"),
            ("/", "....#/....#/...#./..#../.#.../#..../#...."),
            ("*", "/..#../#.#.#/.###./#.#.#/..#.."),
            ("+", "/..#../..#../#####/..#../..#.."),
            ("=", "//#####//#####"),
            ("%", "##..#/##..#/...#./..#../.#.../#..##/#..##"),
            ("#", ".#.#./.#.#./#####/.#.#./#####/.#.#./.#.#."),
            ("$", "..#../.####/#.#../.###./..#.#/####./..#.."),
            ("@", ".###./#...#/#.###/#.#.#/#.##./#..../.####"),
            ("_", "///////#####"),
            ("…", "//////#.#.#"),
        ]
        for (ch, spec) in specs { t[ch.unicodeScalars.first!.value] = parse(spec) }
        // Typographic quotes share the straight ones' dots.
        for (alias, base) in [("’", "'"), ("‘", "'"), ("`", "'"), ("´", "'"), ("“", "\""), ("”", "\""), ("„", "\""), ("‐", "-")] {
            t[alias.unicodeScalars.first!.value] = t[base.unicodeScalars.first!.value]
        }
        // Accented letters: lowercase marks sit on rows -1...0 (a clear row above the x-height);
        // capitals use a 6-row form under a 1-row mark.
        let lowerMarks: [String: (Int, String)] = [
            "acute": (-1, "..#/.#."), "grave": (-1, "#../.#."), "circ": (-1, ".#./#.#"),
            "uml": (0, "#.#"), "tilde": (-1, ".#.#/#.#."), "ring": (-1, ".#./#.#/.#."),
        ]
        let upperMarks: [String: String] = ["acute": "..#", "grave": "#..", "circ": ".#.", "uml": "#.#", "tilde": "#.##", "ring": ".#."]
        let caps6: [String: String] = [
            "A": ".###./#...#/#...#/#####/#...#/#...#", "E": "#####/#..../####./#..../#..../#####",
            "I": "###/.#./.#./.#./.#./###", "O": ".###./#...#/#...#/#...#/#...#/.###.",
            "U": "#...#/#...#/#...#/#...#/#...#/.###.", "N": "#...#/##..#/#.#.#/#..##/#...#/#...#",
            "Y": "#...#/#...#/.#.#./..#../..#../..#..",
        ]
        func compose(_ base: PixelGlyph, _ mark: PixelGlyph) -> PixelGlyph {
            let dx = (base.width - mark.width) / 2
            return PixelGlyph(width: base.width, dots: base.dots + mark.dots.map { Dot(c: $0.c + dx, r: $0.r) })
        }
        let accented: [(String, String, String)] = [
            ("à", "a", "grave"), ("á", "a", "acute"), ("â", "a", "circ"), ("ã", "a", "tilde"), ("ä", "a", "uml"), ("å", "a", "ring"),
            ("è", "e", "grave"), ("é", "e", "acute"), ("ê", "e", "circ"), ("ë", "e", "uml"),
            ("ì", "ı", "grave"), ("í", "ı", "acute"), ("î", "ı", "circ"), ("ï", "ı", "uml"),
            ("ò", "o", "grave"), ("ó", "o", "acute"), ("ô", "o", "circ"), ("õ", "o", "tilde"), ("ö", "o", "uml"),
            ("ù", "u", "grave"), ("ú", "u", "acute"), ("û", "u", "circ"), ("ü", "u", "uml"),
            ("ñ", "n", "tilde"), ("ý", "y", "acute"), ("ÿ", "y", "uml"),
            ("À", "A", "grave"), ("Á", "A", "acute"), ("Â", "A", "circ"), ("Ã", "A", "tilde"), ("Ä", "A", "uml"),
            ("È", "E", "grave"), ("É", "E", "acute"), ("Ê", "E", "circ"), ("Ë", "E", "uml"),
            ("Ì", "I", "grave"), ("Í", "I", "acute"), ("Î", "I", "circ"), ("Ï", "I", "uml"),
            ("Ò", "O", "grave"), ("Ó", "O", "acute"), ("Ô", "O", "circ"), ("Õ", "O", "tilde"), ("Ö", "O", "uml"),
            ("Ù", "U", "grave"), ("Ú", "U", "acute"), ("Û", "U", "circ"), ("Ü", "U", "uml"),
            ("Ñ", "N", "tilde"), ("Ý", "Y", "acute"),
        ]
        for (ch, base, mark) in accented {
            let key = ch.unicodeScalars.first!.value
            if let cap = caps6[base], let m = upperMarks[mark] {
                t[key] = compose(parse(cap, rowStart: 1), parse(m, rowStart: -1))
            } else if let b = t[base.unicodeScalars.first!.value], let m = lowerMarks[mark] {
                t[key] = compose(b, parse(m.1, rowStart: m.0))
            }
        }
        return t
    }()
}
