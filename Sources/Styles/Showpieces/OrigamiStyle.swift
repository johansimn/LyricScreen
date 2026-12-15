import SwiftUI
import AppKit
import CoreText

/// Origami: each word unfolds like a small sheet of folded paper. The finished letters keep
/// triangular facets, crease lines, paper grain and soft layered shadows in the album's colours.
/// When a line ends it folds into a crane that glides away as the next line unfolds.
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
    }

    struct PaperBit: Sendable {
        let x, y, size, rotation, phase, speed: Double
    }

    struct Prepared: Sendable {
        let figures: [Figure]
        let bits: [PaperBit]
        let unit: Double
        let fontSize: Double
        let starts: [Double]
        let firstEvent, lastEvent: Double
        let canvas: CGSize
    }

    static let enterLead = 0.72
    static let wordLead = 0.64
    static let foldTime = 0.62
    static let exitTime = 0.68

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let unit = max(min(W / 1512, H / 560, Double(env.maxContentScale)), 0.24)
        let fontSize = max(11, (70 * unit * Double(env.sizeScale)).rounded())
        let ns = env.font.nsFont(size: fontSize)
        let ct = ns as CTFont
        let ascent = Double(ns.ascender), descent = Double(-ns.descender)
        let wordH = max(ascent + descent, fontSize)
        let space = Double(measure(" ", ns).width)
        let maxWidth = W * (env.surface == .fullScreen ? 0.84 : 0.80)
        let rowGap = fontSize * 0.42
        let blockCenterY = H * 0.50

        var figures: [Figure] = []
        var starts: [Double] = []
        var events: [Double] = []
        for (li, line) in tl.lines.enumerated() {
            let words = line.words.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            guard !words.isEmpty else { continue }
            let display = words.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            let widths = display.map { Double(measure($0, ns).width) }
            let gap = max(space * 0.82, fontSize * 0.18)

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
                    let glyphs = Self.glyphShapes(display[i], fontSize: fontSize, ct: ct, ascent: ascent, seed: env.seed, line: li, word: i)
                    var rng = SeededRandom(env.seed, UInt64(li &* 131 &+ i &* 17 &+ 0x0A11))
                    let count = env.lowPower ? 8 : 18
                    var grain: [FoldLine] = []
                    for _ in 0..<count {
                        let gx = rng.range(0.06, 0.94) * widths[i]
                        let gy = rng.range(0.10, 0.90) * wordH
                        let len = rng.range(2.0, 7.0) * unit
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
                // Fold the old line away just before the next line's first word unfolds.
                exit = max(enter + 0.9, nextStart - 0.95)
            } else {
                exit = max(lastWordEnd + 1.15, enter + 1.2)
            }
            let center = CGPoint(x: W / 2, y: blockCenterY)
            figures.append(Figure(words: placed, center: center, enter: enter, exit: exit))
            starts.append(enter)
            events.append(enter - 0.35)
            for w in placed {
                events.append(w.start - Self.wordLead)
                events.append(w.end)
            }
            events.append(exit)
            events.append(exit + Self.exitTime + 0.7)
        }

        var bits: [PaperBit] = []
        var bitRng = SeededRandom(env.seed, 0x0A16A11)
        let bitCount = env.lowPower ? 10 : (env.surface == .fullScreen ? 34 : 22)
        for _ in 0..<bitCount {
            bits.append(PaperBit(x: bitRng.range(-0.05, 1.05), y: bitRng.range(0.02, 0.98),
                                 size: bitRng.range(4, 14) * unit, rotation: bitRng.range(0, 6.28),
                                 phase: bitRng.range(0, 6.28), speed: bitRng.range(0.18, 0.62)))
        }
        return Prepared(figures: figures, bits: bits, unit: unit, fontSize: fontSize,
                        starts: starts, firstEvent: events.min() ?? 0, lastEvent: events.max() ?? 0,
                        canvas: env.canvas)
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
                let cols = box.width > fontSize * 0.55 ? 2 : 1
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

    // MARK: - View

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        let rm = env.reduceMotion
        let low = env.lowPower
        return Canvas(colorMode: .extendedLinear) { ctx, _ in
            let W = p.canvas.width, H = p.canvas.height
            let unit = p.unit
            let text = env.colors.text
            let hi = env.colors.highlight
            let paperLight = RGBA(1, 1, 1).mix(text, 0.28)
            let paperMid = text.mix(hi, 0.22)
            let paperWarm = hi.mix(RGBA(1, 1, 1), 0.30)
            let paperDeep = hi.mix(RGBA(0, 0, 0, 1), 0.46)

            // A soft paper glow and a few drifting offcuts keep the stage alive between words.
            let centre = CGPoint(x: W / 2, y: H * 0.5)
            let halo = min(W, H) * 0.60
            ctx.fill(Path(ellipseIn: CGRect(x: centre.x - halo, y: centre.y - halo * 0.55,
                                            width: halo * 2, height: halo * 1.1)),
                     with: .radialGradient(Gradient(colors: [paperWarm.alpha(0.075).color,
                                                              hi.alpha(0.025).color, .clear]),
                                           center: centre, startRadius: 0, endRadius: halo))
            for bit in p.bits {
                let bob = rm ? 0 : sin(t * bit.speed + bit.phase) * 10 * unit
                let sway = rm ? 0 : cos(t * bit.speed * 0.7 + bit.phase) * 8 * unit
                let rot = bit.rotation + (rm ? 0 : t * 0.04 * bit.speed)
                let c = CGPoint(x: bit.x * W + sway, y: bit.y * H + bob)
                var b = ctx
                b.translateBy(x: c.x, y: c.y)
                b.rotate(by: .radians(rot))
                b.opacity = rm ? 0.22 : 0.16 + 0.10 * (0.5 + 0.5 * sin(t * bit.speed + bit.phase))
                let s = bit.size
                let path = Path { q in
                    q.move(to: CGPoint(x: 0, y: -s * 0.78))
                    q.addLine(to: CGPoint(x: s * 0.72, y: s * 0.58))
                    q.addLine(to: CGPoint(x: -s * 0.58, y: s * 0.44))
                    q.closeSubpath()
                }
                b.fill(path, with: .color(paperDeep.mix(paperWarm, 0.55).alpha(0.72).color))
                b.stroke(path, with: .color(paperLight.alpha(0.50).color), lineWidth: max(0.6, unit * 0.6))
            }

            // Draw the outgoing line first, then the incoming line over it.
            let current = Self.lastIndex(p.starts, atOrBefore: t)
            if current > 0 {
                let prev = p.figures[current - 1]
                if t < prev.exit + Self.exitTime + 1.0 {
                    Self.drawFigure(prev, p: p, t: t, env: env, in: &ctx,
                                    paperLight: paperLight, paperMid: paperMid, paperWarm: paperWarm, paperDeep: paperDeep)
                }
            }
            if current >= 0 {
                let fig = p.figures[current]
                if t >= fig.enter - 0.2 {
                    Self.drawFigure(fig, p: p, t: t, env: env, in: &ctx,
                                    paperLight: paperLight, paperMid: paperMid, paperWarm: paperWarm, paperDeep: paperDeep)
                }
            }
            _ = low
        }
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        guard !p.figures.isEmpty else { return .idle(until: nil) }
        if t < p.firstEvent - 1.0 { return .idle(until: p.firstEvent - 1.0) }
        if t > p.lastEvent + 1.6 { return .idle(until: nil) }
        return .animating(fps: env.lowPower || env.reduceMotion ? 30 : 60)
    }

    private static func lastIndex(_ starts: [Double], atOrBefore t: Double) -> Int {
        var lo = 0, hi = starts.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if starts[mid] <= t { lo = mid + 1 } else { hi = mid }
        }
        return lo - 1
    }

    // MARK: - Drawing one figure

    @MainActor
    private static func drawFigure(_ fig: Figure, p: Prepared, t: Double, env: StyleEnvironment,
                                   in ctx: inout GraphicsContext,
                                   paperLight: RGBA, paperMid: RGBA,
                                   paperWarm: RGBA, paperDeep: RGBA) {
        let unit = p.unit
        let rm = env.reduceMotion
        let fadeAway = Ease.inOutCubic(clamp01((t - fig.exit) / exitTime))
        let craneTarget = CGPoint(x: p.canvas.width * 0.77, y: p.canvas.height * 0.29)
        let craneVisible = t >= fig.exit - 0.08 && t < fig.exit + exitTime + 0.95

        if craneVisible {
            let fly = clamp01((t - fig.exit) / (exitTime + 0.95))
            let appear = smoothstep(0, 0.22, fly)
            let leave = 1 - smoothstep(0.58, 1, fly)
            let travel = Ease.outCubic(clamp01(fly / 0.82))
            let arc = sin(min(fly, 0.86) / 0.86 * .pi) * -46 * unit
            let at = CGPoint(x: fig.center.x + (craneTarget.x - fig.center.x) * travel,
                             y: fig.center.y + (craneTarget.y - fig.center.y) * travel + arc)
            let flap = rm ? 0.10 : 0.10 + 0.16 * sin(t * 5.2) * (1 - fly * 0.5)
            let scale = (env.surface == .fullScreen ? 1.10 : 0.86) * unit * (1.25 - 0.28 * fly)
            drawCrane(at: at, scale: scale, flap: flap, opacity: appear * leave,
                      rotation: 0.10 + 0.22 * (1 - travel) + (rm ? 0 : 0.03 * sin(t * 1.8)),
                      paperLight: paperLight, paperMid: paperMid, paperWarm: paperWarm,
                      paperDeep: paperDeep, in: &ctx)
        }

        for w in fig.words {
            let age = t - (w.start - wordLead)
            guard age > 0 else { continue }
            let openRaw = clamp01(age / foldTime)
            let open = Ease.outCubic(openRaw)
            let pop = max(0.0, min(1.035, Ease.outBack(openRaw, 1.05)))
            let reveal = smoothstep(0.02, 0.45, openRaw)
            let wordGlow = smoothstep(w.start - 0.10, w.start + 0.18, t)
                * (1 - smoothstep(w.end, w.end + 0.46, t))
            let activeLift = wordGlow * -4.2 * unit
            let floatY = rm ? 0 : sin(t * 0.92 + w.phase) * 2.1 * unit
            let floatRot = rm ? 0 : sin(t * 0.58 + w.phase * 1.3) * 0.011
            let leaveFade = 1 - smoothstep(0.52, 1.0, fadeAway)
            guard leaveFade > 0.001 else { continue }
            let opacity = reveal * leaveFade
            guard opacity > 0.002 else { continue }

            let base = CGPoint(x: fig.center.x + w.cx, y: fig.center.y + w.cy)
            let pull = fadeAway * 0.52
            let x = base.x + (craneTarget.x - base.x) * pull
            let y = base.y + (craneTarget.y - base.y) * pull + floatY + activeLift + (1 - open) * 12 * unit
            let rotate = (1 - openRaw) * -0.20 + floatRot + fadeAway * (w.cx >= 0 ? 0.28 : -0.28)
            let shrink = 1 - 0.80 * fadeAway
            let scaleY = max(0.055, open) * (1 - 0.55 * fadeAway) * shrink

            var wordCtx = ctx
            wordCtx.translateBy(x: x, y: y)
            wordCtx.rotate(by: .radians(rotate))
            wordCtx.opacity = opacity

            // 1. The paper sheet that unfolds before the letters settle.
            let sheetFade = 1 - smoothstep(0.24, 0.72, openRaw)
            if sheetFade > 0.01 {
                var sheet = wordCtx
                sheet.scaleBy(x: pop * shrink, y: 1)
                let hw = w.width / 2
                let sheetH = max(3.2 * unit, w.height * (0.10 + 0.56 * (1 - openRaw)))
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
                sheet.opacity = opacity * sheetFade * 0.82
                sheet.fill(outline, with: .linearGradient(Gradient(colors: [paperLight.alpha(0.96).color,
                                                                            paperWarm.alpha(0.90).color,
                                                                            paperLight.alpha(0.72).color]),
                                                          startPoint: CGPoint(x: -hw, y: -hh),
                                                          endPoint: CGPoint(x: hw, y: hh)))
                let flap = Path { q in
                    q.move(to: CGPoint(x: -hw, y: 0))
                    q.addLine(to: CGPoint(x: -hw * 0.34, y: -hh))
                    q.addLine(to: CGPoint(x: hw * 0.58, y: -hh * 0.78))
                    q.closeSubpath()
                }
                sheet.fill(flap, with: .color(paperWarm.alpha(0.36).color))
                sheet.stroke(outline, with: .color(paperLight.alpha(0.78).color), lineWidth: max(0.7, unit * 0.72))
                var crease = Path()
                crease.move(to: CGPoint(x: -hw, y: 0))
                crease.addLine(to: CGPoint(x: hw, y: 0))
                sheet.stroke(crease, with: .color(paperDeep.alpha(0.38).color), lineWidth: max(0.65, unit * 0.68))
                var ridge = Path()
                ridge.move(to: CGPoint(x: -hw * 0.34, y: -hh))
                ridge.addLine(to: CGPoint(x: hw * 0.34, y: hh))
                sheet.stroke(ridge, with: .color(paperLight.alpha(0.42).color), lineWidth: max(0.55, unit * 0.55))
            }

            // 2. Letters, clipped and shaded as folded facets. The shadow goes underneath.
            var glyphCtx = wordCtx
            glyphCtx.scaleBy(x: pop * shrink, y: scaleY)
            glyphCtx.translateBy(x: -w.width / 2, y: -w.height / 2)

            if !env.lowPower {
                var shadow = glyphCtx
                shadow.addFilter(.shadow(color: Color.black.opacity(0.42), radius: 12 * unit, x: 4 * unit, y: 8 * unit))
                for g in w.glyphs {
                    shadow.fill(g.path, with: .color(Color.black.opacity(0.42)))
                }
            }
            // A thin cut-paper edge gives each letter real thickness.
            var thickness = glyphCtx
            thickness.translateBy(x: 1.35 * unit, y: 2.3 * unit)
            for g in w.glyphs {
                thickness.fill(g.path, with: .color(paperDeep.alpha(0.58).color))
            }

            if wordGlow > 0.015 {
                var glow = glyphCtx
                glow.addFilter(.shadow(color: env.colors.highlight.alpha(0.46 * wordGlow).color,
                                       radius: 13 * unit * (0.7 + 0.3 * wordGlow)))
                for g in w.glyphs {
                    glow.fill(g.path, with: .color(paperMid.alpha(0.62).color))
                }
            }

            for (gi, g) in w.glyphs.enumerated() {
                var clipped = glyphCtx
                clipped.clip(to: g.path)
                clipped.fill(g.path, with: .color(paperMid.alpha(1).color))
                // Triangles cover the bounding box; the clip keeps every facet inside the letter.
                for tri in g.triangles {
                    let shade = max(0, min(1, tri.shade + (wordGlow - 0.5) * 0.08))
                    let col = paperDeep.mix(paperLight, 0.04 + 0.96 * shade)
                    var q = Path()
                    q.move(to: tri.a)
                    q.addLine(to: tri.b)
                    q.addLine(to: tri.c)
                    q.closeSubpath()
                    clipped.fill(q, with: .color(RGBA(col.r, col.g, col.b, 1).color))
                }
                // Creases: dark valleys and thin lit ridges.
                for line in g.creases {
                    var q = Path()
                    q.move(to: line.a)
                    q.addLine(to: line.b)
                    let col = line.light ? paperLight.alpha(0.55) : paperDeep.alpha(0.52)
                    clipped.stroke(q, with: .color(col.color),
                                   style: StrokeStyle(lineWidth: max(0.65, 0.82 * unit), lineCap: .round))
                }
                // Paper grain stays subtle within each glyph.
                for line in w.grain {
                    var q = Path()
                    q.move(to: line.a)
                    q.addLine(to: line.b)
                    let col = line.light ? paperLight.alpha(0.30) : paperDeep.alpha(0.24)
                    clipped.stroke(q, with: .color(col.color), lineWidth: max(0.50, 0.58 * unit))
                }
                _ = gi
            }

            // 3. Crisp lit paper edge.
            for g in w.glyphs {
                glyphCtx.stroke(g.path, with: .color(paperLight.alpha(0.62).color),
                                style: StrokeStyle(lineWidth: max(0.55, 0.70 * unit), lineJoin: .round))
                let rim = paperWarm.mix(env.colors.highlight, 0.38 + 0.25 * wordGlow)
                glyphCtx.stroke(g.path, with: .color(rim.alpha(0.22 + 0.25 * wordGlow).color),
                                style: StrokeStyle(lineWidth: max(0.45, 0.42 * unit), lineJoin: .round))
            }
        }
    }

    // MARK: - Origami crane

    @MainActor
    private static func drawCrane(at c: CGPoint, scale: Double, flap: Double, opacity: Double,
                                  rotation: Double, paperLight: RGBA, paperMid: RGBA,
                                  paperWarm: RGBA, paperDeep: RGBA, in ctx: inout GraphicsContext) {
        guard opacity > 0.002 else { return }
        var g = ctx
        g.translateBy(x: c.x, y: c.y)
        g.rotate(by: .radians(rotation))
        g.scaleBy(x: scale, y: scale)
        g.opacity = opacity

        func poly(_ pts: [CGPoint], _ col: RGBA, stroke: Bool = false) -> Path {
            var q = Path()
            guard let first = pts.first else { return q }
            q.move(to: first)
            for p in pts.dropFirst() { q.addLine(to: p) }
            q.closeSubpath()
            if stroke {
                g.stroke(q, with: .color(col.color), style: StrokeStyle(lineWidth: 1.05, lineJoin: .round))
            } else {
                g.fill(q, with: .color(col.color))
            }
            return q
        }

        // Wing tips lift and settle with the flight.
        let wingL = CGPoint(x: -112, y: -72 - flap * 88)
        let wingR = CGPoint(x: 108, y: -84 - flap * 86)
        let bodyTop = CGPoint(x: 0, y: -25)
        let bodyRight = CGPoint(x: 28, y: 4)
        let bodyBottom = CGPoint(x: 0, y: 33)
        let bodyLeft = CGPoint(x: -27, y: 4)
        let neck = CGPoint(x: 86, y: -66)
        let head = CGPoint(x: 106, y: -40)
        let tail = CGPoint(x: -82, y: -34)

        // Soft drop shadow under the whole bird.
        var shadow = g
        shadow.translateBy(x: 8, y: 13)
        shadow.addFilter(.blur(radius: 10))
        shadow.fill(Path(CGRect(x: -90, y: -50, width: 190, height: 95)), with: .color(Color.black.opacity(0.35)))

        let leftWing = [bodyTop, bodyLeft, wingL]
        let rightWing = [bodyTop, bodyRight, wingR]
        let body = [bodyTop, bodyRight, bodyBottom, bodyLeft]
        let neckTri = [bodyTop, bodyRight, neck, head, CGPoint(x: 78, y: -40)]
        let tailTri = [bodyTop, bodyLeft, tail]

        for (pts, col) in [
            (leftWing, paperDeep.mix(paperWarm, 0.24)),
            (rightWing, paperLight.mix(paperWarm, 0.18)),
            (body, paperMid),
            (tailTri, paperDeep.mix(paperMid, 0.42)),
            (neckTri, paperLight.mix(paperMid, 0.34)),
        ] {
            _ = poly(pts.map { CGPoint(x: $0.x, y: $0.y) }, RGBA(col.r, col.g, col.b, 1))
        }
        // Facet shadows and bright creases make the crane read as folded paper.
        _ = poly([bodyTop, bodyLeft, CGPoint(x: -4, y: 8)], paperDeep.alpha(0.42))
        _ = poly([bodyTop, bodyRight, CGPoint(x: 7, y: 10)], paperLight.alpha(0.38))
        _ = poly([wingL, bodyLeft, CGPoint(x: -24, y: -8)], paperDeep.alpha(0.34))
        _ = poly([wingR, bodyRight, CGPoint(x: 24, y: -10)], paperLight.alpha(0.36))
        _ = poly([bodyLeft, bodyBottom, bodyTop, bodyRight], paperLight, stroke: true)
        _ = poly([bodyTop, wingL], paperLight.alpha(0.58), stroke: true)
        _ = poly([bodyTop, wingR], paperLight.alpha(0.58), stroke: true)
        _ = poly([bodyTop, neck], paperLight.alpha(0.48), stroke: true)
        _ = poly([bodyLeft, tail], paperDeep.alpha(0.55), stroke: true)
        _ = poly([neck, head], paperLight.alpha(0.74), stroke: true)
        _ = poly([bodyBottom, bodyLeft, CGPoint(x: -3, y: 19)], paperDeep.alpha(0.24))
    }
}
