import SwiftUI
import AppKit

/// DJ Booth: the view from behind the decks in a packed club. A backlit lyric screen hangs above
/// the booth; a crowd jumps to a steady beat; the DJ pumps the mix over two decks and a glowing
/// mixer while lasers, spotlights, speaker stacks and confetti keep the room alive.
///
/// The whole scene is a pure function of song time. Geometry, crowd, lights and layout are built
/// once in `prepare`; every movement (jumping, arm pumps, deck platters, VU meters, faders, light
/// sweeps, confetti) is closed-form in `t`. No blur filters are used, so the scene stays light at
/// 120 fps; Reduce Motion calms the crowd and lights, and Low Power Mode thins the extras.
struct DJBoothStyle: LyricStyle {
    struct Person: Sendable {
        let x: Double
        let baseY: Double
        let height: Double
        let width: Double
        let phase: Double
        let amp: Double
        let lean: Double
        let armPhase: Double
        let armSway: Double
        let arms: Int
        let row: Int
        let hat: Bool
        let light: Bool
        let tint: Double
    }

    struct ConfettiBit: Sendable {
        let x: Double
        let phase: Double
        let fall: Double
        let drift: Double
        let size: Double
        let spin: Double
        let phaseSpin: Double
        let color: Int
    }

    struct Beam: Sendable {
        let x: Double
        let sweep: Double
        let spread: Double
        let phase: Double
        let speed: Double
        let color: Int
        let width: Double
    }

    struct Laser: Sendable {
        let originX: Double
        let originY: Double
        let angle: Double
        let sweep: Double
        let phase: Double
        let speed: Double
        let color: Int
        let width: Double
    }

    struct BoothPalette: Sendable {
        let hot, cyan, violet, warm, white, soft: RGBA
        let bgTop, bgMid, bgBottom: RGBA
        let crowdFar, crowdMid, crowdNear: RGBA
        let crowdAccent, crowdSecond, crowdLight, crowdShadow, crowdDeep: RGBA
        let jacketTop, jacketBottom: RGBA
        let deskTop, deskBottom: RGBA
        let metalTop, metalBottom, metalDark: RGBA
        let screenTop, screenBottom: RGBA
        let bezelTop, bezelBottom: RGBA

        init(_ env: StyleEnvironment) {
            let h = env.colors.highlight.alpha(1)
            let second = env.colors.secondary.alpha(1)
            let shadow = env.albumBackground?.shadow ?? RGBA(0.04, 0.025, 0.08)
            let surface = env.albumBackground?.surface ?? RGBA(0.07, 0.05, 0.11)
            let albumLight = env.albumBackground?.light ?? RGBA(0.55, 0.50, 0.62)
            let mx = max(h.r, h.g, h.b), mn = min(h.r, h.g, h.b)
            let sat = mx > 0 ? (mx - mn) / mx : 0
            hot = sat < 0.18 ? RGBA(1.0, 0.20, 0.62) : h.saturated(0.66, value: 1)
            // Every club light and every shirt is pulled from the album palette: the highlight
            // carries the stage, the secondary supplies the counter-tone, and the cover's
            // background tones colour the crowd and room instead of fixed violet.
            cyan = h.hueShifted(0.42).saturated(0.66, value: 1).mix(second.saturated(0.45, value: 1), 0.36)
            violet = h.hueShifted(0.70).saturated(0.60, value: 1).mix(hot, 0.10)
            warm = h.hueShifted(-0.08).saturated(0.42, value: 1).mix(RGBA(1.0, 0.86, 0.62), 0.30)
            white = RGBA(1.0, 0.97, 0.95)
            soft = second.mix(albumLight, 0.35).mix(white, 0.15)
            bgTop = shadow.mix(RGBA(0.025, 0.018, 0.045), 0.42).alpha(1)
            bgMid = shadow.mix(surface, 0.60).mix(hot, 0.10).alpha(1)
            bgBottom = shadow.mix(surface, 0.35).mix(hot, 0.13).mix(cyan, 0.05).alpha(1)
            // The crowd is directly album-matched: shadow/surface form the dark silhouette,
            // while highlight, secondary and the album light carry the shirt tones and rims.
            crowdFar = shadow.mix(surface, 0.30).mix(albumLight, 0.22).mix(h, 0.32).mix(second, 0.14).alpha(1)
            crowdMid = shadow.mix(surface, 0.42).mix(h, 0.24).mix(second, 0.22).mix(albumLight, 0.10).alpha(1)
            crowdNear = shadow.mix(RGBA(0.012, 0.010, 0.020), 0.30).mix(h, 0.14).mix(second, 0.14).alpha(1)
            crowdAccent = h
            crowdSecond = second.mix(albumLight, 0.12)
            crowdLight = albumLight.mix(RGBA(1, 1, 1), 0.20).mix(h, 0.10)
            crowdShadow = shadow
            crowdDeep = shadow.mix(RGBA(0.010, 0.008, 0.015), 0.45).mix(h, 0.08)
            jacketTop = shadow.mix(surface, 0.46).mix(hot, 0.08)
            jacketBottom = shadow.mix(RGBA(0.015, 0.012, 0.024), 0.45)
            deskTop = RGBA(0.13, 0.10, 0.17)
            deskBottom = RGBA(0.035, 0.025, 0.06)
            metalTop = RGBA(0.25, 0.23, 0.30)
            metalBottom = RGBA(0.075, 0.065, 0.10)
            metalDark = RGBA(0.035, 0.032, 0.048)
            screenTop = RGBA(0.035, 0.028, 0.07)
            screenBottom = RGBA(0.018, 0.014, 0.040)
            bezelTop = RGBA(0.19, 0.17, 0.24)
            bezelBottom = RGBA(0.055, 0.045, 0.075)
        }
    }

    /// Closed-form movement state shared by the DJ's body and arms for one frame.
    struct DJMotion: Sendable {
        let beat, hit, energy, drop, dropLift, groove, motion, beatPhase: Double
        let move: Int
        let accentL, accentR: Double
        let bodySway, bodyLean, headTilt, headSway: Double
    }

    struct Prepared: Sendable {
        let layout: EffectLayout
        let people: [Person]
        let confetti: [ConfettiBit]
        let beams: [Beam]
        let lasers: [Laser]
        let palette: BoothPalette
        let crowdRows: [RGBA]
        let crowdTints: [RGBA]
        let crowdRowHeights: [Double]
        /// The fine LED dot texture of the lyric screen, rasterized once (it was ~12k ellipses a frame).
        let ledPlate: CGImage?
        let unit: Double
        let width: Double
        let height: Double
        let firstStart: Double?
        let lastEnd: Double
    }

    static let bpm = 124.0
    static let enterLead = 1.7
    static let exitTail = 1.6

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let u = max(min(W / 1512, H / 560, 1.25), 0.16)
        let full = env.surface == .fullScreen
        let pal = BoothPalette(env)

        // Lyrics live in EffectLayout so wrapping, glyph outlines, karaoke progress and line times
        // follow the same measured grid as every other style.
        let base: Double = full ? 46 : 36.5
        let layout = EffectBuilder.build(.aurora, tl, env: env,
                                         options: .init(baseSize: base, wrap: 0.68, lineSpacing: 1.16),
                                         spans: { _ in [] })

        let top = Double(env.topInset)
        let availH = H - top

        // Crowd: five depth rows of album-coloured silhouettes between the screen and the desk.
        // Sparse enough that the floor reads as people rather than a wall, and laid out row by
        // row (back to front) so drawCrowd can batch each row into a few fills.
        var rng = SeededRandom(env.seed, 0xD1B007)
        let density = env.lowPower ? 0.55 : (full ? 0.74 : 0.70)
        let divisors: [Double] = full ? [44, 50, 57, 64, 72] : [47, 54, 61, 69, 78]
        let baseRows: [Double] = full ? [0.37, 0.43, 0.495, 0.56, 0.63] : [0.38, 0.44, 0.505, 0.575, 0.65]
        let heightRows: [Double] = full ? [0.21, 0.232, 0.256, 0.28, 0.305] : [0.22, 0.243, 0.268, 0.295, 0.325]
        var people: [Person] = []
        var rowHeights: [Double] = []
        let previewCap = 80
        for row in 0..<baseRows.count {
            rowHeights.append(availH * heightRows[row])
            let divisor = max(20, divisors[row] * max(u, 0.7))
            let n = max(7, Int(Double(W) / divisor * density))
            for i in 0..<n {
                let slot = Double(i) + rng.range(-0.38, 0.38)
                let x = (slot + 0.5) / Double(n) * W
                let h = availH * heightRows[row] * rng.range(0.93, 1.07)
                let baseY = top + availH * baseRows[row] + rng.range(-0.014, 0.014) * availH
                if env.surface == .preview && people.count >= previewCap { break }
                // About a third of the floor really jumps; the rest nod and sway.
                let jumper = rng.unit() < 0.34
                let raises = rng.unit() < 0.30
                people.append(Person(x: x, baseY: baseY, height: h, width: h * rng.range(0.42, 0.52),
                                     phase: rng.range(-0.30, 0.30),
                                     amp: h * (jumper ? rng.range(0.055, 0.085) : rng.range(0.018, 0.032)),
                                     lean: h * rng.range(0.018, 0.045),
                                     armPhase: rng.range(0, 6.283),
                                     armSway: rng.range(0.45, 1.0),
                                     arms: raises ? (rng.unit() < 0.45 ? 2 : 1) : 0,
                                     row: row,
                                     hat: rng.unit() < 0.24,
                                     light: raises && rng.unit() < 0.30,
                                     tint: rng.unit()))
            }
        }

        var confetti: [ConfettiBit] = []
        let confettiCount = env.lowPower ? 12 : (env.reduceMotion ? 14 : (full ? 38 : 30))
        for i in 0..<confettiCount {
            confetti.append(ConfettiBit(x: rng.range(0, W), phase: rng.unit(), fall: rng.range(0.022, 0.062),
                                        drift: rng.range(-16, 16), size: rng.range(2.6, 7.0) * max(u, 0.7),
                                        spin: rng.range(0.8, 2.8), phaseSpin: rng.range(0, 6.283),
                                        color: i % 3))
        }

        var beams: [Beam] = []
        let beamCount = env.lowPower ? 3 : (full ? 6 : 5)
        for i in 0..<beamCount {
            let f = (Double(i) + 0.5) / Double(beamCount)
            beams.append(Beam(x: W * (0.07 + 0.86 * f), sweep: W * rng.range(0.10, 0.22),
                              spread: W * rng.range(0.09, 0.16), phase: rng.range(0, 6.283),
                              speed: rng.range(0.32, 0.62), color: i % 3, width: max(6, 12 * u)))
        }

        var lasers: [Laser] = []
        let laserCount = env.lowPower ? 4 : 8
        for i in 0..<laserCount {
            let side = i % 2 == 0 ? -1.0 : 1.0
            lasers.append(Laser(originX: W * 0.5 + side * W * 0.06, originY: top + availH * 0.28,
                                angle: side * rng.range(0.08, 0.52), sweep: rng.range(0.18, 0.44),
                                phase: rng.range(0, 6.283), speed: rng.range(0.38, 0.72),
                                color: i % 3, width: max(0.8, 1.25 * u)))
        }

        // Silhouettes sit well below the stage light: album-tinted but dark, a little hazier at the
        // back, so the floor reads as people in a club instead of a bright wall of figures.
        let night = pal.bgBottom.mix(RGBA(0.012, 0.010, 0.022), 0.5)
        let crowdRows: [RGBA] = [
            pal.crowdFar.mix(night, 0.68),
            pal.crowdFar.mix(pal.crowdMid, 0.6).mix(night, 0.74),
            pal.crowdMid.mix(pal.crowdNear, 0.4).mix(night, 0.79),
            pal.crowdNear.mix(night, 0.83),
            pal.crowdNear.mix(pal.crowdDeep, 0.48).mix(night, 0.87),
        ]
        let crowdTints: [RGBA] = [
            pal.crowdAccent,
            pal.crowdSecond,
            pal.crowdLight,
            pal.crowdAccent.mix(pal.crowdSecond, 0.45),
            pal.crowdSecond.mix(pal.crowdLight, 0.35),
            pal.crowdAccent.mix(pal.crowdLight, 0.35),
        ]
        let lineStarts = layout.lines.map(\.start)
        let lineEnds = layout.lines.map(\.end)
        return Prepared(layout: layout, people: people, confetti: confetti, beams: beams, lasers: lasers,
                        palette: pal, crowdRows: crowdRows, crowdTints: crowdTints,
                        crowdRowHeights: rowHeights,
                        ledPlate: Self.ledPlate(inner: Self.screenInner(Self.screenRect(W: W, H: H, u: u, top: top, full: full), u: u), u: u),
                        unit: u, width: W, height: H,
                        firstStart: lineStarts.min(), lastEnd: lineEnds.max() ?? 0)
    }

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas(colorMode: .extendedLinear) { ctx, _ in
            Self.draw(&ctx, p, t: t, env: env)
        }
        .frame(width: env.canvas.width, height: env.canvas.height)
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        guard let first = p.firstStart else { return .idle(until: nil) }
        if t < first - Self.enterLead { return .idle(until: first - Self.enterLead) }
        if t > p.lastEnd + Self.exitTail { return .idle(until: nil) }
        if env.reduceMotion { return .animating(fps: 30) }
        return .animating(fps: env.lowPower ? 60 : 120)
    }

    // MARK: - Scene

    @MainActor
    private static func draw(_ ctx: inout GraphicsContext, _ p: Prepared, t: Double, env: StyleEnvironment) {
        let W = p.width, H = p.height, u = p.unit, pal = p.palette
        let full = env.surface == .fullScreen
        let top = Double(env.topInset)
        let availH = H - top
        let motion = env.reduceMotion ? 0.22 : 1.0
        let beats = t * (Self.bpm / 60.0)
        let beatPhase = beats * 2 * .pi
        let lyric = min(EffectTiming.energy(p.layout, at: t, decay: 0.28), 1.5)
        let beat = env.dynamics.map { 0.58 * $0.bass + 0.42 * $0.hit } ?? (0.5 + 0.5 * sin(beatPhase))
        let hit = env.dynamics?.hit ?? pow(beat, 2.4)
        let energy = env.dynamics.map { min(1.5, 0.32 * lyric + 0.62 * $0.level + 0.84 * hit) } ?? lyric
        let intensity = (0.72 + 0.42 * energy) * (env.lowPower ? 0.8 : 1.0)
        let cx = W * 0.5
        let deskTop = top + availH * 0.80
        let k = max(u, 0.78) * (full ? 1.10 : 1.0)
        // Beat-drop choreography, closed-form in t: a small routine every 16 beats (four bars)
        // plus extra stabs whenever the sung-word energy spikes. The routine rotates through four
        // little dance moves, and hands leave the decks only on accents and drops.
        let phrasePos = beats.truncatingRemainder(dividingBy: 16)
        let phraseIdx = Int(floor(beats / 16))
        let phraseDrop = phrasePos < 3.2
            ? smoothstep(0, 0.05, phrasePos) * exp(-max(0, phrasePos - 0.06) / 0.62) : 0
        let energyDrop = smoothstep(0.64, 1.28, energy) * 0.60
        let drop = min(1, max(phraseDrop, energyDrop, hit * 0.12 * (0.4 + 0.6 * energy)))
        let groove = motion * (0.42 + 0.58 * min(1, energy + 0.18))
        let move = ((phraseIdx % 4) + 4) % 4
        let beatNum = Int(floor(beats))
        let beatInBar = ((beatNum % 4) + 4) % 4
        let barIdx = Int(floor(beats / 4.0))
        let accentR: Double = beatInBar == 3 && (barIdx + move) % 2 == 0 ? hit : 0
        let accentL: Double = beatInBar == 1 && (barIdx + move) % 2 == 1 ? hit : 0
        let dropLift = smoothstep(0.06, 0.40, drop) * motion
        let swayPhase = beatPhase * 0.5
        let bodySway = motion * k * (sin(swayPhase) * (2.0 + 5.2 * groove)
            + sin(beatPhase * 2.0) * 2.6 * drop
            + (move == 2 ? sin(swayPhase * 0.5) * 3.0 : 0))
        let bodyLean = motion * (sin(swayPhase + 0.5) * (0.022 + 0.048 * groove)
            + sin(beatPhase * 2.0) * 0.052 * drop
            + (move == 3 ? sin(swayPhase) * 0.040 : 0))
        let headTilt = motion * (sin(swayPhase + 0.9) * (0.055 + 0.105 * groove)
            + sin(beatPhase + 0.35) * 0.075 * (0.30 + hit)
            + drop * sin(beatPhase * 2.0 + 0.3) * 0.115
            + (move == 1 ? sin(beatPhase * 0.5) * 0.045 : 0))
        let headSway = motion * k * (sin(swayPhase + 1.1) * (1.4 + 3.4 * groove)
            + hit * 1.1 * sin(beatPhase)
            + drop * sin(beatPhase * 2.0) * 3.2)
        let dj = DJMotion(beat: beat, hit: hit, energy: energy, drop: drop, dropLift: dropLift,
                          groove: groove, motion: motion, beatPhase: beatPhase, move: move,
                          accentL: accentL, accentR: accentR, bodySway: bodySway, bodyLean: bodyLean,
                          headTilt: headTilt, headSway: headSway)

        // Background wall: deep room colour with an album-tinted glow behind the stage.
        let all = Path(CGRect(x: 0, y: 0, width: W, height: H))
        ctx.fill(all, with: .linearGradient(Gradient(colors: [pal.bgTop.color, pal.bgMid.color, pal.bgBottom.color]),
                                            startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: H)))
        ctx.fill(all, with: .radialGradient(
            Gradient(colors: [pal.hot.alpha(0.20 * intensity).color, pal.violet.alpha(0.10 * intensity).color, .clear]),
            center: CGPoint(x: cx, y: top + availH * 0.32), startRadius: 0, endRadius: max(W, H) * 0.62))
        ctx.fill(all, with: .radialGradient(
            Gradient(colors: [pal.cyan.alpha(0.09 * intensity).color, .clear]),
            center: CGPoint(x: W * 0.78, y: top + availH * 0.58), startRadius: 0,
            endRadius: max(W, H) * 0.42))

        // Screen geometry is also used by the side LEDs, speakers and lasers.
        let screenRect = Self.screenRect(W: W, H: H, u: u, top: top, full: full)

        drawSideLights(&ctx, p, t: t, beat: beat, hit: hit, intensity: intensity, motion: motion,
                       screenRect: screenRect, env: env)
        drawBeams(&ctx, p, t: t, top: top, availH: availH, motion: motion, intensity: intensity)
        drawLasers(&ctx, p, t: t, motion: motion, intensity: intensity)
        drawSpeakers(&ctx, p, top: top, availH: availH, deskTop: deskTop, screenRect: screenRect,
                     t: t, beat: beat, motion: motion)
        drawCrowd(&ctx, p, t: t, beatPhase: beatPhase, beat: beat, hit: hit, energy: energy, motion: motion, hasDynamics: env.dynamics != nil)
        drawConfetti(&ctx, p, t: t, motion: motion, screenRect: screenRect)

        // Foreground booth: DJ torso and head, desk, decks/mixer, then arms over the gear.
        let headY = max(screenRect.maxY + 66 * k, deskTop - availH * 0.19)
        let hs = max(12, H * 0.046)
        // Head nod: one bob per beat, a double-time bounce on drops, and a little side tilt.
        let doubleTime = 0.5 + 0.5 * abs(sin(beatPhase * 2.0))
        let bob = ((0.55 + beat) * 3.4 + hit * 3.4 + drop * (5.0 + 3.5 * doubleTime) + accentR * 1.5) * k * motion
        let djHeadY = headY - bob
        drawDJBody(&ctx, p, cx: cx, headY: djHeadY, hs: hs, deskTop: deskTop, dj: dj,
                   accentR: accentR, accentL: accentL)
        drawDesk(&ctx, p, cx: cx, deskTop: deskTop, H: H, W: W, k: k, t: t, beat: beat, hit: hit,
                 intensity: intensity, motion: motion)
        let deckOffset = min(W * 0.215, 330 * k)
        let deckW = min(W * 0.105, 150 * k)
        let deckH = min(availH * 0.145, 82 * k)
        let mixerW = min(W * 0.14, 190 * k)
        let mixerH = min(availH * 0.105, 62 * k)
        drawDeck(&ctx, cx: cx - deckOffset, deskTop: deskTop, w: deckW, h: deckH, side: -1,
                 t: t, beat: beat, hit: hit, motion: motion, p: p)
        drawDeck(&ctx, cx: cx + deckOffset, deskTop: deskTop, w: deckW, h: deckH, side: 1,
                 t: t, beat: beat, hit: hit, motion: motion, p: p)
        drawMixer(&ctx, cx: cx, deskTop: deskTop, w: mixerW, h: mixerH, t: t, beat: beat, hit: hit,
                  intensity: intensity, motion: motion, p: p)
        drawDJArms(&ctx, p, cx: cx, headY: djHeadY, hs: hs, deskTop: deskTop,
                   leftDeckX: cx - deckOffset, rightDeckX: cx + deckOffset,
                   deckW: deckW, deckH: deckH, deckOffset: deckOffset,
                   k: k, dj: dj)

        // A short, bright strobe kick on beat drops, behind the DJ and in front of the crowd.
        if drop > 0.03 {
            let flash = min(0.22, 0.16 * drop * motion)
            ctx.fill(Path(CGRect(x: 0, y: top, width: W, height: H - top)),
                     with: .radialGradient(Gradient(colors: [pal.hot.alpha(flash).color, pal.cyan.alpha(flash * 0.45).color, .clear]),
                                           center: CGPoint(x: cx, y: top + availH * 0.58), startRadius: 0,
                                           endRadius: max(W, H) * 0.72))
        }

        drawScreen(&ctx, p, t: t, env: env, screenRect: screenRect, beat: beat, beatPhase: beatPhase,
                   motion: motion, intensity: intensity)
    }

    // MARK: - Screen geometry and its baked LED texture

    static func screenRect(W: Double, H: Double, u: Double, top: Double, full: Bool) -> CGRect {
        let availH = H - top
        let sw = min(W * 0.84, 1260 * max(0.75, u))
        let sh = full ? min(availH * 0.36, 360 * max(u, 0.6)) : min(availH * 0.335, 198 * max(u, 0.6))
        return CGRect(x: (W - sw) / 2, y: top + availH * 0.045, width: sw, height: sh)
    }

    static func screenInner(_ screenRect: CGRect, u: Double) -> CGRect {
        let bezel = max(3, 5 * max(u, 0.72))
        return screenRect.insetBy(dx: bezel, dy: bezel)
    }

    /// The LED dot grid over the inner glass as an image in the inner rect's own coordinates.
    static func ledPlate(inner: CGRect, u: Double) -> CGImage? {
        guard inner.width > 2, inner.height > 2, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let scale = min(2.0, 4096.0 / max(inner.width, inner.height))
        let pxW = max(1, Int((inner.width * scale).rounded())), pxH = max(1, Int((inner.height * scale).rounded()))
        guard let cg = CGContext(data: nil, width: pxW, height: pxH, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        cg.translateBy(x: 0, y: CGFloat(pxH))
        cg.scaleBy(x: CGFloat(pxW) / inner.width, y: -CGFloat(pxH) / inner.height)
        cg.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.16))
        let stepX = max(5, 7 * max(u, 0.65)), stepY = max(4, 5.5 * max(u, 0.65))
        var ly = stepY * 0.5
        while ly < inner.height {
            var lx = stepX * 0.5
            while lx < inner.width {
                cg.addEllipse(in: CGRect(x: lx - 0.45, y: ly - 0.45, width: 0.9, height: 0.9))
                lx += stepX
            }
            ly += stepY
        }
        cg.fillPath()
        return cg.makeImage()
    }

    // MARK: - Back wall, lights and speakers

    private static func drawSideLights(_ ctx: inout GraphicsContext, _ p: Prepared, t: Double,
                                       beat: Double, hit: Double, intensity: Double, motion: Double,
                                       screenRect: CGRect, env: StyleEnvironment) {
        let W = p.width, H = p.height, u = p.unit, pal = p.palette
        let top = Double(env.topInset)
        let availH = H - top
        let deskTop = top + availH * 0.80
        // Vertical LED tubes flanking the stage, pulsing from the bottom up.
        let tubeW = max(3, 5 * max(u, 0.6))
        let sides: [(x: Double, color: RGBA, phase: Double)] = [
            (W * 0.018, pal.cyan, 0.0), (W * 0.982 - tubeW, pal.hot, 1.4),
            (screenRect.minX - 14 * u, pal.violet, 2.2),
            (screenRect.maxX + 9 * u, pal.cyan, 3.1)
        ]
        for (si, tube) in sides.enumerated() {
            let segs = 16
            let y0 = screenRect.minY + 4 * u
            let span = min(deskTop - y0 - 20 * u, availH * 0.58)
            guard span > 20 else { continue }
            let step = span / Double(segs)
            for i in 0..<segs {
                let frac = Double(i) / Double(max(segs - 1, 1))
                let wave = 0.5 + 0.5 * sin(t * (1.6 + 0.25 * Double(si)) - frac * 5.0 + Double(si))
                let lit = 0.22 + 0.75 * wave * wave * (0.55 + 0.45 * beat)
                let h = max(1.5, step * 0.56)
                let rect = CGRect(x: tube.x, y: y0 + Double(i) * step, width: tubeW, height: h)
                ctx.fill(Path(roundedRect: rect, cornerRadius: tubeW * 0.45),
                         with: .color(tube.color.alpha(0.55 * lit * intensity).color))
            }
            let halo = CGRect(x: tube.x - tubeW * 1.6, y: y0, width: tubeW * 4.2, height: span)
            ctx.fill(Path(roundedRect: halo, cornerRadius: tubeW * 2),
                     with: .linearGradient(Gradient(colors: [tube.color.alpha(0.10 * intensity).color, .clear]),
                                           startPoint: CGPoint(x: halo.midX, y: y0), endPoint: CGPoint(x: halo.midX, y: y0 + span)))
        }
        // A thin truss line across the top behind the screen, with rigging dots.
        var truss = Path()
        truss.move(to: CGPoint(x: 0, y: top + 10 * u)); truss.addLine(to: CGPoint(x: W, y: top + 10 * u))
        ctx.stroke(truss, with: .color(pal.metalTop.alpha(0.22).color), lineWidth: max(1, 2 * u))
        for i in 0..<12 {
            let x = W * (Double(i) + 0.5) / 12
            let glow = 0.30 + 0.55 * hit * intensity
            ctx.fill(FX.circle(CGPoint(x: x, y: top + 10 * u), max(1, 2.1 * u)),
                     with: .color((i % 2 == 0 ? pal.hot : pal.cyan).alpha(glow).color))
        }
        if env.surface == .lockScreen || env.surface == .preview {
            // Soft vignette on the room edges keeps the lyric panel the focus.
            ctx.fill(Path(CGRect(x: 0, y: 0, width: W, height: top + availH * 0.16)),
                     with: .linearGradient(Gradient(colors: [.black.opacity(0.35), .clear]),
                                           startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: top + availH * 0.16)))
        }
    }

    private static func beamColor(_ idx: Int, _ pal: BoothPalette) -> RGBA {
        switch idx % 3 { case 0: return pal.hot; case 1: return pal.cyan; default: return pal.violet }
    }

    private static func drawBeams(_ ctx: inout GraphicsContext, _ p: Prepared, t: Double, top: Double,
                                  availH: Double, motion: Double, intensity: Double) {
        let pal = p.palette
        let originY = top + availH * 0.02
        let floorY = top + availH * 0.92
        var layer = ctx
        layer.blendMode = .plusLighter
        for beam in p.beams {
            let sway = sin(t * beam.speed + beam.phase) * beam.sweep * (0.35 + 0.65 * motion)
            let target = beam.x + sway
            let sway2 = cos(t * beam.speed * 0.7 + beam.phase * 1.7) * beam.spread * 0.25 * motion
            let color = beamColor(beam.color, pal)
            let w0 = max(1.5, beam.width * 0.18)
            let spread = beam.spread * (0.86 + 0.14 * sin(t * 0.7 + beam.phase))
            var path = Path()
            path.move(to: CGPoint(x: beam.x - w0, y: originY))
            path.addLine(to: CGPoint(x: beam.x + w0, y: originY))
            path.addLine(to: CGPoint(x: target + spread + sway2, y: floorY))
            path.addLine(to: CGPoint(x: target - spread + sway2, y: floorY))
            path.closeSubpath()
            layer.fill(path, with: .linearGradient(
                Gradient(colors: [color.alpha(0.20 * intensity).color, color.alpha(0.055 * intensity).color, .clear]),
                startPoint: CGPoint(x: beam.x, y: originY), endPoint: CGPoint(x: target, y: floorY)))
        }
    }

    private static func drawLasers(_ ctx: inout GraphicsContext, _ p: Prepared, t: Double,
                                   motion: Double, intensity: Double) {
        let pal = p.palette
        var layer = ctx
        layer.blendMode = .plusLighter
        for laser in p.lasers {
            let ang = laser.angle + sin(t * laser.speed + laser.phase) * laser.sweep * (0.35 + 0.65 * motion)
            let len = p.height * 0.95
            let end = CGPoint(x: laser.originX + sin(ang) * len,
                              y: laser.originY + cos(ang) * len * 0.72)
            let start = CGPoint(x: laser.originX, y: laser.originY)
            var path = Path()
            path.move(to: start)
            path.addLine(to: end)
            let c = beamColor(laser.color, pal)
            layer.stroke(path, with: .linearGradient(
                Gradient(colors: [c.alpha(0.34 * intensity).color, c.alpha(0.03).color]),
                startPoint: start, endPoint: end),
                         style: StrokeStyle(lineWidth: laser.width, lineCap: .round))
            layer.fill(FX.circle(start, laser.width * 1.5), with: .color(c.alpha(0.75 * intensity).color))
        }
    }

    private static func drawSpeakers(_ ctx: inout GraphicsContext, _ p: Prepared, top: Double, availH: Double,
                                     deskTop: Double, screenRect: CGRect, t: Double, beat: Double,
                                     motion: Double) {
        let W = p.width, u = p.unit, pal = p.palette
        let spW = min(W * 0.062, 96 * max(u, 0.75) * (p.width > 0 ? 1.0 : 1.0))
        let spTop = screenRect.maxY + availH * 0.055
        let spBottom = deskTop + availH * 0.02
        let spH = max(40, spBottom - spTop)
        let xL = screenRect.minX - spW - 24 * u
        let xR = screenRect.maxX + 24 * u
        let pulse = 1 + 0.055 * beat * motion
        for (side, x) in [(-1.0, xL), (1.0, xR)] {
            let rect = CGRect(x: x, y: spTop, width: spW, height: spH)
            let box = Path(roundedRect: rect, cornerRadius: max(4, spW * 0.10), style: .continuous)
            ctx.fill(Path(roundedRect: rect.offsetBy(dx: 0, dy: 4 * u), cornerRadius: max(4, spW * 0.10)),
                     with: .color(.black.opacity(0.35)))
            ctx.fill(box, with: .linearGradient(Gradient(colors: [pal.metalTop.mix(pal.metalDark, 0.45).color, pal.metalDark.color]),
                                                startPoint: CGPoint(x: x, y: spTop), endPoint: CGPoint(x: x + spW, y: spTop + spH)))
            ctx.stroke(box, with: .color(.white.opacity(0.12)), lineWidth: max(0.7, 1 * u))
            let inset = spW * 0.12
            let cX = rect.midX
            let tweeterR = spW * 0.16
            let whistle = CGPoint(x: cX, y: spTop + spH * 0.14)
            ctx.fill(FX.circle(whistle, tweeterR), with: .color(pal.metalDark.color))
            ctx.stroke(FX.circle(whistle, tweeterR), with: .color(pal.cyan.alpha(0.30 + 0.35 * beat).color), lineWidth: max(0.8, 1.2 * u))
            let wooferR = (spW - inset * 2) * 0.43
            for i in 0..<2 {
                let cy = spTop + spH * (0.40 + 0.33 * Double(i))
                let r = wooferR * pulse * (i == 1 ? 1.06 : 0.94)
                let center = CGPoint(x: cX, y: cy)
                ctx.fill(FX.circle(center, r), with: .color(pal.metalDark.color))
                ctx.fill(FX.circle(center, r * 0.78), with: .radialGradient(
                    Gradient(colors: [pal.metalBottom.color, pal.metalDark.color]),
                    center: CGPoint(x: center.x - r * 0.18, y: center.y - r * 0.18), startRadius: 0, endRadius: r))
                let ringColor = (side < 0 ? pal.cyan : pal.hot)
                ctx.stroke(FX.circle(center, r * (0.96 + 0.06 * beat)), with: .color(ringColor.alpha(0.22 + 0.45 * beat).color),
                           lineWidth: max(1, 1.8 * u))
                ctx.fill(FX.circle(center, r * 0.22), with: .radialGradient(
                    Gradient(colors: [pal.metalTop.color, pal.metalDark.color]),
                    center: center, startRadius: 0, endRadius: r * 0.22))
            }
            // Small LED pilot on the cabinet corner.
            ctx.fill(FX.circle(CGPoint(x: rect.maxX - spW * 0.16, y: spTop + spH * 0.06), max(1.2, 2.0 * u)),
                     with: .color((side < 0 ? pal.cyan : pal.hot).alpha(0.55 + 0.40 * beat).color))
        }
    }

    // MARK: - Crowd and confetti

    private static func drawCrowd(_ ctx: inout GraphicsContext, _ p: Prepared, t: Double,
                                  beatPhase: Double, beat: Double, hit: Double, energy: Double, motion: Double, hasDynamics: Bool) {
        let pal = p.palette
        let colors = p.crowdRows
        let tints = p.crowdTints
        let rowsN = colors.count, tintsN = tints.count
        guard rowsN > 0, tintsN > 0, let firstRow = p.people.first?.row else { return }
        let drive = min(energy, 1.35)
        // One soft, rounded pulse per beat shared by the floor. With live audio it follows the
        // bass; otherwise a smooth sine on the tempo. Nobody snaps: the motion is all curves.
        let pulse: Double = hasDynamics
            ? min(1, 0.75 * beat + 0.25 * hit)
            : pow(0.5 + 0.5 * sin(beatPhase - 0.6), 2)
        let flash = hasDynamics ? hit : pulse * 0.6
        let push = 0.75 + 0.25 * min(1, drive)
        let swayPhase = beatPhase * 0.25

        // Each row is gathered into one path per tint and drawn back to front with a few fills.
        var bodies = [Path](repeating: Path(), count: tintsN)
        var arms = [Path](repeating: Path(), count: tintsN)
        var hands = [Path](repeating: Path(), count: tintsN)
        var halo = Path(), bulb = Path(), bulbCore = Path()

        func flush(_ row: Int) {
            let r = min(max(row, 0), rowsN - 1)
            let rowK = rowsN > 1 ? 0.5 + 0.5 * Double(r) / Double(rowsN - 1) : 1
            let rowH = r < p.crowdRowHeights.count ? p.crowdRowHeights[r] : 40
            // Rim light first, bodies on top: only the outer silhouette of the row keeps its rim,
            // so neighbours hide each other's outlines instead of reading as a line drawing.
            var bodyColors = [RGBA](repeating: RGBA(0, 0, 0), count: tintsN)
            var rimColors = [RGBA](repeating: RGBA(0, 0, 0), count: tintsN)
            let rimW = max(1.4, rowH * 0.036)
            for ti in 0..<tintsN where !bodies[ti].isEmpty {
                let tintCol = tints[ti]
                let frac = tintsN > 1 ? Double(ti) / Double(tintsN - 1) : 0
                let tintMix = (0.05 + 0.07 * (1 - frac)) * (0.70 + 0.30 * rowK)
                bodyColors[ti] = colors[r].mix(tintCol, tintMix).mix(pal.crowdLight, 0.03 * drive + 0.05 * flash * rowK)
                rimColors[ti] = tintCol.mix(pal.crowdLight, 0.28)
                let rimA = (0.22 + 0.34 * flash + 0.14 * drive) * (0.50 + 0.50 * rowK)
                ctx.stroke(bodies[ti], with: .color(rimColors[ti].alpha(rimA).color),
                           style: StrokeStyle(lineWidth: rimW, lineCap: .round, lineJoin: .round))
            }
            for ti in 0..<tintsN where !bodies[ti].isEmpty {
                ctx.fill(bodies[ti], with: .color(bodyColors[ti].color))
            }
            for ti in 0..<tintsN where !arms[ti].isEmpty {
                let armColor = bodyColors[ti].mix(rimColors[ti], 0.06 + 0.12 * flash * rowK + 0.04 * drive)
                ctx.stroke(arms[ti], with: .color(armColor.color),
                           style: StrokeStyle(lineWidth: max(2, rowH * 0.066), lineCap: .round, lineJoin: .round))
                ctx.fill(hands[ti], with: .color(armColor.color))
            }
            for ti in 0..<tintsN { bodies[ti] = Path(); arms[ti] = Path(); hands[ti] = Path() }
            if !bulbCore.isEmpty {
                // Phone lights held aloft: two additive discs and a white core, no gradients.
                var glow = ctx
                glow.blendMode = .plusLighter
                glow.fill(halo, with: .color(pal.crowdLight.alpha(0.035 + 0.035 * pulse).color))
                glow.fill(bulb, with: .color(pal.crowdLight.alpha(0.10 + 0.08 * pulse).color))
                ctx.fill(bulbCore, with: .color(pal.white.alpha(0.95).color))
                halo = Path(); bulb = Path(); bulbCore = Path()
            }
        }

        var row = firstRow
        for person in p.people {
            if person.row != row { flush(row); row = person.row }
            let h = person.height, w = person.width
            let nod = 0.5 + 0.5 * sin(beatPhase * 0.5 + person.phase * 1.4)
            let personal = hasDynamics ? pulse : pow(0.5 + 0.5 * sin(beatPhase - 0.6 + person.phase * 0.5), 2)
            let jump = person.amp * motion * (0.22 * nod + 0.78 * personal * push)
            let sway = sin(swayPhase + person.phase * 1.4) * person.lean * (0.5 + 0.3 * min(1, drive)) * motion
            let top = person.baseY - jump
            let cx = person.x + sway
            let headR = h * 0.160
            let ti = min(tintsN - 1, max(0, Int(person.tint * Double(tintsN - 1) + 0.5)))

            let shoulderY = top + headR * 2.22
            var body = Path()
            body.move(to: CGPoint(x: cx - w * 0.56, y: top + h * 1.3))
            body.addCurve(to: CGPoint(x: cx - w * 0.50, y: shoulderY + h * 0.10),
                          control1: CGPoint(x: cx - w * 0.56, y: top + h * 0.72),
                          control2: CGPoint(x: cx - w * 0.55, y: shoulderY + h * 0.02))
            body.addQuadCurve(to: CGPoint(x: cx - w * 0.17, y: shoulderY - h * 0.02),
                              control: CGPoint(x: cx - w * 0.36, y: shoulderY - h * 0.04))
            body.addLine(to: CGPoint(x: cx + w * 0.17, y: shoulderY - h * 0.02))
            body.addQuadCurve(to: CGPoint(x: cx + w * 0.50, y: shoulderY + h * 0.10),
                              control: CGPoint(x: cx + w * 0.36, y: shoulderY - h * 0.04))
            body.addCurve(to: CGPoint(x: cx + w * 0.56, y: top + h * 1.3),
                          control1: CGPoint(x: cx + w * 0.55, y: shoulderY + h * 0.02),
                          control2: CGPoint(x: cx + w * 0.56, y: top + h * 0.72))
            body.closeSubpath()
            body.addEllipse(in: CGRect(x: cx - headR * 0.96, y: top, width: headR * 1.92, height: headR * 2.22))
            if person.hat {
                let cap = CGRect(x: cx - headR * 1.10, y: top - headR * 0.16, width: headR * 2.20, height: headR * 0.82)
                body.addRoundedRect(in: cap, cornerSize: CGSize(width: headR * 0.7, height: headR * 0.7))
            }
            bodies[ti].addPath(body)

            // Raised arms rise a little on the beat and wave slowly.
            guard person.arms > 0 else { continue }
            let pump = 0.3 * nod + 0.7 * personal
            for ai in 0..<person.arms {
                let side: Double = person.arms == 2 ? (ai == 0 ? -1 : 1) : (person.armPhase > 3.14 ? -1 : 1)
                let shoulder = CGPoint(x: cx + side * w * 0.43, y: shoulderY + h * 0.04)
                let reach = (0.16 + 0.22 * pump * push) * (0.75 + 0.25 * motion) + (person.arms == 2 ? 0.03 : 0)
                let handY = top - h * reach - (person.light ? h * 0.04 : 0)
                let wave = sin(swayPhase * 2 + person.armPhase + Double(ai) * 1.2) * w * 0.10 * person.armSway * motion
                let hand = CGPoint(x: cx + side * (w * 0.68 + wave), y: handY)
                arms[ti].move(to: shoulder)
                arms[ti].addQuadCurve(to: hand, control: CGPoint(x: cx + side * (w * 0.66 + wave * 0.4), y: top + headR * 0.48))
                let hr = max(1.5, h * 0.050)
                hands[ti].addEllipse(in: CGRect(x: hand.x - hr, y: hand.y - hr, width: hr * 2, height: hr * 2))
                if person.light && ai == 0 {
                    let r = max(1.2, h * 0.040)
                    halo.addEllipse(in: CGRect(x: hand.x - r * 2.6, y: hand.y - r * 2.6, width: r * 5.2, height: r * 5.2))
                    bulb.addEllipse(in: CGRect(x: hand.x - r * 1.45, y: hand.y - r * 1.45, width: r * 2.9, height: r * 2.9))
                    bulbCore.addEllipse(in: CGRect(x: hand.x - r, y: hand.y - r, width: r * 2, height: r * 2))
                }
            }
        }
        flush(row)
    }

    private static func drawConfetti(_ ctx: inout GraphicsContext, _ p: Prepared, t: Double,
                                     motion: Double, screenRect: CGRect) {
        let pal = p.palette
        let cols = [pal.hot, pal.cyan, pal.warm]
        let H = p.height, W = p.width
        var layer = ctx
        layer.blendMode = .plusLighter
        for bit in p.confetti {
            let cycle = (bit.phase + t * bit.fall * (0.45 + 0.55 * motion)).truncatingRemainder(dividingBy: 1)
            let y = cycle * (H + 30) - 15
            guard y > screenRect.maxY + 6 else { continue }
            let x = (bit.x + sin(t * 0.6 + bit.phaseSpin) * bit.drift * 2.2).truncatingRemainder(dividingBy: W)
            let px = x < 0 ? x + W : x
            let angle = bit.phaseSpin + t * bit.spin * motion
            let s = bit.size
            var rect = Path(CGRect(x: -s, y: -s * 0.42, width: s * 2, height: s * 0.84))
            rect = rect.applying(CGAffineTransform(rotationAngle: angle).translatedBy(x: px, y: y))
            layer.fill(rect, with: .color(cols[bit.color % 3].alpha(0.48 + 0.30 * abs(sin(angle * 1.3))).color))
        }
    }

    // MARK: - DJ and booth

    private static func drawDJBody(_ ctx: inout GraphicsContext, _ p: Prepared, cx: Double, headY: Double,
                                   hs: Double, deskTop: Double, dj: DJMotion, accentR: Double, accentL: Double) {
        let pal = p.palette
        let shoulderY = headY + hs * 2.0
        let bw = hs * 3.3

        // Torso grooves around the hips, leaning and dipping with the beat. The head inherits the
        // torso lean and adds its own nod, tilt and side-to-side sway.
        var body = ctx
        body.translateBy(x: dj.bodySway, y: 0)
        body.translateBy(x: cx, y: deskTop)
        body.rotate(by: .radians(dj.bodyLean))
        body.translateBy(x: -cx, y: -deskTop)

        var torso = Path()
        torso.move(to: CGPoint(x: cx - bw * 0.56, y: deskTop + 40))
        torso.addCurve(to: CGPoint(x: cx - bw * 0.49, y: shoulderY + hs * 0.34),
                       control1: CGPoint(x: cx - bw * 0.56, y: deskTop - hs * 0.8),
                       control2: CGPoint(x: cx - bw * 0.55 + dj.bodyLean * hs * 1.5, y: shoulderY + hs * 0.8))
        torso.addQuadCurve(to: CGPoint(x: cx - hs * 0.52, y: headY + hs * 1.16),
                           control: CGPoint(x: cx - hs * 1.20, y: shoulderY - hs * 0.08 - dj.hit * hs * 0.10))
        torso.addLine(to: CGPoint(x: cx + hs * 0.52, y: headY + hs * 1.16))
        torso.addQuadCurve(to: CGPoint(x: cx + bw * 0.49, y: shoulderY + hs * 0.34),
                           control: CGPoint(x: cx + hs * 1.20, y: shoulderY - hs * 0.08 - dj.hit * hs * 0.10))
        torso.addCurve(to: CGPoint(x: cx + bw * 0.56, y: deskTop + 40),
                       control1: CGPoint(x: cx + bw * 0.55 - dj.bodyLean * hs * 1.5, y: shoulderY + hs * 0.8),
                       control2: CGPoint(x: cx + bw * 0.56, y: deskTop - hs * 0.8))
        torso.closeSubpath()
        body.fill(torso, with: .linearGradient(Gradient(colors: [pal.jacketTop.color, pal.jacketBottom.color]),
                                               startPoint: CGPoint(x: cx, y: headY), endPoint: CGPoint(x: cx, y: deskTop)))

        // A soft chest highlight shows the torso catching the screen light as it sways.
        body.fill(Path(ellipseIn: CGRect(x: cx - hs * 1.15, y: shoulderY - hs * 0.25,
                                         width: hs * 2.3, height: hs * 1.5)),
                  with: .radialGradient(Gradient(colors: [pal.hot.alpha(0.10 + 0.10 * dj.hit * dj.groove).color, .clear]),
                                        center: CGPoint(x: cx, y: shoulderY + hs * 0.35), startRadius: 0, endRadius: hs * 1.5))

        // Shoulder rim light catches the strobes, brightening on every beat and drop.
        var rim = Path()
        rim.move(to: CGPoint(x: cx - bw * 0.49, y: shoulderY + hs * 0.34))
        rim.addQuadCurve(to: CGPoint(x: cx - hs * 0.60, y: headY + hs * 1.22),
                         control: CGPoint(x: cx - hs * 1.22, y: shoulderY - hs * 0.10))
        rim.move(to: CGPoint(x: cx + bw * 0.49, y: shoulderY + hs * 0.34))
        rim.addQuadCurve(to: CGPoint(x: cx + hs * 0.60, y: headY + hs * 1.22),
                         control: CGPoint(x: cx + hs * 1.22, y: shoulderY - hs * 0.10))
        let rimBoost = min(1, 0.18 + 0.24 * dj.hit + 0.22 * dj.drop + 0.14 * max(accentR, accentL))
        body.stroke(rim, with: .color(pal.cyan.alpha(rimBoost).color), lineWidth: max(1, hs * 0.09))
        body.stroke(rim, with: .color(pal.hot.alpha(0.10 + 0.16 * dj.hit * dj.groove).color), lineWidth: max(0.7, hs * 0.045))

        // Head group: neck, head and headphones tilt and sway independently over the torso.
        var head = body
        let neckPivot = CGPoint(x: cx + dj.headSway, y: headY + hs * 0.72)
        head.translateBy(x: neckPivot.x, y: neckPivot.y)
        head.rotate(by: .radians(dj.headTilt))
        head.translateBy(x: -neckPivot.x, y: -neckPivot.y)
        head.translateBy(x: dj.headSway, y: 0)
        // Neck leans with the head so the head never looks detached.
        var neck = Path()
        neck.move(to: CGPoint(x: cx - hs * 0.44, y: headY + hs * 1.64))
        neck.addLine(to: CGPoint(x: cx - hs * 0.38, y: headY + hs * 0.72))
        neck.move(to: CGPoint(x: cx + hs * 0.44, y: headY + hs * 1.64))
        neck.addLine(to: CGPoint(x: cx + hs * 0.38, y: headY + hs * 0.72))
        head.stroke(neck, with: .color(pal.jacketBottom.color), style: StrokeStyle(lineWidth: hs * 0.76, lineCap: .round))
        // Head and jaw, nodding and tilting.
        let headRect = CGRect(x: cx - hs * 0.88, y: headY - hs * 1.0, width: hs * 1.76, height: hs * 2.10)
        head.fill(Path(ellipseIn: headRect), with: .linearGradient(
            Gradient(colors: [pal.crowdNear.mix(pal.jacketTop, 0.25).color, pal.crowdNear.mix(pal.jacketTop, 0.52).color]),
            startPoint: CGPoint(x: cx, y: headY - hs), endPoint: CGPoint(x: cx, y: headY + hs)))
        // A tiny dark visor + catchlight so the head tilt is easy to read.
        let visorY = headY - hs * 0.12 - dj.hit * hs * 0.05
        head.fill(Path(roundedRect: CGRect(x: cx - hs * 0.58, y: visorY, width: hs * 1.16, height: hs * 0.36),
                       cornerRadius: hs * 0.16),
                  with: .color(RGBA(0.03, 0.035, 0.06, 0.92).color))
        head.fill(Path(roundedRect: CGRect(x: cx - hs * 0.46, y: visorY + hs * 0.07, width: hs * 0.46, height: hs * 0.10),
                       cornerRadius: hs * 0.05),
                  with: .color(pal.hot.alpha(0.34 + 0.26 * dj.hit + 0.22 * dj.drop).color))
        head.fill(Path(roundedRect: CGRect(x: cx + hs * 0.08, y: visorY + hs * 0.07, width: hs * 0.32, height: hs * 0.10),
                       cornerRadius: hs * 0.05),
                  with: .color(pal.cyan.alpha(0.28 + 0.24 * dj.hit + 0.18 * dj.drop).color))

        // Headphone band and cups.
        var band = Path()
        band.move(to: CGPoint(x: cx - hs * 1.02, y: headY - hs * 0.08))
        band.addCurve(to: CGPoint(x: cx + hs * 1.02, y: headY - hs * 0.08),
                      control1: CGPoint(x: cx - hs * 0.82, y: headY - hs * 1.62),
                      control2: CGPoint(x: cx + hs * 0.82, y: headY - hs * 1.62))
        head.stroke(band, with: .color(pal.metalTop.color), style: StrokeStyle(lineWidth: max(2.2, hs * 0.18), lineCap: .round))
        head.stroke(band, with: .color(pal.hot.alpha(min(1, 0.52 + 0.30 * dj.beat + 0.25 * dj.drop)).color),
                    style: StrokeStyle(lineWidth: max(0.8, hs * 0.055), lineCap: .round))
        for side in [-1.0, 1.0] {
            let cup = CGRect(x: cx + side * hs * 0.92 - hs * 0.22, y: headY - hs * 0.30,
                             width: hs * 0.44, height: hs * 0.86)
            let path = Path(roundedRect: cup, cornerRadius: hs * 0.18, style: .continuous)
            head.fill(path, with: .linearGradient(Gradient(colors: [pal.metalTop.color, pal.metalDark.color]),
                                                  startPoint: CGPoint(x: cup.minX, y: cup.minY), endPoint: CGPoint(x: cup.maxX, y: cup.maxY)))
            head.stroke(path, with: .color(pal.cyan.alpha(min(1, 0.32 + 0.30 * dj.beat + 0.26 * dj.drop)).color),
                        lineWidth: max(0.8, hs * 0.06))
            let pulseR = hs * (0.10 + 0.035 * dj.hit + 0.05 * dj.drop)
            head.fill(FX.circle(CGPoint(x: cup.midX, y: cup.midY), pulseR),
                      with: .color(pal.hot.alpha(min(1, 0.65 + 0.30 * dj.beat)).color))
        }
        // Light falling on the DJ's shoulders from the screen, pulsing on the drop.
        head.fill(Path(ellipseIn: CGRect(x: cx - hs * 1.7, y: headY - hs * 2.0, width: hs * 3.4, height: hs * 1.3)),
                  with: .radialGradient(Gradient(colors: [pal.hot.alpha(0.12 + 0.10 * dj.drop + 0.06 * dj.hit).color, .clear]),
                                        center: CGPoint(x: cx, y: headY - hs * 1.2), startRadius: 0, endRadius: hs * 1.7))
    }

    private static func drawDesk(_ ctx: inout GraphicsContext, _ p: Prepared, cx: Double, deskTop: Double,
                                 H: Double, W: Double, k: Double, t: Double, beat: Double, hit: Double,
                                 intensity: Double, motion: Double) {
        let pal = p.palette
        let deskW = min(W * 0.70, 1100 * k)
        let rect = CGRect(x: cx - deskW / 2, y: deskTop, width: deskW, height: H - deskTop + 30)
        let path = Path(roundedRect: rect, cornerRadius: max(6, 14 * k), style: .continuous)
        ctx.fill(Path(roundedRect: rect.offsetBy(dx: 0, dy: -6 * k), cornerRadius: max(6, 14 * k)),
                 with: .color(.black.opacity(0.38)))
        ctx.fill(path, with: .linearGradient(Gradient(colors: [pal.deskTop.color, pal.deskBottom.color, Color.black.opacity(0.96)]),
                                             startPoint: CGPoint(x: cx, y: deskTop), endPoint: CGPoint(x: cx, y: H)))
        // Sloped top lip.
        let lip = Path(roundedRect: CGRect(x: rect.minX, y: deskTop - 3 * k, width: rect.width, height: 8 * k),
                       cornerRadius: 4 * k, style: .continuous)
        ctx.fill(lip, with: .linearGradient(Gradient(colors: [pal.metalTop.alpha(0.85).color, pal.metalDark.alpha(0.85).color]),
                                            startPoint: CGPoint(x: cx, y: deskTop - 3 * k), endPoint: CGPoint(x: cx, y: deskTop + 5 * k)))
        // LED equaliser strip along the front edge of the booth.
        let stripY = deskTop + 13 * k
        let bars = 34
        let stripW = min(deskW * 0.62, 640 * k)
        let barGap = stripW / Double(bars)
        for i in 0..<bars {
            let f = Double(i) / Double(bars - 1)
            let envWave = 0.5 + 0.5 * sin(t * 2.4 + f * 5.5) * sin(t * 0.9 + f * 1.8)
            let level = (0.20 + 0.80 * envWave) * (0.65 + 0.35 * beat) * intensity
            let bh = max(1.5, (5 + 15 * level) * k)
            let bx = cx - stripW / 2 + Double(i) * barGap
            let col = i % 2 == 0 ? pal.hot : pal.cyan
            ctx.fill(Path(roundedRect: CGRect(x: bx, y: stripY, width: max(1.4, barGap * 0.52), height: bh), cornerRadius: 1.5 * k),
                     with: .color(col.alpha((0.30 + 0.58 * level) * 0.9).color))
        }
        // Faint booth branding under the strip.
        ctx.draw(Text("LYRICSCREEN · LIVE MIX").font(.system(size: max(5, 8.5 * k), weight: .semibold, design: .monospaced))
                    .tracking(2.0 * k).foregroundColor(pal.white.alpha(0.24).color),
                 at: CGPoint(x: cx, y: deskTop + 42 * k), anchor: .center)
    }

    private static func drawDeck(_ ctx: inout GraphicsContext, cx: Double, deskTop: Double, w: Double, h: Double,
                                 side: Double, t: Double, beat: Double, hit: Double, motion: Double,
                                 p: Prepared) {
        let pal = p.palette, k = max(p.unit, 0.78) * ((p.height > 700) ? 1.10 : 1.0)
        let rect = CGRect(x: cx - w / 2, y: deskTop - h, width: w, height: h)
        let box = Path(roundedRect: rect, cornerRadius: max(4, 9 * k), style: .continuous)
        ctx.fill(Path(roundedRect: rect.offsetBy(dx: 0, dy: 4 * k), cornerRadius: max(4, 9 * k)), with: .color(.black.opacity(0.45)))
        ctx.fill(box, with: .linearGradient(Gradient(colors: [pal.metalTop.mix(pal.metalDark, 0.55).color, pal.metalDark.color]),
                                            startPoint: CGPoint(x: rect.minX, y: rect.minY), endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
        ctx.stroke(box, with: .color(.white.opacity(0.13)), lineWidth: max(0.7, 1.0 * k))

        let platterR = min(w * 0.29, h * 0.43)
        let center = CGPoint(x: rect.midX, y: rect.midY - h * 0.04)
        ctx.fill(FX.circle(center, platterR * 1.08), with: .color(.black.opacity(0.72)))
        ctx.stroke(FX.circle(center, platterR * 1.06), with: .color((side < 0 ? pal.cyan : pal.hot).alpha(0.28 + 0.35 * beat).color),
                   lineWidth: max(0.8, 1.5 * k))
        // Platter rotates continuously while the track plays, with a few marks showing the spin.
        let spin = envSpin(t: t, side: side) * (envSpinScale(motion: motion))
        ctx.fill(FX.circle(center, platterR), with: .radialGradient(
            Gradient(colors: [pal.metalTop.mix(pal.metalDark, 0.35).color, pal.metalDark.color, Color.black.opacity(0.92)]),
            center: CGPoint(x: center.x - platterR * 0.25, y: center.y - platterR * 0.25), startRadius: 0, endRadius: platterR))
        for ring in [0.80, 0.60, 0.40] {
            ctx.stroke(FX.circle(center, platterR * ring), with: .color(.white.opacity(0.055)), lineWidth: max(0.5, 0.8 * k))
        }
        var marks = Path()
        for i in 0..<8 {
            let ang = spin + Double(i) / 8 * 2 * .pi
            let r0 = platterR * 0.62, r1 = platterR * 0.88
            marks.move(to: CGPoint(x: center.x + cos(ang) * r0, y: center.y + sin(ang) * r0))
            marks.addLine(to: CGPoint(x: center.x + cos(ang) * r1, y: center.y + sin(ang) * r1))
        }
        ctx.stroke(marks, with: .color(pal.white.alpha(0.22).color), style: StrokeStyle(lineWidth: max(0.7, 1.2 * k), lineCap: .round))
        ctx.fill(FX.circle(center, platterR * 0.26), with: .color((side < 0 ? pal.cyan : pal.hot).alpha(0.75).color))
        ctx.fill(FX.circle(center, platterR * 0.10), with: .color(Color.black.opacity(0.9)))
        // Performance pads below the platter.
        let pads = 4
        let padW = p.width > 0 ? (w * 0.13) : 12
        let padY = rect.maxY - h * 0.20
        for i in 0..<pads {
            let lit = ((i + Int(floor(t * 2.0))) % 2 == 0) && beat > 0.3
            let px = rect.minX + w * 0.15 + Double(i) * (padW * 1.28)
            let pr = CGRect(x: px, y: padY, width: padW, height: max(3, h * 0.12))
            ctx.fill(Path(roundedRect: pr, cornerRadius: padW * 0.24),
                     with: .color((i % 2 == 0 ? pal.hot : pal.cyan).alpha(lit ? 0.85 : 0.28).color))
        }
        // Small corner jewel light.
        ctx.fill(FX.circle(CGPoint(x: rect.maxX - w * 0.12, y: rect.minY + h * 0.15), max(1.2, 2.1 * k)),
                 with: .color((side < 0 ? pal.cyan : pal.hot).alpha(0.55 + 0.40 * hit).color))
    }

    private static func envSpin(t: Double, side: Double) -> Double {
        // Counter-rotating platters at 33⅓ RPM, slightly offset so the decks feel independent.
        -t * 2 * Double.pi * (100.0 / 3.0) / 60 * (side < 0 ? 1.0 : 0.86) + side * 0.6
    }

    private static func envSpinScale(motion: Double) -> Double { 0.25 + 0.75 * motion }

    private static func drawMixer(_ ctx: inout GraphicsContext, cx: Double, deskTop: Double, w: Double, h: Double,
                                  t: Double, beat: Double, hit: Double, intensity: Double, motion: Double,
                                  p: Prepared) {
        let pal = p.palette, k = max(p.unit, 0.78) * ((p.height > 700) ? 1.10 : 1.0)
        let rect = CGRect(x: cx - w / 2, y: deskTop - h, width: w, height: h)
        let box = Path(roundedRect: rect, cornerRadius: max(4, 8 * k), style: .continuous)
        ctx.fill(Path(roundedRect: rect.offsetBy(dx: 0, dy: 4 * k), cornerRadius: max(4, 8 * k)), with: .color(.black.opacity(0.45)))
        ctx.fill(box, with: .linearGradient(Gradient(colors: [pal.metalTop.mix(pal.metalDark, 0.5).color, pal.metalDark.color]),
                                            startPoint: CGPoint(x: rect.minX, y: rect.minY), endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
        ctx.stroke(box, with: .color(.white.opacity(0.14)), lineWidth: max(0.7, 1.0 * k))

        // Tiny OLED display with a scrolling waveform and BPM.
        let dispW = w * 0.42, dispH = h * 0.27
        let disp = CGRect(x: rect.midX - dispW / 2, y: rect.minY + h * 0.13, width: dispW, height: dispH)
        ctx.fill(Path(roundedRect: disp, cornerRadius: dispH * 0.22), with: .color(RGBA(0.02, 0.07, 0.09, 1).color))
        ctx.stroke(Path(roundedRect: disp, cornerRadius: dispH * 0.22), with: .color(pal.cyan.alpha(0.38).color),
                   lineWidth: max(0.5, 0.8 * k))
        var wave = Path()
        let n = 12
        for i in 0...n {
            let f = Double(i) / Double(n)
            let x = disp.minX + dispW * (0.06 + 0.56 * f)
            let amp = dispH * (0.18 + 0.28 * abs(sin(t * 5.0 + f * 9.0 + Double(i) * 0.3)) * (0.55 + 0.45 * beat))
            let y = disp.midY + sin(t * 8.0 + f * 14.0) * amp
            if i == 0 { wave.move(to: CGPoint(x: x, y: y)) } else { wave.addLine(to: CGPoint(x: x, y: y)) }
        }
        ctx.stroke(wave, with: .color(pal.cyan.alpha(0.8 * intensity).color), style: StrokeStyle(lineWidth: max(0.7, 1.2 * k), lineCap: .round))
        ctx.draw(Text("124").font(.system(size: max(4.5, dispH * 0.42), weight: .bold, design: .monospaced))
                    .foregroundColor(pal.white.alpha(0.9).color),
                 at: CGPoint(x: disp.maxX - dispW * 0.18, y: disp.midY), anchor: .center)

        // Two channel strips: fader cap bouncing on the beat, level LEDs beside it.
        let chCount = 2
        let stripTop = rect.minY + h * 0.48
        let stripH = h * 0.36
        for c in 0..<chCount {
            let x = rect.minX + w * (0.24 + 0.22 * Double(c))
            let track = Path(roundedRect: CGRect(x: x - 1.2 * k, y: stripTop, width: 2.4 * k, height: stripH),
                             cornerRadius: 1.2 * k)
            ctx.fill(track, with: .color(.black.opacity(0.55)))
            let fader = 0.35 + 0.42 * (0.5 + 0.5 * sin(t * (0.9 + 0.35 * Double(c)) + Double(c) * 1.7)) * (0.55 + 0.45 * beat)
            let capY = stripTop + stripH * (1 - fader)
            let cap = CGRect(x: x - w * 0.055, y: capY - h * 0.045, width: w * 0.11, height: h * 0.09)
            ctx.fill(Path(roundedRect: cap, cornerRadius: h * 0.025), with: .linearGradient(
                Gradient(colors: [pal.white.mix(pal.cyan, 0.2).color, pal.metalTop.color]),
                startPoint: CGPoint(x: cap.minX, y: cap.minY), endPoint: CGPoint(x: cap.maxX, y: cap.maxY)))
            // VU column beside the strip.
            let vx = x + w * 0.085
            for seg in 0..<5 {
                let level = 0.25 + 0.75 * (0.5 + 0.5 * sin(t * 3.0 + Double(seg) * 0.7 + Double(c) * 1.3)) * (0.55 + 0.45 * hit)
                let on = Double(seg) / 5.0 < level
                let col = seg >= 4 ? pal.hot : (seg >= 3 ? pal.warm : pal.cyan)
                let segRect = CGRect(x: vx, y: stripTop + stripH - (Double(seg + 1) * stripH / 5.0),
                                     width: w * 0.035, height: stripH / 5.0 - 2 * k)
                ctx.fill(Path(roundedRect: segRect, cornerRadius: 1 * k),
                         with: .color(col.alpha(on ? 0.80 : 0.13).color))
            }
        }
        // Crossfader along the bottom edge.
        let cfW = w * 0.50, cfH = max(2.5, 4 * k)
        let cfRect = CGRect(x: rect.midX - cfW / 2, y: rect.maxY - h * 0.15, width: cfW, height: cfH)
        ctx.fill(Path(roundedRect: cfRect, cornerRadius: cfH / 2), with: .color(.black.opacity(0.55)))
        let cfPos = 0.5 + 0.38 * sin(t * 0.75) * motion
        let cfCap = CGRect(x: cfRect.minX + (cfW - w * 0.06) * cfPos, y: cfRect.minY - h * 0.045,
                           width: w * 0.06, height: cfH + h * 0.09)
        ctx.fill(Path(roundedRect: cfCap, cornerRadius: cfH * 0.6), with: .color(pal.white.mix(pal.hot, 0.25).color))
        // Three small knobs above the display.
        for i in 0..<3 {
            let kx = rect.minX + w * (0.18 + 0.12 * Double(i))
            let ky = rect.minY + h * 0.14
            ctx.fill(FX.circle(CGPoint(x: kx, y: ky), max(1.8, h * 0.075)), with: .radialGradient(
                Gradient(colors: [pal.metalTop.color, pal.metalDark.color]), center: CGPoint(x: kx, y: ky),
                startRadius: 0, endRadius: h * 0.075))
            ctx.stroke(FX.circle(CGPoint(x: kx, y: ky), max(1.8, h * 0.075)), with: .color(.white.opacity(0.16)), lineWidth: max(0.5, 0.7 * k))
        }
    }

    /// Transforms a point from torso-local space into canvas space using the same sway and lean
    /// that `drawDJBody` uses, so shoulders and arms stay attached to the dancing body.
    private static func torsoPoint(_ pt: CGPoint, cx: Double, deskTop: Double, dj: DJMotion) -> CGPoint {
        let dx = pt.x - cx, dy = pt.y - deskTop
        let c = cos(dj.bodyLean), s = sin(dj.bodyLean)
        return CGPoint(x: cx + dj.bodySway + dx * c - dy * s, y: deskTop + dx * s + dy * c)
    }

    private static func drawDJArms(_ ctx: inout GraphicsContext, _ p: Prepared, cx: Double, headY: Double, hs: Double,
                                   deskTop: Double, leftDeckX: Double, rightDeckX: Double, deckW: Double,
                                   deckH: Double, deckOffset: Double, k: Double, dj: DJMotion) {
        let pal = p.palette
        let shoulderY = headY + hs * 2.05
        let armW = max(4, hs * 0.68)
        let skin = pal.crowdNear.mix(pal.jacketTop, 0.28).color
        let motion = dj.motion, groove = dj.groove, beatPhase = dj.beatPhase

        // Resting hands: left scratches the platter, right taps pads / rides the mixer. Both react
        // to the beat and word energy. Raised accents and beat drops lift them off the gear.
        let leftScratch = sin(beatPhase * 2.0) * (5.0 + 6.0 * groove) * k * motion
        let leftBounce = abs(sin(beatPhase * 2.0)) * (2.0 + 3.2 * groove) * k * motion
        let leftRest = CGPoint(x: leftDeckX + leftScratch + deckW * 0.16,
                               y: deskTop - deckH * 0.52 - leftBounce - dj.hit * 2.6 * k * motion)
        let rightTapX = sin(beatPhase + 0.8) * (3.5 + 4.2 * groove) * k * motion
        let rightRest = CGPoint(x: rightDeckX - deckW * 0.16 + rightTapX,
                                y: deskTop - deckH * 0.52 - dj.hit * (3.4 + 2.0 * groove) * k * motion
                                    - dj.beat * 2.4 * k * motion)

        // Shoulders attached to the swaying torso.
        let sL = torsoPoint(CGPoint(x: cx - hs * 1.22, y: shoulderY - dj.hit * hs * 0.10), cx: cx, deskTop: deskTop, dj: dj)
        let sR = torsoPoint(CGPoint(x: cx + hs * 1.22, y: shoulderY - dj.hit * hs * 0.10), cx: cx, deskTop: deskTop, dj: dj)

        // Accent routines: right fist pump / point on every other bar, left hand salute on the
        // off bars, and both arms up for the phrase drop (pumping twice as fast on the drop).
        let dropPump = sin(beatPhase * 2.0) * 0.16 * dj.drop
        // Drops alternate which arm takes the big fist pump; the other hand stays on the gear
        // (or lifts only a little), so the pose reads as a dance move instead of a T-pose.
        let dropRight = dj.dropLift * (dj.move % 2 == 0 ? 1.0 : 0.26)
        let dropLeft = dj.dropLift * (dj.move % 2 == 1 ? 0.96 : 0.22)
        let rightLift = max(dj.accentR * (dj.move == 1 ? 0.88 : 0.72),
                            dropRight * (0.86 + dropPump + (dj.move == 3 ? 0.10 : 0)))
        let leftLift = max(dj.accentL * (dj.move == 2 ? 0.70 : 0.55),
                           dropLeft * (0.82 + dropPump * 0.55))
        let moveOut: Double = Double(max(0, dj.move - 1))
        let rRaiseX: Double = sR.x + hs * (0.16 + 0.10 * moveOut)
        let rRaiseY: Double = sR.y - hs * (2.75 + 0.30 * dj.hit + 0.20 * dj.accentR)
        let rRaise = CGPoint(x: rRaiseX, y: rRaiseY)
        let lRaiseX: Double = sL.x - hs * (0.16 + (dj.move == 2 ? 0.18 : 0.0))
        let lRaiseY: Double = sL.y - hs * (2.55 + 0.28 * dj.hit + 0.18 * dj.accentL)
        let lRaise = CGPoint(x: lRaiseX, y: lRaiseY)
        let rightHand = CGPoint(x: lerp(rightRest.x, rRaise.x, rightLift),
                                y: lerp(rightRest.y, rRaise.y, rightLift))
        let leftHand = CGPoint(x: lerp(leftRest.x, lRaise.x, leftLift),
                               y: lerp(leftRest.y, lRaise.y, leftLift))

        func drawArm(side: Double, shoulder: CGPoint, hand: CGPoint, rest: CGPoint, lift: Double,
                     raised: CGPoint, isRight: Bool) {
            // Elbow bends out over the deck while working, and tucks up beside the body when raised.
            // Working elbow drops toward the desk so the arm bends visibly instead of reading as a bar.
            let workElbow = CGPoint(x: shoulder.x + side * deckOffset * 0.34,
                                    y: shoulder.y + hs * (2.15 + 0.15 * dj.hit))
            let upElbow = CGPoint(x: shoulder.x + side * hs * (0.92 + 0.18 * dj.drop),
                                  y: shoulder.y + hs * (0.58 - 0.20 * max(dj.accentR, dj.accentL) - 0.10 * dj.drop))
            let elbow = CGPoint(x: lerp(workElbow.x, upElbow.x, lift),
                                y: lerp(workElbow.y, upElbow.y, lift))
            // Two segments with a rounded elbow joint: a real bent arm over the gear or in the air.
            var arm = Path()
            arm.move(to: shoulder)
            arm.addLine(to: elbow)
            arm.addLine(to: hand)
            // Sleeve, with a dark underside for volume.
            ctx.stroke(arm, with: .color(pal.jacketBottom.alpha(0.55).color),
                       style: StrokeStyle(lineWidth: armW * 1.14, lineCap: .round, lineJoin: .round))
            ctx.stroke(arm, with: .color(skin), style: StrokeStyle(lineWidth: armW, lineCap: .round, lineJoin: .round))
            // Rim highlight along the top of the sleeve, racing with the beat.
            var rim = Path()
            rim.move(to: CGPoint(x: shoulder.x, y: shoulder.y - armW * 0.22))
            rim.addLine(to: CGPoint(x: elbow.x, y: elbow.y - armW * 0.22))
            rim.addLine(to: CGPoint(x: hand.x, y: hand.y - armW * 0.22))
            let rimA = min(1, 0.14 + 0.24 * dj.hit + 0.26 * lift + 0.24 * dj.drop)
            ctx.stroke(rim, with: .color((isRight ? pal.cyan : pal.hot).alpha(rimA).color),
                       style: StrokeStyle(lineWidth: max(0.8, armW * 0.14), lineCap: .round))

            // Wrist cuff / hand: a round fist over the deck, or a pointing / fist-up hand in the air.
            let handR = armW * (0.54 + 0.08 * lift)
            ctx.fill(FX.circle(hand, handR), with: .color(pal.crowdNear.mix(pal.jacketTop, 0.35).color))
            if lift > 0.35 {
                // Fingers: one pointing finger for controlled accents, a tight fist for drops.
                let fist = lift > 0.72 || dj.dropLift > 0.45
                if fist {
                    for i in -1...1 {
                        let fx = hand.x + side * Double(i) * handR * 0.42
                        let fy = hand.y - handR * 0.50
                        ctx.fill(FX.circle(CGPoint(x: fx, y: fy), handR * 0.31), with: .color(pal.crowdNear.mix(pal.jacketTop, 0.42).color))
                    }
                } else {
                    var finger = Path()
                    finger.move(to: CGPoint(x: hand.x + side * handR * 0.15, y: hand.y - handR * 0.35))
                    finger.addLine(to: CGPoint(x: hand.x + side * handR * 0.62, y: hand.y - handR * 1.65))
                    ctx.stroke(finger, with: .color(pal.crowdNear.mix(pal.jacketTop, 0.40).color),
                               style: StrokeStyle(lineWidth: handR * 0.52, lineCap: .round))
                }
                // A little air flare under the raised fist / hand.
                let fx = hand.x + side * handR * 0.45
                let fy = hand.y - handR * 1.05
                ctx.fill(FX.circle(CGPoint(x: hand.x, y: hand.y), handR * (2.6 + 1.4 * dj.hit)),
                         with: .radialGradient(Gradient(colors: [(isRight ? pal.hot : pal.cyan).alpha(0.20 * lift * (0.55 + 0.35 * dj.hit)).color, .clear]),
                                               center: hand, startRadius: 0, endRadius: handR * (3.2 + 1.4 * dj.hit)))
                ctx.fill(FX.circle(CGPoint(x: fx, y: fy), max(0.8, handR * 0.28)),
                         with: .color(pal.white.alpha(0.65 * lift * (0.55 + 0.45 * dj.hit)).color))
            }
            // Touch glow / pad ripple while the hand is working the gear.
            if lift < 0.45 {
                let press = (1 - lift) * (dj.hit * 0.7 + 0.3 * groove)
                ctx.stroke(FX.circle(hand, handR * (1.10 + 0.42 * dj.hit)),
                           with: .color((isRight ? pal.cyan : pal.hot).alpha(0.20 + 0.36 * press).color),
                           lineWidth: max(0.7, k * 0.9))
                // tiny impact ticks on a hard hit
                if dj.hit > 0.55 {
                    var ticks = Path()
                    let tickR = handR * (1.8 + 0.8 * dj.hit)
                    for a in [0.0, .pi * 0.5, .pi, .pi * 1.5] {
                        ticks.move(to: CGPoint(x: hand.x + cos(a) * handR * 1.25, y: hand.y + sin(a) * handR * 1.25))
                        ticks.addLine(to: CGPoint(x: hand.x + cos(a) * tickR, y: hand.y + sin(a) * tickR))
                    }
                    ctx.stroke(ticks, with: .color(pal.white.alpha(0.38 * dj.hit).color),
                               style: StrokeStyle(lineWidth: max(0.6, k * 0.75), lineCap: .round))
                }
            }
        }

        drawArm(side: -1, shoulder: sL, hand: leftHand, rest: leftRest, lift: leftLift, raised: lRaise, isRight: false)
        drawArm(side: 1, shoulder: sR, hand: rightHand, rest: rightRest, lift: rightLift, raised: rRaise, isRight: true)
    }

    // MARK: - Lyric screen

    @MainActor
    private static func drawScreen(_ ctx: inout GraphicsContext, _ p: Prepared, t: Double, env: StyleEnvironment,
                                   screenRect: CGRect, beat: Double, beatPhase: Double, motion: Double,
                                   intensity: Double) {
        let pal = p.palette, u = p.unit
        let layout = p.layout
        let corner = max(9, min(22, screenRect.height * 0.075))
        let surface = Path(roundedRect: screenRect, cornerRadius: corner, style: .continuous)

        // Halo and drop shadow, drawn as cheap translucent shapes instead of blur filters.
        ctx.fill(Path(roundedRect: screenRect.insetBy(dx: -16 * u, dy: -10 * u), cornerRadius: corner + 14 * u),
                 with: .color(pal.hot.alpha(0.035 * intensity).color))
        ctx.fill(Path(roundedRect: screenRect.insetBy(dx: -7 * u, dy: -4 * u), cornerRadius: corner + 6 * u),
                 with: .color(pal.hot.alpha(0.085 * intensity).color))
        ctx.fill(Path(roundedRect: screenRect.offsetBy(dx: 0, dy: 7 * u), cornerRadius: corner),
                 with: .color(.black.opacity(0.42)))
        // Bezel.
        ctx.fill(surface, with: .linearGradient(Gradient(colors: [pal.bezelTop.color, pal.bezelBottom.color]),
                                                startPoint: CGPoint(x: 0, y: screenRect.minY), endPoint: CGPoint(x: 0, y: screenRect.maxY)))
        ctx.stroke(Path(roundedRect: screenRect.insetBy(dx: 0.6, dy: 0.6), cornerRadius: corner, style: .continuous),
                   with: .linearGradient(Gradient(stops: [.init(color: pal.white.alpha(0.30).color, location: 0),
                                                          .init(color: pal.white.alpha(0.05).color, location: 0.4),
                                                          .init(color: .clear, location: 1)]),
                                         startPoint: CGPoint(x: 0, y: screenRect.minY), endPoint: CGPoint(x: 0, y: screenRect.maxY)),
                   lineWidth: max(0.8, 1.1 * u))
        // Tiny status LEDs in the bezel corners.
        for (sx, sy, col) in [(screenRect.minX + 9 * u, screenRect.minY + 7 * u, pal.cyan),
                              (screenRect.maxX - 9 * u, screenRect.minY + 7 * u, pal.hot)] {
            ctx.fill(FX.circle(CGPoint(x: sx, y: sy), max(1.0, 1.6 * u)), with: .color(col.alpha(0.50 + 0.35 * beat).color))
        }

        let bezel = max(3, 5 * max(u, 0.72))
        let inner = Self.screenInner(screenRect, u: u)
        let innerCorner = max(5, corner - bezel * 0.8)
        let innerPath = Path(roundedRect: inner, cornerRadius: innerCorner, style: .continuous)
        ctx.fill(innerPath, with: .linearGradient(Gradient(colors: [pal.screenTop.color, pal.screenBottom.color]),
                                                  startPoint: CGPoint(x: 0, y: inner.minY), endPoint: CGPoint(x: 0, y: inner.maxY)))

        let padH = max(8, 14 * max(u, 0.70))
        let headerH = max(12, 18 * max(u, 0.70))
        let lyricRect = CGRect(x: inner.minX + padH + 4 * u, y: inner.minY + headerH + 2 * u,
                               width: inner.width - 2 * (padH + 4 * u), height: inner.height - headerH - padH - 2 * u)
        let lyricCy = lyricRect.midY

        // Subtle screen glass sheen inside the panel, clipped away from text.
        var screenCtx = ctx
        screenCtx.clip(to: innerPath)
        screenCtx.fill(Path(CGRect(x: inner.minX, y: inner.minY, width: inner.width, height: inner.height * 0.42)),
                       with: .linearGradient(Gradient(colors: [pal.cyan.alpha(0.06).color, .clear]),
                                             startPoint: CGPoint(x: 0, y: inner.minY), endPoint: CGPoint(x: 0, y: inner.minY + inner.height * 0.42)))
        // LED panel grid: faint horizontal scan lines.
        var scan = Path()
        var sy = inner.minY + 3
        while sy < inner.maxY {
            scan.move(to: CGPoint(x: inner.minX, y: sy)); scan.addLine(to: CGPoint(x: inner.maxX, y: sy))
            sy += max(2.5, 4.0 * max(u, 0.65))
        }
        screenCtx.stroke(scan, with: .color(.black.opacity(0.16)), lineWidth: max(0.6, 0.8 * u))
        screenCtx.stroke(innerPath, with: .color(.black.opacity(0.80)), lineWidth: max(1.2, 2 * u))

        // Header: live indicator, title and BPM dots.
        let headerMid = inner.minY + headerH * 0.55
        let dotR = max(1.8, 2.8 * max(u, 0.7))
        let liveDot = CGPoint(x: inner.minX + padH + dotR, y: headerMid)
        screenCtx.fill(FX.circle(liveDot, dotR * (2.3 + 0.5 * beat)), with: .color(pal.hot.alpha(0.14 + 0.12 * beat).color))
        screenCtx.fill(FX.circle(liveDot, dotR), with: .color(pal.hot.alpha(0.75 + 0.25 * beat).color))
        screenCtx.draw(Text("LIVE").font(.system(size: max(7, 10.5 * max(u, 0.7)), weight: .heavy, design: .monospaced))
                        .tracking(1.2 * max(u, 0.7)).foregroundColor(pal.white.alpha(0.88).color),
                       at: CGPoint(x: liveDot.x + dotR + 6 * max(u, 0.7), y: headerMid), anchor: .leading)
        screenCtx.draw(Text("DJ BOOTH · LYRIC SCREEN").font(.system(size: max(6, 9.5 * max(u, 0.7)), weight: .semibold, design: .monospaced))
                        .tracking(1.6 * max(u, 0.7)).foregroundColor(pal.white.alpha(0.44).color),
                       at: CGPoint(x: inner.midX + 8 * u, y: headerMid), anchor: .center)
        let beatDotsX = inner.maxX - padH - 34 * max(u, 0.7)
        for i in 0..<4 {
            let phase = (t * Self.bpm / 60.0).truncatingRemainder(dividingBy: 4)
            let on = Int(floor(phase)) == i
            let c = on ? pal.hot : pal.metalTop
            let r = max(1.4, 2.0 * max(u, 0.7)) * (on ? 1.0 + 0.25 * beat : 1.0)
            screenCtx.fill(FX.circle(CGPoint(x: beatDotsX + Double(i) * 8 * max(u, 0.7), y: headerMid), r),
                           with: .color(c.alpha(on ? 0.95 : 0.38).color))
        }
        screenCtx.draw(Text("\(Int(Self.bpm)) BPM").font(.system(size: max(6, 9.5 * max(u, 0.7)), weight: .semibold, design: .monospaced))
                        .foregroundColor(pal.white.alpha(0.58).color),
                       at: CGPoint(x: inner.maxX - padH, y: headerMid + 14 * max(u, 0.7)), anchor: .trailing)
        var headerLine = Path()
        headerLine.move(to: CGPoint(x: inner.minX + padH, y: inner.minY + headerH))
        headerLine.addLine(to: CGPoint(x: inner.maxX - padH, y: inner.minY + headerH))
        screenCtx.stroke(headerLine, with: .color(pal.white.alpha(0.11).color), lineWidth: max(0.5, 0.8 * u))

        // Lyrics, clipped to the text band so sliding lines never cross the header or bezel.
        var lctx = screenCtx
        lctx.clip(to: Path(roundedRect: lyricRect, cornerRadius: max(2, 4 * u)))
        let lines = layout.lines
        var drewLine = false
        if !lines.isEmpty {
            let cur = layout.line(at: t, lead: 0.28)
            let isLast = cur == lines.count - 1
            if cur >= 0, t <= lines[cur].end + 0.46 {
                let line = lines[cur]
                let enter = smoothstep(line.start - 0.28, line.start - 0.02, t)
                let exit: Double = isLast ? smoothstep(line.end - 0.08, line.end + 0.42, t) : 0
                let alpha = enter * (1 - exit)
                if alpha > 0.006 {
                    drewLine = true
                    let y = lyricCy + (1 - Ease.outCubic(enter)) * layout.lineHeight * 0.80 - exit * layout.lineHeight * 0.62
                    drawLyricLine(&lctx, line, index: cur, p: p, t: t, env: env, cy: y, alpha: alpha, fontSize: layout.fontSize)
                }
                // Previous line scrolls out upward before the new line takes over.
                if cur > 0 {
                    let prev = lines[cur - 1]
                    let leaveStart = min(line.start - 0.25, prev.end - 0.03)
                    let leave = smoothstep(leaveStart, leaveStart + 0.34, t)
                    if leave < 0.995 {
                        drewLine = true
                        let prevY = lyricCy - Ease.inOutCubic(leave) * layout.lineHeight * 0.92
                        drawLyricLine(&lctx, prev, index: cur - 1, p: p, t: t, env: env, cy: prevY,
                                      alpha: 1 - leave, fontSize: layout.fontSize)
                    }
                }
                // Up-next ticker: the following line drifts across the bottom of the screen.
                if cur + 1 < lines.count {
                    let next = lines[cur + 1]
                    let nextText = next.words.map(\.text).joined(separator: " ")
                    let tickerH = max(18, layout.fontSize * 0.62)
                    let tickerRect = CGRect(x: lyricRect.minX, y: lyricRect.maxY - tickerH,
                                            width: lyricRect.width, height: tickerH)
                    var tctx = lctx
                    tctx.clip(to: Path(roundedRect: tickerRect, cornerRadius: max(2, 3 * u)))
                    let tickerSize = max(8, layout.fontSize * 0.42)
                    let tickerFont = NSFont.systemFont(ofSize: tickerSize, weight: .semibold)
                    let tw = Double(measure(nextText, tickerFont).width)
                    let gap = Double(lyricRect.width) * 0.30
                    let span = max(tw + gap, 1)
                    let speed = 26.0 * max(u, 0.7)
                    let offset = (t * speed).truncatingRemainder(dividingBy: span)
                    let baseX = Double(lyricRect.maxX) - offset
                    let ty = Double(tickerRect.midY)
                    let tickerColor = env.colors.secondary.alpha(0.42).color
                    for k in 0..<2 {
                        let x = baseX + Double(k) * span
                        if x > Double(lyricRect.minX) - tw && x < Double(lyricRect.maxX) {
                            tctx.draw(Text(verbatim: nextText)
                                        .font(.system(size: tickerSize, weight: .semibold, design: .rounded))
                                        .foregroundStyle(tickerColor),
                                      at: CGPoint(x: x, y: ty), anchor: .leading)
                        }
                    }
                    var rule = Path()
                    rule.move(to: CGPoint(x: lyricRect.minX, y: tickerRect.minY))
                    rule.addLine(to: CGPoint(x: lyricRect.maxX, y: tickerRect.minY))
                    tctx.stroke(rule, with: .color(pal.white.alpha(0.08).color), lineWidth: max(0.5, 0.7 * u))
                    tctx.draw(Text("NEXT").font(.system(size: max(6, 8.5 * max(u, 0.7)), weight: .bold, design: .monospaced))
                                .tracking(1.2).foregroundColor(pal.cyan.alpha(0.55).color),
                              at: CGPoint(x: lyricRect.minX + 2 * u, y: tickerRect.minY - 7 * max(u, 0.7)), anchor: .leading)
                }
            }
        }
        if !drewLine {
            drawIdleScreen(&lctx, p: p, t: t, beat: beat, beatPhase: beatPhase, rect: lyricRect,
                           env: env, motion: motion)
        }

        // Fine LED texture over the whole inner glass, kept very light so the words stay crisp.
        if let led = p.ledPlate {
            screenCtx.draw(Image(decorative: led, scale: 1), in: inner)
        }
        screenCtx.stroke(innerPath, with: .color(pal.white.alpha(0.10).color), lineWidth: max(0.6, 0.9 * u))
    }

    @MainActor
    private static func drawLyricLine(_ ctx: inout GraphicsContext, _ line: ELine, index: Int, p: Prepared, t: Double,
                                      env: StyleEnvironment, cy: Double, alpha: Double, fontSize: Double) {
        let layout = p.layout
        let pal = p.palette
        let cx = p.width * 0.5
        let eAlpha = max(0, alpha)
        let feather = max(4, fontSize * 0.20)
        for (wi, w) in line.words.enumerated() {
            guard let shape = layout.shape(line, wi) else { continue }
            let origin = layout.origin(line, w, cx: cx, cy: cy)
            let path = shape.glyphs.offsetBy(dx: origin.x, dy: origin.y)
            let progress = w.progress(at: t)
            let age = t - w.start
            let current = t >= w.start - 0.02 && t < w.end + 0.12
            let litBase = current ? env.colors.highlight.mix(pal.white, 0.28) : env.colors.text
            let lit = litBase.alpha(eAlpha)
            let unlit = env.colors.secondary.alpha(0.48 * eAlpha)
            // The sung word's glow: a soft disc of screen light behind it instead of a blurred layer.
            let glowAmount: Double = age >= 0 && progress > 0 ? exp(-age / 0.34) : 0
            if glowAmount > 0.035 {
                let g = env.colors.highlight.mix(pal.white, 0.15)
                let a = (current ? 0.30 : 0.18) * glowAmount * eAlpha
                let c = CGPoint(x: origin.x + w.width / 2, y: origin.y)
                let rx = w.width * 0.5 + fontSize * 0.55, ry = fontSize * 0.75
                var glow = ctx
                glow.blendMode = .plusLighter
                glow.translateBy(x: c.x, y: c.y)
                glow.scaleBy(x: rx, y: ry)
                glow.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                          with: .radialGradient(Gradient(colors: [g.alpha(a).color, g.alpha(a * 0.4).color, g.alpha(0).color]),
                                                center: .zero, startRadius: 0, endRadius: 1))
            }
            if progress <= 0 {
                ctx.fill(path, with: .color(unlit.color))
            } else if progress >= 1 {
                ctx.fill(path, with: .color(lit.color))
            } else {
                // Karaoke wipe as a single gradient fill: lit up to the edge, a soft ramp, unlit after.
                let edge = origin.x - feather + (w.width + feather * 2) * progress
                ctx.fill(path, with: .linearGradient(Gradient(colors: [lit.color, unlit.color]),
                                                     startPoint: CGPoint(x: edge - feather, y: 0),
                                                     endPoint: CGPoint(x: edge + feather, y: 0)))
            }
        }
    }

    @MainActor
    private static func drawIdleScreen(_ ctx: inout GraphicsContext, p: Prepared, t: Double, beat: Double,
                                       beatPhase: Double, rect: CGRect, env: StyleEnvironment, motion: Double) {
        let pal = p.palette, u = p.unit
        let cx = rect.midX, cy = rect.midY
        ctx.draw(Text("DJ BOOTH").font(.system(size: max(14, 34 * max(u, 0.6)), weight: .black, design: .rounded))
                    .tracking(3 * max(u, 0.6)).foregroundColor(pal.white.alpha(0.86).color),
                 at: CGPoint(x: cx, y: cy - 16 * max(u, 0.6)), anchor: .center)
        ctx.draw(Text("LIVE FROM THE DECKS").font(.system(size: max(6, 10 * max(u, 0.6)), weight: .semibold, design: .monospaced))
                    .tracking(2.4 * max(u, 0.6)).foregroundColor(pal.cyan.alpha(0.62).color),
                 at: CGPoint(x: cx, y: cy + 14 * max(u, 0.6)), anchor: .center)
        // Small animated EQ bars under the title.
        let bars = 21
        let barW = max(2, 4 * max(u, 0.6)), gap = barW * 1.3
        let totalW = Double(bars) * gap
        let baseY = cy + 48 * max(u, 0.6)
        for i in 0..<bars {
            let f = Double(i) / Double(bars - 1)
            let envWave = 0.5 + 0.5 * sin(t * 3.1 + f * 9.0) * sin(t * 1.2 + f * 2.5)
            let level = envWave * (0.65 + 0.35 * beat) * (0.55 + 0.45 * motion)
            let bh = max(1.5, (4 + 20 * level) * max(u, 0.6))
            let x = cx - totalW / 2 + Double(i) * gap
            let col = i % 3 == 0 ? pal.cyan : (i % 3 == 1 ? pal.hot : pal.violet)
            ctx.fill(Path(roundedRect: CGRect(x: x, y: baseY - bh, width: barW, height: bh), cornerRadius: barW * 0.4),
                     with: .color(col.alpha(0.42 + 0.46 * level).color))
        }
    }
}
