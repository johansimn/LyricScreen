import Foundation

/// Timed sample text used to preview the styles in settings and onboarding.
enum StyleSample {
    static let length = 32.0

    /// (start of line, words with their offsets from the line start)
    private static let script: [(Double, [(String, Double)])] = [
        (0.6, [("Style", 0), ("preview", 0.65)]),
        (4.4, [("See", 0), ("how", 0.5), ("the", 1.05), ("words", 1.7), ("move", 2.2)]),
        (8.2, [("Try", 0), ("another", 0.65), ("font", 1.55)]),
        (11.6, [("Choose", 0), ("a", 0.6), ("highlight", 1.0), ("color", 2.05)]),
        (15.4, [("Sample", 0), ("text", 0.65)]),
        (17.8, [("Adjust", 0), ("the", 0.65), ("text", 1.05), ("size", 1.6)]),
        (20.8, [("Pick", 0), ("a", 0.5), ("style", 0.8), ("for", 1.25), ("your", 1.6), ("lock", 1.85), ("screen", 2.25)]),
        (24.6, [("Pin", 0), ("your", 0.55), ("favorite", 1.0), ("styles", 1.95)]),
        (28.2, [("Open", 0), ("full", 0.65), ("screen", 1.2), ("for", 1.8), ("live", 2.1), ("lyrics", 2.5)]),
    ]

    static let lyrics: Lyrics = {
        var lines: [LyricLine] = []
        for (i, entry) in script.enumerated() {
            let (start, words) = entry
            let next = i + 1 < script.count ? script[i + 1].0 : length + script[0].0
            var timed: [LyricWord] = []
            for (j, w) in words.enumerated() {
                let s = start + w.1
                let e = j + 1 < words.count ? start + words[j + 1].1 - 0.04 : min(s + 0.7, next - 0.1)
                timed.append(LyricWord(text: w.0 + (j + 1 < words.count ? " " : ""), start: s, end: e))
            }
            lines.append(LyricLine(start: start, end: next, text: words.map(\.0).joined(separator: " "),
                                   words: timed, timing: .source))
        }
        return Lyrics(lines: lines, source: "Style preview")
    }()

    /// Loops the sample against the preview clock.
    static func time(at uptime: Double) -> Double {
        uptime.truncatingRemainder(dividingBy: length)
    }
}
