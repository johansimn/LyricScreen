import SwiftUI

// MARK: - Spatial

/// Lyrics as a shelf of visionOS-like glass tiles floating in front of you, with the focus behaving
/// like an Apple TV row.
///
/// Every word sits on its own rounded pane of glass: translucent, softly shadowed, lit from the
/// upper left with a bright continuous rim, a faint inner bevel and a pool of album colour caught in
/// the lower right. The word being sung is the focused tile: it glides forward on the shelf, grows,
/// lifts, brightens its rim, throws a coloured glow behind it and catches a slanted band of glare as
/// focus arrives. Neighbouring tiles ease back and closer together; the focus lands on each word on
/// the exact frame it starts, then the letters light left to right under the voice. Lines hand off
/// with the same rise-and-fade as the rest of the family, and everything is a pure function of time.
enum SpatialFX {
    static let options = EffectBuilder.Options(baseSize: 52, wrap: 0.66, lineSpacing: 1.62)

    static let enter = 0.55, exit = 0.7
    private static let glideMin = 0.15, glideMax = 0.4

    static func spans(_ d: EffectLayoutDraft) -> [EffectSpan] {
        var out: [EffectSpan] = []
        for l in d.lines {
            out.append(EffectSpan(from: l.start - enter - 0.02, to: l.start + 0.12, fps: 120))
            for w in l.words {
                let T = turn(l, w)
                out.append(EffectSpan(from: w.start - max(T, 0.4) - 0.03, to: max(w.end, w.start + 0.1) + 0.62, fps: 120))
            }
            let leaveAt = l.end - enter * 0.5
            out.append(EffectSpan(from: leaveAt - 0.03, to: leaveAt + exit + 0.03, fps: 120))
        }
        return out
    }

    // MARK: Focus

    private static func turn(_ l: ELine, _ w: EWord) -> Double {
        guard let i = l.words.firstIndex(where: { $0.start == w.start }) , i > 0 else { return 0.4 }
        return min(max((w.start - l.words[i - 1].start) * 0.55, glideMin), glideMax)
    }

    /// Fractional index of the focused word on the shelf: it eases from word to word and lands on
    /// each new word exactly on that word's start.
    private static func focusPosition(_ line: ELine, t: Double) -> Double {
        var pos = 0.0
        let ws = line.words
        guard ws.count > 1 else { return 0 }
        for k in 1..<ws.count {
            let T = min(max((ws[k].start - ws[k - 1].start) * 0.55, glideMin), glideMax)
            pos += Ease.inOutCubic((t - (ws[k].start - T)) / T)
        }
        return pos
    }

    /// Where the glare sweep is in its pass over a tile (-1 outside a pass).
    private static func glint(_ line: ELine, _ k: Int, t: Double) -> Double {
        let w = line.words[k]
        let t0: Double, span: Double
        if k == 0 {
            t0 = w.start - 0.4
            span = 0.85
        } else {
            let T = min(max((w.start - line.words[k - 1].start) * 0.55, glideMin), glideMax)
            t0 = w.start - T
            span = T + 0.42
        }
        guard t >= t0, t < t0 + span else { return -1 }
        return (t - t0) / span
    }

    // MARK: Palette

    private static func tint(_ env: StyleEnvironment) -> RGBA {
        let h = env.colors.highlight
        let mx = max(h.r, h.g, h.b), mn = min(h.r, h.g, h.b)
        let s = mx > 0 ? (mx - mn) / mx : 0
        if s < 0.1 { return RGBA(0.43, 0.65, 1) }             // a grey cover gets a clear cool glass
        let d = mx - mn
        var hue = 0.0
        if d > 0 {
            if mx == h.r { hue = (h.g - h.b) / d } else if mx == h.g { hue = (h.b - h.r) / d + 2 } else { hue = (h.r - h.g) / d + 4 }
            hue /= 6
            if hue < 0 { hue += 1 }
        }
        return RGBA.hsv(hue, min(max(s, 0.6), 0.9), 1)
    }

    // MARK: Tiles

    private struct Tile {
        let line: ELine
        let wordIndex: Int
        let word: EWord
        let center: CGPoint
        let width, height, scale, focus, presence, glint: Double
        let glyphMin, glyphMax: Double
    }

    @inline(__always) private static func tileScale(_ focus: Double) -> Double { 0.9 + 0.24 * focus }

    /// Line hand-off: the arriving line shows once it is nearly settled, and the leaving line fades
    /// over the first part of its exit, so the two lines never ghost through each other.
    @inline(__always) private static func show(_ s: OnStage) -> Double {
        smoothstep(0.86, 1, s.appear) * (1 - smoothstep(0, 0.36, s.leave))
    }

    /// Inked horizontal bounds of a word relative to its left edge. Words may carry a trailing
    /// space; tile width, padding and text centring must follow the glyphs, not that space.
    private static func glyphSpan(_ p: EffectLayout, _ line: ELine, _ i: Int, _ w: EWord) -> (Double, Double) {
        let shape = p.shape(line, i)
        let a = shape?.letters.first?.x0 ?? 0
        let b = shape?.letters.last?.x1 ?? w.width
        return (a, max(b, a + 1))
    }

    private static func layout(_ p: EffectLayout, _ s: OnStage, t: Double, env: StyleEnvironment, cy: Double) -> [Tile] {
        let fs = p.fontSize
        let ws = s.line.words
        guard !ws.isEmpty else { return [] }
        let presence = show(s)
        guard presence > 0.002 else { return [] }
        let dy = s.shift(p.lineHeight * 0.9)
        let rowCY = cy + dy
        let fpos = focusPosition(s.line, t: t)

        var weights = [Double](repeating: 0, count: ws.count)
        for i in ws.indices {
            weights[i] = max(0, 1 - abs(fpos - Double(i))) * presence
        }
        let padX = fs * 0.34
        let gap = fs * 0.24
        let tileH = fs * 1.36
        let liftK = smoothstep(0.1, 0.9, presence)

        var rows: [Int: [Int]] = [:]
        for i in ws.indices { rows[ws[i].row, default: []].append(i) }

        var out: [Tile] = []
        for row in 0..<max(s.line.rows, 1) {
            guard let idxs = rows[row], !idxs.isEmpty else { continue }
            // Fit the shelf to the stage in its resting size, then let focus grow one tile.
            var localW = [Double]()
            for i in idxs {
                let (a, b) = glyphSpan(p, s.line, i, ws[i])
                localW.append(b - a + 2 * padX)
            }
            let baseTotal = localW.reduce(0, +) + gap * Double(idxs.count - 1)
            let fit = min(1.0, p.W * 0.84 / max(baseTotal, 1))
            let fAvg = idxs.reduce(0.0) { $0 + weights[$1] } / Double(idxs.count)
            let g = gap * fit * (0.88 + 0.24 * fAvg)
            var natural = g * Double(idxs.count - 1)
            for (n, i) in idxs.enumerated() { natural += localW[n] * tileScale(weights[i]) * fit }
            // Never spill past the canvas on a very narrow stage.
            let squeeze = natural > p.W * 0.93 ? p.W * 0.93 / natural : 1.0

            var total = g * Double(idxs.count - 1)
            for (n, i) in idxs.enumerated() { total += localW[n] * tileScale(weights[i]) * fit * squeeze }
            var x = p.W / 2 - total / 2
            let rowY = p.rowY(s.line, row, cy: rowCY)
            for (n, i) in idxs.enumerated() {
                let w = ws[i]
                let f = weights[i]
                let sc = tileScale(f) * fit * squeeze
                let tw = localW[n] * sc
                let th = tileH * sc
                let lift = fs * 0.11 * f * liftK * fit * squeeze
                let c = CGPoint(x: x + tw / 2, y: rowY - lift)
                let gl = env.reduceMotion ? -1 : glint(s.line, i, t: t)
                let (ga, gb) = glyphSpan(p, s.line, i, w)
                out.append(Tile(line: s.line, wordIndex: i, word: w, center: c, width: tw, height: th,
                                scale: sc, focus: f, presence: presence, glint: gl, glyphMin: ga, glyphMax: gb))
                x += tw + g * squeeze
            }
        }
        return out
    }

    // MARK: Drawing

    static func draw(_ p: EffectLayout, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let cy = p.centreY(env)
        let stage = p.onStage(t, enter: enter, exit: exit)
        guard !stage.isEmpty else { return }
        let tint = tint(env)
        for s in stage {
            let tiles = layout(p, s, t: t, env: env, cy: cy)
            guard !tiles.isEmpty else { continue }
            draw(tiles, p: p, t: t, env: env, tint: tint, ctx: &ctx)
        }
    }

    private static func draw(_ tiles: [Tile], p: EffectLayout, t: Double, env: StyleEnvironment, tint: RGBA, ctx: inout GraphicsContext) {
        let fs = p.fontSize

        // 1. Soft contact shadows on the surface below the shelf.
        ctx.drawLayer { l in
            l.addFilter(.blur(radius: fs * 0.34))
            for tile in tiles {
                let r = CGRect(x: tile.center.x - tile.width / 2, y: tile.center.y - tile.height / 2,
                               width: tile.width, height: tile.height)
                let cr = min(tile.height / 2, fs * 0.43 * tile.scale)
                l.fill(Path(roundedRect: r.offsetBy(dx: 0, dy: fs * 0.16 * tile.scale), cornerRadius: cr, style: .continuous),
                       with: .color(.black.opacity(tile.presence * (0.34 + 0.3 * tile.focus))))
            }
        }

        // 2. Coloured light spilling from the focused tile.
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            l.addFilter(.blur(radius: fs * 0.46))
            for tile in tiles where tile.focus > 0.02 {
                let grow = fs * 0.04
                let r = CGRect(x: tile.center.x - tile.width / 2 - grow, y: tile.center.y - tile.height / 2 - grow,
                               width: tile.width + grow * 2, height: tile.height + grow * 2)
                let cr = min(r.height / 2, fs * 0.43 * tile.scale + grow)
                l.fill(Path(roundedRect: r, cornerRadius: cr, style: .continuous),
                       with: .color(tint.alpha(0.36 * tile.focus * tile.presence).color))
            }
        }

        // 3. Tiles, furthest (least focused) first so the active pane sits in front.
        let ordered = tiles.sorted {
            if $0.focus != $1.focus { return $0.focus < $1.focus }
            return $0.wordIndex < $1.wordIndex
        }
        for tile in ordered { draw(tile, p: p, t: t, env: env, tint: tint, ctx: &ctx) }
    }

    private static func draw(_ tile: Tile, p: EffectLayout, t: Double, env: StyleEnvironment, tint: RGBA, ctx: inout GraphicsContext) {
        let fs = p.fontSize
        let f = tile.focus
        let sc = tile.scale
        let padX = fs * 0.34
        let localW = (tile.glyphMax - tile.glyphMin) + 2 * padX
        let localH = fs * 1.36
        let cr = min(localH / 2, fs * 0.43)
        let rect = CGRect(x: -localW / 2, y: -localH / 2, width: localW, height: localH)
        let card = Path(roundedRect: rect, cornerRadius: cr, style: .continuous)

        var g = ctx
        g.opacity *= tile.presence
        if tile.presence <= 0.002 { return }
        g.translateBy(x: tile.center.x, y: tile.center.y)
        g.scaleBy(x: sc, y: sc)
        g.clip(to: card)

        // Glass body: clear at the top, picking up the highlight tint towards the bottom.
        let top = RGBA(1, 1, 1, 0.13 + 0.07 * f)
        let mid = RGBA(1, 1, 1, 0.05)
        let low = tint.alpha(min(1, 0.09 + 0.08 * f))
        g.fill(Path(rect), with: .linearGradient(Gradient(stops: [
            .init(color: top.color, location: 0), .init(color: mid.color, location: 0.5), .init(color: low.color, location: 1),
        ]), startPoint: CGPoint(x: rect.minX, y: rect.minY), endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))

        // Light diffusing through the glass: a cool spot upper left, album colour low right.
        g.drawLayer { l in
            l.clip(to: card)
            l.blendMode = .plusLighter
            l.addFilter(.blur(radius: fs * 0.36))
            l.fill(FX.circle(CGPoint(x: localW * 0.33, y: localH * 0.27), fs * 0.56),
                   with: .color(tint.alpha(0.15 + 0.22 * f).color))
            l.fill(FX.circle(CGPoint(x: -localW * 0.3, y: -localH * 0.3), fs * 0.45),
                   with: .color(RGBA(1, 1, 1, 0.08 + 0.08 * f).color))
        }

        // Soft diagonal sheen over the upper-left face.
        g.fill(Path(rect), with: .linearGradient(Gradient(stops: [
            .init(color: RGBA(1, 1, 1, 0.08 + 0.07 * f).color, location: 0),
            .init(color: RGBA(1, 1, 1, 0).color, location: 0.55),
        ]), startPoint: CGPoint(x: rect.minX, y: rect.minY), endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))

        // Glare: a slanted band of light crossing the tile as focus arrives.
        if tile.glint >= 0, tile.glint < 1, !env.reduceMotion {
            let x = lerp(-localW * 0.95, localW * 0.95, Ease.outCubic(tile.glint))
            let bandW = localW * 0.24 + fs * 0.24
            let ga = 0.32 * (0.3 + 0.7 * f) * tile.presence
            var sweep = g
            sweep.blendMode = .plusLighter
            sweep.clip(to: card)
            sweep.translateBy(x: x, y: 0)
            sweep.rotate(by: .radians(-0.3))
            sweep.fill(Path(CGRect(x: -bandW / 2, y: -localH * 1.3, width: bandW, height: localH * 2.6)),
                       with: .linearGradient(Gradient(colors: [RGBA(1, 1, 1, 0).color, RGBA(1, 1, 1, ga).color, RGBA(1, 1, 1, 0).color]),
                                             startPoint: CGPoint(x: -bandW / 2, y: 0), endPoint: CGPoint(x: bandW / 2, y: 0)))
        }

        // Text: glyphs left edge at the word origin, vertically centred in the pane.
        let white = RGBA(1, 1, 1)
        let unlit = env.colors.secondary.mix(env.colors.text, 0.12).alpha(0.95)
        let lit = env.colors.text.mix(white, 0.14)
        if let shape = p.shape(tile.line, tile.wordIndex) {
            let w = tile.word
            let dur = max(w.end - w.start, 0.1)
            let span = max(tile.glyphMax - tile.glyphMin, 1)
            var levels = [Double](repeating: 0, count: shape.letters.count)
            var flashes = [Double](repeating: 0, count: shape.letters.count)
            for (i, letter) in shape.letters.enumerated() {
                let local = (letter.x0 - tile.glyphMin + 0.35 * (letter.x1 - letter.x0)) / span
                let at = w.start + 0.95 * dur * clamp01(local)
                let age = t - at
                levels[i] = Attack.light(age, tau: 0.028)
                flashes[i] = age > 0 ? levels[i] * exp(-age / 0.3) : 0
            }
            var word = g
            word.translateBy(x: -(tile.glyphMin + tile.glyphMax) / 2, y: 0)
            if f > 0.04 {
                var bloom = Path()
                for (i, letter) in shape.letters.enumerated() where levels[i] > 0.05 { bloom.addPath(letter.path) }
                if !bloom.isEmpty {
                    word.drawLayer { l in
                        l.blendMode = .plusLighter
                        l.addFilter(.blur(radius: fs * 0.16))
                        l.fill(bloom, with: .color(tint.mix(white, 0.4).alpha(0.44 * f).color))
                    }
                }
            }
            for (i, letter) in shape.letters.enumerated() {
                let col = unlit.mix(lit, levels[i]).mix(white, 0.24 * flashes[i] * (0.4 + 0.6 * f))
                word.fill(letter.path, with: .color(col.alpha(0.97).color))
            }
        }

        // Rim lit from the upper left, plus the inner edge of the glass.
        let rimW = max(0.9, fs * 0.028)
        let rimRect = rect.insetBy(dx: rimW * 0.5, dy: rimW * 0.5)
        g.stroke(Path(roundedRect: rimRect, cornerRadius: max(1, cr - rimW * 0.5), style: .continuous),
                 with: .linearGradient(Gradient(stops: [
                    .init(color: RGBA(1, 1, 1, 0.86).color, location: 0),
                    .init(color: RGBA(1, 1, 1, 0.26).color, location: 0.36),
                    .init(color: RGBA(1, 1, 1, 0.18).color, location: 0.62),
                    .init(color: tint.mix(white, 0.3).alpha(min(1, 0.55 + 0.35 * f)).color, location: 1),
                 ]), startPoint: CGPoint(x: rect.minX, y: rect.minY), endPoint: CGPoint(x: rect.maxX, y: rect.maxY)),
                 lineWidth: rimW)
        let inset = max(1.6, fs * 0.075)
        let inner = rect.insetBy(dx: inset, dy: inset)
        if inner.width > 3, inner.height > 3 {
            g.stroke(Path(roundedRect: inner, cornerRadius: max(0.8, cr - inset), style: .continuous),
                     with: .linearGradient(Gradient(colors: [RGBA(1, 1, 1, 0.22).color, RGBA(1, 1, 1, 0.02).color,
                                                             tint.alpha(0.26).color]),
                                           startPoint: CGPoint(x: rect.minX, y: rect.minY),
                                           endPoint: CGPoint(x: rect.maxX, y: rect.maxY)),
                     lineWidth: max(0.6, fs * 0.016))
        }

        // A small polished highlight along the top-left lip.
        let gw = min(localW * 0.26, fs * 0.75)
        let gloss = CGRect(x: rect.minX + fs * 0.24, y: rect.minY + fs * 0.095, width: max(gw, fs * 0.2), height: fs * 0.055)
        g.fill(Path(roundedRect: gloss, cornerRadius: fs * 0.03, style: .continuous),
               with: .color(.white.opacity(0.24 + 0.24 * f)))
    }
}
