import SwiftUI
import AppKit
import CoreText

/// Cereal: looking down into a big bowl of milk on a gingham tablecloth. Every word pops up out of
/// the milk letter by letter as puffy toasted cereal (a splash crown, flying droplets and a ring
/// ripple where each letter breaches, the milk running off it as it springs into place). Words
/// that are still to come wait under the surface as faint shapes. While a word is sung the karaoke
/// edge frosts each letter with an album-coloured glaze and makes it hop. At the end of the line a
/// spoon dips in, sweeps along the line in reading order scooping the letters up, and lifts out of
/// frame dripping milk, while loops, flakes and puffs drift around the rim.
///
/// The bowl, the milk and every cereal piece (each glyph toasted, frosted and its milk shadow) are
/// baked once in `prepare`; a frame draws one plate, a few dozen sprites and a handful of batched
/// paths. Everything is closed-form in song time.
struct CerealStyle: LyricStyle {
    // MARK: - Model

    /// One baked cereal letter: a toasted sprite, a frosted sprite and the shadow / milk collar it
    /// leaves on the surface. Rects and the outline are centred on the glyph's box centre.
    struct Sprite: @unchecked Sendable {
        let plain: CGImage?
        let frosted: CGImage?
        let surface: CGImage?
        let rect: CGRect
        let surfaceRect: CGRect
        let path: Path
        let box: CGRect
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
        var capture: Double = 0     // the spoon scoops it
        var pile = CGPoint.zero     // its spot in the spoon, in bowl radii
        var pileRot = 0.0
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
        let plunge, sweepStart, sweepEnd, liftEnd: Double
        let done: Double
        let sx0, sx1: Double        // spoon bowl centre at the start / end of the sweep (from centre x)
        let tilt: Double
        let pileScale: Double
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

    struct Spoon: @unchecked Sendable {
        let bowl, handle, silhouette, pool, rim, shine: Path
        let bx, by, handleWidth: Double
        let angle: Double           // puts the handle toward the lower right
        let extX, extY: Double      // half extents of the rotated bowl
    }

    struct Palette: Sendable {
        let milk, milkLight, milkShade, milkDeep: RGBA
        let toastLight, toast, toastDeep, crust, ink, hint: RGBA
        let glaze, sugar: RGBA
        let bowlLight, bowl, bowlDeep, wall, stripe: RGBA
        let clothBase, clothCheck: RGBA
        let steelLight, steel, steelDark: RGBA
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
            toastLight = RGBA(0.98, 0.76, 0.44)
            toast = RGBA(0.87, 0.55, 0.21)
            toastDeep = RGBA(0.66, 0.36, 0.10)
            crust = RGBA(0.44, 0.21, 0.06)
            ink = RGBA(0.27, 0.12, 0.03)
            hint = RGBA(0.74, 0.58, 0.40).mix(milkShade, 0.25)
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
            steelLight = RGBA(0.97, 0.98, 1.0)
            steel = RGBA(0.70, 0.73, 0.79).mix(bowlBase, 0.06)
            steelDark = RGBA(0.34, 0.37, 0.44)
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
        let spoon: Spoon
        let W, H: Double
        let fontSize, unit: Double
        let exitDistance: Double
        let firstEvent, lastEvent: Double
    }

    static let lead = 0.62          // a word starts to breach this long before it is sung
    static let plungeTime = 0.30
    static let liftTime = 0.62
    static let captureTime = 0.26
    static let handleDir = 0.64     // the spoon handle points this far below the horizontal, to the right

    // MARK: - Prepare

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let layout = EffectBuilder.build(.aurora, tl, env: env,
                                         options: .init(baseSize: 76, wrap: 0.74, lineSpacing: 1.22,
                                                        rounded: true, weight: .heavy),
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

        // Spoon: bowl radii follow the type so a whole line fits in one scoop.
        let bx = 1.85 * fs, by = 1.25 * fs
        let angle = Self.handleDir - .pi
        let extX = sqrt(pow(bx * cos(angle), 2) + pow(by * sin(angle), 2))
        let extY = sqrt(pow(bx * sin(angle), 2) + pow(by * cos(angle), 2))
        let spoon = Self.spoonShape(bx: bx, by: by, angle: angle, extX: extX, extY: extY)

        // Glyphs: the same rounded heavy face EffectBuilder measured with.
        let heavy = NSFont.systemFont(ofSize: fs, weight: .heavy)
        let ns = heavy.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: fs) } ?? heavy
        let baseline = (layout.ascent - layout.descent) / 2
        let bakeScale = min(2.0, 460.0 / max(fs * 1.5, 1))
        var sprites: [Sprite] = []
        var spriteKey: [String: Int] = [:]
        func sprite(_ gid: CGGlyph, _ font: CTFont) -> Int? {
            let key = "\(CTFontCopyPostScriptName(font))#\(gid)"
            if let i = spriteKey[key] { return i >= 0 ? i : nil }
            var flip = CGAffineTransform(scaleX: 1, y: -1)
            guard let raw = CTFontCreatePathForGlyph(font, gid, nil), let g = raw.copy(using: &flip) else {
                spriteKey[key] = -1
                return nil
            }
            let box = g.boundingBoxOfPath
            guard !box.isNull, box.width > 0.5, box.height > 0.5 else {
                spriteKey[key] = -1
                return nil
            }
            sprites.append(Self.bakeLetter(g, box: box, fs: fs, scale: bakeScale, pal: pal,
                                           seed: env.seed &+ UInt64(gid)))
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
                    let runFont = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
                    for i in 0..<n {
                        guard let si = sprite(gids[i], runFont) else { continue }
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
                                        breach: w.start - Self.lead + Double(k) * stagger,
                                        lit: w.start + edge * dur,
                                        phase: rng.range(0, 6.283), word: words.count, order: k,
                                        width: Double(b.width), height: Double(b.height)))
                }
                words.append(Word(start: w.start, end: w.end, width: w.width, left: w.x, cy: rowY))
            }
            guard !glyphs.isEmpty else { continue }

            // Exit: the spoon sweeps the line in reading order once it has been sung, finishing before
            // the next line takes over (or a couple of seconds after the last word in a long gap).
            let firstBreach = glyphs.map(\.breach).min() ?? line.start
            let lastBreach = glyphs.map(\.breach).max() ?? line.start
            let lastEnd = line.lastWordEnd
            let left = glyphs.map { $0.cx - $0.width / 2 }.min() ?? 0
            let right = glyphs.map { $0.cx + $0.width / 2 }.max() ?? 0
            var sweepEnd: Double
            if li + 1 < layout.lines.count {
                let next = layout.lines[li + 1]
                let nextStart = min(next.start, next.words.first?.start ?? next.start)
                sweepEnd = min(max(lastEnd + 0.15, min(nextStart - 0.95, lastEnd + 2.6)), nextStart - 0.05)
            } else {
                sweepEnd = lastEnd + 1.5
            }
            sweepEnd = max(sweepEnd, lastBreach + 0.75)
            let sweepDur = min(max(0.36 + 0.5 * (right - left) / (0.74 * W), 0.42), 0.88)
            let sweepStart = sweepEnd - sweepDur
            let sx0 = left - 0.35 * extX, sx1 = right - 0.05 * extX
            for i in glyphs.indices {
                let f = clamp01((glyphs[i].cx - 0.95 * extX - sx0) / max(sx1 - sx0, 1))
                let swept = sweepStart + acos(1 - 2 * f) / .pi * sweepDur
                // A word still being sung (say on a second row) hops in once it is done.
                glyphs[i].capture = min(max(swept, words[glyphs[i].word].end + 0.04), sweepEnd + 0.12)
            }
            // Pile the letters into the spoon in capture order (a sunflower spiral fills the bowl).
            let order = glyphs.indices.sorted { glyphs[$0].capture < glyphs[$1].capture }
            let n = Double(order.count)
            for (k, gi) in order.enumerated() {
                var rng = SeededRandom(env.seed, UInt64(li &* 4099 &+ gi &* 13 &+ 0x5B00))
                let r = sqrt((Double(k) + 0.5) / n) * 0.62
                let a = Double(k) * 2.39996 + Double(li)
                glyphs[gi].pile = CGPoint(x: r * cos(a), y: r * sin(a))
                glyphs[gi].pileRot = rng.range(-0.5, 0.5)
            }
            let avgArea = glyphs.reduce(0.0) { $0 + $1.width * $1.height } / n
            let pileArea = Double.pi * (0.62 * 0.95 * bx) * (0.62 * 0.9 * by)
            let pileScale = min(0.6, max(0.26, sqrt(pileArea * 0.95 / (n * max(avgArea, 1)))))
            var tiltRng = SeededRandom(env.seed, UInt64(li &* 31 &+ 0x7117))
            let liftEnd = sweepEnd + Self.liftTime
            let done = env.reduceMotion ? sweepStart + 0.6 : liftEnd + 0.95
            lines.append(Line(words: words, glyphs: glyphs, enter: firstBreach - 0.45,
                              plunge: sweepStart - Self.plungeTime, sweepStart: sweepStart, sweepEnd: sweepEnd,
                              liftEnd: liftEnd, done: done, sx0: sx0, sx1: sx1,
                              tilt: tiltRng.range(-0.08, 0.08), pileScale: pileScale))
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
                        plate: plate, plateRect: plateRect, palette: pal, geo: geo, spoon: spoon,
                        W: W, H: H, fontSize: fs, unit: u,
                        exitDistance: (availH * 0.5 + 2.4 * by) / sin(Self.handleDir),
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
        var x, y, rot, scale, alpha, frost, coat, lift: Double
        var sx, sy, salpha: Double
        var capture: Double
    }

    struct SpoonPose {
        var c: CGPoint
        var twist, scale, alpha, height, submerge, speed: Double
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

        if !rm {
            var rings: [Ring] = []
            ambientRings(p, t: t, into: &rings)
            for j in onStage { lineRings(p.lines[j], p: p, t: t, lowPower: env.lowPower, into: &rings) }
            drawRings(&ctx, rings, p: p)
        }
        drawFloaters(&ctx, p, t: t, rm: rm)

        var images = ImageCache(count: p.sprites.count * 3)
        for j in onStage { drawLine(&ctx, p.lines[j], p: p, t: t, env: env, images: &images) }
        if !rm {
            for j in onStage { drawSpoon(&ctx, p.lines[j], p: p, t: t, env: env, images: &images) }
        }
    }

    private static func lastIndex(_ starts: [Double], atOrBefore t: Double) -> Int {
        var lo = 0, hi = starts.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if starts[mid] <= t { lo = mid + 1 } else { hi = mid }
        }
        return lo - 1
    }

    @inline(__always) private static func rotate(_ v: CGPoint, by a: Double) -> CGPoint {
        let c = cos(a), s = sin(a)
        return CGPoint(x: v.x * c - v.y * s, y: v.x * s + v.y * c)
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

    @MainActor
    private static func drawFloaters(_ ctx: inout GraphicsContext, _ p: Prepared, t: Double, rm: Bool) {
        var resolved = [GraphicsContext.ResolvedImage?](repeating: nil, count: p.arts.count)
        for f in p.floaters {
            let art = p.arts[f.art]
            guard let cg = art.image else { continue }
            if resolved[f.art] == nil { resolved[f.art] = ctx.resolve(Image(decorative: cg, scale: 1)) }
            guard let img = resolved[f.art] else { continue }
            let c = floaterCenter(f, p, t: rm ? 0 : t)
            var g = ctx
            g.translateBy(x: c.x, y: c.y)
            // Pieces rock rather than spin, so their baked shadows keep falling to the lower right.
            g.rotate(by: .radians(rm ? 0 : sin(t * 0.37 * f.wobble + f.phase) * 0.32))
            g.scaleBy(x: f.scale, y: f.scale)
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
        let fs = p.fontSize, geo = p.geo, S = p.spoon
        for g in L.glyphs {
            let a = t - g.breach
            guard a > 0 else { continue }
            let base = CGPoint(x: geo.cx + g.cx, y: geo.cy + g.cy + g.height * 0.22)
            if a < 1.0 {
                let k = a / 1.0
                rings.append(Ring(c: base, r: g.width * 0.45 + 0.9 * fs * Ease.outCubic(k), a: 0.5 * pow(1 - k, 1.4)))
            }
            let h = t - g.lit - 0.30
            if h > 0, h < 0.85, t < g.capture {
                let k = h / 0.85
                rings.append(Ring(c: base, r: g.width * 0.40 + 0.5 * fs * Ease.outCubic(k), a: 0.55 * pow(1 - k, 1.6)))
            }
        }
        // The spoon: a splash ring where it dips in, a wake along the sweep, one where it lifts out.
        let a0 = t - L.sweepStart
        if a0 > 0, a0 < 1.3 {
            let k = a0 / 1.3
            rings.append(Ring(c: CGPoint(x: geo.cx + L.sx0, y: geo.cy), r: S.extX * 0.8 + 1.3 * fs * Ease.outCubic(k),
                              a: 0.85 * pow(1 - k, 1.5)))
        }
        let step = lowPower ? 0.24 : 0.16
        var k = 1
        while true {
            let tk = L.sweepStart + Double(k) * step
            guard tk < L.sweepEnd, tk < t else { break }
            let a = t - tk
            if a < 0.8, let sp = spoonPose(L, p: p, t: tk) {
                let q = a / 0.8
                rings.append(Ring(c: sp.c, r: S.extX * 0.72 + 0.5 * fs * Ease.outCubic(q), a: 0.28 * pow(1 - q, 1.5)))
            }
            k += 1
        }
        let a1 = t - L.sweepEnd
        if a1 > 0, a1 < 1.2 {
            let q = a1 / 1.2
            rings.append(Ring(c: CGPoint(x: geo.cx + L.sx1, y: geo.cy), r: S.extX * 0.85 + 1.1 * fs * Ease.outCubic(q),
                              a: 0.7 * pow(1 - q, 1.5)))
        }
        for d in 0..<3 {
            guard let drip = drip(L, p: p, index: d) else { continue }
            let a = t - drip.land
            if a > 0, a < 0.8 {
                let q = a / 0.8
                rings.append(Ring(c: drip.to, r: 0.08 * fs + 0.5 * fs * Ease.outCubic(q), a: 0.6 * pow(1 - q, 1.5)))
            }
        }
    }

    @MainActor
    private static func drawRings(_ ctx: inout GraphicsContext, _ rings: [Ring], p: Prepared) {
        guard !rings.isEmpty else { return }
        // Fading rings share a stroke per alpha band: a lit crest and a shaded trough just inside it.
        let n = 6
        var crest = [Path](repeating: Path(), count: n)
        var trough = [Path](repeating: Path(), count: n)
        let persp = p.geo.persp
        let w = max(0.7, 2.0 * p.unit)
        for r in rings where r.a > 0.02 {
            let b = min(n - 1, Int(r.a * Double(n)))
            let rect = CGRect(x: r.c.x - r.r, y: r.c.y - r.r * persp, width: 2 * r.r, height: 2 * r.r * persp)
            crest[b].addEllipse(in: rect)
            trough[b].addEllipse(in: rect.insetBy(dx: w * 1.2, dy: w * 1.2 * persp).offsetBy(dx: 0, dy: w * 0.7))
        }
        for b in 0..<n where !crest[b].isEmpty {
            let a = (Double(b) + 0.5) / Double(n)
            ctx.stroke(trough[b], with: .color(p.palette.milkDeep.alpha(0.36 * a).color), lineWidth: w * 0.8)
            ctx.stroke(crest[b], with: .color(p.palette.milkLight.alpha(min(1, 1.2 * a)).color), lineWidth: w * 0.75)
        }
    }

    // MARK: - Letters

    static func hopCurve(_ a: Double) -> Double {
        guard a > 0, a < 0.42 else { return 0 }
        if a < 0.30 { return sin(.pi * a / 0.30) }
        return -0.18 * sin(.pi * (a - 0.30) / 0.12)   // a little dunk on landing
    }

    private static func pose(_ g: Glyph, _ L: Line, p: Prepared, t: Double, rm: Bool) -> Pose? {
        let age = t - g.breach
        guard age >= 0 else { return nil }
        let fs = p.fontSize, u = p.unit
        let w = L.words[g.word]
        let restX = p.geo.cx + g.cx, restY = p.geo.cy + g.cy
        let side: Double = g.order % 2 == 0 ? -1 : 1
        let rise: Double, appear: Double, settle: Double
        if rm {
            rise = smoothstep(0, 0.4, age); appear = rise; settle = 0
        } else {
            rise = Ease.spring(age, response: 0.46, damping: 0.48)
            appear = smoothstep(0, 0.09, age)
            settle = smoothstep(0.12, 0.9, age)
        }
        let bobY = sin(t * 1.3 + g.phase) * 2.4 * u * settle
        let bobX = sin(t * 0.73 + g.phase * 1.7) * 1.3 * u * settle
        var rot = rm ? 0 : (1 - min(1, rise)) * 0.3 * side + sin(t * 0.95 + g.phase * 2.3) * 0.05 * settle
        var scale = rm ? 0.94 + 0.06 * rise : 0.45 + 0.55 * rise
        let glow = smoothstep(w.start - 0.08, w.start + 0.14, t) * (1 - smoothstep(w.end, w.end + 0.4, t))
        let hop = rm ? 0 : hopCurve(t - g.lit)
        let lift = (0.07 * glow + 0.17 * hop) * fs
        rot += hop * 0.12 * side
        scale *= 1 + 0.07 * glow
        let x = restX + bobX
        var y = restY + (1 - rise) * (rm ? 0.10 : 0.34) * fs + bobY - lift
        let progress = t <= w.start ? 0 : clamp01((t - w.start) / max(w.end - w.start, 0.1))
        let f = 0.1 * fs
        let edge = -f + (w.width + 2 * f) * progress
        let frost = progress > 0 ? smoothstep(g.x0 - f, g.x0 + f, edge) : 0
        let coat = rm ? 0 : 1 - smoothstep(0, 0.42, age)
        var alpha = appear
        if rm {
            let fade = 1 - smoothstep(L.sweepStart, L.sweepStart + 0.5, t)
            alpha *= fade
            y += (1 - fade) * 0.12 * fs
        }
        let capture = rm ? 0 : Ease.inOutCubic(clamp01((t - g.capture) / captureTime))
        let lifted = min(1, max(lift, 0) / (0.15 * fs))
        let sAlpha = appear * (1 - capture) * (1 - 0.75 * lifted) * (rm ? alpha : 1)
        return Pose(x: x, y: y, rot: rot, scale: scale, alpha: alpha, frost: frost, coat: coat, lift: lift,
                    sx: x + max(lift, 0) * 0.15, sy: restY + bobY * 0.6 + max(lift, 0) * 0.2,
                    salpha: sAlpha, capture: capture)
    }

    @MainActor
    private static func drawLetter(_ ctx: inout GraphicsContext, sprite si: Int, x: Double, y: Double, rot: Double,
                                   scale: Double, alpha: Double, frost: Double, coat: Double,
                                   p: Prepared, images: inout ImageCache) {
        guard alpha > 0.003 else { return }
        let sp = p.sprites[si]
        var g = ctx
        g.translateBy(x: x, y: y)
        if rot != 0 { g.rotate(by: .radians(rot)) }
        g.scaleBy(x: scale, y: scale)
        if frost < 0.995, let img = images.get(si * 3, sp.plain, in: ctx) {
            g.opacity = alpha
            g.draw(img, in: sp.rect)
        }
        if frost > 0.005, let img = images.get(si * 3 + 1, sp.frosted, in: ctx) {
            g.opacity = alpha * frost
            g.draw(img, in: sp.rect)
        }
        if coat > 0.01 {
            // Milk still running off the letter: a film that clears from the top down.
            g.opacity = alpha
            let h = sp.box.height / 2
            let milk = p.palette.milkLight
            g.fill(sp.path, with: .linearGradient(Gradient(colors: [milk.alpha(coat * coat * 0.92).color,
                                                                    milk.alpha(sqrt(coat) * 0.96).color]),
                                                  startPoint: CGPoint(x: 0, y: -h), endPoint: CGPoint(x: 0, y: h)))
        }
    }

    @MainActor
    private static func drawLine(_ ctx: inout GraphicsContext, _ L: Line, p: Prepared, t: Double,
                                 env: StyleEnvironment, images: inout ImageCache) {
        let rm = env.reduceMotion
        let pal = p.palette, fs = p.fontSize, u = p.unit, geo = p.geo

        // 1. Words still to come wait under the surface as faint shapes.
        let hintIn = smoothstep(L.enter, L.enter + 0.45, t)
        if hintIn > 0.01 {
            var hint = Path()
            for g in L.glyphs where t < g.breach {
                let wob = rm ? 0 : sin(t * 1.7 + g.phase) * 1.5 * u
                hint.addPath(p.sprites[g.sprite].path,
                             transform: CGAffineTransform(a: 0.93, b: 0, c: 0, d: 0.93,
                                                          tx: geo.cx + g.cx + wob, ty: geo.cy + g.cy + 0.09 * fs))
            }
            if !hint.isEmpty {
                // Twice, a little apart, so the shapes look soft under the milk.
                let c = pal.hint.alpha(0.11 * hintIn).color
                ctx.fill(hint.offsetBy(dx: -1.2 * u, dy: -0.8 * u), with: .color(c))
                ctx.fill(hint.offsetBy(dx: 1.2 * u, dy: 0.8 * u), with: .color(c))
            }
        }

        // 2. A glow of the highlight colour in the milk under the word being sung.
        for w in L.words {
            let glow = smoothstep(w.start - 0.08, w.start + 0.14, t) * (1 - smoothstep(w.end, w.end + 0.4, t))
            guard glow > 0.01 else { continue }
            let rx = w.width * 0.55 + 0.45 * fs
            var g = ctx
            g.translateBy(x: geo.cx + w.left + w.width / 2, y: geo.cy + w.cy + 0.12 * fs)
            g.scaleBy(x: 1, y: max(geo.persp, 0.55))
            g.fill(Path(ellipseIn: CGRect(x: -rx, y: -rx, width: 2 * rx, height: 2 * rx)),
                   with: .radialGradient(Gradient(colors: [pal.glaze.alpha(0.34 * glow).color, pal.glaze.alpha(0).color]),
                                         center: .zero, startRadius: 0, endRadius: rx))
        }

        var poses: [(Int, Pose)] = []
        poses.reserveCapacity(L.glyphs.count)
        for (i, g) in L.glyphs.enumerated() {
            if let ps = pose(g, L, p: p, t: t, rm: rm), ps.alpha > 0.003 || ps.salpha > 0.003 { poses.append((i, ps)) }
        }
        guard !poses.isEmpty else { return }

        // 3. Shadows and milk collars on the surface.
        for (i, ps) in poses where ps.salpha > 0.01 {
            let si = L.glyphs[i].sprite
            guard let img = images.get(si * 3 + 2, p.sprites[si].surface, in: ctx) else { continue }
            var g = ctx
            g.translateBy(x: ps.sx, y: ps.sy)
            g.opacity = ps.salpha
            g.draw(img, in: p.sprites[si].surfaceRect)
        }

        // 4. The cereal letters (scooped ones are drawn with the spoon).
        for (i, ps) in poses where ps.capture <= 0 {
            drawLetter(&ctx, sprite: L.glyphs[i].sprite, x: ps.x, y: ps.y, rot: ps.rot, scale: ps.scale,
                       alpha: ps.alpha, frost: ps.frost, coat: ps.coat, p: p, images: &images)
        }

        // 5. Splash crowns: a ring of milk thrown up where each letter breaks the surface, then droplets.
        guard !rm else { return }
        var drops = Path()
        let perLetter = env.lowPower ? 4 : 7
        for (i, _) in poses {
            let g = L.glyphs[i]
            let a = t - g.breach
            guard a < 0.56 else { continue }
            let baseX = geo.cx + g.cx, baseY = geo.cy + g.cy + g.height * 0.24
            if a < 0.2 {
                // The crown: a thin sheet of milk thrown up round the letter, breaking into points.
                let k = a / 0.2
                let rx = g.width * 0.46 + 0.32 * fs * Ease.outCubic(k)
                let crown = Path(ellipseIn: CGRect(x: baseX - rx, y: baseY - rx * geo.persp - 0.07 * fs * k,
                                                   width: 2 * rx, height: 2 * rx * geo.persp))
                let width = 0.034 * fs * (1 - k) + 0.008 * fs
                let dash = StrokeStyle(lineWidth: width, lineCap: .round, dash: [0.025 * fs, 0.06 * fs], dashPhase: Double(i) * 0.03 * fs)
                ctx.stroke(crown.offsetBy(dx: 0, dy: width * 0.6), with: .color(pal.milkDeep.alpha(0.20 * (1 - k)).color), style: dash)
                ctx.stroke(crown, with: .color(pal.milkLight.alpha(0.9 * (1 - k * k)).color), style: dash)
            }
            for k in 0..<perLetter {
                let (h1, h2, h3) = hash3(i, k, Int(L.enter * 16), 0xC3EA1)
                let th = (Double(k) + 0.6 * h1) / Double(perLetter) * 2 * .pi
                let r = g.width * 0.42 + 0.06 * fs + (0.9 + 0.8 * h2) * fs * a
                let z = (1.45 + 0.7 * h3) * fs * a - 5.6 * fs * a * a
                guard z > -0.03 * fs else { continue }
                let rad = (0.026 + 0.02 * h3) * fs * (1 - 0.55 * a / 0.56)
                let dx = cos(th) * r, dy = sin(th) * r * geo.persp - max(z, 0)
                drops.addEllipse(in: CGRect(x: baseX + dx - rad, y: baseY + dy - rad, width: 2 * rad, height: 2 * rad))
            }
        }
        if !drops.isEmpty {
            ctx.fill(drops.offsetBy(dx: 0.3 * u, dy: 1.0 * u), with: .color(pal.milkDeep.alpha(0.38).color))
            ctx.fill(drops, with: .color(pal.milkLight.color))
        }
    }

    // MARK: - Spoon

    private static func spoonPose(_ L: Line, p: Prepared, t: Double) -> SpoonPose? {
        guard t >= L.plunge, t <= L.liftEnd else { return nil }
        let geo = p.geo, S = p.spoon
        if t < L.sweepStart {
            // Dipping in from above: big and high, shrinking onto the milk.
            let k = clamp01((t - L.plunge) / max(L.sweepStart - L.plunge, 0.01))
            let e = Ease.outCubic(k)
            let c = CGPoint(x: geo.cx + L.sx0 - (1 - e) * 0.45 * S.bx, y: geo.cy - (1 - e) * 0.55 * S.by)
            return SpoonPose(c: c, twist: -(1 - e) * 0.16, scale: 1 + 0.45 * (1 - e), alpha: smoothstep(0, 0.35, k),
                             height: 1 - e, submerge: smoothstep(0.65, 1, k), speed: 0)
        }
        if t < L.sweepEnd {
            let k = (t - L.sweepStart) / max(L.sweepEnd - L.sweepStart, 0.01)
            let f = 0.5 - 0.5 * cos(.pi * k)
            let c = CGPoint(x: geo.cx + L.sx0 + (L.sx1 - L.sx0) * f, y: geo.cy + sin(.pi * k) * 0.10 * S.by)
            return SpoonPose(c: c, twist: sin(.pi * k) * 0.07, scale: 1, alpha: 1, height: 0, submerge: 1,
                             speed: sin(.pi * k))
        }
        // Lifting out toward the eater: up (bigger), along the handle and out of frame.
        let k = clamp01((t - L.sweepEnd) / liftTime)
        let e = k * k * (1.7 - 0.7 * k)
        let d = p.exitDistance * e
        let c = CGPoint(x: geo.cx + L.sx1 + cos(handleDir) * d, y: geo.cy + sin(handleDir) * d - sin(.pi * min(1, k * 1.6)) * 0.25 * S.by)
        return SpoonPose(c: c, twist: 0.22 * e, scale: 1 + 0.55 * smoothstep(0, 1, k),
                         alpha: 1 - smoothstep(0.80, 1, k), height: smoothstep(0, 0.5, k),
                         submerge: 1 - smoothstep(0, 0.28, k), speed: 0)
    }

    private static func shadowOffset(_ height: Double, _ p: Prepared) -> CGPoint {
        let k = (0.10 + 0.85 * height) * p.spoon.by
        return CGPoint(x: k * 0.55, y: k)
    }

    struct Drip { let release: Double; let land: Double; let from: CGPoint; let to: CGPoint }

    private static func drip(_ L: Line, p: Prepared, index d: Int) -> Drip? {
        let td = L.sweepEnd + 0.06 + 0.13 * Double(d)
        guard let sp = spoonPose(L, p: p, t: td) else { return nil }
        let S = p.spoon
        let angle = S.angle + L.tilt + sp.twist
        let down = rotate(CGPoint(x: 0, y: 1), by: -angle)
        let spread = (Double(d) - 1) * 0.35
        let local = CGPoint(x: down.x * S.bx * 0.82 - down.y * spread * S.bx,
                            y: down.y * S.by * 0.82 + down.x * spread * S.by)
        let w = rotate(local, by: angle)
        let from = CGPoint(x: sp.c.x + w.x * sp.scale, y: sp.c.y + w.y * sp.scale)
        let off = shadowOffset(sp.height, p)
        return Drip(release: td, land: td + 0.26, from: from,
                    to: CGPoint(x: from.x + off.x, y: from.y + off.y + 0.2 * S.by))
    }

    @MainActor
    private static func drawSpoon(_ ctx: inout GraphicsContext, _ L: Line, p: Prepared, t: Double,
                                  env: StyleEnvironment, images: inout ImageCache) {
        let pal = p.palette, S = p.spoon, u = p.unit, fs = p.fontSize

        // Drips falling back from the lifted spoon.
        var drops = Path()
        for d in 0..<3 {
            guard let drip = drip(L, p: p, index: d) else { continue }
            let a = (t - drip.release) / (drip.land - drip.release)
            guard a >= 0, a < 1 else { continue }
            let e = a * a
            let x = drip.from.x + (drip.to.x - drip.from.x) * e
            let y = drip.from.y + (drip.to.y - drip.from.y) * e
            let r = 0.04 * fs
            drops.addEllipse(in: CGRect(x: x - r * 0.8, y: y - r * 1.25, width: r * 1.6, height: r * 2.5))
        }

        guard let pose = spoonPose(L, p: p, t: t) else {
            if !drops.isEmpty {
                ctx.fill(drops.offsetBy(dx: 0.5 * u, dy: 1.5 * u), with: .color(pal.milkDeep.alpha(0.5).color))
                ctx.fill(drops, with: .color(pal.milkLight.color))
            }
            return
        }
        let angle = S.angle + L.tilt + pose.twist

        // Shadow on the milk: further off and fainter the higher the spoon is.
        let off = shadowOffset(pose.height, p)
        var sh = ctx
        sh.translateBy(x: pose.c.x + off.x, y: pose.c.y + off.y)
        sh.rotate(by: .radians(angle))
        sh.scaleBy(x: pose.scale, y: pose.scale)
        sh.opacity = pose.alpha * (0.30 - 0.15 * pose.height)
        sh.fill(S.silhouette, with: .color(pal.milkDeep.color))

        // Bow wave pushed ahead of the bowl while it sweeps.
        if pose.speed > 0.02 {
            var crest = Path(), trough = Path()
            for k in 0...14 {
                let phi = -1.2 + 2.4 * Double(k) / 14
                let a = CGPoint(x: pose.c.x + cos(phi) * S.extX * 1.04, y: pose.c.y + sin(phi) * S.extY * 1.02)
                let b = CGPoint(x: pose.c.x + cos(phi) * (S.extX * 1.04 + 3.5 * u), y: pose.c.y + sin(phi) * (S.extY * 1.02 + 3.5 * u))
                if k == 0 { crest.move(to: a); trough.move(to: b) } else { crest.addLine(to: a); trough.addLine(to: b) }
            }
            ctx.stroke(trough, with: .color(pal.milkDeep.alpha(0.38 * pose.speed).color),
                       style: StrokeStyle(lineWidth: max(1, 2.6 * u), lineCap: .round))
            ctx.stroke(crest, with: .color(pal.milkLight.alpha(pose.speed).color),
                       style: StrokeStyle(lineWidth: max(1, 4.0 * u), lineCap: .round))
        }

        var g = ctx
        g.translateBy(x: pose.c.x, y: pose.c.y)
        g.rotate(by: .radians(angle))
        g.scaleBy(x: pose.scale, y: pose.scale)
        g.opacity = pose.alpha
        let hw = S.handleWidth
        g.fill(S.handle, with: .linearGradient(Gradient(stops: [
            .init(color: pal.steelDark.color, location: 0),
            .init(color: pal.steelLight.color, location: 0.36),
            .init(color: pal.steel.color, location: 0.68),
            .init(color: pal.steelDark.color, location: 1)]),
            startPoint: CGPoint(x: 0, y: -hw), endPoint: CGPoint(x: 0, y: hw)))
        // The bowl is concave, so the side facing away from the light is the bright one.
        let toLight = rotate(CGPoint(x: -0.7071, y: -0.7071), by: -angle)
        g.fill(S.bowl, with: .linearGradient(Gradient(colors: [pal.steelDark.color, pal.steel.color, pal.steelLight.color]),
                                             startPoint: CGPoint(x: toLight.x * S.bx, y: toLight.y * S.by),
                                             endPoint: CGPoint(x: -toLight.x * S.bx, y: -toLight.y * S.by)))
        g.stroke(S.rim, with: .color(pal.steelLight.alpha(0.95).color), lineWidth: max(1, 2.6 * u))
        g.fill(S.shine, with: .color(RGBA(1, 1, 1, 0.6).color))
        if pose.submerge > 0.01 {
            g.fill(S.bowl, with: .color(pal.milk.alpha(0.6 * pose.submerge).color))
        }
        let pool = t >= L.sweepStart ? 1 - pose.submerge : 0
        if pool > 0.01 {
            g.opacity = pose.alpha * pool
            g.fill(S.pool, with: .linearGradient(Gradient(colors: [pal.milkLight.color, pal.milk.color, pal.milkShade.color]),
                                                 startPoint: CGPoint(x: -toLight.x * S.bx * 0.7, y: -toLight.y * S.by * 0.7),
                                                 endPoint: CGPoint(x: toLight.x * S.bx * 0.7, y: toLight.y * S.by * 0.7)))
            g.opacity = pose.alpha
        }

        // Letters sliding into the spoon and riding in it.
        for gl in L.glyphs where t >= gl.capture {
            guard let fp = Self.pose(gl, L, p: p, t: t, rm: false) else { continue }
            let cap = fp.capture
            let local = CGPoint(x: gl.pile.x * S.bx * 0.95, y: gl.pile.y * S.by * 0.9)
            let wv = rotate(local, by: angle)
            let tx = pose.c.x + wv.x * pose.scale, ty = pose.c.y + wv.y * pose.scale
            let arc = sin(.pi * cap) * 0.28 * fs
            drawLetter(&ctx, sprite: gl.sprite,
                       x: fp.x + (tx - fp.x) * cap, y: fp.y + (ty - fp.y) * cap - arc,
                       rot: fp.rot + (gl.pileRot + pose.twist - fp.rot) * cap,
                       scale: fp.scale + (L.pileScale * pose.scale - fp.scale) * cap,
                       alpha: pose.alpha * fp.alpha, frost: fp.frost, coat: 0, p: p, images: &images)
        }

        if !drops.isEmpty {
            ctx.fill(drops.offsetBy(dx: 0.5 * u, dy: 1.5 * u), with: .color(pal.milkDeep.alpha(0.5).color))
            ctx.fill(drops, with: .color(pal.milkLight.color))
        }
    }

    private static func spoonShape(bx: Double, by: Double, angle: Double, extX: Double, extY: Double) -> Spoon {
        // Bowl: an oval a little broader toward the tip (+x), narrowing into the neck (-x).
        var bowl = Path()
        bowl.move(to: CGPoint(x: bx, y: 0))
        bowl.addCurve(to: CGPoint(x: 0, y: by), control1: CGPoint(x: bx, y: by * 0.58), control2: CGPoint(x: bx * 0.56, y: by))
        bowl.addCurve(to: CGPoint(x: -bx, y: 0), control1: CGPoint(x: -bx * 0.52, y: by), control2: CGPoint(x: -bx, y: by * 0.44))
        bowl.addCurve(to: CGPoint(x: 0, y: -by), control1: CGPoint(x: -bx, y: -by * 0.44), control2: CGPoint(x: -bx * 0.52, y: -by))
        bowl.addCurve(to: CGPoint(x: bx, y: 0), control1: CGPoint(x: bx * 0.56, y: -by), control2: CGPoint(x: bx, y: -by * 0.58))
        bowl.closeSubpath()
        // Handle: a narrow neck, then a long gently widening stem running out of frame.
        let hw0 = 0.22 * by, hw1 = 0.12 * by, hw2 = 0.21 * by
        let neck = -bx * 1.32, end = -bx * 10.5
        var handle = Path()
        handle.move(to: CGPoint(x: -bx * 0.78, y: -hw0))
        handle.addCurve(to: CGPoint(x: neck, y: -hw1), control1: CGPoint(x: -bx * 1.0, y: -hw0 * 0.8), control2: CGPoint(x: -bx * 1.15, y: -hw1))
        handle.addLine(to: CGPoint(x: end, y: -hw2))
        handle.addQuadCurve(to: CGPoint(x: end, y: hw2), control: CGPoint(x: end - hw2 * 2, y: 0))
        handle.addLine(to: CGPoint(x: neck, y: hw1))
        handle.addCurve(to: CGPoint(x: -bx * 0.78, y: hw0), control1: CGPoint(x: -bx * 1.15, y: hw1), control2: CGPoint(x: -bx * 1.0, y: hw0 * 0.8))
        handle.closeSubpath()
        var silhouette = handle
        silhouette.addPath(bowl)
        let pool = bowl.applying(CGAffineTransform(a: 0.80, b: 0, c: 0, d: 0.74, tx: 0.05 * bx, ty: 0))
        let rim = bowl.applying(CGAffineTransform(a: 0.93, b: 0, c: 0, d: 0.91, tx: 0.02 * bx, ty: 0))
        var shine = Path()
        shine.addEllipse(in: CGRect(x: -0.24 * bx, y: -0.075 * by, width: 0.48 * bx, height: 0.15 * by))
        shine = shine.applying(CGAffineTransform(rotationAngle: 0.42).concatenating(CGAffineTransform(translationX: 0.38 * bx, y: -0.50 * by)))
        return Spoon(bowl: bowl, handle: handle, silhouette: silhouette, pool: pool, rim: rim, shine: shine,
                     bx: bx, by: by, handleWidth: hw2, angle: angle, extX: extX, extY: extY)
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

    private static func bakeLetter(_ g: CGPath, box: CGRect, fs: Double, scale s: Double, pal: Palette, seed: UInt64) -> Sprite {
        let c = CGPoint(x: box.midX, y: box.midY)
        let rect = pixelRect(box.insetBy(dx: -0.10 * fs, dy: -0.10 * fs).offsetBy(dx: 0.01 * fs, dy: 0.035 * fs), scale: s)
        let srect = pixelRect(box.insetBy(dx: -0.24 * fs, dy: -0.24 * fs).offsetBy(dx: 0.04 * fs, dy: 0.06 * fs), scale: 1)
        let plain = bitmap(rect, scale: s) { cg in
            cereal(cg, g, box: box, fs: fs, s: s, pal: pal, glaze: nil, seed: seed)
        }
        let frosted = bitmap(rect, scale: s) { cg in
            cereal(cg, g, box: box, fs: fs, s: s, pal: pal, glaze: pal.glaze, seed: seed)
        }
        let surface = bitmap(srect, scale: 1) { cg in
            surfaceMark(cg, g, size: fs, s: 1, pal: pal)
        }
        return Sprite(plain: plain, frosted: frosted, surface: surface,
                      rect: rect.offsetBy(dx: -c.x, dy: -c.y), surfaceRect: srect.offsetBy(dx: -c.x, dy: -c.y),
                      path: Path(g).offsetBy(dx: -c.x, dy: -c.y), box: box)
    }

    /// A puffy toasted piece of cereal in the shape of `g`: a toasted side wall, a golden body that is
    /// darker toward its edges, a lit rim, specks and a sheen. With `glaze` it is sugar-frosted.
    private static func cereal(_ cg: CGContext, _ g: CGPath, box: CGRect, fs: Double, s: Double, pal: Palette,
                               glaze: RGBA?, seed: UInt64, wall: Double = 0.065) {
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
        if let sheen = gradient([RGBA(1, 1, 1, glaze == nil ? 0.42 : 0.7), RGBA(1, 1, 1, 0)]) {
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
            let sparkles = max(1, Int(area * 3))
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
        cg.setStrokeColor(cgc(pal.ink.alpha(0.72)))
        cg.setLineWidth(max(0.6, 0.02 * fs))
        cg.setLineJoin(.round)
        cg.strokePath()
    }

    /// What a piece leaves on the milk: a soft shadow to the lower right and a bright milk collar.
    private static func surfaceMark(_ cg: CGContext, _ g: CGPath, size: Double, s: Double, pal: Palette) {
        dropShadow(cg, g, dx: 0.05 * size, dy: 0.10 * size, blur: 0.07 * size, color: pal.milkDeep.alpha(0.6), s: s)
        cg.saveGState()
        setShadow(cg, dx: 0, dy: 0, blur: 0.035 * size, color: pal.milkLight, s: s)
        cg.addPath(g)
        cg.setLineWidth(0.07 * size)
        cg.setLineJoin(.round)
        cg.setStrokeColor(cgc(pal.milkLight.alpha(0.9)))
        cg.strokePath()
        cg.restoreGState()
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
