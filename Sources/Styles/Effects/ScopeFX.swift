import SwiftUI

// MARK: - Scope

/// An analog storage oscilloscope, photographed close up. A recessed CRT in a graphite bezel; an
/// etched graticule on the faceplate (in front of the phosphor, so it parallaxes against the trace
/// and catches the beam's light); readouts written by the same beam. The beam sweeps a row in from
/// the left, reaches each word's first letter on the frame it's sung and its last letter as it
/// ends, lighting each letter as it crosses it, and writes the word's waveform under it. The trace
/// is stationary phosphor: it decays exponentially from the moment it was written, dims where the
/// beam wrote fast (steep flanks), and is white-hot only right behind the spot.
enum ScopeFX {
    static let options = EffectBuilder.Options(baseSize: 46, wrap: 0.70, lineSpacing: 2.5)

    /// The beam sweeps in this long before a row's first word, and out after its last.
    static let sweepIn = 0.45, sweepOut = 0.35
    /// Phosphor persistence: 1/e decay time of the trace, in seconds.
    static let persistence = 1.1

    static func spans(_ d: EffectLayoutDraft) -> [EffectSpan] {
        d.lines.map { l in
            let first = l.words.first?.start ?? l.start
            return EffectSpan(from: min(l.start - 0.5, first - sweepIn) - 0.02, to: l.end + 0.9, fps: 120)
        }
    }

    static func draw(_ p: EffectLayout, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let g = Geo(p, env)
        let ph = Phosphor(env)
        let u = p.unit, fs = p.fontSize
        let screen = g.screen
        let glass = Path(roundedRect: screen, cornerRadius: g.radius, style: .continuous)

        drawBezel(g, env: env, u: u, ctx: &ctx)

        // The faceplate: unlit phosphor is a dark, faintly tinted grey, a little lighter in the
        // middle where the curved glass faces the viewer.
        let substrate = ph.hue.mix(RGBA(0.5, 0.5, 0.5), 0.6).mix(RGBA(0, 0, 0), 0.9)
        ctx.fill(glass, with: .color(substrate.alpha(0.97).color))
        var c = ctx
        c.clip(to: glass)
        do {
            var e = c
            e.translateBy(x: screen.midX, y: screen.midY)
            e.scaleBy(x: screen.width / screen.height, y: 1)
            let r = screen.height
            e.fill(Path(CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r)),
                   with: .radialGradient(Gradient(colors: [RGBA(1, 1, 1, 0.022).color, RGBA(1, 1, 1, 0).color]),
                                         center: .zero, startRadius: 0, endRadius: r * 0.62))
        }

        // Rows on stage, with their beams.
        var rows: [Row] = []
        for s in p.onStage(t, enter: 0.5, exit: 0.7) {
            let presence = s.presence
            guard presence > 0.002 else { continue }
            let lift = s.shift(fs * 1.15)
            let cy = s.line.rows == 1 ? g.grid.midY - fs * 1.3 : g.grid.midY - fs * 0.65
            for r in 0..<s.line.rows {
                let ry = p.rowY(s.line, r, cy: cy) + lift
                if let row = Row(p, s.line, row: r, textY: ry, presence: presence, sweep: g.sweep) { rows.append(row) }
            }
        }

        // Light scattered inside the faceplate around the spot (veiling glare): faint, wide.
        var add = c
        add.blendMode = .plusLighter
        for row in rows {
            guard let b = row.spot(t) else { continue }
            let rr = g.screen.height * 0.45
            add.fill(FX.circle(b.point(row), rr), with: .radialGradient(
                Gradient(colors: [ph.hue.alpha(0.05 * b.level).color, ph.hue.alpha(0).color]),
                center: b.point(row), startRadius: 0, endRadius: rr))
        }

        // The trace: halo (one blurred layer for every row), then the sharp core.
        let traces = rows.map { $0.trace(t: t) }
        add.drawLayer { l in
            l.addFilter(.blur(radius: 3.2 * u))
            for (row, tr) in zip(rows, traces) {
                guard let tr else { continue }
                for (k, path) in tr.buckets.enumerated() where !path.isEmpty {
                    let shading = tr.shading(row, t: t, ph: ph, scale: 0.55 * Trace.weight(k) * row.presence)
                    l.stroke(path, with: shading, style: StrokeStyle(lineWidth: 3.6 * u, lineCap: .butt, lineJoin: .round))
                }
            }
        }
        for (row, tr) in zip(rows, traces) {
            guard let tr else { continue }
            for (k, path) in tr.buckets.enumerated() where !path.isEmpty {
                let shading = tr.shading(row, t: t, ph: ph, scale: 1.05 * Trace.weight(k) * row.presence)
                c.stroke(path, with: shading, style: StrokeStyle(lineWidth: max(1.35 * u, 0.7), lineCap: .butt, lineJoin: .round))
            }
        }

        // Words: a dim ghost until the beam reaches each letter, then phosphor light that flashes
        // white-hot under the beam and settles.
        drawWords(p, rows: rows, t: t, ph: ph, env: env, ctx: &c)

        // The spot: a white-hot core, a tight bloom and a faint halation ring (light bounced back
        // off the front of the faceplate).
        for row in rows {
            guard let b = row.spot(t) else { continue }
            let pt = b.point(row)
            let ring = 30 * u
            add.fill(FX.circle(pt, ring), with: .radialGradient(Gradient(stops: [
                .init(color: ph.hue.alpha(0).color, location: 0.52),
                .init(color: ph.hue.alpha(0.07 * b.level).color, location: 0.72),
                .init(color: ph.hue.alpha(0).color, location: 1)]), center: pt, startRadius: 0, endRadius: ring))
            let bloom = 13 * u
            add.fill(FX.circle(pt, bloom), with: .radialGradient(Gradient(stops: [
                .init(color: RGBA(1, 1, 1, 0.95 * b.level).color, location: 0),
                .init(color: ph.light(0.9 * b.level, hot: 0.5).color, location: 0.1),
                .init(color: ph.hue.alpha(0.28 * b.level).color, location: 0.3),
                .init(color: ph.hue.alpha(0.07 * b.level).color, location: 0.6),
                .init(color: ph.hue.alpha(0).color, location: 1)]), center: pt, startRadius: 0, endRadius: bloom))
        }

        drawGraticule(g, rows: rows, t: t, ph: ph, u: u, ctx: &c)
        drawReadouts(p, g, rows: rows, t: t, ph: ph, u: u, ctx: &c)
        drawGlass(g, u: u, ctx: &c)

        // The lip of the recess: the bezel's edge, lit from above, catches light at the bottom.
        ctx.stroke(Path(roundedRect: screen.insetBy(dx: -1.5 * u, dy: -1.5 * u), cornerRadius: g.radius + 1.5 * u, style: .continuous),
                   with: .linearGradient(Gradient(colors: [RGBA(0, 0, 0, 0.6).color, RGBA(1, 1, 1, 0.02).color, RGBA(1, 1, 1, 0.09).color]),
                                         startPoint: CGPoint(x: 0, y: screen.minY), endPoint: CGPoint(x: 0, y: screen.maxY)),
                   lineWidth: max(1 * u, 0.5))
    }

    // MARK: Geometry

    fileprivate struct Geo {
        let screen: CGRect
        let radius: Double
        let bezel: Double
        let grid: CGRect
        let div: Double
        let cols: Int
        let rows: Int
        let sweep: ClosedRange<Double>

        init(_ p: EffectLayout, _ env: StyleEnvironment) {
            let u = p.unit, W = p.W, top = Double(env.topInset), avail = p.H - top
            bezel = 15 * u
            let sw = (W * 0.88).rounded()
            let sh = min(avail * 0.8, avail - 2 * bezel - 30 * u).rounded()
            screen = CGRect(x: ((W - sw) / 2).rounded(), y: (top + (avail - sh) / 2).rounded(), width: sw, height: sh)
            radius = min(30 * u, sh * 0.09)
            // Square divisions: 8 down (6 on a wide band), as many across as fit, an even number.
            rows = sw / sh > 2.2 ? 6 : 8
            div = sh * 0.86 / Double(rows)
            var n = Int(sw * 0.94 / div)
            n -= n % 2
            cols = max(n, 2)
            let gw = Double(cols) * div, gh = Double(rows) * div
            grid = CGRect(x: screen.midX - gw / 2, y: screen.midY - gh / 2, width: gw, height: gh)
            sweep = (grid.minX - div * 0.2)...(grid.maxX + div * 0.2)
        }
    }

    /// One row of a line on stage: its words placed, and the beam's path as (time, x) knots.
    fileprivate struct Row {
        struct Word { let index: Int; let w: EWord; let x0: Double; let x1: Double; let origin: CGPoint; let shape: WordShape? }
        let line: Int
        let words: [Word]
        let knots: [(t: Double, x: Double)]
        let base: Double
        let presence: Double
        let fs: Double
        let u: Double
        let seed: UInt64

        init?(_ p: EffectLayout, _ l: ELine, row: Int, textY: Double, presence: Double, sweep: ClosedRange<Double>) {
            var ws: [Word] = []
            for (i, w) in l.words.enumerated() where w.row == row {
                let o = CGPoint(x: p.W / 2 + w.x, y: textY)
                let shape = p.shape(l, i)
                let a = shape?.letters.first?.x0 ?? 0, b = shape?.letters.last?.x1 ?? w.width
                ws.append(Word(index: i, w: w, x0: o.x + a, x1: o.x + max(b, a + 1), origin: o, shape: shape))
            }
            guard let first = ws.first, let last = ws.last else { return nil }
            var k: [(t: Double, x: Double)] = [(first.w.start - ScopeFX.sweepIn, min(sweep.lowerBound, first.x0 - 1))]
            func add(_ t: Double, _ x: Double) {
                let pt = k[k.count - 1]
                k.append((max(t, pt.t + 0.001), max(x, pt.x + 0.01)))
            }
            for w in ws {
                add(w.w.start, w.x0)
                add(max(w.w.end, w.w.start + 0.05), w.x1)
            }
            add(last.w.end + ScopeFX.sweepOut, max(sweep.upperBound, last.x1 + 1))
            line = l.index
            words = ws
            knots = k
            base = textY + p.fontSize * 1.3
            self.presence = presence
            fs = p.fontSize; u = p.unit; seed = p.seed
        }

        /// The beam's x at time t (nil before the sweep starts).
        func x(at t: Double) -> Double? {
            guard t >= knots[0].t else { return nil }
            for i in 1..<knots.count where t < knots[i].t {
                let a = knots[i - 1], b = knots[i]
                return a.x + (b.x - a.x) * (t - a.t) / (b.t - a.t)
            }
            return knots[knots.count - 1].x
        }

        struct Spot { let x: Double; let y: Double; let level: Double; func point(_ r: Row) -> CGPoint { CGPoint(x: x, y: y) } }

        /// The spot while it's unblanked (it fades in at the left and out at the right edge).
        func spot(_ t: Double) -> Spot? {
            let t0 = knots[0].t, t1 = knots[knots.count - 1].t
            guard t > t0, t < t1, let x = x(at: t) else { return nil }
            let level = smoothstep(t0, t0 + 0.05, t) * (1 - smoothstep(t1 - 0.06, t1, t)) * presence
            guard level > 0.004 else { return nil }
            return Spot(x: x, y: base - signal(x), level: level)
        }

        /// The stationary signal under the row: upward deflection at x, in points.
        func signal(_ x: Double) -> Double {
            // Baseline hiss: a fraction of a point, fine-grained.
            var v = (valueNoise(x / (2.6 * u), seed: seed &+ UInt64(line)) - 0.5) * 0.9 * u
            for w in words where x > w.x0 - 1 && x < w.x1 + 1 {
                let span = max(w.x1 - w.x0, 1), q = (x - w.x0) / span
                let (a, f, ph) = hash3(line, w.index, 31, seed)
                // A sung syllable: fast attack, decay to a sustain, release at the end.
                let env = smoothstep(0, 0.05, q) * (0.62 + 0.38 * exp(-q * 4)) * (1 - smoothstep(0.84, 1, q))
                let lambda = fs * (0.36 + 0.22 * f)
                let phase = (x - w.x0) / lambda * 2 * .pi
                let wobble = 1 + 0.18 * (valueNoise(x / (fs * 0.5), seed: seed &+ UInt64(w.index) &* 77) - 0.5)
                v += fs * (0.22 + 0.12 * a) * env * wobble * (sin(phase) + 0.32 * sin(2.02 * phase + 6.283 * ph)) / 1.2
            }
            return v
        }

        func trace(t: Double) -> Trace? {
            guard let bx = x(at: t) else { return nil }
            let x0 = knots[0].x
            guard bx - x0 > 0.5 else { return nil }
            return Trace(row: self, from: x0, to: bx)
        }
    }

    /// A row's written trace, split by the beam's writing speed (steep flanks are drawn fast, so
    /// they get fewer electrons per point and glow dimmer, as on a real CRT).
    fileprivate struct Trace {
        static let levels = 5
        static func weight(_ k: Int) -> Double { 0.16 + 0.84 * pow((Double(k) + 0.5) / Double(levels), 1.2) }

        var buckets: [Path]
        let from: Double
        let to: Double
        let endY: Double

        init(row: Row, from: Double, to: Double) {
            self.from = from
            self.to = to
            var b = [Path](repeating: Path(), count: Trace.levels)
            var last = -1
            let step = max(1.2 * row.u, 0.75)
            // Samples on a fixed grid (so the written trace never shimmers), plus the beam's x.
            var x = from
            var y = row.base - row.signal(x)
            var n = 1.0
            while x < to {
                let nx = min(from + n * step, to)
                n += 1
                let ny = row.base - row.signal(nx)
                let s = (ny - y) / max(nx - x, 0.01)
                let speed = 1 / (1 + s * s).squareRoot()
                let k = min(Trace.levels - 1, Int(speed * Double(Trace.levels)))
                if k != last { b[k].move(to: CGPoint(x: x, y: y)) }
                b[k].addLine(to: CGPoint(x: nx, y: ny))
                last = k
                x = nx; y = ny
            }
            buckets = b
            endY = y
        }

        /// Brightness along x: each point decays from the moment the beam wrote it; white-hot
        /// right behind the spot.
        func shading(_ row: Row, t: Double, ph: Phosphor, scale: Double) -> GraphicsContext.Shading {
            let ages: [Double] = [0, 0.006, 0.014, 0.025, 0.04, 0.06, 0.09, 0.13, 0.19, 0.27, 0.38, 0.52, 0.7, 0.95, 1.3, 1.8, 2.5, 3.5, 5]
            let span = max(to - from, 0.5)
            var stops: [Gradient.Stop] = []
            var lastLoc = 2.0
            for a in ages {
                let x = row.x(at: t - a) ?? from
                let loc = clamp01((x - from) / span)
                guard loc < lastLoc - 0.0005 else { if loc <= 0 { break }; continue }
                let level = exp(-a / ScopeFX.persistence)
                stops.append(.init(color: ph.light(level * scale, hot: exp(-a / 0.035)).color, location: loc))
                lastLoc = loc
                if loc <= 0 { break }
            }
            if lastLoc > 0, let last = stops.last { stops.append(.init(color: last.color, location: 0)) }
            stops.reverse()
            return .linearGradient(Gradient(stops: stops), startPoint: CGPoint(x: from, y: 0), endPoint: CGPoint(x: from + span, y: 0))
        }
    }

    /// Phosphor light tinted by the album: a neutral palette gives the classic P31 green.
    fileprivate struct Phosphor {
        let hue: RGBA
        let text: RGBA
        let ghost: RGBA

        init(_ env: StyleEnvironment) {
            let h = env.colors.highlight
            let mx = max(h.r, h.g, h.b), mn = min(h.r, h.g, h.b)
            let sat = mx > 0 ? (mx - mn) / mx : 0
            let hue = sat < 0.16 ? RGBA(0.36, 1, 0.52) : h.saturated(0.72, value: 1)
            self.hue = RGBA(hue.r, hue.g, hue.b, 1)
            // Lit words: the lyric text colour lit from inside by the phosphor.
            text = env.colors.text.alpha(1).mix(self.hue, 0.32).mix(RGBA(1, 1, 1), 0.12)
            // Unlit words: written faintly, waiting for the beam.
            ghost = env.colors.secondary.alpha(1).mix(self.hue, 0.4).mix(RGBA(0.5, 0.5, 0.5), 0.2).alpha(0.42)
        }

        /// Emitted light of `level` (0...1+); `hot` whitens it toward the beam's colour temperature.
        func light(_ level: Double, hot: Double = 0) -> RGBA {
            let w = min(0.92, 0.85 * clamp01(hot) + 0.5 * smoothstep(0.9, 1.6, level))
            return hue.mix(RGBA(1, 1, 1), w).alpha(clamp01(level))
        }
    }

    // MARK: Words

    fileprivate static func drawWords(_ p: EffectLayout, rows: [Row], t: Double, ph: Phosphor, env: StyleEnvironment, ctx c: inout GraphicsContext) {
        let fs = p.fontSize
        struct Lit { let path: Path; let lit: Double; let flash: Double; let presence: Double }
        var letters: [Lit] = []
        for row in rows {
            for w in row.words {
                guard let shape = w.shape else { continue }
                let dur = max(w.w.end - w.w.start, 0.05), span = max(w.x1 - w.x0, 1)
                for L in shape.letters {
                    // The beam reaches this letter's left edge at exactly this time.
                    let at = w.w.start + clamp01((w.origin.x + L.x0 - w.x0) / span) * dur
                    let age = t - at
                    let lit = Attack.light(age)
                    let flash = age > 0 ? lit * exp(-age / 0.22) : 0
                    letters.append(Lit(path: L.path.offsetBy(dx: w.origin.x, dy: w.origin.y), lit: lit, flash: flash, presence: row.presence))
                }
            }
        }
        // Glow of lit letters (phosphor light diffusing in the glass): one blurred layer.
        var add = c
        add.blendMode = .plusLighter
        if letters.contains(where: { $0.lit > 0.01 }) {
            add.drawLayer { l in
                l.addFilter(.blur(radius: fs * 0.14))
                for L in letters where L.lit > 0.01 {
                    l.fill(L.path, with: .color(ph.hue.alpha((0.34 * L.lit + 0.5 * L.flash) * L.presence).color))
                }
            }
        }
        // The letters themselves: settle from a white-hot flash to the lit colour.
        for L in letters {
            let settled = ph.text.mix(RGBA(1, 1, 1), 0.75 * L.flash)
            let col = ph.ghost.mix(settled, L.lit)
            c.fill(L.path, with: .color(col.alpha(L.presence).color))
        }
        // Bloom where it's brightest: only the flash, wide and faint.
        if letters.contains(where: { $0.flash > 0.03 }) {
            add.drawLayer { l in
                l.addFilter(.blur(radius: fs * 0.42))
                for L in letters where L.flash > 0.03 {
                    l.fill(L.path, with: .color(ph.light(0.55 * L.flash * L.presence, hot: 0.2).color))
                }
            }
        }
    }

    // MARK: Faceplate

    fileprivate static func drawGraticule(_ g: Geo, rows: [Row], t: Double, ph: Phosphor, u: Double, ctx c: inout GraphicsContext) {
        let gr = g.grid, d = g.div
        var lines = Path(), ticks = Path(), dots = Path()
        for i in 0...g.cols {
            let x = gr.minX + d * Double(i)
            lines.move(to: CGPoint(x: x, y: gr.minY)); lines.addLine(to: CGPoint(x: x, y: gr.maxY))
        }
        for i in 0...g.rows {
            let y = gr.minY + d * Double(i)
            lines.move(to: CGPoint(x: gr.minX, y: y)); lines.addLine(to: CGPoint(x: gr.maxX, y: y))
        }
        // Minor ticks every fifth of a division along the centre axes.
        let tl = max(d * 0.07, 1.5 * u)
        for i in 0...(g.cols * 5) where i % 5 != 0 {
            let x = gr.minX + d * Double(i) / 5
            ticks.move(to: CGPoint(x: x, y: gr.midY - tl)); ticks.addLine(to: CGPoint(x: x, y: gr.midY + tl))
        }
        for i in 0...(g.rows * 5) where i % 5 != 0 {
            let y = gr.minY + d * Double(i) / 5
            ticks.move(to: CGPoint(x: gr.midX - tl, y: y)); ticks.addLine(to: CGPoint(x: gr.midX + tl, y: y))
        }
        // Rise-time marks (0 / 10 / 90 / 100 %) as dotted rules, as etched on real graticules.
        let half = Double(g.rows) / 2
        for k in [-2.5, -2.0, 2.0, 2.5] where abs(k) < half {
            let y = gr.midY + k * d
            var x = gr.minX + d / 5
            while x < gr.maxX - 1 {
                if abs(x - gr.midX) > 1 { dots.addEllipse(in: CGRect(x: x - 0.6 * u, y: y - 0.6 * u, width: 1.2 * u, height: 1.2 * u)) }
                x += d / 5
            }
        }
        let w = max(0.8 * u, 0.5)
        // The etching sits on the front of the glass, a few mm in front of the phosphor: its
        // shadow falls on the phosphor below-right (seen only where the phosphor is lit).
        var sh = c
        sh.translateBy(x: 1.0 * u, y: 1.6 * u)
        sh.stroke(lines, with: .color(.black.opacity(0.35)), lineWidth: w * 1.4)
        let etch = RGBA(0.78, 0.8, 0.8).mix(ph.hue, 0.18)
        c.stroke(lines, with: .color(etch.alpha(0.105).color), lineWidth: w)
        c.stroke(ticks, with: .color(etch.alpha(0.16).color), lineWidth: w)
        c.fill(dots, with: .color(etch.alpha(0.18).color))
        // Etched lines near the spot are lit by it.
        var add = c
        add.blendMode = .plusLighter
        for row in rows {
            guard let s = row.spot(t) else { continue }
            let r = d * 2.4, pt = CGPoint(x: s.x, y: s.y)
            let shade = GraphicsContext.Shading.radialGradient(Gradient(colors: [ph.light(0.42 * s.level, hot: 0.2).color, ph.hue.alpha(0).color]),
                                                               center: pt, startRadius: 0, endRadius: r)
            var l = add
            l.clip(to: FX.circle(pt, r))
            l.stroke(lines, with: shade, lineWidth: w)
            l.stroke(ticks, with: shade, lineWidth: w)
        }
    }

    fileprivate static func drawReadouts(_ p: EffectLayout, _ g: Geo, rows: [Row], t: Double, ph: Phosphor, u: Double, ctx c: inout GraphicsContext) {
        let size = (g.div * 0.21).rounded()
        guard size >= 8 else { return }
        let mono = Font.system(size: size, weight: .medium, design: .monospaced)
        let col = ph.light(0.62, hot: 0.18)
        let gr = g.grid
        let ty = gr.minY + g.div * 0.36, by = gr.maxY - g.div * 0.36
        let inset = g.div * 0.3
        func text(_ s: String, _ a: Double = 1) -> Text { Text(verbatim: s).font(mono).foregroundColor(col.alpha(a).color) }
        c.draw(text("CH1  500mV   BW"), at: CGPoint(x: gr.minX + inset, y: ty), anchor: .leading)
        c.draw(text("A  250ms   CH1 \u{2197} 120mV"), at: CGPoint(x: gr.maxX - inset, y: ty), anchor: .trailing)
        c.draw(text("STORE  PERSIST 1.1s"), at: CGPoint(x: gr.maxX - inset, y: by), anchor: .trailing)
        // Which line of the lyrics is on screen, cross-fading with the hand-off.
        var seen = Set<Int>()
        for row in rows where seen.insert(row.line).inserted {
            c.draw(text(String(format: "SEQ %02d / %02d", row.line + 1, p.lines.count), row.presence), at: CGPoint(x: gr.minX + inset, y: by), anchor: .leading)
        }
        // Ground reference markers at the left edge of each trace.
        for (i, row) in rows.enumerated() {
            let y = row.base, x = gr.minX - g.div * 0.02
            var tri = Path()
            let h = size * 0.42
            tri.move(to: CGPoint(x: x - h * 1.3, y: y - h)); tri.addLine(to: CGPoint(x: x, y: y)); tri.addLine(to: CGPoint(x: x - h * 1.3, y: y + h)); tri.closeSubpath()
            c.fill(tri, with: .color(col.alpha(0.8 * row.presence).color))
            let ch = rows.prefix(i).filter { $0.line == row.line }.count + 1
            c.draw(Text(verbatim: "\(ch)").font(mono).foregroundColor(col.alpha(0.8 * row.presence).color),
                   at: CGPoint(x: x - h * 1.3 - size * 0.25, y: y), anchor: .trailing)
        }
    }

    fileprivate static func drawGlass(_ g: Geo, u: Double, ctx c: inout GraphicsContext) {
        let s = g.screen
        // Curvature: the faceplate falls away toward the corners.
        do {
            var e = c
            e.translateBy(x: s.midX, y: s.midY)
            e.scaleBy(x: s.width / s.height, y: 1)
            let r = s.height
            e.fill(Path(CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r)),
                   with: .radialGradient(Gradient(stops: [.init(color: .black.opacity(0), location: 0.45),
                                                          .init(color: .black.opacity(0.22), location: 0.78),
                                                          .init(color: .black.opacity(0.5), location: 1)]),
                                         center: .zero, startRadius: 0, endRadius: r * 0.74))
        }
        // The bezel shades the top of the recessed glass.
        let shadeH = 22 * u
        c.fill(Path(CGRect(x: s.minX, y: s.minY, width: s.width, height: shadeH)),
               with: .linearGradient(Gradient(colors: [.black.opacity(0.55), .black.opacity(0)]),
                                     startPoint: CGPoint(x: 0, y: s.minY), endPoint: CGPoint(x: 0, y: s.minY + shadeH)))
        // A broad, soft reflection of the room on the upper half of the curved glass.
        var sheen = Path()
        sheen.addEllipse(in: CGRect(x: s.minX - s.width * 0.1, y: s.minY - s.height * 0.95, width: s.width * 0.95, height: s.height * 1.45))
        c.fill(sheen, with: .linearGradient(Gradient(colors: [.white.opacity(0.045), .white.opacity(0.012), .white.opacity(0)]),
                                            startPoint: CGPoint(x: s.minX, y: s.minY), endPoint: CGPoint(x: s.minX + s.width * 0.25, y: s.minY + s.height * 0.55)))
        // Specular along the top inner edge, where the glass curves into the bezel.
        var edge = Path()
        let y = s.minY + 2.2 * u
        edge.move(to: CGPoint(x: s.minX + g.radius, y: y))
        edge.addLine(to: CGPoint(x: s.maxX - g.radius, y: y))
        c.stroke(edge, with: .linearGradient(Gradient(stops: [.init(color: .white.opacity(0), location: 0),
                                                             .init(color: .white.opacity(0.10), location: 0.3),
                                                             .init(color: .white.opacity(0.05), location: 0.7),
                                                             .init(color: .white.opacity(0), location: 1)]),
                                             startPoint: CGPoint(x: s.minX, y: 0), endPoint: CGPoint(x: s.maxX, y: 0)),
                 lineWidth: max(0.8 * u, 0.5))
    }

    fileprivate static func drawBezel(_ g: Geo, env: StyleEnvironment, u: Double, ctx: inout GraphicsContext) {
        let s = g.screen, b = g.bezel
        let outer = s.insetBy(dx: -b, dy: -b)
        let shape = Path(roundedRect: outer, cornerRadius: g.radius + b * 0.8, style: .continuous)
        var top = RGBA(0.155, 0.157, 0.165), bottom = RGBA(0.075, 0.076, 0.08)
        if let album = env.albumBackground {
            top = top.mix(album.shadow.alpha(1), 0.22); bottom = bottom.mix(album.shadow.alpha(1), 0.22)
        }
        ctx.drawLayer { l in
            l.addFilter(.shadow(color: .black.opacity(0.55), radius: 22 * u, y: 12 * u))
            l.fill(shape, with: .linearGradient(Gradient(colors: [top.color, bottom.color]),
                                                startPoint: CGPoint(x: 0, y: outer.minY), endPoint: CGPoint(x: 0, y: outer.maxY)))
        }
        // Machined chamfer on the outer edge, catching overhead light.
        ctx.stroke(Path(roundedRect: outer.insetBy(dx: 0.5 * u, dy: 0.5 * u), cornerRadius: g.radius + b * 0.8 - 0.5 * u, style: .continuous),
                   with: .linearGradient(Gradient(stops: [.init(color: .white.opacity(0.26), location: 0),
                                                         .init(color: .white.opacity(0.05), location: 0.35),
                                                         .init(color: .white.opacity(0.02), location: 1)]),
                                         startPoint: CGPoint(x: 0, y: outer.minY), endPoint: CGPoint(x: 0, y: outer.maxY)),
                   lineWidth: max(1 * u, 0.5))
        // The recess the CRT sits in.
        ctx.stroke(Path(roundedRect: s, cornerRadius: g.radius, style: .continuous), with: .color(.black.opacity(0.85)), lineWidth: 6 * u)
    }
}
