import SwiftUI

// MARK: - Vinyl

/// A record turning at the bottom of the screen, the lyrics riding its outer groove. Words come
/// round from the right and every letter lights the moment it passes under the stylus, so the
/// needle plays the words exactly as they're sung, and the sung words gather on the left, reading
/// left to right. Black lacquer with fine grooves and the two still highlights light makes on vinyl,
/// a label in the album's colours turning at 33⅓, and a proper tonearm.
enum VinylFX {
    static let options = EffectBuilder.Options(baseSize: 44, wrap: 50)
    static func spans(_ d: EffectLayoutDraft) -> [EffectSpan] {
        d.lines.map { EffectSpan(from: $0.start - 4, to: $0.end + 4, fps: 120) }
    }

    /// Text speed along the groove for a line: fast enough that words never overlap.
    static func speed(_ line: ELine, _ p: EffectLayout) -> Double {
        var v = 120 * p.unit
        let gap = p.fontSize * 0.42
        for i in 0..<max(line.words.count - 1, 0) {
            let a = line.words[i], b = line.words[i + 1]
            v = max(v, (a.width + gap) / max(b.start - a.start, 0.08))
        }
        return min(v, 900 * p.unit)
    }

    static func draw(_ p: EffectLayout, t: Double, env: StyleEnvironment, ctx: inout GraphicsContext) {
        let u = p.unit, W = p.W, H = p.H
        let top = Double(env.topInset)
        let R = min((H - top) * 0.74, W * 0.42)            // the lyric groove
        let C = CGPoint(x: W / 2, y: top + (H - top) * 0.34 + R)
        let outer = R * 1.13, labelR = R * 0.36
        let hl = env.colors.highlight
        let spin = env.reduceMotion ? 0 : -t * 2 * .pi * (100.0 / 3.0) / 60     // counter-clockwise: left to right on top

        // The platter: machined aluminium under the record, its rim ringed with strobe dots that turn
        // with it (the speed check every real deck has).
        let platterR = outer * 1.045
        ctx.drawLayer { l in
            l.addFilter(.shadow(color: .black.opacity(0.6), radius: 40 * u, y: 16 * u))
            l.fill(FX.circle(C, platterR), with: .radialGradient(Gradient(colors: [Color(white: 0.2), Color(white: 0.3), Color(white: 0.16)]),
                                                                center: C, startRadius: outer * 0.98, endRadius: platterR))
        }
        ctx.drawLayer { l in
            l.clip(to: FX.circle(C, platterR))
            l.blendMode = .plusLighter
            l.fill(FX.circle(C, platterR), with: .conicGradient(Gradient(stops: [
                .init(color: .clear, location: 0), .init(color: .white.opacity(0.22), location: 0.1), .init(color: .clear, location: 0.2),
                .init(color: .clear, location: 0.5), .init(color: .white.opacity(0.16), location: 0.6), .init(color: .clear, location: 0.7),
                .init(color: .clear, location: 1)]), center: C, angle: .degrees(-145)))
        }
        var strobe = Path()
        let dots = 96
        for i in 0..<dots {
            let ang = Double(i) / Double(dots) * 2 * .pi + spin
            let rr = (outer + platterR) / 2
            let pt = CGPoint(x: C.x + cos(ang) * rr, y: C.y + sin(ang) * rr)
            let s = max(0.8, 1.3 * u)
            strobe.addRoundedRect(in: CGRect(x: pt.x - s, y: pt.y - s, width: s * 2, height: s * 2), cornerSize: CGSize(width: s * 0.4, height: s * 0.4))
        }
        ctx.fill(strobe, with: .color(Color(white: 0.08)))
        ctx.stroke(FX.circle(C, platterR), with: .color(.white.opacity(0.3)), lineWidth: 0.8 * u)

        // Lacquer with a soft shadow on the platter.
        let disc = FX.circle(C, outer)
        ctx.drawLayer { l in
            l.addFilter(.shadow(color: .black.opacity(0.65), radius: 34 * u, y: 12 * u))
            l.fill(disc, with: .radialGradient(Gradient(colors: [Color(white: 0.085), Color(white: 0.05), Color(white: 0.07)]),
                                               center: C, startRadius: labelR, endRadius: outer))
        }
        // Fine grooves, the lead-in band, and track gaps.
        var grooves = Path()
        var r = labelR * 1.12
        while r < outer - 4 * u { grooves.addPath(FX.circle(C, r)); r += 1.9 * u }
        ctx.stroke(grooves, with: .color(.white.opacity(0.03)), lineWidth: 0.6)
        for gap in [0.58, 0.74, 0.9] {
            ctx.stroke(FX.circle(C, R * gap), with: .color(.black.opacity(0.5)), lineWidth: 2.4 * u)
            ctx.stroke(FX.circle(C, R * gap + 1.4 * u), with: .color(.white.opacity(0.05)), lineWidth: 0.8 * u)
        }
        // The two still highlights (light from the upper left), crisp at the centre, soft at the edges.
        ctx.drawLayer { l in
            l.clip(to: disc)
            l.blendMode = .plusLighter
            let hi = Color.white
            l.fill(disc, with: .conicGradient(Gradient(stops: [
                .init(color: .clear, location: 0.0), .init(color: hi.opacity(0.03), location: 0.06),
                .init(color: hi.opacity(0.2), location: 0.105), .init(color: hi.opacity(0.03), location: 0.15),
                .init(color: .clear, location: 0.24), .init(color: .clear, location: 0.5),
                .init(color: hi.opacity(0.03), location: 0.56), .init(color: hi.opacity(0.16), location: 0.605),
                .init(color: hi.opacity(0.03), location: 0.65), .init(color: .clear, location: 0.74), .init(color: .clear, location: 1)]),
                center: C, angle: .degrees(-145)))
        }
        ctx.stroke(disc, with: .color(.white.opacity(0.14)), lineWidth: 1.2 * u)
        // The groove the lyrics ride: the faintest warm sheen.
        ctx.stroke(FX.circle(C, R), with: .color(hl.alpha(0.05).color), lineWidth: p.fontSize * 1.15)

        // Label in the album's colours, turning: rings, a printed arc and the spindle.
        let bg = env.albumBackground
        let la = bg?.light ?? hl.mix(RGBA(1, 1, 1), 0.2), lb = bg?.surface ?? hl.mix(RGBA(0, 0, 0), 0.35)
        ctx.fill(FX.circle(C, labelR), with: .radialGradient(Gradient(colors: [la.color, lb.color]), center: C, startRadius: 0, endRadius: labelR))
        ctx.stroke(FX.circle(C, labelR * 0.93), with: .color(.white.opacity(0.35)), lineWidth: 0.8 * u)
        ctx.stroke(FX.circle(C, labelR * 0.62), with: .color(.white.opacity(0.22)), lineWidth: 0.7 * u)
        var mark = Path()
        mark.addArc(center: C, radius: labelR * 0.78, startAngle: .radians(spin), endAngle: .radians(spin + 1.1), clockwise: false)
        ctx.stroke(mark, with: .color(.white.opacity(0.55)), style: StrokeStyle(lineWidth: 2.2 * u, lineCap: .round))
        var mark2 = Path()
        mark2.addArc(center: C, radius: labelR * 0.78, startAngle: .radians(spin + .pi), endAngle: .radians(spin + .pi + 0.35), clockwise: false)
        ctx.stroke(mark2, with: .color(.white.opacity(0.4)), style: StrokeStyle(lineWidth: 2.2 * u, lineCap: .round))
        ctx.fill(FX.circle(C, labelR * 0.12), with: .radialGradient(Gradient(colors: [Color(white: 0.9), Color(white: 0.45)]),
                                                                    center: CGPoint(x: C.x - 2 * u, y: C.y - 2 * u), startRadius: 0, endRadius: labelR * 0.12))
        ctx.fill(FX.circle(C, labelR * 0.05), with: .color(.black))
        // Printing on the label, turning with the record.
        let print = "LYRICSCREEN  ·  SIDE A  ·  33⅓ RPM  ·  STEREO  ·  "
        let chars = Array(print)
        let printR = labelR * 0.84
        let printFont = Font.system(size: max(5, labelR * 0.085), weight: .semibold)
        let ink = (la.luminance > 0.55 ? RGBA(0.08, 0.07, 0.07) : RGBA(1, 1, 1)).alpha(0.7)
        for (i, ch) in chars.enumerated() {
            let ang = spin + Double(i) / Double(chars.count) * 2 * .pi
            var c = ctx
            c.translateBy(x: C.x + cos(ang) * printR, y: C.y + sin(ang) * printR)
            c.rotate(by: .radians(ang + .pi / 2))
            c.draw(Text(String(ch)).font(printFont).foregroundColor(ink.color), at: .zero, anchor: .center)
        }
        var titleCtx = ctx
        titleCtx.translateBy(x: C.x, y: C.y)
        titleCtx.rotate(by: .radians(spin))
        titleCtx.draw(Text("LYRICSCREEN").font(.system(size: max(6, labelR * 0.17), weight: .heavy)).tracking(labelR * 0.012)
                        .foregroundColor(ink.alpha(0.85).color), at: CGPoint(x: 0, y: -labelR * 0.36), anchor: .center)

        // Lyrics in the groove. Arc position 0 is the stylus; words arrive from the right.
        let needle = CGPoint(x: C.x, y: C.y - R)
        let li = p.line(at: t, lead: 4)
        let energy = EffectTiming.energy(p, at: t, decay: 0.35)
        let played = Path(CGRect(x: -10, y: 0, width: needle.x + 10, height: H))
        let upcoming = Path(CGRect(x: needle.x, y: 0, width: W - needle.x + 10, height: H))
        for j in max(0, li - 2)...max(li, 0) where p.lines.indices.contains(j) {
            let line = p.lines[j]
            let v = speed(line, p)
            for (wi, w) in line.words.enumerated() {
                let a = (w.start - t) * v + w.width / 2           // centre's arc distance right of the stylus
                guard abs(a) < R * 1.6 else { continue }
                let fade = 1 - smoothstep(R * 0.9, R * 1.5, abs(a))
                guard fade > 0.003 else { continue }
                let theta = -Double.pi / 2 + a / R
                let m = CGAffineTransform(translationX: C.x, y: C.y).rotated(by: theta + .pi / 2).translatedBy(x: -w.width / 2, y: -R)
                let glyphs = (p.shape(line, wi)?.glyphs ?? Path()).applying(m)
                let age = t - w.start
                var c0 = ctx
                c0.clip(to: upcoming)
                c0.fill(glyphs, with: .color(env.colors.secondary.alpha(fade).color))
                var c1 = ctx
                c1.clip(to: played)
                let glow = age > -0.2 && age < 1.6 ? hl.alpha(0.9 * Attack.light(age + 0.02) * exp(-max(age, 0) / 0.5) * fade) : nil
                FX.fill(&c1, glyphs, env.colors.text.alpha(fade), glow: glow, radius: p.fontSize * 0.28)
            }
        }

        // Tonearm. Pivot with a gimbal ring and an anti-skate knob, a ridged counterweight behind
        // it, an S-shaped tube shaded as a cylinder, an arm rest, and a headshell with finger lift.
        let pivot = CGPoint(x: C.x + R * 1.08, y: max(top + 40 * u, needle.y - R * 0.5))
        let head = CGPoint(x: needle.x + 20 * u, y: needle.y - 30 * u)
        let c1 = CGPoint(x: pivot.x - R * 0.12, y: pivot.y + R * 0.34)
        let c2 = CGPoint(x: head.x + R * 0.36, y: head.y - R * 0.02)
        func tube(_ dx: Double, _ dy: Double) -> Path {
            var a = Path()
            a.move(to: CGPoint(x: pivot.x + dx, y: pivot.y + dy))
            a.addCurve(to: CGPoint(x: head.x + dx, y: head.y + dy), control1: CGPoint(x: c1.x + dx, y: c1.y + dy), control2: CGPoint(x: c2.x + dx, y: c2.y + dy))
            return a
        }
        let rnd = StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round)
        func style(_ w: Double) -> StrokeStyle { var st = rnd; st.lineWidth = w; return st }
        // Shadows on the platter / desk.
        ctx.drawLayer { l in
            l.addFilter(.blur(radius: 6 * u))
            l.stroke(tube(10 * u, 16 * u), with: .color(.black.opacity(0.5)), style: style(max(R * 0.018, 5 * u)))
            l.fill(FX.circle(CGPoint(x: pivot.x + 10 * u, y: pivot.y + 14 * u), 34 * u), with: .color(.black.opacity(0.35)))
        }
        // Base and gimbal.
        ctx.fill(FX.circle(pivot, 34 * u), with: .radialGradient(Gradient(colors: [Color(white: 0.34), Color(white: 0.14)]),
                                                                center: CGPoint(x: pivot.x - 10 * u, y: pivot.y - 12 * u), startRadius: 0, endRadius: 40 * u))
        ctx.stroke(FX.circle(pivot, 34 * u), with: .color(.white.opacity(0.16)), lineWidth: 1 * u)
        ctx.stroke(FX.circle(pivot, 20 * u), with: .linearGradient(Gradient(colors: [Color(white: 0.92), Color(white: 0.45)]),
                                                                   startPoint: CGPoint(x: pivot.x, y: pivot.y - 20 * u), endPoint: CGPoint(x: pivot.x, y: pivot.y + 20 * u)),
                   lineWidth: 4 * u)
        let knob = CGPoint(x: pivot.x + 26 * u, y: pivot.y + 26 * u)
        ctx.fill(FX.circle(knob, 6 * u), with: .radialGradient(Gradient(colors: [Color(white: 0.85), Color(white: 0.35)]),
                                                              center: CGPoint(x: knob.x - 2 * u, y: knob.y - 2 * u), startRadius: 0, endRadius: 7 * u))
        // Counterweight: a cylinder behind the pivot, with machined ridges.
        let dx0 = c1.x - pivot.x, dy0 = c1.y - pivot.y, dl = max((dx0 * dx0 + dy0 * dy0).squareRoot(), 1)
        let ux = dx0 / dl, uy = dy0 / dl
        let wBack = CGPoint(x: pivot.x - ux * 34 * u, y: pivot.y - uy * 34 * u)
        let wFront = CGPoint(x: pivot.x - ux * 12 * u, y: pivot.y - uy * 12 * u)
        var weight = Path(); weight.move(to: wFront); weight.addLine(to: wBack)
        ctx.stroke(weight, with: .color(Color(white: 0.22)), style: style(22 * u))
        ctx.stroke(weight, with: .color(Color(white: 0.58)), style: style(18 * u))
        ctx.stroke(weight.offsetBy(dx: -uy * 4 * u, dy: ux * 4 * u), with: .color(.white.opacity(0.4)), style: style(4 * u))
        for k in 0..<4 {
            let f = 0.2 + 0.2 * Double(k)
            let m = CGPoint(x: wFront.x + (wBack.x - wFront.x) * f, y: wFront.y + (wBack.y - wFront.y) * f)
            var ridge = Path()
            ridge.move(to: CGPoint(x: m.x - uy * 9 * u, y: m.y + ux * 9 * u)); ridge.addLine(to: CGPoint(x: m.x + uy * 9 * u, y: m.y - ux * 9 * u))
            ctx.stroke(ridge, with: .color(.black.opacity(0.3)), lineWidth: 0.8 * u)
        }
        // The tube, shaded as a cylinder: dark edges, a lit body, a fine specular line.
        let tw = max(R * 0.013, 3.5 * u)
        ctx.stroke(tube(0, 0), with: .color(Color(white: 0.3)), style: style(tw * 1.35))
        ctx.stroke(tube(0, 0), with: .color(Color(white: 0.7)), style: style(tw))
        ctx.stroke(tube(0, -tw * 0.12), with: .color(Color(white: 0.88)), style: style(tw * 0.55))
        ctx.stroke(tube(0, -tw * 0.28), with: .color(.white.opacity(0.9)), style: style(tw * 0.17))
        ctx.fill(FX.circle(pivot, 9 * u), with: .radialGradient(Gradient(colors: [Color(white: 0.97), Color(white: 0.5)]),
                                                               center: CGPoint(x: pivot.x - 3 * u, y: pivot.y - 3 * u), startRadius: 0, endRadius: 10 * u))
        // Headshell (with finger lift) and cartridge, along the tube's end.
        let ang = atan2(needle.y - 6 * u - head.y, needle.x - head.x)
        let at = CGAffineTransform(translationX: head.x, y: head.y).rotated(by: ang)
        let shell = Path(roundedRect: CGRect(x: -8 * u, y: -8 * u, width: 38 * u, height: 16 * u), cornerRadius: 3.5 * u, style: .continuous).applying(at)
        ctx.drawLayer { l in
            l.addFilter(.shadow(color: .black.opacity(0.5), radius: 4 * u, x: 3 * u, y: 5 * u))
            l.fill(shell, with: .linearGradient(Gradient(colors: [Color(white: 0.9), Color(white: 0.6)]),
                                                startPoint: CGPoint(x: head.x, y: head.y - 8 * u), endPoint: CGPoint(x: head.x, y: head.y + 8 * u)))
        }
        ctx.stroke(shell, with: .color(.white.opacity(0.55)), lineWidth: 0.7 * u)
        var lift = Path(); lift.move(to: CGPoint(x: 2 * u, y: -8 * u)); lift.addQuadCurve(to: CGPoint(x: 14 * u, y: -20 * u), control: CGPoint(x: 4 * u, y: -18 * u))
        ctx.stroke(lift.applying(at), with: .color(Color(white: 0.8)), style: style(2.2 * u))
        let cart = Path(roundedRect: CGRect(x: 7 * u, y: -6 * u, width: 21 * u, height: 12 * u), cornerRadius: 2 * u).applying(at)
        ctx.fill(cart, with: .color(Color(white: 0.1)))
        ctx.fill(Path(CGRect(x: 9 * u, y: -6 * u, width: 3 * u, height: 12 * u)).applying(at), with: .color(hl.color))
        // Where the stylus meets the groove: a small warm point of light, brighter on each word.
        let glowR = (8 + 22 * min(energy, 1.2)) * u
        ctx.drawLayer { l in
            l.blendMode = .plusLighter
            l.fill(FX.circle(needle, glowR), with: .radialGradient(Gradient(colors: [hl.alpha(0.75).color, hl.alpha(0.12).color, .clear]),
                                                                  center: needle, startRadius: 0, endRadius: glowR))
        }
        ctx.fill(FX.circle(needle, 1.6 * u), with: .color(.white))
    }
}
