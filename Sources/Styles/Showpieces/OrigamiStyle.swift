import SwiftUI
import AppKit
import CoreText

/// Origami: a paper world where every word unfolds from a folded sheet. Letters carry faceted
/// creases, cut-paper edges and a soft shadow, then fold away again while cranes, paper planes,
/// spinning ninja stars and paper boats cross the stage. All motion is closed-form in song time.
struct OrigamiStyle: LyricStyle {
    struct FoldTriangle: Sendable {
        let a, b, c: CGPoint
        let shade: Double
    }

    struct FoldLine: Sendable {
        let a, b: CGPoint
        let light: Bool
    }

    struct Glyph: Sendable {
        let path: Path
        let box: CGRect
        let triangles: [FoldTriangle]
        let creases: [FoldLine]
    }

    struct Word: Sendable {
        let text: String
        let start, end: Double
        let width, height: Double
        let cx, cy: Double          // centre relative to the line's centre
        let glyphs: [Glyph]
        let grain: [FoldLine]
        let phase: Double
    }

    struct Figure: Sendable {
        let words: [Word]
        let center: CGPoint
        let enter, exit: Double
        let exitKind: Int
        let exitDir: Double
        let seed: Double
    }

    struct PaperBit: Sendable {
        let x, y, size, rotation, phase, speed: Double
    }

    struct Flyer: Sendable {
        enum Kind: Int, Sendable { case crane, plane, star, boat }
        let kind: Kind
        let y: Double             // normalised vertical lane
        let scale: Double
        let period: Double
        let phase: Double
        let direction: Double     // +1 left to right, -1 right to left
        let tilt: Double
        let wobble: Double
        let tint: Double
    }

    struct Prepared: Sendable {
        let figures: [Figure]
        let bits: [PaperBit]
        let flyers: [Flyer]
        let unit: Double
        let fontSize: Double
        let starts: [Double]
        let firstEvent, lastEvent: Double
        let canvas: CGSize
        let seed: UInt64
    }

    static let enterLead = 0.78
    static let wordLead = 0.70
    static let foldTime = 0.64
    static let exitTime = 0.72

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let topInset = Double(env.topInset)
        let usableH = max(H - topInset, 1)
        let unit = max(min(W / 1512, H / 560, Double(env.maxContentScale)), 0.24)
        let fontSize = max(11, (76 * unit * Double(env.sizeScale)).rounded())
        let ns = env.font.nsFont(size: fontSize)
        let ct = ns as CTFont
        let ascent = Double(ns.ascender), descent = Double(-ns.descender)
        let wordH = max(ascent + descent, fontSize)
        let space = Double(measure(" ", ns).width)
        let maxWidth = W * (env.surface == .fullScreen ? 0.82 : 0.80)
        let rowGap = fontSize * 0.36
        let blockCenterY = topInset + usableH * (env.surface == .fullScreen ? 0.51 : 0.50)

        var figures: [Figure] = []
        var starts: [Double] = []
        var events: [Double] = []
        for (li, line) in tl.lines.enumerated() {
            let words = line.words.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            guard !words.isEmpty else { continue }
            let display = words.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            let widths = display.map { Double(measure($0, ns).width) }
            let gap = max(space * 0.95, fontSize * 0.24)

            var rows: [[Int]] = []
            var rowWidths: [Double] = []
            var current: [Int] = []
            var currentWidth = 0.0
            for i in words.indices {
                let addition = current.isEmpty ? widths[i] : gap + widths[i]
                if !current.isEmpty && currentWidth + addition > maxWidth {
                    rows.append(current)
                    rowWidths.append(currentWidth)
                    current = [i]
                    currentWidth = widths[i]
                } else {
                    current.append(i)
                    currentWidth += addition
                }
            }
            if !current.isEmpty {
                rows.append(current)
                rowWidths.append(currentWidth)
            }

            let blockHeight = Double(rows.count) * wordH + Double(max(rows.count - 1, 0)) * rowGap
            let top = blockCenterY - blockHeight / 2
            var placed: [Word] = []
            for (row, indices) in rows.enumerated() {
                let rowTop = top + Double(row) * (wordH + rowGap)
                let cy = rowTop + wordH / 2 - blockCenterY
                let startX = -rowWidths[row] / 2
                var cursor = startX
                for i in indices {
                    let w = words[i]
                    let localX = cursor + widths[i] / 2
                    let localY = cy
                    let glyphs = Self.glyphShapes(display[i], fontSize: fontSize, ct: ct, ascent: ascent,
                                                  seed: env.seed, line: li, word: i)
                    var rng = SeededRandom(env.seed, UInt64(li &* 131 &+ i &* 17 &+ 0x0A11))
                    let grainCount = env.lowPower ? 8 : 20
                    var grain: [FoldLine] = []
                    for _ in 0..<grainCount {
                        let gx = rng.range(0.06, 0.94) * widths[i]
                        let gy = rng.range(0.10, 0.90) * wordH
                        let len = rng.range(2.0, 7.5) * unit
                        let tilt = rng.range(-0.55, 0.55)
                        grain.append(FoldLine(a: CGPoint(x: gx, y: gy),
                                              b: CGPoint(x: gx + len * cos(tilt), y: gy + len * sin(tilt)),
                                              light: rng.unit() > 0.45))
                    }
                    placed.append(Word(text: display[i], start: w.start, end: w.end,
                                       width: widths[i], height: wordH, cx: localX, cy: localY,
                                       glyphs: glyphs, grain: grain, phase: rng.range(0, 6.283)))
                    cursor += widths[i] + gap
                }
            }
            let lineStart = words.first?.start ?? line.start
            let enter = min(line.start, lineStart) - Self.enterLead
            let lastWordEnd = words.map(\.end).max() ?? line.end
            let exit: Double
            let nextStart = li + 1 < tl.lines.count ? tl.lines[li + 1].start : nil
            if let nextStart {
                exit = max(enter + 0.95, nextStart - 0.94)
            } else {
                exit = max(lastWordEnd + 1.20, enter + 1.25)
            }
            let center = CGPoint(x: W / 2, y: blockCenterY)
            figures.append(Figure(words: placed, center: center, enter: enter, exit: exit,
                                  exitKind: li % 4, exitDir: li % 2 == 0 ? 1 : -1, seed: Double(li) * 1.731))
            starts.append(enter)
            events.append(enter - 0.35)
            for w in placed {
                events.append(w.start - Self.wordLead)
                events.append(w.end)
            }
            events.append(exit)
            events.append(exit + Self.exitTime + 1.05)
        }

        var bits: [PaperBit] = []
        var bitRng = SeededRandom(env.seed, 0x0A16A11)
        let bitCount = env.lowPower ? 14 : (env.surface == .fullScreen ? 42 : 28)
        for _ in 0..<bitCount {
            bits.append(PaperBit(x: bitRng.range(-0.05, 1.05), y: bitRng.range(0.04, 0.96),
                                 size: bitRng.range(4, 13) * unit, rotation: bitRng.range(0, 6.28),
                                 phase: bitRng.range(0, 6.28), speed: bitRng.range(0.16, 0.58)))
        }

        var flyers: [Flyer] = []
        var flyRng = SeededRandom(env.seed, 0x0F1E5)
        let kinds: [Flyer.Kind] = [.plane, .crane, .star, .boat, .plane, .star, .crane, .plane, .boat, .star, .crane, .plane]
        let flyerCount = env.lowPower ? 5 : (env.surface == .fullScreen ? 11 : 8)
        for i in 0..<flyerCount {
            let kind = kinds[i % kinds.count]
            let topLane = i % 2 == 1
            let lo: Double, hi: Double
            switch kind {
            case .crane: lo = 0.54; hi = 0.78
            case .plane: lo = 0.58; hi = 0.88
            case .star: lo = 0.50; hi = 0.76
            case .boat: lo = 0.50; hi = 0.72
            }
            let fullBoost = env.surface == .fullScreen ? 1.06 : 1.0
            flyers.append(Flyer(kind: kind,
                                y: topLane ? flyRng.range(0.15, 0.24) : flyRng.range(0.79, 0.90),
                                scale: flyRng.range(lo, hi) * unit * fullBoost,
                                period: flyRng.range(8.5, 16.5),
                                phase: flyRng.range(0, 16),
                                direction: i % 2 == 0 ? 1 : -1,
                                tilt: flyRng.range(-0.22, 0.22),
                                wobble: flyRng.range(4.5, 12) * unit,
                                tint: flyRng.unit()))
        }

        return Prepared(figures: figures, bits: bits, flyers: flyers, unit: unit, fontSize: fontSize,
                        starts: starts, firstEvent: events.min() ?? 0, lastEvent: events.max() ?? 0,
                        canvas: env.canvas, seed: env.seed)
    }

    // MARK: - Glyph geometry

    private static func glyphShapes(_ text: String, fontSize: Double, ct: CTFont,
                                    ascent: Double,
                                    seed: UInt64, line: Int, word: Int) -> [Glyph] {
        let lineRef = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: ct]))
        var out: [Glyph] = []
        var k = 0
        for run in (CTLineGetGlyphRuns(lineRef) as? [CTRun]) ?? [] {
            let n = CTRunGetGlyphCount(run)
            guard n > 0 else { continue }
            var glyphs = [CGGlyph](repeating: 0, count: n)
            var pos = [CGPoint](repeating: .zero, count: n)
            CTRunGetGlyphs(run, CFRange(location: 0, length: n), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: n), &pos)
            let runFont = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
            for i in 0..<n {
                defer { k += 1 }
                guard let raw = CTFontCreatePathForGlyph(runFont, glyphs[i], nil) else { continue }
                var matrix = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: pos[i].x, ty: ascent - pos[i].y)
                guard let placed = raw.copy(using: &matrix) else { continue }
                let box = placed.boundingBoxOfPath
                guard !box.isNull, box.width > 0.2, box.height > 0.2 else { continue }
                let path = Path(placed)
                var rng = SeededRandom(seed, UInt64(line &* 257 &+ word &* 31 &+ k &+ 0x0F01D))
                let cols = box.width > fontSize * 0.54 ? 2 : 1
                let rows = 2
                var grid: [[CGPoint]] = []
                for r in 0...rows {
                    var row: [CGPoint] = []
                    for c in 0...cols {
                        var x = box.minX + box.width * Double(c) / Double(cols)
                        var y = box.minY + box.height * Double(r) / Double(rows)
                        if c > 0 && c < cols { x += rng.range(-0.08, 0.08) * box.width / Double(cols) }
                        if r > 0 && r < rows { y += rng.range(-0.10, 0.10) * box.height / Double(rows) }
                        row.append(CGPoint(x: x, y: y))
                    }
                    grid.append(row)
                }
                var tris: [FoldTriangle] = []
                var creases: [FoldLine] = []
                for r in 0..<rows {
                    for c in 0..<cols {
                        let p00 = grid[r][c], p10 = grid[r][c + 1]
                        let p01 = grid[r + 1][c], p11 = grid[r + 1][c + 1]
                        let flip = (r + c + k) % 2 == 0
                        let shadeA = 0.30 + 0.68 * rng.unit()
                        let shadeB = 0.24 + 0.70 * rng.unit()
                        if flip {
                            tris.append(FoldTriangle(a: p00, b: p10, c: p11, shade: shadeA))
                            tris.append(FoldTriangle(a: p00, b: p11, c: p01, shade: shadeB))
                            creases.append(FoldLine(a: p00, b: p11, light: rng.unit() > 0.4))
                        } else {
                            tris.append(FoldTriangle(a: p00, b: p10, c: p01, shade: shadeA))
                            tris.append(FoldTriangle(a: p10, b: p11, c: p01, shade: shadeB))
                            creases.append(FoldLine(a: p10, b: p01, light: rng.unit() > 0.4))
                        }
                        if c == 0 {
                            creases.append(FoldLine(a: p00, b: p01, light: false))
                        }
                    }
                    creases.append(FoldLine(a: grid[r][0], b: grid[r][cols], light: r >= rows / 2))
                }
                out.append(Glyph(path: path, box: box, triangles: tris, creases: creases))
            }
        }
        return out
    }

    // MARK: - Paper palette

    private struct Paper {
        let light, mid, warm, deep, ink, highlight: RGBA
        init(_ env: StyleEnvironment) {
            let text = env.colors.text
            highlight = env.colors.highlight
            light = RGBA(1, 1, 1).mix(text, 0.28)
            mid = text.mix(highlight, 0.22)
            warm = highlight.mix(RGBA(1, 1, 1), 0.30)
            deep = highlight.mix(RGBA(0, 0, 0, 1), 0.46)
            ink = deep.mix(RGBA(0.025, 0.025, 0.055, 1), 0.76)
        }
    }

    // MARK: - View

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        let rm = env.reduceMotion
        return Canvas(colorMode: .extendedLinear) { ctx, _ in
            let W = p.canvas.width, H = p.canvas.height
            let top = Double(env.topInset)
            let paper = Paper(env)
            let scene = Self.sceneAlpha(p, t: t)
            let center = CGPoint(x: W / 2, y: top + (H - top) / 2)

            Self.drawBackdrop(&ctx, p: p, t: t, env: env, paper: paper, scene: scene, center: center)
            Self.drawFlyers(&ctx, p: p, t: t, env: env, paper: paper, scene: scene)
            Self.drawBits(&ctx, p: p, t: t, env: env, paper: paper, rm: rm)

            let current = Self.lastIndex(p.starts, atOrBefore: t)
            if current > 0 {
                let prev = p.figures[current - 1]
                if t < prev.exit + Self.exitTime + 1.05 {
                    Self.drawFigure(prev, p: p, t: t, env: env, paper: paper, in: &ctx)
                }
            }
            if current >= 0 {
                let fig = p.figures[current]
                if t >= fig.enter - 0.25 {
                    Self.drawFigure(fig, p: p, t: t, env: env, paper: paper, in: &ctx)
                }
            }
        }
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        guard !p.figures.isEmpty else { return .idle(until: nil) }
        if t < p.firstEvent - 0.9 { return .idle(until: p.firstEvent - 0.9) }
        if t > p.lastEvent + 1.4 { return .idle(until: nil) }
        let fps: Float = env.reduceMotion ? 30 : (env.lowPower ? 60 : 120)
        return .animating(fps: fps)
    }

    private static func lastIndex(_ starts: [Double], atOrBefore t: Double) -> Int {
        var lo = 0, hi = starts.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if starts[mid] <= t { lo = mid + 1 } else { hi = mid }
        }
        return lo - 1
    }

    static func sceneAlpha(_ p: Prepared, t: Double) -> Double {
        var out = 0.0
        for fig in p.figures {
            let come = smoothstep(fig.enter - 0.45, fig.enter + 0.12, t)
            let go = 1 - smoothstep(fig.exit + exitTime + 0.35, fig.exit + exitTime + 1.0, t)
            out = max(out, come * go)
        }
        return out
    }

    // MARK: - Backdrop

    @MainActor
    private static func drawBackdrop(_ ctx: inout GraphicsContext, p: Prepared, t: Double, env: StyleEnvironment,
                                     paper: Paper, scene: Double, center: CGPoint) {
        let W = p.canvas.width, H = p.canvas.height, unit = p.unit
        let rm = env.reduceMotion
        let top = Double(env.topInset)

        // Warm paper glow and a cool folded-paper vignette.
        let halo = min(W, H) * 0.66
        ctx.fill(Path(ellipseIn: CGRect(x: center.x - halo, y: center.y - halo * 0.56,
                                        width: halo * 2, height: halo * 1.12)),
                 with: .radialGradient(Gradient(colors: [paper.warm.alpha(0.095 + 0.025 * scene).color,
                                                          paper.highlight.alpha(0.022).color, .clear]),
                                       center: center, startRadius: 0, endRadius: halo))

        // Folded paper ridges along the bottom edge. Two overlapping zig-zag ranges give the
        // scene a horizon without touching the lyrics.
        let drift = rm ? 0 : sin(t * 0.16) * W * 0.012
        for layer in 0..<2 {
            let base = top + (H - top) * (layer == 0 ? 0.835 : 0.885)
            let amp = (layer == 0 ? 38 : 46) * unit
            let step = W / 7.0
            var ridge = Path()
            var ridgeTop = Path()
            var peaks: [CGPoint] = []
            ridge.move(to: CGPoint(x: -step * 0.4 + drift, y: H + 20))
            for i in 0...7 {
                let x = -step * 0.4 + step * Double(i) + drift + (layer == 1 ? step * 0.35 : 0)
                let jag = CGFloat((i % 2 == 0 ? 0.95 : 0.42) - (layer == 0 ? 0.0 : 0.18))
                let y = base - amp * Double(jag) + sin(t * 0.31 + Double(i) * 0.8 + Double(layer)) * 4 * unit
                let pt = CGPoint(x: x, y: CGFloat(y))
                peaks.append(pt)
                ridge.addLine(to: pt)
            }
            ridge.addLine(to: CGPoint(x: W + step, y: H + 20))
            ridge.closeSubpath()
            let fill = (layer == 0 ? paper.ink.mix(paper.deep, 0.14) : paper.ink.mix(paper.mid, 0.08))
            ctx.fill(ridge, with: .linearGradient(Gradient(colors: [fill.alpha(0.42).color, fill.alpha(0.72).color]),
                                                    startPoint: CGPoint(x: 0, y: base - amp),
                                                    endPoint: CGPoint(x: 0, y: H)))
            // Lit fold faces on each ridge peak.
            ridgeTop.move(to: CGPoint(x: peaks.first?.x ?? 0, y: H + 20))
            if let first = peaks.first { ridgeTop.addLine(to: first) }
            for (i, pt) in peaks.enumerated() where i > 0 {
                let prev = peaks[i - 1]
                let mid = CGPoint(x: (prev.x + pt.x) / 2, y: min(prev.y, pt.y) + 14 * unit)
                if i % 2 == 1 {
                    var facet = Path()
                    facet.move(to: prev); facet.addLine(to: pt); facet.addLine(to: mid); facet.closeSubpath()
                    ctx.fill(facet, with: .color(paper.light.alpha(layer == 0 ? 0.055 : 0.045).color))
                }
                ridgeTop.addLine(to: pt)
            }
            ridgeTop.addLine(to: CGPoint(x: W + step, y: H + 20))
            ridgeTop.closeSubpath()
            ctx.stroke(ridgeTop, with: .color(paper.light.alpha(0.12).color), lineWidth: max(0.7, 0.8 * unit))
        }

        // Slow folded-paper ribbons crossing the top corners.
        for i in 0..<3 {
            let phase = Double(i) * 2.3 + Double(p.seed % 1000) / 1000.0
            let sweep = rm ? 0 : sin(t * 0.19 + phase) * 26 * unit
            let x0 = (i == 1 ? 0.72 : 0.04 + Double(i) * 0.18) * W + sweep
            let y0 = top + (i == 1 ? 0.16 : 0.11 + Double(i % 2) * 0.05) * H
            let len = (i == 1 ? 0.20 : 0.29) * W
            let thick = (i == 1 ? 15 : 11) * unit
            let tilt = (i == 1 ? -0.12 : 0.16 + Double(i) * 0.03)
            let dir: Double = i == 1 ? -1 : 1
            let tip = CGPoint(x: x0 + len * dir, y: y0 + len * tilt)
            var strip = Path()
            strip.move(to: CGPoint(x: x0, y: y0))
            strip.addLine(to: CGPoint(x: (x0 + tip.x) / 2, y: (y0 + tip.y) / 2 - thick))
            strip.addLine(to: tip)
            strip.addLine(to: CGPoint(x: (x0 + tip.x) / 2, y: (y0 + tip.y) / 2 + thick))
            strip.closeSubpath()
            ctx.fill(strip, with: .linearGradient(Gradient(colors: [paper.warm.alpha(0.16).color,
                                                                     paper.mid.alpha(0.07).color,
                                                                     .clear]),
                                                   startPoint: CGPoint(x: x0, y: y0), endPoint: tip))
            ctx.stroke(strip, with: .color(paper.light.alpha(0.10).color), lineWidth: max(0.6, 0.6 * unit))
        }
    }

    @MainActor
    private static func drawBits(_ ctx: inout GraphicsContext, p: Prepared, t: Double, env: StyleEnvironment,
                                 paper: Paper, rm: Bool) {
        let W = p.canvas.width, H = p.canvas.height, unit = p.unit
        for bit in p.bits {
            let bob = rm ? 0 : sin(t * bit.speed + bit.phase) * 12 * unit
            let sway = rm ? 0 : cos(t * bit.speed * 0.7 + bit.phase) * 9 * unit
            let rot = bit.rotation + (rm ? 0 : t * 0.055 * bit.speed * (bit.phase > 3 ? -1 : 1))
            let c = CGPoint(x: bit.x * W + sway, y: bit.y * H + bob)
            var b = ctx
            b.translateBy(x: c.x, y: c.y)
            b.rotate(by: .radians(rot))
            b.opacity = rm ? 0.20 : 0.18 + 0.12 * (0.5 + 0.5 * sin(t * bit.speed + bit.phase))
            let s = bit.size
            let path = Path { q in
                q.move(to: CGPoint(x: 0, y: -s * 0.82))
                q.addLine(to: CGPoint(x: s * 0.74, y: s * 0.56))
                q.addLine(to: CGPoint(x: 0, y: s * 0.22))
                q.addLine(to: CGPoint(x: -s * 0.60, y: s * 0.44))
                q.closeSubpath()
            }
            b.fill(path, with: .color(paper.deep.mix(paper.warm, 0.45).alpha(0.60).color))
            var crease = Path()
            crease.move(to: CGPoint(x: 0, y: -s * 0.82)); crease.addLine(to: CGPoint(x: 0, y: s * 0.22))
            b.stroke(crease, with: .color(paper.light.alpha(0.36).color), lineWidth: max(0.5, 0.6 * unit))
            b.stroke(path, with: .color(paper.light.alpha(0.42).color), lineWidth: max(0.55, 0.6 * unit))
        }
    }

    // MARK: - Flying paper

    private static func flyerPass(_ f: Flyer, _ t: Double) -> Double {
        let r = (t + f.phase).truncatingRemainder(dividingBy: f.period)
        return r < 0 ? r + f.period : r
    }

    private static func flyerPoint(_ f: Flyer, _ t: Double, W: Double, H: Double, unit: Double) -> (pt: CGPoint, pass: Double, fade: Double) {
        let pass = flyerPass(f, t) / f.period
        let u = f.direction > 0 ? pass : 1 - pass
        let margin = 110 * unit
        let x = -margin + u * (W + 2 * margin)
        let y = f.y * H + sin(t * 0.62 + f.phase * 1.7) * f.wobble
            + sin(t * 0.27 + f.phase) * f.wobble * 0.45
        let fade = smoothstep(0, 0.085, pass) * (1 - smoothstep(0.915, 1, pass))
        return (CGPoint(x: x, y: y), pass, fade)
    }

    @MainActor
    private static func drawFlyers(_ ctx: inout GraphicsContext, p: Prepared, t: Double, env: StyleEnvironment,
                                   paper: Paper, scene: Double) {
        guard scene > 0.002 else { return }
        let W = p.canvas.width, H = p.canvas.height, unit = p.unit, rm = env.reduceMotion
        for f in p.flyers {
            let pose = flyerPoint(f, t, W: W, H: H, unit: unit)
            guard pose.fade > 0.002 else { continue }
            let bob = rm ? 0 : sin(t * 0.52 + f.phase) * 0.085
            let alpha = scene * pose.fade * (rm ? 0.34 : 0.68) * (0.78 + 0.22 * f.tint)
            switch f.kind {
            case .crane:
                let flap = rm ? 0.10 : 0.07 + 0.16 * (0.5 + 0.5 * sin(t * 4.6 + f.phase))
                drawCrane(at: pose.pt, scale: f.scale, flap: flap, opacity: alpha,
                          rotation: f.tilt + bob, mirror: f.direction < 0,
                          paper: paper, in: &ctx)
            case .plane:
                let bank = rm ? 0.90 : 0.82 + 0.18 * sin(t * 1.05 + f.phase)
                drawPlane(at: pose.pt, scale: f.scale, bank: bank, opacity: alpha,
                          rotation: f.tilt + bob * 0.75, mirror: f.direction < 0,
                          paper: paper, in: &ctx)
            case .star:
                let spin = rm ? 0 : t * 2.15 * (f.direction >= 0 ? 1 : -1)
                drawStar(at: pose.pt, scale: f.scale, rotation: f.tilt + spin, opacity: alpha,
                         paper: paper, in: &ctx)
            case .boat:
                let rock = rm ? 0 : sin(t * 0.85 + f.phase) * 0.12
                drawBoat(at: pose.pt, scale: f.scale, opacity: alpha,
                         rotation: f.tilt * 0.4 + rock, mirror: f.direction < 0,
                         paper: paper, in: &ctx)
            }
        }
    }

    // MARK: - Drawing one figure

    @MainActor
    private static func drawFigure(_ fig: Figure, p: Prepared, t: Double, env: StyleEnvironment,
                                   paper: Paper, in ctx: inout GraphicsContext) {
        let unit = p.unit
        let W = p.canvas.width, H = p.canvas.height
        let rm = env.reduceMotion
        let fadeAway = Ease.inOutCubic(clamp01((t - fig.exit) / exitTime))
        let fadeIn = smoothstep(fig.enter - 0.15, fig.enter + 0.22, t)

        // The line first gathers into an origami shape, then the shape flies away.
        let exitStart = fig.exit + exitTime * 0.30
        let exitLife = exitTime * 0.80 + 0.78
        if t >= exitStart - 0.05, t < exitStart + exitLife {
            let fly = clamp01((t - exitStart) / exitLife)
            let appear = smoothstep(0, 0.18, fly)
            let leave = 1 - smoothstep(0.76, 1, fly)
            let travel = Ease.inOutCubic(fly)
            let targetX = fig.center.x + fig.exitDir * W * 0.56
            let targetY = fig.center.y + (fig.exitKind % 2 == 0 ? -H * 0.26 : H * 0.24)
            let arc = sin(fly * .pi) * (fig.exitKind % 2 == 0 ? -42 : 34) * unit
            let at = CGPoint(x: fig.center.x + (targetX - fig.center.x) * travel,
                             y: fig.center.y + (targetY - fig.center.y) * travel + arc)
            let baseScale = (env.surface == .fullScreen ? 0.92 : 0.72) * unit * (0.72 + 0.42 * Ease.outCubic(fly))
            let opacity = appear * leave * (rm ? 0.65 : 0.95)
            switch fig.exitKind {
            case 0:
                let flap = rm ? 0.10 : 0.08 + 0.16 * (0.5 + 0.5 * sin(t * 5.2))
                drawCrane(at: at, scale: baseScale, flap: flap, opacity: opacity,
                          rotation: fig.exitDir > 0 ? 0.12 + sin(t * 1.8) * 0.04 : -0.12,
                          mirror: fig.exitDir < 0, paper: paper, in: &ctx)
            case 1:
                drawPlane(at: at, scale: baseScale * 1.05, bank: 0.82 + 0.18 * sin(t * 1.2), opacity: opacity,
                          rotation: fig.exitDir > 0 ? -0.18 : 0.18, mirror: fig.exitDir < 0,
                          paper: paper, in: &ctx)
            case 2:
                drawStar(at: at, scale: baseScale * 1.05, rotation: t * 2.4 * fig.exitDir, opacity: opacity,
                         paper: paper, in: &ctx)
            default:
                drawBoat(at: at, scale: baseScale * 0.98, opacity: opacity,
                         rotation: sin(t * 1.2) * 0.10, mirror: fig.exitDir < 0,
                         paper: paper, in: &ctx)
            }
        }

        for w in fig.words {
            let age = t - (w.start - wordLead)
            guard age > 0 else { continue }
            let openRaw = clamp01(age / foldTime)
            let open = Ease.outCubic(openRaw)
            let pop = max(0.0, min(1.035, Ease.outBack(openRaw, 1.05)))
            let reveal = smoothstep(0.02, 0.42, openRaw)
            let wordGlow = smoothstep(w.start - 0.10, w.start + 0.18, t)
                * (1 - smoothstep(w.end, w.end + 0.46, t))
            let activeLift = wordGlow * -4.5 * unit
            let floatY = rm ? 0 : sin(t * 0.92 + w.phase) * 2.2 * unit
            let floatRot = rm ? 0 : sin(t * 0.58 + w.phase * 1.3) * 0.012
            let leaveFade = 1 - smoothstep(0.54, 1.0, fadeAway)
            let totalOpacity = reveal * fadeIn * leaveFade
            guard totalOpacity > 0.002 else { continue }

            let base = CGPoint(x: fig.center.x + w.cx, y: fig.center.y + w.cy)
            // Words fold back toward the middle of the line before the exit shape leaves.
            let pull = fadeAway * 0.30
            let x = base.x + (fig.center.x - base.x) * pull
            let y = base.y + (fig.center.y - base.y) * pull + floatY + activeLift + (1 - open) * 14 * unit
            let rotate = (1 - openRaw) * -0.16 + floatRot + fadeAway * (w.cx >= 0 ? 0.16 : -0.16)
            let shrinkX = 1 - 0.62 * fadeAway
            let shrinkY = 1 - 0.52 * fadeAway

            var wordCtx = ctx
            wordCtx.translateBy(x: x, y: y)
            wordCtx.rotate(by: .radians(rotate))
            wordCtx.opacity = totalOpacity

            // 1. The folded sheet that opens into the word.
            let sheetFade = 1 - smoothstep(0.22, 0.70, openRaw)
            if sheetFade > 0.01 {
                var sheet = wordCtx
                sheet.scaleBy(x: pop * shrinkX, y: shrinkY)
                sheet.rotate(by: .radians(rm ? 0 : sin(openRaw * .pi * 2.0) * 0.035))
                let hw = w.width / 2
                let sheetH = max(3.2 * unit, w.height * (0.10 + 0.60 * (1 - openRaw)))
                let hh = sheetH / 2
                let outline = Path { q in
                    q.move(to: CGPoint(x: -hw, y: 0))
                    q.addLine(to: CGPoint(x: -hw * 0.34, y: -hh))
                    q.addLine(to: CGPoint(x: hw * 0.58, y: -hh * 0.78))
                    q.addLine(to: CGPoint(x: hw, y: 0))
                    q.addLine(to: CGPoint(x: hw * 0.34, y: hh))
                    q.addLine(to: CGPoint(x: -hw * 0.34, y: hh * 0.82))
                    q.closeSubpath()
                }
                sheet.opacity = totalOpacity * sheetFade * 0.88
                sheet.fill(outline, with: .linearGradient(Gradient(colors: [paper.light.alpha(0.96).color,
                                                                            paper.warm.alpha(0.90).color,
                                                                            paper.mid.alpha(0.76).color]),
                                                          startPoint: CGPoint(x: -hw, y: -hh),
                                                          endPoint: CGPoint(x: hw, y: hh)))
                // Folding top and bottom facets change size as the sheet opens.
                let topFacet = Path { q in
                    q.move(to: CGPoint(x: -hw, y: 0))
                    q.addLine(to: CGPoint(x: -hw * 0.34, y: -hh))
                    q.addLine(to: CGPoint(x: hw * 0.58, y: -hh * 0.78))
                    q.addLine(to: CGPoint(x: hw * 0.12, y: -hh * 0.14))
                    q.closeSubpath()
                }
                sheet.fill(topFacet, with: .color(paper.warm.alpha(0.34).color))
                let bottomFacet = Path { q in
                    q.move(to: CGPoint(x: -hw, y: 0))
                    q.addLine(to: CGPoint(x: hw, y: 0))
                    q.addLine(to: CGPoint(x: hw * 0.34, y: hh))
                    q.addLine(to: CGPoint(x: -hw * 0.34, y: hh * 0.82))
                    q.closeSubpath()
                }
                sheet.fill(bottomFacet, with: .color(paper.deep.alpha(0.22).color))
                sheet.stroke(outline, with: .color(paper.light.alpha(0.78).color), lineWidth: max(0.7, unit * 0.72))
                var crease = Path()
                crease.move(to: CGPoint(x: -hw, y: 0)); crease.addLine(to: CGPoint(x: hw, y: 0))
                sheet.stroke(crease, with: .color(paper.deep.alpha(0.42).color), lineWidth: max(0.65, unit * 0.68))
                var ridge = Path()
                ridge.move(to: CGPoint(x: -hw * 0.34, y: -hh)); ridge.addLine(to: CGPoint(x: hw * 0.34, y: hh))
                sheet.stroke(ridge, with: .color(paper.light.alpha(0.46).color), lineWidth: max(0.55, unit * 0.55))
            }

            // Early folded seal: a tiny star unfolds at the word's centre as the sheet opens.
            let sealFade = (1 - smoothstep(0.05, 0.42, openRaw)) * smoothstep(0.0, 0.08, openRaw)
            if sealFade > 0.01 {
                var seal = ctx
                seal.translateBy(x: x, y: y)
                let sealScale = min(w.height * 0.46, 30 * unit) * (1.0 - 0.35 * openRaw)
                let spin = rm ? 0 : openRaw * 2.6 + w.phase
                drawStar(at: .zero, scale: sealScale / 52.0, rotation: spin,
                         opacity: totalOpacity * sealFade * 0.95, paper: paper, in: &seal)
            }

            // 2. Letters, folded and shaded as cut-paper facets.
            var glyphCtx = wordCtx
            glyphCtx.scaleBy(x: pop * shrinkX, y: shrinkY)
            glyphCtx.translateBy(x: -w.width / 2, y: -w.height / 2)

            let count = max(w.glyphs.count, 1)
            // One shadow layer per word (not per glyph).
            if !env.lowPower {
                var shadow = glyphCtx
                shadow.addFilter(.shadow(color: Color.black.opacity(0.40), radius: 11 * unit, x: 4 * unit, y: 8 * unit))
                for (gi, g) in w.glyphs.enumerated() {
                    var gc = shadow
                    Self.applyGlyphFold(&gc, g, gi: gi, count: count, openRaw: openRaw)
                    gc.fill(g.path, with: .color(Color.black.opacity(0.40)))
                }
            }

            if wordGlow > 0.015 && !env.lowPower {
                var glow = glyphCtx
                glow.addFilter(.shadow(color: env.colors.highlight.alpha(0.44 * wordGlow).color,
                                       radius: 12 * unit * (0.7 + 0.3 * wordGlow)))
                for (gi, g) in w.glyphs.enumerated() {
                    var gc = glow
                    Self.applyGlyphFold(&gc, g, gi: gi, count: count, openRaw: openRaw)
                    gc.fill(g.path, with: .color(paper.mid.alpha(0.55).color))
                }
            }

            for (gi, g) in w.glyphs.enumerated() {
                var gc = glyphCtx
                Self.applyGlyphFold(&gc, g, gi: gi, count: count, openRaw: openRaw)

                // Cut-paper edge / thickness.
                var thickness = gc
                thickness.translateBy(x: 1.35 * unit, y: 2.3 * unit)
                thickness.fill(g.path, with: .color(paper.deep.alpha(0.58).color))

                var clipped = gc
                clipped.clip(to: g.path)
                clipped.fill(g.path, with: .color(paper.mid.alpha(1).color))
                for tri in g.triangles {
                    let shade = max(0, min(1, tri.shade + (wordGlow - 0.5) * 0.08))
                    let col = paper.deep.mix(paper.light, 0.04 + 0.96 * shade)
                    var q = Path()
                    q.move(to: tri.a); q.addLine(to: tri.b); q.addLine(to: tri.c); q.closeSubpath()
                    clipped.fill(q, with: .color(RGBA(col.r, col.g, col.b, 1).color))
                }
                for line in g.creases {
                    var q = Path(); q.move(to: line.a); q.addLine(to: line.b)
                    let col = line.light ? paper.light.alpha(0.56) : paper.deep.alpha(0.52)
                    clipped.stroke(q, with: .color(col.color),
                                   style: StrokeStyle(lineWidth: max(0.65, 0.82 * unit), lineCap: .round))
                }
                for line in w.grain {
                    var q = Path(); q.move(to: line.a); q.addLine(to: line.b)
                    let col = line.light ? paper.light.alpha(0.30) : paper.deep.alpha(0.25)
                    clipped.stroke(q, with: .color(col.color), lineWidth: max(0.50, 0.58 * unit))
                }

                // Crisp lit paper edge.
                gc.stroke(g.path, with: .color(paper.light.alpha(0.62).color),
                          style: StrokeStyle(lineWidth: max(0.55, 0.70 * unit), lineJoin: .round))
                let rim = paper.warm.mix(env.colors.highlight, 0.38 + 0.25 * wordGlow)
                gc.stroke(g.path, with: .color(rim.alpha(0.22 + 0.25 * wordGlow).color),
                          style: StrokeStyle(lineWidth: max(0.45, 0.42 * unit), lineJoin: .round))
            }
        }
    }

    /// Fold one glyph open around its own centre, with a small left-to-right stagger.
    private static func applyGlyphFold(_ gc: inout GraphicsContext, _ g: Glyph, gi: Int, count: Int, openRaw: Double) {
        let frac = count <= 1 ? 0 : Double(gi) / Double(count - 1)
        let delay = frac * 0.11
        let local = clamp01((openRaw - delay) / max(0.65, 1 - delay))
        let yOpen = min(1.025, max(0.035, Ease.outBack(local, 1.15)))
        let settle = Ease.outCubic(local)
        let tilt = (1 - settle) * (gi % 2 == 0 ? -0.18 : 0.18)
        let pivot = CGPoint(x: g.box.midX, y: g.box.midY)
        gc.translateBy(x: pivot.x, y: pivot.y)
        gc.rotate(by: .radians(tilt))
        gc.scaleBy(x: 0.72 + 0.28 * settle, y: yOpen)
        gc.translateBy(x: -pivot.x, y: -pivot.y)
    }

    // MARK: - Origami shapes

    @MainActor
    private static func drawCrane(at c: CGPoint, scale: Double, flap: Double, opacity: Double,
                                  rotation: Double, mirror: Bool,
                                  paper: Paper, in ctx: inout GraphicsContext) {
        guard opacity > 0.002 else { return }
        var g = ctx
        g.translateBy(x: c.x, y: c.y)
        g.rotate(by: .radians(rotation))
        g.scaleBy(x: mirror ? -scale : scale, y: scale)
        g.opacity = opacity

        func poly(_ pts: [CGPoint], _ col: RGBA, stroke: Bool = false, width: Double = 1.05) {
            var q = Path()
            guard let first = pts.first else { return }
            q.move(to: first)
            for p in pts.dropFirst() { q.addLine(to: p) }
            q.closeSubpath()
            if stroke {
                g.stroke(q, with: .color(col.color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            } else {
                g.fill(q, with: .color(col.color))
            }
        }

        let wingL = CGPoint(x: -112, y: -72 - flap * 88)
        let wingR = CGPoint(x: 108, y: -84 - flap * 86)
        let bodyTop = CGPoint(x: 0, y: -25)
        let bodyRight = CGPoint(x: 28, y: 4)
        let bodyBottom = CGPoint(x: 0, y: 33)
        let bodyLeft = CGPoint(x: -27, y: 4)
        let neck = CGPoint(x: 86, y: -66)
        let head = CGPoint(x: 106, y: -40)
        let tail = CGPoint(x: -82, y: -34)

        // Flat folded-paper shadow (no blur).
        var shadow = g
        shadow.translateBy(x: 9, y: 14)
        shadow.opacity = opacity * 0.30
        let shadowPath = Path { q in
            q.move(to: bodyTop); q.addLine(to: wingL); q.addLine(to: bodyLeft)
            q.addLine(to: tail); q.addLine(to: bodyBottom); q.addLine(to: bodyRight)
            q.addLine(to: wingR); q.closeSubpath()
        }
        shadow.fill(shadowPath, with: .color(.black))

        poly([bodyTop, bodyLeft, wingL], paper.deep.mix(paper.warm, 0.24))
        poly([bodyTop, bodyRight, wingR], paper.light.mix(paper.warm, 0.18))
        poly([bodyTop, bodyRight, bodyBottom, bodyLeft], paper.mid)
        poly([bodyTop, bodyLeft, tail], paper.deep.mix(paper.mid, 0.42))
        poly([bodyTop, bodyRight, neck, head, CGPoint(x: 78, y: -40)], paper.light.mix(paper.mid, 0.34))

        // Bright creases and shaded folds.
        poly([bodyTop, bodyLeft, CGPoint(x: -4, y: 8)], paper.deep.alpha(0.42))
        poly([bodyTop, bodyRight, CGPoint(x: 7, y: 10)], paper.light.alpha(0.38))
        poly([wingL, bodyLeft, CGPoint(x: -24, y: -8)], paper.deep.alpha(0.34))
        poly([wingR, bodyRight, CGPoint(x: 24, y: -10)], paper.light.alpha(0.36))
        poly([bodyLeft, bodyBottom, bodyTop, bodyRight], paper.light, stroke: true, width: 1.3)
        poly([bodyTop, wingL], paper.light.alpha(0.62), stroke: true, width: 1.15)
        poly([bodyTop, wingR], paper.light.alpha(0.62), stroke: true, width: 1.15)
        poly([bodyTop, neck], paper.light.alpha(0.50), stroke: true)
        poly([bodyLeft, tail], paper.deep.alpha(0.55), stroke: true)
        poly([neck, head], paper.light.alpha(0.76), stroke: true)
        poly([bodyBottom, bodyLeft, CGPoint(x: -3, y: 19)], paper.deep.alpha(0.24))
        // A tiny folded tail flick.
        poly([tail, CGPoint(x: -122, y: -52), CGPoint(x: -84, y: -22)], paper.warm.alpha(0.26))
    }

    @MainActor
    private static func drawPlane(at c: CGPoint, scale: Double, bank: Double, opacity: Double,
                                  rotation: Double, mirror: Bool,
                                  paper: Paper, in ctx: inout GraphicsContext) {
        guard opacity > 0.002 else { return }
        var g = ctx
        g.translateBy(x: c.x, y: c.y)
        g.rotate(by: .radians(rotation))
        g.scaleBy(x: mirror ? -scale : scale, y: scale * bank)
        g.opacity = opacity

        // Folded paper streamer trailing behind the tail.
        let flutter = sin(Double(c.x) * 0.02) * 4.0
        let trail = Path { q in
            q.move(to: CGPoint(x: -58, y: -8))
            q.addLine(to: CGPoint(x: -168, y: -16 + flutter))
            q.addLine(to: CGPoint(x: -118, y: 2 + flutter * 0.5))
            q.addLine(to: CGPoint(x: -58, y: 8))
            q.closeSubpath()
        }
        g.fill(trail, with: .linearGradient(Gradient(colors: [paper.light.alpha(0.26).color, paper.warm.alpha(0.0).color]),
                                            startPoint: CGPoint(x: -58, y: 0), endPoint: CGPoint(x: -168, y: 0)))

        // Flat shadow.
        var sh = g
        sh.translateBy(x: 8, y: 11)
        sh.opacity = opacity * 0.28
        let shadowDart = Path { q in
            q.move(to: CGPoint(x: 84, y: 0)); q.addLine(to: CGPoint(x: -64, y: -38))
            q.addLine(to: CGPoint(x: -28, y: 0)); q.addLine(to: CGPoint(x: -64, y: 38)); q.closeSubpath()
        }
        sh.fill(shadowDart, with: .color(.black))

        // Upper wing, lower wing and the narrow folded keel.
        let upper = Path { q in
            q.move(to: CGPoint(x: 84, y: 0)); q.addLine(to: CGPoint(x: -64, y: -40))
            q.addLine(to: CGPoint(x: -22, y: -2)); q.closeSubpath()
        }
        let lower = Path { q in
            q.move(to: CGPoint(x: 84, y: 0)); q.addLine(to: CGPoint(x: -64, y: 40))
            q.addLine(to: CGPoint(x: -22, y: 2)); q.closeSubpath()
        }
        let keel = Path { q in
            q.move(to: CGPoint(x: 84, y: 0)); q.addLine(to: CGPoint(x: -22, y: -2))
            q.addLine(to: CGPoint(x: -58, y: 0)); q.addLine(to: CGPoint(x: -22, y: 2)); q.closeSubpath()
        }
        g.fill(upper, with: .linearGradient(Gradient(colors: [paper.light.color, paper.mid.color]),
                                            startPoint: CGPoint(x: 84, y: -30), endPoint: CGPoint(x: -60, y: 0)))
        g.fill(lower, with: .linearGradient(Gradient(colors: [paper.deep.mix(paper.mid, 0.35).color, paper.deep.alpha(0.88).color]),
                                            startPoint: CGPoint(x: 84, y: 0), endPoint: CGPoint(x: -60, y: 32)))
        g.fill(keel, with: .color(paper.warm.alpha(0.86).color))
        // Creases and edge light.
        var crease = Path()
        crease.move(to: CGPoint(x: 84, y: 0)); crease.addLine(to: CGPoint(x: -22, y: -2))
        crease.move(to: CGPoint(x: 84, y: 0)); crease.addLine(to: CGPoint(x: -22, y: 2))
        g.stroke(crease, with: .color(paper.deep.alpha(0.55).color), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
        g.stroke(upper, with: .color(paper.light.alpha(0.72).color), style: StrokeStyle(lineWidth: 1.25, lineJoin: .round))
        g.stroke(lower, with: .color(paper.deep.alpha(0.52).color), style: StrokeStyle(lineWidth: 1.0, lineJoin: .round))
        var wingFold = Path()
        wingFold.move(to: CGPoint(x: -22, y: -2)); wingFold.addLine(to: CGPoint(x: -48, y: -27))
        g.stroke(wingFold, with: .color(paper.light.alpha(0.34).color), lineWidth: 0.9)
    }

    @MainActor
    private static func drawStar(at c: CGPoint, scale: Double, rotation: Double, opacity: Double,
                                 paper: Paper, in ctx: inout GraphicsContext) {
        guard opacity > 0.002 else { return }
        var g = ctx
        g.translateBy(x: c.x, y: c.y)
        g.rotate(by: .radians(rotation))
        g.scaleBy(x: scale, y: scale)
        g.opacity = opacity

        let outer = 52.0, inner = 17.0
        var pts: [CGPoint] = []
        for i in 0..<8 {
            let ang = Double(i) * .pi / 4
            let r = i % 2 == 0 ? outer : inner
            pts.append(CGPoint(x: cos(ang) * r, y: sin(ang) * r))
        }

        // Flat shadow.
        var sh = g
        sh.translateBy(x: 8, y: 11)
        sh.opacity = opacity * 0.28
        var sp = Path()
        if let first = pts.first {
            sp.move(to: CGPoint(x: first.x, y: first.y))
            for q in pts.dropFirst() { sp.addLine(to: q) }
            sp.closeSubpath()
            sh.fill(sp, with: .color(.black))
        }

        // Eight folded kite facets with alternating light and dark faces.
        let centre = CGPoint.zero
        let shades: [RGBA] = [paper.light, paper.mid, paper.warm, paper.deep,
                              paper.light.mix(paper.mid, 0.35), paper.mid, paper.deep.mix(paper.warm, 0.28), paper.warm]
        for i in 0..<8 {
            let a = pts[i], b = pts[(i + 1) % 8]
            var tri = Path()
            tri.move(to: centre); tri.addLine(to: a); tri.addLine(to: b); tri.closeSubpath()
            let col = shades[i % shades.count]
            g.fill(tri, with: .color(RGBA(col.r, col.g, col.b, 1).color))
            // Crease from centre to the inner notch.
            var line = Path(); line.move(to: centre); line.addLine(to: b)
            g.stroke(line, with: .color((i % 2 == 0 ? paper.deep : paper.light).alpha(0.42).color), lineWidth: 0.9)
        }

        // Outer rim and the small centre hole.
        var outline = Path()
        if let first = pts.first {
            outline.move(to: first)
            for q in pts.dropFirst() { outline.addLine(to: q) }
            outline.closeSubpath()
        }
        g.stroke(outline, with: .color(paper.light.alpha(0.62).color), style: StrokeStyle(lineWidth: 1.3, lineJoin: .round))
        g.fill(FX.circle(centre, 7.2), with: .color(paper.ink.alpha(0.88).color))
        g.stroke(FX.circle(centre, 7.2), with: .color(paper.light.alpha(0.56).color), lineWidth: 1.1)
        g.fill(FX.circle(CGPoint(x: -1.6, y: -1.8), 2.1), with: .color(paper.light.alpha(0.32).color))
    }

    @MainActor
    private static func drawBoat(at c: CGPoint, scale: Double, opacity: Double,
                                 rotation: Double, mirror: Bool,
                                 paper: Paper, in ctx: inout GraphicsContext) {
        guard opacity > 0.002 else { return }
        var g = ctx
        g.translateBy(x: c.x, y: c.y)
        g.rotate(by: .radians(rotation))
        g.scaleBy(x: mirror ? -scale : scale, y: scale)
        g.opacity = opacity

        // Hull: two folded side panels and a bright rim.
        let hull = Path { q in
            q.move(to: CGPoint(x: -62, y: 4))
            q.addLine(to: CGPoint(x: -36, y: 34))
            q.addLine(to: CGPoint(x: 36, y: 34))
            q.addLine(to: CGPoint(x: 64, y: 4))
            q.addLine(to: CGPoint(x: 0, y: 12))
            q.closeSubpath()
        }
        var shadow = g
        shadow.translateBy(x: 7, y: 10)
        shadow.opacity = opacity * 0.27
        shadow.fill(hull, with: .color(.black))

        g.fill(hull, with: .linearGradient(Gradient(colors: [paper.mid.color, paper.deep.color]),
                                           startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: 34)))
        let leftPanel = Path { q in
            q.move(to: CGPoint(x: -62, y: 4)); q.addLine(to: CGPoint(x: 0, y: 12))
            q.addLine(to: CGPoint(x: -36, y: 34)); q.closeSubpath()
        }
        g.fill(leftPanel, with: .color(paper.light.alpha(0.24).color))
        // Sails: a tall folded triangle and a smaller back sail.
        let sail = Path { q in
            q.move(to: CGPoint(x: 0, y: -68)); q.addLine(to: CGPoint(x: 46, y: 2))
            q.addLine(to: CGPoint(x: 0, y: 4)); q.closeSubpath()
        }
        let backSail = Path { q in
            q.move(to: CGPoint(x: 0, y: -50)); q.addLine(to: CGPoint(x: -34, y: 2))
            q.addLine(to: CGPoint(x: 0, y: 4)); q.closeSubpath()
        }
        g.fill(sail, with: .linearGradient(Gradient(colors: [paper.light.color, paper.warm.color]),
                                           startPoint: CGPoint(x: 10, y: -68), endPoint: CGPoint(x: 30, y: 4)))
        g.fill(backSail, with: .linearGradient(Gradient(colors: [paper.mid.color, paper.deep.alpha(0.92).color]),
                                               startPoint: CGPoint(x: -30, y: -50), endPoint: CGPoint(x: -6, y: 4)))
        var mast = Path(); mast.move(to: CGPoint(x: 0, y: -68)); mast.addLine(to: CGPoint(x: 0, y: 12))
        g.stroke(mast, with: .color(paper.deep.alpha(0.55).color), lineWidth: 1.1)
        g.stroke(sail, with: .color(paper.light.alpha(0.68).color), style: StrokeStyle(lineWidth: 1.1, lineJoin: .round))
        g.stroke(backSail, with: .color(paper.light.alpha(0.42).color), style: StrokeStyle(lineWidth: 1.0, lineJoin: .round))
        var fold = Path(); fold.move(to: CGPoint(x: 0, y: 12)); fold.addLine(to: CGPoint(x: 0, y: 34))
        g.stroke(fold, with: .color(paper.light.alpha(0.34).color), lineWidth: 1.0)
        g.stroke(hull, with: .color(paper.light.alpha(0.60).color), style: StrokeStyle(lineWidth: 1.2, lineJoin: .round))
    }
}
