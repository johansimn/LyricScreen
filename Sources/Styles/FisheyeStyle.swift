import SwiftUI
import AppKit
import CoreText

/// Fisheye: the song as one tight column of words, one word per row, seen through a convex lens.
/// The word being sung sits magnified at the centre of the lens; the rows above and below squash
/// and bow away toward the rim. On every word the column rolls up one row on a spring.
///
/// The lens is real geometry, not a scale per row. Every glyph outline is extracted once with
/// CoreText in prepare(); each frame its points are pushed through the lens mapping, so baselines
/// bend, letters bulge in the middle and flatten toward the rim, and text stays vector-sharp at any
/// size. (SwiftUI's distortionEffect needs a precompiled .metallib, which the Command Line Tools
/// cannot build, and SwiftUI rejects a Metal library compiled at runtime.)
struct FisheyeStyle: LyricStyle {
    /// Set by FisheyeVisualStyle: an SF Symbol beside each word that has one, bent by the same lens.
    var showIcons = false

    enum Seg: Sendable {
        case move(CGPoint), line(CGPoint), quad(CGPoint, CGPoint), cubic(CGPoint, CGPoint, CGPoint), close
    }
    struct Glyph: Sendable {
        let segs: [Seg]          // outline in flat row space: x from the word's centre, y down from the row's centre
        let cx: Double           // centre of the glyph's advance (flat x)
        let fallback: String?    // glyphs with no outline (colour emoji) are drawn as text, bent affinely
    }
    struct Row: Sendable {
        enum Kind: Sendable { case word, dots, blank }
        let kind: Kind
        let y: Double                    // flat position in the column
        let start: Double, end: Double   // word timing (dots: when the column arrives / leaves)
        let until: Double                // when the next row takes the centre (the word stops being current)
        let line: Int
        let width: Double                // flat width after squeeze
        let squeeze: Double              // horizontal pre-scale for overlong words
        let glyphs: [Glyph]
        let symbol: String?
        let iconSide: Double             // -1 left of the word, +1 right
    }
    struct Lens: Sendable {
        let cx: Double, cy: Double
        let ax: Double, ay: Double       // flat points per normalised unit (horizontal, vertical)
        let m0: Double                   // magnification at the centre
        let rim: Double                  // asymptotic image radius, normalised

        /// Radial tanh lens on an ellipse: slope m0 at the centre, flattening to `rim` at infinity.
        @inline(__always) func map(_ x: Double, _ y: Double) -> CGPoint {
            let qx = x / ax, qy = y / ay
            let r = (qx * qx + qy * qy).squareRoot()
            let k = r < 1e-6 ? m0 : rim * tanh(m0 * r / rim) / r
            return CGPoint(x: cx + x * k, y: cy + y * k)
        }
        @inline(__always) func radius(_ x: Double, _ y: Double) -> Double {
            let qx = x / ax, qy = y / ay
            return (qx * qx + qy * qy).squareRoot()
        }
        /// The lens's local affine (its Jacobian) at a flat point: how a small thing there is drawn.
        func affine(_ x: Double, _ y: Double, h: Double = 0.5) -> CGAffineTransform {
            let p = map(x, y), px = map(x + h, y), py = map(x, y + h)
            return CGAffineTransform(a: (px.x - p.x) / h, b: (px.y - p.y) / h,
                                     c: (py.x - p.x) / h, d: (py.y - p.y) / h, tx: p.x, ty: p.y)
        }
        /// Rows fade as they flatten toward the rim.
        @inline(__always) func fade(_ r: Double) -> Double { 1 - smoothstep(1.25, 2.75, r) }
    }
    struct Prepared: Sendable {
        let rows: [Row]
        let rowY: [Double]
        let focus: SettledSteps           // flat column position at the lens centre
        let rollTimes: [Double]           // sorted roll starts
        let recede: [Double]              // per lyric line: when its words start to dim (the next line rolls in)
        let unit: Double                  // flat font size
        let rowH: Double
        let font: Font                    // fallback glyphs
        let textCentre: Double            // Text frame centre -> row centre (for fallback glyphs)
        let lens: Lens
        let endFade: Double
        let endDur: Double
        let showIcons: Bool
    }

    // Tunables
    static let m0 = 1.85                  // centre magnification
    static let rim = 2.25                 // lens image radius in rows
    static let aspect = 2.4               // horizontal lens radius / vertical
    static let lead = 0.08                // the roll starts this long before the word
    static let lineGap = 0.42             // extra flat space between lines, in rows
    static let ramp = 0.035               // the roll eases in over 2 * ramp instead of starting at full spring force
    static let rollDur = 0.7
    static let recedeDelay = 0.06         // an old line dims over recedeDur, starting this long into the roll
    static let recedeDur = 0.35           //   (inside the roll, so demand's roll window covers it)
    static let glowIn = 0.09              // the sung word's glow eases in / steps down over these
    static let glowOut = 0.15
    static let iconSettle = 0.9           // Fisheye Visual: the icon's spring lands exactly by then
    static let fadeIn = 0.35              // the lens fades in at the very start of a song

    // MARK: Prepare

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let rowFactor = 1.06
        // 48 pt flat (89 pt through the centre of the lens) on the full band at sizeScale 1; the
        // lens image (rim rows tall, rim * aspect rows wide) must stay inside the canvas.
        let fit = min(H / 560, W / 900, env.maxContentScale)
        var unit = 48 * Double(env.sizeScale) * fit
        unit = min(unit, 0.46 * H / (Self.rim * rowFactor), 0.47 * W / (Self.rim * Self.aspect * rowFactor))
        unit = max(unit, 5).rounded(.down)
        let rowH = unit * rowFactor
        let ns = env.font.nsFont(size: unit)
        let baseline = (ns.capHeight + ns.xHeight) / 4      // row centre sits between baseline and mean top
        let maxFlat = rowH * Self.aspect * 2.6              // wider words are pre-squeezed to this
        let matcher = showIcons ? SymbolMatcher() : nil
        var rng = SeededRandom(env.seed, 0xF15E)

        var rows: [Row] = []
        let firstStart = tl.lines.first?.words.first?.start ?? 0
        rows.append(Row(kind: firstStart >= 2.5 ? .dots : .blank, y: 0, start: -1e9, end: firstStart,
                        until: firstStart, line: -1, width: 0, squeeze: 1, glyphs: [], symbol: nil, iconSide: 1))
        var y = 0.0
        for (li, line) in tl.lines.enumerated() {
            let symbols = matcher?.symbols(for: line.words.map(\.text)) ?? Array(repeating: nil, count: line.words.count)
            let nextLineStart = li + 1 < tl.lines.count ? tl.lines[li + 1].words.first?.start ?? tl.lines[li + 1].start : nil
            y += rowH * (1 + Self.lineGap)
            for (wi, w) in line.words.enumerated() {
                if wi > 0 { y += rowH }
                let (glyphs, width) = Self.outline(w.text, font: ns, baseline: baseline, unit: unit)
                let squeeze = width > maxFlat ? maxFlat / width : 1
                let until = wi + 1 < line.words.count ? line.words[wi + 1].start : nextLineStart ?? w.end + 2.5
                rows.append(Row(kind: .word, y: y, start: w.start, end: w.end, until: until, line: li,
                                width: width * squeeze, squeeze: squeeze, glyphs: glyphs,
                                symbol: symbols[wi], iconSide: rng.unit() < 0.5 ? -1 : 1))
            }
            // A long instrumental gap: the column rolls on to a row of breathing dots.
            let lastEnd = line.words.last?.end ?? line.start
            if let next = nextLineStart, next - lastEnd >= 3.5 {
                y += rowH * (1 + Self.lineGap)
                let arrive = lastEnd + 1.2
                rows[rows.count - 1] = rows[rows.count - 1].with(until: arrive)
                rows.append(Row(kind: .dots, y: y, start: arrive, end: next, until: next, line: li,
                                width: 0, squeeze: 1, glyphs: [], symbol: nil, iconSide: 1))
            }
        }
        // A released spring starts at full acceleration: the column used to jump from rest to a
        // fast roll within two frames. The roll's clock now eases in (zero speed and zero force at
        // the start) and starts `ramp` earlier, so from 2 * ramp on it follows the old curve exactly.
        let reduce = env.reduceMotion
        let rollTimes = rows.dropFirst().map { $0.start - Self.lead - (reduce ? 0 : Self.ramp) }
        let ease: @Sendable (Double) -> Double
        if reduce {
            ease = { x in Ease.inOutCubic(x * Self.rollDur / 0.3) }
        } else {
            ease = { x in Self.roll(x * Self.rollDur) }
        }
        let focus = SettledSteps(times: rollTimes, values: rows.dropFirst().map(\.y), initial: 0, duration: Self.rollDur, ease: ease)
        // Words of a line dim once the next line starts rolling in (eased in draw, not switched).
        var recede = [Double](repeating: .infinity, count: tl.lines.count)
        for (k, row) in rows.enumerated().dropFirst() where row.kind == .word && row.line > 0 {
            for l in 0..<row.line where recede[l] == .infinity { recede[l] = rollTimes[k - 1] }
        }
        let lastEnd = tl.lines.last?.words.last?.end ?? 0
        // The column fades out after the last word, finishing by the song's end when the song ends soon
        // after it (the preview loops there; a cut mid-fade would jump).
        var endFade = lastEnd + 2.5, endDur = 0.8
        let room = tl.duration - lastEnd
        if room > 0.3, room < 3.3 { endDur = min(0.8, room); endFade = tl.duration - endDur }
        let lens = Lens(cx: W / 2, cy: H / 2, ax: rowH * Self.aspect, ay: rowH, m0: Self.m0, rim: Self.rim)
        let a = ns.ascender, d = -ns.descender
        return Prepared(rows: rows, rowY: rows.map(\.y), focus: focus, rollTimes: rollTimes, recede: recede,
                        unit: unit, rowH: rowH, font: Font(ns as CTFont),
                        textCentre: (a - d) / 2 - baseline, lens: lens, endFade: endFade, endDur: endDur, showIcons: showIcons)
    }

    /// The roll spring on an eased-in clock: tau = age^2 / (4 ramp) for age < 2 ramp, then age - ramp
    /// (continuous in value and speed), so the spring's force builds up instead of kicking in at once.
    /// Its leftover tail is faded to exactly 1 by the end of the roll (no endless sub-pixel wobble).
    static func roll(_ age: Double) -> Double {
        guard age > 0 else { return 0 }
        guard age < rollDur else { return 1 }
        let tau = age < 2 * ramp ? age * age / (4 * ramp) : age - ramp
        let s = Ease.spring(tau, response: 0.3, damping: 0.74)
        return 1 - (1 - s) * (1 - smoothstep(rollDur * 0.6, rollDur, age))
    }

    /// Ease.spring that lands exactly on 1 by `settle` seconds (the tail is faded out smoothly).
    static func settledSpring(_ age: Double, response: Double, damping: Double, settle: Double = 0.9) -> Double {
        guard age > 0 else { return 0 }
        guard age < settle else { return 1 }
        let s = Ease.spring(age, response: response, damping: damping)
        return 1 - (1 - s) * (1 - smoothstep(settle * 0.6, settle, age))
    }

    /// Glyph outlines of `text` in flat row space (y down, origin at the word's centre / row centre).
    /// Long straight edges are cut into short pieces so the lens can bend them.
    static func outline(_ text: String, font: NSFont, baseline: Double, unit: Double) -> ([Glyph], Double) {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        let width = Double(CTLineGetTypographicBounds(line, nil, nil, nil))
        let utf16Count = (text as NSString).length
        let maxLine = unit * 0.09, maxCurve = unit * 0.3
        var out: [Glyph] = []
        for run in (CTLineGetGlyphRuns(line) as? [CTRun]) ?? [] {
            let n = CTRunGetGlyphCount(run)
            guard n > 0 else { continue }
            let all = CFRange(location: 0, length: 0)
            var glyphs = [CGGlyph](repeating: 0, count: n)
            var pos = [CGPoint](repeating: .zero, count: n)
            var adv = [CGSize](repeating: .zero, count: n)
            var idx = [CFIndex](repeating: 0, count: n)
            CTRunGetGlyphs(run, all, &glyphs)
            CTRunGetPositions(run, all, &pos)
            CTRunGetAdvances(run, all, &adv)
            CTRunGetStringIndices(run, all, &idx)
            let attrs = CTRunGetAttributes(run) as NSDictionary
            let runFont = attrs[NSAttributedString.Key.font] as! CTFont   // CTLine always sets a font per run
            for k in 0..<n {
                let ox = Double(pos[k].x) - width / 2, oy = Double(pos[k].y)
                let cx = ox + Double(adv[k].width) / 2
                if let path = CTFontCreatePathForGlyph(runFont, glyphs[k], nil) {
                    var segs: [Seg] = []
                    var cur = CGPoint.zero, startPt = CGPoint.zero
                    func P(_ p: CGPoint) -> CGPoint { CGPoint(x: ox + p.x, y: baseline - (oy + p.y)) }
                    func lineTo(_ q: CGPoint) {
                        let len = hypot(q.x - cur.x, q.y - cur.y)
                        let pieces = max(1, Int((len / maxLine).rounded(.up)))
                        for i in 1...pieces {
                            let f = Double(i) / Double(pieces)
                            segs.append(.line(CGPoint(x: cur.x + (q.x - cur.x) * f, y: cur.y + (q.y - cur.y) * f)))
                        }
                        cur = q
                    }
                    func cubicTo(_ c1: CGPoint, _ c2: CGPoint, _ q: CGPoint, depth: Int = 0) {
                        let hull = hypot(c1.x - cur.x, c1.y - cur.y) + hypot(c2.x - c1.x, c2.y - c1.y) + hypot(q.x - c2.x, q.y - c2.y)
                        if hull > maxCurve, depth < 3 {           // de Casteljau split in half
                            let m01 = mid(cur, c1), m12 = mid(c1, c2), m23 = mid(c2, q)
                            let a = mid(m01, m12), b = mid(m12, m23), m = mid(a, b)
                            cubicTo(m01, a, m, depth: depth + 1)
                            cubicTo(b, m23, q, depth: depth + 1)
                            return
                        }
                        segs.append(.cubic(c1, c2, q)); cur = q
                    }
                    func quadTo(_ c: CGPoint, _ q: CGPoint, depth: Int = 0) {
                        let hull = hypot(c.x - cur.x, c.y - cur.y) + hypot(q.x - c.x, q.y - c.y)
                        if hull > maxCurve, depth < 3 {
                            let a = mid(cur, c), b = mid(c, q), m = mid(a, b)
                            quadTo(a, m, depth: depth + 1)
                            quadTo(b, q, depth: depth + 1)
                            return
                        }
                        segs.append(.quad(c, q)); cur = q
                    }
                    path.applyWithBlock { el in
                        let e = el.pointee
                        switch e.type {
                        case .moveToPoint:
                            cur = P(e.points[0]); startPt = cur; segs.append(.move(cur))
                        case .addLineToPoint: lineTo(P(e.points[0]))
                        case .addQuadCurveToPoint: quadTo(P(e.points[0]), P(e.points[1]))
                        case .addCurveToPoint: cubicTo(P(e.points[0]), P(e.points[1]), P(e.points[2]))
                        case .closeSubpath:
                            if hypot(cur.x - startPt.x, cur.y - startPt.y) > 0.01 { lineTo(startPt) }
                            segs.append(.close); cur = startPt
                        @unknown default: break
                        }
                    }
                    if !segs.isEmpty { out.append(Glyph(segs: segs, cx: cx, fallback: nil)) }
                } else {
                    // No outline (bitmap emoji): keep the glyph's characters and draw them as text.
                    let from = idx[k]
                    let to = idx.filter { $0 > from }.min() ?? utf16Count
                    let s = (text as NSString).substring(with: NSRange(location: from, length: max(0, to - from)))
                    if !s.trimmingCharacters(in: .whitespaces).isEmpty { out.append(Glyph(segs: [], cx: cx, fallback: s)) }
                }
            }
        }
        return (out, width)
    }

    @inline(__always) static func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }

    // MARK: View

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas(rendersAsynchronously: false) { ctx, _ in
            Self.draw(p, t: t, env: env, ctx: &ctx)
        }
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        if t >= p.endFade + p.endDur { return .idle(until: nil) }
        if t >= p.endFade || t < Self.fadeIn { return .animating(fps: 60) }
        // Rolling: from a roll start until the spring has settled (exactly, at rollDur).
        let i = Self.lowerBound(p.rollTimes, t - Self.rollDur)
        if i < p.rollTimes.count, p.rollTimes[i] <= t { return .animating(fps: 120) }
        let focus = p.focus.value(at: t)
        let k = max(Self.lowerBound(p.rowY, focus - 0.5 * p.rowH), 0)
        // Breathing dots anywhere in the lens.
        let reach = p.rowH * 2.8
        var j = Self.lowerBound(p.rowY, focus - reach)
        while j < p.rows.count, p.rowY[j] <= focus + reach {
            if p.rows[j].kind == .dots { return .animating(fps: 30) }
            j += 1
        }
        // The current word's wipe, its glow easing down after it, and its icon springing up.
        if k < p.rows.count, p.rows[k].kind == .word, t >= p.rows[k].start - 0.02,
           t < max(p.rows[k].end + Self.glowOut, p.showIcons && p.rows[k].symbol != nil ? p.rows[k].start + Self.iconSettle : 0) {
            return .animating(fps: 60)
        }
        let next = Self.lowerBound(p.rollTimes, t + 1e-6)
        var wake = next < p.rollTimes.count ? p.rollTimes[next] : p.endFade
        // A word whose wipe starts later than its roll settles (none today, but keep it honest).
        if k < p.rows.count, p.rows[k].kind == .word, t < p.rows[k].start { wake = min(wake, p.rows[k].start) }
        return .idle(until: min(wake, p.endFade))
    }

    // MARK: Drawing

    static func draw(_ p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let master = (1 - smoothstep(p.endFade, p.endFade + p.endDur, t)) * smoothstep(0, Self.fadeIn, t)
        guard master > 0.004, !p.rows.isEmpty else { return }
        let lens = p.lens
        let c = env.colors
        let focus = p.focus.value(at: t)
        var g = ctx
        g.opacity = master

        // Glass: a soft dark scrim for legibility on any wallpaper, a faint rim and a highlight.
        // (Built from gradient-filled rects and even-odd rings: SwiftUI rasterises solid-filled or
        // stroked ellipses a hair differently once it caches them, which breaks exact determinism.)
        let rx = lens.rim * lens.ax * 1.08, ry = lens.rim * lens.ay * 1.2
        let lensRect = CGRect(x: lens.cx - rx, y: lens.cy - ry, width: 2 * rx, height: 2 * ry)
        var scrim = g
        scrim.translateBy(x: lens.cx, y: lens.cy)
        scrim.scaleBy(x: 1, y: ry / rx)
        scrim.fill(Path(CGRect(x: -rx, y: -rx, width: 2 * rx, height: 2 * rx)),
                   with: .radialGradient(Gradient(stops: [.init(color: .black.opacity(0.30), location: 0),
                                                         .init(color: .black.opacity(0.16), location: 0.7),
                                                         .init(color: .clear, location: 1)]),
                                         center: .zero, startRadius: 0, endRadius: rx))
        let hair = max(0.75, p.unit * 0.022)
        var ring = ellipse(lensRect)
        ring.addPath(ellipse(lensRect.insetBy(dx: hair, dy: hair)))
        g.fill(ring, with: .linearGradient(
            Gradient(colors: [c.text.alpha(0.22).color, c.text.alpha(0.03).color, c.text.alpha(0.13).color]),
            startPoint: CGPoint(x: lensRect.minX, y: lensRect.minY), endPoint: CGPoint(x: lensRect.maxX, y: lensRect.maxY)),
               style: FillStyle(eoFill: true))
        // Specular crescent along the upper rim: an ellipse minus itself nudged down (even-odd).
        let inner = lensRect.insetBy(dx: p.unit * 0.12, dy: p.unit * 0.08)
        var crescent = ellipse(inner)
        crescent.addPath(ellipse(inner.offsetBy(dx: 0, dy: p.unit * 0.22).insetBy(dx: -p.unit * 0.05, dy: 0)))
        g.fill(crescent, with: .linearGradient(Gradient(colors: [c.text.alpha(0.0).color, c.text.alpha(0.13).color, c.text.alpha(0.0).color]),
                                               startPoint: CGPoint(x: lensRect.minX + rx * 0.2, y: 0), endPoint: CGPoint(x: lensRect.maxX - rx * 0.2, y: 0)),
               style: FillStyle(eoFill: true))

        let reach = p.rowH * 3.2
        var i = lowerBound(p.rowY, focus - reach)
        // The row nearest the centre is drawn last, on top of its squashed neighbours.
        var order: [Int] = []
        while i < p.rows.count, p.rowY[i] <= focus + reach { order.append(i); i += 1 }
        order.sort { abs(p.rowY[$0] - focus) > abs(p.rowY[$1] - focus) }
        for k in order {
            let row = p.rows[k]
            let dy = row.y - focus
            switch row.kind {
            case .word: drawWord(row, dy: dy, p: p, t: t, env: env, ctx: &g)
            case .dots: drawDots(row, dy: dy, p: p, t: t, env: env, ctx: &g)
            case .blank: break
            }
        }
        _ = c
    }

    static func drawWord(_ row: Row, dy: Double, p: Prepared, t: Double, env: StyleEnvironment,
                         ctx: inout GraphicsContext) {
        let lens = p.lens
        let c = env.colors
        // Fully off the lens? (rows are culled loosely; check the row centre)
        let rowFade = lens.fade(lens.radius(0, dy))
        guard rowFade > 0.01 else { return }

        // Colour: upcoming words wait in secondary, the sung word wipes to highlight and holds it
        // while it is current, then settles to text; older lines recede.
        let soft = p.unit * 0.9
        let prog = clamp01((t - row.start) / max(row.end - row.start, 0.05))
        let settle = smoothstep(row.until, row.until + 0.5, t)
        let sung = t >= row.start
        var settled = c.highlight.mix(c.text, settle)
        // Older lines recede: eased in as the next line rolls in (it used to switch in one frame
        // when the lens centre crossed into the next line).
        let recedeAt = row.line >= 0 && row.line < p.recede.count ? p.recede[row.line] : .infinity
        let recede = smoothstep(recedeAt + recedeDelay, recedeAt + recedeDelay + recedeDur, t)
        if recede > 0 { settled = settled.mix(c.text.mix(c.secondary, 0.55), recede) }
        // Glow: eases in as the word starts and down to 3/4 as it ends (it used to switch both times).
        let glowK = sung ? (1 - settle) * smoothstep(row.start, row.start + glowIn, t)
                           * (1 - 0.25 * smoothstep(row.end, row.end + glowOut, t)) : 0

        func color(forGlyphAt cx: Double) -> RGBA {
            guard sung else { return c.secondary }
            if prog >= 1 { return settled }
            let u = cx * row.squeeze + row.width / 2
            let lit = clamp01((prog * (row.width + soft) - u) / soft)
            return c.secondary.mix(settled, lit)
        }

        var g = ctx
        if glowK > 0.02 {
            g.addFilter(.shadow(color: c.highlight.alpha(0.55 * glowK).color, radius: p.unit * 0.3))
        }
        g.drawLayer { l in
            for glyph in row.glyphs {
                let gx = glyph.cx * row.squeeze
                let a = lens.fade(lens.radius(gx, dy))
                guard a > 0.01 else { continue }
                let col = color(forGlyphAt: glyph.cx)
                if let s = glyph.fallback {
                    var f = l
                    f.concatenate(lens.affine(gx, dy))
                    f.opacity = a
                    f.draw(Text(verbatim: s).font(p.font), at: CGPoint(x: 0, y: p.textCentre), anchor: .center)
                    continue
                }
                let path = warp(glyph.segs, sx: row.squeeze, dy: dy, lens: lens)
                l.fill(path, with: .color(col.alpha(a).color))
            }
            if p.showIcons, let s = row.symbol {
                drawIcon(s, row: row, dy: dy, p: p, t: t, env: env, ctx: &l)
            }
        }
    }

    /// Pushes an outline through the lens.
    @inline(__always)
    static func warp(_ segs: [Seg], sx: Double, dy: Double, lens: Lens) -> Path {
        var path = Path()
        @inline(__always) func m(_ q: CGPoint) -> CGPoint { lens.map(q.x * sx, q.y + dy) }
        for s in segs {
            switch s {
            case .move(let a): path.move(to: m(a))
            case .line(let a): path.addLine(to: m(a))
            case .quad(let c, let a): path.addQuadCurve(to: m(a), control: m(c))
            case .cubic(let c1, let c2, let a): path.addCurve(to: m(a), control1: m(c1), control2: m(c2))
            case .close: path.closeSubpath()
            }
        }
        return path
    }

    static func drawIcon(_ name: String, row: Row, dy: Double, p: Prepared, t: Double, env: StyleEnvironment,
                         ctx: inout GraphicsContext) {
        let lens = p.lens
        let c = env.colors
        let size = p.unit * 0.86
        let x = row.iconSide * (row.width / 2 + p.unit * 0.34 + size * 0.55)
        let a = lens.fade(lens.radius(x, dy))
        guard a > 0.01 else { return }
        let age = t - row.start
        // Waits dim beside its word, then springs up as the word is sung.
        // (a spring that lands exactly by iconSettle: an open-ended spring kept wobbling sub-pixel for seconds)
        let on = age > 0 ? (env.reduceMotion ? smoothstep(0, 0.2, age) : settledSpring(age, response: 0.42, damping: 0.5, settle: iconSettle)) : 0
        let scale = 0.78 + 0.22 * on
        var g = ctx
        g.concatenate(lens.affine(x, dy))
        g.scaleBy(x: scale, y: scale)
        if !env.reduceMotion { g.rotate(by: .radians(row.iconSide * 0.35 * (1 - on))) }
        g.opacity = a
        let col = c.secondary.mix(c.highlight, clamp01(on))
        let icon = Text(Image(systemName: name).symbolRenderingMode(.hierarchical))
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(col.color)
        g.draw(icon, at: .zero, anchor: .center)
    }

    static func drawDots(_ row: Row, dy: Double, p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let lens = p.lens
        let c = env.colors
        for k in 0..<3 {
            let x = Double(k - 1) * p.unit * 0.62
            let a = lens.fade(lens.radius(x, dy))
            guard a > 0.01 else { continue }
            let breathe = env.reduceMotion ? 0.5 : 0.5 + 0.5 * sin(2 * Double.pi * (t / 1.8) - Double(k) * 0.9)
            let r = p.unit * (0.1 + 0.035 * breathe)
            var g = ctx
            g.concatenate(lens.affine(x, dy))
            VisualStyle.softDot(.zero, r: r, color: c.text.alpha(a * (0.45 + 0.45 * breathe)), ctx: &g)
        }
    }

    /// An ellipse as four cubics.
    static func ellipse(_ r: CGRect) -> Path {
        let k = 0.5522847498, cx = r.midX, cy = r.midY, rx = r.width / 2, ry = r.height / 2
        var p = Path()
        p.move(to: CGPoint(x: cx + rx, y: cy))
        p.addCurve(to: CGPoint(x: cx, y: cy + ry), control1: CGPoint(x: cx + rx, y: cy + k * ry), control2: CGPoint(x: cx + k * rx, y: cy + ry))
        p.addCurve(to: CGPoint(x: cx - rx, y: cy), control1: CGPoint(x: cx - k * rx, y: cy + ry), control2: CGPoint(x: cx - rx, y: cy + k * ry))
        p.addCurve(to: CGPoint(x: cx, y: cy - ry), control1: CGPoint(x: cx - rx, y: cy - k * ry), control2: CGPoint(x: cx - k * rx, y: cy - ry))
        p.addCurve(to: CGPoint(x: cx + rx, y: cy), control1: CGPoint(x: cx + k * rx, y: cy - ry), control2: CGPoint(x: cx + rx, y: cy - k * ry))
        p.closeSubpath()
        return p
    }

    static func lowerBound(_ a: [Double], _ x: Double) -> Int {
        var lo = 0, hi = a.count
        while lo < hi { let m = (lo + hi) / 2; if a[m] < x { lo = m + 1 } else { hi = m } }
        return lo
    }
}

extension FisheyeStyle.Row {
    func with(until u: Double) -> Self {
        Self(kind: kind, y: y, start: start, end: end, until: u, line: line, width: width, squeeze: squeeze,
             glyphs: glyphs, symbol: symbol, iconSide: iconSide)
    }
}
