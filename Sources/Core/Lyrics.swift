import Foundation

// MARK: Model

/// One highlighted unit. `text` keeps its trailing space (as LRCLIB's Lyricsfile does), so the
/// words of a line concatenate back to exactly the line. A token without a trailing space is a
/// syllable of a longer word ("anti-" + "hero").
struct LyricWord: Sendable, Equatable {
    var text: String
    var start: Double   // seconds
    var end: Double     // seconds; the fill completes here and the word then stays lit
}

struct LyricLine: Sendable {
    enum Timing: Sendable { case source, estimated, refined }
    var start: Double
    /// When the line stops being current: the next line's start (a held last word stays lit until then).
    var end: Double
    var text: String
    var words: [LyricWord]
    var timing: Timing
    var isBreak: Bool { words.isEmpty }   // blank LRC line = instrumental gap
}

struct Lyrics: Sendable {
    var lines: [LyricLine]
    var source: String = ""
    var playbackRange: Range<Double>? = nil
    var estimatedDuration: Double? = nil
    var hasSourceWordTiming: Bool { lines.contains { $0.timing == .source && !$0.words.isEmpty } }

    /// Index of the line that is current at `t` (binary search), nil before the first line.
    func lineIndex(at t: Double) -> Int? {
        var lo = 0, hi = lines.count - 1, found: Int?
        while lo <= hi {
            let mid = (lo + hi) / 2
            if lines[mid].start <= t { found = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        return found
    }
}

/// Timed text before word timing is resolved: either from LRC or from a Lyricsfile.
struct TimedLine {
    var start: Double
    var end: Double?            // explicit end (Lyricsfile end_ms, or a trailing enhanced-LRC tag)
    var text: String
    var words: [LyricWord]      // empty when the source has line timing only
}

// MARK: LRC (+ enhanced word tags)

enum LRC {
    /// Parses `[mm:ss.xx]` lines, several stamps per line, `[offset:±ms]`, metadata tags, and
    /// enhanced-LRC word stamps `<mm:ss.xx>`. Lines with no text are kept (they mark gaps).
    static func parse(_ source: String) -> (lines: [TimedLine], meta: [String: String]) {
        var meta: [String: String] = [:]
        var out: [TimedLine] = []
        for raw in source.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            var rest = raw[...]
            var stamps: [Double] = []
            while rest.first == "[", let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                rest = rest[rest.index(after: close)...]
                if let t = timestamp(tag) { stamps.append(t); continue }
                if stamps.isEmpty, let colon = tag.firstIndex(of: ":") {
                    meta[tag[..<colon].trimmingCharacters(in: .whitespaces).lowercased()] =
                        tag[tag.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                }
                break
            }
            guard !stamps.isEmpty else { continue }
            let (text, words, end) = wordTags(in: rest)
            for s in stamps {
                // A line repeated by several stamps: shift its word stamps along with it.
                let shift = s - stamps[0]
                out.append(TimedLine(start: s, end: end.map { $0 + shift }, text: text,
                                     words: words.map { LyricWord(text: $0.text, start: $0.start + shift, end: $0.end + shift) }))
            }
        }
        // [offset:+500] means "show lyrics 0.5 s earlier".
        let offset = (meta["offset"].flatMap { Double($0) } ?? 0) / 1000
        if offset != 0 {
            for i in out.indices {
                out[i].start -= offset
                out[i].end? -= offset
                for j in out[i].words.indices { out[i].words[j].start -= offset; out[i].words[j].end -= offset }
            }
        }
        out.sort { $0.start < $1.start }   // stable: equal stamps keep file order
        return (out, meta)
    }

    /// `mm:ss`, `mm:ss.x`, `mm:ss.xx`, `mm:ss.xxx`, `mm:ss:xx`, `h:mm:ss.xx`.
    static func timestamp(_ s: Substring) -> Double? {
        let parts = s.split(separator: ":", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count), parts.allSatisfy({ !$0.isEmpty }) else { return nil }
        func num(_ p: Substring) -> Double? {
            guard p.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }) else { return nil }
            return Double(p)
        }
        guard let a = num(parts[0]), let b = num(parts[1]) else { return nil }
        if parts.count == 2 { return a * 60 + b }
        guard let c = num(parts[2]) else { return nil }
        if parts[2].contains(".") || parts[1].contains(".") { return a * 3600 + b * 60 + c }  // h:mm:ss.xx
        return a * 60 + b + c / pow(10, Double(parts[2].count))                             // mm:ss:xx
    }

    /// Splits `<t>word <t>word <t>` into words. Text before the first stamp starts with the line;
    /// a final stamp with nothing after it is the end of the last word.
    private static func wordTags(in s: Substring) -> (String, [(text: String, start: Double, end: Double)], Double?) {
        guard s.contains("<") else { return (s.trimmingCharacters(in: .whitespaces), [], nil) }
        var pieces: [(start: Double?, text: String)] = [(nil, "")]
        var rest = s
        while let open = rest.firstIndex(of: "<") {
            pieces[pieces.count - 1].text += rest[..<open]
            guard let close = rest[open...].firstIndex(of: ">"),
                  let t = timestamp(rest[rest.index(after: open)..<close]) else {
                pieces[pieces.count - 1].text += "<"; rest = rest[rest.index(after: open)...]; continue
            }
            pieces.append((t, ""))
            rest = rest[rest.index(after: close)...]
        }
        pieces[pieces.count - 1].text += rest
        // Move leading spaces onto the previous token ("<t>I've<t> been" -> "I've " + "been").
        for i in pieces.indices.dropFirst() {
            let lead = pieces[i].text.prefix { $0 == " " }
            if !lead.isEmpty { pieces[i].text.removeFirst(lead.count); pieces[i - 1].text += lead }
        }
        var end: Double?
        if let last = pieces.last, last.start != nil, last.text.isEmpty { end = last.start; pieces.removeLast() }
        let timed = pieces.enumerated().compactMap { i, p -> (String, Double?)? in
            p.text.isEmpty && i == 0 ? nil : (p.text, p.start)
        }
        var words: [(text: String, start: Double, end: Double)] = []
        for (i, w) in timed.enumerated() {
            guard let st = w.1 else { continue }  // untimed lead text: timed by the line start later
            let next = i + 1 < timed.count ? timed[i + 1].1 : end
            words.append((w.0, st, next ?? st))
        }
        let text = timed.map(\.0).joined().trimmingCharacters(in: .whitespaces)
        if words.count < timed.count, let first = words.first {   // unstamped first word
            words.insert((timed[0].0, .nan, first.start), at: 0)
        }
        return (text, words, end)
    }
}

// MARK: LRCLIB Lyricsfile (YAML subset)

/// Reads the `lines:` section of an LRCLIB Lyricsfile: `- text:`, `start_ms:`, `end_ms:`,
/// `words: - text: / start_ms: (/ end_ms:)`. Not a general YAML parser: block style only,
/// plain / 'single' / "double" quoted scalars, which is all LRCLIB emits today.
enum Lyricsfile {
    static func parse(_ yaml: String) -> (lines: [TimedLine], instrumental: Bool) {
        var lines: [TimedLine] = []
        var instrumental = false
        var inLines = false, inWords = false
        for raw in yaml.split(whereSeparator: \.isNewline) {
            let indent = raw.prefix { $0 == " " }.count
            var body = raw.dropFirst(indent)
            if indent == 0 && !body.hasPrefix("- ") { inLines = body.hasPrefix("lines:"); inWords = false }
            if indent == 2, body.hasPrefix("instrumental:") { instrumental = body.hasSuffix("true") }
            guard inLines else { continue }
            let item = body.hasPrefix("- ")
            if item { body = body.dropFirst(2) }
            guard let colon = body.firstIndex(of: ":") else { continue }
            let key = body[..<colon]
            let value = scalar(body[body.index(after: colon)...])
            let level = indent + (item ? 2 : 0)   // 2 = line field, 4 = word field
            switch (level, key) {
            case (2, "text") where item:
                lines.append(TimedLine(start: 0, end: nil, text: value, words: [])); inWords = false
            case (2, "start_ms"): lines[lines.count - 1].start = (Double(value) ?? 0) / 1000
            case (2, "end_ms"): lines[lines.count - 1].end = Double(value).map { $0 / 1000 }
            case (2, "words"): inWords = true
            case (4, "text") where item && inWords && !lines.isEmpty:
                lines[lines.count - 1].words.append(LyricWord(text: value, start: 0, end: .nan))
            case (4, "start_ms") where inWords:
                lines[lines.count - 1].words[lines[lines.count - 1].words.count - 1].start = (Double(value) ?? 0) / 1000
            case (4, "end_ms") where inWords:
                let li = lines.count - 1
                lines[li].words[lines[li].words.count - 1].end = (Double(value) ?? .nan) / 1000
            default: break
            }
        }
        // Words carry only start_ms today: each word ends where the next begins, the last at the line end.
        for i in lines.indices where !lines[i].words.isEmpty {
            let w = lines[i].words
            for j in w.indices where w[j].end.isNaN {
                lines[i].words[j].end = j + 1 < w.count ? w[j + 1].start : (lines[i].end ?? w[j].start + 0.4)
            }
        }
        return (lines.sorted { $0.start < $1.start }, instrumental)
    }

    private static func scalar(_ s: Substring) -> String {
        let t = s.drop { $0 == " " }
        if t.first == "'", t.count >= 2, t.last == "'" {
            return String(t.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
        }
        if t.first == "\"", t.count >= 2, t.last == "\"" {
            var out = "", esc = false
            for c in t.dropFirst().dropLast() {
                if esc { out.append(c == "n" ? "\n" : c == "t" ? "\t" : c); esc = false }
                else if c == "\\" { esc = true } else { out.append(c) }
            }
            return out
        }
        return t.trimmingCharacters(in: .whitespaces)
    }
}

// MARK: LyricScreen additions

/// How precisely the lyrics are timed, for the status checklist.
enum LyricTiming: String, Sendable {
    case word       // per-word timings from the source
    case line       // per-line timings; word timings are estimated
    case none       // unsynced text, or nothing
}

extension Lyrics {
    static let empty = Lyrics(lines: [])

    var timing: LyricTiming {
        if lines.allSatisfy(\.isBreak) { return .none }
        return hasSourceWordTiming ? .word : .line
    }
}

extension LyricLine {
    /// The line as it should be displayed (no trailing space).
    var displayText: String { text.trimmingCharacters(in: .whitespaces) }
}

extension LyricWord {
    /// The word as it should be displayed (Lyricsfile words keep their trailing space).
    var display: String { text.trimmingCharacters(in: .whitespaces) }

    /// 0 before the word starts, 1 once it has been sung.
    func progress(at time: Double) -> Double {
        guard end > start else { return time >= start ? 1 : 0 }
        return min(max((time - start) / (end - start), 0), 1)
    }
}
