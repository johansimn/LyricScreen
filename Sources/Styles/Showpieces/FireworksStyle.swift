import SwiftUI
import AppKit

/// Fireworks: a night sky over a waterfront city. Each word rides a rocket up from behind the
/// skyline and bursts: a white flash, a peony of sparks with drag and gravity, and the word's
/// letters igniting out of the burst, white-hot, cooling to the shell's colour while a spray of
/// sparks lands on them. The sung word burns brightest, a sparkler spitting at the karaoke edge;
/// sung words stay lit like neon embers. When the line is over its letters crackle and fall away
/// as golden willow trails.
///
/// Pure function of song time: shells, letters and every spark are laid out in prepare(); all
/// motion is closed form (ballistic flight with linear drag), sparks are batched by colour and
/// alpha level, and the sky, the city and the water are baked once.
struct FireworksStyle: LyricStyle {
    // MARK: - Model

    struct Shell: Sendable {
        let launch, burst: Double
        let from, at: CGPoint
        /// How far the ring's sparks fly before drag stops them.
        let reach: Double
        let count, pistil: Int
        let color, pistilColor: Int
        let salt: Int
        let spin: Double
        /// 0 for a peony (a sphere of stars); otherwise a ring shell seen at an angle: its squash
        /// and its roll.
        let ring, roll: Double
    }

    /// A point on a word's letters (relative to the word's origin).
    struct Mote: Sendable {
        let x, y: Double
        let letter: Int
        let delay: Double
    }

    struct Word: Sendable {
        let start, end: Double
        /// Left edge / vertical centre on the canvas, before any lift.
        let origin: CGPoint
        /// Glyph bounds relative to the origin.
        let box: CGRect
        let glyphs: Path
        let letters: [Letter]
        /// Per letter: when it crackles out (song time).
        let breakAt: [Double]
        /// Burst sparks that land on the letters.
        let sparks: [Mote]
        /// Willow glitter the word falls apart into.
        let fall: [Mote]
        let color: Int
        let shell: Shell
        let phase: Double
        /// The last letter is lit this long after the burst.
        let igniteSpan: Double

        func progress(_ t: Double) -> Double { clamp01((t - start) / max(end - start, 0.1)) }

        /// Seconds after the burst at which local x catches fire (from the burst centre outward).
        @inline(__always) func ignite(_ x: Double) -> Double {
            let half = max(box.width / 2, 1)
            return 0.02 + igniteSpan * pow(min(abs(x - box.midX) / half, 1), 0.85)
        }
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
        /// Shell colours, then white-hot, then willow gold.
        let colors: [RGBA]
        let ink: RGBA
        let sky: CGImage?
        let skyRect: CGRect
        let front: CGImage?
        let frontRect: CGRect
        let ripple: Path
        let night: RGBA
        let geo: Geometry
        let seed: UInt64
    }

    // Timing (seconds).
    static let climb = 0.50          // rocket flight
    static let burstLead = 0.30      // a word bursts this long before it is sung
    static let launchLead = climb + burstLead
    static let pushTime = 0.55       // an old line glides up out of the way of the next one
    static let hold = 1.6            // a line stays this long after its last word when nothing follows
    static let breakSpread = 0.34    // its letters break left to right over this
    static let dissolve = 0.13       // a letter flashes out into its glitter over this
    static let sparkLife = 1.55
    static let glitterLife = 1.6

    // Flight (drag per second; gravity in font sizes per second squared).
    static let drag = 2.3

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
        let palette = Self.palette(env)
        let P = palette.count
        let hl = env.colors.highlight
        let gold = RGBA(1.0, 0.76, 0.40).mix(RGBA(hl.r, hl.g, hl.b), 0.12)
        let colors = palette + [RGBA(1, 0.97, 0.92), gold]
        var ink = RGBA(env.colors.text.r, env.colors.text.g, env.colors.text.b)
        if ink.luminance < 0.5 { ink = RGBA(1, 1, 1) }
        let lh = layout.lineHeight
        let src = layout.lines

        // Pass 1: when each line arrives and when it fizzles out.
        let launches = src.map { ($0.words.first?.start ?? $0.start) - (rm ? 0.5 : Self.launchLead) }
        var exits: [Double] = []
        var broken: [Double] = []
        for (li, l) in src.enumerated() {
            let next = li + 1 < src.count ? launches[li + 1] : .infinity
            let e = max(l.lastWordEnd + 0.1, min(l.lastWordEnd + Self.hold, next - (rm ? 0.25 : 0.36)))
            exits.append(e)
            broken.append(e + (rm ? 0.4 : Self.breakSpread + 0.12 + Self.dissolve))
        }
        // Pass 2: a line whose letters would still be where the next line's words burst glides up
        // out of their way (and the lines above it with it).
        let extents: [(Double, Double)] = src.map { l in
            (l.words.map { W / 2 + $0.x }.min() ?? W / 2, l.words.map { W / 2 + $0.x + $0.width }.max() ?? W / 2)
        }
        func goneAt(_ li: Int, _ x: Double) -> Double {
            let (a, b) = extents[li]
            return exits[li] + Self.breakSpread * clamp01((x - a) / max(b - a, 1)) + 0.12 + Self.dissolve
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

        // Pass 3: words, shells and sparks.
        var rng = SeededRandom(env.seed, 0xF1BE_0F0E)
        var lastColor = -1
        var lastBurst = -Double.infinity
        var lines: [Line] = []
        for (li, l) in src.enumerated() {
            var placed: [(EWord, WordShape, CGPoint, CGRect)] = []
            var minX = Double.infinity, maxX = -Double.infinity
            var minY = Double.infinity, maxY = -Double.infinity
            for (wi, w) in l.words.enumerated() {
                guard let shape = layout.shape(l, wi) else { continue }
                let box = shape.glyphs.boundingRect
                guard !box.isNull, box.width > 0.5 else { continue }
                let o = layout.origin(l, w, cx: W / 2, cy: cy)
                placed.append((w, shape, o, box))
                minX = min(minX, o.x + box.minX); maxX = max(maxX, o.x + box.maxX)
                minY = min(minY, o.y + box.minY); maxY = max(maxY, o.y + box.maxY)
            }
            let span = max(maxX - minX, 1)
            let totalPoints = placed.reduce(0) { $0 + $1.1.points.count }
            let budget = low ? 120 : (full ? 300 : 210)
            let fallStride = max(1, Int((Double(totalPoints) / Double(budget)).rounded(.up)))
            var words: [Word] = []
            var lastEvent = exits[li] + Self.breakSpread + 0.3 + Self.glitterLife
            for (k, item) in placed.enumerated() {
                let (w, shape, o, box) = item
                var c = Int(rng.unit() * Double(P)) % P
                if c == lastColor { c = (c + 1) % P }
                lastColor = c
                let burst = w.start - Self.burstLead
                let lift = Self.lift(pushes[li], burst)
                let centre = CGPoint(x: o.x + box.midX, y: o.y - lift)
                // Quick successions fire smaller shells so the sky never fills up.
                let gap = burst - lastBurst
                lastBurst = burst
                let busy = min(max(gap / 0.55, 0.55), 1)
                let reach = max(box.width * 0.5 + fs * 1.35, fs * 2.5) * (0.76 + 0.24 * busy)
                let side = rng.range(-1, 1)
                let fromX = min(max(centre.x + (W / 2 - centre.x) * 0.3 + side * W * 0.08, W * 0.05), W * 0.95)
                let count = Int((low ? 36 : min(max(56 + reach / fs * 8, 66), 96)) * busy)
                let pistil = low || busy < 0.8 || rng.unit() > 0.5 ? 0 : 18
                let pc: Int = rng.unit() < 0.5 ? P : (c + 2) % P
                let isRing = !low && busy > 0.9 && rng.unit() < 0.22
                let shell = Shell(launch: burst - Self.climb, burst: burst, from: CGPoint(x: fromX, y: horizon + 2 * u),
                                  at: centre, reach: reach * (isRing ? 1.08 : 1), count: isRing ? max(44, count * 2 / 3) : count,
                                  pistil: isRing ? 0 : pistil, color: c, pistilColor: pc,
                                  salt: li &* 64 &+ k, spin: rng.range(0, 6.283),
                                  ring: isRing ? rng.range(0.32, 0.55) : 0, roll: rng.range(-0.45, 0.45))
                lastEvent = max(lastEvent, burst + Self.sparkLife + 0.1)

                func letterIndex(_ x: Double) -> Int {
                    var best = 0, bestD = Double.infinity
                    for (i, L) in shape.letters.enumerated() {
                        if x >= L.x0 && x <= L.x1 { return i }
                        let d = min(abs(x - L.x0), abs(x - L.x1))
                        if d < bestD { bestD = d; best = i }
                    }
                    return best
                }
                let igniteSpan = 0.13
                let half = max(box.width / 2, 1)
                func ignite(_ x: Double) -> Double { 0.02 + igniteSpan * pow(min(abs(x - box.midX) / half, 1), 0.85) }
                var breakAt: [Double] = []
                for L in shape.letters {
                    let fx = (o.x + L.mid - minX) / span
                    let row = Double(w.row) / Double(max(l.rows, 1))
                    breakAt.append(rm ? exits[li] : exits[li] + Self.breakSpread * fx + 0.06 * row + rng.range(0, 0.05))
                }
                let pts = shape.points
                var sparks: [Mote] = []
                var fall: [Mote] = []
                if !rm, !pts.isEmpty, !shape.letters.isEmpty {
                    let want = low ? 16 : 34
                    let step = max(1, pts.count / want)
                    var i = Int(rng.unit() * Double(step))
                    while i < pts.count {
                        let pt = pts[i]
                        sparks.append(Mote(x: pt.x, y: pt.y, letter: letterIndex(pt.x), delay: ignite(pt.x) + rng.range(-0.01, 0.025)))
                        i += step
                    }
                    i = Int(rng.unit() * Double(fallStride))
                    while i < pts.count {
                        let pt = pts[i]
                        fall.append(Mote(x: pt.x, y: pt.y, letter: letterIndex(pt.x), delay: rng.range(0, 0.08)))
                        i += fallStride
                    }
                }
                words.append(Word(start: w.start, end: w.end, origin: o, box: box, glyphs: shape.glyphs,
                                  letters: shape.letters, breakAt: breakAt, sparks: sparks, fall: fall, color: c,
                                  shell: shell, phase: rng.range(0, 6.283), igniteSpan: igniteSpan))
            }
            let rect = minX.isFinite
                ? CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY).insetBy(dx: -fs * 0.9, dy: -fs * 0.9)
                : .zero
            let launch = words.map(\.shell.launch).min() ?? launches[li]
            lines.append(Line(words: words, launch: rm ? launches[li] : launch, exit: exits[li],
                              gone: rm ? broken[li] + 0.05 : lastEvent, pushes: pushes[li], rect: rect))
        }

        // Backdrop.
        let tint = SkyTint(env)
        let scale = min(2.0, 3400.0 / max(W, H, 1))
        let (sky, skyRect) = Self.bitmap(CGRect(x: 0, y: 0, width: W, height: H), scale: scale, opaque: true) { cg in
            Self.paintSky(cg, geo, tint)
        }
        let frontTop = (geo.cityTop - cityMax * 0.4).rounded(.down)
        let (front, frontRect) = Self.bitmap(CGRect(x: 0, y: frontTop, width: W, height: H - frontTop), scale: scale, opaque: false) { cg in
            Self.paintCity(cg, geo, tint)
        }

        // Ripple column for reflections of bursts on the water (centred on x = 0).
        var ripple = Path()
        var rr = SeededRandom(0x5157_EA11)
        var y = horizon + 2 * u
        while y < H {
            let depth = (y - horizon) / max(H - horizon, 1)
            let w = fs * rr.range(0.25, 0.95) * (0.7 + 0.9 * depth)
            let x = rr.range(-0.25, 0.25) * fs * (0.5 + depth)
            ripple.addRect(CGRect(x: x - w / 2, y: y, width: w, height: max(0.8, (1.0 + 1.2 * depth) * u)))
            y += rr.range(2.0, 4.2) * u * (0.8 + depth)
        }

        return Prepared(lines: lines, colors: colors, ink: ink, sky: sky, skyRect: skyRect, front: front,
                        frontRect: frontRect, ripple: ripple, night: tint.zenith, geo: geo, seed: env.seed)
    }

    /// Shell colours: classic pyrotechnic hues nudged toward the highlight, or the album's own.
    static func palette(_ env: StyleEnvironment) -> [RGBA] {
        let h = env.colors.highlight
        let hl = RGBA(h.r, h.g, h.b)
        let sat = Self.saturation(hl)
        if let album = env.albumBackground {
            let a = RGBA(album.light.r, album.light.g, album.light.b).saturated(0.55, value: 1)
            let b = sat > 0.14 ? hl.saturated(0.5, value: 1) : a.hueShifted(0.5).saturated(0.5, value: 1)
            let s = RGBA(album.surface.r, album.surface.g, album.surface.b)
            return [b, a, a.hueShifted(0.13).saturated(0.55, value: 1), b.hueShifted(-0.12).saturated(0.55, value: 1),
                    s.saturated(0.5, value: 1).hueShifted(0.3)]
        }
        var out = [RGBA(1.0, 0.80, 0.38), RGBA(1.0, 0.42, 0.52), RGBA(0.42, 0.74, 1.0),
                   RGBA(0.76, 0.54, 1.0), RGBA(0.42, 1.0, 0.68)].map { $0.mix(hl, 0.14) }
        if sat > 0.14 { out[0] = hl.saturated(0.5, value: 1) }
        return out
    }

    static func saturation(_ c: RGBA) -> Double {
        let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b)
        return mx > 0 ? (mx - mn) / mx : 0
    }

    @inline(__always) static func lift(_ pushes: [Push], _ t: Double) -> Double {
        var y = 0.0
        for p in pushes where t > p.at { y += p.by * Ease.inOutCubic((t - p.at) / pushTime) }
        return y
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

    /// The rocket `tau` seconds after launch: constant deceleration up to the burst point.
    @inline(__always) static func rocket(_ s: Shell, _ tau: Double) -> CGPoint {
        let q = clamp01(tau / climb)
        let up = q * (2 - q)
        let wiggle = sin(q * 17 + s.spin) * (1 - q) * 1.4
        return CGPoint(x: s.from.x + (s.at.x - s.from.x) * q + wiggle, y: s.from.y + (s.at.y - s.from.y) * up)
    }

    @inline(__always) static func rocketVelocity(_ s: Shell, _ tau: Double) -> (Double, Double) {
        let q = clamp01(tau / climb)
        return ((s.at.x - s.from.x) / climb, (s.at.y - s.from.y) * (2 - 2 * q) / climb)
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

    struct Glow { let c: CGPoint; let color: RGBA; let flash, glow, reach: Double }

    static let levels = 6

    @MainActor
    private static func draw(_ ctx: inout GraphicsContext, _ p: Prepared, t: Double, env: StyleEnvironment) {
        let g = p.geo, u = g.unit, fs = g.fs
        let rm = env.reduceMotion, low = env.lowPower
        let colors = p.colors
        let P = colors.count - 2
        let WHITE = P, GOLD = P + 1
        let white = RGBA(1, 1, 1)
        let levels = Self.levels

        if let sky = p.sky {
            ctx.draw(Image(decorative: sky, scale: 1), in: p.skyRect)
        } else {
            ctx.fill(Path(CGRect(x: 0, y: 0, width: g.W, height: g.H)), with: .color(p.night.color))
        }

        var active: [Int] = []
        for (i, l) in p.lines.enumerated() where t >= l.launch - 0.02 && t <= l.gone { active.append(i) }
        guard !active.isEmpty else {
            if let front = p.front { ctx.draw(Image(decorative: front, scale: 1), in: p.frontRect) }
            return
        }

        // Batches: sparks behind the words, sparks over them, glints.
        var back = [Path](repeating: Path(), count: colors.count * levels)
        var over = [Path](repeating: Path(), count: colors.count * levels)
        var glints = [Path](repeating: Path(), count: levels)
        var halo = [Path](repeating: Path(), count: colors.count * levels)
        var glows: [Glow] = []
        var rockets: [(Shell, Double)] = []

        /// Bucket for colour c at alpha a, or -1 when too faint to draw.
        @inline(__always) func bucket(_ c: Int, _ a: Double) -> Int {
            let lv = Int((min(a, 1) * Double(levels)).rounded()) - 1
            return lv < 0 ? -1 : c * levels + lv
        }
        @inline(__always) func flicker(_ a: Int, _ b: Int, _ rate: Double, _ on: Double) -> Double {
            let (h, _, _) = hash3(a, b, Int(floor(t * rate)), p.seed ^ 0xC4AC)
            return h < on ? 1 : 0.18
        }

        // MARK: Sparks
        if !rm {
            for li in active {
                let l = p.lines[li]
                let lift = Self.lift(l.pushes, t)
                for (wi, w) in l.words.enumerated() {
                    let s = w.shell
                    let tau = t - s.launch
                    let sb = t - s.burst
                    let o = CGPoint(x: w.origin.x, y: w.origin.y - lift)

                    // Rocket and the glitter it sheds on the way up.
                    if tau >= 0 && tau < Self.climb { rockets.append((s, tau)) }
                    if tau >= 0 && tau < Self.climb + 0.55 {
                        let n = low ? 7 : 14
                        for k in 0..<n {
                            let (a, b, c) = hash3(s.salt, k, 11, p.seed)
                            let te = (Double(k) + a) / Double(n) * Self.climb
                            let age = tau - te
                            let life = 0.24 + 0.28 * b
                            guard age > 0, age < life else { continue }
                            let (vx, vy) = Self.rocketVelocity(s, te)
                            let pt = Self.fly(Self.rocket(s, te), vx * 0.06 + (c - 0.5) * fs * 1.3, vy * 0.06 + fs * 0.25,
                                              g: fs * 3, k: 2.6, age)
                            let x = age / life
                            let al = pow(1 - x, 1.5) * flicker(s.salt, k, 30, 0.7)
                            let bi = bucket(x < 0.15 ? WHITE : GOLD, al)
                            if bi >= 0 { Self.dot(&back[bi], pt, max(0.55, (1.45 - 0.6 * x) * u)) }
                        }
                    }

                    // The burst: flash, peony ring and an inner pistil.
                    if sb >= 0 && sb < Self.sparkLife {
                        glows.append(Glow(c: s.at, color: colors[s.color], flash: exp(-sb / 0.055),
                                          glow: exp(-sb / 0.45) * smoothstep(0, 0.03, sb), reach: s.reach))
                        let gr = fs * 2.4
                        let V = s.reach * Self.drag
                        for i in 0..<s.count {
                            let (a, b, c) = hash3(s.salt, i, 21, p.seed)
                            let life = Self.sparkLife * (0.66 + 0.34 * c)
                            guard sb < life else { continue }
                            let vx: Double, vy: Double
                            if s.ring > 0 {
                                // A ring of stars seen at an angle: a tilted ellipse.
                                let th = Double(i) / Double(s.count) * 2 * .pi + s.spin + (a - 0.5) * 0.04
                                let sp = V * (0.97 + 0.06 * b)
                                let ex = cos(th) * sp, ey = sin(th) * sp * s.ring
                                vx = ex * cos(s.roll) - ey * sin(s.roll)
                                vy = ex * sin(s.roll) + ey * cos(s.roll)
                            } else {
                                // Even directions on a sphere, seen from the side: a filled peony with a dense rim.
                                let z = 1 - 2 * (Double(i) + 0.5) / Double(s.count)
                                let rr = (1 - z * z).squareRoot()
                                let th = Double(i) * 2.399963 + s.spin + (a - 0.5) * 0.25
                                let sp = V * rr * (0.9 + 0.14 * b)
                                vx = cos(th) * sp; vy = sin(th) * sp
                            }
                            let p1 = Self.fly(s.at, vx, vy, g: gr, k: Self.drag, sb)
                            let p0 = Self.fly(s.at, vx, vy, g: gr, k: Self.drag, max(0, sb - 0.05))
                            let pt = Self.fly(s.at, vx, vy, g: gr, k: Self.drag, max(0, sb - 0.17))
                            let x = sb / life
                            var al = x < 0.45 ? 1 : pow(max(0, (1 - x) / 0.55), 1.2)
                            if x > 0.5 { al *= flicker(s.salt, i, 24, 0.62) }
                            let r = max(0.6, (2.0 - 0.9 * x) * u)
                            let hot = sb < 0.08
                            let bi = bucket(hot ? WHITE : s.color, al)
                            if bi >= 0 { Self.streak(&back[bi], p1, p0, r) }
                            // Young stars bloom (the blur spreads a fat dot into a soft halo).
                            let hi = bucket(s.color, al * (1 - smoothstep(0.2, 0.7, x)))
                            if hi >= 0 && !low { Self.dot(&halo[hi], p1, r * 2.2) }
                            // The burning tail behind it.
                            let ti = bucket(s.color, al * (hot ? 0.8 : 0.42) * (1 - x))
                            if ti >= 0 { Self.streak(&back[ti], p0, pt, r * 0.62) }
                        }
                        for i in 0..<s.pistil {
                            let (a, b, c) = hash3(s.salt, i, 23, p.seed)
                            let life = 0.6 + 0.3 * c
                            guard sb < life else { continue }
                            let th = Double(i) / Double(s.pistil) * 2 * .pi + s.spin + a * 0.3
                            let sp = V * 0.42 * (0.85 + 0.25 * b)
                            let vx = cos(th) * sp, vy = sin(th) * sp
                            let p1 = Self.fly(s.at, vx, vy, g: gr, k: Self.drag * 1.3, sb)
                            let p0 = Self.fly(s.at, vx, vy, g: gr, k: Self.drag * 1.3, max(0, sb - 0.06))
                            let x = sb / life
                            let al = (1 - x * x) * (x > 0.5 ? flicker(s.salt, i + 100, 30, 0.6) : 1)
                            let bi = bucket(s.pistilColor, al)
                            if bi >= 0 { Self.streak(&back[bi], p1, p0, max(0.5, 1.2 * u)) }
                        }
                    }

                    // Sparks from the burst land on the letters and light them.
                    if sb >= 0 && sb < 0.6 {
                        let cx = o.x + w.box.midX
                        for m in w.sparks {
                            let T = max(m.delay, 0.03)
                            guard sb < T + 0.28 else { continue }
                            let dx = m.x - w.box.midX, dy = m.y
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

                    // A sparkler at the karaoke edge while the word is sung.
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
                            let ex = o.x + w.box.minX + w.box.width * w.progress(te)
                            let ey = o.y + (c - 0.5) * fs * 0.5
                            let ang = a * 2 * .pi
                            // Fast and short-lived: they fly clear of the white-hot letters before fading.
                            let sp = fs * (2.6 + 5.5 * c * c)
                            let start = CGPoint(x: ex, y: ey)
                            let p1 = Self.fly(start, cos(ang) * sp, sin(ang) * sp - fs * 0.6, g: fs * 3, k: 4.2, age)
                            let p0 = Self.fly(start, cos(ang) * sp, sin(ang) * sp - fs * 0.6, g: fs * 3, k: 4.2, max(0, age - 0.028))
                            let x = age / life
                            let bi = bucket(x < 0.15 ? WHITE : GOLD, pow(1 - x, 1.1))
                            if bi >= 0 { Self.streak(&over[bi], p1, p0, max(0.5, (1.2 - 0.45 * x) * u)) }
                        }
                        // Glitter twinkles over the part already sung.
                        if !w.sparks.isEmpty && t < w.end + 0.1 {
                            let edge = w.box.minX + w.box.width * w.progress(t)
                            for j in 0..<(low ? 3 : 6) {
                                let period = 0.13
                                let ph = Double(j) / 6
                                let n = floor(t / period + ph)
                                let f = t / period + ph - n
                                let (a, b, _) = hash3(Int(n), j, li &* 97 &+ wi, p.seed)
                                let m = w.sparks[Int(a * Double(w.sparks.count)) % w.sparks.count]
                                guard m.x < edge else { continue }
                                let k = sin(f * .pi)
                                let bi = Int((k * Double(levels)).rounded()) - 1
                                if bi >= 0 { Self.glint(&glints[min(bi, levels - 1)], CGPoint(x: o.x + m.x, y: o.y + m.y), (2.5 + 4 * b) * u * k) }
                            }
                        }
                    }

                    // Willow: the letters fall apart into drooping golden glitter.
                    if t >= l.exit && !w.fall.isEmpty {
                        for (j, m) in w.fall.enumerated() {
                            let born = w.breakAt[m.letter] + m.delay
                            let age = t - born
                            let (a, b, c) = hash3(li &* 131 &+ wi, j, 31, p.seed)
                            let life = 1.0 + 0.6 * b
                            guard age > 0, age < life else { continue }
                            let start = CGPoint(x: w.origin.x + m.x, y: w.origin.y - Self.lift(l.pushes, born) + m.y)
                            // A willow star: a little pop outward, then a slow droop under a long tail.
                            let vx = (a - 0.5) * fs * 1.5, vy = -fs * (0.2 + 0.75 * c)
                            let gw = fs * 1.7, kw = 2.1
                            let p1 = Self.fly(start, vx, vy, g: gw, k: kw, age)
                            let p0 = Self.fly(start, vx, vy, g: gw, k: kw, max(0, age - 0.16))
                            let pt = Self.fly(start, vx, vy, g: gw, k: kw, max(0, age - 0.62))
                            let x = age / life
                            var al = pow(1 - x, 1.1) * smoothstep(0, 0.04, age)
                            if x > 0.3 { al *= flicker(li &* 131 &+ wi, j, 22, 0.66) }
                            let r = max(0.55, (1.45 - 0.6 * x) * u)
                            let bi = bucket(x < 0.06 ? WHITE : GOLD, al)
                            if bi >= 0 { Self.streak(&back[bi], p1, p0, r) }
                            let ti = bucket(GOLD, al * 0.62)
                            if ti >= 0 { Self.streak(&back[ti], p0, pt, r * 0.78) }
                            // Crackle: a few pop as the letter breaks.
                            if a < 0.2 && age < 0.1 {
                                let k = 1 - age / 0.1
                                let gi = Int((k * Double(levels)).rounded()) - 1
                                if gi >= 0 { Self.glint(&glints[min(gi, levels - 1)], p1, (3 + 4 * b) * u * k) }
                            }
                        }
                    }
                }
            }
        }

        // MARK: Light in the sky, behind the city
        if !glows.isEmpty {
            var l = ctx
            l.blendMode = .plusLighter
            let skyH = g.horizon - g.top
            for gl in glows where gl.glow > 0.01 {
                // The horizon flares under the burst.
                let rx = g.W * 0.34, ry = skyH * 0.36
                var e = l
                e.translateBy(x: gl.c.x, y: g.horizon)
                e.scaleBy(x: rx, y: ry)
                e.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                       with: .radialGradient(Gradient(colors: [gl.color.alpha(0.22 * gl.glow).color, gl.color.alpha(0.07 * gl.glow).color, .clear]),
                                             center: .zero, startRadius: 0, endRadius: 1))
                // The sky around the shell.
                let R = gl.reach * 2.1
                l.fill(Path(ellipseIn: CGRect(x: gl.c.x - R, y: gl.c.y - R, width: R * 2, height: R * 2)),
                       with: .radialGradient(Gradient(stops: [
                           .init(color: gl.color.alpha(0.075 * gl.glow).color, location: 0),
                           .init(color: gl.color.alpha(0.035 * gl.glow).color, location: 0.4),
                           .init(color: gl.color.alpha(0).color, location: 1),
                       ]), center: gl.c, startRadius: 0, endRadius: R))
                // The flash itself.
                if gl.flash > 0.02 {
                    let F = fs * (0.55 + 0.35 * (1 - gl.flash))
                    l.fill(Path(ellipseIn: CGRect(x: gl.c.x - F, y: gl.c.y - F, width: F * 2, height: F * 2)),
                           with: .radialGradient(Gradient(stops: [
                               .init(color: white.alpha(0.9 * gl.flash).color, location: 0),
                               .init(color: gl.color.mix(white, 0.5).alpha(0.4 * gl.flash).color, location: 0.3),
                               .init(color: gl.color.alpha(0).color, location: 1),
                           ]), center: gl.c, startRadius: 0, endRadius: F))
                }
            }
        }

        // MARK: Rockets and sparks behind the words
        do {
            var l = ctx
            l.blendMode = .plusLighter
            let gold = colors[GOLD]
            for (s, tau) in rockets {
                let n = 7
                var pts: [CGPoint] = []
                for j in 0..<n { pts.append(Self.rocket(s, max(0, tau - Double(j) * 0.022))) }
                let head = pts[0], tail = pts[n - 1]
                var left: [CGPoint] = [], right: [CGPoint] = []
                for j in 0..<n {
                    let a = pts[max(0, j - 1)], b = pts[min(n - 1, j + 1)]
                    let dx = a.x - b.x, dy = a.y - b.y
                    let len = max((dx * dx + dy * dy).squareRoot(), 0.001)
                    let wdt = (1.9 - 1.6 * Double(j) / Double(n - 1)) * u
                    left.append(CGPoint(x: pts[j].x - dy / len * wdt, y: pts[j].y + dx / len * wdt))
                    right.append(CGPoint(x: pts[j].x + dy / len * wdt, y: pts[j].y - dx / len * wdt))
                }
                var trail = Path()
                trail.move(to: left[0])
                for q in left.dropFirst() { trail.addLine(to: q) }
                for q in right.reversed() { trail.addLine(to: q) }
                trail.closeSubpath()
                let fade = smoothstep(0, 0.06, tau)
                l.fill(trail, with: .linearGradient(Gradient(colors: [gold.mix(white, 0.5).alpha(0.95 * fade).color, gold.alpha(0).color]),
                                                    startPoint: head, endPoint: tail))
                let R = 7 * u
                l.fill(Path(ellipseIn: CGRect(x: head.x - R, y: head.y - R, width: R * 2, height: R * 2)),
                       with: .radialGradient(Gradient(colors: [white.alpha(0.95 * fade).color, gold.alpha(0.35 * fade).color, .clear]),
                                             center: head, startRadius: 0, endRadius: R))
            }
            for c in 0..<colors.count {
                for lv in 0..<levels where !back[c * levels + lv].isEmpty {
                    l.fill(back[c * levels + lv], with: .color(colors[c].alpha(Double(lv + 1) / Double(levels)).color))
                }
            }
        }

        // MARK: The city and the water
        if let front = p.front { ctx.draw(Image(decorative: front, scale: 1), in: p.frontRect) }
        if !glows.isEmpty {
            var l = ctx
            l.blendMode = .plusLighter
            for gl in glows where gl.glow > 0.02 {
                let a = 0.30 * gl.glow + 0.25 * gl.flash
                l.fill(p.ripple.offsetBy(dx: gl.c.x, dy: 0),
                       with: .linearGradient(Gradient(colors: [gl.color.mix(white, 0.2).alpha(a).color, gl.color.alpha(a * 0.35).color, .clear]),
                                             startPoint: CGPoint(x: 0, y: g.horizon), endPoint: CGPoint(x: 0, y: g.H)))
            }
        }

        // MARK: Words
        struct Fill { let path: Path; let shading: GraphicsContext.Shading; let glow: RGBA; let glowAlpha: Double }
        var fills: [Fill] = []
        var region = CGRect.null
        for li in active {
            let l = p.lines[li]
            let lift = rm ? 0 : Self.lift(l.pushes, t)
            var any = false
            for (wi, w) in l.words.enumerated() {
                let sb = t - w.shell.burst
                let S = colors[w.color]
                // Burning in the shell's colour, white-hot while sung, then glowing on a little dimmer.
                let body = S.mix(p.ink, 0.3)
                let hot = S.mix(white, 0.8)
                let sungMix = smoothstep(w.end, w.end + 0.9, t)
                let sung = hot.mix(body.mix(p.ink, 0.25), 0.7 * sungMix)
                let shimmer = 0.94 + 0.06 * sin(t * 2.7 + w.phase)
                let o = CGPoint(x: w.origin.x, y: w.origin.y - lift)
                let x0 = o.x + w.box.minX, x1 = o.x + w.box.maxX
                let firstBreak = w.breakAt.min() ?? l.exit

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
                    let glowA = (t >= w.start && t < w.end + 0.3 ? 0.8 : 0.45) * appear
                    fills.append(Fill(path: path, shading: shading, glow: S, glowAlpha: glowA))
                    continue
                }

                guard sb >= 0.0 else { continue }
                any = true
                if t < firstBreak {
                    // Ignition from the burst centre outward, then the karaoke wipe: all a function of x,
                    // so one gradient per word carries it.
                    let igniting = sb < w.igniteSpan + 0.6
                    let singing = t >= w.start && t < w.end
                    let path = w.glyphs.offsetBy(dx: o.x, dy: o.y)
                    var heatSum = 0.0, onSum = 0.0
                    let shading: GraphicsContext.Shading
                    if igniting || singing {
                        let edgeX = w.box.minX + w.box.width * w.progress(t)
                        let feather = max(4, fs * 0.16)
                        var xs: [Double] = []
                        let n = igniting ? 12 : 2
                        for i in 0...n { xs.append(w.box.minX + w.box.width * Double(i) / Double(n)) }
                        if singing {
                            for e in [edgeX - feather, edgeX, edgeX + feather] where e > w.box.minX && e < w.box.maxX { xs.append(e) }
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
                            stops.append(.init(color: c.alpha(on).color, location: (x - w.box.minX) / max(w.box.width, 1)))
                        }
                        heatSum /= Double(xs.count); onSum /= Double(xs.count)
                        shading = .linearGradient(Gradient(stops: stops), startPoint: CGPoint(x: x0, y: 0), endPoint: CGPoint(x: x1, y: 0))
                    } else {
                        onSum = 1
                        let c = t < w.start ? body : sung
                        shading = .color(c.mix(white, 0.05 * (shimmer - 0.94) / 0.06).color)
                    }
                    var glowA = 0.42 * shimmer
                    if t >= w.start { glowA = 0.42 + 0.48 * (1 - sungMix) }
                    glowA = min(1, glowA + 0.7 * heatSum) * onSum
                    fills.append(Fill(path: path, shading: shading, glow: S, glowAlpha: glowA))
                } else {
                    // Breaking up: letter by letter, a crackle of flashes, then gone.
                    for (k, letter) in w.letters.enumerated() {
                        let b = w.breakAt[k]
                        let d = smoothstep(b, b + Self.dissolve, t)
                        guard d < 0.999 else { continue }
                        // A crackle just before it goes, then a gold-white flash that hands the letter
                        // over to its glitter: quick and bright, so it never lingers as a dim ghost.
                        var a = 1 - d
                        let pre = smoothstep(b - 0.14, b, t)
                        if pre > 0 && t < b { a *= 1 - 0.35 * pre * (1 - flicker(li &* 131 &+ wi, k, 30, 0.55)) / 0.82 }
                        let flash = t >= b ? exp(-(t - b) / 0.06) : 0
                        let ember = colors[GOLD].mix(white, 0.55)
                        let c = sung.mix(ember, min(1, 0.6 * pre + flash)).mix(white, 0.6 * flash)
                        fills.append(Fill(path: letter.path.offsetBy(dx: o.x, dy: o.y), shading: .color(c.alpha(a).color),
                                          glow: t >= b ? colors[GOLD] : S, glowAlpha: 0.45 * a + 0.6 * flash))
                    }
                }
            }
            if any { region = region.union(l.rect.offsetBy(dx: 0, dy: -lift)) }
        }

        // Glow: one blurred layer over the lyric block and the shells bursting around it. The words
        // glow like neon; the young, bright sparks of each shell get a soft halo of their colour.
        if !fills.isEmpty || !glows.isEmpty {
            var area = region
            if !low {
                for gl in glows where gl.glow > 0.08 {
                    let R = gl.reach * 1.25 + fs * 0.6
                    area = area.union(CGRect(x: gl.c.x - R, y: gl.c.y - R, width: R * 2, height: R * 2.3))
                }
            }
            if !area.isNull {
                var bloom = ctx
                bloom.clip(to: Path(area.intersection(CGRect(x: 0, y: 0, width: g.W, height: g.horizon))))
                bloom.blendMode = .plusLighter
                bloom.drawLayer { b in
                    b.addFilter(.blur(radius: fs * (low ? 0.12 : 0.17)))
                    for f in fills where f.glowAlpha > 0.01 {
                        b.fill(f.path, with: .color(f.glow.alpha(min(1, f.glowAlpha)).color))
                    }
                    if !low {
                        for c in 0..<P {
                            for lv in 2..<levels where !halo[c * levels + lv].isEmpty {
                                b.fill(halo[c * levels + lv], with: .color(colors[c].alpha(0.9 * Double(lv + 1) / Double(levels)).color))
                            }
                        }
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

    // MARK: - Backdrop

    struct SkyTint {
        let zenith, mid, low, horizon, cityGlow: RGBA
        let hill, far, near, rim: RGBA
        let waterTop, water, waterDeep: RGBA

        init(_ env: StyleEnvironment) {
            let shadow = env.albumBackground.map { RGBA($0.shadow.r, $0.shadow.g, $0.shadow.b) }
            let surface = env.albumBackground.map { RGBA($0.surface.r, $0.surface.g, $0.surface.b) }
            func tint(_ c: RGBA, _ a: Double) -> RGBA {
                guard let shadow else { return c }
                return c.mix(shadow.mix(RGBA(0, 0, 0), 0.55), a)
            }
            zenith = tint(RGBA(0.008, 0.011, 0.036), 0.35)
            mid = tint(RGBA(0.022, 0.026, 0.078), 0.35)
            low = tint(RGBA(0.060, 0.045, 0.120), 0.3)
            let warm = RGBA(0.20, 0.10, 0.17)
            horizon = surface.map { warm.mix($0.saturated(0.4, value: 0.3), 0.35) } ?? warm
            cityGlow = horizon.mix(RGBA(0.55, 0.30, 0.30), 0.35)
            hill = low.mix(horizon, 0.35).mix(RGBA(0, 0, 0), 0.45)
            far = RGBA(0.040, 0.036, 0.068).mix(hill, 0.3)
            near = RGBA(0.014, 0.013, 0.026)
            rim = horizon.mix(RGBA(1, 0.8, 0.7), 0.25)
            waterTop = horizon.mix(RGBA(0, 0, 0), 0.45)
            water = mid.mix(RGBA(0, 0, 0), 0.35)
            waterDeep = zenith.mix(RGBA(0, 0, 0), 0.4)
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
        if let grad = gradient([tint.zenith, tint.mid, tint.low, tint.horizon], [0, 0.5, 0.82, 1]) {
            cg.drawLinearGradient(grad, start: CGPoint(x: 0, y: g.top - skyH * 0.1), end: CGPoint(x: 0, y: g.horizon),
                                  options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        // City light on the low sky.
        ellipse(cg, center: CGPoint(x: g.W * 0.5, y: g.horizon), rx: g.W * 0.8, ry: skyH * 0.42,
                [tint.cityGlow.alpha(0.55), tint.cityGlow.alpha(0.18), tint.cityGlow.alpha(0)], [0, 0.45, 1])
        var rng = SeededRandom(0x5CA7_7E25)
        let cityMax = g.horizon - g.cityTop
        // Thin cloud banks lit from below.
        for _ in 0..<5 {
            let c = CGPoint(x: rng.range(0.05, 0.95) * g.W, y: g.horizon - cityMax * rng.range(0.9, 2.6))
            let rx = g.W * rng.range(0.12, 0.28), ry = cityMax * rng.range(0.06, 0.14)
            ellipse(cg, center: c, rx: rx, ry: ry, [tint.cityGlow.mix(RGBA(1, 1, 1), 0.1).alpha(0.16), tint.cityGlow.alpha(0)], [0, 1])
        }
        // Stars, thinning toward the glow of the city.
        let su = max(0.35, min(g.W / 1512, g.H / 720))
        let count = Int(min(max(g.W * skyH / 5200, 50), 320))
        for i in 0..<count {
            let y = g.top + (skyH - cityMax * 0.4) * pow(rng.unit(), 1.25)
            let x = rng.unit() * g.W
            let m = rng.unit()
            let fade = 1 - smoothstep(g.top + skyH * 0.55, g.horizon - cityMax * 0.5, y)
            let a = (0.16 + 0.62 * m * m) * (0.25 + 0.75 * fade)
            let r = max(0.42, (0.35 + 0.75 * m * m * m) * su)
            let hue = rng.unit()
            let col = hue < 0.25 ? RGBA(0.78, 0.86, 1.0) : (hue > 0.85 ? RGBA(1.0, 0.88, 0.76) : RGBA(0.96, 0.96, 1.0))
            if m > 0.93 && i % 2 == 0 {
                ellipse(cg, center: CGPoint(x: x, y: y), rx: r * 5, ry: r * 5, [col.alpha(a * 0.35), col.alpha(0)], [0, 1])
            }
            cg.setFillColor(cgc(col.alpha(a)))
            cg.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
        }
    }

    private static func paintCity(_ cg: CGContext, _ g: Geometry, _ tint: SkyTint) {
        let W = g.W, H = g.H, hz = g.horizon
        let cityMax = hz - g.cityTop
        let su = max(0.3, min(W / 1512, H / 720))
        var rng = SeededRandom(0xC17E_5CA9)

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
        if let grad = gradient([tint.hill.mix(tint.horizon, 0.25), tint.hill.mix(RGBA(0, 0, 0), 0.3)], [0, 1]) {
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

        // Distant blocks.
        x = -rng.range(0, 20) * su
        while x < W {
            let w = rng.range(7, 19) * su
            let h = cityMax * rng.range(0.24, 0.5) * (0.75 + 0.45 * profile(x / W))
            cg.setFillColor(cgc(tint.far))
            cg.fill(CGRect(x: x, y: hz - h, width: w, height: h + 2))
            var wy = hz - h + 3 * su
            while wy < hz - 3 * su {
                var wx = x + 1.5 * su
                while wx < x + w - 2 * su {
                    if rng.unit() < 0.07 {
                        cg.setFillColor(cgc((rng.unit() < 0.7 ? warm : cool).alpha(rng.range(0.18, 0.4))))
                        cg.fill(CGRect(x: wx, y: wy, width: 1.3 * su, height: 1.6 * su))
                    }
                    wx += 3 * su
                }
                wy += 3.8 * su
            }
            x += w + (rng.unit() < 0.25 ? rng.range(1, 5) * su : 0)
        }

        // Near skyline.
        var beacons: [CGPoint] = []
        x = -rng.range(0, 30) * su
        while x < W {
            let w = rng.range(16, 50) * su
            let prof = profile((x + w / 2) / W)
            let h = cityMax * (0.2 + 0.72 * prof * rng.range(0.45, 1.0))
            let topY = hz - h
            let shade = rng.range(-0.004, 0.006)
            let body = RGBA(tint.near.r + shade, tint.near.g + shade, tint.near.b + shade * 1.4)
            cg.setFillColor(cgc(body))
            cg.fill(CGRect(x: x, y: topY, width: w, height: h + 2))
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
            cg.setFillColor(cgc(tint.rim.alpha(0.10)))
            cg.fill(CGRect(x: x, y: topY, width: w, height: 0.8 * su))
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
                        cg.setFillColor(cgc(col.alpha(a)))
                        cg.fill(rect)
                        lit.append(Lit(x: rect.midX, y: rect.midY, w: rect.width, h: rect.height, c: col.alpha(a)))
                    }
                }
            }
            x += w + (rng.unit() < 0.3 ? rng.range(1, 8) * su : 0)
        }
        // Red aircraft lights on the tallest towers.
        for b in beacons {
            ellipse(cg, center: b, rx: 4 * su, ry: 4 * su, [RGBA(1, 0.2, 0.15, 0.4), RGBA(1, 0.2, 0.15, 0)], [0, 1])
            cg.setFillColor(cgc(RGBA(1, 0.3, 0.25, 0.9)))
            cg.fillEllipse(in: CGRect(x: b.x - 1.1 * su, y: b.y - 1.1 * su, width: 2.2 * su, height: 2.2 * su))
        }

        // Water.
        let water = CGRect(x: 0, y: hz, width: W, height: H - hz)
        if let grad = gradient([tint.waterTop, tint.water, tint.waterDeep], [0, 0.35, 1]) {
            cg.saveGState()
            cg.clip(to: water)
            cg.drawLinearGradient(grad, start: CGPoint(x: 0, y: hz), end: CGPoint(x: 0, y: H), options: [])
            cg.restoreGState()
        }
        let depth = max(H - hz, 1)
        // Reflected windows: broken vertical shimmer.
        for l in lit {
            let ry = hz + (hz - l.y) * 0.9
            guard ry < H - 1 else { continue }
            let k = 1 - (ry - hz) / depth
            for j in 0..<2 {
                let jy = ry + Double(j) * 2.2 * su + rng.range(-0.6, 0.6) * su
                let jx = l.x + rng.range(-1.2, 1.2) * su
                cg.setFillColor(cgc(l.c.alpha(l.c.a * 0.30 * k)))
                cg.fill(CGRect(x: jx - l.w * 0.7, y: jy, width: l.w * 1.4, height: 0.9 * su))
            }
        }
        // Ripples catching the sky.
        for _ in 0..<Int(70 * su + 20) {
            let ry = hz + depth * pow(rng.unit(), 1.6)
            let len = rng.range(10, 90) * su * (0.6 + (ry - hz) / depth)
            let rx = rng.unit() * W
            cg.setFillColor(cgc(tint.cityGlow.alpha(rng.range(0.04, 0.10) * (1 - 0.6 * (ry - hz) / depth))))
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
    }
}
