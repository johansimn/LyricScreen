import SwiftUI
import AppKit
import CoreText

/// The Visualizers family: thirteen effects that share one layout (lines wrapped and measured once,
/// word outlines and dot samples where an effect needs them) and one timing model (spans of motion
/// for demand()). Every effect is drawn in a single Canvas as a pure function of song time.
enum EffectKind: String, Sendable, CaseIterable {
    case aurora, ink, neon, matrix, vinyl, stardust, prism, rain, orbit, scope
    case liquidGlass, halo, spatial
}

struct EWord: Sendable {
    let text: String
    let start: Double
    let end: Double
    let width: Double
    /// Left edge, relative to the centre of its row.
    let x: Double
    let row: Int
}

struct ELine: Sendable {
    let index: Int
    let start: Double
    /// When the line stops being current: the next line's start, or a beat after its last word
    /// when an instrumental gap follows.
    let end: Double
    let lastWordEnd: Double
    let words: [EWord]
    let rows: Int
}

/// A word as vector shapes, origin at its left edge on its vertical centre, in points:
///   glyphs  the letter outlines. Every effect draws words from these instead of laying out text
///           each frame: shapes move, rotate and scale at sub-pixel precision (text glyphs snap to
///           whole pixels, so slow motion steps), stay crisp at any scale, and cost no shaping.
///   dots    the word sampled on a dot grid (Dot Matrix, Stardust), with the dot centres in points.
struct WordShape: @unchecked Sendable {
    let glyphs: Path
    let dots: Path
    let points: [CGPoint]
    /// Each letter on its own, with its horizontal extent (for letter-by-letter lighting).
    let letters: [Letter]
}

struct Letter: @unchecked Sendable {
    let path: Path
    let x0: Double
    let x1: Double
    var mid: Double { (x0 + x1) / 2 }
}

struct EffectSpan: Sendable { let from: Double; let to: Double; let fps: Float }

struct EffectLayout: Sendable {
    let kind: EffectKind
    let lines: [ELine]
    let font: Font
    let fontSize: Double
    let ascent: Double
    let descent: Double
    let lineHeight: Double
    let unit: Double
    let size: CGSize
    let seed: UInt64
    let duration: Double
    /// Per line, per word (only for effects that use them).
    let shapes: [[WordShape]]
    /// Per line: the unlit board of dots (Dot Matrix).
    let boards: [WordShape]
    let spans: [EffectSpan]
    /// Prebuilt line timing for Liquid Glass, so its lens does not rebuild the whole song every frame.
    let lensLines: [LiquidGlassTiming.Line]

    var W: Double { size.width }
    var H: Double { size.height }

    /// Index of the line on stage at t (lines take the stage `lead` seconds early), or -1.
    func line(at t: Double, lead: Double = 0) -> Int {
        var lo = 0, hi = lines.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if lines[mid].start - lead <= t { lo = mid + 1 } else { hi = mid }
        }
        return lo - 1
    }

    /// Centre of a row of a line, block centred at `cy`.
    func rowY(_ line: ELine, _ row: Int, cy: Double) -> Double {
        cy + (Double(row) - Double(line.rows - 1) / 2) * lineHeight
    }

    /// The word's left edge and vertical centre with its line centred at (cx, cy).
    func origin(_ line: ELine, _ w: EWord, cx: Double, cy: Double) -> CGPoint {
        CGPoint(x: cx + w.x, y: rowY(line, w.row, cy: cy))
    }

    func text(_ s: String, _ color: RGBA) -> Text {
        Text(verbatim: s).font(font).foregroundColor(color.color)
    }
}

// MARK: - Building

enum EffectBuilder {
    struct Options {
        var baseSize = 46.0
        var wrap = 0.78           // fraction of the width a row may take
        var lineSpacing = 1.22
        var dotPitch: Double?     // Dot Matrix / Stardust: dot spacing as a fraction of the font size
        var rounded = false       // SF Rounded Heavy (Neon tubes) instead of the chosen font
        var board = false         // Dot Matrix
        var weight: NSFont.Weight = .bold
        var postScriptFont: String? = nil
    }

    static func build(_ kind: EffectKind, _ tl: LyricsTimeline, env: StyleEnvironment, options o: Options,
                      spans: (EffectLayoutDraft) -> [EffectSpan]) -> EffectLayout {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let unit = max(min(W / 1512, H / 560, Double(env.maxContentScale)), 0.16)
        let fontSize = max(7, (o.baseSize * unit * Double(env.sizeScale)).rounded())
        let ns: NSFont = {
            if let ps = o.postScriptFont, env.font == .sfPro,
               let custom = NSFont(name: ps, size: fontSize) {
                return custom
            }
            if o.rounded {
                let heavy = NSFont.systemFont(ofSize: fontSize, weight: o.weight == .bold ? .heavy : o.weight)
                return heavy.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: fontSize) } ?? heavy
            }
            if o.weight != .bold {
                switch env.font {
                case .sfPro:
                    return .systemFont(ofSize: fontSize, weight: o.weight)
                case .sfRounded:
                    let f = NSFont.systemFont(ofSize: fontSize, weight: o.weight)
                    return f.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: fontSize) } ?? f
                case .newYork:
                    let f = NSFont.systemFont(ofSize: fontSize, weight: o.weight)
                    return f.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: fontSize) } ?? f
                default:
                    return env.font.nsFont(size: fontSize, bold: true)
                }
            }
            return env.font.nsFont(size: fontSize)
        }()
        let ascent = Double(ns.ascender), descent = Double(-ns.descender)
        let space = measure(" ", ns).width
        let maxRow = W * o.wrap

        var lines: [ELine] = []
        for (li, line) in tl.lines.enumerated() {
            let widths = line.words.map { Double(measure($0.text, ns).width) }
            // Greedy wrap, then centre each row.
            var rows: [[Int]] = [[]]
            var rowW = 0.0
            for (i, w) in widths.enumerated() {
                let add = rows[rows.count - 1].isEmpty ? w : w + space
                if rowW + add > maxRow, !rows[rows.count - 1].isEmpty { rows.append([i]); rowW = w } else { rows[rows.count - 1].append(i); rowW += add }
            }
            var words = [EWord?](repeating: nil, count: line.words.count)
            for (r, row) in rows.enumerated() {
                let total = row.map { widths[$0] }.reduce(0, +) + space * Double(max(row.count - 1, 0))
                var x = -total / 2
                for i in row {
                    let w = line.words[i]
                    words[i] = EWord(text: w.text, start: w.start, end: w.end, width: widths[i], x: x, row: r)
                    x += widths[i] + space
                }
            }
            let lastEnd = line.words.last?.end ?? line.start
            let next = li + 1 < tl.lines.count ? tl.lines[li + 1].start : .infinity
            let end = next - lastEnd < 4 ? next : lastEnd + 1.2
            lines.append(ELine(index: li, start: line.start, end: max(end, lastEnd), lastWordEnd: lastEnd,
                               words: words.compactMap { $0 }, rows: rows.count))
        }

        var shapes: [[WordShape]] = []
        var boards: [WordShape] = []
        do {
            let pitch = (o.dotPitch ?? 0) * fontSize
            var glyphCache: [String: (Path, [Letter])] = [:]
            for line in lines {
                shapes.append(line.words.map { w in
                    let (glyphs, letters) = glyphCache[w.text] ?? outline(w.text, ns, ascent: ascent, descent: descent)
                    glyphCache[w.text] = (glyphs, letters)
                    var dots = Path()
                    var points: [CGPoint] = []
                    if pitch > 0 {
                        points = samples(w.text, ns, width: w.width, ascent: ascent, descent: descent, pitch: pitch)
                        for p in points { dots.addEllipse(in: CGRect(x: p.x - pitch * 0.38, y: p.y - pitch * 0.38, width: pitch * 0.76, height: pitch * 0.76)) }
                    }
                    return WordShape(glyphs: glyphs, dots: dots, points: points, letters: letters)
                })
            }
            if o.board, pitch > 0 {
                // One LED panel for the whole song: as wide as the widest row allows, as tall as the
                // tallest line, a lattice of dots centred on (0, 0) (the panel's centre).
                let maxRows = Double(lines.map(\.rows).max() ?? 1)
                let halfW = (W * o.wrap / 2 / pitch).rounded(.up) + 3
                let halfH = ((maxRows * fontSize * o.lineSpacing) / 2 / pitch).rounded(.up) + 2
                var path = Path()
                for cx in Int(-halfW)...Int(halfW) {
                    for ry in Int(-halfH)...Int(halfH) {
                        let x = Double(cx) * pitch, y = Double(ry) * pitch
                        path.addEllipse(in: CGRect(x: x - pitch * 0.36, y: y - pitch * 0.36, width: pitch * 0.72, height: pitch * 0.72))
                    }
                }
                boards.append(WordShape(glyphs: Path(), dots: path, points: [CGPoint(x: halfW * pitch, y: halfH * pitch)], letters: []))
            }
        }

        let draft = EffectLayoutDraft(lines: lines, unit: unit)
        let lensLines = kind == .liquidGlass
            ? lines.map { LiquidGlassTiming.Line(start: $0.start, end: $0.end, words: $0.words.map(\.start)) }
            : []
        return EffectLayout(kind: kind, lines: lines, font: Font(ns as CTFont), fontSize: fontSize, ascent: ascent,
                            descent: descent, lineHeight: fontSize * o.lineSpacing, unit: unit, size: env.canvas,
                            seed: env.seed, duration: tl.duration, shapes: shapes, boards: boards,
                            spans: spans(draft).sorted { $0.from < $1.from }, lensLines: lensLines)
    }

    /// The text's glyph outlines, left edge at x = 0, vertical centre at y = 0 (y down).
    static func outline(_ s: String, _ font: NSFont, ascent: Double, descent: Double) -> (Path, [Letter]) {
        let attr = NSAttributedString(string: s, attributes: [.font: font])
        let line = CTLineCreateWithAttributedString(attr)
        let out = CGMutablePath()
        var letters: [Letter] = []
        let baseline = (ascent - descent) / 2
        for run in (CTLineGetGlyphRuns(line) as? [CTRun]) ?? [] {
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
            let runFont = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
            for i in 0..<count {
                guard let g = CTFontCreatePathForGlyph(runFont, glyphs[i], nil) else { continue }
                let m = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: positions[i].x, ty: baseline)
                out.addPath(g, transform: m)
                var m2 = m
                if let placed = g.copy(using: &m2) {
                    let box = placed.boundingBoxOfPath
                    if !box.isNull, box.width > 0 { letters.append(Letter(path: Path(placed), x0: box.minX, x1: box.maxX)) }
                }
            }
        }
        return (Path(out), letters)
    }

    /// Points on a square grid (spacing `pitch`) that fall inside the rendered text, relative to the
    /// word's left edge and vertical centre. Coverage is supersampled 3x3 per dot.
    static func samples(_ s: String, _ font: NSFont, width: Double, ascent: Double, descent: Double, pitch: Double) -> [CGPoint] {
        let ss = 3.0
        let scale = ss / pitch                       // bitmap pixels per point
        let h = ascent + descent
        let pw = Int((width * scale).rounded(.up)) + 2, ph = Int((h * scale).rounded(.up)) + 2
        guard pw > 0, ph > 0, pw * ph < 4_000_000,
              let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: pw,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return [] }
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: pw, height: ph))
        ctx.scaleBy(x: scale, y: scale)
        let attr = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: NSColor.white])
        let line = CTLineCreateWithAttributedString(attr)
        ctx.textPosition = CGPoint(x: 0, y: descent)
        CTLineDraw(line, ctx)
        guard let data = ctx.data else { return [] }
        let px = data.bindMemory(to: UInt8.self, capacity: pw * ph)
        var out: [CGPoint] = []
        let cols = Int(width / pitch) + 1, rows = Int(h / pitch) + 1
        for r in 0..<rows {
            for c in 0..<cols {
                var sum = 0
                for dy in 0..<Int(ss) {
                    for dx in 0..<Int(ss) {
                        let x = c * Int(ss) + dx, y = r * Int(ss) + dy
                        guard x < pw, y < ph else { continue }
                        sum += Int(px[y * pw + x])     // memory rows run top-down
                    }
                }
                if Double(sum) / (ss * ss * 255) > 0.38 {
                    out.append(CGPoint(x: (Double(c) + 0.5) * pitch, y: (Double(r) + 0.5) * pitch - h / 2))
                }
            }
        }
        return out
    }
}

/// What an effect's span function sees.
struct EffectLayoutDraft { let lines: [ELine]; let unit: Double }

// MARK: - Timing

enum EffectTiming {
    /// Demand from spans; `ambient` keeps a floor rate while lyrics are around (visualizer effects).
    static func demand(_ p: EffectLayout, at t: Double, ambient: Float? = nil, reduceMotion: Bool) -> FrameDemand {
        var fps: Float = 0
        var next = Double.infinity
        for s in p.spans {
            if s.from > t { next = min(next, s.from); break }
            if t < s.to { fps = max(fps, s.fps) }
        }
        if let ambient, !reduceMotion { fps = max(fps, ambient) }
        if reduceMotion, fps > 0 { fps = min(fps, 30) }
        return fps > 0 ? .animating(fps: fps) : .idle(until: next.isFinite ? next : nil)
    }

    /// Word onset energy: a quick rise at each sung word decaying over `decay` seconds (0...~1.5).
    static func energy(_ line: ELine?, at t: Double, decay: Double = 0.45) -> Double {
        guard let line else { return 0 }
        var e = 0.0
        for w in line.words where w.start <= t && t - w.start < decay * 6 {
            let age = t - w.start
            e += smoothstep(0, 0.09, age) * exp(-age / decay)
        }
        return e
    }

    /// Energy from every recent word, whichever line it belongs to (no drop when the line changes).
    static func energy(_ p: EffectLayout, at t: Double, decay: Double = 0.45) -> Double {
        let i = p.line(at: t)
        guard i >= 0 else { return 0 }
        var e = 0.0
        for j in max(0, i - 1)...i { e += energy(p.lines[j], at: t, decay: decay) }
        // Soft ceiling instead of a clamp, so stacked words never flatten into a plateau edge.
        return 1.6 * (1 - exp(-e / 1.6))
    }

    /// Spans covering every word onset, line entry and line exit.
    static func standard(_ d: EffectLayoutDraft, enter: Double, wordAfter: Double, exit: Double, fps: Float = 120) -> [EffectSpan] {
        var out: [EffectSpan] = []
        for l in d.lines {
            out.append(EffectSpan(from: l.start - enter, to: l.start + 0.05, fps: fps))
            for w in l.words { out.append(EffectSpan(from: w.start - 0.04, to: w.start + wordAfter, fps: fps)) }
            out.append(EffectSpan(from: l.end - enter * 0.5 - 0.02, to: l.end - enter * 0.5 + exit, fps: fps))
        }
        return out
    }
}

// MARK: - Colour helpers

extension RGBA {
    /// Relative luminance (sRGB, approximate).
    var luminance: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }

    /// Hue rotated by `turns` (0...1), keeping saturation and value.
    func hueShifted(_ turns: Double) -> RGBA {
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        var h = 0.0
        if d > 0 {
            if mx == r { h = (g - b) / d } else if mx == g { h = (b - r) / d + 2 } else { h = (r - g) / d + 4 }
            h /= 6; if h < 0 { h += 1 }
        }
        let s = mx == 0 ? 0 : d / mx
        return RGBA.hsv((h + turns).truncatingRemainder(dividingBy: 1), s, mx, a)
    }

    /// The same hue at least this saturated (for light that must read as colour).
    func saturated(_ minS: Double, value: Double? = nil) -> RGBA {
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        var h = 0.0
        if d > 0 {
            if mx == r { h = (g - b) / d } else if mx == g { h = (b - r) / d + 2 } else { h = (r - g) / d + 4 }
            h /= 6; if h < 0 { h += 1 }
        }
        let s = mx == 0 ? 0 : d / mx
        return RGBA.hsv(h, max(s, minS), value ?? max(mx, 0.6), a)
    }

    static func hsv(_ h: Double, _ s: Double, _ v: Double, _ a: Double = 1) -> RGBA {
        let i = Int(floor(h * 6)) % 6, f = h * 6 - floor(h * 6)
        let p = v * (1 - s), q = v * (1 - f * s), u = v * (1 - (1 - f) * s)
        switch (i + 6) % 6 {
        case 0: return RGBA(v, u, p, a)
        case 1: return RGBA(q, v, p, a)
        case 2: return RGBA(p, v, u, a)
        case 3: return RGBA(p, q, v, a)
        case 4: return RGBA(u, p, v, a)
        default: return RGBA(v, p, q, a)
        }
    }
}

/// Cheap smooth 1-D value noise (deterministic).
func valueNoise(_ x: Double, seed: UInt64) -> Double {
    let i = floor(x), f = x - i
    func h(_ n: Double) -> Double {
        var z = UInt64(bitPattern: Int64(n)) &* 0x9E3779B97F4A7C15 &+ seed
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
    }
    let u = f * f * (3 - 2 * f)
    return h(i) * (1 - u) + h(i + 1) * u
}

// MARK: - Stage helpers

struct OnStage {
    let line: ELine
    /// 0 -> 1 as the line arrives (until its start).
    let appear: Double
    /// 0 -> 1 as it leaves (after its end).
    let leave: Double
    var presence: Double { appear * (1 - leave) }
    /// Vertical hand-off: arrive rising from below, leave rising away, so lines never sit on each other.
    func shift(_ distance: Double) -> Double { (1 - Ease.outCubic(appear)) * distance - Ease.outCubic(leave) * distance }
}

extension EffectLayout {
    /// Lines visible at t: arriving `enter` s before their start, leaving over `exit` s after their end.
    func onStage(_ t: Double, enter: Double, exit: Double) -> [OnStage] {
        let i = line(at: t, lead: enter)
        guard i >= 0 else { return [] }
        var out: [OnStage] = []
        for j in max(0, i - 3)...i {
            let l = lines[j]
            // Hand-off: the old line starts leaving halfway through the next one's arrival.
            let leaveAt = l.end - enter * 0.5
            guard t >= l.start - enter, t < leaveAt + exit else { continue }
            out.append(OnStage(line: l, appear: smoothstep(l.start - enter, l.start, t), leave: smoothstep(leaveAt, leaveAt + exit, t)))
        }
        return out
    }

    /// Vertical centre of the lyric block (below any full-screen controls).
    func centreY(_ env: StyleEnvironment, at fraction: Double = 0.5) -> Double {
        let top = Double(env.topInset)
        return top + (H - top) * fraction
    }

    /// The word's letter outlines placed with its left edge / vertical centre at `o`.
    func glyphs(_ line: ELine, _ word: Int, at o: CGPoint) -> Path {
        shape(line, word)?.glyphs.offsetBy(dx: o.x, dy: o.y) ?? Path()
    }

    func shape(_ line: ELine, _ word: Int) -> WordShape? {
        guard shapes.indices.contains(line.index), shapes[line.index].indices.contains(word) else { return nil }
        return shapes[line.index][word]
    }
}

/// Three deterministic values in 0..<1 for a particle / drop / blot.
@inline(__always) func hash3(_ a: Int, _ b: Int, _ c: Int, _ seed: UInt64) -> (Double, Double, Double) {
    var z = seed &+ UInt64(bitPattern: Int64(a)) &* 0x9E3779B97F4A7C15 &+ UInt64(bitPattern: Int64(b)) &* 0xC2B2AE3D27D4EB4F
        &+ UInt64(bitPattern: Int64(c)) &* 0x165667B19E3779F9
    func next() -> Double {
        z = z &+ 0x9E3779B97F4A7C15
        var x = z
        x = (x ^ (x >> 30)) &* 0xBF58476D1CE4E5B9
        x = (x ^ (x >> 27)) &* 0x94D049BB133111EB
        return Double((x ^ (x >> 31)) >> 11) / Double(1 << 53)
    }
    return (next(), next(), next())
}


// MARK: - Timing of light

enum Attack {
    /// Light coming on: visible from the frame the word is sung, 63% after `tau`, ~95% after 3 tau.
    /// (The clock already shows words ~50 ms early, the perceptual lead, so this lands on the sound.)
    @inline(__always) static func light(_ age: Double, tau: Double = 0.035) -> Double {
        age <= 0 ? 0 : 1 - exp(-age / tau)
    }
}

extension EWord {
    /// Karaoke progress through the word: 0 at its start, 1 at its end (linear, like the singing).
    func progress(at t: Double) -> Double { clamp01((t - start) / max(end - start, 0.1)) }
}

extension FX {
    /// Fills a word unlit, then the lit colour wiped left to right to `progress` with a soft edge.
    static func wipe(_ ctx: inout GraphicsContext, _ path: Path, x: Double, width: Double, progress: Double,
                     unlit: RGBA, lit: RGBA, glow: RGBA? = nil, radius: Double = 0, feather: Double = 10) {
        if progress < 1 { ctx.fill(path, with: .color(unlit.color)) }
        guard progress > 0 else { return }
        let edge = x - feather + (width + feather * 2) * progress
        var l = ctx
        if progress < 1 {
            l.clipToLayer { m in
                // Opaque up to the edge, a soft ramp across it, nothing after.
                m.fill(Path(CGRect(x: x - feather * 2, y: -1e5, width: edge - x + feather * 3, height: 2e5)),
                       with: .linearGradient(Gradient(colors: [.white, .clear]),
                                             startPoint: CGPoint(x: edge - feather, y: 0), endPoint: CGPoint(x: edge + feather, y: 0)))
            }
        }
        fill(&l, path, lit, glow: glow, radius: radius)
    }

    /// Lit amount of a letter as a karaoke edge passes it (soft, a few points wide).
    static func letterLit(_ letter: Letter, wordX: Double, width: Double, progress: Double, feather: Double = 8) -> Double {
        guard progress > 0 else { return 0 }
        let edge = wordX - feather + (width + feather * 2) * progress
        return smoothstep(wordX + letter.x0 - feather, wordX + letter.x0 + feather, edge)
    }
}

/// Vector text helper for small canvas labels. Drawing CoreText glyph outlines (instead of
/// resolving SwiftUI `Text` inside a Canvas) keeps frames deterministic across repeated renders.
enum LabelKit {
    static func font(size: Double, weight: NSFont.Weight, design: NSFontDescriptor.SystemDesign = .default) -> NSFont {
        let pt = CGFloat(max(1, size))
        let base = NSFont.systemFont(ofSize: pt, weight: weight)
        if let d = base.fontDescriptor.withDesign(design), let f = NSFont(descriptor: d, size: pt) { return f }
        return base
    }

    static func path(_ text: String, font: NSFont, tracking: Double = 0) -> Path {
        var attrs: [NSAttributedString.Key: Any] = [.font: font]
        if tracking != 0 { attrs[.kern] = tracking }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        var out = Path()
        for run in (CTLineGetGlyphRuns(line) as? [CTRun]) ?? [] {
            let count = CTRunGetGlyphCount(run)
            guard count > 0 else { continue }
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
            let attrs = CTRunGetAttributes(run) as NSDictionary
            let runFont = attrs[kCTFontAttributeName as String] as? NSFont ?? font
            for i in 0..<count {
                var flip = CGAffineTransform(scaleX: 1, y: -1)
                guard let glyph = CTFontCreatePathForGlyph(runFont, glyphs[i], &flip) else { continue }
                out.addPath(Path(glyph).applying(CGAffineTransform(translationX: positions[i].x, y: positions[i].y)))
            }
        }
        return out
    }

    static func draw(_ ctx: inout GraphicsContext, _ text: String, font: NSFont, tracking: Double = 0,
                     color: RGBA, at point: CGPoint, anchor: UnitPoint = .center) {
        guard color.a > 0.002, !text.isEmpty else { return }
        let raw = path(text, font: font, tracking: tracking)
        let box = raw.cgPath.boundingBoxOfPath
        guard !box.isNull, box.width > 0.01, box.height > 0.01 else { return }
        let x = point.x - (box.minX + box.width * CGFloat(anchor.x))
        let y = point.y - (box.minY + box.height * CGFloat(anchor.y))
        ctx.fill(raw.offsetBy(dx: x, dy: y), with: .color(color.color))
    }
}
