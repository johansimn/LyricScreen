import SwiftUI

/// Marks a run of a Text as lyric word `index`, so a TextRenderer can light it on its own.
struct WordTag: TextAttribute { let index: Int }

/// A whole lyric line as ONE Text (real shaping, kerning, wrapping, any font), each word lit by
/// a soft-edged wipe at song time t. Text is built white; colour comes from colorMultiply.
struct KaraokeRenderer: TextRenderer {
    var t: Double
    var words: [LyricWord]
    var base: RGBA
    var lit: RGBA
    var glow: Double = 0.6            // 0 disables the glow pass

    func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
        // One tinted context for every unsung paint and one for every finished word: a white tint
        // is plain opacity (a direct draw), any other colour goes through colorMultiply.
        var b = ctx
        Self.tint(&b, base)
        var done = ctx
        Self.tint(&done, lit)
        for line in layout {
            for run in line {
                guard let tag = run[WordTag.self], words.indices.contains(tag.index) else { ctx.draw(run); continue }
                let w = words[tag.index]
                let p = LyricsTimeline.progress(w, at: t)
                b.draw(run)
                guard p > 0 else { continue }
                // A finished word whose glow has faded: the wipe mask would be solid white over the
                // whole run, so skip the offscreen mask layer and draw it lit directly.
                if p >= 1, glow <= 0 || t >= w.end + 0.6 { done.draw(run); continue }

                let r = run.typographicBounds.rect.insetBy(dx: -2, dy: -4)
                var l = ctx
                // Soft wipe edge: a gradient mask 12 pt wide riding the progress point.
                let edge = r.minX + (r.width + 12) * p
                let halo = r.height * 0.5          // mask must cover the glow, or it is cut into a box
                l.clipToLayer { m in
                    m.fill(Path(r.insetBy(dx: -halo, dy: -halo)), with: .linearGradient(
                        Gradient(stops: [.init(color: .white, location: 0), .init(color: .clear, location: 1)]),
                        startPoint: CGPoint(x: edge - 12, y: 0), endPoint: CGPoint(x: edge, y: 0)))
                }
                if glow > 0, t < w.end + 0.6 {
                    let fade = 1 - smoothstep(w.end, w.end + 0.6, t)
                    l.addFilter(.shadow(color: lit.alpha(glow * fade).color, radius: r.height * 0.18))
                }
                Self.tint(&l, lit)
                l.draw(run)
            }
        }
    }

    private static func tint(_ g: inout GraphicsContext, _ c: RGBA) {
        if c.r == 1, c.g == 1, c.b == 1 {
            if c.a < 1 { g.opacity *= c.a }
        } else {
            g.addFilter(.colorMultiply(c.color))
        }
    }
}

extension Text {
    /// "word word word" with each word tagged, ready for KaraokeRenderer.
    static func karaoke(_ words: [LyricWord], font: Font) -> Text {
        var out = Text(verbatim: "")
        for (i, w) in words.enumerated() {
            let piece = Text(verbatim: w.text).customAttribute(WordTag(index: i))
            out = i == 0 ? piece : Text("\(out) \(piece)")
        }
        return out.font(font).foregroundStyle(.white)
    }
}
