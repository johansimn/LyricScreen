import SwiftUI
import AppKit

/// Notifications (phone-screen family): every lyric line arrives as a notification card that drops
/// in from the top with a spring; the lyric is its body, lit word by word. The previous card slides
/// down beneath it, and older ones compress into a pile with an "n more" label. Now and then a line
/// shows up as a widget tile instead.
struct NotificationsStyle: LyricStyle {
    enum Kind: Sendable { case banner, widget(symbol: String, caption: String) }
    struct Card: Sendable {
        let line: LyricLine
        let kind: Kind
        let height: Double
        let app: String
        let subtitle: String?
        let glyph: String
        let accent: Color
    }
    struct Prepared: Sendable {
        let cards: [Card]
        let starts: [Double]        // when each card arrives
        let unit: Double
        let width: Double
        let top: Double
        let bodySize: Double
        let accents: [Color]
        let fill: Color
        let rests: [(from: Double, to: Double)]
    }

    static let arrive = 0.55        // spring settle time of an arrival
    static let lead = 0.15          // cards land slightly before their line is sung
    static let restIn = 0.4         // a rest dims the cards and shows the pill over this long
    static let restOut = (0.1, 0.2) // ...and undoes it from this long before to after the next card lands

    /// How much of a quiet stretch is showing at t: 0 = none, 1 = resting (pill shown, cards dimmed).
    /// Eased in and out so nothing snaps when a rest starts or the next card arrives.
    static func restAmount(_ p: Prepared, _ t: Double) -> Double {
        var k = 0.0
        for r in p.rests where t >= r.from && t < r.to + restOut.1 {
            let inK = r.from.isFinite ? smoothstep(r.from, r.from + restIn, t) : 1
            k = max(k, inK * (1 - smoothstep(r.to - restOut.0, r.to + restOut.1, t)))
        }
        return k
    }

    // Default palette uses violet, pink, and amber.
    static let accentA = Color(red: 0.55, green: 0.24, blue: 0.95)
    static let accentB = Color(red: 0.95, green: 0.29, blue: 0.56)
    static let accentC = Color(red: 0.98, green: 0.56, blue: 0.23)
    static let cardFill = Color(red: 0.10, green: 0.08, blue: 0.14).opacity(0.84)
    static let dim = Color.white.opacity(0.42)

    private static let apps: [(String, String)] = [("Lyrics", "music.note"), ("Radio", "dot.radiowaves.left.and.right"),
                                                     ("Playlist", "music.note.list"), ("Night Mode", "moon.stars.fill")]
    private static let widgets: [(String, String)] = [("cloud.moon.fill", "Tonight"), ("calendar", "Up next"),
                                                        ("clock.fill", "Now"), ("sparkles", "For you")]

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let unit = max(min(W / 900, H / 560, env.maxContentScale), 0.18)
        let width = min(W * 0.92, 600 * unit)
        let bodySize = max(6, (24 * unit * env.sizeScale).rounded())
        let font = NSFont.systemFont(ofSize: bodySize, weight: .semibold)
        var rng = SeededRandom(env.seed, 41)
        var cards: [Card] = []
        for (i, line) in tl.lines.enumerated() {
            let cue = LyricContext.notificationCue(for: line.text, lineIndex: i, seed: env.seed)
            let isWidget = i > 0 && i % 5 == 4 && rng.unit() < 0.85
            let textWidth = width - (isWidget ? 120 : 92) * unit
            let bounds = (line.text as NSString).boundingRect(with: NSSize(width: max(textWidth, 10), height: 10_000),
                                                             options: [.usesLineFragmentOrigin], attributes: [.font: font])
            let lines = min(max(Int((bounds.height / (bodySize * 1.2)).rounded()), 1), 3)
            let textH = Double(lines) * bodySize * 1.22
            let tint: Color = switch cue.accent {
            case .emerald: Color(red: 0.18, green: 0.84, blue: 0.45)
            case .pink: Color(red: 0.96, green: 0.28, blue: 0.56)
            case .amber: Color(red: 0.98, green: 0.62, blue: 0.20)
            case .coral: Color(red: 1.0, green: 0.36, blue: 0.34)
            case .cyan: Color(red: 0.22, green: 0.72, blue: 0.98)
            case .violet: Color(red: 0.58, green: 0.30, blue: 0.96)
            }
            if isWidget {
                cards.append(Card(line: line, kind: .widget(symbol: cue.widgetSymbol, caption: cue.widgetCaption),
                                  height: max(textH + 62 * unit, 112 * unit),
                                  app: cue.app, subtitle: cue.subtitle, glyph: cue.glyph, accent: tint))
            } else {
                cards.append(Card(line: line, kind: .banner, height: textH + 52 * unit,
                                  app: cue.app, subtitle: cue.subtitle, glyph: cue.glyph, accent: tint))
            }
        }
        // Quiet stretches: before the first card and in long instrumental gaps.
        var rests: [(Double, Double)] = []
        if let first = tl.lines.first { rests.append((-.infinity, first.start - Self.lead)) }
        for i in 0..<max(tl.lines.count - 1, 0) {
            let gapFrom = tl.lines[i].end, gapTo = tl.lines[i + 1].start - Self.lead
            if gapTo - gapFrom > 2 { rests.append((gapFrom, gapTo)) }
        }
        let panelHeight = cards.map(\.height).sorted(by: >).prefix(2).reduce(0, +) + 60 * unit
        let anchor = env.surface == .fullScreen ? H * 0.36 : H * 0.25
        let bottom = env.surface == .fullScreen ? 76.0 : 12 * unit
        let top = max(env.topInset + 14 * unit, min(anchor, max(H * 0.16, H - panelHeight - bottom)))
        let accents = env.albumBackground.map { [$0.surface.color, $0.light.color, $0.light.mix(RGBA(1, 1, 1), 0.38).color] }
            ?? [Self.accentA, Self.accentB, Self.accentC]
        let fill = env.albumBackground.map { $0.shadow.mix($0.surface, 0.20).alpha(0.94).color } ?? Self.cardFill
        return Prepared(cards: cards, starts: tl.lines.map { $0.start - Self.lead }, unit: unit, width: width,
                        top: top, bodySize: bodySize, accents: accents, fill: fill, rests: rests)
    }

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        let newest = p.starts.lastIndex(where: { $0 <= t }) ?? -1
        let age = newest >= 0 ? t - p.starts[newest] : 0
        let settle = env.reduceMotion ? 1 : Ease.spring(age, response: 0.45, damping: 0.78)
        let rest = Self.restAmount(p, t)
        let shown = newest >= 0 ? Array(max(0, newest - 4)...newest) : []
        ZStack(alignment: .top) {
            if rest > 0.001 {
                restingPill(p, t: t).offset(y: p.top).opacity(rest)
            }
            ForEach(shown.reversed(), id: \.self) { k in
                let a = slot(k, newest: newest - 1, p), b = slot(k, newest: newest, p)
                let m = Slot.mix(a, b, settle)
                card(p.cards[k], p: p, t: t, height: m.height, content: m.content, landing: k == newest ? settle : 1)
                    .scaleEffect(m.scale, anchor: .top)
                    .opacity(clamp01(m.opacity) * (1 - 0.65 * rest))
                    .offset(y: m.y)
                    .zIndex(Double(k))
            }
            if newest >= 2 {
                let n = slot(newest - 2, newest: newest, p)
                Text("\(newest - 1) more")
                    .font(.system(size: max(6, 13 * p.unit), weight: .semibold))
                    .foregroundStyle(Self.dim)
                    .offset(y: n.y + n.height + 3 * 8 * p.unit)
                    .opacity(clamp01(settle) * (1 - rest) + 0.2 * rest)
            }
        }
        .frame(width: env.canvas.width, height: env.canvas.height, alignment: .top)
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        if let newest = p.starts.lastIndex(where: { $0 <= t }) {
            // A card dropping in and the stack sliding under it: full rate.
            if t - p.starts[newest] < Self.arrive { return .animating(fps: 120) }
        }
        // A rest fading in or out.
        for r in p.rests {
            if r.from.isFinite, t >= r.from, t < r.from + Self.restIn { return .animating(fps: 60) }
            if t >= r.to - Self.restOut.0, t < r.to + Self.restOut.1 { return .animating(fps: 60) }
        }
        if p.rests.contains(where: { t >= $0.from && t < $0.to }) { return .animating(fps: env.reduceMotion ? 10 : 24) }
        if let newest = p.starts.lastIndex(where: { $0 <= t }) {
            let line = p.cards[newest].line
            // While words are being sung the karaoke wipe moves.
            if t < (line.words.last?.end ?? line.start) + 0.6 { return .animating(fps: 60) }
        }
        let next = p.starts.first(where: { $0 > t })
        let nextRest = p.rests.flatMap { [$0.from, $0.to - Self.restOut.0] }.filter { $0 > t }.min()
        return .idle(until: [next, nextRest].compactMap { $0 }.min())
    }

    // MARK: Layout

    struct Slot {
        var y, height, scale, opacity, content: Double
        static func mix(_ a: Slot, _ b: Slot, _ f: Double) -> Slot {
            Slot(y: lerp(a.y, b.y, f), height: lerp(a.height, b.height, clamp01(f)), scale: lerp(a.scale, b.scale, f),
                 opacity: lerp(a.opacity, b.opacity, f), content: clamp01(lerp(a.content, b.content, f)))
        }
    }

    /// Where card `k` sits, and how it looks, when card `n` is the newest one. The newest card is on
    /// top, the one before it right below, and older ones become a pile peeking out under that.
    private func slot(_ k: Int, newest n: Int, _ p: Prepared) -> Slot {
        let rank = n - k
        let own = p.cards[k].height
        let gap = 10 * p.unit
        switch rank {
        case ..<0: return Slot(y: p.top - 44 * p.unit, height: own, scale: 0.96, opacity: 0, content: 1)
        case 0: return Slot(y: p.top, height: own, scale: 1, opacity: 1, content: 1)
        case 1: return Slot(y: p.top + p.cards[n].height + gap, height: own, scale: 1, opacity: 0.86, content: 1)
        default:
            let second = p.top + p.cards[n].height + gap
            let h = p.cards[n - 1].height
            let depth = Double(min(rank - 1, 3))
            let s = 1 - 0.05 * depth
            // Bottom edge peeks out 8 pt per layer below the second card.
            return Slot(y: second + h * (1 - s) + depth * 8 * p.unit, height: h, scale: s,
                        opacity: rank == 2 ? 0.6 : rank == 3 ? 0.35 : 0, content: 0)
        }
    }

    // MARK: Cards

    @ViewBuilder
    private func card(_ c: Card, p: Prepared, t: Double, height: Double, content: Double, landing: Double) -> some View {
        let u = p.unit
        let body = Text.karaoke(c.line.words, font: .system(size: p.bodySize, weight: .semibold))
            .textRenderer(KaraokeRenderer(t: t, words: c.line.words, base: RGBA(1, 1, 1, 0.5), lit: RGBA(1, 1, 1), glow: 0.35))
            .lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
        Group {
            if content <= 0.001 {
                Color.clear      // a card in the pile shows only its edge: nothing inside to render
            } else {
            switch c.kind {
            case .banner:
                let cardAccents = [c.accent, c.accent.opacity(0.68), p.accents.last ?? c.accent]
                HStack(alignment: .top, spacing: 12 * u) {
                    appGlyph(c.glyph, size: 40 * u, accents: cardAccents)
                    VStack(alignment: .leading, spacing: 4 * u) {
                        HStack(spacing: 6 * u) {
                            Text(c.app.uppercased()).font(.system(size: max(5, 11 * u), weight: .bold)).tracking(0.6)
                                .foregroundStyle(c.accent.opacity(0.95))
                            if let sub = c.subtitle {
                                Text("· \(sub)").font(.system(size: max(5, 11 * u), weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.62))
                                    .lineLimit(1)
                            }
                            Spacer()
                            Text("now").font(.system(size: max(5, 11 * u), weight: .medium)).foregroundStyle(Self.dim)
                        }
                        body
                    }
                }
                .padding(.horizontal, 16 * u).padding(.vertical, 14 * u)
            case .widget(let symbol, let caption):
                let widgetAccents = [c.accent, p.accents[1], c.accent.opacity(0.75)]
                HStack(alignment: .center, spacing: 16 * u) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 18 * u, style: .continuous)
                            .fill(LinearGradient(colors: widgetAccents, startPoint: .topLeading, endPoint: .bottomTrailing))
                        Image(systemName: symbol).font(.system(size: 34 * u, weight: .semibold)).foregroundStyle(.white)
                    }
                    .frame(width: 76 * u, height: 76 * u)
                    VStack(alignment: .leading, spacing: 6 * u) {
                        Text(caption.uppercased()).font(.system(size: max(5, 11 * u), weight: .bold)).tracking(0.6)
                            .foregroundStyle(c.accent)
                        body
                    }
                }
                .padding(16 * u)
            }
            }
        }
        .opacity(content)   // cards in the pile show only their edge
        .frame(width: p.width, height: height, alignment: .topLeading)
        .clipped()
        .background(
            RoundedRectangle(cornerRadius: 20 * u, style: .continuous)
                .fill(p.fill)
                .overlay(RoundedRectangle(cornerRadius: 20 * u, style: .continuous).strokeBorder(.white.opacity(0.08)))
        )
        .overlay(alignment: .topLeading) {
            // A brief glow outline as a card lands.
            if landing < 0.98 {
                RoundedRectangle(cornerRadius: 20 * u, style: .continuous)
                    .strokeBorder(LinearGradient(colors: p.accents, startPoint: .leading, endPoint: .trailing),
                                  lineWidth: 1.5 * max(u, 0.5))
                    .opacity(clamp01(1 - landing))
            }
        }
    }

    private func appGlyph(_ symbol: String, size: Double, accents: [Color]) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                .fill(LinearGradient(colors: accents, startPoint: .topLeading, endPoint: .bottomTrailing))
            Image(systemName: symbol).font(.system(size: size * 0.5, weight: .semibold)).foregroundStyle(.white)
        }
        .frame(width: size, height: size)
    }

    /// Before the first line and in long breaks: a small "Now playing" pill with breathing dots.
    private func restingPill(_ p: Prepared, t: Double) -> some View {
        let u = p.unit
        return HStack(spacing: 10 * u) {
            appGlyph("music.note", size: 26 * u, accents: p.accents)
            HStack(spacing: 6 * u) {
                ForEach(0..<3, id: \.self) { k in
                    let phase = 0.5 + 0.5 * sin((t * 1.4 - Double(k) * 0.33) * 2 * .pi)
                    Circle().fill(.white.opacity(0.35 + 0.6 * phase)).frame(width: 7 * u, height: 7 * u)
                }
            }
        }
        .padding(.horizontal, 14 * u).padding(.vertical, 10 * u)
        .background(Capsule().fill(p.fill))
    }
}
