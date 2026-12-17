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
        let crown: Int
        let antenna: Double
    }

    struct Star: Sendable {
        let x: Double
        let y: Double
        let size: Double
        let phase: Double
        let twinkle: Double
    }

    struct SiteFrame: Sendable {
        let x: Double
        let width: Double
        let height: Double
        let floors: Int
        let bays: Int
        let seed: UInt64
    }

    struct LightPole: Sendable {
        let x: Double
        let baseY: Double
        let height: Double
        let lean: Double
        let phase: Double
    }

    struct WeldFlash: Sendable {
        let x: Double
        let y: Double
        let phase: Double
        let rate: Double
    }

    struct UmedaSpec: Sendable {
        let centerX: Double
        let baseY: Double
        let towerWidth: Double
        let gap: Double
        let height: Double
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
        let stars: [Star]
        let siteFrames: [SiteFrame]
        let lightPoles: [LightPole]
        let welds: [WeldFlash]
        let umeda: UmedaSpec
        /// Protected rectangle covering every lyric tower (including roof gear and baselines).
        /// Background structures, cranes and props are placed outside this box so nothing crosses
        /// the words.
        let safeRect: CGRect
        let seed: UInt64
    }

    static let riseLead = 0.95
    static let exitTime = 0.78

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let unit = max(min(W / 1512, H / 560, Double(env.maxContentScale)), 0.17)
        let immersive = env.surface == .fullScreen
        let baseCell = max(7.5, min(26, 18.6 * unit * Double(env.sizeScale)))
        let wordGap = 5
        let rowSlot = 9.4
        let maxWidthFraction = immersive ? 0.86 : 0.88

        // Choose the largest cell size that fits each line in at most two rows and within the
        // canvas height. Longer lines wrap instead of shrinking into unreadably small windows.
        var lineCells: [Double] = []
        for line in tl.lines {
            let widths = line.words.map { ConstructionGlyph.columnCount(for: $0.text) }
            guard !widths.isEmpty else { lineCells.append(baseCell); continue }
            func rowCount(_ cell: Double) -> Int {
                let maxCols = max(8, Int((W * maxWidthFraction / max(cell, 1)).rounded(.down)))
                var rows = 1, used = 0
                for cols in widths {
                    let gap = used == 0 ? 0 : wordGap
                    if used > 0, used + gap + cols > maxCols { rows += 1; used = cols }
                    else { used += gap + cols }
                }
                return rows
            }
            var chosen = baseCell
            while chosen > 4.25 {
                let rows = rowCount(chosen)
                if rows <= 2, Double(rows) * chosen * rowSlot <= (H - Double(env.topInset)) * 0.80 { break }
                chosen -= 0.25
            }
            lineCells.append(max(4.0, chosen))
        }

        var lines: [LinePlan] = []
        var events: [Double] = []
        var starts: [Double] = []
        for (li, line) in tl.lines.enumerated() {
            let cell = lineCells[li]
            let maxCols = max(12, Int((W * maxWidthFraction / max(cell, 1)).rounded(.down)))
            let wordCols = line.words.map { ConstructionGlyph.columnCount(for: $0.text) }
            var packed: [[Int]] = [[]]
            var used = 0
            for (wi, cols) in wordCols.enumerated() {
                let gap = packed[packed.count - 1].isEmpty ? 0 : wordGap
                if used + gap + cols > maxCols, !packed[packed.count - 1].isEmpty {
                    packed.append([wi]); used = cols
                } else {
                    packed[packed.count - 1].append(wi); used += gap + cols
                }
            }
            let rows = packed.count
            let slot = cell * rowSlot
            let blockH = Double(rows) * slot
            let top = Double(env.topInset)
            let centerY = top + (H - top) * 0.48
            let blockTop = centerY - blockH * 0.5 + cell * 0.12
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
                let totalCols = rowWords.reduce(0) { $0 + wordCols[$1] } + wordGap * max(rowWords.count - 1, 0)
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
                    x += Double(cols + wordGap) * cell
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

        // Distant skyline: layered, low-contrast silhouettes along the horizon, with tiny warm
        // windows. A second row of darker nearer buildings gives the city real depth.
        var rand = SeededRandom(env.seed, 0x434F4E53)
        let horizon = H * 0.84
        // A much fuller built-out skyline: more, taller towers packed along the horizon.
        let ambientCount = immersive ? 54 : (env.surface == .preview ? 20 : 36)
        var ambient: [AmbientTower] = []
        for i in 0..<ambientCount {
            let x = W * (Double(i) + rand.range(-0.36, 0.36)) / Double(ambientCount)
            let width = W / Double(ambientCount) * rand.range(0.62, 1.34)
            let h = (immersive ? 236 : 136) * unit * rand.range(0.32, 1.12)
            ambient.append(AmbientTower(x: x, width: width, top: horizon - h,
                                        columns: max(2, Int(width / (12 * unit))),
                                        rows: max(2, Int(h / (16 * unit))),
                                        seed: rand.next(), beacon: i % 4 == 0,
                                        crown: Int(rand.range(0, 3.99)),
                                        antenna: rand.unit() < 0.28 ? 12 * unit * rand.range(0.6, 1.8) : 0))
        }

        // Buildable sky: a sparse field of stars above the city glow.
        let starCount = immersive ? 116 : (env.surface == .preview ? 28 : 70)
        var stars: [Star] = []
        for _ in 0..<starCount {
            stars.append(Star(x: rand.range(0, W), y: rand.range(H * 0.02, H * 0.56),
                              size: rand.range(0.45, 1.35) * max(unit, 0.6),
                              phase: rand.range(0, 6.28), twinkle: rand.range(0.35, 1.35)))
        }

        // Protected lyric box: every word's towers, roof gear, antenna and baseline. All
        // background structures and props are laid out around this box so they never cover the
        // lyrics.
        var minX = Double.infinity, maxX = -Double.infinity
        var minY = Double.infinity, maxY = -Double.infinity
        for line in lines {
            for w in line.words {
                minX = min(minX, w.x - w.cell * 0.85)
                maxX = max(maxX, w.x + Double(w.cols) * w.cell + w.cell * 0.85)
                minY = min(minY, w.gridTop - w.cell * 2.65)
                maxY = max(maxY, w.baseline + w.cell * 0.95)
            }
        }
        if !minX.isFinite {
            minX = W * 0.32; maxX = W * 0.68
            minY = H * 0.30; maxY = H * 0.66
        }
        let safePadX = 10 * unit
        let safePadY = 8 * unit
        let safeX0 = max(4, minX - safePadX)
        let safeX1 = min(W - 4, maxX + safePadX)
        // Reserve room above the words for the outgoing line's handover lift (up to ~40u).
        let safeY0 = max(Double(env.topInset) + 2, minY - safePadY - 34 * unit)
        let safeY1 = min(H - 4, maxY + safePadY)
        let safeRect = CGRect(x: safeX0, y: safeY0, width: max(8, safeX1 - safeX0), height: max(8, safeY1 - safeY0))
        let safeGuard = safeRect.insetBy(dx: -8 * unit, dy: -8 * unit)

        // Midground: a dense row of tall, built-out concrete and glass frames packed into the side
        // margins in lanes, never across the lyric block. More floors, more bays, much taller.
        let siteWanted = immersive ? 8 : (env.surface == .preview ? 3 : 6)
        let lanesPerSide = max(1, (siteWanted + 1) / 2)
        var siteFrames: [SiteFrame] = []
        for i in 0..<siteWanted {
            let onLeft = i % 2 == 0
            let lane = i / 2
            let zoneX0 = onLeft ? W * 0.010 : safeGuard.maxX + 6 * unit
            let zoneX1 = onLeft ? safeGuard.minX - 6 * unit : W * 0.990
            let zoneW = zoneX1 - zoneX0
            guard zoneW > 22 * unit else { continue }
            let laneW = zoneW / Double(lanesPerSide)
            let width = min(laneW * 0.86, max(22 * unit, W * rand.range(0.052, 0.095)))
            guard width >= 16 * unit else { continue }
            let jitter = rand.range(-0.14, 0.14)
            let laneCenter = zoneX0 + (Double(lane) + 0.5 + jitter) / Double(lanesPerSide) * zoneW
            let cx = min(max(laneCenter, zoneX0 + width * 0.5), zoneX1 - width * 0.5)
            let height = H * (0.18 + 0.15 * rand.unit())
            let baseY = horizon + H * 0.032
            let rect = CGRect(x: cx - width * 0.5 - 2 * unit, y: baseY - height - max(6 * unit, height * 0.08),
                              width: width + 4 * unit, height: height + max(6 * unit, height * 0.08))
            guard !rect.intersects(safeGuard), rect.minX >= 0, rect.maxX <= W else { continue }
            siteFrames.append(SiteFrame(x: cx, width: width, height: height,
                                        floors: max(5, Int(height / (22 * unit))),
                                        bays: max(3, Int(width / (20 * unit))),
                                        seed: rand.next()))
        }

        // Site light poles stay in the side margins. Their beams point outward/up, away from the
        // protected lyric box.
        var lightPoles: [LightPole] = []
        if W * 0.045 < safeGuard.minX - 10 * unit {
            lightPoles.append(LightPole(x: W * 0.045, baseY: H * 0.965, height: min(H * 0.34, 190 * unit),
                                        lean: -0.06, phase: 0.3))
        }
        if W * 0.955 > safeGuard.maxX + 10 * unit {
            lightPoles.append(LightPole(x: W * 0.955, baseY: H * 0.965, height: min(H * 0.31, 174 * unit),
                                        lean: 0.06, phase: 2.4))
        }

        // Welding flashes tucked near the low steelwork at the edges, outside the lyric box.
        var welds: [WeldFlash] = []
        for (i, xPos) in [W * 0.08, W * 0.14, W * 0.22, W * 0.78, W * 0.86, W * 0.94].enumerated() {
            let pt = CGPoint(x: xPos, y: H * (0.70 + 0.11 * rand.unit()))
            guard !safeGuard.contains(pt) else { continue }
            welds.append(WeldFlash(x: pt.x, y: pt.y, phase: [0.2, 2.6, 4.4, 1.1, 3.5, 5.2][i],
                                   rate: [2.2, 1.8, 2.6, 2.0, 2.4, 2.9][i]))
        }

        // The Umeda Sky Building: two slim towers linked by a circular rooftop observatory ring.
        let umedaHeight = min(H * 0.285, (immersive ? 205 : 146) * unit)
        let umedaTower = max(11 * unit, min(W * 0.021, (immersive ? 32 : 27) * unit))
        let umeda = UmedaSpec(centerX: W * 0.845, baseY: horizon + H * 0.006,
                              towerWidth: umedaTower, gap: umedaTower * 0.82, height: umedaHeight)

        // Lattice tower cranes flank the site. Their jibs and trolleys ride above the protected
        // lyric box, and hooks drop only in the clear air above it, so nothing crosses the words.
        let craneBaseY = min(H - 18 * unit, horizon + H * 0.018)
        let craneTopY = max(Double(env.topInset) + 12 * unit, safeGuard.minY - max(14 * unit, H * 0.035))
        var cranes: [CraneSpec] = []
        let leftCraneX = min(W * 0.075, max(W * 0.03, safeGuard.minX * 0.42))
        let rightCraneX = max(W * 0.925, min(W * 0.97, safeGuard.maxX + (W - safeGuard.maxX) * 0.42))
        if leftCraneX < safeGuard.minX - 9 * unit {
            let mastH = max(H * 0.14, craneBaseY - craneTopY)
            let hookRoom = max(0, safeGuard.minY - 8 * unit - (craneTopY + 14 * unit))
            cranes.append(CraneSpec(baseX: leftCraneX, baseY: craneBaseY, mastHeight: mastH,
                                    jib: min(W * 0.25, 332 * unit), direction: 1, phase: 0.4,
                                    hookDrop: min(min(H * 0.25, 118 * unit), hookRoom * 0.82)))
        }
        if rightCraneX > safeGuard.maxX + 9 * unit {
            let mastH = max(H * 0.14, craneBaseY - (craneTopY - H * 0.02))
            let hookRoom = max(0, safeGuard.minY - 8 * unit - ((craneTopY - H * 0.02) + 14 * unit))
            cranes.append(CraneSpec(baseX: rightCraneX, baseY: craneBaseY, mastHeight: mastH,
                                    jib: min(W * 0.22, 292 * unit), direction: -1, phase: 2.1,
                                    hookDrop: min(min(H * 0.21, 98 * unit), hookRoom * 0.82)))
        }
        // A smaller distant crane in whichever side margin has room, still outside the lyric box.
        let smallX = (safeGuard.minX > W * 0.23) ? W * 0.19 : (W - safeGuard.maxX > W * 0.23 ? W * 0.81 : -1)
        if smallX > 0, smallX < safeGuard.minX - 8 * unit || smallX > safeGuard.maxX + 8 * unit {
            let mastH = max(H * 0.10, craneBaseY - (craneTopY + H * 0.12))
            let hookRoom = max(0, safeGuard.minY - 8 * unit - (craneTopY + H * 0.12 + 10 * unit))
            cranes.append(CraneSpec(baseX: smallX, baseY: craneBaseY, mastHeight: mastH,
                                    jib: min(W * 0.15, 196 * unit), direction: smallX < W * 0.5 ? 1 : -1,
                                    phase: 4.3, hookDrop: min(H * 0.12, hookRoom * 0.75)))
        }
        // Two extra far-side tower cranes silhouette the wider built-out site. Their mast tops
        // stay above the lyric box's top edge so no steel can cross the words.
        let extraCranes: [(x: Double, side: Bool, heightFrac: Double, jibW: Double, phase: Double)] = [
            (W * 0.030, true, 0.64, 0.12, 5.1),
            (W * 0.970, false, 0.58, 0.11, 1.3),
        ]
        for extra in extraCranes {
            if extra.side, extra.x > safeGuard.minX - 10 * unit { continue }
            if !extra.side, extra.x < safeGuard.maxX + 10 * unit { continue }
            let candidateTop = craneTopY + H * (1 - extra.heightFrac) * 0.22
            let backTop = min(candidateTop, safeGuard.minY - 16 * unit)
            guard backTop > Double(env.topInset) + 6 * unit else { continue }
            let mastH = max(H * 0.08, craneBaseY - backTop)
            let hookRoom = max(0, safeGuard.minY - 8 * unit - (backTop + 12 * unit))
            cranes.append(CraneSpec(baseX: extra.x, baseY: craneBaseY, mastHeight: mastH,
                                    jib: min(W * extra.jibW, 170 * unit), direction: extra.side ? 1 : -1,
                                    phase: extra.phase, hookDrop: min(H * 0.09, hookRoom * 0.70)))
        }

        // Rising dust and weld sparks. Reduced on battery and when motion is reduced.
        let speckCount = env.reduceMotion ? 0 : (env.lowPower ? 34 : (immersive ? 156 : (env.surface == .preview ? 28 : 80)))
        var specks: [Speck] = []
        for _ in 0..<speckCount {
            specks.append(Speck(x: rand.range(0, W), y: rand.range(H * 0.12, H * 0.92),
                                size: rand.range(0.65, 2.5) * max(unit, 0.55),
                                speed: rand.range(0.18, 0.96), phase: rand.range(0, 6.28),
                                warm: rand.unit() < 0.48))
        }

        return Prepared(lines: lines, ambient: ambient, cranes: cranes, specks: specks,
                        events: events.sorted(), starts: starts, unit: unit, cell: baseCell,
                        width: W, height: H, stars: stars, siteFrames: siteFrames,
                        lightPoles: lightPoles, welds: welds, umeda: umeda, safeRect: safeRect, seed: env.seed)
    }

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas { ctx, _ in
            drawBackground(p, t: t, env: env, ctx: &ctx)
            drawCranes(p, t: t, env: env, ctx: &ctx)
            drawBackdropWash(p, env: env, ctx: &ctx)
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

    @inline(__always) private func frac(_ x: Double) -> Double { x - floor(x) }

    // MARK: - Scene drawing

    private func drawBackground(_ p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let c = env.colors
        let bg = env.albumBackground
        let deep = RGBA(0.014, 0.022, 0.038).mix(bg?.shadow ?? RGBA(0.02, 0.03, 0.05), 0.42)
        let mid = RGBA(0.048, 0.072, 0.108).mix(bg?.surface ?? RGBA(0.06, 0.09, 0.13), 0.35)
        let dusk = RGBA(0.10, 0.075, 0.10).mix(c.highlight, 0.18)
        let glow = c.highlight.alpha(0.22)
        let W = p.width, H = p.height

        // Deep twilight sky, warmer at the horizon where the city lights scatter.
        ctx.fill(Path(CGRect(x: 0, y: 0, width: W, height: H)),
                 with: .linearGradient(Gradient(stops: [
                    .init(color: deep.color, location: 0),
                    .init(color: mid.color, location: 0.42),
                    .init(color: deep.mix(dusk, 0.42).color, location: 0.78),
                    .init(color: deep.color, location: 1)
                 ]), startPoint: CGPoint(x: W * 0.5, y: 0), endPoint: CGPoint(x: W * 0.5, y: H)))

        // Stars sit behind the city haze and dissolve toward the horizon.
        drawStars(p, t: t, env: env, ctx: &ctx)

        // Horizon haze behind the skyline.
        let horizon = H * 0.84
        ctx.fill(Path(CGRect(x: 0, y: horizon - H * 0.34, width: W, height: H * 0.54)),
                 with: .radialGradient(Gradient(colors: [glow.color, c.secondary.alpha(0.10).color, .clear]),
                                       center: CGPoint(x: W * 0.5, y: horizon * 0.84), startRadius: 0,
                                       endRadius: W * 0.58))

        // Blueprint grid: fine drafting lines, a stronger datum and dimension ticks.
        let gridStep = max(22, 46 * p.unit)
        var grid = Path()
        var y = horizon.truncatingRemainder(dividingBy: gridStep)
        while y < H { grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: W, y: y)); y += gridStep }
        var x = W.truncatingRemainder(dividingBy: gridStep) * 0.5
        while x < W { grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: H)); x += gridStep }
        ctx.stroke(grid, with: .color(RGBA(0.55, 0.74, 0.94).mix(c.highlight, 0.20).alpha(0.085).color),
                   lineWidth: 0.7)

        var datum = Path()
        datum.move(to: CGPoint(x: 0, y: horizon))
        datum.addLine(to: CGPoint(x: W, y: horizon))
        ctx.stroke(datum, with: .color(c.secondary.alpha(0.34).color), lineWidth: 1.1)
        for tick in stride(from: 0.0, through: W, by: gridStep * 4) {
            var mark = Path()
            mark.move(to: CGPoint(x: tick, y: horizon - 5 * p.unit))
            mark.addLine(to: CGPoint(x: tick, y: horizon + 7 * p.unit))
            ctx.stroke(mark, with: .color(c.highlight.alpha(0.26).color), lineWidth: 0.9)
        }

        // Distant skyline: varied crowns and antennas, with tiny lit windows.
        let drift = env.reduceMotion ? 0.0 : sin(t * 0.055) * 3.0 * p.unit
        let body = RGBA(0.032, 0.048, 0.070).mix(c.secondary, 0.14)
        let bodyNear = RGBA(0.024, 0.036, 0.054).mix(c.secondary, 0.10)
        let rim = c.highlight.alpha(0.16)
        let farWin = c.highlight.alpha(0.36)
        var bodies = Path()
        var bodiesNear = Path()
        var roofs = Path()
        var antennas = Path()
        var farWindows = Path()
        for (i, b) in p.ambient.enumerated() {
            let x0 = b.x + drift * (0.4 + 0.6 * Self.hash01(b.seed, 1))
            let rect = CGRect(x: x0, y: b.top, width: b.width, height: horizon - b.top)
            if i % 3 == 0 { bodiesNear.addRect(rect) } else { bodies.addRect(rect) }
            // Roof shapes: flat, stepped shoulder or a slim crown block.
            switch b.crown {
            case 1:
                roofs.addRect(CGRect(x: x0 + b.width * 0.16, y: b.top - 8 * p.unit, width: b.width * 0.68, height: 8 * p.unit))
            case 2:
                roofs.addRect(CGRect(x: x0 + b.width * 0.3, y: b.top - 15 * p.unit, width: b.width * 0.4, height: 15 * p.unit))
            case 3:
                roofs.addRect(CGRect(x: x0, y: b.top - 5 * p.unit, width: b.width * 0.22, height: 5 * p.unit))
                roofs.addRect(CGRect(x: x0 + b.width * 0.78, y: b.top - 5 * p.unit, width: b.width * 0.22, height: 5 * p.unit))
            default: break
            }
            if b.antenna > 0 {
                let ax = x0 + b.width * (0.35 + 0.3 * Self.hash01(b.seed, 7))
                antennas.move(to: CGPoint(x: ax, y: b.top - (b.crown == 2 ? 15 * p.unit : 0)))
                antennas.addLine(to: CGPoint(x: ax, y: b.top - b.antenna))
            }
            let ww = b.width / Double(max(b.columns, 1)) * 0.40
            let wh = (horizon - b.top) / Double(max(b.rows, 1)) * 0.30
            for r in 0..<b.rows {
                for col in 0..<b.columns {
                    let h = Self.hash01(b.seed, UInt64(r * 97 + col * 31 + 5))
                    guard h > 0.58 else { continue }
                    let wx = x0 + (Double(col) + 0.30) * b.width / Double(max(b.columns, 1))
                    let wy = b.top + (Double(r) + 0.35) * (horizon - b.top) / Double(max(b.rows, 1))
                    farWindows.addRect(CGRect(x: wx, y: wy, width: max(1.2, ww), height: max(1.2, wh)))
                }
            }
        }
        ctx.fill(bodies, with: .color(body.alpha(0.84).color))
        ctx.fill(bodiesNear, with: .color(bodyNear.alpha(0.88).color))
        ctx.fill(roofs, with: .color(body.alpha(0.86).color))
        ctx.stroke(antennas, with: .color(rim.color), lineWidth: 0.75)
        ctx.stroke(bodies, with: .color(rim.color), lineWidth: 0.65)
        ctx.fill(farWindows, with: .color(farWin.color))

        // A low horizon gradient anchors the site.
        ctx.fill(Path(CGRect(x: 0, y: horizon, width: W, height: H - horizon)),
                 with: .linearGradient(Gradient(colors: [deep.mix(c.secondary, 0.12).alpha(0.72).color, deep.alpha(0.97).color]),
                                       startPoint: CGPoint(x: W * 0.5, y: horizon), endPoint: CGPoint(x: W * 0.5, y: H)))

        // Cyberpunk layer over the skyline: neon signs, holo billboards, coloured rim light
        // and rain. Rain and billboards are kept out of the protected lyric box.
        drawCyberpunkSky(p, t: t, env: env, horizon: horizon, ctx: &ctx)

        // Site ground: receding slab joints, hoarding, wet neon reflections and steel frames.
        drawSiteGround(p, env: env, horizon: horizon, ctx: &ctx)
        drawCyberpunkGround(p, t: t, env: env, horizon: horizon, ctx: &ctx)
        drawSiteFrames(p, t: t, env: env, horizon: horizon, ctx: &ctx)
        // The Umeda Sky Building, tucked into the skyline on the right. Drawn after the unfinished
        // site frames so its twin towers and Floating Garden ring stay visible.
        drawUmeda(p, t: t, env: env, drift: drift, ctx: &ctx)
        // Unmistakable construction props (site sign, hard hat, barriers, cones, excavator)
        // live only in clear space outside the lyric box.
        drawConstructionProps(p, t: t, env: env, horizon: horizon, ctx: &ctx)
        drawLightPoles(p, t: t, env: env, ctx: &ctx)
        drawWeldFlashes(p, t: t, env: env, ctx: &ctx)
    }

    private func drawStars(_ p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        guard !p.stars.isEmpty else { return }
        var low = Path(), mid = Path(), high = Path()
        for s in p.stars {
            let tw = env.reduceMotion ? 0.6 : 0.5 + 0.5 * sin(t * s.twinkle + s.phase)
            let pt = CGPoint(x: s.x, y: s.y)
            let r = max(0.45, s.size * (0.72 + 0.42 * tw))
            let rect = CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)
            if tw > 0.72 { high.addEllipse(in: rect) }
            else if tw > 0.36 { mid.addEllipse(in: rect) }
            else { low.addEllipse(in: rect) }
        }
        let c = env.colors
        ctx.fill(low, with: .color(RGBA(0.75, 0.84, 1.0).alpha(0.22).color))
        ctx.fill(mid, with: .color(c.text.alpha(0.42).color))
        ctx.fill(high, with: .color(RGBA(1.0, 0.93, 0.82).alpha(0.78).color))
    }

    private func drawUmeda(_ p: Prepared, t: Double, env: StyleEnvironment,
                           drift: Double, ctx: inout GraphicsContext) {
        let u = p.umeda
        let tw = u.towerWidth, gap = u.gap, h = u.height
        guard tw > 1, h > 4 else { return }
        let top = u.baseY - h
        let ringW0 = (tw * 2 + gap) * 1.12
        let halfRing = ringW0 * 0.5 + 6
        var cx = min(max(u.centerX + drift * 0.30, halfRing + 4), p.width - halfRing - 4)
        // Slide the landmark into the nearest side margin if the lyric box reaches its usual
        // spot; skip it entirely if neither margin is wide enough for it to clear the words.
        if cx + halfRing > p.safeRect.minX && cx - halfRing < p.safeRect.maxX {
            let rightCx = p.safeRect.maxX + halfRing + 8
            let leftCx = p.safeRect.minX - halfRing - 8
            if rightCx <= p.width - halfRing - 2 { cx = rightCx }
            else if leftCx >= halfRing + 2 { cx = leftCx }
            else { return }
        }
        let leftX = cx - gap * 0.5 - tw
        let rightX = cx + gap * 0.5
        let uUnit = max(p.unit, 0.55)
        let c = env.colors
        let secondary = c.secondary
        let body = RGBA(0.048, 0.068, 0.094).mix(secondary, 0.15)
        let bodyLit = RGBA(0.065, 0.086, 0.112).mix(c.highlight, 0.07)
        let rim = c.highlight.alpha(0.30)
        let coolRim = RGBA(0.55, 0.73, 0.92).alpha(0.22)

        // Two slim shafts, each with a light edge and fine mullions.
        var towers = Path()
        var litEdges = Path()
        var mullions = Path()
        var windows = Path()
        let floors = max(7, Int(h / (11 * uUnit)))
        for (side, tx) in [(0, leftX), (1, rightX)] {
            let inset = 1.2 * uUnit
            let rect = CGRect(x: tx, y: top + 2 * uUnit, width: tw, height: u.baseY - top - 2 * uUnit)
            towers.addRect(rect)
            // Crown shoulder on the outside edge of each tower.
            let shoulderW = tw * 0.34
            let sx = side == 0 ? tx : tx + tw - shoulderW
            towers.addRect(CGRect(x: sx, y: top - 5 * uUnit, width: shoulderW, height: 7 * uUnit))
            litEdges.move(to: CGPoint(x: tx + inset, y: top + 2 * uUnit))
            litEdges.addLine(to: CGPoint(x: tx + inset, y: u.baseY))
            if side == 1 {
                litEdges.move(to: CGPoint(x: tx + tw - inset, y: top + 2 * uUnit))
                litEdges.addLine(to: CGPoint(x: tx + tw - inset, y: u.baseY))
            }
            for col in 0..<3 {
                let mx = tx + tw * Double(col + 1) / 4
                mullions.move(to: CGPoint(x: mx, y: top + 5 * uUnit))
                mullions.addLine(to: CGPoint(x: mx, y: u.baseY - 2 * uUnit))
            }
            for r in 0..<floors {
                let fy = top + 8 * uUnit + Double(r) * (u.baseY - top - 12 * uUnit) / Double(max(floors, 1))
                mullions.move(to: CGPoint(x: tx, y: fy))
                mullions.addLine(to: CGPoint(x: tx + tw, y: fy))
                for col in 0..<3 {
                    let seed = UInt64(side * 137 + r * 31 + col * 7 + 3)
                    guard Self.hash01(env.seed &+ 0x554D454441, seed) > 0.56 else { continue }
                    let wx = tx + tw * (Double(col) + 0.26) / 3.2
                    let wy = fy + 2.2 * uUnit
                    windows.addRect(CGRect(x: wx, y: wy, width: tw / 5.2, height: max(1.2, 3.8 * uUnit)))
                }
            }
        }
        ctx.fill(towers, with: .linearGradient(Gradient(colors: [bodyLit.color, body.color]),
                                               startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: u.baseY)))
        ctx.stroke(towers, with: .color(coolRim.color), lineWidth: 0.7)
        ctx.stroke(mullions, with: .color(secondary.alpha(0.24).color), lineWidth: 0.55)
        ctx.stroke(litEdges, with: .color(rim.color), lineWidth: 0.8)
        ctx.fill(windows, with: .color(c.highlight.alpha(0.55).color))

        // The Floating Garden: a ring bridge linking both tower crowns.
        let ringW = (tw * 2 + gap) * 1.12
        let ringH = max(tw * 0.54, 9 * uUnit)
        let ringC = CGPoint(x: cx, y: top + ringH * 0.66)
        let ringRect = CGRect(x: ringC.x - ringW / 2, y: ringC.y - ringH / 2, width: ringW, height: ringH)
        let ringLine = max(1.8 * uUnit, tw * 0.27)
        let ring = Path(ellipseIn: ringRect)
        ctx.stroke(ring, with: .color(body.alpha(0.10).color), lineWidth: ringLine + 2.4 * uUnit)
        ctx.stroke(ring, with: .color(bodyLit.alpha(0.96).color), lineWidth: ringLine)
        ctx.stroke(ring, with: .color(rim.alpha(0.48).color), lineWidth: 0.9 * uUnit)
        let inner = Path(ellipseIn: ringRect.insetBy(dx: ringLine * 0.58, dy: ringLine * 0.58))
        ctx.stroke(inner, with: .color(coolRim.alpha(0.42).color), lineWidth: 0.65 * uUnit)
        // A narrow connecting deck just below the ring.
        let deckY = ringC.y + ringH * 0.34
        let deck = Path(roundedRect: CGRect(x: leftX - 2.5 * uUnit, y: deckY, width: rightX + tw - leftX + 5 * uUnit,
                                            height: max(1.6 * uUnit, 3.2 * uUnit)), cornerRadius: 1 * uUnit)
        ctx.fill(deck, with: .color(bodyLit.alpha(0.92).color))
        ctx.stroke(deck, with: .color(rim.alpha(0.38).color), lineWidth: 0.6)
        // Tiny warm lamps dotted around the ring give the silhouette its signature glow.
        var lamps = Path()
        for i in 0..<11 {
            let ang = Double.pi * 0.08 + Double(i) / 10 * Double.pi * 0.84
            let pt = CGPoint(x: ringC.x + cos(ang) * ringW * 0.47, y: ringC.y + sin(ang) * ringH * 0.52)
            lamps.addEllipse(in: CGRect(x: pt.x - 1.0 * uUnit, y: pt.y - 1.0 * uUnit,
                                        width: 2.0 * uUnit, height: 2.0 * uUnit))
        }
        ctx.fill(lamps, with: .color(c.highlight.alpha(0.62).color))
        // Slow aviation beacon at the crown.
        let blink = env.reduceMotion ? 0.55 : 0.30 + 0.70 * pow(max(0, sin(t * 1.7 + 1.2)), 5)
        let bp = CGPoint(x: cx, y: ringC.y - ringH * 0.5 - 2.5 * uUnit)
        let br = max(1.3, 2.2 * uUnit)
        ctx.fill(FX.circle(bp, br * 3.4), with: .radialGradient(Gradient(colors: [RGBA(1.0, 0.32, 0.2, 0.34 * blink).color, .clear]),
                                                                 center: bp, startRadius: 0, endRadius: br * 3.4))
        ctx.fill(FX.circle(bp, br), with: .color(RGBA(1.0, 0.42, 0.28, 0.55 + 0.45 * blink).color))
    }

    private func drawSiteGround(_ p: Prepared, env: StyleEnvironment, horizon: Double, ctx: inout GraphicsContext) {
        let W = p.width, H = p.height
        let c = env.colors
        let u = max(p.unit, 0.55)
        // Receding slab joints on the ground plane.
        var joints = Path()
        let vanish = CGPoint(x: W * 0.5, y: horizon - H * 0.08)
        for i in -5...5 {
            let bx = W * 0.5 + Double(i) * W * 0.16
            joints.move(to: vanish)
            joints.addLine(to: CGPoint(x: bx, y: H))
        }
        for k in 1...3 {
            let f = Double(k) / 4.0
            let yy = horizon + (H - horizon) * f * f
            joints.move(to: CGPoint(x: 0, y: yy))
            joints.addLine(to: CGPoint(x: W, y: yy))
        }
        ctx.stroke(joints, with: .color(c.secondary.alpha(0.11).color), lineWidth: 0.7)

        // Site hoarding fence along the horizon.
        var fence = Path()
        let fenceY = horizon + 2.5 * u
        let fenceH = max(6 * u, H * 0.022)
        fence.move(to: CGPoint(x: 0, y: fenceY))
        fence.addLine(to: CGPoint(x: W, y: fenceY))
        let posts = max(12, Int(W / (44 * u)))
        for i in 0...posts {
            let x = W * Double(i) / Double(posts)
            fence.move(to: CGPoint(x: x, y: fenceY - fenceH))
            fence.addLine(to: CGPoint(x: x, y: fenceY + 2 * u))
        }
        fence.move(to: CGPoint(x: 0, y: fenceY - fenceH))
        fence.addLine(to: CGPoint(x: W, y: fenceY - fenceH))
        ctx.stroke(fence, with: .color(RGBA(0.50, 0.62, 0.72).mix(c.secondary, 0.25).alpha(0.25).color), lineWidth: 0.8)
    }

    private func drawSiteFrames(_ p: Prepared, t: Double, env: StyleEnvironment, horizon: Double, ctx: inout GraphicsContext) {
        guard !p.siteFrames.isEmpty else { return }
        let c = env.colors
        let u = max(p.unit, 0.55)
        let warm = RGBA(1.0, 0.72, 0.36).mix(c.highlight, 0.35)
        let concrete = RGBA(0.035, 0.05, 0.068).mix(c.secondary, 0.12)
        let steel = RGBA(0.55, 0.65, 0.74).mix(c.secondary, 0.30)
        for frame in p.siteFrames {
            let baseY = horizon + p.height * 0.030
            let x0 = frame.x - frame.width * 0.5
            let top = baseY - frame.height
            let w = frame.width
            let h = frame.height
            let capH0 = max(6 * u, h * 0.08)
            let frameBox = CGRect(x: x0 - 4 * u, y: top - capH0 - 2 * u, width: w + 8 * u, height: h + capH0 + 4 * u)
            guard !frameBox.insetBy(dx: -8 * u, dy: -6 * u).intersects(p.safeRect) else { continue }
            let bay = w / Double(max(frame.bays, 1))
            let floorH = h / Double(max(frame.floors, 1))
            // Lower floors are already built out: glass curtain wall, cladding and lit windows.
            // The upper floors stay open steel and scaffold, so the site looks well under way.
            let builtRatio = 0.56 + 0.32 * Self.hash01(frame.seed, 911)
            let builtFloors = max(2, min(frame.floors - 1, Int(Double(frame.floors) * builtRatio)))
            let openFloors = max(1, frame.floors - builtFloors)
            let builtTop = top + Double(openFloors) * floorH
            let inset = w * 0.08
            let glass = RGBA(0.07, 0.12, 0.17).mix(c.secondary, 0.22)
            let glassLitWarm = warm
            let glassLitCool = RGBA(0.52, 0.78, 1.0).mix(c.highlight, 0.24)
            // Dark unfinished mass behind the open frame.
            ctx.fill(Path(roundedRect: CGRect(x: x0 + inset, y: top + h * 0.12, width: w - inset * 2, height: h * 0.88),
                          cornerRadius: 1),
                     with: .linearGradient(Gradient(colors: [concrete.mix(c.secondary, 0.12).alpha(0.62).color, concrete.alpha(0.78).color]),
                                           startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: baseY)))
            let builtRect = CGRect(x: x0 + inset * 0.55, y: builtTop, width: w - inset * 1.1, height: max(1, baseY - builtTop))
            ctx.fill(Path(roundedRect: builtRect, cornerRadius: 1.5),
                     with: .linearGradient(Gradient(colors: [glass.alpha(0.82).color, glass.mix(c.highlight, 0.10).alpha(0.62).color, concrete.alpha(0.90).color]),
                                           startPoint: CGPoint(x: builtRect.minX, y: builtRect.minY),
                                           endPoint: CGPoint(x: builtRect.maxX, y: builtRect.maxY)))
            // Lit window grid across every completed floor.
            var closeWindows = Path()
            var warmWindows = Path()
            var coolWindows = Path()
            var mullions = Path()
            let wCols = max(4, frame.bays * 2)
            let wRows = builtFloors * 2
            let cellW = builtRect.width / Double(wCols)
            let cellH = builtRect.height / Double(max(wRows, 1))
            for col in 0...wCols {
                let mx = builtRect.minX + Double(col) * cellW
                mullions.move(to: CGPoint(x: mx, y: builtRect.minY))
                mullions.addLine(to: CGPoint(x: mx, y: builtRect.maxY))
            }
            for r in 0..<wRows {
                for col in 0..<wCols {
                    let hsh = Self.hash01(frame.seed, UInt64(r * 131 + col * 17 + 3))
                    guard hsh > 0.46 else { continue }
                    let wr = CGRect(x: builtRect.minX + (Double(col) + 0.22) * cellW,
                                    y: builtRect.minY + (Double(r) + 0.22) * cellH,
                                    width: max(1.1, cellW * 0.56), height: max(1.1, cellH * 0.46))
                    if hsh > 0.78 { closeWindows.addRect(wr) } else if hsh > 0.62 { warmWindows.addRect(wr) } else { coolWindows.addRect(wr) }
                }
            }
            ctx.fill(closeWindows, with: .color(glassLitWarm.alpha(0.24).color))
            ctx.fill(warmWindows, with: .color(glassLitWarm.alpha(0.64).color))
            ctx.fill(coolWindows, with: .color(glassLitCool.alpha(0.46).color))
            ctx.stroke(mullions, with: .color(steel.alpha(0.12).color), lineWidth: 0.55)
            var slabs = Path()
            var columns = Path()
            var braces = Path()
            var netting = Path()
            for b in 0...frame.bays {
                let cx = x0 + Double(b) * bay
                columns.move(to: CGPoint(x: cx, y: top))
                columns.addLine(to: CGPoint(x: cx, y: baseY))
            }
            // Open upper floors get denser cross-bracing and safety netting.
            let netCols = frame.bays * 2
            for col in 0...netCols {
                let nx = x0 + w * Double(col) / Double(max(netCols, 1))
                netting.move(to: CGPoint(x: nx, y: top))
                netting.addLine(to: CGPoint(x: nx, y: builtTop))
            }
            for f in 0..<openFloors {
                let ny = top + Double(f) * floorH
                netting.move(to: CGPoint(x: x0, y: ny + floorH * 0.5))
                netting.addLine(to: CGPoint(x: x0 + w, y: ny + floorH * 0.5))
            }
            for f in 0...frame.floors {
                let yy = top + Double(f) * floorH
                slabs.move(to: CGPoint(x: x0, y: yy))
                slabs.addLine(to: CGPoint(x: x0 + w, y: yy))
            }
            // A few open bays get cross-bracing; the rest stay concrete slabs.
            for f in 0..<frame.floors {
                for b in 0..<frame.bays {
                    let seed = UInt64(f * 37 + b * 11 + 5)
                    let threshold = f < openFloors ? 0.48 : 0.68
                    guard Self.hash01(frame.seed, seed) > threshold else { continue }
                    let bx0 = x0 + Double(b) * bay
                    let by0 = top + Double(f) * floorH
                    braces.move(to: CGPoint(x: bx0, y: by0))
                    braces.addLine(to: CGPoint(x: bx0 + bay, y: by0 + floorH))
                    braces.move(to: CGPoint(x: bx0 + bay, y: by0))
                    braces.addLine(to: CGPoint(x: bx0, y: by0 + floorH))
                }
            }
            ctx.stroke(slabs, with: .color(steel.alpha(0.22).color), lineWidth: 0.85)
            ctx.stroke(columns, with: .color(steel.alpha(0.18).color), lineWidth: 0.8)
            ctx.stroke(braces, with: .color(warm.alpha(0.15).color), lineWidth: 0.65)
            ctx.stroke(netting, with: .color(steel.alpha(0.15).color), lineWidth: 0.55)
            // Scaffold cage outlines at the top of each unfinished frame.
            var scaffold = Path()
            let capH = max(6 * u, h * 0.08)
            scaffold.addRect(CGRect(x: x0 - 2 * u, y: top - capH, width: w + 4 * u, height: capH))
            let scafBays = max(2, frame.bays + 1)
            for b in 0...scafBays {
                let cx = x0 - 2 * u + (w + 4 * u) * Double(b) / Double(scafBays)
                scaffold.move(to: CGPoint(x: cx, y: top - capH))
                scaffold.addLine(to: CGPoint(x: cx, y: top))
            }
            ctx.stroke(scaffold, with: .color(steel.alpha(0.24).color), lineWidth: 0.7)
            // Rooftop plant and a slim antenna crown the frame, with a red aircraft beacon.
            let roofBox = CGRect(x: x0 + w * 0.34, y: top - capH - max(4 * u, h * 0.035), width: w * 0.28, height: max(4 * u, h * 0.035))
            ctx.fill(Path(roundedRect: roofBox, cornerRadius: 1), with: .color(concrete.mix(steel, 0.32).alpha(0.9).color))
            var mast = Path()
            let mastX = x0 + w * 0.62
            mast.move(to: CGPoint(x: mastX, y: roofBox.minY))
            mast.addLine(to: CGPoint(x: mastX, y: roofBox.minY - h * 0.11))
            ctx.stroke(mast, with: .color(steel.alpha(0.55).color), lineWidth: max(0.7, 1.0 * u))
            let beaconP = CGPoint(x: mastX, y: roofBox.minY - h * 0.11)
            let beaconBlink = env.reduceMotion ? 0.55 : 0.25 + 0.75 * pow(max(0, sin(t * 2.2 + Double(frame.seed % 13))), 5)
            let beaconR = max(1.2, 2.2 * u)
            ctx.fill(FX.circle(beaconP, beaconR * 3.8), with: .radialGradient(
                Gradient(colors: [RGBA(1.0, 0.28, 0.18, 0.42 * beaconBlink).color, .clear]),
                center: beaconP, startRadius: 0, endRadius: beaconR * 3.8))
            ctx.fill(FX.circle(beaconP, beaconR), with: .color(RGBA(1.0, 0.38, 0.24, 0.45 + 0.55 * beaconBlink).color))
            // Work lights hang from the upper floors, pulsing gently.
            for k in 0..<3 {
                let seed = UInt64(k * 53 + 9)
                let lx = x0 + w * (0.20 + 0.60 * Self.hash01(frame.seed, seed))
                let ly = top + h * (0.14 + 0.34 * Self.hash01(frame.seed, seed + 1))
                let pulse = env.reduceMotion ? 0.6 : 0.55 + 0.45 * sin(t * (0.9 + 0.5 * Double(k)) + Double(frame.seed % 7))
                let r = max(1.0, 1.35 * u)
                let glowR = max(5 * u, 10 * u)
                ctx.fill(FX.circle(CGPoint(x: lx, y: ly), glowR), with: .radialGradient(
                    Gradient(colors: [warm.alpha(0.22 * pulse).color, .clear]),
                    center: CGPoint(x: lx, y: ly), startRadius: 0, endRadius: glowR))
                ctx.fill(FX.circle(CGPoint(x: lx, y: ly), r), with: .color(warm.mix(RGBA(1, 1, 1), 0.45).alpha(0.45 + 0.5 * pulse).color))
            }
        }
    }

    private func drawLightPoles(_ p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        guard !p.lightPoles.isEmpty else { return }
        let c = env.colors
        let u = max(p.unit, 0.55)
        let steel = RGBA(0.45, 0.55, 0.65).mix(c.secondary, 0.35)
        let lamp = RGBA(1.0, 0.86, 0.58).mix(c.highlight, 0.32)
        let sweep = env.reduceMotion ? 0.0 : 0.05 * sin(t * 0.22)
        for pole in p.lightPoles {
            let base = CGPoint(x: pole.x, y: pole.baseY)
            let head = CGPoint(x: pole.x + pole.lean * pole.height, y: pole.baseY - pole.height)
            let flick = env.reduceMotion ? 1.0 : 0.86 + 0.14 * sin(t * 0.75 + pole.phase)
            var stand = Path()
            stand.move(to: base)
            stand.addLine(to: head)
            // Tiny crossbar and lamp housing.
            var bar = Path()
            bar.move(to: CGPoint(x: head.x - 5 * u, y: head.y))
            bar.addLine(to: CGPoint(x: head.x + 5 * u, y: head.y))
            ctx.stroke(stand, with: .color(steel.alpha(0.55).color), lineWidth: 1.2 * max(u, 0.7))
            ctx.stroke(bar, with: .color(steel.alpha(0.6).color), lineWidth: 1.1 * max(u, 0.7))

            // A low, soft beam aimed outward off the side of the frame, strictly away from the
            // protected lyric box.
            let leftPole = pole.x < p.width * 0.5
            let ang = (leftPole ? .pi - 0.26 : 0.26) + sweep * (leftPole ? -1 : 1)
            let reach = pole.height * 1.55
            let edgeA = CGPoint(x: head.x + cos(ang - 0.15) * reach, y: head.y + sin(ang - 0.15) * reach)
            let edgeB = CGPoint(x: head.x + cos(ang + 0.15) * reach, y: head.y + sin(ang + 0.15) * reach)
            let coneBox = CGRect(x: min(head.x, edgeA.x, edgeB.x), y: min(head.y, edgeA.y, edgeB.y),
                                 width: max(head.x, edgeA.x, edgeB.x) - min(head.x, edgeA.x, edgeB.x),
                                 height: max(head.y, edgeA.y, edgeB.y) - min(head.y, edgeA.y, edgeB.y))
            if !coneBox.intersects(p.safeRect.insetBy(dx: -6 * u, dy: -6 * u)) {
                var cone = Path()
                cone.move(to: head)
                cone.addLine(to: edgeA)
                cone.addLine(to: edgeB)
                cone.closeSubpath()
                ctx.fill(cone, with: .linearGradient(
                    Gradient(colors: [lamp.alpha(0.13 * flick).color, lamp.alpha(0.025 * flick).color, .clear]),
                    startPoint: head, endPoint: CGPoint(x: (edgeA.x + edgeB.x) * 0.5, y: (edgeA.y + edgeB.y) * 0.5)))
            }

            let glowR = max(18 * u, pole.height * 0.16)
            ctx.fill(FX.circle(head, glowR), with: .radialGradient(
                Gradient(colors: [lamp.alpha(0.34 * flick).color, lamp.alpha(0.10 * flick).color, .clear]),
                center: head, startRadius: 0, endRadius: glowR))
            ctx.fill(Path(roundedRect: CGRect(x: head.x - 5.5 * u, y: head.y - 2.2 * u, width: 11 * u, height: 4.4 * u),
                          cornerRadius: 1.2 * u),
                     with: .color(lamp.mix(RGBA(1, 1, 1), 0.5).alpha(0.82 * flick).color))
        }
    }

    private func drawWeldFlashes(_ p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        guard !env.reduceMotion, !env.lowPower, !p.welds.isEmpty else { return }
        let u = max(p.unit, 0.55)
        let weldGuard = p.safeRect.insetBy(dx: -36 * u, dy: -32 * u)
        for weld in p.welds {
            let wave = sin(t * weld.rate * 2 * .pi + weld.phase)
            let flash = pow(max(0, wave), 22)
            guard flash > 0.015 else { continue }
            let pt = CGPoint(x: weld.x, y: weld.y)
            guard !weldGuard.contains(pt) else { continue }
            let glowR = max(16 * u, 30 * u * (0.45 + 0.55 * flash))
            ctx.fill(FX.circle(pt, glowR), with: .radialGradient(
                Gradient(colors: [RGBA(0.78, 0.88, 1.0, 0.42 * flash).color, RGBA(1.0, 0.74, 0.38, 0.14 * flash).color, .clear]),
                center: pt, startRadius: 0, endRadius: glowR))
            var star = Path()
            let arm = max(3.5 * u, 11 * u * flash)
            star.move(to: CGPoint(x: pt.x - arm, y: pt.y)); star.addLine(to: CGPoint(x: pt.x + arm, y: pt.y))
            star.move(to: CGPoint(x: pt.x, y: pt.y - arm)); star.addLine(to: CGPoint(x: pt.x, y: pt.y + arm))
            ctx.stroke(star, with: .color(RGBA(0.92, 0.96, 1.0, 0.80).color), lineWidth: max(0.7, 1.2 * u))
            ctx.fill(FX.circle(pt, max(1.0, 2.0 * u)), with: .color(.white))
        }
    }

    // MARK: - Hazard graphics and cyberpunk background

    /// A high-visibility panel with diagonal hazard stripes. Used for barriers, fencing tape,
    /// the site sign border and crane hooks so every part of the site reads as construction.
    private func drawHazardBar(_ ctx: inout GraphicsContext, rect: CGRect, base: RGBA, stripe: RGBA,
                               unit: Double, horizontal: Bool = false) {
        guard rect.width > 0.6, rect.height > 0.6 else { return }
        _ = horizontal
        let shape = Path(roundedRect: rect, cornerRadius: min(rect.height * 0.22, 3.5 * unit))
        ctx.fill(shape, with: .color(base.color))
        var clip = ctx
        clip.clip(to: shape)
        var stripes = Path()
        let step = max(5.0 * unit, rect.height * 1.15)
        let slant = rect.height * 0.92
        var x = rect.minX - slant - step
        while x < rect.maxX + slant + step {
            stripes.move(to: CGPoint(x: x, y: rect.maxY))
            stripes.addLine(to: CGPoint(x: x + slant, y: rect.minY))
            stripes.addLine(to: CGPoint(x: x + slant + step * 0.48, y: rect.minY))
            stripes.addLine(to: CGPoint(x: x + step * 0.48, y: rect.maxY))
            stripes.closeSubpath()
            x += step
        }
        clip.fill(stripes, with: .color(stripe.color))
        ctx.stroke(shape, with: .color(RGBA(0, 0, 0, 0.46).color), lineWidth: max(0.55, 0.8 * unit))
    }

    private func drawCyberpunkSky(_ p: Prepared, t: Double, env: StyleEnvironment, horizon: Double,
                                  ctx: inout GraphicsContext) {
        let W = p.width, H = p.height
        let u = max(p.unit, 0.55)
        let top = Double(env.topInset)
        let cyan = RGBA(0.10, 0.86, 1.0)
        let magenta = RGBA(1.0, 0.18, 0.72)
        let violet = RGBA(0.52, 0.28, 1.0)
        let white = RGBA(0.95, 0.98, 1.0)
        let safe = p.safeRect.insetBy(dx: -10 * u, dy: -10 * u)
        let motion = env.reduceMotion ? 0.0 : 1.0
        let breathe = env.reduceMotion ? 0.65 : 0.5 + 0.5 * sin(t * 0.55)

        // Coloured side haze: magenta from the left, cyan from the right, violet across the horizon.
        ctx.fill(Path(CGRect(x: 0, y: horizon - H * 0.55, width: W * 0.52, height: H * 0.64)),
                 with: .radialGradient(Gradient(colors: [magenta.alpha(0.15 + 0.05 * breathe).color,
                                                          violet.alpha(0.06).color, magenta.alpha(0).color]),
                                       center: CGPoint(x: 0, y: horizon * 0.85), startRadius: 0, endRadius: W * 0.46))
        ctx.fill(Path(CGRect(x: W * 0.48, y: horizon - H * 0.55, width: W * 0.52, height: H * 0.64)),
                 with: .radialGradient(Gradient(colors: [cyan.alpha(0.15 + 0.05 * breathe).color,
                                                          violet.alpha(0.05).color, cyan.alpha(0).color]),
                                       center: CGPoint(x: W, y: horizon * 0.85), startRadius: 0, endRadius: W * 0.46))
        ctx.fill(Path(CGRect(x: 0, y: horizon - H * 0.16, width: W, height: H * 0.20)),
                 with: .linearGradient(Gradient(colors: [.clear, magenta.alpha(0.09 + 0.03 * breathe).color,
                                                          cyan.alpha(0.08 + 0.03 * breathe).color, .clear]),
                                       startPoint: CGPoint(x: 0, y: horizon - H * 0.16),
                                       endPoint: CGPoint(x: 0, y: horizon + H * 0.04)))

        // Vertical neon signs bolted to the skyline towers. They stay outside the lyric box.
        let drift = motion * sin(t * 0.055) * 3.0 * u
        for (i, b) in p.ambient.enumerated() where i % 2 == 0 {
            guard b.top < horizon - 16 * u else { continue }
            let x0 = b.x + drift * (0.4 + 0.6 * Self.hash01(b.seed, 1))
            let h1 = Self.hash01(b.seed, 23)
            let h2 = Self.hash01(b.seed, 29)
            let signW = max(3.2 * u, min(7.5 * u, b.width * 0.15))
            let signH = max(16 * u, min(horizon - b.top - 8 * u, (30 + 58 * h1) * u))
            let sx = x0 + b.width * (0.20 + 0.55 * h2)
            let sy = b.top + max(4 * u, (horizon - b.top) * 0.12)
            let rect = CGRect(x: sx, y: sy, width: signW, height: signH)
            guard rect.minX > 2, rect.maxX < W - 2, !rect.insetBy(dx: -5 * u, dy: -5 * u).intersects(safe) else { continue }
            let col = i % 4 == 0 ? magenta : (i % 4 == 2 ? cyan : RGBA(1.0, 0.62, 0.16))
            let flick = env.reduceMotion ? 0.86 : 0.68 + 0.32 * abs(sin(t * (1.1 + 1.3 * h1) + Double(i) * 1.7))
            ctx.fill(Path(roundedRect: rect, cornerRadius: 1.2 * u), with: .color(RGBA(0.02, 0.025, 0.045, 0.84).color))
            ctx.fill(Path(roundedRect: rect.insetBy(dx: -2.2 * u, dy: -2.2 * u), cornerRadius: 2.2 * u),
                     with: .color(col.alpha(0.12 * flick).color))
            ctx.stroke(Path(roundedRect: rect, cornerRadius: 1.2 * u), with: .color(col.alpha(0.62 * flick).color),
                       lineWidth: max(0.65, 0.95 * u))
            // Stacked neon glyph blocks run down the sign like vertical East-Asian lettering.
            var glyphs = Path()
            var bars = Path()
            let glyphCount = max(2, Int(signH / (8 * u)))
            for k in 0..<glyphCount {
                let gy = rect.minY + (Double(k) + 0.5) * signH / Double(glyphCount)
                let gw = signW * 0.56
                let gh = min(signH / Double(glyphCount) * 0.52, 4.6 * u)
                let off = (k % 2 == 0 ? -1 : 1) * signW * 0.08
                let gr = CGRect(x: rect.midX + off - gw * 0.5, y: gy - gh * 0.5, width: gw, height: gh)
                if k % 3 == 2 {
                    glyphs.addEllipse(in: gr.insetBy(dx: gw * 0.18, dy: 0))
                } else {
                    glyphs.addRect(gr)
                }
                bars.move(to: CGPoint(x: rect.minX + 0.7 * u, y: gy + gh * 0.72))
                bars.addLine(to: CGPoint(x: rect.maxX - 0.7 * u, y: gy + gh * 0.72))
            }
            ctx.fill(glyphs, with: .color(col.mix(white, 0.45).alpha(0.82 * flick).color))
            ctx.stroke(bars, with: .color(col.alpha(0.30 * flick).color), lineWidth: max(0.4, 0.55 * u))
        }

        // Holographic billboards in the upper corners, only where they clear the lyric box.
        let panelW = min(W * 0.155, 208 * u)
        let panelH = min(H * 0.215, 98 * u)
        for side in -1...1 where side != 0 {
            let px = side < 0 ? W * 0.032 : W - W * 0.032 - panelW
            let py = top + H * 0.095
            let rect = CGRect(x: px, y: py, width: panelW, height: panelH)
            guard panelW > 80 * u, rect.minY > top + 4, rect.maxY < horizon - 14 * u,
                  !rect.insetBy(dx: -8 * u, dy: -8 * u).intersects(safe) else { continue }
            let accent = side < 0 ? cyan : magenta
            let sub = side < 0 ? magenta : cyan
            let flick = motion == 0 ? 0.9 : 0.76 + 0.24 * abs(sin(t * 0.9 + Double(side)))
            let panel = Path(roundedRect: rect, cornerRadius: 3 * u)
            ctx.fill(Path(roundedRect: rect.insetBy(dx: -5 * u, dy: -5 * u), cornerRadius: 5 * u),
                     with: .color(accent.alpha(0.08 * flick).color))
            ctx.fill(panel, with: .linearGradient(Gradient(colors: [RGBA(0.02, 0.07, 0.14, 0.80).color,
                                                                    RGBA(0.10, 0.025, 0.18, 0.72).color]),
                                                  startPoint: CGPoint(x: rect.minX, y: rect.minY),
                                                  endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
            ctx.stroke(panel, with: .color(accent.alpha(0.62 * flick).color), lineWidth: max(0.75, 1.15 * u))
            // Scanline texture.
            var scan = Path()
            var sy = rect.minY + 3 * u
            while sy < rect.maxY - 2 * u {
                scan.move(to: CGPoint(x: rect.minX + 2 * u, y: sy))
                scan.addLine(to: CGPoint(x: rect.maxX - 2 * u, y: sy))
                sy += 4.2 * u
            }
            ctx.stroke(scan, with: .color(white.alpha(0.075).color), lineWidth: max(0.4, 0.55 * u))
            // Large abstract ad glyphs.
            var adGlyphs = Path()
            let gp = rect.insetBy(dx: 12 * u, dy: 11 * u)
            let colsB = 4, rowsB = 2
            let cellW = gp.width / Double(colsB * 2)
            let cellH = gp.height / Double(rowsB * 2 + 1)
            for r in 0..<rowsB {
                for c in 0..<colsB {
                    let h = Self.hash01(p.seed &+ UInt64(side + 3), UInt64(r * 17 + c * 5 + 3))
                    guard h > 0.28 else { continue }
                    let rw = cellW * (1.0 + 0.6 * h)
                    let rr = CGRect(x: gp.minX + Double(c) * cellW * 2,
                                    y: gp.minY + Double(r) * cellH * 2.1 + cellH * 0.2,
                                    width: rw, height: cellH * 1.25)
                    adGlyphs.addRoundedRect(in: rr, cornerSize: CGSize(width: 1.2 * u, height: 1.2 * u))
                }
            }
            ctx.fill(adGlyphs, with: .color(accent.mix(white, 0.35).alpha(0.36 * flick).color))
            // A moving scan sweep inside the billboard.
            let sweepPhase = motion == 0 ? 0.5 : (t * 0.23 + (side < 0 ? 0.0 : 0.5)).truncatingRemainder(dividingBy: 1.0)
            let sweepY = rect.minY + 3 * u + (rect.height - 6 * u) * sweepPhase
            ctx.fill(Path(CGRect(x: rect.minX + 2 * u, y: sweepY, width: rect.width - 4 * u, height: max(1.2, 1.8 * u))),
                     with: .color(accent.mix(white, 0.6).alpha(0.28 * flick).color))
            let label = Text(verbatim: side < 0 ? "OSAKA // 24H" : "SITE 04 // BUILD")
                .font(.system(size: max(7.5, 10.5 * u), weight: .bold, design: .monospaced))
                .foregroundColor(sub.mix(white, 0.35).alpha(0.82).color)
            ctx.draw(label, at: CGPoint(x: rect.maxX - 7 * u, y: rect.maxY - 7 * u), anchor: .bottomTrailing)
            // Corner brackets and a little chromatic offset edge.
            var brackets = Path()
            let arm = 9 * u
            for (cx, cy, dx, dy) in [(rect.minX, rect.minY, 1.0, 1.0), (rect.maxX, rect.minY, -1.0, 1.0),
                                     (rect.minX, rect.maxY, 1.0, -1.0), (rect.maxX, rect.maxY, -1.0, -1.0)] {
                brackets.move(to: CGPoint(x: cx + dx * arm, y: cy))
                brackets.addLine(to: CGPoint(x: cx, y: cy))
                brackets.addLine(to: CGPoint(x: cx, y: cy + dy * arm))
            }
            ctx.stroke(brackets, with: .color(sub.alpha(0.7 * flick).color), lineWidth: max(0.8, 1.3 * u))
        }

        // Rain streaks across the exposed sky, skipping every drop that would cross the lyrics.
        if !env.reduceMotion {
            let count = env.lowPower ? 26 : 72
            var rain = Path()
            var rainBright = Path()
            for i in 0..<count {
                let a = frac(Double(i) * 0.6180339 + Double(p.seed % 97) * 0.013)
                let b = frac(Double(i) * 0.381966 + 0.37)
                let c = frac(Double(i) * 0.754877 + 0.11)
                let speed = 0.26 + 0.34 * c
                let yy = ((b + t * speed).truncatingRemainder(dividingBy: 1.0)) * (H + 30) - 15
                let xx = (a * W + yy * 0.16 + sin(t * 0.5 + c * 9) * 5 * u).truncatingRemainder(dividingBy: W + 40) - 20
                let len = (8 + 24 * c) * u
                let drop = CGRect(x: min(xx, xx + len * 0.16) - 2 * u, y: min(yy, yy - len) - 2 * u,
                                  width: abs(len * 0.16) + 4 * u, height: len + 4 * u)
                guard !drop.intersects(safe) else { continue }
                var seg = Path()
                seg.move(to: CGPoint(x: xx, y: yy))
                seg.addLine(to: CGPoint(x: xx + len * 0.16, y: yy - len))
                if i % 4 == 0 { rainBright.addPath(seg) } else { rain.addPath(seg) }
            }
            ctx.stroke(rain, with: .color(cyan.mix(white, 0.45).alpha(0.15).color),
                       style: StrokeStyle(lineWidth: max(0.5, 0.8 * u), lineCap: .round))
            ctx.stroke(rainBright, with: .color(white.mix(magenta, 0.20).alpha(0.24).color),
                       style: StrokeStyle(lineWidth: max(0.6, 1.0 * u), lineCap: .round))
        }
    }

    private func drawCyberpunkGround(_ p: Prepared, t: Double, env: StyleEnvironment, horizon: Double,
                                     ctx: inout GraphicsContext) {
        let W = p.width, H = p.height
        let u = max(p.unit, 0.55)
        let cyan = RGBA(0.10, 0.86, 1.0)
        let magenta = RGBA(1.0, 0.18, 0.72)
        let amber = RGBA(1.0, 0.68, 0.20)
        let safe = p.safeRect.insetBy(dx: -8 * u, dy: -8 * u)
        let motion = env.reduceMotion ? 0.0 : 1.0

        // Wet reflective ground: vertical neon smears running from the horizon to the bottom edge.
        let streakCount = env.lowPower ? 7 : 13
        for i in 0..<streakCount {
            let h1 = frac(Double(i) * 0.6180339 + Double(p.seed % 53) * 0.031)
            let h2 = frac(Double(i) * 0.4142135 + 0.22)
            let h3 = frac(Double(i) * 0.7320508 + 0.61)
            let x = W * (0.03 + 0.94 * h1)
            let width = (8 + 24 * h2) * u
            let rect = CGRect(x: x - width * 0.5, y: horizon + 4 * u, width: width, height: H - horizon - 2 * u)
            guard !rect.intersects(safe) else { continue }
            let col = i % 3 == 0 ? magenta : (i % 3 == 1 ? cyan : amber)
            let shimmer = env.reduceMotion ? 0.8 : 0.72 + 0.28 * sin(t * (0.7 + h3) + Double(i) * 1.3)
            let topAlpha = (0.11 + 0.08 * h3) * shimmer
            ctx.fill(Path(roundedRect: rect, cornerRadius: width * 0.5),
                     with: .linearGradient(Gradient(stops: [
                        .init(color: col.alpha(topAlpha).color, location: 0),
                        .init(color: col.alpha(topAlpha * 0.55).color, location: 0.45),
                        .init(color: col.alpha(0).color, location: 1),
                     ]), startPoint: CGPoint(x: rect.midX, y: rect.minY), endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
            // Bright broken reflection dashes.
            var glints = Path()
            let dashes = 5
            for k in 0..<dashes {
                let fy: Double = rect.minY + rect.height * (0.12 + 0.76 * Double(k) / Double(dashes))
                let gwFactor: Double = frac(h2 + Double(k) * 0.7)
                let gw: Double = width * (0.22 + 0.35 * gwFactor)
                let wobble: Double = motion * sin(t * 1.2 + Double(k) * 2.1 + Double(i)) * 1.6 * u
                let gy: Double = fy + wobble
                glints.addRoundedRect(in: CGRect(x: x - gw * 0.5, y: gy, width: gw, height: max(1.0, 1.5 * u)),
                                      cornerSize: CGSize(width: 1, height: 1))
            }
            ctx.fill(glints, with: .color(col.mix(RGBA(1, 1, 1), 0.55).alpha(0.28 * shimmer).color))
        }

        // Puddles catching cyan and magenta light.
        let puddleCount = env.lowPower ? 4 : 7
        for i in 0..<puddleCount {
            let h1 = frac(Double(i) * 0.5698403 + Double(p.seed % 31) * 0.043)
            let h2 = frac(Double(i) * 0.438447 + 0.17)
            let rx = (34 + 66 * h2) * u
            let ry = (5 + 9 * h2) * u
            let cx = W * (0.06 + 0.88 * h1)
            let cy = horizon + (H - horizon) * (0.26 + 0.62 * h1)
            let rect = CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2)
            guard rect.minY > horizon, !rect.insetBy(dx: -6 * u, dy: -4 * u).intersects(safe) else { continue }
            let col = i % 2 == 0 ? magenta : cyan
            ctx.fill(Path(ellipseIn: rect), with: .radialGradient(Gradient(colors: [
                RGBA(0.02, 0.03, 0.05, 0.46).color, col.alpha(0.17).color, col.alpha(0).color,
            ]), center: CGPoint(x: cx, y: cy), startRadius: 0, endRadius: rx))
            ctx.stroke(Path(ellipseIn: rect.insetBy(dx: rx * 0.12, dy: ry * 0.25)),
                       with: .color(col.mix(RGBA(1, 1, 1), 0.5).alpha(0.34).color),
                       lineWidth: max(0.55, 0.8 * u))
        }

        // Hazard-taped hoarding along the horizon: yellow/black stripes clipped to the clear
        // margins outside the protected lyric box make the construction boundary unmistakable.
        let tapeH = max(3.2 * u, 4.6 * u)
        let tapeY = horizon - 1.8 * u
        let leftEnd = min(safe.minX - 4 * u, W)
        if leftEnd > 18 * u {
            drawHazardBar(&ctx, rect: CGRect(x: 0, y: tapeY, width: leftEnd, height: tapeH),
                          base: RGBA(1.0, 0.76, 0.10), stripe: RGBA(0.05, 0.055, 0.07), unit: u, horizontal: true)
        }
        let rightStart = max(safe.maxX + 4 * u, 0)
        if W - rightStart > 18 * u {
            drawHazardBar(&ctx, rect: CGRect(x: rightStart, y: tapeY, width: W - rightStart, height: tapeH),
                          base: RGBA(1.0, 0.76, 0.10), stripe: RGBA(0.05, 0.055, 0.07), unit: u, horizontal: true)
        }
    }

    // MARK: - Unmistakable construction props

    private func drawConstructionProps(_ p: Prepared, t: Double, env: StyleEnvironment, horizon: Double,
                                       ctx: inout GraphicsContext) {
        let W = p.width, H = p.height
        let u = max(p.unit, 0.55)
        let top = Double(env.topInset)
        let safe = p.safeRect.insetBy(dx: -8 * u, dy: -8 * u)
        let hiVis = RGBA(1.0, 0.78, 0.10).mix(env.colors.highlight, 0.16)
        let orange = RGBA(1.0, 0.42, 0.10).mix(env.colors.highlight, 0.12)
        let dark = RGBA(0.045, 0.05, 0.065)
        let steel = RGBA(0.42, 0.50, 0.60).mix(env.colors.secondary, 0.25)
        let cyan = RGBA(0.12, 0.86, 1.0)
        let magenta = RGBA(1.0, 0.20, 0.72)
        let motion = env.reduceMotion ? 0.0 : 1.0

        var occupied: [CGRect] = []
        func free(_ r: CGRect) -> Bool {
            r.minX >= 2 && r.maxX <= W - 2 && r.minY >= top + 2 && r.maxY <= H - 2
                && !r.intersects(safe) && !occupied.contains { $0.intersects(r) }
        }

        // 1. A compact excavator in whichever bottom corner has clear room. It gives the site an
        // immediate "active construction" silhouette that cranes alone cannot.
        let exScale = max(18 * u, min(38 * u, H * 0.068))
        let exW = exScale * 3.7, exH = exScale * 2.55
        let exBaseY = H - 6 * u
        let exCandidates: [(Double, Double)] = [
            (W - 10 * u - exW, exBaseY),
            (10 * u, exBaseY),
        ]
        for (exX, baseY) in exCandidates {
            let box = CGRect(x: exX - 4 * u, y: baseY - exH - 3 * u, width: exW + 8 * u, height: exH + 6 * u)
            guard free(box) else { continue }
            drawExcavator(&ctx, x: exX, baseY: baseY, s: exScale, t: t,
                          hiVis: hiVis, dark: dark, steel: steel, cyan: cyan, amber: RGBA(1.0, 0.52, 0.14))
            occupied.append(box)
            break
        }

        // 2. The big "CONSTRUCTION" site sign, fitted into the first clear corner.
        let wantedBW = min(W * 0.19, 252 * u)
        let bh = max(42 * u, min(62 * u, H * 0.094))
        let leftRoom = safe.minX - W * 0.022
        let rightRoom = W * 0.978 - safe.maxX
        var placedSign = false
        for bottomBand in [true, false] {
            for onLeft in [true, false] {
                let room = onLeft ? leftRoom : rightRoom
                let bw = min(wantedBW, room - 4 * u)
                guard bw >= 150 * u else { continue }
                let bx = onLeft ? W * 0.022 : W * 0.978 - bw
                let by = bottomBand ? H - bh - 32 * u : top + 18 * u
                let postExtra: Double = bottomBand ? 34 * u : 22 * u
                let boxTop = by - bh * 0.34 - 5 * u
                let boxBottom = bottomBand ? H - 5 * u : by + bh + postExtra + 2 * u
                let box = CGRect(x: bx - 3 * u, y: boxTop, width: bw + 6 * u, height: max(8, boxBottom - boxTop))
                guard box.maxY <= H - 2 * u, free(box) else { continue }
                placedSign = true
                occupied.append(box)
                // Scaffold posts.
                var posts = Path()
                let pw = max(2.6 * u, 3.8 * u)
                let postTop = bottomBand ? (by + bh - 2 * u) : (by + bh - 2 * u)
                let postBot = bottomBand ? H - 6 * u : by + bh + postExtra
                for px in [bx + bw * 0.12, bx + bw * 0.88] {
                    posts.addRoundedRect(in: CGRect(x: px - pw * 0.5, y: postTop, width: pw, height: max(2, postBot - postTop)),
                                         cornerSize: CGSize(width: 1, height: 1))
                }
                ctx.fill(posts, with: .color(dark.mix(steel, 0.35).color))
                ctx.stroke(posts, with: .color(steel.alpha(0.65).color), lineWidth: max(0.5, 0.75 * u))
                let board = CGRect(x: bx, y: by, width: bw, height: bh)
                // Hazard-striped steel frame.
                drawHazardBar(&ctx, rect: board, base: hiVis, stripe: dark, unit: u, horizontal: true)
                let inset = max(3.5 * u, bh * 0.085)
                let inner = board.insetBy(dx: inset, dy: inset)
                let innerPath = Path(roundedRect: inner, cornerRadius: 2.5 * u)
                ctx.fill(innerPath, with: .linearGradient(Gradient(colors: [RGBA(0.055, 0.06, 0.075, 0.97).color,
                                                                          RGBA(0.025, 0.03, 0.045, 0.97).color]),
                                                          startPoint: CGPoint(x: inner.minX, y: inner.minY),
                                                          endPoint: CGPoint(x: inner.maxX, y: inner.maxY)))
                ctx.stroke(innerPath, with: .color(RGBA(0, 0, 0, 0.55).color), lineWidth: max(0.6, 0.9 * u))
                // Glowing hazard triangle icon on the left of the board.
                let triSize = min(inner.height * 0.62, 22 * u)
                let triC = CGPoint(x: inner.minX + triSize * 0.75 + 3 * u, y: inner.midY)
                var tri = Path()
                tri.move(to: CGPoint(x: triC.x, y: triC.y - triSize * 0.52))
                tri.addLine(to: CGPoint(x: triC.x + triSize * 0.54, y: triC.y + triSize * 0.44))
                tri.addLine(to: CGPoint(x: triC.x - triSize * 0.54, y: triC.y + triSize * 0.44))
                tri.closeSubpath()
                ctx.fill(tri, with: .color(hiVis.color))
                ctx.stroke(tri, with: .color(dark.color), lineWidth: max(0.8, 1.2 * u))
                let textX = triC.x + triSize * 0.78
                let availTextW = max(20, inner.maxX - textX - 5 * u)
                let titleSize = min(bh * 0.32, availTextW * 0.115)
                let subSize = max(6.5, titleSize * 0.45)
                let title = Text(verbatim: "CONSTRUCTION")
                    .font(.system(size: max(7.5, titleSize), weight: .heavy, design: .rounded))
                    .foregroundColor(hiVis.mix(RGBA(1, 1, 1), 0.55).color)
                ctx.draw(title, at: CGPoint(x: textX, y: inner.minY + inner.height * 0.36), anchor: .leading)
                let sub = Text(verbatim: "SITE 04  ·  HARD HAT AREA")
                    .font(.system(size: subSize, weight: .bold, design: .monospaced))
                    .foregroundColor(cyan.mix(RGBA(1, 1, 1), 0.35).alpha(0.88).color)
                ctx.draw(sub, at: CGPoint(x: textX, y: inner.maxY - inner.height * 0.23), anchor: .leading)
                // Blinking amber beacon on the top-right corner of the sign.
                let lamp = CGPoint(x: board.maxX - 5 * u, y: board.minY + 1 * u)
                let blink = env.reduceMotion ? 0.65 : 0.30 + 0.70 * pow(max(0, sin(t * 2.6 + (onLeft ? 0.0 : 1.4))), 5)
                ctx.fill(FX.circle(lamp, 11 * u), with: .radialGradient(Gradient(colors: [RGBA(1.0, 0.62, 0.14, 0.42 * blink).color, .clear]),
                                                                        center: lamp, startRadius: 0, endRadius: 11 * u))
                ctx.fill(FX.circle(lamp, 2.6 * u), with: .color(RGBA(1.0, 0.80, 0.32).alpha(0.55 + 0.45 * blink).color))
                // Yellow hard hat perched on the top-left of the site sign: an instant,
                // unmistakable construction cue that stays outside the lyric box with the sign.
                drawHardHat(&ctx, center: CGPoint(x: board.minX + bh * 0.24, y: board.minY + bh * 0.02),
                            width: max(24 * u, bh * 0.50), hiVis: hiVis, dark: dark, accent: env.colors.highlight)
                break
            }
            if placedSign { break }
        }

        // 3. High-visibility site hoarding barriers across the bottom corners, clear of lyrics.
        let railH = max(7.5 * u, 10.5 * u)
        let barrierY = H - 25 * u - railH
        let maxBarrierW = min(210 * u, W * 0.16)
        for onLeft in [true, false] {
            let margin = onLeft ? safe.minX - 4 * u : W - safe.maxX - 4 * u
            let bw = min(maxBarrierW, margin * 0.86)
            guard bw > 66 * u else { continue }
            let bx = onLeft ? W * 0.012 : W * 0.988 - bw
            let boxTop = barrierY - railH * 1.20
            let box = CGRect(x: bx - 3 * u, y: boxTop, width: bw + 6 * u, height: H - 4 * u - boxTop)
            guard free(box) else { continue }
            // Posts.
            var posts = Path()
            let postW = max(2.2 * u, 3.4 * u)
            for px in [bx + bw * 0.10, bx + bw * 0.90] {
                posts.addRoundedRect(in: CGRect(x: px - postW * 0.5, y: barrierY - railH * 0.55, width: postW, height: H - barrierY - 6 * u),
                                     cornerSize: CGSize(width: 1.2 * u, height: 1.2 * u))
            }
            ctx.fill(posts, with: .color(dark.mix(steel, 0.32).color))
            ctx.stroke(posts, with: .color(steel.alpha(0.7).color), lineWidth: max(0.55, 0.8 * u))
            // Two hazard rails.
            for k in 0..<2 {
                let ry = barrierY - railH * 0.30 + Double(k) * railH * 0.94
                drawHazardBar(&ctx, rect: CGRect(x: bx, y: ry, width: bw, height: railH * 0.72),
                              base: hiVis, stripe: dark, unit: u, horizontal: true)
            }
            // Amber reflectors on the top rail.
            for k in [0.20, 0.50, 0.80] {
                let rp = CGPoint(x: bx + bw * k, y: barrierY - railH * 0.18)
                let blink = env.reduceMotion ? 0.7 : 0.55 + 0.45 * sin(t * 2.2 + k * 6)
                ctx.fill(FX.circle(rp, 4.0 * u), with: .radialGradient(Gradient(colors: [RGBA(1.0, 0.68, 0.18, 0.34 * blink).color, .clear]),
                                                                        center: rp, startRadius: 0, endRadius: 4.0 * u))
                ctx.fill(FX.circle(rp, 1.5 * u), with: .color(RGBA(1.0, 0.80, 0.32).alpha(0.65 + 0.35 * blink).color))
            }
            occupied.append(box)
        }

        // 4. Orange traffic cones with reflective collars along the clear bottom edges.
        let coneS = max(17 * u, min(30 * u, H * 0.055))
        let coneBaseY = H - 7 * u
        let coneXs: [Double] = [
            W * 0.030, W * 0.078, safe.minX - 15 * u, safe.maxX + 15 * u, W * 0.922, W * 0.970,
        ]
        var placedConeXs: [Double] = []
        for rawX in coneXs {
            let cx = min(max(rawX, 10 * u), W - 10 * u)
            guard placedConeXs.allSatisfy({ abs($0 - cx) > coneS * 1.8 }) else { continue }
            let box = CGRect(x: cx - coneS * 0.72, y: coneBaseY - coneS * 1.16, width: coneS * 1.44, height: coneS * 1.24)
            guard free(box) else { continue }
            placedConeXs.append(cx)
            drawTrafficCone(&ctx, x: cx, baseY: coneBaseY, s: coneS, orange: orange, dark: dark)
        }

        // 5. Yellow hard hat resting on a cable drum, a universal construction signifier.
        let hatW = max(34 * u, min(64 * u, H * 0.115))
        let hatCandidates: [(Double, Double)] = [
            (W * 0.955, H - 36 * u),
            (W * 0.045, H - 36 * u),
            (safe.maxX + hatW * 0.9, H - 36 * u),
            (safe.minX - hatW * 0.9, H - 36 * u),
        ]
        for (hx, hy) in hatCandidates {
            let box = CGRect(x: hx - hatW * 0.82, y: hy - hatW * 0.62, width: hatW * 1.64, height: hatW * 1.02)
            guard free(box) else { continue }
            // Cable drum under the hat.
            let drumW = hatW * 1.18, drumH = hatW * 0.46
            let drum = CGRect(x: hx - drumW * 0.5, y: hy - drumH * 0.22, width: drumW, height: drumH)
            ctx.fill(Path(roundedRect: drum, cornerRadius: 3 * u),
                     with: .linearGradient(Gradient(colors: [steel.mix(dark, 0.45).color, dark.color]),
                                           startPoint: CGPoint(x: drum.minX, y: drum.minY), endPoint: CGPoint(x: drum.maxX, y: drum.maxY)))
            ctx.stroke(Path(roundedRect: drum, cornerRadius: 3 * u), with: .color(hiVis.alpha(0.35).color), lineWidth: max(0.6, 0.9 * u))
            var cable = Path()
            for k in 0..<3 {
                let yy = drum.minY + drumH * (0.26 + 0.24 * Double(k))
                cable.move(to: CGPoint(x: drum.minX + 3 * u, y: yy))
                cable.addLine(to: CGPoint(x: drum.maxX - 3 * u, y: yy))
            }
            ctx.stroke(cable, with: .color(RGBA(0.08, 0.09, 0.11).color), lineWidth: max(1.2, 2 * u))
            drawHardHat(&ctx, center: CGPoint(x: hx, y: hy - drumH * 0.46), width: hatW,
                        hiVis: hiVis, dark: dark, accent: env.colors.highlight)
            occupied.append(box)
            break
        }
        _ = horizon
        _ = motion
        _ = magenta
    }

    private func drawExcavator(_ ctx: inout GraphicsContext, x: Double, baseY: Double, s: Double, t: Double,
                               hiVis: RGBA, dark: RGBA, steel: RGBA, cyan: RGBA, amber: RGBA) {
        let u = max(s / 34, 0.5)
        // Tracks.
        let track = CGRect(x: x, y: baseY - s * 0.44, width: s * 2.36, height: s * 0.44)
        let trackPath = Path(roundedRect: track, cornerRadius: s * 0.22)
        ctx.fill(trackPath, with: .linearGradient(Gradient(colors: [steel.mix(dark, 0.45).color, dark.color]),
                                                  startPoint: CGPoint(x: 0, y: track.minY), endPoint: CGPoint(x: 0, y: track.maxY)))
        ctx.stroke(trackPath, with: .color(steel.alpha(0.45).color), lineWidth: max(0.6, 0.9 * u))
        var wheels = Path()
        for k in 0..<5 {
            let wx = track.minX + track.width * (0.12 + 0.19 * Double(k))
            let wy = track.midY
            wheels.addEllipse(in: CGRect(x: wx - s * 0.13, y: wy - s * 0.13, width: s * 0.26, height: s * 0.26))
        }
        ctx.fill(wheels, with: .color(steel.mix(dark, 0.25).color))
        // Body and cab.
        let body = CGRect(x: x + s * 0.28, y: baseY - s * 1.42, width: s * 1.34, height: s * 1.02)
        let bodyPath = Path(roundedRect: body, cornerRadius: s * 0.16)
        ctx.fill(bodyPath, with: .linearGradient(Gradient(colors: [hiVis.mix(RGBA(1, 1, 1), 0.18).color,
                                                                    hiVis.mix(dark, 0.34).color]),
                                                  startPoint: CGPoint(x: body.minX, y: body.minY), endPoint: CGPoint(x: body.maxX, y: body.maxY)))
        ctx.stroke(bodyPath, with: .color(dark.alpha(0.7).color), lineWidth: max(0.7, 1.0 * u))
        let cab = CGRect(x: x + s * 0.52, y: baseY - s * 2.02, width: s * 0.88, height: s * 0.72)
        let cabPath = Path(roundedRect: cab, cornerRadius: s * 0.12)
        ctx.fill(cabPath, with: .color(hiVis.mix(dark, 0.12).color))
        ctx.stroke(cabPath, with: .color(dark.alpha(0.75).color), lineWidth: max(0.65, 0.95 * u))
        let window = CGRect(x: cab.minX + cab.width * 0.16, y: cab.minY + cab.height * 0.16,
                            width: cab.width * 0.68, height: cab.height * 0.56)
        ctx.fill(Path(roundedRect: window, cornerRadius: s * 0.07), with: .linearGradient(
            Gradient(colors: [cyan.mix(RGBA(0.02, 0.04, 0.08), 0.60).alpha(0.92).color,
                              cyan.mix(RGBA(0.04, 0.02, 0.10), 0.78).alpha(0.86).color]),
            startPoint: CGPoint(x: window.minX, y: window.minY), endPoint: CGPoint(x: window.maxX, y: window.maxY)))
        ctx.stroke(Path(roundedRect: window, cornerRadius: s * 0.07), with: .color(cyan.alpha(0.55).color), lineWidth: max(0.5, 0.75 * u))
        // Counterweight stripe at the back.
        drawHazardBar(&ctx, rect: CGRect(x: x + s * 0.10, y: baseY - s * 0.94, width: s * 0.32, height: s * 0.24),
                      base: hiVis, stripe: dark, unit: u, horizontal: true)
        // Boom, stick and bucket, with dark jackets and hydraulic cylinder.
        let shoulder = CGPoint(x: x + s * 1.48, y: baseY - s * 1.28)
        let elbow = CGPoint(x: x + s * 2.35, y: baseY - s * 2.25)
        let wrist = CGPoint(x: x + s * 3.20, y: baseY - s * 1.62)
        let bucketTip = CGPoint(x: x + s * 3.46, y: baseY - s * 0.80)
        let armW = max(2.6, s * 0.24)
        var arm = Path()
        arm.move(to: shoulder); arm.addLine(to: elbow); arm.addLine(to: wrist); arm.addLine(to: bucketTip)
        ctx.stroke(arm, with: .color(dark.alpha(0.92).color), style: StrokeStyle(lineWidth: armW + 2.2 * u, lineCap: .round, lineJoin: .round))
        ctx.stroke(arm, with: .color(hiVis.mix(RGBA(1, 1, 1), 0.08).color), style: StrokeStyle(lineWidth: armW, lineCap: .round, lineJoin: .round))
        // Hydraulic ram along the boom.
        var ram = Path()
        ram.move(to: CGPoint(x: x + s * 1.62, y: baseY - s * 1.10))
        ram.addLine(to: CGPoint(x: x + s * 2.20, y: baseY - s * 1.98))
        ctx.stroke(ram, with: .color(steel.alpha(0.95).color), style: StrokeStyle(lineWidth: max(1.5, s * 0.075), lineCap: .round))
        // Bucket.
        var bucket = Path()
        bucket.move(to: CGPoint(x: wrist.x - s * 0.16, y: wrist.y - s * 0.06))
        bucket.addLine(to: CGPoint(x: wrist.x + s * 0.34, y: wrist.y + s * 0.06))
        bucket.addLine(to: bucketTip)
        bucket.addQuadCurve(to: CGPoint(x: wrist.x + s * 0.02, y: wrist.y + s * 0.42),
                            control: CGPoint(x: wrist.x + s * 0.08, y: wrist.y + s * 0.76))
        bucket.closeSubpath()
        ctx.fill(bucket, with: .linearGradient(Gradient(colors: [steel.mix(dark, 0.35).color, dark.color]),
                                               startPoint: CGPoint(x: wrist.x, y: wrist.y), endPoint: bucketTip))
        ctx.stroke(bucket, with: .color(hiVis.alpha(0.75).color), lineWidth: max(0.7, 0.95 * u))
        // Beacon flash on the cab roof.
        let beacon = CGPoint(x: cab.midX + s * 0.15, y: cab.minY - s * 0.12)
        let blink = 0.35 + 0.65 * pow(max(0, sin(t * 3.0 + 0.7)), 5)
        ctx.fill(FX.circle(beacon, s * 0.36), with: .radialGradient(Gradient(colors: [amber.alpha(0.48 * blink).color, .clear]),
                                                                    center: beacon, startRadius: 0, endRadius: s * 0.36))
        ctx.fill(FX.circle(beacon, s * 0.075), with: .color(amber.mix(RGBA(1, 1, 1), 0.5).alpha(0.65 + 0.35 * blink).color))
    }

    private func drawTrafficCone(_ ctx: inout GraphicsContext, x: Double, baseY: Double, s: Double,
                                 orange: RGBA, dark: RGBA) {
        let u = max(s / 28, 0.5)
        let base = Path(roundedRect: CGRect(x: x - s * 0.62, y: baseY - s * 0.18, width: s * 1.24, height: s * 0.22),
                        cornerRadius: s * 0.07)
        ctx.fill(base, with: .color(dark.mix(orange, 0.22).color))
        ctx.stroke(base, with: .color(RGBA(0, 0, 0, 0.5).color), lineWidth: max(0.55, 0.8 * u))
        var cone = Path()
        cone.move(to: CGPoint(x: x - s * 0.40, y: baseY - s * 0.16))
        cone.addLine(to: CGPoint(x: x - s * 0.10, y: baseY - s * 0.98))
        cone.addQuadCurve(to: CGPoint(x: x + s * 0.10, y: baseY - s * 0.98),
                          control: CGPoint(x: x, y: baseY - s * 1.06))
        cone.addLine(to: CGPoint(x: x + s * 0.40, y: baseY - s * 0.16))
        cone.closeSubpath()
        ctx.fill(cone, with: .linearGradient(Gradient(colors: [orange.mix(RGBA(1, 1, 1), 0.22).color,
                                                                orange.mix(dark, 0.22).color]),
                                              startPoint: CGPoint(x: x - s * 0.4, y: baseY - s * 0.9),
                                              endPoint: CGPoint(x: x + s * 0.4, y: baseY)))
        ctx.stroke(cone, with: .color(RGBA(0, 0, 0, 0.42).color), lineWidth: max(0.5, 0.75 * u))
        // White reflective collars clipped to the cone.
        var clip = ctx
        clip.clip(to: cone)
        let band1 = CGRect(x: x - s, y: baseY - s * 0.72, width: s * 2, height: s * 0.16)
        let band2 = CGRect(x: x - s, y: baseY - s * 0.48, width: s * 2, height: s * 0.12)
        clip.fill(Path(band1), with: .color(RGBA(0.96, 0.98, 1.0, 0.86).color))
        clip.fill(Path(band2), with: .color(RGBA(0.96, 0.98, 1.0, 0.72).color))
        // Tiny glint + warm glow so cones pop against the wet ground.
        ctx.fill(FX.circle(CGPoint(x: x, y: baseY - s * 0.52), s * 0.85),
                 with: .radialGradient(Gradient(colors: [orange.alpha(0.16).color, .clear]),
                                       center: CGPoint(x: x, y: baseY - s * 0.52), startRadius: 0, endRadius: s * 0.85))
    }

    private func drawHardHat(_ ctx: inout GraphicsContext, center: CGPoint, width: Double,
                             hiVis: RGBA, dark: RGBA, accent: RGBA) {
        let w = width
        let u = max(w / 58, 0.45)
        let topY = center.y - w * 0.42
        let baseY = center.y + w * 0.06
        // Dome.
        var dome = Path()
        dome.move(to: CGPoint(x: center.x - w * 0.43, y: baseY))
        dome.addCurve(to: CGPoint(x: center.x, y: topY),
                      control1: CGPoint(x: center.x - w * 0.43, y: topY + w * 0.10),
                      control2: CGPoint(x: center.x - w * 0.24, y: topY))
        dome.addCurve(to: CGPoint(x: center.x + w * 0.43, y: baseY),
                      control1: CGPoint(x: center.x + w * 0.24, y: topY),
                      control2: CGPoint(x: center.x + w * 0.43, y: topY + w * 0.10))
        dome.closeSubpath()
        ctx.fill(dome, with: .linearGradient(Gradient(stops: [
            .init(color: hiVis.mix(RGBA(1, 1, 1), 0.48).color, location: 0),
            .init(color: hiVis.color, location: 0.52),
            .init(color: hiVis.mix(dark, 0.30).color, location: 1),
        ]), startPoint: CGPoint(x: center.x - w * 0.25, y: topY), endPoint: CGPoint(x: center.x + w * 0.25, y: baseY)))
        ctx.stroke(dome, with: .color(dark.alpha(0.72).color), lineWidth: max(0.7, 1.0 * u))
        // Brim, wider than the dome, with a small front peak.
        var brim = Path()
        brim.move(to: CGPoint(x: center.x - w * 0.56, y: baseY - w * 0.015))
        brim.addQuadCurve(to: CGPoint(x: center.x + w * 0.56, y: baseY - w * 0.015),
                          control: CGPoint(x: center.x, y: baseY + w * 0.045))
        brim.addQuadCurve(to: CGPoint(x: center.x + w * 0.44, y: baseY + w * 0.085),
                          control: CGPoint(x: center.x + w * 0.20, y: baseY + w * 0.11))
        brim.addLine(to: CGPoint(x: center.x - w * 0.44, y: baseY + w * 0.085))
        brim.addQuadCurve(to: CGPoint(x: center.x - w * 0.56, y: baseY - w * 0.015),
                          control: CGPoint(x: center.x - w * 0.20, y: baseY + w * 0.11))
        brim.closeSubpath()
        ctx.fill(brim, with: .linearGradient(Gradient(colors: [hiVis.mix(RGBA(1, 1, 1), 0.34).color, hiVis.mix(dark, 0.22).color]),
                                             startPoint: CGPoint(x: center.x - w * 0.55, y: baseY), endPoint: CGPoint(x: center.x + w * 0.55, y: baseY + w * 0.08)))
        ctx.stroke(brim, with: .color(dark.alpha(0.72).color), lineWidth: max(0.65, 0.95 * u))
        // Crown ridges running over the top.
        var ridges = Path()
        for off in [-0.22, 0.0, 0.22] {
            ridges.move(to: CGPoint(x: center.x + w * off * 0.55, y: topY + w * 0.02))
            ridges.addQuadCurve(to: CGPoint(x: center.x + w * off, y: baseY - w * 0.03),
                                control: CGPoint(x: center.x + w * off * 1.15, y: (topY + baseY) * 0.5))
        }
        ctx.stroke(ridges, with: .color(hiVis.mix(dark, 0.32).alpha(0.72).color), lineWidth: max(0.55, 0.85 * u))
        // Specular highlight along the upper-left of the dome.
        var shine = Path()
        shine.move(to: CGPoint(x: center.x - w * 0.30, y: baseY - w * 0.12))
        shine.addQuadCurve(to: CGPoint(x: center.x - w * 0.06, y: topY + w * 0.08),
                           control: CGPoint(x: center.x - w * 0.31, y: topY + w * 0.18))
        ctx.stroke(shine, with: .color(RGBA(1, 1, 1, 0.42).color), style: StrokeStyle(lineWidth: max(1.1, 1.8 * u), lineCap: .round))
        // Small accent lamp / badge on the front.
        let badge = CGPoint(x: center.x + w * 0.05, y: baseY - w * 0.16)
        ctx.fill(FX.circle(badge, w * 0.26), with: .radialGradient(Gradient(colors: [hiVis.alpha(0.35).color, .clear]),
                                                                    center: badge, startRadius: 0, endRadius: w * 0.26))
        ctx.fill(Path(roundedRect: CGRect(x: center.x - w * 0.085, y: baseY - w * 0.25, width: w * 0.17, height: w * 0.16),
                      cornerRadius: w * 0.03),
                 with: .color(dark.alpha(0.78).color))
        ctx.stroke(Path(roundedRect: CGRect(x: center.x - w * 0.085, y: baseY - w * 0.25, width: w * 0.17, height: w * 0.16),
                        cornerRadius: w * 0.03),
                   with: .color(accent.mix(RGBA(1, 1, 1), 0.3).alpha(0.75).color), lineWidth: max(0.5, 0.75 * u))
    }

    private func drawBackdropWash(_ p: Prepared, env: StyleEnvironment, ctx: inout GraphicsContext) {
        // A deep pool of dusk behind the protected lyric block keeps the windows crisp over the
        // busy cyberpunk site. Shaped around the actual lyric box rather than a generic centre.
        let r = p.safeRect
        let c = CGPoint(x: r.midX, y: r.midY)
        let reach = hypot(r.width * 0.5, r.height * 0.5)
        let outside = max(p.width, p.height) * 1.1
        ctx.fill(Path(CGRect(x: 0, y: 0, width: p.width, height: p.height)),
                 with: .radialGradient(Gradient(stops: [
                    .init(color: RGBA(0.008, 0.012, 0.026, 0.56).color, location: 0),
                    .init(color: RGBA(0.008, 0.012, 0.026, 0.42).color, location: 0.58),
                    .init(color: RGBA(0.008, 0.012, 0.026, 0.14).color, location: 0.82),
                    .init(color: RGBA(0.008, 0.012, 0.026, 0).color, location: 1),
                 ]), center: c, startRadius: 0, endRadius: max(reach * 1.42, 40)))
        // A faint cool rim just outside the text box, so the wash never leaves a hard edge.
        let soft = r.insetBy(dx: -16 * p.unit, dy: -12 * p.unit)
        ctx.fill(Path(roundedRect: soft, cornerRadius: 26 * max(p.unit, 0.6)),
                 with: .radialGradient(Gradient(colors: [RGBA(0.01, 0.015, 0.03, 0.30).color,
                                                          RGBA(0.01, 0.015, 0.03, 0.16).color,
                                                          RGBA(0.01, 0.015, 0.03, 0).color]),
                                       center: CGPoint(x: soft.midX, y: soft.midY), startRadius: 0,
                                       endRadius: max(soft.width, soft.height) * 0.68))
        _ = outside
    }

    private func drawCranes(_ p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let steel = RGBA(0.62, 0.70, 0.76).mix(env.colors.secondary, 0.28)
        let warn = RGBA(1.0, 0.43, 0.22).mix(env.colors.highlight, 0.30)
        let cyanRim = RGBA(0.15, 0.86, 1.0)
        let magentaRim = RGBA(1.0, 0.22, 0.76)
        let u = max(p.unit, 0.55)
        let safe = p.safeRect.insetBy(dx: -8 * u, dy: -8 * u)
        let m = env.reduceMotion ? 0.0 : 1.0
        for crane in p.cranes {
            // Last line of defence: a crane mast never stands inside the lyric box.
            guard crane.baseX < safe.minX - 4 * u || crane.baseX > safe.maxX + 4 * u else { continue }
            let sway = m * 0.014 * sin(t * 0.33 + crane.phase)
            let mastTop = CGPoint(x: crane.baseX, y: crane.baseY - crane.mastHeight)
            // The whole boom must sit above the lyric box's top edge so no jib or tie cable
            // can ever cross the words.
            guard mastTop.y < safe.minY - 2 * u else { continue }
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
            // Cyberpunk neon rim lights clipped along the crane's steelwork.
            ctx.stroke(mast, with: .linearGradient(Gradient(colors: [cyanRim.alpha(0.0).color, cyanRim.alpha(0.36).color, magentaRim.alpha(0.34).color]),
                                                    startPoint: CGPoint(x: crane.baseX, y: crane.baseY), endPoint: mastTop),
                       style: StrokeStyle(lineWidth: 2.1 * u, lineCap: .round))
            ctx.stroke(boom, with: .linearGradient(Gradient(colors: [magentaRim.alpha(0.32).color, cyanRim.alpha(0.26).color]),
                                                    startPoint: counter, endPoint: jibEnd),
                       style: StrokeStyle(lineWidth: 2.0 * u, lineCap: .round, lineJoin: .round))

            // Trolley and hanging hook cable, gently swaying. They drop only in clear air above
            // the protected lyric box.
            let along = 0.72 + m * 0.035 * sin(t * 0.27 + crane.phase * 1.7)
            let trolley = CGPoint(x: mastTop.x + (jibEnd.x - mastTop.x) * along,
                                  y: mastTop.y + (jibEnd.y - mastTop.y) * along)
            let hookSway = m * 0.024 * sin(t * 0.62 + crane.phase)
            let hook = CGPoint(x: trolley.x + sin(hookSway) * crane.hookDrop,
                               y: trolley.y + crane.hookDrop * (0.78 + 0.06 * sin(t * 0.5 + crane.phase)))
            let hookR = max(2.0, 4.2 * p.unit)
            let hookBox = CGRect(x: min(trolley.x, hook.x) - hookR * 3.0,
                                 y: min(trolley.y, hook.y) - hookR,
                                 width: abs(hook.x - trolley.x) + hookR * 6.0,
                                 height: abs(hook.y - trolley.y) + hookR * 6.0)
            if !safe.intersects(hookBox) {
                var cable = Path()
                cable.move(to: trolley)
                cable.addLine(to: hook)
                ctx.stroke(cable, with: .color(steel.alpha(0.55).color), lineWidth: 0.9 * u)
                ctx.fill(Path(roundedRect: CGRect(x: hook.x - hookR, y: hook.y - hookR * 0.7, width: hookR * 2, height: hookR * 1.7), cornerRadius: 1.5),
                         with: .color(steel.alpha(0.8).color))
                // Hazard-taped hook and slings make the lifting gear read as construction.
                drawHazardBar(&ctx, rect: CGRect(x: hook.x - hookR * 1.3, y: hook.y - hookR * 0.2, width: hookR * 2.6, height: hookR * 0.85),
                              base: RGBA(1.0, 0.78, 0.10), stripe: RGBA(0.05, 0.05, 0.06), unit: u, horizontal: true)
                var slings = Path()
                slings.move(to: CGPoint(x: hook.x, y: hook.y + hookR))
                slings.addLine(to: CGPoint(x: hook.x - hookR * 2.1, y: hook.y + hookR * 4.3))
                slings.move(to: CGPoint(x: hook.x, y: hook.y + hookR))
                slings.addLine(to: CGPoint(x: hook.x + hookR * 2.1, y: hook.y + hookR * 4.3))
                ctx.stroke(slings, with: .color(warn.alpha(0.55).color), lineWidth: 0.9 * u)
            }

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
            // Foreground dust never drifts across the lyric box.
            guard !rect.intersects(p.safeRect.insetBy(dx: -4 * p.unit, dy: -4 * p.unit)) else { continue }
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
