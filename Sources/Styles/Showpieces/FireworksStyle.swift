import SwiftUI
import AppKit

/// Fireworks: a show over a city harbour at night, as a camera across the water films it. Every
/// word is a shell. A comet climbs from a barge with a flickering, sparkling tail and breaks at
/// the word in one of nine classic patterns: peony, chrysanthemum, willow, brocade, palm, ring,
/// crossette, crackle or strobe. Its stars fly out on ballistic paths with drag and gravity and
/// burn white-hot, then in colour, then flicker out as embers; charcoal stars leave hanging
/// trails of glitter. The word catches fire from the break outward and burns like lancework in
/// the shell's colour: it blazes white where it is sung while a gerb spits sparks at the karaoke
/// edge, smoke curls up off it, and when the line is over its letters flare, drip embers and
/// burn out. Each break flashes on the sky, the skyline and the water (light falling off with
/// distance, a glitter path of reflections under it) and leaves smoke that drifts on the wind and
/// glows in the colour of every later burst near it. Shell colours are real pyrotechnic hues,
/// fired mostly in the album's own; its tones tint the night and the city's light.
///
/// Pure function of song time: shells, words and puffs of smoke are laid out in prepare(), every
/// star and spark is hashed from its indices, and all motion is closed form (ballistic flight
/// with linear drag). Sparks are batched by colour and alpha level; the sky, the city, its
/// facade-light mask and the glow and smoke sprites are baked once.
struct FireworksStyle: LyricStyle {
    // MARK: - Model

    enum Kind: Int, Sendable, CaseIterable {
        case peony, chrysanthemum, willow, brocade, palm, ring, crossette, crackle, strobe
    }

    /// How a kind of shell flies: radius and star count relative to a peony, burn time (s), drag
    /// (per s), gravity (font sizes per s²), brightness of its light, and how long its stars'
    /// trails hang (s; 0 for none).
    struct KindParams { let reach, count, life, drag, gravity, power, trail: Double }

    static func params(_ k: Kind) -> KindParams {
        switch k {
        case .peony:         return KindParams(reach: 1.00, count: 92, life: 2.05, drag: 2.10, gravity: 2.4, power: 1.00, trail: 0)
        case .chrysanthemum: return KindParams(reach: 1.04, count: 76, life: 2.20, drag: 2.05, gravity: 2.3, power: 1.00, trail: 0.46)
        case .willow:        return KindParams(reach: 1.16, count: 58, life: 3.40, drag: 3.00, gravity: 1.9, power: 0.80, trail: 1.15)
        case .brocade:       return KindParams(reach: 1.10, count: 50, life: 2.60, drag: 2.60, gravity: 2.1, power: 0.95, trail: 0.78)
        case .palm:          return KindParams(reach: 1.20, count: 9,  life: 2.30, drag: 1.60, gravity: 2.7, power: 0.85, trail: 0.62)
        case .ring:          return KindParams(reach: 1.06, count: 50, life: 1.95, drag: 2.15, gravity: 2.2, power: 0.85, trail: 0)
        case .crossette:     return KindParams(reach: 0.78, count: 12, life: 0.55, drag: 1.70, gravity: 2.4, power: 0.90, trail: 0.30)
        case .crackle:       return KindParams(reach: 0.90, count: 50, life: 1.15, drag: 2.40, gravity: 2.6, power: 0.95, trail: 0)
        case .strobe:        return KindParams(reach: 0.92, count: 52, life: 2.60, drag: 2.40, gravity: 1.5, power: 0.60, trail: 0)
        }
    }

    struct Shell: Sendable {
        let kind: Kind
        let launch, burst: Double
        let from, at: CGPoint
        /// How far the main stars fly before drag stops them.
        let reach: Double
        let count, pistil: Int
        let color, pistilColor: Int
        let salt: Int
        let spin: Double
        /// Ring shells: the ring's squash and roll.
        let ring, roll: Double
        let life, drag, gravity, power: Double
        /// Anything of it is drawn until burst + span.
        let span: Double
    }

    struct Word: Sendable {
        let start, end: Double
        /// Left edge / vertical centre on the canvas, before any lift; the word spans `width`.
        let origin: CGPoint
        let width: Double
        let glyphs: Path
        let letters: [Letter]
        /// Points on the letters (relative to the origin), grouped by letter.
        let points: [[CGPoint]]
        /// Per letter: when it burns out (song time).
        let breakAt: [Double]
        let color: Int
        let shell: Shell
        let phase: Double
        let salt: Int

        func progress(_ t: Double) -> Double { clamp01((t - start) / max(end - start, 0.1)) }

        /// Seconds after the burst at which local x catches fire (from the burst centre outward).
        @inline(__always) func ignite(_ x: Double) -> Double {
            let half = max(width / 2, 1)
            return 0.02 + FireworksStyle.igniteSpan * pow(min(abs(x - width / 2) / half, 1), 0.85)
        }
    }

    /// A puff of smoke: from a break, a climbing comet or a burning word.
    struct Puff: Sendable {
        let born, life: Double
        let x, y, vx, vy: Double
        /// Upward drift (points per second) on top of the wind: warm smoke off the lances rises.
        let rise: Double
        let size, grow, density: Double
        let sprite: Int
        let rot, turn: Double
        /// The burning word that lights it from below (line, word), or -1.
        let line, word: Int
    }

    struct Push: Sendable { let at, by: Double }

    struct Line: Sendable {
        let words: [Word]
        let launch: Double
        let exit: Double
        let gone: Double
        let pushes: [Push]
        /// The lyric block on the canvas before any lift, padded for glow.
        let rect: CGRect
    }

    struct Geometry: Sendable {
        let W, H, top, horizon, cityTop, cy: Double
        let unit, fs: Double
        let full: Bool
    }

    struct Prepared: Sendable {
        let lines: [Line]
        /// Palette colours, then white-hot, gold, silver and ember.
        let colors: [RGBA]
        let P: Int
        let ink: RGBA
        let sky: CGImage?
        let front: CGImage?
        let frontRect: CGRect
        /// The city's walls and roofs as a mask, for the light of the bursts.
        let facade: CGImage?
        /// A soft glow sprite per colour, and the smoke sprites.
        let halos: [CGImage]
        let smoke: [CGImage]
        /// Every puff of smoke in the song, by birth.
        let puffs: [Puff]
        let maxPuffLife: Double
        /// When some smoke is still drifting (merged, sorted).
        let smokeSpans: [(Double, Double)]
        let ambient: RGBA
        let wind: (Double, Double)
        let night: RGBA
        let geo: Geometry
        let seed: UInt64
    }

    // Timing (seconds).
    static let climb = 0.62          // comet flight
    static let burstLead = 0.30      // a word bursts this long before it is sung
    static let launchLead = climb + burstLead
    static let pushTime = 0.55       // an old line glides up out of the way of the next one
    static let hold = 1.6            // a line stays this long after its last word when nothing follows
    static let breakSpread = 0.34    // its letters burn out left to right over this
    static let burnOut = 0.42        // a letter dims through orange to nothing over this
    static let igniteSpan = 0.13     // the last letter of a word catches fire this long after the burst
    static let shutter = 0.045       // motion blur of a moving star (a camera at about 1/25 s)
    static let smokeLife = 9.0

    // MARK: - Prepare

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let layout = EffectBuilder.build(.aurora, tl, env: env,
                                         options: .init(baseSize: 76, wrap: 0.76, lineSpacing: 1.22, dotPitch: 0.1, weight: .heavy),
                                         spans: { _ in [] })
        let W = layout.W, H = layout.H, u = layout.unit, fs = layout.fontSize
        let full = env.surface == .fullScreen
        let top = Double(env.topInset)
        let horizon = (H * (full ? 0.845 : 0.885)).rounded()
        let cityMax = H * (full ? 0.15 : 0.105)
        let cy = top + (horizon - cityMax * 0.35 - top) * 0.5
        let geo = Geometry(W: W, H: H, top: top, horizon: horizon, cityTop: horizon - cityMax, cy: cy,
                           unit: u, fs: fs, full: full)
        let rm = env.reduceMotion, low = env.lowPower
        let theme = Theme(env)
        let P = theme.palette.count
        let colors = theme.palette + [RGBA(1, 0.97, 0.92), theme.gold, theme.silver, RGBA(1.0, 0.40, 0.10)]
        let WHITE = P, GOLD = P + 1, SILVER = P + 2
        var ink = RGBA(env.colors.text.r, env.colors.text.g, env.colors.text.b)
        if ink.luminance < 0.5 { ink = RGBA(1, 1, 1) }
        let lh = layout.lineHeight
        let src = layout.lines

        // Pass 1: when each line arrives and when it burns out.
        let launches = src.map { ($0.words.first?.start ?? $0.start) - (rm ? 0.5 : Self.launchLead) }
        var exits: [Double] = []
        var broken: [Double] = []
        for (li, l) in src.enumerated() {
            let next = li + 1 < src.count ? launches[li + 1] : .infinity
            let e = max(l.lastWordEnd + 0.1, min(l.lastWordEnd + Self.hold, next - (rm ? 0.25 : 0.36)))
            exits.append(e)
            broken.append(e + (rm ? 0.4 : Self.breakSpread + 0.06 + Self.burnOut))
        }
        // Pass 2: a line whose letters would still burn where the next line's words break glides
        // up out of their way (and the lines above it with it).
        let extents: [(Double, Double)] = src.map { l in
            (l.words.map { W / 2 + $0.x }.min() ?? W / 2, l.words.map { W / 2 + $0.x + $0.width }.max() ?? W / 2)
        }
        func goneAt(_ li: Int, _ x: Double) -> Double {
            let (a, b) = extents[li]
            return exits[li] + Self.breakSpread * clamp01((x - a) / max(b - a, 1)) + 0.06 + Self.burnOut * 0.7
        }
        var pushes = [[Push]](repeating: [], count: src.count)
        if !rm {
            for li in src.indices.reversed() {
                for j in stride(from: li + 1, to: min(li + 4, src.count), by: 1) {
                    var clash = false
                    if j == li + 1 {
                        for w in src[j].words {
                            let x0 = W / 2 + w.x - fs * 0.4, x1 = W / 2 + w.x + w.width + fs * 0.4
                            guard x1 > extents[li].0, x0 < extents[li].1 else { continue }
                            if goneAt(li, x1) > w.start - Self.burstLead + 0.05 { clash = true; break }
                        }
                    } else {
                        clash = pushes[j - 1].contains { abs($0.at - (launches[j] - 0.05)) < 1e-9 }
                            && broken[li] > launches[j] - 0.05
                    }
                    guard clash else { break }
                    let by = (Double(src[j - 1].rows) + Double(src[j].rows)) / 2 * lh * 1.02
                    pushes[li].append(Push(at: launches[j] - 0.05, by: by))
                }
            }
        }

        // Pass 3: words, shells and smoke.
        var rng = SeededRandom(env.seed, 0xF1BE_0F0E)
        var lastColor = -1, lastKind = -1
        var lastBurst = -Double.infinity
        var lines: [Line] = []
        var puffs: [Puff] = []
        let windSign: Double = rng.unit() < 0.65 ? 1 : -1
        let wind = (windSign * fs * rng.range(0.16, 0.30), -fs * 0.05)
        for (li, l) in src.enumerated() {
            var placed: [(EWord, WordShape, CGPoint)] = []
            var minX = Double.infinity, maxX = -Double.infinity
            var minY = Double.infinity, maxY = -Double.infinity
            for (wi, w) in l.words.enumerated() {
                guard let shape = layout.shape(l, wi), w.width > 0.5 else { continue }
                let o = layout.origin(l, w, cx: W / 2, cy: cy)
                placed.append((w, shape, o))
                minX = min(minX, o.x); maxX = max(maxX, o.x + w.width)
                minY = min(minY, o.y - fs * 0.62); maxY = max(maxY, o.y + fs * 0.62)
            }
            let span = max(maxX - minX, 1)
            var words: [Word] = []
            var lastEvent = exits[li] + Self.breakSpread + 0.3 + Self.burnOut + 1.4
            for (k, item) in placed.enumerated() {
                let (w, shape, o) = item
                let burst = w.start - Self.burstLead
                let lift = Self.lift(pushes[li], burst)
                let centre = CGPoint(x: o.x + w.width / 2, y: o.y - lift)
                // Quick successions fire smaller, rounder shells so the sky never fills up; held
                // words and the last word of a line get the big hanging effects.
                let gap = burst - lastBurst
                lastBurst = burst
                let busy = min(max(gap / 0.55, 0.55), 1)
                let big = k == placed.count - 1 || w.end - w.start > 0.75
                var kind = Self.pickKind(rng.unit(), busy: busy, big: big)
                if kind.rawValue == lastKind { kind = Self.pickKind(rng.unit(), busy: busy, big: big) }
                if kind.rawValue == lastKind { kind = Kind(rawValue: (kind.rawValue + 1) % 2)! }
                lastKind = kind.rawValue
                var c = theme.pick(rng.unit())
                if c == lastColor { c = theme.pick(rng.unit()) }
                if c == lastColor { c = (c + 1) % P }
                lastColor = c
                let metal = rng.unit() < theme.silverChance ? SILVER : GOLD
                let mix = rng.unit()
                let color: Int
                switch kind {
                case .willow, .brocade, .crackle: color = metal
                case .strobe: color = SILVER
                case .palm: color = mix < 0.5 ? metal : c
                case .crossette: color = mix < 0.4 ? metal : c
                default: color = c
                }
                let kp = Self.params(kind)
                let reach = max(w.width * 0.5 + fs * 1.8, fs * 2.9) * (0.74 + 0.26 * busy) * (full ? 1.3 : 1) * kp.reach
                let side = rng.range(-1, 1)
                let fromX = min(max(centre.x + (W / 2 - centre.x) * 0.3 + side * W * 0.08, W * 0.05), W * 0.95)
                let count = max(6, Int((kp.count * (low ? 0.45 : 1) * (full ? 1.12 : 1) * (0.55 + 0.45 * busy)).rounded()))
                let pr = rng.unit()
                var pistil = (kind == .peony || kind == .ring) && !low && busy >= 0.8 && pr < 0.45 ? 22 : 0
                var pc: Int = rng.unit() < 0.5 ? WHITE : (c + 3) % P
                // Gold and silver effects carry a heart in the word's colour.
                if color >= P && !low { pistil = 20; pc = c }
                let spin = rng.range(0, 6.283)
                let squash = rng.range(0.30, 0.55), roll = rng.range(-0.5, 0.5)
                let lifeScale = rng.range(0.92, 1.10)
                let life = kp.life * lifeScale
                var spanT = life * 1.16 + kp.trail + 0.1
                if kind == .crossette { spanT += 0.95 }
                if kind == .crackle { spanT += 0.5 }
                let shell = Shell(kind: kind, launch: burst - Self.climb, burst: burst,
                                  from: CGPoint(x: fromX, y: horizon + 1 * u), at: centre, reach: reach,
                                  count: count, pistil: pistil, color: color, pistilColor: pc, salt: li &* 64 &+ k,
                                  spin: spin, ring: squash, roll: roll, life: life, drag: kp.drag,
                                  gravity: kp.gravity * fs, power: kp.power, span: spanT)
                lastEvent = max(lastEvent, burst + spanT)

                // Per letter: when it burns out.
                var breakAt: [Double] = []
                for L in shape.letters {
                    let fx = (o.x + L.mid - minX) / span
                    let row = Double(w.row) / Double(max(l.rows, 1))
                    let jitter = rng.range(0, 0.05)
                    breakAt.append(rm ? exits[li] : exits[li] + Self.breakSpread * fx + 0.06 * row + jitter)
                }
                // Points on the letters, grouped by letter.
                var points = [[CGPoint]](repeating: [], count: shape.letters.count)
                if !shape.letters.isEmpty {
                    for pt in shape.points { points[Self.letterIndex(shape.letters, pt.x)].append(pt) }
                }
                let word = Word(start: w.start, end: w.end, origin: o, width: w.width, glyphs: shape.glyphs,
                                letters: shape.letters, points: points, breakAt: breakAt, color: c, shell: shell,
                                phase: rng.range(0, 6.283), salt: li &* 131 &+ k)
                words.append(word)
                if !rm {
                    Self.smoke(for: word, line: li, index: k, lift: { Self.lift(pushes[li], $0) }, geo: geo, low: low,
                               seed: env.seed, into: &puffs)
                }
            }
            let rect = minX.isFinite
                ? CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY).insetBy(dx: -fs * 0.9, dy: -fs * 0.9)
                : .zero
            let launch = words.map(\.shell.launch).min() ?? launches[li]
            lines.append(Line(words: words, launch: rm ? launches[li] : launch, exit: exits[li],
                              gone: rm ? broken[li] + 0.05 : lastEvent, pushes: pushes[li], rect: rect))
        }
        puffs.sort { $0.born < $1.born }
        var spans: [(Double, Double)] = []
        for pf in puffs {
            let a = pf.born, b = pf.born + pf.life
            if let last = spans.last, a <= last.1 + 0.05 { spans[spans.count - 1].1 = max(last.1, b) } else { spans.append((a, b)) }
        }

        // Backdrop.
        let tint = SkyTint(env)
        let scale = min(2.0, 3400.0 / max(W, H, 1))
        let (sky, _) = Self.bitmap(CGRect(x: 0, y: 0, width: W, height: H), scale: scale, opaque: true) { cg in
            Self.paintSky(cg, geo, tint)
        }
        let frontTop = (geo.cityTop - cityMax * 0.45).rounded(.down)
        let frontArea = CGRect(x: 0, y: frontTop, width: W, height: H - frontTop)
        let (front, frontRect) = Self.bitmap(frontArea, scale: scale, opaque: false) { cg in
            Self.paintCity(cg, geo, tint, facade: false)
        }
        let (facade, _) = rm ? (nil, frontRect) : Self.bitmap(frontArea, scale: min(scale, 1), opaque: false) { cg in
            Self.paintCity(cg, geo, tint, facade: true)
        }
        let halos = rm ? [] : colors.map { Self.haloSprite($0) }.compactMap { $0 }
        let smoke = rm ? [] : (0..<4).compactMap { Self.smokeSprite($0) }

        return Prepared(lines: lines, colors: colors, P: P, ink: ink, sky: sky, front: front, frontRect: frontRect,
                        facade: facade, halos: halos, smoke: smoke, puffs: puffs,
                        maxPuffLife: puffs.map(\.life).max() ?? 0, smokeSpans: spans,
                        ambient: tint.cityGlow, wind: wind, night: tint.zenith, geo: geo, seed: env.seed)
    }

    static func letterIndex(_ letters: [Letter], _ x: Double) -> Int {
        var best = 0, bestD = Double.infinity
        for (i, L) in letters.enumerated() {
            if x >= L.x0 && x <= L.x1 { return i }
            let d = min(abs(x - L.x0), abs(x - L.x1))
            if d < bestD { bestD = d; best = i }
        }
        return best
    }

    /// Which kind of shell to fire.
    static func pickKind(_ r: Double, busy: Double, big: Bool) -> Kind {
        var w: [Double] = busy < 0.8
            ? [0.40, 0.30, 0, 0, 0, 0.12, 0, 0.18, 0]
            : [0.17, 0.16, 0.11, 0.10, 0.09, 0.10, 0.10, 0.09, 0.08]
        if big && busy >= 0.8 { w[2] *= 2.6; w[3] *= 2.2; w[4] *= 2.0 }
        let total = w.reduce(0, +)
        var acc = 0.0
        for (i, x) in w.enumerated() {
            acc += x / total
            if r < acc { return Kind(rawValue: i)! }
        }
        return .peony
    }

    /// The smoke a shell and its word leave: a cloud where it breaks, wisps along the comet's
    /// climb, smoke curling up off the burning letters and a last puff when they burn out.
    static func smoke(for w: Word, line li: Int, index k: Int, lift: (Double) -> Double, geo g: Geometry, low: Bool,
                      seed: UInt64, into puffs: inout [Puff]) {
        let s = w.shell, fs = g.fs
        let kp = params(s.kind)
        let heavy = s.kind == .willow || s.kind == .brocade || s.kind == .palm
        // The break: a cloud about as wide as the shell, filling in as its stars burn.
        let nb = low ? 2 : (heavy ? 6 : 4)
        for j in 0..<nb {
            let (a, b, c) = hash3(s.salt, j, 61, seed)
            let (d, e, f) = hash3(s.salt, j, 62, seed)
            let ang = a * 2 * .pi, rad = s.reach * (0.12 + 0.36 * b.squareRoot())
            let born = s.burst + 0.12 + 0.5 * c * min(1, kp.life / 1.7)
            let sag = heavy ? s.gravity / s.drag * 0.5 * Double(j % 2) : 0
            puffs.append(Puff(born: born, life: (low ? 5.5 : smokeLife) * (0.75 + 0.45 * d),
                              x: s.at.x + cos(ang) * rad, y: s.at.y + sin(ang) * rad * 0.8 + sag,
                              vx: cos(ang) * fs * 0.5, vy: sin(ang) * fs * 0.4, rise: fs * 0.04,
                              size: s.reach * (0.62 + 0.42 * e), grow: 0.55 + 0.35 * f,
                              density: (heavy ? 0.26 : 0.2) * (0.75 + 0.5 * e), sprite: Int(d * 4) % 4,
                              rot: f * 6.283, turn: (e - 0.5) * 0.12, line: -1, word: -1))
        }
        // The comet's climb.
        if !low {
            for j in 0..<2 {
                let (a, b, c) = hash3(s.salt, j, 63, seed)
                let q = 0.3 + 0.35 * Double(j) + 0.1 * a
                let pt = rocket(s, q * climb)
                puffs.append(Puff(born: s.launch + q * climb, life: 3.2 + 1.2 * b, x: pt.x, y: pt.y, vx: 0, vy: 0,
                                  rise: fs * 0.08, size: fs * (0.55 + 0.25 * c), grow: 1.1, density: 0.13,
                                  sprite: (j + Int(c * 4)) % 4, rot: a * 6.283, turn: 0.08, line: -1, word: -1))
            }
        }
        // Smoke curling up off the burning letters, lit by them.
        guard !low, let lastBreak = w.breakAt.max() else { return }
        let from = s.burst + 0.35, to = lastBreak + 0.2
        let n = min(4, max(1, Int((to - from) / 0.95)))
        for j in 0..<n {
            let (a, b, c) = hash3(w.salt, j, 64, seed)
            let born = from + (to - from) * (Double(j) + 0.3 + 0.4 * a) / Double(n)
            let x = w.origin.x + w.width * (0.15 + 0.7 * b)
            let y = w.origin.y - lift(born) - fs * 0.45
            puffs.append(Puff(born: born, life: 3.4 + 1.2 * c, x: x, y: y, vx: (a - 0.5) * fs * 0.3, vy: -fs * 0.2,
                              rise: fs * 0.42, size: fs * (0.85 + 0.4 * c), grow: 0.9, density: 0.15,
                              sprite: (j + Int(b * 4)) % 4, rot: c * 6.283, turn: (a - 0.5) * 0.2, line: li, word: k))
        }
        // The last puff as the word burns out.
        let (a, b, c) = hash3(w.salt, 9, 64, seed)
        let mid = w.breakAt.reduce(0, +) / Double(max(w.breakAt.count, 1))
        puffs.append(Puff(born: mid + 0.08, life: 4.2 + 1.2 * c, x: w.origin.x + w.width * (0.3 + 0.4 * a),
                          y: w.origin.y - lift(mid) - fs * 0.15, vx: 0, vy: -fs * 0.15, rise: fs * 0.3,
                          size: max(fs * 1.1, w.width * 0.55), grow: 0.8, density: 0.16 + 0.05 * b,
                          sprite: Int(b * 4) % 4, rot: a * 6.283, turn: 0.06, line: li, word: k))
    }

    @inline(__always) static func lift(_ pushes: [Push], _ t: Double) -> Double {
        var y = 0.0
        for p in pushes where t > p.at { y += p.by * Ease.inOutCubic((t - p.at) / pushTime) }
        return y
    }

    // MARK: - Colour

    /// The show's colours. Real pyrotechnic hues (strontium red, calcium orange, sodium yellow,
    /// barium green, aqua, copper blue, violet, magenta), fired mostly in the album's own hues
    /// and nudged a little toward its tone; gold or silver for the charcoal and metal effects.
    struct Theme {
        let palette: [RGBA]
        let weights: [Double]
        let silverChance: Double
        let gold, silver: RGBA

        static let hues: [RGBA] = [
            RGBA(1.00, 0.24, 0.20), RGBA(1.00, 0.52, 0.16), RGBA(1.00, 0.84, 0.32), RGBA(0.38, 1.00, 0.38),
            RGBA(0.26, 0.92, 0.92), RGBA(0.32, 0.52, 1.00), RGBA(0.70, 0.42, 1.00), RGBA(1.00, 0.36, 0.76),
        ]
        static let base: [Double] = [1.0, 0.75, 0.6, 0.95, 0.65, 0.95, 0.9, 0.8]

        init(_ env: StyleEnvironment) {
            let h = env.colors.highlight
            let hl = RGBA(h.r, h.g, h.b)
            let (hh, hs, _) = hsv(hl)
            var w = Self.base
            var pal = Self.hues
            if let album = env.albumBackground {
                let light = RGBA(album.light.r, album.light.g, album.light.b)
                let surf = RGBA(album.surface.r, album.surface.g, album.surface.b)
                let (lhue, ls, _) = hsv(light), (shue, ss, _) = hsv(surf)
                for i in pal.indices {
                    let (hue, _, _) = hsv(Self.hues[i])
                    let a = ls > 0.12 ? affinity(hue, lhue, 0.085) : 0
                    let b = hs > 0.14 ? affinity(hue, hh, 0.085) : 0
                    let c = ss > 0.15 ? affinity(hue, shue, 0.1) : 0
                    w[i] = Self.base[i] * (0.07 + 1.8 * a + 1.0 * b + 0.5 * c)
                    pal[i] = Self.hues[i].mix(light.saturated(0.6, value: 1), 0.16 * max(a, b))
                }
                silverChance = ls > 0.12 ? 0.2 + 0.6 * (1 - affinity(lhue, 0.09, 0.16)) : 0.45
            } else {
                for i in pal.indices {
                    let (hue, _, _) = hsv(Self.hues[i])
                    w[i] = Self.base[i] * (0.55 + 0.9 * (hs > 0.14 ? affinity(hue, hh, 0.1) : 0))
                }
                silverChance = 0.3
            }
            let total = w.reduce(0, +)
            weights = w.map { $0 / total }
            palette = pal
            gold = RGBA(1.0, 0.70, 0.32).mix(hl, 0.1)
            silver = RGBA(0.86, 0.90, 1.0)
        }

        func pick(_ r: Double) -> Int {
            var acc = 0.0
            for (i, x) in weights.enumerated() {
                acc += x
                if r < acc { return i }
            }
            return weights.count - 1
        }
    }

    static func hsv(_ c: RGBA) -> (Double, Double, Double) {
        let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b), d = mx - mn
        var h = 0.0
        if d > 0 {
            if mx == c.r { h = (c.g - c.b) / d } else if mx == c.g { h = (c.b - c.r) / d + 2 } else { h = (c.r - c.g) / d + 4 }
            h /= 6
            if h < 0 { h += 1 }
        }
        return (h, mx > 0 ? d / mx : 0, mx)
    }

    /// 1 for the same hue, falling off with the distance around the colour wheel.
    static func affinity(_ a: Double, _ b: Double, _ width: Double) -> Double {
        var d = abs(a - b).truncatingRemainder(dividingBy: 1)
        if d > 0.5 { d = 1 - d }
        return exp(-(d / width) * (d / width))
    }

    // MARK: - Demand

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        guard !p.lines.isEmpty else { return .idle(until: nil) }
        var next = Double.infinity
        for l in p.lines {
            if t < l.launch - 0.02 { next = min(next, l.launch - 0.02); continue }
            if t <= l.gone {
                if env.reduceMotion { return .animating(fps: 30) }
                return .animating(fps: env.lowPower ? 60 : 120)
            }
        }
        // Smoke drifting on the wind: slow, so a calm rate keeps it smooth.
        for s in p.smokeSpans {
            if t < s.0 { next = min(next, s.0); break }
            if t <= s.1 { return .animating(fps: 30) }
        }
        return .idle(until: next.isFinite ? next : nil)
    }

    // MARK: - View

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas { ctx, _ in
            Self.draw(&ctx, p, t: t, env: env)
        }
        .frame(width: env.canvas.width, height: env.canvas.height)
    }

    // MARK: - Flight

    /// Ballistic flight with linear drag `k` and gravity `g` (y down), `s` seconds after launch.
    @inline(__always) static func fly(_ p: CGPoint, _ vx: Double, _ vy: Double, g: Double, k: Double, _ s: Double) -> CGPoint {
        let e = (1 - exp(-k * s)) / k
        let vt = g / k
        return CGPoint(x: p.x + vx * e, y: p.y + (vy - vt) * e + vt * s)
    }

    /// The comet `tau` seconds after launch: decelerating up to the break, as a shell nears its apex.
    @inline(__always) static func rocket(_ s: Shell, _ tau: Double) -> CGPoint {
        let q = clamp01(tau / climb)
        let up = q * (2 - q)
        let wiggle = sin(q * 17 + s.spin) * (1 - q) * 1.4
        return CGPoint(x: s.from.x + (s.at.x - s.from.x) * (0.25 * q + 0.75 * up) + wiggle, y: s.from.y + (s.at.y - s.from.y) * up)
    }

    @inline(__always) static func rocketVelocity(_ s: Shell, _ tau: Double) -> (Double, Double) {
        let q = clamp01(tau / climb)
        return ((s.at.x - s.from.x) * (0.25 + 0.75 * (2 - 2 * q)) / climb, (s.at.y - s.from.y) * (2 - 2 * q) / climb)
    }

    /// Light a shell gives off `sb` seconds after its break: the flash of the burst charge and
    /// the glow of its burning stars.
    @inline(__always) static func light(_ s: Shell, _ sb: Double) -> (flash: Double, glow: Double) {
        guard sb >= 0 else { return (0, 0) }
        let flash = exp(-sb / 0.05)
        let L = s.life
        let fade = sb < L * 0.45 ? 1 : max(0, 1 - (sb - L * 0.45) / (L * 0.75))
        return (flash, s.power * smoothstep(0, 0.04, sb) * fade * fade)
    }

    // MARK: - Spark shapes

    /// A spark moving from p0 to p1: a tapered streak (a hexagon), or an octagon / square when still.
    @inline(__always) static func streak(_ path: inout Path, _ p1: CGPoint, _ p0: CGPoint, _ r: Double) {
        let dx = p1.x - p0.x, dy = p1.y - p0.y
        let len = (dx * dx + dy * dy).squareRoot()
        if len < r * 0.9 { dot(&path, p1, r); return }
        let ux = dx / len, uy = dy / len, nx = -uy * r, ny = ux * r
        path.move(to: CGPoint(x: p0.x - ux * r * 0.3, y: p0.y - uy * r * 0.3))
        path.addLine(to: CGPoint(x: p1.x - ux * len * 0.35 + nx * 0.55, y: p1.y - uy * len * 0.35 + ny * 0.55))
        path.addLine(to: CGPoint(x: p1.x + nx, y: p1.y + ny))
        path.addLine(to: CGPoint(x: p1.x + ux * r, y: p1.y + uy * r))
        path.addLine(to: CGPoint(x: p1.x - nx, y: p1.y - ny))
        path.addLine(to: CGPoint(x: p1.x - ux * len * 0.35 - nx * 0.55, y: p1.y - uy * len * 0.35 - ny * 0.55))
        path.closeSubpath()
    }

    @inline(__always) static func dot(_ path: inout Path, _ c: CGPoint, _ r: Double) {
        if r < 0.9 {
            let s = r * 1.77
            path.addRect(CGRect(x: c.x - s / 2, y: c.y - s / 2, width: s, height: s))
            return
        }
        let q = r * 0.4142
        path.move(to: CGPoint(x: c.x + r, y: c.y - q))
        path.addLine(to: CGPoint(x: c.x + r, y: c.y + q))
        path.addLine(to: CGPoint(x: c.x + q, y: c.y + r))
        path.addLine(to: CGPoint(x: c.x - q, y: c.y + r))
        path.addLine(to: CGPoint(x: c.x - r, y: c.y + q))
        path.addLine(to: CGPoint(x: c.x - r, y: c.y - q))
        path.addLine(to: CGPoint(x: c.x - q, y: c.y - r))
        path.addLine(to: CGPoint(x: c.x + q, y: c.y - r))
        path.closeSubpath()
    }

    /// A four-pointed glint.
    @inline(__always) static func glint(_ path: inout Path, _ c: CGPoint, _ r: Double) {
        let q = r * 0.16
        path.move(to: CGPoint(x: c.x + r, y: c.y))
        path.addLine(to: CGPoint(x: c.x + q, y: c.y + q))
        path.addLine(to: CGPoint(x: c.x, y: c.y + r))
        path.addLine(to: CGPoint(x: c.x - q, y: c.y + q))
        path.addLine(to: CGPoint(x: c.x - r, y: c.y))
        path.addLine(to: CGPoint(x: c.x - q, y: c.y - q))
        path.addLine(to: CGPoint(x: c.x, y: c.y - r))
        path.addLine(to: CGPoint(x: c.x + q, y: c.y - q))
        path.closeSubpath()
    }

    // MARK: - Draw

    /// A light in the sky: a burst (flash and glow) or a burning word.
    struct Light { let c: CGPoint; let color: RGBA; let ci, key: Int; let flash, glow, reach: Double }
    struct Halo { let c: CGPoint; let r: Double; let color: Int; let a: Double }

    static let levels = 6

    @MainActor
    private static func draw(_ ctx: inout GraphicsContext, _ p: Prepared, t: Double, env: StyleEnvironment) {
        let g = p.geo, u = g.unit, fs = g.fs
        let rm = env.reduceMotion, low = env.lowPower
        let colors = p.colors
        let P = p.P
        let WHITE = P, GOLD = P + 1, EMBER = P + 3
        let white = RGBA(1, 1, 1)
        let levels = Self.levels
        let hz = g.horizon

        if let sky = p.sky {
            ctx.draw(Image(decorative: sky, scale: 1), in: CGRect(x: 0, y: 0, width: g.W, height: g.H))
        } else {
            ctx.fill(Path(CGRect(x: 0, y: 0, width: g.W, height: g.H)), with: .color(p.night.color))
        }

        var active: [Int] = []
        for (i, l) in p.lines.enumerated() where t >= l.launch - 0.02 && t <= l.gone { active.append(i) }

        // Lights: every shell in the air, and (for the smoke) the burning words.
        var lights: [Light] = []
        var wordLights: [Light] = []
        for li in active {
            let l = p.lines[li]
            let lift = rm ? 0 : Self.lift(l.pushes, t)
            for w in l.words {
                let s = w.shell
                if rm {
                    let appear = smoothstep(w.start - 0.5, w.start - 0.15, t) * (1 - smoothstep(l.exit, l.exit + 0.4, t))
                    if appear > 0.01 {
                        lights.append(Light(c: CGPoint(x: w.origin.x + w.width / 2, y: w.origin.y), color: colors[w.color],
                                            ci: w.color, key: w.salt, flash: 0, glow: 0.35 * appear, reach: w.width * 0.5 + fs * 1.4))
                    }
                    continue
                }
                let sb = t - s.burst
                if sb >= 0 && sb < s.span {
                    let (flash, glow) = Self.light(s, sb)
                    // The cloud of stars sinks as they slow down.
                    let vt = s.gravity / s.drag
                    let sag = vt * sb - vt * (1 - exp(-s.drag * sb)) / s.drag
                    let spread = s.reach * (1 - exp(-s.drag * sb))
                    if flash > 0.003 || glow > 0.003 {
                        lights.append(Light(c: CGPoint(x: s.at.x, y: s.at.y + sag), color: colors[s.color], ci: s.color, key: s.salt, flash: flash, glow: glow,
                                            reach: max(spread, fs * 0.8)))
                    }
                }
                let lastBreak = w.breakAt.max() ?? l.exit
                if sb > 0.05 && t < lastBreak + Self.burnOut {
                    let on = smoothstep(0.05, 0.25, sb) * (1 - smoothstep(lastBreak - 0.1, lastBreak + Self.burnOut, t))
                    let sung = t >= w.start ? 1.0 + 0.5 * (1 - smoothstep(w.end, w.end + 0.9, t)) : 0.75
                    wordLights.append(Light(c: CGPoint(x: w.origin.x + w.width / 2, y: w.origin.y - lift), color: colors[w.color],
                                            ci: w.color, key: w.salt, flash: 0, glow: on * sung, reach: w.width * 0.5 + fs * 0.6))
                }
            }
        }

        // MARK: Light on the sky
        let skyRect = CGRect(x: 0, y: 0, width: g.W, height: hz + 2)
        if !lights.isEmpty {
            var l = ctx
            l.blendMode = .plusLighter
            l.clip(to: Path(skyRect))
            let skyH = hz - g.top
            var flashSum = RGBA(0, 0, 0, 0)
            for gl in lights {
                flashSum = RGBA(flashSum.r + gl.color.r * gl.flash, flashSum.g + gl.color.g * gl.flash, flashSum.b + gl.color.b * gl.flash)
                // The air around the shell, lit by its stars.
                let R = gl.reach * 2.3 + fs * 1.5
                let a = 0.085 * gl.glow + 0.45 * gl.flash
                if a > 0.004 {
                    l.fill(Path(ellipseIn: CGRect(x: gl.c.x - R, y: gl.c.y - R, width: R * 2, height: R * 2)),
                           with: .radialGradient(Gradient(stops: [
                               .init(color: gl.color.mix(white, 0.3 * min(1, gl.flash * 2)).alpha(a).color, location: 0),
                               .init(color: gl.color.alpha(a * 0.42).color, location: 0.22),
                               .init(color: gl.color.alpha(a * 0.14).color, location: 0.5),
                               .init(color: gl.color.alpha(0).color, location: 1),
                           ]), center: gl.c, startRadius: 0, endRadius: R))
                }
                // The haze over the horizon flares under it.
                let ha = (0.15 * gl.glow + 0.30 * gl.flash) / (1 + pow(max(0, hz - gl.c.y) / (skyH * 0.9), 2))
                if ha > 0.004 {
                    var e = l
                    e.translateBy(x: gl.c.x, y: hz)
                    e.scaleBy(x: g.W * 0.36 + gl.reach, y: skyH * 0.34)
                    e.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                           with: .radialGradient(Gradient(colors: [gl.color.alpha(ha).color, gl.color.alpha(ha * 0.3).color, .clear]),
                                                 center: .zero, startRadius: 0, endRadius: 1))
                }
            }
            // The flash lights the whole sky for an instant.
            let fl = max(flashSum.r, flashSum.g, flashSum.b)
            if fl > 0.01 {
                let k = 0.085 * min(fl, 1.5) / fl
                let c = RGBA(flashSum.r * k, flashSum.g * k, flashSum.b * k)
                l.fill(Path(skyRect), with: .color(Color(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: 1)))
            }
        }

        // MARK: Smoke
        if !rm, !p.puffs.isEmpty, !p.smoke.isEmpty {
            Self.drawSmoke(&ctx, p, t: t, lights: lights, wordLights: wordLights, low: low)
        }

        guard !active.isEmpty else {
            if let front = p.front { ctx.draw(Image(decorative: front, scale: 1), in: p.frontRect) }
            return
        }

        // Batches: sparks behind the words, sparks over them, glints, glow sprites, reflections.
        var back = [Path](repeating: Path(), count: colors.count * levels)
        var over = [Path](repeating: Path(), count: colors.count * levels)
        var water = [Path](repeating: Path(), count: colors.count * levels)
        var glints = [Path](repeating: Path(), count: levels)
        var halos: [Halo] = []
        let haloCap = low ? 60 : (g.full ? 420 : 320)
        var rockets: [(Shell, Double)] = []

        /// Bucket for colour c at alpha a, or -1 when too faint to draw (or not a number).
        @inline(__always) func bucket(_ c: Int, _ a: Double) -> Int {
            guard a > 0 else { return -1 }
            let lv = Int((min(a, 1) * Double(levels)).rounded()) - 1
            return lv < 0 ? -1 : c * levels + lv
        }
        @inline(__always) func flicker(_ a: Int, _ b: Int, _ rate: Double, _ on: Double) -> Double {
            let (h, _, _) = hash3(a, b, Int(floor(t * rate)), p.seed ^ 0xC4AC)
            return h < on ? 1 : 0.18
        }
        @inline(__always) func halo(_ c: CGPoint, _ r: Double, _ ci: Int, _ a: Double) {
            if a > 0.02 && halos.count < haloCap { halos.append(Halo(c: c, r: r, color: ci, a: a)) }
        }
        /// A star with a white-hot core and its colour around it, blurred along its motion.
        @inline(__always) func star(_ p1: CGPoint, _ p0: CGPoint, _ r: Double, _ ci: Int, _ al: Double, _ core: Double) {
            let bi = bucket(ci, al)
            if bi >= 0 { Self.streak(&back[bi], p1, p0, r) }
            let wi = bucket(WHITE, al * core)
            if wi >= 0 { Self.streak(&back[wi], p1, p0, r * 0.5) }
        }

        /// The stars of one shell `sb` seconds after its break.
        func shellStars(_ s: Shell, _ sb: Double) {
            let SILVER = P + 2
            let kp = Self.params(s.kind)
            let k = s.drag, gr = s.gravity
            let V = s.reach * k
            let n = s.count
            let charcoal = s.kind == .willow || s.kind == .brocade || s.kind == .palm || (s.kind == .crossette && s.color >= P)

            /// A hanging trail behind a star: fading segments through where it was, each bit of it
            /// sinking since, with glitter shed along it.
            func trail(_ pos: (Double) -> CGPoint, _ age: Double, _ len: Double, _ al: Double, _ r: Double, _ ci: Int,
                       _ glitter: Double, _ key: Int) {
                let segs = low ? 4 : 7
                let droop = fs * 0.9
                var prev = pos(age)
                for j in 1...segs {
                    let back_ = len * Double(j) / Double(segs)
                    let te = age - back_
                    guard te > 0 else { break }
                    var q = pos(te)
                    q.y += 0.5 * droop * back_ * back_
                    let a = al * 0.55 * (1 - Double(j - 1) / Double(segs))
                    let bi = bucket(ci, a)
                    if bi >= 0 { Self.streak(&back[bi], prev, q, r * (1 - 0.5 * Double(j) / Double(segs))) }
                    prev = q
                }
                guard glitter > 0, !low else { return }
                let dt = glitter
                let m1 = Int(floor(age / dt)), m0 = max(1, Int(ceil((age - len) / dt)))
                guard m1 >= m0 else { return }
                for m in m0...m1 {
                    let te = Double(m) * dt
                    let e = age - te
                    var q = pos(te)
                    let (a, b, _) = hash3(key, m, 91, p.seed)
                    q.x += (a - 0.5) * fs * 0.25 * e
                    q.y += 0.5 * fs * 1.6 * e * e + (b - 0.5) * fs * 0.06
                    let x = e / len
                    let ga = al * pow(max(0, 1 - x), 1.3) * flicker(key, m, 28, 0.5)
                    let bi = bucket(x < 0.2 ? WHITE : GOLD, ga)
                    if bi >= 0 { Self.dot(&back[bi], q, max(0.5, (1.05 - 0.4 * x) * u)) }
                }
            }

            for i in 0..<n {
                let (a, b, c) = hash3(s.salt, i, 21, p.seed)
                var vx: Double, vy: Double
                switch s.kind {
                case .ring:
                    // A ring of stars seen at an angle: a tilted ellipse.
                    let th = Double(i) / Double(n) * 2 * .pi + s.spin + (a - 0.5) * 0.04
                    let sp = V * (0.97 + 0.06 * b)
                    let ex = cos(th) * sp, ey = sin(th) * sp * s.ring
                    vx = ex * cos(s.roll) - ey * sin(s.roll)
                    vy = ex * sin(s.roll) + ey * cos(s.roll)
                case .palm, .crossette:
                    let th = (Double(i) + (a - 0.5) * 0.35) / Double(n) * 2 * .pi + s.spin
                    let sp = V * (0.86 + 0.16 * b)
                    vx = cos(th) * sp; vy = sin(th) * sp
                default:
                    // Even directions on a sphere, seen from the side: a filled shell with a dense rim.
                    let z = 1 - 2 * (Double(i) + 0.5) / Double(n)
                    let rr = (1 - z * z).squareRoot()
                    let th = Double(i) * 2.399963 + s.spin + (a - 0.5) * 0.25
                    let sp = V * rr * (0.9 + 0.14 * b)
                    vx = cos(th) * sp; vy = sin(th) * sp
                }
                let life = s.life * (0.84 + 0.3 * c)
                @inline(__always) func pos(_ e: Double) -> CGPoint { Self.fly(s.at, vx, vy, g: gr, k: k, e) }

                switch s.kind {
                case .crossette:
                    // Comets that split into four at the end of their run.
                    let split = life
                    if sb < split {
                        let x = sb / split
                        let al = smoothstep(0, 0.02, sb)
                        let p1 = pos(sb), p0 = pos(max(0, sb - Self.shutter))
                        star(p1, p0, max(0.7, 1.9 * u), s.color, al, 0.6)
                        trail(pos, sb, kp.trail, al * 0.9, max(0.6, 1.4 * u), charcoal ? GOLD : s.color, low ? 0 : 0.03, s.salt &* 31 &+ i)
                        halo(p1, 7 * u, s.color, 0.3 * (1 - x * 0.5))
                    } else {
                        let e = sb - split
                        let ps = pos(split)
                        let ek = exp(-k * split), vt = gr / k
                        let pvx = vx * ek, pvy = (vy - vt) * ek + vt
                        let base = atan2(vy, vx) + .pi / 4
                        let cl = 0.85 * (0.85 + 0.3 * b)
                        if e < 0.06 {
                            let kk = 1 - e / 0.06
                            let gi = Int((kk * Double(levels)).rounded()) - 1
                            if gi >= 0 { Self.glint(&glints[min(gi, levels - 1)], ps, 5 * u * kk) }
                        }
                        guard e < cl else { continue }
                        let x = e / cl
                        for q in 0..<4 {
                            let th = base + Double(q) * .pi / 2
                            let sp = s.reach * 0.42 * 2.0
                            let cvx = pvx * 0.3 + cos(th) * sp, cvy = pvy * 0.3 + sin(th) * sp
                            @inline(__always) func cp(_ e2: Double) -> CGPoint { Self.fly(ps, cvx, cvy, g: gr, k: 2.0, e2) }
                            var al = x < 0.55 ? 1 : pow(max(0, (1 - x) / 0.45), 1.2)
                            if x > 0.6 { al *= flicker(s.salt &+ i, q, 26, 0.6) }
                            let p1 = cp(e), p0 = cp(max(0, e - Self.shutter))
                            star(p1, p0, max(0.6, (1.6 - 0.7 * x) * u), s.color, al, 0.5)
                            trail(cp, e, 0.22, al * 0.8, max(0.5, 1.1 * u), charcoal ? GOLD : s.color, 0, 0)
                            if x < 0.5 { halo(p1, 5.5 * u, s.color, 0.22 * (1 - x / 0.5)) }
                        }
                    }
                    continue
                case .crackle:
                    if sb >= life {
                        // Dragon eggs: the spent star pops into a cluster of white crackles.
                        let pe = pos(life)
                        let nc = low ? 2 : 5
                        for j in 0..<nc {
                            let (d, e, f) = hash3(s.salt &* 7 &+ i, j, 27, p.seed)
                            let at = life + 0.03 + 0.42 * d
                            let age = sb - at
                            guard age >= 0, age < 0.07 else { continue }
                            let kk = 1 - age / 0.07
                            let q = CGPoint(x: pe.x + (e - 0.5) * fs * 0.9, y: pe.y + (f - 0.5) * fs * 0.9 + age * fs)
                            let bi = bucket(WHITE, kk)
                            if bi >= 0 { Self.dot(&back[bi], q, max(0.8, 1.5 * u)) }
                            let gi = Int((kk * Double(levels)).rounded()) - 1
                            if gi >= 0 { Self.glint(&glints[min(gi, levels - 1)], q, (1.6 + 2 * e) * u * kk) }
                            halo(q, 6 * u, WHITE, 0.4 * kk)
                        }
                        continue
                    }
                default:
                    break
                }
                guard sb < life else { continue }
                let x = sb / life
                let p1 = pos(sb), p0 = pos(max(0, sb - Self.shutter))
                let hot = sb < 0.06 + 0.04 * a
                switch s.kind {
                case .willow, .brocade:
                    // Charcoal stars: a dim golden head that slows, droops and hangs, under a long
                    // trail of glitter.
                    let brocade = s.kind == .brocade
                    var al = smoothstep(0, 0.03, sb) * (x < 0.5 ? 1 : pow(max(0, (1 - x) / 0.5), 1.1))
                    if x > 0.55 { al *= flicker(s.salt, i, 20, 0.7) }
                    let ci = hot ? WHITE : (x > 0.7 ? EMBER : s.color)
                    star(p1, p0, max(0.6, ((brocade ? 1.7 : 1.45) - 0.6 * x) * u), ci, al * (brocade ? 1 : 0.85), brocade ? 0.45 : 0.25)
                    trail(pos, sb, kp.trail, al * (brocade ? 0.95 : 0.8), max(0.55, (brocade ? 1.15 : 1.0) * u),
                          x > 0.6 ? EMBER : s.color, low ? 0 : (brocade ? 0.06 : 0.085), s.salt &* 31 &+ i)
                    if x < 0.4 { halo(p1, (brocade ? 6.5 : 5) * u, s.color, (brocade ? 0.28 : 0.18) * (1 - x / 0.4)) }
                case .palm:
                    // Fronds: heavy comets that arc over and fall under thick trails.
                    var al = smoothstep(0, 0.02, sb) * (x < 0.6 ? 1 : pow(max(0, (1 - x) / 0.4), 1.2))
                    if x > 0.65 { al *= flicker(s.salt, i, 18, 0.7) }
                    let ci = hot ? WHITE : s.color
                    star(p1, p0, max(0.8, (2.6 - 0.9 * x) * u), ci, al, 0.55)
                    trail(pos, sb, kp.trail, al, max(0.8, 2.0 * u), s.color >= P ? GOLD : s.color, low ? 0 : 0.022, s.salt &* 31 &+ i)
                    halo(p1, 10 * u, s.color, 0.4 * (1 - x))
                case .strobe:
                    // Strobing stars: a slow, hanging cloud that blinks white.
                    let lit = smoothstep(0, 0.03, sb)
                    if sb < 0.3 {
                        star(p1, p0, max(0.6, 1.3 * u), hot ? WHITE : SILVER, lit * (1 - sb / 0.3) * 0.8, 0.3)
                    } else {
                        let rate = 8 + 7 * b
                        let ph = sb * rate + a
                        let on = ph - floor(ph) < 0.32
                        if on {
                            let al = x < 0.8 ? 1 : (1 - x) / 0.2
                            let bi = bucket(WHITE, al)
                            if bi >= 0 { Self.dot(&back[bi], p1, max(0.8, 1.7 * u)) }
                            halo(p1, 7 * u, WHITE, 0.35 * al)
                        }
                    }
                default:
                    // Peony, chrysanthemum, ring, crackle: colour stars that burn white-hot, then in
                    // colour, then flicker out.
                    var al = smoothstep(0, 0.025, sb) * (x < 0.55 ? 1 : pow(max(0, (1 - x) / 0.45), 1.25))
                    if x > 0.6 { al *= flicker(s.salt, i, 26, 0.62) }
                    let r = max(0.6, (2.1 - 0.9 * x) * u)
                    // Some stars go out as dim orange embers.
                    let ci = hot ? WHITE : (x > 0.72 && b < 0.4 ? EMBER : s.color)
                    star(p1, p0, r, ci, al, x < 0.5 ? 0.5 * (1 - x / 0.5) : 0)
                    if s.kind == .chrysanthemum {
                        trail(pos, sb, kp.trail, al, r * 0.7, s.color, low ? 0 : 0.05, s.salt &* 31 &+ i)
                    } else {
                        // The star's glow persisting behind it.
                        let ti = bucket(s.color, al * (hot ? 0.75 : 0.36) * (1 - x))
                        if ti >= 0 { Self.streak(&back[ti], p0, pos(max(0, sb - 0.16)), r * 0.6) }
                    }
                    if x < 0.7 && (i % 2 == 0 || n < 60) { halo(p1, r * 6.5, hot ? WHITE : s.color, (hot ? 0.6 : 0.42) * (1 - x / 0.7)) }
                }
            }

            // The pistil: an inner sphere in a second colour.
            if s.pistil > 0 {
                for i in 0..<s.pistil {
                    let (a, b, c) = hash3(s.salt, i, 23, p.seed)
                    let life = 0.7 + 0.35 * c
                    guard sb < life else { continue }
                    let th = Double(i) / Double(s.pistil) * 2 * .pi + s.spin + a * 0.3
                    let sp = V * 0.4 * (0.85 + 0.25 * b)
                    let vx = cos(th) * sp, vy = sin(th) * sp
                    let p1 = Self.fly(s.at, vx, vy, g: gr, k: k * 1.3, sb)
                    let p0 = Self.fly(s.at, vx, vy, g: gr, k: k * 1.3, max(0, sb - 0.06))
                    let x = sb / life
                    let al = (1 - x * x) * (x > 0.5 ? flicker(s.salt, i + 100, 30, 0.6) : 1)
                    star(p1, p0, max(0.5, 1.3 * u), s.pistilColor, al, 0.3)
                }
            }
        }

        // MARK: Shells
        if !rm {
            for li in active {
                let l = p.lines[li]
                let lift = Self.lift(l.pushes, t)
                for (wi, w) in l.words.enumerated() {
                    let s = w.shell
                    let tau = t - s.launch
                    let sb = t - s.burst
                    let o = CGPoint(x: w.origin.x, y: w.origin.y - lift)

                    // The comet and the glitter it sheds on the way up.
                    if tau >= 0 && tau < Self.climb { rockets.append((s, tau)) }
                    let trunk = s.kind == .palm
                    let shedLife = trunk ? 1.0 : 0.62
                    if tau >= 0 && tau < Self.climb + shedLife {
                        let dt = low ? 0.03 : (trunk ? 0.009 : 0.014)
                        let m0 = max(0, Int(floor((tau - shedLife) / dt))), m1 = Int(floor(min(tau, Self.climb) / dt))
                        if m1 >= m0 {
                            for m in m0...m1 {
                                let (a, b, c) = hash3(s.salt, m, 11, p.seed)
                                let (d, e, f) = hash3(s.salt, m, 12, p.seed)
                                let te = (Double(m) + a) * dt
                                let age = tau - te
                                // Most are tiny and short-lived; a few big ones fall a long way.
                                let bright = d > 0.78
                                let life = (trunk ? 0.4 + 0.5 * b : 0.16 + 0.3 * b) * (bright ? 1.9 : 1)
                                guard te <= Self.climb, age > 0, age < life else { continue }
                                let (vx, vy) = Self.rocketVelocity(s, te)
                                let spread = fs * (trunk ? 1.6 : 2.2) * (0.4 + 0.6 * e)
                                let ang = c * 2 * .pi
                                let svx = vx * 0.1 + cos(ang) * spread, svy = vy * 0.1 + sin(ang) * spread * 0.6
                                let start = Self.rocket(s, te)
                                let pt = Self.fly(start, svx, svy, g: fs * 3.2, k: 3.2, age)
                                let p0 = Self.fly(start, svx, svy, g: fs * 3.2, k: 3.2, max(0, age - 0.035))
                                let x = age / life
                                let al = pow(max(0, 1 - x), 1.3) * flicker(s.salt, m, 34, 0.6) * (bright ? 1 : 0.75)
                                let bi = bucket(x < 0.15 ? WHITE : (x < 0.6 ? GOLD : EMBER), al)
                                let r = ((trunk ? 1.5 : 1.0) + (bright ? 0.6 : 0) - 0.5 * x) * u * (0.7 + 0.3 * f)
                                if bi >= 0 { Self.streak(&back[bi], pt, p0, max(0.45, r)) }
                                // Its reflection, if it is low enough to show in the water.
                                let ry = 2 * hz - pt.y
                                if ry > hz + 1 && ry < g.H {
                                    let f = (ry - hz) / max(g.H - hz, 1)
                                    let ri = bucket(GOLD, al * 0.32 * (1 - f))
                                    if ri >= 0 { Self.dot(&water[ri], CGPoint(x: pt.x + sin(ry * 0.9 + t * 6) * 2 * u, y: ry), max(0.6, 1.1 * u)) }
                                }
                            }
                        }
                    }

                    if sb >= 0 && sb < s.span {
                        shellStars(s, sb)
                    }

                    // Sparks from the burst land on the letters and set them alight.
                    if sb >= 0 && sb < 0.6 && !w.points.isEmpty {
                        let cx = o.x + w.width / 2
                        let n = low ? 14 : 30
                        for i in 0..<n {
                            let (a, b, c) = hash3(w.salt, i, 71, p.seed)
                            let lk = Int(a * Double(w.points.count)) % w.points.count
                            guard !w.points[lk].isEmpty else { continue }
                            let m = w.points[lk][Int(b * Double(w.points[lk].count)) % w.points[lk].count]
                            let T = max(w.ignite(m.x) + (c - 0.3) * 0.035, 0.03)
                            guard sb < T + 0.28 else { continue }
                            let dx = m.x - w.width / 2, dy = m.y
                            @inline(__always) func at(_ s: Double) -> CGPoint {
                                let f = Ease.outCubic(s / T)
                                let bow = sin(f * .pi) * 0.16
                                return CGPoint(x: cx + dx * f - dy * bow, y: o.y + dy * f + dx * bow * 0.3)
                            }
                            let p1 = at(sb), p0 = at(max(0, sb - 0.03))
                            let al = sb < T ? 1 : 1 - (sb - T) / 0.28
                            let bi = bucket(sb < T * 0.7 ? WHITE : w.color, al)
                            if bi >= 0 { Self.streak(&over[bi], p1, p0, max(0.55, 1.25 * u)) }
                        }
                    }

                    // A gerb at the karaoke edge while the word is sung.
                    if t >= w.start - 0.01 && t < w.end + 0.45 {
                        let rate = 90.0
                        let now = Int(floor(t * rate))
                        let n = low ? 18 : 40
                        for k in 0..<n {
                            let idx = now - k
                            let te = Double(idx) / rate
                            guard te >= w.start, te <= w.end else { continue }
                            let (a, b, c) = hash3(idx, wi, li &* 7 &+ 3, p.seed)
                            let age = t - te
                            let life = 0.18 + 0.3 * b
                            guard age >= 0, age < life else { continue }
                            let ex = o.x + w.width * w.progress(te)
                            let ey = o.y + (c - 0.5) * fs * 0.5
                            let ang = a * 2 * .pi
                            let sp = fs * (2.6 + 5.5 * c * c)
                            let start = CGPoint(x: ex, y: ey)
                            let p1 = Self.fly(start, cos(ang) * sp, sin(ang) * sp - fs * 0.6, g: fs * 3, k: 4.2, age)
                            let p0 = Self.fly(start, cos(ang) * sp, sin(ang) * sp - fs * 0.6, g: fs * 3, k: 4.2, max(0, age - 0.028))
                            let x = age / life
                            let bi = bucket(x < 0.15 ? WHITE : GOLD, pow(max(0, 1 - x), 1.1))
                            if bi >= 0 { Self.streak(&over[bi], p1, p0, max(0.5, (1.2 - 0.45 * x) * u)) }
                        }
                        // Glitter twinkles over the part already sung.
                        if t < w.end + 0.1 {
                            let edge = w.width * w.progress(t)
                            for j in 0..<(low ? 3 : 6) {
                                let period = 0.13
                                let ph = Double(j) / 6
                                let n = floor(t / period + ph)
                                let f = t / period + ph - n
                                let (a, b, c) = hash3(Int(n), j, li &* 97 &+ wi, p.seed)
                                let lk = Int(a * Double(w.points.count)) % max(w.points.count, 1)
                                guard lk < w.points.count, !w.points[lk].isEmpty else { continue }
                                let m = w.points[lk][Int(c * Double(w.points[lk].count)) % w.points[lk].count]
                                guard m.x < edge else { continue }
                                let k = sin(f * .pi)
                                let gi = Int((k * Double(levels)).rounded()) - 1
                                if gi >= 0 { Self.glint(&glints[min(gi, levels - 1)], CGPoint(x: o.x + m.x, y: o.y + m.y), (2.5 + 4 * b) * u * k) }
                            }
                        }
                    }

                    // Lances flare here and there along the burning letters.
                    let burning = sb > Self.igniteSpan + 0.15 && t < (w.breakAt.min() ?? l.exit) - 0.05
                    if burning && !w.points.isEmpty {
                        for j in 0..<(low ? 2 : 4) {
                            let period = 0.19
                            let ph = Double(j) / 4 + w.phase
                            let n = floor(t / period + ph)
                            let f = t / period + ph - n
                            let (a, b, c) = hash3(Int(n), j, w.salt &+ 5000, p.seed)
                            let lk = Int(a * Double(w.points.count)) % w.points.count
                            guard !w.points[lk].isEmpty else { continue }
                            let m = w.points[lk][Int(c * Double(w.points[lk].count)) % w.points[lk].count]
                            let k = sin(f * .pi) * (0.5 + 0.5 * b)
                            let gi = Int((k * Double(levels)).rounded()) - 1
                            if gi >= 0 { Self.glint(&glints[min(gi, levels - 1)], CGPoint(x: o.x + m.x, y: o.y + m.y), (1.6 + 2.6 * b) * u * k) }
                        }
                    }

                    // Burning lances drip the odd spark.
                    let firstBreak = w.breakAt.min() ?? l.exit
                    if !low && sb > 0.3 && !w.points.isEmpty {
                        let dt = 0.3
                        let m1 = Int(floor((t - s.burst - 0.3) / dt))
                        for m in max(0, m1 - 4)...max(0, m1) {
                            let (a, b, c) = hash3(w.salt, m, 81, p.seed)
                            let born = s.burst + 0.3 + (Double(m) + a) * dt
                            let age = t - born
                            let life = 0.5 + 0.45 * b
                            guard born < firstBreak, age > 0, age < life else { continue }
                            let lk = Int(c * Double(w.points.count)) % w.points.count
                            guard !w.points[lk].isEmpty else { continue }
                            let m0 = w.points[lk][Int(b * 977) % w.points[lk].count]
                            let start = CGPoint(x: w.origin.x + m0.x, y: w.origin.y - Self.lift(l.pushes, born) + m0.y)
                            let vx = (a - 0.5) * fs * 0.5, vy = -fs * 0.15 * c
                            let p1 = Self.fly(start, vx, vy, g: fs * 2.6, k: 2.0, age)
                            let p0 = Self.fly(start, vx, vy, g: fs * 2.6, k: 2.0, max(0, age - 0.05))
                            let x = age / life
                            let al = pow(max(0, 1 - x), 1.2) * (x > 0.4 ? flicker(w.salt, m, 24, 0.6) : 1) * 0.9
                            let bi = bucket(x < 0.15 ? WHITE : (x < 0.55 ? GOLD : EMBER), al)
                            if bi >= 0 { Self.streak(&over[bi], p1, p0, max(0.5, (1.1 - 0.4 * x) * u)) }
                        }
                    }

                    // Burning out: each letter flares and drips a few embers that fall away.
                    if t >= firstBreak - 0.1 {
                        let nd = low ? 3 : 7
                        for (k, b) in w.breakAt.enumerated() {
                            guard t >= b - 0.1, t < b + 1.8 else { continue }
                            for j in 0..<nd {
                                let (a, bb, c) = hash3(w.salt, k &* 16 &+ j, 51, p.seed)
                                let (a2, b2, c2) = hash3(w.salt, k &* 16 &+ j, 52, p.seed)
                                let born = b - 0.06 + 0.42 * a * a
                                let age = t - born
                                let life = 0.6 + 0.75 * bb
                                guard age > 0, age < life else { continue }
                                let pts = k < w.points.count ? w.points[k] : []
                                let m0: CGPoint
                                if pts.isEmpty {
                                    let L = w.letters[k]
                                    m0 = CGPoint(x: L.x0 + (L.x1 - L.x0) * c, y: (c2 - 0.5) * fs * 0.5)
                                } else {
                                    m0 = pts[Int(c * Double(pts.count)) % pts.count]
                                }
                                let start = CGPoint(x: w.origin.x + m0.x, y: w.origin.y - Self.lift(l.pushes, born) + m0.y)
                                let vx = (a2 - 0.5) * fs * 1.7, vy = -fs * (0.05 + 0.6 * b2)
                                let p1 = Self.fly(start, vx, vy, g: fs * 2.3, k: 2.1, age)
                                let p0 = Self.fly(start, vx, vy, g: fs * 2.3, k: 2.1, max(0, age - 0.045))
                                let pt = Self.fly(start, vx, vy, g: fs * 2.3, k: 2.1, max(0, age - 0.2))
                                let x = age / life
                                var al = pow(max(0, 1 - x), 1.15) * smoothstep(0, 0.03, age)
                                if x > 0.3 { al *= flicker(w.salt &+ k, j, 22, 0.64) }
                                let r = max(0.55, (1.4 - 0.6 * x) * u)
                                let bi = bucket(x < 0.08 ? WHITE : (x < 0.5 ? GOLD : EMBER), al)
                                if bi >= 0 { Self.streak(&over[bi], p1, p0, r) }
                                let ti = bucket(GOLD, al * 0.4)
                                if ti >= 0 { Self.streak(&over[ti], p0, pt, r * 0.6) }
                                if a2 < 0.22 && age < 0.09 {
                                    let kk = 1 - age / 0.09
                                    let gi = Int((kk * Double(levels)).rounded()) - 1
                                    if gi >= 0 { Self.glint(&glints[min(gi, levels - 1)], p1, (3 + 4 * c2) * u * kk) }
                                }
                            }
                        }
                    }
                }
            }
        }

        // MARK: Rockets, stars and their glow, behind the city
        do {
            var l = ctx
            l.blendMode = .plusLighter
            let gold = colors[GOLD]
            for (s, tau) in rockets {
                let n = 9
                var pts: [CGPoint] = []
                for j in 0..<n { pts.append(Self.rocket(s, max(0, tau - Double(j) * 0.013))) }
                let head = pts[0], tail = pts[n - 1]
                var left: [CGPoint] = [], right: [CGPoint] = []
                for j in 0..<n {
                    let a = pts[max(0, j - 1)], b = pts[min(n - 1, j + 1)]
                    let dx = a.x - b.x, dy = a.y - b.y
                    let len = max((dx * dx + dy * dy).squareRoot(), 0.001)
                    let wdt = (1.7 - 1.45 * Double(j) / Double(n - 1)) * u * (s.kind == .palm ? 1.4 : 1)
                    left.append(CGPoint(x: pts[j].x - dy / len * wdt, y: pts[j].y + dx / len * wdt))
                    right.append(CGPoint(x: pts[j].x + dy / len * wdt, y: pts[j].y - dx / len * wdt))
                }
                var trail = Path()
                trail.move(to: left[0])
                for q in left.dropFirst() { trail.addLine(to: q) }
                for q in right.reversed() { trail.addLine(to: q) }
                trail.closeSubpath()
                let fade = smoothstep(0, 0.06, tau) * (0.82 + 0.18 * flicker(s.salt, 7, 40, 0.5))
                l.fill(trail, with: .linearGradient(Gradient(colors: [gold.mix(white, 0.6).alpha(0.95 * fade).color, gold.alpha(0).color]),
                                                    startPoint: head, endPoint: tail))
                let R = 2.4 * u
                l.fill(Path(ellipseIn: CGRect(x: head.x - R, y: head.y - R, width: R * 2, height: R * 2)), with: .color(white.alpha(0.95 * fade).color))
                halos.append(Halo(c: head, r: 13 * u, color: GOLD, a: 0.55 * fade))
            }
            for c in 0..<colors.count {
                for lv in 0..<levels where !back[c * levels + lv].isEmpty {
                    l.fill(back[c * levels + lv], with: .color(colors[c].alpha(Double(lv + 1) / Double(levels)).color))
                }
            }
            if !halos.isEmpty && !p.halos.isEmpty {
                var resolved: [Int: GraphicsContext.ResolvedImage] = [:]
                for h in halos {
                    let img: GraphicsContext.ResolvedImage
                    if let r = resolved[h.color] { img = r } else {
                        img = l.resolve(Image(decorative: p.halos[min(h.color, p.halos.count - 1)], scale: 1))
                        resolved[h.color] = img
                    }
                    var c = l
                    c.opacity = min(1, h.a)
                    c.draw(img, in: CGRect(x: h.c.x - h.r, y: h.c.y - h.r, width: h.r * 2, height: h.r * 2))
                }
            }
        }

        // MARK: The city and the water
        if let front = p.front { ctx.draw(Image(decorative: front, scale: 1), in: p.frontRect) }
        if !lights.isEmpty {
            let skyH = hz - g.top
            // Walls and roofs catch the light of each burst, falling off with distance.
            if let facade = p.facade {
                var l = ctx
                l.blendMode = .plusLighter
                l.clip(to: Path(CGRect(x: 0, y: p.frontRect.minY, width: g.W, height: hz + 2 - p.frontRect.minY)))
                l.drawLayer { b in
                    b.blendMode = .plusLighter
                    for gl in lights {
                        let height = max(0, hz - gl.c.y)
                        let k = (0.55 * gl.glow + 1.5 * gl.flash) / (1 + pow(height / (skyH * 0.75), 2))
                        guard k > 0.01 else { continue }
                        let R = g.W * 0.32 + gl.reach * 1.5
                        let c = CGPoint(x: gl.c.x, y: hz - (hz - g.cityTop) * 0.4)
                        b.fill(Path(ellipseIn: CGRect(x: c.x - R, y: c.y - R, width: R * 2, height: R * 2)),
                               with: .radialGradient(Gradient(stops: [
                                   .init(color: gl.color.alpha(min(1, 0.55 * k)).color, location: 0),
                                   .init(color: gl.color.alpha(min(1, 0.26 * k)).color, location: 0.25),
                                   .init(color: gl.color.alpha(min(1, 0.08 * k)).color, location: 0.6),
                                   .init(color: gl.color.alpha(0).color, location: 1),
                               ]), center: c, startRadius: 0, endRadius: R))
                    }
                    b.blendMode = .destinationIn
                    b.draw(Image(decorative: facade, scale: 1), in: p.frontRect)
                }
            }
            // The glitter path: a column of broken reflections on the water under each burst.
            let depth = max(g.H - hz, 1)
            for gl in lights where !rm {
                let k = 0.5 * gl.glow + 1.4 * gl.flash
                guard k > 0.02 else { continue }
                let n = low ? 22 : 72
                let wide = 0.5 + gl.reach / (fs * 3)
                for j in 0..<n {
                    let (a, b, c) = hash3(gl.key, j, 41, p.seed)
                    let f = pow(a, 1.35)
                    let y = hz + 1.5 * u + f * depth
                    let spread = fs * (0.18 + 1.2 * f) * wide
                    let side = (b + c - 1)
                    let x = gl.c.x + side * 2 * spread + sin(t * (1.3 + 2 * c) + Double(j)) * 2.5 * u * (1 + 2 * f)
                    let len = fs * (0.1 + 0.42 * c) * (0.45 + f) * wide
                    let tw = 0.5 + 0.5 * sin(t * (5 + 7 * b) + Double(j) * 1.7)
                    let al = k * 1.15 * pow(max(0, 1 - f), 0.5) * tw * (1 - abs(side) * 1.1)
                    let ci = gl.flash > 0.3 ? WHITE : gl.ci
                    let bi = bucket(ci, al)
                    if bi >= 0 { water[bi].addRect(CGRect(x: x - len / 2, y: y, width: len, height: max(0.7, (0.7 + 1.1 * f) * u))) }
                }
            }
            // The water's sheen under the burst.
            var l = ctx
            l.blendMode = .plusLighter
            l.clip(to: Path(CGRect(x: 0, y: hz, width: g.W, height: depth)))
            for gl in lights {
                let a = (0.16 * gl.glow + 0.4 * gl.flash) / (1 + pow(max(0, hz - gl.c.y) / (skyH * 0.9), 2))
                guard a > 0.004 else { continue }
                var e = l
                e.translateBy(x: gl.c.x, y: hz)
                e.scaleBy(x: gl.reach * 0.9 + fs * 1.5, y: depth * 1.3)
                e.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                       with: .radialGradient(Gradient(colors: [gl.color.alpha(a).color, gl.color.alpha(a * 0.25).color, .clear]),
                                             center: .zero, startRadius: 0, endRadius: 1))
            }
            for c in 0..<colors.count {
                for lv in 0..<levels where !water[c * levels + lv].isEmpty {
                    l.fill(water[c * levels + lv], with: .color(colors[c].mix(white, 0.25).alpha(Double(lv + 1) / Double(levels)).color))
                }
            }
        }

        // MARK: Words
        struct Fill { let path: Path; let shading: GraphicsContext.Shading; let glow: RGBA; let glowAlpha: Double }
        var fills: [Fill] = []
        var airs: [(CGPoint, Double, RGBA, Double)] = []
        var region = CGRect.null
        for li in active {
            let l = p.lines[li]
            let lift = rm ? 0 : Self.lift(l.pushes, t)
            var any = false
            for (wi, w) in l.words.enumerated() {
                let sb = t - w.shell.burst
                let S = colors[w.color]
                // Burning in the shell's colour like a lance, white-hot where it's sung, then a
                // bright burn after.
                let body = S.mix(white, 0.42).mix(p.ink, 0.12)
                let hot = S.mix(white, 0.86)
                let sungMix = smoothstep(w.end, w.end + 0.9, t)
                let sung = hot.mix(S.mix(white, 0.58), sungMix)
                let o = CGPoint(x: w.origin.x, y: w.origin.y - lift)
                let x0 = o.x, x1 = o.x + w.width
                let firstBreak = w.breakAt.min() ?? l.exit
                let lance = 0.9 + 0.1 * valueNoise(t * 9 + w.phase * 3, seed: p.seed &+ UInt64(li &* 31 &+ wi))

                if rm {
                    let appear = smoothstep(w.start - 0.5, w.start - 0.15, t) * (1 - smoothstep(l.exit, l.exit + 0.4, t))
                    guard appear > 0.004 else { continue }
                    any = true
                    let path = w.glyphs.offsetBy(dx: o.x, dy: o.y)
                    let base = t < w.end ? body : sung
                    let shading: GraphicsContext.Shading
                    if t >= w.start && t < w.end {
                        shading = Self.wipe(x0: x0, x1: x1, edge: w.progress(t), lit: hot, unlit: base, alpha: appear, fs: fs)
                    } else {
                        shading = .color(base.alpha(appear).color)
                    }
                    let glowA = (t >= w.start && t < w.end + 0.3 ? 0.85 : 0.55) * appear
                    fills.append(Fill(path: path, shading: shading, glow: S, glowAlpha: glowA))
                    airs.append((CGPoint(x: o.x + w.width / 2, y: o.y), w.width, S, 0.10 * appear))
                    continue
                }

                guard sb >= 0.0 else { continue }
                any = true
                if t < firstBreak - 0.22 {
                    // Ignition from the burst centre outward, then the karaoke wipe: all a function of x,
                    // so one gradient per word carries it.
                    let igniting = sb < Self.igniteSpan + 0.6
                    let singing = t >= w.start && t < w.end
                    let path = w.glyphs.offsetBy(dx: o.x, dy: o.y)
                    var heatSum = 0.0, onSum = 0.0
                    let shading: GraphicsContext.Shading
                    if igniting || singing {
                        let edgeX = w.width * w.progress(t)
                        let feather = max(4, fs * 0.16)
                        var xs: [Double] = []
                        let n = igniting ? 12 : 2
                        for i in 0...n { xs.append(w.width * Double(i) / Double(n)) }
                        if singing {
                            for e in [edgeX - feather, edgeX, edgeX + feather] where e > 0 && e < w.width { xs.append(e) }
                            xs.sort()
                        }
                        var stops: [Gradient.Stop] = []
                        for x in xs {
                            let ig = w.ignite(x)
                            let on = smoothstep(ig - 0.03, ig + 0.05, sb)
                            let heat = on * exp(-max(0, sb - ig) / 0.17)
                            heatSum += heat; onSum += on
                            var c = (t < w.end ? body : sung).mix(white, 0.9 * heat)
                            if singing { c = c.mix(hot, 1 - smoothstep(edgeX - feather, edgeX + feather, x)) }
                            stops.append(.init(color: c.alpha(on).color, location: x / max(w.width, 1)))
                        }
                        heatSum /= Double(xs.count); onSum /= Double(xs.count)
                        shading = .linearGradient(Gradient(stops: stops), startPoint: CGPoint(x: x0, y: 0), endPoint: CGPoint(x: x1, y: 0))
                    } else {
                        onSum = 1
                        shading = .color((t < w.start ? body : sung).color)
                    }
                    var glowA = 0.5 * lance
                    if t >= w.start { glowA = (0.55 + 0.45 * (1 - sungMix)) * lance }
                    glowA = min(1, glowA + 0.7 * heatSum) * onSum
                    fills.append(Fill(path: path, shading: shading, glow: S, glowAlpha: glowA))
                    airs.append((CGPoint(x: o.x + w.width / 2, y: o.y), w.width, S, (0.08 + 0.1 * heatSum + (t >= w.start ? 0.05 * (1 - sungMix) : 0)) * onSum * lance))
                } else {
                    // Burning out: letter by letter, an orange flare, then down through ember red to dark.
                    let ember = colors[EMBER]
                    let deep = RGBA(0.62, 0.10, 0.03)
                    var glowSum = 0.0
                    for (k, letter) in w.letters.enumerated() {
                        let b = w.breakAt[k]
                        let d = smoothstep(b, b + Self.burnOut, t)
                        guard d < 0.999 else { continue }
                        let pre = smoothstep(b - 0.22, b, t)
                        let flare = t >= b ? exp(-(t - b) / 0.07) : 0
                        var a = pow(1 - d, 1.8)
                        if pre > 0 && t < b { a *= 1 - 0.3 * pre * (1 - flicker(w.salt, k, 30, 0.55)) / 0.82 }
                        var base = t < w.end ? (letter.mid < w.width * w.progress(t) ? hot : body) : sung
                        if t < w.start { base = body }
                        var c = base.mix(ember.mix(white, 0.35), 0.55 * pre).mix(white, 0.6 * flare)
                        c = c.mix(ember, smoothstep(0, 0.4, d)).mix(deep, smoothstep(0.3, 0.9, d))
                        let ga = (0.5 * lance + 0.8 * flare) * (1 - d)
                        glowSum += ga
                        fills.append(Fill(path: letter.path.offsetBy(dx: o.x, dy: o.y), shading: .color(c.alpha(a).color),
                                          glow: t >= b ? ember : S, glowAlpha: ga))
                    }
                    airs.append((CGPoint(x: o.x + w.width / 2, y: o.y), w.width, ember, 0.08 * glowSum / Double(max(w.letters.count, 1))))
                }
            }
            if any { region = region.union(l.rect.offsetBy(dx: 0, dy: -lift)) }
        }

        // The air around each burning word glows in its colour.
        if !airs.isEmpty {
            var l = ctx
            l.blendMode = .plusLighter
            for (c, wdt, col, a) in airs where a > 0.004 {
                var e = l
                e.translateBy(x: c.x, y: c.y)
                e.scaleBy(x: wdt / 2 + fs * 1.1, y: fs * 1.25)
                e.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                       with: .radialGradient(Gradient(colors: [col.alpha(a).color, col.alpha(a * 0.35).color, .clear]),
                                             center: .zero, startRadius: 0, endRadius: 1))
            }
        }
        // Glow: one blurred layer over the lyric block. The words glow like burning lances.
        if !fills.isEmpty {
            if !region.isNull {
                var bloom = ctx
                bloom.clip(to: Path(region.intersection(CGRect(x: 0, y: 0, width: g.W, height: hz))))
                bloom.blendMode = .plusLighter
                bloom.drawLayer { b in
                    b.addFilter(.blur(radius: fs * (low ? 0.12 : 0.17)))
                    for f in fills where f.glowAlpha > 0.01 {
                        b.fill(f.path, with: .color(f.glow.alpha(min(1, f.glowAlpha)).color))
                    }
                }
            }
            for f in fills { ctx.fill(f.path, with: f.shading) }
        }

        // MARK: Sparks over the words
        do {
            var l = ctx
            l.blendMode = .plusLighter
            for c in 0..<colors.count {
                for lv in 0..<levels where !over[c * levels + lv].isEmpty {
                    l.fill(over[c * levels + lv], with: .color(colors[c].mix(white, 0.3).alpha(Double(lv + 1) / Double(levels)).color))
                }
            }
            for lv in 0..<levels where !glints[lv].isEmpty {
                l.fill(glints[lv], with: .color(white.alpha(Double(lv + 1) / Double(levels)).color))
            }
        }
    }

    // MARK: - Smoke

    @MainActor
    private static func drawSmoke(_ ctx: inout GraphicsContext, _ p: Prepared, t: Double, lights: [Light], wordLights: [Light], low: Bool) {
        let g = p.geo
        // Puffs born before t - maxPuffLife are long gone.
        var lo = 0, hi = p.puffs.count
        let from = t - p.maxPuffLife
        while lo < hi { let m = (lo + hi) / 2; if p.puffs[m].born < from { lo = m + 1 } else { hi = m } }
        guard lo < p.puffs.count else { return }
        let sprites = p.smoke.map { ctx.resolve(Image(decorative: $0, scale: 1)) }
        let amb = p.ambient
        let (wx, wy) = p.wind
        for i in lo..<p.puffs.count {
            let pf = p.puffs[i]
            if pf.born > t { break }
            let age = t - pf.born
            guard age < pf.life else { continue }
            let damp = (1 - exp(-1.4 * age)) / 1.4
            let x = pf.x + pf.vx * damp + wx * age
            let y = pf.y + pf.vy * damp + (wy - pf.rise) * age
            let spread = 1 + pf.grow * age.squareRoot()
            let size = pf.size * spread
            var a = pf.density * smoothstep(0, 0.45, age) * pow(max(0, 1 - age / pf.life), 1.3) / (0.6 + 0.4 * spread)
            guard a > 0.006, x + size > 0, x - size < g.W, y + size > 0, y - size < g.horizon + size * 0.3 else { continue }
            // Lit by the city from below, by every burst near it and by the words burning under it.
            let low01 = clamp01((y - g.top) / max(g.horizon - g.top, 1))
            let ak = 0.12 + 0.5 * low01 * low01
            var L = (amb.r * ak, amb.g * ak, amb.b * ak)
            for gl in lights {
                let dx = x - gl.c.x, dy = y - gl.c.y
                let R = gl.reach * 1.15 + size * 0.35
                let f = 1 / (1 + (dx * dx + dy * dy) / (R * R))
                let k = (0.75 * gl.glow + 2.4 * gl.flash) * f * f
                L.0 += gl.color.r * k; L.1 += gl.color.g * k; L.2 += gl.color.b * k
            }
            for wl in wordLights {
                let dx = (x - wl.c.x) / (wl.reach + size * 0.3), dy = (y - wl.c.y) / (g.fs * 1.6 + size * 0.3)
                let k = 0.5 * wl.glow / (1 + dx * dx + dy * dy)
                L.0 += wl.color.r * k; L.1 += wl.color.g * k; L.2 += wl.color.b * k
            }
            let col = RGBA(1 - exp(-L.0), 1 - exp(-L.1), 1 - exp(-L.2))
            // Unlit smoke barely shows against the night: the light makes it.
            a = min(1, a * (0.5 + 1.1 * max(col.r, col.g, col.b)))
            var c = ctx
            c.opacity = a
            c.addFilter(.colorMultiply(Color(.sRGB, red: col.r, green: col.g, blue: col.b, opacity: 1)))
            c.translateBy(x: x, y: y)
            c.rotate(by: .radians(pf.rot + pf.turn * age))
            c.draw(sprites[pf.sprite % sprites.count], in: CGRect(x: -size / 2, y: -size / 2, width: size, height: size))
        }
    }

    /// A word lit up to `edge` (0...1) with a soft karaoke edge.
    static func wipe(x0: Double, x1: Double, edge: Double, lit: RGBA, unlit: RGBA, alpha: Double, fs: Double) -> GraphicsContext.Shading {
        let w = max(x1 - x0, 1)
        let f = max(4, fs * 0.16) / w
        let e = edge * (1 + 2 * f) - f
        return .linearGradient(Gradient(stops: [
            .init(color: lit.alpha(alpha).color, location: 0),
            .init(color: lit.alpha(alpha).color, location: max(0, min(1, e - f))),
            .init(color: unlit.alpha(alpha).color, location: max(0, min(1, e + f))),
            .init(color: unlit.alpha(alpha).color, location: 1),
        ]), startPoint: CGPoint(x: x0, y: 0), endPoint: CGPoint(x: x1, y: 0))
    }

    // MARK: - Sprites

    /// A soft glow (a bright core in a wide falloff), tinted.
    static func haloSprite(_ c: RGBA) -> CGImage? {
        let S = 48.0
        return bitmap(CGRect(x: 0, y: 0, width: S, height: S), scale: 1, opaque: false) { cg in
            ellipse(cg, center: CGPoint(x: S / 2, y: S / 2), rx: S / 2, ry: S / 2,
                    [c.alpha(1), c.alpha(0.42), c.alpha(0.16), c.alpha(0.05), c.alpha(0)], [0, 0.1, 0.28, 0.58, 1])
        }.0
    }

    /// A puff of smoke: overlapping soft billows with wisps at the rim and thin spots inside.
    static func smokeSprite(_ variant: Int) -> CGImage? {
        let S = 128.0
        return bitmap(CGRect(x: 0, y: 0, width: S, height: S), scale: 1, opaque: false) { cg in
            var rng = SeededRandom(0x5E0C_E000, UInt64(variant + 1))
            let white = RGBA(1, 1, 1)
            for i in 0..<46 {
                let ang = rng.unit() * 2 * .pi
                let rim = i >= 30
                let rad = (rim ? rng.range(0.24, 0.4) : pow(rng.unit(), 0.8) * 0.26) * S
                let x = S / 2 + cos(ang) * rad, y = S / 2 + sin(ang) * rad * 0.82
                let r = S * (rim ? rng.range(0.05, 0.1) : rng.range(0.1, 0.2)) * (1 - rad / (0.75 * S))
                let a = rim ? rng.range(0.07, 0.14) : rng.range(0.1, 0.2)
                ellipse(cg, center: CGPoint(x: x, y: y), rx: r, ry: r, [white.alpha(a), white.alpha(a * 0.55), white.alpha(0)], [0, 0.5, 1])
            }
            cg.setBlendMode(.destinationOut)
            for _ in 0..<9 {
                let ang = rng.unit() * 2 * .pi, rad = rng.range(0.05, 0.3) * S
                let r = S * rng.range(0.05, 0.11)
                let a = rng.range(0.12, 0.3)
                ellipse(cg, center: CGPoint(x: S / 2 + cos(ang) * rad, y: S / 2 + sin(ang) * rad), rx: r, ry: r,
                        [white.alpha(a), white.alpha(0)], [0, 1])
            }
            cg.setBlendMode(.normal)
        }.0
    }

    // MARK: - Backdrop

    struct SkyTint {
        let zenith, mid, low, horizon, cityGlow, haze: RGBA
        let hill, far, near, rim: RGBA
        let waterTop, water, waterDeep: RGBA

        init(_ env: StyleEnvironment) {
            let shadow = env.albumBackground.map { RGBA($0.shadow.r, $0.shadow.g, $0.shadow.b) }
            let surface = env.albumBackground.map { RGBA($0.surface.r, $0.surface.g, $0.surface.b) }
            func tint(_ c: RGBA, _ a: Double) -> RGBA {
                guard let shadow else { return c }
                return c.mix(shadow.mix(RGBA(0, 0, 0), 0.5), a)
            }
            zenith = tint(RGBA(0.006, 0.010, 0.034), 0.35)
            mid = tint(RGBA(0.016, 0.024, 0.070), 0.35)
            low = tint(RGBA(0.050, 0.048, 0.110), 0.3)
            // Light pollution: the warm glow of a city at night.
            let warm = RGBA(0.25, 0.135, 0.13)
            horizon = surface.map { warm.mix($0.saturated(0.4, value: 0.32), 0.36) } ?? warm
            cityGlow = horizon.mix(RGBA(0.62, 0.38, 0.28), 0.3)
            haze = horizon.mix(RGBA(0.5, 0.45, 0.5), 0.25)
            hill = low.mix(horizon, 0.35).mix(RGBA(0, 0, 0), 0.5)
            far = horizon.mix(low, 0.45).mix(RGBA(0, 0, 0), 0.62)
            near = RGBA(0.016, 0.015, 0.026).mix(horizon, 0.04)
            rim = horizon.mix(RGBA(1, 0.8, 0.7), 0.3)
            waterTop = horizon.mix(RGBA(0, 0, 0), 0.2)
            water = mid.mix(RGBA(0, 0, 0), 0.3)
            waterDeep = zenith.mix(RGBA(0, 0, 0), 0.35)
        }
    }

    private static func cgc(_ c: RGBA) -> CGColor { CGColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: c.a) }

    private static func gradient(_ colors: [RGBA], _ locs: [CGFloat]) -> CGGradient? {
        CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors.map { cgc($0) } as CFArray, locations: locs)
    }

    /// Rasterizes `draw` over `rect` (points, y down) at `scale` pixels per point.
    private static func bitmap(_ rect: CGRect, scale s: Double, opaque: Bool, _ draw: (CGContext) -> Void) -> (CGImage?, CGRect) {
        guard rect.width > 0.5, rect.height > 0.5, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return (nil, rect) }
        let pw = max(1, Int((rect.width * s).rounded(.up))), ph = max(1, Int((rect.height * s).rounded(.up)))
        let info = opaque ? CGImageAlphaInfo.noneSkipLast.rawValue : CGImageAlphaInfo.premultipliedLast.rawValue
        guard let cg = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                 bitmapInfo: info) else { return (nil, rect) }
        cg.translateBy(x: 0, y: CGFloat(ph))
        cg.scaleBy(x: CGFloat(s), y: -CGFloat(s))
        cg.translateBy(x: -rect.minX, y: -rect.minY)
        draw(cg)
        return (cg.makeImage(), CGRect(x: rect.minX, y: rect.minY, width: Double(pw) / s, height: Double(ph) / s))
    }

    private static func ellipse(_ cg: CGContext, center: CGPoint, rx: Double, ry: Double, _ colors: [RGBA], _ locs: [CGFloat]) {
        guard rx > 0, ry > 0, let grad = gradient(colors, locs) else { return }
        cg.saveGState()
        cg.translateBy(x: center.x, y: center.y)
        cg.scaleBy(x: rx, y: ry)
        cg.drawRadialGradient(grad, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
        cg.restoreGState()
    }

    private static func paintSky(_ cg: CGContext, _ g: Geometry, _ tint: SkyTint) {
        let skyH = g.horizon - g.top
        let cityMax = g.horizon - g.cityTop
        if let grad = gradient([tint.zenith, tint.mid, tint.low, tint.horizon], [0, 0.45, 0.8, 1]) {
            cg.drawLinearGradient(grad, start: CGPoint(x: 0, y: g.top - skyH * 0.1), end: CGPoint(x: 0, y: g.horizon),
                                  options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        // The dome of city light, brightest over the dense parts of the skyline.
        ellipse(cg, center: CGPoint(x: g.W * 0.5, y: g.horizon), rx: g.W * 0.9, ry: skyH * 0.6,
                [tint.cityGlow.alpha(0.5), tint.cityGlow.alpha(0.2), tint.cityGlow.alpha(0.06), tint.cityGlow.alpha(0)], [0, 0.3, 0.62, 1])
        for cx in [0.27, 0.71] {
            ellipse(cg, center: CGPoint(x: g.W * cx, y: g.horizon), rx: g.W * 0.24, ry: skyH * 0.32,
                    [tint.cityGlow.alpha(0.22), tint.cityGlow.alpha(0.07), tint.cityGlow.alpha(0)], [0, 0.45, 1])
        }
        var rng = SeededRandom(0x5CA7_7E25)
        // Stars, thinning toward the glow of the city (most of them faint).
        let su = max(0.35, min(g.W / 1512, g.H / 720))
        let count = Int(min(max(g.W * skyH / 3000, 70), 520))
        for _ in 0..<count {
            let y = g.top + (skyH - cityMax * 0.6) * pow(rng.unit(), 1.2)
            let x = rng.unit() * g.W
            let m = rng.unit()
            let mag = m * m * m
            let fade = 1 - smoothstep(g.top + skyH * 0.4, g.horizon - cityMax * 0.8, y)
            let a = (0.14 + 0.8 * mag) * (0.15 + 0.85 * fade)
            let r = max(0.4, (0.32 + 0.95 * mag) * su)
            let hue = rng.unit()
            let col = hue < 0.22 ? RGBA(0.76, 0.84, 1.0) : (hue > 0.86 ? RGBA(1.0, 0.86, 0.72) : RGBA(0.96, 0.96, 1.0))
            if mag > 0.55 {
                ellipse(cg, center: CGPoint(x: x, y: y), rx: r * 5, ry: r * 5, [col.alpha(a * 0.3), col.alpha(0)], [0, 1])
            }
            cg.setFillColor(cgc(col.alpha(a)))
            cg.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
        }
        // Thin banks of cloud low over the city, lit from below by its light.
        for _ in 0..<7 {
            let cx = rng.range(-0.05, 1.05) * g.W, cy = g.horizon - cityMax * rng.range(1.0, 3.2)
            let len = g.W * rng.range(0.12, 0.3), thick = cityMax * rng.range(0.10, 0.22)
            let a = rng.range(0.10, 0.2)
            for j in 0..<6 {
                let f = Double(j) / 5 - 0.5
                let ex = cx + f * len * 1.4 + rng.range(-0.1, 0.1) * len
                let ey = cy + rng.range(-0.4, 0.4) * thick
                ellipse(cg, center: CGPoint(x: ex, y: ey), rx: len * rng.range(0.22, 0.4), ry: thick * rng.range(0.6, 1.1),
                        [tint.cityGlow.mix(RGBA(0.75, 0.7, 0.75), 0.15).alpha(a), tint.cityGlow.alpha(a * 0.4), tint.cityGlow.alpha(0)], [0, 0.5, 1])
            }
        }
        // Haze: the air thickens toward the horizon.
        if let grad = gradient([tint.haze.alpha(0), tint.haze.alpha(0.22), tint.haze.alpha(0.5)], [0, 0.6, 1]) {
            cg.drawLinearGradient(grad, start: CGPoint(x: 0, y: g.horizon - cityMax * 2.6), end: CGPoint(x: 0, y: g.horizon), options: [])
        }
    }

    /// The far shore, the skyline and the harbour. With `facade`, only the walls and roofs that
    /// catch the bursts' light, as a mask (brighter high up, dimmer in the haze).
    private static func paintCity(_ cg: CGContext, _ g: Geometry, _ tint: SkyTint, facade: Bool) {
        let W = g.W, H = g.H, hz = g.horizon
        let cityMax = hz - g.cityTop
        let su = max(0.3, min(W / 1512, H / 720))
        var rng = SeededRandom(0xC17E_5CA9)
        func fill(_ c: RGBA, _ mask: Double) { cg.setFillColor(cgc(facade ? RGBA(1, 1, 1, mask) : c)) }

        // Far hills.
        let a1 = rng.range(0, 6.28), a2 = rng.range(0, 6.28), a3 = rng.range(0, 6.28)
        let hill = CGMutablePath()
        hill.move(to: CGPoint(x: -2, y: hz + 2))
        var x = -2.0
        while x <= W + 6 {
            let n = x / W
            let h = cityMax * (0.40 + 0.16 * sin(n * 6.1 + a1) + 0.09 * sin(n * 14.3 + a2) + 0.04 * sin(n * 33 + a3))
            hill.addLine(to: CGPoint(x: x, y: hz - h))
            x += 4 * su
        }
        hill.addLine(to: CGPoint(x: W + 6, y: hz + 2))
        hill.closeSubpath()
        cg.saveGState()
        cg.addPath(hill)
        cg.clip()
        if facade {
            cg.setFillColor(cgc(RGBA(1, 1, 1, 0.22)))
            cg.fill(CGRect(x: 0, y: hz - cityMax, width: W, height: cityMax + 2))
        } else if let grad = gradient([tint.hill.mix(tint.haze, 0.3), tint.hill.mix(tint.haze, 0.12)], [0, 1]) {
            cg.drawLinearGradient(grad, start: CGPoint(x: 0, y: hz - cityMax * 0.6), end: CGPoint(x: 0, y: hz), options: [])
        }
        cg.restoreGState()

        func profile(_ n: Double) -> Double {
            let a = exp(-pow((n - 0.27) / 0.13, 2)), b = 0.9 * exp(-pow((n - 0.71) / 0.11, 2))
            return 0.42 + 0.58 * max(a, b)
        }
        struct Lit { let x, y, w, h: Double; let c: RGBA }
        var lit: [Lit] = []
        let warm = RGBA(1.0, 0.80, 0.52), cool = RGBA(0.74, 0.86, 1.0)

        // Distant blocks, pale in the haze.
        x = -rng.range(0, 20) * su
        while x < W {
            let w = rng.range(7, 19) * su
            let h = cityMax * rng.range(0.24, 0.5) * (0.75 + 0.45 * profile(x / W))
            fill(tint.far, 0.42)
            cg.fill(CGRect(x: x, y: hz - h, width: w, height: h + 2))
            var wy = hz - h + 3 * su
            while wy < hz - 3 * su {
                var wx = x + 1.5 * su
                while wx < x + w - 2 * su {
                    if rng.unit() < 0.07 {
                        let c = (rng.unit() < 0.7 ? warm : cool).alpha(rng.range(0.14, 0.32))
                        if !facade {
                            cg.setFillColor(cgc(c))
                            cg.fill(CGRect(x: wx, y: wy, width: 1.3 * su, height: 1.6 * su))
                        }
                    }
                    wx += 3 * su
                }
                wy += 3.8 * su
            }
            x += w + (rng.unit() < 0.25 ? rng.range(1, 5) * su : 0)
        }
        // A veil of haze in front of them.
        if !facade, let grad = gradient([tint.haze.alpha(0), tint.haze.alpha(0.28)], [0, 1]) {
            cg.drawLinearGradient(grad, start: CGPoint(x: 0, y: hz - cityMax * 0.7), end: CGPoint(x: 0, y: hz), options: [])
        }

        // Near skyline.
        var beacons: [CGPoint] = []
        var blocks: [(Double, Double, Double)] = []
        x = -rng.range(0, 30) * su
        while x < W {
            let w = rng.range(16, 50) * su
            let prof = profile((x + w / 2) / W)
            let h = cityMax * (0.2 + 0.72 * prof * rng.range(0.45, 1.0))
            let topY = hz - h
            let shade = rng.range(-0.004, 0.006)
            let body = RGBA(tint.near.r + shade, tint.near.g + shade, tint.near.b + shade * 1.4)
            fill(body, 0.78 + shade * 30)
            cg.fill(CGRect(x: x, y: topY, width: w, height: h + 2))
            blocks.append((x, w, h))
            // Roof.
            let kind = rng.unit()
            var peak = topY
            var mast = x + w * rng.range(0.3, 0.7)
            if kind < 0.40 {
                if rng.unit() < 0.5 {
                    let bw = w * rng.range(0.25, 0.45), bh = rng.range(2.5, 6) * su
                    let bx = x + rng.range(0.1, 0.9) * (w - bw)
                    cg.fill(CGRect(x: bx, y: topY - bh, width: bw, height: bh + 1))
                    peak = topY - bh
                    mast = bx + bw * rng.range(0.3, 0.7)
                }
            } else if kind < 0.60 {
                let h2 = h * rng.range(0.1, 0.2), w2 = w * rng.range(0.55, 0.75)
                cg.fill(CGRect(x: x + (w - w2) / 2, y: topY - h2, width: w2, height: h2 + 1))
                let h3 = h2 * 0.8, w3 = w2 * 0.55
                cg.fill(CGRect(x: x + (w - w3) / 2, y: topY - h2 - h3, width: w3, height: h3 + 1))
                peak = topY - h2 - h3
                mast = x + w / 2
            } else if kind < 0.70 {
                let sw = w * 0.36, sh = w * rng.range(0.7, 1.2)
                cg.move(to: CGPoint(x: x + w / 2 - sw / 2, y: topY + 0.5))
                cg.addLine(to: CGPoint(x: x + w / 2, y: topY - sh))
                cg.addLine(to: CGPoint(x: x + w / 2 + sw / 2, y: topY + 0.5))
                cg.closePath()
                cg.fillPath()
                peak = topY - sh
                mast = x + w / 2
            } else if kind < 0.80 {
                let rise = w * rng.range(0.2, 0.4)
                let left = rng.unit() < 0.5
                cg.move(to: CGPoint(x: x, y: topY + 0.5))
                cg.addLine(to: CGPoint(x: x, y: left ? topY - rise : topY))
                cg.addLine(to: CGPoint(x: x + w, y: left ? topY : topY - rise))
                cg.addLine(to: CGPoint(x: x + w, y: topY + 0.5))
                cg.closePath()
                cg.fillPath()
                peak = topY - rise * (left ? 1 : 0)
                mast = left ? x + 0.6 * su : x + w - 0.6 * su
            } else if kind < 0.86 {
                let dw = w * 0.7
                cg.fillEllipse(in: CGRect(x: x + (w - dw) / 2, y: topY - dw * 0.42, width: dw, height: dw * 0.84))
                peak = topY - dw * 0.42
                mast = x + w / 2
            }
            if rng.unit() < 0.35 || kind >= 0.86 {
                let ax = mast, ah = rng.range(6, 16) * su
                cg.fill(CGRect(x: ax - 0.45 * su, y: peak - ah, width: 0.9 * su, height: ah + 1))
                if h > cityMax * 0.6 { beacons.append(CGPoint(x: ax, y: peak - ah)) }
            }
            // Faint rim of city light along the roof line.
            if !facade {
                cg.setFillColor(cgc(tint.rim.alpha(0.12)))
                cg.fill(CGRect(x: x, y: topY, width: w, height: 0.8 * su))
            }
            // Windows.
            let pitchX = 4.2 * su, pitchY = 5.4 * su
            let cols = Int((w - 4 * su) / pitchX), rows = Int((h - 6 * su) / pitchY)
            if cols > 0 && rows > 0 {
                let margin = (w - Double(cols) * pitchX) / 2
                let offChance = rng.unit()
                for r in 0..<rows {
                    let floorP = rng.unit() < 0.22 ? 0.45 : (offChance < 0.3 ? 0.03 : 0.1)
                    for c in 0..<cols where rng.unit() < floorP {
                        let col = (rng.unit() < 0.72 ? warm : cool)
                        let a = rng.range(0.35, 0.85)
                        let rect = CGRect(x: x + margin + Double(c) * pitchX + 1.1 * su, y: topY + 4 * su + Double(r) * pitchY,
                                          width: 2.0 * su, height: 2.7 * su)
                        if !facade {
                            cg.setFillColor(cgc(col.alpha(a)))
                            cg.fill(rect)
                        }
                        lit.append(Lit(x: rect.midX, y: rect.midY, w: rect.width, h: rect.height, c: col.alpha(a)))
                    }
                }
            }
            x += w + (rng.unit() < 0.3 ? rng.range(1, 8) * su : 0)
        }
        if facade {
            // Walls catch more of the light high up, where nothing shades them.
            cg.setBlendMode(.destinationIn)
            if let grad = gradient([RGBA(1, 1, 1, 1), RGBA(1, 1, 1, 0.5)], [0, 1]) {
                cg.drawLinearGradient(grad, start: CGPoint(x: 0, y: hz - cityMax * 1.3), end: CGPoint(x: 0, y: hz), options: [.drawsBeforeStartLocation])
            }
            cg.setBlendMode(.normal)
            return
        }
        // Red aircraft lights on the tallest towers.
        for b in beacons {
            ellipse(cg, center: b, rx: 4 * su, ry: 4 * su, [RGBA(1, 0.2, 0.15, 0.4), RGBA(1, 0.2, 0.15, 0)], [0, 1])
            cg.setFillColor(cgc(RGBA(1, 0.3, 0.25, 0.9)))
            cg.fillEllipse(in: CGRect(x: b.x - 1.1 * su, y: b.y - 1.1 * su, width: 2.2 * su, height: 2.2 * su))
        }

        // Water: it mirrors the glow over the city near the shore and darkens toward us.
        let water = CGRect(x: 0, y: hz, width: W, height: H - hz)
        if let grad = gradient([tint.waterTop, tint.water, tint.waterDeep], [0, 0.35, 1]) {
            cg.saveGState()
            cg.clip(to: water)
            cg.drawLinearGradient(grad, start: CGPoint(x: 0, y: hz), end: CGPoint(x: 0, y: H), options: [])
            cg.restoreGState()
        }
        let depth = max(H - hz, 1)
        // The skyline mirrored dark in the water, broken up by the ripples.
        for (bx, bw, bh) in blocks {
            var ry = hz
            while ry < min(H, hz + bh * 0.85) {
                let f = (ry - hz) / max(bh * 0.85, 1)
                let jx = rng.range(-1.5, 1.5) * su * (1 + 3 * f)
                cg.setFillColor(cgc(tint.near.mix(RGBA(0, 0, 0), 0.3).alpha(0.62 * (1 - f * f))))
                cg.fill(CGRect(x: bx + jx, y: ry, width: bw, height: 1.7 * su))
                ry += 1.7 * su
            }
        }
        // Reflected windows: broken vertical columns of shimmer.
        for l in lit {
            let ry = hz + (hz - l.y) * 0.9
            guard ry < H - 1 else { continue }
            let k = 1 - (ry - hz) / depth
            let n = 2 + Int(rng.unit() * 4)
            for j in 0..<n {
                let jy = ry + Double(j) * rng.range(1.6, 3.0) * su
                let jx = l.x + rng.range(-1.2, 1.2) * su * (1 + Double(j) * 0.5)
                let fade = 1 - Double(j) / Double(n + 1)
                cg.setFillColor(cgc(l.c.alpha(l.c.a * 0.42 * k * fade)))
                cg.fill(CGRect(x: jx - l.w * 0.75, y: jy, width: l.w * 1.5, height: 0.9 * su))
            }
        }
        // Ripples catching the sky.
        for _ in 0..<Int(220 * su + 40) {
            let ry = hz + depth * pow(rng.unit(), 1.8)
            let len = rng.range(3, 26) * su * (0.6 + 1.4 * (ry - hz) / depth)
            let rx = rng.unit() * W
            cg.setFillColor(cgc(tint.cityGlow.mix(RGBA(1, 1, 1), 0.1).alpha(rng.range(0.04, 0.11) * (1 - 0.7 * (ry - hz) / depth))))
            cg.fill(CGRect(x: rx - len / 2, y: ry, width: len, height: 0.7 * su))
        }
        // Waterfront: a dark promenade with a string of lamps and their long reflections.
        cg.setFillColor(cgc(tint.near.mix(RGBA(0, 0, 0), 0.3)))
        cg.fill(CGRect(x: 0, y: hz - 1.2 * su, width: W, height: 3.2 * su))
        var lx = rng.range(2, 10) * su
        while lx < W {
            let lamp = RGBA(1.0, 0.82, 0.55)
            ellipse(cg, center: CGPoint(x: lx, y: hz - 0.6 * su), rx: 3.4 * su, ry: 3.4 * su, [lamp.alpha(0.22), lamp.alpha(0)], [0, 1])
            cg.setFillColor(cgc(lamp.alpha(0.85)))
            cg.fillEllipse(in: CGRect(x: lx - 0.75 * su, y: hz - 1.35 * su, width: 1.5 * su, height: 1.5 * su))
            var ry = hz + 3 * su
            let reach = depth * rng.range(0.12, 0.42)
            while ry < hz + reach {
                let k = 1 - (ry - hz) / reach
                if rng.unit() < 0.75 {
                    let w = rng.range(1.0, 4.0) * su * (1 + (ry - hz) / depth)
                    cg.setFillColor(cgc(lamp.alpha(0.18 * k * k)))
                    cg.fill(CGRect(x: lx - w / 2 + rng.range(-1.5, 1.5) * su, y: ry, width: w, height: 0.9 * su))
                }
                ry += rng.range(1.6, 4.2) * su
            }
            lx += rng.range(12, 34) * su
        }
        // Spectator boats riding at anchor, a lamp or two on each.
        for _ in 0..<4 {
            let f = rng.range(0.25, 0.7)
            let by = hz + depth * f
            let bs = su * (0.7 + 1.6 * f) * (g.full ? 1.2 : 1)
            let bx = rng.range(0.06, 0.94) * W
            let bw = rng.range(22, 40) * bs
            let hull = CGMutablePath()
            hull.move(to: CGPoint(x: bx - bw / 2, y: by - 2.2 * bs))
            hull.addLine(to: CGPoint(x: bx + bw / 2, y: by - 2.2 * bs))
            hull.addLine(to: CGPoint(x: bx + bw * 0.42, y: by))
            hull.addLine(to: CGPoint(x: bx - bw * 0.46, y: by))
            hull.closeSubpath()
            cg.setFillColor(cgc(tint.near.mix(RGBA(0, 0, 0), 0.4)))
            cg.addPath(hull)
            cg.fillPath()
            let cabin = rng.unit() < 0.6
            if cabin {
                cg.fill(CGRect(x: bx - bw * 0.18, y: by - 5.0 * bs, width: bw * 0.34, height: 2.9 * bs))
            } else {
                cg.fill(CGRect(x: bx - 0.35 * bs, y: by - 15 * bs, width: 0.7 * bs, height: 13 * bs))
            }
            let lamp = rng.unit() < 0.6 ? RGBA(1.0, 0.8, 0.5) : RGBA(0.85, 0.92, 1.0)
            let lp = CGPoint(x: bx + rng.range(-0.3, 0.3) * bw, y: by - (cabin ? 4.0 : 9.0) * bs)
            ellipse(cg, center: lp, rx: 3.5 * bs, ry: 3.5 * bs, [lamp.alpha(0.3), lamp.alpha(0)], [0, 1])
            cg.setFillColor(cgc(lamp.alpha(0.9)))
            cg.fillEllipse(in: CGRect(x: lp.x - 0.7 * bs, y: lp.y - 0.7 * bs, width: 1.4 * bs, height: 1.4 * bs))
            var ry = by + 1.5 * bs
            while ry < min(H, by + depth * 0.3) {
                let k = 1 - (ry - by) / (depth * 0.3)
                if rng.unit() < 0.7 {
                    let w = rng.range(1.5, 4.5) * bs
                    cg.setFillColor(cgc(lamp.alpha(0.22 * k)))
                    cg.fill(CGRect(x: lp.x - w / 2 + rng.range(-1.2, 1.2) * bs, y: ry, width: w, height: 0.8 * bs))
                }
                ry += rng.range(1.5, 3.5) * bs
            }
        }
    }
}
