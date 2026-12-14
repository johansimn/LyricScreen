import Foundation

enum LyricLanguage {
    private static let masks = try! NSRegularExpression(pattern: #"(?<![\p{L}\p{N}])[\p{L}*＊•●]+(?![\p{L}\p{N}])"#)
    private static let explicit = try! NSRegularExpression(
        pattern: #"(?<![\p{L}\p{N}])(?:motherfuck(?:er(?:s)?|ing|in)?|fuck(?:s|ed|ing|in|er(?:s)?)?|(?:bull)?shit(?:s|ty|ting|tin)?|bitch(?:es|ing|in)?|asshole(?:s)?|dickhead(?:s)?)(?![\p{L}\p{N}])"#,
        options: .caseInsensitive
    )
    private static let maskedWords = [
        "f*ck": "fuck", "f**k": "fuck", "f***": "fuck",
        "f*cked": "fucked", "f**ked": "fucked", "f***ed": "fucked",
        "f*cking": "fucking", "f**king": "fucking", "f***ing": "fucking",
        "f*ckin": "fuckin", "f**kin": "fuckin", "f***in": "fuckin",
        "motherf**ker": "motherfucker", "motherf***er": "motherfucker",
        "sh*t": "shit", "s**t": "shit", "sh**": "shit", "bullsh*t": "bullshit",
        "b*tch": "bitch", "b**ch": "bitch", "b*tches": "bitches",
        "a**hole": "asshole", "d*ck": "dick", "d*mn": "damn"
    ]

    static func hasExplicitWords(_ text: String) -> Bool {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return explicit.firstMatch(in: text, range: range) != nil
    }

    static func isCleanEdition(_ name: String) -> Bool {
        name.range(of: #"(?:[\(\[]\s*(?:clean(?: version| edit)?|censored|radio edit)\s*[\)\]]|\s+-\s+(?:clean(?: version| edit)?|censored|radio edit))\s*$"#,
                   options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Expand distinctive word masks only. Bare asterisks and unfamiliar masks stay as supplied.
    static func restore(_ text: String) -> String {
        guard text.contains(where: { "*＊•●".contains($0) }) else { return text }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        var result = text
        for match in masks.matches(in: text, range: range).reversed() {
            guard let range = Range(match.range, in: text) else { continue }
            let token = String(text[range])
            let key = String(token.lowercased().map { "＊•●".contains($0) ? "*" : $0 })
            guard let word = maskedWords[key] else { continue }
            let styled = token == token.uppercased() ? word.uppercased()
                : token.first?.isUppercase == true ? word.capitalized : word
            // The original UTF-16 range still refers to the same prefix after edits to its right.
            if let target = Range(match.range, in: result) { result.replaceSubrange(target, with: styled) }
        }
        return result
    }

    static func restore(_ lyrics: Lyrics) -> Lyrics {
        var restored = lyrics
        for i in restored.lines.indices {
            restored.lines[i].text = restore(restored.lines[i].text)
            for j in restored.lines[i].words.indices {
                restored.lines[i].words[j].text = restore(restored.lines[i].words[j].text)
            }
        }
        return restored
    }

    /// Restore wording from a matching transcript only where the surrounding timed line agrees.
    /// This also works when a clean transcript substitutes another word instead of masking it.
    static func repairing(_ lines: [TimedLine], with alternative: [TimedLine]) -> [TimedLine] {
        func tokens(_ text: String) -> [String] { text.split(whereSeparator: \.isWhitespace).map(String.init) }
        func key(_ word: String) -> String { word.lowercased().filter { $0.isLetter || $0.isNumber } }
        let candidates = alternative.filter { hasExplicitWords($0.text) }.map { ($0.start, tokens($0.text)) }
        return lines.map { original in
            let words = tokens(original.text)
            let normalized = words.map(key)
            guard words.count >= 4, original.words.isEmpty || original.words.map({ key($0.text) }) == normalized else { return original }
            var best: (distance: Double, words: [String], replacements: [Int])?
            for (time, alternate) in candidates where alternate.count == words.count {
                let distance = abs(time - original.start)
                guard distance <= 5, distance < (best?.distance ?? .infinity) else { continue }
                let replacements = words.indices.filter { normalized[$0] != key(alternate[$0]) }
                guard !replacements.isEmpty, replacements.count <= 2, words.count - replacements.count >= 3,
                      replacements.allSatisfy({ hasExplicitWords(alternate[$0]) && !hasExplicitWords(words[$0]) }) else { continue }
                best = (distance, alternate, replacements)
            }
            guard let best else { return original }
            var line = original
            var output = words
            for index in best.replacements {
                output[index] = best.words[index]
                if !line.words.isEmpty {
                    let tail = line.words[index].text.reversed().prefix(while: \.isWhitespace).reversed()
                    line.words[index].text = output[index] + String(tail)
                }
            }
            line.text = output.joined(separator: " ")
            return line
        }
    }
}
