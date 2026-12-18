import SwiftUI
import AppKit

/// Constellation: every lyric line is traced across the sky as a constellation. Its stars show as
/// faint points as the line approaches; each word ignites its star with a brief flare, its name
/// appears beside it like a star-chart label, and a fine line links it to the previous star. When
/// the line is over the figure dims and drifts away. A sparse, still starfield sits behind.
///
/// Pure function of song time: layout happens once in prepare(); flares, line draws and fades are
/// closed-form in t, and demand() lets the stage sleep between words.
struct ConstellationStyle: LyricStyle {
    struct Star: Sendable {
        let word: LyricWord
        let p: CGPoint
        let labelAbove: Bool
        let labelScale: Double
        let size: Double
    }
    struct Figure: Sendable {
        let start: Double        // line start
        var end: Double
        var leave: Double
        let stars: [Star]
        let drift: CGVector      // where it drifts while fading out
    }
    struct Speck: Sendable { let p: CGPoint; let r: Double; let phase: Double; let tint: Double }
    struct Meteor: Sendable { let time: Double; let start: CGPoint; let drift: CGPoint }
    struct Prepared: Sendable {
        let figures: [Figure]
        let specks: [Speck]
        let dustPlate: CGImage?
        let dustForeground: Path
        let galaxyPlate: CGImage?
        let nebula: CGImage?
        let meteors: [Meteor]
        let fontSize: Double
        let font: Font
        let unit: Double
        let starts: [Double]
        let schedule: PhoneKit.Schedule
        let rests: [(from: Double, to: Double)]
    }

    static let appearLead = 0.5      // upcoming stars fade in this long before the line
    static let flare = 0.6           // a star's ignition
    static let linkTime = 0.25       // the line to the previous star draws in this long
    static let leave = 0.9           // a finished figure dims and drifts this long
    static let flareFloor = exp(-5.5 * flare)

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let unit = max(min(W / 1512, H / 560, env.maxContentScale), 0.18)
        let top = min(max(0, env.topInset), H * 0.85)
        let height = max(1, H - top)
        let typeScale = min(W / 1100, height / 550)
        let fontSize = min(height * 0.086, max(10, 38 * typeScale * env.sizeScale))
        let ns = env.font.nsFont(size: fontSize)

        // Static noise and star geometry are built on the layout worker, outside a frame.
        var sky = SeededRandom(env.seed, 21)
        let immersive = env.surface == .fullScreen
        let speckCount = env.lowPower ? 24 : (immersive ? 104 : 55)
        let specks = (0..<speckCount).map { _ in
            Speck(p: CGPoint(x: sky.range(0, W), y: sky.range(0, H)), r: sky.range(0.52, 1.65) * max(unit, 0.5),
                  phase: sky.range(0, .pi * 2), tint: sky.unit())
        }
        let nebula = NebulaTexture.make(size: env.canvas, seed: env.seed, accent: env.colors.highlight)
        var dust = Array(repeating: Path(), count: 5)
        for i in 0..<(immersive ? 2400 : 940) {
            let along = sky.unit()
            let scatter = (sky.unit() + sky.unit() - 1) * H * 0.36
            let x = W * along
            let y = i % 4 == 0 ? H * sky.unit() : H * (0.72 - 0.43 * along) + scatter + sin(along * 6.0) * H * 0.09
            let r = (0.26 + 1.25 * pow(sky.unit(), 3.9)) * max(unit, 0.49)
            dust[i % dust.count].addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
        }
        var galaxy = Array(repeating: Path(), count: 5)
        if immersive {
            for i in 0..<3400 {
                let arm = Double(i % 4) * .pi / 2
                let r = pow(sky.unit(), 1.1)
                let spread = (sky.unit() + sky.unit() - 1) * (0.15 + 0.69 * r)
                let angle = arm + r * 5.4 + spread
                let x = cos(angle) * r * W * 0.46
                let y = sin(angle) * r * H * 0.24
                let rotation = -0.27
                let center = CGPoint(x: W * 0.54 + x * cos(rotation) - y * sin(rotation),
                                     y: H * 0.52 + x * sin(rotation) + y * cos(rotation))
                let size = (0.31 + 1.29 * pow(sky.unit(), 3.5)) * max(unit, 0.5)
                galaxy[i % galaxy.count].addEllipse(in: CGRect(x: center.x - size, y: center.y - size,
                                                                width: size * 2, height: size * 2))
            }
        }
        let galaxyInk = [RGBA(0.35, 0.53, 1), RGBA(0.64, 0.39, 1), RGBA(0.99, 0.56, 0.66),
                         RGBA(0.52, 0.80, 1), RGBA(0.94, 0.82, 0.94)]
        var meteors: [Meteor] = []
        var nextMeteor = sky.range(2.4, 4.8)
        while immersive, !env.reduceMotion, nextMeteor < min(tl.duration, 3600) {
            let start = CGPoint(x: W * sky.range(0.21, 0.88), y: H * sky.range(0.05, 0.57))
            let drift = CGPoint(x: -W * sky.range(0.09, 0.17), y: H * sky.range(0.09, 0.20))
            meteors.append(Meteor(time: nextMeteor, start: start, drift: drift))
            nextMeteor += sky.range(5.6, 9.8)
        }

        var figures: [Figure] = []
        // A label gets its measured width, including room for its active scale. Dense lines
        // continue as a second constellation using the original timestamps. One oversized
        // word only scales itself down. Full-size type stays legible on either side of it.
        let width = max(1, W * 0.89)
        let gap = min(width * 0.14, fontSize * 0.88)
        for line in tl.lines {
            let words = line.words
            let widths = words.map { max(1, Double(measure($0.text, ns).width) * 1.18) }
            var first = 0
            while first < words.count {
                let fi = figures.count
                var rng = SeededRandom(env.seed, UInt64(100 + fi))
                var limit = first, used = 0.0
                while limit < words.count {
                    let slot = min(width, widths[limit]) + (limit == first ? 0 : gap)
                    if limit > first && (used + slot > width || limit - first >= 10) { break }
                    used += slot
                    limit += 1
                }
                let count = limit - first
                let space = max(0, width - used) / Double(count)
                let middle = top + height * (fi.isMultiple(of: 2) ? 0.306 : 0.694)
                let swing = max(0, min(height * 0.14, 0.181 * height - fontSize * 1.68))
                var x = (W - width) / 2
                var stars: [Star] = []
                var sign: Double = rng.unit() < 0.5 ? -1 : 1
                for i in first..<limit {
                    let w = min(width, widths[i])
                    let jitter = count == 1 ? 0 : rng.range(-0.23, 0.23) * space
                    let mx = x + (w + space) * 0.5 + jitter
                    let my = middle + sign * swing * rng.range(0.38, 1)
                    stars.append(Star(word: words[i], p: CGPoint(x: mx, y: my), labelAbove: sign < 0,
                                      labelScale: w / widths[i], size: rng.range(0.88, 1.16)))
                    x += w + space + gap
                    let repeats = stars.count >= 2 && stars[stars.count - 2].labelAbove == (sign < 0)
                    if i == first || repeats || rng.unit() < 0.73 { sign = -sign }
                }
                let last = words[limit - 1]
                var end = limit < words.count ? words[limit].start : max(line.end, last.end)
                if limit == words.count, line.end > tl.duration, last.end < tl.duration {
                    end = max(last.end, tl.duration - Self.leave)
                }
                let shift = fi.isMultiple(of: 2) ? -1.0 : 1.0
                let drift = CGVector(dx: rng.range(-0.02, 0.02) * W, dy: shift * height * 0.045)
                figures.append(Figure(start: words[first].start, end: end, leave: Self.leave,
                                      stars: stars, drift: drift))
                first = limit
            }
        }
        for i in figures.indices where i + 1 < figures.count {
            let onset = figures[i + 1].start
            figures[i].end = min(figures[i].end, onset)
            // Fade before another phrase takes the same lane, even in a fast section.
            if i + 2 < figures.count {
                let room = (figures[i + 2].start - onset) * 0.8
                figures[i].leave = max(0.015, min(Self.leave, room))
            }
        }

        // Animation spans and quiet rests (intro, instrumental gaps), for demand() and the idle dots.
        var spans: [(Double, Double, Float)] = []
        var rests: [(Double, Double)] = []
        var previousEnd = 0.0
        for f in figures {
            spans.append((f.start - Self.appearLead, f.start + 0.2, 60))
            for s in f.stars {
                spans.append((s.word.start - Self.linkTime, s.word.start + Self.flare, env.lowPower || env.reduceMotion ? 60 : 120))
                if !env.reduceMotion { spans.append((s.word.start + Self.flare, s.word.start + 1.23, 60)) }
            }
            spans.append((f.end - 0.05, f.end + f.leave, 60))
            // The intro rest starts with the song (its dots fade in from there).
            let restFrom = previousEnd
            if f.start - Self.appearLead - restFrom > 1.0 {
                rests.append((restFrom, f.start - Self.appearLead))
                spans.append((restFrom, f.start - Self.appearLead, 30))
            }
            previousEnd = f.end + f.leave
        }
        if let last = figures.last {
            rests.append((last.end + last.leave, .infinity))
            spans.append((last.end + last.leave, max(last.end + last.leave + 1, tl.duration + 2), 30))
        }
        spans += meteors.map { ($0.time, $0.time + 1.18, 60) }
        if !env.reduceMotion { spans.append((0, max(tl.duration, 0.1), env.lowPower ? 24 : 30)) }

        let ice = RGBA(0.64, 0.86, 1.0)
        let rose = RGBA(1.0, 0.58, 0.8).mix(env.colors.highlight, 0.22)
        let dustPlate = Self.rasterizePlate(size: env.canvas) { cg in
            for i in 0..<(dust.count - 1) {
                let depth = Double(i) / Double(dust.count - 1)
                let col = ice.mix(rose, depth * 0.65).alpha(0.27 + depth * 0.47)
                cg.setFillColor(red: col.r, green: col.g, blue: col.b, alpha: col.a)
                cg.addPath(dust[i].cgPath)
                cg.fillPath()
            }
        }
        let galaxyPlate: CGImage? = immersive ? Self.rasterizePlate(size: env.canvas) { cg in
            for (i, arm) in galaxy.enumerated() {
                let depth = Double(i + 1)
                let tint = galaxyInk[i].mix(env.colors.highlight, 0.19)
                let col = tint.alpha(0.28 + 0.075 * depth)
                cg.setFillColor(red: col.r, green: col.g, blue: col.b, alpha: col.a)
                cg.addPath(arm.cgPath)
                cg.fillPath()
            }
        } : nil

        return Prepared(figures: figures, specks: specks, dustPlate: dustPlate, dustForeground: dust.last ?? Path(),
                        galaxyPlate: galaxyPlate, nebula: nebula, meteors: meteors,
                        fontSize: fontSize, font: Font(ns as CTFont), unit: unit,
                        starts: figures.map { $0.start }, schedule: PhoneKit.Schedule(spans), rests: rests)
    }

    private static func rasterizePlate(size: CGSize, _ draw: (CGContext) -> Void) -> CGImage? {
        guard size.width > 1, size.height > 1, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let scale = min(2.0, 3072.0 / max(size.width, size.height, 1))
        let pxW = max(1, Int((size.width * scale).rounded()))
        let pxH = max(1, Int((size.height * scale).rounded()))
        guard let cg = CGContext(data: nil, width: pxW, height: pxH, bitsPerComponent: 8, bytesPerRow: 0,
                                 space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        cg.translateBy(x: 0, y: CGFloat(pxH))
        cg.scaleBy(x: CGFloat(pxW) / size.width, y: -CGFloat(pxH) / size.height)
        draw(cg)
        return cg.makeImage()
    }

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        ZStack {
            if let nebula = p.nebula {
                Image(decorative: nebula, scale: 1).resizable().interpolation(.high)
            }
            Canvas { ctx, _ in
                drawSky(p, t: t, env: env, ctx: &ctx)
                let current = PhoneKit.lastIndex(p.starts, atOrBefore: t)
                if current > 0 { draw(p.figures[current - 1], p: p, t: t, env: env, ctx: &ctx) }
                if current >= 0 { draw(p.figures[current], p: p, t: t, env: env, ctx: &ctx) }
                if p.figures.indices.contains(current + 1), t >= p.starts[current + 1] - Self.appearLead {
                    draw(p.figures[current + 1], p: p, t: t, env: env, ctx: &ctx)
                }
                if let rest = p.rests.first(where: { t >= $0.from && t < $0.to }) {
                    drawRest(t: t, since: rest.from, until: rest.to, p: p, env: env, ctx: &ctx)
                }
            }
        }
        .clipped()
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        p.schedule.demand(at: t)
    }

    // MARK: Drawing

    private func drawSky(_ p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let ice = RGBA(0.64, 0.86, 1.0)
        let rose = RGBA(1.0, 0.58, 0.8).mix(env.colors.highlight, 0.22)
        let white = RGBA(0.91, 0.97, 1)
        let width = env.canvas.width, height = env.canvas.height
        if let dustPlate = p.dustPlate {
            let dx = env.reduceMotion ? 0 : sin(t * 0.085) * 1.8 * p.unit
            let dy = env.reduceMotion ? 0 : cos(t * 0.071) * 1.1 * p.unit
            ctx.draw(Image(decorative: dustPlate, scale: 1), in: CGRect(x: dx, y: dy, width: width, height: height))
        }
        var stars = ctx
        if !env.reduceMotion {
            stars.translateBy(x: sin(t * 0.085) * 4.0 * p.unit, y: cos(t * 0.071) * 2.4 * p.unit)
        }
        stars.fill(p.dustForeground, with: .color(ice.mix(rose, 0.65).alpha(0.74).color))
        if env.surface == .fullScreen {
            let core = CGPoint(x: width * 0.54, y: height * 0.52)
            let s = max(p.unit, 0.5)
            if let galaxyPlate = p.galaxyPlate {
                let gx = env.reduceMotion ? 0 : 4.2 * sin(t * 0.072 + 3)
                let gy = env.reduceMotion ? 0 : 2.4 * cos(t * 0.065 + 3)
                ctx.draw(Image(decorative: galaxyPlate, scale: 1), in: CGRect(x: gx, y: gy, width: width, height: height))
            }
            let radius = min(width, height) * 0.24
            ctx.fill(Self.disc(at: core, radius: radius),
                     with: .radialGradient(Gradient(colors: [rose.alpha(0.19).color, ice.alpha(0.085).color, .clear]),
                                           center: core, startRadius: s * 2, endRadius: radius))
        }
        for star in p.specks {
            let amplitude = env.reduceMotion ? 0.56 : (0.5 + 0.5 * sin(t * (1.0 + star.tint) + star.phase))
            let light = ice.mix(rose, star.tint)
            let glow = star.r * (2.5 + 2 * amplitude)
            if star.r > 1.2 {
                ctx.fill(Self.disc(at: star.p, radius: glow),
                         with: .radialGradient(Gradient(colors: [light.alpha(0.43 + amplitude * 0.26).color, .clear]),
                                               center: star.p, startRadius: 0, endRadius: glow))
                var flare = ctx
                flare.translateBy(x: star.p.x, y: star.p.y)
                flare.scaleBy(x: glow * 0.9, y: glow * 1.24)
                flare.fill(Self.lensStar, with: .color(light.alpha(0.41 + amplitude * 0.49).color))
            }
            ctx.fill(Self.disc(at: star.p, radius: star.r * (0.80 + amplitude * 0.18)),
                     with: .color(white.mix(light, 0.23).alpha(0.60 + 0.35 * amplitude).color))
        }
        let current = p.meteors.last(where: { $0.time <= t })
        if let meteor = current, t < meteor.time + 1.18 {
            let age = clamp01((t - meteor.time) / 1.18)
            let head = meteor.start + meteor.drift * age
            let tail = meteor.start + meteor.drift * max(0, age - 0.39)
            let light = sin(.pi * age)
            var path = Path()
            path.addLines([tail, head])
            ctx.stroke(path, with: .linearGradient(Gradient(colors: [.clear, ice.alpha(0.84 * light).color]), startPoint: tail, endPoint: head),
                       style: StrokeStyle(lineWidth: 1.8 * max(p.unit, 0.6), lineCap: .round))
            ctx.fill(Self.disc(at: head, radius: 2.1 * max(p.unit, 0.6)), with: .color(white.alpha(light).color))
        }
    }

    private static let lensStar: Path = {
        let points: [(Double, Double)] = [(0, -1), (0.10, -0.16), (0.78, 0), (0.09, 0.10), (0, 1),
                                         (-0.09, 0.10), (-0.78, 0), (-0.10, -0.16)]
        var path = Path()
        path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
        path.closeSubpath()
        return path
    }()

    private static func disc(at point: CGPoint, radius: Double) -> Path {
        Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
    }

    private func draw(_ f: Figure, p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let appear = smoothstep(f.start - Self.appearLead, f.start + 0.2, t)
        let gone = clamp01((t - f.end) / f.leave)
        guard appear > 0, gone < 1 else { return }
        let fade = (1 - gone) * (1 - gone)
        let shift = env.reduceMotion ? 0 : Ease.inOutCubic(gone)
        let dx = f.drift.dx * shift, dy = f.drift.dy * shift
        func at(_ s: Star) -> CGPoint { CGPoint(x: s.p.x + dx, y: s.p.y + dy) }

        let u = p.unit
        let icy = RGBA(0.48, 0.78, 1.0)
        let ambient = icy.mix(env.colors.highlight, 0.45)

        // Reveal the whole figure as a faint chart before its brighter links are drawn.
        if f.stars.count > 1 {
            var outline = Path()
            outline.addLines(f.stars.map(at))
            ctx.stroke(outline, with: .color(ambient.alpha(0.22 * appear * fade).color),
                       style: StrokeStyle(lineWidth: max(0.68, 0.85 * u), lineCap: .round, dash: [1.0 * u, 7.2 * u]))
        }

        // A solo word still has a little star trail leading to its endpoint.
        if f.stars.count == 1, let star = f.stars.first {
            let c = at(star)
            let dx = env.canvas.width * 0.117
            let dy = env.canvas.height * (star.labelAbove ? 0.05 : -0.05)
            let a = CGPoint(x: c.x - dx * 1.85, y: c.y - dy * 0.32)
            let b = CGPoint(x: c.x - dx, y: c.y + dy)
            let flight = env.reduceMotion ? 1 : smoothstep(f.start - 0.35, f.start, t)
            var trail = Path()
            trail.addLines([a, a + (b - a) * min(1, flight * 2)])
            if flight > 0.5 { trail.addLine(to: b + (c - b) * (flight * 2 - 1)) }
            ctx.stroke(trail, with: .linearGradient(Gradient(colors: [icy.alpha(0.23 * fade * appear).color,
                       ambient.alpha(0.78 * fade * appear).color]), startPoint: a, endPoint: c), lineWidth: max(0.8, u * 1.45))
            ctx.fill(Self.disc(at: a, radius: max(1, u * 1.7)), with: .color(icy.alpha(0.55 * fade * appear).color))
            ctx.fill(Self.disc(at: b, radius: max(1, u * 2.4)), with: .color(icy.alpha(0.85 * fade * appear * flight).color))
        }

        // Links between ignited stars.
        for j in f.stars.indices.dropFirst() {
            let s = f.stars[j]
            // Travel during the preceding syllable. The tip reaches the new star
            // exactly at onset, including fast lyrics with less than 250 ms between words.
            let flight = min(Self.linkTime, s.word.start - f.stars[j - 1].word.start)
            let q = env.reduceMotion || flight <= 0 ? (t >= s.word.start ? 1.0 : 0.0)
                                                    : clamp01(1 + (t - s.word.start) / flight)
            guard q > 0 else { continue }
            let a = at(f.stars[j - 1]), b = at(s)
            var path = Path()
            path.move(to: a)
            let tip = a + (b - a) * smoothstep(0, 1, q)
            path.addLine(to: tip)
            let accent = env.colors.highlight.mix(icy, 0.40)
            ctx.stroke(path, with: .color(accent.alpha(0.13 * fade).color), style: StrokeStyle(lineWidth: max(1.5, 6.2 * u), lineCap: .round))
            ctx.stroke(path, with: .linearGradient(Gradient(colors: [icy.alpha(0.32 * fade).color, accent.alpha(0.87 * fade).color]),
                                                   startPoint: a, endPoint: tip),
                       style: StrokeStyle(lineWidth: max(0.8, 1.2 * u), lineCap: .round))
            if !env.reduceMotion, q < 1 {
                let r = max(1, 2.8 * u * sin(q * .pi))
                ctx.fill(Path(ellipseIn: CGRect(x: tip.x - r, y: tip.y - r, width: 2 * r, height: 2 * r)),
                         with: .color(accent.alpha(fade * sin(q * .pi)).color))
            }
            if !env.reduceMotion, !env.lowPower {
                let life = min(4.0, max(1.2, f.end - s.word.start))
                let a0 = t - s.word.start
                let intensity = smoothstep(0.05, 0.16, a0) * (1 - smoothstep(life * 0.5, life, a0)) * fade
                if intensity > 0.015 {
                    let axis = b - a
                    let normal = CGPoint(x: -axis.y, y: axis.x) * (0.10 + 0.08 * sin(t * 2 + Double(j)))
                    var ribbon = Path()
                    ribbon.move(to: a)
                    ribbon.addQuadCurve(to: tip, control: (a + tip) * 0.5 + normal)
                    ctx.stroke(ribbon, with: .linearGradient(Gradient(colors: [.clear, icy.alpha(intensity * 0.72).color,
                        accent.alpha(intensity * 0.84).color, .clear]), startPoint: a, endPoint: tip),
                               style: StrokeStyle(lineWidth: max(0.75, u * 1.91), lineCap: .round))
                }
            }
        }

        var labels: [(Text, CGPoint, Double)] = []
        for (j, s) in f.stars.enumerated() {
            let c = at(s)
            let age = t - s.word.start
            // Ignition ramps in over 70 ms (the faint point hands over to the star), not in one frame.
            let ign = smoothstep(-0.04, 0.03, age)
            let faintR = 1.6 * max(u, 0.6)
            if ign < 1 {
                // Not yet sung: a faint point, so the figure's shape is anticipated.
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - faintR, y: c.y - faintR, width: faintR * 2, height: faintR * 2)),
                         with: .color(env.colors.text.alpha(0.28 * appear * fade * (1 - ign)).color))
                if ign <= 0 { continue }
            }
            // The sung star is "current" until the next word (or the line's end): eased both ways,
            // so tint, glow and label hand over smoothly instead of switching in one frame.
            let next = j + 1 < f.stars.count ? min(f.stars[j + 1].word.start, f.end) : f.end
            let cur = smoothstep(-0.04, 0.06, age) * (1 - smoothstep(next - 0.04, next + 0.08, t))
            let tint = env.colors.text.mix(icy, 0.17).mix(env.colors.highlight, cur)
            // exp decay, shifted so it reaches exactly 0 when its demand span ends (no endless
            // sub-pixel creep while the stage sleeps).
            let flare = env.reduceMotion ? 0 : max(0, (exp(-max(age, 0) * 5.5) - Self.flareFloor) / (1 - Self.flareFloor))
            let r = (3.2 + 4.5 * flare) * s.size * max(u, 0.5)
            if !env.reduceMotion, !env.lowPower, age > 0, age < 1.23 {
                nova(at: c, tint: tint, ice: ambient, age: age, unit: max(u, 0.5), index: j, fade: fade, ctx: &ctx)
            }
            if cur > 0.008 && !env.reduceMotion && !env.lowPower {
                let orbitR = (p.fontSize * 0.52 + 5 * u * flare) * (0.80 + 0.14 * s.size)
                var ring = ctx
                ring.translateBy(x: c.x, y: c.y)
                ring.rotate(by: .radians(-0.43 + 0.15 * sin(t + Double(j))))
                let width = orbitR * 2.4
                ring.stroke(Path(ellipseIn: CGRect(x: -width / 2, y: -orbitR * 0.52, width: width, height: orbitR * 1.04)),
                            with: .color(ambient.alpha(cur * fade * 0.42).color),
                            style: StrokeStyle(lineWidth: max(0.6, u * 0.92), dash: [u * 2.2, u * 3.1]))
                for k in 0..<2 {
                    let angle = t * (k == 0 ? 1.60 : -1.10) + Double(j * 2 + k * 3)
                    let q = CGPoint(x: cos(angle) * orbitR * 1.2, y: sin(angle) * orbitR * 0.52)
                    ring.fill(Self.disc(at: q, radius: max(1.3, 2.0 * u)), with: .color(icy.alpha(cur * fade * 0.96).color))
                }
            }
            // Glow.
            let glowR = r * (4.6 + 3.3 * cur)
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - glowR, y: c.y - glowR, width: glowR * 2, height: glowR * 2)),
                     with: .radialGradient(Gradient(colors: [tint.alpha((0.30 + 0.32 * cur) * fade * ign).color,
                                                             ambient.alpha((0.08 + 0.13 * cur) * fade * ign).color, .clear]),
                                           center: c, startRadius: 0, endRadius: glowR))
            // Core.
            let core = faintR * 2 + (r - faintR * 2) * ign
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - core * 0.5, y: c.y - core * 0.5, width: core, height: core)),
                     with: .color(RGBA(1, 1, 1).mix(tint, 0.35).alpha(fade * ign).color))
            // Twinkle spikes while igniting (fading out smoothly instead of cutting off at 5 %).
            let spikeA = 0.8 * flare * fade * ign * smoothstep(0.05, 0.12, flare)
            if spikeA > 0.003 {
                let len = r * (2.2 + 3 * flare)
                var star = Path()
                for i in 0..<16 {
                    let angle = Double(i) * .pi / 8
                    let reach = i % 4 == 0 ? len : (i % 2 == 0 ? len * 0.53 : r * 0.52)
                    let point = CGPoint(x: c.x + cos(angle) * reach, y: c.y + sin(angle) * reach)
                    if i == 0 { star.move(to: point) } else { star.addLine(to: point) }
                }
                star.closeSubpath()
                ctx.fill(star, with: .radialGradient(Gradient(colors: [RGBA(1, 1, 1, spikeA).color, tint.alpha(spikeA).color, .clear]),
                                                    center: c, startRadius: 0, endRadius: len))
                if !env.reduceMotion {
                    let spread = Ease.outCubic(age / Self.flare)
                    let waveR = max(u, 0.4) * (7 + spread * 38)
                    let wave = CGRect(x: c.x - waveR, y: c.y - waveR, width: 2 * waveR, height: 2 * waveR)
                    ctx.stroke(Path(ellipseIn: wave), with: .color(tint.alpha(0.42 * spikeA * (1 - spread)).color), lineWidth: 1)
                }
            }
            // The word is already readable at its timestamp. A brief bloom settles
            // while the next link travels to the following word.
            guard age >= 0 else { continue }
            let alpha = (0.72 + 0.28 * smoothstep(0, 0.065, age)) * fade
            let hot = 1 - smoothstep(next, next + 0.17, t)
            let scale = s.labelScale * (env.reduceMotion ? 1 : 1 + 0.11 * hot + 0.04 * flare)
            let offset = p.fontSize * 0.95 * (s.labelAbove ? -1.0 : 1.0)
            let label = Text(verbatim: s.word.text).font(p.font).foregroundStyle(tint.alpha((0.87 + 0.13 * hot) * alpha).color)
            labels.append((label, CGPoint(x: c.x, y: c.y + offset), scale))
        }
        for (label, point, scale) in labels {
            var text = ctx
            text.translateBy(x: point.x, y: point.y)
            text.scaleBy(x: scale, y: scale)
            text.addFilter(.shadow(color: .black.opacity(0.86), radius: max(1.5, p.fontSize * 0.085), y: 1.5))
            text.draw(label, at: .zero, anchor: .center)
        }
    }

    private func nova(at center: CGPoint, tint: RGBA, ice: RGBA, age: Double, unit: Double,
                      index: Int, fade: Double, ctx: inout GraphicsContext) {
        let decay = fade * 0.68 * (1 - smoothstep(0.04, 1.23, age))
        for k in 0..<3 {
            let local = clamp01((age - Double(k) * 0.10) / 1.07)
            guard local > 0 else { continue }
            let size = (7 + 95 * Ease.outCubic(local)) * unit
            var ring = ctx
            ring.translateBy(x: center.x, y: center.y)
            ring.rotate(by: .radians(Double(k) * .pi / 3.6 - 0.28))
            let path = Path(ellipseIn: CGRect(x: -size, y: -size * 0.43, width: size * 2, height: size * 0.86))
            ring.stroke(path, with: .conicGradient(Gradient(colors: [.clear, ice.alpha(decay * 0.69).color, .clear,
                tint.alpha(decay * 0.81).color, .clear]), center: .zero, angle: .radians(age * 1.7)),
                        lineWidth: 0.94 + decay * 0.9)
        }
        var scattered = Path(), sparkles = Path()
        for i in 0..<24 {
            let phase = Double(i) * 2.399963 + Double(index) * 1.77
            let speed = 0.48 + 0.48 * abs(sin(Double(i) * 1.89 + Double(index)))
            let reach = Ease.outCubic(age / 1.23) * speed * 108 * unit
            let p = center + CGPoint(x: cos(phase) * reach, y: sin(phase) * reach * 0.71)
            let q = center + (p - center) * (0.91 + 0.06 * sin(Double(i) * 7))
            let r = (i % 5 == 0 ? 2.15 : 0.86) * unit
            scattered.addLines([q, p])
            sparkles.addPath(Self.disc(at: p, radius: r))
        }
        ctx.stroke(scattered, with: .color(tint.alpha(decay * 0.61).color), lineWidth: max(0.61, unit * 0.87))
        ctx.fill(sparkles, with: .color(ice.mix(tint, 0.22).alpha(decay * 0.84).color))
    }

    /// Intro and instrumental gaps: three small stars breathing in turn.
    private func drawRest(t: Double, since: Double, until: Double, p: Prepared, env: StyleEnvironment, ctx: inout GraphicsContext) {
        // Fades in, and out before the next figure starts to appear (no cut when the rest ends).
        let fadeIn = smoothstep(since, since + 0.6, t) * (until.isFinite ? 1 - smoothstep(until - 0.35, until, t) : 1)
        let centre = CGPoint(x: env.canvas.width / 2, y: (env.canvas.height + env.topInset) / 2)
        let gap = 26 * max(p.unit, 0.4)
        for k in 0..<3 {
            let phase = env.reduceMotion ? 0.6 : 0.5 + 0.5 * sin((t * 1.4 - Double(k) * 0.33) * 2 * .pi)
            let r = (2 + 2.2 * phase) * max(p.unit, 0.5)
            let c = CGPoint(x: centre.x + Double(k - 1) * gap, y: centre.y + (k == 1 ? -gap * 0.35 : 0))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 3, y: c.y - r * 3, width: r * 6, height: r * 6)),
                     with: .radialGradient(Gradient(colors: [env.colors.highlight.alpha(0.35 * phase * fadeIn).color, .clear]),
                                           center: c, startRadius: 0, endRadius: r * 3))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.5, y: c.y - r * 0.5, width: r, height: r)),
                     with: .color(env.colors.text.alpha((0.4 + 0.6 * phase) * fadeIn).color))
        }
    }
}
