import SwiftUI
import AppKit

/// Construction: a twilight construction site where each lyric word is built from a cluster of
/// rising towers. A 5x7 architectural window font lights the facade windows in the exact shape of
/// the letters as each word is sung. Blueprint lines, lattice cranes, scaffolding, dust and
/// warning beacons give the scene depth without ever competing with the words.
///
/// Pure function of song time: the skyline layout, backing towers, glyph masks and particles are
/// built once in `prepare`; spring rises, window ignition, crane sway and exit fades are all
/// closed-form in `t`.
struct ConstructionStyle: LyricStyle {
    struct TowerSpec: Sendable {
        let c0: Int
        let c1: Int
        let top: Double          // unrisen top, canvas coordinates
        let phase: Double
        let beacon: Bool
        let antenna: Double
    }

    struct WordPlan: Sendable {
        let text: String
        let start: Double
        let end: Double
        let cols: Int
        let rows: Int
        let bits: [Bool]         // row-major, cols * rows
        let x: Double            // left edge of the glyph grid
        let gridTop: Double
        let baseline: Double
        let cell: Double
        let riseStart: Double
        let seed: UInt64
        let towers: [TowerSpec]
    }

    struct LinePlan: Sendable {
        let index: Int
        let start: Double
        let end: Double
        let enter: Double
        let exit: Double
        let words: [WordPlan]
        let seed: UInt64
    }

    struct AmbientTower: Sendable {
        let x: Double
        let width: Double
        let top: Double
        let columns: Int
        let rows: Int
        let seed: UInt64
        let beacon: Bool
    }

    struct CraneSpec: Sendable {
        let baseX: Double
        let baseY: Double
        let mastHeight: Double
        let jib: Double
        let direction: Double    // -1 left, +1 right
        let phase: Double
        let hookDrop: Double
    }

    struct Speck: Sendable {
        let x: Double
        let y: Double
        let size: Double
        let speed: Double
        let phase: Double
        let warm: Bool
    }

    struct Prepared: Sendable {
        let lines: [LinePlan]
        let ambient: [AmbientTower]
        let cranes: [CraneSpec]
        let specks: [Speck]
        let events: [Double]
        let starts: [Double]
        let unit: Double
        let cell: Double
        let width: Double
        let height: Double
    }

    static let riseLead = 0.95
    static let exitTime = 0.78

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let unit = max(min(W / 1512, H / 560, Double(env.maxContentScale)), 0.17)
        let immersive = env.surface == .fullScreen
        let baseCell = max(7.5, min(24, 17.5 * unit * Double(env.sizeScale)))

        // Choose the largest cell size that fits each line in at most two rows and within the
        // canvas height. Longer lines wrap instead of shrinking into unreadably small windows.
        var lineCells: [Double] = []
        for line in tl.lines {
            let widths = line.words.map { ConstructionGlyph.columnCount(for: $0.text) }
            guard !widths.isEmpty else { lineCells.append(baseCell); continue }
            func rowCount(_ cell: Double) -> Int {
                let maxCols = max(8, Int((W * 0.86 / max(cell, 1)).rounded(.down)))
                var rows = 1, used = 0
                for cols in widths {
                    let gap = used == 0 ? 0 : 4
                    if used > 0, used + gap + cols > maxCols { rows += 1; used = cols }
                    else { used += gap + cols }
                }
                return rows
            }
            var chosen = baseCell
            while chosen > 4.25 {
                let rows = rowCount(chosen)
                if rows <= 2, Double(rows) * chosen * 9.1 <= H * 0.88 { break }
                chosen -= 0.25
            }
            lineCells.append(max(4.0, chosen))
        }

        var lines: [LinePlan] = []
        var events: [Double] = []
        var starts: [Double] = []
        for (li, line) in tl.lines.enumerated() {
            let cell = lineCells[li]
            let maxCols = max(12, Int((W * 0.86 / max(cell, 1)).rounded(.down)))
            let wordCols = line.words.map { ConstructionGlyph.columnCount(for: $0.text) }
            var packed: [[Int]] = [[]]
            var used = 0
            for (wi, cols) in wordCols.enumerated() {
                let gap = packed[packed.count - 1].isEmpty ? 0 : 4
                if used + gap + cols > maxCols, !packed[packed.count - 1].isEmpty {
                    packed.append([wi]); used = cols
                } else {
                    packed[packed.count - 1].append(wi); used += gap + cols
                }
            }
            let rows = packed.count
            let slot = cell * 9.1
            let blockH = Double(rows) * slot
            let centerY = H * 0.5 + Double(env.topInset) * 0.06
            let blockTop = centerY - blockH * 0.5 + cell * 0.25
            let nextStart = li + 1 < tl.lines.count ? tl.lines[li + 1].start : nil
            let lastEnd = line.words.last?.end ?? line.start
            let lineEnd: Double
            if let nextStart {
                lineEnd = max(line.start + 1.4, min(line.end, nextStart - 0.55))
            } else {
                lineEnd = max(lastEnd + 0.9, min(line.end, tl.duration - 0.45))
            }
            let enter = line.start - Self.riseLead
            let exit = max(lineEnd, line.start + 0.6)
            var words: [WordPlan] = []
            for (rowIndex, rowWords) in packed.enumerated() {
                let totalCols = rowWords.reduce(0) { $0 + wordCols[$1] } + 4 * max(rowWords.count - 1, 0)
                var x = W * 0.5 - Double(totalCols) * cell * 0.5
                let gridTop = blockTop + Double(rowIndex) * slot
                let baseline = gridTop + cell * 7.28
                for (wordIndex, wi) in rowWords.enumerated() {
                    let word = line.words[wi]
                    let cols = wordCols[wi]
                    var rng = SeededRandom(env.seed, UInt64(li * 131 + wi * 17 + 7))
                    let bits = ConstructionGlyph.bits(for: word.text)
                    var towers: [TowerSpec] = []
                    var c0 = 0
                    while c0 < cols {
                        let c1 = min(cols, c0 + 2)
                        let topLift = cell * rng.range(0.28, 0.88)
                        let hasBeacon = rng.unit() < 0.42
                        let antenna = rng.unit() < 0.28 ? cell * rng.range(0.55, 1.35) : 0
                        towers.append(TowerSpec(c0: c0, c1: c1, top: gridTop - topLift,
                                                phase: rng.range(0, 6.28), beacon: hasBeacon, antenna: antenna))
                        c0 += 2
                    }
                    let lead = wordIndex == 0 ? enter + 0.08 : word.start - 0.78
                    let riseStart = min(lead, max(enter + 0.02, word.start - 0.72))
                    words.append(WordPlan(text: word.text, start: word.start, end: word.end,
                                          cols: cols, rows: 7, bits: bits, x: x, gridTop: gridTop,
                                          baseline: baseline, cell: cell, riseStart: riseStart,
                                          seed: env.seed &+ UInt64(li * 977 + wi * 43 + 11),
                                          towers: towers))
                    x += Double(cols + 4) * cell
                }
            }
            lines.append(LinePlan(index: li, start: line.start, end: lineEnd, enter: enter, exit: exit,
                                  words: words, seed: env.seed &+ UInt64(li + 1)))
            starts.append(enter)
            events.append(enter)
            events.append(exit)
            for w in line.words {
                events.append(w.start - 0.1)
                events.append(w.end)
            }
        }
        starts.sort()

        // Distant skyline: low-contrast silhouettes along the horizon, with tiny warm windows.
        var rand = SeededRandom(env.seed, 0x434F4E53)
        let horizon = H * 0.86
        let ambientCount = immersive ? 21 : (env.surface == .preview ? 10 : 15)
        var ambient: [AmbientTower] = []
        for i in 0..<ambientCount {
            let x = W * (Double(i) + rand.range(-0.32, 0.32)) / Double(ambientCount)
            let width = W / Double(ambientCount) * rand.range(0.62, 1.16)
            let h = (immersive ? 150 : 82) * unit * rand.range(0.34, 1.0)
            ambient.append(AmbientTower(x: x, width: width, top: horizon - h,
                                        columns: max(2, Int(width / (13 * unit))),
                                        rows: max(2, Int(h / (17 * unit))),
                                        seed: rand.next(), beacon: i % 4 == 0))
        }

        // Two lattice cranes flank the build, far enough out not to obscure the words.
        let craneBaseY = min(H - 18 * unit, horizon + H * 0.018)
        let cranes = [
            CraneSpec(baseX: W * 0.095, baseY: craneBaseY, mastHeight: min(H * 0.48, 276 * unit),
                      jib: min(W * 0.25, 332 * unit), direction: 1, phase: 0.4, hookDrop: min(H * 0.25, 118 * unit)),
            CraneSpec(baseX: W * 0.905, baseY: craneBaseY, mastHeight: min(H * 0.40, 224 * unit),
                      jib: min(W * 0.22, 292 * unit), direction: -1, phase: 2.1, hookDrop: min(H * 0.21, 98 * unit)),
        ]

        // Rising dust and weld sparks. Reduced on battery and when motion is reduced.
        let speckCount = env.reduceMotion ? 0 : (env.lowPower ? 22 : (immersive ? 92 : (env.surface == .preview ? 16 : 48)))
        var specks: [Speck] = []
        for _ in 0..<speckCount {
            specks.append(Speck(x: rand.range(0, W), y: rand.range(H * 0.14, H * 0.9),
                                size: rand.range(0.65, 2.3) * max(unit, 0.55),
                                speed: rand.range(0.18, 0.92), phase: rand.range(0, 6.28),
                                warm: rand.unit() < 0.42))
        }

        return Prepared(lines: lines, ambient: ambient, cranes: cranes, specks: specks,
                        events: events.sorted(), starts: starts, unit: unit, cell: baseCell,
                        width: W, height: H)
    }

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas { ctx, _ in
            drawBackground(p, t: t, env: env, ctx: &ctx)
            drawCranes(p, t: t, env: env, ctx: &ctx)
            let current = Self.lastIndex(p.starts, atOrBefore: t)
            if current > 0 { drawLine(p.lines[current - 1], previous: true, p: p, t: t, env: env, ctx: &ctx) }
            if current >= 0 { drawLine(p.lines[current], previous: false, p: p, t: t, env: env, ctx: &ctx) }
            drawForeground(p, t: t, env: env, ctx: &ctx)
        }
        .clipped()
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        // 120 fps while towers rise, windows ignite or a line hands over; 30 fps for crane/dust
        // ambience; sleep between lines.
        let i = Self.lowerBound(p.events, t - 1.05)
        if i < p.events.count, p.events[i] <= t + 0.55 { return .animating(fps: 120) }
        let visible = p.lines.contains { t >= $0.enter && t < $0.exit + Self.exitTime }
        if visible && !env.reduceMotion { return .animating(fps: 30) }
        return .idle(until: i < p.events.count ? p.events[i] : nil)
    }

    // MARK: - Time helpers

    private static func lastIndex(_ a: [Double], atOrBefore x: Double) -> Int {
        var lo = 0, hi = a.count
        while lo < hi { let m = (lo + hi) / 2; if a[m] <= x { lo = m + 1 } else { hi = m } }
        return lo - 1
    }

    private static func lowerBound(_ a: [Double], _ x: Double) -> Int {
        var lo = 0, hi = a.count
        while lo < hi { let m = (lo + hi) / 2; if a[m] < x { lo = m + 1 } else { hi = m } }
        return lo
    }

    private static func hash01(_ seed: UInt64, _ salt: UInt64) -> Double {
        var z = seed &+ salt &* 0x9E3779B97F4A7C15
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        z = z ^ (z >> 31)
        return Double(z >> 11) / Double(1 << 53)
    }

    // MARK: - Scene drawing

    private func drawBackground(_ p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let c = env.colors
        let bg = env.albumBackground
        let deep = RGBA(0.018, 0.027, 0.045).mix(bg?.shadow ?? RGBA(0.02, 0.03, 0.05), 0.45)
        let mid = RGBA(0.045, 0.07, 0.10).mix(bg?.surface ?? RGBA(0.06, 0.09, 0.13), 0.35)
        let glow = c.highlight.alpha(0.20)
        let W = p.width, H = p.height

        ctx.fill(Path(CGRect(x: 0, y: 0, width: W, height: H)),
                 with: .linearGradient(Gradient(colors: [deep.color, mid.color, deep.mix(c.secondary, 0.10).color]),
                                       startPoint: CGPoint(x: W * 0.5, y: 0),
                                       endPoint: CGPoint(x: W * 0.5, y: H)))

        // Horizon haze behind the skyline.
        let horizon = H * 0.80
        ctx.fill(Path(CGRect(x: 0, y: horizon - H * 0.30, width: W, height: H * 0.48)),
                 with: .radialGradient(Gradient(colors: [glow.color, c.secondary.alpha(0.08).color, .clear]),
                                       center: CGPoint(x: W * 0.5, y: horizon * 0.88), startRadius: 0, endRadius: W * 0.52))

        // Blueprint grid: fine drafting lines, a stronger datum and a few dimension ticks.
        let gridStep = max(22, 46 * p.unit)
        var grid = Path()
        var y = horizon.truncatingRemainder(dividingBy: gridStep)
        while y < H { grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: W, y: y)); y += gridStep }
        var x = W.truncatingRemainder(dividingBy: gridStep) * 0.5
        while x < W { grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: H)); x += gridStep }
        ctx.stroke(grid, with: .color(RGBA(0.55, 0.74, 0.94).mix(c.highlight, 0.20).alpha(0.095).color),
                   lineWidth: 0.7)

        var datum = Path()
        datum.move(to: CGPoint(x: 0, y: horizon))
        datum.addLine(to: CGPoint(x: W, y: horizon))
        ctx.stroke(datum, with: .color(c.secondary.alpha(0.30).color), lineWidth: 1.1)
        for tick in stride(from: 0.0, through: W, by: gridStep * 4) {
            var mark = Path()
            mark.move(to: CGPoint(x: tick, y: horizon - 5 * p.unit))
            mark.addLine(to: CGPoint(x: tick, y: horizon + 7 * p.unit))
            ctx.stroke(mark, with: .color(c.highlight.alpha(0.28).color), lineWidth: 0.9)
        }

        // Distant towers, with tiny lit windows.
        let drift = env.reduceMotion ? 0.0 : sin(t * 0.055) * 3.0 * p.unit
        let body = RGBA(0.035, 0.052, 0.075).mix(c.secondary, 0.14)
        let rim = c.highlight.alpha(0.16)
        let farWin = c.highlight.alpha(0.38)
        var bodies = Path()
        var farWindows = Path()
        for b in p.ambient {
            let x0 = b.x + drift * (0.4 + 0.6 * Self.hash01(b.seed, 1))
            let rect = CGRect(x: x0, y: b.top, width: b.width, height: horizon - b.top)
            bodies.addRect(rect)
            let ww = b.width / Double(max(b.columns, 1)) * 0.42
            let wh = (horizon - b.top) / Double(max(b.rows, 1)) * 0.32
            for r in 0..<b.rows {
                for col in 0..<b.columns {
                    let h = Self.hash01(b.seed, UInt64(r * 97 + col * 31 + 5))
                    guard h > 0.66 else { continue }
                    let wx = x0 + (Double(col) + 0.30) * b.width / Double(max(b.columns, 1))
                    let wy = b.top + (Double(r) + 0.35) * (horizon - b.top) / Double(max(b.rows, 1))
                    farWindows.addRect(CGRect(x: wx, y: wy, width: max(1.2, ww), height: max(1.2, wh)))
                }
            }
        }
        ctx.fill(bodies, with: .color(body.alpha(0.82).color))
        ctx.stroke(bodies, with: .color(rim.color), lineWidth: 0.7)
        ctx.fill(farWindows, with: .color(farWin.color))

        // A low horizon gradient anchors the site.
        ctx.fill(Path(CGRect(x: 0, y: horizon, width: W, height: H - horizon)),
                 with: .linearGradient(Gradient(colors: [deep.mix(c.secondary, 0.10).alpha(0.74).color, deep.alpha(0.96).color]),
                                       startPoint: CGPoint(x: W * 0.5, y: horizon), endPoint: CGPoint(x: W * 0.5, y: H)))
    }

    private func drawCranes(_ p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let steel = RGBA(0.62, 0.70, 0.76).mix(env.colors.secondary, 0.28)
        let warn = RGBA(1.0, 0.43, 0.22).mix(env.colors.highlight, 0.30)
        let m = env.reduceMotion ? 0.0 : 1.0
        for crane in p.cranes {
            let sway = m * 0.014 * sin(t * 0.33 + crane.phase)
            let mastTop = CGPoint(x: crane.baseX, y: crane.baseY - crane.mastHeight)
            let jibEnd = CGPoint(x: mastTop.x + crane.direction * crane.jib * cos(sway),
                                 y: mastTop.y - abs(sin(sway)) * crane.jib * 0.32)
            let counter = CGPoint(x: mastTop.x - crane.direction * crane.jib * 0.26, y: mastTop.y + abs(sin(sway)) * crane.jib * 0.08)

            // Mast: two uprights with crossed lattice braces.
            let mastW = max(5.0, 12 * p.unit)
            var mast = Path()
            mast.move(to: CGPoint(x: crane.baseX - mastW, y: crane.baseY))
            mast.addLine(to: CGPoint(x: mastTop.x - mastW * 0.62, y: mastTop.y))
            mast.move(to: CGPoint(x: crane.baseX + mastW, y: crane.baseY))
            mast.addLine(to: CGPoint(x: mastTop.x + mastW * 0.62, y: mastTop.y))
            let bays = max(5, Int(crane.mastHeight / (20 * p.unit)))
            for bay in 0...bays {
                let f = Double(bay) / Double(bays)
                let yy = lerp(crane.baseY, mastTop.y, f)
                let hw = lerp(mastW, mastW * 0.62, f)
                mast.move(to: CGPoint(x: crane.baseX - hw, y: yy))
                mast.addLine(to: CGPoint(x: crane.baseX + hw, y: yy))
                if bay < bays {
                    let ny = lerp(crane.baseY, mastTop.y, Double(bay + 1) / Double(bays))
                    mast.move(to: CGPoint(x: crane.baseX - hw, y: yy))
                    mast.addLine(to: CGPoint(x: crane.baseX + hw * 0.84, y: ny))
                    mast.move(to: CGPoint(x: crane.baseX + hw, y: yy))
                    mast.addLine(to: CGPoint(x: crane.baseX - hw * 0.84, y: ny))
                }
            }
            // Jib, counter-jib and tie cables.
            var boom = Path()
            boom.move(to: counter)
            boom.addLine(to: mastTop)
            boom.addLine(to: jibEnd)
            boom.move(to: mastTop)
            boom.addLine(to: CGPoint(x: mastTop.x - crane.direction * crane.jib * 0.12, y: mastTop.y - crane.mastHeight * 0.20))
            boom.addLine(to: CGPoint(x: mastTop.x + crane.direction * crane.jib * 0.62, y: jibEnd.y))
            boom.move(to: CGPoint(x: mastTop.x - crane.direction * crane.jib * 0.12, y: mastTop.y - crane.mastHeight * 0.20))
            boom.addLine(to: counter)
            ctx.stroke(boom, with: .color(steel.alpha(0.62).color), style: StrokeStyle(lineWidth: 1.3 * max(p.unit, 0.6), lineCap: .round, lineJoin: .round))
            ctx.stroke(mast, with: .color(steel.alpha(0.72).color), lineWidth: 1.05 * max(p.unit, 0.6))

            // Trolley and hanging hook cable, gently swaying.
            let along = 0.72 + m * 0.035 * sin(t * 0.27 + crane.phase * 1.7)
            let trolley = CGPoint(x: mastTop.x + (jibEnd.x - mastTop.x) * along,
                                  y: mastTop.y + (jibEnd.y - mastTop.y) * along)
            let hookSway = m * 0.024 * sin(t * 0.62 + crane.phase)
            let hook = CGPoint(x: trolley.x + sin(hookSway) * crane.hookDrop,
                               y: trolley.y + crane.hookDrop * (0.78 + 0.06 * sin(t * 0.5 + crane.phase)))
            var cable = Path()
            cable.move(to: trolley)
            cable.addLine(to: hook)
            ctx.stroke(cable, with: .color(steel.alpha(0.55).color), lineWidth: 0.9 * max(p.unit, 0.55))
            let hookR = max(2.0, 4.2 * p.unit)
            ctx.fill(Path(roundedRect: CGRect(x: hook.x - hookR, y: hook.y - hookR * 0.7, width: hookR * 2, height: hookR * 1.7), cornerRadius: 1.5),
                     with: .color(steel.alpha(0.8).color))
            var slings = Path()
            slings.move(to: CGPoint(x: hook.x, y: hook.y + hookR))
            slings.addLine(to: CGPoint(x: hook.x - hookR * 2.1, y: hook.y + hookR * 4.3))
            slings.move(to: CGPoint(x: hook.x, y: hook.y + hookR))
            slings.addLine(to: CGPoint(x: hook.x + hookR * 2.1, y: hook.y + hookR * 4.3))
            ctx.stroke(slings, with: .color(warn.alpha(0.42).color), lineWidth: 0.9)

            // Warning beacon at the mast head.
            let blink = env.reduceMotion ? 0.62 : 0.38 + 0.62 * pow(max(0, sin(t * 2.1 + crane.phase)), 6)
            let br = max(2.0, 3.6 * p.unit)
            ctx.fill(Path(ellipseIn: CGRect(x: mastTop.x - br * 4, y: mastTop.y - br * 4, width: br * 8, height: br * 8)),
                     with: .radialGradient(Gradient(colors: [warn.alpha(0.55 * blink).color, .clear]),
                                           center: mastTop, startRadius: 0, endRadius: br * 4))
            ctx.fill(Path(ellipseIn: CGRect(x: mastTop.x - br, y: mastTop.y - br, width: br * 2, height: br * 2)),
                     with: .color(warn.mix(RGBA(1, 1, 1), 0.36).alpha(0.45 + 0.55 * blink).color))
        }
    }

    private func drawLine(_ line: LinePlan, previous: Bool, p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let appear = smoothstep(line.enter, line.enter + 0.38, t)
        let exitK = Ease.inOutCubic((t - line.exit) / Self.exitTime)
        guard appear > 0, exitK < 1 else { return }
        let alpha = appear * (1 - exitK) * (previous ? 0.72 : 1.0)
        let drop = previous ? -14 * p.unit : 0.0
        let scaleShift = previous ? -10 * p.unit * Ease.outCubic(clamp01((t - line.enter) / 0.8)) : 0.0

        var layer = ctx
        layer.opacity = alpha
        layer.translateBy(x: 0, y: drop + scaleShift - exitK * 16 * p.unit)

        let c = env.colors
        let unit = p.unit
        let bodyTop = RGBA(0.085, 0.12, 0.17).mix(c.secondary, 0.22)
        let bodyBottom = RGBA(0.028, 0.042, 0.062).mix(c.secondary, 0.10)
        let edge = c.highlight.alpha(0.30)
        let glass = RGBA(0.10, 0.15, 0.21).mix(c.secondary, 0.20)
        let hot = RGBA(1.0, 0.95, 0.82).mix(c.text, 0.50)
        let warm = RGBA(1.0, 0.76, 0.40).mix(c.highlight, 0.36)
        let white = RGBA(1.0, 0.98, 0.92)

        for word in line.words {
            let cell = word.cell
            let cols = word.cols
            let activeWord = word.start <= t && t < max(word.end, word.start + 0.2)
            let revealSpan = max(0.20, min(0.92, (word.end - word.start) * 0.92))

            // Ground shadow under each word cluster.
            let wordW = Double(cols) * cell
            layer.fill(Path(ellipseIn: CGRect(x: word.x - cell * 0.6, y: word.baseline - cell * 0.08,
                                              width: wordW + cell * 1.2, height: cell * 1.0)),
                        with: .radialGradient(Gradient(colors: [RGBA(0, 0, 0, 0.48).color, .clear]),
                                              center: CGPoint(x: word.x + wordW * 0.5, y: word.baseline + cell * 0.4),
                                              startRadius: 0, endRadius: wordW * 0.52))

            var towerBody = Path()
            var towerHighlight = Path()
            var scaffold = Path()
            var unlit = Path()
            var litLow = Path()
            var litMid = Path()
            var litHigh = Path()
            var litGlow = Path()
            var beacons: [(CGPoint, Double)] = []
            var sparks: [(CGPoint, Double, Double)] = []

            for tower in word.towers {
                let age = t - word.riseStart - Double(tower.c0) * 0.025
                let rise = Ease.spring(age, response: 0.58, damping: 0.78)
                let r = clamp01(rise)
                guard r > 0.005 else { continue }
                let topRisen = word.baseline - (word.baseline - tower.top) * r
                let x0 = word.x + Double(tower.c0) * cell - cell * 0.055
                let x1 = word.x + Double(tower.c1) * cell + cell * 0.055
                let rect = CGRect(x: x0, y: topRisen, width: x1 - x0, height: word.baseline - topRisen)
                towerBody.addRect(rect)
                // Lit edge along the roof and the right facade, for volume.
                towerHighlight.move(to: CGPoint(x: x0, y: topRisen))
                towerHighlight.addLine(to: CGPoint(x: x1, y: topRisen))
                towerHighlight.move(to: CGPoint(x: x1, y: topRisen))
                towerHighlight.addLine(to: CGPoint(x: x1, y: word.baseline))
                // A thin vertical seam between paired columns.
                let seamX = (x0 + x1) * 0.5
                towerHighlight.move(to: CGPoint(x: seamX, y: topRisen + cell * 0.12))
                towerHighlight.addLine(to: CGPoint(x: seamX, y: word.baseline))

                if tower.antenna > 0 {
                    towerHighlight.move(to: CGPoint(x: (x0 + x1) * 0.5, y: topRisen))
                    towerHighlight.addLine(to: CGPoint(x: (x0 + x1) * 0.5, y: topRisen - tower.antenna * r))
                }
                if tower.beacon {
                    beacons.append((CGPoint(x: seamX, y: topRisen - cell * 0.10), tower.phase))
                }

                // A short scaffold cap sits above the roof while a tower rises. It never crosses
                // the letter windows, so the word stays crisp.
                let scaffoldA = (1 - smoothstep(0.72, 1.0, r)) * 0.80
                if scaffoldA > 0.02 {
                    let sx0 = x0 - cell * 0.12, sx1 = x1 + cell * 0.12
                    let capTop = topRisen - cell * 0.55
                    for k in 0...2 {
                        let yy = lerp(capTop, topRisen, Double(k) / 2)
                        scaffold.move(to: CGPoint(x: sx0, y: yy)); scaffold.addLine(to: CGPoint(x: sx1, y: yy))
                        if k < 2 {
                            let ny = lerp(capTop, topRisen, Double(k + 1) / 2)
                            scaffold.move(to: CGPoint(x: sx0, y: yy)); scaffold.addLine(to: CGPoint(x: sx1, y: ny))
                            scaffold.move(to: CGPoint(x: sx1, y: yy)); scaffold.addLine(to: CGPoint(x: sx0, y: ny))
                        }
                    }
                    scaffold.move(to: CGPoint(x: sx0, y: topRisen)); scaffold.addLine(to: CGPoint(x: sx0, y: capTop))
                    scaffold.move(to: CGPoint(x: sx1, y: topRisen)); scaffold.addLine(to: CGPoint(x: sx1, y: capTop))
                }

                // Windows in this tower's columns.
                for col in tower.c0..<tower.c1 {
                    let colFrac = Double(col) / Double(max(cols, 1))
                    for row in 0..<word.rows {
                        let win = cell * 0.58
                        let wx = word.x + Double(col) * cell + (cell - win) * 0.5
                        let wyUnrisen = word.gridTop + Double(row) * cell + (cell - win) * 0.5
                        let wy = word.baseline - (word.baseline - wyUnrisen) * r
                        let wh = win * r
                        let rect = CGRect(x: wx, y: wy, width: win, height: wh)
                        let idx = row * cols + col
                        let isLetter = idx < word.bits.count && word.bits[idx]
                        guard isLetter else {
                            unlit.addRoundedRect(in: rect, cornerSize: CGSize(width: cell * 0.08, height: cell * 0.08))
                            continue
                        }
                        let threshold = colFrac * revealSpan + Double(row) * 0.008
                        let age = t - (word.start + threshold)
                        let on = smoothstep(-0.025, 0.105, age)
                        guard on > 0.002 else {
                            unlit.addRoundedRect(in: rect, cornerSize: CGSize(width: cell * 0.08, height: cell * 0.08))
                            continue
                        }
                        // Brief ignition flicker: each window finds its contact at a slightly different beat.
                        let flickerSeed = ConstructionStyle.hash01(word.seed, UInt64(row * 131 + col * 17 + 5))
                        let flash = exp(-max(age, 0) * 5.8) * (0.6 + 0.4 * sin(max(age, 0) * 39 + flickerSeed * 6.28))
                        let strength = clamp01(on * (activeWord ? 1.0 : 0.86) + max(flash, 0) * 0.26)
                        let corner = CGSize(width: cell * 0.08, height: cell * 0.08)
                        if strength >= 0.72 { litHigh.addRoundedRect(in: rect, cornerSize: corner) }
                        else if strength >= 0.32 { litMid.addRoundedRect(in: rect, cornerSize: corner) }
                        else { litLow.addRoundedRect(in: rect, cornerSize: corner) }
                        litGlow.addRoundedRect(in: rect.insetBy(dx: -cell * 0.10, dy: -cell * 0.10),
                                               cornerSize: CGSize(width: cell * 0.16, height: cell * 0.16))
                        if !env.reduceMotion, age >= 0, age < 0.42 {
                            let sp = Ease.outCubic(age / 0.42)
                            let sx = rect.midX + (flickerSeed - 0.5) * cell * 1.3 * sp
                            let sy = rect.minY - cell * (0.1 + 1.15 * sp)
                            sparks.append((CGPoint(x: sx, y: sy), 1 - sp, cell * 0.055 * (1 - 0.4 * sp)))
                        }
                    }
                }
            }

            // Scaffold lattice sits behind the facade, so it never crosses the letter windows.
            if !scaffold.isEmpty {
                layer.stroke(scaffold, with: .color(RGBA(0.98, 0.72, 0.27).mix(c.highlight, 0.35).alpha(0.46).color),
                             lineWidth: max(0.55, 0.75 * unit))
            }

            // Tower bodies, with a top-to-bottom facade gradient.
            layer.fill(towerBody, with: .linearGradient(Gradient(colors: [bodyTop.color, bodyBottom.color]),
                                                        startPoint: CGPoint(x: 0, y: word.gridTop - cell),
                                                        endPoint: CGPoint(x: 0, y: word.baseline)))
            layer.stroke(towerHighlight, with: .color(edge.alpha(0.42).color), lineWidth: max(0.6, 0.85 * unit))
            layer.fill(unlit, with: .color(glass.alpha(0.42).color))
            layer.stroke(unlit, with: .color(edge.alpha(0.12).color), lineWidth: max(0.4, 0.45 * unit))

            // Soft bloom from all ignited windows, then crisp glazing in three intensities.
            if !litGlow.isEmpty {
                layer.drawLayer { glowLayer in
                    glowLayer.addFilter(.shadow(color: warm.alpha(0.55).color, radius: max(2.5, cell * 0.52)))
                    glowLayer.fill(litGlow, with: .color(warm.alpha(0.26).color))
                }
            }
            layer.fill(litLow, with: .color(warm.alpha(0.48).color))
            layer.fill(litMid, with: .color(warm.alpha(0.84).color))
            layer.fill(litHigh, with: .color(hot.alpha(0.97).color))
            // A small white-hot highlight at the upper-left of each bright window.
            if !litHigh.isEmpty {
                layer.drawLayer { glint in
                    glint.opacity = 0.38
                    glint.translateBy(x: -cell * 0.10, y: -cell * 0.11)
                    glint.fill(litHigh, with: .color(white.color))
                }
            }

            // Roof beacons and antenna tips.
            let warn = RGBA(1.0, 0.36, 0.20).mix(c.highlight, 0.24)
            for (pt, phase) in beacons {
                let blink = env.reduceMotion ? 0.55 : 0.25 + 0.75 * pow(max(0, sin(t * 2.4 + phase)), 5)
                let r = max(1.4, 2.6 * unit)
                layer.fill(Path(ellipseIn: CGRect(x: pt.x - r * 4, y: pt.y - r * 4, width: r * 8, height: r * 8)),
                           with: .radialGradient(Gradient(colors: [warn.alpha(0.40 * blink).color, .clear]),
                                                 center: pt, startRadius: 0, endRadius: r * 4))
                layer.fill(Path(ellipseIn: CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)),
                           with: .color(warn.mix(white, 0.25).alpha(0.35 + 0.65 * blink).color))
            }
            for (pt, life, r) in sparks {
                layer.fill(Path(ellipseIn: CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)),
                           with: .color(warm.mix(white, 0.55).alpha(0.80 * life).color))
            }
        }

        // A faint drafting baseline under the line.
        if let first = line.words.first {
            var base = Path()
            let x0 = (line.words.map { $0.x }.min() ?? first.x) - first.cell * 1.2
            let x1 = (line.words.map { $0.x + Double($0.cols) * $0.cell }.max() ?? first.x) + first.cell * 1.2
            let yy = first.baseline + first.cell * 0.42
            base.move(to: CGPoint(x: x0, y: yy))
            base.addLine(to: CGPoint(x: x1, y: yy))
            layer.stroke(base, with: .color(c.highlight.alpha(0.22).color), lineWidth: max(0.6, 0.8 * unit))
            for tick in stride(from: x0, through: x1, by: max(18, 42 * unit)) {
                var mark = Path()
                mark.move(to: CGPoint(x: tick, y: yy - 3 * unit))
                mark.addLine(to: CGPoint(x: tick, y: yy + 4 * unit))
                layer.stroke(mark, with: .color(c.highlight.alpha(0.24).color), lineWidth: 0.7)
            }
        }
    }

    private func drawForeground(_ p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        guard !env.reduceMotion, !p.specks.isEmpty else { return }
        let c = env.colors
        let warm = RGBA(1.0, 0.78, 0.44).mix(c.highlight, 0.30)
        let cool = RGBA(0.55, 0.75, 0.95).mix(c.secondary, 0.24)
        var warmDust = Path()
        var coolDust = Path()
        let W = p.width, H = p.height
        for speck in p.specks {
            let driftX = sin(t * speck.speed * 0.7 + speck.phase) * 28 * p.unit
            let travel = (t * speck.speed * 13 * p.unit).truncatingRemainder(dividingBy: H * 0.78)
            let yy = speck.y - travel
            let wrappedY = yy < H * 0.10 ? yy + H * 0.78 : yy
            let xx = (speck.x + driftX).truncatingRemainder(dividingBy: W)
            let fade = 0.35 + 0.65 * (0.5 + 0.5 * sin(t * 1.3 + speck.phase))
            let r = speck.size * (0.7 + 0.3 * fade)
            let rect = CGRect(x: xx - r, y: wrappedY - r, width: r * 2, height: r * 2)
            if speck.warm { warmDust.addEllipse(in: rect) } else { coolDust.addEllipse(in: rect) }
        }
        ctx.fill(coolDust, with: .color(cool.alpha(0.24).color))
        ctx.fill(warmDust, with: .color(warm.alpha(0.36).color))
    }
}

// MARK: - 5x7 architectural window font

private enum ConstructionGlyph {
    static let glyphs: [Character: [UInt8]] = [
        "A": [0b01110, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001],
        "B": [0b11110, 0b10001, 0b10001, 0b11110, 0b10001, 0b10001, 0b11110],
        "C": [0b01110, 0b10001, 0b10000, 0b10000, 0b10000, 0b10001, 0b01110],
        "D": [0b11110, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b11110],
        "E": [0b11111, 0b10000, 0b10000, 0b11110, 0b10000, 0b10000, 0b11111],
        "F": [0b11111, 0b10000, 0b10000, 0b11110, 0b10000, 0b10000, 0b10000],
        "G": [0b01110, 0b10001, 0b10000, 0b10111, 0b10001, 0b10001, 0b01111],
        "H": [0b10001, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001],
        "I": [0b11111, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b11111],
        "J": [0b00111, 0b00010, 0b00010, 0b00010, 0b00010, 0b10010, 0b01100],
        "K": [0b10001, 0b10010, 0b10100, 0b11000, 0b10100, 0b10010, 0b10001],
        "L": [0b10000, 0b10000, 0b10000, 0b10000, 0b10000, 0b10000, 0b11111],
        "M": [0b10001, 0b11011, 0b10101, 0b10101, 0b10001, 0b10001, 0b10001],
        "N": [0b10001, 0b11001, 0b10101, 0b10011, 0b10001, 0b10001, 0b10001],
        "O": [0b01110, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01110],
        "P": [0b11110, 0b10001, 0b10001, 0b11110, 0b10000, 0b10000, 0b10000],
        "Q": [0b01110, 0b10001, 0b10001, 0b10001, 0b10101, 0b10010, 0b01101],
        "R": [0b11110, 0b10001, 0b10001, 0b11110, 0b10100, 0b10010, 0b10001],
        "S": [0b01111, 0b10000, 0b10000, 0b01110, 0b00001, 0b00001, 0b11110],
        "T": [0b11111, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100],
        "U": [0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01110],
        "V": [0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01010, 0b00100],
        "W": [0b10001, 0b10001, 0b10001, 0b10101, 0b10101, 0b10101, 0b01010],
        "X": [0b10001, 0b10001, 0b01010, 0b00100, 0b01010, 0b10001, 0b10001],
        "Y": [0b10001, 0b10001, 0b01010, 0b00100, 0b00100, 0b00100, 0b00100],
        "Z": [0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b10000, 0b11111],
        "0": [0b01110, 0b10001, 0b10011, 0b10101, 0b11001, 0b10001, 0b01110],
        "1": [0b00100, 0b01100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110],
        "2": [0b01110, 0b10001, 0b00001, 0b00010, 0b00100, 0b01000, 0b11111],
        "3": [0b11110, 0b00001, 0b00001, 0b01110, 0b00001, 0b00001, 0b11110],
        "4": [0b00010, 0b00110, 0b01010, 0b10010, 0b11111, 0b00010, 0b00010],
        "5": [0b11111, 0b10000, 0b11110, 0b00001, 0b00001, 0b10001, 0b01110],
        "6": [0b00110, 0b01000, 0b10000, 0b11110, 0b10001, 0b10001, 0b01110],
        "7": [0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b01000, 0b01000],
        "8": [0b01110, 0b10001, 0b10001, 0b01110, 0b10001, 0b10001, 0b01110],
        "9": [0b01110, 0b10001, 0b10001, 0b01111, 0b00001, 0b00010, 0b01100],
        "'": [0b00100, 0b00100, 0b00000, 0b00000, 0b00000, 0b00000, 0b00000],
        "\u{2019}": [0b00100, 0b00100, 0b00000, 0b00000, 0b00000, 0b00000, 0b00000],
        "-": [0b00000, 0b00000, 0b00000, 0b11111, 0b00000, 0b00000, 0b00000],
        "!": [0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b00000, 0b00100],
        "?": [0b01110, 0b10001, 0b00001, 0b00010, 0b00100, 0b00000, 0b00100],
        ".": [0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b00100],
        ",": [0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b00100, 0b01000],
        "&": [0b01100, 0b10010, 0b10100, 0b01000, 0b10101, 0b10010, 0b01101],
    ]

    static func columnCount(for text: String) -> Int {
        let n = text.uppercased().filter { !$0.isWhitespace }.count
        return max(1, n * 6 - 1)
    }

    static func columns(for text: String) -> [Bool] {
        let chars = Array(text.uppercased().filter { !$0.isWhitespace })
        guard !chars.isEmpty else { return [Bool](repeating: false, count: 7) }
        var result: [Bool] = []
        for (ci, ch) in chars.enumerated() {
            let rows = glyphs[ch] ?? glyphs["?"]!
            for col in 0..<5 {
                let bit: UInt8 = 1 << (4 - col)
                for row in 0..<7 { result.append((rows[row] & bit) != 0) }
            }
            if ci < chars.count - 1 { result.append(contentsOf: [Bool](repeating: false, count: 7)) }
        }
        return result
    }

    static func bits(for text: String) -> [Bool] {
        let cols = columns(for: text)
        let colCount = max(1, cols.count / 7)
        var rowMajor = [Bool](repeating: false, count: colCount * 7)
        for col in 0..<colCount {
            for row in 0..<7 { rowMajor[row * colCount + col] = cols[col * 7 + row] }
        }
        return rowMajor
    }
}
