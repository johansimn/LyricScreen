import SwiftUI
import AppKit

/// Stained Glass: a grand backlit rose window fills the frame. Hundreds of leaded glass shards
/// are cut into concentric fan rings and coloured from the album / colour-match palette. As each
/// lyric word is sung the panes behind and around it ignite from the centre outward, lead lines
/// catch the beat, and light shafts and dust motes drift across the glass. The words themselves
/// sit in embossed leaded glass with a springy pop reveal, karaoke light-fill and caustic halo.
///
/// Pure function of song time. Every shard polygon, lead path, beam, mote and glint is built
/// once in `prepare`; frames only evaluate closed-form colours and transforms from `t`, so
/// previews, scrubbing and the live stage match and 4K / 120 fps stays smooth.
struct StainedGlassStyle: LyricStyle {
    struct Shard: Sendable {
        let path: Path
        let center: CGPoint
        let slot: Int
        let tone: Double
        let bias: Double
    }

    struct Glint: Sendable {
        let x: Double
        let y: Double
        let phase: Double
        let size: Double
        let tone: Double
    }

    struct Beam: Sendable {
        let angle: Double
        let halfWidth: Double
        let phase: Double
        let speed: Double
        let tone: Int
        let strength: Double
    }

    struct Mote: Sendable {
        let x: Double
        let y: Double
        let phase: Double
        let speed: Double
        let size: Double
        let tone: Double
    }

    struct Palette: Sendable {
        let shadow, surface, light, primary, secondary, rose, teal, gold, white, deep: RGBA
        let jewels: [RGBA]

        init(_ env: StyleEnvironment) {
            let h = env.colors.highlight.alpha(1).saturated(0.62, value: 1)
            let rawSecond = env.colors.secondary.alpha(1)
            let bg = env.albumBackground
            let sh = (bg?.shadow ?? RGBA(0.035, 0.030, 0.060)).alpha(1)
            let su = (bg?.surface ?? RGBA(0.085, 0.070, 0.130)).alpha(1)
            let li = (bg?.light ?? RGBA(0.52, 0.47, 0.62)).alpha(1)
            let second = rawSecond.luminance < 0.16
                ? h.hueShifted(0.42).saturated(0.58, value: 0.98)
                : rawSecond.saturated(0.55, value: 1)
            shadow = sh
            surface = su
            light = li
            primary = h
            secondary = second
            rose = h.hueShifted(-0.075).saturated(0.60, value: 1)
            teal = second.hueShifted(0.06).saturated(0.55, value: 1)
            gold = RGBA(1.0, 0.83, 0.45).mix(h, 0.24)
            white = RGBA(0.985, 0.965, 0.925)
            deep = sh.mix(RGBA(0.018, 0.016, 0.032), 0.46)
            let accent = li.saturated(0.45, value: 0.96).mix(h, 0.42)
            jewels = [h, second, rose, teal, gold, accent]
        }
    }

    struct Prepared: Sendable {
        let layout: EffectLayout
        let palette: Palette
        let shards: [Shard]
        let dimPaths: [Path]
        let leadPath: Path
        let rings: [Path]
        let beams: [Beam]
        let motes: [Mote]
        let glints: [Glint]
        let width: Double
        let height: Double
        let unit: Double
        let center: CGPoint
        let radius: Double
        let fontSize: Double
        let seed: UInt64
    }

    static let enterLead = 0.55
    static let exitTail = 0.95

    private static let ringRadii: [Double] = [0.10, 0.21, 0.34, 0.49, 0.66, 0.86, 1.08, 1.34]
    private static let ringSectors: [Int] = [6, 10, 14, 18, 24, 28, 32, 38]

    // MARK: - Preparation

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let full = env.surface == .fullScreen
        let unit = max(min(W / 1512, H / 560, Double(env.maxContentScale)), 0.18)
        let top = Double(env.topInset)
        let center = CGPoint(x: W * 0.5, y: top + (H - top) * 0.52)
        let dx = max(center.x, W - center.x)
        let dy = max(center.y, H - center.y)
        let radius = sqrt(dx * dx + dy * dy) * 1.06
        let palette = Palette(env)

        // Lyrics ride in the heart of the rose window. Wrapping and glyph outlines are measured
        // once, exactly like the other Showpieces.
        let base: Double = full ? 58 : 48
        let layout = EffectBuilder.build(.aurora, tl, env: env,
                                         options: .init(baseSize: base, wrap: 0.72, lineSpacing: 1.18),
                                         spans: { _ in [] })

        // Leaded rose-window shards: concentric rings, alternate rings staggered by half a pane,
        // and a diagonal cut through some panes for cut-glass variety. Detail drops in preview and
        // Low Power so the window keeps its shape without paying for every tiny sliver.
        let detail = env.surface == .preview ? 0.62 : (env.lowPower ? 0.78 : 1.0)
        var rng = SeededRandom(env.seed, 0x57A1ED)
        var shards: [Shard] = []
        shards.reserveCapacity(240)
        var dimPaths = [Path(), Path(), Path(), Path(), Path(), Path()]
        var leadPath = Path()
        let jewelCount = palette.jewels.count

        func polar(_ r: Double, _ a: Double) -> CGPoint {
            CGPoint(x: center.x + cos(a) * r, y: center.y + sin(a) * r)
        }
        func addShard(_ pts: [CGPoint], ring: Int, sector: Int, sectors: Int, tone: Double, bias: Double) {
            guard pts.count >= 3 else { return }
            var path = Path()
            path.move(to: pts[0])
            for p in pts.dropFirst() { path.addLine(to: p) }
            path.closeSubpath()
            var cx = 0.0, cy = 0.0
            for p in pts { cx += p.x; cy += p.y }
            let n = Double(pts.count)
            let centroid = CGPoint(x: cx / n, y: cy / n)
            let slot = ((sector + ring * 2 + Int(tone * 4)) % jewelCount + jewelCount) % jewelCount
            let shard = Shard(path: path, center: centroid, slot: slot, tone: tone,
                              bias: min(1, max(0, bias)))
            shards.append(shard)
            dimPaths[slot].addPath(path)
            leadPath.addPath(path)
        }

        var previousOuter = 0.032
        for (ring, frac) in Self.ringRadii.enumerated() {
            let fullSectors = Self.ringSectors[ring]
            let sectors = max(5, Int((Double(fullSectors) * detail).rounded()))
            let step = 2 * .pi / Double(sectors)
            let offset = ring % 2 == 0 ? 0.0 : step * 0.5
            let rIn = ring == 0 ? 0.032 : previousOuter
            let rOut = frac
            for i in 0..<sectors {
                let (a, b, c) = hash3(ring, i, 17, env.seed)
                let (d, e, f) = hash3(ring, i, 53, env.seed)
                let a0 = offset + Double(i) * step + (a - 0.5) * step * 0.22
                let a1 = offset + Double(i + 1) * step + (b - 0.5) * step * 0.22
                let jrIn = max(0.012, rIn + (ring == 0 ? 0 : (c - 0.5) * 0.016))
                let jrOut = rOut + (d - 0.5) * 0.030
                let p0 = polar(jrIn * radius, a0)
                let p1 = polar(jrIn * radius, a1)
                let p2 = polar(jrOut * radius, a1)
                let p3 = polar(jrOut * radius, a0)
                let radial = (jrIn + jrOut) * 0.5 / 1.34
                let bias = radial * 0.62 + (Double(i) / Double(sectors)) * 0.38
                let tone = e
                let split = ring >= 2 && sectors >= 12 && (i + ring) % 3 == 0 && env.surface != .preview
                if split {
                    // Two cut panes sharing a diagonal lead: p0-p2 divides the quad.
                    let midA = polar((jrIn + jrOut) * 0.5 * radius, (a0 + a1) * 0.5 + (f - 0.5) * 0.06)
                    addShard([p0, p1, p2, midA], ring: ring, sector: i, sectors: sectors, tone: tone, bias: bias)
                    addShard([p0, midA, p3], ring: ring, sector: i + sectors, sectors: sectors,
                             tone: 1 - tone, bias: bias)
                } else {
                    addShard([p0, p1, p2, p3], ring: ring, sector: i, sectors: sectors, tone: tone, bias: bias)
                }
            }
            previousOuter = rOut
        }

        // Structural iron rings (rose mullions) over the leadwork.
        let rings = [0.21, 0.49, 0.86].map { r in
            Path(ellipseIn: CGRect(x: center.x - radius * r, y: center.y - radius * r,
                                   width: radius * r * 2, height: radius * r * 2))
        }

        // Specular glints at a sparse selection of lead intersections.
        var glints: [Glint] = []
        let glintStep = env.lowPower || env.surface == .preview ? 4 : 3
        for (ri, frac) in Self.ringRadii.enumerated() where ri % 2 == 0 {
            let sectors = Self.ringSectors[ri]
            let step = 2 * .pi / Double(sectors)
            let offset = ri % 2 == 0 ? 0.0 : step * 0.5
            var i = 0
            while i < sectors {
                let (a, b, c) = hash3(ri, i, 73, env.seed)
                let angle = offset + Double(i) * step + (a - 0.5) * step * 0.1
                let rr = frac + (b - 0.5) * 0.02
                let pt = polar(rr * radius, angle)
                glints.append(Glint(x: pt.x, y: pt.y, phase: c * 2 * .pi,
                                    size: 0.7 + 0.8 * a, tone: b))
                i += glintStep
            }
        }

        // Sunbeams radiating from the centre of the rose window.
        let beamCount = env.reduceMotion ? 3 : (env.lowPower ? 4 : 6)
        var beams: [Beam] = []
        beams.reserveCapacity(beamCount)
        for i in 0..<beamCount {
            let angle = Double(i) / Double(beamCount) * 2 * .pi + rng.range(-0.20, 0.20)
            beams.append(Beam(angle: angle,
                              halfWidth: rng.range(0.050, 0.105),
                              phase: rng.range(0, 2 * .pi),
                              speed: rng.range(0.14, 0.34),
                              tone: i % 3,
                              strength: rng.range(0.62, 1.0)))
        }

        // Dust caught in the light.
        let moteCount = env.surface == .preview ? 20 : (env.lowPower ? 18 : (env.reduceMotion ? 14 : 38))
        var motes: [Mote] = []
        motes.reserveCapacity(moteCount)
        for _ in 0..<moteCount {
            motes.append(Mote(x: rng.range(0.04, 0.96), y: rng.range(0.04, 0.96),
                              phase: rng.range(0, 2 * .pi), speed: rng.range(0.16, 0.52),
                              size: rng.range(0.55, 1.85), tone: rng.unit()))
        }

        return Prepared(layout: layout, palette: palette, shards: shards, dimPaths: dimPaths,
                        leadPath: leadPath, rings: rings, beams: beams, motes: motes, glints: glints,
                        width: W, height: H, unit: unit, center: center, radius: radius,
                        fontSize: layout.fontSize, seed: env.seed)
    }

    // MARK: - View & demand

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas(colorMode: .extendedLinear) { ctx, _ in
            Self.draw(&ctx, p: p, t: t, env: env)
        }
        .frame(width: env.canvas.width, height: env.canvas.height)
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        guard let first = p.layout.lines.first, let last = p.layout.lines.last else { return .idle(until: nil) }
        if t < first.start - Self.enterLead { return .idle(until: first.start - Self.enterLead) }
        if t > last.end + Self.exitTail { return .idle(until: nil) }
        let idx = p.layout.line(at: t, lead: Self.enterLead)
        guard idx >= 0, idx < p.layout.lines.count else {
            return .idle(until: p.layout.lines.first { $0.start - Self.enterLead > t }.map { $0.start - Self.enterLead })
        }
        let line = p.layout.lines[idx]
        let active = line.words.contains { t >= $0.start - 0.22 && t <= $0.end + 0.42 }
        if active { return .animating(fps: env.reduceMotion ? 30 : (env.lowPower ? 60 : 120)) }
        return .animating(fps: env.reduceMotion ? 24 : (env.lowPower ? 30 : 60))
    }

    // MARK: - Frame

    private struct WordLight {
        let line: ELine
        let wordIndex: Int
        let word: EWord
        let origin: CGPoint
        let center: CGPoint
        let presence: Double
        let heat: Double
        let burst: Double
        let active: Double
        let age: Double
        let progress: Double
        let shift: Double
    }

    @MainActor
    private static func draw(_ ctx: inout GraphicsContext, p: Prepared, t: Double, env: StyleEnvironment) {
        let W = p.width, H = p.height, u = max(p.unit, 0.55)
        let pal = p.palette
        let reduce = env.reduceMotion
        let motion = reduce ? 0.30 : 1.0
        let cy = p.center.y
        let beats = t * (120.0 / 60.0)
        let phase = beats * 2 * .pi
        let beat = pow(0.5 + 0.5 * cos(phase), 3.0)
        let energy = min(1.55, EffectTiming.energy(p.layout, at: t, decay: 0.42))

        // Visible lyric lines (oldest first) and the per-word light state used by both the glass
        // and the glyphs.
        var visible: [OnStage] = []
        var lights: [[WordLight]] = []
        for st in p.layout.onStage(t, enter: Self.enterLead, exit: Self.exitTail) {
            let line = st.line
            let presence = st.presence
            let shift = st.shift(p.layout.lineHeight * 0.42)
            var rowLights: [WordLight] = []
            rowLights.reserveCapacity(line.words.count)
            for (wi, w) in line.words.enumerated() {
                let o = p.layout.origin(line, w, cx: W * 0.5, cy: cy)
                let origin = CGPoint(x: o.x, y: o.y + shift)
                let center = CGPoint(x: origin.x + w.width * 0.5, y: origin.y)
                let age = t - w.start
                let ignite = smoothstep(-0.20, 0.10, age)
                let keep = 0.52 + 0.48 * exp(-max(age, 0) / 1.2)
                let burst = age >= -0.06 ? exp(-max(age, 0) / 0.34) * smoothstep(-0.06, 0.03, age) : 0
                let active = smoothstep(-0.08, 0.06, age) *
                    (1 - smoothstep(max(w.end, w.start + 0.16), max(w.end, w.start + 0.16) + 0.26, t))
                rowLights.append(WordLight(
                    line: line, wordIndex: wi, word: w, origin: origin, center: center,
                    presence: presence, heat: ignite * keep * presence, burst: burst * presence,
                    active: active * presence, age: age, progress: w.progress(at: t), shift: shift
                ))
            }
            visible.append(st)
            lights.append(rowLights)
        }

        // 1. Deep stone / dark glass ground.
        let fullRect = CGRect(x: 0, y: 0, width: W, height: H)
        ctx.fill(Path(fullRect), with: .linearGradient(
            Gradient(colors: [pal.deep.color, pal.shadow.mix(pal.surface, 0.32).color, pal.deep.color]),
            startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: H)))

        // Soft backlight behind the rose: stronger on the beat and sung words.
        let backR = max(W, H) * (0.56 + 0.035 * beat + 0.03 * min(energy, 1.2))
        ctx.fill(Path(fullRect), with: .radialGradient(
            Gradient(colors: [pal.primary.alpha(0.12 + 0.07 * beat + 0.05 * energy).color,
                              pal.secondary.alpha(0.07 + 0.04 * beat).color, .clear]),
            center: p.center, startRadius: 0, endRadius: backR))

        // 2. Dim leaded glass: batched by jewel slot (six fills total at any panel count).
        let detail = env.lowPower || env.surface == .preview ? 0.82 : 1.0
        for slot in 0..<p.dimPaths.count {
            let jewel = pal.jewels[slot % pal.jewels.count]
            let dim = pal.shadow.mix(pal.surface, 0.28).mix(jewel, 0.24 + 0.05 * beat).alpha(0.90 * detail)
            ctx.fill(p.dimPaths[slot], with: .color(dim.color))
        }

        // 3. Ignited shards: words light the panes around them from the centre outward; the current
        // line also sends a gentle radial wave through the window as it arrives.
        let beamRX = max(W * 0.32, 320 * u)
        let beamRY = max(H * 0.25, 240 * u)
        var litCount = 0
        for shard in p.shards {
            var lit = 0.0
            for si in 0..<lights.count {
                for l in lights[si] {
                    guard l.heat > 0.004 || l.burst > 0.004 else { continue }
                    let dx = (shard.center.x - l.center.x) / beamRX
                    let dy = (shard.center.y - l.center.y) / beamRY
                    let g = exp(-(dx * dx + dy * dy) * 1.55)
                    lit = max(lit, l.heat * (0.34 + 0.66 * g) + l.burst * g * 0.42)
                }
            }
            for st in visible {
                let wave = smoothstep(st.line.start - 0.45, st.line.start + 1.0, t + shard.bias * 0.35)
                lit = max(lit, wave * 0.24 * st.presence)
            }
            lit = min(1.35, lit)
            guard lit > 0.02 else { continue }
            litCount += 1
            let jewel = pal.jewels[shard.slot % pal.jewels.count]
            let glass = jewel.mix(pal.white, 0.06 + 0.22 * min(lit, 1.0))
            let a = min(1.0, 0.18 + 0.72 * lit) * detail
            ctx.fill(shard.path, with: .color(glass.alpha(a).color))
            if lit > 0.52 {
                ctx.stroke(shard.path, with: .color(pal.white.alpha(0.20 * min(lit - 0.52, 0.6) / 0.6).color),
                           style: StrokeStyle(lineWidth: max(0.55, 1.0 * u), lineJoin: .round))
            }
        }

        // 4. Beams of coloured light sweeping through the glass.
        let beamTones = [pal.primary, pal.secondary, pal.gold]
        let beamAlpha = (0.055 + 0.085 * beat + 0.055 * energy) * (env.lowPower ? 0.8 : 1.0)
        for beam in p.beams {
            let a = beam.angle + (reduce ? 0 : sin(t * beam.speed + beam.phase) * 0.16) * motion
            let spread = beam.halfWidth * (1 + 0.10 * beat)
            let len = p.radius * 1.45
            let tipL = CGPoint(x: p.center.x + cos(a - spread) * len, y: p.center.y + sin(a - spread) * len)
            let tipR = CGPoint(x: p.center.x + cos(a + spread) * len, y: p.center.y + sin(a + spread) * len)
            var path = Path()
            path.move(to: p.center)
            path.addLine(to: tipL)
            path.addLine(to: tipR)
            path.closeSubpath()
            let tone = beamTones[beam.tone % beamTones.count]
            let a0 = beamAlpha * beam.strength * (reduce ? 0.75 : 1.0)
            ctx.fill(path, with: .linearGradient(
                Gradient(colors: [tone.mix(pal.white, 0.22).alpha(min(1, a0 * 1.35)).color,
                                  tone.alpha(a0 * 0.62).color, .clear]),
                startPoint: p.center, endPoint: tipR))
        }

        // 5. Lead came, structural rose rings, then dancing dust motes and glints.
        ctx.stroke(p.leadPath, with: .color(pal.deep.alpha(0.95).color),
                   style: StrokeStyle(lineWidth: max(1.4, 2.35 * u), lineCap: .round, lineJoin: .round))
        for ring in p.rings {
            ctx.stroke(ring, with: .color(pal.deep.alpha(0.94).color),
                       style: StrokeStyle(lineWidth: max(2.0, 3.6 * u)))
            ctx.stroke(ring, with: .color(pal.gold.mix(pal.white, 0.45).alpha(0.10 + 0.09 * beat + 0.06 * energy).color),
                       style: StrokeStyle(lineWidth: max(0.6, 0.95 * u)))
        }
        // Thin metallic bevel over the lead catches the beat.
        ctx.stroke(p.leadPath, with: .color(pal.white.alpha(0.035 + 0.075 * beat + 0.04 * energy).color),
                   style: StrokeStyle(lineWidth: max(0.45, 0.7 * u)))

        if !reduce {
            for mote in p.motes {
                let driftX = sin(t * mote.speed + mote.phase) * W * 0.045 * motion
                let driftY = cos(t * mote.speed * 0.82 + mote.phase * 1.3) * H * 0.035 * motion
                let x = mote.x * W + driftX
                let y = mote.y * H + driftY
                let tw = 0.45 + 0.55 * pow(max(0, sin(t * (0.8 + mote.speed) + mote.phase * 2.1)), 2.0)
                let tone = beamTones[Int(mote.tone * Double(beamTones.count - 1) + 0.5) % beamTones.count]
                let r = mote.size * u * (0.82 + 0.28 * tw)
                let a = (0.16 + 0.50 * energy + 0.20 * beat) * tw * motion
                ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                         with: .color(tone.mix(pal.white, 0.5).alpha(min(1, a)).color))
            }
        }

        for glint in p.glints {
            let tw = 0.5 + 0.5 * sin(t * (1.1 + glint.tone * 0.8) + glint.phase)
            let a = (0.16 + 0.46 * tw + 0.34 * beat + 0.22 * energy) * (reduce ? 0.6 : 1.0)
            let glowR = (2.4 + 3.4 * tw) * glint.size * u
            let tone = beamTones[Int(glint.tone * 2.99) % beamTones.count].mix(pal.white, 0.55)
            ctx.fill(Path(ellipseIn: CGRect(x: glint.x - glowR, y: glint.y - glowR,
                                            width: glowR * 2, height: glowR * 2)),
                     with: .radialGradient(Gradient(colors: [tone.alpha(min(1, a * 0.55)).color, .clear]),
                                           center: CGPoint(x: glint.x, y: glint.y), startRadius: 0, endRadius: glowR))
            if tw > 0.48 && !reduce {
                let arm = (2.2 + 4.2 * tw) * glint.size * u
                var cross = Path()
                cross.move(to: CGPoint(x: glint.x - arm, y: glint.y))
                cross.addLine(to: CGPoint(x: glint.x + arm, y: glint.y))
                cross.move(to: CGPoint(x: glint.x, y: glint.y - arm))
                cross.addLine(to: CGPoint(x: glint.x, y: glint.y + arm))
                ctx.stroke(cross, with: .color(tone.alpha(min(1, a * 0.72)).color),
                           style: StrokeStyle(lineWidth: max(0.45, 0.72 * u), lineCap: .round))
            }
        }

        // 6. Dark vignette pulls the eye to the lit glass and keeps the words crisp.
        ctx.fill(Path(fullRect), with: .radialGradient(
            Gradient(stops: [
                .init(color: .clear, location: 0.42),
                .init(color: pal.deep.alpha(0.32).color, location: 0.78),
                .init(color: pal.deep.alpha(0.68).color, location: 1.0),
            ]), center: p.center, startRadius: 0, endRadius: max(W, H) * 0.78))

        // 7. Words in embossed leaded glass.
        let fs = p.fontSize
        var glows: [(Path, RGBA, Double)] = []
        for si in 0..<lights.count {
            let st = visible[si]
            let lineLights = lights[si]
            guard !lineLights.isEmpty else { continue }
            let presence = st.presence
            guard presence > 0.004 else { continue }

            // A soft dark pool behind the line protects readability over the bright glass.
            let blockW = max((lineLights.map { $0.word.width }.max() ?? fs * 4) * 1.25, fs * 5.2)
            let blockCenter = CGPoint(x: W * 0.5, y: cy + st.shift(p.layout.lineHeight * 0.42))
            ctx.fill(Path(ellipseIn: CGRect(x: blockCenter.x - blockW, y: blockCenter.y - fs * 1.85,
                                            width: blockW * 2, height: fs * 3.7)),
                     with: .radialGradient(Gradient(colors: [pal.deep.alpha(0.62 * presence).color,
                                                             pal.deep.alpha(0.32 * presence).color, .clear]),
                                           center: blockCenter, startRadius: 0, endRadius: blockW))

            // Caustic halos behind each word.
            for l in lineLights {
                let strength = l.heat * 0.26 + l.burst * 0.50 + l.active * 0.22
                guard strength > 0.01 else { continue }
                let haloR = max(l.word.width * 0.92, fs * 2.15)
                let litCol = pal.primary.mix(pal.white, 0.22 + 0.18 * l.active)
                ctx.fill(Path(ellipseIn: CGRect(x: l.center.x - haloR, y: l.center.y - haloR * 0.72,
                                                width: haloR * 2, height: haloR * 1.44)),
                         with: .radialGradient(Gradient(colors: [litCol.alpha(min(1, strength * 0.62)).color,
                                                                 pal.gold.alpha(min(1, strength * 0.20)).color, .clear]),
                                               center: l.center, startRadius: 0, endRadius: haloR))
            }

            let unlitInk = pal.light.mix(pal.primary, 0.20).mix(pal.white, 0.36).alpha(1)
            let litColor = pal.primary.mix(pal.white, 0.76).mix(pal.gold, 0.18)

            for l in lineLights {
                let alpha = l.presence
                guard alpha > 0.004 else { continue }
                let w = l.word
                let springPop = Ease.spring(l.age + 0.16, response: 0.34, damping: 0.56)
                let scale = min(1.24, max(0.68, 0.72 + 0.30 * springPop + 0.10 * l.active + 0.04 * l.burst))
                let centerX = l.center.x
                let centerY = l.center.y
                var glyphs = p.layout.glyphs(l.line, l.wordIndex, at: l.origin)
                let tf = CGAffineTransform(translationX: centerX, y: centerY)
                    .scaledBy(x: scale, y: scale)
                    .translatedBy(x: -centerX, y: -centerY)
                glyphs = glyphs.applying(tf)
                let scaledWidth = w.width * scale
                let x0 = centerX - scaledWidth * 0.5

                // Soft contact shadow and embossed glass body.
                ctx.fill(glyphs.offsetBy(dx: 0, dy: fs * 0.06),
                         with: .color(pal.deep.alpha(0.62 * alpha).color))
                ctx.fill(glyphs, with: .color(unlitInk.alpha(0.90 * alpha).color))
                ctx.stroke(glyphs, with: .color(pal.deep.alpha(0.98 * alpha).color),
                           style: StrokeStyle(lineWidth: max(1.6, fs * 0.085), lineJoin: .round))

                let on = smoothstep(-0.12, 0.08, l.age)
                if on > 0.005 {
                    let lit = litColor.mix(pal.white, 0.16 * l.active + 0.10 * l.burst)
                    FX.wipe(&ctx, glyphs, x: x0, width: scaledWidth, progress: l.progress,
                            unlit: unlitInk.alpha(0.90 * alpha), lit: lit.alpha(min(1, alpha * 1.04)),
                            feather: max(4, fs * 0.15))
                    // Bright glass bevel and leaded rim.
                    ctx.stroke(glyphs, with: .color(lit.mix(pal.white, 0.35).alpha(min(1, (0.22 + 0.40 * l.active + 0.32 * l.burst) * alpha)).color),
                               style: StrokeStyle(lineWidth: max(0.55, fs * 0.026), lineJoin: .round))
                    let glowStrength = (l.heat * 0.36 + l.burst * 0.78 + l.active * 0.22) * alpha
                    if glowStrength > 0.012 {
                        glows.append((glyphs, lit, glowStrength))
                    }
                }

                // Ignition sparks fan out from the word when it is sung.
                if !reduce, l.age >= 0, l.age < 0.68 {
                    let a = clamp01(l.age / 0.68)
                    let fade = (1 - a) * (1 - a) * alpha
                    let reach = Ease.outCubic(a) * max(scaledWidth * 0.62, fs * 1.20)
                    for k in 0..<10 {
                        let (ha, hb, hc) = hash3(k, l.wordIndex + l.line.index * 17, 151, p.seed)
                        let ang = Double(k) * 2 * .pi / 10.0 + ha * 0.5 + Double(l.line.index) * 0.3
                        let dist = reach * (0.55 + 0.45 * hb)
                        let p0 = CGPoint(x: centerX + cos(ang) * dist, y: centerY + sin(ang) * dist * 0.72)
                        let pr = (k % 3 == 0 ? 0.20 : 0.11) * fs * 0.20 * (0.6 + 0.6 * hc)
                        ctx.fill(Path(ellipseIn: CGRect(x: p0.x - pr, y: p0.y - pr, width: pr * 2, height: pr * 2)),
                                 with: .color(pal.gold.mix(pal.white, 0.55).alpha(min(1, fade)).color))
                    }
                    let ringR = fs * (0.55 + 1.75 * Ease.outCubic(a))
                    let ringRect = CGRect(x: centerX - ringR, y: centerY - ringR * 0.62 * scale,
                                          width: ringR * 2, height: ringR * 1.24 * scale)
                    ctx.stroke(Path(ellipseIn: ringRect),
                               with: .color(pal.gold.mix(pal.white, 0.35).alpha(min(1, 0.55 * fade)).color),
                               style: StrokeStyle(lineWidth: max(0.9, fs * 0.035)))
                }
            }
        }

        // One bloom pass for every lit word keeps the glass glowing without per-word blur cost.
        if !glows.isEmpty {
            ctx.drawLayer { layer in
                layer.blendMode = .plusLighter
                layer.addFilter(.blur(radius: max(5, fs * 0.24)))
                for (path, color, amount) in glows {
                    layer.fill(path, with: .color(color.mix(pal.white, 0.16).alpha(min(1, 0.55 * amount)).color))
                }
            }
        }
    }
}
