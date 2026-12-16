import SwiftUI
import AppKit

/// Constellation: a living star atlas behind clean, readable lyrics.
///
/// The scene cycles through real constellations — the twelve zodiac figures plus Orion, Ursa
/// Major, Cassiopeia, Cygnus and Lyra — drawn as recognizable stick figures with true-feeling
/// star magnitudes, glowing halos, cross flares, twinkle and animated line work. Each figure
/// holds for a few seconds, then crossfades into the next one while its edges trace in.
///
/// Lyrics are ordinary typography laid out with `EffectBuilder` (no star letters): each word
/// wipes from pale star-blue to warm white as it is sung, with a soft aura behind the active
/// line. The night-sky plates (Milky Way dust, galaxy arms, nebula, parallax stars and shooting
/// stars) are unchanged. Everything is a pure function of song time; geometry is built once.
struct ConstellationStyle: LyricStyle {
    struct SkyStar: Sendable {
        let x: Double
        let y: Double
        let r: Double
        let depth: Double
        let phase: Double
        let tint: Double
        let glint: Bool
    }

    struct Meteor: Sendable {
        let time: Double
        let start: CGPoint
        let drift: CGPoint
        let weight: Double
    }

    struct ConstellationStar: Sendable {
        let x: Double          // normalized, right positive
        let y: Double          // normalized, down positive
        let mag: Double        // 0 = brightest, 1 = faintest
    }

    struct ConstellationEdge: Sendable {
        let a: Int
        let b: Int
    }

    struct Constellation: Sendable {
        let name: String
        let subtitle: String
        let hue: Double        // accent hue for the line work and halo
        let stars: [ConstellationStar]
        let edges: [ConstellationEdge]

        init(name: String, subtitle: String, hue: Double, stars: [ConstellationStar], edges: [(Int, Int)]) {
            self.name = name
            self.subtitle = subtitle
            self.hue = hue
            self.stars = stars
            self.edges = edges.map { ConstellationEdge(a: $0.0, b: $0.1) }
        }
    }

    struct Prepared: Sendable {
        let layout: EffectLayout
        let stars: [SkyStar]
        let dustPlate: CGImage?
        let galaxyPlate: CGImage?
        let nebula: CGImage?
        let meteors: [Meteor]
        let unit: Double
        let schedule: PhoneKit.Schedule
        let firstEvent: Double?
        let lastEvent: Double
    }

    static let appearLead = 0.55
    static let exitTail = 0.7
    static let cyclePeriod = 7.2

    // MARK: - Real constellation catalog

    /// 17 recognizable star figures: all 12 zodiac constellations plus five famous northern and
    /// equatorial figures. Coordinates are a normalized sky chart (x right, y down, roughly
    /// -1...1) so the shapes stay intact at any canvas size.
    static let catalog: [Constellation] = {
        func s(_ x: Double, _ y: Double, _ mag: Double) -> ConstellationStar {
            ConstellationStar(x: x, y: y, mag: mag)
        }
        return [
            Constellation(name: "ARIES", subtitle: "THE RAM", hue: 0.58, stars: [
                s(0.10, -0.04, 0.18), s(-0.26, -0.28, 0.48), s(-0.54, -0.44, 0.68),
                s(0.48, -0.36, 0.76), s(0.88, 0.04, 0.80), s(0.62, 0.42, 0.88),
                s(0.26, 0.24, 0.86),
            ], edges: [(0, 1), (1, 2), (1, 3), (3, 4), (4, 5), (5, 0), (0, 6)]),

            Constellation(name: "TAURUS", subtitle: "THE BULL", hue: 0.70, stars: [
                s(0.00, 0.08, 0.12), s(0.40, -0.16, 0.58), s(0.62, -0.30, 0.54),
                s(0.50, -0.50, 0.60), s(-0.34, -0.22, 0.52), s(-0.62, -0.36, 0.56),
                s(0.72, -0.92, 0.42), s(-0.94, -0.82, 0.68), s(0.24, 0.42, 0.86),
                s(-0.20, 0.54, 0.90), s(0.48, 0.34, 0.88), s(0.08, -0.52, 0.82),
            ], edges: [(0, 1), (1, 2), (2, 3), (0, 4), (4, 5), (3, 6), (5, 7), (0, 8), (0, 9), (1, 10), (4, 11)]),

            Constellation(name: "GEMINI", subtitle: "THE TWINS", hue: 0.54, stars: [
                s(0.34, -0.86, 0.34), s(0.04, -0.42, 0.24), s(-0.16, 0.84, 0.44),
                s(-0.04, 0.22, 0.58), s(0.38, 0.06, 0.64), s(-0.44, 0.26, 0.68),
                s(-0.54, 0.56, 0.78), s(0.60, 0.54, 0.78), s(0.12, 0.56, 0.82),
                s(-0.64, -0.06, 0.82),
            ], edges: [(0, 1), (1, 3), (3, 2), (0, 4), (4, 3), (1, 5), (5, 6), (4, 7), (3, 8), (1, 9)]),

            Constellation(name: "CANCER", subtitle: "THE CRAB", hue: 0.50, stars: [
                s(-0.76, 0.36, 0.72), s(0.14, 0.26, 0.52), s(0.06, -0.14, 0.58),
                s(0.72, -0.52, 0.78), s(-0.52, -0.56, 0.78), s(0.86, 0.16, 0.88),
                s(-0.18, -0.82, 0.86), s(0.44, 0.72, 0.84),
            ], edges: [(0, 1), (1, 2), (2, 4), (1, 5), (1, 3), (2, 6), (1, 7)]),

            Constellation(name: "LEO", subtitle: "THE LION", hue: 0.72, stars: [
                s(-0.86, 0.48, 0.14), s(-0.50, 0.22, 0.62), s(-0.28, -0.04, 0.28),
                s(-0.04, -0.22, 0.62), s(-0.18, -0.48, 0.68), s(-0.42, -0.68, 0.54),
                s(0.22, -0.28, 0.44), s(0.48, -0.12, 0.54), s(0.92, -0.20, 0.24),
                s(0.66, 0.28, 0.82), s(0.20, 0.50, 0.86),
            ], edges: [(0, 1), (1, 2), (2, 3), (3, 4), (4, 5), (2, 6), (6, 7), (7, 8), (3, 6), (6, 9), (6, 10)]),

            Constellation(name: "VIRGO", subtitle: "THE MAIDEN", hue: 0.47, stars: [
                s(0.34, 0.74, 0.14), s(-0.04, 0.26, 0.34), s(-0.10, 0.02, 0.66),
                s(-0.66, -0.40, 0.48), s(-0.36, -0.24, 0.62), s(0.44, 0.02, 0.68),
                s(0.84, -0.42, 0.54), s(0.98, -0.68, 0.56), s(-0.22, 0.32, 0.74),
                s(0.50, 0.46, 0.74), s(0.06, 0.52, 0.82),
            ], edges: [(0, 1), (1, 2), (2, 4), (4, 3), (2, 8), (1, 9), (2, 5), (5, 6), (6, 7), (1, 10)]),

            Constellation(name: "LIBRA", subtitle: "THE SCALES", hue: 0.52, stars: [
                s(-0.44, -0.72, 0.48), s(-0.72, -0.24, 0.52), s(0.64, 0.56, 0.62),
                s(0.14, 0.12, 0.68), s(0.30, -0.16, 0.76), s(0.44, 0.82, 0.78),
                s(-0.18, 0.64, 0.84), s(0.86, 0.06, 0.84),
            ], edges: [(0, 1), (0, 4), (1, 3), (4, 3), (3, 2), (3, 5), (2, 5), (1, 6), (2, 7)]),

            Constellation(name: "SCORPIUS", subtitle: "THE SCORPION", hue: 0.86, stars: [
                s(-0.04, 0.04, 0.12), s(-0.26, -0.56, 0.42), s(0.06, -0.46, 0.48),
                s(0.26, -0.22, 0.68), s(-0.44, -0.70, 0.62), s(0.06, -0.14, 0.74),
                s(0.24, 0.30, 0.58), s(0.16, 0.56, 0.52), s(0.06, 0.78, 0.58),
                s(0.36, 0.88, 0.52), s(0.64, 0.82, 0.62), s(0.84, 0.60, 0.42),
                s(0.86, 0.34, 0.62), s(0.74, 0.04, 0.52), s(0.60, -0.12, 0.28),
                s(0.52, -0.24, 0.58),
            ], edges: [(4, 1), (1, 2), (2, 3), (3, 0), (2, 5), (0, 6), (6, 7), (7, 8), (8, 9),
                       (9, 10), (10, 11), (11, 12), (12, 13), (13, 14), (14, 15), (0, 5), (0, 3)]),

            Constellation(name: "SAGITTARIUS", subtitle: "THE ARCHER", hue: 0.62, stars: [
                s(-0.16, -0.46, 0.42), s(-0.46, -0.10, 0.52), s(-0.56, 0.34, 0.28),
                s(-0.10, 0.20, 0.42), s(0.26, -0.18, 0.32), s(0.42, -0.02, 0.58),
                s(0.18, -0.38, 0.56), s(0.56, 0.30, 0.58), s(0.12, 0.52, 0.62),
                s(0.56, -0.48, 0.52), s(0.74, -0.20, 0.68), s(0.68, -0.62, 0.62),
                s(0.90, -0.42, 0.80),
            ], edges: [(1, 2), (2, 3), (3, 1), (3, 8), (1, 0), (0, 6), (6, 4), (4, 5), (5, 7),
                       (4, 7), (7, 8), (0, 1), (4, 9), (9, 11), (11, 10), (10, 12), (5, 10)]),

            Constellation(name: "CAPRICORNUS", subtitle: "THE SEA GOAT", hue: 0.56, stars: [
                s(-0.72, -0.40, 0.52), s(-0.54, -0.50, 0.64), s(0.22, -0.32, 0.48),
                s(0.42, -0.18, 0.32), s(-0.24, -0.04, 0.72), s(-0.46, 0.10, 0.62),
                s(-0.04, 0.20, 0.52), s(0.16, 0.42, 0.68), s(0.46, 0.56, 0.72),
                s(-0.36, 0.52, 0.68), s(0.30, 0.06, 0.84),
            ], edges: [(0, 1), (1, 4), (4, 5), (5, 6), (6, 8), (8, 2), (2, 3), (6, 7), (5, 9),
                       (9, 7), (4, 10), (10, 6)]),

            Constellation(name: "AQUARIUS", subtitle: "THE WATER BEARER", hue: 0.51, stars: [
                s(-0.76, -0.20, 0.38), s(-0.36, -0.30, 0.42), s(-0.60, 0.38, 0.72),
                s(-0.10, 0.68, 0.62), s(-0.28, -0.56, 0.68), s(-0.20, 0.02, 0.52),
                s(0.12, -0.32, 0.68), s(0.30, -0.48, 0.72), s(0.55, -0.38, 0.68),
                s(0.84, 0.04, 0.78), s(0.56, 0.26, 0.72), s(0.32, 0.52, 0.68),
                s(0.86, 0.46, 0.86),
            ], edges: [(0, 1), (1, 4), (1, 6), (6, 7), (7, 8), (8, 9), (1, 5), (5, 0), (5, 2),
                       (2, 3), (5, 10), (9, 10), (10, 11), (3, 11), (9, 12)]),

            Constellation(name: "PISCES", subtitle: "THE FISH", hue: 0.49, stars: [
                s(0.05, 0.45, 0.42), s(-0.66, -0.42, 0.44), s(-0.78, -0.15, 0.62),
                s(-0.10, -0.68, 0.68), s(-0.45, -0.72, 0.62), s(0.28, 0.15, 0.68),
                s(0.60, 0.25, 0.72), s(0.78, 0.55, 0.68), s(0.55, 0.82, 0.78),
                s(0.15, 0.92, 0.68),
            ], edges: [(0, 1), (1, 2), (1, 3), (3, 4), (0, 5), (5, 6), (6, 7), (7, 8), (8, 9)]),

            Constellation(name: "ORION", subtitle: "THE HUNTER", hue: 0.56, stars: [
                s(-0.42, -0.62, 0.14), s(0.42, -0.58, 0.34), s(-0.18, 0.00, 0.44),
                s(0.00, 0.02, 0.34), s(0.18, 0.04, 0.44), s(-0.36, 0.68, 0.40),
                s(0.42, 0.72, 0.10), s(0.02, -0.30, 0.58), s(-0.30, 0.30, 0.52),
                s(0.02, -0.78, 0.66), s(0.64, -0.20, 0.78), s(-0.76, -0.06, 0.80),
            ], edges: [(0, 7), (7, 1), (0, 2), (1, 4), (2, 3), (3, 4), (2, 5), (4, 6), (5, 6),
                       (3, 8), (2, 8), (1, 7), (7, 9), (0, 11), (1, 10)]),

            Constellation(name: "URSA MAJOR", subtitle: "THE GREAT BEAR", hue: 0.57, stars: [
                s(-0.84, -0.42, 0.28), s(-0.72, 0.10, 0.38), s(-0.36, 0.20, 0.44),
                s(-0.22, -0.18, 0.54), s(0.12, -0.25, 0.28), s(0.42, -0.20, 0.34),
                s(0.80, -0.05, 0.34), s(-0.96, 0.28, 0.74), s(0.10, -0.62, 0.78),
                s(0.08, -0.12, 0.84), s(0.66, 0.42, 0.86), s(-0.50, 0.60, 0.84),
                s(0.36, -0.68, 0.72),
            ], edges: [(0, 1), (1, 2), (2, 3), (3, 0), (3, 4), (4, 5), (5, 6), (1, 7), (4, 8),
                       (5, 12), (6, 10), (1, 11), (2, 11), (4, 9)]),

            Constellation(name: "CASSIOPEIA", subtitle: "THE QUEEN", hue: 0.78, stars: [
                s(-0.78, -0.38, 0.48), s(-0.36, 0.10, 0.24), s(0.02, -0.38, 0.30),
                s(0.42, 0.18, 0.48), s(0.82, -0.30, 0.54), s(-0.10, 0.56, 0.82),
                s(0.52, 0.68, 0.82), s(0.24, -0.08, 0.86),
            ], edges: [(0, 1), (1, 2), (2, 3), (3, 4), (1, 5), (3, 6), (2, 7)]),

            Constellation(name: "CYGNUS", subtitle: "THE SWAN", hue: 0.56, stars: [
                s(-0.20, -0.86, 0.14), s(0.02, 0.02, 0.38), s(0.68, -0.10, 0.44),
                s(-0.62, -0.08, 0.54), s(0.12, 0.88, 0.38), s(-0.08, 0.52, 0.76),
                s(0.56, 0.24, 0.72), s(0.50, 0.50, 0.82), s(-0.34, 0.74, 0.80),
            ], edges: [(0, 1), (1, 4), (3, 1), (1, 2), (2, 6), (6, 7), (7, 4), (1, 5), (5, 8), (8, 4)]),

            Constellation(name: "LYRA", subtitle: "THE LYRE", hue: 0.62, stars: [
                s(0.00, -0.78, 0.10), s(-0.28, -0.28, 0.62), s(-0.22, 0.02, 0.58),
                s(-0.05, 0.35, 0.62), s(-0.35, 0.65, 0.52), s(0.25, 0.55, 0.46),
                s(0.18, 0.18, 0.62), s(0.22, -0.20, 0.58), s(0.44, -0.44, 0.82),
                s(0.38, 0.74, 0.86),
            ], edges: [(0, 1), (1, 2), (2, 3), (2, 4), (4, 3), (3, 5), (5, 6), (6, 2), (1, 7),
                       (7, 6), (7, 8), (5, 9)]),
        ]
    }()

    // MARK: - Preparation

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let unit = max(min(W / 1512, H / 560, Double(env.maxContentScale)), 0.18)
        let immersive = env.surface == .fullScreen
        var sky = SeededRandom(env.seed, 21)

        // Depth-layered background stars. The close layer drifts faster when the camera breathes.
        let starCount = (immersive ? 210 : 118) + (env.lowPower ? -26 : 0)
        var stars: [SkyStar] = []
        stars.reserveCapacity(max(0, starCount))
        for _ in 0..<max(0, starCount) {
            let depth = sky.unit()
            let brightness = pow(sky.unit(), 1.7)
            stars.append(SkyStar(
                x: sky.range(0, W),
                y: sky.range(0, H),
                r: (0.42 + 1.72 * brightness) * max(unit, 0.48) * (0.72 + depth * 0.55),
                depth: depth,
                phase: sky.range(0, .pi * 2),
                tint: sky.unit(),
                glint: brightness > 0.70
            ))
        }

        // A diagonal Milky Way band: a soft dust lane and two sparkling arms, pre-rendered once.
        let dust = Self.makeDustPlate(size: env.canvas, seed: env.seed, accent: env.colors.highlight, immersive: immersive)
        let galaxy = Self.makeGalaxyPlate(size: env.canvas, seed: env.seed, accent: env.colors.highlight, immersive: immersive)
        let nebula = NebulaTexture.make(size: env.canvas, seed: env.seed, accent: env.colors.highlight)

        // Shooting stars: more frequent in full screen, never in Reduce Motion.
        var meteors: [Meteor] = []
        if !env.reduceMotion {
            var next = sky.range(2.2, 4.6)
            let horizon = min(max(tl.duration, 1), 3600)
            while next < horizon {
                meteors.append(Meteor(
                    time: next,
                    start: CGPoint(x: W * sky.range(0.16, 0.91), y: H * sky.range(0.04, 0.58)),
                    drift: CGPoint(x: -W * sky.range(0.10, 0.22), y: H * sky.range(0.09, 0.20)),
                    weight: sky.range(0.72, 1.35)
                ))
                next += sky.range(immersive ? 5.4 : 8.2, immersive ? 9.8 : 13.0)
            }
        }

        // Clean lyric typography, wrapped and measured once. No star-letter geometry any more.
        let baseSize: Double = (immersive ? 48 : 40) * Double(env.maxContentScale > 1.2 ? 0.92 : 1.0)
        let layout = EffectBuilder.build(
            .aurora, tl, env: env,
            options: .init(baseSize: baseSize, wrap: 0.76, lineSpacing: 1.18),
            spans: { _ in [] }
        )

        var spans: [(Double, Double, Float)] = []
        if let first = layout.lines.first, let last = layout.lines.last {
            let start = first.start - Self.appearLead - 0.2
            let end = max(last.end + Self.exitTail + 0.5, last.words.last?.end ?? last.end)
            // The constellations cycle continuously, so keep a low ambient frame rate while the
            // song is live, then speed up around sung words and line hand-offs for the wipe.
            spans.append((start, end, env.reduceMotion ? 20 : (env.lowPower ? 24 : 30)))
            for line in layout.lines {
                spans.append((line.start - Self.appearLead, line.start + 0.35, 60))
                spans.append((line.end - 0.12, line.end + Self.exitTail, 60))
                for w in line.words {
                    spans.append((w.start - 0.22, w.start + 0.78, 120))
                    spans.append((w.start - 0.05, w.end + 0.28, 60))
                }
            }
        }
        for m in meteors { spans.append((m.time, m.time + 1.2, 60)) }
        if spans.isEmpty {
            spans.append((0, max(tl.duration, 0.1), env.reduceMotion ? 20 : 24))
        }

        return Prepared(
            layout: layout,
            stars: stars,
            dustPlate: dust,
            galaxyPlate: galaxy,
            nebula: nebula,
            meteors: meteors,
            unit: unit,
            schedule: PhoneKit.Schedule(spans),
            firstEvent: layout.lines.first.map { $0.start - Self.appearLead },
            lastEvent: layout.lines.last.map { max($0.end, $0.words.last?.end ?? $0.end) } ?? 0
        )
    }

    // MARK: - View & demand

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        ZStack {
            if let nebula = p.nebula {
                Image(decorative: nebula, scale: 1).resizable().interpolation(.high).opacity(0.92)
            }
            Canvas { ctx, _ in
                drawSky(p, t: t, env: env, ctx: &ctx)
                drawCatalog(p, t: t, env: env, ctx: &ctx)
                drawLyrics(p, t: t, env: env, ctx: &ctx)
            }
        }
        .clipped()
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        p.schedule.demand(at: t)
    }

    // MARK: - Sky

    private func drawSky(_ p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let u = p.unit
        let ice = RGBA(0.62, 0.85, 1.0)
        let rose = RGBA(1.0, 0.60, 0.82).mix(env.colors.highlight, 0.25)
        let white = RGBA(0.94, 0.98, 1.0)
        let reduce = env.reduceMotion
        let shift = reduce ? 0 : min(t, 3600)

        // Deep-space vignette and a faint blue-hot core behind the star atlas.
        let core = CGPoint(x: W * 0.5, y: H * 0.46)
        let coreR = min(W, H) * 0.46
        ctx.fill(Path(ellipseIn: CGRect(x: core.x - coreR, y: core.y - coreR, width: coreR * 2, height: coreR * 2)),
                 with: .radialGradient(Gradient(colors: [rose.alpha(0.075).color, ice.alpha(0.03).color, .clear]),
                                       center: core, startRadius: 0, endRadius: coreR))

        if let galaxy = p.galaxyPlate {
            let gx = reduce ? 0 : 3.2 * sin(shift * 0.06 + 2.1) * u
            let gy = reduce ? 0 : 2.2 * cos(shift * 0.05 + 1.4) * u
            ctx.draw(Image(decorative: galaxy, scale: 1), in: CGRect(x: gx, y: gy, width: W, height: H))
        }
        if let dust = p.dustPlate {
            let dx = reduce ? 0 : 2.1 * sin(shift * 0.075) * u
            let dy = reduce ? 0 : 1.4 * cos(shift * 0.063) * u
            ctx.draw(Image(decorative: dust, scale: 1), in: CGRect(x: dx, y: dy, width: W, height: H))
        }

        // Subtle astrolabe rings: an old star-chart instrument behind the catalogue.
        if !env.lowPower {
            ctx.drawLayer { layer in
                layer.translateBy(x: core.x, y: core.y)
                layer.rotate(by: .radians(reduce ? -0.18 : -0.18 + 0.018 * sin(shift * 0.07)))
                let r1 = min(W, H) * 0.33
                let r2 = min(W, H) * 0.44
                layer.stroke(Path(ellipseIn: CGRect(x: -r1, y: -r1 * 0.78, width: r1 * 2, height: r1 * 1.56)),
                             with: .color(ice.alpha(0.105).color),
                             style: StrokeStyle(lineWidth: max(0.6, u * 0.65), dash: [u * 1.2, u * 7.5]))
                layer.stroke(Path(ellipseIn: CGRect(x: -r2, y: -r2 * 0.94, width: r2 * 2, height: r2 * 1.88)),
                             with: .color(rose.alpha(0.075).color),
                             style: StrokeStyle(lineWidth: max(0.5, u * 0.55), dash: [u * 0.7, u * 11.0]))
                for k in 0..<12 {
                    let a = Double(k) * .pi / 6
                    let inner = r1 * 0.99, outer = r1 * (k % 3 == 0 ? 1.055 : 1.025)
                    var tick = Path()
                    tick.move(to: CGPoint(x: cos(a) * inner, y: sin(a) * inner * 0.78))
                    tick.addLine(to: CGPoint(x: cos(a) * outer, y: sin(a) * outer * 0.78))
                    layer.stroke(tick, with: .color(ice.alpha(k % 3 == 0 ? 0.24 : 0.12).color),
                                 lineWidth: max(0.6, u * 0.7))
                }
            }
        }

        // Parallax star fields: close layers drift faster and twinkle independently.
        ctx.drawLayer { layer in
            layer.blendMode = .plusLighter
            for star in p.stars {
                let driftX = reduce ? 0 : sin(shift * 0.045 + star.depth * 2.2) * (2.5 + 6.5 * star.depth) * u
                let driftY = reduce ? 0 : cos(shift * 0.038 + star.depth * 1.7) * (1.5 + 4.0 * star.depth) * u
                let x = (star.x + driftX).truncatingRemainder(dividingBy: max(W, 1))
                let y = (star.y + driftY).truncatingRemainder(dividingBy: max(H, 1))
                let px = x < 0 ? x + W : x
                let py = y < 0 ? y + H : y
                let tw = reduce ? 0.68 : 0.55 + 0.45 * pow(max(0, sin(shift * (0.72 + 1.1 * star.tint) + star.phase)), 2.3)
                let tint = ice.mix(rose, star.tint)
                let alpha = (0.34 + 0.56 * (1 - star.depth)) * tw
                let r = star.r * (0.8 + 0.35 * tw)
                layer.fill(Path(ellipseIn: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)),
                           with: .color(white.mix(tint, 0.34).alpha(alpha).color))
                if star.glint || (star.depth < 0.24 && r > 0.75) {
                    let glow = r * (4.2 + 2.6 * tw)
                    layer.fill(Path(ellipseIn: CGRect(x: px - glow, y: py - glow, width: glow * 2, height: glow * 2)),
                               with: .radialGradient(Gradient(colors: [tint.alpha(0.34 * tw).color, .clear]),
                                                     center: CGPoint(x: px, y: py), startRadius: 0, endRadius: glow))
                }
                if star.glint, tw > 0.62 {
                    let arm = r * (4.0 + 2.2 * tw)
                    var cross = Path()
                    cross.move(to: CGPoint(x: px - arm, y: py)); cross.addLine(to: CGPoint(x: px + arm, y: py))
                    cross.move(to: CGPoint(x: px, y: py - arm)); cross.addLine(to: CGPoint(x: px, y: py + arm))
                    layer.stroke(cross, with: .color(tint.alpha(0.30 * tw).color),
                                 style: StrokeStyle(lineWidth: max(0.45, r * 0.35), lineCap: .round))
                }
            }
        }

        // Shooting stars, each with a bright head and a soft split tail.
        for meteor in p.meteors where meteor.time <= t && t < meteor.time + 1.2 {
            let age = clamp01((t - meteor.time) / 1.2)
            let head = CGPoint(x: meteor.start.x + meteor.drift.x * age,
                               y: meteor.start.y + meteor.drift.y * age)
            let tail = CGPoint(x: meteor.start.x + meteor.drift.x * max(0, age - 0.34),
                               y: meteor.start.y + meteor.drift.y * max(0, age - 0.34))
            let fade = sin(.pi * age)
            var path = Path()
            path.move(to: tail)
            path.addLine(to: head)
            ctx.stroke(path,
                       with: .linearGradient(Gradient(colors: [.clear, ice.alpha(0.72 * fade).color, white.alpha(0.95 * fade).color]),
                                             startPoint: tail, endPoint: head),
                       style: StrokeStyle(lineWidth: max(1.2, 2.0 * u * meteor.weight), lineCap: .round))
            let glowR = max(3, 10 * u * meteor.weight)
            ctx.fill(Path(ellipseIn: CGRect(x: head.x - glowR, y: head.y - glowR, width: glowR * 2, height: glowR * 2)),
                     with: .radialGradient(Gradient(colors: [white.alpha(0.86 * fade).color, ice.alpha(0.2 * fade).color, .clear]),
                                           center: head, startRadius: 0, endRadius: glowR))
        }
    }

    // MARK: - Cycling real constellations

    private func drawCatalog(_ p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let top = Double(env.topInset)
        let availH = max(H - top, 1)
        let u = p.unit
        let count = Self.catalog.count
        guard count > 0 else { return }

        let period = Self.cyclePeriod
        let raw = max(t, 0) / period
        let index = ((Int(floor(raw)) % count) + count) % count
        let local = (raw - floor(raw)) * period
        let previousIndex = ((index - 1) % count + count) % count
        let cross = smoothstep(0.0, 1.15, local)
        let energy = env.reduceMotion ? 0.0 : min(1.4, EffectTiming.energy(p.layout, at: t, decay: 0.45))

        // The atlas sits in the upper-middle of the band; the lyric block sits below it.
        let center = CGPoint(x: W * 0.5, y: top + availH * (env.surface == .fullScreen ? 0.42 : 0.43))
        let radius = min(W * (env.surface == .fullScreen ? 0.41 : 0.40), availH * (env.surface == .fullScreen ? 0.55 : 0.53))
        let baseRot = -0.22 + 0.04 * sin(t * 0.05)

        // Departing figure fades while the incoming one traces in on top.
        if cross < 0.999 {
            drawConstellation(Self.catalog[previousIndex], index: previousIndex, center: center, radius: radius,
                              rotation: baseRot - 0.04 - cross * 0.035, alpha: (1 - cross) * 0.85,
                              edgeProgress: 1, t: t, energy: energy, unit: u, env: env, ctx: &ctx)
        }
        let edgeDraw = smoothstep(0.10, 2.4, local)
        drawConstellation(Self.catalog[index], index: index, center: center, radius: radius,
                          rotation: baseRot + (1 - cross) * 0.05, alpha: cross,
                          edgeProgress: edgeDraw, t: t, energy: energy, unit: u, env: env, ctx: &ctx)

        // Atlas label: name, meaning, and position in the cycle.
        let labelAlpha = 0.82 * cross
        if labelAlpha > 0.01 {
            let labelY = top + max(20 * u, 14) + 10 * u
            let accent = env.colors.highlight.mix(RGBA(0.62, 0.85, 1.0), 0.48)
            let nameFont = LabelKit.font(size: max(10.5, 13.2 * u), weight: .semibold, design: .monospaced)
            let subFont = LabelKit.font(size: max(8, 9.2 * u), weight: .medium, design: .monospaced)
            LabelKit.draw(&ctx, "\(Self.catalog[index].name)  ·  \(Self.catalog[index].subtitle)",
                          font: nameFont, tracking: 2.2 * u,
                          color: RGBA(0.88, 0.94, 1.0, labelAlpha),
                          at: CGPoint(x: W * 0.5, y: labelY), anchor: .center)
            LabelKit.draw(&ctx, String(format: "%02d / %02d", index + 1, count),
                          font: subFont, tracking: 1.6 * u,
                          color: accent.alpha(labelAlpha * 0.80),
                          at: CGPoint(x: W * 0.5, y: labelY + 17 * u), anchor: .center)
            // Small cycle pips: the current constellation is a bright star, the rest are dots.
            let pipGap = max(7, 9.0 * u)
            let totalW = Double(count - 1) * pipGap
            let pipY = labelY + 31 * u
            for i in 0..<count {
                let px = W * 0.5 - totalW * 0.5 + Double(i) * pipGap
                let on = i == index
                let r = on ? max(1.4, 1.8 * u) : max(0.7, 0.95 * u)
                let rect = CGRect(x: px - r, y: pipY - r, width: r * 2, height: r * 2)
                ctx.fill(Path(ellipseIn: rect),
                         with: .color((on ? accent : RGBA(0.65, 0.76, 0.92)).alpha(labelAlpha * (on ? 0.95 : 0.34)).color))
            }
        }
    }

    private func drawConstellation(_ c: Constellation, index: Int, center: CGPoint, radius: Double,
                                   rotation: Double, alpha: Double, edgeProgress: Double, t: Double,
                                   energy: Double, unit u: Double, env: StyleEnvironment,
                                   ctx: inout GraphicsContext) {
        guard alpha > 0.004, c.stars.count > 1 else { return }
        let reduce = env.reduceMotion
        let cr = cos(rotation), sr = sin(rotation)
        let ySquash = 0.60
        let accentBase = RGBA.hsv(c.hue, 0.52, 1.0).mix(env.colors.highlight, 0.28)
        let ice = RGBA(0.62, 0.86, 1.0)
        let rose = RGBA(1.0, 0.64, 0.84)
        let white = RGBA(0.96, 0.98, 1.0)
        // Faint extra field stars around the stick figure give the chart depth and complexity.
        let fieldCount = env.lowPower ? 18 : 36
        var fieldFaint = Path()
        var fieldMid = Path()
        for i in 0..<fieldCount {
            let (a, b, d) = hash3(i, index + 1, 617, 0xC0FFEE)
            let ang = a * 2 * .pi
            let dist = (0.28 + 0.95 * sqrt(b)) * radius
            let fx = center.x + cos(ang) * dist
            let fy = center.y + sin(ang) * dist * ySquash * 0.88
            let r = (0.42 + 1.15 * d * d) * max(u, 0.55)
            let rect = CGRect(x: fx - r, y: fy - r, width: r * 2, height: r * 2)
            if d > 0.66 { fieldMid.addEllipse(in: rect) } else { fieldFaint.addEllipse(in: rect) }
        }
        ctx.fill(fieldFaint, with: .color(ice.alpha(0.18 * alpha).color))
        ctx.fill(fieldMid, with: .color(accentBase.mix(white, 0.35).alpha(0.32 * alpha).color))

        // Normalized chart coordinate -> canvas point.
        func point(_ i: Int) -> CGPoint {
            let s = c.stars[i]
            let x = s.x * radius
            let y = s.y * radius * ySquash
            return CGPoint(x: center.x + x * cr - y * sr, y: center.y + x * sr + y * cr)
        }
        let points = c.stars.indices.map(point)

        // Star links: progressive line drawing with a soft additive glow.
        let edgeCount = max(c.edges.count, 1)
        var activeEdges: [(CGPoint, CGPoint, CGFloat)] = []
        activeEdges.reserveCapacity(c.edges.count)
        for (ei, e) in c.edges.enumerated() {
            guard e.a < points.count, e.b < points.count else { continue }
            let delay = 0.12 + Double(ei) / Double(edgeCount) * 1.35
            let q = clamp01((edgeProgress * 2.4 - delay) / 0.72)
            guard q > 0.01 else { continue }
            let eased = Ease.outCubic(q)
            let a = points[e.a], b = points[e.b]
            let tip = CGPoint(x: a.x + (b.x - a.x) * eased, y: a.y + (b.y - a.y) * eased)
            activeEdges.append((a, tip, eased))
        }
        if !activeEdges.isEmpty {
            ctx.drawLayer { glow in
                glow.blendMode = .plusLighter
                glow.addFilter(.blur(radius: max(2.2, 4.2 * u)))
                for (a, b, q) in activeEdges {
                    var path = Path(); path.move(to: a); path.addLine(to: b)
                    glow.stroke(path, with: .color(accentBase.alpha(min(1, 0.30 * alpha * (0.78 + 0.22 * q) * (1 + 0.28 * energy))).color),
                                style: StrokeStyle(lineWidth: max(1.7, 2.9 * u), lineCap: .round))
                }
            }
            for (a, b, q) in activeEdges {
                var path = Path(); path.move(to: a); path.addLine(to: b)
                ctx.stroke(path, with: .linearGradient(
                    Gradient(colors: [ice.alpha(0.70 * alpha).color,
                                      accentBase.mix(white, 0.22).alpha(min(1, (0.94 + 0.10 * energy) * alpha * q)).color]),
                    startPoint: a, endPoint: b),
                           style: StrokeStyle(lineWidth: max(0.78, 1.45 * u), lineCap: .round))
                if q < 0.999, !reduce {
                    let r = max(1.4, 2.8 * u) * sin(q * .pi)
                    ctx.fill(Path(ellipseIn: CGRect(x: b.x - r, y: b.y - r, width: r * 2, height: r * 2)),
                             with: .color(white.alpha(0.90 * alpha).color))
                }
            }
        }

        // Stars: real magnitude drives size, halo and cross flare. Brighter stars sparkle with
        // the current lyric energy so the atlas stays alive while words are sung.
        for (si, star) in c.stars.enumerated() {
            let pt = points[si]
            let bright = pow(1 - min(max(star.mag, 0), 1), 1.55)
            let seed = Double(si) * 1.618 + Double(index) * 2.37
            let tw = reduce ? 0.86 : 0.78 + 0.22 * sin(t * (1.2 + 0.9 * bright) + seed * 5.1)
            let lit = smoothstep(0.12 + Double(si) / Double(max(c.stars.count, 1)) * 0.75, 1.2, edgeProgress * 2.4)
            let appear = 0.28 + 0.72 * lit
            let r = (0.95 + 4.3 * bright) * max(u, 0.72) * (0.78 + 0.34 * tw) * (0.80 + 0.22 * appear)
            let tint = ice.mix(rose, bright > 0.55 ? 0.24 : 0.10).mix(accentBase, 0.32)
            let a = alpha * appear * (0.72 + 0.28 * bright) * (1 + 0.16 * energy)
            let haloR = r * (4.4 + 3.6 * bright + 1.8 * energy)
            ctx.fill(Path(ellipseIn: CGRect(x: pt.x - haloR, y: pt.y - haloR, width: haloR * 2, height: haloR * 2)),
                     with: .radialGradient(Gradient(colors: [tint.alpha(0.34 * a).color,
                                                             accentBase.alpha(0.12 * a).color, .clear]),
                                           center: pt, startRadius: 0, endRadius: haloR))
            let core = Path(ellipseIn: CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2))
            ctx.fill(core, with: .color(white.mix(tint, 0.20 + 0.15 * (1 - bright)).alpha(min(1, a * 1.15)).color))
            if bright > 0.42 {
                // Four-point diffraction flare, longest on the brightest stars (Vega, Rigel, Sirius-like).
                let arm = r * (3.0 + 4.6 * bright + 1.5 * energy * (0.4 + 0.6 * tw))
                var cross = Path()
                cross.move(to: CGPoint(x: pt.x - arm, y: pt.y)); cross.addLine(to: CGPoint(x: pt.x + arm, y: pt.y))
                cross.move(to: CGPoint(x: pt.x, y: pt.y - arm)); cross.addLine(to: CGPoint(x: pt.x, y: pt.y + arm))
                ctx.stroke(cross, with: .linearGradient(
                    Gradient(colors: [.clear, white.mix(tint, 0.25).alpha(0.58 * a).color, .clear]),
                    startPoint: CGPoint(x: pt.x - arm, y: pt.y), endPoint: CGPoint(x: pt.x + arm, y: pt.y)),
                           style: StrokeStyle(lineWidth: max(0.55, 0.95 * u), lineCap: .round))
                var vertical = Path()
                vertical.move(to: CGPoint(x: pt.x, y: pt.y - arm * 0.82)); vertical.addLine(to: CGPoint(x: pt.x, y: pt.y + arm * 0.82))
                ctx.stroke(vertical, with: .linearGradient(
                    Gradient(colors: [.clear, white.mix(tint, 0.30).alpha(0.48 * a).color, .clear]),
                    startPoint: CGPoint(x: pt.x, y: pt.y - arm * 0.82), endPoint: CGPoint(x: pt.x, y: pt.y + arm * 0.82)),
                           style: StrokeStyle(lineWidth: max(0.5, 0.82 * u), lineCap: .round))
            }
        }
    }

    // MARK: - Lyrics

    private func drawLyrics(_ p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        guard !p.layout.lines.isEmpty else { return }
        let layout = p.layout
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let top = Double(env.topInset)
        let availH = max(H - top, 1)
        let u = layout.unit
        let fs = layout.fontSize
        let white = RGBA(1, 1, 1)
        let ice = RGBA(0.64, 0.86, 1.0)
        let accent = env.colors.highlight.mix(ice, 0.42)
        let textInk = env.colors.text.mix(white, 0.30)
        let dimInk = env.colors.secondary.mix(ice, 0.30).mix(env.colors.text, 0.28)
        let cy = top + availH * (env.surface == .fullScreen ? 0.72 : 0.68)
        let visible = layout.onStage(t, enter: Self.appearLead, exit: Self.exitTail)
        guard !visible.isEmpty else { return }

        // A soft dark pool behind the lyric block keeps normal typography crisp over the atlas.
        let scrimR = min(W * 0.44, max(280 * u, fs * 6.0))
        let blockCenter = CGPoint(x: W * 0.5, y: cy)
        ctx.drawLayer { l in
            l.addFilter(.blur(radius: max(16, 30 * u)))
            l.fill(Path(ellipseIn: CGRect(x: blockCenter.x - scrimR, y: blockCenter.y - scrimR * 0.46,
                                          width: scrimR * 2, height: scrimR * 0.92)),
                    with: .color(RGBA(0.008, 0.014, 0.030, 0.48).color))
        }

        var glows: [(Path, Double, Double, Double)] = []   // glyphs, clip edge, left, amount
        for s in visible {
            let alpha = s.presence
            guard alpha > 0.002 else { continue }
            let rise = s.shift(layout.lineHeight * 0.92)
            for (wi, w) in s.line.words.enumerated() {
                var o = layout.origin(s.line, w, cx: W * 0.5, cy: cy)
                o.y += rise
                let glyphs = layout.glyphs(s.line, wi, at: o)
                guard !glyphs.isEmpty else { continue }
                let age = t - w.start
                let on = smoothstep(-0.07, 0.16, age)
                let active = smoothstep(-0.06, 0.10, age) *
                    (1 - smoothstep(max(w.end, w.start + 0.16) - 0.05, max(w.end, w.start + 0.16) + 0.24, t))

                // Contact shadow below the glyphs, then karaoke wipe from pale star-blue to white.
                ctx.fill(glyphs.offsetBy(dx: 0, dy: fs * 0.045),
                         with: .color(.black.opacity(0.52 * alpha)))
                let unlit = dimInk.alpha(alpha * (0.62 + 0.20 * (1 - on)))
                let litCol = textInk.mix(accent, 0.12 + 0.28 * active).mix(white, 0.22 + 0.20 * active)
                let progress = on > 0.001 ? w.progress(at: t) : 0
                FX.wipe(&ctx, glyphs, x: o.x, width: w.width, progress: progress,
                        unlit: unlit, lit: litCol.alpha(alpha), feather: max(4, 8.5 * u))
                if on > 0.01 {
                    // A thin bright rim on the lit word keeps the letter edges clean over star glow.
                    ctx.stroke(glyphs, with: .color(accent.mix(white, 0.35).alpha(0.22 * on * alpha).color),
                               style: StrokeStyle(lineWidth: max(0.65, 0.95 * u), lineJoin: .round))
                    let g = on * (0.24 + 0.76 * exp(-max(age, 0) / 0.55)) * alpha
                    if g > 0.01 {
                        let feather = max(4, 8.5 * u)
                        let edge = o.x - feather + (w.width + feather * 2) * progress
                        glows.append((glyphs, edge, o.x, g))
                    }
                }
            }
        }
        // One bloom for every lit word, in the atlas accent colour.
        if !glows.isEmpty {
            ctx.drawLayer { l in
                l.blendMode = .plusLighter
                l.addFilter(.blur(radius: fs * 0.20))
                for (path, edge, x0, g) in glows {
                    var c = l
                    c.clip(to: Path(CGRect(x: x0 - 50, y: -1e5, width: max(1, edge - x0 + 50), height: 2e5)))
                    c.fill(path, with: .color(accent.mix(ice, 0.35).alpha(0.42 * g).color))
                }
            }
        }
    }

    // MARK: - Static sky plates

    private static func rasterize(size: CGSize, _ draw: (CGContext) -> Void) -> CGImage? {
        guard size.width > 1, size.height > 1,
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let scale = min(2.0, 3072.0 / max(size.width, 1))
        let pxW = max(1, Int((Double(size.width) * scale).rounded()))
        let pxH = max(1, Int((Double(size.height) * scale).rounded()))
        guard let cg = CGContext(data: nil, width: pxW, height: pxH, bitsPerComponent: 8, bytesPerRow: 0,
                                 space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        cg.translateBy(x: 0, y: CGFloat(pxH))
        cg.scaleBy(x: CGFloat(pxW) / size.width, y: -CGFloat(pxH) / size.height)
        draw(cg)
        return cg.makeImage()
    }

    private static func makeDustPlate(size: CGSize, seed: UInt64, accent: RGBA, immersive: Bool) -> CGImage? {
        let W = Double(size.width), H = Double(size.height)
        let unit = max(min(W / 1512, H / 560), 0.25)
        var rng = SeededRandom(seed, 0xD057)
        var dust = Array(repeating: Path(), count: 5)
        let count = immersive ? 1500 : 520
        for i in 0..<count {
            let along = rng.unit()
            let spread = (rng.unit() + rng.unit() - 1) * H * 0.23
            let x = W * along
            let y = H * (0.60 - 0.36 * along) + spread + sin(along * 6.4) * H * 0.055
            let r = (0.22 + 1.15 * pow(rng.unit(), 3.8)) * max(unit, 0.5)
            dust[i % dust.count].addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
        }
        let ice = RGBA(0.58, 0.80, 1.0)
        let rose = RGBA(1.0, 0.61, 0.82).mix(accent, 0.24)
        return rasterize(size: size) { cg in
            for i in 0..<(dust.count - 1) {
                let depth = Double(i) / Double(max(dust.count - 2, 1))
                let col = ice.mix(rose, depth * 0.62).alpha(0.15 + depth * 0.27)
                cg.setFillColor(red: col.r, green: col.g, blue: col.b, alpha: col.a)
                cg.addPath(dust[i].cgPath)
                cg.fillPath()
            }
        }
    }

    private static func makeGalaxyPlate(size: CGSize, seed: UInt64, accent: RGBA, immersive: Bool) -> CGImage? {
        let W = Double(size.width), H = Double(size.height)
        let unit = max(min(W / 1512, H / 560), 0.28)
        var rng = SeededRandom(seed, 0x6A1A)
        var arms = Array(repeating: Path(), count: 5)
        let count = immersive ? 3200 : 920
        let rotation = -0.27
        let cx = W * 0.54, cy = H * 0.50
        for i in 0..<count {
            let arm = Double(i % 4) * .pi / 2
            let r = pow(rng.unit(), 1.12)
            let spread = (rng.unit() + rng.unit() - 1) * (0.14 + 0.64 * r)
            let angle = arm + r * 5.4 + spread
            let x = cos(angle) * r * W * 0.46
            let y = sin(angle) * r * H * 0.24
            let px = cx + x * cos(rotation) - y * sin(rotation)
            let py = cy + x * sin(rotation) + y * cos(rotation)
            let s = (0.24 + 1.16 * pow(rng.unit(), 3.5)) * max(unit, 0.48)
            arms[i % arms.count].addEllipse(in: CGRect(x: px - s, y: py - s, width: s * 2, height: s * 2))
        }
        let inks = [RGBA(0.36, 0.54, 1.0), RGBA(0.64, 0.40, 1.0), RGBA(0.99, 0.57, 0.67),
                    RGBA(0.52, 0.81, 1.0), RGBA(0.95, 0.84, 0.95)].map { $0.mix(accent, 0.18) }
        return rasterize(size: size) { cg in
            for (i, arm) in arms.enumerated() {
                let col = inks[i].alpha((immersive ? 0.25 : 0.18) + 0.045 * Double(i))
                cg.setFillColor(red: col.r, green: col.g, blue: col.b, alpha: col.a)
                cg.addPath(arm.cgPath)
                cg.fillPath()
            }
        }
    }
}
