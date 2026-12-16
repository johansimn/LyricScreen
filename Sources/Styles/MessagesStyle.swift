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

    /// A filled or stroked vector layer in a shared attachment card. An optional second colour
    /// and start/end points make a linear gradient; `alpha` fades the whole layer.
    struct ArtLayer: Sendable {
        let path: Path
        let color: RGBA
        let stroke: CGFloat           // 0 = fill
        let color2: RGBA?
        let start: CGPoint?
        let end: CGPoint?
        let alpha: Double

        init(path: Path, color: RGBA, stroke: CGFloat = 0, color2: RGBA? = nil,
             start: CGPoint? = nil, end: CGPoint? = nil, alpha: Double = 1) {
            self.path = path
            self.color = color
            self.stroke = stroke
            self.color2 = color2
            self.start = start
            self.end = end
            self.alpha = alpha
        }
    }

    enum CardAlign: Sendable { case leading, center, trailing }
    enum CardWeight: Sendable {
        case regular, medium, semibold, bold, heavy
        var swiftUI: Font.Weight {
            switch self {
            case .regular: return .regular
            case .medium: return .medium
            case .semibold: return .semibold
            case .bold: return .bold
            case .heavy: return .heavy
            }
        }
        var ns: NSFont.Weight {
            switch self {
            case .regular: return .regular
            case .medium: return .medium
            case .semibold: return .semibold
            case .bold: return .bold
            case .heavy: return .heavy
            }
        }
    }
    /// Text or an SF Symbol painted over the card art. Coordinates are relative to the card's
    /// top-left corner, so the same card works at every display scale.
    struct CardText: Sendable {
        let text: String
        let x: CGFloat
        let y: CGFloat
        let size: CGFloat
        let weight: CardWeight
        let color: RGBA
        let align: CardAlign
        let symbol: Bool

        init(_ text: String, x: CGFloat, y: CGFloat, size: CGFloat, weight: CardWeight = .medium,
             color: RGBA, align: CardAlign = .leading, symbol: Bool = false) {
            self.text = text
            self.x = x
            self.y = y
            self.size = size
            self.weight = weight
            self.color = color
            self.align = align
            self.symbol = symbol
        }
    }

    struct Card: Sendable {
        let artH: CGFloat
        let art: [ArtLayer]
        let texts: [CardText]
        let caption: String
        let captionSymbol: String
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
        let cardW = min(colW * 0.78, maxBubble)

        var rng = SeededRandom(env.seed, 0x6D7367)
        var out = rng.unit() < 0.5
        var runLeft = 1 + Int(rng.next() % 3)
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
            if line.words.count <= 12, let att = Self.attachment(for: line, index: li, env: env) {
                let artH = (cardW * 0.46).rounded()
                card = Self.makeCard(att, width: cardW, height: artH, s: s,
                                     captionMax: cardW - 2 * padH - 20 * s, env: env)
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
            if card != nil { windows.append((appear + 0.35, appear + 1.0, 60)) }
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
            let age = t - b.appear
            let reveal = motion ? Ease.outCubic(clamp01(age / 0.55)) : 1
            let zoom = 1.06 - 0.06 * reveal
            if zoom != 1 {
                a.translateBy(x: card.width / 2, y: card.artH / 2)
                a.scaleBy(x: zoom, y: zoom)
                a.translateBy(x: -card.width / 2, y: -card.artH / 2)
            }
            for layer in card.art {
                var lctx = a
                lctx.opacity *= layer.alpha
                if let c2 = layer.color2, let s0 = layer.start, let e0 = layer.end {
                    lctx.fill(layer.path, with: .linearGradient(Gradient(colors: [layer.color.color, c2.color]),
                                                                 startPoint: s0, endPoint: e0))
                } else if layer.stroke > 0 {
                    lctx.stroke(layer.path, with: .color(layer.color.color),
                                style: StrokeStyle(lineWidth: layer.stroke, lineCap: .round, lineJoin: .round))
                } else {
                    lctx.fill(layer.path, with: .color(layer.color.color))
                }
            }
            for tx in card.texts {
                let content: Text = tx.symbol
                    ? Text(Image(systemName: tx.text)).font(.system(size: tx.size, weight: tx.weight.swiftUI))
                    : Text(verbatim: tx.text).font(.system(size: tx.size, weight: tx.weight.swiftUI))
                let styled = content.foregroundStyle(tx.color.color)
                let anchor: UnitPoint = tx.align == .leading ? .leading : tx.align == .center ? .center : .trailing
                a.draw(styled, at: CGPoint(x: tx.x, y: tx.y), anchor: anchor)
            }
            // A single soft highlight sweeps across the art as the card settles in.
            if motion, age >= 0, age < 0.95 {
                let k = clamp01(age / 0.95)
                let sweepX = -card.width * 0.35 + (card.width * 1.65) * k
                var band = Path()
                band.move(to: CGPoint(x: sweepX - 42 * p.s, y: 0))
                band.addLine(to: CGPoint(x: sweepX + 18 * p.s, y: 0))
                band.addLine(to: CGPoint(x: sweepX - 18 * p.s, y: card.artH))
                band.addLine(to: CGPoint(x: sweepX - 78 * p.s, y: card.artH))
                band.closeSubpath()
                a.fill(band, with: .color(.white.opacity(0.16 * sin(.pi * k))))
            }
            textTop += card.artH
            let capY = rect.maxY - p.padV - 8 * p.s
            if !card.captionSymbol.isEmpty {
                g.draw(Text(Image(systemName: card.captionSymbol))
                        .font(.system(size: 13 * p.s, weight: .semibold))
                        .foregroundStyle(textColor.opacity(0.82)),
                       at: CGPoint(x: rect.minX + p.padH, y: capY), anchor: .leading)
                g.draw(Text(verbatim: card.caption).font(p.captionFont).foregroundStyle(textColor.opacity(0.72)),
                       at: CGPoint(x: rect.minX + p.padH + 17 * p.s, y: capY), anchor: .leading)
            } else {
                let pin = CGRect(x: rect.minX + p.padH, y: capY - 4.5 * p.s, width: 9 * p.s, height: 9 * p.s)
                g.fill(Path(ellipseIn: pin), with: .color(textColor.opacity(0.8)))
                g.draw(Text(verbatim: card.caption).font(p.captionFont).foregroundStyle(textColor.opacity(0.72)),
                       at: CGPoint(x: pin.maxX + 6 * p.s, y: capY), anchor: .leading)
            }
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

    // MARK: - Content-aware attachments

    struct PlaceInfo: Sendable {
        let key: String
        let name: String
        let short: String
        let region: String
        let code: String
        let feature: Int
    }

    struct Attachment: Sendable {
        enum Kind: Sendable {
            case place(Int, Bool)     // map feature, flight/route pair
            case weather(Int)
            case music(Int)
            case ticket(Int)
            case palette(Int)
            case specimen(Int)
            case link(Int)
            case photo(Int)
            case delivery(Int)
            case food(Int)
            case saved(Int)
            case widget(Int)
        }
        let kind: Kind
        let title: String
        let subtitle: String
        let caption: String
        let captionSymbol: String
        let accent: RGBA
        let n1: Int
        let n2: Int
        let n3: Int
        let extra: String

        init(kind: Kind, title: String, subtitle: String, caption: String, captionSymbol: String,
             accent: RGBA = RGBA(0.42, 0.32, 0.95), n1: Int = 0, n2: Int = 0, n3: Int = 0,
             extra: String = "") {
            self.kind = kind
            self.title = title
            self.subtitle = subtitle
            self.caption = caption
            self.captionSymbol = captionSymbol
            self.accent = accent
            self.n1 = n1
            self.n2 = n2
            self.n3 = n3
            self.extra = extra
        }
    }

    /// Longest keys first, so "john wayne airport" wins over "john wayne" and "new york" over "york".
    static let places: [PlaceInfo] = [
        PlaceInfo(key: "john wayne airport", name: "John Wayne Airport", short: "John Wayne", region: "Santa Ana, California", code: "SNA", feature: 0),
        PlaceInfo(key: "santa ana", name: "Santa Ana", short: "Santa Ana", region: "California", code: "SNA", feature: 0),
        PlaceInfo(key: "los angeles", name: "Los Angeles", short: "Los Angeles", region: "California", code: "LAX", feature: 0),
        PlaceInfo(key: "san francisco", name: "San Francisco", short: "San Francisco", region: "California", code: "SFO", feature: 0),
        PlaceInfo(key: "san diego", name: "San Diego", short: "San Diego", region: "California", code: "SAN", feature: 0),
        PlaceInfo(key: "santa monica", name: "Santa Monica", short: "Santa Monica", region: "California", code: "", feature: 0),
        PlaceInfo(key: "orange county", name: "Orange County", short: "Orange County", region: "California", code: "SNA", feature: 0),
        PlaceInfo(key: "new york", name: "New York", short: "New York", region: "New York", code: "JFK", feature: 1),
        PlaceInfo(key: "new york city", name: "New York", short: "New York", region: "New York", code: "JFK", feature: 1),
        PlaceInfo(key: "brooklyn", name: "Brooklyn", short: "Brooklyn", region: "New York", code: "JFK", feature: 1),
        PlaceInfo(key: "manhattan", name: "Manhattan", short: "Manhattan", region: "New York", code: "JFK", feature: 1),
        PlaceInfo(key: "london", name: "London", short: "London", region: "United Kingdom", code: "LHR", feature: 1),
        PlaceInfo(key: "paris", name: "Paris", short: "Paris", region: "France", code: "CDG", feature: 1),
        PlaceInfo(key: "amsterdam", name: "Amsterdam", short: "Amsterdam", region: "Netherlands", code: "AMS", feature: 2),
        PlaceInfo(key: "tokyo", name: "Tokyo", short: "Tokyo", region: "Japan", code: "HND", feature: 1),
        PlaceInfo(key: "shibuya", name: "Shibuya", short: "Shibuya", region: "Tokyo, Japan", code: "HND", feature: 1),
        PlaceInfo(key: "kerala", name: "Kerala", short: "Kerala", region: "India", code: "COK", feature: 3),
        PlaceInfo(key: "kochi", name: "Kochi", short: "Kochi", region: "Kerala, India", code: "COK", feature: 3),
        PlaceInfo(key: "munnar", name: "Munnar", short: "Munnar", region: "Kerala, India", code: "COK", feature: 3),
        PlaceInfo(key: "osaka", name: "Osaka", short: "Osaka", region: "Japan", code: "KIX", feature: 1),
        PlaceInfo(key: "umeda", name: "Umeda Sky Building", short: "Umeda", region: "Osaka, Japan", code: "KIX", feature: 1),
        PlaceInfo(key: "kyoto", name: "Kyoto", short: "Kyoto", region: "Japan", code: "KIX", feature: 3),
        PlaceInfo(key: "nara", name: "Nara", short: "Nara", region: "Japan", code: "KIX", feature: 3),
        PlaceInfo(key: "kobe", name: "Kobe", short: "Kobe", region: "Japan", code: "KIX", feature: 0),
        PlaceInfo(key: "yokohama", name: "Yokohama", short: "Yokohama", region: "Japan", code: "HND", feature: 0),
        PlaceInfo(key: "nagoya", name: "Nagoya", short: "Nagoya", region: "Japan", code: "NGO", feature: 1),
        PlaceInfo(key: "sapporo", name: "Sapporo", short: "Sapporo", region: "Hokkaido, Japan", code: "CTS", feature: 3),
        PlaceInfo(key: "fukuoka", name: "Fukuoka", short: "Fukuoka", region: "Japan", code: "FUK", feature: 0),
        PlaceInfo(key: "okinawa", name: "Okinawa", short: "Okinawa", region: "Japan", code: "OKA", feature: 3),
        PlaceInfo(key: "hokkaido", name: "Hokkaido", short: "Hokkaido", region: "Japan", code: "CTS", feature: 3),
        PlaceInfo(key: "mount fuji", name: "Mount Fuji", short: "Mt. Fuji", region: "Shizuoka, Japan", code: "", feature: 3),
        PlaceInfo(key: "fuji", name: "Mount Fuji", short: "Mt. Fuji", region: "Japan", code: "", feature: 3),
        PlaceInfo(key: "mumbai", name: "Mumbai", short: "Mumbai", region: "India", code: "BOM", feature: 0),
        PlaceInfo(key: "new delhi", name: "New Delhi", short: "Delhi", region: "India", code: "DEL", feature: 1),
        PlaceInfo(key: "delhi", name: "Delhi", short: "Delhi", region: "India", code: "DEL", feature: 1),
        PlaceInfo(key: "bengaluru", name: "Bengaluru", short: "Bengaluru", region: "India", code: "BLR", feature: 3),
        PlaceInfo(key: "bangalore", name: "Bangalore", short: "Bangalore", region: "India", code: "BLR", feature: 3),
        PlaceInfo(key: "chennai", name: "Chennai", short: "Chennai", region: "India", code: "MAA", feature: 0),
        PlaceInfo(key: "kolkata", name: "Kolkata", short: "Kolkata", region: "India", code: "CCU", feature: 1),
        PlaceInfo(key: "hyderabad", name: "Hyderabad", short: "Hyderabad", region: "India", code: "HYD", feature: 1),
        PlaceInfo(key: "goa", name: "Goa", short: "Goa", region: "India", code: "GOI", feature: 0),
        PlaceInfo(key: "seoul", name: "Seoul", short: "Seoul", region: "South Korea", code: "ICN", feature: 1),
        PlaceInfo(key: "busan", name: "Busan", short: "Busan", region: "South Korea", code: "PUS", feature: 0),
        PlaceInfo(key: "singapore", name: "Singapore", short: "Singapore", region: "Singapore", code: "SIN", feature: 0),
        PlaceInfo(key: "hong kong", name: "Hong Kong", short: "Hong Kong", region: "Hong Kong", code: "HKG", feature: 0),
        PlaceInfo(key: "shanghai", name: "Shanghai", short: "Shanghai", region: "China", code: "PVG", feature: 0),
        PlaceInfo(key: "beijing", name: "Beijing", short: "Beijing", region: "China", code: "PEK", feature: 1),
        PlaceInfo(key: "bangkok", name: "Bangkok", short: "Bangkok", region: "Thailand", code: "BKK", feature: 2),
        PlaceInfo(key: "sydney", name: "Sydney", short: "Sydney", region: "Australia", code: "SYD", feature: 0),
        PlaceInfo(key: "melbourne", name: "Melbourne", short: "Melbourne", region: "Australia", code: "MEL", feature: 0),
        PlaceInfo(key: "auckland", name: "Auckland", short: "Auckland", region: "New Zealand", code: "AKL", feature: 0),
        PlaceInfo(key: "toronto", name: "Toronto", short: "Toronto", region: "Canada", code: "YYZ", feature: 0),
        PlaceInfo(key: "vancouver", name: "Vancouver", short: "Vancouver", region: "Canada", code: "YVR", feature: 0),
        PlaceInfo(key: "montreal", name: "Montreal", short: "Montreal", region: "Canada", code: "YUL", feature: 1),
        PlaceInfo(key: "mexico city", name: "Mexico City", short: "Mexico City", region: "Mexico", code: "MEX", feature: 1),
        PlaceInfo(key: "rio", name: "Rio de Janeiro", short: "Rio", region: "Brazil", code: "GIG", feature: 0),
        PlaceInfo(key: "sao paulo", name: "São Paulo", short: "São Paulo", region: "Brazil", code: "GRU", feature: 1),
        PlaceInfo(key: "buenos aires", name: "Buenos Aires", short: "Buenos Aires", region: "Argentina", code: "EZE", feature: 1),
        PlaceInfo(key: "chicago", name: "Chicago", short: "Chicago", region: "Illinois", code: "ORD", feature: 0),
        PlaceInfo(key: "miami", name: "Miami", short: "Miami", region: "Florida", code: "MIA", feature: 0),
        PlaceInfo(key: "seattle", name: "Seattle", short: "Seattle", region: "Washington", code: "SEA", feature: 0),
        PlaceInfo(key: "portland", name: "Portland", short: "Portland", region: "Oregon", code: "PDX", feature: 3),
        PlaceInfo(key: "boston", name: "Boston", short: "Boston", region: "Massachusetts", code: "BOS", feature: 0),
        PlaceInfo(key: "atlanta", name: "Atlanta", short: "Atlanta", region: "Georgia", code: "ATL", feature: 1),
        PlaceInfo(key: "houston", name: "Houston", short: "Houston", region: "Texas", code: "IAH", feature: 1),
        PlaceInfo(key: "dallas", name: "Dallas", short: "Dallas", region: "Texas", code: "DFW", feature: 1),
        PlaceInfo(key: "austin", name: "Austin", short: "Austin", region: "Texas", code: "AUS", feature: 1),
        PlaceInfo(key: "denver", name: "Denver", short: "Denver", region: "Colorado", code: "DEN", feature: 3),
        PlaceInfo(key: "phoenix", name: "Phoenix", short: "Phoenix", region: "Arizona", code: "PHX", feature: 3),
        PlaceInfo(key: "las vegas", name: "Las Vegas", short: "Las Vegas", region: "Nevada", code: "LAS", feature: 3),
        PlaceInfo(key: "vegas", name: "Las Vegas", short: "Las Vegas", region: "Nevada", code: "LAS", feature: 3),
        PlaceInfo(key: "new orleans", name: "New Orleans", short: "New Orleans", region: "Louisiana", code: "MSY", feature: 0),
        PlaceInfo(key: "nashville", name: "Nashville", short: "Nashville", region: "Tennessee", code: "BNA", feature: 1),
        PlaceInfo(key: "detroit", name: "Detroit", short: "Detroit", region: "Michigan", code: "DTW", feature: 1),
        PlaceInfo(key: "philadelphia", name: "Philadelphia", short: "Philadelphia", region: "Pennsylvania", code: "PHL", feature: 1),
        PlaceInfo(key: "washington", name: "Washington", short: "Washington", region: "District of Columbia", code: "DCA", feature: 1),
        PlaceInfo(key: "honolulu", name: "Honolulu", short: "Honolulu", region: "Hawaii", code: "HNL", feature: 3),
        PlaceInfo(key: "hawaii", name: "Hawaii", short: "Hawaii", region: "United States", code: "HNL", feature: 3),
        PlaceInfo(key: "berlin", name: "Berlin", short: "Berlin", region: "Germany", code: "BER", feature: 1),
        PlaceInfo(key: "munich", name: "Munich", short: "Munich", region: "Germany", code: "MUC", feature: 1),
        PlaceInfo(key: "rome", name: "Rome", short: "Rome", region: "Italy", code: "FCO", feature: 1),
        PlaceInfo(key: "milan", name: "Milan", short: "Milan", region: "Italy", code: "MXP", feature: 1),
        PlaceInfo(key: "venice", name: "Venice", short: "Venice", region: "Italy", code: "VCE", feature: 2),
        PlaceInfo(key: "madrid", name: "Madrid", short: "Madrid", region: "Spain", code: "MAD", feature: 1),
        PlaceInfo(key: "barcelona", name: "Barcelona", short: "Barcelona", region: "Spain", code: "BCN", feature: 0),
        PlaceInfo(key: "lisbon", name: "Lisbon", short: "Lisbon", region: "Portugal", code: "LIS", feature: 0),
        PlaceInfo(key: "vienna", name: "Vienna", short: "Vienna", region: "Austria", code: "VIE", feature: 1),
        PlaceInfo(key: "prague", name: "Prague", short: "Prague", region: "Czechia", code: "PRG", feature: 1),
        PlaceInfo(key: "stockholm", name: "Stockholm", short: "Stockholm", region: "Sweden", code: "ARN", feature: 2),
        PlaceInfo(key: "oslo", name: "Oslo", short: "Oslo", region: "Norway", code: "OSL", feature: 0),
        PlaceInfo(key: "copenhagen", name: "Copenhagen", short: "Copenhagen", region: "Denmark", code: "CPH", feature: 2),
        PlaceInfo(key: "helsinki", name: "Helsinki", short: "Helsinki", region: "Finland", code: "HEL", feature: 0),
        PlaceInfo(key: "reykjavik", name: "Reykjavik", short: "Reykjavik", region: "Iceland", code: "KEF", feature: 3),
        PlaceInfo(key: "dublin", name: "Dublin", short: "Dublin", region: "Ireland", code: "DUB", feature: 0),
        PlaceInfo(key: "edinburgh", name: "Edinburgh", short: "Edinburgh", region: "Scotland", code: "EDI", feature: 1),
        PlaceInfo(key: "manchester", name: "Manchester", short: "Manchester", region: "United Kingdom", code: "MAN", feature: 1),
        PlaceInfo(key: "liverpool", name: "Liverpool", short: "Liverpool", region: "United Kingdom", code: "LPL", feature: 0),
        PlaceInfo(key: "glasgow", name: "Glasgow", short: "Glasgow", region: "Scotland", code: "GLA", feature: 1),
        PlaceInfo(key: "dubai", name: "Dubai", short: "Dubai", region: "United Arab Emirates", code: "DXB", feature: 3),
        PlaceInfo(key: "cairo", name: "Cairo", short: "Cairo", region: "Egypt", code: "CAI", feature: 3),
        PlaceInfo(key: "cape town", name: "Cape Town", short: "Cape Town", region: "South Africa", code: "CPT", feature: 0),
        PlaceInfo(key: "lagos", name: "Lagos", short: "Lagos", region: "Nigeria", code: "LOS", feature: 0),
        PlaceInfo(key: "nairobi", name: "Nairobi", short: "Nairobi", region: "Kenya", code: "NBO", feature: 3),
        PlaceInfo(key: "istanbul", name: "Istanbul", short: "Istanbul", region: "Türkiye", code: "IST", feature: 0),
        PlaceInfo(key: "athens", name: "Athens", short: "Athens", region: "Greece", code: "ATH", feature: 0),
        PlaceInfo(key: "tel aviv", name: "Tel Aviv", short: "Tel Aviv", region: "Israel", code: "TLV", feature: 0),
        PlaceInfo(key: "moscow", name: "Moscow", short: "Moscow", region: "Russia", code: "SVO", feature: 1),
        PlaceInfo(key: "lax", name: "Los Angeles", short: "Los Angeles", region: "California · LAX", code: "LAX", feature: 0),
        PlaceInfo(key: "jfk", name: "New York", short: "New York", region: "New York · JFK", code: "JFK", feature: 1),
        PlaceInfo(key: "lhr", name: "London", short: "London", region: "United Kingdom · LHR", code: "LHR", feature: 1),
        PlaceInfo(key: "cdg", name: "Paris", short: "Paris", region: "France · CDG", code: "CDG", feature: 1),
        PlaceInfo(key: "ams", name: "Amsterdam", short: "Amsterdam", region: "Netherlands · AMS", code: "AMS", feature: 2),
        PlaceInfo(key: "hnd", name: "Tokyo", short: "Tokyo", region: "Japan · HND", code: "HND", feature: 1),
        PlaceInfo(key: "nrt", name: "Tokyo", short: "Tokyo", region: "Japan · NRT", code: "NRT", feature: 1),
        PlaceInfo(key: "kix", name: "Osaka", short: "Osaka", region: "Japan · KIX", code: "KIX", feature: 1),
        PlaceInfo(key: "sna", name: "John Wayne Airport", short: "John Wayne", region: "Santa Ana, California · SNA", code: "SNA", feature: 0),
        PlaceInfo(key: "cok", name: "Kochi", short: "Kochi", region: "Kerala, India · COK", code: "COK", feature: 3),
    ].sorted { $0.key.split(separator: " ").count > $1.key.split(separator: " ").count }

    static func tokens(of line: LyricLine) -> [String] {
        line.words.flatMap { word -> [String] in
            word.text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        }
    }

    static func detectPlaces(_ tokens: [String]) -> [PlaceInfo] {
        var used = [Bool](repeating: false, count: tokens.count)
        var found: [(Int, PlaceInfo)] = []
        for place in places {
            let parts = place.key.split(separator: " ").map(String.init)
            guard parts.count > 0, parts.count <= tokens.count else { continue }
            var i = 0
            while i + parts.count <= tokens.count {
                if !used[i..<(i + parts.count)].contains(true) && Array(tokens[i..<(i + parts.count)]) == parts {
                    for k in i..<(i + parts.count) { used[k] = true }
                    found.append((i, place))
                    i += parts.count
                } else {
                    i += 1
                }
            }
        }
        var seen = Set<String>()
        return found.sorted { $0.0 < $1.0 }.map(\.1).filter { seen.insert($0.name).inserted }
    }

    static func attachment(for line: LyricLine, index li: Int, env: StyleEnvironment) -> Attachment? {
        let tk = tokens(of: line)
        guard !tk.isEmpty else { return nil }
        let phrase = " " + tk.joined(separator: " ") + " "
        let set = Set(tk)
        func has(_ words: [String]) -> Bool { words.contains { set.contains($0) } }
        func hasAnyPrefix(_ prefixes: [String]) -> Bool { tk.contains { t in prefixes.contains { t.hasPrefix($0) } } }
        var rng = SeededRandom(env.seed ^ stableHash(line.text), 0xCA2D &+ UInt64(li))

        // 1. Places and routes: the richest attachment, and the reason people share a location.
        let found = detectPlaces(tk)
        if let first = found.first {
            if found.count >= 2 {
                let a = found[0], b = found[1]
                let travel = has(["flight", "flights", "flying", "fly", "flew", "airport", "airports", "plane", "airplane", "boarding", "departure", "departures", "terminal", "airline"]) || !a.code.isEmpty || !b.code.isEmpty
                let mins = travel ? Int(rng.range(85, 735)) : Int(rng.range(22, 420))
                let km = travel ? Int(rng.range(420, 9400)) : Int(rng.range(8, 760))
                let h = mins / 60, m = mins % 60
                let dur = h > 0 ? "\(h)h \(String(format: "%02d", m))m" : "\(m) min"
                let ca = a.code.isEmpty ? a.short : a.code
                let cb = b.code.isEmpty ? b.short : b.code
                let label = travel ? "Flight" : "Route"
                let cap = "\(ca) → \(cb) · \(travel ? dur : "\(km) km")"
                return Attachment(kind: .place(a.feature, travel), title: "\(ca) → \(cb)",
                                  subtitle: "\(label) · \(a.name) to \(b.name)", caption: cap,
                                  captionSymbol: travel ? "airplane" : "map.fill",
                                  n1: mins, n2: km, extra: "\(a.short)|\(b.short)|\(ca)|\(cb)")
            }
            let dist = rng.range(0.4, 18.0)
            let mins = max(2, Int((dist / 0.32).rounded()))
            let code = first.code.isEmpty ? "" : " · \(first.code)"
            return Attachment(kind: .place(first.feature, false), title: first.name,
                              subtitle: first.region + code,
                              caption: String(format: "Shared a place · %.1f km · %d min", dist, mins),
                              captionSymbol: "mappin.and.ellipse",
                              n1: mins, n2: Int((dist * 10).rounded()), extra: first.code)
        }

        // 2. Weather.
        if let (cond, title, symbol) = detectWeather(tk, phrase: phrase) {
            let range: (Int, Int)
            switch cond {
            case 0: range = (19, 27)
            case 1: range = (31, 39)
            case 2: range = (12, 19)
            case 3: range = (14, 20)
            case 4: range = (-7, 1)
            case 5: range = (11, 18)
            case 6: range = (13, 20)
            default: range = (9, 15)
            }
            let low = Int(rng.range(Double(range.0), Double(range.0 + 4)))
            let high = Int(rng.range(Double(max(range.1 - 4, range.0 + 4)), Double(range.1)))
            let temp = cond == 1 ? high - Int(rng.range(0, 3)) : Int(rng.range(Double(low + 1), Double(high)))
            return Attachment(kind: .weather(cond), title: title, subtitle: "Local forecast",
                              caption: "Weather · \(title) · H \(high)° L \(low)°", captionSymbol: symbol,
                              n1: temp, n2: high, n3: low)
        }

        // 3. Tickets, concerts, journeys.
        if has(["ticket", "tickets", "concert", "concerts", "festival", "festivals", "boarding", "pass", "flight", "flights", "airport", "train", "trains", "station", "subway", "tour", "venue", "admission", "reservation", "booking", "stage"]) {
            let event = (has(["concert", "concerts", "festival", "festivals", "tour", "stage"]) ? "Live in concert" : has(["flight", "flights", "airport", "boarding"]) ? "Boarding pass" : "Admit one")
            let title = trimmedTitle(line.text, max: 24)
            let gate = String(format: "%@%02d", ["A", "B", "C", "D"][Int(rng.next() % 4)], 2 + Int(rng.next() % 28))
            let row = 2 + Int(rng.next() % 18), seat = 2 + Int(rng.next() % 28)
            return Attachment(kind: .ticket(Int(rng.next() % 3)), title: title,
                              subtitle: "\(event) · Sat, 8:00 PM",
                              caption: "Ticket · \(event) · Gate \(gate) · Row \(row)", captionSymbol: "ticket.fill",
                              n1: row, n2: seat, extra: gate)
        }

        // 4. Mail, parcels and deliveries.
        if has(["package", "packages", "parcel", "parcels", "delivery", "deliver", "delivered", "delivering", "mail", "letter", "letters", "envelope", "shipping", "shipment", "order", "orders", "ordered", "box", "boxes", "courier"]) {
            let item = (has(["letter", "letters", "envelope", "mail"]) ? "Letter" : has(["order", "orders", "ordered"]) ? "Order" : "Package")
            let eta = 4 + Int(rng.next() % 18)
            return Attachment(kind: .delivery(Int(rng.next() % 2)), title: "\(item) on the way",
                              subtitle: "Arriving today · \(eta) min away",
                              caption: "Delivery · \(item) · Arriving today", captionSymbol: "shippingbox.fill",
                              n1: eta, n2: 1 + Int(rng.next() % 12), extra: item)
        }

        // 5. Food and drink.
        let foodMap: [(String, String, Bool)] = [
            ("coffee", "Coffee", true), ("tea", "Tea", true), ("wine", "Wine", true),
            ("beer", "Beer", true), ("drink", "Drink", true), ("drinks", "Drinks", true),
            ("champagne", "Champagne", true), ("cocktail", "Cocktail", true), ("cocktails", "Cocktails", true),
            ("juice", "Juice", true), ("dinner", "Dinner", false), ("lunch", "Lunch", false),
            ("breakfast", "Breakfast", false), ("brunch", "Brunch", false), ("cake", "Cake", false),
            ("chocolate", "Chocolate", false), ("sugar", "Something sweet", false), ("sweets", "Sweets", false),
            ("pizza", "Pizza", false), ("pasta", "Pasta", false), ("burger", "Burger", false),
            ("fries", "Fries", false), ("toast", "Toast", false), ("soup", "Soup", false),
            ("salad", "Salad", false), ("bread", "Bread", false), ("cheese", "Cheese", false),
            ("dessert", "Dessert", false), ("food", "Food", false), ("eat", "Food", false),
            ("eating", "Food", false), ("cook", "Home cooking", false), ("cooking", "Home cooking", false),
            ("kitchen", "Home cooking", false), ("restaurant", "Table for two", false),
            ("cafe", "Coffee", true), ("bar", "Drinks", true),
        ]
        if let hit = foodMap.first(where: { set.contains($0.0) }) {
            let price = rng.range(3.2, 14.5)
            let ready = 3 + Int(rng.next() % 12)
            return Attachment(kind: .food(hit.2 ? 0 : 1), title: hit.1,
                              subtitle: hit.2 ? "Order ahead · Ready in \(ready) min" : "Order ahead · Ready in \(ready) min",
                              caption: "Order · \(hit.1) · $\(String(format: "%.2f", price))",
                              captionSymbol: hit.2 ? "cup.and.saucer.fill" : "fork.knife",
                              n1: ready, n2: Int((price * 100).rounded()))
        }

        // 6. Music and sound.
        if has(["music", "song", "songs", "sing", "sings", "singing", "sang", "voice", "voices", "beat", "beats", "rhythm", "rhythms", "dance", "dancing", "danced", "radio", "record", "records", "vinyl", "album", "albums", "playlist", "playlists", "guitar", "guitars", "piano", "pianos", "drum", "drums", "bass", "melody", "melodies", "tune", "tunes", "sound", "sounds", "headphones", "echo", "echoes", "stereo", "band", "bands", "chorus", "hum", "humming", "whistle", "whistling"]) {
            let title = trimmedTitle(line.text, max: 26)
            let secs = 145 + Int(rng.next() % 115)
            return Attachment(kind: .music(Int(rng.next() % 2)), title: title,
                              subtitle: "Lyric Radio · Now playing",
                              caption: "Music · Now playing · \(secs / 60):\(String(format: "%02d", secs % 60))",
                              captionSymbol: "music.note", n1: secs)
        }

        // 7. Colour and palette.
        if has(["color", "colors", "colour", "colours", "highlight", "highlights", "highlighted", "paint", "painted", "painting", "shade", "shades", "hue", "hues", "palette", "pigment", "dye", "rainbow", "neon", "glow", "glowing"]) {
            let title = phrase.contains(" highlight ") ? "Highlight color" : phrase.contains(" colour ") || phrase.contains(" color ") ? "Color palette" : "Album palette"
            return Attachment(kind: .palette(0), title: title, subtitle: "Colors from this song",
                              caption: "Palette · Album colors", captionSymbol: "paintpalette.fill")
        }

        // 8. Type and typography.
        let fontWords = ["font", "fonts", "typeface", "typefaces", "typography", "serif", "italic", "calligraphy", "handwriting", "bold", "fontsize"]
        if has(fontWords) || phrase.contains(" font size ") || phrase.contains(" text size ") || (phrase.contains(" size ") && (has(["adjust", "bigger", "smaller", "large", "small"]) && has(["text", "words", "letter", "letters", "font"]))) {
            let sizeVariant = phrase.contains(" size ") || phrase.contains(" bigger ") || phrase.contains(" smaller ")
            let title = sizeVariant ? "Text size" : trimmedTitle(line.text, max: 24)
            return Attachment(kind: .specimen(sizeVariant ? 1 : 0), title: title,
                              subtitle: sizeVariant ? "Small · Default · Large" : "SF Pro · Bold",
                              caption: sizeVariant ? "Typography · Text size" : "Typography · Type specimen",
                              captionSymbol: "textformat")
        }

        // 9. Photos, skies and memories.
        if has(["photo", "photos", "photograph", "photographs", "picture", "pictures", "pic", "pics", "camera", "cameras", "memory", "memories", "snapshot", "polaroid", "sunset", "sunrise", "sky", "skies", "star", "stars", "moon", "moonlight", "mountain", "mountains", "ocean", "sea", "beach", "scene", "mirror", "shadow", "shadows", "horizon", "sunbeam"]) {
            let scene = has(["sunset", "sunrise", "sunbeam", "horizon", "daylight"]) ? 0 : has(["night", "moon", "moonlight", "star", "stars", "shadow", "shadows"]) ? 1 : has(["mountain", "mountains", "ocean", "sea", "beach"]) ? 2 : Int(rng.next() % 3)
            let title = trimmedTitle(line.text, max: 24)
            let date = ["JUN 14", "JUL 02", "AUG 21", "SEP 09", "MAY 18"][Int(rng.next() % 5)]
            return Attachment(kind: .photo(scene), title: title, subtitle: "\(date) · Shared memory",
                              caption: "Photo · Shared memory", captionSymbol: "photo.fill",
                              n1: Int(rng.next() % 12) + 1)
        }

        // 10. Lock-screen widgets and pinnings.
        if phrase.contains(" lock screen ") || phrase.contains(" home screen ") || has(["widget", "widgets", "notification", "notifications", "lockscreen"]) {
            let title = trimmedTitle(line.text, max: 26)
            return Attachment(kind: .widget(0), title: title, subtitle: "Lock Screen · Widget preview",
                              caption: "Widget · Lock Screen", captionSymbol: "lock.fill")
        }
        if has(["pin", "pins", "pinned", "favorite", "favorites", "favourite", "favourites", "bookmark", "bookmarks", "save", "saved"]) {
            let count = 2 + Int(rng.next() % 4)
            return Attachment(kind: .saved(0), title: "Pinned to favorites", subtitle: "\(count) styles · Lock Screen",
                              caption: "Saved · Favorites · \(count) styles", captionSymbol: "star.fill", n1: count)
        }

        // 11. Links, previews and video.
        if phrase.contains(" full screen ") || phrase.contains(" live lyrics ") || has(["trailer", "episode", "clip", "video", "videos", "movie", "movies", "film", "films"]) {
            let title = trimmedTitle(line.text, max: 26)
            let secs = 24 + Int(rng.next() % 110)
            return Attachment(kind: .link(1), title: title, subtitle: "LyricScreen · Full Screen",
                              caption: "Video · \(secs / 60):\(String(format: "%02d", secs % 60))",
                              captionSymbol: "play.rectangle.fill", n1: secs)
        }
        if has(["preview", "previews", "link", "links", "story", "stories", "article", "articles", "website", "site", "trailer"]) {
            let title = trimmedTitle(line.text, max: 26)
            let slug = tk.filter { $0.count > 2 && !["the", "and", "for", "your", "with"].contains($0) }.prefix(1).joined()
            return Attachment(kind: .link(0), title: title, subtitle: "lyricscreen.app/\(slug.isEmpty ? "preview" : slug)",
                              caption: "Link preview · lyricscreen.app", captionSymbol: "link")
        }
        return nil
    }

    static func detectWeather(_ tk: [String], phrase: String) -> (Int, String, String)? {
        let s = Set(tk)
        func has(_ words: [String]) -> Bool { words.contains { s.contains($0) } }
        if has(["thunder", "thunderstorm", "lightning", "storm", "storms", "stormy", "hurricane", "tornado"]) { return (3, "Thunderstorms", "cloud.bolt.rain.fill") }
        if has(["rain", "rains", "rained", "raining", "rainy", "raindrop", "raindrops", "drizzle", "drizzling", "pour", "pouring", "monsoon", "umbrella", "umbrellas"]) { return (2, "Rain", "cloud.rain.fill") }
        if has(["snow", "snows", "snowed", "snowing", "snowy", "snowflake", "snowflakes", "blizzard", "winter", "frost", "frozen", "freeze", "freezing"]) { return (4, "Snow", "cloud.snow.fill") }
        if has(["hot", "heat", "boiling", "scorching", "sweat", "sweating"]) { return (1, "Sunny & hot", "thermometer.sun.fill") }
        if has(["wind", "winds", "windy", "breeze", "breezy", "gust", "gale"]) { return (6, "Windy", "wind") }
        if has(["fog", "foggy", "mist", "misty", "haze", "hazy"]) { return (7, "Foggy", "cloud.fog.fill") }
        if has(["cloud", "clouds", "cloudy", "overcast", "gloomy"]) { return (5, "Cloudy", "cloud.fill") }
        if has(["sun", "sunny", "sunshine", "sunlight", "daylight", "summer", "clear"]) || phrase.contains(" blue sky ") { return (0, "Sunny", "sun.max.fill") }
        return nil
    }

    static func trimmedTitle(_ text: String, max chars: Int) -> String {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count > chars else { return clean }
        return String(clean.prefix(chars - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }

    // MARK: - Card construction

    static func makeCard(_ att: Attachment, width w: CGFloat, height h: CGFloat, s: CGFloat,
                         captionMax: CGFloat, env: StyleEnvironment) -> Card {
        var rng = SeededRandom(env.seed ^ stableHash(att.title + "|" + att.caption), 0x517C &+ UInt64(att.n1 &+ att.n3 &* 17))
        let built: ([ArtLayer], [CardText])
        switch att.kind {
        case .place(let feature, let flight):
            built = placeArt(att, feature: feature, flight: flight, w: w, h: h, s: s, rng: &rng)
        case .weather(let cond):
            built = weatherArt(att, cond: cond, w: w, h: h, s: s, rng: &rng)
        case .music(let variant):
            built = musicArt(att, variant: variant, w: w, h: h, s: s, env: env, rng: &rng)
        case .ticket(let variant):
            built = ticketArt(att, variant: variant, w: w, h: h, s: s, rng: &rng)
        case .palette:
            built = paletteArt(att, w: w, h: h, s: s, env: env)
        case .specimen(let variant):
            built = specimenArt(att, variant: variant, w: w, h: h, s: s, rng: &rng)
        case .link(let variant):
            built = linkArt(att, variant: variant, w: w, h: h, s: s, rng: &rng)
        case .photo(let scene):
            built = photoArt(att, scene: scene, w: w, h: h, s: s, env: env, rng: &rng)
        case .delivery(let variant):
            built = deliveryArt(att, variant: variant, w: w, h: h, s: s, rng: &rng)
        case .food(let variant):
            built = foodArt(att, variant: variant, w: w, h: h, s: s, rng: &rng)
        case .saved:
            built = savedArt(att, w: w, h: h, s: s, env: env, rng: &rng)
        case .widget:
            built = widgetArt(att, w: w, h: h, s: s, env: env, rng: &rng)
        }
        let cap = PhoneKit.truncate(att.caption, PhoneKit.nsFont(13.5 * s, .medium), max(captionMax, 40 * s))
        return Card(artH: h, art: built.0, texts: built.1, caption: cap, captionSymbol: att.captionSymbol, width: w)
    }

    // MARK: - Shared art helpers

    @inline(__always) static func rr(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> Path {
        Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r, style: .continuous)
    }
    @inline(__always) static func orb(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
    }
    @inline(__always) static func rgb(_ hex: UInt32, _ a: Double = 1) -> RGBA { PhoneKit.rgba(hex, a) }
    static func hexString(_ c: RGBA) -> String {
        String(format: "#%02X%02X%02X", Int((clamp01(c.r) * 255).rounded()), Int((clamp01(c.g) * 255).rounded()), Int((clamp01(c.b) * 255).rounded()))
    }
    static func bg(_ w: CGFloat, _ h: CGFloat, _ top: RGBA, _ bottom: RGBA) -> ArtLayer {
        ArtLayer(path: Path(CGRect(x: 0, y: 0, width: w, height: h)), color: top, stroke: 0,
                 color2: bottom, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: h))
    }
    static func fit(_ text: String, _ size: CGFloat, _ weight: CardWeight, _ maxW: CGFloat) -> String {
        PhoneKit.truncate(text, PhoneKit.nsFont(size, weight.ns), maxW)
    }
    static func addPin(_ layers: inout [ArtLayer], at pt: CGPoint, color: RGBA, s: CGFloat) {
        let r = 9 * s
        let top = CGPoint(x: pt.x, y: pt.y - r * 2.15)
        layers.append(ArtLayer(path: orb(pt.x, pt.y, r * 0.85), color: rgb(0x000000, 0.18)))
        var stem = Path()
        stem.move(to: CGPoint(x: top.x - r * 0.55, y: top.y + r * 0.72))
        stem.addLine(to: pt)
        stem.addLine(to: CGPoint(x: top.x + r * 0.55, y: top.y + r * 0.72))
        stem.closeSubpath()
        stem.addEllipse(in: CGRect(x: top.x - r, y: top.y - r, width: 2 * r, height: 2 * r))
        layers.append(ArtLayer(path: stem, color: color))
        layers.append(ArtLayer(path: orb(top.x, top.y, r * 0.4), color: rgb(0xFFFFFF)))
    }

    // MARK: - Maps / places

    static func placeArt(_ att: Attachment, feature: Int, flight: Bool, w: CGFloat, h: CGFloat, s: CGFloat,
                         rng: inout SeededRandom) -> ([ArtLayer], [CardText]) {
        var layers: [ArtLayer] = []
        var texts: [CardText] = []
        let dark = rgb(0x172033, 0.92)
        let landTop: RGBA, landBottom: RGBA
        switch feature {
        case 0: landTop = rgb(0xE9E6DC); landBottom = rgb(0xD7D4C8)
        case 2: landTop = rgb(0xE5EBE2); landBottom = rgb(0xD4DDD4)
        case 3: landTop = rgb(0xE4EAD8); landBottom = rgb(0xCFD9BE)
        default: landTop = rgb(0xECECF1); landBottom = rgb(0xDADBE3)
        }
        layers.append(bg(w, h, landTop, landBottom))
        let water = rgb(0x8FC5E8)
        let waterLight = rgb(0xB8DBF2)

        // Water: each place gets a recognisable landscape silhouette.
        switch feature {
        case 0: // coast
            var shore = Path()
            shore.move(to: CGPoint(x: 0, y: 0))
            shore.addLine(to: CGPoint(x: w * 0.3, y: 0))
            shore.addCurve(to: CGPoint(x: w * 0.05, y: h), control1: CGPoint(x: w * 0.18, y: h * 0.35), control2: CGPoint(x: w * 0.24, y: h * 0.72))
            shore.addLine(to: CGPoint(x: 0, y: h)); shore.closeSubpath()
            layers.append(ArtLayer(path: shore, color: water))
            var foam = Path()
            foam.move(to: CGPoint(x: w * 0.3, y: 0))
            foam.addCurve(to: CGPoint(x: w * 0.05, y: h), control1: CGPoint(x: w * 0.18, y: h * 0.35), control2: CGPoint(x: w * 0.24, y: h * 0.72))
            layers.append(ArtLayer(path: foam, color: rgb(0xFFFFFF, 0.55), stroke: 3 * s))
        case 2: // canals
            let c = CGPoint(x: w * 0.5, y: h * 0.54)
            layers.append(ArtLayer(path: orb(c.x, c.y, h * 0.28), color: waterLight))
            layers.append(ArtLayer(path: orb(c.x, c.y, h * 0.18), color: water))
            layers.append(ArtLayer(path: orb(c.x, c.y, h * 0.09), color: waterLight))
            var canal = Path()
            canal.addArc(center: c, radius: h * 0.4, startAngle: .degrees(200), endAngle: .degrees(350), clockwise: false)
            canal.addArc(center: c, radius: h * 0.52, startAngle: .degrees(20), endAngle: .degrees(140), clockwise: false)
            layers.append(ArtLayer(path: canal, color: water, stroke: 8 * s))
        case 3: // river and green
            var river = Path()
            river.move(to: CGPoint(x: w * 0.72, y: 0))
            river.addCurve(to: CGPoint(x: w * 0.38, y: h), control1: CGPoint(x: w * 0.56, y: h * 0.34), control2: CGPoint(x: w * 0.58, y: h * 0.68))
            layers.append(ArtLayer(path: river, color: water, stroke: 18 * s))
            layers.append(ArtLayer(path: river, color: waterLight, stroke: 6 * s))
        default: // river through an urban grid
            var river = Path()
            river.move(to: CGPoint(x: -10, y: h * 0.28))
            river.addCurve(to: CGPoint(x: w + 10, y: h * 0.74), control1: CGPoint(x: w * 0.32, y: h * 0.56), control2: CGPoint(x: w * 0.66, y: h * 0.38))
            layers.append(ArtLayer(path: river, color: water, stroke: 17 * s))
            layers.append(ArtLayer(path: river, color: waterLight, stroke: 5 * s))
        }

        // Parks.
        let parkColor = rgb(0xBBDFA8)
        for _ in 0..<(feature == 3 ? 4 : 2) {
            let a = rng.range(0.28, 0.82), b = rng.range(0.16, 0.84)
            let pw = rng.range(h * 0.16, h * 0.34), ph = pw * rng.range(0.5, 0.8)
            layers.append(ArtLayer(path: rr(w * a - pw / 2, h * b - ph / 2, pw, ph, 6 * s), color: parkColor.alpha(0.88)))
        }

        // Street grid, slightly turned.
        let angle = rng.range(-0.2, 0.2)
        let ca = cos(angle), sa = sin(angle)
        func rot(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            let dx = x - w / 2, dy = y - h / 2
            return CGPoint(x: w / 2 + dx * ca - dy * sa, y: h / 2 + dx * sa + dy * ca)
        }
        let step = max(w, h) / CGFloat(feature == 1 ? 4.4 : 5.2)
        var grid = Path()
        var k: CGFloat = -w
        while k < 2 * w { grid.move(to: rot(k, -h)); grid.addLine(to: rot(k, 2 * h)); k += step }
        k = -h
        while k < 2 * h { grid.move(to: rot(-w, k)); grid.addLine(to: rot(2 * w, k)); k += step * 0.84 }
        layers.append(ArtLayer(path: grid, color: rgb(0xFFFFFF, 0.86), stroke: 2.8 * s))

        // Main road / promenade.
        var road = Path()
        road.move(to: CGPoint(x: -8, y: h * rng.range(0.56, 0.86)))
        road.addQuadCurve(to: CGPoint(x: w + 8, y: h * rng.range(0.14, 0.42)),
                          control: CGPoint(x: w * 0.5, y: h * rng.range(0.32, 0.7)))
        layers.append(ArtLayer(path: road, color: rgb(0xF4D58C), stroke: 5.8 * s))

        // Route and pins.
        let p0 = rot(w * 0.2, h * 0.78), p3 = rot(w * 0.66, h * 0.36)
        let p1 = rot(w * 0.22, h * 0.5), p2 = rot(w * 0.6, h * 0.48)
        var route = Path()
        if flight {
            route.move(to: p0)
            route.addQuadCurve(to: p3, control: CGPoint(x: w * 0.46, y: h * 0.12))
        } else {
            route.move(to: p0); route.addLine(to: p1); route.addLine(to: p2); route.addLine(to: p3)
        }
        let routeColor = flight ? rgb(0x1E7CF0) : rgb(0x4E58F5)
        layers.append(ArtLayer(path: route, color: rgb(0xFFFFFF, 0.95), stroke: 8 * s))
        layers.append(ArtLayer(path: route, color: routeColor, stroke: 4.4 * s))
        if flight {
            layers.append(ArtLayer(path: orb(p0.x, p0.y, 4.2 * s), color: rgb(0xFFFFFF)))
            layers.append(ArtLayer(path: orb(p0.x, p0.y, 2.5 * s), color: routeColor))
            addPin(&layers, at: p3, color: rgb(0xFF4D5E), s: s)
        } else {
            layers.append(ArtLayer(path: orb(p0.x, p0.y, 4.2 * s), color: rgb(0xFFFFFF)))
            layers.append(ArtLayer(path: orb(p0.x, p0.y, 2.5 * s), color: routeColor))
            addPin(&layers, at: p3, color: rgb(0xFF4D5E), s: s)
        }

        // Top pills: map/flight label and distance or duration.
        let pillBG = rgb(0xFFFFFF, 0.94)
        layers.append(ArtLayer(path: rr(12 * s, 12 * s, 80 * s, 26 * s, 13 * s), color: pillBG))
        layers.append(ArtLayer(path: rr(w - 106 * s, 12 * s, 94 * s, 26 * s, 13 * s), color: pillBG))
        let leftSymbol = flight ? "airplane" : "mappin.and.ellipse"
        let leftLabel = flight ? "Flight" : "Map"
        texts.append(CardText(leftSymbol, x: 25 * s, y: 25.5 * s, size: 12.5 * s, weight: .semibold, color: routeColor, symbol: true))
        texts.append(CardText(leftLabel, x: 41 * s, y: 25.5 * s, size: 11.5 * s, weight: .semibold, color: dark))
        let rightLabel: String
        if flight {
            let mins = att.n1, hh = mins / 60, mm = mins % 60
            rightLabel = hh > 0 ? "\(hh)h \(String(format: "%02d", mm))m" : "\(mm) min"
        } else {
            rightLabel = String(format: "%.1f km", Double(att.n2) / 10)
        }
        texts.append(CardText(rightLabel, x: w - 23 * s, y: 25.5 * s, size: 11.5 * s, weight: .semibold, color: dark, align: .trailing))

        // Pin callouts: one place name, or the two airport codes.
        let calloutFont = PhoneKit.nsFont(11.5 * s, .semibold)
        func callout(_ text: String, near pt: CGPoint, above: Bool = true) {
            let clipped = PhoneKit.truncate(text, calloutFont, 110 * s)
            let tw = measure(clipped, calloutFont).width
            let bw = min(max(tw + 16 * s, 42 * s), w - 20 * s)
            let bh = 22 * s
            let bx = min(max(pt.x - bw / 2, 8 * s), w - bw - 8 * s)
            let by = above ? max(pt.y - (flight ? 34 * s : 44 * s) - bh, 44 * s) : pt.y + 12 * s
            layers.append(ArtLayer(path: rr(bx, by, bw, bh, 8 * s), color: rgb(0xFFFFFF, 0.96)))
            texts.append(CardText(clipped, x: bx + bw / 2, y: by + bh / 2 + 0.5 * s, size: 11.5 * s, weight: .semibold, color: dark, align: .center))
        }
        if flight {
            let parts = att.extra.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            let aLabel = parts.count >= 3 ? (parts[2].isEmpty ? parts[0] : parts[2]) : att.title
            let bLabel = parts.count >= 4 ? (parts[3].isEmpty ? parts[1] : parts[3]) : ""
            callout(aLabel, near: p0)
            if !bLabel.isEmpty { callout(bLabel, near: p3) }
            // A small plane on the arc.
            texts.append(CardText("airplane", x: w * 0.48, y: h * 0.2, size: 15 * s, weight: .semibold, color: routeColor, align: .center, symbol: true))
        } else {
            callout(att.title, near: p3)
        }
        return (layers, texts)
    }

    // MARK: - Weather

    static func weatherArt(_ att: Attachment, cond: Int, w: CGFloat, h: CGFloat, s: CGFloat,
                           rng: inout SeededRandom) -> ([ArtLayer], [CardText]) {
        var layers: [ArtLayer] = []
        var texts: [CardText] = []
        let top: RGBA, bottom: RGBA, ink: RGBA
        switch cond {
        case 0: top = rgb(0x2778E8); bottom = rgb(0x77C7FF); ink = rgb(0xFFFFFF)
        case 1: top = rgb(0xF27A28); bottom = rgb(0xFFC85C); ink = rgb(0x25170C)
        case 2: top = rgb(0x374B72); bottom = rgb(0x7089AE); ink = rgb(0xFFFFFF)
        case 3: top = rgb(0x1B2042); bottom = rgb(0x4A4F7B); ink = rgb(0xFFFFFF)
        case 4: top = rgb(0x6C8DB8); bottom = rgb(0xC5DDF4); ink = rgb(0x12233B)
        case 5: top = rgb(0x6E7E94); bottom = rgb(0xB8C4D2); ink = rgb(0x112033)
        case 6: top = rgb(0x3C8190); bottom = rgb(0x8BC6D0); ink = rgb(0xFFFFFF)
        default: top = rgb(0x768591); bottom = rgb(0xC2CCD4); ink = rgb(0x142334)
        }
        layers.append(bg(w, h, top, bottom))

        // Sun / moon glow for clear and hot weather.
        let iconC = CGPoint(x: w * 0.78, y: h * 0.4)
        if cond == 0 || cond == 1 {
            layers.append(ArtLayer(path: orb(iconC.x, iconC.y, h * 0.34), color: rgb(0xFFFFFF, 0.12)))
            layers.append(ArtLayer(path: orb(iconC.x, iconC.y, h * 0.25), color: rgb(0xFFFFFF, 0.18)))
            layers.append(ArtLayer(path: orb(iconC.x, iconC.y, h * 0.145), color: cond == 1 ? rgb(0xFFF0A8) : rgb(0xFFF6C7)))
            var rays = Path()
            for k in 0..<12 {
                let ang = Double(k) / 12 * 2 * .pi + Double(rng.unit()) * 0.1
                let r0 = h * 0.19, r1 = h * (k % 2 == 0 ? 0.29 : 0.25)
                rays.move(to: CGPoint(x: iconC.x + cos(ang) * r0, y: iconC.y + sin(ang) * r0))
                rays.addLine(to: CGPoint(x: iconC.x + cos(ang) * r1, y: iconC.y + sin(ang) * r1))
            }
            layers.append(ArtLayer(path: rays, color: rgb(0xFFFFFF, 0.55), stroke: 3 * s))
        }
        if cond == 2 || cond == 3 || cond == 4 || cond == 5 {
            // Friendly layered cloud, offset to the right.
            let cloudColor = cond == 4 || cond == 5 ? rgb(0xFFFFFF, 0.9) : rgb(0xD7DFEA, 0.92)
            let cc = CGPoint(x: w * 0.74, y: h * 0.38)
            layers.append(ArtLayer(path: rr(cc.x - h * 0.25, cc.y - h * 0.04, h * 0.5, h * 0.17, h * 0.085), color: cloudColor))
            for (dx, dy, r) in [(-0.15, -0.03, 0.12), (0.0, -0.09, 0.16), (0.15, -0.02, 0.13), (0.26, 0.03, 0.09)] {
                layers.append(ArtLayer(path: orb(cc.x + h * dx, cc.y + h * dy, h * r), color: cloudColor))
            }
            if cond == 2 || cond == 3 {
                var rain = Path()
                for k in 0..<14 {
                    let x = cc.x - h * 0.23 + CGFloat(k % 7) * h * 0.075 + CGFloat(k / 7) * h * 0.025
                    let y = cc.y + h * 0.16 + CGFloat((k * 3) % 5) * h * 0.035
                    rain.move(to: CGPoint(x: x, y: y)); rain.addLine(to: CGPoint(x: x - 4 * s, y: y + 12 * s))
                }
                layers.append(ArtLayer(path: rain, color: rgb(0xCDEBFF, 0.8), stroke: 2.4 * s))
            }
            if cond == 4 {
                var flakes = Path()
                for k in 0..<12 {
                    let x = cc.x - h * 0.24 + CGFloat(k % 6) * h * 0.092 + CGFloat(k / 6) * h * 0.03
                    let y = cc.y + h * 0.19 + CGFloat((k * 2) % 4) * h * 0.055
                    flakes.addEllipse(in: CGRect(x: x - 2.2 * s, y: y - 2.2 * s, width: 4.4 * s, height: 4.4 * s))
                }
                layers.append(ArtLayer(path: flakes, color: rgb(0xFFFFFF, 0.92)))
            }
            if cond == 3 {
                var bolt = Path()
                bolt.move(to: CGPoint(x: iconC.x + 3 * s, y: h * 0.5))
                bolt.addLine(to: CGPoint(x: iconC.x - 10 * s, y: h * 0.67))
                bolt.addLine(to: CGPoint(x: iconC.x + 2 * s, y: h * 0.67))
                bolt.addLine(to: CGPoint(x: iconC.x - 8 * s, y: h * 0.86))
                bolt.addLine(to: CGPoint(x: iconC.x + 15 * s, y: h * 0.62))
                bolt.addLine(to: CGPoint(x: iconC.x + 3 * s, y: h * 0.62))
                bolt.closeSubpath()
                layers.append(ArtLayer(path: bolt, color: rgb(0xFFE168)))
            }
        }
        if cond == 6 {
            var wind = Path()
            for k in 0..<5 {
                let y = h * (0.26 + CGFloat(k) * 0.09)
                let startX = w * rng.range(0.42, 0.62)
                wind.move(to: CGPoint(x: startX, y: y))
                wind.addCurve(to: CGPoint(x: w * 0.9, y: y - 7 * s),
                              control1: CGPoint(x: startX + w * 0.16, y: y - 14 * s),
                              control2: CGPoint(x: w * 0.76, y: y + 10 * s))
            }
            layers.append(ArtLayer(path: wind, color: rgb(0xFFFFFF, 0.55), stroke: 3 * s))
        }
        if cond == 7 {
            for k in 0..<5 {
                let y = h * (0.28 + CGFloat(k) * 0.085)
                let x = w * (0.44 + CGFloat(k % 2) * 0.04)
                layers.append(ArtLayer(path: rr(x, y, w * 0.4, 5 * s, 2.5 * s), color: rgb(0xFFFFFF, 0.32 - Double(k) * 0.04)))
            }
        }
        // Soft ground hill at the bottom.
        var hill = Path()
        hill.move(to: CGPoint(x: 0, y: h))
        hill.addLine(to: CGPoint(x: 0, y: h * 0.86))
        hill.addCurve(to: CGPoint(x: w, y: h * 0.88), control1: CGPoint(x: w * 0.32, y: h * 0.72), control2: CGPoint(x: w * 0.68, y: h * 0.99))
        hill.addLine(to: CGPoint(x: w, y: h)); hill.closeSubpath()
        layers.append(ArtLayer(path: hill, color: rgb(0x0A1626, cond == 4 || cond == 5 ? 0.12 : 0.22)))

        let muted = ink.alpha(0.86)
        texts.append(CardText(att.subtitle, x: 18 * s, y: 21 * s, size: 11 * s, weight: .semibold, color: muted))
        texts.append(CardText(att.title, x: 18 * s, y: h - 78 * s, size: 15 * s, weight: .semibold, color: ink))
        texts.append(CardText("\(att.n1)°", x: 16 * s, y: h - 38 * s, size: 44 * s, weight: .heavy, color: ink))
        texts.append(CardText("H \(att.n2)°  L \(att.n3)°", x: w - 18 * s, y: h - 19 * s, size: 11.5 * s, weight: .medium,
                              color: muted, align: .trailing))
        return (layers, texts)
    }

    // MARK: - Music

    static func musicArt(_ att: Attachment, variant: Int, w: CGFloat, h: CGFloat, s: CGFloat,
                         env: StyleEnvironment, rng: inout SeededRandom) -> ([ArtLayer], [CardText]) {
        var layers: [ArtLayer] = []
        var texts: [CardText] = []
        let accent = env.colors.highlight.a < 0.05 ? rgb(0x9B6BFF) : env.colors.highlight.saturated(0.6, value: 1)
        let deep = accent.mix(rgb(0x120C22), 0.72)
        layers.append(bg(w, h, deep, accent.mix(rgb(0x0A0714), 0.62)))
        layers.append(ArtLayer(path: orb(w * 0.88, h * 0.15, h * 0.6), color: accent.alpha(0.16)))
        let cover = h - 34 * s
        let cx = 17 * s, cy = 17 * s
        layers.append(ArtLayer(path: rr(cx, cy, cover, cover, 10 * s), color: accent, stroke: 0,
                               color2: accent.mix(rgb(0xFFFFFF), 0.45), start: CGPoint(x: cx, y: cy), end: CGPoint(x: cx + cover, y: cy + cover)))
        layers.append(ArtLayer(path: rr(cx + 7 * s, cy + 7 * s, cover - 14 * s, cover - 14 * s, 7 * s), color: rgb(0xFFFFFF, 0.1)))
        layers.append(ArtLayer(path: orb(cx + cover / 2, cy + cover / 2, cover * 0.28), color: rgb(0x0B0716, 0.24)))
        layers.append(ArtLayer(path: orb(cx + cover / 2, cy + cover / 2, cover * 0.16), color: rgb(0xFFFFFF, 0.18)))
        texts.append(CardText("music.note", x: cx + cover / 2, y: cy + cover / 2, size: cover * 0.34, weight: .bold, color: rgb(0xFFFFFF, 0.94), align: .center, symbol: true))
        let tx = cx + cover + 16 * s
        let avail = max(w - tx - 16 * s, 40 * s)
        texts.append(CardText("NOW PLAYING", x: tx, y: 24 * s, size: 10 * s, weight: .bold, color: accent.mix(rgb(0xFFFFFF), 0.5).alpha(0.9)))
        let title = fit(att.title, 16 * s, .semibold, avail)
        texts.append(CardText(title, x: tx, y: 48 * s, size: 16 * s, weight: .semibold, color: rgb(0xFFFFFF)))
        texts.append(CardText(fit(att.subtitle, 11.5 * s, .medium, avail), x: tx, y: 71 * s, size: 11.5 * s, weight: .medium, color: rgb(0xFFFFFF, 0.64)))
        // Progress line and play control.
        let barY = h - 52 * s
        layers.append(ArtLayer(path: rr(tx, barY, avail, 4 * s, 2 * s), color: rgb(0xFFFFFF, 0.18)))
        layers.append(ArtLayer(path: rr(tx, barY, avail * 0.42, 4 * s, 2 * s), color: rgb(0xFFFFFF, 0.84)))
        let btn = CGPoint(x: w - 38 * s, y: h - 30 * s)
        layers.append(ArtLayer(path: orb(btn.x, btn.y, 16 * s), color: rgb(0xFFFFFF, 0.15)))
        var tri = Path()
        tri.move(to: CGPoint(x: btn.x - 4.5 * s, y: btn.y - 7 * s))
        tri.addLine(to: CGPoint(x: btn.x + 7.5 * s, y: btn.y))
        tri.addLine(to: CGPoint(x: btn.x - 4.5 * s, y: btn.y + 7 * s))
        tri.closeSubpath()
        layers.append(ArtLayer(path: tri, color: rgb(0xFFFFFF, 0.92)))
        let secs = att.n1 > 0 ? att.n1 : 206
        texts.append(CardText("\(secs / 60):\(String(format: "%02d", secs % 60))", x: tx, y: h - 30 * s, size: 11.5 * s, weight: .medium, color: rgb(0xFFFFFF, 0.62)))
        // Little equaliser bars along the top right.
        if variant == 1 {
            var bars = Path()
            for k in 0..<5 {
                let bh = CGFloat(6 + (k * 5 + Int(rng.next() % 9)) % 18) * s
                let bx = w - 64 * s + CGFloat(k) * 9 * s
                bars.addRoundedRect(in: CGRect(x: bx, y: 20 * s, width: 4 * s, height: bh), cornerSize: CGSize(width: 2 * s, height: 2 * s))
            }
            layers.append(ArtLayer(path: bars, color: accent.mix(rgb(0xFFFFFF), 0.5).alpha(0.85)))
        }
        return (layers, texts)
    }

    // MARK: - Tickets

    static func ticketArt(_ att: Attachment, variant: Int, w: CGFloat, h: CGFloat, s: CGFloat,
                          rng: inout SeededRandom) -> ([ArtLayer], [CardText]) {
        var layers: [ArtLayer] = []
        var texts: [CardText] = []
        let accent = [rgb(0x8F5DFF), rgb(0xE24C8B), rgb(0xEE8B3A)][variant % 3]
        layers.append(bg(w, h, accent.mix(rgb(0x160B28), 0.72), accent.mix(rgb(0x090512), 0.58)))
        layers.append(ArtLayer(path: orb(w * 0.14, h * 0.12, h * 0.52), color: accent.alpha(0.26)))
        layers.append(ArtLayer(path: orb(w * 0.86, h * 0.92, h * 0.5), color: rgb(0xFFFFFF, 0.07)))
        let stubX = w * 0.72
        // Perforation dashes and two notches.
        var perf = Path()
        var y = 14 * s
        while y < h - 10 * s {
            perf.move(to: CGPoint(x: stubX, y: y))
            perf.addLine(to: CGPoint(x: stubX, y: min(y + 5 * s, h - 10 * s)))
            y += 11 * s
        }
        layers.append(ArtLayer(path: perf, color: rgb(0xFFFFFF, 0.34), stroke: 1.5 * s))
        layers.append(ArtLayer(path: orb(stubX, 0, 9 * s), color: rgb(0x0B0614)))
        layers.append(ArtLayer(path: orb(stubX, h, 9 * s), color: rgb(0x0B0614)))
        // Barcode on the stub.
        var barcode = Path()
        var bx = stubX + 13 * s
        while bx < w - 13 * s {
            let bw = (2 + CGFloat(Int(rng.next() % 3))) * s
            barcode.addRect(CGRect(x: bx, y: h - 52 * s, width: bw, height: 34 * s))
            bx += bw + (2.5 + CGFloat(Int(rng.next() % 2))) * s
        }
        layers.append(ArtLayer(path: barcode, color: rgb(0xFFFFFF, 0.88)))
        texts.append(CardText("TICKET", x: 18 * s, y: 22 * s, size: 10 * s, weight: .bold, color: rgb(0xFFFFFF, 0.6)))
        texts.append(CardText(fit(att.title, 17 * s, .bold, stubX - 32 * s), x: 18 * s, y: 52 * s, size: 17 * s, weight: .bold, color: rgb(0xFFFFFF)))
        texts.append(CardText(fit(att.subtitle, 11.5 * s, .medium, stubX - 34 * s), x: 18 * s, y: 81 * s, size: 11.5 * s, weight: .medium, color: rgb(0xFFFFFF, 0.72)))
        let gate = att.extra.isEmpty ? "A12" : att.extra
        texts.append(CardText("GATE \(gate)", x: 18 * s, y: h - 45 * s, size: 11 * s, weight: .semibold, color: rgb(0xFFFFFF, 0.85)))
        texts.append(CardText("ROW \(att.n1) · SEAT \(att.n2)", x: 18 * s, y: h - 24 * s, size: 11 * s, weight: .medium, color: rgb(0xFFFFFF, 0.6)))
        texts.append(CardText("GA", x: stubX + (w - stubX) / 2, y: h * 0.34, size: 25 * s, weight: .heavy, color: rgb(0xFFFFFF, 0.92), align: .center))
        texts.append(CardText("ADMIT ONE", x: stubX + (w - stubX) / 2, y: h * 0.34 + 24 * s, size: 8.5 * s, weight: .bold, color: rgb(0xFFFFFF, 0.56), align: .center))
        return (layers, texts)
    }

    // MARK: - Palette

    static func paletteArt(_ att: Attachment, w: CGFloat, h: CGFloat, s: CGFloat,
                           env: StyleEnvironment) -> ([ArtLayer], [CardText]) {
        var layers: [ArtLayer] = []
        var texts: [CardText] = []
        layers.append(bg(w, h, rgb(0x191622), rgb(0x2D2639)))
        for k in 0..<3 {
            layers.append(ArtLayer(path: orb(w * CGFloat(0.16 + 0.34 * Double(k)), h * 0.1, h * 0.55), color: rgb(0xFFFFFF, 0.035)))
        }
        let white = RGBA(1, 1, 1)
        let secondary = env.colors.secondary
        let highlight = env.colors.highlight
        let text = env.colors.text
        let album = env.albumBackground
        let swatches: [(RGBA, String)] = [
            (text.a < 0.1 ? white : text, "Text"),
            (highlight, "Highlight"),
            (secondary, "Secondary"),
            (album?.light ?? highlight.hueShifted(0.18), "Light"),
            (album?.shadow ?? highlight.mix(rgb(0x1F1B3A), 0.65), "Deep"),
        ]
        texts.append(CardText(fit(att.title, 13.5 * s, .semibold, w * 0.55), x: 18 * s, y: 25 * s, size: 13.5 * s, weight: .semibold, color: rgb(0xFFFFFF)))
        texts.append(CardText(hexString(highlight), x: w - 18 * s, y: 25 * s, size: 11 * s, weight: .medium, color: rgb(0xFFFFFF, 0.55), align: .trailing))
        let inset: CGFloat = 18 * s
        let gap: CGFloat = 9 * s
        let tileW = (w - inset * 2 - gap * 4) / 5
        let tileH = h * 0.34
        let y = 45 * s
        for (i, sw) in swatches.enumerated() {
            let x = inset + CGFloat(i) * (tileW + gap)
            layers.append(ArtLayer(path: rr(x, y, tileW, tileH, 10 * s), color: sw.0))
            layers.append(ArtLayer(path: rr(x, y, tileW, tileH, 10 * s), color: rgb(0xFFFFFF, i == 1 ? 0.85 : 0.12), stroke: i == 1 ? 2 * s : 1 * s))
            texts.append(CardText(sw.1, x: x + tileW / 2, y: y + tileH + 15 * s, size: 9.5 * s, weight: .medium, color: rgb(0xFFFFFF, 0.62), align: .center))
        }
        texts.append(CardText(fit(att.subtitle, 11 * s, .medium, w - 36 * s), x: 18 * s, y: h - 18 * s, size: 11 * s, weight: .medium, color: rgb(0xFFFFFF, 0.5)))
        return (layers, texts)
    }

    // MARK: - Type specimen

    static func specimenArt(_ att: Attachment, variant: Int, w: CGFloat, h: CGFloat, s: CGFloat,
                            rng: inout SeededRandom) -> ([ArtLayer], [CardText]) {
        var layers: [ArtLayer] = []
        var texts: [CardText] = []
        layers.append(bg(w, h, rgb(0xF6F1E7), rgb(0xE3DACB)))
        let ink = rgb(0x1D1A18)
        let muted = rgb(0x1D1A18, 0.5)
        let accent = rgb(0xD2552A)
        for frac in [0.32, 0.6, 0.84] {
            layers.append(ArtLayer(path: Path(CGRect(x: 18 * s, y: h * CGFloat(frac), width: w - 36 * s, height: 1 * s)), color: rgb(0x1D1A18, 0.1)))
        }
        if variant == 1 {
            texts.append(CardText("TEXT SIZE", x: 18 * s, y: 23 * s, size: 10 * s, weight: .bold, color: muted))
            texts.append(CardText(fit(att.subtitle, 12 * s, .medium, w - 36 * s), x: 18 * s, y: h - 20 * s, size: 12 * s, weight: .medium, color: muted))
            for (i, size) in [22.0, 34.0, 48.0].enumerated() {
                let x = 30 * s + CGFloat(i) * (w - 60 * s) / 3
                texts.append(CardText("A", x: x, y: h * 0.62, size: CGFloat(size) * s, weight: .heavy, color: ink))
                texts.append(CardText(["Small", "Default", "Large"][i], x: x, y: h - 42 * s, size: 9.5 * s, weight: .medium, color: muted))
            }
            // Ruler ticks.
            var ticks = Path()
            var x = 24 * s
            while x < w - 24 * s {
                ticks.move(to: CGPoint(x: x, y: h * 0.79)); ticks.addLine(to: CGPoint(x: x, y: h * 0.79 + 7 * s))
                x += 12 * s
            }
            layers.append(ArtLayer(path: ticks, color: accent.alpha(0.5), stroke: 1.4 * s))
        } else {
            texts.append(CardText("TYPE SPECIMEN", x: 18 * s, y: 23 * s, size: 10 * s, weight: .bold, color: muted))
            texts.append(CardText("Aa", x: 17 * s, y: h * 0.55, size: 62 * s, weight: .heavy, color: ink))
            layers.append(ArtLayer(path: rr(16 * s, h * 0.28, 3 * s, h * 0.44, 1.5 * s), color: accent))
            let tx = 118 * s
            let avail = max(w - tx - 18 * s, 40 * s)
            texts.append(CardText(fit(att.title, 17 * s, .bold, avail), x: tx, y: h * 0.4, size: 17 * s, weight: .bold, color: ink))
            texts.append(CardText("SF Pro · Bold", x: tx, y: h * 0.55, size: 12 * s, weight: .medium, color: muted))
            texts.append(CardText(fit("The quick brown fox jumps over the lazy dog.", 10.5 * s, .regular, avail), x: tx, y: h * 0.7, size: 10.5 * s, weight: .regular, color: muted))
        }
        return (layers, texts)
    }

    // MARK: - Links and video previews

    static func linkArt(_ att: Attachment, variant: Int, w: CGFloat, h: CGFloat, s: CGFloat,
                        rng: inout SeededRandom) -> ([ArtLayer], [CardText]) {
        var layers: [ArtLayer] = []
        var texts: [CardText] = []
        if variant == 1 {
            layers.append(bg(w, h, rgb(0x19102E), rgb(0x4B1E78)))
            layers.append(ArtLayer(path: orb(w * 0.2, h * 0.25, h * 0.46), color: rgb(0xB95CFF, 0.25)))
            layers.append(ArtLayer(path: orb(w * 0.82, h * 0.7, h * 0.5), color: rgb(0x5C8CFF, 0.22)))
            let c = CGPoint(x: w / 2, y: h * 0.42)
            layers.append(ArtLayer(path: orb(c.x, c.y, 24 * s), color: rgb(0xFFFFFF, 0.18)))
            layers.append(ArtLayer(path: orb(c.x, c.y, 19 * s), color: rgb(0xFFFFFF, 0.94)))
            var tri = Path()
            tri.move(to: CGPoint(x: c.x - 5 * s, y: c.y - 8 * s))
            tri.addLine(to: CGPoint(x: c.x + 9 * s, y: c.y))
            tri.addLine(to: CGPoint(x: c.x - 5 * s, y: c.y + 8 * s))
            tri.closeSubpath()
            layers.append(ArtLayer(path: tri, color: rgb(0x24123F)))
            texts.append(CardText("VIDEO PREVIEW", x: 18 * s, y: 22 * s, size: 10 * s, weight: .bold, color: rgb(0xFFFFFF, 0.55)))
            let secs = att.n1 > 0 ? att.n1 : 32
            layers.append(ArtLayer(path: rr(w - 60 * s, h - 38 * s, 44 * s, 22 * s, 11 * s), color: rgb(0x000000, 0.45)))
            texts.append(CardText("\(secs / 60):\(String(format: "%02d", secs % 60))", x: w - 38 * s, y: h - 26.5 * s, size: 10.5 * s, weight: .semibold, color: rgb(0xFFFFFF), align: .center))
            texts.append(CardText(fit(att.title, 14.5 * s, .semibold, w - 36 * s), x: 18 * s, y: h - 26 * s, size: 14.5 * s, weight: .semibold, color: rgb(0xFFFFFF)))
        } else {
            layers.append(bg(w, h, rgb(0xF3F4FA), rgb(0xE8E9F2)))
            let thumbH = h * 0.62
            layers.append(ArtLayer(path: Path(CGRect(x: 0, y: 0, width: w, height: thumbH)), color: rgb(0x5B5CFF), stroke: 0,
                                   color2: rgb(0xC05CFF), start: CGPoint(x: 0, y: 0), end: CGPoint(x: w, y: thumbH)))
            layers.append(ArtLayer(path: orb(w * 0.2, thumbH * 0.3, thumbH * 0.48), color: rgb(0xFFFFFF, 0.14)))
            layers.append(ArtLayer(path: orb(w * 0.78, thumbH * 0.8, thumbH * 0.42), color: rgb(0xFFFFFF, 0.12)))
            layers.append(ArtLayer(path: orb(w / 2, thumbH / 2, 19 * s), color: rgb(0xFFFFFF, 0.94)))
            texts.append(CardText("link", x: w / 2, y: thumbH / 2, size: 18 * s, weight: .bold, color: rgb(0x5B5CFF), align: .center, symbol: true))
            let ink = rgb(0x121426)
            texts.append(CardText(fit(att.title, 16 * s, .semibold, w - 36 * s), x: 18 * s, y: thumbH + 22 * s, size: 16 * s, weight: .semibold, color: ink))
            texts.append(CardText(fit(att.subtitle, 11.5 * s, .medium, w - 60 * s), x: 18 * s, y: h - 20 * s, size: 11.5 * s, weight: .medium, color: ink.alpha(0.55)))
            texts.append(CardText("arrow.up.right", x: w - 22 * s, y: h - 20 * s, size: 12 * s, weight: .semibold, color: ink.alpha(0.4), align: .trailing, symbol: true))
        }
        return (layers, texts)
    }

    // MARK: - Photos

    static func photoArt(_ att: Attachment, scene: Int, w: CGFloat, h: CGFloat, s: CGFloat,
                         env: StyleEnvironment, rng: inout SeededRandom) -> ([ArtLayer], [CardText]) {
        var layers: [ArtLayer] = []
        var texts: [CardText] = []
        let top: RGBA, bottom: RGBA, ink: RGBA
        let accent = env.colors.highlight
        switch scene {
        case 0: top = rgb(0xF07858); bottom = rgb(0x46255F); ink = rgb(0xFFFFFF)
        case 1: top = rgb(0x0D1734); bottom = rgb(0x334E86); ink = rgb(0xFFFFFF)
        case 2: top = rgb(0x4D9FE8); bottom = rgb(0xC7E9FF); ink = rgb(0x10233A)
        default: top = accent.mix(rgb(0x3D1D5C), 0.55); bottom = accent.mix(rgb(0x0D0918), 0.7); ink = rgb(0xFFFFFF)
        }
        layers.append(bg(w, h, top, bottom))
        // Orb / sun / moon.
        let sun = CGPoint(x: w * rng.range(0.55, 0.78), y: h * rng.range(0.25, 0.4))
        layers.append(ArtLayer(path: orb(sun.x, sun.y, h * 0.26), color: rgb(0xFFFFFF, 0.12)))
        layers.append(ArtLayer(path: orb(sun.x, sun.y, h * 0.12), color: scene == 1 ? rgb(0xF4F1E8) : rgb(0xFFF2C4)))
        // Layered hills.
        for (k, alpha) in [(0, 0.28), (1, 0.46), (2, 0.76)] {
            var hill = Path()
            let base = h * (0.64 + CGFloat(k) * 0.1)
            hill.move(to: CGPoint(x: 0, y: h))
            hill.addLine(to: CGPoint(x: 0, y: base))
            hill.addCurve(to: CGPoint(x: w * 0.5, y: base - h * CGFloat(0.09 + Double(2 - k) * 0.04)),
                          control1: CGPoint(x: w * 0.16, y: base - h * 0.14),
                          control2: CGPoint(x: w * 0.34, y: base + h * 0.03))
            hill.addCurve(to: CGPoint(x: w, y: base + h * 0.04),
                          control1: CGPoint(x: w * 0.68, y: base - h * 0.16),
                          control2: CGPoint(x: w * 0.86, y: base - h * 0.02))
            hill.addLine(to: CGPoint(x: w, y: h)); hill.closeSubpath()
            layers.append(ArtLayer(path: hill, color: rgb(0x0B1020, Double(alpha))))
        }
        // Soft clouds or stars.
        if scene == 2 {
            for k in 0..<3 {
                let cx = w * (0.15 + 0.25 * CGFloat(k)), cy = h * (0.2 + 0.08 * CGFloat(k % 2))
                layers.append(ArtLayer(path: orb(cx, cy, h * 0.09), color: rgb(0xFFFFFF, 0.72)))
                layers.append(ArtLayer(path: orb(cx + h * 0.1, cy + h * 0.02, h * 0.07), color: rgb(0xFFFFFF, 0.72)))
                layers.append(ArtLayer(path: orb(cx - h * 0.1, cy + h * 0.025, h * 0.06), color: rgb(0xFFFFFF, 0.72)))
            }
        } else {
            for _ in 0..<18 {
                let sx = w * CGFloat(rng.unit()), sy = h * rng.range(0.06, 0.48)
                let r = (0.8 + rng.range(0, 1.2)) * s
                layers.append(ArtLayer(path: orb(sx, sy, r), color: rgb(0xFFFFFF, rng.range(0.35, 0.85))))
            }
        }
        // Frame line and title.
        layers.append(ArtLayer(path: Path(CGRect(x: 10 * s, y: 10 * s, width: w - 20 * s, height: h - 20 * s)), color: rgb(0xFFFFFF, 0.32), stroke: 1.2 * s))
        texts.append(CardText(att.subtitle, x: 20 * s, y: 26 * s, size: 9.5 * s, weight: .bold, color: ink.alpha(0.82)))
        texts.append(CardText("photo.fill", x: w - 22 * s, y: 26 * s, size: 12 * s, weight: .semibold, color: ink.alpha(0.72), align: .trailing, symbol: true))
        texts.append(CardText(fit(att.title, 14 * s, .semibold, w - 48 * s), x: 20 * s, y: h - 27 * s, size: 14 * s, weight: .semibold, color: ink))
        return (layers, texts)
    }

    // MARK: - Delivery

    static func deliveryArt(_ att: Attachment, variant: Int, w: CGFloat, h: CGFloat, s: CGFloat,
                            rng: inout SeededRandom) -> ([ArtLayer], [CardText]) {
        var layers: [ArtLayer] = []
        var texts: [CardText] = []
        layers.append(bg(w, h, rgb(0xEEF3FB), rgb(0xDDE6F2)))
        let ink = rgb(0x16243A)
        let blue = rgb(0x2878F0)
        layers.append(ArtLayer(path: orb(w * 0.88, h * 0.1, h * 0.55), color: blue.alpha(0.1)))
        layers.append(ArtLayer(path: orb(w * 0.08, h * 0.9, h * 0.42), color: blue.alpha(0.08)))
        texts.append(CardText("DELIVERY", x: 18 * s, y: 22 * s, size: 10 * s, weight: .bold, color: ink.alpha(0.48)))
        texts.append(CardText(fit(att.title, 17 * s, .bold, w - 120 * s), x: 18 * s, y: 49 * s, size: 17 * s, weight: .bold, color: ink))
        texts.append(CardText(fit(att.subtitle, 11.5 * s, .medium, w - 36 * s), x: 18 * s, y: 74 * s, size: 11.5 * s, weight: .medium, color: ink.alpha(0.55)))
        // Progress route.
        let y = h * 0.64
        layers.append(ArtLayer(path: rr(28 * s, y, w - 56 * s, 4 * s, 2 * s), color: ink.alpha(0.12)))
        let prog = min(max(CGFloat(att.n2) / 12.0, 0.18), 0.9)
        layers.append(ArtLayer(path: rr(28 * s, y, (w - 56 * s) * prog, 4 * s, 2 * s), color: blue))
        for (i, f) in [0.0, 0.5, 1.0].enumerated() {
            let x = 28 * s + (w - 56 * s) * CGFloat(f)
            let done = CGFloat(f) <= prog + 0.01 || i == 0
            layers.append(ArtLayer(path: orb(x, y + 2 * s, 7 * s), color: done ? blue : rgb(0xB8C4D4)))
            layers.append(ArtLayer(path: orb(x, y + 2 * s, 2.6 * s), color: rgb(0xFFFFFF)))
        }
        // Box/parcel drawing at the right.
        let bx = w - 60 * s, by = h * 0.2
        layers.append(ArtLayer(path: rr(bx, by, 38 * s, 30 * s, 5 * s), color: rgb(0xDDA56A)))
        layers.append(ArtLayer(path: rr(bx + 14 * s, by, 10 * s, 30 * s, 2 * s), color: rgb(0xF3D3A5)))
        layers.append(ArtLayer(path: Path(CGRect(x: bx + 7 * s, y: by + 11 * s, width: 24 * s, height: 1.5 * s)), color: rgb(0x9B6B3C, 0.5)))
        texts.append(CardText("shippingbox.fill", x: bx + 19 * s, y: by + 40 * s, size: 15 * s, weight: .semibold, color: blue, align: .center, symbol: true))
        let eta = att.n1 > 0 ? att.n1 : 12
        texts.append(CardText("ETA \(eta) min", x: 18 * s, y: h - 22 * s, size: 11.5 * s, weight: .semibold, color: blue))
        texts.append(CardText("Live tracking", x: w - 18 * s, y: h - 22 * s, size: 11 * s, weight: .medium, color: ink.alpha(0.48), align: .trailing))
        return (layers, texts)
    }

    // MARK: - Food

    static func foodArt(_ att: Attachment, variant: Int, w: CGFloat, h: CGFloat, s: CGFloat,
                        rng: inout SeededRandom) -> ([ArtLayer], [CardText]) {
        var layers: [ArtLayer] = []
        var texts: [CardText] = []
        layers.append(bg(w, h, rgb(0x2A1610), rgb(0x6A2E1A)))
        layers.append(ArtLayer(path: orb(w * 0.84, h * 0.12, h * 0.55), color: rgb(0xFFB35C, 0.14)))
        let cream = rgb(0xFFF2DE)
        let orange = rgb(0xFFAD5A)
        texts.append(CardText("ORDER AHEAD", x: 18 * s, y: 23 * s, size: 10 * s, weight: .bold, color: cream.alpha(0.55)))
        let title = fit(att.title, 22 * s, .bold, w - 140 * s)
        texts.append(CardText(title, x: 18 * s, y: 53 * s, size: 22 * s, weight: .bold, color: cream))
        texts.append(CardText(fit(att.subtitle, 12 * s, .medium, w - 38 * s), x: 18 * s, y: 82 * s, size: 12 * s, weight: .medium, color: cream.alpha(0.64)))
        // Cup or plate on the right.
        let cx = w - 65 * s, cy = h * 0.48
        if variant == 0 {
            var steam = Path()
            for k in 0..<3 {
                let sx = cx - 12 * s + CGFloat(k) * 12 * s
                steam.move(to: CGPoint(x: sx, y: cy - 24 * s))
                steam.addQuadCurve(to: CGPoint(x: sx + 2 * s, y: cy - 42 * s), control: CGPoint(x: sx - 8 * s, y: cy - 33 * s))
            }
            layers.append(ArtLayer(path: steam, color: cream.alpha(0.45), stroke: 2 * s))
            layers.append(ArtLayer(path: rr(cx - 26 * s, cy - 16 * s, 52 * s, 44 * s, 11 * s), color: cream))
            layers.append(ArtLayer(path: rr(cx - 31 * s, cy - 22 * s, 62 * s, 10 * s, 5 * s), color: orange))
            layers.append(ArtLayer(path: rr(cx - 21 * s, cy - 3 * s, 42 * s, 17 * s, 4 * s), color: rgb(0x8E4A28)))
            layers.append(ArtLayer(path: rr(cx - 24 * s, cy + 24 * s, 48 * s, 7 * s, 3.5 * s), color: rgb(0xFFE4C4, 0.35)))
            layers.append(ArtLayer(path: rr(cx + 23 * s, cy - 7 * s, 15 * s, 26 * s, 7.5 * s), color: cream, stroke: 0))
            layers.append(ArtLayer(path: orb(cx + 24 * s, cy + 6 * s, 6 * s), color: rgb(0x6A2E1A)))
        } else {
            layers.append(ArtLayer(path: orb(cx, cy, 36 * s), color: cream))
            layers.append(ArtLayer(path: orb(cx, cy, 27 * s), color: rgb(0x7A391E)))
            layers.append(ArtLayer(path: orb(cx, cy, 18 * s), color: orange))
            layers.append(ArtLayer(path: orb(cx - 4 * s, cy - 5 * s, 8 * s), color: rgb(0xFFD08A, 0.75)))
        }
        let price = Double(att.n2) / 100
        texts.append(CardText("$\(String(format: "%.2f", price))", x: w - 22 * s, y: h - 22 * s, size: 13 * s, weight: .semibold, color: orange, align: .trailing))
        texts.append(CardText("Ready in \(max(att.n1, 3)) min", x: 18 * s, y: h - 22 * s, size: 11.5 * s, weight: .medium, color: cream.alpha(0.6)))
        return (layers, texts)
    }

    // MARK: - Saved favourites

    static func savedArt(_ att: Attachment, w: CGFloat, h: CGFloat, s: CGFloat,
                         env: StyleEnvironment, rng: inout SeededRandom) -> ([ArtLayer], [CardText]) {
        var layers: [ArtLayer] = []
        var texts: [CardText] = []
        let accent = env.colors.highlight.a < 0.1 ? rgb(0xFFC857) : env.colors.highlight.saturated(0.6, value: 1)
        layers.append(bg(w, h, rgb(0x18142B), rgb(0x30254F)))
        layers.append(ArtLayer(path: orb(w * 0.9, h * 0.15, h * 0.55), color: accent.alpha(0.15)))
        texts.append(CardText("SAVED", x: 18 * s, y: 22 * s, size: 10 * s, weight: .bold, color: rgb(0xFFFFFF, 0.55)))
        texts.append(CardText(fit(att.title, 17 * s, .bold, w - 36 * s), x: 18 * s, y: 48 * s, size: 17 * s, weight: .bold, color: rgb(0xFFFFFF)))
        texts.append(CardText(fit(att.subtitle, 11.5 * s, .medium, w - 36 * s), x: 18 * s, y: 73 * s, size: 11.5 * s, weight: .medium, color: rgb(0xFFFFFF, 0.58)))
        let n = min(max(att.n1, 2), 4)
        let tileW = (w - 36 * s - CGFloat(n - 1) * 10 * s) / CGFloat(n)
        let y = h * 0.48
        let tileH = h * 0.33
        for k in 0..<n {
            let x = 18 * s + CGFloat(k) * (tileW + 10 * s)
            let c = [accent, rgb(0x7C6BFF), rgb(0xFF6A8B), rgb(0x5CC8FF)][k % 4]
            layers.append(ArtLayer(path: rr(x, y, tileW, tileH, 9 * s), color: c.mix(rgb(0x1A142B), 0.4), stroke: 0,
                                   color2: c.mix(rgb(0x080512), 0.55), start: CGPoint(x: x, y: y), end: CGPoint(x: x + tileW, y: y + tileH)))
            layers.append(ArtLayer(path: rr(x + 6 * s, y + 6 * s, tileW - 12 * s, tileH - 12 * s, 6 * s), color: rgb(0xFFFFFF, 0.08)))
            texts.append(CardText(["heart.fill", "music.note", "star.fill", "sparkles"][k % 4],
                                  x: x + tileW / 2, y: y + tileH * 0.46, size: 16 * s, weight: .semibold,
                                  color: rgb(0xFFFFFF, 0.9), align: .center, symbol: true))
            layers.append(ArtLayer(path: rr(x + tileW * 0.22, y + tileH * 0.72, tileW * 0.56, 4 * s, 2 * s), color: rgb(0xFFFFFF, 0.3)))
        }
        return (layers, texts)
    }

    // MARK: - Lock-screen widget

    static func widgetArt(_ att: Attachment, w: CGFloat, h: CGFloat, s: CGFloat,
                          env: StyleEnvironment, rng: inout SeededRandom) -> ([ArtLayer], [CardText]) {
        var layers: [ArtLayer] = []
        var texts: [CardText] = []
        let accent = env.colors.highlight.a < 0.1 ? rgb(0xB889FF) : env.colors.highlight.saturated(0.55, value: 1)
        layers.append(bg(w, h, rgb(0x0E1430), rgb(0x412A70)))
        layers.append(ArtLayer(path: orb(w * 0.2, h * 0.1, h * 0.56), color: rgb(0x5B8CFF, 0.2)))
        layers.append(ArtLayer(path: orb(w * 0.86, h * 0.7, h * 0.55), color: accent.alpha(0.24)))
        // Lock glyph and clock.
        texts.append(CardText("lock.fill", x: w / 2, y: h * 0.13, size: 13 * s, weight: .semibold, color: rgb(0xFFFFFF, 0.82), align: .center, symbol: true))
        texts.append(CardText("9:41", x: w / 2, y: h * 0.28, size: 34 * s, weight: .bold, color: rgb(0xFFFFFF), align: .center))
        texts.append(CardText("Saturday, June 14", x: w / 2, y: h * 0.44, size: 12 * s, weight: .medium, color: rgb(0xFFFFFF, 0.82), align: .center))
        // Lyric widget pill.
        let pillX = 16 * s, pillY = h - 64 * s, pillW = w - 32 * s, pillH = 48 * s
        layers.append(ArtLayer(path: rr(pillX, pillY, pillW, pillH, 15 * s), color: rgb(0xFFFFFF, 0.16)))
        layers.append(ArtLayer(path: rr(pillX, pillY, pillW, pillH, 15 * s), color: rgb(0xFFFFFF, 0.24), stroke: 1 * s))
        layers.append(ArtLayer(path: rr(pillX + 10 * s, pillY + 10 * s, 28 * s, 28 * s, 8 * s), color: accent))
        texts.append(CardText("music.note", x: pillX + 24 * s, y: pillY + 24 * s, size: 15 * s, weight: .bold, color: rgb(0x181028), align: .center, symbol: true))
        texts.append(CardText(fit(att.title, 12 * s, .semibold, pillW - 62 * s), x: pillX + 46 * s, y: pillY + 17 * s, size: 12 * s, weight: .semibold, color: rgb(0xFFFFFF)))
        texts.append(CardText("LyricScreen · Live", x: pillX + 46 * s, y: pillY + 33 * s, size: 9.5 * s, weight: .medium, color: rgb(0xFFFFFF, 0.62)))
        return (layers, texts)
    }
}
