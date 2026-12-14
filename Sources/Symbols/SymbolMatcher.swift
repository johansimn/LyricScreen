import Foundation
import NaturalLanguage

/// Word -> SF Symbol for the Visual styles.
///
/// Pipeline per line (run once per song in prepare(), off the main thread):
///   1. normalise each token (curly quotes, "lovin'" -> "loving", "gonna" -> "going", punctuation)
///   2. tag the whole normalised line with NLTagger [.lemma, .lexicalClass] (context fixes POS)
///   3. match curated exclamations, then skip function words by lexical class for the general table
///   4. look up: two-word phrase -> "lemma|pos" -> lemma -> surface form -> suffix-stripped stem
///   5. never repeat the same symbol on adjacent words
/// The lexicon is curated by hand; every entry is verified to exist and to ship in macOS <= 26.0
/// (Tests/symbolcheck.swift reads CoreGlyphs' name_availability.plist).
struct SymbolMatcher: Sendable {
    func symbols(for words: [String]) -> [String?] {
        let normal = words.map(Self.normalise)
        let line = normal.joined(separator: " ")
        var ranges: [Range<String.Index>] = []
        var idx = line.startIndex
        for w in normal {
            let end = line.index(idx, offsetBy: w.count)
            ranges.append(idx..<end)
            idx = end < line.endIndex ? line.index(after: end) : end
        }
        let tagger = NLTagger(tagSchemes: [.lemma, .lexicalClass])
        tagger.string = line
        let lang = NLLanguageRecognizer.dominantLanguage(for: line)
        // Lemmas are only good for languages NLTagger supports; otherwise surface forms only.
        if let lang { tagger.setLanguage(lang, range: line.startIndex..<line.endIndex) }

        var out: [String?] = Array(repeating: nil, count: words.count)
        var lemmas: [String] = []
        var classes: [NLTag?] = []
        for (i, r) in ranges.enumerated() {
            guard !r.isEmpty, let first = normal[i].first(where: \.isLetter) else {
                lemmas.append(normal[i]); classes.append(nil); continue
            }
            _ = first
            let pos = r.lowerBound
            let lemma = Self.irregular[normal[i]]
                ?? tagger.tag(at: pos, unit: .word, scheme: .lemma).0?.rawValue.lowercased() ?? normal[i]
            lemmas.append(lemma)
            classes.append(tagger.tag(at: pos, unit: .word, scheme: .lexicalClass).0)
        }
        var i = 0
        while i < words.count {
            // Two-word phrases first ("broken heart", "shooting star").
            if i + 1 < words.count {
                let key2 = "\(lemmas[i]) \(lemmas[i + 1])", surf2 = "\(normal[i]) \(normal[i + 1])"
                if let s = Self.phrases[surf2] ?? Self.phrases[key2] {
                    out[i + 1] = s; i += 2; continue
                }
            }
            if let explicit = SymbolLexicon.explicit[normal[i]] ?? SymbolLexicon.explicit[Self.censoredForm(words[i])] {
                if i == 0 || out[i - 1] != explicit { out[i] = explicit }
            } else if let cls = classes[i], Self.contentClasses.contains(cls) {
                let suffix = cls == .noun ? "|n" : cls == .verb ? "|v" : cls == .adjective ? "|a" : ""
                let hit = SymbolLexicon.table[lemmas[i] + suffix]
                    ?? SymbolLexicon.table[lemmas[i]]
                    ?? SymbolLexicon.table[normal[i]]
                    ?? SymbolLexicon.table[Self.stem(normal[i])]
                if let hit, hit != "-", !(i > 0 && out[i - 1] == hit) { out[i] = hit }
            }
            i += 1
        }
        return out
    }

    // Adverbs are allowed because the lexicon only lists the pictorial ones (home, tonight, forever).
    static let contentClasses: Set<NLTag> = [.noun, .verb, .adjective, .adverb, .interjection, .otherWord]

    /// NLTagger misses some irregular past tenses out of context ("broke" -> "brake", "fell" -> "fell").
    static let irregular: [String: String] = [
        "broke": "break", "fell": "fall", "fallen": "fall", "ran": "run", "sang": "sing", "sung": "sing",
        "flew": "fly", "flown": "fly", "drove": "drive", "rode": "ride", "wrote": "write", "spoke": "speak",
        "saw": "see", "seen": "see", "froze": "freeze", "woke": "wake", "swam": "swim", "lit": "light",
        "burnt": "burn", "dreamt": "dream", "slept": "sleep", "wept": "cry", "heard": "hear", "told": "tell",
    ]

    static func normalise(_ raw: String) -> String {
        var s = raw.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
        s = s.trimmingCharacters(in: CharacterSet.letters.union(.decimalDigits).union(CharacterSet(charactersIn: "'")).inverted)
        if let full = slang[s] { return full }
        if s.hasSuffix("in'"), s.count > 4 { s = String(s.dropLast()) + "g" }      // lovin' -> loving
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: "'"))
        return s
    }

    /// Keep censor marks only for symbol lookup. The rendered lyric still uses the source word.
    private static func censoredForm(_ raw: String) -> String {
        let characters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "*"))
        return raw.lowercased()
            .replacingOccurrences(of: "•", with: "*")
            .replacingOccurrences(of: "＊", with: "*")
            .trimmingCharacters(in: characters.inverted)
    }

    static let slang: [String: String] = [
        "gonna": "going", "wanna": "want", "gotta": "got", "tryna": "trying", "'cause": "because",
        "cause": "because", "'til": "until", "till": "until", "ya": "you", "'em": "them", "'round": "around",
        "lil": "little", "nothin'": "nothing", "somethin'": "something", "ol'": "old", "o'": "of",
    ]

    /// Fallback when NLTagger has no lemma (other languages, rare words): crude English stemming.
    static func stem(_ w: String) -> String {
        if w.hasSuffix("ies"), w.count > 4 { return String(w.dropLast(3)) + "y" }
        if w.hasSuffix("ing"), w.count > 5 {
            let s = String(w.dropLast(3))
            if let l = s.last, s.count > 2, s.dropLast().last == l { return String(s.dropLast()) }   // running -> run
            return s
        }
        if w.hasSuffix("ed"), w.count > 4 { return String(w.dropLast(2)) }
        if w.hasSuffix("s"), !w.hasSuffix("ss"), w.count > 3 { return String(w.dropLast()) }
        return w
    }

    static let phrases: [String: String] = [
        "broken heart": "heart.slash.fill", "shooting star": "sparkle", "falling star": "sparkle",
        "full moon": "moon.circle.fill", "new york": "building.2.fill", "phone call": "phone.fill",
        "ice cream": "birthday.cake.fill", "red light": "light.beacon.max.fill",
        "time machine": "clock.arrow.circlepath", "paper plane": "paperplane.fill",
    ]
}
