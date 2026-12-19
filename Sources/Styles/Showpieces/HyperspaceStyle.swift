import SwiftUI
import AppKit

/// Hyperspace: a jump through hyperspace.
///
/// The camera flies down the axis of a deep 3D starfield. Every star is a point light with a
/// colour temperature, and the shutter turns its path over the exposure into a motion-blurred
/// streak: faint and thin at the tail, brightest and widest at the head, with a hot white core and
/// a bloom. The ship's speed is one curve of song time, built in `prepare`: it surges on every
/// sung word and lunges into a jump on every new line (a stretch, a flash and a shock ring), then
/// eases back to cruise. Star, gas, cloud and dust positions all come from the integral of that
/// curve, so streak lengths and motion always agree. At high warp the light Doppler-shifts (blue
/// ahead, red toward the edges) and a vortex of glowing gas forms around the axis; nebula clouds
/// and dust slide past with parallax. A lens adds bloom, a chromatic fringe toward the edges and a
/// vignette. The sung word flies in out of the tunnel's throat, rides the centre lit by the scene
/// and is passed on the way out. Every random value is seeded in `prepare`.
struct HyperspaceStyle: LyricStyle {
    struct Word: Sendable {
        let text: String
        let start: Double
        let end: Double
        let enterStart: Double
        let enterDur: Double
        let exitStart: Double
        let exitDur: Double
        let turnDir: Double
        let fit: Double
        let width: Double
    }

    /// A star in world space: (x, y) across the flight axis; depth comes from `phase` and the
    /// distance flown.
    struct Star: Sendable {
        let x: Double
        let y: Double
        let phase: Double
        let kelvin: Double
        let lum: Double
        let size: Double
    }

    /// A strand of the warp tunnel's gas: clumps that ride a helix around the axis.
    struct Filament: Sendable {
        let angle: Double
        let radius: Double
        let width: Double
        let length: Double
        let phases: [Double]
        let tint: Int
    }

    struct Puff: Sendable {
        let dx: Double
        let dy: Double
        let dz: Double
        let radius: Double
        let alpha: Double
        let tint: Int
        let dark: Bool
    }

    /// A nebula cloud off the axis: emission puffs and a few dark dust puffs.
    struct Cloud: Sendable {
        let x: Double
        let y: Double
        let phase: Double
        let puffs: [Puff]
    }

    /// Dust close to the lens.
    struct Mote: Sendable {
        let x: Double
        let y: Double
        let phase: Double
        let size: Double
    }

    /// The background sky, at infinity: it only turns with the camera.
    struct FarStar: Sendable {
        let x: Double
        let y: Double
        let size: Double
        let alpha: Double
        let kelvin: Double
    }

    /// The ship's speed (world units per second) and the distance flown, tabulated at `rate` Hz
    /// from `t0`. Distance between samples is a cubic Hermite of both, so motion is smooth.
    struct Flight: Sendable {
        let t0: Double
        let rate: Double
        let cruise: Double
        let peak: Double
        let v: [Double]
        let d: [Double]

        func velocity(_ t: Double) -> Double {
            let x = (t - t0) * rate
            guard x > 0 else { return v.first ?? cruise }
            let i = Int(x)
            guard i + 1 < v.count else { return v.last ?? cruise }
            let f = x - Double(i)
            return v[i] + (v[i + 1] - v[i]) * f
        }

        func distance(_ t: Double) -> Double {
            let x = (t - t0) * rate
            guard let first = d.first, let last = d.last else { return t * cruise }
            if x <= 0 { return first + (t - t0) * cruise }
            let i = Int(x)
            if i + 1 >= d.count { return last + (t - t0 - Double(d.count - 1) / rate) * cruise }
            let s = x - Double(i), h = 1 / rate
            let s2 = s * s, s3 = s2 * s
            return (2 * s3 - 3 * s2 + 1) * d[i] + (s3 - 2 * s2 + s) * h * v[i]
                + (-2 * s3 + 3 * s2) * d[i + 1] + (s3 - s2) * h * v[i + 1]
        }

        /// 0 at cruise, 1 at the height of a jump.
        func warp(_ t: Double) -> Double { clamp01((velocity(t) - cruise) / max(peak, 0.01)) }
    }

    struct Prepared: Sendable {
        let words: [Word]
        let jumps: [Double]
        let stars: [Star]
        let filaments: [Filament]
        let clouds: [Cloud]
        let motes: [Mote]
        let far: [FarStar]
        let flight: Flight
        let font: Font
        let fontSize: Double
        let unit: Double
        let width: Double
        let height: Double
        let duration: Double
        let seed: UInt64
    }

    static let zNear = 0.06
    static let zFar = 26.0
    static let cloudDepth = 64.0
    static let moteDepth = 3.6

    // MARK: - Preparation

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let unit = max(min(W / 1512, H / 560, Double(env.maxContentScale)), 0.18)
        let fullBoost = env.surface == .fullScreen ? 1.22 : 1.0
        let fontSize = max(18, min(W * 0.17, H * 0.22, 118 * unit * Double(env.sizeScale) * fullBoost))
        let ns = env.font.nsFont(size: CGFloat(fontSize))
        let font = Font(ns as CTFont)
        let reduce = env.reduceMotion

        var raw: [(text: String, start: Double, end: Double, first: Bool)] = []
        for line in tl.lines {
            if line.words.isEmpty {
                let text = line.displayText
                guard !text.isEmpty else { continue }
                raw.append((text, line.start, max(line.end, line.start + 0.65), true))
            } else {
                var first = true
                for word in line.words {
                    let text = word.display.isEmpty ? word.text.trimmingCharacters(in: .whitespaces) : word.display
                    guard !text.isEmpty else { continue }
                    raw.append((text, word.start, max(word.end, word.start + 0.20), first))
                    first = false
                }
            }
        }
        raw.sort { $0.start < $1.start }

        // Timed transitions: the held word owns the centre. The gap between word end and next
        // start is split between the old word leaving and the new one arriving, so two titles
        // never sit on top of each other and there is no blank beat between quick words.
        let n = raw.count
        var outStarts = [Double](repeating: 0, count: n)
        var outDurs = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let item = raw[i]
            if i + 1 < n {
                let nextStart = raw[i + 1].start
                let gapNext = max(nextStart - item.end, 0)
                if gapNext >= 0.32 {
                    outDurs[i] = 0.20
                    outStarts[i] = item.end + 0.06
                } else {
                    let d = min(0.16, max(0.06, 0.05 + gapNext * 0.35))
                    outDurs[i] = d
                    outStarts[i] = min(item.end + 0.04, max(item.start + 0.06, nextStart - 0.06 - d))
                }
            } else {
                outDurs[i] = 0.24
                outStarts[i] = item.end + 0.08
            }
        }

        var words: [Word] = []
        words.reserveCapacity(n)
        for (i, item) in raw.enumerated() {
            let gapPrev = i == 0 ? max(item.start, 0.40) : max(item.start - raw[i - 1].end, 0)
            let naturalLead = min(0.28, max(0.06, min(gapPrev, 0.60) * 0.48))
            var enterStart = item.start - naturalLead
            if i > 0 {
                // Begin arriving exactly as the previous word finishes leaving.
                enterStart = max(enterStart, outStarts[i - 1] + outDurs[i - 1])
            }
            enterStart = min(enterStart, item.start - 0.05)
            let enterDur = min(0.24, max(0.05, item.start - enterStart))
            let width = Double(measure(item.text, ns).width)
            let fit = min(1, (W * 0.82) / max(width, 1))
            let dir = (i % 2 == 0 ? 1.0 : -1.0) * (i % 4 < 2 ? 1.0 : 0.78)
            words.append(Word(text: item.text, start: item.start, end: item.end,
                              enterStart: enterStart, enterDur: enterDur,
                              exitStart: outStarts[i], exitDur: outDurs[i],
                              turnDir: dir, fit: fit, width: width))
        }
        let jumps = raw.filter(\.first).map(\.start)

        // The flight: cruise, a surge on every word, a jump on every line. Tabulated once.
        let cruise = reduce ? 0.55 : 2.3
        let wordKick = reduce ? 0.0 : 5.2
        let jumpKick = reduce ? 1.0 : 40.0
        let rate = 120.0
        let t0 = min(0, (raw.first?.start ?? 0) - 2) - 1
        let t1 = max(tl.duration, raw.last?.end ?? 0) + 9
        let count = Int(((t1 - t0) * rate).rounded(.up)) + 2
        var vel = [Double](repeating: cruise, count: count)
        func kick(_ at: Double, from a0: Double, to a1: Double, _ k: (Double) -> Double) {
            let i0 = max(0, Int(((at + a0 - t0) * rate).rounded(.down)))
            let i1 = min(count - 1, Int(((at + a1 - t0) * rate).rounded(.up)))
            guard i0 <= i1 else { return }
            for i in i0...i1 { vel[i] += k(t0 + Double(i) / rate - at) }
        }
        if wordKick > 0 {
            for item in raw where !item.first {
                kick(item.start, from: 0, to: 3.4) { a in wordKick * Self.wordSurge(a) }
            }
        }
        for j in jumps { kick(j, from: -0.8, to: 8.5) { a in jumpKick * Self.jumpSurge(a) } }
        var dist = [Double](repeating: 0, count: count)
        for i in 1..<count { dist[i] = dist[i - 1] + (vel[i - 1] + vel[i]) * 0.5 / rate }
        let flight = Flight(t0: t0, rate: rate, cruise: cruise, peak: jumpKick * 0.80, v: vel, d: dist)

        var rng = SeededRandom(env.seed, 0x48595045)
        // Star count follows the canvas area (a phone gets fewer than a full-screen Mac).
        var starCount = Int(min(980, max(240, W * H / 1250)))
        if env.lowPower { starCount = starCount * 11 / 20 }
        if reduce { starCount = starCount * 3 / 5 }
        let stars = (0..<starCount).map { _ -> Star in
            let a = rng.range(0, 2 * .pi)
            let r = 0.24 + 2.9 * sqrt(rng.unit())
            // Hot stars are rarer than cool ones; bright ones rarer than faint ones.
            let kelvin = 2800 * pow(26000.0 / 2800, pow(rng.unit(), 1.35))
            return Star(x: cos(a) * r, y: sin(a) * r, phase: rng.unit(), kelvin: kelvin,
                        lum: 0.22 + 1.05 * pow(rng.unit(), 2.6), size: rng.range(0.55, 1.45))
        }

        let filamentCount = reduce || env.lowPower ? 40 : 84
        let filaments = (0..<filamentCount).map { k -> Filament in
            Filament(angle: 2 * .pi * Double(k) / Double(max(filamentCount, 1)) + rng.range(-0.05, 0.05),
                     radius: 0.85 + 1.9 * pow(rng.unit(), 0.8), width: 0.010 + 0.034 * pow(rng.unit(), 1.8),
                     length: 2.5 + 7.0 * rng.unit(), phases: [rng.unit(), rng.unit(), rng.unit()],
                     tint: k % 3)
        }

        let cloudCount = env.lowPower || reduce ? 4 : 7
        let clouds = (0..<cloudCount).map { k -> Cloud in
            let a = 2 * .pi * (Double(k) + rng.range(0.1, 0.9)) / Double(cloudCount)
            let r = rng.range(3.4, 8.5)
            let puffCount = 6 + Int(rng.unit() * 3)
            let tintBase = k % 3
            let puffs = (0..<puffCount).map { i -> Puff in
                let dark = i >= puffCount - 2 && rng.unit() < 0.7
                return Puff(dx: rng.range(-1.8, 1.8), dy: rng.range(-1.4, 1.4), dz: rng.range(-1.5, 1.5),
                            radius: rng.range(1.1, 2.8), alpha: dark ? rng.range(0.22, 0.42) : rng.range(0.05, 0.12),
                            tint: (tintBase + (rng.unit() < 0.3 ? 1 : 0)) % 3, dark: dark)
            }
            return Cloud(x: cos(a) * r, y: sin(a) * r * 0.8, phase: rng.unit(), puffs: puffs)
        }

        let moteCount = reduce ? 8 : (env.lowPower ? 12 : 26)
        let motes = (0..<moteCount).map { _ -> Mote in
            let a = rng.range(0, 2 * .pi), r = 0.05 + 0.42 * sqrt(rng.unit())
            return Mote(x: cos(a) * r, y: sin(a) * r, phase: rng.unit(), size: rng.range(0.6, 1.4))
        }

        let farCount = Int(min(420, max(120, W * H / 3600))) * (env.lowPower ? 1 : 1)
        let far = (0..<farCount).map { _ -> FarStar in
            FarStar(x: rng.range(-0.62, 0.62), y: rng.range(-0.62, 0.62), size: 0.35 + 0.9 * pow(rng.unit(), 3),
                    alpha: 0.10 + 0.42 * pow(rng.unit(), 2.2), kelvin: 3200 * pow(18000.0 / 3200, rng.unit()))
        }

        return Prepared(words: words, jumps: jumps, stars: stars, filaments: filaments, clouds: clouds,
                        motes: motes, far: far, flight: flight, font: font, fontSize: fontSize, unit: unit,
                        width: W, height: H, duration: max(tl.duration, 1), seed: env.seed)
    }

    /// Speed added by a sung word, `a` seconds after it starts (peak ~0.8 at 0.13 s).
    static func wordSurge(_ a: Double) -> Double {
        guard a > 0 else { return 0 }
        return (1 - exp(-a / 0.045)) * exp(-a / 0.36)
    }

    /// Speed added by a jump (a new line): the stars stretch for half a second, then the ship
    /// lunges and slowly settles back to cruise.
    static func jumpSurge(_ a: Double) -> Double {
        let pre = 0.30 * smoothstep(-0.65, 0, a) * (a > 0 ? exp(-a / 0.18) : 1)
        guard a > 0 else { return pre }
        return pre + (1 - exp(-a / 0.05)) * exp(-a / 1.0)
    }

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas { ctx, size in
            draw(p, t: t, env: env, ctx: &ctx, size: size)
        }
        .clipped()
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        guard let first = p.words.first, let last = p.words.last else { return .idle(until: nil) }
        let start = first.enterStart - 0.06
        let end = last.exitStart + last.exitDur + 0.34
        if t < start { return .idle(until: start) }
        if t > end { return .idle(until: nil) }
        if env.reduceMotion { return .animating(fps: 30) }
        return .animating(fps: env.lowPower ? 60 : 120)
    }

    // MARK: - Camera

    private struct Camera {
        let cx, cy, focal, stretchX: Double
        let cr, sr, cyaw, syaw, cp, sp: Double

        init(cx: Double, cy: Double, focal: Double, roll: Double, yaw: Double, pitch: Double, stretchX: Double) {
            self.cx = cx; self.cy = cy; self.focal = focal; self.stretchX = stretchX
            cr = cos(roll); sr = sin(roll); cyaw = cos(yaw); syaw = sin(yaw); cp = cos(pitch); sp = sin(pitch)
        }

        /// Screen position and camera-space depth of a world point, or nil behind the lens.
        @inline(__always)
        func project(_ x: Double, _ y: Double, _ z: Double) -> (x: Double, y: Double, z: Double)? {
            let xr = x * cr - y * sr
            let yr = x * sr + y * cr
            let x1 = xr * cyaw + z * syaw
            let z1 = -xr * syaw + z * cyaw
            let y2 = yr * cp - z1 * sp
            let z2 = yr * sp + z1 * cp
            guard z2 > 0.02 else { return nil }
            let s = focal / z2
            return (cx + x1 * s * stretchX, cy + y2 * s, z2)
        }

        /// Where the flight axis meets infinity.
        var vanishing: CGPoint {
            let z = 1e4
            let x1 = z * syaw, z1 = z * cyaw
            let y2 = -z1 * sp, z2 = z1 * cp
            let s = focal / z2
            return CGPoint(x: cx + x1 * s * stretchX, y: cy + y2 * s)
        }
    }

    private static func frac(_ x: Double) -> Double { x - floor(x) }
    private static func easeOutCubic(_ x: Double) -> Double { let u = 1 - clamp01(x); return 1 - u * u * u }
    private static func easeInOutCubic(_ x: Double) -> Double {
        let u = clamp01(x)
        return u < 0.5 ? 4 * u * u * u : 1 - pow(-2 * u + 2, 3) / 2
    }
    private static func easeOutBack(_ x: Double) -> Double {
        let u = clamp01(x); let s = 1.12
        let v = u - 1
        return 1 + v * v * ((s + 1) * v + s)
    }

    /// Word-start energy and the current turn balance. Pure function of `t`.
    private static func state(at t: Double, p: Prepared) -> (pulse: Double, turn: Double) {
        var pulse = 0.0, turn = 0.0
        for w in p.words {
            let exitEnd = w.exitStart + w.exitDur
            guard t >= w.enterStart - 0.12, t <= exitEnd + 0.5 else { continue }
            let enter = clamp01((t - w.enterStart) / max(w.enterDur, 0.05))
            let exit = clamp01((t - w.exitStart) / max(w.exitDur, 0.05))
            let residual = 1 - easeOutCubic(enter)
            turn += w.turnDir * (0.90 * residual - 0.46 * easeInOutCubic(exit))
            let age = t - w.start
            if age > -0.08, age < 1.5 {
                pulse += Attack.light(age, tau: 0.065) * exp(-max(age, 0) / 0.42)
            }
        }
        return (min(pulse, 1.8), min(max(turn, -1), 1))
    }

    /// The jump flash (0...~0.8) and the camera's shake envelope at t.
    private static func jumpLight(at t: Double, p: Prepared) -> (flash: Double, shake: Double) {
        var flash = 0.0, shake = 0.0
        for j in p.jumps {
            let a = t - j
            guard a > 0, a < 2.5 else { continue }
            flash += Attack.light(a, tau: 0.022) * exp(-a / 0.15)
            shake += smoothstep(0, 0.03, a) * exp(-a / 0.32)
        }
        return (min(flash, 1), min(shake, 1))
    }

    private static func camera(at t: Double, p: Prepared, env: StyleEnvironment, turn: Double, shake: Double) -> Camera {
        let motion = env.reduceMotion ? 0.22 : 1.0
        let W = p.width, H = p.height
        let jolt = env.reduceMotion ? 0 : shake
        let nx = (valueNoise(t * 31, seed: p.seed) - 0.5) * 2, ny = (valueNoise(t * 29 + 40, seed: p.seed) - 0.5) * 2
        let roll = (sin(t * 0.23) * 0.034 + sin(t * 0.57 + 0.8) * 0.010 + turn * 0.045) * motion
            + jolt * 0.010 * (valueNoise(t * 23 + 80, seed: p.seed) - 0.5)
        let yaw = (sin(t * 0.19 + 1.3) * 0.028 - turn * 0.020) * motion
        let pitch = cos(t * 0.17 + 0.4) * 0.018 * motion
        let top = Double(env.topInset)
        let u = p.unit
        let cx = W * 0.5 + sin(t * 0.16) * W * 0.006 * motion + nx * jolt * 4.5 * u
        let cy = top + (H - top) * 0.50 + cos(t * 0.21) * H * 0.006 * motion + ny * jolt * 3.5 * u
        let focal = min(W, H) * (env.surface == .fullScreen ? 0.64 : 0.58)
        let stretchX = min(1.46, max(1.0, (W / max(H, 1)) / 2.2))
        return Camera(cx: cx, cy: cy, focal: focal, roll: roll, yaw: yaw, pitch: pitch, stretchX: stretchX)
    }

    // MARK: - Light

    /// sRGB colour of a black body at `kelvin` (Charity's table, interpolated in log T).
    private static let blackbodyTable: [(Double, RGBA)] = [
        (1500, RGBA(1.00, 0.43, 0.00)), (2000, RGBA(1.00, 0.54, 0.07)), (2500, RGBA(1.00, 0.62, 0.27)),
        (3000, RGBA(1.00, 0.69, 0.43)), (3500, RGBA(1.00, 0.76, 0.55)), (4000, RGBA(1.00, 0.81, 0.65)),
        (5000, RGBA(1.00, 0.89, 0.81)), (6000, RGBA(1.00, 0.96, 0.93)), (6600, RGBA(1.00, 1.00, 1.00)),
        (8000, RGBA(0.89, 0.91, 1.00)), (10000, RGBA(0.80, 0.86, 1.00)), (15000, RGBA(0.70, 0.80, 1.00)),
        (25000, RGBA(0.64, 0.76, 1.00)), (40000, RGBA(0.61, 0.74, 1.00)),
    ]

    static func blackbody(_ kelvin: Double) -> RGBA {
        let table = blackbodyTable
        let k = min(max(kelvin, table[0].0), table[table.count - 1].0)
        var i = 0
        while i + 2 < table.count, table[i + 1].0 < k { i += 1 }
        let (k0, c0) = table[i], (k1, c1) = table[i + 1]
        let f = clamp01(log(k / k0) / log(k1 / k0))
        return c0.mix(c1, f)
    }

    /// A star's colour seen through the shift: past the table's ends the hue keeps going (ice blue
    /// ahead, deep red at the edges) so the Doppler shift reads at warp.
    static func starColor(_ kelvin: Double, shift: Double) -> RGBA {
        let k = kelvin * shift
        var c = blackbody(k)
        if shift > 1 { c = c.mix(RGBA(0.42, 0.60, 1.00), clamp01((shift - 1) * 0.75)) }
        if shift < 1 { c = c.mix(RGBA(1.00, 0.30, 0.16), clamp01((1 - shift) * 0.9)) }
        return c
    }

    /// Scene colours: deep space, the gas of the tunnel and the nebulae, folded toward the album.
    private struct Palette {
        let deepA, deepB, deepC: RGBA
        let gas: [RGBA]
        let nebula: [RGBA]
        let throat: RGBA
        let flash: RGBA
        let glow: RGBA

        init(_ env: StyleEnvironment) {
            let hot = env.colors.highlight.alpha(1)
            let album = env.albumBackground
            let ice = RGBA(0.56, 0.78, 1.0)
            let light = album?.light ?? ice
            let shadow = album?.shadow ?? RGBA(0.012, 0.016, 0.040)
            let surface = album?.surface ?? RGBA(0.05, 0.07, 0.18)
            let k = album == nil ? 0.0 : 1.0
            deepA = RGBA(0.006, 0.008, 0.022).mix(shadow, 0.22 * k)
            deepB = RGBA(0.020, 0.016, 0.055).mix(surface, 0.16 * k + 0.05)
            deepC = RGBA(0.004, 0.010, 0.026).mix(shadow, 0.20 * k)
            // Gas: blue-white plasma with a cyan and a violet strand, leaning toward the album light.
            // (Mixing toward a saturated album light, so a warm cover gives amber gas, not grey.)
            let vivid = light.saturated(0.55, value: 1), vividHot = hot.saturated(0.55, value: 1)
            gas = [RGBA(0.46, 0.68, 1.00).mix(vivid, 0.82 * k),
                   RGBA(0.36, 0.86, 1.00).mix(vivid, 0.55 * k),
                   RGBA(0.54, 0.50, 1.00).mix(vividHot, 0.72 * k)]
            // Emission nebulae: hydrogen rose, oxygen teal, reflection blue (album-tinted).
            nebula = [RGBA(0.95, 0.32, 0.55).mix(hot, 0.45 * k),
                      RGBA(0.22, 0.72, 0.82).mix(light, 0.40 * k),
                      RGBA(0.40, 0.42, 1.00).mix(surface.saturated(0.5, value: 0.9), 0.40 * k)]
            throat = RGBA(0.70, 0.84, 1.00).mix(light, 0.25 * k)
            flash = RGBA(0.86, 0.93, 1.00).mix(light, 0.12 * k)
            glow = hot.mix(ice, album == nil ? 0.75 : 0.35).mix(RGBA(1, 1, 1), 0.25)
        }
    }

    // MARK: - Drawing

    @MainActor
    private func draw(_ p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext, size: CGSize) {
        let W = Double(size.width), H = Double(size.height)
        guard W > 1, H > 1 else { return }
        let rect = CGRect(x: 0, y: 0, width: W, height: H)
        let reduce = env.reduceMotion
        let pal = Palette(env)

        let (lyricPulse, turn) = Self.state(at: t, p: p)
        let dyn = env.dynamics
        let pulse = dyn.map { min(1.4, lyricPulse * 0.7 + $0.hit * 0.6 + $0.bass * 0.25) } ?? lyricPulse
        let (flashRaw, shake) = Self.jumpLight(at: t, p: p)
        let flash = reduce ? 0 : flashRaw
        let cam = Self.camera(at: t, p: p, env: env, turn: turn, shake: shake)
        let vp = cam.vanishing
        let flightWarp = p.flight.warp(t)
        let dist = p.flight.distance(t)
        let speed = p.flight.velocity(t)
        // Reduce Motion keeps the look of warp as a long exposure of a slow, steady flight.
        let warp = reduce ? 0.26 + 0.20 * flightWarp : flightWarp
        let hit = dyn?.hit ?? 0
        let dz = reduce ? 1.3 + 0.9 * flightWarp : min(11.5, speed * (0.040 + 0.16 * pow(warp, 1.2) + 0.02 * hit))

        // 1. Deep space.
        ctx.fill(Path(rect), with: .linearGradient(
            Gradient(colors: [pal.deepA.color, pal.deepB.color, pal.deepC.color]),
            startPoint: CGPoint(x: W * 0.1, y: 0), endPoint: CGPoint(x: W * 0.9, y: H)))
        drawSky(p, cam: cam, t: t, env: env, pal: pal, warp: warp, ctx: &ctx)

        // 2. Nebula clouds sliding past.
        drawClouds(p, cam: cam, env: env, pal: pal, dist: dist, warp: warp, ctx: &ctx)

        // 3. The throat: light gathering where the axis meets infinity.
        let minDim = min(W, H), maxDim = max(W, H)
        ctx.blendMode = .plusLighter
        let throatR = minDim * (0.34 + 0.22 * warp)
        ctx.fill(FX.circle(vp, throatR * 1.9), with: .radialGradient(
            Gradient(stops: [.init(color: pal.throat.alpha(0.05 + 0.20 * warp + 0.05 * min(pulse, 1)).color, location: 0),
                             .init(color: pal.throat.alpha(0.025 + 0.08 * warp).color, location: 0.35),
                             .init(color: .clear, location: 1)]),
            center: vp, startRadius: 0, endRadius: throatR * 1.9))

        // 4. The tunnel of gas at warp.
        if warp > 0.02, !p.filaments.isEmpty {
            drawTunnel(p, cam: cam, t: t, env: env, pal: pal, dist: dist, warp: warp, vp: vp, ctx: &ctx)
        }

        // 5. Stars.
        drawStars(p, cam: cam, env: env, warp: warp, dz: dz, dist: dist, vp: vp, ctx: &ctx)

        // 6. The jump: a flash from the throat, a shock ring and an anamorphic lens streak.
        drawJump(p, t: t, env: env, pal: pal, vp: vp, flash: flash, ctx: &ctx)
        ctx.blendMode = .normal

        // 7. The word.
        drawWords(p, t: t, env: env, pal: pal, center: CGPoint(x: W / 2, y: Double(env.topInset) + (H - Double(env.topInset)) * 0.5),
                  pulse: pulse, flash: flash, warp: warp, ctx: &ctx)

        // 8. Dust right at the lens, in front of everything.
        ctx.blendMode = .plusLighter
        drawMotes(p, cam: cam, env: env, pal: pal, dist: dist, dz: dz, warp: warp, ctx: &ctx)
        ctx.blendMode = .normal

        // 9. Lens vignette (natural cos^4 falloff plus a darker rim).
        ctx.fill(Path(rect), with: .radialGradient(
            Gradient(stops: [.init(color: .clear, location: 0), .init(color: .clear, location: 0.42),
                             .init(color: RGBA(0, 0, 0, 0.26).color, location: 0.72),
                             .init(color: RGBA(0, 0, 0, 0.62).color, location: 1)]),
            center: CGPoint(x: W / 2, y: H / 2), startRadius: 0, endRadius: hypot(W, H) * 0.56))
        let _ = maxDim
    }

    // MARK: - Sky (background at infinity)

    @MainActor
    private func drawSky(_ p: Prepared, cam: Camera, t: Double, env: StyleEnvironment, pal: Palette, warp: Double,
                         ctx: inout GraphicsContext) {
        let W = p.width, H = p.height, u = p.unit
        let minDim = min(W, H)
        // Far nebula veils: huge, faint, barely moving.
        for i in 0..<3 {
            let ph = Double(i) * 2.1 + t * 0.010
            let c = CGPoint(x: W * (0.5 + 0.30 * cos(ph + 0.4)) + cam.syaw * cam.focal * 2,
                            y: H * (0.5 + 0.26 * sin(ph * 0.9 + 1.1)) - cam.sp * cam.focal * 2)
            let r = max(W, H) * (0.46 + 0.10 * Double(i))
            let tint = pal.nebula[(i + 1) % 3]
            ctx.fill(FX.circle(c, r), with: .radialGradient(
                Gradient(colors: [tint.alpha(0.050).color, tint.alpha(0.014).color, .clear]),
                center: c, startRadius: 0, endRadius: r))
        }
        // The background stars: they only turn with the camera, and fade as the warp light grows.
        let fade = 1 - 0.55 * warp
        guard fade > 0.02 else { return }
        var paths = [Path](repeating: Path(), count: 6)
        let cr = cam.cr, sr = cam.sr
        let ox = cam.cx + cam.syaw * cam.focal * cam.stretchX, oy = cam.cy - cam.sp * cam.focal
        for s in p.far {
            let x0 = s.x * minDim * 2.2, y0 = s.y * minDim * 2.2
            let x = ox + (x0 * cr - y0 * sr) * cam.stretchX, y = oy + x0 * sr + y0 * cr
            guard x > -4, x < W + 4, y > -4, y < H + 4 else { continue }
            let r = s.size * max(u, 0.55)
            let bucket = (s.kelvin < 4500 ? 0 : (s.kelvin < 8000 ? 1 : 2)) + (s.alpha > 0.3 ? 3 : 0)
            paths[bucket].addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
        }
        let cols = [Self.blackbody(3600), Self.blackbody(6000), Self.blackbody(12000)]
        for b in 0..<6 {
            ctx.fill(paths[b], with: .color(cols[b % 3].alpha((b >= 3 ? 0.55 : 0.24) * fade).color))
        }
    }

    // MARK: - Nebula clouds

    @MainActor
    private func drawClouds(_ p: Prepared, cam: Camera, env: StyleEnvironment, pal: Palette, dist: Double, warp: Double,
                            ctx: inout GraphicsContext) {
        let L = Self.cloudDepth
        let maxR = max(p.width, p.height) * 1.3
        for c in p.clouds {
            let zc = 1.0 + L * Self.frac(c.phase - dist / L)
            for pass in 0..<2 {
                ctx.blendMode = pass == 0 ? .plusLighter : .normal
                for puff in c.puffs where puff.dark == (pass == 1) {
                    let z = zc + puff.dz
                    guard z > 0.5, let q = cam.project(c.x + puff.dx, c.y + puff.dy, z) else { continue }
                    let r = min(maxR, puff.radius * cam.focal / q.z)
                    let fade = smoothstep(L + 1, L * 0.62, z) * smoothstep(1.0, 5.5, z)
                    let a = puff.alpha * fade * (puff.dark ? 1 : 1 + 0.8 * warp)
                    guard a > 0.004, q.x + r * cam.stretchX > 0, q.x - r * cam.stretchX < p.width,
                          q.y + r > 0, q.y - r < p.height else { continue }
                    var l = ctx
                    l.translateBy(x: q.x, y: q.y)
                    l.scaleBy(x: cam.stretchX, y: 1)
                    let col = puff.dark ? RGBA(0.003, 0.004, 0.010) : pal.nebula[puff.tint]
                    l.fill(FX.circle(.zero, r), with: .radialGradient(
                        Gradient(colors: [col.alpha(a).color, col.alpha(a * 0.45).color, .clear]),
                        center: .zero, startRadius: 0, endRadius: r))
                }
            }
        }
        ctx.blendMode = .normal
    }

    // MARK: - Warp tunnel gas

    @MainActor
    private func drawTunnel(_ p: Prepared, cam: Camera, t: Double, env: StyleEnvironment, pal: Palette,
                            dist: Double, warp: Double, vp: CGPoint, ctx: inout GraphicsContext) {
        let level = smoothstep(0.03, 0.55, warp) * (env.reduceMotion ? 0.55 : 1)
        guard level > 0.004 else { return }
        let W = p.width, H = p.height
        let minDim = min(W, H), maxDim = max(W, H)
        let zFar = Self.zFar, zMin = 0.9
        // Three nested widths per strand approximate a soft (Gaussian) cross-section without a blur.
        let widths: [Double] = env.lowPower ? [1.0, 2.4] : [1.0, 2.0, 3.6]
        let weights: [Double] = env.lowPower ? [1.0, 0.30] : [1.0, 0.34, 0.13]
        // [tint * 2 + bright][width]: one strand in three burns brighter.
        var paths = [[Path]](repeating: [Path](repeating: Path(), count: widths.count), count: 6)
        let spin = t * 0.10
        let steps = 7
        var px = [Double](repeating: 0, count: steps), py = px, hw = px, nx = px, ny = px
        for (fi, f) in p.filaments.enumerated() {
            let span = zFar - zMin + f.length
            for (pi, ph) in f.phases.enumerated() {
                let group = f.tint * 2 + ((fi * 7 + pi * 5) % 3 == 0 ? 1 : 0)
                let head = zMin - f.length + span * Self.frac(ph - dist / span)
                let za = max(zMin, head), zb = min(zFar, head + f.length)
                guard zb - za > 0.08 else { continue }
                var ok = true
                for k in 0..<steps {
                    let s = Double(k) / Double(steps - 1)
                    let z = za * pow(zb / za, s)
                    let a = f.angle + 0.065 * z + spin
                    guard let q = cam.project(cos(a) * f.radius, sin(a) * f.radius, z) else { ok = false; break }
                    px[k] = q.x; py[k] = q.y
                    // A clump of gas: thin at both tips, widest just behind its near end.
                    let taper = pow(sin(.pi * min(1, 0.10 + s * 0.90)), 0.8)
                    hw[k] = min(6.5, f.width * cam.focal / q.z) * taper
                }
                guard ok else { continue }
                for k in 0..<steps {
                    let a = max(0, k - 1), b = min(steps - 1, k + 1)
                    let dx = px[b] - px[a], dy = py[b] - py[a]
                    let len = max(hypot(dx, dy), 0.001)
                    nx[k] = -dy / len; ny[k] = dx / len
                }
                for (wi, wk) in widths.enumerated() {
                    var ribbon = Path()
                    ribbon.move(to: CGPoint(x: px[0] + nx[0] * hw[0] * wk, y: py[0] + ny[0] * hw[0] * wk))
                    for k in 1..<steps { ribbon.addLine(to: CGPoint(x: px[k] + nx[k] * hw[k] * wk, y: py[k] + ny[k] * hw[k] * wk)) }
                    for k in stride(from: steps - 1, through: 0, by: -1) {
                        ribbon.addLine(to: CGPoint(x: px[k] - nx[k] * hw[k] * wk, y: py[k] - ny[k] * hw[k] * wk))
                    }
                    ribbon.closeSubpath()
                    paths[group][wi].addPath(ribbon)
                }
            }
        }
        let reach = maxDim * 0.72
        // The gas Doppler-shifts like the stars: blue-white where it lies ahead (near the axis on
        // screen), its own colour at mid-range, toward red where it streams past at the edges.
        let blueShift = RGBA(0.62, 0.80, 1.00), redShift = RGBA(1.00, 0.36, 0.42)
        func shading(_ c: RGBA, _ a: Double) -> GraphicsContext.Shading {
            let inner = c.mix(blueShift, 0.55 * warp), outer = c.mix(redShift, 0.45 * warp)
            return .radialGradient(Gradient(stops: [
                .init(color: inner.alpha(0).color, location: 0),
                .init(color: inner.alpha(0).color, location: minDim * 0.06 / reach),
                .init(color: inner.alpha(a * 0.85).color, location: minDim * 0.26 / reach),
                .init(color: c.alpha(a).color, location: minDim * 0.46 / reach),
                .init(color: outer.alpha(a * 0.60).color, location: 0.68),
                .init(color: outer.alpha(0).color, location: 1),
            ]), center: vp, startRadius: 0, endRadius: reach)
        }
        let strength = [0.34, 0.22, 0.20]
        for g in 0..<6 {
            let i = g / 2, boost = g % 2 == 1 ? 1.7 : 0.75
            for wi in stride(from: widths.count - 1, through: 0, by: -1) {
                let c = wi == 0 ? pal.gas[i].mix(RGBA(1, 1, 1), 0.35) : pal.gas[i]
                ctx.fill(paths[g][wi], with: shading(c, min(0.8, strength[i] * weights[wi] * level * boost)))
            }
        }
        // The tunnel wall's diffuse glow between the strands.
        ctx.fill(FX.circle(vp, reach), with: .radialGradient(Gradient(stops: [
            .init(color: .clear, location: 0),
            .init(color: pal.gas[0].alpha(0.09 * level).color, location: minDim * 0.38 / reach),
            .init(color: pal.gas[2].alpha(0.04 * level).color, location: 0.7),
            .init(color: .clear, location: 1),
        ]), center: vp, startRadius: 0, endRadius: reach))
    }

    // MARK: - Stars

    private static func streak(tail: CGPoint, head: CGPoint, tailHalf: Double, headHalf: Double) -> Path {
        let dx = head.x - tail.x, dy = head.y - tail.y
        let len = max(hypot(dx, dy), 0.001)
        let ux = dx / len, uy = dy / len
        let nx = -uy, ny = ux
        var p = Path()
        p.move(to: CGPoint(x: tail.x + nx * tailHalf - ux * tailHalf, y: tail.y + ny * tailHalf - uy * tailHalf))
        p.addLine(to: CGPoint(x: head.x + nx * headHalf, y: head.y + ny * headHalf))
        p.addQuadCurve(to: CGPoint(x: head.x + ux * headHalf, y: head.y + uy * headHalf),
                       control: CGPoint(x: head.x + (nx + ux) * headHalf, y: head.y + (ny + uy) * headHalf))
        p.addQuadCurve(to: CGPoint(x: head.x - nx * headHalf, y: head.y - ny * headHalf),
                       control: CGPoint(x: head.x + (ux - nx) * headHalf, y: head.y + (uy - ny) * headHalf))
        p.addLine(to: CGPoint(x: tail.x - nx * tailHalf - ux * tailHalf, y: tail.y - ny * tailHalf - uy * tailHalf))
        p.closeSubpath()
        return p
    }

    @MainActor
    private func drawStars(_ p: Prepared, cam: Camera, env: StyleEnvironment, warp: Double, dz: Double,
                           dist: Double, vp: CGPoint, ctx: inout GraphicsContext) {
        let W = p.width, H = p.height
        let uu = max(p.unit, 0.5)
        let reduce = env.reduceMotion
        let zNear = Self.zNear, zFar = Self.zFar, L = zFar - zNear
        let beta = reduce ? 0 : 0.85 * warp
        let maxDim = max(W, H)
        let fringeOn = !env.lowPower && !reduce
        let margin = 60.0

        // Faint far stars: batched by colour and brightness.
        let buckets = 8
        var small = [Path](repeating: Path(), count: buckets * 2)
        var smallCol = [RGBA](repeating: RGBA(1, 1, 1), count: buckets)
        for b in 0..<buckets {
            let k = 2000 * pow(30000.0 / 2000, (Double(b) + 0.5) / Double(buckets))
            smallCol[b] = Self.blackbody(k)
        }

        for s in p.stars {
            let z = zNear + L * Self.frac(s.phase - dist / L)
            guard let head = cam.project(s.x, s.y, z) else { continue }
            let zt = min(zFar, z + dz)
            guard let tail = cam.project(s.x, s.y, zt) else { continue }
            if (head.x < -margin && tail.x < -margin) || (head.x > W + margin && tail.x > W + margin) ||
               (head.y < -margin && tail.y < -margin) || (head.y > H + margin && tail.y > H + margin) { continue }
            let fadeIn = smoothstep(zFar, zFar * 0.64, z)
            let cosT = z / sqrt(s.x * s.x + s.y * s.y + z * z)
            let shift = exp(beta * 4.0 * (cosT - 0.80))
            let beam = pow(shift, 1.5)
            let intensity = s.lum * min(3.4, pow(2.6 / z, 1.25)) * fadeIn * beam
            let a = min(1, intensity * 0.62)
            guard a > 0.012 else { continue }
            let hx = head.x, hy = head.y
            let len = hypot(hx - tail.x, hy - tail.y)
            let hw = min(5.2 * uu, s.size * uu * (0.42 + 1.9 * min(1.0, 1.5 / z)) * (0.8 + 0.4 * a))

            if a < 0.30 && hw < 1.1 * uu {
                // Small and faint: one solid segment in its colour bucket.
                let kObs = s.kelvin * shift
                let b = min(buckets - 1, max(0, Int(log(kObs / 2000) / log(15.0) * Double(buckets))))
                var seg = Path()
                seg.move(to: CGPoint(x: tail.x, y: tail.y))
                seg.addLine(to: CGPoint(x: hx + (len < 0.8 ? 0.8 : 0), y: hy))
                small[b + (a > 0.12 ? buckets : 0)].addPath(seg)
                continue
            }

            let col = Self.starColor(s.kelvin, shift: shift)
            let tailPt = CGPoint(x: tail.x, y: tail.y), headPt = CGPoint(x: hx, y: hy)
            let dx = len > 0.01 ? (hx - tail.x) / len : 0, dy = len > 0.01 ? (hy - tail.y) / len : 0
            let tip = CGPoint(x: hx + dx * hw, y: hy + dy * hw)
            // The body: light smeared along the path, brightest where the star is now.
            let body = Self.streak(tail: tailPt, head: headPt, tailHalf: hw * 0.16, headHalf: hw)
            let bodyShade = GraphicsContext.Shading.linearGradient(Gradient(stops: [
                .init(color: col.alpha(0).color, location: 0),
                .init(color: col.alpha(a * 0.16).color, location: 0.45),
                .init(color: col.alpha(a * 0.55).color, location: 0.82),
                .init(color: col.alpha(a).color, location: 1),
            ]), startPoint: tailPt, endPoint: tip)
            ctx.fill(body, with: bodyShade)

            // Lateral chromatic aberration: toward the frame's edge the red image sits outward
            // and the blue one inward.
            let rx = hx - vp.x, ry = hy - vp.y
            let rn = hypot(rx, ry) / (maxDim * 0.5)
            if fringeOn, a > 0.25, rn > 0.38, len > 3 {
                let ca = (rn - 0.30) * 3.2 * uu
                let ox = rx / max(hypot(rx, ry), 1) * ca, oy = ry / max(hypot(rx, ry), 1) * ca
                for (sign, tint) in [(1.0, RGBA(1.0, 0.22, 0.10)), (-1.0, RGBA(0.18, 0.36, 1.0))] {
                    let o = CGAffineTransform(translationX: ox * sign, y: oy * sign)
                    ctx.fill(body.applying(o), with: .linearGradient(Gradient(stops: [
                        .init(color: tint.alpha(0).color, location: 0.3),
                        .init(color: tint.alpha(a * 0.34).color, location: 1),
                    ]), startPoint: tailPt.applying(o), endPoint: tip.applying(o)))
                }
            }

            guard a > 0.18 else { continue }
            // The hot core: near-white, thin, only the newest part of the path.
            let core = Self.streak(tail: tailPt, head: headPt, tailHalf: hw * 0.05, headHalf: hw * 0.42)
            let coreCol = col.mix(RGBA(1, 1, 1), 0.72)
            ctx.fill(core, with: .linearGradient(Gradient(stops: [
                .init(color: coreCol.alpha(0).color, location: 0.25),
                .init(color: coreCol.alpha(min(1, a * 1.15)).color, location: 1),
            ]), startPoint: tailPt, endPoint: tip))

            // Bloom around the head of the brightest stars.
            if a > 0.40 {
                let gr = hw * (3.2 + 4.0 * a)
                ctx.fill(FX.circle(headPt, gr), with: .radialGradient(
                    Gradient(colors: [col.alpha(0.30 * a).color, col.alpha(0.08 * a).color, .clear]),
                    center: headPt, startRadius: 0, endRadius: gr))
            }
        }
        for b in 0..<(buckets * 2) {
            let hi = b >= buckets
            ctx.stroke(small[b], with: .color(smallCol[b % buckets].alpha(hi ? 0.42 : 0.20).color),
                       style: StrokeStyle(lineWidth: (hi ? 1.05 : 0.8) * uu, lineCap: .round))
        }
    }

    // MARK: - Dust at the lens

    @MainActor
    private func drawMotes(_ p: Prepared, cam: Camera, env: StyleEnvironment, pal: Palette, dist: Double, dz streak: Double,
                           warp: Double, ctx: inout GraphicsContext) {
        let L = Self.moteDepth - Self.zNear
        let uu = max(p.unit, 0.5)
        let dz = min(1.6, streak)
        for m in p.motes {
            let z = Self.zNear + L * Self.frac(m.phase - dist / L)
            guard let head = cam.project(m.x, m.y, z), let tail = cam.project(m.x, m.y, min(Self.moteDepth, z + dz)) else { continue }
            guard head.x > -200, head.x < p.width + 200, head.y > -200, head.y < p.height + 200 else { continue }
            // Out of focus this close: big, soft, faint.
            let a = 0.10 * smoothstep(Self.moteDepth, Self.moteDepth * 0.6, z) * smoothstep(0.08, 0.35, z) * (0.7 + 0.6 * warp)
            guard a > 0.004 else { continue }
            let hw = min(26, m.size * uu * 2.2 / max(z, 0.1))
            let tailPt = CGPoint(x: tail.x, y: tail.y), headPt = CGPoint(x: head.x, y: head.y)
            let col = pal.throat.mix(RGBA(1, 0.9, 0.8), 0.4)
            ctx.fill(Self.streak(tail: tailPt, head: headPt, tailHalf: hw * 0.6, headHalf: hw), with: .linearGradient(
                Gradient(colors: [col.alpha(0).color, col.alpha(a).color]), startPoint: tailPt, endPoint: headPt))
        }
    }

    // MARK: - The jump

    @MainActor
    private func drawJump(_ p: Prepared, t: Double, env: StyleEnvironment, pal: Palette, vp: CGPoint, flash: Double,
                          ctx: inout GraphicsContext) {
        guard !env.reduceMotion else { return }
        let W = p.width, H = p.height, u = max(p.unit, 0.5)
        let maxDim = max(W, H), minDim = min(W, H)
        if flash > 0.004 {
            // The flash: the throat blows out and lights the whole frame for a moment.
            let r = maxDim * 0.85
            ctx.fill(Path(CGRect(x: 0, y: 0, width: W, height: H)), with: .radialGradient(
                Gradient(stops: [.init(color: pal.flash.alpha(0.60 * flash).color, location: 0),
                                 .init(color: pal.flash.alpha(0.24 * flash).color, location: 0.12),
                                 .init(color: pal.throat.alpha(0.07 * flash).color, location: 0.38),
                                 .init(color: .clear, location: 1)]),
                center: vp, startRadius: 0, endRadius: r))
            // Anamorphic streak across the lens.
            let half = maxDim * (0.20 + 0.32 * sqrt(flash))
            for (width, alpha) in [(9.0, 0.10), (2.6, 0.42), (1.0, 0.70)] {
                var line = Path()
                line.move(to: CGPoint(x: vp.x - half, y: vp.y))
                line.addLine(to: CGPoint(x: vp.x + half, y: vp.y))
                ctx.stroke(line, with: .linearGradient(Gradient(colors: [
                    .clear, pal.throat.alpha(alpha * flash * 0.6).color, pal.flash.alpha(alpha * flash).color,
                    pal.throat.alpha(alpha * flash * 0.6).color, .clear,
                ]), startPoint: CGPoint(x: vp.x - half, y: vp.y), endPoint: CGPoint(x: vp.x + half, y: vp.y)),
                           style: StrokeStyle(lineWidth: width * u, lineCap: .round))
            }
        }
        // The shock ring: a front of light racing outward from the throat, a soft band with a
        // hot leading edge that the lens splits into colour (red outside, blue inside).
        let stretch = min(1.46, max(1.0, (W / max(H, 1)) / 2.2))
        for j in p.jumps {
            let a = t - j
            guard a > 0, a < 1.25 else { continue }
            let prog = Self.easeOutCubic(a / 1.25)
            let fade = smoothstep(0, 0.04, a) * (1 - smoothstep(0.10, 1.25, a))
            guard fade > 0.004 else { continue }
            let r = minDim * 0.12 + prog * maxDim * 0.62
            let band = min(0.42, (0.04 + 0.12 * prog) * maxDim / r)   // soft width behind the front, as a fraction of r
            let edge = 1.6 * u / r
            var l = ctx
            l.translateBy(x: vp.x, y: vp.y)
            l.scaleBy(x: stretch, y: 1)
            let outer = 1 + 2.5 * edge
            let red = RGBA(1.0, 0.36, 0.24), blue = RGBA(0.30, 0.52, 1.0)
            let raw: [(RGBA, Double)] = [
                (pal.throat.alpha(0), 0), (pal.throat.alpha(0), max(0, 1 - band)),
                (pal.throat.alpha(0.026 * fade), 1 - band * 0.40),
                (pal.throat.alpha(0.040 * fade), 1 - edge * 6),
                (blue.alpha(0.18 * fade), 1 - edge * 2.0), (pal.flash.alpha(0.34 * fade), 1 - edge * 0.5),
                (red.alpha(0.18 * fade), 1 + edge * 1.0), (red.alpha(0), outer),
            ]
            let stops = raw.map { Gradient.Stop(color: $0.0.color, location: min($0.1 / outer, 1)) }
            l.fill(FX.circle(.zero, r * outer), with: .radialGradient(Gradient(stops: stops),
                                                                     center: .zero, startRadius: 0, endRadius: r * outer))
        }
    }

    // MARK: - The word

    @MainActor
    private func drawWords(_ p: Prepared, t: Double, env: StyleEnvironment, pal: Palette, center: CGPoint,
                           pulse: Double, flash: Double, warp: Double, ctx: inout GraphicsContext) {
        let fs = p.fontSize
        let reduce = env.reduceMotion
        let motion = reduce ? 0.25 : 1.0
        for w in p.words {
            let visibleStart = w.enterStart - 0.02
            let visibleEnd = w.exitStart + w.exitDur + 0.02
            guard t >= visibleStart, t <= visibleEnd else { continue }
            let enter = clamp01((t - w.enterStart) / max(w.enterDur, 0.05))
            let exit = clamp01((t - w.exitStart) / max(w.exitDur, 0.05))
            // Visible from its first frame (the zoom carries the arrival); only the exit fades out,
            // handing straight over to the next word.
            let alpha = (0.55 + 0.45 * smoothstep(0.0, 0.5, enter)) * (1 - smoothstep(0.10, 0.92, exit))
            guard alpha > 0.004 else { continue }
            let enterEase = Self.easeOutCubic(enter)
            let exitEase = Self.easeInOutCubic(exit)
            let lit = smoothstep(-0.05, 0.12, t - w.start)
            // Out of the throat (small, far) to the plane of the word, then past the camera.
            let hold = clamp01((t - w.start) / max(w.exitStart - w.start, 0.2))
            let scale = w.fit * ((0.56 + 0.44 * Self.easeOutBack(enter)) * (1 + 0.018 * hold * motion)
                + (reduce ? 0.04 : 0.62) * exitEase * exitEase)
            let roll = w.turnDir * (0.060 * (1 - enterEase) - 0.030 * exitEase) * motion
            let wordCenter = CGPoint(x: center.x, y: center.y + (1 - enterEase) * fs * 0.05 * motion)

            var text = ctx.resolve(Text(verbatim: w.text).font(p.font))
            var layer = ctx
            layer.translateBy(x: wordCenter.x, y: wordCenter.y)
            layer.rotate(by: .radians(roll))
            layer.scaleBy(x: CGFloat(scale), y: CGFloat(scale))

            // The word blocks the light behind it: a soft occlusion shadow, not a plate.
            layer.drawLayer { g in
                g.addFilter(.blur(radius: fs * 0.12))
                text.shading = .color(RGBA(0.0, 0.004, 0.012, 0.70 * alpha).color)
                g.draw(text, at: .zero, anchor: .center)
            }

            // Zoom smear while it rushes in or out: copies along its path, fading back.
            let dash = max(1 - enterEase, exitEase)
            if !reduce, dash > 0.02 {
                var ghost = layer
                ghost.blendMode = .plusLighter
                for k in 1...4 {
                    let back = 1 - Double(k) * (exit > 0 ? 0.10 : 0.075) * dash
                    var g = ghost
                    g.scaleBy(x: CGFloat(back), y: CGFloat(back))
                    text.shading = .color(pal.glow.alpha(alpha * 0.20 * dash * (1 - Double(k) / 5.5)).color)
                    g.draw(text, at: .zero, anchor: .center)
                }
            }

            // Bloom: the white-hot letters wrap light around their edges, in the scene's colour:
            // a wide faint halo from the throat's light and a tighter one from the letters.
            let glowA = (0.42 + 0.30 * lit + 0.25 * min(pulse, 1) + 0.35 * flash) * alpha
            layer.drawLayer { g in
                g.addFilter(.blur(radius: fs * 0.55))
                text.shading = .color(pal.throat.alpha(min(1, glowA * 0.30)).color)
                g.draw(text, at: .zero, anchor: .center)
            }
            layer.drawLayer { g in
                g.addFilter(.blur(radius: fs * (0.13 + 0.05 * lit + 0.06 * flash)))
                text.shading = .color(pal.glow.alpha(min(1, glowA * 0.62)).color)
                g.draw(text, at: .zero, anchor: .center)
            }
            // The face: near-white, blue-shifted a little with the scene at warp.
            let face = RGBA(1, 1, 1).mix(env.colors.text.alpha(1), 0.12).mix(pal.throat, 0.05 * (1 - lit) + 0.10 * warp)
            let faceA = alpha * (0.86 + 0.14 * lit)
            // At speed the lens splits the word into its colours: the red image sits outward and the
            // blue one inward, so the edges fringe while the overlap stays white.
            let split = reduce ? 0 : dash * dash * 0.016 + 0.004 * flash
            if split > 0.0015 {
                var ca = layer
                ca.blendMode = .plusLighter
                for (k, ch) in [(1.0, RGBA(face.r, 0, 0)), (0.0, RGBA(0, face.g, 0)), (-1.0, RGBA(0, 0, face.b))] {
                    var c = ca
                    c.scaleBy(x: CGFloat(1 + k * split), y: CGFloat(1 + k * split))
                    text.shading = .color(ch.alpha(faceA).color)
                    c.draw(text, at: .zero, anchor: .center)
                }
                continue
            }
            text.shading = .color(face.alpha(faceA).color)
            layer.draw(text, at: .zero, anchor: .center)
        }
    }
}
