import SwiftUI
import AppKit

/// Visual: a poster stack of at most three words of the current line, centred as a group.
///
///   top     the word before last, shrunk and quiet
///   middle  the word just sung, the largest (about 2x), in the text colour
///   bottom  the word being sung: small, cut out of a skewed highlight slab that sweeps in
///
/// On every new word the stack shifts up one row: the slab word grows into the middle and drops
/// its slab, the middle word shrinks to the top, the top word drifts up, blurs and fades. A new line
/// clears the stack and its first word lands alone, big and slabbed, in the centre. Words carry a
/// small deterministic tilt and skew; words with an SF Symbol get it beside them, springing in.
///
/// Everything is a function of t: each word's row is a continuous "slot" value (0 bottom, 1 middle,
/// 2 top, 3 gone) built from the eased arrivals of the words after it, so fast words just overlap.
struct VisualStyle: LyricStyle {
    struct Word: Sendable {
        let text: String
        let start: Double, end: Double
        let width: Double              // at the drawing font size
        let symbol: String?
        let iconSide: Double           // -1 left, +1 right
        let tilt: Double               // radians
        let skew: Double               // horizontal shear
        let slabTilt: Double           // the slab's own extra rotation
        let sweep: Double              // -1 sweeps in from the left, +1 from the right
    }
    struct Line: Sendable {
        let words: [Word]
        let enter: Double              // first word's start - lead
        let exitAt: Double             // the stack clears: next line, a long gap, or the song's end
        let exitDur: Double
        let finalLine: Bool
    }
    struct Prepared: Sendable {
        let lines: [Line]
        let enters: [Double]
        let font: Font
        let fontSize: Double           // drawing size (= the middle row)
        let unit: Double               // base size
        let capHeight: Double, descent: Double   // at the drawing size
        let dots: [(Double, Double)]   // calm windows (intro, long gaps)
        let events: [Double]           // sorted: everything that starts motion
        let maxWidth: Double
        let reduceMotion: Bool
    }

    // Row sizes relative to the base size, by slot.
    static let bottom = 0.95, middle = 1.95, top = 0.8, gone = 0.6
    static let lead = 0.05
    static let busy = 1.0              // a word's springs (stack, icon) settle within this

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        // 52 pt base at sizeScale 1 on the full band. The stack is about 4.9 units tall.
        let fit = min(H / 560, W / 900, env.maxContentScale)
        var unit = 52 * Double(env.sizeScale) * fit
        unit = max(5, min(unit, H * 0.84 / 4.9))
        let fontSize = (unit * Self.middle).rounded()
        let ns = env.font.nsFont(size: fontSize)
        let matcher = SymbolMatcher()
        var lines: [Line] = []
        var dots: [(Double, Double)] = []
        var events: [Double] = []
        let all = tl.lines.filter { !$0.words.isEmpty }
        if let first = all.first?.words.first, first.start >= 2.5 { dots.append((0, first.start - Self.lead)) }

        for (li, line) in all.enumerated() {
            let symbols = matcher.symbols(for: line.words.map(\.text))
            var words: [Word] = []
            for (wi, w) in line.words.enumerated() {
                var rng = SeededRandom(env.seed, UInt64(li) << 16 | UInt64(wi))
                let sign: Double = (wi % 2 == 0 ? 1 : -1) * (rng.unit() < 0.8 ? 1 : -1)
                let deg = Double.pi / 180
                words.append(Word(text: w.text, start: w.start, end: w.end, width: measure(w.text, ns).width,
                                  symbol: symbols[wi], iconSide: rng.unit() < 0.5 ? -1 : 1,
                                  tilt: sign * rng.range(1.2, 3.6) * deg,
                                  skew: -sign * tan(rng.range(3, 8) * deg),
                                  slabTilt: rng.range(-1.6, 1.6) * deg,
                                  sweep: rng.unit() < 0.5 ? -1 : 1))
                events.append(w.start - Self.lead)
            }
            let lastEnd = line.words.last!.end
            let enter = line.words[0].start - Self.lead
            var exitAt: Double, exitDur: Double
            if li + 1 < all.count {
                let nextEnter = all[li + 1].words[0].start - Self.lead
                if nextEnter - lastEnd >= 3.5 {                  // instrumental: clear, then breathe
                    exitAt = lastEnd + 1.6; exitDur = 0.6
                    dots.append((exitAt + 0.3, nextEnter))
                } else {
                    exitAt = nextEnter - 0.16; exitDur = 0.32
                }
            } else {
                exitAt = lastEnd + 2.5; exitDur = 0.8
                // Finish clearing by the end of the song when it ends soon after the last word (the demo
                // loops at 32 s): otherwise the stack is still up when the song wraps and vanishes in one frame.
                let room = tl.duration - lastEnd
                if room > 0.3, room < 3.3 { exitDur = min(0.8, room); exitAt = tl.duration - exitDur }
            }
            exitAt = max(exitAt, enter + 0.05)
            lines.append(Line(words: words, enter: enter, exitAt: exitAt, exitDur: exitDur, finalLine: li + 1 == all.count))
            events.append(exitAt)
        }
        events += dots.map(\.0)
        return Prepared(lines: lines, enters: lines.map(\.enter), font: Font(ns as CTFont), fontSize: fontSize,
                        unit: unit, capHeight: ns.capHeight, descent: -ns.descender, dots: dots,
                        events: events.sorted(), maxWidth: W * 0.9, reduceMotion: env.reduceMotion)
    }

    // MARK: View

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas(rendersAsynchronously: false) { ctx, size in
            Self.draw(p, t: t, env: env, ctx: &ctx, size: size)
        }
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        guard let last = p.lines.last, t < last.exitAt + last.exitDur else { return .idle(until: nil) }
        let i = Self.lowerBound(p.events, t - Self.busy)
        if i < p.events.count, p.events[i] <= t { return .animating(fps: 120) }
        if p.dots.contains(where: { t >= $0.0 && t < $0.1 }) { return .animating(fps: env.reduceMotion ? 10 : 30) }
        let next = Self.lowerBound(p.events, t + 1e-6)
        return .idle(until: next < p.events.count ? p.events[next] : nil)
    }

    // MARK: Drawing

    /// A word placed for this frame.
    struct Placed {
        let word: Word
        let slot: Double
        let age: Double
        let first: Bool
        var cy: Double = 0
    }

    static func draw(_ p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext, size: CGSize) {
        let centre = CGPoint(x: size.width / 2, y: size.height / 2)
        // Calm windows: three breathing dots.
        for (a, b) in p.dots where t >= a && t < b {
            let k = smoothstep(a, a + 0.5, t) * (1 - smoothstep(b - 0.45, b - 0.05, t))
            drawDots(at: centre, unit: p.unit, t: t, alpha: k, env: env, ctx: &ctx)
        }
        let li = lowerBound(p.enters, t + 1e-9) - 1
        guard li >= 0 else { return }
        // The previous line may still be clearing while this one starts.
        if li > 0 { drawLine(p.lines[li - 1], p: p, t: t, env: env, centre: centre, ctx: &ctx) }
        drawLine(p.lines[li], p: p, t: t, env: env, centre: centre, ctx: &ctx)
    }

    static func drawLine(_ line: Line, p: Prepared, t: Double, env: StyleEnvironment, centre: CGPoint,
                         ctx: inout GraphicsContext) {
        guard t < line.exitAt + line.exitDur, t >= line.enter else { return }
        let rm = p.reduceMotion
        // Once the line is clearing, its stack freezes where it was.
        let tf = min(t, line.exitAt)
        let exitK = rm ? smoothstep(line.exitAt, line.exitAt + line.exitDur, t)
                       : Ease.inOutCubic((t - line.exitAt) / line.exitDur)

        // Which words are on stage, and their continuous slots.
        let words = line.words
        var k = -1
        for (i, w) in words.enumerated() where w.start - lead <= tf { k = i }
        guard k >= 0 else { return }
        func arrival(_ j: Int) -> Double {
            let age = tf - (words[j].start - lead)
            return rm ? smoothstep(0, 0.28, age) : settledSpring(age, response: 0.36, damping: 0.8)
        }
        var placed: [Placed] = []
        var slot = 0.0
        var j = k
        while j >= 0 && j >= k - 6 {
            if slot < 3 { placed.append(Placed(word: words[j], slot: slot, age: tf - (words[j].start - lead), first: j == 0)) }
            slot += arrival(j)
            j -= 1
        }
        placed.reverse()                                         // oldest (top) first

        // Stack layout: heights shrink to zero as words leave or before they arrive.
        let gap = p.unit * 0.12
        var heights: [Double] = [], presences: [Double] = []
        var total = 0.0
        for (n, pw) in placed.enumerated() {
            let sc = scale(pw.slot, first: pw.first)
            let slab = slabAmount(pw.slot)
            let h = (p.capHeight + p.descent * 0.55 + p.fontSize * 0.26 * slab) * sc * p.unit / p.fontSize
            let presence = (1 - smoothstep(2, 3, pw.slot)) * clamp01(arrivalPresence(pw.age, rm: rm))
            // The gap between two rows needs both of them: a row that is leaving (or not yet in) takes its gap
            // with it continuously, instead of the gap vanishing at once when the row drops off the stack.
            total += h * presence + (n > 0 ? gap * presence * presences[n - 1] : 0)
            heights.append(h * presence); presences.append(presence)
        }
        var y = centre.y - total / 2
        for n in placed.indices {
            placed[n].cy = y + heights[n] / 2
            y += heights[n] + (n + 1 < placed.count ? gap * presences[n + 1] * presences[n] : 0)
        }

        var g = ctx
        if exitK > 0 {
            g.opacity = (1 - exitK) * (1 - exitK)
            g.translateBy(x: 0, y: -p.unit * 3.2 * exitK)
            if !rm, exitK > 0.02 { g.addFilter(.blur(radius: p.unit * 0.22 * exitK)) }
        }
        // A soft scrim under the stack keeps it legible on bright wallpapers.
        let sw = min(p.maxWidth * 0.55, p.fontSize * 4.2), sh = max(total, p.unit * 2) * 0.95
        var s = g
        s.opacity *= smoothstep(line.enter, line.enter + 0.25, t)   // fades in with the first word, not at once
        s.translateBy(x: centre.x, y: centre.y)
        s.scaleBy(x: 1, y: sh / sw)
        s.fill(Path(CGRect(x: -sw, y: -sw, width: 2 * sw, height: 2 * sw)),
               with: .radialGradient(Gradient(colors: [.black.opacity(0.26), .black.opacity(0.10), .clear]),
                                     center: .zero, startRadius: 0, endRadius: sw))

        for pw in placed { drawWord(pw, p: p, t: t, env: env, centre: centre, ctx: &g) }
    }

    /// Row size by slot; a line's first word is already big when it lands alone.
    static func scale(_ s: Double, first: Bool) -> Double {
        let b0 = first ? middle : bottom
        if s <= 0 { return b0 }
        if s < 1 { return lerp(b0, middle, s) }
        if s < 2 { return lerp(middle, top, s - 1) }
        return lerp(top, gone, min(s - 2, 1.4))
    }
    static func slabAmount(_ s: Double) -> Double { 1 - smoothstep(0.02, 0.55, s) }
    static func arrivalPresence(_ age: Double, rm: Bool) -> Double {
        // Starts from rest (an out-cubic jolted the whole stack at full speed on the first frame of every word).
        rm ? smoothstep(0, 0.28, age) : settledSpring(age, response: 0.22, damping: 1, settle: 0.5)
    }

    static func drawWord(_ pw: Placed, p: Prepared, t: Double, env: StyleEnvironment, centre: CGPoint,
                         ctx: inout GraphicsContext) {
        let c = env.colors
        let w = pw.word
        let rm = p.reduceMotion
        let s = pw.slot
        let leave = smoothstep(2, 3, s)
        guard leave < 0.995, pw.age > 0 else { return }
        let slab = slabAmount(s)
        var fs = scale(s, first: pw.first) * p.unit / p.fontSize          // drawing-size -> on-screen

        // Icon: springs in after the slab, sits left or right of the word.
        var iconText: GraphicsContext.ResolvedText?
        var iconW = 0.0
        let iconAge = pw.age - 0.08
        let iconOn = iconAge <= 0 ? 0 : (rm ? smoothstep(0, 0.3, iconAge) : settledSpring(iconAge, response: 0.5, damping: 0.5))
        let iconGap = p.fontSize * (0.14 + 0.16 * slab)
        if let name = w.symbol {
            let icon = Text(Image(systemName: name).symbolRenderingMode(.hierarchical))
                .font(.system(size: p.fontSize * 0.74, weight: .bold))
            var r = ctx.resolve(icon)
            r.shading = .color(c.highlight.color)
            iconW = r.measure(in: CGSize(width: 1e5, height: 1e5)).width
            iconText = r
        }
        let iconSpace = iconText == nil ? 0 : (iconW + iconGap) * min(1, iconOn)
        let unitWidth = w.width + 2 * p.fontSize * 0.16 * slab + iconSpace
        fs = min(fs, p.maxWidth / max(unitWidth, 1))

        // Entry: the slab wipes in from one side while the word slides and rotates into place.
        let enter = rm ? 1 : settledSpring(pw.age, response: 0.34, damping: 0.72)
        let reveal = rm ? smoothstep(0, 0.2, pw.age) : Ease.outCubic(pw.age / 0.2)
        let slideX = rm ? 0 : w.sweep * p.unit * 1.1 * (1 - enter)
        let spin = rm ? 0 : w.sweep * 0.13 * (1 - enter)

        var g = ctx
        // Multiply, never assign: assigning drops the line's exit fade, so a clearing stack used to stay fully
        // opaque (only blurred) and then vanish in a single frame.
        g.opacity *= (1 - leave) * smoothstep(0, 0.06, pw.age)
        if leave > 0.01, !rm { g.addFilter(.blur(radius: p.unit * 0.3 * leave)) }
        let cx = centre.x - w.iconSide * iconSpace / 2 * fs + slideX
        g.translateBy(x: cx, y: pw.cy - p.unit * 0.9 * leave)
        g.rotate(by: .radians(w.tilt + spin))
        g.scaleBy(x: fs, y: fs)

        // Word frame (drawing units): visual centre at 0, baseline at +capHeight/2.
        var text = g.resolve(Text(verbatim: w.text).font(p.font))
        let tsize = text.measure(in: CGSize(width: 1e5, height: 1e5))
        let baseline = text.firstBaseline(in: tsize)
        let textRect = CGRect(x: -tsize.width / 2, y: p.capHeight / 2 - baseline, width: tsize.width, height: tsize.height)
        let shear = CGAffineTransform(a: 1, b: 0, c: w.skew, d: 1, tx: 0, ty: 0)

        if let icon = iconText, iconOn > 0.001 {
            var gi = g
            let ix = w.iconSide * (w.width / 2 + iconGap + iconW / 2)
            gi.translateBy(x: ix, y: 0)
            gi.scaleBy(x: iconOn, y: iconOn)
            if !rm { gi.rotate(by: .radians(-w.iconSide * 0.6 * (1 - iconOn))) }
            gi.opacity *= clamp01(iconOn * 3)
            gi.draw(icon, at: .zero, anchor: .center)
        }

        // The slab, with the word knocked out of it, then the word in `secondary` on top.
        let padX = p.fontSize * 0.16, padY = p.fontSize * 0.11
        let slabRect = CGRect(x: -w.width / 2 - padX, y: -p.capHeight / 2 - padY,
                              width: w.width + 2 * padX, height: p.capHeight + p.descent * 0.85 + padY * 1.5)
        var clip: CGRect?
        if reveal < 1 {
            let wv = slabRect.width * 1.3 * reveal
            clip = w.sweep < 0 ? CGRect(x: slabRect.minX - slabRect.width * 0.15, y: -p.fontSize, width: wv, height: p.fontSize * 2)
                               : CGRect(x: slabRect.maxX + slabRect.width * 0.15 - wv, y: -p.fontSize, width: wv, height: p.fontSize * 2)
        }
        var gw = g
        if let clip { gw.clip(to: Path(clip)) }
        if slab > 0.005 {
            // Dropping the slab wipes it away in the direction it came in.
            var kept = slabRect
            if slab < 1 {
                let cut = slabRect.width * (1 - slab)
                kept = w.sweep < 0 ? CGRect(x: slabRect.minX + cut, y: slabRect.minY, width: slabRect.width - cut, height: slabRect.height)
                                   : CGRect(x: slabRect.minX, y: slabRect.minY, width: slabRect.width - cut, height: slabRect.height)
            }
            let slabPath = Path(kept)
                .applying(CGAffineTransform(rotationAngle: w.slabTilt))
                .applying(shear)
            gw.drawLayer { l in
                l.fill(slabPath, with: .color(c.highlight.color))
                l.blendMode = .destinationOut
                l.concatenate(shear)
                l.draw(text, in: textRect)
            }
        }
        let quiet = smoothstep(1.1, 2, s)
        let col = c.secondary.mix(c.text, 1 - slab).mix(c.secondary, 0.35 * quiet)
        text.shading = .color(col.color)
        gw.concatenate(shear)
        gw.draw(text, in: textRect)
    }

    static func drawDots(at centre: CGPoint, unit: Double, t: Double, alpha: Double, env: StyleEnvironment,
                         ctx: inout GraphicsContext) {
        guard alpha > 0.005 else { return }
        for k in 0..<3 {
            let breathe = env.reduceMotion ? 0.5 : 0.5 + 0.5 * sin(2 * Double.pi * t / 1.8 - Double(k) * 0.9)
            let r = unit * (0.11 + 0.04 * breathe)
            let x = centre.x + Double(k - 1) * unit * 0.62
            softDot(CGPoint(x: x, y: centre.y), r: r, color: env.colors.text.alpha(alpha * (0.4 + 0.5 * breathe)), ctx: &ctx)
        }
    }

    /// A round dot as a radial gradient on a square. (Solid-filled ellipse paths are rasterised
    /// slightly differently once SwiftUI starts caching them, which breaks frame-exact determinism.)
    static func softDot(_ c: CGPoint, r: Double, color: RGBA, ctx: inout GraphicsContext) {
        let edge = r * 1.15
        ctx.fill(Path(CGRect(x: c.x - edge, y: c.y - edge, width: 2 * edge, height: 2 * edge)),
                 with: .radialGradient(Gradient(stops: [.init(color: color.color, location: 0),
                                                        .init(color: color.color, location: 0.8),
                                                        .init(color: color.alpha(0).color, location: 1)]),
                                       center: c, startRadius: 0, endRadius: edge))
    }

    static func lowerBound(_ a: [Double], _ x: Double) -> Int {
        var lo = 0, hi = a.count
        while lo < hi { let m = (lo + hi) / 2; if a[m] < x { lo = m + 1 } else { hi = m } }
        return lo
    }
}

/// Ease.spring that lands exactly on 1 by `settle` seconds. A closed-form damped spring never stops:
/// its tail keeps oscillating (by far less than a pixel) for many seconds, and text drawn at a resting
/// position that sits on a pixel boundary then flips by a whole pixel at every zero crossing (every
/// 0.3 s here) long after demand() has gone idle. The leftover oscillation is faded out smoothly instead.
fileprivate func settledSpring(_ age: Double, response: Double, damping: Double, settle: Double = 0.9) -> Double {
    guard age < settle else { return 1 }
    let s = Ease.spring(age, response: response, damping: damping)
    return 1 - (1 - s) * (1 - smoothstep(settle * 0.6, settle, age))
}
