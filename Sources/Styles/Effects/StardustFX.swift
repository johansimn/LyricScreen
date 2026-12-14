import SwiftUI

// MARK: - Stardust

/// Words condense out of drifting dust. A line's grains first hang loose and out of focus around
/// where it will be; word by word they rush in (each grain on its own delay, streaking as it moves)
/// and lock into the letters, coming into focus, before the word is sung. As it is sung, the voice
/// runs through the grains left to right: each grain ignites on the frame the voice reaches it,
/// flares (the brightest throw a soft four-point diffraction glint) and settles to a steady glow.
/// Each new line pushes the old one up; when a line is over a breeze lifts it apart and it drifts
/// out of focus. Behind everything a few true bokeh discs (flat, with a brighter rim) drift by.
///
/// Physical model, all cheap:
///   grains     jittered off the sampling grid, power-law sizes and magnitudes, three colour
///              temperatures; tiny ones are squares (sub-pixel, the eye can't tell), the rest discs
///   focus      a grain's circle of confusion grows with its distance from the focal plane (loose /
///              blown); defocused grains are larger, dimmer discs, like real out-of-focus points
///   motion     a grain is drawn from where it was a shutter ago to where it is: a streak, its light
///              spread over its length
///   bloom      only lit, bright light blooms: a tight and a wide layer fed by lit grains and lit letters
enum StardustFX {
    static let options = EffectBuilder.Options(baseSize: 56, wrap: 0.74, lineSpacing: 1.3, dotPitch: 0.066)

    /// The loose dust of a line appears this long before it starts.
    static let enter = 1.4
    /// A new line pushes the older ones up over this window, ending just before it starts.
    static let push = 0.85
    /// A grain's breeze takes this long; grains leave over `blowSpread` s of stagger.
    static let blowTime = 1.25, blowSpread = 0.45

    static func spans(_ d: EffectLayoutDraft) -> [EffectSpan] {
        d.lines.map { EffectSpan(from: $0.start - enter - 0.02, to: $0.end + 2.0, fps: 120) }
    }

    /// When a line starts to come apart: just after its last word, or shortly before it hands off.
    @inline(__always) static func dissolveStart(_ l: ELine) -> Double {
        min(l.end, max(l.lastWordEnd - 0.1, l.end - 0.4))
    }

    // Batching: grains go into (state, temperature, level) buckets, a few dozen fills per frame.
    private static let levels = 16
    private static let temps = 3

    static func draw(_ p: EffectLayout, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let fs = p.fontSize, u = p.unit
        let motion = env.reduceMotion ? 0.3 : 1.0
        let pitch = (options.dotPitch ?? 0.066) * fs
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

        // MARK: Bokeh behind: flat discs with a brighter rim and a short soft edge (a real lens), not blurs.
        if sceneVis > 0.01 {
            for i in 0..<9 {
                let (a, b, c) = hash3(i, 911, 3, p.seed)
                let (d, e, _) = hash3(i, 912, 3, p.seed)
                let R = (9 + 30 * c * c) * u * (env.surface == .fullScreen ? 1.25 : 1)
                let span = p.W + 4 * R
                let x = (a * span + t * (2.5 + 5 * d) * u * motion).truncatingRemainder(dividingBy: span) - 2 * R
                let y = cy + (b - 0.5) * min(p.H * 0.9, fs * 9) + sin(t * 0.21 * motion + e * 12) * 8 * u
                let tint = e < 0.33 ? bokehBase.mix(cool, 0.35) : (e > 0.7 ? bokehBase.mix(warm, 0.35) : bokehBase)
                let a0 = (0.035 + 0.05 * b * (1 - c)) * sceneVis
                let g = Gradient(stops: [
                    .init(color: tint.alpha(a0 * 0.62).color, location: 0),
                    .init(color: tint.alpha(a0 * 0.78).color, location: 0.78),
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
        var haze = Path()
        var hazeAlpha = 0.0
        var glints: [(CGPoint, Double, Double)] = []

        @inline(__always) func level(_ a: Double) -> Int { min(levels - 1, Int(a * Double(levels - 1) + 0.5)) }

        /// Adds a grain (a dot or, when it moved during the shutter, a streak) to a path.
        @inline(__always) func grain(_ path: inout Path, _ p1: CGPoint, _ p0: CGPoint, _ r: Double) {
            let dx = p1.x - p0.x, dy = p1.y - p0.y
            let len = (dx * dx + dy * dy).squareRoot()
            if len < r * 0.9 {
                if r < 0.85 {
                    let s = r * 1.77
                    path.addRect(CGRect(x: p1.x - s / 2, y: p1.y - s / 2, width: s, height: s))
                } else {
                    path.addEllipse(in: CGRect(x: p1.x - r, y: p1.y - r, width: r * 2, height: r * 2))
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

                // Word-level haze (the unresolved fine dust): makes the letterforms cohere.
                let fWord = Ease.inOutCubic((t - (formEnd - 0.45)) / 0.45)
                let blWord = smoothstep(ds + blowSpread * 0.5, ds + blowSpread * 0.5 + blowTime * 0.6, t)
                let hz = fWord * (1 - blWord)
                if hz > 0.01 {
                    hazeAlpha = max(hazeAlpha, hz)
                    haze.addPath(shape.glyphs.offsetBy(dx: ox, dy: oy))
                    for letter in shape.letters {
                        let tr = w.start + dur * clamp01((letter.x0 + 0.25 * (letter.x1 - letter.x0) - lead) / span)
                        let L = Attack.light(t - tr, tau: 0.03) * hz
                        if L > 0.01 { bodyLit[min(7, Int(L * 7 + 0.5))].addPath(letter.path.offsetBy(dx: ox, dy: oy)) }
                    }
                }

                for (i, pt) in shape.points.enumerated() {
                    let (a, b, c) = hash3(li, wi, i, p.seed)
                    let (d, e, g) = hash3(li, wi, i, p.seed ^ 0x5D5D_A3A3)
                    // Off the sampling grid: dust, not an LED panel.
                    let hx = pt.x + (d - 0.5) * pitch * 0.95, hy = pt.y + (e - 0.5) * pitch * 0.95
                    // Power-law size / magnitude: most grains are fine, a few are bright.
                    let s = min(pow(1 - g * 0.995, -0.42), 3.0)
                    let mag = min((s - 1) / 1.4, 1)
                    let tb = c < 0.3 ? 0 : (c > 0.72 ? 2 : 1)
                    let ang = a * 2 * .pi, dist = fs * (0.55 + 2.0 * b)
                    let looseX = cos(ang) * dist * 1.25, looseY = sin(ang) * dist * 0.5 + fs * 0.5
                    let g0 = formEnd - 0.78 + 0.32 * c
                    let blow0 = ds + blowSpread * a
                    let depth = (1.2 + 3.2 * e) * u

                    // Where the grain is at song time tt, its focus offset, formation and breeze.
                    @inline(__always) func place(_ tt: Double) -> (CGPoint, Double, Double) {
                        let f = Ease.inOutCubic((tt - g0) / 0.46)
                        let drift = tt * motion
                        let wx = sin(drift * (0.45 + 0.4 * c) + a * 20) * 6 * u * (1 - f * 0.92)
                        let wy = cos(drift * (0.38 + 0.35 * b) + c * 17) * 5 * u * (1 - f * 0.92)
                        let bl = smoothstep(blow0, blow0 + blowTime, tt)
                        let b2 = bl * bl
                        let curl = sin(bl * 3.4 + a * 11) * fs * 0.35 * bl
                        let x = ox + hx + looseX * (1 - f) + wx + b2 * fs * (1.6 + 2.6 * b) * motion + curl * 0.4
                        let y = oy + hy + looseY * (1 - f) + wy - b2 * fs * (0.7 + 1.9 * c) * motion + curl
                        return (CGPoint(x: x, y: y), f, bl)
                    }
                    let (p1, f, bl) = place(t)
                    if bl >= 1 { continue }
                    let vis = appear * (1 - bl) * (1 - bl) * (0.3 + 0.7 * smoothstep(-0.3, 0.4, f))
                    guard vis > 0.01 else { continue }
                    let p0 = place(t - shutter).0

                    // Light: ignites on the frame the voice reaches this grain, flares, settles.
                    let tr = w.start + dur * clamp01((hx - lead) / span)
                    let L = Attack.light(t - tr, tau: 0.03)
                    let heat = L * exp(-max(t - tr, 0) / 0.3)

                    // Depth of field: loose or blown grains are off the focal plane.
                    let coc = depth * ((1 - f) + bl * 1.4)
                    let r0 = 0.48 * u * s * (1 + 0.35 * heat)
                    let r = (r0 * r0 + coc * coc).squareRoot()
                    let focus = (r0 * r0 + 0.25) / (r * r + 0.25)
                    let dim = 0.25 + 0.75 * focus
                    let twinkle = 0.86 + 0.14 * sin(t * (1.7 + 2.6 * b) * motion + a * 40)

                    if L < 0.985 {
                        let aU = (0.36 + 0.4 * mag) * vis * dim * twinkle * (1 - L)
                        if aU > 0.02 { grain(&unlit[tb * levels + level(aU)], p1, p0, r) }
                    }
                    if L > 0.015 {
                        let aL = min(1, 0.78 + 0.22 * mag + 0.3 * heat) * vis * dim * L
                        if aL > 0.02 { grain(&lit[tb * levels + level(aL)], p1, p0, r) }
                        let bAmt = L * (0.3 + 0.35 * mag + 0.7 * heat) * vis * focus
                        if bAmt > 0.06 { grain(&bloom[min(7, Int(bAmt * 7 + 0.5))], p1, p0, r * 1.7) }
                        // A rare, bright grain throws a diffraction glint as it flares, or now and then.
                        if d < 0.04, s > 1.25, glints.count < 28 {
                            let tw = pow(max(0, sin(t * (0.8 + 1.3 * e) * motion + a * 50)), 40)
                            let gi = (heat * 1.15 + L * tw * 0.7) * vis * focus
                            if gi > 0.05 { glints.append((p1, gi, s)) }
                        }
                    }
                }
            }
        }

        // MARK: Composite
        // Wide bloom: lit letters glow faintly as a whole, plus the lit grains: light, not a filter.
        let anyLit = bloom.contains { !$0.isEmpty } || bodyLit.contains { !$0.isEmpty }
        if anyLit {
            ctx.drawLayer { l in
                l.blendMode = .plusLighter
                l.addFilter(.blur(radius: fs * 0.3))
                for (i, path) in bodyLit.enumerated() where !path.isEmpty {
                    l.fill(path, with: .color(haloCol.alpha(0.2 * Double(i) / 7).color))
                }
                for (i, path) in bloom.enumerated() where !path.isEmpty {
                    l.fill(path, with: .color(haloCol.alpha(0.5 * Double(i) / 7).color))
                }
            }
        }
        // Haze: the fine dust between the grains.
        if hazeAlpha > 0.01 {
            ctx.fill(haze, with: .color(text.alpha(0.07 * hazeAlpha).color))
        }
        for k in 0..<temps {
            for lv in 1..<levels where !unlit[k * levels + lv].isEmpty {
                ctx.fill(unlit[k * levels + lv], with: .color(unlitCol[k].alpha(Double(lv) / Double(levels - 1)).color))
            }
        }
        for k in 0..<temps {
            for lv in 1..<levels where !lit[k * levels + lv].isEmpty {
                ctx.fill(lit[k * levels + lv], with: .color(litCol[k].alpha(Double(lv) / Double(levels - 1)).color))
            }
        }
        if anyLit {
            // Tight bloom: the halo right around bright grains.
            ctx.drawLayer { l in
                l.blendMode = .plusLighter
                l.addFilter(.blur(radius: max(1, fs * 0.05)))
                for (i, path) in bloom.enumerated() where !path.isEmpty {
                    l.fill(path, with: .color(haloCol.mix(white, 0.3).alpha(0.75 * Double(i) / 7).color))
                }
            }
        }
        // Glints: four thin, tapering diffraction spikes and a small halo, additive.
        if !glints.isEmpty {
            ctx.drawLayer { l in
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
