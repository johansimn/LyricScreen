import SwiftUI
import AppKit

/// Constellation: every lyric line is traced across the sky as a constellation. Its stars show as
/// faint points as the line approaches; each word ignites its star with a brief flare, its name
/// appears beside it like a star-chart label, and a fine line links it to the previous star. When
/// the line is over the figure dims and drifts away. A sparse, still starfield sits behind.
///
/// Pure function of song time: layout happens once in prepare(); flares, line draws and fades are
/// closed-form in t, and demand() lets the stage sleep between words.
struct ConstellationStyle: LyricStyle {
    struct ConstellationStar: Sendable {
        let x: Double
        let y: Double
        let mag: Double
    }

    struct ConstellationEdge: Sendable {
        let a: Int
        let b: Int
    }

    struct Constellation: Sendable {
        let name: String
        let subtitle: String
        let hue: Double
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

            Constellation(name: "CANCER", subtitle: "THE CRAB", hue: 0.50, stars: [
                s(-0.76, 0.36, 0.72), s(0.14, 0.26, 0.52), s(0.06, -0.14, 0.58),
                s(0.72, -0.52, 0.78), s(-0.52, -0.56, 0.78), s(0.86, 0.16, 0.88),
                s(-0.18, -0.82, 0.86), s(0.44, 0.72, 0.84),
            ], edges: [(0, 1), (1, 2), (2, 4), (1, 5), (1, 3), (2, 6), (1, 7)]),

            Constellation(name: "LIBRA", subtitle: "THE SCALES", hue: 0.52, stars: [
                s(-0.44, -0.72, 0.48), s(-0.72, -0.24, 0.52), s(0.64, 0.56, 0.62),
                s(0.14, 0.12, 0.68), s(0.30, -0.16, 0.76), s(0.44, 0.82, 0.78),
                s(-0.18, 0.64, 0.84), s(0.86, 0.06, 0.84),
            ], edges: [(0, 1), (0, 4), (1, 3), (4, 3), (3, 2), (3, 5), (2, 5), (1, 6), (2, 7)]),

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

            Constellation(name: "GEMINI", subtitle: "THE TWINS", hue: 0.54, stars: [
                s(0.34, -0.86, 0.34), s(0.04, -0.42, 0.24), s(-0.16, 0.84, 0.44),
                s(-0.04, 0.22, 0.58), s(0.38, 0.06, 0.64), s(-0.44, 0.26, 0.68),
                s(-0.54, 0.56, 0.78), s(0.60, 0.54, 0.78), s(0.12, 0.56, 0.82),
                s(-0.64, -0.06, 0.82),
            ], edges: [(0, 1), (1, 3), (3, 2), (0, 4), (4, 3), (1, 5), (5, 6), (4, 7), (3, 8), (1, 9)]),

            Constellation(name: "PISCES", subtitle: "THE FISH", hue: 0.49, stars: [
                s(0.05, 0.45, 0.42), s(-0.66, -0.42, 0.44), s(-0.78, -0.15, 0.62),
                s(-0.10, -0.68, 0.68), s(-0.45, -0.72, 0.62), s(0.28, 0.15, 0.68),
                s(0.60, 0.25, 0.72), s(0.78, 0.55, 0.68), s(0.55, 0.82, 0.78),
                s(0.15, 0.92, 0.68),
            ], edges: [(0, 1), (1, 2), (1, 3), (3, 4), (0, 5), (5, 6), (6, 7), (7, 8), (8, 9)]),

            Constellation(name: "CAPRICORNUS", subtitle: "THE SEA GOAT", hue: 0.56, stars: [
                s(-0.72, -0.40, 0.52), s(-0.54, -0.50, 0.64), s(0.22, -0.32, 0.48),
                s(0.42, -0.18, 0.32), s(-0.24, -0.04, 0.72), s(-0.46, 0.10, 0.62),
                s(-0.04, 0.20, 0.52), s(0.16, 0.42, 0.68), s(0.46, 0.56, 0.72),
                s(-0.36, 0.52, 0.68), s(0.30, 0.06, 0.84),
            ], edges: [(0, 1), (1, 4), (4, 5), (5, 6), (6, 8), (8, 2), (2, 3), (6, 7), (5, 9),
                       (9, 7), (4, 10), (10, 6)]),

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

            Constellation(name: "TAURUS", subtitle: "THE BULL", hue: 0.70, stars: [
                s(0.00, 0.08, 0.12), s(0.40, -0.16, 0.58), s(0.62, -0.30, 0.54),
                s(0.50, -0.50, 0.60), s(-0.34, -0.22, 0.52), s(-0.62, -0.36, 0.56),
                s(0.72, -0.92, 0.42), s(-0.94, -0.82, 0.68), s(0.24, 0.42, 0.86),
                s(-0.20, 0.54, 0.90), s(0.48, 0.34, 0.88), s(0.08, -0.52, 0.82),
            ], edges: [(0, 1), (1, 2), (2, 3), (0, 4), (4, 5), (3, 6), (5, 7), (0, 8), (0, 9), (1, 10), (4, 11)]),

            Constellation(name: "ORION", subtitle: "THE HUNTER", hue: 0.56, stars: [
                s(-0.42, -0.62, 0.14), s(0.42, -0.58, 0.34), s(-0.18, 0.00, 0.44),
                s(0.00, 0.02, 0.34), s(0.18, 0.04, 0.44), s(-0.36, 0.68, 0.40),
                s(0.42, 0.72, 0.10), s(0.02, -0.30, 0.58), s(-0.30, 0.30, 0.52),
                s(0.02, -0.78, 0.66), s(0.64, -0.20, 0.78), s(-0.76, -0.06, 0.80),
            ], edges: [(0, 7), (7, 1), (0, 2), (1, 4), (2, 3), (3, 4), (2, 5), (4, 6), (5, 6),
                       (3, 8), (2, 8), (1, 7), (7, 9), (0, 11), (1, 10)]),

            Constellation(name: "PEGASUS", subtitle: "THE WINGED HORSE", hue: 0.60, stars: [
                s(-0.42, -0.34, 0.34), s(0.24, -0.38, 0.28), s(0.28, 0.22, 0.38),
                s(-0.38, 0.26, 0.40), s(-0.78, -0.56, 0.46), s(-0.92, -0.22, 0.62),
                s(-0.66, 0.58, 0.58), s(0.56, -0.66, 0.44), s(0.84, -0.44, 0.56),
                s(0.56, 0.48, 0.52), s(0.88, 0.36, 0.66), s(-0.10, -0.68, 0.70),
            ], edges: [(0, 1), (1, 2), (2, 3), (3, 0), (0, 4), (4, 5), (3, 6), (1, 7), (7, 8), (2, 9), (9, 10), (0, 11)]),

            Constellation(name: "URSA MAJOR", subtitle: "THE GREAT BEAR", hue: 0.57, stars: [
                s(-0.84, -0.42, 0.28), s(-0.72, 0.10, 0.38), s(-0.36, 0.20, 0.44),
                s(-0.22, -0.18, 0.54), s(0.12, -0.25, 0.28), s(0.42, -0.20, 0.34),
                s(0.80, -0.05, 0.34), s(-0.96, 0.28, 0.74), s(0.10, -0.62, 0.78),
                s(0.08, -0.12, 0.84), s(0.66, 0.42, 0.86), s(-0.50, 0.60, 0.84),
                s(0.36, -0.68, 0.72),
            ], edges: [(0, 1), (1, 2), (2, 3), (3, 0), (3, 4), (4, 5), (5, 6), (1, 7), (4, 8),
                       (5, 12), (6, 10), (1, 11), (2, 11), (4, 9)]),

            Constellation(name: "SAGITTARIUS", subtitle: "THE ARCHER", hue: 0.62, stars: [
                s(-0.16, -0.46, 0.42), s(-0.46, -0.10, 0.52), s(-0.56, 0.34, 0.28),
                s(-0.10, 0.20, 0.42), s(0.26, -0.18, 0.32), s(0.42, -0.02, 0.58),
                s(0.18, -0.38, 0.56), s(0.56, 0.30, 0.58), s(0.12, 0.52, 0.62),
                s(0.56, -0.48, 0.52), s(0.74, -0.20, 0.68), s(0.68, -0.62, 0.62),
                s(0.90, -0.42, 0.80),
            ], edges: [(1, 2), (2, 3), (3, 1), (3, 8), (1, 0), (0, 6), (6, 4), (4, 5), (5, 7),
                       (4, 7), (7, 8), (0, 1), (4, 9), (9, 11), (11, 10), (10, 12), (5, 10)]),

            Constellation(name: "AQUARIUS", subtitle: "THE WATER BEARER", hue: 0.51, stars: [
                s(-0.76, -0.20, 0.38), s(-0.36, -0.30, 0.42), s(-0.60, 0.38, 0.72),
                s(-0.10, 0.68, 0.62), s(-0.28, -0.56, 0.68), s(-0.20, 0.02, 0.52),
                s(0.12, -0.32, 0.68), s(0.30, -0.48, 0.72), s(0.55, -0.38, 0.68),
                s(0.84, 0.04, 0.78), s(0.56, 0.26, 0.72), s(0.32, 0.52, 0.68),
                s(0.86, 0.46, 0.86),
            ], edges: [(0, 1), (1, 4), (1, 6), (6, 7), (7, 8), (8, 9), (1, 5), (5, 0), (5, 2),
                       (2, 3), (5, 10), (9, 10), (10, 11), (3, 11), (9, 12)]),

            Constellation(name: "DRACO", subtitle: "THE DRAGON", hue: 0.59, stars: [
                s(-0.84, 0.16, 0.34), s(-0.72, -0.18, 0.38), s(-0.56, -0.44, 0.42),
                s(-0.46, -0.14, 0.48), s(-0.30, 0.22, 0.52), s(-0.12, 0.46, 0.44),
                s(0.14, 0.34, 0.54), s(0.34, 0.02, 0.40), s(0.28, -0.34, 0.46),
                s(0.50, -0.54, 0.32), s(0.76, -0.42, 0.48), s(0.88, -0.68, 0.26),
                s(0.68, -0.78, 0.44), s(-0.08, -0.02, 0.64),
            ], edges: [(0, 1), (1, 2), (2, 3), (3, 0), (3, 4), (4, 5), (5, 6), (6, 7),
                       (7, 8), (8, 9), (9, 10), (10, 11), (11, 12), (12, 9), (7, 13)]),

            Constellation(name: "SCORPIUS", subtitle: "THE SCORPION", hue: 0.86, stars: [
                s(-0.04, 0.04, 0.12), s(-0.26, -0.56, 0.42), s(0.06, -0.46, 0.48),
                s(0.26, -0.22, 0.68), s(-0.44, -0.70, 0.62), s(0.06, -0.14, 0.74),
                s(0.24, 0.30, 0.58), s(0.16, 0.56, 0.52), s(0.06, 0.78, 0.58),
                s(0.36, 0.88, 0.52), s(0.64, 0.82, 0.62), s(0.84, 0.60, 0.42),
                s(0.86, 0.34, 0.62), s(0.74, 0.04, 0.52), s(0.60, -0.12, 0.28),
                s(0.52, -0.24, 0.58),
            ], edges: [(4, 1), (1, 2), (2, 3), (3, 0), (2, 5), (0, 6), (6, 7), (7, 8), (8, 9),
                       (9, 10), (10, 11), (11, 12), (12, 13), (13, 14), (14, 15), (0, 5), (0, 3)]),
        ]
    }()

    struct GuideStar: Sendable {
        let p: CGPoint
        let size: Double
    }
    struct Star: Sendable {
        let word: LyricWord
        let p: CGPoint
        let labelOffset: CGPoint
        let maxFitScale: Double
        let size: Double
    }
    struct Figure: Sendable {
        let constellationName: String
        let constellationSubtitle: String
        let start: Double        // line start
        var end: Double
        var leave: Double
        let guideStars: [GuideStar]
        let guideEdges: [ConstellationEdge]
        let stars: [Star]
        let drift: CGVector      // where it drifts while fading out
    }
    struct Speck: Sendable { let p: CGPoint; let r: Double; let phase: Double; let tint: Double }
    struct Meteor: Sendable { let time: Double; let start: CGPoint; let drift: CGPoint }
    struct Prepared: Sendable {
        let figures: [Figure]
        let specks: [Speck]
        let dustPlate: CGImage?
        let dustForeground: Path
        let galaxyPlate: CGImage?
        let nebula: CGImage?
        let meteors: [Meteor]
        let fontSize: Double
        let font: Font
        let unit: Double
        let starts: [Double]
        let schedule: PhoneKit.Schedule
        let rests: [(from: Double, to: Double)]
    }

    static let appearLead = 0.5      // upcoming stars fade in this long before the line
    static let flare = 0.6           // a star's ignition
    static let linkTime = 0.25       // the line to the previous star draws in this long
    static let leave = 0.9           // a finished figure dims and drifts this long
    static let flareFloor = exp(-5.5 * flare)

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let unit = max(min(W / 1512, H / 560, env.maxContentScale), 0.18)
        let top = min(max(0, env.topInset), H * 0.85)
        let height = max(1, H - top)
        let typeScale = min(W / 1100, height / 550)
        let fontSize = min(height * 0.086, max(10, 38 * typeScale * env.sizeScale))
        let ns = env.font.nsFont(size: fontSize)

        // Static noise and star geometry are built on the layout worker, outside a frame.
        var sky = SeededRandom(env.seed, 21)
        let immersive = env.surface == .fullScreen
        let speckCount = env.lowPower ? 24 : (immersive ? 104 : 55)
        let specks = (0..<speckCount).map { _ in
            Speck(p: CGPoint(x: sky.range(0, W), y: sky.range(0, H)), r: sky.range(0.52, 1.65) * max(unit, 0.5),
                  phase: sky.range(0, .pi * 2), tint: sky.unit())
        }
        let nebula = NebulaTexture.make(size: env.canvas, seed: env.seed, accent: env.colors.highlight)
        var dust = Array(repeating: Path(), count: 5)
        for i in 0..<(immersive ? 2400 : 940) {
            let along = sky.unit()
            let scatter = (sky.unit() + sky.unit() - 1) * H * 0.36
            let x = W * along
            let y = i % 4 == 0 ? H * sky.unit() : H * (0.72 - 0.43 * along) + scatter + sin(along * 6.0) * H * 0.09
            let r = (0.26 + 1.25 * pow(sky.unit(), 3.9)) * max(unit, 0.49)
            dust[i % dust.count].addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
        }
        var galaxy = Array(repeating: Path(), count: 5)
        if immersive {
            for i in 0..<3400 {
                let arm = Double(i % 4) * .pi / 2
                let r = pow(sky.unit(), 1.1)
                let spread = (sky.unit() + sky.unit() - 1) * (0.15 + 0.69 * r)
                let angle = arm + r * 5.4 + spread
                let x = cos(angle) * r * W * 0.46
                let y = sin(angle) * r * H * 0.24
                let rotation = -0.27
                let center = CGPoint(x: W * 0.54 + x * cos(rotation) - y * sin(rotation),
                                     y: H * 0.52 + x * sin(rotation) + y * cos(rotation))
                let size = (0.31 + 1.29 * pow(sky.unit(), 3.5)) * max(unit, 0.5)
                galaxy[i % galaxy.count].addEllipse(in: CGRect(x: center.x - size, y: center.y - size,
                                                                width: size * 2, height: size * 2))
            }
        }
        let galaxyInk = [RGBA(0.35, 0.53, 1), RGBA(0.64, 0.39, 1), RGBA(0.99, 0.56, 0.66),
                         RGBA(0.52, 0.80, 1), RGBA(0.94, 0.82, 0.94)]
        var meteors: [Meteor] = []
        var nextMeteor = sky.range(2.4, 4.8)
        while immersive, !env.reduceMotion, nextMeteor < min(tl.duration, 3600) {
            let start = CGPoint(x: W * sky.range(0.21, 0.88), y: H * sky.range(0.05, 0.57))
            let drift = CGPoint(x: -W * sky.range(0.09, 0.17), y: H * sky.range(0.09, 0.20))
            meteors.append(Meteor(time: nextMeteor, start: start, drift: drift))
            nextMeteor += sky.range(5.6, 9.8)
        }

        var figures: [Figure] = []
        let safeLeft = W * 0.14
        let safeRight = W * 0.86
        let safeTop = top + height * 0.17
        let safeBottom = top + height * 0.83
        let safeSpanX = max(40, safeRight - safeLeft)
        let safeSpanY = max(40, safeBottom - safeTop)

        /// Pick a real constellation sized appropriately for `count` words, avoiding immediate repeats.
        var lastConstellation = ""
        func pickConstellation(wordCount n: Int, figureIndex: Int, rng: inout SeededRandom) -> Constellation {
            let candidates = Self.catalog.filter { $0.stars.count >= n }
            let pool: [Constellation]
            if candidates.isEmpty {
                pool = Self.catalog.sorted { $0.stars.count > $1.stars.count }.prefix(3).map { $0 }
            } else if n <= 7 {
                let compact = candidates.filter { $0.stars.count <= 10 }
                pool = compact.isEmpty ? candidates : compact
            } else if n <= 11 {
                let mid = candidates.filter { $0.stars.count <= 13 }
                pool = mid.isEmpty ? candidates : mid
            } else {
                pool = candidates
            }
            let nonRepeat = pool.filter { $0.name != lastConstellation }
            let source = nonRepeat.isEmpty ? pool : nonRepeat
            let picked = source[(figureIndex + Int(rng.unit() * Double(source.count))) % source.count]
            lastConstellation = picked.name
            return picked
        }

        /// Connected traversal along real constellation edges, starting near the upper-left / brightest anchor.
        func traverseStars(in c: Constellation, count: Int) -> [Int] {
            let total = c.stars.count
            guard total > 0 else { return [] }
            var adj = Array(repeating: [Int](), count: total)
            for e in c.edges where e.a < total && e.b < total {
                adj[e.a].append(e.b)
                adj[e.b].append(e.a)
            }
            let startIdx = (0..<total).min {
                (c.stars[$0].x + c.stars[$0].y * 0.55) < (c.stars[$1].x + c.stars[$1].y * 0.55)
            } ?? 0
            var visited = Set<Int>([startIdx])
            var order = [startIdx]
            var current = startIdx
            while order.count < min(count, total) {
                let neighbors = adj[current].filter { !visited.contains($0) }
                let nextNode: Int?
                if !neighbors.isEmpty {
                    nextNode = neighbors.min {
                        let da = hypot(c.stars[$0].x - c.stars[current].x, c.stars[$0].y - c.stars[current].y)
                        let db = hypot(c.stars[$1].x - c.stars[current].x, c.stars[$1].y - c.stars[current].y)
                        return da < db
                    }
                } else {
                    nextNode = (0..<total).filter { !visited.contains($0) }.min {
                        let da = hypot(c.stars[$0].x - c.stars[current].x, c.stars[$0].y - c.stars[current].y)
                        let db = hypot(c.stars[$1].x - c.stars[current].x, c.stars[$1].y - c.stars[current].y)
                        return da < db
                    }
                }
                guard let chosen = nextNode else { break }
                visited.insert(chosen)
                order.append(chosen)
                current = chosen
            }
            return order
        }

        for line in tl.lines {
            let words = line.words
            guard !words.isEmpty else { continue }
            var first = 0
            while first < words.count {
                let fi = figures.count
                var rng = SeededRandom(env.seed, UInt64(100 + fi))
                let chunkMax = min(15, words.count - first)
                let c = pickConstellation(wordCount: chunkMax, figureIndex: fi, rng: &rng)
                let count = min(chunkMax, c.stars.count)
                let limit = first + count

                // Project normalized constellation coords cleanly into screen stage with gentle per-figure shift/tilt.
                let minSX = c.stars.map(\.x).min() ?? -1
                let maxSX = c.stars.map(\.x).max() ?? 1
                let minSY = c.stars.map(\.y).min() ?? -1
                let maxSY = c.stars.map(\.y).max() ?? 1
                let spanSX = max(0.35, maxSX - minSX)
                let spanSY = max(0.35, maxSY - minSY)
                let rot = rng.range(-0.10, 0.10)
                let cosR = cos(rot), sinR = sin(rot)
                let shiftX = rng.range(-0.04, 0.04) * W
                let shiftY = (fi.isMultiple(of: 2) ? -0.025 : 0.025) * height

                let guideStars: [GuideStar] = c.stars.map { st in
                    let nx = ((st.x - minSX) / spanSX) - 0.5
                    let ny = ((st.y - minSY) / spanSY) - 0.5
                    let rx = nx * cosR - ny * sinR
                    let ry = nx * sinR + ny * cosR
                    let pt = CGPoint(
                        x: (W * 0.5 + shiftX + rx * safeSpanX).clamped(safeLeft, safeRight),
                        y: (top + height * 0.50 + shiftY + ry * safeSpanY).clamped(safeTop, safeBottom)
                    )
                    let starMagSize = max(0.75, 1.35 - st.mag * 0.55)
                    return GuideStar(p: pt, size: starMagSize)
                }

                let centroid = guideStars.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.p.x, y: $0.y + $1.p.y) }
                let cen = CGPoint(x: centroid.x / Double(max(1, guideStars.count)), y: centroid.y / Double(max(1, guideStars.count)))
                let walk = traverseStars(in: c, count: count)

                var placedRects: [CGRect] = []
                var stars: [Star] = []
                for idx in 0..<count {
                    let sIdx = walk[idx % walk.count]
                    let gs = guideStars[sIdx]
                    let word = words[first + idx]
                    let measuredW = max(1, Double(measure(word.text, ns).width))
                    let heroScaleMax = 1.48
                    let maxAllowedW = W * 0.42
                    let fitScale = min(1.0, maxAllowedW / max(1, measuredW * heroScaleMax))

                    // Evaluate candidate offsets around the star to avoid edges & previously placed words.
                    let dyMag = fontSize * 0.96
                    let candidates: [CGPoint] = [
                        CGPoint(x: 0, y: -dyMag),
                        CGPoint(x: 0, y: dyMag),
                        CGPoint(x: measuredW * 0.34, y: -dyMag * 0.78),
                        CGPoint(x: -measuredW * 0.34, y: -dyMag * 0.78),
                        CGPoint(x: measuredW * 0.34, y: dyMag * 0.78),
                        CGPoint(x: -measuredW * 0.34, y: dyMag * 0.78),
                    ]
                    var bestOffset = gs.p.y < cen.y ? candidates[0] : candidates[1]
                    var bestPenalty = Double.infinity
                    let estW = measuredW * 0.85 * fitScale
                    let estH = fontSize * 0.95 * fitScale
                    for off in candidates {
                        let lx = gs.p.x + off.x
                        let ly = gs.p.y + off.y
                        let rect = CGRect(x: lx - estW * 0.5, y: ly - estH * 0.5, width: estW, height: estH)
                        var penalty = 0.0
                        if rect.minX < W * 0.04 { penalty += (W * 0.04 - rect.minX) * 8 }
                        if rect.maxX > W * 0.96 { penalty += (rect.maxX - W * 0.96) * 8 }
                        if rect.minY < top + 12 { penalty += (top + 12 - rect.minY) * 8 }
                        if rect.maxY > H - 12 { penalty += (rect.maxY - (H - 12)) * 8 }
                        for pr in placedRects where pr.intersects(rect.insetBy(dx: -8, dy: -6)) {
                            let inter = pr.intersection(rect.insetBy(dx: -8, dy: -6))
                            penalty += inter.width * inter.height * 0.25
                        }
                        let awayScore = ((lx - gs.p.x) * (gs.p.x - cen.x) + (ly - gs.p.y) * (gs.p.y - cen.y))
                        if awayScore > 0 { penalty -= 18 }
                        if penalty < bestPenalty {
                            bestPenalty = penalty
                            bestOffset = off
                        }
                    }
                    let lx = (gs.p.x + bestOffset.x).clamped(W * 0.08 + estW * 0.45, W * 0.92 - estW * 0.45)
                    let ly = (gs.p.y + bestOffset.y).clamped(top + estH * 0.7, H - estH * 0.7)
                    let clampedOffset = CGPoint(x: lx - gs.p.x, y: ly - gs.p.y)
                    placedRects.append(CGRect(x: lx - estW * 0.5, y: ly - estH * 0.5, width: estW, height: estH))
                    stars.append(Star(word: word, p: gs.p, labelOffset: clampedOffset, maxFitScale: fitScale, size: gs.size))
                }

                let last = words[limit - 1]
                var end = limit < words.count ? words[limit].start : max(line.end, last.end)
                if limit == words.count, line.end > tl.duration, last.end < tl.duration {
                    end = max(last.end, tl.duration - Self.leave)
                }
                let shift = fi.isMultiple(of: 2) ? -1.0 : 1.0
                let drift = CGVector(dx: rng.range(-0.02, 0.02) * W, dy: shift * height * 0.045)
                figures.append(Figure(constellationName: c.name, constellationSubtitle: c.subtitle,
                                      start: words[first].start, end: end, leave: Self.leave,
                                      guideStars: guideStars, guideEdges: c.edges, stars: stars, drift: drift))
                first = limit
            }
        }
        for i in figures.indices where i + 1 < figures.count {
            let onset = figures[i + 1].start
            figures[i].end = min(figures[i].end, onset)
            // Fade before another phrase takes the same lane, even in a fast section.
            if i + 2 < figures.count {
                let room = (figures[i + 2].start - onset) * 0.8
                figures[i].leave = max(0.015, min(Self.leave, room))
            }
        }

        // Animation spans and quiet rests (intro, instrumental gaps), for demand() and the idle dots.
        var spans: [(Double, Double, Float)] = []
        var rests: [(Double, Double)] = []
        var previousEnd = 0.0
        for f in figures {
            spans.append((f.start - Self.appearLead, f.start + 0.2, 60))
            for s in f.stars {
                spans.append((s.word.start - Self.linkTime, s.word.start + Self.flare, env.lowPower || env.reduceMotion ? 60 : 120))
                if !env.reduceMotion { spans.append((s.word.start + Self.flare, s.word.start + 1.23, 60)) }
            }
            spans.append((f.end - 0.05, f.end + f.leave, 60))
            // The intro rest starts with the song (its dots fade in from there).
            let restFrom = previousEnd
            if f.start - Self.appearLead - restFrom > 1.0 {
                rests.append((restFrom, f.start - Self.appearLead))
                spans.append((restFrom, f.start - Self.appearLead, 30))
            }
            previousEnd = f.end + f.leave
        }
        if let last = figures.last {
            rests.append((last.end + last.leave, .infinity))
            spans.append((last.end + last.leave, max(last.end + last.leave + 1, tl.duration + 2), 30))
        }
        spans += meteors.map { ($0.time, $0.time + 1.18, 60) }
        if !env.reduceMotion { spans.append((0, max(tl.duration, 0.1), env.lowPower ? 24 : 30)) }

        let ice = RGBA(0.64, 0.86, 1.0)
        let rose = RGBA(1.0, 0.58, 0.8).mix(env.colors.highlight, 0.22)
        let dustPlate = Self.rasterizePlate(size: env.canvas) { cg in
            for i in 0..<(dust.count - 1) {
                let depth = Double(i) / Double(dust.count - 1)
                let col = ice.mix(rose, depth * 0.65).alpha(0.27 + depth * 0.47)
                cg.setFillColor(red: col.r, green: col.g, blue: col.b, alpha: col.a)
                cg.addPath(dust[i].cgPath)
                cg.fillPath()
            }
        }
        let galaxyPlate: CGImage? = immersive ? Self.rasterizePlate(size: env.canvas) { cg in
            for (i, arm) in galaxy.enumerated() {
                let depth = Double(i + 1)
                let tint = galaxyInk[i].mix(env.colors.highlight, 0.19)
                let col = tint.alpha(0.28 + 0.075 * depth)
                cg.setFillColor(red: col.r, green: col.g, blue: col.b, alpha: col.a)
                cg.addPath(arm.cgPath)
                cg.fillPath()
            }
        } : nil

        return Prepared(figures: figures, specks: specks, dustPlate: dustPlate, dustForeground: dust.last ?? Path(),
                        galaxyPlate: galaxyPlate, nebula: nebula, meteors: meteors,
                        fontSize: fontSize, font: Font(ns as CTFont), unit: unit,
                        starts: figures.map { $0.start }, schedule: PhoneKit.Schedule(spans), rests: rests)
    }

    private static func rasterizePlate(size: CGSize, _ draw: (CGContext) -> Void) -> CGImage? {
        guard size.width > 1, size.height > 1, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let scale = min(2.0, 3072.0 / max(size.width, size.height, 1))
        let pxW = max(1, Int((size.width * scale).rounded()))
        let pxH = max(1, Int((size.height * scale).rounded()))
        guard let cg = CGContext(data: nil, width: pxW, height: pxH, bitsPerComponent: 8, bytesPerRow: 0,
                                 space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        cg.translateBy(x: 0, y: CGFloat(pxH))
        cg.scaleBy(x: CGFloat(pxW) / size.width, y: -CGFloat(pxH) / size.height)
        draw(cg)
        return cg.makeImage()
    }

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        ZStack {
            if let nebula = p.nebula {
                Image(decorative: nebula, scale: 1).resizable().interpolation(.high)
            }
            Canvas { ctx, _ in
                drawSky(p, t: t, env: env, ctx: &ctx)
                let current = PhoneKit.lastIndex(p.starts, atOrBefore: t)
                if current > 0 { draw(p.figures[current - 1], p: p, t: t, env: env, ctx: &ctx) }
                if current >= 0 { draw(p.figures[current], p: p, t: t, env: env, ctx: &ctx) }
                if p.figures.indices.contains(current + 1), t >= p.starts[current + 1] - Self.appearLead {
                    draw(p.figures[current + 1], p: p, t: t, env: env, ctx: &ctx)
                }
                if let rest = p.rests.first(where: { t >= $0.from && t < $0.to }) {
                    drawRest(t: t, since: rest.from, until: rest.to, p: p, env: env, ctx: &ctx)
                }
            }
        }
        .clipped()
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        p.schedule.demand(at: t)
    }

    // MARK: Drawing

    private func drawSky(_ p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let ice = RGBA(0.64, 0.86, 1.0)
        let rose = RGBA(1.0, 0.58, 0.8).mix(env.colors.highlight, 0.22)
        let white = RGBA(0.91, 0.97, 1)
        let width = env.canvas.width, height = env.canvas.height
        if let dustPlate = p.dustPlate {
            let dx = env.reduceMotion ? 0 : sin(t * 0.085) * 1.8 * p.unit
            let dy = env.reduceMotion ? 0 : cos(t * 0.071) * 1.1 * p.unit
            ctx.draw(Image(decorative: dustPlate, scale: 1), in: CGRect(x: dx, y: dy, width: width, height: height))
        }
        var stars = ctx
        if !env.reduceMotion {
            stars.translateBy(x: sin(t * 0.085) * 4.0 * p.unit, y: cos(t * 0.071) * 2.4 * p.unit)
        }
        stars.fill(p.dustForeground, with: .color(ice.mix(rose, 0.65).alpha(0.74).color))
        if env.surface == .fullScreen {
            let core = CGPoint(x: width * 0.54, y: height * 0.52)
            let s = max(p.unit, 0.5)
            if let galaxyPlate = p.galaxyPlate {
                let gx = env.reduceMotion ? 0 : 4.2 * sin(t * 0.072 + 3)
                let gy = env.reduceMotion ? 0 : 2.4 * cos(t * 0.065 + 3)
                ctx.draw(Image(decorative: galaxyPlate, scale: 1), in: CGRect(x: gx, y: gy, width: width, height: height))
            }
            let radius = min(width, height) * 0.24
            ctx.fill(Self.disc(at: core, radius: radius),
                     with: .radialGradient(Gradient(colors: [rose.alpha(0.19).color, ice.alpha(0.085).color, .clear]),
                                           center: core, startRadius: s * 2, endRadius: radius))
        }
        for star in p.specks {
            let amplitude = env.reduceMotion ? 0.56 : (0.5 + 0.5 * sin(t * (1.0 + star.tint) + star.phase))
            let light = ice.mix(rose, star.tint)
            let glow = star.r * (2.5 + 2 * amplitude)
            if star.r > 1.2 {
                ctx.fill(Self.disc(at: star.p, radius: glow),
                         with: .radialGradient(Gradient(colors: [light.alpha(0.43 + amplitude * 0.26).color, .clear]),
                                               center: star.p, startRadius: 0, endRadius: glow))
                var flare = ctx
                flare.translateBy(x: star.p.x, y: star.p.y)
                flare.scaleBy(x: glow * 0.9, y: glow * 1.24)
                flare.fill(Self.lensStar, with: .color(light.alpha(0.41 + amplitude * 0.49).color))
            }
            ctx.fill(Self.disc(at: star.p, radius: star.r * (0.80 + amplitude * 0.18)),
                     with: .color(white.mix(light, 0.23).alpha(0.60 + 0.35 * amplitude).color))
        }
        let current = p.meteors.last(where: { $0.time <= t })
        if let meteor = current, t < meteor.time + 1.18 {
            let age = clamp01((t - meteor.time) / 1.18)
            let head = meteor.start + meteor.drift * age
            let tail = meteor.start + meteor.drift * max(0, age - 0.39)
            let light = sin(.pi * age)
            var path = Path()
            path.addLines([tail, head])
            ctx.stroke(path, with: .linearGradient(Gradient(colors: [.clear, ice.alpha(0.84 * light).color]), startPoint: tail, endPoint: head),
                       style: StrokeStyle(lineWidth: 1.8 * max(p.unit, 0.6), lineCap: .round))
            ctx.fill(Self.disc(at: head, radius: 2.1 * max(p.unit, 0.6)), with: .color(white.alpha(light).color))
        }
    }

    private static let lensStar: Path = {
        let points: [(Double, Double)] = [(0, -1), (0.10, -0.16), (0.78, 0), (0.09, 0.10), (0, 1),
                                         (-0.09, 0.10), (-0.78, 0), (-0.10, -0.16)]
        var path = Path()
        path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
        path.closeSubpath()
        return path
    }()

    private static func disc(at point: CGPoint, radius: Double) -> Path {
        Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
    }

    private func draw(_ f: Figure, p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let appear = smoothstep(f.start - Self.appearLead, f.start + 0.2, t)
        let gone = clamp01((t - f.end) / f.leave)
        guard appear > 0, gone < 1 else { return }
        let fade = (1 - gone) * (1 - gone)
        let shift = env.reduceMotion ? 0 : Ease.inOutCubic(gone)
        let dx = f.drift.dx * shift, dy = f.drift.dy * shift
        func at(_ s: Star) -> CGPoint { CGPoint(x: s.p.x + dx, y: s.p.y + dy) }

        let u = p.unit
        let icy = RGBA(0.48, 0.78, 1.0)
        let ambient = icy.mix(env.colors.highlight, 0.45)

        // Reveal the real constellation skeleton as a subtle star-map across all its astronomical edges & stars.
        for e in f.guideEdges where e.a < f.guideStars.count && e.b < f.guideStars.count {
            let pa = CGPoint(x: f.guideStars[e.a].p.x + dx, y: f.guideStars[e.a].p.y + dy)
            let pb = CGPoint(x: f.guideStars[e.b].p.x + dx, y: f.guideStars[e.b].p.y + dy)
            var edgePath = Path()
            edgePath.move(to: pa); edgePath.addLine(to: pb)
            ctx.stroke(edgePath, with: .color(ambient.alpha(0.30 * appear * fade).color),
                       style: StrokeStyle(lineWidth: max(0.75, 1.0 * u), lineCap: .round, dash: [1.8 * u, 5.0 * u]))
        }
        for gs in f.guideStars {
            let pt = CGPoint(x: gs.p.x + dx, y: gs.p.y + dy)
            let sr = max(1.3, 1.75 * gs.size * max(u, 0.55))
            ctx.fill(Self.disc(at: pt, radius: sr), with: .color(icy.alpha(0.42 * appear * fade).color))
        }

        // Subtle astronomical chart header for the active real constellation.
        if appear > 0.05 {
            let badgePos = CGPoint(x: env.canvas.width * 0.5, y: env.canvas.height - max(18, p.fontSize * 0.65))
            let badge = Text(verbatim: "\(f.constellationName) · \(f.constellationSubtitle)")
                .font(.system(size: max(9, p.fontSize * 0.34), weight: .semibold, design: .monospaced))
                .tracking(1.8)
                .foregroundStyle(icy.alpha(0.34 * appear * fade).color)
            ctx.draw(badge, at: badgePos, anchor: .center)
        }

        // A solo word still has a little star trail leading to its endpoint.
        if f.stars.count == 1, let star = f.stars.first {
            let c = at(star)
            let trailDx = env.canvas.width * 0.117
            let trailDy = env.canvas.height * (star.labelOffset.y < 0 ? 0.05 : -0.05)
            let a = CGPoint(x: c.x - trailDx * 1.85, y: c.y - trailDy * 0.32)
            let b = CGPoint(x: c.x - trailDx, y: c.y + trailDy)
            let flight = env.reduceMotion ? 1 : smoothstep(f.start - 0.35, f.start, t)
            var trail = Path()
            trail.addLines([a, a + (b - a) * min(1, flight * 2)])
            if flight > 0.5 { trail.addLine(to: b + (c - b) * (flight * 2 - 1)) }
            ctx.stroke(trail, with: .linearGradient(Gradient(colors: [icy.alpha(0.23 * fade * appear).color,
                       ambient.alpha(0.78 * fade * appear).color]), startPoint: a, endPoint: c), lineWidth: max(0.8, u * 1.45))
            ctx.fill(Self.disc(at: a, radius: max(1, u * 1.7)), with: .color(icy.alpha(0.55 * fade * appear).color))
            ctx.fill(Self.disc(at: b, radius: max(1, u * 2.4)), with: .color(icy.alpha(0.85 * fade * appear * flight).color))
        }

        // Links between ignited stars.
        for j in f.stars.indices.dropFirst() {
            let s = f.stars[j]
            // Travel during the preceding syllable. The tip reaches the new star
            // exactly at onset, including fast lyrics with less than 250 ms between words.
            let flight = min(Self.linkTime, s.word.start - f.stars[j - 1].word.start)
            let q = env.reduceMotion || flight <= 0 ? (t >= s.word.start ? 1.0 : 0.0)
                                                    : clamp01(1 + (t - s.word.start) / flight)
            guard q > 0 else { continue }
            let a = at(f.stars[j - 1]), b = at(s)
            var path = Path()
            path.move(to: a)
            let tip = a + (b - a) * smoothstep(0, 1, q)
            path.addLine(to: tip)
            let accent = env.colors.highlight.mix(icy, 0.40)
            ctx.stroke(path, with: .color(accent.alpha(0.13 * fade).color), style: StrokeStyle(lineWidth: max(1.5, 6.2 * u), lineCap: .round))
            ctx.stroke(path, with: .linearGradient(Gradient(colors: [icy.alpha(0.32 * fade).color, accent.alpha(0.87 * fade).color]),
                                                   startPoint: a, endPoint: tip),
                       style: StrokeStyle(lineWidth: max(0.8, 1.2 * u), lineCap: .round))
            if !env.reduceMotion, q < 1 {
                let r = max(1, 2.8 * u * sin(q * .pi))
                ctx.fill(Path(ellipseIn: CGRect(x: tip.x - r, y: tip.y - r, width: 2 * r, height: 2 * r)),
                         with: .color(accent.alpha(fade * sin(q * .pi)).color))
            }
            if !env.reduceMotion, !env.lowPower {
                let life = min(4.0, max(1.2, f.end - s.word.start))
                let a0 = t - s.word.start
                let intensity = smoothstep(0.05, 0.16, a0) * (1 - smoothstep(life * 0.5, life, a0)) * fade
                if intensity > 0.015 {
                    let axis = b - a
                    let normal = CGPoint(x: -axis.y, y: axis.x) * (0.10 + 0.08 * sin(t * 2 + Double(j)))
                    var ribbon = Path()
                    ribbon.move(to: a)
                    ribbon.addQuadCurve(to: tip, control: (a + tip) * 0.5 + normal)
                    ctx.stroke(ribbon, with: .linearGradient(Gradient(colors: [.clear, icy.alpha(intensity * 0.72).color,
                        accent.alpha(intensity * 0.84).color, .clear]), startPoint: a, endPoint: tip),
                               style: StrokeStyle(lineWidth: max(0.75, u * 1.91), lineCap: .round))
                }
            }
        }

        var labels: [(Text, CGPoint, Double)] = []
        for (j, s) in f.stars.enumerated() {
            let c = at(s)
            let age = t - s.word.start
            // Ignition ramps in over 70 ms (the faint point hands over to the star), not in one frame.
            let ign = smoothstep(-0.04, 0.03, age)
            let faintR = 1.6 * max(u, 0.6)
            if ign < 1 {
                // Not yet sung: a faint point, so the figure's shape is anticipated.
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - faintR, y: c.y - faintR, width: faintR * 2, height: faintR * 2)),
                         with: .color(env.colors.text.alpha(0.28 * appear * fade * (1 - ign)).color))
                if ign <= 0 { continue }
            }
            // The sung star is "current" until the next word (or the line's end): eased both ways,
            // so tint, glow and label hand over smoothly instead of switching in one frame.
            let next = j + 1 < f.stars.count ? min(f.stars[j + 1].word.start, f.end) : f.end
            let cur = smoothstep(-0.04, 0.06, age) * (1 - smoothstep(next - 0.04, next + 0.08, t))
            let tint = env.colors.text.mix(icy, 0.17).mix(env.colors.highlight, cur)
            // exp decay, shifted so it reaches exactly 0 when its demand span ends (no endless
            // sub-pixel creep while the stage sleeps).
            let flare = env.reduceMotion ? 0 : max(0, (exp(-max(age, 0) * 5.5) - Self.flareFloor) / (1 - Self.flareFloor))
            let r = (3.2 + 4.5 * flare) * s.size * max(u, 0.5)
            if !env.reduceMotion, !env.lowPower, age > 0, age < 1.23 {
                nova(at: c, tint: tint, ice: ambient, age: age, unit: max(u, 0.5), index: j, fade: fade, ctx: &ctx)
            }
            if cur > 0.008 && !env.reduceMotion && !env.lowPower {
                let orbitR = (p.fontSize * 0.52 + 5 * u * flare) * (0.80 + 0.14 * s.size)
                var ring = ctx
                ring.translateBy(x: c.x, y: c.y)
                ring.rotate(by: .radians(-0.43 + 0.15 * sin(t + Double(j))))
                let width = orbitR * 2.4
                ring.stroke(Path(ellipseIn: CGRect(x: -width / 2, y: -orbitR * 0.52, width: width, height: orbitR * 1.04)),
                            with: .color(ambient.alpha(cur * fade * 0.42).color),
                            style: StrokeStyle(lineWidth: max(0.6, u * 0.92), dash: [u * 2.2, u * 3.1]))
                for k in 0..<2 {
                    let angle = t * (k == 0 ? 1.60 : -1.10) + Double(j * 2 + k * 3)
                    let q = CGPoint(x: cos(angle) * orbitR * 1.2, y: sin(angle) * orbitR * 0.52)
                    ring.fill(Self.disc(at: q, radius: max(1.3, 2.0 * u)), with: .color(icy.alpha(cur * fade * 0.96).color))
                }
            }
            // Glow.
            let glowR = r * (4.6 + 3.3 * cur)
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - glowR, y: c.y - glowR, width: glowR * 2, height: glowR * 2)),
                     with: .radialGradient(Gradient(colors: [tint.alpha((0.30 + 0.32 * cur) * fade * ign).color,
                                                             ambient.alpha((0.08 + 0.13 * cur) * fade * ign).color, .clear]),
                                           center: c, startRadius: 0, endRadius: glowR))
            // Core.
            let core = faintR * 2 + (r - faintR * 2) * ign
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - core * 0.5, y: c.y - core * 0.5, width: core, height: core)),
                     with: .color(RGBA(1, 1, 1).mix(tint, 0.35).alpha(fade * ign).color))
            // Twinkle spikes while igniting (fading out smoothly instead of cutting off at 5 %).
            let spikeA = 0.8 * flare * fade * ign * smoothstep(0.05, 0.12, flare)
            if spikeA > 0.003 {
                let len = r * (2.2 + 3 * flare)
                var star = Path()
                for i in 0..<16 {
                    let angle = Double(i) * .pi / 8
                    let reach = i % 4 == 0 ? len : (i % 2 == 0 ? len * 0.53 : r * 0.52)
                    let point = CGPoint(x: c.x + cos(angle) * reach, y: c.y + sin(angle) * reach)
                    if i == 0 { star.move(to: point) } else { star.addLine(to: point) }
                }
                star.closeSubpath()
                ctx.fill(star, with: .radialGradient(Gradient(colors: [RGBA(1, 1, 1, spikeA).color, tint.alpha(spikeA).color, .clear]),
                                                    center: c, startRadius: 0, endRadius: len))
                if !env.reduceMotion {
                    let spread = Ease.outCubic(age / Self.flare)
                    let waveR = max(u, 0.4) * (7 + spread * 38)
                    let wave = CGRect(x: c.x - waveR, y: c.y - waveR, width: 2 * waveR, height: 2 * waveR)
                    ctx.stroke(Path(ellipseIn: wave), with: .color(tint.alpha(0.42 * spikeA * (1 - spread)).color), lineWidth: 1)
                }
            }
            // Newest word pops up BIGGEST with a hero bloom, then smoothly shrinks smaller as the next
            // star fires off across the real constellation!
            guard age >= 0 else { continue }
            let pop = env.reduceMotion ? 1.0 : Ease.spring(age + 0.08, response: 0.28, damping: 0.58)
            let handoffOut = j + 1 < f.stars.count
                ? smoothstep(next - 0.04, next + 0.22, t)
                : smoothstep(f.end - 0.12, f.end + 0.25, t)
            let heroWeight = 1.0 - handoffOut
            let olderShrink = j + 1 < f.stars.count ? max(0.58, 0.72 - 0.03 * Double(max(0, f.stars.count - 1 - j))) : 0.66
            let dynamicScale = heroWeight * (1.46 * (0.72 + 0.28 * pop) + 0.06 * flare) + handoffOut * olderShrink
            let scale = s.maxFitScale * dynamicScale
            let alpha = (0.64 + 0.36 * heroWeight) * smoothstep(-0.02, 0.065, age) * fade
            let labelTint = tint.mix(RGBA(1, 1, 1), 0.35 * heroWeight)
            let label = Text(verbatim: s.word.text).font(p.font).foregroundStyle(labelTint.alpha(alpha).color)
            let anchorPt = CGPoint(x: c.x + s.labelOffset.x * (0.85 + 0.22 * heroWeight),
                                   y: c.y + s.labelOffset.y * (0.85 + 0.22 * heroWeight))
            labels.append((label, anchorPt, scale))
        }
        // Paint shrunken earlier words first so the BIG newest word always renders cleanly on top.
        for (label, point, scale) in labels.sorted(by: { $0.2 < $1.2 }) {
            var text = ctx
            text.translateBy(x: point.x, y: point.y)
            text.scaleBy(x: scale, y: scale)
            text.addFilter(.shadow(color: .black.opacity(0.90), radius: max(2.0, p.fontSize * 0.095), y: 1.5))
            text.draw(label, at: .zero, anchor: .center)
        }
    }

    private func nova(at center: CGPoint, tint: RGBA, ice: RGBA, age: Double, unit: Double,
                      index: Int, fade: Double, ctx: inout GraphicsContext) {
        let decay = fade * 0.68 * (1 - smoothstep(0.04, 1.23, age))
        for k in 0..<3 {
            let local = clamp01((age - Double(k) * 0.10) / 1.07)
            guard local > 0 else { continue }
            let size = (7 + 95 * Ease.outCubic(local)) * unit
            var ring = ctx
            ring.translateBy(x: center.x, y: center.y)
            ring.rotate(by: .radians(Double(k) * .pi / 3.6 - 0.28))
            let path = Path(ellipseIn: CGRect(x: -size, y: -size * 0.43, width: size * 2, height: size * 0.86))
            ring.stroke(path, with: .conicGradient(Gradient(colors: [.clear, ice.alpha(decay * 0.69).color, .clear,
                tint.alpha(decay * 0.81).color, .clear]), center: .zero, angle: .radians(age * 1.7)),
                        lineWidth: 0.94 + decay * 0.9)
        }
        var scattered = Path(), sparkles = Path()
        for i in 0..<24 {
            let phase = Double(i) * 2.399963 + Double(index) * 1.77
            let speed = 0.48 + 0.48 * abs(sin(Double(i) * 1.89 + Double(index)))
            let reach = Ease.outCubic(age / 1.23) * speed * 108 * unit
            let p = center + CGPoint(x: cos(phase) * reach, y: sin(phase) * reach * 0.71)
            let q = center + (p - center) * (0.91 + 0.06 * sin(Double(i) * 7))
            let r = (i % 5 == 0 ? 2.15 : 0.86) * unit
            scattered.addLines([q, p])
            sparkles.addPath(Self.disc(at: p, radius: r))
        }
        ctx.stroke(scattered, with: .color(tint.alpha(decay * 0.61).color), lineWidth: max(0.61, unit * 0.87))
        ctx.fill(sparkles, with: .color(ice.mix(tint, 0.22).alpha(decay * 0.84).color))
    }

    /// Intro and instrumental gaps: three small stars breathing in turn.
    private func drawRest(t: Double, since: Double, until: Double, p: Prepared, env: StyleEnvironment, ctx: inout GraphicsContext) {
        // Fades in, and out before the next figure starts to appear (no cut when the rest ends).
        let fadeIn = smoothstep(since, since + 0.6, t) * (until.isFinite ? 1 - smoothstep(until - 0.35, until, t) : 1)
        let centre = CGPoint(x: env.canvas.width / 2, y: (env.canvas.height + env.topInset) / 2)
        let gap = 26 * max(p.unit, 0.4)
        for k in 0..<3 {
            let phase = env.reduceMotion ? 0.6 : 0.5 + 0.5 * sin((t * 1.4 - Double(k) * 0.33) * 2 * .pi)
            let r = (2 + 2.2 * phase) * max(p.unit, 0.5)
            let c = CGPoint(x: centre.x + Double(k - 1) * gap, y: centre.y + (k == 1 ? -gap * 0.35 : 0))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 3, y: c.y - r * 3, width: r * 6, height: r * 6)),
                     with: .radialGradient(Gradient(colors: [env.colors.highlight.alpha(0.35 * phase * fadeIn).color, .clear]),
                                           center: c, startRadius: 0, endRadius: r * 3))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.5, y: c.y - r * 0.5, width: r, height: r)),
                     with: .color(env.colors.text.alpha((0.4 + 0.6 * phase) * fadeIn).color))
        }
    }
}
