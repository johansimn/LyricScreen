import AppKit
import SwiftUI

struct DistrictGeography: Sendable {
    struct Building: Sendable {
        let footprint: [CGPoint]
        let height: Double
        let base: Double
        let kind: Int
        let roofTriangles: [Int]
    }
    struct Terrain: Decodable, Sendable {
        let step: Double
        let extent: Double
        let side: Int
        let heights: [Double]
        let measured: Int

        func elevation(_ p: CGPoint) -> Double {
            let x = (p.x + extent) / step
            let y = (p.y + extent) / step
            guard x >= 0, y >= 0, x < Double(side - 1), y < Double(side - 1) else { return 0 }
            let a = Int(x), b = Int(y)
            let j = b * side + a
            let k = x - Double(a), l = y - Double(b)
            return lerp(lerp(heights[j], heights[j + 1], k), lerp(heights[j + side], heights[j + side + 1], k), l)
        }
    }
    struct Location: Sendable {
        let point: CGPoint
        let title: String
        var elevation: Double = 0
    }

    // Local metres relative to Umeda Sky Building, from the embedded OpenStreetMap survey.
    static let umedaLandmarks: [Location] = [
        Location(point: .zero, title: "Umeda Sky Building", elevation: DistrictRelief.umedaRoof),
        Location(point: CGPoint(x: 51, y: -84), title: "Hanano Garden"),
        Location(point: CGPoint(x: 36, y: 86), title: "Chuu Shizen no Mori"),
        Location(point: CGPoint(x: 84, y: 81), title: "Takimi Koji Alley"),
        Location(point: CGPoint(x: 289, y: -6), title: "Umekita Park"),
    ]

    private struct Encoded: Decodable {
        struct Feature: Decodable {
            let p: [[Double]], k: Int
        }
        struct Volume: Decodable {
            let p: [[Double]], z: Double, b: Double, k: Int
        }
        let buildings: [Volume], roads: [Feature], areas: [Feature]
        let route: [[Double]]
        let terrain: Terrain
    }

    let buildings: [Building]
    let footprints: [Path]
    let roads: [Path]
    let areas: [Path]
    let relief: [Path]
    let terrain: Terrain
    let route: [CGPoint]
    let routeDistance: [Double]
    let basemap: CGImage?

    static let areasByCity: [JapanDistrict: Self] = Dictionary(uniqueKeysWithValues: JapanDistrict.allCases.compactMap { place in
        Self.load(place).map { area in (place, area) }
    })

    private static func load(_ place: JapanDistrict) -> Self? {
        guard let path = Bundle.main.url(forResource: "District-\(place.rawValue)", withExtension: "json"),
              let bytes = try? Data(contentsOf: path),
              let file = try? JSONDecoder().decode(Encoded.self, from: bytes) else { return nil }
        return Self(file)
    }

    private init(_ source: Encoded) {
        func points(_ numbers: [[Double]]) -> [CGPoint] {
            numbers.compactMap { $0.count == 2 ? CGPoint(x: $0[0], y: $0[1]) : nil }
        }
        let buildingFootprints = source.buildings.compactMap { raw -> Building? in
            var ring: [CGPoint] = []
            for p in points(raw.p) where ring.last != p { ring.append(p) }
            guard ring.count >= 3, (0..<3).contains(raw.k) else { return nil }
            return Building(footprint: ring, height: raw.z, base: raw.b,
                            kind: raw.k, roofTriangles: Self.triangulate(ring))
        }
        buildings = buildingFootprints
        var flat = Array(repeating: Path(), count: 3)
        for building in buildingFootprints {
            flat[building.kind].addLines(building.footprint)
            flat[building.kind].closeSubpath()
        }
        footprints = flat
        var street = Array(repeating: Path(), count: 8)
        for feature in source.roads where street.indices.contains(feature.k) {
            street[feature.k].addLines(points(feature.p))
        }
        roads = street
        var surfaces = Array(repeating: Path(), count: 2)
        for feature in source.areas where surfaces.indices.contains(feature.k) {
            surfaces[feature.k].addLines(points(feature.p))
            surfaces[feature.k].closeSubpath()
        }
        areas = surfaces
        terrain = source.terrain
        var shades = Array(repeating: Path(), count: 8)
        if terrain.heights.count == terrain.side * terrain.side && terrain.measured > 0 {
            for (i, z) in terrain.heights.enumerated() {
                let tone = Int((z + 9) / 5).clamped(0, shades.count - 1)
                shades[tone].addRect(CGRect(x: Double(i % terrain.side) * terrain.step - terrain.extent,
                                            y: Double(i / terrain.side) * terrain.step - terrain.extent,
                                            width: terrain.step, height: terrain.step))
            }
        }
        relief = shades
        let walk = Self.roundTurns(Array(points(source.route).reversed()))
        route = walk
        var length = [0.0]
        for (a, b) in zip(route, route.dropFirst()) { length.append(length.last! + hypot(a.x - b.x, a.y - b.y)) }
        routeDistance = length
        basemap = Self.renderBasemap(roads: street, areas: surfaces, relief: shades, buildings: flat)
    }

    private func routeIndex(at distance: Double) -> Int {
        max(0, min(route.count - 2, PhoneKit.lastIndex(routeDistance, atOrBefore: distance)))
    }

    func position(at progress: Double) -> CGPoint {
        guard route.count >= 2, let total = routeDistance.last, total > 0 else { return .zero }
        let offset = progress - floor(progress)
        return position(atDistance: offset * total)
    }

    private func position(atDistance distance: Double) -> CGPoint {
        let i = routeIndex(at: distance)
        let span = max(0.001, routeDistance[i + 1] - routeDistance[i])
        return route[i] + (route[i + 1] - route[i]) * ((distance - routeDistance[i]) / span)
    }

    /// Build exactly the visible leg between two points on the surveyed street loop.
    func trail(from lower: Double, to upper: Double) -> Path {
        guard route.count >= 2, let total = routeDistance.last, total > 0, upper > lower else { return Path() }
        let end = min(upper, lower + 1)
        let startLap = floor(lower)
        let lastLap = floor(end)
        var result = Path()
        result.move(to: position(at: lower))
        for lap in Int(startLap)...Int(lastLap) {
            let begin = max(0, lower - Double(lap)) * total
            let finish = min(1, end - Double(lap)) * total
            guard finish > begin else { continue }
            let first = routeIndex(at: begin) + 1
            let last = routeIndex(at: finish)
            if first <= last {
                for i in first...last { result.addLine(to: route[i]) }
            }
            result.addLine(to: position(atDistance: finish))
        }
        return result
    }

    /// Round turns within a few metres of the mapped path. Sample the curve into the same
    /// distance table that draws the route, so the marker and its trail stay aligned.
    private static func roundTurns(_ points: [CGPoint]) -> [CGPoint] {
        guard points.count >= 3 else { return points }
        var result = [points[0]]
        for i in 1..<(points.count - 1) {
            let corner = points[i]
            let incoming = points[i - 1] - corner
            let outgoing = points[i + 1] - corner
            let a = hypot(incoming.x, incoming.y)
            let b = hypot(outgoing.x, outgoing.y)
            let radius = min(7, a * 0.4, b * 0.4)
            if radius < 0.15 {
                result.append(corner)
                continue
            }
            let start = corner + incoming * (radius / a)
            let end = corner + outgoing * (radius / b)
            for step in 0...10 {
                let t = Double(step) / 10
                result.append(start * ((1 - t) * (1 - t)) + corner * (2 * t * (1 - t)) + end * (t * t))
            }
        }
        result.append(points[points.count - 1])
        return result
    }

    static let basemapExtent = 1380.0

    private static func renderBasemap(roads: [Path], areas: [Path], relief: [Path], buildings: [Path]) -> CGImage? {
        let pixels = 6144
        guard let bitmap = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                                     bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                     bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let scale = Double(pixels) / (2 * basemapExtent)
        bitmap.translateBy(x: Double(pixels) / 2, y: Double(pixels) / 2)
        bitmap.scaleBy(x: scale, y: -scale)
        bitmap.setLineCap(.round)
        bitmap.setLineJoin(.round)

        func color(_ value: UInt32, alpha: Double = 1) -> CGColor {
            CGColor(red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255,
                    blue: Double(value & 255) / 255, alpha: alpha)
        }
        func fill(_ path: Path, _ ink: CGColor) {
            bitmap.setFillColor(ink)
            bitmap.addPath(path.cgPath)
            bitmap.fillPath()
        }
        func stroke(_ path: Path, _ ink: CGColor, _ width: Double) {
            bitmap.setStrokeColor(ink)
            bitmap.setLineWidth(width)
            bitmap.addPath(path.cgPath)
            bitmap.strokePath()
        }
        bitmap.setFillColor(color(0x202834))
        bitmap.fill(CGRect(x: -basemapExtent, y: -basemapExtent, width: 2 * basemapExtent, height: 2 * basemapExtent))
        for (i, path) in relief.enumerated() {
            let tone = 0.105 + Double(i) * 0.012
            fill(path, CGColor(red: tone, green: tone + 0.028, blue: tone + 0.065, alpha: 1))
        }
        fill(areas[0], color(0x28413D))
        fill(areas[1], color(0x1B4057))
        stroke(roads[7], color(0x2E5367), 11)
        let widths: [Double] = [1.15, 2.8, 5.4, 7.9, 10.2, 13.7]
        let inks: [UInt32] = [0x4A5967, 0x3D4B5D, 0x455362, 0x535B68, 0x655F67, 0x73666C]
        for (i, width) in widths.enumerated() { stroke(roads[i], color(0x141C28), width + 1.15) }
        for (i, width) in widths.enumerated() { stroke(roads[i], color(inks[i]), width) }
        bitmap.setLineDash(phase: 0, lengths: [2.5, 4])
        stroke(roads[6], color(0x8B778B, alpha: 0.7), 1.9)
        bitmap.setLineDash(phase: 0, lengths: [])
        for (path, ink) in zip(buildings, [UInt32(0x333F50), 0x374858, 0x465669]) {
            fill(path, color(ink))
            stroke(path, color(0x647083, alpha: 0.65), 0.9)
        }
        fill(Path(roundedRect: CGRect(x: -36, y: -23, width: 72, height: 46), cornerRadius: 6), color(0x587083))
        return bitmap.makeImage()
    }

    static func triangulate(_ p: [CGPoint]) -> [Int] {
        func cross(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> Double {
            (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
        }
        var hull = Array(p.indices)
        var area = 0.0
        for (i, a) in p.enumerated() {
            let b = p[(i + 1) % p.count]
            area += a.x * b.y - a.y * b.x
        }
        if area < 0 { hull.reverse() }
        var result: [Int] = []
        while hull.count > 3 {
            var cut = false
            for i in hull.indices {
                let a = hull[(i - 1 + hull.count) % hull.count]
                let b = hull[i], c = hull[(i + 1) % hull.count]
                let turn = cross(p[a], p[b], p[c])
                if abs(turn) < 0.000_01 {
                    hull.remove(at: i)
                    cut = true
                    break
                }
                guard turn > 0 else { continue }
                let blocked = hull.contains { d in
                    d != a && d != b && d != c &&
                    cross(p[a], p[b], p[d]) > 0.001 && cross(p[b], p[c], p[d]) > 0.001 && cross(p[c], p[a], p[d]) > 0.001
                }
                guard !blocked else { continue }
                result += [a, b, c]
                hull.remove(at: i)
                cut = true
                break
            }
            if !cut { break }
        }
        if hull.count == 3 { result += hull }
        return result
    }
}

private extension Int {
    func clamped(_ lower: Int, _ upper: Int) -> Int { Swift.min(Swift.max(self, lower), upper) }
}

struct DistrictCamera {
    struct Framing {
        let center: CGPoint
        let zoom: Double
        let heading: Double
        let pitch: Double
    }

    let center: CGPoint
    let zoom: Double
    let angle: Double
    let pitch: Double
    let altitudeScale: Double
    let transform: CGAffineTransform
    let visible: CGRect

    init(progress: Double, area: DistrictGeography, size: CGSize, framing: Framing?) {
        angle = framing?.heading ?? 0.34
        pitch = framing?.pitch ?? 0.82
        altitudeScale = sqrt(max(0, 1 - pitch * pitch))
        let projection = CGAffineTransform(rotationAngle: angle)
            .concatenating(CGAffineTransform(scaleX: 1, y: pitch))
        let distance = max(1, area.routeDistance.last ?? 1)
        // Average a spatial window around the traveller. The camera leads by 11 m and
        // eases around corners across the whole window, independent of frame rate.
        let weights = [1.0, 4, 6, 4, 1]
        let focus = weights.enumerated().reduce(CGPoint.zero) { center, sample in
            let offset = Double(sample.offset - 2) * 21 + 11
            return center + area.position(at: progress + offset / distance) * (sample.element / 16)
        }
        let groundCenter = framing?.center ?? focus
        let nearLandmark = 1 - smoothstep(65, 235, hypot(groundCenter.x, groundCenter.y))
        let height = DistrictRelief.umedaRoof
        let vertical = -height * altitudeScale * 0.22 * nearLandmark
        let landmarkLift = CGPoint(x: 0, y: vertical).applying(projection.inverted())
        center = groundCenter + landmarkLift
        let streetScale = max(size.width / 730, size.height / 640)
        zoom = (framing?.zoom ?? streetScale) * (1 - 0.12 * nearLandmark)
        transform = CGAffineTransform(translationX: -center.x, y: -center.y)
            .concatenating(CGAffineTransform(scaleX: zoom, y: zoom))
            .concatenating(projection)
            .concatenating(CGAffineTransform(translationX: size.width / 2, y: size.height / 2))
        let inverse = transform.inverted()
        let a = [CGPoint.zero, CGPoint(x: size.width, y: 0), CGPoint(x: 0, y: size.height),
                 CGPoint(x: size.width, y: size.height)].map { $0.applying(inverse) }
        let xs = a.map(\.x), ys = a.map(\.y)
        visible = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }
}

struct DistrictTerrainLayer: View {
    let city: DistrictGeography
    let world: DistrictRelief?
    let walk: DistrictWalkFrame
    let framing: DistrictCamera.Framing?
    let lyricScale: Double
    let size: CGSize
    let fullscreen: Bool
    let topInset: Double
    let reduceMotion: Bool

    var body: some View {
        let camera = DistrictCamera(progress: walk.progress, area: city, size: size, framing: framing)
        let raised = world?.canRender == true
        ZStack {
            Canvas { ctx, _ in
                drawGround(camera, ctx: ctx)
            }
            if let world, raised {
                DistrictReliefLayer(world: world, center: camera.center, zoom: camera.zoom, heading: camera.angle, pitch: camera.pitch,
                                    viewport: size, visible: camera.visible, fullscreen: fullscreen)
            }
            Canvas { ctx, _ in
                var ink = ctx
                drawRoute(camera, ctx: ctx)
                let scale = max(0.52, min(1, size.width / 1350, size.height / 760))
                let position = city.position(at: walk.progress).applying(camera.transform)
                let dot = CGRect(x: position.x - 12 * scale, y: position.y - 12 * scale, width: 24 * scale, height: 24 * scale)
                let bubble = DistrictRouteLyrics.draw(walk, city: city, camera: camera, size: size, topInset: topInset,
                                                      s: lyricScale, motion: !reduceMotion, ctx: &ink)
                let bounds = CGRect(x: 25 * scale, y: 62 * scale, width: size.width - 50 * scale, height: size.height * 0.64)
                var reserved: [CGRect] = [dot.insetBy(dx: -45 * scale, dy: -18 * scale)]
                if let bubble { reserved.append(bubble.insetBy(dx: -13 * scale, dy: -13 * scale)) }
                let markerRadius = 18 * lyricScale
                for stop in [walk.pin?.fraction, walk.nextWaypoint].compactMap({ $0 }) {
                    let anchor = city.position(at: stop).applying(camera.transform)
                    reserved.append(CGRect(x: anchor.x - markerRadius, y: anchor.y - markerRadius,
                                           width: 2 * markerRadius, height: 2 * markerRadius))
                }
                if fullscreen {
                    for label in DistrictGeography.umedaLandmarks {
                        let elevation = raised ? label.elevation * camera.altitudeScale * camera.zoom : 0
                        let anchor = label.point.applying(camera.transform) + CGPoint(x: 0, y: -elevation)
                        placeLabel(label.title, anchor: anchor, bounds: bounds, scale: scale, reserved: &reserved, ctx: &ink)
                    }
                }
            }
        }
    }

    private func drawGround(_ c: DistrictCamera, ctx source: GraphicsContext) {
        var ctx = source
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(PhoneKit.color(0x202834)))
        ctx.concatenate(c.transform)
        if let basemap = city.basemap {
            let extent = DistrictGeography.basemapExtent
            let bounds = CGRect(x: -extent, y: -extent, width: extent * 2, height: extent * 2)
            ctx.draw(Image(decorative: basemap, scale: 1), in: bounds)
        }
    }

    private func drawRoute(_ c: DistrictCamera, ctx source: GraphicsContext) {
        var ctx = source
        ctx.concatenate(c.transform)
        let s = lyricScale / c.zoom
        let goal = walk.ahead ?? walk.progress + 0.065
        let upcoming = city.trail(from: walk.progress, to: goal)
        let travelled = city.trail(from: walk.recentStart, to: walk.progress)
        let extended = city.trail(from: walk.recentStart, to: goal)
        // Draw the active route in the navigation overlay so rooftops cannot cover it.
        ctx.stroke(extended, with: .color(PhoneKit.color(0x101A24, 0.88)),
                   style: StrokeStyle(lineWidth: 9 * s, lineCap: .round, lineJoin: .round))
        ctx.stroke(upcoming, with: .color(PhoneKit.color(0x9CDEFF, 0.95)),
                   style: StrokeStyle(lineWidth: 4 * s, lineCap: .round, lineJoin: .round, dash: [0.1 * s, 9 * s]))
        ctx.stroke(travelled, with: .color(MapStyle.route.alpha(0.23).color),
                   style: StrokeStyle(lineWidth: 16 * s, lineCap: .round, lineJoin: .round))
        ctx.stroke(travelled, with: .color(MapStyle.route.color),
                   style: StrokeStyle(lineWidth: 5.5 * s, lineCap: .round, lineJoin: .round))
    }

    private func placeLabel(_ name: String, anchor p: CGPoint, bounds: CGRect, scale: Double,
                            reserved: inout [CGRect], ctx: inout GraphicsContext) {
        guard bounds.insetBy(dx: -20, dy: -30).contains(p) else { return }
        let label = Text(verbatim: name).font(.system(size: 12 * scale, weight: .semibold))
            .foregroundStyle(PhoneKit.color(0xC9D8EA))
        let resolved = ctx.resolve(label)
        let m = resolved.measure(in: CGSize(width: 520, height: 42))
        let width = m.width + 17 * scale, height = m.height + 9 * scale
        let attempts = [CGPoint(x: 0, y: -25), CGPoint(x: width / 2 + 12, y: 0), .init(x: 0, y: 22),
                        .init(x: -width / 2 - 12, y: 0)]
        for offset in attempts {
            let at = p + offset
            let rect = CGRect(x: at.x - width / 2, y: at.y - height / 2, width: width, height: height)
            guard bounds.contains(rect), !reserved.contains(where: { $0.intersects(rect) }) else { continue }
            ctx.fill(Path(roundedRect: rect, cornerRadius: 6), with: .color(PhoneKit.color(0x132232, 0.86)))
            ctx.draw(resolved, at: at)
            reserved.append(rect.insetBy(dx: -6 * scale, dy: -4 * scale))
            break
        }
    }
}
