import SwiftUI
import AppKit

/// Money: the song as a run of payments in a small activity screen. Each lyric line arrives at
/// the top as a large payment card (monogram, name, amount) whose note is the lyric, lit word by
/// word; it shows a spinner, then a "received" tick, and the balance in the header counts up. When
/// the next payment lands, the card folds into a compact row and slides down the history, each
/// row a little dimmer than the one above it.
///
/// Positions come from a pure "layout at rank" function blended across recent arrivals with
/// closed-form springs (a telescoping sum, as in SettledSteps), so overlapping arrivals stay
/// continuous and any t renders the same frame.
struct MoneyStyle: LyricStyle {
    struct Payment: Sendable {
        let para: PhoneKit.Para
        let name: String, initials: String
        let amount: String
        let amountValue: Double
        let isDebit: Bool
        let statusNoun: String
        let time: String
        let rowNote: String
        let tint0: RGBA, tint1: RGBA
        let arrive: Double
        let tick: Double
        let heroH: CGFloat
    }
    struct Span: Sendable { let a: Double, b: Double }
    struct Prepared: Sendable {
        let pays: [Payment]
        let arrivals: [Double]
        let balance0: Double
        let accent: RGBA
        let panelFill: RGBA, cardFill: RGBA
        let pending: [Span]
        let schedule: PhoneKit.Schedule
        let s: CGFloat
        let panel: CGRect
        let headerY: CGFloat
        let listTop: CGFloat, listBottom: CGFloat
        let x: CGFloat, w: CGFloat
        let rowH: CGFloat, heroGap: CGFloat, pad: CGFloat
        let titleFont: Font, labelFont: Font, balanceFont: Font
        let nameFont: Font, statusFont: Font, amountFont: Font, initialsFont: Font
        let rowNameFont: Font, rowNoteFont: Font, rowAmountFont: Font, rowTimeFont: Font, rowInitialsFont: Font
    }

    // Palette: fresh greens on a deep green-black, our own.
    static let lime = PhoneKit.rgba(0xC8F53F)
    static let panelFill = PhoneKit.rgba(0x08100B, 0.62)
    static let cardFill = PhoneKit.rgba(0x18241B, 0.96)
    static let tints: [(UInt32, UInt32)] = [(0xC8F53F, 0x5EE07A), (0x41E296, 0x1FB6A6), (0xF4E04D, 0xA6E83F),
                                            (0x7FE8C8, 0x41B8E2), (0xB6F08A, 0x3FCF8E), (0xE9F7A0, 0x9BDB4A)]
    static let names = ["Maya Ortiz", "Jonah Reed", "Ines Park", "Theo Brandt", "Lena Vos", "Omar Haddad",
                        "Priya Nair", "Sam Okafor", "Nora Lind", "Felix Moreau", "Ada Kim", "Luca Bianchi",
                        "Zoe Hart", "Kai Moreno", "Ruth Adler", "Milo Grant", "Esme Quinn", "Tariq Bell",
                        "Johan Simon", "Amrit Ilindra", "Ethan Carrera", "Habibi"]

    static let lead = 0.55             // a payment lands this long before its first word
    static let tickDelay = 0.42        // spinner time before the tick
    static let swap = 0.16             // crossfade of the status / spinner / amount at the tick

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let u = PhoneKit.unit(env)
        let s = u * env.sizeScale
        let W = env.canvas.width, H = env.canvas.height
        let margin = max(12 * u, env.topInset + 8 * u)
        let panelW = min(680 * s, W - 2 * margin)
        let panel = CGRect(x: (W - panelW) / 2, y: margin, width: panelW, height: H - 2 * margin)
        let inset = 16 * s
        let x = panel.minX + inset, w = panel.width - 2 * inset
        let pad = 18 * s
        let headerY = panel.minY + 30 * s
        let listTop = panel.minY + 58 * s
        let noteMax = w - 2 * pad

        let rowNoteNS = PhoneKit.nsFont(17 * s, .regular)
        let rowNoteW = w - 44 * s - 14 * s - 130 * s

        var rng = SeededRandom(env.seed, 0x6D6F6E)
        let balance0 = 24800 + (rng.unit() * 6400).rounded() + Double(rng.next() % 100) / 100
        let baseMinutes = 21 * 60 + Int(rng.next() % 150)
        let album = env.albumBackground
        let accent = album.map { $0.light.mix(RGBA(1, 1, 1), 0.56) } ?? Self.lime
        let panelInk = album.map { Self.panelFill.mix($0.shadow.alpha(0.84), 0.75) } ?? Self.panelFill
        let cardInk = album.map { Self.cardFill.mix($0.shadow.mix($0.surface, 0.32).alpha(0.96), 0.8) } ?? Self.cardFill
        var lastName = -1
        var pays: [Payment] = []
        var windows: [(Double, Double, Float)] = []
        var pending: [Span] = []
        var prevArrive = -1e9

        for (li, line) in tl.lines.enumerated() {
            var r = SeededRandom(env.seed, 0x7061 &+ UInt64(li) &* 31)
            let cue = LyricContext.moneyCue(for: line.text, lineIndex: li, seed: env.seed)
            let name = cue.counterparty
            let initials: String = {
                let parts = name.split(separator: " ").filter { $0 != "·" && $0 != "&" }
                let two = parts.prefix(2).compactMap(\.first).map { String($0).uppercased() }.joined()
                return two.isEmpty ? "AP" : two
            }()
            let absVal = abs(cue.amountValue)
            let isDebit = cue.amountValue < 0
            let sign = isDebit ? "-" : "+"
            var ni = Int(r.next() % UInt64(Self.tints.count))
            if ni == lastName { ni = (ni + 1) % Self.tints.count }
            lastName = ni
            let debitTint: (UInt32, UInt32) = (0xFF6B6B, 0xE63E58)
            let tint = isDebit ? debitTint : Self.tints[ni]

            let para = PhoneKit.layout(line.words, size: 37 * s, weight: .semibold, maxWidth: noteMax,
                                       maxRows: 3, minScale: 0.72, leading: 1.18)
            let heroH = pad + 50 * s + 8 * s + para.height + pad - 4 * s
            let arrive = max(line.words[0].start - Self.lead, prevArrive + 0.25)
            prevArrive = arrive
            let minutes = baseMinutes + Int(line.start / 60)
            pays.append(Payment(para: para, name: name, initials: initials,
                                amount: sign + Self.money(absVal), amountValue: cue.amountValue,
                                isDebit: isDebit, statusNoun: cue.statusNoun,
                                time: PhoneKit.clock(minutes),
                                rowNote: PhoneKit.truncate(line.words.map(\.text).joined(separator: " "), rowNoteNS, rowNoteW),
                                tint0: isDebit ? PhoneKit.rgba(debitTint.0) : (album == nil ? PhoneKit.rgba(tint.0) : accent),
                                tint1: isDebit ? PhoneKit.rgba(debitTint.1) : (album.map { $0.surface.mix(accent, 0.72) } ?? PhoneKit.rgba(tint.1)),
                                arrive: arrive, tick: arrive + Self.tickDelay, heroH: heroH))
            // Cards slide and fold at full rate; the spring's slow tail and the tick at 60.
            windows.append((arrive, arrive + 0.9, 120))
            windows.append((arrive + 0.9, arrive + 1.4, 60))
            for w in line.words { windows.append((w.start, w.end + 0.52, 60)) }
        }
        // Waiting: through the intro and any long instrumental gap, a quiet pending indicator.
        for (i, p) in pays.enumerated() {
            let from = i == 0 ? -1e9 : (pays[i - 1].para.words.last?.end ?? 0) + 1.2
            if i == 0 || p.arrive - from > 2.5 {
                pending.append(Span(a: from, b: p.arrive))
                if !env.reduceMotion { windows.append((max(from, -1), p.arrive + 0.3, 30)) }
                else { windows.append((from, from + 0.4, 30)) }
            }
        }

        return Prepared(pays: pays, arrivals: pays.map(\.arrive), balance0: balance0, accent: accent,
                        panelFill: panelInk, cardFill: cardInk, pending: pending,
                        schedule: PhoneKit.Schedule(windows), s: s, panel: panel, headerY: headerY,
                        listTop: listTop, listBottom: panel.maxY - 8 * s, x: x, w: w,
                        rowH: 72 * s, heroGap: 10 * s, pad: pad,
                        titleFont: PhoneKit.font(24 * s, .bold), labelFont: PhoneKit.font(14 * s, .medium),
                        balanceFont: Self.rounded(21 * s, .semibold),
                        nameFont: PhoneKit.font(20 * s, .semibold), statusFont: PhoneKit.font(15 * s, .medium),
                        amountFont: Self.rounded(29 * s, .bold), initialsFont: Self.rounded(18 * s, .bold),
                        rowNameFont: PhoneKit.font(18 * s, .semibold), rowNoteFont: Font(rowNoteNS as CTFont),
                        rowAmountFont: Self.rounded(19 * s, .semibold), rowTimeFont: PhoneKit.font(14 * s, .regular),
                        rowInitialsFont: Self.rounded(14.5 * s, .bold))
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

    // MARK: Helpers

    static func rounded(_ size: CGFloat, _ weight: NSFont.Weight) -> Font {
        let base = NSFont.systemFont(ofSize: max(size, 1), weight: weight)
        let ns = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: max(size, 1)) } ?? base
        return Font(ns as CTFont).monospacedDigit()
    }

    static func money(_ v: Double) -> String {
        let sign = v < 0 ? "-" : ""
        let cents = Int((abs(v) * 100).rounded())
        var d = String(cents / 100)
        var groups: [String] = []
        while d.count > 3 { groups.insert(String(d.suffix(3)), at: 0); d.removeLast(3) }
        groups.insert(d, at: 0)
        return sign + "$" + groups.joined(separator: ",") + String(format: ".%02d", cents % 100)
    }

    /// Where payment i sits when payment m is the newest: (top, height, how much it is the big card, alpha).
    struct Slot { var top: CGFloat; var h: CGFloat; var hero: Double; var alpha: Double }

    static func slot(_ p: Prepared, _ i: Int, _ m: Int) -> Slot {
        let pay = p.pays[i]
        if m < i { return Slot(top: p.listTop - pay.heroH * 0.45, h: pay.heroH, hero: 1, alpha: 0) }
        if m == i { return Slot(top: p.listTop, h: pay.heroH, hero: 1, alpha: 1) }
        let r = m - 1 - i
        let dim = [0.95, 0.72, 0.52, 0.38, 0.28, 0.2, 0.14]
        return Slot(top: p.listTop + p.pays[m].heroH + p.heroGap + CGFloat(r) * p.rowH, h: p.rowH, hero: 0,
                    alpha: r < dim.count ? dim[r] : 0.1)
    }

    static func blended(_ p: Prepared, _ i: Int, newest c: Int, t: Double, motion: Bool) -> Slot {
        var out = slot(p, i, c)
        var m = c
        // Telescoping: every arrival still settling pulls the slot back toward where it was.
        while m >= max(i, 0), m >= 0, t - p.arrivals[m] < 1.4 {
            let age = t - p.arrivals[m]
            let e = motion ? Ease.spring(age, response: 0.5, damping: 0.78) : Ease.inOutCubic(age / 0.35)
            let a = slot(p, i, m - 1), b = slot(p, i, m)
            let k = 1 - e
            out.top += (a.top - b.top) * k
            out.h += (a.h - b.h) * k
            out.hero += (a.hero - b.hero) * smoothstep(0.62, 0.97, k)
            out.alpha += (a.alpha - b.alpha) * clamp01(m == i ? 1 - smoothstep(0, 0.3, age) : k)
            m -= 1
        }
        return out
    }

    // MARK: Drawing

    static func draw(_ p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let s = p.s
        let motion = !env.reduceMotion
        let c = PhoneKit.lastIndex(p.arrivals, atOrBefore: t)

        // Slots of the visible payments, oldest first so the newest card is drawn on top.
        var slots: [(Int, Slot)] = []
        if c >= 0 {
            for i in max(c - 8, 0)...c {
                let sl = blended(p, i, newest: c, t: t, motion: motion)
                if sl.alpha > 0.01, sl.top < p.listBottom { slots.append((i, sl)) }
            }
        }
        // The screen hugs its content and grows with the history, up to the band's height.
        let firstK = p.arrivals.first.map { smoothstep($0, $0 + 0.25, t) } ?? 0
        var content = p.listTop + 96 * s * (1 - firstK)
        for (_, sl) in slots { content = max(content, sl.top + sl.h) }
        var panel = p.panel
        panel.size.height = min(p.panel.height, content + 14 * s - p.panel.minY)
        let panelPath = Path(roundedRect: panel, cornerRadius: 30 * s, style: .continuous)
        ctx.fill(panelPath, with: .color(p.panelFill.color))
        ctx.stroke(panelPath, with: .color(.white.opacity(0.07)), lineWidth: max(1, 1 * s))

        // Header: title, waiting dots, balance counting up as deposits clear.
        ctx.draw(Text("Activity").font(p.titleFont).foregroundStyle(.white), at: CGPoint(x: p.x + 2 * s, y: p.headerY), anchor: .leading)
        if let span = p.pending.first(where: { t >= $0.a && t < $0.b + 0.3 }) {
            var g = ctx
            g.opacity = smoothstep(span.a, span.a + 0.4, t) * (1 - smoothstep(span.b, span.b + 0.3, t))
            PhoneKit.dots(&g, at: CGPoint(x: p.x + 112 * s, y: p.headerY + 1 * s), radius: 3.4 * s,
                          color: p.accent.color, t: t, motion: motion)
        }
        let bal = Text(verbatim: money(balance(p, at: t))).font(p.balanceFont).foregroundStyle(.white)
        ctx.draw(bal, at: CGPoint(x: p.x + p.w - 2 * s, y: p.headerY), anchor: .trailing)
        let balW = ctx.resolve(bal).measure(in: CGSize(width: 1000, height: 100)).width
        ctx.draw(Text("Balance").font(p.labelFont).foregroundStyle(.white.opacity(0.5)),
                 at: CGPoint(x: p.x + p.w - 2 * s - balW - 8 * s, y: p.headerY + 1 * s), anchor: .trailing)

        // The list: clipped under the header, fading out toward the bottom of the panel.
        var g = ctx
        let fadeTop = p.listBottom - min(110 * s, (p.listBottom - p.listTop) * 0.35)
        g.clipToLayer { m in
            m.fill(Path(CGRect(x: p.panel.minX, y: p.listTop - 4 * s, width: p.panel.width, height: panel.maxY - 6 * s - p.listTop + 4 * s)),
                   with: .linearGradient(Gradient(colors: [.white, .clear]),
                                         startPoint: CGPoint(x: 0, y: fadeTop), endPoint: CGPoint(x: 0, y: p.listBottom)))
        }

        // Empty state before the first payment.
        if firstK < 1 {
            var e = g
            e.opacity = 1 - firstK
            let r = CGRect(x: p.x, y: p.listTop, width: p.w, height: 96 * s)
            e.stroke(Path(roundedRect: r, cornerRadius: 20 * s, style: .continuous), with: .color(.white.opacity(0.16)),
                     style: StrokeStyle(lineWidth: 1.5 * s, dash: [6 * s, 6 * s]))
            e.draw(Text("No payments yet").font(p.nameFont).foregroundStyle(.white.opacity(0.42)),
                   at: CGPoint(x: r.midX, y: r.midY - 10 * s), anchor: .center)
            PhoneKit.dots(&e, at: CGPoint(x: r.midX, y: r.midY + 18 * s), radius: 3.6 * s, color: .white.opacity(0.5), t: t, motion: motion)
        }
        for (i, sl) in slots {
            let rect = CGRect(x: p.x, y: sl.top, width: p.w, height: max(sl.h, 1))
            if sl.hero < 0.999 { drawRow(p.pays[i], rect: rect, alpha: sl.alpha * (1 - sl.hero), p: p, ctx: &g) }
            if sl.hero > 0.001 { drawHero(p.pays[i], rect: rect, alpha: sl.alpha * sl.hero, p: p, t: t, motion: motion, ctx: &g) }
        }
    }

    static func balance(_ p: Prepared, at t: Double) -> Double {
        let index = PhoneKit.lastIndex(p.arrivals, atOrBefore: t)
        guard index >= 0 else { return p.balance0 }
        return p.pays[...index].reduce(p.balance0) { total, payment in
            total + payment.amountValue * Ease.outCubic((t - payment.tick) / 0.7)
        }
    }

    static func avatar(_ pay: Payment, center: CGPoint, d: CGFloat, font: Font, ctx: inout GraphicsContext) {
        let r = CGRect(x: center.x - d / 2, y: center.y - d / 2, width: d, height: d)
        ctx.fill(Path(ellipseIn: r), with: .linearGradient(Gradient(colors: [pay.tint0.color, pay.tint1.color]),
                                                           startPoint: CGPoint(x: r.minX, y: r.minY), endPoint: CGPoint(x: r.maxX, y: r.maxY)))
        ctx.draw(Text(verbatim: pay.initials).font(font).foregroundStyle(PhoneKit.color(0x0B140D)), at: center, anchor: .center)
    }

    /// The sent badge: a spinning arc while sending, then a lime disc whose tick draws itself.
    static func badge(at c: CGPoint, r: CGFloat, t: Double, tick: Double, p: Prepared, motion: Bool, ctx: inout GraphicsContext) {
        let s = p.s
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r - 2.5 * s, y: c.y - r - 2.5 * s, width: 2 * r + 5 * s, height: 2 * r + 5 * s)),
                 with: .color(p.cardFill.color))
        // The spinner fades out over the first moments of the tick instead of vanishing.
        let spin = 1 - smoothstep(tick, tick + Self.swap, t)
        if spin > 0 {
            let start = motion ? t * 2 * Double.pi * 1.6 : 0
            var arc = Path()
            arc.addArc(center: c, radius: r * 0.78, startAngle: .radians(start), endAngle: .radians(start + 4.4), clockwise: false)
            ctx.stroke(arc, with: .color(.white.opacity(0.7 * spin)), style: StrokeStyle(lineWidth: max(1.6 * s, 0.8), lineCap: .round))
        }
        if t < tick { return }
        let k = Ease.outBack((t - tick) / 0.28, 2.0)
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * k, y: c.y - r * k, width: 2 * r * k, height: 2 * r * k)), with: .color(p.accent.color))
        var check = Path()
        check.move(to: CGPoint(x: c.x - r * 0.45, y: c.y + r * 0.02))
        check.addLine(to: CGPoint(x: c.x - r * 0.1, y: c.y + r * 0.36))
        check.addLine(to: CGPoint(x: c.x + r * 0.48, y: c.y - r * 0.34))
        let draw = clamp01((t - tick - 0.08) / 0.22)
        if draw > 0 {
            ctx.stroke(check.trimmedPath(from: 0, to: draw), with: .color(PhoneKit.color(0x0B140D)),
                       style: StrokeStyle(lineWidth: max(2.2 * s, 1), lineCap: .round, lineJoin: .round))
        }
    }

    static func drawHero(_ pay: Payment, rect: CGRect, alpha: Double, p: Prepared, t: Double, motion: Bool, ctx: inout GraphicsContext) {
        let s = p.s
        var g = ctx
        g.opacity = alpha
        let card = Path(roundedRect: rect, cornerRadius: 22 * s, style: .continuous)
        g.fill(card, with: .color(p.cardFill.color))
        let roleColor = pay.isDebit ? RGBA(1.0, 0.42, 0.44) : p.accent
        let glow = clamp01((t - pay.tick) / 0.2) * (1 - smoothstep(pay.tick + 0.3, pay.tick + 1.6, t))
        g.stroke(card, with: .color(roleColor.alpha(0.14 + 0.45 * glow).color), lineWidth: max(1.2 * s, 0.6))
        g.clip(to: card)

        let pad = p.pad
        let ac = CGPoint(x: rect.minX + pad + 25 * s, y: rect.minY + pad + 25 * s)
        avatar(pay, center: ac, d: 50 * s, font: p.initialsFont, ctx: &g)
        badge(at: CGPoint(x: ac.x + 18.5 * s, y: ac.y + 18.5 * s), r: 9 * s, t: t, tick: pay.tick, p: p, motion: motion, ctx: &g)

        let tx = ac.x + 25 * s + 14 * s
        g.draw(Text(verbatim: pay.name).font(p.nameFont).foregroundStyle(.white), at: CGPoint(x: tx, y: ac.y - 11 * s), anchor: .leading)
        let sent = t >= pay.tick
        let sentK = smoothstep(pay.tick, pay.tick + Self.swap, t)
        let statusAt = CGPoint(x: tx, y: ac.y + 13 * s)
        if sentK < 1 {
            var o = g
            o.opacity = 1 - sentK
            o.draw(Text(pay.isDebit ? "Authorizing…" : "Pending…").foregroundStyle(.white.opacity(0.5)).font(p.statusFont), at: statusAt, anchor: .leading)
        }
        if sentK > 0 {
            var o = g
            o.opacity = sentK
            o.draw(Text("\(Text(verbatim: pay.statusNoun).foregroundStyle(roleColor.color)) \(Text(verbatim: "· now").foregroundStyle(.white.opacity(0.5)))").font(p.statusFont),
                   at: statusAt, anchor: .leading)
        }

        let pop = sent && motion ? 1 + 0.08 * sin(min((t - pay.tick) / 0.3, 1) * .pi) : 1
        var a = g
        let ap = CGPoint(x: rect.maxX - pad, y: ac.y - 1 * s)
        a.translateBy(x: ap.x, y: ap.y)
        a.scaleBy(x: pop, y: pop)
        let amtInk = pay.isDebit ? roleColor.mix(RGBA(1, 1, 1), 0.25).color : .white
        a.draw(Text(verbatim: pay.amount).font(p.amountFont).foregroundStyle(amtInk.opacity(0.45 + 0.55 * sentK)), at: .zero, anchor: .trailing)

        PhoneKit.paint(pay.para, in: &g, at: CGPoint(x: rect.minX + pad, y: ac.y + 25 * s + 8 * s), t: t,
                       ink: PhoneKit.Ink(dim: .white.opacity(0.3), lit: .white, hot: AnyShapeStyle(roleColor.color)), afterglow: 0.5)
    }

    static func drawRow(_ pay: Payment, rect: CGRect, alpha: Double, p: Prepared, ctx: inout GraphicsContext) {
        let s = p.s
        var g = ctx
        g.opacity = alpha
        let cy = rect.midY
        let roleColor = pay.isDebit ? RGBA(1.0, 0.42, 0.44) : p.accent
        g.fill(Path(CGRect(x: rect.minX + 6 * s, y: rect.minY - 0.5, width: rect.width - 12 * s, height: max(1, 1 * s))),
               with: .color(.white.opacity(0.07)))
        let ac = CGPoint(x: rect.minX + 6 * s + 21 * s, y: cy)
        avatar(pay, center: ac, d: 42 * s, font: p.rowInitialsFont, ctx: &g)
        let bc = CGPoint(x: ac.x + 15 * s, y: ac.y + 15 * s)
        let br = 7 * s
        g.fill(Path(ellipseIn: CGRect(x: bc.x - br - 2 * s, y: bc.y - br - 2 * s, width: 2 * br + 4 * s, height: 2 * br + 4 * s)),
               with: .color(PhoneKit.color(0x0E1610)))
        g.fill(Path(ellipseIn: CGRect(x: bc.x - br, y: bc.y - br, width: 2 * br, height: 2 * br)), with: .color(roleColor.color))
        var check = Path()
        check.move(to: CGPoint(x: bc.x - br * 0.45, y: bc.y + br * 0.02))
        check.addLine(to: CGPoint(x: bc.x - br * 0.1, y: bc.y + br * 0.36))
        check.addLine(to: CGPoint(x: bc.x + br * 0.48, y: bc.y - br * 0.34))
        g.stroke(check, with: .color(PhoneKit.color(0x0B140D)), style: StrokeStyle(lineWidth: max(1.6 * s, 0.8), lineCap: .round, lineJoin: .round))

        let tx = ac.x + 21 * s + 14 * s
        g.draw(Text(verbatim: pay.name).font(p.rowNameFont).foregroundStyle(.white), at: CGPoint(x: tx, y: cy - 11 * s), anchor: .leading)
        g.draw(Text(verbatim: pay.rowNote).font(p.rowNoteFont).foregroundStyle(.white.opacity(0.6)), at: CGPoint(x: tx, y: cy + 12 * s), anchor: .leading)
        let rx = rect.maxX - 8 * s
        let rowAmtCol = pay.isDebit ? roleColor.mix(RGBA(1, 1, 1), 0.25).color : .white
        g.draw(Text(verbatim: pay.amount).font(p.rowAmountFont).foregroundStyle(rowAmtCol), at: CGPoint(x: rx, y: cy - 11 * s), anchor: .trailing)
        g.draw(Text(verbatim: pay.time).font(p.rowTimeFont).foregroundStyle(.white.opacity(0.45)), at: CGPoint(x: rx, y: cy + 12 * s), anchor: .trailing)
    }
}
