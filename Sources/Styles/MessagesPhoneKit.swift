import SwiftUI
import AppKit

/// Shared kit for the Phone Screens family (Messages, Money, Map, Notifications).
///
/// These styles ignore the user's lyric colours and font: each has its own fixed palette and uses
/// the system font. Text is laid out word by word once in prepare() (CoreText measuring, greedy
/// wrapping, shrink-to-fit for long lines) and painted in a Canvas, so every word can be placed,
/// scaled and lit on its own while a frame stays a handful of draw calls.
enum PhoneKit {
    /// 1 unit = 1 pt on the full lock-screen band (about 1512 x 560); the window preview and the
    /// small tiles scale everything down together, so each size is the same composition.
    static func unit(_ env: StyleEnvironment) -> CGFloat {
        max(min(env.canvas.height / 560, env.canvas.width / 780, env.maxContentScale), 0.12)
    }

    static func rgba(_ hex: UInt32, _ a: Double = 1) -> RGBA {
        RGBA(Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255, a)
    }
    static func color(_ hex: UInt32, _ a: Double = 1) -> Color { rgba(hex, a).color }

    static func nsFont(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        NSFont.systemFont(ofSize: max(size, 1), weight: weight)
    }
    static func font(_ size: CGFloat, _ weight: NSFont.Weight) -> Font { Font(nsFont(size, weight) as CTFont) }

    /// Ease for things that MOVE (scrolls, slides, growth): starts from rest (no velocity jump when
    /// the motion begins), rises quickly and lands at rest. The spring ends with zero slope.
    static func glide(_ u: Double) -> Double {
        let x = clamp01(u)
        guard x < 1 else { return 1 }
        let a = 6.0
        let end = exp(-a)
        let correction = a * a * end * x * x * (x - 1)
        return (1 - (1 + a * x) * exp(-a * x) - correction) / (1 - (1 + a) * end)
    }

    // MARK: - Word layout

    struct Word: Sendable {
        let text: String
        let start: Double, end: Double
        let x: CGFloat              // left edge inside the paragraph
        let w: CGFloat
        let row: Int
    }
    struct Row: Sendable {
        let text: String
        let width: CGFloat
        let first: Int, last: Int   // word indices, inclusive
    }

    /// A lyric line wrapped into rows, every word with its own box.
    struct Para: Sendable {
        let words: [Word]
        let rows: [Row]
        let font: Font
        let size: CGFloat
        let lineHeight: CGFloat
        let width: CGFloat
        var height: CGFloat { CGFloat(rows.count) * lineHeight }

        /// Bounding size of the first k words (k = 1...count): the paragraph as it is typed.
        func grown(_ k: Int) -> CGSize {
            guard k > 0, !words.isEmpty else { return .zero }
            let last = words[min(k, words.count) - 1]
            var w = last.x + last.w
            for r in rows.prefix(last.row) { w = max(w, r.width) }
            return CGSize(width: w, height: CGFloat(last.row + 1) * lineHeight)
        }
        func center(_ i: Int) -> CGPoint {
            let w = words[i]
            return CGPoint(x: w.x + w.w / 2, y: (CGFloat(w.row) + 0.5) * lineHeight)
        }
    }

    /// Greedy wrap at `size`; if the line needs more than `maxRows` rows (or one word is wider than
    /// the box) the size steps down to `minScale` of itself. Past that, rows simply keep coming.
    static func layout(_ words: [LyricWord], size: CGFloat, weight: NSFont.Weight, maxWidth: CGFloat,
                       maxRows: Int, minScale: CGFloat = 0.62, leading: CGFloat = 1.2) -> Para {
        var s = size
        while true {
            let ns = nsFont(s, weight)
            let space = measure(" ", ns).width
            let widths = words.map { measure($0.text, ns).width }
            var placed: [Word] = []
            var rows: [Row] = []
            var rowFirst = 0, x: CGFloat = 0
            func closeRow(_ last: Int) {
                guard last >= rowFirst else { return }
                rows.append(Row(text: words[rowFirst...last].map(\.text).joined(separator: " "),
                                width: placed[last].x + placed[last].w, first: rowFirst, last: last))
            }
            for (i, w) in words.enumerated() {
                var wx = i == rowFirst ? 0 : x + space
                if i > rowFirst, wx + widths[i] > maxWidth {
                    closeRow(i - 1)
                    rowFirst = i
                    wx = 0
                }
                placed.append(Word(text: w.text, start: w.start, end: w.end, x: wx, w: widths[i], row: rows.count))
                x = wx + widths[i]
            }
            closeRow(words.count - 1)
            let widest = widths.max() ?? 0
            let fits = rows.count <= maxRows && widest <= maxWidth
            if fits || (s <= size * minScale + 0.01 && widest <= maxWidth) || s <= size * 0.3 {
                return Para(words: placed, rows: rows, font: Font(ns as CTFont), size: s,
                            lineHeight: (s * leading).rounded(), width: rows.map(\.width).max() ?? 0)
            }
            // One unbreakable word wider than the box: shrink until it fits, past minScale if need be.
            s = widest > maxWidth ? max(min(s * 0.93, s * maxWidth / widest * 0.99), size * 0.3) : max(s * 0.93, size * minScale)
        }
    }

    /// Fits `text` on one row at `font` within `maxWidth`, adding an ellipsis when it has to cut.
    static func truncate(_ text: String, _ font: NSFont, _ maxWidth: CGFloat) -> String {
        if measure(text, font).width <= maxWidth { return text }
        var words = text.split(separator: " ").map(String.init)
        while words.count > 1 {
            words.removeLast()
            let s = words.joined(separator: " ") + "…"
            if measure(s, font).width <= maxWidth { return s }
        }
        var chars = Array(words.first ?? "")
        while chars.count > 1 {
            chars.removeLast()
            let s = String(chars) + "…"
            if measure(s, font).width <= maxWidth { return s }
        }
        return "…"
    }

    // MARK: - Karaoke painting

    /// Colours of a lyric paragraph: not yet sung, sung, and being sung (with a short afterglow).
    struct Ink {
        var dim: Color
        var lit: Color
        var hot: AnyShapeStyle
    }

    /// Paints `p` with its top-left at `origin`. Rows that are wholly unsung or wholly settled are
    /// one Text each; only rows with a word in flight are drawn word by word, and only the word
    /// being sung pays for the soft-edged wipe layer.
    static func paint(_ p: Para, in ctx: inout GraphicsContext, at origin: CGPoint, t: Double, ink: Ink,
                      afterglow: Double = 0.5) {
        let lh = p.lineHeight
        for (ri, row) in p.rows.enumerated() {
            let y = origin.y + (CGFloat(ri) + 0.5) * lh
            let first = p.words[row.first], last = p.words[row.last]
            if t >= last.end + afterglow {
                ctx.draw(Text(verbatim: row.text).font(p.font).foregroundStyle(ink.lit), at: CGPoint(x: origin.x, y: y), anchor: .leading)
                continue
            }
            if t < first.start {
                ctx.draw(Text(verbatim: row.text).font(p.font).foregroundStyle(ink.dim), at: CGPoint(x: origin.x, y: y), anchor: .leading)
                continue
            }
            for i in row.first...row.last {
                let w = p.words[i]
                let pt = CGPoint(x: origin.x + w.x, y: y)
                let base = Text(verbatim: w.text).font(p.font)
                if t < w.start {
                    ctx.draw(base.foregroundStyle(ink.dim), at: pt, anchor: .leading)
                } else if t >= w.end {
                    ctx.draw(base.foregroundStyle(ink.lit), at: pt, anchor: .leading)
                    if t < w.end + afterglow {
                        var g = ctx
                        g.opacity = 1 - smoothstep(w.end, w.end + afterglow, t)
                        g.draw(base.foregroundStyle(ink.hot), at: pt, anchor: .leading)
                    }
                } else {
                    ctx.draw(base.foregroundStyle(ink.dim), at: pt, anchor: .leading)
                    let pr = LyricsTimeline.progress(LyricWord(text: w.text, start: w.start, end: w.end), at: t)
                    let soft = max(lh * 0.22, 2)
                    let edge = pt.x + (w.w + soft) * pr
                    var g = ctx
                    g.clipToLayer { m in
                        m.fill(Path(CGRect(x: pt.x - soft, y: y - lh, width: w.w + 3 * soft, height: 2 * lh)),
                               with: .linearGradient(Gradient(colors: [.white, .clear]),
                                                     startPoint: CGPoint(x: edge - soft, y: y), endPoint: CGPoint(x: edge, y: y)))
                    }
                    g.draw(base.foregroundStyle(ink.hot), at: pt, anchor: .leading)
                }
            }
        }
    }

    /// Three softly pulsing dots centred at `c` (typing / waiting indicator).
    static func dots(_ ctx: inout GraphicsContext, at c: CGPoint, radius r: CGFloat, color: Color, t: Double, motion: Bool) {
        for k in 0..<3 {
            let phase = motion ? t * 2 * Double.pi / 1.3 - Double(k) * 0.75 : 0
            let v = motion ? 0.5 + 0.5 * sin(phase) : 0.6
            let rr = r * (0.82 + 0.18 * v)
            let x = c.x + CGFloat(k - 1) * r * 2.9
            let y = c.y - (motion ? r * 0.35 * v : 0)
            var g = ctx
            g.opacity = 0.35 + 0.65 * v
            g.fill(Path(ellipseIn: CGRect(x: x - rr, y: y - rr, width: 2 * rr, height: 2 * rr)), with: .color(color))
        }
    }

    // MARK: - Frame demand

    /// Busy windows of a song, flattened once in prepare(): at any t the stage either animates at
    /// the highest rate any window asks for, or sleeps until the next window opens.
    struct Schedule: Sendable {
        private let starts: [Double]
        private let ends: [Double]
        private let fps: [Float]

        init(_ windows: [(Double, Double, Float)]) {
            var events: [(Double, Int, Float)] = []
            for (a, b, f) in windows where b > a { events.append((a, 1, f)); events.append((b, -1, f)) }
            events.sort { $0.0 < $1.0 }
            var active: [Float: Int] = [:]
            var s: [Double] = [], e: [Double] = [], r: [Float] = []
            var i = 0
            while i < events.count {
                let time = events[i].0
                while i < events.count, events[i].0 == time {
                    active[events[i].2, default: 0] += events[i].1
                    i += 1
                }
                guard i < events.count else { break }
                let next = events[i].0
                let rate = active.filter { $0.value > 0 }.keys.max()
                if let rate {
                    if let lastEnd = e.last, lastEnd == time, r.last == rate { e[e.count - 1] = next }
                    else { s.append(time); e.append(next); r.append(rate) }
                }
            }
            starts = s; ends = e; fps = r
        }

        func demand(at t: Double) -> FrameDemand {
            var lo = 0, hi = starts.count
            while lo < hi { let m = (lo + hi) / 2; if starts[m] <= t { lo = m + 1 } else { hi = m } }
            let i = lo - 1
            if i >= 0, t < ends[i] { return .animating(fps: fps[i]) }
            return .idle(until: lo < starts.count ? starts[lo] : nil)
        }
    }

    static func lastIndex(_ a: [Double], atOrBefore t: Double) -> Int {
        var lo = 0, hi = a.count
        while lo < hi { let m = (lo + hi) / 2; if a[m] <= t { lo = m + 1 } else { hi = m } }
        return lo - 1
    }

    /// "11:42 PM"-style clock text from minutes after midnight.
    static func clock(_ minutes: Int) -> String {
        let m = ((minutes % 1440) + 1440) % 1440
        let h24 = m / 60, mm = m % 60
        let h12 = h24 % 12 == 0 ? 12 : h24 % 12
        return String(format: "%d:%02d %@", h12, mm, h24 < 12 ? "AM" : "PM")
    }
}
