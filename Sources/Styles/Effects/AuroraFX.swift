import AppKit
import SwiftUI

// MARK: - Aurora

/// Northern lights over a mountain lake, after long-exposure photographs of auroras.
///
/// Sky: a cached plate of the night (zenith to horizon gradient, a band of green airglow above the
/// horizon, a faint Milky Way with dust lanes, stars by magnitude and colour temperature) and the
/// lake below the far shore, which mirrors it. Landscape: a second cached plate with a snowy range
/// (low in the middle so the lyrics sit in open sky), forested hills, spruce silhouettes along the
/// shore and all of it mirrored in the still water.
///
/// Curtains: three folded sheets, far to near. Rays sit at even steps along each sheet, so where it
/// folds towards you they bunch and the light piles up; fold modes travel along the sheet. Each ray
/// is coloured by its height above the lower border like real emission: a hot green 557.7 nm border
/// fading upwards, a broad red 630 nm crown and a little blue-violet N2+ light at the top, with a
/// pink N2 fringe under the border when the aurora surges. Colours lean towards the album (a red
/// crown for warm covers, teal and violet for blue ones, pink fringes for pink ones) and stay green
/// by default.
///
/// Lyrics drive the light, so the Mac and the phones agree frame for frame: every sung word
/// brightens the curtain above it, lets the sheet lean down towards it and sends a ripple along the
/// fold; every line opens with a small substorm, a surge that brightens the border above the line
/// and runs out along the arc with a pink fringe. Words float in the open sky above the lake: the
/// aurora rakes across them from above, a sung word glows in its light, and the lake mirrors the
/// words, the curtains and the lit snow.
enum AuroraFX {
    static let options = EffectBuilder.Options(baseSize: 52, wrap: 0.72, lineSpacing: 1.3)
    static let enter = 0.55
    static let exit = 0.7
    /// How long a sung word's light stays on the curtain, and how long a line's substorm surge runs.
    static let wordLife = 2.4
    static let surgeLife = 3.4
    /// A line drifts up into the light and fades as the next one rises into place.
    static let leaveTime = 0.62

    static func spans(_ d: EffectLayoutDraft) -> [EffectSpan] {
        var out = EffectTiming.standard(d, enter: enter, wordAfter: wordLife, exit: exit)
        for l in d.lines {
            let s = surgeStart(l)
            out.append(EffectSpan(from: s - 0.04, to: s + surgeLife, fps: 120))
            out.append(EffectSpan(from: l.end - enter - 0.02, to: l.end - enter + leaveTime, fps: 120))
        }
        return out
    }

    /// A line's surge starts with its first word.
    static func surgeStart(_ l: ELine) -> Double { l.words.first?.start ?? l.start }

    // MARK: Scene

    /// Where things sit: the far waterline (the lake's mirror line) and the lyric block's centre.
    struct Scene {
        let W, H, top, sky, u: Double
        let shore: Double
        let cy: Double
        let wide: Double          // 0 portrait ... 1 wide window
        func mirror(_ y: Double) -> Double { 2 * shore - y }
    }

    static func scene(_ p: EffectLayout, env: StyleEnvironment) -> Scene {
        let W = p.W, H = p.H, top = Double(env.topInset)
        let sky = max(H - top, 1)
        let wide = smoothstep(0.8, 2.4, W / sky)
        return Scene(W: W, H: H, top: top, sky: sky, u: p.unit,
                     shore: (top + sky * (0.75 - 0.05 * wide)).rounded(),
                     cy: top + sky * (0.57 - 0.07 * wide), wide: wide)
    }

    // MARK: Draw

    static func draw(_ p: EffectLayout, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let sc = scene(p, env: env)
        let W = sc.W, H = sc.H, u = sc.u
        let rm = env.reduceMotion
        let tm = rm ? 0 : t                    // scenery clock (still under Reduce Motion)
        let pal = AuroraPalette(colors: env.colors, background: env.albumBackground)
        let detail = env.lowPower ? 0.62 : 1.0
        let act = activity(p, t: t, sc: sc, motion: !rm)
        let full = CGRect(x: 0, y: 0, width: W, height: H)
        let skyRect = CGRect(x: 0, y: 0, width: W, height: sc.shore)
        let lakeRect = CGRect(x: 0, y: sc.shore, width: W, height: max(H - sc.shore, 0))

        // Night sky and lake (cached), then the land in front (cached).
        let key = AuroraPlateKey(sc: sc, pal: pal, seed: p.seed, lowPower: env.lowPower)
        let land = AuroraLand.make(sc, seed: p.seed)
        if let back = AuroraPlates.image(key: key, front: false, { makeBackPlate(sc, pal: pal, seed: p.seed, low: env.lowPower) }) {
            ctx.draw(Image(decorative: back, scale: 1), in: full)
        }
        drawTwinkles(p, sc: sc, t: tm, pal: pal, detail: detail, ctx: &ctx)

        // Curtains, far to near.
        let cs = curtains(sc)
        let built = cs.map { build($0, p, sc: sc, t: tm, act: act, detail: detail, motion: !rm) }
        let grads = cs.map { rayGradient(pal, haze: $0.haze) }
        do {
            var l = ctx
            l.clip(to: Path(skyRect))
            drawAurora(&l, cs, built, grads, sc: sc, pal: pal, act: act, reflection: false, low: env.lowPower)
        }
        if lakeRect.height > 0 {
            var l = ctx
            l.clip(to: Path(lakeRect))
            l.opacity = 0.62
            l.translateBy(x: 0, y: 2 * sc.shore)
            l.scaleBy(x: 1, y: -1)
            drawAurora(&l, cs, built, grads, sc: sc, pal: pal, act: act, reflection: true, low: env.lowPower)
        }
        if let front = AuroraPlates.image(key: key, front: true, { makeFrontPlate(sc, land: land, pal: pal) }) {
            let y0 = land.plateTop
            ctx.draw(Image(decorative: front, scale: 1), in: CGRect(x: 0, y: y0, width: W, height: H - y0))
        }
        drawLandLight(sc, land: land, pal: pal, act: act, built: built, ctx: &ctx)

        // The lyrics, lit by the aurora and mirrored in the lake.
        drawWords(p, sc: sc, t: t, tm: tm, env: env, pal: pal, act: act, light: mergedLight(built), ctx: &ctx)
        drawDust(p, sc: sc, t: tm, pal: pal, detail: detail, act: act, ctx: &ctx)
        _ = u
    }

    // MARK: Activity (from the lyric timing)

    struct Pulse { let x: Double; let light: Double; let lean: Double; let age: Double }
    struct Front { let x: Double; let a: Double; let sigma: Double }
    struct Activity {
        var pulses: [Pulse] = []
        var fronts: [Front] = []
        var surge = 0.0           // whole-sky substorm brightening
        var level = 0.0           // overall lyric activity, 0...~1.5
    }

    /// Sung words and line onsets as light on the curtains. Every term ends exactly `wordLife` or
    /// `surgeLife` after its onset (the spans), so a still frame never changes after them.
    static func activity(_ p: EffectLayout, t: Double, sc: Scene, motion: Bool) -> Activity {
        var a = Activity()
        let i = p.line(at: t, lead: 0.1)
        guard i >= 0 else { return a }
        let W = sc.W
        var sum = 0.0
        for j in max(0, i - 2)...i {
            let l = p.lines[j]
            for w in l.words {
                let age = t - w.start
                guard age > 0, age < wordLife else { continue }
                let cut = smoothstep(wordLife, wordLife * 0.62, age)
                let light = Attack.light(age, tau: 0.045) * exp(-age / 0.85) * cut
                // The sheet answers with inertia: it leans in over a few tenths of a second.
                let lean = (1 - exp(-age / 0.26)) * exp(-age / 0.95) * cut / 0.47
                a.pulses.append(Pulse(x: W / 2 + w.x + w.width / 2, light: light, lean: lean, age: age))
                sum += light
            }
            // The line's substorm: a surge that brightens the arc above the line and runs out along it.
            let s0 = surgeStart(l)
            let age = t - s0
            if age > 0, age < surgeLife {
                let gap = j > 0 ? s0 - p.lines[j - 1].lastWordEnd : 4
                let dense = Double(l.words.filter { $0.start < s0 + 1.6 }.count)
                let strength = 0.5 + 0.32 * smoothstep(0.3, 3.0, gap) + 0.18 * smoothstep(1, 4, dense)
                let cut = smoothstep(surgeLife, surgeLife * 0.55, age)
                let s = strength * Attack.light(age, tau: 0.09) * exp(-age / 1.25) * cut
                a.surge += 0.45 * s
                if motion {
                    let xs = l.words.map { W / 2 + $0.x }
                    let xc = ((xs.min() ?? W / 2) + (xs.max() ?? W / 2)) / 2
                    let reach = W * 0.62 * (1 - exp(-age / 0.9))
                    let sigma = W * (0.07 + 0.05 * age)
                    a.fronts.append(Front(x: xc - reach, a: s, sigma: sigma))
                    a.fronts.append(Front(x: xc + reach, a: s, sigma: sigma))
                }
            }
        }
        a.level = 1.5 * (1 - exp(-(0.55 * sum + a.surge) / 1.5))
        return a
    }

    // MARK: Curtains

    private struct Curtain {
        let hem: Double       // lower border at rest, as a fraction of the sky from the top
        let length: Double    // ray length scale, as a fraction of the sky
        let gain: Double
        let spacing: Double   // ray spacing along the sheet, in units
        let rho: Double       // foreshortening of the folds
        let bow: Double       // how far the arc droops towards the ends of the sky
        let reach: Double     // how far the sheet leans down towards a sung word
        let haze: Double      // atmospheric haze between us and the curtain (far ones are softer)
        let extent: Double    // how much of the arc fades out in places (0: lit end to end)
        let salt: Int
        let phase: Double
    }

    private static func curtains(_ sc: Scene) -> [Curtain] {
        let w = sc.wide
        return [
            Curtain(hem: 0.60 - 0.02 * w, length: 0.20, gain: 0.45, spacing: 7.0, rho: 0.25, bow: 0.03, reach: 0.12,
                    haze: 0.55, extent: 0.75, salt: 3, phase: 4.2),
            Curtain(hem: 0.45 - 0.03 * w, length: 0.34, gain: 0.62, spacing: 5.5, rho: 0.38, bow: 0.05, reach: 0.30,
                    haze: 0.25, extent: 0.85, salt: 2, phase: 2.1),
            Curtain(hem: 0.34 - 0.05 * w, length: 0.68, gain: 1.0, spacing: 4.2, rho: 0.62, bow: 0.075, reach: 0.46,
                    haze: 0.0, extent: 0.0, salt: 1, phase: 0),
        ]
    }

    static let lightBins = 64
    private static let levelAlpha: [Double] = [0.12, 0.26, 0.45, 0.68, 0.95]

    private struct Built {
        var rays: [Int: [Path]] = [:]     // [hem bucket: [brightness level]]
        var bucketH = 1.0
        var length = 1.0
        var hem = Path()
        var fringe = Path()
        var sheet: [Path] = []
        var crown = Path()
        var light = [Double](repeating: 0, count: AuroraFX.lightBins)
        var fringeLevel = 0.0
    }

    private static func build(_ c: Curtain, _ p: EffectLayout, sc: Scene, t: Double, act: Activity,
                              detail: Double, motion: Bool) -> Built {
        let W = sc.W, u = sc.u
        let y0 = sc.top + sc.sky * c.hem
        let L = sc.sky * c.length
        let ds = max(c.spacing * u / detail, 1.5)
        let seed = p.seed &+ UInt64(c.salt) &* 0x9E37_79B9
        // Fold modes along the sheet: (amplitude, wavelength, speed) in canvas widths. The sum of
        // amplitude x wavenumber stays below 1, so the sheet never crosses itself on screen.
        let modes: [(Double, Double, Double)] = [(0.042, 0.62, 0.010), (0.013, 0.23, -0.026), (0.0022, 0.085, 0.05)]
        // A sung word draws the sheet part of the way down towards the top of the lyric block.
        let target = sc.cy - p.lineHeight * 0.95
        var b = Built()
        b.bucketH = max(3 * u, 1.5)
        b.length = L
        var hemTop: [CGPoint] = [], hemBottom: [CGPoint] = []
        var fringeTop: [CGPoint] = [], fringeBottom: [CGPoint] = []
        var base: [CGPoint] = [], crownLow: [CGPoint] = [], crownHigh: [CGPoint] = []
        var tops = [[CGPoint]](repeating: [], count: 4)
        let fr: [Double] = [0.10, 0.24, 0.46, 0.80]
        let n = min(Int(1.2 * W / ds), 3000)
        let binW = W / Double(lightBins)
        var fringeSum = 0.0

        for i in 0..<n {
            let (j1, r2, r3) = hash3(i, c.salt, 31, p.seed)
            let (_, r5, _) = hash3(i, c.salt, 37, p.seed)
            let s = -0.1 * W + (Double(i) + 0.85 * (j1 - 0.5)) * ds
            var x = s, yh = y0
            for (k, m) in modes.enumerated() {
                let kappa = 2 * Double.pi / (m.1 * W)
                let th = kappa * (s - m.2 * W * t) + c.phase * Double(k + 1) + Double(c.salt) * 1.3
                x += m.0 * W * sin(th)
                yh -= m.0 * W * c.rho * cos(th)
            }
            // The arc droops towards the ends of the sky and breathes slowly.
            let sx = s / W - 0.5
            yh += sc.sky * c.bow * sx * sx * 4 + 4 * u * sin(s / W * 6.3 + t * 0.21 + c.phase)
            // Perspective: where the fold swings towards you (border higher on screen) the rays are longer.
            let persp = min(max(1 + 1.4 * (y0 - yh) / sc.sky, 0.65), 1.45)

            // Lyrics: a sung word brightens the sheet above it, the sheet leans down to it, and a
            // ripple runs out along the fold; a line's surge runs along the whole arc.
            var swell = 0.0, lean = 0.0, ripple = 0.0
            for q in act.pulses {
                let d = s - q.x
                let sg = (80 + 280 * q.age) * u
                swell += q.light * exp(-d * d / (sg * sg))
                if motion {
                    let sl = (85 + 120 * q.age) * u
                    lean += q.lean * exp(-d * d / (sl * sl))
                    let f = abs(d) - 430 * u * q.age
                    let rw = (34 + 30 * q.age) * u
                    ripple += q.light * exp(-f * f / (rw * rw))
                }
            }
            var surge = act.surge
            for f in act.fronts {
                let d = (s - f.x) / f.sigma
                surge += f.a * exp(-d * d)
            }
            if motion {
                yh += min(max(0, target - yh) * c.reach, 0.065 * sc.sky) * min(lean, 1.2)
                yh -= 9 * u * ripple
                x += 5 * u * ripple * sin(s / (11 * u))
            }

            // Brightness: patches drift along the arc (parts of the far arcs fade out), slow pulsating
            // patches, bundles of rays that run along the sheet, and each ray's own flicker.
            let patch = smoothstep(0.08, 0.92, valueNoise(s / W * 3.1 - t * 0.035 + Double(c.salt) * 7.7, seed: seed))
            let arc = 1 - c.extent * smoothstep(0.30, 0.62, valueNoise(s / W * 1.3 + t * 0.012 + Double(c.salt) * 2.9, seed: seed &+ 3))
            let pulsate = valueNoise(t * 0.23 + s / W * 2.3 + Double(c.salt) * 3.3, seed: seed &+ 7)
            let bundle = valueNoise(s / (15 * u) - t * 2.1 + Double(c.salt) * 11.3, seed: seed &+ 13)
            let flick = valueNoise(t * (0.55 + 1.05 * r5) + Double(i) * 17.31, seed: seed &+ 99)
            let envB = (0.14 + 0.86 * patch) * arc
            let texture = (0.25 + 1.05 * bundle * bundle) * (0.6 + 0.6 * flick * flick)
            let bright = (envB * (0.70 + 0.30 * pulsate) * (1 + 1.6 * swell + 1.1 * ripple + 1.2 * surge)
                + arc * (0.30 * swell + 0.22 * ripple + 0.16 * surge)) * texture

            // Ray length: the curtain's top edge rises and falls along the sheet.
            let tall = valueNoise(s / (W * 0.09) + t * 0.05 + Double(c.salt) * 5.1, seed: seed &+ 21)
            let h = min(L * 1.15, L * (0.38 + 0.62 * tall) * (0.72 + 0.48 * r2) * persp * (0.78 + 0.22 * envB)
                * (1 + 0.28 * swell + 0.32 * surge))
            let w = (1.3 + 3.0 * r3 * r3) * u * (0.7 + 0.3 * min(bright, 2.5))

            // Diffuse body, crown and border.
            let hb = L * persp * (0.42 + 0.58 * envB) * (0.55 + 0.45 * tall) * (1 + 0.25 * swell + 0.3 * surge)
                * (0.62 + 0.38 * min(bright, 1.5))
            base.append(CGPoint(x: x, y: yh + 0.5 * u))
            for k in 0..<4 { tops[k].append(CGPoint(x: x, y: yh - hb * fr[k])) }
            crownLow.append(CGPoint(x: x, y: yh - hb * 0.34))
            crownHigh.append(CGPoint(x: x, y: yh - hb * (0.95 + 0.25 * min(surge, 1.5))))
            let bb = min(bright, 1.8)
            let th = (0.06 + 1.2 * bb * bb) * u
            hemTop.append(CGPoint(x: x, y: yh - th))
            hemBottom.append(CGPoint(x: x, y: yh + 0.5 * u))
            let fl = min(surge + 0.35 * swell, 1.6)
            fringeTop.append(CGPoint(x: x, y: yh + 0.5 * u))
            fringeBottom.append(CGPoint(x: x, y: yh + (0.6 + (1.2 + 7.0 * fl) * min(bright, 1.5)) * u))
            fringeSum += fl

            let bin = min(max(Int(x / binW), 0), lightBins - 1)
            b.light[bin] += min(bright, 2.5) * w / u

            guard bright > 0.07 else { continue }
            let lv = bright < 0.25 ? 0 : (bright < 0.55 ? 1 : (bright < 0.95 ? 2 : (bright < 1.5 ? 3 : 4)))
            // Rays lean slightly towards the zenith (they follow the converging field lines).
            let tilt = -(x - W / 2) / W * 0.10
            let key = Int(floor(yh / b.bucketH))
            var group = b.rays[key] ?? [Path](repeating: Path(), count: levelAlpha.count)
            let tw = w * 0.22
            group[lv].addLines([CGPoint(x: x - w / 2, y: yh), CGPoint(x: x + tilt * h - tw / 2, y: yh - h),
                                CGPoint(x: x + tilt * h + tw / 2, y: yh - h), CGPoint(x: x + w / 2, y: yh)])
            group[lv].closeSubpath()
            b.rays[key] = group
        }
        func band(_ a: [CGPoint], _ z: [CGPoint]) -> Path {
            var path = Path()
            path.addLines(a + z.reversed())
            path.closeSubpath()
            return path
        }
        b.hem = band(hemTop, hemBottom)
        b.fringe = band(fringeTop, fringeBottom)
        b.sheet = tops.map { band($0, base) }
        b.crown = band(crownHigh, crownLow)
        b.fringeLevel = n > 0 ? fringeSum / Double(n) : 0
        // Normalise the light profile to about 1 for a bright stretch of sheet.
        let norm = c.gain / max(W / ds / Double(lightBins) * 2.2, 1)
        for k in 0..<lightBins { b.light[k] *= norm }
        return b
    }

    /// Light of one curtain's ray at height fraction f above its lower border: green 557.7 nm from
    /// the border up, the red 630 nm crown above, a little blue-violet N2+ at the top.
    static func emission(_ pal: AuroraPalette, _ f: Double, haze: Double) -> RGBA {
        let g = exp(-f / 0.14) * (1 + 0.7 * exp(-f / 0.014))
        let r = pal.wRed * 0.34 * smoothstep(0.15, 0.45, f) * exp(-max(0, f - 0.45) / 0.30) * (1 - smoothstep(0.80, 1, f))
        let v = pal.wViolet * 0.17 * smoothstep(0.24, 0.58, f) * (1 - smoothstep(0.74, 1, f))
        let green = pal.green.mix(RGBA(0.55, 0.70, 0.62), haze * 0.45)
        return RGBA(g * green.r + r * pal.red.r + v * pal.violet.r,
                    g * green.g + r * pal.red.g + v * pal.violet.g,
                    g * green.b + r * pal.red.b + v * pal.violet.b, 1)
    }

    static let rayStops: [Double] = [0, 0.015, 0.04, 0.08, 0.14, 0.22, 0.32, 0.44, 0.58, 0.74, 0.88, 1.0]

    /// The emission profile as gradient stops (colour with the light's strength as alpha).
    static func rayStopColors(_ pal: AuroraPalette, haze: Double) -> [RGBA] {
        var out: [RGBA] = []
        for f in rayStops {
            let e = emission(pal, f, haze: haze)
            let m = max(e.r, e.g, e.b)
            if m > 1 {
                // Over-exposed: the hottest light at the border burns towards white.
                let c = RGBA(e.r / m, e.g / m, e.b / m).mix(RGBA(1, 1, 1), 0.6 * (1 - 1 / m))
                out.append(c)
            } else {
                out.append(m > 1e-4 ? RGBA(e.r / m, e.g / m, e.b / m, m) : (out.last ?? pal.red).alpha(0))
            }
        }
        // A transparent stop keeps its neighbour's colour (gradients blend the same on every renderer).
        for k in out.indices.reversed() where out[k].a < 1e-4 && k > 0 { out[k] = RGBA(out[k - 1].r, out[k - 1].g, out[k - 1].b, 0) }
        return out
    }

    private static func rayGradient(_ pal: AuroraPalette, haze: Double) -> Gradient {
        Gradient(stops: zip(rayStopColors(pal, haze: haze), rayStops).map { .init(color: $0.color, location: $1) })
    }

    /// Colour of the diffuse sheet band k (the emission at its upper edge, softened).
    private static func sheetColor(_ pal: AuroraPalette, _ k: Int, haze: Double) -> RGBA {
        let e = emission(pal, [0.06, 0.16, 0.34, 0.58][k], haze: haze)
        let a = max(e.r, e.g, e.b, 1e-4)
        return RGBA(e.r / a, e.g / a, e.b / a, 1)
    }

    private static func drawAurora(_ ctx: inout GraphicsContext, _ cs: [Curtain], _ bs: [Built], _ grads: [Gradient],
                                   sc: Scene, pal: AuroraPalette, act: Activity, reflection: Bool, low: Bool) {
        let u = sc.u
        let lift = 1 + 0.30 * act.level
        // Diffuse light: the sheets, the high red crown, the border glow and the pink fringe, widely blurred.
        do {
            var c = ctx
            c.blendMode = .plusLighter
            c.addFilter(.blur(radius: (reflection ? 14 : 10) * u))
            c.drawLayer { l in
                l.blendMode = .plusLighter
                for (k, (curtain, b)) in zip(cs, bs).enumerated() {
                    let g = curtain.gain * pal.gain * lift
                    l.fill(b.crown, with: .color(pal.red.mix(pal.violet, 0.2).alpha(min(1, 0.055 * pal.wRed * g * (1 + 1.4 * act.surge))).color))
                    for (j, band) in b.sheet.enumerated() {
                        l.fill(band, with: .color(sheetColor(pal, j, haze: curtain.haze).alpha(min(1, [0.24, 0.15, 0.09, 0.055][j] * g)).color))
                    }
                    l.fill(b.hem, with: .color(pal.green.mix(RGBA(1, 1, 1), 0.2).alpha(min(1, 0.5 * g)).color))
                    let fringe = pal.wPink * min(1, 0.2 + 1.4 * b.fringeLevel)
                    l.fill(b.fringe, with: .color(pal.pink.alpha(min(1, 0.55 * fringe * g)).color))
                    _ = k
                }
            }
        }
        // Rays: each hem bucket's rays share a gradient anchored at their lower border. (Tiles
        // keep the reflection to the diffuse light and draw the rays unsoftened.)
        if !(low && reflection) {
            var c = ctx
            c.blendMode = .plusLighter
            if !low { c.addFilter(.blur(radius: (reflection ? 2.6 : 0.9) * u)) }
            let cull = sc.mirror(sc.H)
            c.drawLayer { l in
                l.blendMode = .plusLighter
                for (curtain, (b, grad)) in zip(cs, zip(bs, grads)) {
                    let g = curtain.gain * pal.gain * lift
                    for key in b.rays.keys.sorted() {
                        let anchor = Double(key) * b.bucketH
                        if reflection, anchor + b.bucketH < cull { continue }
                        let shading = GraphicsContext.Shading.linearGradient(
                            grad, startPoint: CGPoint(x: 0, y: anchor), endPoint: CGPoint(x: 0, y: anchor - b.length))
                        let group = b.rays[key]!
                        for lv in 0..<levelAlpha.count where !group[lv].isEmpty {
                            var q = l
                            q.opacity = min(1, levelAlpha[lv] * g)
                            q.fill(group[lv], with: shading)
                        }
                    }
                    // The sharp lower border, and its pink fringe in a surge.
                    l.fill(b.hem, with: .color(pal.green.mix(RGBA(1, 1, 1), 0.3).alpha(min(1, 0.5 * g)).color))
                    let fringe = pal.wPink * min(1, 0.15 + 1.5 * b.fringeLevel)
                    l.fill(b.fringe, with: .color(pal.pink.alpha(min(1, 0.32 * fringe * g)).color))
                }
            }
        }
    }

    /// The curtains' light along the canvas width (0...~1.5 per bin), for lighting the words.
    private static func mergedLight(_ bs: [Built]) -> [Double] {
        var out = [Double](repeating: 0, count: lightBins)
        for b in bs { for k in 0..<lightBins { out[k] += b.light[k] } }
        // Soften: the light on a word comes from a broad stretch of sky.
        var soft = out
        for k in 0..<lightBins {
            var s = 0.0, wsum = 0.0
            for d in -3...3 {
                let j = k + d
                guard j >= 0, j < lightBins else { continue }
                let wt = 4.0 - Double(abs(d))
                s += out[j] * wt; wsum += wt
            }
            soft[k] = s / wsum
        }
        return soft
    }

    // MARK: Land light

    /// The aurora lights the snow on the range (and its reflection): faint, green, brighter in a surge.
    private static func drawLandLight(_ sc: Scene, land: AuroraLand, pal: AuroraPalette, act: Activity,
                                      built: [Built], ctx: inout GraphicsContext) {
        let k = 0.10 + 0.10 * act.level + 0.12 * act.surge
        let col = pal.green.mix(RGBA(0.75, 0.85, 1), 0.35)
        var c = ctx
        c.blendMode = .plusLighter
        let top = land.rangeTop, bottom = sc.shore
        c.fill(land.snow, with: .linearGradient(Gradient(colors: [col.alpha(min(1, k)).color, col.alpha(min(1, k * 0.25)).color]),
                                                 startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: bottom)))
        var r = c
        r.clip(to: Path(CGRect(x: 0, y: sc.shore, width: sc.W, height: max(sc.H - sc.shore, 0))))
        r.translateBy(x: 0, y: 2 * sc.shore)
        r.scaleBy(x: 1, y: -1)
        r.fill(land.snow, with: .linearGradient(Gradient(colors: [col.alpha(min(1, k * 0.5)).color, col.alpha(min(1, k * 0.12)).color]),
                                                 startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: bottom)))
        _ = built
    }

    // MARK: Words

    private static func drawWords(_ p: EffectLayout, sc: Scene, t: Double, tm: Double, env: StyleEnvironment, pal: AuroraPalette,
                                  act: Activity, light: [Double], ctx: inout GraphicsContext) {
        let u = sc.u, W = sc.W
        let stage = p.onStage(t, enter: enter, exit: exit)
        guard !stage.isEmpty else { return }
        let fs = p.fontSize
        let binW = W / Double(lightBins)
        func lightAt(_ x: Double) -> Double {
            let f = x / binW - 0.5
            let i = Int(floor(f)), fr = f - floor(f)
            let a = light[min(max(i, 0), lightBins - 1)], b = light[min(max(i + 1, 0), lightBins - 1)]
            return min(1.6, a + (b - a) * fr)
        }
        let skyLight = pal.green.mix(RGBA(1, 1, 1), 0.30)
        let litColor = env.colors.text.mix(RGBA(1, 1, 1), 0.2)
        let unlitColor = env.colors.secondary.mix(env.colors.text, 0.42)

        struct Placed { let glyphs: Path; let x: Double; let width: Double; let edge: Double; let feather: Double
            let on: Double; let alpha: Double; let glow: Double; let lit: Bool }
        var placed: [Placed] = []
        for s in stage {
            let leave = smoothstep(s.line.end - enter, s.line.end - enter + leaveTime, t)
            let alpha = smoothstep(0.3, 1, s.appear) * (1 - smoothstep(0, 0.6, leave))
            guard alpha > 0.002 else { continue }
            let rise = (1 - Ease.outCubic(s.appear)) * p.lineHeight * 0.8 - Ease.inOutCubic(leave) * p.lineHeight * 0.85
            for (wi, w) in s.line.words.enumerated() {
                var o = p.origin(s.line, w, cx: W / 2, cy: sc.cy)
                o.y += rise
                let glyphs = p.glyphs(s.line, wi, at: o)
                let age = t - w.start
                let on = Attack.light(age)
                let feather = max(4, 9 * u)
                // The lit edge leads by a feather as the word begins, so its first letter catches light
                // on the very frame it is sung, then sweeps the word over its sung duration.
                let edge = o.x + w.width * w.progress(at: t) + feather * on
                let fresh = age > 0 ? exp(-age / 0.55) * smoothstep(wordLife, wordLife * 0.6, age) : 0
                let glow = on * (0.30 + 0.70 * fresh) * alpha
                placed.append(Placed(glyphs: glyphs, x: o.x, width: w.width, edge: edge, feather: feather,
                                     on: on, alpha: alpha, glow: glow, lit: on > 0))
            }
        }

        // A faint darker pocket of sky behind the line keeps every word readable over bright curtains.
        do {
            var c = ctx
            c.addFilter(.blur(radius: 24 * u))
            c.drawLayer { l in
                l.fill(Path(ellipseIn: CGRect(x: W * 0.12, y: sc.cy - p.lineHeight * 0.95, width: W * 0.76, height: p.lineHeight * 1.9)),
                       with: .color(pal.zenith.alpha(0.42).color))
            }
        }

        // Glow of the sung words, in the aurora's light (and its reflection, a little softer).
        func glowLayer(_ c: inout GraphicsContext) {
            var g = c
            g.blendMode = .plusLighter
            g.addFilter(.blur(radius: fs * 0.24))
            g.drawLayer { l in
                for w in placed where w.glow > 0.01 {
                    var q = l
                    q.clip(to: Path(CGRect(x: w.x - 60 * u, y: -1e5, width: w.edge - w.x + 60 * u, height: 2e5)))
                    q.fill(w.glyphs, with: .color(pal.glow.alpha(min(1, 0.55 * w.glow * (1 + 0.4 * act.level))).color))
                }
            }
        }
        glowLayer(&ctx)

        for w in placed {
            // Contact shade under the letters so thin strokes hold their edge over the curtains.
            ctx.fill(w.glyphs.offsetBy(dx: 0, dy: fs * 0.04), with: .color(.black.opacity(0.45 * w.alpha)))
            wipe(&ctx, w.glyphs, x: w.x, edge: w.edge, feather: w.feather, lit: w.lit,
                 unlit: unlitColor.alpha(w.alpha), litColor: litColor.alpha(w.alpha))
            // The aurora rakes across the letters from above: its light follows the curtain overhead.
            let x0 = w.x, x1 = w.x + max(w.width, 1)
            var stops: [Gradient.Stop] = []
            for k in 0...6 {
                let f = Double(k) / 6
                let a = lightAt(x0 + (x1 - x0) * f) * (0.13 + 0.09 * act.level) * w.alpha
                stops.append(.init(color: skyLight.alpha(min(1, a)).color, location: f))
            }
            var c = ctx
            c.blendMode = .plusLighter
            c.fill(w.glyphs, with: .linearGradient(Gradient(stops: stops), startPoint: CGPoint(x: x0, y: 0), endPoint: CGPoint(x: x1, y: 0)))
            if w.lit {
                // A thin rim of aurora light keeps the letter edge crisp against the moving curtains.
                ctx.stroke(w.glyphs, with: .color(pal.hot.alpha(min(1, (0.20 + 0.16 * act.level) * w.on * w.alpha)).color),
                           style: StrokeStyle(lineWidth: max(0.7, 1.0 * u), lineJoin: .round))
            }
        }

        // The lake mirrors the line (darker, softened by the water).
        guard sc.H > sc.shore else { return }
        var r = ctx
        r.clip(to: Path(CGRect(x: 0, y: sc.shore + 1, width: W, height: sc.H - sc.shore)))
        r.translateBy(x: 0, y: 2 * sc.shore)
        r.scaleBy(x: 1, y: -1)
        glowLayer(&r)
        // Still water smears a reflection a little up and down and the swell sways it sideways.
        var m = r
        m.opacity = 0.34
        m.addFilter(.blur(radius: 1.2 * u))
        m.drawLayer { l in
            for (k, (dy, a)) in reflectionSmear.enumerated() {
                var q = l
                q.opacity = a
                q.translateBy(x: sin(Double(k) * 2.3 + tm * 0.9) * 1.4 * u, y: dy * u)
                for w in placed {
                    wipe(&q, w.glyphs, x: w.x, edge: w.edge, feather: w.feather, lit: w.lit,
                         unlit: unlitColor.alpha(w.alpha * 0.8), litColor: litColor.alpha(w.alpha))
                }
            }
        }
    }

    /// Offsets (units) and weights of the copies that make a word's reflection.
    static let reflectionSmear: [(Double, Double)] = [(-3.5, 0.30), (-1.2, 0.55), (0, 1.0), (1.6, 0.55), (4.0, 0.30)]

    /// The word unlit, then lit up to `edge` with a soft feathered edge.
    private static func wipe(_ ctx: inout GraphicsContext, _ path: Path, x: Double, edge: Double, feather: Double, lit: Bool,
                             unlit: RGBA, litColor: RGBA) {
        let done = edge - feather >= x + path.boundingRect.width + 1
        if !done { ctx.fill(path, with: .color(unlit.color)) }
        guard lit else { return }
        var l = ctx
        if !done {
            l.clipToLayer { m in
                m.fill(Path(CGRect(x: x - feather * 2, y: -1e5, width: edge - x + feather * 3, height: 2e5)),
                       with: .linearGradient(Gradient(colors: [.white, .clear]),
                                             startPoint: CGPoint(x: edge - feather, y: 0), endPoint: CGPoint(x: edge + feather, y: 0)))
            }
        }
        l.fill(path, with: .color(litColor.color))
    }

    // MARK: Twinkles and dust

    /// A few bright stars scintillate (more near the horizon, where the air is thicker).
    private static func drawTwinkles(_ p: EffectLayout, sc: Scene, t: Double, pal: AuroraPalette, detail: Double,
                                     ctx: inout GraphicsContext) {
        let u = sc.u
        let count = Int(Double(sc.W > 900 ? 22 : 14) * detail)
        var c = ctx
        c.blendMode = .plusLighter
        for i in 0..<count {
            let (a, b, k) = hash3(i, 8, 41, p.seed)
            let x = a * sc.W
            let y = sc.top + (sc.shore - sc.top) * (0.05 + 0.78 * b)
            let low = smoothstep(0.4, 0.85, b)
            let tw = 0.5 + 0.5 * sin(t * (1.6 + 2.2 * k) + a * 40) * sin(t * (0.7 + 0.9 * b) + k * 17)
            let mag = 0.25 + 0.75 * k * k
            let alpha = mag * (0.35 + 0.65 * tw * (0.5 + 0.5 * low)) * (1 - 0.6 * low)
            let r = (0.5 + 0.9 * mag) * u
            let col = (k < 0.5 ? pal.starCool : pal.starWarm).alpha(min(1, 0.85 * alpha))
            c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(col.color))
            let halo = r * 3.4
            c.fill(Path(ellipseIn: CGRect(x: x - halo, y: y - halo, width: halo * 2, height: halo * 2)),
                   with: .radialGradient(Gradient(colors: [col.alpha(0.28).color, col.alpha(0).color]),
                                         center: CGPoint(x: x, y: y), startRadius: 0, endRadius: halo))
        }
    }

    /// Diamond dust: a few ice crystals drifting in the cold air close by, glinting in the aurora light.
    private static func drawDust(_ p: EffectLayout, sc: Scene, t: Double, pal: AuroraPalette, detail: Double,
                                 act: Activity, ctx: inout GraphicsContext) {
        let u = sc.u, W = sc.W
        let count = Int(28 * detail)
        guard count > 0 else { return }
        var c = ctx
        c.blendMode = .plusLighter
        let col = pal.green.mix(RGBA(0.85, 0.92, 1), 0.6)
        for i in 0..<count {
            let (a, b, k) = hash3(i, 9, 23, p.seed)
            let fall = (0.006 + 0.010 * k) * sc.sky
            var x = a * W + sin(t * (0.13 + 0.09 * b) + k * 6.283) * 14 * u * (0.4 + k) + t * 3 * u * (0.2 + k)
            x = x.truncatingRemainder(dividingBy: W); if x < 0 { x += W }
            let span = sc.H - sc.top
            var y = sc.top + (b * span + t * fall).truncatingRemainder(dividingBy: span)
            if y < sc.top { y += span }
            let glint = pow(max(0, sin(t * (0.9 + 1.3 * k) + a * 31)), 12)
            let alpha = (0.05 + 0.10 * (0.5 + 0.5 * act.level) + 0.45 * glint) * (0.4 + 0.6 * a)
            let r = (0.5 + 0.9 * k * k) * u
            c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(col.alpha(min(1, alpha)).color))
        }
    }

    // MARK: Plates

    /// Night sky and lake: gradient, airglow, Milky Way, stars, and the lake mirroring them.
    private static func makeBackPlate(_ sc: Scene, pal: AuroraPalette, seed: UInt64, low: Bool) -> CGImage? {
        let W = sc.W, H = sc.H, u = sc.u
        guard W > 1, H > 1, let cg = plateContext(W, H, y0: 0) else { return nil }
        let shore = sc.shore
        let skyH = max(shore - sc.top, 1)

        // Sky: deep zenith to a paler horizon, with the green airglow band 5-15 degrees up.
        cgLinear(cg, rect: CGRect(x: 0, y: 0, width: W, height: shore), y0: sc.top, y1: shore,
                 [(0, pal.zenith), (0.55, pal.zenith.mix(pal.horizon, 0.38)), (0.86, pal.horizon), (1, pal.horizon.mix(pal.horizonGlow, 0.6))])
        cgLinear(cg, rect: CGRect(x: 0, y: shore - skyH * 0.42, width: W, height: skyH * 0.42), y0: shore - skyH * 0.42, y1: shore,
                 [(0, pal.airglow.alpha(0)), (0.55, pal.airglow.alpha(0.07)), (0.82, pal.airglow.alpha(0.045)), (1, pal.airglow.alpha(0.0))])

        // Milky Way: a faint band of unresolved stars with dark dust lanes, rising from the left.
        let mwStart = CGPoint(x: W * 0.06, y: shore + skyH * 0.05)
        let mwEnd = CGPoint(x: W * 0.80, y: sc.top - skyH * 0.10)
        func mw(_ f: Double) -> (CGPoint, CGPoint) {      // a point on the band's spine, and its unit normal
            let bend = sin(f * .pi) * skyH * 0.10
            let x = mwStart.x + (mwEnd.x - mwStart.x) * f
            let y = mwStart.y + (mwEnd.y - mwStart.y) * f - bend
            let dx = mwEnd.x - mwStart.x, dy = mwEnd.y - mwStart.y - cos(f * .pi) * .pi * skyH * 0.10
            let len = max(hypot(dx, dy), 1)
            return (CGPoint(x: x, y: y), CGPoint(x: -dy / len, y: dx / len))
        }
        let bandW = min(W, skyH) * 0.16
        cg.saveGState()
        cg.clip(to: CGRect(x: 0, y: 0, width: W, height: shore))
        let blobs = low ? 40 : 70
        for i in 0..<blobs {
            let (a, b, c) = hash3(i, 61, 5, seed)
            let (pt, nrm) = mw(a)
            let off = (b - 0.5) * bandW * 0.8
            let r = bandW * (0.45 + 0.7 * c)
            let core = 0.55 + 0.45 * sin(a * .pi)
            cgBlob(cg, CGPoint(x: pt.x + nrm.x * off, y: pt.y + nrm.y * off), r, pal.milky.alpha(0.030 * core))
        }
        // Dust lanes, a little off the spine.
        for i in 0..<(low ? 16 : 28) {
            let (a, b, c) = hash3(i, 62, 9, seed)
            let (pt, nrm) = mw(0.12 + 0.8 * a)
            let off = (0.05 + 0.18 * (b - 0.5)) * bandW
            let r = bandW * (0.12 + 0.20 * c)
            cgBlob(cg, CGPoint(x: pt.x + nrm.x * off, y: pt.y + nrm.y * off), r, pal.zenith.alpha(0.38))
        }
        // Unresolved stars crowding the band.
        let dust = low ? 260 : 620
        for i in 0..<dust {
            let (a, b, c) = hash3(i, 63, 3, seed)
            let (pt, nrm) = mw(a)
            let g = (b + c + hash3(i, 64, 4, seed).0 - 1.5) * 0.9      // roughly Gaussian across the band
            let x = pt.x + nrm.x * g * bandW, y = pt.y + nrm.y * g * bandW
            guard y < shore - 2 else { continue }
            let r = max(0.32, 0.45 * u) * (0.7 + 0.6 * c)
            cg.setFillColor(red: 0.92, green: 0.92, blue: 0.95, alpha: (0.18 + 0.30 * c) * (1 - abs(g)))
            cg.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
        }
        cg.restoreGState()

        // Stars by magnitude: most faint, a few bright with a soft halo; extinction near the horizon.
        let count = Int(min(low ? 300 : 900, max(60, W * skyH / (low ? 2600 : 1300))))
        var reflections: [(CGPoint, Double, RGBA)] = []
        for i in 0..<count {
            let (a, b, c) = hash3(i, 3, 71, seed)
            let (m, tint, _) = hash3(i, 5, 13, seed)
            let x = a * W
            let y = sc.top + skyH * b * 0.98
            let ext = 1 - 0.75 * smoothstep(0.55, 1.0, b)
            let mag = m * m * m
            let r = max(0.38, (0.42 + 1.15 * mag) * u)
            let col = (tint < 0.35 ? pal.starCool : (tint < 0.8 ? RGBA(0.94, 0.95, 1) : pal.starWarm))
            let alpha = (0.25 + 0.75 * (0.35 * c + 0.65 * mag)) * ext
            if mag > 0.42 {
                cgBlob(cg, CGPoint(x: x, y: y), r * 3.6, col.alpha(0.20 * alpha))
            }
            cg.setFillColor(red: col.r, green: col.g, blue: col.b, alpha: min(1, alpha))
            cg.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            if mag > 0.3 { reflections.append((CGPoint(x: x, y: y), r, col.alpha(alpha))) }
        }

        // The lake: the sky mirrored about the far shore, darker with depth (less reflection
        // looking down into the water close by), with the brighter stars trembling in it.
        let lakeH = H - shore
        if lakeH > 0 {
            let reach = min(lakeH / skyH, 1)
            cgLinear(cg, rect: CGRect(x: 0, y: shore, width: W, height: lakeH), y0: shore, y1: H,
                     [(0, pal.horizon.mix(pal.horizonGlow, 0.6).mix(pal.water, 0.35)),
                      (0.25, pal.horizon.mix(pal.water, 0.45)),
                      (1, pal.horizon.mix(pal.zenith, min(1, reach * 1.2)).mix(pal.water, 0.62))])
            cgLinear(cg, rect: CGRect(x: 0, y: shore, width: W, height: lakeH), y0: shore - skyH * 0.42 * 0 + 0, y1: shore + min(skyH * 0.42, lakeH),
                     [(0, pal.airglow.alpha(0.03)), (0.6, pal.airglow.alpha(0.04)), (1, pal.airglow.alpha(0))])
            for (pt, r, col) in reflections {
                let y = sc.mirror(pt.y)
                guard y < H + r, y > shore + 1 else { continue }
                let depth = (y - shore) / lakeH
                cg.setFillColor(red: col.r, green: col.g, blue: col.b, alpha: col.a * 0.42 * (1 - 0.5 * depth))
                cg.fillEllipse(in: CGRect(x: pt.x - r * 0.9, y: y - r * 1.6, width: r * 1.8, height: r * 3.2))
            }
        }
        return cg.makeImage()
    }

    /// The range, hills and trees, and their reflections in the lake.
    private static func makeFrontPlate(_ sc: Scene, land: AuroraLand, pal: AuroraPalette) -> CGImage? {
        let W = sc.W, H = sc.H, u = sc.u
        let y0 = land.plateTop
        guard W > 1, H - y0 > 1, let cg = plateContext(W, H - y0, y0: y0) else { return nil }
        let shore = sc.shore

        func scenery(_ mirrored: Bool) {
            // Far range: snow catching the skylight, rock ribs and gullies, haze at its foot.
            cg.saveGState()
            cg.addPath(land.range.cgPath)
            cg.clip()
            cgLinear(cg, rect: CGRect(x: 0, y: land.rangeTop, width: W, height: shore - land.rangeTop), y0: land.rangeTop, y1: shore,
                     [(0, pal.snow), (0.45, pal.snow.mix(pal.rock, 0.45)), (1, pal.rock.mix(pal.horizon, 0.25))])
            cg.addPath(land.shade.cgPath)
            let sh = pal.rock.mix(pal.snow, 0.32)
            cg.setFillColor(red: sh.r, green: sh.g, blue: sh.b, alpha: 0.78)
            cg.fillPath()
            cg.addPath(land.ribs.cgPath)
            cg.setFillColor(red: pal.rock.r, green: pal.rock.g, blue: pal.rock.b, alpha: 0.45)
            cg.fillPath()
            cgLinear(cg, rect: CGRect(x: 0, y: shore - sc.sky * 0.08, width: W, height: sc.sky * 0.08), y0: shore - sc.sky * 0.08, y1: shore,
                     [(0, pal.horizon.alpha(0)), (1, pal.horizon.alpha(0.65))])
            cg.restoreGState()
            // Forested hills, then the spruces on them and along the shore.
            cg.addPath(land.hills.cgPath)
            cgFill(cg, pal.forest.mix(pal.horizon, 0.22))
            cg.addPath(land.trees.cgPath)
            cgFill(cg, pal.forest)
            _ = mirrored
        }
        scenery(false)
        if H > shore {
            cg.saveGState()
            cg.clip(to: CGRect(x: 0, y: shore, width: W, height: H - shore))
            cg.saveGState()
            cg.translateBy(x: 0, y: 2 * shore)
            cg.scaleBy(x: 1, y: -1)
            cg.setAlpha(0.86)
            scenery(true)
            cg.restoreGState()
            // Water darkens what it mirrors, more so close by; a bright line where it meets the shore.
            let lakeH = H - shore
            cgLinear(cg, rect: CGRect(x: 0, y: shore, width: W, height: lakeH), y0: shore, y1: H,
                     [(0, pal.water.alpha(0.18)), (1, pal.water.alpha(0.55))])
            cg.setFillColor(red: pal.horizonGlow.r, green: pal.horizonGlow.g, blue: pal.horizonGlow.b, alpha: 0.16)
            cg.fill(CGRect(x: 0, y: shore, width: W, height: max(0.6, 0.7 * u)))
            // Wind lines: long thin streaks where the surface tilts towards the brighter sky.
            let lines = Int(min(90, max(16, lakeH / (2.4 * u))))
            for i in 0..<lines {
                let (a, b, c) = hash3(i, 77, 19, UInt64(bitPattern: Int64(W.rounded())) &+ 5)
                let depth = pow(b, 1.7)
                let y = shore + 2 + depth * (lakeH - 2)
                let len = W * (0.05 + 0.30 * c) * (0.4 + depth)
                let x = a * W - len / 2
                let th = max(0.5, (0.5 + 1.4 * depth) * u)
                let col = pal.horizonGlow.mix(pal.airglow, 0.3)
                cg.setFillColor(red: col.r, green: col.g, blue: col.b, alpha: (0.035 + 0.05 * c) * (1 - 0.4 * depth))
                cg.fill(CGRect(x: x, y: y, width: len, height: th))
            }
            cg.restoreGState()
        }
        return cg.makeImage()
    }

    private static func plateContext(_ W: Double, _ H: Double, y0: Double) -> CGContext? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let scale = plateScale(W)
        let pxW = max(1, Int((W * scale).rounded())), pxH = max(1, Int((H * scale).rounded()))
        guard let cg = CGContext(data: nil, width: pxW, height: pxH, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        cg.translateBy(x: 0, y: CGFloat(pxH))
        cg.scaleBy(x: CGFloat(pxW) / W, y: -CGFloat(pxH) / H)
        cg.translateBy(x: 0, y: -y0)
        return cg
    }

    static func plateScale(_ W: Double) -> Double { min(2.0, 3072.0 / max(W, 1)) }

    private static func cgFill(_ cg: CGContext, _ c: RGBA) {
        cg.setFillColor(red: c.r, green: c.g, blue: c.b, alpha: c.a)
        cg.fillPath()
    }

    private static func cgLinear(_ cg: CGContext, rect: CGRect, y0: Double, y1: Double, _ stops: [(Double, RGBA)]) {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let g = CGGradient(colorsSpace: space,
                                 colors: stops.map { CGColor(srgbRed: $0.1.r, green: $0.1.g, blue: $0.1.b, alpha: $0.1.a) } as CFArray,
                                 locations: stops.map { CGFloat($0.0) }) else { return }
        cg.saveGState()
        cg.clip(to: rect)
        cg.drawLinearGradient(g, start: CGPoint(x: 0, y: y0), end: CGPoint(x: 0, y: y1),
                              options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        cg.restoreGState()
    }

    /// A soft round blob of light (or dark): the colour fading out to its rim.
    private static func cgBlob(_ cg: CGContext, _ c: CGPoint, _ r: Double, _ col: RGBA) {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let g = CGGradient(colorsSpace: space,
                                 colors: [CGColor(srgbRed: col.r, green: col.g, blue: col.b, alpha: col.a),
                                          CGColor(srgbRed: col.r, green: col.g, blue: col.b, alpha: col.a * 0.45),
                                          CGColor(srgbRed: col.r, green: col.g, blue: col.b, alpha: 0)] as CFArray,
                                 locations: [0, 0.45, 1]) else { return }
        cg.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: [])
    }
}

// MARK: - Land

/// The landscape's shapes, built once per canvas: the snowy range (low in the middle), the forested
/// hills in front of it and the spruce silhouettes along the shore.
struct AuroraLand: @unchecked Sendable {
    let range: Path
    let shade: Path
    let ribs: Path
    let snow: Path
    let hills: Path
    let trees: Path
    let rangeTop: Double
    let plateTop: Double

    private static let lock = NSLock()
    private static var cache: [(String, AuroraLand)] = []

    static func make(_ sc: AuroraFX.Scene, seed: UInt64) -> AuroraLand {
        let key = "\(Int(sc.W.rounded()))x\(Int(sc.H.rounded()))|\(Int(sc.top.rounded()))|\(seed)"
        lock.lock()
        if let hit = cache.first(where: { $0.0 == key })?.1 { lock.unlock(); return hit }
        lock.unlock()
        let built = build(sc, seed: seed)
        lock.lock()
        if cache.count >= 4 { cache.removeFirst() }
        cache.append((key, built))
        lock.unlock()
        return built
    }

    /// Height of the range above the shore at x (points).
    static func rangeHeight(_ x: Double, _ sc: AuroraFX.Scene, seed: UInt64) -> Double {
        let xn = x / sc.W
        let side = smoothstep(0.12, 0.50, abs(xn - 0.5))
        let scale = 0.24 * sc.sky
        var n = 0.0, amp = 0.55, f = x / scale
        for o in 0..<5 {
            let v = valueNoise(f + Double(o) * 13.1, seed: seed &+ UInt64(o) &* 977)
            n += amp * (1 - abs(2 * v - 1))
            amp *= 0.47
            f *= 2.07
        }
        let shape = 0.30 + 0.70 * pow(min(n / 1.0, 1), 1.6)
        return sc.sky * (0.030 + (0.025 + 0.24 * pow(side, 1.2)) * shape)
    }

    static func hillHeight(_ x: Double, _ sc: AuroraFX.Scene, seed: UInt64) -> Double {
        let xn = x / sc.W
        let side = smoothstep(0.10, 0.50, abs(xn - 0.5))
        let f = x / (0.14 * sc.sky)
        let n = 0.6 * valueNoise(f, seed: seed &+ 31) + 0.3 * valueNoise(f * 2.3 + 5, seed: seed &+ 37)
            + 0.1 * valueNoise(f * 5.1 + 9, seed: seed &+ 41)
        return sc.sky * (0.006 + (0.008 + 0.075 * pow(side, 1.4)) * n)
    }

    private static func build(_ sc: AuroraFX.Scene, seed: UInt64) -> AuroraLand {
        let W = sc.W, u = sc.u, shore = sc.shore
        let step = max(2.0, 2.5 * u)
        let n = Int(W / step) + 2
        var range = Path(), hills = Path()
        var top = shore
        var ridge: [CGPoint] = []
        range.move(to: CGPoint(x: -2, y: shore + 1))
        for i in 0...n {
            let x = min(Double(i) * step, W + 2) - 1
            let y = shore - rangeHeight(x, sc, seed: seed)
            ridge.append(CGPoint(x: x, y: y))
            range.addLine(to: CGPoint(x: x, y: y))
            top = min(top, y)
        }
        range.addLine(to: CGPoint(x: W + 2, y: shore + 1))
        range.closeSubpath()

        // Shaded flanks: each summit's right-hand face, down to the next saddle, lies in shade (the
        // sky glows brighter behind the left shoulders), which gives the range its relief.
        var shade = Path()
        let win = max(3, Int(0.03 * W / step))
        var i = win
        while i < ridge.count - win {
            let y = ridge[i].y
            var peak = shore - y > 8 * u
            if peak {
                for k in (i - win)...(i + win) where k != i && ridge[k].y < y { peak = false; break }
            }
            guard peak else { i += 1; continue }
            var j = i + 1, lowest = i
            while j < ridge.count - 1 {
                if ridge[j].y > ridge[lowest].y { lowest = j }
                if ridge[j].y < ridge[lowest].y - 4 * u { break }
                j += 1
            }
            let (a, b, _) = hash3(i, 97, 3, seed)
            let top = ridge[i], saddle = ridge[lowest]
            let drop = shore - top.y
            let lean = drop * (0.10 + 0.30 * a)
            var face: [CGPoint] = [top]
            face.append(contentsOf: ridge[(i + 1)...lowest])
            face.append(CGPoint(x: saddle.x + (shore - saddle.y) * 0.12, y: shore + 1))
            // The spur down from the summit, slightly broken.
            for k in stride(from: 5, through: 1, by: -1) {
                let f = Double(k) / 5
                let jog = (hash3(i, 98 + k, 5, seed).0 - 0.5) * drop * 0.10 * (1 - f * 0.5)
                face.append(CGPoint(x: top.x + lean * f + jog, y: top.y + drop * f))
            }
            shade.addLines(face)
            shade.closeSubpath()
            _ = b
            i = max(lowest, i + 1)
        }

        // Rock ribs: dark wedges running down from the ridge along the fall line, breaking up the snow.
        var ribs = Path()
        for i in stride(from: 2, to: ridge.count - 2, by: 1) {
            let (a, b, c) = hash3(i, 91, 7, seed)
            guard a < 0.20 else { continue }
            let p0 = ridge[i]
            let hgt = shore - p0.y
            guard hgt > 6 * u else { continue }
            let slope = (ridge[i + 1].y - ridge[i - 1].y) / (2 * step)
            let dir = slope > 0 ? 1.0 : -1.0
            let len = hgt * (0.06 + 0.22 * b)
            let wdt = (0.7 + 1.8 * c) * u
            let drift = dir * len * (0.35 + 0.5 * abs(slope)) * (0.6 + 0.6 * c)
            ribs.move(to: CGPoint(x: p0.x - wdt * 0.5, y: p0.y + 1))
            ribs.addQuadCurve(to: CGPoint(x: p0.x + drift, y: p0.y + len),
                              control: CGPoint(x: p0.x + drift * 0.3 - wdt, y: p0.y + len * 0.55))
            ribs.addQuadCurve(to: CGPoint(x: p0.x + wdt * 0.5, y: p0.y + 1),
                              control: CGPoint(x: p0.x + drift * 0.3 + wdt, y: p0.y + len * 0.45))
            ribs.closeSubpath()
        }

        var hillRidge: [CGPoint] = []
        hills.move(to: CGPoint(x: -2, y: shore + 1))
        for i in 0...n {
            let x = min(Double(i) * step, W + 2) - 1
            let y = shore - hillHeight(x, sc, seed: seed)
            hillRidge.append(CGPoint(x: x, y: y))
            hills.addLine(to: CGPoint(x: x, y: y))
        }
        hills.addLine(to: CGPoint(x: W + 2, y: shore + 1))
        hills.closeSubpath()

        // Spruces: narrow, layered, denser and taller towards the sides; sparse in the middle.
        var trees = Path()
        var x = -4.0
        var k = 0
        while x < W + 4 {
            let (a, b, c) = hash3(k, 93, 11, seed)
            k += 1
            let xn = x / W
            let side = smoothstep(0.06, 0.46, abs(xn - 0.5))
            x += (1.6 + 4.5 * a) * u * (1.4 - 0.6 * side)
            guard b < 0.18 + 0.82 * side else { continue }
            let i = min(max(Int((x + 1) / step), 0), hillRidge.count - 1)
            let baseY = hillRidge[i].y + (1.5 + 2.5 * c) * u
            let h = sc.sky * (0.012 + 0.07 * pow(side, 1.6) + 0.014 * c) * (0.75 + 0.5 * b)
            addSpruce(&trees, x: x, baseY: baseY, h: h, seed: seed, k: k, u: u)
        }
        return AuroraLand(range: range, shade: shade, ribs: ribs, snow: range, hills: hills, trees: trees, rangeTop: top,
                          plateTop: max(0, floor(top - 4)))
    }

    private static func addSpruce(_ p: inout Path, x: Double, baseY: Double, h: Double, seed: UInt64, k: Int, u: Double) {
        let tiers = max(4, min(11, Int(h / (2.2 * u))))
        let apex = CGPoint(x: x, y: baseY - h)
        var right: [CGPoint] = [], left: [CGPoint] = []
        for t in 1...tiers {
            let f = Double(t) / Double(tiers)
            let (a, b, _) = hash3(k, 95 + t, 13, seed)
            let y = baseY - h + h * 0.92 * pow(f, 0.92)
            let hw = h * (0.05 + 0.17 * f) * (0.8 + 0.4 * a)
            let tierH = h * 0.92 / Double(tiers)
            right.append(CGPoint(x: x + hw, y: y + tierH * 0.15))
            right.append(CGPoint(x: x + hw * (0.30 + 0.2 * b), y: y + tierH * 0.45))
            left.append(CGPoint(x: x - hw * (0.95 + 0.1 * b), y: y + tierH * 0.15))
            left.append(CGPoint(x: x - hw * (0.30 + 0.2 * a), y: y + tierH * 0.45))
        }
        p.move(to: apex)
        p.addLines([apex] + right + [CGPoint(x: x + max(0.5, 0.06 * h), y: baseY + h * 0.03),
                                     CGPoint(x: x - max(0.5, 0.06 * h), y: baseY + h * 0.03)] + left.reversed())
        p.closeSubpath()
    }
}

// MARK: - Plate cache

struct AuroraPlateKey: Hashable {
    let w: Int, h: Int, top: Int, shore: Int
    let seed: UInt64
    let low: Bool
    let colors: [Int]

    init(sc: AuroraFX.Scene, pal: AuroraPalette, seed: UInt64, lowPower: Bool) {
        w = Int(sc.W.rounded()); h = Int(sc.H.rounded()); top = Int(sc.top.rounded()); shore = Int(sc.shore)
        self.seed = seed
        low = lowPower
        let tones: [RGBA] = [pal.zenith, pal.horizon, pal.horizonGlow, pal.airglow, pal.milky, pal.rock, pal.snow, pal.forest,
                             pal.water, pal.starCool, pal.starWarm]
        var out: [Int] = []
        for c in tones {
            out.append(Int((c.r * 1000).rounded()))
            out.append(Int((c.g * 1000).rounded()))
            out.append(Int((c.b * 1000).rounded()))
        }
        colors = out
    }
}

enum AuroraPlates {
    private static let lock = NSLock()
    private static var entries: [(AuroraPlateKey, Bool, CGImage)] = []

    static func image(key: AuroraPlateKey, front: Bool, _ render: () -> CGImage?) -> CGImage? {
        lock.lock()
        if let hit = entries.first(where: { $0.0 == key && $0.1 == front })?.2 { lock.unlock(); return hit }
        lock.unlock()
        guard let built = render() else { return nil }
        lock.lock()
        if entries.first(where: { $0.0 == key && $0.1 == front }) == nil {
            if entries.count >= 4 { entries.removeFirst() }
            entries.append((key, front, built))
        }
        lock.unlock()
        return built
    }
}

// MARK: - Palette

/// The aurora's colours. By default a natural aurora: green 557.7 nm border, red 630 nm crown, a
/// touch of blue-violet at the top and a pink N2 fringe in surges, over a deep blue night. With an
/// album (or a coloured highlight) the emission mix leans towards it while staying an aurora: warm
/// covers get a strong red crown and a yellower green, blue ones a teal border with violet tops,
/// pink ones strong pink fringes. The night, the snow and the water take the album's dark tones.
struct AuroraPalette {
    let green: RGBA, red: RGBA, violet: RGBA, pink: RGBA
    let wRed: Double, wViolet: Double, wPink: Double
    let hot: RGBA
    let glow: RGBA
    let zenith: RGBA, horizon: RGBA, horizonGlow: RGBA, airglow: RGBA, milky: RGBA
    let rock: RGBA, snow: RGBA, forest: RGBA, water: RGBA
    let starCool: RGBA, starWarm: RGBA
    let gain: Double

    init(colors: LyricColors, background: AlbumBackground?) {
        let hl = RGBA(colors.highlight.r, colors.highlight.g, colors.highlight.b)
        var (hue, sat, _) = auroraHSV(hl)
        if sat < 0.15, let bg = background {
            for c in [bg.light, bg.surface] {
                let v = auroraHSV(RGBA(c.r, c.g, c.b))
                if v.1 >= 0.15 { hue = v.0; sat = v.1; break }
            }
        }
        let pull = (background == nil ? 0.22 : 0.85) * smoothstep(0.12, 0.45, sat)
        func near(_ c: Double, _ w: Double) -> Double { let d = abs(auroraHueDelta(hue, c)) / w; return exp(-d * d) }
        let warm = near(0.04, 0.09), blue = near(0.59, 0.09), cyan = near(0.50, 0.07)
        let violet = near(0.76, 0.08), pinkish = near(0.91, 0.07)

        let gHue = auroraWrap(0.365 + pull * min(max(auroraHueDelta(0.365, hue), -0.035), 0.13))
        let rHue = auroraWrap(0.965 + pull * min(max(auroraHueDelta(0.965, hue), -0.06), 0.08))
        green = RGBA.hsv(gHue, 0.80 - 0.10 * pull * cyan, 1.0)
        red = RGBA.hsv(rHue, 0.82, 1.0)
        self.violet = RGBA.hsv(auroraWrap(0.70 + 0.05 * pull * (violet - blue)), 0.62, 1.0)
        pink = RGBA.hsv(auroraWrap(0.925 + 0.04 * pull * (pinkish - warm)), 0.58, 1.0)
        wRed = 0.6 + pull * (1.1 * warm + 0.45 * pinkish + 0.35 * violet)
        wViolet = 0.5 + pull * (0.9 * blue + 0.7 * violet + 0.35 * cyan)
        wPink = 0.45 + pull * (1.1 * pinkish + 0.45 * violet + 0.35 * warm)
        hot = green.mix(RGBA(1, 1, 1), 0.45)
        glow = green.mix(RGBA(1, 1, 1), 0.38)

        // The night and the land take the album's dark tones, kept dark and believable.
        func toLum(_ c: RGBA, _ l: Double) -> RGBA {
            let cur = max(0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b, 1e-4)
            let k = l / cur
            return RGBA(min(1, c.r * k), min(1, c.g * k), min(1, c.b * k))
        }
        var zen = RGBA(0.008, 0.013, 0.036), hor = RGBA(0.040, 0.058, 0.090)
        var tint = RGBA(0.30, 0.40, 0.60)
        if let bg = background {
            let sh = RGBA(bg.shadow.r, bg.shadow.g, bg.shadow.b), su = RGBA(bg.surface.r, bg.surface.g, bg.surface.b)
            zen = zen.mix(toLum(sh.mix(su, 0.3), 0.015), 0.7)
            hor = hor.mix(toLum(su, 0.065), 0.68)
            tint = tint.mix(toLum(su, 0.40), 0.55)
        }
        zenith = zen
        horizon = hor
        horizonGlow = hor.mix(RGBA(0.30, 0.32, 0.34), 0.18)
        airglow = RGBA(0.38, 0.78, 0.52).mix(green, 0.35)
        milky = RGBA(0.86, 0.84, 0.80).mix(tint, 0.15)
        rock = RGBA(0.020, 0.025, 0.036).mix(toLum(tint, 0.022), 0.4)
        snow = RGBA(0.24, 0.275, 0.33).mix(toLum(tint, 0.27), 0.3)
        forest = RGBA(0.006, 0.009, 0.012)
        water = RGBA(0.004, 0.008, 0.016).mix(toLum(tint, 0.008), 0.4)
        starCool = RGBA(0.78, 0.86, 1.0)
        starWarm = RGBA(1.0, 0.86, 0.68)
        gain = 1.0
    }
}

private func auroraWrap(_ h: Double) -> Double { h - floor(h) }

/// Signed shortest hue difference from a to b, in turns (-0.5...0.5).
private func auroraHueDelta(_ a: Double, _ b: Double) -> Double {
    var d = auroraWrap(b - a)
    if d > 0.5 { d -= 1 }
    return d
}

private func auroraHSV(_ c: RGBA) -> (Double, Double, Double) {
    let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b), d = mx - mn
    var h = 0.0
    if d > 0 {
        if mx == c.r { h = (c.g - c.b) / d } else if mx == c.g { h = (c.b - c.r) / d + 2 } else { h = (c.r - c.g) / d + 4 }
        h /= 6; if h < 0 { h += 1 }
    }
    return (h, mx == 0 ? 0 : d / mx, mx)
}
