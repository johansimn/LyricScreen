import SwiftUI

struct DistrictWalkFrame {
    struct Pin {
        let ordinal: Int
        let fraction: Double
        let line: DistrictMapStyle.Prepared.Line
    }
    let progress: Double
    var recentStart: Double = 0
    var previous: [Double] = []
    var pin: Pin?
    var time: Double = 0
    var finish: Double?
    var ahead: Double?
    var nextWaypoint: Double?
}

enum DistrictRouteLyrics {
    private static let route = MapStyle.route
    private static let pinLift: CGFloat = 44
    private static let pointer: CGFloat = 10

    static func draw(_ walk: DistrictWalkFrame, city: DistrictGeography, camera: DistrictCamera,
                     size: CGSize, topInset: Double, s: Double, motion: Bool,
                     ctx: inout GraphicsContext) -> CGRect? {
        guard !city.route.isEmpty else { return nil }
        func point(_ distance: Double) -> CGPoint { city.position(at: distance).applying(camera.transform) }
        let player = point(walk.progress)
        let ahead = point(walk.progress + 0.018)
        let behind = point(walk.progress - 0.018)
        let bearing = atan2(ahead.y - behind.y, ahead.x - behind.x)
        let breath = motion && walk.pin == nil ? 0.5 + 0.5 * sin(walk.time * 2.1) : 0
        if let finish = walk.finish {
            MapStyle.drawFlag(at: point(finish), s: s, lit: walk.progress >= finish - 0.001, ctx: &ctx)
        }
        for previous in walk.previous {
            MapStyle.drawMarker(at: point(previous), s: s, alpha: 0.9, ctx: &ctx)
        }
        if let next = walk.nextWaypoint {
            let q = point(next)
            if hypot(q.x - player.x, q.y - player.y) > 19 * s {
                let r = 7 * s
                let ring = Path(ellipseIn: CGRect(x: q.x - r, y: q.y - r, width: 2 * r, height: 2 * r))
                ctx.fill(ring, with: .color(PhoneKit.color(0x15202D)))
                ctx.stroke(ring, with: .color(PhoneKit.color(0xBDEBFF)), lineWidth: 2 * s)
                ctx.fill(Path(ellipseIn: CGRect(x: q.x - 2 * s, y: q.y - 2 * s, width: 4 * s, height: 4 * s)),
                         with: .color(route.color))
            }
        }
        MapStyle.drawDot(at: player, heading: bearing, breathe: breath, s: s, ctx: &ctx)

        guard let active = walk.pin else { return nil }
        let pin = point(active.fraction)
        let line = active.line
        let arrive = smoothstep(line.start - 0.20, line.start + 0.15, walk.time)
        let exit = smoothstep(line.end - 0.40, line.end - 0.10, walk.time)
        let settle = smoothstep(line.end - 0.3, line.end, walk.time)
        if settle > 0 { MapStyle.drawMarker(at: pin, s: s, alpha: settle * 0.9, ctx: &ctx) }
        let age = walk.time - (line.start - 0.42)
        let drop = motion ? Ease.spring(age, response: 0.42, damping: 0.55) : smoothstep(0, 0.3, age)
        let ripple = (walk.time - (line.start - 0.12)) / 0.7
        if motion, ripple > 0, ripple < 1 {
            let r = (8 + 34 * Ease.outCubic(ripple)) * s
            ctx.stroke(Path(ellipseIn: CGRect(x: pin.x - r, y: pin.y - r * 0.5, width: 2 * r, height: r)),
                       with: .color(MapStyle.pinInk.alpha(0.7 * (1 - ripple)).color), lineWidth: 2 * s)
        }
        MapStyle.drawPin(at: pin, lift: (1 - drop) * 70 * s, scale: 1 - 0.4 * settle,
                         alpha: smoothstep(0, 0.12, age) * (1 - settle), s: s, ctx: &ctx)
        let alpha = arrive * (1 - exit)
        guard alpha > 0.01 else { return nil }
        let box = line.layout
        let margin = max(13, 14 * s)
        let bounds = CGRect(x: margin, y: topInset + 18,
                            width: size.width - 2 * margin, height: max(1, size.height - topInset - 72 * s - 18))
        let size = CGSize(width: max(box.width + 32 * s, 170 * s), height: box.height + 46 * s)
        let pop = calloutPlacement(size: size, pin: pin, within: bounds,
                                   prefersAbove: line.above, scale: s)
        let rect = pop.rect
        var bubble = Path(roundedRect: rect, cornerRadius: 18 * s, style: .continuous)
        if abs(pop.tip.y - pop.edge.y) > 1 {
            var wedge = Path()
            wedge.addLines([pop.edge + CGPoint(x: -9 * s, y: 0), pop.tip, pop.edge + CGPoint(x: 9 * s, y: 0)])
            wedge.closeSubpath()
            bubble.addPath(wedge)
        }
        var ink = ctx
        ink.opacity *= alpha
        if motion {
            let growth = min(1, 0.86 + 0.14 * Ease.outBack(arrive, 1.4)) - 0.06 * exit
            ink.translateBy(x: pop.edge.x, y: pop.edge.y)
            ink.scaleBy(x: growth, y: growth)
            ink.translateBy(x: -pop.edge.x, y: -pop.edge.y)
        }
        var shadow = ink
        shadow.addFilter(.shadow(color: .black.opacity(0.52), radius: 9 * s, y: 3 * s))
        shadow.fill(bubble, with: .color(PhoneKit.color(0x222B38, 0.97)))
        let distance = (city.routeDistance.last ?? 0) * active.fraction
        let header = "STOP \(active.ordinal)  ·  " + (distance < 1000 ? "\(Int(distance)) m" : String(format: "%.1f km", distance / 1000))
        ink.draw(Text(header).font(.system(size: 12 * s, weight: .bold)).tracking(1.2 * s).foregroundStyle(route.color),
                 at: CGPoint(x: rect.minX + 16 * s, y: rect.minY + 16 * s), anchor: .leading)
        var text = ink
        text.clip(to: Path(rect))
        PhoneKit.paint(box, in: &text, at: CGPoint(x: rect.minX + 16 * s, y: rect.minY + 30 * s), t: walk.time,
                       ink: PhoneKit.Ink(dim: PhoneKit.color(0xECF3FD, 0.42), lit: PhoneKit.color(0xECF3FD),
                                         hot: AnyShapeStyle(PhoneKit.color(0x81C8FF))), afterglow: 0.5)
        return rect
    }

    struct CalloutPlacement {
        let rect: CGRect
        let tip: CGPoint
        let edge: CGPoint
    }

    static func calloutPlacement(size: CGSize, pin: CGPoint, within bounds: CGRect, prefersAbove: Bool, scale: CGFloat) -> CalloutPlacement {
        let q = CGPoint(x: pin.x.clamped(bounds.minX, bounds.maxX), y: pin.y.clamped(bounds.minY, bounds.maxY))
        let height = min(size.height, bounds.height), width = min(size.width, bounds.width)
        let aboveRoom = q.y - bounds.minY - (pinLift + pointer + 2) * scale
        let belowRoom = bounds.maxY - q.y - (14 + pointer) * scale
        let above = prefersAbove ? aboveRoom >= height || aboveRoom >= belowRoom : belowRoom < height && aboveRoom > belowRoom
        let tipY = (q.y + (above ? -pinLift - 2 : 14) * scale).clamped(bounds.minY, bounds.maxY)
        let y = above ? tipY - height - pointer * scale : tipY + pointer * scale
        let rect = CGRect(x: (q.x - width / 2).clamped(bounds.minX, bounds.maxX - width),
                          y: y.clamped(bounds.minY, bounds.maxY - height), width: width, height: height)
        let edgePad = min(23 * scale, width / 2)
        let anchorX = q.x.clamped(rect.minX + edgePad, rect.maxX - edgePad)
        let edge = CGPoint(x: anchorX, y: above ? rect.maxY : rect.minY)
        let direction: CGFloat = above ? 1 : -1
        let pointerDepth = ((tipY - edge.y) * direction).clamped(0, pointer * 2 * scale)
        let pointerX = pin.x.clamped(max(bounds.minX, anchorX - 30 * scale), min(bounds.maxX, anchorX + 30 * scale))
        return CalloutPlacement(rect: rect, tip: CGPoint(x: pointerX, y: edge.y + direction * pointerDepth), edge: edge)
    }

}
