import SwiftUI

// MARK: - Stardust

/// Words condense out of a living cosmic dust field.
///
/// The scene has three depth planes: slow nebula clouds and parallax stars behind, a lens-like
/// bokeh layer in the middle, and the lyric grains in front. Every lyric grain is born in a loose
/// gravitational orbit around its word, spirals inward, locks onto a glyph sample, then shimmers
/// while the voice crosses the word. When the line ends the grains are caught by a spiral breeze
/// and blown out through the depth planes.
///
/// The physical model stays cheap:
///   grains     jittered off the sampling grid, power-law sizes and magnitudes, three colour
///              temperatures; tiny ones are squares, the rest discs
///   focus      a grain's circle of confusion grows with its distance from the focal plane
///   motion     a grain is drawn from where it was a shutter ago to where it is: a light streak
///   depth      grains are batched into far / middle / near paths and drawn back to front
///   bloom      only lit, bright light blooms: a tight and a wide layer fed by lit grains and letters
enum StardustFX {
    static let options = EffectBuilder.Options(baseSize: 74, wrap: 0.76, lineSpacing: 1.24, dotPitch: 0.044, weight: .heavy)

    /// The loose dust of a line appears this long before it starts.
    static let enter = 1.4
    /// A new line pushes the older ones up over this window, ending just before it starts.
    static let push = 0.85
    /// A grain's breeze takes this long; grains leave over `blowSpread` s of stagger.
    static let blowTime = 1.25, blowSpread = 0.45

    static func spans(_ d: EffectLayoutDraft) -> [EffectSpan] {
        let end = d.lines.last?.end ?? 0
        var out = d.lines.map { EffectSpan(from: $0.start - enter - 0.02, to: $0.end + 2.0, fps: 120) }
        // The dust field keeps breathing between lines, at a lower rate.
        if end > 0 { out.append(EffectSpan(from: 0, to: end + 2, fps: 60)) }
        return out
    }

    /// When a line starts to come apart: just after its last word, or shortly before it hands off.
    @inline(__always) static func dissolveStart(_ l: ELine) -> Double {
        min(l.end, max(l.lastWordEnd - 0.1, l.end - 0.4))
    }

    // Batching: grains go into (depth, state, temperature, level) buckets.
    private static let levels = 16
    private static let temps = 3
    private static let depths = 3

    static func draw(_ p: EffectLayout, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let fs = p.fontSize, u = p.unit
        let motion = env.reduceMotion ? 0.28 : 1.0
        let pitch = (options.dotPitch ?? 0.044) * fs
        let cy = p.centreY(env)
        let shutter = 1.0 / 60 * motion

        // Palette. Text from the album (resting dust), highlight for the light; hot cores go toward
        // white (an over-exposed emitter), colour lives in the halo.
        let white = RGBA(1, 1, 1)
        let warm = RGBA(1.0, 0.83, 0.64), cool = RGBA(0.70, 0.83, 1.0)
        let text = RGBA(env.colors.text.r, env.colors.text.g, env.colors.text.b)
        let flare = env.colors.highlight.saturated(0.35, value: 1)
        let unlitCol = [text.mix(cool, 0.22), text, text.mix(warm, 0.2)]
        let litCol = [flare.mix(white, 0.55).mix(cool, 0.12), flare.mix(white, 0.5), flare.mix(white, 0.42).mix(warm, 0.14)]
        let haloCol = flare
        let bokehBase = env.albumBackground.map { $0.light.mix(flare, 0.5) } ?? flare.mix(white, 0.35)
        let nebulaA = env.albumBackground.map { $0.light.mix(flare, 0.35) } ?? flare.mix(cool, 0.35)
        let nebulaB = env.albumBackground.map { $0.surface.mix(flare, 0.28) } ?? flare.mix(warm, 0.25)

        // Lines on stage.
        let last = p.line(at: t, lead: enter)
        guard last >= 0 else { return }
        var stage: [ELine] = []
        var sceneVis = 0.0
        for j in max(0, last - 4)...last {
            let l = p.lines[j]
            let ds = dissolveStart(l)
            guard t >= l.start - enter, t < ds + blowSpread + blowTime + 0.05 else { continue }
            stage.append(l)
            sceneVis = max(sceneVis, smoothstep(l.start - enter, l.start - enter + 1.0, t) * (1 - smoothstep(ds, ds + 1.7, t)))
        }
        guard !stage.isEmpty else { return }

        // MARK: Volumetric nebula clouds (behind everything)
        if sceneVis > 0.01 {
            do {
                var l = ctx
                l.blendMode = .plusLighter
                for i in 0..<4 {
                    let (a, b, c) = hash3(i, 701, 4, p.seed)
                    let (d, e, _) = hash3(i, 702, 4, p.seed)
                    let R = (p.W * (0.22 + 0.22 * c) + p.H * 0.1) * (env.surface == .fullScreen ? 1.15 : 1)
                    let drift = t * (0.008 + 0.012 * d) * motion
                    let x = p.W * (0.12 + 0.76 * a) + sin(drift + e * 9) * p.W * 0.06
                    let y = cy + (b - 0.5) * p.H * 0.55 + cos(drift * 0.8 + c * 7) * p.H * 0.04
                    let tint = i.isMultiple(of: 2) ? nebulaA : nebulaB
                    let alpha = (0.045 + 0.045 * e) * sceneVis * (env.lowPower ? 0.7 : 1)
                    let ctr = CGPoint(x: x, y: y)
                    let g = Gradient(stops: [
                        .init(color: tint.alpha(alpha * 0.9).color, location: 0),
                        .init(color: tint.alpha(alpha * 0.55).color, location: 0.35),
                        .init(color: tint.alpha(alpha * 0.18).color, location: 0.72),
                        .init(color: tint.alpha(0).color, location: 1),
                    ])
                    l.fill(FX.circle(ctr, R), with: .radialGradient(g, center: ctr, startRadius: 0, endRadius: R))
                }
            }
        }

        // MARK: Parallax star field + rare shooting stars
        if sceneVis > 0.01 {
            let starCount = env.lowPower ? 90 : 220
            var stars = [Path](repeating: Path(), count: depths * 4)
            for i in 0..<starCount {
                let (a, b, c) = hash3(i, 811, 5, p.seed)
                let (d, e, g) = hash3(i, 812, 5, p.seed)
                let depth = min(depths - 1, Int(e * Double(depths)))
                let speed = (0.8 + 2.8 * d) * motion
                let span = p.W + 40
                let x = (a * span + t * speed * u).truncatingRemainder(dividingBy: span) - 20
                let y = cy + (b - 0.5) * p.H * 1.05 + sin(t * (0.12 + 0.2 * c) * motion + g * 18) * (2 + 4 * Double(depth)) * u
                let twinkle = 0.55 + 0.45 * sin(t * (0.9 + 2.1 * d) * motion + c * 37)
                let alpha = (0.12 + 0.38 * c) * twinkle * sceneVis * (0.55 + 0.15 * Double(depth))
                let r = (0.35 + 1.1 * c * c) * u * (0.65 + 0.25 * Double(depth))
                let lv = min(3, Int(alpha * 4))
                if alpha > 0.02 { stars[depth * 4 + lv].addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)) }
            }
            do {
                var l = ctx
                l.blendMode = .plusLighter
                for depth in 0..<depths {
                    for lv in 1..<4 where !stars[depth * 4 + lv].isEmpty {
                        l.fill(stars[depth * 4 + lv], with: .color(white.mix(cool, 0.18).alpha(Double(lv) / 4 * 0.55).color))
                    }
                }
                // Two slow shooting stars, each with a long tapered tail.
                for i in 0..<2 {
                    let (a, b, c) = hash3(i, 821, 2, p.seed)
                    let phase = (t * (0.045 + 0.025 * a) + b * 0.73 + Double(i) * 0.41).truncatingRemainder(dividingBy: 1)
                    guard phase < 0.11 else { continue }
                    let k = phase / 0.11
                    let x0 = p.W * (0.08 + 0.84 * c), y0 = cy - p.H * (0.18 + 0.25 * a)
                    let dx = p.W * 0.22, dy = p.H * 0.1
                    let head = CGPoint(x: x0 + dx * k, y: y0 + dy * k)
                    let tail = CGPoint(x: head.x - dx * 0.22, y: head.y - dy * 0.22)
                    var path = Path()
                    path.move(to: tail)
                    path.addLine(to: head)
                    l.stroke(path, with: .linearGradient(Gradient(colors: [white.alpha(0).color, white.alpha(0.55 * sceneVis).color]),
                                                         startPoint: tail, endPoint: head), lineWidth: 1.1 * u)
                }
            }
        }

        // MARK: Bokeh behind: flat discs with a brighter rim and a short soft edge (a real lens), not blurs.
        if sceneVis > 0.01 {
            let count = env.lowPower ? 7 : 14
            for i in 0..<count {
                let (a, b, c) = hash3(i, 911, 3, p.seed)
                let (d, e, _) = hash3(i, 912, 3, p.seed)
                let R = (7 + 34 * c * c) * u * (env.surface == .fullScreen ? 1.25 : 1)
                let span = p.W + 4 * R
                let x = (a * span + t * (1.8 + 5.5 * d) * u * motion).truncatingRemainder(dividingBy: span) - 2 * R
                let y = cy + (b - 0.5) * min(p.H * 0.95, fs * 10) + sin(t * 0.21 * motion + e * 12) * 10 * u
                let tint = e < 0.33 ? bokehBase.mix(cool, 0.35) : (e > 0.7 ? bokehBase.mix(warm, 0.35) : bokehBase)
                let a0 = (0.04 + 0.07 * b * (1 - c)) * sceneVis
                let g = Gradient(stops: [
                    .init(color: tint.alpha(a0 * 0.58).color, location: 0),
                    .init(color: tint.alpha(a0 * 0.72).color, location: 0.76),
                    .init(color: tint.alpha(a0 * 1.0).color, location: 0.93),
                    .init(color: tint.alpha(0).color, location: 1),
                ])
                let ctr = CGPoint(x: x, y: y)
                ctx.fill(FX.circle(ctr, R), with: .radialGradient(g, center: ctr, startRadius: 0, endRadius: R))
            }
        }

        // MARK: Grains
        var unlit = [Path](repeating: Path(), count: temps * levels)
        var lit = [Path](repeating: Path(), count: temps * levels)
        var bloom = [Path](repeating: Path(), count: 8)
        var bodyLit = [Path](repeating: Path(), count: 8)
        var bodyHot = [Path](repeating: Path(), count: 8)
        var haze = Path()
        var hazeAlpha = 0.0
        var coreUnlit = Path()
        var coreUnlitAlpha = 0.0
        var glints: [(CGPoint, Double, Double)] = []
        var wells: [(CGPoint, Double, Double)] = []

        @inline(__always) func level(_ a: Double) -> Int { min(levels - 1, Int(a * Double(levels - 1) + 0.5)) }
        @inline(__always) func bucket(_ temp: Int, _ lv: Int) -> Int { temp * levels + lv }
        // Depth used to pick a separate fill per plane; folding its alpha factor into the level
        // draws the same light with a third of the fills (the grains are too small to show order).
        let unlitDepthK = (0..<depths).map { 0.68 + 0.16 * Double($0) }
        let litDepthK = (0..<depths).map { 0.82 + 0.14 * Double($0) }

        /// Adds a grain (a dot or, when it moved during the shutter, a streak) to a path.
        @inline(__always) func grain(_ path: inout Path, _ p1: CGPoint, _ p0: CGPoint, _ r: Double) {
            let dx = p1.x - p0.x, dy = p1.y - p0.y
            let len = (dx * dx + dy * dy).squareRoot()
            if len < r * 0.9 {
                if r < 0.85 {
                    let s = r * 1.77
                    path.addRect(CGRect(x: p1.x - s / 2, y: p1.y - s / 2, width: s, height: s))
                } else {
                    // A few pixels across: an octagon reads as a disc and rasterizes far faster.
                    let q = r * 0.4142
                    path.move(to: CGPoint(x: p1.x + r, y: p1.y - q))
                    path.addLine(to: CGPoint(x: p1.x + r, y: p1.y + q))
                    path.addLine(to: CGPoint(x: p1.x + q, y: p1.y + r))
                    path.addLine(to: CGPoint(x: p1.x - q, y: p1.y + r))
                    path.addLine(to: CGPoint(x: p1.x - r, y: p1.y + q))
                    path.addLine(to: CGPoint(x: p1.x - r, y: p1.y - q))
                    path.addLine(to: CGPoint(x: p1.x - q, y: p1.y - r))
                    path.addLine(to: CGPoint(x: p1.x + q, y: p1.y - r))
                    path.closeSubpath()
                }
                return
            }
            let ux = dx / len, uy = dy / len, nx = -uy * r, ny = ux * r
            let mx = (p0.x + p1.x) / 2, my = (p0.y + p1.y) / 2
            path.move(to: CGPoint(x: p0.x - ux * r * 0.5, y: p0.y - uy * r * 0.5))
            path.addLine(to: CGPoint(x: mx + nx * 0.6, y: my + ny * 0.6))
            path.addLine(to: CGPoint(x: p1.x + nx, y: p1.y + ny))
            path.addLine(to: CGPoint(x: p1.x + ux * r, y: p1.y + uy * r))
            path.addLine(to: CGPoint(x: p1.x - nx, y: p1.y - ny))
            path.addLine(to: CGPoint(x: mx - nx * 0.6, y: my - ny * 0.6))
            path.closeSubpath()
        }

        for l in stage {
            let li = l.index
            // Each later line pushes this one up by the distance between their blocks.
            var lift = 0.0
            if li + 1 < p.lines.count {
                for j in (li + 1)...min(li + 4, p.lines.count - 1) {
                    let nl = p.lines[j]
                    let prevRows = Double(p.lines[j - 1].rows)
                    let d = (prevRows + Double(nl.rows)) / 2 * p.lineHeight
                    lift += d * Ease.inOutCubic((t - (nl.start - push - 0.05)) / push)
                }
            }
            let ds = dissolveStart(l)
            let appear = smoothstep(l.start - enter, l.start - enter + 0.7, t)

            for (wi, w) in l.words.enumerated() {
                guard let shape = p.shape(l, wi), !shape.points.isEmpty else { continue }
                let base = p.origin(l, w, cx: p.W / 2, cy: cy)
                let ox = base.x, oy = base.y - lift
                let dur = max(w.end - w.start, 0.1)
                // Formed before it is sung; a line's later words condense in a quick cascade.
                let formEnd = min(w.start - 0.04, l.start + 0.1 + 0.14 * Double(wi))
                let lead = 0.3 * fs                       // the first letter lights on the word's first frame
                let span = max(w.width - lead, 1)
                let wordCenter = CGPoint(x: ox + w.width / 2, y: oy)
                wells.append((wordCenter, w.width, appear))

                // Cohesive luminous cosmic core inside the condensed stardust: dissolves cleanly with the wind.
                let fWord = Ease.inOutCubic((t - (formEnd - 0.42)) / 0.42)
                let blWord = smoothstep(ds + blowSpread * 0.45, ds + blowSpread * 0.45 + blowTime * 0.52, t)
                let hz = fWord * (1 - blWord)
                if hz > 0.01 {
                    hazeAlpha = max(hazeAlpha, hz)
                    haze.addPath(shape.glyphs.offsetBy(dx: ox, dy: oy))
                    coreUnlitAlpha = max(coreUnlitAlpha, hz)
                    coreUnlit.addPath(shape.glyphs.offsetBy(dx: ox, dy: oy))
                    for letter in shape.letters {
                        let tr = w.start + dur * clamp01((letter.x0 + 0.25 * (letter.x1 - letter.x0) - lead) / span)
                        let L = Attack.light(t - tr, tau: 0.03) * hz
                        if L > 0.01 { bodyLit[min(7, Int(L * 7 + 0.5))].addPath(letter.path.offsetBy(dx: ox, dy: oy)) }
                        // The flare of a letter the voice has just reached (it used to come from
                        // thousands of blurred grains; the letter shape gives the same light).
                        let hot = L * exp(-max(t - tr, 0) / 0.3)
                        if hot > 0.06 { bodyHot[min(7, Int(hot * 7 + 0.5))].addPath(letter.path.offsetBy(dx: ox, dy: oy)) }
                    }
                }

                // A core grain on every glyph sample, plus two orbiting satellites per sample.
                let satellites = env.lowPower ? 1 : 2
                for (i, pt) in shape.points.enumerated() {
                    for s in 0...satellites {
                        let salt = UInt64(s) &* 0x9E3779B97F4A7C15
                        let (a, b, c) = hash3(li, wi, i &+ s &* 7919, p.seed &+ salt)
                        let (d, e, g) = hash3(li, wi, i &+ s &* 7919, p.seed ^ 0x5D5D_A3A3 &+ salt)
                        // Tight core adherence when condensed so letters are crisp while halo grains shimmer.
                        let orbit = s == 0 ? 0 : pitch * (0.24 + 0.38 * d)
                        let orbitAngle = a * 2 * .pi + t * (0.25 + 0.35 * b) * motion
                        let hx = pt.x + cos(orbitAngle) * orbit + (d - 0.5) * pitch * 0.55
                        let hy = pt.y + sin(orbitAngle) * orbit * 0.8 + (e - 0.5) * pitch * 0.55
                        // Power-law size / magnitude: most grains are fine, a few are bright.
                        let size = min(pow(1 - g * 0.995, -0.42), 3.0) * (s == 0 ? 1 : 0.62)
                        let mag = min((size - 1) / 1.4, 1)
                        let tb = c < 0.3 ? 0 : (c > 0.72 ? 2 : 1)
                        let ang = a * 2 * .pi
                        let g0 = formEnd - 0.78 + 0.32 * c
                        let blow0 = ds + blowSpread * a
                        let depth = (1.2 + 3.2 * e) * u
                        let depthBucket = min(depths - 1, Int(e * Double(depths)))

                        // Where the grain is at song time tt, its focus offset, formation and breeze.
                        @inline(__always) func place(_ tt: Double) -> (CGPoint, Double, Double) {
                            let f = Ease.inOutCubic((tt - g0) / 0.46)
                            // Gravitational swirl: the loose dust orbits the word centre as it falls in.
                            let swirl = (1 - f) * (1.1 + 1.8 * b) + tt * 0.12 * motion
                            let looseR = (1 - f) * (0.55 + 1.9 * b)
                            let wx = cos(ang + swirl) * fs * looseR * 1.35
                            let wy = sin(ang + swirl) * fs * looseR * 0.62 + fs * 0.35 * (1 - f)
                            let bl = smoothstep(blow0, blow0 + blowTime, tt)
                            let b2 = bl * bl
                            // The breeze is a spiral, not a straight explosion.
                            let blowAng = ang + bl * (2.4 + 1.8 * c)
                            let blowR = b2 * fs * (1.4 + 2.8 * b) * motion
                            let curl = sin(bl * 3.4 + a * 11) * fs * 0.28 * bl
                            let x = ox + hx + wx + cos(blowAng) * blowR + curl * 0.4
                            let y = oy + hy + wy + sin(blowAng) * blowR * 0.62 - b2 * fs * (0.6 + 1.8 * c) * motion + curl
                            return (CGPoint(x: x, y: y), f, bl)
                        }
                        // A settled grain (formed, breeze not started) sits on its sample: skip the
                        // swirl and the shutter sample, which is most grains on most frames.
                        let settled = t >= g0 + 0.46 && t <= blow0
                        let (p1, f, bl) = settled ? (CGPoint(x: ox + hx, y: oy + hy), 1.0, 0.0) : place(t)
                        if bl >= 1 { continue }
                        // The outer satellite joins as the dust condenses and leaves early in the
                        // breeze: the loose, out-of-focus cloud (the costly frames) carries two
                        // grains per sample instead of three, and the formed letters keep all three.
                        let thin = s < 2 ? 1.0 : smoothstep(0.2, 0.8, f) * (1 - smoothstep(0.2, 0.55, bl))
                        let vis = appear * (1 - bl) * (1 - bl) * (0.28 + 0.72 * smoothstep(-0.3, 0.4, f)) * thin
                        guard vis > 0.01 else { continue }
                        let p0 = settled && t - shutter >= g0 + 0.46 ? p1 : place(t - shutter).0

                        // Light: ignites on the frame the voice reaches this grain, flares, settles.
                        let tr = w.start + dur * clamp01((hx - lead) / span)
                        let L = Attack.light(t - tr, tau: 0.03)
                        let heat = L * exp(-max(t - tr, 0) / 0.3)
                        let shimmer = 0.86 + 0.14 * sin(t * (1.5 + 2.4 * b) * motion + a * 40 + (hx + hy) * 0.018)

                        // Depth of field: loose or blown grains are off the focal plane.
                        let coc = min(depth * ((1 - f) + bl * 1.4), 3.2 * u)
                        let r0 = 0.62 * u * size * (0.72 + 0.22 * Double(depthBucket)) * (1 + 0.35 * heat)
                        let r = (r0 * r0 + coc * coc).squareRoot()
                        let focus = (r0 * r0 + 0.25) / (r * r + 0.25)
                        let dim = 0.22 + 0.78 * focus

                        if L < 0.985 {
                            let aU = (0.40 + 0.46 * mag) * vis * dim * shimmer * (1 - L)
                            if aU > 0.02 { grain(&unlit[bucket(tb, level(aU * unlitDepthK[depthBucket]))], p1, p0, r) }
                        }
                        if L > 0.015 {
                            let aL = min(1, 0.88 + 0.24 * mag + 0.35 * heat) * vis * dim * L * shimmer
                            if aL > 0.02 { grain(&lit[bucket(tb, level(min(1, aL * litDepthK[depthBucket])))], p1, p0, r) }
                            // Only grains still on their letters feed the bloom: blown grains are
                            // fading, and letting them in would spread the blur over the screen.
                            // Under a blur the three grains of a sample are one blob of light, so
                            // only the core grain feeds the bloom, carrying the satellites' share.
                            let bAmt = bl < 0.12 && s == 0 ? min(1, 1.7 * L * (0.28 + 0.38 * mag + 0.7 * heat) * vis * focus) : 0
                            if bAmt > 0.06 { grain(&bloom[min(7, Int(bAmt * 7 + 0.5))], p1, p0, r * 2.0) }
                            // A rare, bright grain throws a diffraction glint as it flares, or now and then.
                            if d < 0.035, size > 1.2, glints.count < 36 {
                                let tw = pow(max(0, sin(t * (0.8 + 1.3 * e) * motion + a * 50)), 40)
                                let gi = (heat * 1.15 + L * tw * 0.7) * vis * focus
                                if gi > 0.05 { glints.append((p1, gi, size)) }
                            }
                        }
                    }
                }
            }
        }

        // MARK: Composite
        // Soft dark space velvet veil behind condensed words so nebula never swallows the letters.
        if !wells.isEmpty {
            for (c, width, vis) in wells where vis > 0.02 {
                let rx = max(width * 0.95, fs * 2.2)
                let ry = fs * 1.45
                var darkPad = ctx
                darkPad.translateBy(x: c.x, y: c.y)
                darkPad.scaleBy(x: rx, y: ry)
                darkPad.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                             with: .radialGradient(Gradient(stops: [
                                .init(color: RGBA(0.01, 0.015, 0.03, 0.34 * vis).color, location: 0),
                                .init(color: RGBA(0.01, 0.015, 0.03, 0.14 * vis).color, location: 0.45),
                                .init(color: RGBA(0.01, 0.015, 0.03, 0).color, location: 1),
                             ]), center: .zero, startRadius: 0, endRadius: 1))
            }
            do {
                var l = ctx
                l.blendMode = .plusLighter
                for (c, width, vis) in wells where vis > 0.02 {
                    let R = max(width * 0.7, fs * 2.2)
                    let g = Gradient(stops: [
                        .init(color: haloCol.alpha(0.055 * vis).color, location: 0),
                        .init(color: haloCol.alpha(0.028 * vis).color, location: 0.55),
                        .init(color: haloCol.alpha(0).color, location: 1),
                    ])
                    l.fill(FX.circle(c, R), with: .radialGradient(g, center: c, startRadius: 0, endRadius: R))
                }
            }
        }

        // Wide bloom: lit letters glow faintly as a whole, plus the lit grains: light, not a filter.
        // Both blooms are clipped to the lyric block so the blur never covers the whole canvas.
        let anyLit = bloom.contains { !$0.isEmpty } || bodyLit.contains { !$0.isEmpty }
        var bloomCtx = ctx
        if let first = wells.first {
            var r = CGRect(x: first.0.x - first.1 / 2, y: first.0.y, width: first.1, height: 0)
            for (c, width, _) in wells { r = r.union(CGRect(x: c.x - width / 2, y: c.y, width: width, height: 0)) }
            bloomCtx.clip(to: Path(r.insetBy(dx: -fs * 1.6, dy: -fs * 1.6)))
        }
        if anyLit {
            bloomCtx.drawLayer { l in
                l.blendMode = .plusLighter
                l.addFilter(.blur(radius: fs * 0.3))
                // At this radius the lit grains are indistinguishable from the lit letters they sit
                // on, so the letters carry the whole wide glow (thousands fewer shapes to blur).
                for (i, path) in bodyLit.enumerated() where !path.isEmpty {
                    l.fill(path, with: .color(haloCol.alpha(0.95 * Double(i) / 7).color))
                }
                for (i, path) in bodyHot.enumerated() where !path.isEmpty {
                    l.fill(path, with: .color(haloCol.mix(white, 0.2).alpha(1.0 * Double(i) / 7).color))
                }
            }
        }
        // Legible condensed stardust letter body + bright sung pearlescent cores beneath foreground star grains.
        if hazeAlpha > 0.01 {
            ctx.stroke(coreUnlit, with: .color(.black.opacity(0.45 * coreUnlitAlpha)),
                       style: StrokeStyle(lineWidth: max(1.0, fs * 0.05), lineJoin: .round))
            ctx.fill(haze, with: .color(text.alpha(0.42 * hazeAlpha).color))
        }
        for (i, path) in bodyLit.enumerated() where !path.isEmpty {
            let k = Double(i) / 7.0
            ctx.fill(path, with: .color(flare.mix(white, 0.52).alpha(0.68 * k * coreUnlitAlpha).color))
        }
        for k in 0..<temps {
            for lv in 1..<levels where !unlit[bucket(k, lv)].isEmpty {
                ctx.fill(unlit[bucket(k, lv)], with: .color(unlitCol[k].alpha(Double(lv) / Double(levels - 1)).color))
            }
        }
        for k in 0..<temps {
            for lv in 1..<levels where !lit[bucket(k, lv)].isEmpty {
                ctx.fill(lit[bucket(k, lv)], with: .color(litCol[k].alpha(Double(lv) / Double(levels - 1)).color))
            }
        }
        if anyLit {
            // Tight bloom: the halo right around bright grains.
            bloomCtx.drawLayer { l in
                l.blendMode = .plusLighter
                l.addFilter(.blur(radius: max(1, fs * 0.05)))
                for (i, path) in bloom.enumerated() where !path.isEmpty {
                    l.fill(path, with: .color(haloCol.mix(white, 0.3).alpha(0.95 * Double(i) / 7).color))
                }
            }
        }
        // Glints: four thin, tapering diffraction spikes and a small halo, additive.
        if !glints.isEmpty {
            do {
                var l = ctx
                l.blendMode = .plusLighter
                for (c, gi, s) in glints {
                    let k = min(gi, 1.3)
                    let len = (5 + 16 * k) * u * (0.7 + 0.3 * s)
                    let lh = len, lv = len * 0.78, q = max(0.35, 0.5 * u * s)
                    var star = Path()
                    star.move(to: CGPoint(x: c.x + lh, y: c.y))
                    star.addLine(to: CGPoint(x: c.x + q, y: c.y + q))
                    star.addLine(to: CGPoint(x: c.x, y: c.y + lv))
                    star.addLine(to: CGPoint(x: c.x - q, y: c.y + q))
                    star.addLine(to: CGPoint(x: c.x - lh, y: c.y))
                    star.addLine(to: CGPoint(x: c.x - q, y: c.y - q))
                    star.addLine(to: CGPoint(x: c.x, y: c.y - lv))
                    star.addLine(to: CGPoint(x: c.x + q, y: c.y - q))
                    star.closeSubpath()
                    let a = min(k, 1)
                    let gr = Gradient(stops: [
                        .init(color: white.alpha(a).color, location: 0),
                        .init(color: litCol[1].alpha(a * 0.75).color, location: 0.12),
                        .init(color: haloCol.alpha(a * 0.28).color, location: 0.45),
                        .init(color: haloCol.alpha(0).color, location: 1),
                    ])
                    l.fill(star, with: .radialGradient(gr, center: c, startRadius: 0, endRadius: lh))
                    let hr = len * 0.32
                    l.fill(FX.circle(c, hr), with: .radialGradient(Gradient(colors: [haloCol.alpha(0.3 * a).color, haloCol.alpha(0).color]),
                                                                   center: c, startRadius: 0, endRadius: hr))
                }
            }
        }
    }
}
