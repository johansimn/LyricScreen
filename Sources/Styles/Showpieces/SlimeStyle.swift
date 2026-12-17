import SwiftUI
import AppKit
import CoreText

/// Slime: every word is born from goo. A glob of album-coloured slime swells on the drippy
/// ceiling, lets go, falls and splats on the word's baseline, then pulls itself up out of the
/// puddle into fat bubble letters that firm up into glossy gel type. Sung words swell and jiggle
/// on their beat and brighten as the karaoke edge passes. When the line is done it melts: the
/// letters sag, turn back to goo, drip and pour down into the vat, which reaches up to slurp
/// them in. All motion is closed-form in song time.
struct SlimeStyle: LyricStyle {
    // MARK: - Model

    struct GelLetter: @unchecked Sendable {
        let path: Path          // word-local: left edge x = 0, vertical centre y = 0
        let spec: Path          // specular streak inside the top edges
        let shade: Path         // darker band inside the bottom edges
        let box: CGRect
        let rise: Double        // 0 (left) ... 1 (right): formation stagger
        let glint: CGPoint?     // a wet highlight dot
        let drip: CGPoint?      // a point on the letter's bottom a drip can hang from
        let hangs: Bool         // carries a resting drip once formed
        let meltDelay: Double   // fraction of the melt
        let dripPeriod: Double
        let dripPhase: Double
    }

    struct GelWord: @unchecked Sendable {
        let start, end: Double
        let ox, oy: Double      // left edge, vertical centre (canvas points)
        let width: Double
        let letters: [GelLetter]
        let glyphs: Path
        let rim: Path           // a ring around the glyphs, as a fill
        let spec: Path
        let shade: Path
        let glints: Path
        let fall: Double        // the glob lets go of the ceiling
        let land: Double        // the glob hits the baseline
        let globR: Double
        let dropX: Double
        let phase: Double
        let seed: Int
    }

    struct GelLine: Sendable {
        let words: [GelWord]
        let begin: Double
        let meltStart: Double
        let meltDur: Double
        let cx: Double
        let halfWidth: Double
        var gone: Double { meltStart + meltDur }
    }

    struct CeilingDrip: Sendable {
        let x, neck, length, period, phase: Double
    }

    struct VatBubble: Sendable {
        let x, r, period, phase: Double
    }

    struct Palette: Sendable {
        let deep, surface: RGBA
        let goo, unlit, lit, hot, rim, shade, light, shadow: RGBA
        let ceilTop, ceil, ceilEdge, vat, vatBottom, vatEdge: RGBA
        let spec: RGBA
        let lightBackdrop: Bool
    }

    struct Prepared: Sendable {
        let lines: [GelLine]
        let starts: [Double]
        let drips: [CeilingDrip]
        let bubbles: [VatBubble]
        let backdrop: CGImage?
        let pal: Palette
        let W, H, top, unit, fontSize: Double
        let baseline: Double    // word-local baseline y
        let ceilY, ceilAmp, vatY, vatAmp: Double
        let rimW: Double
        let fallDur, formDur: Double
        let firstEvent, lastEvent: Double
        let reduceMotion, lowPower: Bool
    }

    static let formLead = 0.78      // glob lets go this long before the word is sung
    static let bulgeLead = 0.26     // the glob swells on the ceiling before letting go
    static let settle = 0.80        // springs are at rest this long after landing

    // MARK: - Palette

    static func palette(_ env: StyleEnvironment) -> Palette {
        let album = env.albumBackground
        let signature = album == nil && env.colors == LyricColors()
        let deep = (album?.shadow ?? RGBA(0.020, 0.064, 0.044)).opaque
        let surface = (album?.surface ?? RGBA(0.060, 0.170, 0.128)).opaque
        let lightBackdrop = deep.luminance > 0.5
        let white = RGBA(1, 1, 1), black = RGBA(0, 0, 0)

        var goo: RGBA
        if signature {
            goo = RGBA(0.42, 0.96, 0.36)                      // classic slime green
        } else {
            let h = env.colors.highlight.opaque
            let mx = max(h.r, h.g, h.b), mn = min(h.r, h.g, h.b)
            let sat = mx > 0 ? (mx - mn) / mx : 0
            if lightBackdrop {
                goo = h
            } else if sat < 0.12 {
                goo = h.mix(white, max(0, 0.82 - mx))          // a pale, silvery slime
            } else {
                goo = h.saturated(max(0.50, min(sat, 0.85)), value: max(mx, 0.86))
            }
        }
        goo = goo.opaque
        let ink = env.colors.text.opaque
        let unlit = goo.mix(deep, lightBackdrop ? 0.45 : 0.36)
        let lit = goo
        let hot = lightBackdrop ? goo.mix(black, 0.18) : goo.mix(ink, 0.30)
        return Palette(
            deep: deep, surface: surface,
            goo: goo, unlit: unlit, lit: lit, hot: hot,
            rim: goo.mix(black, 0.62),
            shade: goo.mix(black, 0.42),
            light: goo.mix(white, 0.50),
            shadow: lightBackdrop ? black.alpha(0.16) : deep.mix(black, 0.6).alpha(0.62),
            ceilTop: goo.mix(deep, 0.86),
            ceil: goo.mix(deep, 0.60),
            ceilEdge: goo.mix(deep, 0.22),
            vat: goo.mix(deep, 0.52),
            vatBottom: goo.mix(deep, 0.84),
            vatEdge: goo.mix(white, 0.18),
            spec: RGBA(1, 1, 1),
            lightBackdrop: lightBackdrop
        )
    }

    // MARK: - Preparation

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let top = Double(env.topInset)
        let usable = max(H - top, 1)
        let full = env.surface == .fullScreen
        let rm = env.reduceMotion, low = env.lowPower
        let pal = Self.palette(env)

        let layout = EffectBuilder.build(.aurora, tl, env: env,
                                         options: .init(baseSize: full ? 96 : 80, wrap: 0.78, lineSpacing: 1.22,
                                                        rounded: true, weight: .heavy),
                                         spans: { _ in [] })
        let fs = layout.fontSize
        let unit = layout.unit
        let baseline = (layout.ascent - layout.descent) / 2
        let ceilDepth = usable * 0.058
        let ceilY = top + ceilDepth
        let vatY = top + usable * 0.885
        let cy = top + usable * 0.47
        let cx = W / 2
        let fallDur = rm ? 0.16 : 0.32
        let formDur = rm ? 0.34 : 0.44

        var cache: [String: WordGeo] = [:]
        var glyphCache: [UInt64: GlyphGeo] = [:]
        var lines: [GelLine] = []
        var starts: [Double] = []
        var running = -Double.infinity
        var prevMelt = -Double.infinity
        for (li, line) in layout.lines.enumerated() {
            var words: [GelWord] = []
            var minX = Double.infinity, maxX = -Double.infinity
            for (wi, w) in line.words.enumerated() {
                guard let shape = layout.shape(line, wi), !shape.letters.isEmpty else { continue }
                let key = w.text
                let geo = cache[key] ?? Self.wordGeo(shape, fs: fs, glyphCache: &glyphCache)
                cache[key] = geo
                let o = layout.origin(line, w, cx: cx, cy: cy)
                minX = min(minX, o.x); maxX = max(maxX, o.x + w.width)
                var letters: [GelLetter] = []
                for (k, g) in geo.letters.enumerated() {
                    let (h0, h1, h2) = hash3(li, wi * 64 + k, 7, env.seed)
                    letters.append(GelLetter(path: g.path, spec: g.spec, shade: g.shade, box: g.box,
                                             rise: w.width > 0 ? clamp01(g.box.midX / w.width) : 0,
                                             glint: g.glint, drip: g.drip,
                                             hangs: g.drip != nil && h0 < (low ? 0.22 : 0.38),
                                             meltDelay: 0.03 * h1 + 0.08 * clamp01((o.x + g.box.midX - cx) / (W * 0.78) + 0.5)
                                                 + 0.09 * Double(line.rows - 1 - w.row) / Double(max(line.rows - 1, 1)),
                                             dripPeriod: 2.6 + 2.4 * h2, dripPhase: h0 * 7.3 + h1))
                }
                let (r0, r1, _) = hash3(li, wi, 3, env.seed)
                let globR = min(max(w.width * 0.19, fs * 0.22), fs * 0.40)
                // Wait for the previous line to start pouring away, but still form by the time it is sung.
                var fall = w.start - Self.formLead + (rm ? 0.2 : 0)
                fall = max(fall, min(prevMelt + 0.30, w.start - 0.36))
                words.append(GelWord(start: w.start, end: w.end, ox: o.x, oy: o.y, width: w.width,
                                     letters: letters, glyphs: shape.glyphs, rim: geo.rim, spec: geo.spec,
                                     shade: geo.shade, glints: geo.glints,
                                     fall: fall, land: fall + fallDur, globR: globR,
                                     dropX: o.x + w.width / 2 + (r0 - 0.5) * 0.30 * w.width,
                                     phase: r1 * 6.283, seed: li * 131 + wi))
            }
            guard !words.isEmpty else { continue }
            let next = li + 1 < layout.lines.count ? layout.lines[li + 1].start : Double.infinity
            let lastStart = words.map(\.start).max() ?? line.start
            var meltStart: Double
            if next.isFinite && next - line.lastWordEnd < 4 {
                meltStart = min(max(next - 1.0, lastStart + 0.12), next - 0.6)
            } else {
                meltStart = max(line.lastWordEnd + 1.3, lastStart + 0.12)
            }
            meltStart = max(meltStart, (words.map(\.land).min() ?? line.start) + 0.6)
            let meltDur = next.isFinite ? min(0.95, max(0.55, next + 0.05 - meltStart)) : 0.95
            let begin = (words.map(\.fall).min() ?? line.start) - Self.bulgeLead
            running = max(running, begin)
            prevMelt = meltStart
            starts.append(running)
            lines.append(GelLine(words: words, begin: begin, meltStart: meltStart, meltDur: meltDur,
                                 cx: (minX + maxX) / 2, halfWidth: max(fs, (maxX - minX) / 2)))
        }

        var rng = SeededRandom(env.seed, 0x511AE)
        let dripCount = rm || low ? 4 : (full ? 7 : 6)
        var drips: [CeilingDrip] = []
        for i in 0..<dripCount {
            drips.append(CeilingDrip(x: (Double(i) + 0.2 + rng.range(0, 0.6)) / Double(dripCount),
                                     neck: rng.range(26, 42) * max(unit, 0.4),
                                     length: rng.range(0.9, 2.2) * ceilDepth,
                                     period: rng.range(3.4, 6.5), phase: rng.unit()))
        }
        let bubbleCount = low ? 3 : (full ? 7 : 5)
        var bubbles: [VatBubble] = []
        for i in 0..<bubbleCount {
            bubbles.append(VatBubble(x: (Double(i) + 0.15 + rng.range(0, 0.7)) / Double(bubbleCount),
                                     r: rng.range(3, 8) * max(unit, 0.4),
                                     period: rng.range(2.6, 5.2), phase: rng.unit()))
        }

        let backdrop = Self.bakeBackdrop(W: W, H: H, top: top, cy: cy, pal: pal)
        let first = lines.first?.begin ?? 0
        let last = lines.last.map { $0.gone } ?? 0
        return Prepared(lines: lines, starts: starts, drips: drips, bubbles: bubbles, backdrop: backdrop, pal: pal,
                        W: W, H: H, top: top, unit: unit, fontSize: fs, baseline: baseline,
                        ceilY: ceilY, ceilAmp: ceilDepth * 0.26, vatY: vatY, vatAmp: max(2, usable * 0.006),
                        rimW: max(1.0, fs * 0.034), fallDur: fallDur, formDur: formDur,
                        firstEvent: first, lastEvent: last + 1.6, reduceMotion: rm, lowPower: low)
    }

    // MARK: - Glyph geometry

    struct LetterGeo {
        let path: Path
        let spec: Path
        let shade: Path
        let box: CGRect
        let glint: CGPoint?
        let drip: CGPoint?
    }

    struct WordGeo {
        let letters: [LetterGeo]
        let rim: Path
        let spec: Path
        let shade: Path
        let glints: Path
    }

    /// One glyph's gel geometry, at the position it was first seen (box.minX says where).
    struct GlyphGeo {
        let spec: Path
        let shade: Path
        let rim: Path
        let box: CGRect
        let glint: CGPoint?
        let drip: CGPoint?
    }

    /// Gel geometry is built per distinct glyph shape (boolean path ops are the costly part of
    /// prepare) and shifted into place for every word that uses it.
    private static func wordGeo(_ shape: WordShape, fs: Double, glyphCache: inout [UInt64: GlyphGeo]) -> WordGeo {
        var letters: [LetterGeo] = []
        var spec = Path(), shade = Path(), glints = Path(), rim = Path()
        let gr = fs * 0.034
        for l in shape.letters {
            let box = l.path.boundingRect
            guard !box.isNull, box.width > 0.5, box.height > 0.5 else { continue }
            let key = glyphKey(l.path, minX: box.minX)
            let geo: GlyphGeo
            if let hit = glyphCache[key] {
                geo = hit
            } else {
                let (s, d) = bands(l.path, fs: fs)
                geo = GlyphGeo(spec: s, shade: d,
                               rim: l.path.strokedPath(StrokeStyle(lineWidth: max(2.0, fs * 0.068), lineCap: .round, lineJoin: .round)),
                               box: box, glint: findGlint(l.path, box: box, r: gr), drip: findDrip(l.path, box: box, fs: fs))
                glyphCache[key] = geo
            }
            let dx = box.minX - geo.box.minX
            let s = geo.spec.offsetBy(dx: dx, dy: 0), d = geo.shade.offsetBy(dx: dx, dy: 0)
            spec.addPath(s)
            shade.addPath(d)
            rim.addPath(geo.rim.offsetBy(dx: dx, dy: 0))
            let glint = geo.glint.map { CGPoint(x: $0.x + dx, y: $0.y) }
            let drip = geo.drip.map { CGPoint(x: $0.x + dx, y: $0.y) }
            if let g = glint { glints.addEllipse(in: CGRect(x: g.x - gr * 1.25, y: g.y - gr * 0.85, width: gr * 2.5, height: gr * 1.7)) }
            letters.append(LetterGeo(path: l.path, spec: s, shade: d, box: box, glint: glint, drip: drip))
        }
        return WordGeo(letters: letters, rim: rim, spec: spec, shade: shade, glints: glints)
    }

    /// A position-independent fingerprint of a glyph outline (coordinates to 1/64 pt).
    private static func glyphKey(_ path: Path, minX: Double) -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        func mix(_ v: Double) {
            h = (h ^ UInt64(bitPattern: Int64((v * 64).rounded()))) &* 0x100000001b3
        }
        func pt(_ p: CGPoint) { mix(p.x - minX); mix(p.y) }
        path.forEach { e in
            switch e {
            case .move(let p): mix(1); pt(p)
            case .line(let p): mix(2); pt(p)
            case .quadCurve(let p, let c): mix(3); pt(p); pt(c)
            case .curve(let p, let c1, let c2): mix(4); pt(p); pt(c1); pt(c2)
            case .closeSubpath: mix(5)
            }
        }
        return h
    }

    /// The specular streak (a band a little inside every top edge, kept off the side edges) and
    /// the darker band along every bottom edge, from boolean ops on the outline.
    private static func bands(_ letter: Path, fs: Double) -> (Path, Path) {
        let a = letter.cgPath
        func shifted(_ dx: Double, _ dy: Double) -> CGPath {
            var m = CGAffineTransform(translationX: dx, y: dy)
            return a.copy(using: &m) ?? a
        }
        let d = fs * 0.032, k = fs * 0.058, s = fs * 0.046
        let band = shifted(0, d).subtracting(shifted(0, d + k)).intersection(a)
        let spec = band.intersection(shifted(s, 0)).intersection(shifted(-s, 0))
        let shade = a.subtracting(shifted(0, -fs * 0.072))
        return (Path(spec), Path(shade))
    }

    private static func findGlint(_ path: Path, box: CGRect, r: Double) -> CGPoint? {
        let tries: [(Double, Double)] = [(0.26, 0.20), (0.34, 0.16), (0.20, 0.30), (0.42, 0.22), (0.30, 0.36),
                                         (0.50, 0.18), (0.24, 0.46), (0.58, 0.28), (0.40, 0.50)]
        for (a, b) in tries {
            let p = CGPoint(x: box.minX + box.width * a, y: box.minY + box.height * b)
            if path.contains(p), path.contains(CGPoint(x: p.x - r * 1.4, y: p.y)), path.contains(CGPoint(x: p.x + r * 1.4, y: p.y)),
               path.contains(CGPoint(x: p.x, y: p.y - r)), path.contains(CGPoint(x: p.x, y: p.y + r)) {
                return p
            }
        }
        return nil
    }

    private static func findDrip(_ path: Path, box: CGRect, fs: Double) -> CGPoint? {
        let y = box.maxY - fs * 0.05
        let half = fs * 0.032
        for f in [0.5, 0.42, 0.58, 0.34, 0.66, 0.26, 0.74, 0.18, 0.82] {
            let x = box.minX + box.width * f
            if path.contains(CGPoint(x: x, y: y)), path.contains(CGPoint(x: x - half, y: y)),
               path.contains(CGPoint(x: x + half, y: y)) {
                return CGPoint(x: x, y: y)
            }
        }
        return nil
    }

    // MARK: - Backdrop (baked once)

    private static func bakeBackdrop(W: Double, H: Double, top: Double, cy: Double, pal: Palette) -> CGImage? {
        guard W > 2, H > 2, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let scale = min(1.0, 2048.0 / max(W, H))
        let pw = max(1, Int((W * scale).rounded())), ph = max(1, Int((H * scale).rounded()))
        guard let cg = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        cg.translateBy(x: 0, y: CGFloat(ph))
        cg.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
        func c(_ x: RGBA) -> CGColor { CGColor(srgbRed: x.r, green: x.g, blue: x.b, alpha: x.a) }
        let black = RGBA(0, 0, 0)
        let lightBg = pal.lightBackdrop
        let topC = lightBg ? pal.deep.mix(pal.surface, 0.3) : pal.deep.mix(black, 0.25)
        let midC = lightBg ? pal.deep : pal.surface.mix(pal.deep, 0.45)
        let botC = lightBg ? pal.deep.mix(pal.surface, 0.4) : pal.deep.mix(black, 0.15)
        if let g = CGGradient(colorsSpace: space, colors: [c(topC), c(midC), c(botC)] as CFArray, locations: [0, 0.5, 1]) {
            cg.drawLinearGradient(g, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: H),
                                  options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        // A soft album-coloured glow behind the lyrics.
        let glowA = lightBg ? 0.05 : 0.11
        if let g = CGGradient(colorsSpace: space, colors: [c(pal.goo.alpha(glowA)), c(pal.goo.alpha(glowA * 0.35)), c(pal.goo.alpha(0))] as CFArray,
                              locations: [0, 0.55, 1]) {
            cg.saveGState()
            cg.translateBy(x: W / 2, y: cy)
            cg.scaleBy(x: 1, y: 0.62)
            cg.drawRadialGradient(g, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: W * 0.52, options: [])
            cg.restoreGState()
        }
        // Vignette.
        if !lightBg, let g = CGGradient(colorsSpace: space, colors: [c(black.alpha(0)), c(black.alpha(0.42))] as CFArray, locations: [0, 1]) {
            cg.saveGState()
            cg.translateBy(x: W / 2, y: H / 2)
            cg.scaleBy(x: 1, y: H / W)
            cg.drawRadialGradient(g, startCenter: .zero, startRadius: W * 0.36, endCenter: .zero, endRadius: W * 0.78,
                                  options: [.drawsAfterEndLocation])
            cg.restoreGState()
        }
        return cg.makeImage()
    }

    // MARK: - View

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas { ctx, _ in
            Self.draw(&ctx, p, t)
        }
        .frame(width: env.canvas.width, height: env.canvas.height)
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        guard !p.lines.isEmpty else { return .idle(until: nil) }
        if t < p.firstEvent - 0.6 { return .idle(until: p.firstEvent - 0.6) }
        if t > p.lastEvent { return .idle(until: nil) }
        let full: Float = p.reduceMotion ? 30 : (p.lowPower ? 60 : 120)
        // Between lines only the ceiling, the vat and stray drips move: half rate is plenty.
        let i = Self.visibleIndex(p, t + 0.05)
        if i >= 0 {
            for j in max(0, i - 3)...i where t < p.lines[j].gone + 1.6 { return .animating(fps: full) }
        }
        return .animating(fps: min(full, p.reduceMotion ? 30 : 60))
    }

    private static func visibleLines(_ p: Prepared, _ t: Double) -> [Int] {
        var lo = 0, hi = p.starts.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if p.starts[mid] <= t { lo = mid + 1 } else { hi = mid }
        }
        let i = lo - 1
        guard i >= 0 else { return [] }
        var out: [Int] = []
        for j in max(0, i - 3)...i where t < p.lines[j].gone { out.append(j) }
        return out
    }

    @MainActor
    private static func draw(_ ctx: inout GraphicsContext, _ p: Prepared, _ t: Double) {
        let rect = CGRect(x: 0, y: 0, width: p.W, height: p.H)
        if let bg = p.backdrop {
            ctx.draw(Image(decorative: bg, scale: 1), in: rect)
        } else {
            ctx.fill(Path(rect), with: .color(p.pal.deep.color))
        }
        let visible = visibleLines(p, t)
        drawCeilingDroplets(&ctx, p, t)
        var splash = Path()
        for li in visible {
            drawLine(&ctx, p, p.lines[li], t, splash: &splash)
        }
        if !splash.isEmpty {
            ctx.stroke(splash, with: .color(p.pal.rim.color), lineWidth: p.rimW * 0.9)
            ctx.fill(splash, with: .color(p.pal.unlit.color))
        }
        drawCeiling(&ctx, p, t)
        drawVat(&ctx, p, t)
    }

    // MARK: - Lyrics

    @MainActor
    private static func drawLine(_ ctx: inout GraphicsContext, _ p: Prepared, _ line: GelLine, _ t: Double,
                                 splash: inout Path) {
        let melting = t >= line.meltStart
        for w in line.words {
            if melting {
                if w.land + 0.1 < line.meltStart {
                    drawMelting(&ctx, p, line, w, t)
                    if !p.lowPower && !p.reduceMotion { addVatSplash(&splash, p, line, w, t) }
                }
                continue
            }
            if t < w.fall - bulgeLead { continue }
            if t < w.land {
                drawGlob(&ctx, p, w, t)
            } else if t < w.land + settle {
                drawForming(&ctx, p, w, t)
                if !p.lowPower && !p.reduceMotion { addSplash(&splash, p, w, t) }
            } else {
                drawHeld(&ctx, p, w, t)
            }
        }
    }

    /// How strongly a word is being sung (0...1).
    private static func activity(_ w: GelWord, _ t: Double) -> Double {
        smoothstep(w.start - 0.06, w.start + 0.08, t) * (1 - smoothstep(w.end, w.end + 0.40, t))
    }

    private static func bodyColor(_ p: Prepared, _ w: GelWord, _ t: Double) -> RGBA {
        let prog = clamp01((t - w.start) / max(w.end - w.start, 0.1))
        let act = activity(w, t)
        let lit = p.pal.lit.mix(p.pal.hot, act)
        return p.pal.unlit.mix(lit, prog)
    }

    // A glob swelling on the ceiling, then falling with a strand that snaps.
    @MainActor
    private static func drawGlob(_ ctx: inout GraphicsContext, _ p: Prepared, _ w: GelWord, _ t: Double) {
        let pal = p.pal, r = w.globR
        let rm = p.reduceMotion
        let cx = w.ox + w.width / 2
        let landY = w.oy + p.baseline
        var body = Path()
        var center: CGPoint
        var rx = r, ry = r
        if rm {
            // Reduced motion: the glob condenses just above its word.
            let k = smoothstep(w.fall - bulgeLead, w.land, t)
            center = CGPoint(x: cx, y: landY - p.fontSize * 0.45 * (1 - k))
            rx = r * (0.4 + 0.6 * k); ry = rx
            body.addEllipse(in: CGRect(x: center.x - rx, y: center.y - ry, width: rx * 2, height: ry * 2))
            var c = ctx
            c.opacity = k
            gelBlob(&c, body, center: center, rx: rx, ry: ry, color: pal.unlit, pal: pal, unit: p.unit)
            return
        }
        let edge = ceilingEdge(p, w.dropX, t)
        if t < w.fall {
            // Swelling drip on the ceiling.
            let b = smoothstep(w.fall - bulgeLead, w.fall, t)
            let br = r * (0.35 + 0.65 * b)
            let len = r * (0.15 + 1.15 * b)
            center = CGPoint(x: w.dropX, y: edge + len)
            body = dripShape(x: w.dropX, y: edge - 4 * p.unit, neck: r * (1.3 - 0.5 * b), length: len + 4 * p.unit, bulb: br)
            rx = br; ry = br
        } else {
            let u = clamp01((t - w.fall) / p.fallDur)
            let y0 = edge + r * 1.3
            let x = w.dropX + (cx - w.dropX) * smoothstep(0, 1, u)
            let y = y0 + (landY - y0) * u * u
            center = CGPoint(x: x, y: y)
            rx = r * (1 - 0.16 * u)
            ry = r * (1 + 0.34 * u)
            let tail = r * (0.5 + 0.9 * u)
            body = teardrop(center, rx: rx, ry: ry, tail: tail)
            // The strand back to the ceiling thins and snaps.
            let snap = 0.55
            if u < snap {
                let k = u / snap
                let topY = edge - 2
                let botY = y - ry - tail * 0.7
                if botY > topY {
                    body.addPath(strand(x0: w.dropX, y0: topY, x1: x, y1: botY,
                                        w0: r * 0.85 * (1 - k * 0.6), w1: r * 0.45 * (1 - k * 0.5), pinch: 1 - k))
                }
            } else if u < snap + 0.35 {
                // The upper stub springs back into the ceiling.
                let k = (u - snap) / 0.35
                let len = r * 1.2 * (1 - Ease.outCubic(k))
                body.addPath(dripShape(x: w.dropX, y: edge - 2, neck: r * 0.55, length: len, bulb: r * 0.18 * (1 - k)))
            }
        }
        gelBlob(&ctx, body, center: center, rx: rx, ry: ry, color: pal.unlit, pal: pal, unit: p.unit)
    }

    /// Fills a goo shape with a rim, a lighter core and a glint.
    @MainActor
    private static func gelBlob(_ ctx: inout GraphicsContext, _ body: Path, center: CGPoint, rx: Double, ry: Double,
                                color: RGBA, pal: Palette, unit: Double) {
        let rimW = max(1.6, 2.6 * unit)
        ctx.stroke(body, with: .color(pal.rim.color), style: StrokeStyle(lineWidth: rimW * 2, lineJoin: .round))
        ctx.fill(body, with: .color(color.color))
        let core = Path(ellipseIn: CGRect(x: center.x - rx * 0.78, y: center.y - ry * 0.86, width: rx * 1.3, height: ry * 1.3))
        ctx.fill(core, with: .color(pal.light.alpha(0.30).color))
        let g = Path(ellipseIn: CGRect(x: center.x - rx * 0.55, y: center.y - ry * 0.62, width: rx * 0.46, height: ry * 0.30))
        ctx.fill(g, with: .color(pal.spec.alpha(0.88).color))
    }

    // The puddle pulls itself up into letters.
    @MainActor
    private static func drawForming(_ ctx: inout GraphicsContext, _ p: Prepared, _ w: GelWord, _ t: Double) {
        let pal = p.pal, fs = p.fontSize
        let rm = p.reduceMotion
        let a = t - w.land
        let spread = rm ? Ease.outCubic(clamp01(a / 0.24)) : Ease.spring(a, response: 0.34, damping: 0.50)
        let sx0 = 0.04
        let sx = sx0 + (1 - sx0) * spread
        let ax = w.ox + w.width / 2, ay = w.oy + p.baseline
        let fw = clamp01(a / p.formDur)
        let sw0 = w.globR * 1.9
        let sw = sw0 * (1 - smoothstep(0.05, 1.0, fw))
        let bandA = smoothstep(0.55, 1.0, fw)
        let glintA = smoothstep(0.35, 0.85, fw)
        var body = Path(), spec = Path(), shade = Path(), glints = Path()
        let gr = fs * 0.034
        var syAvg = 0.0
        var transforms: [CGAffineTransform] = []
        transforms.reserveCapacity(w.letters.count)
        for l in w.letters {
            let ai = a - 0.02 - 0.14 * l.rise
            let ry = rm ? Ease.outCubic(clamp01(ai / 0.28)) : Ease.spring(ai, response: 0.40, damping: 0.46)
            let sy = 0.03 + 0.97 * ry
            syAvg += sy
            let T = CGAffineTransform(a: sx, b: 0, c: 0, d: sy, tx: ax + (w.ox - ax) * sx, ty: ay + (w.oy - ay) * sy)
            transforms.append(T)
            body.addPath(l.path, transform: T)
            if bandA > 0.01 {
                spec.addPath(l.spec, transform: T)
                shade.addPath(l.shade, transform: T)
            }
            if glintA > 0.01, let g = l.glint {
                let c = g.applying(T)
                glints.addEllipse(in: CGRect(x: c.x - gr * 1.25, y: c.y - gr * 0.85, width: gr * 2.5, height: gr * 1.7))
            }
        }
        syAvg /= Double(max(w.letters.count, 1))

        // Gooey bridges between neighbouring letters thin out and snap.
        if !p.lowPower && w.letters.count > 1 {
            let th = fs * 0.10 * (1 - smoothstep(0.78, 0.97, fw))
            if th > 0.4 {
                let pinch = 1 - smoothstep(0.62, 0.90, fw)
                for i in 0..<(w.letters.count - 1) {
                    let l0 = w.letters[i], l1 = w.letters[i + 1]
                    let x0 = (l0.box.maxX - fs * 0.04)
                    let x1 = (l1.box.minX + fs * 0.04)
                    guard x1 > x0 - fs * 0.02 else { continue }
                    let yl = p.baseline - fs * 0.16
                    let pa = CGPoint(x: x0, y: yl).applying(transforms[i])
                    let pb = CGPoint(x: x1, y: yl).applying(transforms[i + 1])
                    body.addPath(strand(x0: pa.x, y0: pa.y, x1: pb.x, y1: pb.y, w0: th, w1: th, pinch: pinch, horizontal: true))
                }
            }
        }

        let join = StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round)
        var s = join
        // Shadow
        let sh = body.offsetBy(dx: fs * 0.02, dy: fs * 0.065)
        ctx.fill(sh, with: .color(pal.shadow.color))
        if sw > 0.5 { s.lineWidth = sw; ctx.stroke(sh, with: .color(pal.shadow.color), style: s) }
        // Rim, body
        s.lineWidth = sw + p.rimW * 2
        ctx.stroke(body, with: .color(pal.rim.color), style: s)
        let col = bodyColor(p, w, t)
        ctx.fill(body, with: .color(col.color))
        if sw > 0.5 { s.lineWidth = sw; ctx.stroke(body, with: .color(col.color), style: s) }
        // Lighter core while it is still goo.
        let gooey = sw / sw0
        if gooey > 0.08 && !p.lowPower {
            let core = body.offsetBy(dx: -sw * 0.10, dy: -sw * 0.16)
            s.lineWidth = sw * 0.42
            let coreCol = bodyColor(p, w, t).mix(pal.light, 0.34 * gooey).color
            ctx.fill(core, with: .color(coreCol))
            ctx.stroke(core, with: .color(coreCol), style: s)
            // One big glint on the goo mass.
            let massW = sx * w.width + sw
            let massTop = ay - syAvg * (p.baseline + fs * 0.36) - sw * 0.5
            let gx = ax - massW * 0.32, gy = massTop + sw * 0.28 + fs * 0.05
            let gw = min(massW * 0.22, fs * 0.5) * (0.6 + 0.4 * gooey), gh = max(gr * 1.6, sw * 0.16)
            ctx.fill(Path(ellipseIn: CGRect(x: gx - gw / 2, y: gy - gh / 2, width: gw, height: gh)),
                     with: .color(pal.spec.alpha(0.80 * smoothstep(0.08, 0.4, gooey)).color))
        }
        if bandA > 0.01 {
            ctx.fill(shade, with: .color(pal.shade.alpha(0.55 * bandA).color))
            ctx.fill(spec, with: .color(pal.spec.alpha(0.55 * bandA).color))
        }
        if glintA > 0.01 { ctx.fill(glints, with: .color(pal.spec.alpha(0.90 * glintA).color)) }
    }

    private static func addSplash(_ path: inout Path, _ p: Prepared, _ w: GelWord, _ t: Double) {
        let tau = t - w.land
        let life = 0.46
        guard tau > 0.025, tau < life else { return }
        let fs = p.fontSize
        // A crown of droplets thrown up and out of the top of the splat.
        let x0 = w.ox + w.width / 2, y0 = w.oy + p.baseline - w.globR * 0.8
        let g = 3000 * p.unit
        for k in 0..<5 {
            let (h0, h1, h2) = hash3(w.seed, k, 11, 0x5A1)
            let dir: Double = k % 2 == 0 ? -1 : 1
            let vx = dir * (0.25 + 0.75 * h0) * (w.width * 1.2 + fs * 2.4)
            let vy = -(520 + 420 * h1) * p.unit
            let x = x0 + dir * w.globR * 0.5 + vx * tau
            let y = y0 + vy * tau + 0.5 * g * tau * tau
            let r = fs * (0.034 + 0.030 * h2) * (1 - 0.7 * tau / life)
            guard r > 0.3 else { continue }
            path.addEllipse(in: CGRect(x: x - r, y: y - r * 1.15, width: r * 2, height: r * 2.3))
        }
    }

    /// Goo thrown up where a melting word pours into the vat.
    private static func addVatSplash(_ path: inout Path, _ p: Prepared, _ line: GelLine, _ w: GelWord, _ t: Double) {
        let mid = w.letters[w.letters.count / 2]
        let hit = line.meltStart + line.meltDur * (mid.meltDelay + 0.58 * 0.80)
        let tau = t - hit
        let life = 0.55
        guard tau > 0, tau < life else { return }
        let fs = p.fontSize
        let g = 2800 * p.unit
        for k in 0..<5 {
            let (h0, h1, h2) = hash3(w.seed, k, 29, 0x7A7)
            let x0 = w.ox + w.width * (0.15 + 0.7 * h0)
            let vx = (h1 - 0.5) * 2 * (90 + 0.35 * w.width) * p.unit
            let vy = -(300 + 380 * h2) * p.unit
            let x = x0 + vx * tau
            let y = p.vatY + vy * tau + 0.5 * g * tau * tau
            let r = fs * (0.03 + 0.03 * h2) * (1 - 0.6 * tau / life)
            path.addEllipse(in: CGRect(x: x - r, y: y - r * 1.2, width: r * 2, height: r * 2.4))
        }
    }

    // Glossy gel letters at rest.
    @MainActor
    private static func drawHeld(_ ctx: inout GraphicsContext, _ p: Prepared, _ w: GelWord, _ t: Double) {
        let pal = p.pal, fs = p.fontSize
        let rm = p.reduceMotion
        let act = activity(w, t)
        let ax = w.ox + w.width / 2, ay = w.oy + p.baseline
        var sx = 1.0, sy = 1.0
        if !rm {
            let wob = 0.007 * sin(t * 2.2 + w.phase)
            sx += wob; sy -= wob
            let age = t - w.start
            if age > 0 && age < 1.0 {
                let j = sin(age * 2 * .pi * 4.2) * exp(-age / 0.15) * 0.11
                sy *= 1 + j
                sx *= 1 - j * 0.55
            }
        }
        let swell = 1 + 0.05 * act
        sx *= swell; sy *= swell

        // Glow behind the word being sung.
        if act > 0.01 {
            var g = ctx
            let rx = w.width / 2 + fs * 0.55
            g.translateBy(x: ax, y: w.oy)
            g.scaleBy(x: 1, y: fs * 0.85 / rx)
            g.fill(Path(ellipseIn: CGRect(x: -rx, y: -rx, width: rx * 2, height: rx * 2)),
                   with: .radialGradient(Gradient(colors: [pal.goo.alpha((pal.lightBackdrop ? 0.12 : 0.30) * act).color, pal.goo.alpha(0).color]),
                                         center: .zero, startRadius: 0, endRadius: rx))
        }

        var c = ctx
        c.translateBy(x: ax, y: ay)
        c.scaleBy(x: sx, y: sy)
        c.translateBy(x: w.ox - ax, y: w.oy - ay)

        // Resting drips (and the droplets they let go of).
        var drips = Path()
        var drops = Path()
        let grow = smoothstep(0, 1.0, t - (w.land + p.formDur))
        if grow > 0 {
            for l in w.letters where l.hangs {
                guard let d = l.drip else { continue }
                let lmin = fs * 0.06, lmax = fs * 0.30
                var len: Double, bulb = fs * 0.050
                if rm {
                    len = lmin + 0.4 * (lmax - lmin)
                } else {
                    let cyc = fract(t / l.dripPeriod + l.dripPhase)
                    if cyc < 0.86 {
                        len = lmin + (lmax - lmin) * pow(cyc / 0.86, 1.7)
                        bulb *= 0.8 + 0.35 * cyc
                    } else {
                        let k = smoothstep(0.86, 0.95, cyc)
                        len = lmax * 0.55 + (lmin - lmax * 0.55) * k
                        bulb *= 0.55 + 0.45 * k
                        let tau = (cyc - 0.86) * l.dripPeriod
                        let dy = lmax + 0.5 * 4200 * p.unit * tau * tau
                        let r = fs * 0.048
                        drops.addEllipse(in: CGRect(x: d.x - r, y: d.y + dy - r * 1.2, width: r * 2, height: r * 2.4))
                    }
                }
                len *= grow; bulb *= (0.4 + 0.6 * grow)
                drips.addPath(dripShape(x: d.x, y: d.y, neck: fs * 0.085, length: len, bulb: bulb))
            }
        }

        let col: GraphicsContext.Shading
        let prog = clamp01((t - w.start) / max(w.end - w.start, 0.1))
        let lit = pal.lit.mix(pal.hot, act)
        if prog <= 0 {
            col = .color(pal.unlit.color)
        } else if prog >= 1 {
            col = .color(lit.color)
        } else {
            let f = min(0.2, 10 / max(w.width, 1))
            col = .linearGradient(Gradient(stops: [.init(color: lit.color, location: 0),
                                                   .init(color: lit.color, location: max(0, prog - f)),
                                                   .init(color: pal.unlit.color, location: min(1, prog + f)),
                                                   .init(color: pal.unlit.color, location: 1)]),
                                  startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: w.width, y: 0))
        }
        let solid = prog >= 1 ? lit : (prog <= 0 ? pal.unlit : pal.unlit.mix(lit, prog))

        let off = CGSize(width: fs * 0.02, height: fs * 0.065)
        c.fill(w.glyphs.offsetBy(dx: off.width, dy: off.height), with: .color(pal.shadow.color))
        if !drips.isEmpty { c.fill(drips.offsetBy(dx: off.width, dy: off.height), with: .color(pal.shadow.color)) }
        c.fill(w.rim, with: .color(pal.rim.color))
        if !drips.isEmpty {
            c.stroke(drips, with: .color(pal.rim.color), style: StrokeStyle(lineWidth: p.rimW * 2, lineJoin: .round))
        }
        c.fill(w.glyphs, with: col)
        if !drips.isEmpty { c.fill(drips, with: .color(solid.color)) }
        if !drops.isEmpty { c.fill(drops, with: .color(solid.color)) }
        c.fill(w.shade, with: .color(pal.shade.alpha(0.55).color))
        c.fill(w.spec, with: .color(pal.spec.alpha(0.55 + 0.15 * act).color))
        c.fill(w.glints, with: .color(pal.spec.alpha(0.90).color))
    }

    // The line melts and pours down into the vat.
    @MainActor
    private static func drawMelting(_ ctx: inout GraphicsContext, _ p: Prepared, _ line: GelLine, _ w: GelWord, _ t: Double) {
        let pal = p.pal, fs = p.fontSize
        let rm = p.reduceMotion
        let D = line.meltDur
        let mt = t - line.meltStart
        let mw = clamp01(mt / D)
        let span = D * 0.80
        let sw = fs * (0.10 * smoothstep(0.20, 0.60, mw) + 0.16 * smoothstep(0.50, 0.90, mw))
        let bandA = 1 - smoothstep(0.15, 0.55, mw)
        let fade = rm ? 1 - smoothstep(0.35, 1.0, mw) : 1 - smoothstep(0.9, 1.0, mw)
        guard fade > 0.003 else { return }
        var body = Path(), spec = Path(), shade = Path(), glints = Path(), drops = Path()
        let gr = fs * 0.034
        let g = 5200 * p.unit
        for l in w.letters {
            let mi = clamp01((mt - l.meltDelay * D) / span)
            let sag = smoothstep(0, 0.45, mi)
            let fk = pow(clamp01((mi - 0.22) / 0.78), 2)
            let lx = w.ox + l.box.midX, ly = w.oy + l.box.minY
            let dist = (p.vatY + fs * 0.7 - ly) * (rm ? 0.18 : 1)
            let sy = 1 + 0.42 * sag + (rm ? 0.2 : 1.15) * fk
            let sx = 1 + 0.07 * sag - 0.30 * fk
            let T = CGAffineTransform(a: sx, b: 0, c: 0, d: sy, tx: lx + sx * (w.ox - lx), ty: ly + dist * fk + sy * (w.oy - ly))
            body.addPath(l.path, transform: T)
            if bandA > 0.01 {
                spec.addPath(l.spec, transform: T)
                shade.addPath(l.shade, transform: T)
            }
            if let gl = l.glint {
                let c = gl.applying(T)
                let r = gr + sw * 0.08
                glints.addEllipse(in: CGRect(x: c.x - r * 1.25, y: c.y - r * 0.85, width: r * 2.5, height: r * 1.7))
            }
            if let d = l.drip {
                // Drips stretch out of the sagging letter, then let go and fall ahead of it.
                let detach = 0.5
                let len = fs * (0.06 + 0.55 * min(sag, smoothstep(0, detach, mi)) * (mi < detach ? 1 : 0.45))
                body.addPath(dripShape(x: d.x, y: d.y, neck: fs * 0.09, length: len, bulb: fs * 0.055), transform: T)
                if mi > detach && !rm && l.dripPhase.truncatingRemainder(dividingBy: 1) < 0.5 {
                    let tau = (mi - detach) * span
                    let tip = CGPoint(x: d.x, y: d.y + fs * 0.61).applying(T)
                    let y = tip.y + 0.5 * g * tau * tau
                    let r = fs * 0.062
                    drops.addPath(teardrop(CGPoint(x: tip.x, y: y), rx: r, ry: r * 1.1, tail: r * 1.3))
                }
            }
        }
        var c = ctx
        c.opacity = fade
        let col = bodyColor(p, w, line.meltStart)
        var s = StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round)
        let sh = body.offsetBy(dx: fs * 0.02, dy: fs * 0.065)
        c.fill(sh, with: .color(pal.shadow.color))
        if sw > 0.5 { s.lineWidth = sw; c.stroke(sh, with: .color(pal.shadow.color), style: s) }
        s.lineWidth = sw + p.rimW * 2
        c.stroke(body, with: .color(pal.rim.color), style: s)
        if !drops.isEmpty { c.stroke(drops, with: .color(pal.rim.color), style: StrokeStyle(lineWidth: p.rimW * 2)) }
        c.fill(body, with: .color(col.color))
        if sw > 0.5 { s.lineWidth = sw; c.stroke(body, with: .color(col.color), style: s) }
        if !drops.isEmpty { c.fill(drops, with: .color(col.color)) }
        if sw > 1 && !p.lowPower {
            let core = body.offsetBy(dx: -sw * 0.10, dy: -sw * 0.16)
            s.lineWidth = sw * 0.42
            let coreCol = col.mix(pal.light, 0.28 * smoothstep(0.2, 0.6, mw)).color
            c.fill(core, with: .color(coreCol))
            c.stroke(core, with: .color(coreCol), style: s)
        }
        if bandA > 0.01 {
            c.fill(shade, with: .color(pal.shade.alpha(0.55 * bandA).color))
            c.fill(spec, with: .color(pal.spec.alpha(0.55 * bandA).color))
        }
        c.fill(glints, with: .color(pal.spec.alpha(0.85 * (1 - smoothstep(0.6, 1.0, mw))).color))
    }

    // MARK: - Ceiling and vat

    private static func ceilingEdge(_ p: Prepared, _ x: Double, _ t: Double) -> Double {
        let tw = p.reduceMotion ? 0 : t
        let u = x / max(p.W, 1)
        // Slow swell plus sagging lobes, like a thick layer of goo on the ceiling.
        let lobe = sin(u * 43.0 + 0.6 * sin(u * 7.0 + tw * 0.21))
        let sag = lobe > 0 ? lobe * lobe : 0
        return p.ceilY + p.ceilAmp * (0.45 * sin(u * 9.4 + tw * 0.45 + 1.3) + 0.25 * sin(u * 21.0 - tw * 0.32) + 0.9 * sag - 0.3)
    }

    @MainActor
    private static func drawCeiling(_ ctx: inout GraphicsContext, _ p: Prepared, _ t: Double) {
        let pal = p.pal, W = p.W, u = p.unit
        let n = 72
        var pts: [CGPoint] = []
        pts.reserveCapacity(n + 1)
        for i in 0...n {
            let x = W * Double(i) / Double(n)
            pts.append(CGPoint(x: x, y: ceilingEdge(p, x, t)))
        }
        var edge = Path()
        smoothCurve(&edge, pts, start: true)
        var band = Path()
        band.move(to: CGPoint(x: -2, y: -2))
        band.addLine(to: CGPoint(x: -2, y: pts[0].y))
        smoothCurve(&band, pts, start: false)
        band.addLine(to: CGPoint(x: W + 2, y: pts[n].y))
        band.addLine(to: CGPoint(x: W + 2, y: -2))
        band.closeSubpath()
        var glints = Path()
        var streaks = Path()
        for d in p.drips {
            let x = d.x * W
            let e = ceilingEdge(p, x, t)
            var len: Double, bulb = d.neck * 0.36
            if p.reduceMotion {
                len = d.length * 0.6
            } else {
                let cyc = fract(t / d.period + d.phase)
                if cyc < 0.88 {
                    len = d.length * (0.25 + 0.75 * pow(cyc / 0.88, 1.6))
                    bulb *= 0.8 + 0.3 * cyc
                } else {
                    let k = smoothstep(0.88, 0.97, cyc)
                    len = d.length * (0.55 - 0.30 * k)
                    bulb *= 0.6 + 0.2 * k
                }
            }
            band.addPath(dripShape(x: x, y: e - 6 * max(u, 0.5), neck: d.neck, length: len + 6 * max(u, 0.5), bulb: bulb))
            glints.addEllipse(in: CGRect(x: x - bulb * 0.62, y: e + len - bulb * 0.62, width: bulb * 0.56, height: bulb * 0.42))
            streaks.move(to: CGPoint(x: x - d.neck * 0.20, y: e + 2))
            streaks.addQuadCurve(to: CGPoint(x: x - bulb * 0.55, y: e + len - bulb * 0.2),
                                 control: CGPoint(x: x - d.neck * 0.12, y: e + len * 0.6))
        }
        let bottom = p.ceilY + p.ceilAmp * 2
        ctx.fill(band, with: .linearGradient(Gradient(colors: [pal.ceilTop.color, pal.ceil.color]),
                                             startPoint: CGPoint(x: 0, y: p.top), endPoint: CGPoint(x: 0, y: bottom)))
        ctx.stroke(edge.offsetBy(dx: 0, dy: -2.2 * max(u, 0.5)), with: .color(pal.ceilEdge.alpha(0.75).color),
                   style: StrokeStyle(lineWidth: max(1, 2.2 * u), lineCap: .round))
        ctx.stroke(streaks, with: .color(pal.ceilEdge.alpha(0.45).color),
                   style: StrokeStyle(lineWidth: max(1, 2.0 * u), lineCap: .round))
        ctx.fill(glints, with: .color(pal.spec.alpha(0.6).color))
    }

    @MainActor
    private static func drawCeilingDroplets(_ ctx: inout GraphicsContext, _ p: Prepared, _ t: Double) {
        guard !p.reduceMotion else { return }
        var drops = Path()
        let g = 3000 * p.unit
        for d in p.drips {
            let cyc = fract(t / d.period + d.phase)
            guard cyc >= 0.88 else { continue }
            let tau = (cyc - 0.88) * d.period
            let x = d.x * p.W
            let y = ceilingEdge(p, x, t) + d.length + 0.5 * g * tau * tau
            guard y < p.vatY + 20 else { continue }
            let r = d.neck * 0.24
            drops.addEllipse(in: CGRect(x: x - r, y: y - r * 1.3, width: r * 2, height: r * 2.6))
        }
        if !drops.isEmpty { ctx.fill(drops, with: .color(p.pal.ceilEdge.alpha(0.8).color)) }
    }

    @MainActor
    private static func drawVat(_ ctx: inout GraphicsContext, _ p: Prepared, _ t: Double) {
        let pal = p.pal, W = p.W, H = p.H, u = p.unit, fs = p.fontSize
        let tw = p.reduceMotion ? 0 : t
        // Lines that are melting (or just melted) make the vat reach up and ripple.
        var bumps: [(cx: Double, sigma: Double, amp: Double)] = []
        let i = visibleIndex(p, t)
        if i >= 0 {
            for j in max(0, i - 4)...i {
                let l = p.lines[j]
                let mt = t - l.meltStart
                guard mt > 0, mt < l.meltDur + 1.6 else { continue }
                let mw = mt / l.meltDur
                var a = fs * 0.42 * smoothstep(0.25, 0.85, mw)
                if mw > 0.85 {
                    let tau = mt - l.meltDur * 0.85
                    a = fs * 0.42 * exp(-tau / 0.30) * cos(tau * 2 * .pi * 1.7)
                }
                if p.reduceMotion { a *= 0.3 }
                bumps.append((l.cx, l.halfWidth * 0.75 + fs, a))
            }
        }
        let n = 30
        var pts: [CGPoint] = []
        pts.reserveCapacity(n + 1)
        for k in 0...n {
            let x = W * Double(k) / Double(n)
            let xu = x / max(W, 1)
            var y = p.vatY + p.vatAmp * (0.55 * sin(xu * 7.1 - tw * 0.6) + 0.45 * sin(xu * 15.3 + tw * 0.85 + 2))
            for b in bumps {
                let d = (x - b.cx) / b.sigma
                y -= b.amp * exp(-d * d)
            }
            pts.append(CGPoint(x: x, y: y))
        }
        var surface = Path()
        smoothCurve(&surface, pts, start: true)
        var vat = Path()
        vat.move(to: CGPoint(x: -2, y: H + 2))
        vat.addLine(to: CGPoint(x: -2, y: pts[0].y))
        smoothCurve(&vat, pts, start: false)
        vat.addLine(to: CGPoint(x: W + 2, y: pts[n].y))
        vat.addLine(to: CGPoint(x: W + 2, y: H + 2))
        vat.closeSubpath()
        ctx.fill(vat, with: .linearGradient(Gradient(colors: [pal.vat.color, pal.vatBottom.color]),
                                            startPoint: CGPoint(x: 0, y: p.vatY - p.vatAmp), endPoint: CGPoint(x: 0, y: H)))
        ctx.stroke(surface.offsetBy(dx: 0, dy: 1.6 * max(u, 0.5)), with: .color(pal.vatEdge.alpha(0.70).color),
                   style: StrokeStyle(lineWidth: max(1, 2.0 * u), lineCap: .round))
        ctx.stroke(surface.offsetBy(dx: 0, dy: 9 * max(u, 0.5)), with: .color(pal.vatEdge.alpha(0.10).color),
                   style: StrokeStyle(lineWidth: max(2, 7 * u), lineCap: .round))
        // Bubbles rising through the vat and popping at the surface.
        guard !p.reduceMotion else { return }
        var rings = Path()
        let depth = max(H - p.vatY, 10)
        for b in p.bubbles {
            let cyc = fract(t / b.period + b.phase)
            let x = b.x * W
            let surf = p.vatY + p.vatAmp * 0.5
            if cyc < 0.8 {
                let y = surf + depth * 0.85 * (1 - cyc / 0.8) + b.r
                let r = b.r * (0.6 + 0.4 * cyc / 0.8)
                rings.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            } else {
                let k = (cyc - 0.8) / 0.2
                let r = b.r * (1 + 0.5 * k)
                if k < 0.7 { rings.addEllipse(in: CGRect(x: x - r, y: surf - r * 0.9, width: r * 2, height: r * 1.6)) }
            }
        }
        ctx.stroke(rings, with: .color(pal.vatEdge.alpha(0.45).color), lineWidth: max(0.8, 1.3 * u))
    }

    private static func visibleIndex(_ p: Prepared, _ t: Double) -> Int {
        var lo = 0, hi = p.starts.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if p.starts[mid] <= t { lo = mid + 1 } else { hi = mid }
        }
        return lo - 1
    }

    // MARK: - Shapes

    /// A smooth curve through the points (quadratic segments between midpoints).
    private static func smoothCurve(_ path: inout Path, _ pts: [CGPoint], start: Bool) {
        guard pts.count > 1 else { return }
        if start { path.move(to: pts[0]) } else { path.addLine(to: pts[0]) }
        for i in 1..<(pts.count - 1) {
            let mid = CGPoint(x: (pts[i].x + pts[i + 1].x) / 2, y: (pts[i].y + pts[i + 1].y) / 2)
            path.addQuadCurve(to: mid, control: pts[i])
        }
        path.addLine(to: pts[pts.count - 1])
    }

    /// A drip hanging from (x, y): a neck narrowing to a round bulb whose centre is `length` below.
    static func dripShape(x: Double, y: Double, neck: Double, length: Double, bulb: Double) -> Path {
        var p = Path()
        let r = max(bulb, 0.2)
        let L = max(length, 0)
        let by = y + L
        let waist = min(neck * 0.5, r) * 0.62
        p.move(to: CGPoint(x: x - neck / 2, y: y))
        p.addCurve(to: CGPoint(x: x - r, y: by),
                   control1: CGPoint(x: x - waist, y: y + L * 0.45),
                   control2: CGPoint(x: x - r, y: by - r * 0.9))
        p.addCurve(to: CGPoint(x: x, y: by + r), control1: CGPoint(x: x - r, y: by + r * 0.55),
                   control2: CGPoint(x: x - r * 0.55, y: by + r))
        p.addCurve(to: CGPoint(x: x + r, y: by), control1: CGPoint(x: x + r * 0.55, y: by + r),
                   control2: CGPoint(x: x + r, y: by + r * 0.55))
        p.addCurve(to: CGPoint(x: x + neck / 2, y: y),
                   control1: CGPoint(x: x + r, y: by - r * 0.9),
                   control2: CGPoint(x: x + waist, y: y + L * 0.45))
        p.closeSubpath()
        return p
    }

    /// A falling drop: round bottom, a tail pointing up.
    static func teardrop(_ c: CGPoint, rx: Double, ry: Double, tail: Double) -> Path {
        var p = Path()
        let tip = CGPoint(x: c.x, y: c.y - ry - tail)
        p.move(to: tip)
        p.addCurve(to: CGPoint(x: c.x - rx, y: c.y), control1: CGPoint(x: c.x - rx * 0.22, y: c.y - ry - tail * 0.45),
                   control2: CGPoint(x: c.x - rx, y: c.y - ry * 0.75))
        p.addCurve(to: CGPoint(x: c.x, y: c.y + ry), control1: CGPoint(x: c.x - rx, y: c.y + ry * 0.55),
                   control2: CGPoint(x: c.x - rx * 0.55, y: c.y + ry))
        p.addCurve(to: CGPoint(x: c.x + rx, y: c.y), control1: CGPoint(x: c.x + rx * 0.55, y: c.y + ry),
                   control2: CGPoint(x: c.x + rx, y: c.y + ry * 0.55))
        p.addCurve(to: tip, control1: CGPoint(x: c.x + rx, y: c.y - ry * 0.75),
                   control2: CGPoint(x: c.x + rx * 0.22, y: c.y - ry - tail * 0.45))
        p.closeSubpath()
        return p
    }

    /// A strand of goo between two points, `w0`/`w1` thick at its ends and pinched to `pinch` of
    /// that in the middle (0: about to snap).
    static func strand(x0: Double, y0: Double, x1: Double, y1: Double, w0: Double, w1: Double, pinch: Double,
                       horizontal: Bool = false) -> Path {
        var p = Path()
        let mx = (x0 + x1) / 2, my = (y0 + y1) / 2
        let hm = (w0 + w1) / 4 * max(0.0, pinch)       // half-width at the middle
        let k = (w0 + w1) / 4 - 2 * hm
        if horizontal {
            p.move(to: CGPoint(x: x0, y: y0 - w0 / 2))
            p.addQuadCurve(to: CGPoint(x: x1, y: y1 - w1 / 2), control: CGPoint(x: mx, y: my + k))
            p.addLine(to: CGPoint(x: x1, y: y1 + w1 / 2))
            p.addQuadCurve(to: CGPoint(x: x0, y: y0 + w0 / 2), control: CGPoint(x: mx, y: my - k))
        } else {
            p.move(to: CGPoint(x: x0 - w0 / 2, y: y0))
            p.addQuadCurve(to: CGPoint(x: x1 - w1 / 2, y: y1), control: CGPoint(x: mx + k, y: my))
            p.addLine(to: CGPoint(x: x1 + w1 / 2, y: y1))
            p.addQuadCurve(to: CGPoint(x: x0 + w0 / 2, y: y0), control: CGPoint(x: mx - k, y: my))
        }
        p.closeSubpath()
        return p
    }
}

@inline(__always) private func fract(_ x: Double) -> Double { x - floor(x) }

private extension RGBA {
    var opaque: RGBA { RGBA(r, g, b, 1) }
}
