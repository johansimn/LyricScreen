import SwiftUI
import AppKit

/// The original oblique board. Each dart carries a single word and reaches its
/// target at that word's onset. The last word of each line hits the bull.
struct DartsStyle: LyricStyle {
    struct Label: Sendable {
        let text: String
        let font: Font
        let scale: Double

        init(_ text: String, font: NSFont, width: Double, height: Double) {
            self.text = text
            self.font = Font(font)
            let metrics = measure(text, font)
            scale = min(1, width / max(1, metrics.width), height / max(1, metrics.ascent + metrics.descent))
        }

        func draw(_ g: inout GraphicsContext, at p: CGPoint) {
            var label = g
            label.translateBy(x: p.x, y: p.y)
            label.scaleBy(x: scale, y: scale)
            label.draw(Text(verbatim: text).font(font).foregroundColor(.white), at: .zero)
        }
    }

    struct Shot: Sendable {
        let start: Double
        let next: Double
        let fade: Double
        let target: CGPoint
        let angle: Double
        let word: Label
        let caption: Label
    }

    struct Prepared: Sendable {
        let center: CGPoint
        let radius: Double
        let shots: [Shot]
        let starts: [Double]
        let schedule: PhoneKit.Schedule
    }

    private static let flightTime = 0.27

    func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
        let w = env.canvas.width, h = max(0, env.canvas.height - env.topInset)
        let center = CGPoint(x: w * 0.255, y: env.topInset + h * 0.46)
        let radius = min(h * 0.405, w * 0.30)
        let barrelFont = env.font.nsFont(size: max(1, 57 * env.sizeScale))
        let captionFont = env.font.nsFont(size: max(1, min(w * 0.036, h * 0.067) * env.sizeScale))
        let lead = env.reduceMotion ? 0 : Self.flightTime
        let fps: Float = env.reduceMotion ? 30 : (env.lowPower ? 60 : 120)
        var windows: [(Double, Double, Float)] = []
        var shots: [Shot] = []
        for (i, line) in tl.lines.enumerated() {
            let nextLine = i + 1 < tl.lines.count ? tl.lines[i + 1].words.first?.start : nil
            let last = line.words.last?.end ?? line.end
            let fade = min(nextLine ?? .infinity, max(line.end, last))
            for (j, word) in line.words.enumerated() {
                let distance = j == line.words.count - 1 ? 0.0 : [0.45, 0.67, 0.29, 0.51][j % 4]
                let angle = Double(j * 7 + i * 3) * .pi / 10 - .pi / 2
                let target = CGPoint(x: center.x + radius * 0.64 * distance * cos(angle),
                                     y: center.y + radius * distance * sin(angle))
                let next = j + 1 < line.words.count ? line.words[j + 1].start : fade
                let caption = line.words[max(0, j - 8)...j].map(\.text).joined(separator: " ")
                shots.append(Shot(start: word.start, next: next, fade: fade, target: target, angle: angle,
                                  word: Label(word.text, font: barrelFont, width: 262, height: 70),
                                  caption: Label(caption, font: captionFont, width: w * 0.90, height: h * 0.125)))
                windows.append((word.start - lead, word.start + (env.reduceMotion ? 0.22 : 0.64), fps))
            }
            windows.append((fade, fade + 0.36, fps))
        }
        return Prepared(center: center, radius: radius, shots: shots, starts: shots.map(\.start),
                        schedule: PhoneKit.Schedule(windows))
    }

    func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
        p.schedule.demand(at: t)
    }

    // Only the darts and caption move. Reuse the board across songs and frames.
    // Keep the largest requested backing resolution so preview tiles and the live
    // stage can alternate without regenerating the board.
    @MainActor private static var boardImage: CGImage?
    @MainActor private static func boardPlate(_ radius: Double, scale: Double) -> CGImage? {
        let resolution = min(8, max(1, ceil(radius / 200 * max(2, scale))))
        if let image = boardImage, image.height >= Int(408 * resolution) { return image }
        let content = Canvas { ctx, _ in
            ctx.translateBy(x: 226, y: 204)
            face(&ctx)
        }.frame(width: 432, height: 408)
        let renderer = ImageRenderer(content: content)
        renderer.scale = resolution
        boardImage = renderer.cgImage
        return boardImage
    }

    @MainActor
    func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
        let plate = Self.boardPlate(p.radius, scale: env.renderScale)
        return Canvas { g, size in
            let w = size.width, h = size.height - env.topInset
            let center = p.center, r = p.radius
            guard r > 0 else { return }
            let bg = Path(CGRect(origin: .zero, size: size))
            g.fill(bg, with: .radialGradient(Gradient(colors: [PhoneKit.color(0x335559),
                PhoneKit.color(0x11272C), PhoneKit.color(0x060F16)]), center: center, startRadius: 0, endRadius: w * 0.72))
            var board = g
            board.translateBy(x: center.x, y: center.y)
            board.scaleBy(x: r * 0.64 / 200, y: r / 200)
            if let plate {
                board.draw(Image(decorative: plate, scale: 1), in: CGRect(x: -226, y: -204, width: 432, height: 408))
            } else {
                Self.face(&board)
            }

            // A new throw can be in flight while the previous line's last word
            // is still being sung. Advance the caption only at the impact.
            let current = PhoneKit.lastIndex(p.starts, atOrBefore: t)
            let lead = env.reduceMotion ? 0 : Self.flightTime
            let last = PhoneKit.lastIndex(p.starts, atOrBefore: t + lead)
            guard last >= 0 else { return }
            for j in max(0, current - 3)...last {
                let shot = p.shots[j], age = t - shot.start
                let fade = 1 - smoothstep(shot.fade, shot.fade + 0.36, t)
                guard fade > 0 else { continue }
                let x = shot.target.x, y = shot.target.y
                let flight = env.reduceMotion ? 0 : clamp01(-age / Self.flightTime)
                let swing = env.reduceMotion || age < 0 || age >= 0.63 ? 0 : sin(age * 52) * exp(-age * 12) * 0.075
                let old = smoothstep(0, 0.21, t - shot.next)
                var dart = g
                dart.opacity = (1 - 0.80 * old) * fade
                dart.translateBy(x: x + flight * w * 0.87, y: y - sin(flight * 2.4) * r * 0.31)
                dart.rotate(by: .radians(swing - 0.07 - 0.12 * flight + 0.26 * old * sin(shot.angle)))
                let length = min(w * 0.57, w * 0.96 - x)
                let shrink = 1 - 0.51 * old
                dart.scaleBy(x: length / 560 * shrink, y: min(length / 560, h / 310) * shrink)
                Self.dart(&dart, word: shot.word, env: env)
                if !env.reduceMotion && age >= 0 && age < 0.32 {
                    let f = age / 0.32
                    g.stroke(FX.circle(shot.target, r * 0.24 * f), with: .color(.white.opacity((1 - f) * 0.75)),
                             lineWidth: 2 * (1 - f))
                }
            }
            if current >= 0 {
                let shot = p.shots[current]
                var caption = g
                caption.opacity = 1 - smoothstep(shot.fade, shot.fade + 0.36, t)
                shot.caption.draw(&caption, at: CGPoint(x: w * 0.5, y: env.topInset + h * 0.925))
            }
        }.frame(width: env.canvas.width, height: env.canvas.height).clipped()
    }

    private static func face(_ g:inout GraphicsContext) {
        let red = PhoneKit.color(0xD23B31), green = PhoneKit.color(0x14866C)
        let ivory = PhoneKit.color(0xEDDCB7), dark = PhoneKit.color(0x131918)
        for x in stride(from:-22,through:0,by:2) {
            g.fill(FX.circle(CGPoint(x:Double(x),y:0),201),with:.color(PhoneKit.color(x%6 == 0 ? 0x293335 : 0x111516)))
        }
        g.fill(FX.circle(.zero,198),with:.color(dark))
        let scores = [20,1,18,4,13,6,10,15,2,17,3,19,7,16,8,11,14,9,12,5]
        for (i,score) in scores.enumerated() {
            let theta = Double(i)*Double.pi/10 - Double.pi/2
            let even = i%2 == 0
            for (r,ring) in [(164.0,true),(155.0,false),(101.0,true),(92.0,false)] {
                var sector = Path()
                sector.move(to:.zero)
                sector.addArc(center:.zero,radius:r,startAngle:.radians(theta - .pi/20),endAngle:.radians(theta + .pi/20),clockwise:false)
                sector.closeSubpath()
                g.fill(sector,with:.color(ring ? (even ? red:green) : (even ? dark:ivory)))
                g.stroke(sector,with:.color(.white.opacity(0.42)),lineWidth:0.75)
            }
            g.draw(Text(String(score)).font(.system(size:19,weight:.medium,design:.rounded)).foregroundColor(ivory),at:CGPoint(x:180*cos(theta),y:180*sin(theta)))
        }
        for (r,ink) in [(16.0,green),(7.0,red)] {
            g.fill(FX.circle(.zero,r),with:.color(ink))
            g.stroke(FX.circle(.zero,r),with:.color(ivory),lineWidth:1.3)
        }
        g.fill(FX.circle(.zero,199),with:.linearGradient(Gradient(colors:[.white.opacity(0.15),.clear,.black.opacity(0.47)]),startPoint:CGPoint(x:-80,y:-200),endPoint:CGPoint(x:50,y:200)))
        g.stroke(FX.circle(.zero,199),with:.color(.white.opacity(0.38)),lineWidth:2)
    }
    private static func dart(_ g:inout GraphicsContext,word: Label, env: StyleEnvironment) {
        let tint = env.colors.highlight
        let steel = Gradient(colors:[.gray,.white,.gray,.black])
        var tip = Path()
        tip.move(to:.zero); tip.addLine(to:CGPoint(x:90,y:-9)); tip.addLine(to:CGPoint(x:90,y:9)); tip.closeSubpath()
        g.fill(tip,with:.linearGradient(steel,startPoint:CGPoint(x:0,y:-9),endPoint:CGPoint(x:0,y:9)))
        for (x,width,h) in [(65.0,110.0,34.0),(153.0,383.0,16.0)] {
            let part = Path(roundedRect:CGRect(x:x,y:-h/2,width:width,height:h),cornerRadius:h/2)
            g.fill(part,with:.linearGradient(steel,startPoint:CGPoint(x:0,y:-h/2),endPoint:CGPoint(x:0,y:h/2)))
        }
        for i in 0..<14 {
            g.fill(Path(CGRect(x:80+Double(i)*5,y:-17,width:2,height:34)),with:.color(.black.opacity(0.65)))
        }
        for sign in [-1.0,1.0] {
            var fin = Path()
            fin.move(to:CGPoint(x:356,y:0)); fin.addLine(to:CGPoint(x:460,y:sign*67))
            fin.addLine(to:CGPoint(x:549,y:sign*55)); fin.addLine(to:CGPoint(x:524,y:0)); fin.closeSubpath()
            g.fill(fin,with:.linearGradient(Gradient(colors:[tint.color,tint.mix(RGBA(0.06,0.08,0.12),0.65).color]),startPoint:CGPoint(x:485,y:-62),endPoint:CGPoint(x:485,y:62)))
            g.stroke(fin,with:.color(.white.opacity(0.45)),lineWidth:1.5)
        }
        let barrel = Path(roundedRect:CGRect(x:160,y:-38,width:289,height:76),cornerRadius:20)
        g.fill(barrel,with:.linearGradient(Gradient(colors:[PhoneKit.color(0x50606A),PhoneKit.color(0x192A31),.black]),startPoint:CGPoint(x:0,y:-38),endPoint:CGPoint(x:0,y:38)))
        g.stroke(barrel,with:.color(tint.color),lineWidth:2)
        word.draw(&g, at: CGPoint(x: 304, y: -1))
    }
}
