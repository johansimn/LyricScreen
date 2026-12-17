import SwiftUI
import AppKit

/// Constellation turns every lyric line into a living star chart. Each word is built from a
/// connected constellation of bright star nodes: before the word is sung its stars drift as a
/// loose cluster; on the sung beat they converge into crisp 5x7 constellation letters, links
/// draw between neighbouring stars, the word pops up LARGER with a springy overshoot and a nova
/// flare, and the finished figure drifts away as the next line condenses out of the sky.
///
/// Above every lyric line, a recognizable real constellation (Orion, Ursa Major, Cassiopeia,
/// Leo, Scorpius, Cygnus, Lyra and more) cycles across the night sky. A bright star-thread runs
/// from the constellation's terminal star down to the lyric words, so each line is born at the
/// end of its constellation. The scene behind the words is a layered night sky: parallax star
/// fields, a pre-rendered nebula and Milky Way dust plate, astrolabe rings and shooting stars.
/// Everything is a pure function of song time; geometry is built once in prepare().
struct ConstellationStyle: LyricStyle {
    struct Node: Sendable {
        let base: CGPoint
        let seed: Double
        let degree: Int
        let isJunction: Bool
    }
    struct Edge: Sendable {
        let a: Int
        let b: Int
        let delay: Double
    }
    struct WordFigure: Sendable {
        let word: LyricWord
        let center: CGPoint
        let cell: Double
        let cols: Int
        let rows: Int
        let nodes: [Node]
        let edges: [Edge]
        let width: Double
        let height: Double
    }
    struct Figure: Sendable {
        let start: Double
        let end: Double
        let words: [WordFigure]
        let drift: CGVector
    }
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

    struct Prepared: Sendable {
        let figures: [Figure]
        let stars: [SkyStar]
        let dustPlate: CGImage?
        let galaxyPlate: CGImage?
        let nebula: CGImage?
        let meteors: [Meteor]
        let unit: Double
        let starts: [Double]
        let schedule: PhoneKit.Schedule
        let rests: [(from: Double, to: Double)]
    }

    static let appearLead = 0.5
    static let flare = 0.62
    static let leave = 0.9
    static let flareFloor = exp(-5.2 * flare)
    static let cyclePeriod = 8.5

    // MARK: Preparation

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let unit = max(min(W / 1512, H / 560, Double(env.maxContentScale)), 0.18)
        let immersive = env.surface == .fullScreen
        var sky = SeededRandom(env.seed, 21)

        // Depth-layered background stars. The close layer drifts faster when the camera breathes.
        let starCount = (immersive ? 210 : 118) + (env.lowPower ? -26 : 0)
        var stars: [SkyStar] = []
        stars.reserveCapacity(starCount)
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
            let horizon = min(tl.duration, 3600)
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

        var figures: [Figure] = []
        var spans: [(Double, Double, Float)] = []
        var rests: [(from: Double, to: Double)] = []
        for (li, line) in tl.lines.enumerated() {
            var rng = SeededRandom(env.seed, UInt64(100 + li))
            let words = Self.timedWords(for: line)
            guard !words.isEmpty else { continue }
            let laidOut = Self.layoutLine(words, canvas: env.canvas, unit: unit, env: env)
            let lastEnd = words.last?.end ?? line.start
            var end = max(line.end, lastEnd + 0.34)
            if li + 1 == tl.lines.count, tl.duration > lastEnd {
                end = max((words.last?.start ?? line.start) + 0.3, min(end, tl.duration - Self.leave - 0.05))
            }
            figures.append(Figure(
                start: line.start,
                end: end,
                words: laidOut,
                drift: CGVector(dx: rng.range(-24, 24) * unit, dy: (li % 2 == 0 ? -34 : 34) * unit)
            ))
        }

        var previousEnd = -Double.infinity
        for f in figures {
            spans.append((f.start - Self.appearLead, f.start + 0.32, 60))
            for w in f.words {
                spans.append((w.word.start - 0.22, w.word.start + 0.78, 120))
                spans.append((w.word.start - 0.05, w.word.end + 0.28, 60))
            }
            spans.append((f.end - 0.06, f.end + Self.leave, 60))
            let restFrom = previousEnd == -.infinity ? 0 : previousEnd + Self.leave
            if f.start - Self.appearLead - restFrom > 1.0 {
                rests.append((restFrom, f.start - Self.appearLead))
                spans.append((restFrom, f.start - Self.appearLead, 24))
            }
            previousEnd = f.end
        }
        if let last = figures.last {
            rests.append((last.end + Self.leave, .infinity))
            spans.append((last.end + Self.leave, max(last.end + Self.leave + 1, tl.duration + 2), 24))
        }
        for m in meteors { spans.append((m.time, m.time + 1.2, 60)) }
        if !env.reduceMotion { spans.append((0, max(tl.duration, 0.1), immersive ? 30 : 24)) }
        // Rest windows should not be starved of their own gentle breathing animation.
        for r in rests where r.to.isFinite {
            spans.append((r.from, r.to, 24))
        }

        return Prepared(
            figures: figures,
            stars: stars,
            dustPlate: dust,
            galaxyPlate: galaxy,
            nebula: nebula,
            meteors: meteors,
            unit: unit,
            starts: figures.map { $0.start - Self.appearLead },
            schedule: PhoneKit.Schedule(spans),
            rests: rests
        )
    }

    private static func timedWords(for line: LyricLine) -> [LyricWord] {
        if !line.words.isEmpty { return line.words }
        let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        let parts = text.split(separator: " ").map(String.init)
        let span = max(line.end - line.start, 0.4)
        let step = span / Double(max(parts.count, 1))
        return parts.enumerated().map { i, part in
            LyricWord(text: part, start: line.start + step * Double(i), end: line.start + step * Double(i + 1))
        }
    }

    /// Shared 5×7 constellation alphabet. The bits are row-ordered, most significant bit on the left.
    private static func glyph(_ ch: Character) -> [UInt8] {
        switch ch {
        case "A": return [0b01110,0b10001,0b10001,0b11111,0b10001,0b10001,0b10001]
        case "B": return [0b11110,0b10001,0b10001,0b11110,0b10001,0b10001,0b11110]
        case "C": return [0b01110,0b10001,0b10000,0b10000,0b10000,0b10001,0b01110]
        case "D": return [0b11110,0b10001,0b10001,0b10001,0b10001,0b10001,0b11110]
        case "E": return [0b11111,0b10000,0b10000,0b11110,0b10000,0b10000,0b11111]
        case "F": return [0b11111,0b10000,0b10000,0b11110,0b10000,0b10000,0b10000]
        case "G": return [0b01110,0b10001,0b10000,0b10111,0b10001,0b10001,0b01111]
        case "H": return [0b10001,0b10001,0b10001,0b11111,0b10001,0b10001,0b10001]
        case "I": return [0b11111,0b00100,0b00100,0b00100,0b00100,0b00100,0b11111]
        case "J": return [0b00111,0b00010,0b00010,0b00010,0b10010,0b10010,0b01100]
        case "K": return [0b10001,0b10010,0b10100,0b11000,0b10100,0b10010,0b10001]
        case "L": return [0b10000,0b10000,0b10000,0b10000,0b10000,0b10000,0b11111]
        case "M": return [0b10001,0b11011,0b10101,0b10101,0b10001,0b10001,0b10001]
        case "N": return [0b10001,0b11001,0b10101,0b10011,0b10001,0b10001,0b10001]
        case "O": return [0b01110,0b10001,0b10001,0b10001,0b10001,0b10001,0b01110]
        case "P": return [0b11110,0b10001,0b10001,0b11110,0b10000,0b10000,0b10000]
        case "Q": return [0b01110,0b10001,0b10001,0b10001,0b10101,0b10010,0b01101]
        case "R": return [0b11110,0b10001,0b10001,0b11110,0b10100,0b10010,0b10001]
        case "S": return [0b01111,0b10000,0b10000,0b01110,0b00001,0b00001,0b11110]
        case "T": return [0b11111,0b00100,0b00100,0b00100,0b00100,0b00100,0b00100]
        case "U": return [0b10001,0b10001,0b10001,0b10001,0b10001,0b10001,0b01110]
        case "V": return [0b10001,0b10001,0b10001,0b10001,0b10001,0b01010,0b00100]
        case "W": return [0b10001,0b10001,0b10001,0b10101,0b10101,0b11011,0b10001]
        case "X": return [0b10001,0b10001,0b01010,0b00100,0b01010,0b10001,0b10001]
        case "Y": return [0b10001,0b10001,0b01010,0b00100,0b00100,0b00100,0b00100]
        case "Z": return [0b11111,0b00001,0b00010,0b00100,0b01000,0b10000,0b11111]
        case "0": return [0b01110,0b10001,0b10011,0b10101,0b11001,0b10001,0b01110]
        case "1": return [0b00100,0b01100,0b00100,0b00100,0b00100,0b00100,0b01110]
        case "2": return [0b01110,0b10001,0b00001,0b00010,0b00100,0b01000,0b11111]
        case "3": return [0b11110,0b00001,0b00001,0b01110,0b00001,0b00001,0b11110]
        case "4": return [0b00010,0b00110,0b01010,0b10010,0b11111,0b00010,0b00010]
        case "5": return [0b11111,0b10000,0b11110,0b00001,0b00001,0b10001,0b01110]
        case "6": return [0b00110,0b01000,0b10000,0b11110,0b10001,0b10001,0b01110]
        case "7": return [0b11111,0b00001,0b00010,0b00100,0b01000,0b01000,0b01000]
        case "8": return [0b01110,0b10001,0b10001,0b01110,0b10001,0b10001,0b01110]
        case "9": return [0b01110,0b10001,0b10001,0b01111,0b00001,0b00010,0b01100]
        case "'", "’": return [0b00100,0b00100,0b01000,0b00000,0b00000,0b00000,0b00000]
        case "-", "–", "—": return [0b00000,0b00000,0b00000,0b11111,0b00000,0b00000,0b00000]
        case ".", "·": return [0b00000,0b00000,0b00000,0b00000,0b00000,0b00110,0b00110]
        case ",": return [0b00000,0b00000,0b00000,0b00000,0b00110,0b00110,0b01100]
        case "!": return [0b00100,0b00100,0b00100,0b00100,0b00100,0b00000,0b00100]
        case "?": return [0b01110,0b10001,0b00001,0b00010,0b00100,0b00000,0b00100]
        case ":": return [0b00000,0b00110,0b00110,0b00000,0b00110,0b00110,0b00000]
        case ";": return [0b00000,0b00110,0b00110,0b00000,0b00110,0b00110,0b01100]
        case "&": return [0b01100,0b10010,0b10100,0b01000,0b10101,0b10010,0b01101]
        case "+": return [0b00000,0b00100,0b00100,0b11111,0b00100,0b00100,0b00000]
        case "/": return [0b00001,0b00010,0b00010,0b00100,0b01000,0b01000,0b10000]
        case "(", "[", "{": return [0b00010,0b00100,0b01000,0b01000,0b01000,0b00100,0b00010]
        case ")", "]", "}": return [0b01000,0b00100,0b00010,0b00010,0b00010,0b00100,0b01000]
        default: return [0b11111,0b10001,0b10001,0b10001,0b10001,0b10001,0b11111]
        }
    }

    private static func layoutLine(_ words: [LyricWord], canvas: CGSize, unit: Double, env: StyleEnvironment) -> [WordFigure] {
        let W = Double(canvas.width), H = Double(canvas.height)
        let maxW = W * 0.86
        let maxH = H * 0.40
        let chars = words.map { Array($0.text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()) }
        let widths = chars.map { max(0, $0.count * 6 - 1) }
        let longest = max(widths.max() ?? 1, 1)
        let baseCell = min(W / 32.0, H / 21.0) * max(0.75, Double(env.sizeScale))
        var cell = max(2.0, min(baseCell, maxW / Double(longest)))

        var placements: [(wordIndex: Int, row: Int, startCol: Int)] = []
        var rowCount = 1
        var rowWidths: [Int] = []
        while cell >= 2.0 {
            placements.removeAll(keepingCapacity: true)
            rowWidths.removeAll(keepingCapacity: true)
            let maxCols = max(1, Int(maxW / cell))
            var row = 0
            var col = 0
            var widest = 0
            for (i, wCols) in widths.enumerated() {
                if col > 0 && col + 2 + wCols > maxCols {
                    rowWidths.append(widest)
                    row += 1
                    col = 0
                    widest = 0
                }
                if col > 0 { col += 2 }
                placements.append((i, row, col))
                col += wCols
                widest = max(widest, col)
            }
            rowWidths.append(widest)
            rowCount = row + 1
            let totalH = Double(rowCount) * 8.0 * cell - cell
            let totalW = Double(rowWidths.max() ?? 1) * cell
            if rowCount <= 3, totalH <= maxH, totalW <= maxW + 0.5 { break }
            cell *= 0.92
        }

        let rowHeight = 8.0 * cell
        let blockH = Double(rowCount) * rowHeight - cell
        let topLimit = env.topInset + 18 + blockH / 2
        // Words sit at the lower tip/end of the real constellation hanging above them.
        let desiredY = Double(env.topInset) + (H - Double(env.topInset)) * 0.72
        let centerY = min(max(desiredY, topLimit), max(topLimit, H - 18 - blockH / 2))
        var figures: [WordFigure] = []
        for placement in placements {
            let i = placement.wordIndex
            let wordChars = chars[i]
            guard !wordChars.isEmpty else { continue }
            let colWidth = widths[i]
            let rowWidth = rowWidths[min(placement.row, max(rowWidths.count - 1, 0))]
            let rowLeft = W / 2 - Double(rowWidth) * cell / 2
            let originX = rowLeft + Double(placement.startCol) * cell
            let originY = centerY + (Double(placement.row) - Double(rowCount - 1) / 2) * rowHeight - 3.5 * cell

            // Build a local cell map so links connect neighbouring lit stars inside each character.
            var cells: [Int: (cg: CGPoint, row: Int, col: Int)] = [:]
            var globalCol = 0
            for ch in wordChars {
                let bitmap = glyph(ch)
                if ch != " " {
                    for (r, bits) in bitmap.enumerated() {
                        for c in 0..<5 where (bits & (1 << (4 - c))) != 0 {
                            let key = r * 1000 + globalCol + c
                            cells[key] = (CGPoint(x: originX + Double(globalCol + c) * cell,
                                                  y: originY + Double(r) * cell), r, globalCol + c)
                        }
                    }
                }
                globalCol += 6
            }
            let orderedKeys = cells.keys.sorted()
            var indexOf: [Int: Int] = [:]
            for (idx, key) in orderedKeys.enumerated() { indexOf[key] = idx }
            var edgeSet: Set<Int> = []
            var edges: [Edge] = []
            var degrees = Array(repeating: 0, count: orderedKeys.count)
            let directions = [(1, 0), (0, 1), (1, 1), (1, -1)]
            for key in orderedKeys {
                guard let cellInfo = cells[key], let aIndex = indexOf[key] else { continue }
                for (dc, dr) in directions {
                    let nKey = (cellInfo.row + dr) * 1000 + cellInfo.col + dc
                    guard let bIndex = indexOf[nKey] else { continue }
                    let lo = min(aIndex, bIndex), hi = max(aIndex, bIndex)
                    let edgeKey = lo * 10_000 + hi
                    guard !edgeSet.contains(edgeKey) else { continue }
                    edgeSet.insert(edgeKey)
                    let delay = Double(cellInfo.col + dc) / Double(max(colWidth, 1)) * 0.24
                    edges.append(Edge(a: aIndex, b: bIndex, delay: delay))
                    degrees[aIndex] += 1
                    degrees[bIndex] += 1
                }
            }
            var nodes: [Node] = []
            for (idx, key) in orderedKeys.enumerated() {
                guard let info = cells[key] else { continue }
                let deg = degrees[idx]
                let seed = Double((key &* 73 &+ i &* 17 &+ placement.row &* 31) % 997) / 997.0
                nodes.append(Node(base: info.cg, seed: seed, degree: deg, isJunction: deg != 2))
            }
            let wordWidth = Double(colWidth) * cell
            let wordCenter = CGPoint(x: originX + (wordWidth - cell) / 2, y: originY + 3 * cell)
            figures.append(WordFigure(
                word: words[i],
                center: wordCenter,
                cell: cell,
                cols: colWidth,
                rows: 7,
                nodes: nodes,
                edges: edges,
                width: wordWidth,
                height: 7 * cell
            ))
        }
        return figures
    }

    // MARK: Static sky plates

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

    // MARK: View

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        ZStack {
            if let nebula = p.nebula {
                Image(decorative: nebula, scale: 1).resizable().interpolation(.high).opacity(0.92)
            }
            Canvas { ctx, _ in
                drawSky(p, t: t, env: env, ctx: &ctx)
                drawConstellationCycle(p, t: t, env: env, ctx: &ctx)
                let current = PhoneKit.lastIndex(p.starts, atOrBefore: t)
                if current > 0 { draw(p.figures[current - 1], p: p, t: t, env: env, ctx: &ctx) }
                if current >= 0 { draw(p.figures[current], p: p, t: t, env: env, ctx: &ctx) }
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
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let u = p.unit
        let ice = RGBA(0.62, 0.85, 1.0)
        let rose = RGBA(1.0, 0.60, 0.82).mix(env.colors.highlight, 0.25)
        let white = RGBA(0.94, 0.98, 1.0)
        let reduce = env.reduceMotion
        let shift = reduce ? 0 : min(t, 3600)

        // Deep-space vignette and a faint blue-hot core behind the lyric constellation.
        let core = CGPoint(x: W * 0.5, y: H * 0.48)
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

        // Subtle astrolabe rings: an old star-chart instrument behind the words.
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

        // Parallax star fields: three depth planes drift at different speeds and twinkle independently.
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

    private func draw(_ f: Figure, p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let appear = smoothstep(f.start - Self.appearLead, f.start + 0.32, t)
        let gone = clamp01((t - f.end) / Self.leave)
        guard appear > 0, gone < 1 else { return }
        let fade = (1 - gone) * (1 - gone)
        let eased = Ease.inOutCubic(gone)
        let dx = f.drift.dx * eased, dy = f.drift.dy * eased
        let ice = RGBA(0.55, 0.82, 1.0)
        let accent = env.colors.highlight.mix(ice, 0.38)
        let white = RGBA(1, 1, 1)

        for (wi, wf) in f.words.enumerated() {
            let age = t - wf.word.start
            let nextStart = wi + 1 < f.words.count ? min(f.words[wi + 1].word.start, f.end) : f.end
            let ignite = smoothstep(-0.18, 0.26, age)
            let scatter = 1 - Ease.outCubic(clamp01((age + 0.22) / 0.52))
            let cur = smoothstep(-0.06, 0.10, age) * (1 - smoothstep(nextStart - 0.06, nextStart + 0.12, t))
            let flare = max(0, (exp(-max(age, 0) * 4.6) - Self.flareFloor) / (1 - Self.flareFloor))
            let cell = wf.cell
            let wordAppear = appear * (0.30 + 0.70 * ignite)
            guard wordAppear > 0.004 else { continue }

            // Pop: the constellation-word grows from small to a springy overshoot on ignition,
            // then stays larger and largest on the word currently being sung.
            let spring = env.reduceMotion ? 1.0 : Ease.spring(age + 0.10, response: 0.40, damping: 0.56)
            let popScale = env.reduceMotion
                ? (1.0 + 0.05 * cur)
                : min(1.34, max(0.42, 0.56 + 0.48 * spring) * (1 + 0.12 * cur + 0.10 * flare))
            let centerX = wf.center.x + dx
            let centerY = wf.center.y + dy

            func nodePoint(_ n: Int) -> CGPoint {
                let node = wf.nodes[n]
                let angle = node.seed * .pi * 2 + Double(wi) * 0.71
                let float = (0.55 + 0.8 * sin(t * 0.55 + node.seed * 12.0)) * scatter * cell * 2.4
                let lx = node.base.x + cos(angle) * float - wf.center.x
                let ly = node.base.y + sin(angle) * float * 0.72 - wf.center.y
                return CGPoint(x: centerX + lx * popScale, y: centerY + ly * popScale)
            }

            // Links: each segment grows from its first star once the word has ignited.
            if !wf.edges.isEmpty {
                var activeEdges: [Edge] = []
                for edge in wf.edges {
                    let q = clamp01((t - (wf.word.start + 0.05 + edge.delay)) / 0.34)
                    if q > 0 { activeEdges.append(edge) }
                }
                if !activeEdges.isEmpty {
                    ctx.drawLayer { glow in
                        glow.blendMode = .plusLighter
                        glow.addFilter(.blur(radius: max(1.6, cell * 0.30)))
                        for edge in activeEdges {
                            let a = nodePoint(edge.a), b = nodePoint(edge.b)
                            let q = Ease.outCubic(clamp01((t - (wf.word.start + 0.05 + edge.delay)) / 0.34))
                            let tip = CGPoint(x: a.x + (b.x - a.x) * q, y: a.y + (b.y - a.y) * q)
                            var path = Path(); path.move(to: a); path.addLine(to: tip)
                            glow.stroke(path, with: .color(accent.alpha(0.32 * wordAppear * fade * (0.55 + 0.45 * cur)).color),
                                        style: StrokeStyle(lineWidth: max(1.0, cell * 0.24), lineCap: .round))
                        }
                    }
                    for edge in activeEdges {
                        let a = nodePoint(edge.a), b = nodePoint(edge.b)
                        let q = Ease.outCubic(clamp01((t - (wf.word.start + 0.05 + edge.delay)) / 0.34))
                        let tip = CGPoint(x: a.x + (b.x - a.x) * q, y: a.y + (b.y - a.y) * q)
                        var path = Path(); path.move(to: a); path.addLine(to: tip)
                        ctx.stroke(path,
                                   with: .linearGradient(Gradient(colors: [ice.alpha(0.55 * wordAppear * fade).color,
                                                                           accent.alpha((0.72 + 0.24 * cur) * wordAppear * fade).color]),
                                                         startPoint: a, endPoint: tip),
                                   style: StrokeStyle(lineWidth: max(0.62, cell * 0.105), lineCap: .round))
                        if q < 1, !env.reduceMotion {
                            let r = max(1.2, cell * 0.22 * sin(q * .pi))
                            ctx.fill(Path(ellipseIn: CGRect(x: tip.x - r, y: tip.y - r, width: r * 2, height: r * 2)),
                                     with: .color(white.alpha(0.85 * sin(q * .pi) * fade).color))
                        }
                    }
                }
            }

            // Stars: junctions flare bigger, the active word glows with a warm halo.
            for (ni, node) in wf.nodes.enumerated() {
                let c = nodePoint(ni)
                let delay = Double((node.base.x - wf.center.x) / max(wf.width, 1) + 0.5) * 0.16
                let lit = smoothstep(-0.14 + delay, 0.20 + delay, age)
                let twinkle = env.reduceMotion ? 0.86 : 0.80 + 0.20 * sin(t * 1.9 + node.seed * 9.0 + Double(wi))
                let junction = node.isJunction
                let baseR = (junction ? 0.185 : 0.112) * cell * popScale * (0.84 + 0.22 * (node.seed - 0.5) * 2)
                let r = baseR * (0.72 + 0.46 * lit) * (0.90 + 0.28 * cur) * twinkle
                let tint = env.colors.text.mix(accent, 0.35 + 0.4 * cur).mix(white, 0.25)
                let alpha = wordAppear * fade * (0.52 + 0.48 * lit)
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                         with: .color(tint.alpha(min(1, alpha)).color))
                let glowR = r * (3.0 + 2.2 * lit + 1.4 * cur + 1.6 * flare)
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - glowR, y: c.y - glowR, width: glowR * 2, height: glowR * 2)),
                         with: .radialGradient(Gradient(colors: [accent.alpha(0.40 * alpha * (0.55 + 0.45 * cur)).color,
                                                                  ice.alpha(0.10 * alpha).color, .clear]),
                                               center: c, startRadius: 0, endRadius: glowR))
                if junction || (cur > 0.25 && ni % 3 == 0) {
                    let arm = max(2.2, r * (2.6 + 2.8 * flare + 1.2 * cur))
                    var cross = Path()
                    cross.move(to: CGPoint(x: c.x - arm, y: c.y)); cross.addLine(to: CGPoint(x: c.x + arm, y: c.y))
                    cross.move(to: CGPoint(x: c.x, y: c.y - arm)); cross.addLine(to: CGPoint(x: c.x, y: c.y + arm))
                    ctx.stroke(cross, with: .color(tint.alpha(0.58 * alpha).color),
                               style: StrokeStyle(lineWidth: max(0.5, cell * 0.055), lineCap: .round))
                }
            }

            // Active word: an astrolabe orbit around the word plus a nova ring at its centre.
            if cur > 0.01 && !env.reduceMotion {
                let orbit = max(wf.width * 0.62, wf.height * 0.72) * popScale
                ctx.drawLayer { layer in
                    layer.translateBy(x: centerX, y: centerY)
                    layer.rotate(by: .radians(-0.24 + 0.07 * sin(t * 0.8 + Double(wi))))
                    layer.stroke(Path(ellipseIn: CGRect(x: -orbit, y: -orbit * 0.46, width: orbit * 2, height: orbit * 0.92)),
                                 with: .color(accent.alpha(cur * fade * 0.34).color),
                                 style: StrokeStyle(lineWidth: max(0.6, cell * 0.10), dash: [cell * 0.8, cell * 1.7]))
                    for k in 0..<2 {
                        let angle = t * (k == 0 ? 0.82 : -0.58) + Double(wi * 2 + k) * 2.1
                        let q = CGPoint(x: cos(angle) * orbit * 1.24, y: sin(angle) * orbit * 0.46)
                        let dotR = max(1.2, cell * 0.24)
                        layer.fill(Path(ellipseIn: CGRect(x: q.x - dotR, y: q.y - dotR, width: dotR * 2, height: dotR * 2)),
                                   with: .color(white.mix(ice, 0.35).alpha(cur * fade * 0.94).color))
                    }
                }
                let novaR = max(wf.width, wf.height) * (0.42 + 0.30 * flare) * popScale
                ctx.drawLayer { layer in
                    layer.translateBy(x: centerX, y: centerY)
                    layer.rotate(by: .radians(0.22))
                    layer.stroke(Path(ellipseIn: CGRect(x: -novaR, y: -novaR * 0.54, width: novaR * 2, height: novaR * 1.08)),
                                 with: .conicGradient(Gradient(colors: [.clear, ice.alpha(0.60 * cur * fade).color, .clear,
                                                                         accent.alpha(0.72 * cur * fade).color, .clear]),
                                                      center: .zero, angle: .radians(t * 0.35)),
                                 lineWidth: max(1.0, cell * 0.16))
                }
            }

            // Ignition sparks scatter outward from the word's alpha star when it is sung.
            if !env.reduceMotion, age >= 0, age < Self.flare {
                let a = clamp01(age / Self.flare)
                let decay = (1 - a) * (1 - a) * fade
                let reach = Ease.outCubic(a) * max(wf.width * 0.62, wf.height * 1.2) * popScale
                for k in 0..<18 {
                    let phase = Double(k) * 2.399963 + Double(wi) * 1.3
                    let speed = 0.55 + 0.45 * abs(sin(Double(k) * 1.7 + Double(wi)))
                    let rr = reach * speed
                    let p0 = CGPoint(x: centerX + cos(phase) * rr,
                                     y: centerY + sin(phase) * rr * 0.72)
                    let pr = (k % 4 == 0 ? 0.18 : 0.085) * cell
                    ctx.fill(Path(ellipseIn: CGRect(x: p0.x - pr, y: p0.y - pr, width: pr * 2, height: pr * 2)),
                             with: .color(white.mix(accent, 0.36).alpha(decay).color))
                }
            }
        }
    }


    // MARK: - Real constellations above the words

    private func drawConstellationCycle(_ p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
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
        let cross = env.reduceMotion ? 1.0 : smoothstep(0.0, 1.05, local)
        let energy = env.reduceMotion ? 0.0 : 0.55 + 0.45 * sin(t * 2.2)

        let center = CGPoint(x: W * 0.5, y: top + availH * 0.29)
        let radius = min(W * 0.36, availH * 0.28)
        let baseRot = -0.16 + 0.025 * sin(t * 0.06)

        // Departing figure fades while the incoming one traces in on top.
        if cross < 0.999 {
            drawRealConstellation(Self.catalog[previousIndex], index: previousIndex, center: center,
                                  radius: radius, rotation: baseRot - 0.04 - cross * 0.03,
                                  alpha: (1 - cross) * 0.82, edgeProgress: 1, t: t,
                                  energy: energy, unit: u, env: env, ctx: &ctx)
        }
        let edgeDraw = smoothstep(0.12, 2.3, local)
        drawRealConstellation(Self.catalog[index], index: index, center: center,
                              radius: radius, rotation: baseRot + (1 - cross) * 0.04,
                              alpha: cross, edgeProgress: edgeDraw, t: t,
                              energy: energy, unit: u, env: env, ctx: &ctx)

        // Terminal star: the lowest star of the current figure. A bright star-thread runs
        // from that end of the constellation down to the lyric words below.
        guard cross > 0.01 else { return }
        let c = Self.catalog[index]
        guard c.stars.count > 1 else { return }
        let cr = cos(baseRot), sr = sin(baseRot)
        let squash = 0.60
        var terminal = CGPoint(x: center.x, y: center.y)
        var bestY = -Double.infinity
        for star in c.stars {
            let x = star.x * radius
            let y = star.y * radius * squash
            let pt = CGPoint(x: center.x + x * cr - y * sr, y: center.y + x * sr + y * cr)
            if Double(pt.y) > bestY { bestY = Double(pt.y); terminal = pt }
        }
        // End the star-thread just above the actual words of the line being sung.
        let current = PhoneKit.lastIndex(p.starts, atOrBefore: t)
        var wordTop: Double?
        if current >= 0, p.figures.indices.contains(current) {
            for wf in p.figures[current].words {
                for node in wf.nodes {
                    wordTop = min(wordTop ?? .infinity, Double(node.base.y) - 5 * u)
                }
            }
        }
        let lyricY = top + availH * 0.72
        let targetY = max(Double(terminal.y) + 24 * u, min((wordTop ?? (lyricY - 54 * u)) - 8 * u, H - 12 * u))
        let target = CGPoint(x: W * 0.5, y: targetY)
        let accent = env.colors.highlight.mix(RGBA(0.62, 0.86, 1.0), 0.40)
        let white = RGBA(0.96, 0.98, 1.0)
        let mid = CGPoint(x: (terminal.x + target.x) * 0.5 + 12 * u * sin(t * 0.7),
                          y: (terminal.y + target.y) * 0.5)
        var thread = Path()
        thread.move(to: terminal)
        thread.addQuadCurve(to: target, control: mid)
        ctx.drawLayer { layer in
            layer.blendMode = .plusLighter
            layer.addFilter(.blur(radius: max(2.0, 4.0 * u)))
            layer.stroke(thread, with: .color(accent.alpha(0.32 * cross).color),
                         style: StrokeStyle(lineWidth: max(1.6, 2.6 * u), lineCap: .round))
        }
        ctx.stroke(thread, with: .linearGradient(
            Gradient(colors: [white.alpha(0.78 * cross).color, accent.alpha(0.60 * cross).color]),
            startPoint: terminal, endPoint: target),
                   style: StrokeStyle(lineWidth: max(0.8, 1.35 * u), lineCap: .round, dash: [u * 3.0, u * 5.0]))
        if !env.reduceMotion {
            let bead = clamp01((t * 0.24).truncatingRemainder(dividingBy: 1))
            let inv = 1 - bead
            let bx = inv * inv * terminal.x + 2 * inv * bead * mid.x + bead * bead * target.x
            let by = inv * inv * terminal.y + 2 * inv * bead * mid.y + bead * bead * target.y
            let br = max(1.8, 3.0 * u)
            ctx.fill(Path(ellipseIn: CGRect(x: bx - br, y: by - br, width: br * 2, height: br * 2)),
                     with: .radialGradient(Gradient(colors: [white.alpha(0.95 * cross).color, accent.alpha(0.35 * cross).color, .clear]),
                                           center: CGPoint(x: bx, y: by), startRadius: 0, endRadius: br * 2.4))
        }
        let tipR = max(1.6, 2.6 * u)
        ctx.fill(Path(ellipseIn: CGRect(x: target.x - tipR, y: target.y - tipR, width: tipR * 2, height: tipR * 2)),
                 with: .color(white.alpha(0.85 * cross).color))

        // Atlas label: real constellation name and meaning.
        let labelAlpha = 0.86 * cross
        let accentText = env.colors.highlight.mix(RGBA(0.62, 0.86, 1.0), 0.48)
        let labelY = top + max(16 * u, 12) + 6 * u
        let nameFont = LabelKit.font(size: max(9.5, 12.4 * u), weight: .semibold, design: .monospaced)
        LabelKit.draw(&ctx, "\(c.name)  ·  \(c.subtitle)", font: nameFont, tracking: 2.0 * u,
                      color: RGBA(0.90, 0.95, 1.0, labelAlpha), at: CGPoint(x: W * 0.5, y: labelY), anchor: .center)
        let subFont = LabelKit.font(size: max(7, 8.6 * u), weight: .medium, design: .monospaced)
        LabelKit.draw(&ctx, String(format: "%02d / %02d", index + 1, count), font: subFont, tracking: 1.5 * u,
                      color: accentText.alpha(labelAlpha * 0.76), at: CGPoint(x: W * 0.5, y: labelY + 14 * u), anchor: .center)
    }

    private func drawRealConstellation(_ c: Constellation, index: Int, center: CGPoint, radius: Double,
                                       rotation: Double, alpha: Double, edgeProgress: Double, t: Double,
                                       energy: Double, unit u: Double, env: StyleEnvironment,
                                       ctx: inout GraphicsContext) {
        guard alpha > 0.004, c.stars.count > 1 else { return }
        let reduce = env.reduceMotion
        let cr = cos(rotation), sr = sin(rotation)
        let ySquash = 0.60
        let accentBase = RGBA.hsv(c.hue, 0.52, 1.0).mix(env.colors.highlight, 0.34)
        let ice = RGBA(0.62, 0.86, 1.0)
        let white = RGBA(0.96, 0.98, 1.0)
        let fieldCount = env.lowPower ? 10 : 20
        var fieldFaint = Path()
        var fieldMid = Path()
        for i in 0..<fieldCount {
            let (a, b, d) = hash3(i, index + 1, 617, 0xC0FFEE)
            let ang = a * 2 * .pi
            let dist = (0.28 + 0.95 * sqrt(b)) * radius
            let fx = center.x + cos(ang) * dist
            let fy = center.y + sin(ang) * dist * ySquash * 0.88
            let r = (0.36 + 1.0 * d * d) * max(u, 0.55)
            let rect = CGRect(x: fx - r, y: fy - r, width: r * 2, height: r * 2)
            if d > 0.66 { fieldMid.addEllipse(in: rect) } else { fieldFaint.addEllipse(in: rect) }
        }
        ctx.fill(fieldFaint, with: .color(ice.alpha(0.16 * alpha).color))
        ctx.fill(fieldMid, with: .color(accentBase.mix(white, 0.35).alpha(0.28 * alpha).color))

        func point(_ i: Int) -> CGPoint {
            let s = c.stars[i]
            let x = s.x * radius
            let y = s.y * radius * ySquash
            return CGPoint(x: center.x + x * cr - y * sr, y: center.y + x * sr + y * cr)
        }
        let points = c.stars.indices.map(point)
        let edgeCount = max(c.edges.count, 1)
        var activeEdges: [(CGPoint, CGPoint, CGFloat)] = []
        activeEdges.reserveCapacity(c.edges.count)
        for (ei, e) in c.edges.enumerated() {
            guard e.a < points.count, e.b < points.count else { continue }
            let delay = 0.12 + Double(ei) / Double(edgeCount) * 1.30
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
                glow.addFilter(.blur(radius: max(1.8, 3.4 * u)))
                for (a, b, q) in activeEdges {
                    var path = Path(); path.move(to: a); path.addLine(to: b)
                    glow.stroke(path, with: .color(accentBase.alpha(min(1, 0.28 * alpha * (0.78 + 0.22 * q) * (1 + 0.24 * energy))).color),
                                style: StrokeStyle(lineWidth: max(1.3, 2.3 * u), lineCap: .round))
                }
            }
            for (a, b, q) in activeEdges {
                var path = Path(); path.move(to: a); path.addLine(to: b)
                ctx.stroke(path, with: .linearGradient(
                    Gradient(colors: [ice.alpha(0.68 * alpha).color,
                                      accentBase.mix(white, 0.22).alpha(min(1, (0.94 + 0.08 * energy) * alpha * q)).color]),
                    startPoint: a, endPoint: b),
                           style: StrokeStyle(lineWidth: max(0.62, 1.15 * u), lineCap: .round))
                if q < 0.999, !reduce {
                    let r = max(1.2, 2.2 * u) * sin(q * .pi)
                    ctx.fill(Path(ellipseIn: CGRect(x: b.x - r, y: b.y - r, width: r * 2, height: r * 2)),
                             with: .color(white.alpha(0.88 * alpha).color))
                }
            }
        }
        for (si, star) in c.stars.enumerated() {
            let pt = points[si]
            let bright = pow(1 - min(max(star.mag, 0), 1), 1.55)
            let seed = Double(si) * 1.618 + Double(index) * 2.37
            let tw = reduce ? 0.86 : 0.78 + 0.22 * sin(t * (1.2 + 0.9 * bright) + seed * 5.1)
            let lit = smoothstep(0.12 + Double(si) / Double(max(c.stars.count, 1)) * 0.75, 1.2, edgeProgress * 2.4)
            let appear = 0.28 + 0.72 * lit
            let r = (1.0 + 3.9 * bright) * max(u, 0.68) * (0.78 + 0.30 * tw) * (0.80 + 0.22 * appear)
            let tint = ice.mix(accentBase, 0.34)
            let a = alpha * appear * (0.72 + 0.28 * bright) * (1 + 0.14 * energy)
            let haloR = r * (4.2 + 3.2 * bright + 1.6 * energy)
            ctx.fill(Path(ellipseIn: CGRect(x: pt.x - haloR, y: pt.y - haloR, width: haloR * 2, height: haloR * 2)),
                     with: .radialGradient(Gradient(colors: [tint.alpha(0.34 * a).color,
                                                             accentBase.alpha(0.12 * a).color, .clear]),
                                           center: pt, startRadius: 0, endRadius: haloR))
            let core = Path(ellipseIn: CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2))
            ctx.fill(core, with: .color(white.mix(tint, 0.20 + 0.15 * (1 - bright)).alpha(min(1, a * 1.15)).color))
            if bright > 0.42 {
                let arm = r * (3.0 + 4.2 * bright + 1.4 * energy * (0.4 + 0.6 * tw))
                var cross = Path()
                cross.move(to: CGPoint(x: pt.x - arm, y: pt.y)); cross.addLine(to: CGPoint(x: pt.x + arm, y: pt.y))
                cross.move(to: CGPoint(x: pt.x, y: pt.y - arm)); cross.addLine(to: CGPoint(x: pt.x, y: pt.y + arm))
                ctx.stroke(cross, with: .linearGradient(
                    Gradient(colors: [.clear, white.mix(tint, 0.25).alpha(0.58 * a).color, .clear]),
                    startPoint: CGPoint(x: pt.x - arm, y: pt.y), endPoint: CGPoint(x: pt.x + arm, y: pt.y)),
                           style: StrokeStyle(lineWidth: max(0.5, 0.85 * u), lineCap: .round))
                var vertical = Path()
                vertical.move(to: CGPoint(x: pt.x, y: pt.y - arm * 0.82)); vertical.addLine(to: CGPoint(x: pt.x, y: pt.y + arm * 0.82))
                ctx.stroke(vertical, with: .linearGradient(
                    Gradient(colors: [.clear, white.mix(tint, 0.30).alpha(0.48 * a).color, .clear]),
                    startPoint: CGPoint(x: pt.x, y: pt.y - arm * 0.82), endPoint: CGPoint(x: pt.x, y: pt.y + arm * 0.82)),
                           style: StrokeStyle(lineWidth: max(0.45, 0.72 * u), lineCap: .round))
            }
        }
    }

    // MARK: - Lyrics

    /// Intro and instrumental gaps: three small stars breathing in turn, joined by a faint thread.
    private func drawRest(t: Double, since: Double, until: Double, p: Prepared, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let fadeIn = smoothstep(since, since + 0.6, t) * (until.isFinite ? 1 - smoothstep(until - 0.35, until, t) : 1)
        let center = CGPoint(x: Double(env.canvas.width) / 2, y: Double(env.canvas.height) / 2)
        let gap = 30 * max(p.unit, 0.45)
        var points: [CGPoint] = []
        for k in 0..<3 {
            let phase = env.reduceMotion ? 0.62 : 0.5 + 0.5 * sin((t * 1.3 - Double(k) * 0.3) * 2 * .pi)
            let r = (2 + 2.2 * phase) * max(p.unit, 0.5)
            let c = CGPoint(x: center.x + Double(k - 1) * gap, y: center.y + (k == 1 ? -gap * 0.34 : 0))
            points.append(c)
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 3.2, y: c.y - r * 3.2, width: r * 6.4, height: r * 6.4)),
                     with: .radialGradient(Gradient(colors: [env.colors.highlight.alpha(0.34 * phase * fadeIn).color, .clear]),
                                           center: c, startRadius: 0, endRadius: r * 3.2))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.6, y: c.y - r * 0.6, width: r * 1.2, height: r * 1.2)),
                     with: .color(env.colors.text.alpha((0.42 + 0.58 * phase) * fadeIn).color))
        }
        if let first = points.first, let last = points.last {
            var thread = Path(); thread.move(to: first); thread.addLine(to: points[1]); thread.addLine(to: last)
            ctx.stroke(thread, with: .color(env.colors.highlight.alpha(0.18 * fadeIn).color),
                       style: StrokeStyle(lineWidth: max(0.5, p.unit * 0.55), dash: [p.unit * 1.1, p.unit * 4.2]))
        }
    }
}
