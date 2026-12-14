import SwiftUI
import AppKit

/// Messages: the song as a chat thread in a narrow centred column. One bubble per lyric line;
/// incoming (left, graphite) and outgoing (right, violet) alternate in runs of one to three lines,
/// and only the last bubble of a run carries a tail. A bubble holds only the words sung so far:
/// each new word fades in from 0.6x and springs to size, the word being sung stays at 1.1x, and
/// the bubble grows around them. Older bubbles slide up and dissolve under a gradient near the
/// top. Now and then a line arrives as a shared-place card with a small drawn map.
///
/// Everything is laid out in prepare(); a frame stacks the visible bubbles bottom-up from their
/// eased sizes (closed-form, so any t renders the same picture) and paints them in one Canvas.
struct MessagesStyle: LyricStyle {
    struct Palette: Sendable {
        let incoming: RGBA
        let outTop: RGBA
        let outBottom: RGBA
        let incomingText: RGBA
        let outgoingText: RGBA
        let stamp: RGBA

        func text(out: Bool) -> Color { (out ? outgoingText : incomingText).color }

        init(album: AlbumBackground?) {
            let white = RGBA(1, 1, 1)
            if let album {
                let nearBlack = PhoneKit.rgba(0x101019)
                incoming = album.surface.mix(nearBlack, 0.38)
                outTop = album.light.mix(nearBlack, 0.45)
                outBottom = album.surface.mix(nearBlack, 0.13)
                incomingText = album.surface.mix(white, 0.86)
                outgoingText = album.light.mix(white, 0.75)
                stamp = album.light.mix(white, 0.65).alpha(0.82)
            } else {
                incoming = PhoneKit.rgba(0x3D3C47, 0.95)
                outTop = PhoneKit.rgba(0x8B6CFF)
                outBottom = PhoneKit.rgba(0x6A47F0)
                incomingText = white
                outgoingText = white
                stamp = white.alpha(0.55)
            }
        }
    }

    struct ArtLayer: Sendable {
        let path: Path
        let color: RGBA
        let stroke: CGFloat           // 0 = fill
    }
    struct Card: Sendable {
        let artH: CGFloat
        let art: [ArtLayer]
        let caption: String
        let width: CGFloat
    }
    struct Bubble: Sendable {
        let para: PhoneKit.Para
        let out: Bool
        let tail: Bool
        let gapAbove: CGFloat         // space to the bubble before it
        let appear: Double
        let textW: SettledSteps
        let textH: SettledSteps
        let card: Card?
    }
    struct Typing: Sendable {
        let show: Double, hide: Double
        let out: Bool
        let bubble: Int               // the bubble it turns into
    }
    struct Prepared: Sendable {
        let bubbles: [Bubble]
        let appears: [Double]
        let typing: [Typing]
        let schedule: PhoneKit.Schedule
        let palette: Palette
        let stamp: Text
        let s: CGFloat
        let colX: CGFloat, colW: CGFloat
        let stampY: CGFloat, threadTop: CGFloat, bottomY: CGFloat
        let padH: CGFloat, padV: CGFloat, radius: CGFloat
        let captionFont: Font
        let typingSize: CGSize
    }

    static let wordLead = 0.05        // a word shows this long before it is sung
    static let popTime = 0.3

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let u = PhoneKit.unit(env)
        let s = u * env.sizeScale
        let W = env.canvas.width, H = env.canvas.height
        let colW = min(560 * s, W - 28 * u)
        let colX = (W - colW) / 2
        let padH = 17 * s, padV = 10 * s
        let fontSize = 35 * s
        let maxBubble = colW * 0.76
        let cardW = min(colW * 0.7, maxBubble)

        var rng = SeededRandom(env.seed, 0x6D7367)
        var out = rng.unit() < 0.5
        var runLeft = 1 + Int(rng.next() % 3)
        var nextCard = 3 + Int(env.seed % 3)
        var bubbles: [Bubble] = []
        var windows: [(Double, Double, Float)] = []
        let n = tl.lines.count

        for (li, line) in tl.lines.enumerated() {
            if runLeft == 0 { out.toggle(); runLeft = 1 + Int(rng.next() % 3) }
            runLeft -= 1
            let tail = runLeft == 0 || li == n - 1
            let sameSideAsPrev = bubbles.last.map { $0.out == out } ?? true
            let gapAbove = bubbles.isEmpty ? 0 : (sameSideAsPrev ? 5 * s : 16 * s)

            var card: Card? = nil
            if li >= nextCard, line.words.count <= 10 {
                var crng = SeededRandom(env.seed, 0xCA2D + UInt64(li))
                let artH = (cardW * 0.5).rounded()
                card = Card(artH: artH, art: Self.cardArt(w: cardW, h: artH, s: s, rng: &crng),
                            caption: String(format: "Shared a place · %.1f km", crng.range(0.4, 3.8)), width: cardW)
                nextCard = li + 7 + Int(crng.next() % 3)
            }
            let textMax = ((card?.width ?? maxBubble) - 2 * padH) / (env.reduceMotion ? 1 : 1.16)
            let para = PhoneKit.layout(line.words, size: fontSize, weight: .medium, maxWidth: textMax,
                                       maxRows: 6, minScale: 0.8, leading: 1.22)
            let appear = line.words[0].start - Self.wordLead - 0.05
            let times = para.words.map { $0.start - Self.wordLead - 0.12 }
            let first = para.grown(1)
            let textW = SettledSteps(times: times, values: (1...para.words.count).map { Double(para.grown($0).width) },
                                     initial: Double(first.width), duration: 0.22, ease: { PhoneKit.glide($0) })
            let textH = SettledSteps(times: times, values: (1...para.words.count).map { Double(para.grown($0).height) },
                                     initial: Double(first.height), duration: 0.26, ease: { PhoneKit.glide($0) })
            bubbles.append(Bubble(para: para, out: out, tail: tail, gapAbove: gapAbove, appear: appear,
                                  textW: textW, textH: textH, card: card))

            // The thread scrolls and the bubble springs in: full rate. A new word springs in and the
            // bubble grows around it (full rate), then only settles in scale (60).
            windows.append((appear, appear + 0.75, 120))
            for w in para.words {
                windows.append((w.start - Self.wordLead, w.start + 0.4, 120))
                windows.append((w.start + 0.4, w.start + 0.7, 60))
                windows.append((w.end, w.end + 0.32, 60))     // 1.1x settles back
            }
        }

        // Typing indicator: through the intro, and in any gap long enough to notice.
        var typing: [Typing] = []
        for (bi, b) in bubbles.enumerated() {
            let prevEnd = bi == 0 ? -1e9 : (bubbles[bi - 1].para.words.last?.end ?? 0) + 0.6
            let show = bi == 0 ? -1e9 : prevEnd + 0.4
            guard b.appear - max(show, 0) >= (bi == 0 ? 0.3 : 1.6) else { continue }
            typing.append(Typing(show: show, hide: b.appear, out: b.out, bubble: bi))
            if env.reduceMotion {
                windows.append((show, show + 0.35, 30)); windows.append((b.appear, b.appear + 0.35, 30))
            } else {
                // The thread scrolls up to make room for the indicator (full rate), then its dots bob.
                windows.append((max(show, -1), b.appear + 0.35, 30))
                if bi > 0 { windows.append((show, show + 0.32, 120)) }
            }
        }

        let stampFont = PhoneKit.font(14 * s, .semibold)
        let stamp: Text
        if let start = env.trackStartedAt {
            let time = Text(verbatim: start.formatted(date: .omitted, time: .shortened))
                .font(PhoneKit.font(14 * s, .regular))
            let day = Calendar.current.isDateInToday(start) ? "Today" : start.formatted(.dateTime.weekday(.abbreviated))
            stamp = Text("\(Text(verbatim: day).font(stampFont)) \(time)")
        } else {
            stamp = Text("Messages").font(stampFont)
        }
        let stampY = env.topInset + max(16 * s, 10 * u)
        let bottomMargin = env.surface == .fullScreen ? max(14 * u, 74) : 14 * u
        return Prepared(bubbles: bubbles, appears: bubbles.map(\.appear), typing: typing,
                        schedule: PhoneKit.Schedule(windows), palette: Palette(album: env.albumBackground),
                        stamp: stamp, s: s, colX: colX, colW: colW,
                        stampY: stampY, threadTop: stampY + 14 * s, bottomY: H - bottomMargin,
                        padH: padH, padV: padV, radius: 23 * s,
                        captionFont: PhoneKit.font(13.5 * s, .medium),
                        typingSize: CGSize(width: 86 * s, height: 54 * s))
    }

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas(rendersAsynchronously: false) { ctx, size in
            Self.draw(p, t: t, env: env, ctx: &ctx)
        }
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        p.schedule.demand(at: t)
    }

    // MARK: Drawing

    static func draw(_ p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let s = p.s
        ctx.draw(p.stamp.foregroundStyle(p.palette.stamp.color), at: CGPoint(x: p.colX + p.colW / 2, y: p.stampY), anchor: .center)

        // Everything in the thread goes through one gradient mask that dissolves it near the top.
        var g = ctx
        let fadeEnd = p.threadTop + (p.bottomY - p.threadTop) * 0.32
        g.clipToLayer { m in
            m.fill(Path(CGRect(x: 0, y: p.threadTop - 2, width: p.colX * 2 + p.colW, height: p.bottomY - p.threadTop + 40 * s)),
                   with: .linearGradient(Gradient(colors: [.clear, .white]),
                                         startPoint: CGPoint(x: 0, y: p.threadTop), endPoint: CGPoint(x: 0, y: fadeEnd)))
        }

        var y = p.bottomY
        let c = PhoneKit.lastIndex(p.appears, atOrBefore: t)
        let motion = !env.reduceMotion

        // Typing indicator for the next bubble, and how much room the newest bubble has taken.
        var newestFrom: CGFloat? = nil       // height + gap the typing bubble held before the real one
        if let ty = p.typing.last(where: { t >= $0.show && t < $0.hide + popTime }) {
            let ts = p.typingSize
            let gapAbove = p.bubbles[ty.bubble].gapAbove
            if t < ty.hide {
                let k = Ease.outCubic((t - ty.show) / 0.3)
                drawTyping(p, out: ty.out, bottom: y, alpha: k, scale: 0.7 + 0.3 * k, t: t, motion: motion, ctx: &g)
                y -= (ts.height + gapAbove) * PhoneKit.glide((t - ty.show) / 0.3)
            } else {
                let k = Ease.outCubic((t - ty.hide) / popTime)
                drawTyping(p, out: ty.out, bottom: y, alpha: 1 - k, scale: 1, t: t, motion: motion, ctx: &g)
                newestFrom = ts.height + gapAbove
            }
        }

        var i = c
        while i >= 0, y > p.threadTop - 20 * s {
            let b = p.bubbles[i]
            let age = t - b.appear
            let size = bubbleSize(b, p: p, t: t, motion: motion)
            let rect = CGRect(x: b.out ? p.colX + p.colW - size.width : p.colX, y: y - size.height,
                              width: size.width, height: size.height)
            let pop = motion ? 0.5 + 0.5 * Ease.spring(age, response: 0.36, damping: 0.66) : 1
            drawBubble(b, rect: rect, p: p, t: t, pop: age < 1 ? pop : 1, alpha: smoothstep(0, 0.1, age), motion: motion, ctx: &g)
            let full = size.height + b.gapAbove
            if i == c, age < popTime {
                // The thread makes room for the newest bubble: starts from rest (no jolt), lands softly.
                let k = PhoneKit.glide(age / popTime)
                y -= newestFrom.map { $0 + (full - $0) * k } ?? full * k
            } else {
                y -= full
            }
            i -= 1
        }
    }

    static func bubbleSize(_ b: Bubble, p: Prepared, t: Double, motion: Bool) -> CGSize {
        let painted = paintedTextSize(b.para, at: t, motion: motion)
        let tw = max(CGFloat(b.textW.value(at: t)), painted.width)
        let th = max(CGFloat(b.textH.value(at: t)), painted.height)
        if let card = b.card {
            return CGSize(width: card.width, height: card.artH + th + 2 * p.padV + 22 * p.s)
        }
        let h = th + 2 * p.padV
        return CGSize(width: max(tw + 2 * p.padH, h), height: h)
    }

    static func bubblePath(_ r: CGRect, radius: CGFloat, tail: Bool, out: Bool, s: CGFloat) -> Path {
        let rad = min(radius, r.width / 2, r.height / 2)
        guard tail else { return Path(roundedRect: r, cornerRadius: rad, style: .circular) }

        // Trace the whole silhouette in one direction so the tail never punches a hole in the edge.
        let left = r.minX, right = r.maxX, top = r.minY, bottom = r.maxY
        let corner = rad * 0.55228475
        let foot = min(15 * s, r.height / 2)
        var path = Path()
        path.move(to: CGPoint(x: left + rad, y: top))
        path.addLine(to: CGPoint(x: right - rad, y: top))
        path.addCurve(to: CGPoint(x: right, y: top + rad),
                      control1: CGPoint(x: right - rad + corner, y: top),
                      control2: CGPoint(x: right, y: top + rad - corner))
        path.addLine(to: CGPoint(x: right, y: bottom - foot))
        path.addCurve(to: CGPoint(x: right + 8 * s, y: bottom - 0.6 * s),
                      control1: CGPoint(x: right, y: bottom - foot * 0.3),
                      control2: CGPoint(x: right + 4 * s, y: bottom - 2 * s))
        path.addQuadCurve(to: CGPoint(x: right - 10 * s, y: bottom),
                          control: CGPoint(x: right + 3 * s, y: bottom + 1.5 * s))
        path.addLine(to: CGPoint(x: left + rad, y: bottom))
        path.addCurve(to: CGPoint(x: left, y: bottom - rad),
                      control1: CGPoint(x: left + rad - corner, y: bottom),
                      control2: CGPoint(x: left, y: bottom - rad + corner))
        path.addLine(to: CGPoint(x: left, y: top + rad))
        path.addCurve(to: CGPoint(x: left + rad, y: top),
                      control1: CGPoint(x: left, y: top + rad - corner),
                      control2: CGPoint(x: left + rad - corner, y: top))
        path.closeSubpath()
        if !out { path = path.applying(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: left + right, ty: 0)) }
        return path
    }

    static func drawBubble(_ b: Bubble, rect: CGRect, p: Prepared, t: Double, pop: Double, alpha: Double,
                           motion: Bool, ctx: inout GraphicsContext) {
        guard alpha > 0.001 else { return }
        var g = ctx
        g.opacity = alpha
        if pop != 1 {
            let anchor = CGPoint(x: b.out ? rect.maxX : rect.minX, y: rect.maxY)
            g.translateBy(x: anchor.x, y: anchor.y)
            g.scaleBy(x: pop, y: pop)
            g.translateBy(x: -anchor.x, y: -anchor.y)
        }
        let path = bubblePath(rect, radius: p.radius, tail: b.tail, out: b.out, s: p.s)
        fillBubble(path, rect: rect, out: b.out, palette: p.palette, ctx: &g)
        let textColor = p.palette.text(out: b.out)

        var textTop = rect.minY + p.padV
        if let card = b.card {
            var a = g
            a.clip(to: path)
            a.clip(to: Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: card.artH)))
            a.translateBy(x: rect.minX, y: rect.minY)
            for layer in card.art {
                if layer.stroke > 0 {
                    a.stroke(layer.path, with: .color(layer.color.color),
                             style: StrokeStyle(lineWidth: layer.stroke, lineCap: .round, lineJoin: .round))
                } else {
                    a.fill(layer.path, with: .color(layer.color.color))
                }
            }
            textTop += card.artH
            let capY = rect.maxY - p.padV - 8 * p.s
            let pin = CGRect(x: rect.minX + p.padH, y: capY - 4.5 * p.s, width: 9 * p.s, height: 9 * p.s)
            g.fill(Path(ellipseIn: pin), with: .color(textColor.opacity(0.8)))
            g.draw(Text(verbatim: card.caption).font(p.captionFont).foregroundStyle(textColor.opacity(0.72)),
                   at: CGPoint(x: pin.maxX + 6 * p.s, y: capY), anchor: .leading)
        }
        drawWords(b.para, origin: CGPoint(x: rect.minX + p.padH, y: textTop), t: t, motion: motion,
                  ink: textColor, ctx: &g)
    }

    static func paintedTextSize(_ para: PhoneKit.Para, at t: Double, motion: Bool) -> CGSize {
        var size = CGSize.zero
        for row in para.rows {
            guard t >= para.words[row.first].start - wordLead else { break }
            size.height += para.lineHeight
            if rowIsSettled(para.words[row.last], at: t) {
                size.width = max(size.width, row.width)
                continue
            }
            var shift: CGFloat = 0
            for wi in row.first...row.last {
                let word = para.words[wi]
                guard t >= word.start - wordLead else { break }
                shift += (wordScale(word, at: t, motion: motion) - 1) * word.w
                size.width = max(size.width, word.x + word.w + shift)
            }
        }
        return size
    }

    private static func rowIsSettled(_ last: PhoneKit.Word, at t: Double) -> Bool {
        t >= last.end + 0.32 && t >= last.start + 0.72
    }

    private static func wordScale(_ word: PhoneKit.Word, at t: Double, motion: Bool) -> CGFloat {
        guard motion else { return 1 }
        let age = t - (word.start - wordLead)
        let hot = smoothstep(word.start - wordLead, word.start + 0.08, t) * (1 - smoothstep(word.end, word.end + 0.28, t))
        return 0.6 + 0.4 * Ease.spring(age, response: 0.32, damping: 0.6) + 0.1 * hot
    }

    /// The words sung so far. Settled rows are one Text; a row with a word in flight is drawn
    /// word by word: fade in from 0.6x, spring to 1x, and 1.1x while the word is being sung.
    static func drawWords(_ para: PhoneKit.Para, origin: CGPoint, t: Double, motion: Bool,
                          ink: Color, ctx: inout GraphicsContext) {
        let lh = para.lineHeight
        for (ri, row) in para.rows.enumerated() {
            let first = para.words[row.first], last = para.words[row.last]
            guard t >= first.start - wordLead else { break }
            let y = origin.y + (CGFloat(ri) + 0.5) * lh
            if rowIsSettled(last, at: t) {
                ctx.draw(Text(verbatim: row.text).font(para.font).foregroundStyle(ink),
                         at: CGPoint(x: origin.x, y: y), anchor: .leading)
                continue
            }
            var shift: CGFloat = 0           // words after a scaled word move with it, so spacing holds
            for wi in row.first...row.last {
                let w = para.words[wi]
                let age = t - (w.start - wordLead)
                guard age >= 0 else { break }
                let sc = wordScale(w, at: t, motion: motion)
                var g = ctx
                g.opacity *= smoothstep(0, 0.12, age)
                g.translateBy(x: origin.x + w.x + shift, y: y)
                if sc != 1 { g.scaleBy(x: sc, y: sc) }
                g.draw(Text(verbatim: w.text).font(para.font).foregroundStyle(ink), at: .zero, anchor: .leading)
                shift += (sc - 1) * w.w
            }
        }
    }

    static func drawTyping(_ p: Prepared, out: Bool, bottom: CGFloat, alpha: Double, scale: Double, t: Double,
                           motion: Bool, ctx: inout GraphicsContext) {
        guard alpha > 0.001 else { return }
        let ts = p.typingSize
        let rect = CGRect(x: out ? p.colX + p.colW - ts.width : p.colX, y: bottom - ts.height, width: ts.width, height: ts.height)
        var g = ctx
        g.opacity = alpha
        let anchor = CGPoint(x: out ? rect.maxX : rect.minX, y: rect.maxY)
        g.translateBy(x: anchor.x, y: anchor.y)
        g.scaleBy(x: scale, y: scale)
        g.translateBy(x: -anchor.x, y: -anchor.y)
        let path = bubblePath(rect, radius: ts.height / 2, tail: true, out: out, s: p.s)
        fillBubble(path, rect: rect, out: out, palette: p.palette, ctx: &g)
        PhoneKit.dots(&g, at: CGPoint(x: rect.midX, y: rect.midY + 1.5 * p.s), radius: 5.2 * p.s,
                      color: p.palette.text(out: out).opacity(0.9), t: t, motion: motion)
    }

    private static func fillBubble(_ path: Path, rect: CGRect, out: Bool, palette: Palette, ctx: inout GraphicsContext) {
        if out {
            ctx.fill(path, with: .linearGradient(Gradient(colors: [palette.outTop.color, palette.outBottom.color]),
                                                 startPoint: CGPoint(x: 0, y: rect.minY), endPoint: CGPoint(x: 0, y: rect.maxY)))
        } else {
            ctx.fill(path, with: .color(palette.incoming.color))
        }
    }

    // MARK: Shared-place card art (a tiny drawn map, different per line)

    static func cardArt(w: CGFloat, h: CGFloat, s: CGFloat, rng: inout SeededRandom) -> [ArtLayer] {
        var layers: [ArtLayer] = []
        layers.append(ArtLayer(path: Path(CGRect(x: 0, y: 0, width: w, height: h)), color: PhoneKit.rgba(0xE3E7EC), stroke: 0))

        // Water: a soft shore across one corner.
        let left = rng.unit() < 0.5
        var water = Path()
        let a = h * rng.range(0.15, 0.45), b = w * rng.range(0.35, 0.6)
        if left {
            water.move(to: .zero); water.addLine(to: CGPoint(x: b, y: 0))
            water.addCurve(to: CGPoint(x: 0, y: h - a), control1: CGPoint(x: b * 0.75, y: h * 0.35), control2: CGPoint(x: b * 0.3, y: h - a * 0.6))
        } else {
            water.move(to: CGPoint(x: w, y: h)); water.addLine(to: CGPoint(x: w - b, y: h))
            water.addCurve(to: CGPoint(x: w, y: a), control1: CGPoint(x: w - b * 0.7, y: h * 0.6), control2: CGPoint(x: w - b * 0.25, y: a * 1.2))
        }
        water.closeSubpath()

        // Street grid, slightly turned.
        let angle = rng.range(-0.22, 0.22)
        let ca = cos(angle), sa = sin(angle)
        func rot(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            let dx = x - w / 2, dy = y - h / 2
            return CGPoint(x: w / 2 + dx * ca - dy * sa, y: h / 2 + dx * sa + dy * ca)
        }
        let step = max(w, h) / CGFloat(rng.range(4.2, 5.6))
        var grid = Path()
        var k: CGFloat = -w
        while k < 2 * w { grid.move(to: rot(k, -h)); grid.addLine(to: rot(k, 2 * h)); k += step }
        k = -h
        while k < 2 * h { grid.move(to: rot(-w, k)); grid.addLine(to: rot(2 * w, k)); k += step * 0.82 }

        // A park in one block.
        let px = w * rng.range(0.15, 0.6), py = h * rng.range(0.15, 0.5)
        let park = Path(roundedRect: CGRect(x: px, y: py, width: step * 0.9, height: step * 0.62), cornerRadius: 4 * s)

        // Main road: one gentle diagonal.
        var road = Path()
        road.move(to: CGPoint(x: -10, y: h * rng.range(0.55, 0.9)))
        road.addQuadCurve(to: CGPoint(x: w + 10, y: h * rng.range(0.1, 0.4)), control: CGPoint(x: w * 0.5, y: h * rng.range(0.3, 0.7)))

        // Route: along the grid, two turns, ending at the pin.
        let p0 = rot(w * 0.22, h * 0.78), p1 = rot(w * 0.22, h * 0.48), p2 = rot(w * 0.62, h * 0.48), p3 = rot(w * 0.62, h * 0.32)
        var route = Path()
        route.move(to: p0); route.addLine(to: p1); route.addLine(to: p2); route.addLine(to: p3)

        layers.append(ArtLayer(path: park, color: PhoneKit.rgba(0xB9DFA8), stroke: 0))
        layers.append(ArtLayer(path: grid, color: PhoneKit.rgba(0xFFFFFF), stroke: 3.2 * s))
        layers.append(ArtLayer(path: water, color: PhoneKit.rgba(0x9CCDF4), stroke: 0))
        layers.append(ArtLayer(path: road, color: PhoneKit.rgba(0xF6D98B), stroke: 6.5 * s))
        layers.append(ArtLayer(path: route, color: PhoneKit.rgba(0xFFFFFF), stroke: 8 * s))
        layers.append(ArtLayer(path: route, color: PhoneKit.rgba(0x6A47F0), stroke: 4.6 * s))
        let r0: CGFloat = 5 * s
        layers.append(ArtLayer(path: Path(ellipseIn: CGRect(x: p0.x - r0, y: p0.y - r0, width: 2 * r0, height: 2 * r0)),
                               color: PhoneKit.rgba(0x6A47F0), stroke: 0))
        let r1: CGFloat = 10 * s
        let pin = CGPoint(x: p3.x, y: p3.y - r1 * 1.3)
        var stem = Path()
        stem.move(to: CGPoint(x: pin.x - r1 * 0.55, y: pin.y + r1 * 0.6))
        stem.addLine(to: p3)
        stem.addLine(to: CGPoint(x: pin.x + r1 * 0.55, y: pin.y + r1 * 0.6))
        stem.closeSubpath()
        stem.addEllipse(in: CGRect(x: pin.x - r1, y: pin.y - r1, width: 2 * r1, height: 2 * r1))
        layers.append(ArtLayer(path: Path(ellipseIn: CGRect(x: p3.x - r1 * 0.7, y: p3.y - r1 * 0.22, width: r1 * 1.4, height: r1 * 0.44)),
                               color: PhoneKit.rgba(0x000000, 0.18), stroke: 0))
        layers.append(ArtLayer(path: stem, color: PhoneKit.rgba(0xFF5A5F), stroke: 0))
        layers.append(ArtLayer(path: Path(ellipseIn: CGRect(x: pin.x - r1 * 0.38, y: pin.y - r1 * 0.38, width: r1 * 0.76, height: r1 * 0.76)),
                               color: PhoneKit.rgba(0xFFFFFF), stroke: 0))
        return layers
    }
}
