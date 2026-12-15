import SwiftUI
import AppKit

/// Mosaic: lyric words are built from luminous glass tiles. Every tile flies in on its own
/// curved path, settles onto a grout grid inside the letterforms, catches a specular glint,
/// and lifts in a ripple as its word is sung. Finished lines dissolve into a travelling tile
/// wave while the next line assembles behind it.
///
/// Pure function of song time: all geometry and tile randomness live in `prepare`; frames only
/// evaluate closed-form transforms and colours from `t`, so the preview, scrubbing and the
/// stage render identically, and `demand` sleeps between lines.
struct MosaicStyle: LyricStyle {
    struct Tile: Sendable {
        let x: Double
        let y: Double
        let size: Double
        let word: Int
        let tone: Double
        let phase: Double
        let spinStart: Double
        let startDistance: Double
        let startAngle: Double
        let curve: Double
        let arriveStart: Double
        let arriveDuration: Double
    }

    struct MosaicWord: Sendable {
        let index: Int
        let start: Double
        let end: Double
        let centerX: Double
        let centerY: Double
        let glowRadius: Double
        let tiles: [Tile]
    }

    struct MosaicLine: Sendable {
        let start: Double
        let end: Double
        let enter: Double
        let exitStart: Double
        let exitDuration: Double
        let words: [MosaicWord]
    }

    struct Shard: Sendable {
        let x: Double
        let y: Double
        let size: Double
        let angle: Double
        let tone: Double
        let phase: Double
        let driftX: Double
        let driftY: Double
    }

    struct Span: Sendable {
        let from: Double
        let to: Double
    }

    struct Prepared: Sendable {
        let lines: [MosaicLine]
        let shards: [Shard]
        let spans: [Span]
        let unit: Double
        let tilePitch: Double
    }

    static let enterLead = 0.78
    static let exitLead = 0.22
    static let exitDuration = 0.86
    static let rowGapCols = 2.2

    // A compact 5x7 architectural tile alphabet. Keeping the letterforms as discrete cells makes
    // the mosaic read as real grout-set tile instead of blurred text, and guarantees every word
    // stays crisp at phone and full-screen sizes alike.
    private static let glyphRows = 7
    private static let glyphCols = 5
    private static let glyphs: [Character: [UInt8]] = [
        "A": [14, 17, 17, 31, 17, 17, 17],
        "B": [30, 17, 17, 30, 17, 17, 30],
        "C": [15, 16, 16, 16, 16, 16, 15],
        "D": [30, 17, 17, 17, 17, 17, 30],
        "E": [31, 16, 16, 30, 16, 16, 31],
        "F": [31, 16, 16, 30, 16, 16, 16],
        "G": [15, 16, 16, 23, 17, 17, 15],
        "H": [17, 17, 17, 31, 17, 17, 17],
        "I": [31, 4, 4, 4, 4, 4, 31],
        "J": [7, 2, 2, 2, 2, 18, 12],
        "K": [17, 18, 20, 24, 20, 18, 17],
        "L": [16, 16, 16, 16, 16, 16, 31],
        "M": [17, 27, 21, 21, 17, 17, 17],
        "N": [17, 25, 21, 19, 17, 17, 17],
        "O": [14, 17, 17, 17, 17, 17, 14],
        "P": [30, 17, 17, 30, 16, 16, 16],
        "Q": [14, 17, 17, 17, 21, 18, 13],
        "R": [30, 17, 17, 30, 20, 18, 17],
        "S": [15, 16, 16, 14, 1, 1, 30],
        "T": [31, 4, 4, 4, 4, 4, 4],
        "U": [17, 17, 17, 17, 17, 17, 14],
        "V": [17, 17, 17, 17, 17, 10, 4],
        "W": [17, 17, 17, 21, 21, 21, 10],
        "X": [17, 17, 10, 4, 10, 17, 17],
        "Y": [17, 17, 10, 4, 4, 4, 4],
        "Z": [31, 1, 2, 4, 8, 16, 31],
        "0": [14, 17, 19, 21, 25, 17, 14],
        "1": [4, 12, 4, 4, 4, 4, 14],
        "2": [14, 17, 1, 2, 4, 8, 31],
        "3": [30, 1, 1, 14, 1, 1, 30],
        "4": [2, 6, 10, 18, 31, 2, 2],
        "5": [31, 16, 30, 1, 1, 17, 14],
        "6": [6, 8, 16, 30, 17, 17, 14],
        "7": [31, 1, 2, 4, 8, 8, 8],
        "8": [14, 17, 17, 14, 17, 17, 14],
        "9": [14, 17, 17, 15, 1, 2, 12],
        "'": [4, 4, 8, 0, 0, 0, 0],
        ",": [0, 0, 0, 0, 4, 4, 8],
        ".": [0, 0, 0, 0, 0, 6, 6],
        "!": [4, 4, 4, 4, 4, 0, 4],
        "?": [14, 17, 1, 2, 4, 0, 4],
        "-": [0, 0, 0, 31, 0, 0, 0],
        ":": [0, 6, 6, 0, 6, 6, 0],
        ";": [0, 6, 6, 0, 6, 8, 0],
        "&": [12, 18, 20, 8, 21, 18, 13],
        "/": [1, 2, 2, 4, 8, 8, 16],
        "+": [0, 4, 4, 31, 4, 4, 0],
        "\"": [10, 10, 0, 0, 0, 0, 0],
        "(": [2, 4, 8, 8, 8, 4, 2],
        ")": [8, 4, 2, 2, 2, 4, 8],
        "=": [0, 0, 31, 0, 31, 0, 0],
        "_": [0, 0, 0, 0, 0, 0, 31],
        "*": [0, 21, 14, 31, 14, 21, 0],
    ]

    private static func wordColumns(_ text: String) -> Int {
        var cols = 0
        for ch in text.uppercased() {
            if ch == " " { cols += 2 }
            else if glyphs[ch] != nil { cols += glyphCols + 1 }
            else { cols += 2 }
        }
        return max(1, cols - 1)
    }

    private static func wordCells(_ text: String) -> [(col: Int, row: Int)] {
        var cells: [(Int, Int)] = []
        var cursor = 0
        for ch in text.uppercased() {
            if ch == " " { cursor += 2; continue }
            guard let rows = glyphs[ch] else { cursor += 2; continue }
            for (r, mask) in rows.enumerated() {
                for c in 0..<glyphCols where (mask & (1 << (glyphCols - 1 - c))) != 0 {
                    cells.append((cursor + c, r))
                }
            }
            cursor += glyphCols + 1
        }
        return cells
    }

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let unit = max(min(W / 1512, H / 560, Double(env.maxContentScale)), 0.18)
        let quality = env.lowPower || env.reduceMotion ? 0.62 : 1.0
        let preview = env.surface == .preview
        let sizeScale = Double(env.sizeScale).clamped(0.65, 1.45)
        let basePitch = max(3.0, min(W, H) * 0.0255 * sizeScale)
        let usableW = W * (env.surface == .fullScreen ? 0.86 : 0.82)

        var shards: [Shard] = []
        var rng = SeededRandom(env.seed, 0x4D4F5341)
        let shardCount = preview ? 14 : Int((env.surface == .fullScreen ? 52 : 32) * quality)
        for _ in 0..<max(8, shardCount) {
            shards.append(Shard(x: rng.range(-0.04, 1.04), y: rng.range(-0.04, 1.04),
                                size: rng.range(5, 19) * max(unit, 0.55),
                                angle: rng.range(-0.9, 0.9), tone: rng.unit(), phase: rng.range(0, .pi * 2),
                                driftX: rng.range(-16, 16), driftY: rng.range(-11, 11)))
        }

        var lines: [MosaicLine] = []
        var spans: [Span] = []
        for (li, line) in tl.lines.enumerated() {
            var lineRng = SeededRandom(env.seed, UInt64(li) * 0x9E37 + 0x51A7)
            // Lines with only a parenthesised/instrumental timestamp still get their text built.
            var sourceWords: [(text: String, start: Double, end: Double)] = line.words.map {
                ($0.text.trimmingCharacters(in: .whitespaces), $0.start, $0.end)
            }
            if sourceWords.isEmpty {
                let t = line.text.trimmingCharacters(in: .whitespaces)
                if !t.isEmpty {
                    sourceWords = [(t, line.start, max(line.start + 0.7, line.end))]
                }
            }
            guard !sourceWords.isEmpty else { continue }

            let wordWidths = sourceWords.map { Self.wordColumns($0.text) }
            let widest = max(1, wordWidths.max() ?? 1)
            var pitch = basePitch
            if Double(widest) * pitch > usableW { pitch = usableW / Double(widest) }
            let maxCols = max(5, Int(usableW / max(pitch, 0.5)))

            // Wrap the line into rows of words, keeping every word intact.
            var rows: [[Int]] = []
            var current: [Int] = []
            var currentCols = 0
            for (wi, cols) in wordWidths.enumerated() {
                let need = current.isEmpty ? cols : currentCols + 2 + cols
                if !current.isEmpty, need > maxCols {
                    rows.append(current)
                    current = [wi]
                    currentCols = cols
                } else {
                    current.append(wi)
                    currentCols = need
                }
            }
            if !current.isEmpty { rows.append(current) }

            let rowStep = Double(Self.glyphRows) * pitch + Self.rowGapCols * pitch
            let totalH = Double(rows.count) * Double(Self.glyphRows) * pitch + Double(max(rows.count - 1, 0)) * Self.rowGapCols * pitch
            let fit = min(1, (H * 0.76) / max(totalH, 1))
            let p = pitch * fit
            let blockH = Double(rows.count) * Double(Self.glyphRows) * p + Double(max(rows.count - 1, 0)) * Self.rowGapCols * p
            let blockTop = H * 0.5 - blockH / 2
            let tileSize = max(1.5, p * 0.86)

            let firstStart = sourceWords.map(\.start).min() ?? line.start
            let enter = firstStart - Self.enterLead
            let exitStart = line.end - Self.exitLead

            var words: [MosaicWord] = []
            for (wi, source) in sourceWords.enumerated() {
                let cols = wordWidths[wi]
                let cells = Self.wordCells(source.text)
                guard !cells.isEmpty else { continue }

                // Find the word's slot in the wrapped rows.
                var rowIndex = 0, slotStartCol = 0
                for (r, row) in rows.enumerated() where row.contains(wi) {
                    rowIndex = r
                    var cursor = 0
                    for item in row {
                        if item == wi { break }
                        cursor += wordWidths[item] + 2
                    }
                    slotStartCol = cursor
                    break
                }
                let row = rows[rowIndex]
                let rowCols = row.reduce(0) { $0 + wordWidths[$1] } + max(row.count - 1, 0) * 2
                let rowStartX = W / 2 - Double(rowCols) * p / 2
                let rowTop = blockTop + Double(rowIndex) * rowStep * fit

                var tiles: [Tile] = []
                var sumX = 0.0, sumY = 0.0
                let denom = max(Double(cols), 1)
                for (col, rowCell) in cells {
                    let x = rowStartX + (Double(slotStartCol + col) + 0.5) * p
                    let y = rowTop + (Double(rowCell) + 0.5) * p
                    let colNorm = Double(col) / denom
                    let arriveStart = source.start - 0.58 + 0.15 * colNorm + lineRng.range(-0.035, 0.055)
                    let arriveDuration = lineRng.range(0.39, 0.47)
                    tiles.append(Tile(
                        x: x, y: y, size: tileSize, word: wi,
                        tone: lineRng.unit(), phase: lineRng.range(0, .pi * 2),
                        spinStart: lineRng.range(-2.6, 2.6),
                        startDistance: lineRng.range(0.24, 0.62) * max(W, H),
                        startAngle: lineRng.range(0, .pi * 2),
                        curve: lineRng.range(-1, 1),
                        arriveStart: arriveStart, arriveDuration: arriveDuration))
                    sumX += x; sumY += y
                }
                guard !tiles.isEmpty else { continue }
                let cx = sumX / Double(tiles.count), cy = sumY / Double(tiles.count)
                let glowRadius = max(7.5 * p, Double(cols) * p * 0.58)
                words.append(MosaicWord(index: wi, start: source.start, end: source.end,
                                        centerX: cx, centerY: cy, glowRadius: glowRadius, tiles: tiles))
            }
            guard !words.isEmpty else { continue }
            lines.append(MosaicLine(start: line.start, end: line.end, enter: enter,
                                    exitStart: exitStart, exitDuration: Self.exitDuration, words: words))
            spans.append(Span(from: enter, to: exitStart + Self.exitDuration))
        }
        spans.sort { $0.from < $1.from }

        // Merge overlapping spans so demand() can binary-search without missing a hand-off.
        var merged: [Span] = []
        for span in spans {
            if let last = merged.last, span.from <= last.to + 0.01 {
                merged[merged.count - 1] = Span(from: last.from, to: max(last.to, span.to))
            } else {
                merged.append(span)
            }
        }
        return Prepared(lines: lines, shards: shards, spans: merged, unit: unit, tilePitch: basePitch)
    }

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas(colorMode: .extendedLinear) { ctx, _ in
            drawBackground(&ctx, p: p, t: t, env: env)
            for line in p.lines where t >= line.enter && t <= line.exitStart + line.exitDuration {
                drawLine(line, p: p, t: t, env: env, ctx: &ctx)
            }
        }
        .clipped()
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        var next = Double.infinity
        for span in p.spans {
            if span.from > t { next = min(next, span.from); break }
            if t < span.to { return .animating(fps: env.reduceMotion || env.lowPower ? 30 : 60) }
        }
        return .idle(until: next.isFinite ? next : nil)
    }

    // MARK: - Drawing

    private func drawBackground(_ ctx: inout GraphicsContext, p: Prepared, t: Double, env: StyleEnvironment) {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let highlight = env.colors.highlight
        let text = env.colors.text
        let center = CGPoint(x: W * 0.5, y: H * 0.5)
        let radius = max(W, H) * 0.62
        let glow = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius * 0.72,
                                          width: radius * 2, height: radius * 1.44))
        ctx.fill(glow, with: .radialGradient(
            Gradient(colors: [highlight.alpha(0.10).color, highlight.alpha(0.035).color, .clear]),
            center: center, startRadius: 0, endRadius: radius))

        // Large, soft floating tiles behind the words give depth and parallax without competing
        // with the razor-sharp grout grid on the typography.
        for shard in p.shards {
            let drift: Double = env.reduceMotion ? 0 : 1
            let phaseX: Double = t * 0.16 + shard.phase
            let phaseY: Double = t * 0.13 + shard.phase * 1.7
            let offsetX: Double = Double(sin(phaseX)) * shard.driftX * p.unit * drift
            let offsetY: Double = Double(cos(phaseY)) * shard.driftY * p.unit * drift
            let x: Double = shard.x * W + offsetX
            let y: Double = shard.y * H + offsetY
            let size: Double = shard.size * (1 + 0.08 * Double(sin(t * 0.3 + shard.phase)))
            var g = ctx
            g.translateBy(x: x, y: y)
            g.rotate(by: .radians(shard.angle + (env.reduceMotion ? 0 : sin(t * 0.11 + shard.phase) * 0.16)))
            let rect = CGRect(x: -size / 2, y: -size / 2, width: size, height: size)
            let base = text.mix(highlight, shard.tone * 0.7)
            g.fill(Path(roundedRect: rect, cornerRadius: size * 0.18, style: .continuous),
                   with: .color(base.alpha(0.055 + 0.045 * shard.tone).color))
            g.stroke(Path(roundedRect: rect, cornerRadius: size * 0.18, style: .continuous),
                     with: .color(base.alpha(0.10).color), lineWidth: 0.7)
        }
    }

    private func drawLine(_ line: MosaicLine, p: Prepared, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let W = Double(env.canvas.width), H = Double(env.canvas.height)
        let lineExit = clamp01((t - line.exitStart) / line.exitDuration)
        let unit = p.unit
        let text = env.colors.text
        let highlight = env.colors.highlight
        let secondary = env.colors.secondary

        for word in line.words {
            let lit = smoothstep(word.start - 0.10, word.start + 0.14, t)
            let age = max(0, t - word.start)
            let punch = exp(-age * 3.4) * smoothstep(word.start - 0.03, word.start + 0.045, t)
            let held = 1 - 0.28 * smoothstep(word.end - 0.08, word.end + 0.18, t)
            let energy = min(1.35, (lit * 0.58 + 0.22 * lit * held + 0.48 * punch) * (1 - lineExit * 0.8))

            if energy > 0.015 && lineExit < 0.92 {
                let r = word.glowRadius * (1 + 0.22 * energy)
                let c = CGPoint(x: word.centerX, y: word.centerY)
                let path = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r * 0.72, width: r * 2, height: r * 1.44))
                ctx.fill(path, with: .radialGradient(
                    Gradient(colors: [highlight.alpha(0.22 * energy * (1 - lineExit)).color,
                                      secondary.alpha(0.07 * energy * (1 - lineExit)).color, .clear]),
                    center: c, startRadius: 0, endRadius: r))
            }

            for tile in word.tiles {
                let progress = clamp01((t - tile.arriveStart) / max(tile.arriveDuration, 0.01))
                let ghostAlpha = smoothstep(line.enter, line.enter + 0.40, t) * 0.11 * (1 - lineExit)

                if progress <= 0 {
                    guard ghostAlpha > 0.004, lineExit < 0.98 else { continue }
                    let s = tile.size
                    let rect = CGRect(x: tile.x - s / 2, y: tile.y - s / 2, width: s, height: s)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: s * 0.15, style: .continuous),
                             with: .color(text.alpha(ghostAlpha).color))
                    continue
                }

                // Each tile follows a curved, spinning flight from a drifting cloud into its cell.
                let fly = Ease.outCubic(progress)
                let easeIn = Ease.inOutCubic(progress)
                let perp = tile.startAngle + .pi / 2
                let curl = sin(easeIn * .pi) * tile.curve * 58 * unit
                let sx = tile.x + cos(tile.startAngle) * tile.startDistance
                let sy = tile.y + sin(tile.startAngle) * tile.startDistance * 0.72
                var x = sx + (tile.x - sx) * fly + cos(perp) * curl
                var y = sy + (tile.y - sy) * fly + sin(perp) * curl * 0.72
                var rotation = tile.spinStart * (1 - fly)

                // Sung words ripple outward from their centre; tiles lift and pop on the pulse.
                let dx = tile.x - word.centerX, dy = tile.y - word.centerY
                let dist = sqrt(dx * dx + dy * dy)
                let wavePhase = age * 7.2 - dist * 0.034
                let waveEnv = exp(-max(age, 0) * 2.9) * smoothstep(-0.02, 0.07, age)
                let pop = max(0, 0.5 + 0.5 * sin(wavePhase)) * waveEnv
                rotation += sin(age * 4.2 + tile.phase) * 0.16 * pop

                // A slow glint sweeps over the finished mosaic, plus a bright catch on each hit.
                let glint = pow(max(0, sin(t * 1.15 + tile.phase * 1.6 + tile.x * 0.026 + tile.y * 0.017)), 13)

                // Finished lines flow away in a rightward, undulating tile wave.
                var exitAlpha = 1.0
                if lineExit > 0 {
                    let wave = clamp01(lineExit * 1.55 - (tile.x / max(W, 1)) * 0.30 - tile.tone * 0.10)
                    let waveEase = Ease.inOutCubic(wave)
                    x += waveEase * W * 0.22 + sin(tile.y * 0.018 + wave * 7.5 + tile.phase) * 24 * unit * wave
                    y -= waveEase * H * 0.30 + cos(tile.x * 0.015 + wave * 6.0 + tile.phase) * 17 * unit * wave
                    rotation += waveEase * tile.spinStart * 0.55
                    exitAlpha = pow(1 - wave, 1.25)
                }
                guard exitAlpha > 0.006 else { continue }

                let scale = (0.42 + 0.58 * Ease.outBack(progress)) * (1 + 0.13 * pop + 0.035 * energy - 0.42 * (1 - exitAlpha))
                let alpha = (0.42 + 0.58 * progress) * (0.78 + 0.22 * lit) * exitAlpha * (0.84 + 0.16 * fly)

                // Per-tile colour: mostly bright lyric white with album-highlight and secondary
                // tiles salted through, so the word reads clearly but still shimmers with colour.
                let tone = tile.tone
                let base: RGBA
                if tone < 0.56 {
                    base = text.mix(highlight, 0.08 + 0.28 * tone)
                } else if tone < 0.86 {
                    base = highlight.mix(text, 0.28 + 0.38 * ((tone - 0.56) / 0.30))
                } else {
                    base = highlight.mix(secondary, 0.32 + 0.20 * (tone - 0.86) / 0.14)
                }
                let litWhite = base.mix(RGBA(1, 1, 1), 0.10 + 0.16 * energy + 0.25 * pop + 0.10 * glint)
                let color = litWhite.alpha(min(1, alpha * (0.86 + 0.14 * progress) + 0.06 * glint))

                let s = tile.size * scale
                let half = s / 2
                let corner = s * 0.16
                let rect = CGRect(x: -half, y: -half, width: s, height: s)
                let shape = Path(roundedRect: rect, cornerRadius: corner, style: .continuous)
                let shadowRect = rect.offsetBy(dx: 0, dy: s * 0.16)
                let shadow = Path(roundedRect: shadowRect, cornerRadius: corner, style: .continuous)

                var g = ctx
                g.translateBy(x: x, y: y)
                if abs(rotation) > 0.001 { g.rotate(by: .radians(rotation)) }
                if abs(scale - 1) > 0.001 { g.scaleBy(x: scale, y: scale) }

                // Deep grout shadow, then the glass/ceramic face.
                g.fill(shadow, with: .color(RGBA(0.01, 0.012, 0.025, 0.66 * alpha).color))
                g.fill(shape, with: .color(color.color))

                // Soft top-left bevel and darker lower lip make each tile read as a solid chip.
                if s > 2.2 {
                    let inset = max(0.35, s * 0.085)
                    var top = Path()
                    top.move(to: CGPoint(x: -half + inset + corner * 0.65, y: -half + inset))
                    top.addLine(to: CGPoint(x: half - inset - corner * 0.65, y: -half + inset))
                    g.stroke(top, with: .color(RGBA(1, 1, 1, 0.42 * alpha).color), lineWidth: max(0.45, s * 0.055))

                    var left = Path()
                    left.move(to: CGPoint(x: -half + inset, y: -half + inset + corner * 0.65))
                    left.addLine(to: CGPoint(x: -half + inset, y: half - inset - corner * 0.65))
                    g.stroke(left, with: .color(RGBA(1, 1, 1, 0.24 * alpha).color), lineWidth: max(0.40, s * 0.045))

                    var bottom = Path()
                    bottom.move(to: CGPoint(x: -half + inset + corner * 0.65, y: half - inset))
                    bottom.addLine(to: CGPoint(x: half - inset - corner * 0.65, y: half - inset))
                    g.stroke(bottom, with: .color(RGBA(0, 0, 0, 0.36 * alpha).color), lineWidth: max(0.5, s * 0.07))

                    // Specular catch: a tilted sliver of window light on each glossy tile.
                    let catchLight = max(0.04, glint * 0.62 + pop * 0.20 + energy * 0.09)
                    if catchLight > 0.045 && s > 3.0 {
                        var glintPath = Path()
                        let gx = -half + s * 0.25
                        let gy = -half + s * 0.20
                        glintPath.move(to: CGPoint(x: gx, y: gy + s * 0.26))
                        glintPath.addLine(to: CGPoint(x: gx + s * 0.14, y: gy))
                        glintPath.addLine(to: CGPoint(x: gx + s * 0.27, y: gy))
                        glintPath.addLine(to: CGPoint(x: gx + s * 0.13, y: gy + s * 0.26))
                        glintPath.closeSubpath()
                        g.fill(glintPath, with: .color(RGBA(1, 1, 1, min(0.72, catchLight) * alpha).color))
                    }
                }

                // A tiny floating spark at the end of a tile's flight makes the arrival alive.
                if progress < 1, progress > 0.05, !env.reduceMotion, s > 2.0 {
                    let spark = (1 - progress) * (1 - progress)
                    var tail = Path()
                    let speedX = cos(tile.startAngle) * tile.startDistance * (1 - fly) * 0.45
                    let speedY = sin(tile.startAngle) * tile.startDistance * 0.72 * (1 - fly) * 0.45
                    tail.move(to: CGPoint(x: x + speedX * 0.08, y: y + speedY * 0.08))
                    tail.addLine(to: CGPoint(x: x + speedX * 0.50, y: y + speedY * 0.50))
                    g.stroke(tail, with: .color(litWhite.alpha(0.26 * spark * alpha).color),
                             style: StrokeStyle(lineWidth: max(0.5, s * 0.10), lineCap: .round))
                }
            }
        }
    }
}

private extension Double {
    func clamped(_ a: Double, _ b: Double) -> Double { Swift.min(Swift.max(self, a), b) }
}
