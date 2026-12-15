import Foundation

/// Pure timing of the Liquid Glass lens (no geometry, no SwiftUI). `LiquidGlassFX` uses these rules
/// for the picture, and `tools/fxtest` checks them without a window, so ghosting or a cut-out leak
/// can be caught by a test.
enum LiquidGlassTiming {
    static let enter = 0.55, exit = 0.75
    /// The first word's glass grows in over this long before the word starts.
    static let leadIn = 0.5
    /// A later line's glass swells in on its first word as that line arrives.
    static let lineLead = 0.13
    /// The glide from the previous word to the next ends on the next word's start.
    static let glideMin = 0.16, glideMax = 0.44
    /// The first word's lens fades in over this part of its lead-in.
    static let firstFadeIn = 0.55
    /// Below this alpha the lens is treated as invisible.
    static let minAlpha = 0.002

    struct Line {
        let start: Double
        let end: Double
        /// Word start times, in order.
        let words: [Double]
    }

    struct Lens {
        let line: Int
        let word: Int
        /// First word of a line: the glass swells on this word with the line fade.
        let fresh: Bool
        /// First word of the song.
        let first: Bool
        let from: Double
        let T: Double
        /// 0...1 through the lens arrival.
        let travel: Double
        let alpha: Double
    }

    /// How long the lens takes to glide from the previous word (or swell in on a first word).
    @inline(__always) static func glide(_ prev: Double?, _ start: Double) -> Double {
        guard let prev else { return leadIn }
        return min(max((start - prev) * 0.55, glideMin), glideMax)
    }

    /// Opacity of one line at t, matching `EffectLayout.onStage` and `LineHandoff`.
    static func gate(_ line: Int, at t: Double, lines: [Line]) -> Double {
        guard lines.indices.contains(line) else { return 0 }
        let l = lines[line]
        return LineHandoff.show(lineStart: l.start, lineEnd: l.end, at: t, enter: enter, exit: exit)
    }

    /// The lens at t, or nil when it is invisible. Alpha follows the line it sits on, and a line's
    /// first word swells in on itself instead of gliding from the line before.
    static func lens(at t: Double, lines: [Line]) -> Lens? {
        var active: (line: Int, word: Int, T: Double, from: Double, first: Bool, fresh: Bool, prevLine: Int)?
        var activeFrom = -Double.infinity
        var prevStart: Double?
        var prevLine = 0
        var count = 0
        for (li, l) in lines.enumerated() {
            for (wi, start) in l.words.enumerated() {
                let fresh = wi == 0
                let T = fresh ? (count == 0 ? leadIn : lineLead) : glide(prevStart, start)
                let from = start - T
                if from <= t, from >= activeFrom {
                    activeFrom = from
                    active = (li, wi, T, from, count == 0, fresh, prevLine)
                }
                prevStart = start
                prevLine = li
                count += 1
            }
        }
        guard let a = active else { return nil }

        let u = min(max((t - a.from) / max(a.T, 0.001), 0), 1)
        let g = gate(a.line, at: t, lines: lines)
        let alpha: Double
        if a.first {
            alpha = LineHandoff.smooth(0, firstFadeIn, u) * g
        } else if a.fresh {
            alpha = g
        } else {
            let fromGate = gate(a.prevLine, at: t, lines: lines)
            alpha = min(max(fromGate + (g - fromGate) * LineHandoff.smooth(0, 1, u), 0), 1)
        }
        guard alpha > minAlpha else { return nil }
        return Lens(line: a.line, word: a.word, fresh: a.fresh, first: a.first, from: a.from, T: a.T,
                    travel: u, alpha: alpha)
    }

    /// Opacity of the base cut-out mask under the lens. It must stay fully opaque at every lens
    /// alpha, so the base word never shows through while the glass fades.
    @inline(__always) static func cutoutOpacity(lensAlpha: Double) -> Double { 1 }
}
