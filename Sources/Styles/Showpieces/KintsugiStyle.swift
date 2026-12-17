import SwiftUI
import AppKit

/// A thrown porcelain plate breaks along shared edges. Every word lifts the pieces
/// nearest its position, then a bright front of lacquer joins them back together.
struct KintsugiStyle: LyricStyle {
    struct Piece: Sendable {
        let body, seam, lip, marks, crazing: Path
        let center: CGPoint
        let dx, dy, tilt, tone: Double
    }

    struct Prepared: Sendable {
        let layout: EffectLayout
        let pieces: [Piece]
        let rect: CGRect
        let glaze, cobalt, gold, honey, porcelain: RGBA
    }

    static let enter = 0.38
    static let exit = 0.50

    // Clip the disk to the nearest site. The same two sites always share one
    // edge. Its midpoint gives both faces the same chip pattern, in reverse.
    private static func fracture(_ rect: CGRect, seed: UInt64, low: Bool) -> [Piece] {
        let rx = rect.width / 2, ry = rect.height / 2
        let cx = rect.midX, cy = rect.midY
        let n = low ? 14 : 21
        let sites = (0..<n).map { i -> CGPoint in
            let (a,b,_) = hash3(i, 92, 3, seed)
            let angle = Double(i) * 2.399963 + (a - 0.5) * 0.40
            let r = sqrt((Double(i) + b) / Double(n)) * 0.94
            return CGPoint(x: r * cos(angle), y: r * sin(angle))
        }
        func point(_ v: CGPoint) -> CGPoint {
            CGPoint(x: cx + v.x * rx, y: cy + v.y * ry)
        }
        let circle = (0..<192).map { i -> CGPoint in
            let a = Double(i) * .pi / 96
            return CGPoint(x: cos(a), y: sin(a))
        }
        var pieces = [Piece]()
        for (i, s) in sites.enumerated() {
            var polygon = circle
            for (j, other) in sites.enumerated() where i != j {
                let nx = (other.x - s.x) * 1.52, ny = other.y - s.y
                let offset = (nx * (s.x + other.x) + ny * (s.y + other.y)) * 0.5
                func side(_ p: CGPoint) -> Double { nx * p.x + ny * p.y - offset }
                var clipped = [CGPoint]()
                guard var a = polygon.last else { break }
                for b in polygon {
                    let sa = side(a), sb = side(b)
                    if (sa <= 0) != (sb <= 0) {
                        let u = sa / (sa - sb)
                        clipped.append(CGPoint(x: a.x + (b.x - a.x) * u, y: a.y + (b.y - a.y) * u))
                    }
                    if sb <= 0 { clipped.append(b) }
                    a = b
                }
                polygon = clipped
            }
            guard let last = polygon.last else { continue }
            var a = last
            var body = Path(), seam = Path(), lip = Path(), marks = Path(), crazing = Path()
            body.move(to: point(a))
            for b in polygon {
                defer { a = b }
                let length = hypot(b.x - a.x, b.y - a.y)
                let outer = length < 0.034 && hypot(a.x, a.y) > 0.9998 && hypot(b.x, b.y) > 0.9998
                if outer {
                    body.addLine(to: point(b))
                    for k in [1.0, 0.977, 0.928, 0.917] {
                        lip.move(to: point(CGPoint(x: a.x * k, y: a.y * k)))
                        lip.addLine(to: point(CGPoint(x: b.x * k, y: b.y * k)))
                    }
                    continue
                }
                let forward = a.x < b.x
                let lo = forward ? a : b, hi = forward ? b : a
                let dx = hi.x - lo.x, dy = hi.y - lo.y
                let id = Int(((lo.x + hi.x) * 7309).rounded())
                let jd = Int(((lo.y + hi.y) * 8713).rounded())
                let steps = max(3, Int((length * 38).rounded()))
                seam.move(to: point(a))
                for k in 1...steps {
                    let m = forward ? k : steps - k
                    let t = Double(m) / Double(steps)
                    let (r, v, z) = hash3(id, jd, m, seed)
                    let zig = (r - 0.5) * 0.068 + sin(t * 10 + v) * 0.038 + (z - 0.5) * 0.026
                    let q = zig * min(1, min(t, 1 - t) * 5)
                    let p = point(CGPoint(x: lo.x + t * dx - dy * q, y: lo.y + t * dy + dx * q))
                    body.addLine(to: p)
                    seam.addLine(to: p)
                    if !low && k == steps / 2 && length > 0.24 {
                        let end = point(s)
                        crazing.move(to: p)
                        for d in 1...5 {
                            let (a,b,_) = hash3(id, i, d, seed)
                            let f = Double(d) * 0.083
                            crazing.addLine(to: CGPoint(x: p.x + (end.x - p.x) * f + (a - 0.5) * rx * 0.019,
                                                       y: p.y + (end.y - p.y) * f + (b - 0.5) * ry * 0.031))
                        }
                    }
                }
            }
            body.closeSubpath()
            let (ka, kb, kc) = hash3(i, 25, 92, seed)
            // Mineral flecks are carried along by the porcelain, including during a seek.
            let center = point(s)
            for k in 0..<(low ? 8 : 56) {
                let (x,y,r) = hash3(i, k, 401, seed)
                let p = CGPoint(x: center.x + rx * (x - 0.5) * 0.56, y: center.y + ry * (y - 0.5) * 0.68)
                let rad = max(0.3, ry * (0.001 + 0.003 * r * r))
                if body.contains(p) { marks.addEllipse(in: CGRect(x: p.x, y: p.y, width: rad * 2, height: rad * 2)) }
            }
            pieces.append(Piece(body: body, seam: seam, lip: lip, marks: marks, crazing: crazing, center: center,
                                dx: (s.x + (ka - 0.5) * 0.3) * rx * 0.074,
                                dy: (s.y + (kb - 0.5) * 0.3) * ry * 0.114,
                                tilt: (ka - 0.5) * 0.115, tone: kc))
        }
        return pieces
    }

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let layout = EffectBuilder.build(.aurora, tl, env: env,
            options: .init(baseSize: env.surface == .fullScreen ? 80 : 64, wrap: 0.72, lineSpacing: 1.12), spans: { _ in [] })
        let w = layout.W, h = max(1, layout.H - env.topInset)
        let rect = CGRect(x: w * 0.045, y: env.topInset + h * 0.074, width: w * 0.91, height: h * 0.852)
        let tint = env.colors.highlight.alpha(1)
        let glaze = RGBA(0.10, 0.34, 0.41).mix(tint, 0.27)
        let cobalt = RGBA(0.014, 0.048, 0.10).mix(env.colors.secondary.alpha(1), 0.075)
        return Prepared(layout: layout, pieces: Self.fracture(rect, seed: env.seed, low: env.lowPower), rect: rect,
                        glaze: glaze, cobalt: cobalt, gold: RGBA(1, 0.77, 0.30), honey: RGBA(0.68, 0.31, 0.052),
                        porcelain: RGBA(1, 0.977, 0.86))
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        let i = p.layout.line(at: t, lead: Self.enter)
        if i >= 0, t < p.layout.lines[i].end + 1.1 {
            return .animating(fps: env.reduceMotion ? 24 : (env.lowPower ? 60 : 120))
        }
        return .idle(until: p.layout.lines.indices.contains(i + 1) ? p.layout.lines[i + 1].start - Self.enter : nil)
    }

    @MainActor func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        Canvas(colorMode: .linear) { ctx, size in
            let center = CGPoint(x: p.rect.midX, y: p.rect.midY)
            let u = max(0.35, p.layout.unit)
            let lines = p.layout.onStage(t, enter: Self.enter, exit: Self.exit)
            let black = RGBA(0.016,0.017,0.028)
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
                Gradient(colors: [black.color, RGBA(0.078,0.049,0.03).color, black.color]),
                center: center, startRadius: 0, endRadius: max(p.rect.width, p.rect.height) * 0.57))
            let dyn = env.dynamics ?? VisualDynamics()
            let front = CGPoint(x: p.rect.minX + p.rect.width * 0.20, y: p.rect.minY)
            let end = CGPoint(x: p.rect.maxX, y: p.rect.maxY)
            let metal = GraphicsContext.Shading.linearGradient(Gradient(colors: [
                p.honey.color, p.gold.color, p.porcelain.color, p.honey.color, p.gold.color, p.porcelain.color, p.honey.color
            ]), startPoint: front, endPoint: end)
            let recent = p.layout.line(at: t)
            let baseCrevice = 0.24 + 0.14 * dyn.bass + 0.26 * dyn.hit
            for piece in p.pieces {
                var impact = 0.0, heat = 0.0, weld = 0.0
                if recent >= 0 {
                    for j in max(0, recent - 2)...recent {
                        let line = p.layout.lines[j]
                        for (wi, w) in line.words.enumerated() where w.start <= t && t - w.start < 1.28 {
                            let distance = abs(piece.center.x - center.x - w.x - w.width / 2) / max(1, p.rect.width)
                            let age = t - w.start - distance * 0.14
                            let strength = wi == 0 ? 0.94 : 0.22 + 0.94 * exp(-distance * distance * 24)
                            let open = smoothstep(0, 0.08, age) * (1 - smoothstep(0.14, 0.78, age))
                            let seal = smoothstep(0.10, 0.72, age)
                            let glow = smoothstep(0.08, 0.30, age) * (1 - smoothstep(0.36, 1.15, age)) * strength
                            impact = max(impact, open * strength)
                            if glow > heat { heat = glow; weld = seal }
                        }
                    }
                }
                let move = env.reduceMotion ? 0.20 : min(1.12, baseCrevice * (0.45 + 0.55 * piece.tone) + impact * 0.88)
                var g = ctx
                g.translateBy(x: piece.center.x + move * piece.dx, y: piece.center.y + move * piece.dy)
                g.rotate(by: .radians(piece.tilt * move))
                g.translateBy(x: -piece.center.x, y: -piece.center.y)
                let cut = max(1.4, u * (2.6 + 3.8 * move))
                // Exposed warm stoneware/bisque fracture rim beneath each lifted shard.
                g.fill(piece.body.offsetBy(dx: -move * 1.4 * u, dy: cut), with: .color(RGBA(0.27, 0.125, 0.058).color))
                let bright = p.glaze.mix(p.porcelain, 0.05 + 0.16 * piece.tone + 0.12 * move)
                let mid = p.cobalt.mix(p.glaze, 0.17 + 0.29 * piece.tone)
                g.fill(piece.body, with: .radialGradient(Gradient(colors: [bright.color, mid.color, p.cobalt.color]),
                    center: front, startRadius: 0, endRadius: p.rect.width * 0.84))
                g.fill(piece.marks, with: .color(p.porcelain.alpha(0.26).color))
                g.stroke(piece.lip, with: metal, lineWidth: max(0.7, u * 1.45))
                g.stroke(piece.crazing, with: .color(p.gold.alpha(0.50 + 0.45 * max(heat, dyn.hit * 0.5)).color),
                         style: StrokeStyle(lineWidth: max(0.65, u * 1.05), lineJoin: .round))
                let width = u * (3.2 + 2.4 * piece.tone)
                // Deep dark chasm under the break before gold urushi lacquer edges catch the light.
                g.stroke(piece.seam, with: .color(black.alpha(0.95).color),
                         style: StrokeStyle(lineWidth: width + cut * 1.15, lineJoin: .round))
                g.stroke(piece.seam, with: metal,
                         style: StrokeStyle(lineWidth: width * (1.0 - 0.50 * move), lineJoin: .round))
                let ember = max(heat, 0.14 + 0.30 * dyn.hit)
                if ember > 0.016 {
                    var glow = g
                    glow.blendMode = .plusLighter
                    glow.stroke(piece.seam, with: .color(p.gold.alpha(0.14 * ember).color),
                                style: StrokeStyle(lineWidth: width * 4.2, lineJoin: .round))
                    let seamFrac = weld + (1 - weld) * (1 - smoothstep(0.015, 0.08, heat))
                    let join = piece.seam.trimmedPath(from: 0, to: clamp01(seamFrac))
                    glow.stroke(join, with: .color(p.gold.alpha(ember * 0.62).color),
                                style: StrokeStyle(lineWidth: width * 1.42, lineJoin: .round))
                    glow.stroke(join, with: .color(p.porcelain.alpha(ember * 0.85).color),
                                style: StrokeStyle(lineWidth: width * 0.50, lineJoin: .round))
                }
            }
            for st in lines {
                let opacity = LineHandoff.show(appear: st.appear, leave: st.leave)
                guard opacity > 0.002 else { continue }
                var g = ctx
                let line = st.line
                let widest = line.words.reduce(0.0) { max($0, $1.x + $1.width) } * 2
                let fit = min(1, p.rect.width * 0.85 / max(1, widest),
                              p.rect.height * 0.74 / (p.layout.lineHeight * Double(max(1, line.rows))))
                g.translateBy(x: center.x, y: center.y)
                g.scaleBy(x: fit, y: fit)
                let fs = p.layout.fontSize
                let rh = Double(line.rows) * p.layout.lineHeight * 0.44 + fs * 0.42
                let rw = widest / 2 + fs * 1.25
                var shadow = g
                shadow.scaleBy(x: rw, y: rh)
                shadow.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)), with: .radialGradient(
                    Gradient(colors: [black.alpha(0.56 * opacity).color, .clear]), center: .zero, startRadius: 0.25, endRadius: 1))
                for (i,w) in line.words.enumerated() {
                    let o = p.layout.origin(line, w, cx: 0, cy: 0)
                    let glyph = p.layout.glyphs(line, i, at: o)
                    let age = t - w.start
                    let flash = Attack.light(age) * exp(-max(0, age) / 0.24)
                    let bright = p.porcelain.mix(p.gold, 0.49 - 0.44 * flash)
                    let alpha = opacity * (0.58 + 0.42 * smoothstep(-0.07, 0.02, age))
                    g.stroke(glyph, with: .color(black.alpha(alpha * 0.94).color),
                             style: StrokeStyle(lineWidth: fs * 0.095, lineJoin: .round))
                    FX.wipe(&g, glyph, x: o.x, width: w.width, progress: w.progress(at: t),
                            unlit: p.porcelain.alpha(alpha * 0.90), lit: bright.alpha(alpha), feather: fs * 0.11)
                    if !env.reduceMotion && flash > 0.03 {
                        for k in 0..<(env.lowPower ? 4 : 8) {
                            let (ka, kb, kc) = hash3(line.index, i, k, env.seed)
                            let ang = (ka - 0.5) * 2.8 + (k % 2 == 0 ? -.pi * 0.5 : .pi * 0.5)
                            let dist = fs * (0.38 + (1 - exp(-age * 5.2)) * (0.55 + 0.55 * kb))
                            let sx = o.x + w.width * (0.12 + 0.76 * kc) + cos(ang) * dist * 0.35
                            let sy = o.y + sin(ang) * dist
                            let r = fs * (0.014 + 0.022 * kb) * (1 - clamp01(age / 0.38))
                            if r > 0.2 {
                                g.fill(FX.circle(CGPoint(x: sx, y: sy), r),
                                       with: .color(p.gold.mix(p.porcelain, kc * 0.5).alpha(min(1, flash * alpha * 0.95)).color))
                            }
                        }
                    }
                }
            }
        }.frame(width: env.canvas.width, height: env.canvas.height)
    }
}
