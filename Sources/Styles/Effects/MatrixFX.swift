import SwiftUI

// MARK: - Dot Matrix

/// An LED destination board. A black anodised frame around a smoked-glass window; behind it a
/// fixed lattice of round diodes, every one of them physically there (dark lens, a pin-point of
/// room light on its dome). Lyrics are set in a hand-built 5x7 dot-matrix face (descenders,
/// accents; anything it lacks is sampled from the font onto the same lattice), so every letter
/// sits exactly on the diodes with an even stroke, the way real boards are programmed.
///
/// Light: the line's words wait as diodes at low drive. When a word is sung its columns switch on
/// left to right in step with the voice (each column with a 30 ms attack and a short current
/// overshoot), then settle to a resting drive once the word is over. A lit diode is a saturated
/// lens with a hotter centre, a tight halo and a soft bloom whose strength follows the square of
/// its drive, so only bright light blooms. A new line is refreshed in by a column scan that ends
/// exactly on the line's first word; the scan starts after the previous line's last word.
enum MatrixFX {
    static let options = EffectBuilder.Options(baseSize: 64, wrap: 0.84, lineSpacing: 1.22, dotPitch: 0.112, board: false)

    static func spans(_ d: EffectLayoutDraft) -> [EffectSpan] {
        var out: [EffectSpan] = []
        for (i, l) in d.lines.enumerated() {
            let D = Scan.duration(d.lines, i)
            out.append(EffectSpan(from: l.start - D - 0.03, to: l.start + 0.06, fps: 120))
            for w in l.words { out.append(EffectSpan(from: w.start - 0.02, to: max(w.end, w.start + 0.1) + 0.8, fps: 120)) }
            if Scan.clears(d.lines, i) { out.append(EffectSpan(from: l.end - 0.03, to: l.end + Scan.out + 0.06, fps: 120)) }
        }
        return out
    }

    static func draw(_ p: EffectLayout, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        guard let b = Board.make(p, env) else { return }
        let pal = Palette(env)
        b.drawChassis(&ctx, pal, unit: p.unit)
        b.drawLattice(&ctx, pal)

        // Lit diodes, grouped by drive (one path per distinct level: a handful, plus the columns
        // of the word being sung).
        var groups: [Int: Path] = [:]
        let lead = 0.3
        let newest = p.line(at: t, lead: lead)
        if newest >= 0 {
            var claimed = 0                       // columns already refreshed by a newer line
            var j = newest
            while j >= max(0, newest - 3), claimed < b.cols {
                let line = p.lines[j]
                let D = Scan.duration(p.lines, j)
                let k = b.scanned(t, from: line.start - D, over: D)            // columns refreshed in
                let o = Scan.clears(p.lines, j) ? b.scanned(t, from: line.end, over: Scan.out) : 0
                let lo = max(claimed, o)
                if k > lo { b.light(p, line, t: t, cols: lo..<k, scanFrom: line.start - D, scanOver: D, into: &groups) }
                claimed = max(claimed, k)
                j -= 1
            }
        }
        b.drawLight(&ctx, pal, groups)
        b.drawGlass(&ctx)
    }
}

// MARK: - Line refresh

private enum Scan {
    static let out = 0.3
    /// The refresh scan of line i: 0.3 s, shortened so it never starts before the previous line's
    /// last word has been sung (it always ends exactly on the line's start).
    static func duration(_ lines: [ELine], _ i: Int) -> Double {
        guard i > 0, let last = lines[i - 1].words.last else { return 0.3 }
        return min(0.3, max(0.06, (lines[i].start - last.start) * 0.5))
    }
    /// A line followed by a long instrumental gap is scanned off at its end (otherwise the next
    /// line's refresh replaces it).
    static func clears(_ lines: [ELine], _ i: Int) -> Bool {
        i + 1 >= lines.count || lines[i].end < lines[i + 1].start - 1e-6
    }
}

// MARK: - Colour

private struct Palette {
    let led: RGBA        // the diode colour at full drive
    let hot: RGBA        // the over-driven centre of a lens
    let off: RGBA        // an unlit lens
    let frameTop: RGBA, frameBottom: RGBA

    init(_ env: StyleEnvironment) {
        let c = env.colors.highlight
        let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b)
        let s = mx > 0 ? (mx - mn) / mx : 0
        var led: RGBA
        if s < 0.16 {
            led = RGBA(1, 0.93, 0.80)                                   // warm white diodes
        } else {
            led = c.saturated(0.55, value: 1)
            let sat = max(led.r, led.g, led.b) - min(led.r, led.g, led.b)
            if sat > 0.92 { led = led.mix(RGBA(1, 1, 1), (sat - 0.92) * 0.6) }   // never neon-pure
        }
        // Dark hues (deep blue, red) still have to read on a black panel.
        let lum = led.luminance
        if lum < 0.42 { led = led.mix(RGBA(1, 1, 1), (0.42 - lum) / (1 - lum)) }
        led.a = 1
        self.led = led
        let tint = RGBA(env.colors.text.r, env.colors.text.g, env.colors.text.b, 1)
        hot = led.mix(tint.mix(RGBA(1, 1, 1), 0.5), 0.62)
        off = RGBA(0.072, 0.072, 0.078).mix(led, 0.045)
        let ambient = env.albumBackground?.light ?? RGBA(0.5, 0.5, 0.52)
        frameTop = RGBA(0.165, 0.165, 0.172).mix(ambient, 0.08)
        frameBottom = RGBA(0.052, 0.052, 0.056).mix(env.albumBackground?.shadow ?? RGBA(0, 0, 0), 0.10)
    }
}

// MARK: - The board

private struct Board {
    let pitch: Double
    let cols: Int, rows: Int, slots: Int
    let origin: CGPoint          // centre of diode (0, 0)
    let window: CGRect
    let frame: CGRect
    let bezel: Double
    let fallbackPitch: Double    // the builder's sampling pitch (for sampled glyphs)
    let ascent: Double

    static let slotRows = 10     // accent row, 7 cap rows, 2 descender rows
    static let slotStride = 11
    static let margin = 3        // columns kept clear at each side

    /// The panel is the same for the whole song: sized from the canvas and the longest wrapped line.
    static func make(_ p: EffectLayout, _ env: StyleEnvironment) -> Board? {
        let top = Double(env.topInset)
        let availH = (p.H - top) * 0.9
        let maxW = p.W * (env.surface == .fullScreen ? 0.86 : 0.9)
        var pitch = p.fontSize * 0.112 * (env.surface == .fullScreen ? 1.22 : 1)
        let fb = p.fontSize * (MatrixFX.options.dotPitch ?? 0.112)
        for attempt in 0..<8 {
            let pr = pitch >= 3 ? pitch.rounded() : max(pitch, 1.5)
            let bezel = max((pr * 1.6).rounded(), 3)
            let cols = Int((maxW - bezel * 2) / pr)
            guard cols > 12 else { return nil }
            let slots = min(6, max(1, Layout.maxRows(p, cols: cols - margin * 2, fallbackPitch: fb)))
            let rows = slots * slotStride + 1
            let h = Double(rows) * pr + bezel * 2
            if h <= availH || attempt == 7 || pr <= 1.5 {
                let ww = Double(cols) * pr, wh = Double(rows) * pr
                let cx = p.W / 2, cy = p.centreY(env)
                let win = CGRect(x: (cx - ww / 2).rounded(), y: (cy - wh / 2).rounded(), width: ww, height: wh)
                return Board(pitch: pr, cols: cols, rows: rows, slots: slots,
                             origin: CGPoint(x: win.minX + pr / 2, y: win.minY + pr / 2), window: win,
                             frame: win.insetBy(dx: -bezel, dy: -bezel), bezel: bezel, fallbackPitch: fb, ascent: p.ascent)
            }
            pitch *= 0.88
        }
        return nil
    }

    /// Number of columns a scan starting at `from` has refreshed by t (left to right, constant rate,
    /// the last column on `from + over`).
    func scanned(_ t: Double, from: Double, over: Double) -> Int {
        guard t >= from else { return 0 }
        return min(cols, Int(((t - from) / over * Double(cols)).rounded(.down)))
    }

    // MARK: Chassis

    func drawChassis(_ ctx: inout GraphicsContext, _ pal: Palette, unit u: Double) {
        let hair = max(u, 0.5)
        let outer = Path(roundedRect: frame, cornerRadius: bezel * 1.05, style: .continuous)
        let win = Path(roundedRect: window, cornerRadius: max(pitch * 0.45, 1), style: .continuous)
        // Contact and ambient shadow under the board.
        ctx.drawLayer { l in
            l.addFilter(.shadow(color: .black.opacity(0.55), radius: 22 * u, x: 0, y: 10 * u))
            l.fill(outer, with: .color(.black))
        }
        // Anodised frame, lit from above.
        ctx.fill(outer, with: .linearGradient(Gradient(colors: [pal.frameTop.color, pal.frameBottom.color]),
                                              startPoint: CGPoint(x: 0, y: frame.minY), endPoint: CGPoint(x: 0, y: frame.maxY)))
        // Chamfer catching the light on the top edge, fading down the sides.
        ctx.stroke(Path(roundedRect: frame.insetBy(dx: hair * 0.5, dy: hair * 0.5), cornerRadius: bezel * 1.05 - hair * 0.5, style: .continuous),
                   with: .linearGradient(Gradient(stops: [.init(color: .white.opacity(0.22), location: 0),
                                                          .init(color: .white.opacity(0.05), location: 0.35),
                                                          .init(color: .white.opacity(0.02), location: 1)]),
                                         startPoint: CGPoint(x: 0, y: frame.minY), endPoint: CGPoint(x: 0, y: frame.maxY)),
                   lineWidth: hair)
        // The window: a step down into the black housing.
        ctx.fill(win, with: .color(RGBA(0.011, 0.011, 0.013).color))
        ctx.stroke(win, with: .color(.black.opacity(0.9)), lineWidth: 2 * hair)
        // Lower lip of the opening catches a little light.
        ctx.stroke(Path(roundedRect: window.insetBy(dx: -hair * 1.5, dy: -hair * 1.5), cornerRadius: max(pitch * 0.45, 1) + hair * 1.5, style: .continuous),
                   with: .linearGradient(Gradient(colors: [.white.opacity(0), .white.opacity(0.09)]),
                                         startPoint: CGPoint(x: 0, y: window.minY), endPoint: CGPoint(x: 0, y: window.maxY)),
                   lineWidth: hair)
    }

    // MARK: Unlit diodes

    func drawLattice(_ ctx: inout GraphicsContext, _ pal: Palette) {
        var rowsPath = Path()
        let x1 = origin.x + Double(cols - 1) * pitch + 0.01
        for r in 0..<rows {
            let y = origin.y + Double(r) * pitch
            rowsPath.move(to: CGPoint(x: origin.x, y: y))
            rowsPath.addLine(to: CGPoint(x: x1, y: y))
        }
        let d = pitch * 0.74
        ctx.stroke(rowsPath, with: .color(pal.off.color), style: StrokeStyle(lineWidth: d, lineCap: .round, dash: [0, pitch]))
        if pitch >= 4 {
            // The dome of each lens picks up a pin-point of room light, upper left.
            ctx.stroke(rowsPath.offsetBy(dx: -pitch * 0.13, dy: -pitch * 0.15), with: .color(.white.opacity(0.075)),
                       style: StrokeStyle(lineWidth: pitch * 0.2, lineCap: .round, dash: [0, pitch]))
        }
        // Shadow of the frame lip falling on the top rows.
        let sh = pitch * 1.4
        ctx.fill(Path(CGRect(x: window.minX, y: window.minY, width: window.width, height: sh)),
                 with: .linearGradient(Gradient(colors: [.black.opacity(0.55), .black.opacity(0)]),
                                       startPoint: CGPoint(x: 0, y: window.minY), endPoint: CGPoint(x: 0, y: window.minY + sh)))
    }

    // MARK: Lit diodes

    static let preview = 0.32     // drive of words waiting to be sung
    static let rest = 0.9        // drive of words already sung

    /// Adds the diodes of `line` in board columns `range` to `groups`, keyed by drive.
    func light(_ p: EffectLayout, _ line: ELine, t: Double, cols range: Range<Int>, scanFrom: Double, scanOver: Double,
               into groups: inout [Int: Path]) {
        let placed = Layout.place(p, line, board: self)
        let r = pitch * 0.37
        for pw in placed {
            let w = line.words[pw.word]
            let n = pw.width
            let dur = max(w.end - w.start, 0.1)
            let settle = smoothstep(w.start + dur, w.start + dur + 0.6, t)
            // Per word column: the moment the karaoke edge reaches it (first two at the onset).
            var drive = [Double](repeating: 0, count: max(n, 1))
            for c in 0..<n {
                let frac = n <= 2 ? 0 : Double(max(0, c - 1)) / Double(n - 2)
                let tc = w.start + frac * dur * 0.92
                let age = t - tc
                if age <= 0 { drive[c] = Board.preview; continue }
                let a = Attack.light(age, tau: 0.03)
                let flash = 0.32 * a * exp(-age / 0.16)
                drive[c] = Board.preview + (1 - Board.preview) * a - (1 - Board.rest) * a * settle + flash
            }
            for d in pw.dots {
                let bc = pw.col + d.c
                guard range.contains(bc) else { continue }
                let br = pw.row + d.r
                guard br >= 0, br < rows else { continue }
                // The refresh scan switches each column on with a 12 ms rise.
                let scanT = scanFrom + scanOver * Double(bc + 1) / Double(cols)
                let v = drive[min(d.c, n - 1)] * Attack.light(t - scanT + 0.012, tau: 0.012)
                guard v > 0.003 else { continue }
                let key = Int((v * 2048).rounded())
                let x = origin.x + Double(bc) * pitch, y = origin.y + Double(br) * pitch
                groups[key, default: Path()].addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            }
        }
    }

    func drawLight(_ ctx: inout GraphicsContext, _ pal: Palette, _ groups: [Int: Path]) {
        guard !groups.isEmpty else { return }
        let levels = groups.keys.sorted().map { (v: Double($0) / 2048, path: groups[$0]!) }
        // Lenses: the diode colour at its drive over the dark lens, then the over-driven centre.
        for g in levels {
            ctx.fill(g.path, with: .color(pal.led.alpha(min(1, 0.32 + 0.78 * g.v) * min(1, g.v * 1.9)).color))
        }
        // Hot centres: the same lenses scaled about their own centres is not expressible on a
        // merged path, so they are drawn as a soft inner glow layer instead.
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            l.addFilter(.blur(radius: pitch * 0.16))
            for g in levels where g.v > 0.4 {
                let k = pow(min((g.v - 0.4) / 0.6, 1.25), 1.6)
                l.fill(g.path, with: .color(pal.hot.alpha(0.55 * k).color))
            }
        }
        // Halo: light scattered in the lens and the glass, close around each diode.
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            l.addFilter(.blur(radius: pitch * 0.55))
            for g in levels where g.v > 0.3 {
                let k = (g.v - 0.3) / 0.7
                l.fill(g.path, with: .color(pal.led.alpha(0.42 * k * k).color))
            }
        }
        // Bloom: a wide, faint falloff only where the light is strong.
        ctx.drawLayer { l in
            l.clip(to: Path(window.insetBy(dx: -pitch, dy: -pitch)))
            l.blendMode = .plusLighter
            l.addFilter(.blur(radius: pitch * 2.2))
            for g in levels where g.v > 0.5 {
                let k = (g.v - 0.5) / 0.5
                l.fill(g.path, with: .color(pal.led.alpha(0.30 * k * k).color))
            }
        }
    }

    // MARK: Glass

    func drawGlass(_ ctx: inout GraphicsContext) {
        ctx.drawLayer { l in
            l.clip(to: Path(roundedRect: window, cornerRadius: max(pitch * 0.45, 1), style: .continuous))
            l.blendMode = .plusLighter
            l.fill(Path(window), with: .linearGradient(Gradient(stops: [.init(color: .white.opacity(0.045), location: 0),
                                                                       .init(color: .white.opacity(0.012), location: 0.45),
                                                                       .init(color: .white.opacity(0), location: 0.46)]),
                                                       startPoint: CGPoint(x: 0, y: window.minY), endPoint: CGPoint(x: 0, y: window.maxY)))
        }
    }
}

// MARK: - Setting lines in the pixel face

private struct Dot { let c: Int; let r: Int }

private struct PlacedWord {
    let word: Int
    let col: Int        // board column of the word's first column
    let row: Int        // board row of its cap line
    let width: Int
    let dots: [Dot]
}

private enum Layout {
    static let letterGap = 1
    static let wordGap = 3

    /// The word in board dots (relative to its first column and the cap line): the pixel face, or
    /// the font sampled on the lattice when the face lacks a character.
    static func word(_ p: EffectLayout, _ line: ELine, _ wi: Int, fallbackPitch fb: Double) -> (width: Int, dots: [Dot]) {
        let text = line.words[wi].text
        var dots: [Dot] = []
        var x = 0
        var any = false
        for s in text.unicodeScalars {
            if s.properties.isWhitespace { continue }
            guard let g = PixelFont.glyph(s) else { return sampled(p, line, wi, fb) }
            if any { x += letterGap }
            for d in g.dots { dots.append(Dot(c: x + d.c, r: d.r)) }
            x += g.width
            any = true
        }
        return (x, dots)
    }

    static func width(_ p: EffectLayout, _ line: ELine, _ wi: Int, fallbackPitch fb: Double) -> Int {
        var x = 0, any = false
        for s in line.words[wi].text.unicodeScalars {
            if s.properties.isWhitespace { continue }
            guard let g = PixelFont.glyph(s) else { return sampled(p, line, wi, fb).width }
            if any { x += letterGap }
            x += g.width
            any = true
        }
        return x
    }

    static func sampled(_ p: EffectLayout, _ line: ELine, _ wi: Int, _ fb: Double) -> (width: Int, dots: [Dot]) {
        guard let shape = p.shape(line, wi), !shape.points.isEmpty else { return (0, []) }
        let h = p.ascent + p.descent
        let baseRow = Int((p.ascent / fb - 0.5).rounded(.up)) - 1
        var out: [Dot] = []
        var minC = Int.max, maxC = Int.min
        for pt in shape.points {
            let c = Int((pt.x / fb).rounded(.down))
            let r = Int(((pt.y + h / 2) / fb).rounded(.down)) - baseRow + 6
            guard r >= -1, r <= 8 else { continue }
            out.append(Dot(c: c, r: r))
            minC = min(minC, c); maxC = max(maxC, c)
        }
        guard minC <= maxC else { return (0, []) }
        return (maxC - minC + 1, out.map { Dot(c: $0.c - minC, r: $0.r) })
    }

    /// Greedy wrap: the row of each word.
    static func wrap(_ widths: [Int], cols: Int) -> [Int] {
        var rows: [Int] = []
        var row = 0, x = 0
        for w in widths {
            if x > 0, x + wordGap + w > cols { row += 1; x = 0 }
            x += (x > 0 ? wordGap : 0) + w
            rows.append(row)
        }
        return rows
    }

    static func maxRows(_ p: EffectLayout, cols: Int, fallbackPitch fb: Double) -> Int {
        var m = 1
        for line in p.lines where !line.words.isEmpty {
            let widths = line.words.indices.map { width(p, line, $0, fallbackPitch: fb) }
            m = max(m, (wrap(widths, cols: cols).last ?? 0) + 1)
        }
        return m
    }

    /// Every word of a line placed on the board: rows centred horizontally, the block centred
    /// vertically (whole diodes only).
    static func place(_ p: EffectLayout, _ line: ELine, board b: Board) -> [PlacedWord] {
        let words = line.words.indices.map { word(p, line, $0, fallbackPitch: b.fallbackPitch) }
        let rowOf = wrap(words.map(\.width), cols: b.cols - Board.margin * 2)
        let nRows = (rowOf.last ?? 0) + 1
        let block = nRows * Board.slotStride - 1
        let top = (b.rows - block) / 2 + 1          // cap line of the first row (row above is accents)
        var rowWidth = [Int](repeating: 0, count: nRows)
        for (i, w) in words.enumerated() { rowWidth[rowOf[i]] += (rowWidth[rowOf[i]] > 0 ? wordGap : 0) + w.width }
        var x = rowWidth.map { (b.cols - $0) / 2 }
        var out: [PlacedWord] = []
        for (i, w) in words.enumerated() {
            let r = rowOf[i]
            out.append(PlacedWord(word: i, col: x[r], row: top + r * Board.slotStride, width: w.width, dots: w.dots))
            x[r] += w.width + wordGap
        }
        return out
    }
}

// MARK: - The pixel face

/// A 5x7 dot-matrix face with 2-row descenders: rows 0...6 from cap line to baseline, 7...8 below,
/// -1 above (accents). Proportional, like the fonts programmed into real destination boards.
private struct PixelGlyph { let width: Int; let dots: [Dot] }

private enum PixelFont {
    static func glyph(_ s: Unicode.Scalar) -> PixelGlyph? { table[s.value] }

    static let table: [UInt32: PixelGlyph] = {
        var t: [UInt32: PixelGlyph] = [:]
        func parse(_ spec: String, rowStart: Int = 0) -> PixelGlyph {
            let rows = spec.split(separator: "/", omittingEmptySubsequences: false)
            var dots: [Dot] = []
            var width = 0
            for (r, row) in rows.enumerated() {
                width = max(width, row.count)
                for (c, ch) in row.enumerated() where ch == "#" { dots.append(Dot(c: c, r: r + rowStart)) }
            }
            return PixelGlyph(width: width, dots: dots)
        }
        let specs: [(String, String)] = [
            ("A", ".###./#...#/#...#/#####/#...#/#...#/#...#"),
            ("B", "####./#...#/#...#/####./#...#/#...#/####."),
            ("C", ".###./#...#/#..../#..../#..../#...#/.###."),
            ("D", "###../#..#./#...#/#...#/#...#/#..#./###.."),
            ("E", "#####/#..../#..../####./#..../#..../#####"),
            ("F", "#####/#..../#..../####./#..../#..../#...."),
            ("G", ".###./#...#/#..../#.###/#...#/#...#/.####"),
            ("H", "#...#/#...#/#...#/#####/#...#/#...#/#...#"),
            ("I", "###/.#./.#./.#./.#./.#./###"),
            ("J", "..###/...#./...#./...#./...#./#..#./.##.."),
            ("K", "#...#/#..#./#.#../##.../#.#../#..#./#...#"),
            ("L", "#..../#..../#..../#..../#..../#..../#####"),
            ("M", "#...#/##.##/#.#.#/#.#.#/#...#/#...#/#...#"),
            ("N", "#...#/#...#/##..#/#.#.#/#..##/#...#/#...#"),
            ("O", ".###./#...#/#...#/#...#/#...#/#...#/.###."),
            ("P", "####./#...#/#...#/####./#..../#..../#...."),
            ("Q", ".###./#...#/#...#/#...#/#.#.#/#..#./.##.#"),
            ("R", "####./#...#/#...#/####./#.#../#..#./#...#"),
            ("S", ".###./#...#/#..../.###./....#/#...#/.###."),
            ("T", "#####/..#../..#../..#../..#../..#../..#.."),
            ("U", "#...#/#...#/#...#/#...#/#...#/#...#/.###."),
            ("V", "#...#/#...#/#...#/#...#/#...#/.#.#./..#.."),
            ("W", "#...#/#...#/#...#/#.#.#/#.#.#/#.#.#/.#.#."),
            ("X", "#...#/#...#/.#.#./..#../.#.#./#...#/#...#"),
            ("Y", "#...#/#...#/.#.#./..#../..#../..#../..#.."),
            ("Z", "#####/....#/...#./..#../.#.../#..../#####"),
            ("a", "//.###./....#/.####/#...#/.####"),
            ("b", "#..../#..../#.##./##..#/#...#/#...#/####."),
            ("c", "//.###./#..../#..../#...#/.###."),
            ("d", "....#/....#/.##.#/#..##/#...#/#...#/.####"),
            ("e", "//.###./#...#/#####/#..../.###."),
            ("f", "..##/.#../.#../####/.#../.#../.#.."),
            ("g", "//.####/#...#/#...#/#...#/.####/....#/.###."),
            ("h", "#..../#..../#.##./##..#/#...#/#...#/#...#"),
            ("i", ".#./.../##./.#./.#./.#./###"),
            ("j", "...#/..../..##/...#/...#/...#/...#/#..#/.##."),
            ("k", "#.../#.../#..#/#.#./##../#.#./#..#"),
            ("l", "##./.#./.#./.#./.#./.#./###"),
            ("m", "//##.#./#.#.#/#.#.#/#.#.#/#.#.#"),
            ("n", "//#.##./##..#/#...#/#...#/#...#"),
            ("o", "//.###./#...#/#...#/#...#/.###."),
            ("p", "//####./#...#/#...#/#...#/####./#..../#...."),
            ("q", "//.####/#...#/#...#/#...#/.####/....#/....#"),
            ("r", "//#.##./##..#/#..../#..../#...."),
            ("s", "//.####/#..../.###./....#/####."),
            ("t", "/.#../####/.#../.#../.#../..##"),
            ("u", "//#...#/#...#/#...#/#..##/.##.#"),
            ("v", "//#...#/#...#/#...#/.#.#./..#.."),
            ("w", "//#...#/#...#/#.#.#/#.#.#/.#.#."),
            ("x", "//#...#/.#.#./..#../.#.#./#...#"),
            ("y", "//#...#/#...#/#...#/#...#/.####/....#/.###."),
            ("z", "//#####/...#./..#../.#.../#####"),
            ("ı", "//##./.#./.#./.#./###"),
            ("ø", "//.###./#..##/#.#.#/##..#/.###."),
            ("Ø", ".####/#..##/#.#.#/#.#.#/#.#.#/##..#/####."),
            ("ç", "//.###./#..../#..../#...#/.###./..#../.##.."),
            ("Ç", ".###./#...#/#..../#..../#..../#...#/.###./..#../.##.."),
            ("ß", ".##../#..#./#.#../#..#./#...#/#...#/#.##."),
            ("Å", "..#../.#.#./..#../.#.#./#...#/#####/#...#/#...#"),
            ("0", ".###./#...#/#..##/#.#.#/##..#/#...#/.###."),
            ("1", ".#./##./.#./.#./.#./.#./###"),
            ("2", ".###./#...#/....#/...#./..#../.#.../#####"),
            ("3", "#####/...#./..#../...#./....#/#...#/.###."),
            ("4", "...#./..##./.#.#./#..#./#####/...#./...#."),
            ("5", "#####/#..../####./....#/....#/#...#/.###."),
            ("6", "..##./.#.../#..../####./#...#/#...#/.###."),
            ("7", "#####/....#/...#./..#../.#.../.#.../.#..."),
            ("8", ".###./#...#/#...#/.###./#...#/#...#/.###."),
            ("9", ".###./#...#/#...#/.####/....#/...#./.##.."),
            (".", "//////#"),
            (",", "//////.#/#."),
            ("!", "#/#/#/#/#//#"),
            ("?", ".###./#...#/....#/...#./..#..//..#.."),
            ("'", "#/#"),
            ("\"", "#.#/#.#"),
            ("-", "///###"),
            ("–", "///#####"),
            ("—", "///#####"),
            (":", "//#///#"),
            (";", "//.#///.#/#."),
            ("(", "..#/.#./#../#../#../.#./..#"),
            (")", "#../.#./..#/..#/..#/.#./#.."),
            ("[", "##/#./#./#./#./#./##"),
            ("]", "##/.#/.#/.#/.#/.#/##"),
            ("&", ".##../#..#./#.#../.#.../#.#.#/#..#./.##.#"),
            ("/", "....#/....#/...#./..#../.#.../#..../#...."),
            ("*", "/..#../#.#.#/.###./#.#.#/..#.."),
            ("+", "/..#../..#../#####/..#../..#.."),
            ("=", "//#####//#####"),
            ("%", "##..#/##..#/...#./..#../.#.../#..##/#..##"),
            ("#", ".#.#./.#.#./#####/.#.#./#####/.#.#./.#.#."),
            ("$", "..#../.####/#.#../.###./..#.#/####./..#.."),
            ("@", ".###./#...#/#.###/#.#.#/#.##./#..../.####"),
            ("_", "///////#####"),
            ("…", "//////#.#.#"),
        ]
        for (ch, spec) in specs { t[ch.unicodeScalars.first!.value] = parse(spec) }
        // Typographic quotes share the straight ones' dots.
        for (alias, base) in [("’", "'"), ("‘", "'"), ("`", "'"), ("´", "'"), ("“", "\""), ("”", "\""), ("„", "\""), ("‐", "-")] {
            t[alias.unicodeScalars.first!.value] = t[base.unicodeScalars.first!.value]
        }
        // Accented letters: lowercase marks sit on rows -1...0 (a clear row above the x-height);
        // capitals use a 6-row form under a 1-row mark.
        let lowerMarks: [String: (Int, String)] = [
            "acute": (-1, "..#/.#."), "grave": (-1, "#../.#."), "circ": (-1, ".#./#.#"),
            "uml": (0, "#.#"), "tilde": (-1, ".#.#/#.#."), "ring": (-1, ".#./#.#/.#."),
        ]
        let upperMarks: [String: String] = ["acute": "..#", "grave": "#..", "circ": ".#.", "uml": "#.#", "tilde": "#.##", "ring": ".#."]
        let caps6: [String: String] = [
            "A": ".###./#...#/#...#/#####/#...#/#...#", "E": "#####/#..../####./#..../#..../#####",
            "I": "###/.#./.#./.#./.#./###", "O": ".###./#...#/#...#/#...#/#...#/.###.",
            "U": "#...#/#...#/#...#/#...#/#...#/.###.", "N": "#...#/##..#/#.#.#/#..##/#...#/#...#",
            "Y": "#...#/#...#/.#.#./..#../..#../..#..",
        ]
        func compose(_ base: PixelGlyph, _ mark: PixelGlyph) -> PixelGlyph {
            let dx = (base.width - mark.width) / 2
            return PixelGlyph(width: base.width, dots: base.dots + mark.dots.map { Dot(c: $0.c + dx, r: $0.r) })
        }
        let accented: [(String, String, String)] = [
            ("à", "a", "grave"), ("á", "a", "acute"), ("â", "a", "circ"), ("ã", "a", "tilde"), ("ä", "a", "uml"), ("å", "a", "ring"),
            ("è", "e", "grave"), ("é", "e", "acute"), ("ê", "e", "circ"), ("ë", "e", "uml"),
            ("ì", "ı", "grave"), ("í", "ı", "acute"), ("î", "ı", "circ"), ("ï", "ı", "uml"),
            ("ò", "o", "grave"), ("ó", "o", "acute"), ("ô", "o", "circ"), ("õ", "o", "tilde"), ("ö", "o", "uml"),
            ("ù", "u", "grave"), ("ú", "u", "acute"), ("û", "u", "circ"), ("ü", "u", "uml"),
            ("ñ", "n", "tilde"), ("ý", "y", "acute"), ("ÿ", "y", "uml"),
            ("À", "A", "grave"), ("Á", "A", "acute"), ("Â", "A", "circ"), ("Ã", "A", "tilde"), ("Ä", "A", "uml"),
            ("È", "E", "grave"), ("É", "E", "acute"), ("Ê", "E", "circ"), ("Ë", "E", "uml"),
            ("Ì", "I", "grave"), ("Í", "I", "acute"), ("Î", "I", "circ"), ("Ï", "I", "uml"),
            ("Ò", "O", "grave"), ("Ó", "O", "acute"), ("Ô", "O", "circ"), ("Õ", "O", "tilde"), ("Ö", "O", "uml"),
            ("Ù", "U", "grave"), ("Ú", "U", "acute"), ("Û", "U", "circ"), ("Ü", "U", "uml"),
            ("Ñ", "N", "tilde"), ("Ý", "Y", "acute"),
        ]
        for (ch, base, mark) in accented {
            let key = ch.unicodeScalars.first!.value
            if let cap = caps6[base], let m = upperMarks[mark] {
                t[key] = compose(parse(cap, rowStart: 1), parse(m, rowStart: -1))
            } else if let b = t[base.unicodeScalars.first!.value], let m = lowerMarks[mark] {
                t[key] = compose(b, parse(m.1, rowStart: m.0))
            }
        }
        return t
    }()
}
