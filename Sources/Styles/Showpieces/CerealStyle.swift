import SwiftUI
import AppKit
import CoreText

/// Individual toasted letters push up through the milk and float through the lyric. Before a
/// letter breaks through, the surface bulges over it and it shows as a shape under the milk; then
/// it surges up out of a clinging collar of milk, the film on its top drains off in rivulets that
/// drip from its edge into little rings, and it settles wet and glossy with a milk line along its
/// lower edge. Each breach rings out across the milk, and the floating pieces ride the ripples.
/// On release each letter is pulled under: the surface dimples round it, milk closes over it from
/// the bottom up and throws up a small crown, and the rings close back. All timing follows the
/// song clock.
struct CerealStyle: LyricStyle {
    // MARK: - Model

    /// One baked cereal letter: a toasted sprite, a frosted sprite, the milk left along its lower
    /// edges and the shadow / milk collar it leaves on the surface. Rects, the outline and the feet
    /// (where milk drips off its near edge) are centred on the glyph's box centre.
    struct Sprite: @unchecked Sendable {
        let plain: CGImage?
        let frosted: CGImage?
        let residue: CGImage?
        let gloss: CGImage?
        let surface: CGImage?
        let rect: CGRect
        let surfaceRect: CGRect
        let path: Path
        let box: CGRect
        let feet: [Double]
    }

    /// A baked floating piece (loop, flake or puff), centred on 0.
    struct Art: @unchecked Sendable {
        let image: CGImage?
        let rect: CGRect
    }

    struct Glyph: Sendable {
        let sprite: Int
        let cx, cy: Double          // box centre relative to the lyric block centre
        let x0: Double              // left edge relative to the word's left edge (karaoke)
        let breach: Double          // the letter breaks the surface
        let lit: Double             // the karaoke edge reaches it (hop)
        var sink: Double = 0
        let phase: Double
        let word: Int
        let order: Int
        let width, height: Double
    }

    struct Word: Sendable {
        let start, end, width: Double
        let left, cy: Double
    }

    struct Line: Sendable {
        let words: [Word]
        let glyphs: [Glyph]
        let enter: Double
        let sinkDuration, clear, done: Double
    }

    struct Floater: Sendable {
        let art: Int
        let x, y, scale, size, wobble, phase: Double
    }

    struct Geometry: Sendable {
        let cx, cy: Double
        let rim, wall, belly, milk: CGRect
        let lip: Double
        let persp: Double
    }

    struct Palette: Sendable {
        let milk, milkLight, milkShade, milkDeep: RGBA
        let toastLight, toast, toastDeep, crust, ink: RGBA
        let glaze, sugar: RGBA
        let bowlLight, bowl, bowlDeep, wall, stripe: RGBA
        let clothBase, clothCheck: RGBA
        let ringGlazes: [RGBA]

        init(_ env: StyleEnvironment) {
            let h = env.colors.highlight.alpha(1)
            let text = env.colors.text.alpha(1)
            let second = env.colors.secondary.alpha(1)
            let album = env.albumBackground
            let mx = max(h.r, h.g, h.b), mn = min(h.r, h.g, h.b)
            let sat = mx > 0 ? (mx - mn) / mx : 0
            // Frosting carries the highlight; a grey highlight gets a strawberry glaze instead.
            let candy = sat < 0.14 ? RGBA(1.0, 0.50, 0.66).mix(h, 0.22) : h.saturated(0.62, value: max(mx, 0.94))
            milk = RGBA(0.95, 0.94, 0.912).mix(text, 0.03)
            milkLight = RGBA(0.995, 0.99, 0.975)
            milkShade = RGBA(0.79, 0.82, 0.875)
            milkDeep = RGBA(0.48, 0.54, 0.67)
            // The toast takes a touch of the album's light; the milk stays milk.
            let tint = album.map { $0.light.alpha(1) } ?? RGBA(0.87, 0.55, 0.21)
            toastLight = RGBA(0.98, 0.76, 0.44).mix(tint, 0.10)
            toast = RGBA(0.87, 0.55, 0.21).mix(tint, 0.10)
            toastDeep = RGBA(0.66, 0.36, 0.10).mix(tint, 0.08)
            crust = RGBA(0.44, 0.21, 0.06)
            ink = RGBA(0.27, 0.12, 0.03)
            glaze = candy
            sugar = RGBA(1, 1, 1).mix(text, 0.12)
            let bowlBase: RGBA
            if let light = album?.light {
                bowlBase = light.saturated(0.34, value: 0.86).mix(RGBA(0.42, 0.60, 0.92), 0.25)
            } else {
                bowlBase = RGBA(0.42, 0.60, 0.92)
            }
            bowl = bowlBase
            bowlLight = bowlBase.mix(RGBA(1, 1, 1), 0.45)
            bowlDeep = bowlBase.mix(RGBA(0.04, 0.05, 0.14), 0.48)
            wall = bowlBase.mix(RGBA(1, 1, 1), 0.70)
            stripe = candy.mix(RGBA(1, 1, 1), 0.08)
            let shadow = album?.shadow ?? RGBA(0.17, 0.07, 0.07)
            clothBase = shadow.mix(RGBA(0.13, 0.06, 0.06), 0.35).alpha(1)
            clothCheck = (album?.light ?? RGBA(0.98, 0.45, 0.40)).mix(candy, 0.18).alpha(1)
            let alt = second.saturated(0.45, value: 0.95)
            let altSat = max(second.r, second.g, second.b) - min(second.r, second.g, second.b)
            ringGlazes = [candy,
                          altSat > 0.12 ? alt : candy.hueShifted(0.10).saturated(0.55, value: 0.95),
                          candy.hueShifted(-0.13).saturated(0.55, value: 0.95)]
        }
    }

    struct Prepared: Sendable {
        let lines: [Line]
        let enters: [Double]
        let sprites: [Sprite]
        let arts: [Art]
        let floaters: [Floater]
        let plate: CGImage?
        let plateRect: CGRect
        let palette: Palette
        let geo: Geometry
        let W, H: Double
        let fontSize, unit: Double
        let firstEvent, lastEvent: Double
    }

    static let lead = 0.62          // a word starts to breach this long before it is sung
    static let sinkTime = 0.48

    // MARK: - Prepare

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let layout = EffectBuilder.build(.aurora, tl, env: env,
                                         options: .init(baseSize: 82, wrap: 0.74, lineSpacing: 1.22),
                                         spans: { _ in [] })
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let top = Double(env.topInset)
        let availH = max(H - top, 1)
        let fs = layout.fontSize, u = layout.unit
        let pal = Palette(env)
        let full = env.surface == .fullScreen

        // Bowl, seen from above at a slight angle: the far inner wall shows above the milk.
        let cx = W / 2, cy = top + availH * 0.5
        let rimRy = availH * (full ? 0.545 : 0.565)
        let rim = CGRect(x: cx - W * 0.497, y: cy - rimRy, width: W * 0.994, height: rimRy * 2)
        let lip = max(4, 22 * u)
        let wall = rim.insetBy(dx: lip, dy: lip)
        let milkRx = wall.width / 2 - 9 * u
        let milkRy = wall.height / 2 - availH * 0.045
        let milkCy = cy + availH * 0.030
        let milk = CGRect(x: cx - milkRx, y: milkCy - milkRy, width: milkRx * 2, height: milkRy * 2)
        let belly = rim.insetBy(dx: W * 0.010, dy: 0).offsetBy(dx: 0, dy: availH * 0.075)
        let geo = Geometry(cx: cx, cy: cy, rim: rim, wall: wall, belly: belly, milk: milk, lip: lip,
                           persp: min(max(milkRy / milkRx, 0.42), 0.78))

        let ns = env.font.nsFont(size: fs)
        let baseline = (layout.ascent - layout.descent) / 2
        let bakeScale = min(2.0, 460.0 / max(fs * 1.5, 1))
        var sprites: [Sprite] = []
        var spriteKey: [String: Int] = [:]
        func sprite(_ gid: CGGlyph, _ font: CTFont, _ char: String) -> Int? {
            let key = "\(CTFontCopyPostScriptName(font))#\(gid)"
            if let i = spriteKey[key] { return i >= 0 ? i : nil }
            var flip = CGAffineTransform(scaleX: 1, y: -1)
            // Normalized, so overlapping contours cannot punch holes into the inner shadows.
            guard let raw = CTFontCreatePathForGlyph(font, gid, nil), let g = raw.copy(using: &flip)?.normalized() else {
                spriteKey[key] = -1
                return nil
            }
            let box = g.boundingBoxOfPath
            guard !box.isNull, box.width > 0.5, box.height > 0.5 else {
                spriteKey[key] = -1
                return nil
            }
            sprites.append(Self.bakeLetter(g, box: box, fs: fs, scale: bakeScale, pal: pal,
                                           seed: env.seed &+ UInt64(gid), char: char))
            spriteKey[key] = sprites.count - 1
            return sprites.count - 1
        }

        var lines: [Line] = []
        for (li, line) in layout.lines.enumerated() {
            var words: [Word] = []
            var glyphs: [Glyph] = []
            for w in line.words {
                let rowY = layout.rowY(line, w.row, cy: 0)
                let ct = CTLineCreateWithAttributedString(NSAttributedString(string: w.text, attributes: [.font: ns]))
                var local: [(sprite: Int, x: Double, y: Double, x0: Double)] = []
                for run in (CTLineGetGlyphRuns(ct) as? [CTRun]) ?? [] {
                    let n = CTRunGetGlyphCount(run)
                    guard n > 0 else { continue }
                    var gids = [CGGlyph](repeating: 0, count: n)
                    var pos = [CGPoint](repeating: .zero, count: n)
                    CTRunGetGlyphs(run, CFRange(location: 0, length: n), &gids)
                    CTRunGetPositions(run, CFRange(location: 0, length: n), &pos)
                    var idx = [CFIndex](repeating: 0, count: n)
                    CTRunGetStringIndices(run, CFRange(location: 0, length: n), &idx)
                    let utf16 = w.text as NSString
                    let runFont = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
                    for i in 0..<n {
                        let ch = idx[i] < utf16.length ? utf16.substring(with: NSRange(location: idx[i], length: 1)) : ""
                        guard let si = sprite(gids[i], runFont, ch) else { continue }
                        let b = sprites[si].box
                        local.append((si, Double(pos[i].x + b.midX), baseline + Double(b.midY), Double(pos[i].x + b.minX)))
                    }
                }
                let n = local.count
                let stagger = n > 1 ? min(0.05, 0.34 / Double(n - 1)) : 0
                let dur = max(w.end - w.start, 0.1)
                let feather = 0.1 * fs
                for (k, item) in local.enumerated() {
                    let edge = (item.x0 + feather) / (w.width + 2 * feather)
                    var rng = SeededRandom(env.seed, UInt64(li &* 977 &+ glyphs.count &* 31 &+ 7))
                    let b = sprites[item.sprite].box
                    glyphs.append(Glyph(sprite: item.sprite, cx: w.x + item.x, cy: rowY + item.y, x0: item.x0,
                                        breach: max(lines.last?.clear ?? -1, w.start - Self.lead + Double(k) * stagger),
                                        lit: w.start + edge * dur,
                                        phase: rng.range(0, 6.283), word: words.count, order: k,
                                        width: Double(b.width), height: Double(b.height)))
                }
                words.append(Word(start: w.start, end: w.end, width: w.width, left: w.x, cy: rowY))
            }
            guard !glyphs.isEmpty else { continue }

            let first = glyphs.map(\.breach).min() ?? line.start
            let next = li + 1 < layout.lines.count ? layout.lines[li+1].start : tl.duration
            let last = line.words.last?.start ?? line.start
            // Divide a fast handoff between reading, submersion and the next rise.
            // No solid letters from adjacent lines share the same spot.
            let room = max(0.025, next - last)
            let duration = min(Self.sinkTime, room * 0.34)
            let spread = min(0.18, room * 0.10)
            let clear = min(next - min(0.42, room * 0.24), line.lastWordEnd + 1.25)
            let sink = clear - duration - spread
            for i in glyphs.indices {
                let fraction = Double(i) / Double(max(1, glyphs.count - 1))
                glyphs[i].sink = sink + spread * fraction
            }
            lines.append(Line(words: words, glyphs: glyphs, enter: first - 0.12,
                              sinkDuration: duration, clear: clear, done: clear + 0.48))
        }

        // Floating loops, flakes and puffs: clumped here and there (and against the bowl wall, where
        // cereal collects), always clear of the lyric block.
        let artScale = 2.0
        var arts: [Art] = []
        let ringR = 34 * u, flakeR = 30 * u, puffR = 18 * u
        arts.append(Self.bakeRing(R: ringR, glaze: nil, pal: pal, s: artScale, seed: env.seed &+ 1))
        for (i, c) in pal.ringGlazes.enumerated() {
            arts.append(Self.bakeRing(R: ringR, glaze: c, pal: pal, s: artScale, seed: env.seed &+ UInt64(2 + i)))
        }
        for i in 0..<3 {
            arts.append(Self.bakeFlake(R: flakeR, pal: pal, s: artScale, seed: env.seed &+ UInt64(10 + i)))
        }
        arts.append(Self.bakePuff(R: puffR, pal: pal, s: artScale, seed: env.seed &+ 20))
        let sizes: [Double] = [ringR, ringR, ringR, ringR, flakeR, flakeR, flakeR, puffR]
        let kinds = [0, 4, 1, 7, 5, 0, 2, 6, 7, 3, 4, 0, 7, 1, 5, 2, 6, 7, 0, 3, 4, 7]
        let count = env.lowPower ? 12 : (env.surface == .preview ? 12 : (full ? 30 : 22))
        let maxRows = Double(layout.lines.map(\.rows).max() ?? 1)
        let boxW = (0.74 * W / 2 + 0.5 * fs) / (milk.width / 2)
        let boxH = (maxRows * layout.lineHeight / 2 + 0.55 * fs) / (milk.height / 2)
        var frng = SeededRandom(env.seed, 0xF10A7)
        var floaters: [Floater] = []
        var attempts = 0
        while floaters.count < count, attempts < 4000 {
            attempts += 1
            let art = kinds[floaters.count % kinds.count]
            let scale = frng.range(0.82, 1.18)
            let size = sizes[art] * scale
            var pt: CGPoint
            let seeds = max(4, count / 3)
            if floaters.count < seeds, attempts < 80 * (floaters.count + 1) {
                // Seed a clump in each sector of the bowl so the pieces spread all the way round.
                let a = (Double(floaters.count) + frng.range(-0.3, 0.3)) / Double(seeds) * 2 * .pi + 0.4
                let r = frng.range(0.55, 0.9) + Double(attempts % 50) * 0.01
                pt = CGPoint(x: milk.midX + cos(a) * r * milk.width / 2, y: milk.midY + sin(a) * r * milk.height / 2)
            } else if frng.unit() > 0.15 {
                let near = floaters[Int(frng.unit() * Double(floaters.count)) % floaters.count]
                let a = frng.range(0, 2 * .pi), d = (near.size + size) * frng.range(0.95, 1.3)
                pt = CGPoint(x: near.x + cos(a) * d, y: near.y + sin(a) * d * 0.8)
            } else {
                let a = frng.range(0, 2 * .pi), r = sqrt(frng.range(0.2, 1))
                pt = CGPoint(x: milk.midX + cos(a) * r * milk.width / 2, y: milk.midY + sin(a) * r * milk.height / 2)
            }
            let nx = (pt.x - milk.midX) / (milk.width / 2), ny = (pt.y - milk.midY) / (milk.height / 2)
            let rho = sqrt(pow(cos(atan2(ny, nx)) * milk.width / 2, 2) + pow(sin(atan2(ny, nx)) * milk.height / 2, 2))
            guard sqrt(nx * nx + ny * ny) < 1 - (size + 8 * u) / max(rho, 1) else { continue }
            guard abs(nx) > boxW || abs(ny + (milkCy - cy) / (milk.height / 2)) > boxH else { continue }
            guard pt.y > top + size, pt.y < H - size * 0.5 else { continue }
            guard !floaters.contains(where: { hypot($0.x - pt.x, ($0.y - pt.y) / 0.85) < ($0.size + size) * 0.92 }) else { continue }
            floaters.append(Floater(art: art, x: pt.x, y: pt.y, scale: scale, size: size,
                                    wobble: frng.range(0.6, 1.2), phase: frng.range(0, 6.283)))
        }

        let plateScale = min(2.0, 3400.0 / max(W, H, 1))
        let plateRect = Self.pixelRect(CGRect(x: 0, y: 0, width: W, height: H), scale: plateScale)
        let plate = Self.bakePlate(plateRect, scale: plateScale, geo: geo, pal: pal, u: u, seed: env.seed)

        let enters = lines.map(\.enter)
        return Prepared(lines: lines, enters: enters, sprites: sprites, arts: arts, floaters: floaters,
                        plate: plate, plateRect: plateRect, palette: pal, geo: geo,
                        W: W, H: H, fontSize: fs, unit: u,
                        firstEvent: enters.first ?? 0, lastEvent: lines.map(\.done).max() ?? 0)
    }

    // MARK: - View

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas { ctx, _ in
            Self.draw(&ctx, p, t: t, env: env)
        }
        .frame(width: env.canvas.width, height: env.canvas.height)
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        guard !p.lines.isEmpty else { return .idle(until: nil) }
        if t < p.firstEvent - 0.5 { return .idle(until: p.firstEvent - 0.5) }
        if t > p.lastEvent + 0.5 { return .idle(until: nil) }
        if env.reduceMotion { return .animating(fps: 30) }
        return .animating(fps: env.lowPower ? 60 : 120)
    }

    struct Ring { var c: CGPoint; var r: Double; var a: Double }

    struct Pose {
        var x, y, rot, scale, alpha, frost, lift: Double
        /// Where the letter meets the surface, and its shadow's opacity there.
        var sx, sy, salpha: Double
        /// Milk over the letter before its top breaks through (1 ... 0).
        var veil: Double
        /// Seconds since its top broke through the surface (< 0 before).
        var out: Double
        /// Wet gloss, the collar of milk dragged up with it, the milk line left on it and how far
        /// it has been pulled under (0 ... 1).
        var wet, skirt, residue, sink: Double
    }

    struct ImageCache {
        var items: [GraphicsContext.ResolvedImage?]
        init(count: Int) { items = Array(repeating: nil, count: count) }
        mutating func get(_ i: Int, _ image: CGImage?, in ctx: GraphicsContext) -> GraphicsContext.ResolvedImage? {
            if let r = items[i] { return r }
            guard let image else { return nil }
            let r = ctx.resolve(Image(decorative: image, scale: 1))
            items[i] = r
            return r
        }
    }

    /// Milk drips off a letter's near edge this long after a rivulet reaches it.
    static let dropTime = 0.18
    /// The film on a letter's top drains off over this long after it breaks through.
    static let drainTime = 0.7

    /// A letter's top breaks through the surface this long after it starts to rise.
    static func breakthrough(_ g: Glyph, _ L: Line) -> Double {
        0.45 * min(0.34, max(0.012, L.words[g.word].start - g.breach))
    }

    /// A rivulet of milk running down a letter to one of its feet: its column (relative to the box
    /// centre), when it starts after the breakthrough and how long it takes to reach the edge.
    static func rivulet(_ g: Glyph, _ sp: Sprite, _ k: Int, salt: Int) -> (x: Double, start: Double, dur: Double) {
        let (h1, h2, h3) = hash3(salt, g.word &* 64 &+ g.order, k, 0x5791C)
        let foot = sp.feet[(k + Int(h1 * 7)) % sp.feet.count]
        return (foot + (h2 - 0.5) * 0.05 * Double(sp.box.width), 0.06 + 0.26 * h2 + 0.22 * Double(k), 0.42 + 0.34 * h3)
    }

    @MainActor
    private static func draw(_ ctx: inout GraphicsContext, _ p: Prepared, t: Double, env: StyleEnvironment) {
        let rm = env.reduceMotion
        if let plate = p.plate {
            ctx.draw(Image(decorative: plate, scale: 1), in: p.plateRect)
        }
        drawSheen(&ctx, p, t: t, rm: rm)

        var onStage: [Int] = []
        let current = lastIndex(p.enters, atOrBefore: t)
        if current >= 0 {
            for j in max(0, current - 2)...current where t < p.lines[j].done { onStage.append(j) }
        }

        var rings: [Ring] = []
        if !rm {
            ambientRings(p, t: t, into: &rings)
            for j in onStage { lineRings(p.lines[j], p: p, t: t, lowPower: env.lowPower, into: &rings) }
            drawRings(&ctx, rings, p: p)
        }
        drawFloaters(&ctx, p, t: t, rm: rm, rings: rings)

        var images = ImageCache(count: p.sprites.count * 5)
        for j in onStage { drawLine(&ctx, p.lines[j], p: p, t: t, env: env, images: &images) }
    }

    private static func lastIndex(_ starts: [Double], atOrBefore t: Double) -> Int {
        var lo = 0, hi = starts.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if starts[mid] <= t { lo = mid + 1 } else { hi = mid }
        }
        return lo - 1
    }

    // MARK: - Milk surface

    @MainActor
    private static func drawSheen(_ ctx: inout GraphicsContext, _ p: Prepared, t: Double, rm: Bool) {
        let m = p.geo.milk, u = p.unit
        let dx = rm ? 0 : sin(t * 0.11) * 22 * u
        let dy = rm ? 0 : cos(t * 0.083) * 9 * u
        let c = CGPoint(x: m.minX + m.width * 0.31 + dx, y: m.minY + m.height * 0.27 + dy)
        let rx = m.width * 0.21
        var g = ctx
        g.translateBy(x: c.x, y: c.y)
        g.rotate(by: .radians(-0.18))
        g.scaleBy(x: 1, y: p.geo.persp * 0.75)
        g.fill(Path(ellipseIn: CGRect(x: -rx, y: -rx, width: 2 * rx, height: 2 * rx)),
               with: .radialGradient(Gradient(colors: [RGBA(1, 1, 1, 0.62).color, RGBA(1, 1, 1, 0.22).color,
                                                       RGBA(1, 1, 1, 0).color]),
                                     center: .zero, startRadius: 0, endRadius: rx))
    }

    private static func floaterCenter(_ f: Floater, _ p: Prepared, t: Double) -> CGPoint {
        let u = p.unit
        let dx = sin(t * 0.13 * f.wobble + f.phase) * 7 * u
        let dy = cos(t * 0.11 * f.wobble + f.phase * 1.3) * 4 * u + sin(t * 1.1 * f.wobble + f.phase) * 1.8 * u
        return CGPoint(x: f.x + dx, y: f.y + dy)
    }

    /// How high the passing ripples lift the surface at `c` (about -1 ... 1) and which way they tilt it.
    static func swell(_ c: CGPoint, _ rings: [Ring], p: Prepared) -> (lift: Double, tilt: Double) {
        var h = 0.0, tilt = 0.0
        let band = 0.1 * p.fontSize, persp = p.geo.persp
        for r in rings where r.a > 0.02 {
            let dx = Double(c.x - r.c.x), dy = Double(c.y - r.c.y) / persp
            let x = ((dx * dx + dy * dy).squareRoot() - r.r) / band
            guard abs(x) < 3 else { continue }
            let e = exp(-x * x) * r.a
            h += e * cos(1.7 * x)
            tilt += e * sin(1.7 * x) * (dx >= 0 ? 1 : -1)
        }
        return (h, tilt)
    }

    @MainActor
    private static func drawFloaters(_ ctx: inout GraphicsContext, _ p: Prepared, t: Double, rm: Bool, rings: [Ring]) {
        var resolved = [GraphicsContext.ResolvedImage?](repeating: nil, count: p.arts.count)
        for f in p.floaters {
            let art = p.arts[f.art]
            guard let cg = art.image else { continue }
            if resolved[f.art] == nil { resolved[f.art] = ctx.resolve(Image(decorative: cg, scale: 1)) }
            guard let img = resolved[f.art] else { continue }
            let c = floaterCenter(f, p, t: rm ? 0 : t)
            // Pieces ride the ripples: lifted on a crest, tipped along its slope.
            let ride = rings.isEmpty ? (lift: 0.0, tilt: 0.0) : swell(c, rings, p: p)
            var g = ctx
            g.translateBy(x: c.x, y: c.y - ride.lift * 5 * p.unit)
            // Pieces rock rather than spin, so their baked shadows keep falling to the lower right.
            g.rotate(by: .radians(rm ? 0 : sin(t * 0.37 * f.wobble + f.phase) * 0.32 + 0.12 * ride.tilt))
            g.scaleBy(x: f.scale * (1 + 0.025 * ride.lift), y: f.scale * (1 + 0.025 * ride.lift))
            g.draw(img, in: art.rect)
        }
    }

    private static func ambientRings(_ p: Prepared, t: Double, into rings: inout [Ring]) {
        guard !p.floaters.isEmpty else { return }
        let period = 5.3, life = 3.0
        for e in 0..<3 {
            let off = Double(e) * 1.77
            let cycle = floor((t - off) / period)
            let born = off + cycle * period
            let a = t - born
            guard a >= 0, a < life else { continue }
            let fi = abs(Int(cycle) &* 7 &+ e &* 5) % p.floaters.count
            let f = p.floaters[fi]
            let c = floaterCenter(f, p, t: born)
            for k in 0..<2 {
                let ak = a - Double(k) * 0.45
                guard ak > 0 else { continue }
                let q = ak / life
                rings.append(Ring(c: c, r: f.size * 1.1 + 1.5 * p.fontSize * Ease.outCubic(q),
                                  a: 0.42 * pow(1 - q, 1.4) * smoothstep(0, 0.1, ak)))
            }
        }
    }

    private static func lineRings(_ L: Line, p: Prepared, t: Double, lowPower: Bool, into rings: inout [Ring]) {
        let fs = p.fontSize, geo = p.geo
        let train = lowPower ? 2 : 3
        let salt = Int(L.enter * 16)
        for g in L.glyphs {
            let out = t - g.breach - breakthrough(g, L)
            let base = CGPoint(x: geo.cx + g.cx, y: geo.cy + g.cy + g.height * 0.22)
            // The breakthrough rings out in a train of waves, the first the strongest.
            for k in 0..<train {
                let a = out - 0.12 * Double(k)
                guard a > 0, a < 1.2 else { continue }
                let q = a / 1.2
                rings.append(Ring(c: base, r: g.width * 0.45 + 1.0 * fs * Ease.outCubic(q),
                                  a: [0.8, 0.5, 0.3][k] * pow(1 - q, 1.4)))
            }
            let h = t - g.lit - 0.30
            if h > 0, h < 0.85, t < g.sink {
                let k = h / 0.85
                rings.append(Ring(c: base, r: g.width * 0.40 + 0.5 * fs * Ease.outCubic(k), a: 0.55 * pow(1 - k, 1.6)))
            }
            // Drips from its near edge land in little rings.
            guard out > 0, t < g.sink + 0.6 else { continue }
            let sp = p.sprites[g.sprite]
            for k in 0..<(lowPower ? 1 : 2) {
                let r = rivulet(g, sp, k, salt: salt)
                let a = out - r.start - r.dur - dropTime
                guard a > 0, a < 0.6 else { continue }
                let q = a / 0.6
                rings.append(Ring(c: CGPoint(x: geo.cx + g.cx + r.x, y: geo.cy + g.cy + g.height * 0.5 + 0.03 * fs),
                                  r: 0.03 * fs + 0.36 * fs * Ease.outCubic(q), a: 0.8 * pow(1 - q, 1.5)))
            }
        }
        // The surface closes back over each letter that went under.
        for (i, g) in L.glyphs.enumerated() where i.isMultiple(of: 2) {
            let c = CGPoint(x: geo.cx + g.cx, y: geo.cy + g.cy + 0.13 * fs)
            for k in 0..<(!lowPower && i.isMultiple(of: 4) ? 2 : 1) {
                let a = (t - g.sink - 0.15 - 0.12 * Double(k)) / 0.8
                guard a >= 0, a < 1 else { continue }
                rings.append(Ring(c: c, r: g.width * 0.38 + fs * 0.86 * Ease.outCubic(a),
                                  a: [0.75, 0.38][k] * (1 - a) * (1 - a)))
            }
        }
    }

    @MainActor
    private static func drawRings(_ ctx: inout GraphicsContext, _ rings: [Ring], p: Prepared) {
        guard !rings.isEmpty else { return }
        let persp = p.geo.persp, pal = p.palette
        let w = max(1.0, 0.03 * p.fontSize)
        let white = RGBA(1, 1, 1)
        for r in rings where r.a > 0.02 {
            let a = min(1, r.a)
            let rect = CGRect(x: r.c.x - r.r, y: r.c.y - r.r * persp, width: 2 * r.r, height: 2 * r.r * persp)
            let top = CGPoint(x: rect.midX, y: rect.minY), bottom = CGPoint(x: rect.midX, y: rect.maxY)
            // The back of the wave, softly shaded; the trough inside the crest faces away from the sky
            // and is darkest toward us; the crest catches the light, brightest on its far side.
            ctx.stroke(Path(ellipseIn: rect.insetBy(dx: -w, dy: -w * persp)), with: .color(pal.milkShade.alpha(0.4 * a).color),
                       lineWidth: w * 0.8)
            let trough = Path(ellipseIn: rect.insetBy(dx: w, dy: w * persp).offsetBy(dx: 0, dy: w * 0.5))
            ctx.stroke(trough, with: .linearGradient(Gradient(colors: [pal.milkDeep.alpha(0.24 * a).color,
                                                                       pal.milkDeep.alpha(0.66 * a).color]),
                                                     startPoint: top, endPoint: bottom), lineWidth: w * 1.3)
            ctx.stroke(Path(ellipseIn: rect), with: .linearGradient(Gradient(colors: [white.alpha(a).color, white.alpha(0.5 * a).color]),
                                                                    startPoint: top, endPoint: bottom), lineWidth: w)
        }
    }

    // MARK: - Letters

    private static func pose(_ g: Glyph, _ L: Line, p: Prepared, t: Double, rm: Bool) -> Pose? {
        let age = t - g.breach
        let sink = smoothstep(g.sink, g.sink + L.sinkDuration, t)
        guard age >= 0, sink < 1 else { return nil }
        let fs = p.fontSize, w = L.words[g.word]
        let rd = min(0.34, max(0.012, w.start - g.breach))
        let rise = smoothstep(0, rd, age)
        let depth = max(1 - rise, sink)
        let out = age - 0.45 * rd
        let under = rm ? 0 : depth
        let drift = rm ? 0 : (1 - depth) * p.unit
        let bob = sin(t * 1.6 + g.phase) * drift
        let glow = smoothstep(w.start - 0.05, w.start + 0.11, t) * (1 - smoothstep(w.end, w.end + 0.3, t))
        let pulse = sin(.pi * clamp01((t - g.lit) / 0.33))
        // It surges up out of the milk, overshoots and settles floating a little proud of it.
        let q = clamp01(out / 0.55)
        let surge = sin(.pi * q) * (1 - 0.35 * q)
        let float = smoothstep(-0.05, 0.12, out)
        let lift = rm ? 0 : fs * ((0.02 + 0.075 * surge) * float + 0.033 * glow + 0.042 * pulse) * (1 - sink)
        let x = p.geo.cx + g.cx + 0.72 * drift * sin(t * 0.87 + g.phase)
        let contact = p.geo.cy + g.cy + fs * 0.26 * under + bob
        let rot = rm ? 0 : 0.018 * sin(t + g.phase) + 0.085 * under * sin(g.phase)
        let edge = clamp01((t - w.start) / max(w.end - w.start, 0.1)) * (w.width + fs * 0.2) - fs * 0.1
        let frost = smoothstep(g.x0 - fs * 0.10, g.x0 + fs * 0.10, edge)
        let a = rm ? 1 - depth : 1 - smoothstep(0.62, 1, depth)
        return Pose(x: x, y: contact - lift, rot: rot, scale: 1 - 0.105 * under, alpha: a, frost: frost, lift: lift,
                    sx: x, sy: contact, salpha: (1 - depth) * (1 - 0.45 * glow),
                    veil: rm ? 0 : 1 - smoothstep(-0.45 * rd, 0.02, out),
                    out: rm ? 9 : out,
                    wet: rm ? 0 : (out <= 0 ? 1 : 0.12 + 0.88 * exp(-out / 0.9)),
                    skirt: rm ? 0 : smoothstep(-0.02, 0.08, out) * (1 - smoothstep(0.16, 0.5, out)),
                    residue: rm ? 0 : smoothstep(0.1, 0.6, out) * (0.3 + 0.45 * exp(-out / 1.8)),
                    sink: rm ? 0 : sink)
    }

    @MainActor
    private static func drawLetter(_ ctx: inout GraphicsContext, _ gl: Glyph, _ ps: Pose, p: Prepared,
                                   rivulets: Int, salt: Int, images: inout ImageCache) {
        guard ps.alpha > 0.003 else { return }
        let si = gl.sprite, sp = p.sprites[si], fs = p.fontSize, pal = p.palette
        var g = ctx
        g.translateBy(x: ps.x, y: ps.y)
        if ps.rot != 0 { g.rotate(by: .radians(ps.rot)) }
        g.scaleBy(x: ps.scale, y: ps.scale)
        if ps.frost < 0.995, let img = images.get(si * 5, sp.plain, in: ctx) {
            g.opacity = ps.alpha
            g.draw(img, in: sp.rect)
        }
        if ps.frost > 0.005, let img = images.get(si * 5 + 1, sp.frosted, in: ctx) {
            g.opacity = ps.alpha * ps.frost
            g.draw(img, in: sp.rect)
        }
        if ps.residue > 0.01, let img = images.get(si * 5 + 3, sp.residue, in: ctx) {
            g.opacity = ps.alpha * ps.residue
            g.draw(img, in: sp.rect)
        }
        if ps.wet > 0.01, let img = images.get(si * 5 + 4, sp.gloss, in: ctx) {
            g.opacity = ps.alpha * ps.wet
            g.draw(img, in: sp.rect)
        }
        g.opacity = ps.alpha
        let h = Double(sp.box.height) / 2
        var c = g
        c.clip(to: sp.path)
        // Under the surface the letter is only a warm shape through the milk.
        if ps.veil > 0.005 {
            c.fill(sp.path, with: .color(pal.milk.alpha(0.95 * ps.veil + 0.03).color))
        }
        // The film on its top drains away: a front sweeps down it, thinning as it goes.
        if ps.out >= 0, ps.out < drainTime {
            let q = ps.out / drainTime
            let front = -h - 0.04 * fs + (2 * h + 0.12 * fs) * Ease.outCubic(q)
            let feather = 0.06 * fs
            let thick = 0.97 * (1 - 0.3 * q)
            // Its edge is a rounded lip: lit on top, shaded under it.
            c.fill(sp.path, with: .linearGradient(Gradient(stops: [
                .init(color: RGBA(1, 1, 1, 0).color, location: 0),
                .init(color: RGBA(1, 1, 1, thick).color, location: 0.3),
                .init(color: pal.milkDeep.alpha(thick * 0.5).color, location: 0.5),
                .init(color: pal.milkShade.alpha(thick * 0.9).color, location: 0.65),
                .init(color: pal.milk.alpha(thick * 0.95).color, location: 1)
            ]), startPoint: CGPoint(x: 0, y: front - feather), endPoint: CGPoint(x: 0, y: front + feather)))
        }
        // Rivulets run down to its feet, each pushing a bead of milk.
        if ps.out > 0, ps.sink == 0 {
            var streaks = Path(), beads = Path(), glints = Path()
            for k in 0..<rivulets {
                let r = rivulet(gl, sp, k, salt: salt)
                let q = (ps.out - r.start) / r.dur
                guard q > 0, q < 1 else { continue }
                let head = -h - 0.02 * fs + (2 * h + 0.04 * fs) * pow(q, 1.5)
                let tail = max(-h, head - (0.3 * h + 0.12 * fs) * min(1, q * 2.5))
                streaks.move(to: CGPoint(x: r.x, y: tail))
                streaks.addLine(to: CGPoint(x: r.x, y: head))
                let br = 0.045 * fs
                beads.addEllipse(in: CGRect(x: r.x - br, y: head - br * 1.2, width: 2 * br, height: 2.4 * br))
                glints.addEllipse(in: CGRect(x: r.x - 0.7 * br, y: head - 0.95 * br, width: 0.6 * br, height: 0.75 * br))
            }
            if !streaks.isEmpty {
                c.stroke(streaks.offsetBy(dx: 0.006 * fs, dy: 0.01 * fs), with: .color(pal.milkDeep.alpha(0.42).color),
                         style: StrokeStyle(lineWidth: 0.05 * fs, lineCap: .round))
                c.stroke(streaks, with: .color(pal.milkLight.alpha(0.95).color),
                         style: StrokeStyle(lineWidth: 0.04 * fs, lineCap: .round))
                c.fill(beads.offsetBy(dx: 0.006 * fs, dy: 0.014 * fs), with: .color(pal.milkDeep.alpha(0.45).color))
                c.fill(beads, with: .color(pal.milkLight.color))
                c.fill(glints, with: .color(RGBA(1, 1, 1).color))
            }
        }
        // Pulled under: the milk climbs it from the bottom, a bright line at its edge.
        if ps.sink > 0.001 {
            let water = (1 - 2 * ps.sink) * (h + 0.07 * fs)
            let feather = fs * 0.07
            c.fill(sp.path, with: .linearGradient(Gradient(stops: [
                .init(color: RGBA(1, 1, 1, 0).color, location: 0),
                .init(color: RGBA(1, 1, 1).color, location: 0.35),
                .init(color: pal.milkDeep.alpha(0.5).color, location: 0.55),
                .init(color: pal.milk.color, location: 0.78),
                .init(color: pal.milk.color, location: 1)
            ]), startPoint: CGPoint(x: 0, y: water - feather), endPoint: CGPoint(x: 0, y: water + feather)))
        }
        // Drips falling from its near edge to the surface.
        if ps.out > 0, ps.sink == 0 {
            var drops = Path(), glints = Path()
            for k in 0..<rivulets {
                let r = rivulet(gl, sp, k, salt: salt)
                let a = ps.out - r.start - r.dur
                guard a > 0, a < dropTime else { continue }
                let q = a / dropTime
                let y = h + (ps.lift / ps.scale + 0.09 * fs) * q * q
                let br = 0.04 * fs * (1 - 0.25 * q)
                drops.addEllipse(in: CGRect(x: r.x - br * 0.85, y: y - br * 1.2, width: 1.7 * br, height: 2.4 * br))
                glints.addEllipse(in: CGRect(x: r.x - 0.55 * br, y: y - 0.85 * br, width: 0.5 * br, height: 0.7 * br))
            }
            if !drops.isEmpty {
                g.fill(drops.offsetBy(dx: 0.006 * fs, dy: 0.014 * fs), with: .color(pal.milkDeep.alpha(0.5).color))
                g.fill(drops, with: .color(pal.milkLight.color))
                g.stroke(drops, with: .color(pal.milkShade.color), lineWidth: max(0.5, 0.006 * fs))
                g.fill(glints, with: .color(RGBA(1, 1, 1).color))
            }
        }
    }

    /// The two splashes of a letter: (seconds since it broke through, size) and (seconds since the
    /// milk closed over it, size).
    static func splashes(_ g: Glyph, _ L: Line, t: Double) -> [(Double, Double)] {
        [(t - g.breach - breakthrough(g, L), 0.7), (t - (g.sink + 0.6 * L.sinkDuration), 1.0)]
    }

    @MainActor
    private static func drawLine(_ ctx: inout GraphicsContext, _ L: Line, p: Prepared, t: Double,
                                 env: StyleEnvironment, images: inout ImageCache) {
        let rm = env.reduceMotion
        let pal = p.palette, fs = p.fontSize, geo = p.geo
        let salt = Int(L.enter * 16)

        // 1. A glow of the highlight colour in the milk under the word being sung.
        for w in L.words {
            let glow = smoothstep(w.start - 0.08, w.start + 0.14, t) * (1 - smoothstep(w.end, w.end + 0.4, t))
            guard glow > 0.01 else { continue }
            let rx = w.width * 0.55 + 0.45 * fs
            var g = ctx
            g.translateBy(x: geo.cx + w.left + w.width / 2, y: geo.cy + w.cy + 0.12 * fs)
            g.scaleBy(x: 1, y: max(geo.persp, 0.55))
            g.fill(Path(ellipseIn: CGRect(x: -rx, y: -rx, width: 2 * rx, height: 2 * rx)),
                   with: .radialGradient(Gradient(colors: [pal.glaze.alpha(0.18 * glow).color, pal.glaze.alpha(0).color]),
                                         center: .zero, startRadius: 0, endRadius: rx))
        }

        var poses: [(Int, Pose)] = []
        poses.reserveCapacity(L.glyphs.count)
        for (i, g) in L.glyphs.enumerated() {
            if let ps = pose(g, L, p: p, t: t, rm: rm), ps.alpha > 0.003 || ps.salpha > 0.003 { poses.append((i, ps)) }
        }

        // 2. The surface round each letter: a bulge over it before it breaks through, a dimple while
        //    it is pulled under, then its shadow and milk collar.
        if !rm {
            for (i, ps) in poses {
                let g = L.glyphs[i]
                let rx = g.width / 2 + 0.16 * fs, ry = g.height / 2 + 0.1 * fs
                let oval = CGRect(x: -rx, y: -ry, width: 2 * rx, height: 2 * ry)
                let bulge = (1 - ps.veil) * (1 - smoothstep(0, 0.14, ps.out))
                if bulge > 0.01 {
                    var d = ctx
                    d.translateBy(x: ps.sx, y: ps.sy)
                    // A dome of milk: lit at its top toward the light, shaded down its near side, with a
                    // trough drawn in round its foot.
                    d.fill(Path(ellipseIn: oval.insetBy(dx: -0.1 * fs, dy: -0.1 * fs)),
                           with: .radialGradient(Gradient(stops: [.init(color: pal.milkDeep.alpha(0.55 * bulge).color, location: 0),
                                                                  .init(color: pal.milkShade.alpha(0.5 * bulge).color, location: 0.6),
                                                                  .init(color: pal.milkShade.alpha(0).color, location: 1)]),
                                                 center: CGPoint(x: 0.1 * rx, y: 0.25 * ry), startRadius: 0,
                                                 endRadius: 1.15 * max(rx, ry)))
                    d.fill(Path(ellipseIn: oval),
                           with: .radialGradient(Gradient(stops: [.init(color: RGBA(1, 1, 1, bulge).color, location: 0),
                                                                  .init(color: RGBA(1, 1, 1, 0.5 * bulge).color, location: 0.4),
                                                                  .init(color: RGBA(1, 1, 1, 0).color, location: 1)]),
                                                 center: CGPoint(x: -0.25 * rx, y: -0.35 * ry), startRadius: 0,
                                                 endRadius: 0.9 * max(rx, ry)))
                }
                if ps.sink > 0 {
                    let k = sin(.pi * min(1, ps.sink * 1.15))
                    var d = ctx
                    d.translateBy(x: ps.sx, y: ps.sy)
                    let wide = oval.insetBy(dx: -0.1 * rx, dy: -0.1 * ry)
                    d.fill(Path(ellipseIn: wide),
                           with: .radialGradient(Gradient(stops: [.init(color: pal.milkDeep.alpha(0.55 * k).color, location: 0),
                                                                  .init(color: pal.milkDeep.alpha(0.28 * k).color, location: 0.55),
                                                                  .init(color: pal.milkShade.alpha(0).color, location: 1)]),
                                                 center: CGPoint(x: 0, y: 0.12 * ry), startRadius: 0, endRadius: max(rx, ry) * 1.1))
                    d.stroke(Path(ellipseIn: wide.insetBy(dx: 0.06 * rx, dy: 0.06 * ry)).offsetBy(dx: 0, dy: -0.04 * ry),
                             with: .linearGradient(Gradient(colors: [RGBA(1, 1, 1, 0.95 * k).color, RGBA(1, 1, 1, 0).color]),
                                                   startPoint: CGPoint(x: 0, y: -ry), endPoint: CGPoint(x: 0, y: 0.2 * ry)),
                             lineWidth: max(1, 0.03 * fs))
                    // The collar is dragged down with it.
                    d.stroke(p.sprites[g.sprite].path, with: .color(pal.milkDeep.alpha(0.55 * k).color), lineWidth: 0.06 * fs)
                }
            }
        }
        for (i, ps) in poses where ps.salpha > 0.01 {
            let si = L.glyphs[i].sprite
            guard let img = images.get(si * 5 + 2, p.sprites[si].surface, in: ctx) else { continue }
            var g = ctx
            g.translateBy(x: ps.sx, y: ps.sy)
            g.opacity = ps.salpha
            g.draw(img, in: p.sprites[si].surfaceRect)
        }

        // Crowns: a thin sheet of milk thrown up round a letter where it breaks through, and a bigger
        // one where the milk closes over it, breaking into points.
        if !rm {
            for (i, g) in L.glyphs.enumerated() {
                let baseX = geo.cx + g.cx, baseY = geo.cy + g.cy + g.height * 0.24
                for (a, big) in splashes(g, L, t: t) where a > 0 && a < 0.26 {
                    let k = a / 0.26
                    let rx = g.width * 0.46 + 0.4 * fs * Ease.outCubic(k) * big
                    let crown = Path(ellipseIn: CGRect(x: baseX - rx, y: baseY - rx * geo.persp - 0.09 * fs * k * big,
                                                       width: 2 * rx, height: 2 * rx * geo.persp))
                    let width = (0.05 * fs * (1 - k) + 0.012 * fs) * big
                    let dash = StrokeStyle(lineWidth: width, lineCap: .round, dash: [0.03 * fs, 0.055 * fs],
                                           dashPhase: Double(i) * 0.03 * fs)
                    ctx.stroke(crown.offsetBy(dx: 0, dy: width * 0.6), with: .color(pal.milkDeep.alpha(0.5 * (1 - k)).color), style: dash)
                    ctx.stroke(crown, with: .color(RGBA(1, 1, 1, 0.95 * (1 - k * k)).color), style: dash)
                }
            }
        }

        // 3. The side of each letter standing out of the milk, and the milk it drags up with it.
        for (i, ps) in poses where ps.alpha > 0.01 && ps.lift > 0.004 * fs {
            let sp = p.sprites[L.glyphs[i].sprite]
            var g = ctx
            g.translateBy(x: ps.x, y: ps.y)
            if ps.rot != 0 { g.rotate(by: .radians(ps.rot)) }
            g.scaleBy(x: ps.scale, y: ps.scale)
            g.opacity = ps.alpha
            let reach = ps.lift / ps.scale
            let side = pal.crust.mix(pal.toastDeep, 0.35).color
            for k in 1...3 { g.fill(sp.path.offsetBy(dx: 0, dy: reach * Double(k) / 3), with: .color(side)) }
            if ps.skirt > 0.01 {
                // The collar of milk clinging to it, stretched up as it rises.
                let high = reach * (0.35 + 0.5 * ps.skirt)
                for k in 0...2 {
                    let shade = k == 2 ? pal.milkLight : pal.milkShade.mix(pal.milk, 0.5 * Double(k))
                    g.fill(sp.path.offsetBy(dx: 0, dy: reach - high * Double(k) / 2),
                           with: .color(shade.alpha(0.95 * ps.skirt).color))
                }
                // Its shaded foot on the surface, a bright rim round it and a lit lip where it clings.
                g.stroke(sp.path.offsetBy(dx: 0, dy: reach), with: .color(pal.milkDeep.alpha(0.5 * ps.skirt).color),
                         lineWidth: 0.07 * fs)
                g.stroke(sp.path.offsetBy(dx: 0, dy: reach), with: .color(RGBA(1, 1, 1, ps.skirt).color),
                         lineWidth: 0.035 * fs)
                g.stroke(sp.path.offsetBy(dx: 0, dy: reach - high), with: .color(RGBA(1, 1, 1, 0.9 * ps.skirt).color),
                         lineWidth: 0.02 * fs)
            }
        }

        // 4. Letters with their milk.
        let rivulets = rm ? 0 : (env.lowPower ? 1 : 2)
        for (i, ps) in poses {
            drawLetter(&ctx, L.glyphs[i], ps, p: p, rivulets: rivulets, salt: salt, images: &images)
        }

        // 5. Droplets thrown up by the splashes.
        guard !rm else { return }
        var drops = Path(), glints = Path()
        let perLetter = env.lowPower ? 3 : 6
        for (i, g) in L.glyphs.enumerated() {
            let baseX = geo.cx + g.cx, baseY = geo.cy + g.cy + g.height * 0.24
            for (a, big) in splashes(g, L, t: t) where a > 0 && a < 0.56 {
                for k in 0..<perLetter {
                    let (h1, h2, h3) = hash3(i, k + (big < 1 ? 0 : 16), salt, 0xC3EA1)
                    let th = (Double(k) + 0.6 * h1) / Double(perLetter) * 2 * .pi
                    let r = g.width * 0.42 + 0.06 * fs + (0.9 + 0.8 * h2) * fs * a * big
                    let z = (1.45 + 0.7 * h3) * fs * a * big - 5.6 * fs * a * a
                    guard z > -0.03 * fs else { continue }
                    let rad = (0.02 + 0.016 * h3) * fs * (1 - 0.5 * a / 0.56) * (0.6 + 0.4 * big)
                    let dx = cos(th) * r, dy = sin(th) * r * geo.persp - max(z, 0)
                    drops.addEllipse(in: CGRect(x: baseX + dx - rad, y: baseY + dy - rad, width: 2 * rad, height: 2 * rad))
                    glints.addEllipse(in: CGRect(x: baseX + dx - 0.6 * rad, y: baseY + dy - 0.65 * rad, width: 0.55 * rad, height: 0.55 * rad))
                }
            }
        }
        if !drops.isEmpty {
            ctx.fill(drops.offsetBy(dx: 0.004 * fs, dy: 0.016 * fs), with: .color(pal.milkDeep.alpha(0.45).color))
            ctx.fill(drops, with: .color(pal.milkLight.color))
            ctx.stroke(drops, with: .color(pal.milkShade.color), lineWidth: max(0.5, 0.006 * fs))
            ctx.fill(glints, with: .color(RGBA(1, 1, 1).color))
        }
    }

    // MARK: - Baking

    private static func cgc(_ c: RGBA) -> CGColor { CGColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: c.a) }

    private static func gradient(_ colors: [RGBA], _ locations: [CGFloat]? = nil) -> CGGradient? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGGradient(colorsSpace: space, colors: colors.map(cgc) as CFArray, locations: locations)
    }

    private static func linear(_ cg: CGContext, _ colors: [RGBA], from a: CGPoint, to b: CGPoint, _ locations: [CGFloat]? = nil) {
        guard let g = gradient(colors, locations) else { return }
        cg.drawLinearGradient(g, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    /// The rect grown to whole pixels at `scale`, so a sprite maps exactly onto its bitmap.
    private static func pixelRect(_ r: CGRect, scale s: Double) -> CGRect {
        CGRect(x: r.minX, y: r.minY, width: (r.width * s).rounded(.up) / s, height: (r.height * s).rounded(.up) / s)
    }

    /// Rasterizes `draw` over `rect` (points, y down) at `scale` pixels per point.
    private static func bitmap(_ rect: CGRect, scale s: Double, _ draw: (CGContext) -> Void) -> CGImage? {
        guard rect.width > 0.5, rect.height > 0.5, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let pw = max(1, Int((rect.width * s).rounded())), ph = max(1, Int((rect.height * s).rounded()))
        guard let cg = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        cg.translateBy(x: 0, y: CGFloat(ph))
        cg.scaleBy(x: s, y: -s)
        cg.translateBy(x: -rect.minX, y: -rect.minY)
        cg.interpolationQuality = .high
        draw(cg)
        return cg.makeImage()
    }

    /// Shadow offsets live in device space (y up), so visual offsets are flipped and scaled here.
    private static func setShadow(_ cg: CGContext, dx: Double, dy: Double, blur: Double, color: RGBA, s: Double) {
        cg.setShadow(offset: CGSize(width: dx * s, height: -dy * s), blur: blur * s, color: cgc(color))
    }

    /// A soft shadow of `path` without the shape itself.
    private static func dropShadow(_ cg: CGContext, _ path: CGPath, dx: Double, dy: Double, blur: Double, color: RGBA, s: Double) {
        let far = 3000.0
        cg.saveGState()
        setShadow(cg, dx: far + dx, dy: dy, blur: blur, color: color, s: s)
        cg.translateBy(x: -far, y: 0)
        cg.addPath(path)
        cg.setFillColor(CGColor(gray: 0, alpha: 1))
        cg.fillPath()
        cg.restoreGState()
    }

    /// An elliptical radial gradient filling `rect` (colours run from the centre to the rim).
    private static func ellipseGradient(_ cg: CGContext, _ rect: CGRect, _ colors: [RGBA], _ locations: [CGFloat]) {
        guard rect.width > 1, rect.height > 1, let g = gradient(colors, locations) else { return }
        cg.saveGState()
        cg.translateBy(x: rect.midX, y: rect.midY)
        cg.scaleBy(x: 1, y: rect.height / rect.width)
        cg.drawRadialGradient(g, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: rect.width / 2, options: [])
        cg.restoreGState()
    }

    /// Shading that deepens over the last `band` points toward the rim of the ellipse in `rect` and
    /// stays at `color` outside it: a cheap inner shadow for an ellipse clipped by the caller.
    private static func edgeShade(_ cg: CGContext, _ rect: CGRect, band: Double, color: RGBA) {
        guard rect.width > 1, rect.height > 1, let g = gradient([color.alpha(0), color], [CGFloat(max(0, 1 - 2 * band / rect.width)), 1]) else { return }
        cg.saveGState()
        cg.translateBy(x: rect.midX, y: rect.midY)
        cg.scaleBy(x: 1, y: rect.height / rect.width)
        cg.drawRadialGradient(g, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: rect.width / 2,
                              options: [.drawsAfterEndLocation])
        cg.restoreGState()
    }

    /// A shadow cast inside `path` by everything outside it, offset by (dx, dy).
    private static func innerShadow(_ cg: CGContext, _ path: CGPath, box: CGRect, dx: Double, dy: Double, blur: Double,
                                    color: RGBA, s: Double) {
        cg.saveGState()
        cg.addPath(path)
        cg.clip()
        let pad = blur * 3 + abs(dx) + abs(dy) + 4
        let frame = CGMutablePath()
        frame.addRect(box.insetBy(dx: -pad, dy: -pad))
        frame.addPath(path)
        setShadow(cg, dx: dx, dy: dy, blur: blur, color: color, s: s)
        cg.addPath(frame)
        cg.setFillColor(CGColor(gray: 0, alpha: 1))
        cg.fillPath(using: .evenOdd)
        cg.restoreGState()
    }

    /// Where a letter's ink reaches its near edge, as fractions of its width from its centre: the
    /// columns its milk drips from. (A table rather than the outline, so the phone port, which
    /// draws letters as text, drips from the same places.)
    static func feet(of c: String) -> [Double] {
        switch c {
        case "m": return [-0.42, 0, 0.42]
        case "M": return [-0.42, 0.42]
        case "w", "W": return [-0.2, 0.2]
        case "h", "n", "u", "H", "N", "A", "K", "R", "X", "x", "k", "L", "E", "Z", "z", "B", "D", "2", "Q":
            return [-0.36, 0.36]
        case "r", "p", "P", "F", "b", "Ü": return [-0.34]
        case "d", "q", "a": return [0.36]
        case "y", "j", "J", "f", "t": return [-0.12]
        default: return [0]
        }
    }

    private static func bakeLetter(_ g: CGPath, box: CGRect, fs: Double, scale s: Double, pal: Palette, seed: UInt64,
                                   char: String) -> Sprite {
        let c = CGPoint(x: box.midX, y: box.midY)
        let rect = pixelRect(box.insetBy(dx: -0.10 * fs, dy: -0.10 * fs).offsetBy(dx: 0.01 * fs, dy: 0.035 * fs), scale: s)
        let srect = pixelRect(box.insetBy(dx: -0.24 * fs, dy: -0.24 * fs).offsetBy(dx: 0.04 * fs, dy: 0.06 * fs), scale: 1)
        let plain = bitmap(rect, scale: s) { cg in
            cereal(cg, g, box: box, fs: fs, s: s, pal: pal, glaze: nil, seed: seed)
        }
        let frosted = bitmap(rect, scale: s) { cg in
            cereal(cg, g, box: box, fs: fs, s: s, pal: pal, glaze: pal.glaze, seed: seed)
        }
        let residue = bitmap(rect, scale: s) { cg in
            // Milk left in a line along the lower edges, and a wet edge all round.
            innerShadow(cg, g, box: box, dx: 0, dy: -0.034 * fs, blur: 0.018 * fs, color: pal.milkLight, s: s)
            cg.addPath(g)
            cg.setStrokeColor(cgc(pal.milkLight.alpha(0.45)))
            cg.setLineWidth(0.016 * fs)
            cg.setLineJoin(.round)
            cg.strokePath()
        }
        let surface = bitmap(srect, scale: 1) { cg in
            surfaceMark(cg, g, size: fs, s: 1, pal: pal)
        }
        let gloss = bitmap(rect, scale: s) { cg in
            // Wet gloss: a broad sheen and a crisp highlight just inside the lit edges.
            cg.addPath(g)
            cg.clip()
            let w2 = Double(box.width) / 2, h2 = Double(box.height) / 2
            if let sheen = gradient([RGBA(1, 1, 1, 0.5), RGBA(1, 1, 1, 0.1), RGBA(1, 1, 1, 0)]) {
                let o = CGPoint(x: Double(c.x) - 0.3 * w2, y: Double(c.y) - 0.45 * h2)
                cg.drawRadialGradient(sheen, startCenter: o, startRadius: 0, endCenter: o,
                                      endRadius: 0.55 * max(w2, h2) + 0.05 * fs, options: [])
            }
            // A glint where the light catches the wet top.
            cg.setFillColor(cgc(RGBA(1, 1, 1, 0.85)))
            cg.fillEllipse(in: CGRect(x: Double(c.x) - 0.35 * w2 - 0.06 * fs, y: Double(c.y) - 0.62 * h2 - 0.03 * fs,
                                      width: 0.12 * fs, height: 0.06 * fs))
            cg.translateBy(x: 0.014 * fs, y: 0.02 * fs)
            cg.addPath(g)
            cg.setStrokeColor(cgc(RGBA(1, 1, 1, 0.9)))
            cg.setLineWidth(0.028 * fs)
            cg.setLineJoin(.round)
            cg.strokePath()
        }
        return Sprite(plain: plain, frosted: frosted, residue: residue, gloss: gloss, surface: surface,
                      rect: rect.offsetBy(dx: -c.x, dy: -c.y), surfaceRect: srect.offsetBy(dx: -c.x, dy: -c.y),
                      path: Path(g).offsetBy(dx: -c.x, dy: -c.y), box: box,
                      feet: feet(of: char).map { $0 * Double(box.width) })
    }

    /// A puffy toasted piece of cereal in the shape of `g`: a toasted side wall, a golden body that is
    /// darker toward its edges, a lit rim, specks and a sheen. With `glaze` it is sugar-frosted.
    private static func cereal(_ cg: CGContext, _ g: CGPath, box: CGRect, fs: Double, s: Double, pal: Palette,
                               glaze: RGBA?, seed: UInt64, wall: Double = 0.038) {
        let e = wall * fs
        let steps = 8
        for k in stride(from: steps, through: 1, by: -1) {
            let f = Double(k) / Double(steps)
            cg.saveGState()
            cg.translateBy(x: 0.18 * e * f, y: e * f)
            cg.addPath(g)
            cg.setFillColor(cgc(pal.crust.mix(pal.toastDeep, 0.65 * (1 - f))))
            cg.fillPath()
            cg.restoreGState()
        }
        let w = Double(box.width), h = Double(box.height)
        let area = w * h / (fs * fs)
        var rng = SeededRandom(seed, 0xC0FFEE)
        cg.saveGState()
        cg.addPath(g)
        cg.clip()
        if let glaze {
            linear(cg, [glaze.mix(RGBA(1, 1, 1), 0.42), glaze, glaze.mix(RGBA(0.30, 0.10, 0.04), 0.30)],
                   from: CGPoint(x: box.minX, y: box.minY), to: CGPoint(x: box.minX + w * 0.25, y: box.maxY))
        } else {
            linear(cg, [pal.toastLight, pal.toast, pal.toastDeep],
                   from: CGPoint(x: box.minX, y: box.minY), to: CGPoint(x: box.minX + w * 0.25, y: box.maxY))
            // Toasted specks and little puffed bubbles.
            let specks = Int(area * 46) + 6
            for _ in 0..<specks {
                let x = rng.range(Double(box.minX), Double(box.maxX)), y = rng.range(Double(box.minY), Double(box.maxY))
                let r = rng.range(0.009, 0.024) * fs
                cg.setFillColor(cgc(pal.crust.alpha(rng.range(0.22, 0.55))))
                cg.fillEllipse(in: CGRect(x: x - r, y: y - r * 0.8, width: 2 * r, height: 1.6 * r))
            }
            let bubbles = Int(area * 16) + 3
            for _ in 0..<bubbles {
                let x = rng.range(Double(box.minX), Double(box.maxX)), y = rng.range(Double(box.minY), Double(box.maxY))
                let r = rng.range(0.012, 0.03) * fs
                cg.setFillColor(cgc(pal.toastLight.mix(RGBA(1, 1, 1), 0.45).alpha(rng.range(0.30, 0.55))))
                cg.fillEllipse(in: CGRect(x: x - r, y: y - r * 0.8, width: 2 * r, height: 1.6 * r))
            }
        }
        // Puffy toasting: darker around every edge, a lit rim to the upper left, a deep one lower right.
        innerShadow(cg, g, box: box, dx: 0, dy: 0, blur: 0.085 * fs, color: pal.crust.alpha(glaze == nil ? 0.75 : 0.55), s: s)
        innerShadow(cg, g, box: box, dx: 0.028 * fs, dy: 0.04 * fs, blur: 0.03 * fs,
                    color: RGBA(1, 0.97, 0.88, glaze == nil ? 0.75 : 0.9), s: s)
        innerShadow(cg, g, box: box, dx: -0.022 * fs, dy: -0.032 * fs, blur: 0.035 * fs, color: pal.crust.alpha(0.5), s: s)
        // Sheen.
        if let sheen = gradient([RGBA(1, 1, 1, glaze == nil ? 0.30 : 0.42), RGBA(1, 1, 1, 0)]) {
            let c = CGPoint(x: Double(box.minX) + w * 0.32, y: Double(box.minY) + h * 0.22)
            cg.drawRadialGradient(sheen, startCenter: c, startRadius: 0, endCenter: c,
                                  endRadius: 0.32 * min(w, h) + 0.04 * fs, options: [])
        }
        if glaze != nil {
            // Sugar crystals.
            let crystals = Int(area * 40) + 6
            for _ in 0..<crystals {
                let x = rng.range(Double(box.minX), Double(box.maxX)), y = rng.range(Double(box.minY), Double(box.maxY))
                let r = rng.range(0.007, 0.016) * fs
                cg.setFillColor(cgc(pal.sugar.alpha(rng.range(0.55, 0.95))))
                cg.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
            }
            let sparkles = Int(area * 1.1)
            cg.setFillColor(cgc(pal.sugar))
            for _ in 0..<sparkles {
                let x = rng.range(Double(box.minX) + w * 0.2, Double(box.maxX) - w * 0.2)
                let y = rng.range(Double(box.minY) + h * 0.15, Double(box.maxY) - h * 0.4)
                let r = rng.range(0.035, 0.055) * fs
                let star = CGMutablePath()
                star.move(to: CGPoint(x: x, y: y - r))
                star.addQuadCurve(to: CGPoint(x: x + r, y: y), control: CGPoint(x: x, y: y))
                star.addQuadCurve(to: CGPoint(x: x, y: y + r), control: CGPoint(x: x, y: y))
                star.addQuadCurve(to: CGPoint(x: x - r, y: y), control: CGPoint(x: x, y: y))
                star.addQuadCurve(to: CGPoint(x: x, y: y - r), control: CGPoint(x: x, y: y))
                cg.addPath(star)
                cg.fillPath()
            }
        }
        cg.restoreGState()
        cg.addPath(g)
        cg.setStrokeColor(cgc(pal.ink.alpha(0.57)))
        cg.setLineWidth(max(0.4, 0.012 * fs))
        cg.setLineJoin(.round)
        cg.strokePath()
    }

    /// What a piece leaves on the milk: a soft shadow to the lower right and a bright milk collar.
    private static func surfaceMark(_ cg: CGContext, _ g: CGPath, size: Double, s: Double, pal: Palette) {
        dropShadow(cg, g, dx: 0.05 * size, dy: 0.10 * size, blur: 0.07 * size, color: pal.milkDeep.alpha(0.6), s: s)
        // The meniscus: milk drawn up round the piece, a shaded line outside it and a bright rim on it.
        cg.saveGState()
        setShadow(cg, dx: 0, dy: 0, blur: 0.02 * size, color: pal.milkDeep.alpha(0.35), s: s)
        cg.addPath(g)
        cg.setLineWidth(0.11 * size)
        cg.setLineJoin(.round)
        cg.setStrokeColor(cgc(pal.milkDeep.alpha(0.38)))
        cg.strokePath()
        cg.restoreGState()
        cg.saveGState()
        setShadow(cg, dx: 0, dy: 0, blur: 0.035 * size, color: pal.milkLight, s: s)
        cg.addPath(g)
        cg.setLineWidth(0.07 * size)
        cg.setLineJoin(.round)
        cg.setStrokeColor(cgc(pal.milkLight.alpha(0.9)))
        cg.strokePath()
        cg.restoreGState()
        cg.addPath(g)
        cg.setLineWidth(0.04 * size)
        cg.setLineJoin(.round)
        cg.setStrokeColor(cgc(RGBA(1, 1, 1)))
        cg.strokePath()
    }

    private static func bakeRing(R: Double, glaze: RGBA?, pal: Palette, s: Double, seed: UInt64) -> Art {
        let half = R * 1.8
        let rect = pixelRect(CGRect(x: -half, y: -half, width: 2 * half, height: 2 * half), scale: s)
        let ring = CGMutablePath()
        ring.addEllipse(in: CGRect(x: -R, y: -R * 0.9, width: 2 * R, height: 1.8 * R))
        let hr = 0.40 * R
        let hole = CGRect(x: -hr - 0.04 * R, y: -hr * 0.88 - 0.05 * R, width: 2 * hr, height: 1.76 * hr)
        // Mirrored so the hole winds the other way and stays empty under the nonzero rule.
        let mirror = CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 2 * hole.midX, ty: 0)
        ring.addPath(CGPath(ellipseIn: hole, transform: nil), transform: mirror)
        let box = CGRect(x: -R, y: -R * 0.9, width: 2 * R, height: 1.8 * R)
        let size = R * 2.4
        let image = bitmap(rect, scale: s) { cg in
            surfaceMark(cg, ring, size: size, s: s, pal: pal)
            cereal(cg, ring, box: box, fs: size, s: s, pal: pal, glaze: glaze, seed: seed, wall: 0.07)
        }
        return Art(image: image, rect: rect)
    }

    private static func bakeFlake(R: Double, pal: Palette, s: Double, seed: UInt64) -> Art {
        var rng = SeededRandom(seed, 0xF1A)
        let n = 9
        var pts: [CGPoint] = []
        for i in 0..<n {
            let a = Double(i) / Double(n) * 2 * .pi + rng.range(-0.18, 0.18)
            let r = R * rng.range(0.68, 1.0)
            pts.append(CGPoint(x: cos(a) * r, y: sin(a) * r * 0.8))
        }
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        let flake = CGMutablePath()
        flake.move(to: mid(pts[n - 1], pts[0]))
        for i in 0..<n { flake.addQuadCurve(to: mid(pts[i], pts[(i + 1) % n]), control: pts[i]) }
        flake.closeSubpath()
        let half = R * 1.8
        let rect = pixelRect(CGRect(x: -half, y: -half, width: 2 * half, height: 2 * half), scale: s)
        let box = flake.boundingBoxOfPath
        let size = R * 2.2
        let image = bitmap(rect, scale: s) { cg in
            surfaceMark(cg, flake, size: size, s: s, pal: pal)
            cereal(cg, flake, box: box, fs: size, s: s, pal: pal, glaze: nil, seed: seed, wall: 0.04)
            // A curled ridge across the flake.
            let ridge = CGMutablePath()
            ridge.move(to: CGPoint(x: -0.55 * R, y: 0.15 * R))
            ridge.addQuadCurve(to: CGPoint(x: 0.5 * R, y: -0.1 * R), control: CGPoint(x: 0, y: -0.35 * R))
            cg.addPath(ridge)
            cg.setStrokeColor(cgc(pal.toastLight.mix(RGBA(1, 1, 1), 0.3).alpha(0.55)))
            cg.setLineWidth(0.12 * R)
            cg.setLineCap(.round)
            cg.strokePath()
        }
        return Art(image: image, rect: rect)
    }

    private static func bakePuff(R: Double, pal: Palette, s: Double, seed: UInt64) -> Art {
        let puff = CGPath(ellipseIn: CGRect(x: -R, y: -R * 0.92, width: 2 * R, height: 1.84 * R), transform: nil)
        let half = R * 2.0
        let rect = pixelRect(CGRect(x: -half, y: -half, width: 2 * half, height: 2 * half), scale: s)
        let size = R * 3.2
        let image = bitmap(rect, scale: s) { cg in
            surfaceMark(cg, puff, size: size, s: s, pal: pal)
            cereal(cg, puff, box: puff.boundingBoxOfPath, fs: size, s: s, pal: pal, glaze: nil, seed: seed, wall: 0.05)
        }
        return Art(image: image, rect: rect)
    }

    /// The tablecloth, the bowl and the milk, baked once.
    private static func bakePlate(_ rect: CGRect, scale s: Double, geo: Geometry, pal: Palette, u: Double, seed: UInt64) -> CGImage? {
        bitmap(rect, scale: s) { cg in
            let W = Double(rect.width), H = Double(rect.height)
            // Gingham tablecloth.
            cg.setFillColor(cgc(pal.clothBase))
            cg.fill(rect)
            let check = max(6, 30 * u)
            cg.setFillColor(cgc(pal.clothCheck.alpha(0.20)))
            var x = geo.cx - check * 0.5 - (geo.cx / (2 * check)).rounded(.up) * 2 * check
            while x < W { cg.fill(CGRect(x: x, y: 0, width: check, height: H)); x += 2 * check }
            var y = geo.cy - check * 0.5 - (geo.cy / (2 * check)).rounded(.up) * 2 * check
            while y < H { cg.fill(CGRect(x: 0, y: y, width: W, height: check)); y += 2 * check }
            if let vignette = gradient([RGBA(0, 0, 0, 0), RGBA(0, 0, 0, 0.5)]) {
                let c = CGPoint(x: geo.cx, y: geo.cy)
                let r = max(W, H)
                cg.drawRadialGradient(vignette, startCenter: c, startRadius: r * 0.35, endCenter: c, endRadius: r * 0.8,
                                      options: [.drawsAfterEndLocation])
            }

            // Bowl: shadow on the cloth, the belly below the rim, the glazed lip with a painted band.
            let rimPath = CGPath(ellipseIn: geo.rim, transform: nil)
            let bellyPath = CGPath(ellipseIn: geo.belly, transform: nil)
            // (Soft shadows here are elliptical gradients: a blur over the whole plate costs ~10x more.)
            let shadowBox = geo.belly.offsetBy(dx: 18 * u, dy: 30 * u)
            let reach = 70 * u
            ellipseGradient(cg, shadowBox.insetBy(dx: -reach, dy: -reach),
                            [RGBA(0, 0, 0, 0.72), RGBA(0, 0, 0, 0.72), RGBA(0, 0, 0, 0)],
                            [0, 1 - 2 * reach / (shadowBox.width + 2 * reach), 1])
            cg.saveGState()
            cg.addPath(bellyPath)
            cg.clip()
            linear(cg, [pal.bowl, pal.bowlDeep], from: CGPoint(x: 0, y: geo.belly.midY), to: CGPoint(x: 0, y: geo.belly.maxY))
            cg.restoreGState()

            cg.saveGState()
            cg.addPath(rimPath)
            cg.clip()
            linear(cg, [pal.bowlLight, pal.bowl, pal.bowlDeep],
                   from: CGPoint(x: geo.rim.minX + geo.rim.width * 0.2, y: geo.rim.minY),
                   to: CGPoint(x: geo.rim.maxX - geo.rim.width * 0.2, y: geo.rim.maxY))
            cg.restoreGState()
            let lip = geo.lip
            let band = geo.rim.insetBy(dx: lip * 0.5, dy: lip * 0.5)
            cg.addEllipse(in: band)
            cg.setStrokeColor(cgc(pal.stripe.alpha(0.92)))
            cg.setLineWidth(lip * 0.26)
            cg.strokePath()
            for k in [-1.0, 1.0] {
                cg.addEllipse(in: band.insetBy(dx: k * lip * 0.27, dy: k * lip * 0.27))
                cg.setStrokeColor(cgc(pal.stripe.alpha(0.55)))
                cg.setLineWidth(max(0.5, lip * 0.06))
                cg.strokePath()
            }
            // Glossy glaze highlight along the upper left of the rim.
            let arcT = CGAffineTransform(a: band.width / 2, b: 0, c: 0, d: band.height / 2, tx: band.midX, ty: band.midY)
            let gloss = CGMutablePath()
            gloss.addArc(center: .zero, radius: 1, startAngle: .pi * 1.06, endAngle: .pi * 1.42, clockwise: false, transform: arcT)
            cg.setLineCap(.round)
            for (w, a) in [(0.5, 0.10), (0.3, 0.18), (0.14, 0.5)] {
                cg.addPath(gloss)
                cg.setStrokeColor(cgc(RGBA(1, 1, 1, a)))
                cg.setLineWidth(lip * w)
                cg.strokePath()
            }

            // Inner wall, darker under the lip.
            let wallPath = CGPath(ellipseIn: geo.wall, transform: nil)
            cg.saveGState()
            cg.addPath(wallPath)
            cg.clip()
            linear(cg, [pal.wall.mix(RGBA(1, 1, 1), 0.35), pal.wall, pal.bowl],
                   from: CGPoint(x: 0, y: geo.wall.minY), to: CGPoint(x: 0, y: geo.milk.minY + geo.milk.height * 0.3))
            cg.restoreGState()
            cg.saveGState()
            cg.addPath(wallPath)
            cg.clip()
            edgeShade(cg, geo.wall.offsetBy(dx: 4 * u, dy: 12 * u), band: 22 * u, color: pal.bowlDeep.alpha(0.5))
            cg.restoreGState()

            // Milk: creamy, lighter toward the light, blue-grey where the wall shades it.
            let milkPath = CGPath(ellipseIn: geo.milk, transform: nil)
            let m = geo.milk
            cg.saveGState()
            cg.addPath(milkPath)
            cg.clip()
            if let cream = gradient([pal.milkLight, pal.milk, pal.milk.mix(pal.milkShade, 0.55)], [0, 0.5, 1]) {
                cg.saveGState()
                cg.translateBy(x: m.midX - m.width * 0.14, y: m.minY + m.height * 0.36)
                cg.scaleBy(x: 1, y: m.height / m.width)
                cg.drawRadialGradient(cream, startCenter: .zero, startRadius: 0, endCenter: .zero,
                                      endRadius: m.width * 0.66, options: [.drawsAfterEndLocation])
                cg.restoreGState()
            }
            // Faint cream swirls.
            var rng = SeededRandom(seed, 0x5317)
            cg.setLineCap(.round)
            for i in 0..<5 {
                let rr = 0.30 + 0.13 * Double(i) + rng.range(-0.03, 0.03)
                let a0 = rng.range(0, 2 * .pi), span = rng.range(0.8, 1.6)
                let t = CGAffineTransform(a: m.width / 2 * rr, b: 0, c: 0, d: m.height / 2 * rr,
                                          tx: m.midX + rng.range(-0.04, 0.04) * m.width, ty: m.midY)
                for (w, a) in [(16.0, 0.10), (9.0, 0.14), (4.0, 0.18)] {
                    let arc = CGMutablePath()
                    arc.addArc(center: .zero, radius: 1, startAngle: a0, endAngle: a0 + span, clockwise: false, transform: t)
                    cg.addPath(arc)
                    cg.setStrokeColor(cgc(pal.milkLight.alpha(a)))
                    cg.setLineWidth(max(1, w * u))
                    cg.strokePath()
                }
            }
            cg.restoreGState()
            cg.saveGState()
            cg.addPath(milkPath)
            cg.clip()
            edgeShade(cg, m, band: 18 * u, color: pal.milkShade.alpha(0.75))
            edgeShade(cg, m.offsetBy(dx: 8 * u, dy: 26 * u), band: 40 * u, color: pal.milkDeep.alpha(0.42))
            cg.restoreGState()
            // Meniscus where the milk meets the bowl.
            cg.addEllipse(in: m.insetBy(dx: 1.6 * u, dy: 1.6 * u))
            cg.setStrokeColor(cgc(pal.milkLight.alpha(0.95)))
            cg.setLineWidth(max(0.7, 2.4 * u))
            cg.strokePath()
            cg.addEllipse(in: m.insetBy(dx: -0.6 * u, dy: -0.6 * u))
            cg.setStrokeColor(cgc(pal.bowlDeep.alpha(0.35)))
            cg.setLineWidth(max(0.5, 1.2 * u))
            cg.strokePath()
        }
    }
}
