import SwiftUI

/// The Map style's procedural town, generated from the song's seed. A street grid with parks,
/// avenues, river crossings, and a walking route with one stop per lyric line. Nearby Umeda
/// landmark names are used as labels on this stylised map.
///
/// Built once in prepare(). Blocks are bucketed into square tiles of ready-made Paths, so a frame
/// fills only the handful of tiles the camera can see.
enum MapBackdrop {
    struct Tile: Sendable {
        let rect: CGRect
        let blocks: Path
        let buildings: Path
        let buildingsLit: Path          // a second, lighter shade for variety
        let parks: Path
        let rooftopDetails: Path
        let parkDetails: Path
        let roofShadows: Path
        let roofFixtures: Path
        let treeCanopies: Path
        let streetMarkings: Path
    }
    struct Label: Sendable {
        let text: String
        let at: CGPoint
    }
    struct City: Sendable {
        let size: CGSize
        let blockSize: CGFloat          // street pitch, world units
        let street: CGFloat             // street width
        let tiles: [Tile]
        let tileCols: Int, tileRows: Int
        let tileSize: CGFloat
        let river: Path                 // centre line
        let riverWidth: CGFloat
        let riverCurrents: Path
        let bridges: Path
        let majors: Path
        let boulevard: Path
        let labels: [Label]
        let route: [CGPoint]            // walking polyline through street intersections
        let routeLength: [CGFloat]      // cumulative length at each route point
        let stops: [Int]                // route point index where each line starts (+ the end)

        func tiles(in r: CGRect) -> [Tile] {
            let c0 = max(Int((r.minX / tileSize).rounded(.down)), 0), c1 = min(Int((r.maxX / tileSize).rounded(.down)), tileCols - 1)
            let r0 = max(Int((r.minY / tileSize).rounded(.down)), 0), r1 = min(Int((r.maxY / tileSize).rounded(.down)), tileRows - 1)
            guard c0 <= c1, r0 <= r1 else { return [] }
            var out: [Tile] = []
            for row in r0...r1 { for col in c0...c1 { out.append(tiles[row * tileCols + col]) } }
            return out
        }

        /// Point and unit direction at arc length `s` along the route.
        func along(_ s: CGFloat) -> (CGPoint, CGVector) {
            guard route.count > 1 else { return (route.first ?? .zero, CGVector(dx: 1, dy: 0)) }
            let x = min(max(s, 0), routeLength.last!)
            var lo = 0, hi = routeLength.count - 1
            while lo + 1 < hi { let m = (lo + hi) / 2; if routeLength[m] <= x { lo = m } else { hi = m } }
            let a = route[lo], b = route[hi]
            let len = max(routeLength[hi] - routeLength[lo], 0.001)
            let k = (x - routeLength[lo]) / len
            return (CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k),
                    CGVector(dx: (b.x - a.x) / len, dy: (b.y - a.y) / len))
        }
    }

    static let streetPitch: CGFloat = 150
    /// - Parameter steps: how many blocks the walk covers during each line (one entry per line).
    static func city(seed: UInt64, steps: [Int], fineDetail: Bool) -> City {
        var rng = SeededRandom(seed, 0x6369747920)
        var detailRng = SeededRandom(seed, 0x726574696E61)
        let B = streetPitch, sw: CGFloat = 26
        let total = max(steps.reduce(0, +), 1)
        let cols = max(30, Int((Double(total).squareRoot() * 3.4).rounded()))
        let rows = max(20, Int((Double(cols) * 0.64).rounded()))
        let size = CGSize(width: CGFloat(cols) * B, height: CGFloat(rows) * B)

        // River: a smooth meander from the top edge to the bottom edge, densely sampled.
        let riverWidth = B * CGFloat(rng.range(1.15, 1.5))
        let rx0 = size.width * CGFloat(rng.range(0.3, 0.7))
        var riverPts: [CGPoint] = []
        let amp = size.width * CGFloat(rng.range(0.08, 0.16))
        let ph = rng.range(0, 6.28), freq = rng.range(1.1, 1.8)
        let drift = size.width * CGFloat(rng.range(-0.15, 0.15))
        for k in 0...160 {
            let v = Double(k) / 160
            let x = rx0 + drift * CGFloat(v - 0.5) + amp * CGFloat(sin(v * freq * 2 * .pi + ph))
                + amp * 0.35 * CGFloat(sin(v * freq * 5.3 * .pi + ph * 1.7))
            riverPts.append(CGPoint(x: x, y: -B + (size.height + 2 * B) * CGFloat(v)))
        }
        let river = smoothLine(riverPts)
        var riverCurrents = Path()
        if fineDetail {
            for offset in [-0.38, -0.25, 0.18, 0.36] {
                let points = riverPts.indices.map { index in
                    let a = riverPts[max(index - 1, 0)]
                    let b = riverPts[min(index + 1, riverPts.count - 1)]
                    let p = riverPts[index]
                    let length = hypot(b.x - a.x, b.y - a.y)
                    let distance = riverWidth * offset + 2.5 * sin(Double(index) * 0.65 + offset * 8)
                    return CGPoint(x: p.x + (b.y - a.y) * distance / length,
                                   y: p.y - (b.x - a.x) * distance / length)
                }
                riverCurrents.addPath(smoothLine(points))
            }
        }
        func riverDistance(_ p: CGPoint) -> CGFloat {
            // The river runs top to bottom with even y steps: only nearby samples matter.
            let stepY = (size.height + 2 * B) / 160
            let k = Int(((p.y + B) / stepY).rounded())
            var best = CGFloat.infinity
            for j in max(k - 6, 0)...min(k + 6, riverPts.count - 2) {
                let a = riverPts[j], b = riverPts[j + 1]
                let abx = b.x - a.x, aby = b.y - a.y
                let tt = max(0, min(1, ((p.x - a.x) * abx + (p.y - a.y) * aby) / max(abx * abx + aby * aby, 0.001)))
                let dx = p.x - (a.x + abx * tt), dy = p.y - (a.y + aby * tt)
                best = min(best, (dx * dx + dy * dy).squareRoot())
            }
            return best
        }
        let wet: (CGPoint) -> Bool = { riverDistance($0) < riverWidth / 2 + 4 }

        // Avenues every few streets, and one diagonal boulevard.
        let majorEvery = 4
        let mx = Int(rng.next() % 4), my = Int(rng.next() % 4)
        var majors = Path()
        for i in stride(from: mx, through: cols, by: majorEvery) {
            majors.move(to: CGPoint(x: CGFloat(i) * B, y: 0)); majors.addLine(to: CGPoint(x: CGFloat(i) * B, y: size.height))
        }
        for j in stride(from: my, through: rows, by: majorEvery) {
            majors.move(to: CGPoint(x: 0, y: CGFloat(j) * B)); majors.addLine(to: CGPoint(x: size.width, y: CGFloat(j) * B))
        }
        var boulevard = Path()
        let by0 = size.height * CGFloat(rng.range(0.1, 0.4)), by1 = size.height * CGFloat(rng.range(0.6, 0.95))
        let flip = rng.unit() < 0.5
        boulevard.move(to: CGPoint(x: 0, y: flip ? by1 : by0))
        boulevard.addLine(to: CGPoint(x: size.width, y: flip ? by0 : by1))

        // Blocks: footprints split into buildings; some are parks; none in the river.
        let tileBlocks = 4
        let tileCols = (cols + tileBlocks - 1) / tileBlocks, tileRows = (rows + tileBlocks - 1) / tileBlocks
        var tBlocks = [Path](repeating: Path(), count: tileCols * tileRows)
        var tBuild = tBlocks, tLit = tBlocks, tParks = tBlocks
        var roofs = tBlocks, trails = tBlocks
        var shadows = tBlocks, fixtures = tBlocks, canopies = tBlocks, markings = tBlocks
        var dry: [(Int, Int)] = []
        let inset = sw / 2
        for j in 0..<rows {
            for i in 0..<cols {
                let cell = CGRect(x: CGFloat(i) * B + inset, y: CGFloat(j) * B + inset, width: B - sw, height: B - sw)
                let centre = CGPoint(x: cell.midX, y: cell.midY)
                let d = riverDistance(centre)
                if d < riverWidth / 2 + B * 0.42 { continue }
                let ti = (j / tileBlocks) * tileCols + i / tileBlocks
                if fineDetail {
                    if i % majorEvery == mx {
                        let roadX = cell.minX - inset
                        for k in 0..<5 {
                            let y = cell.minY + 7 + CGFloat(k) * 24
                            markings[ti].addRect(CGRect(x: roadX - 0.5, y: y, width: 1, height: 9))
                        }
                    }
                    if j % majorEvery == my {
                        let roadY = cell.minY - inset
                        for k in 0..<5 {
                            let x = cell.minX + 7 + CGFloat(k) * 24
                            markings[ti].addRect(CGRect(x: x, y: roadY - 0.5, width: 9, height: 1))
                        }
                    }
                    if i % majorEvery == mx, j % majorEvery == my {
                        for k in -2...2 {
                            let y = cell.minY - inset + CGFloat(k) * 3.4
                            markings[ti].addRect(CGRect(x: cell.minX + 1, y: y, width: 7, height: 1.4))
                        }
                    }
                }
                if rng.unit() < 0.075 {
                    tParks[ti].addRoundedRect(in: cell, cornerSize: CGSize(width: 10, height: 10))
                    let inner = cell.insetBy(dx: 14, dy: 14)
                    trails[ti].move(to: CGPoint(x: inner.minX, y: inner.midY))
                    trails[ti].addQuadCurve(to: CGPoint(x: inner.maxX, y: inner.midY),
                                           control: CGPoint(x: inner.midX, y: inner.minY))
                    trails[ti].addEllipse(in: CGRect(x: inner.midX - 12, y: inner.midY + 5, width: 24, height: 18))
                    if fineDetail {
                        for k in 0..<10 {
                            let x = inner.minX + CGFloat(k % 5) * inner.width / 4 + detailRng.range(-5, 5)
                            let y = (k < 5 ? inner.minY + 4 : inner.maxY - 4) + detailRng.range(-5, 5)
                            let radius = detailRng.range(3, 7)
                            let crown = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                            shadows[ti].addEllipse(in: crown.offsetBy(dx: 2, dy: 3))
                            canopies[ti].addEllipse(in: crown)
                        }
                        trails[ti].move(to: CGPoint(x: inner.midX, y: inner.minY))
                        trails[ti].addQuadCurve(to: CGPoint(x: inner.midX, y: inner.maxY),
                                               control: CGPoint(x: inner.midX - 34, y: inner.midY))
                    }
                    continue
                }
                dry.append((i, j))
                tBlocks[ti].addRoundedRect(in: cell, cornerSize: CGSize(width: 6, height: 6))
                func add(_ r: CGRect) {
                    if rng.unit() < 0.3 { tLit[ti].addRect(r) } else { tBuild[ti].addRect(r) }
                    let rim = r.insetBy(dx: 3.5, dy: 3.5)
                    roofs[ti].addRect(rim)
                    if r.width >= 32, r.height >= 30 {
                        roofs[ti].addRoundedRect(in: CGRect(x: r.midX - 7, y: r.midY - 4, width: 14, height: 8),
                                                 cornerSize: CGSize(width: 1.5, height: 1.5))
                    }
                    guard fineDetail else { return }
                    shadows[ti].addRect(CGRect(x: r.maxX, y: r.minY + 3, width: 3, height: r.height))
                    shadows[ti].addRect(CGRect(x: r.minX + 3, y: r.maxY, width: r.width - 3, height: 3))
                    guard r.width >= 25, r.height >= 24 else { return }
                    let length = detailRng.range(4, min(14, r.width - 12))
                    let x = r.minX + 7
                    let y = (detailRng.unit() < 0.5 ? r.minY + 7 : r.maxY - 12)
                    for k in 0..<3 {
                        fixtures[ti].addRect(CGRect(x: x + CGFloat(k) * length / 3, y: y,
                                                    width: length / 3 - 0.6, height: 4))
                    }
                }
                // Two to four buildings: one split across, then maybe one each way.
                let g: CGFloat = 7
                let inner = cell.insetBy(dx: 9, dy: 9)
                if rng.unit() < 0.5 {
                    let k = inner.width * CGFloat(rng.range(0.35, 0.65))
                    let a = CGRect(x: inner.minX, y: inner.minY, width: k - g / 2, height: inner.height)
                    let b = CGRect(x: inner.minX + k + g / 2, y: inner.minY, width: inner.width - k - g / 2, height: inner.height)
                    for r in [a, b] {
                        if rng.unit() < 0.55 {
                            let h = r.height * CGFloat(rng.range(0.35, 0.65))
                            add(CGRect(x: r.minX, y: r.minY, width: r.width, height: h - g / 2))
                            add(CGRect(x: r.minX, y: r.minY + h + g / 2, width: r.width, height: r.height - h - g / 2))
                        } else { add(r) }
                    }
                } else {
                    let k = inner.height * CGFloat(rng.range(0.35, 0.65))
                    add(CGRect(x: inner.minX, y: inner.minY, width: inner.width, height: k - g / 2))
                    add(CGRect(x: inner.minX, y: inner.minY + k + g / 2, width: inner.width, height: inner.height - k - g / 2))
                }
            }
        }
        var tiles: [Tile] = []
        let tSize = CGFloat(tileBlocks) * B
        for r in 0..<tileRows {
            for c in 0..<tileCols {
                let i = r * tileCols + c
                tiles.append(Tile(rect: CGRect(x: CGFloat(c) * tSize, y: CGFloat(r) * tSize, width: tSize, height: tSize),
                                  blocks: tBlocks[i], buildings: tBuild[i], buildingsLit: tLit[i], parks: tParks[i],
                                  rooftopDetails: roofs[i], parkDetails: trails[i], roofShadows: shadows[i],
                                  roofFixtures: fixtures[i], treeCanopies: canopies[i], streetMarkings: markings[i]))
            }
        }

        // The walk: block by block along the streets, preferring dry streets it has not used.
        let margin = 2
        struct Node: Hashable { var i: Int; var j: Int }
        func pos(_ n: Node) -> CGPoint { CGPoint(x: CGFloat(n.i) * B, y: CGFloat(n.j) * B) }
        // Start a few blocks from the river, heading toward it, so the walk soon crosses a bridge.
        let startRow = rows / 2 + Int(rng.next() % 3) - 1
        let riverCol = Int((riverPts.min(by: { abs($0.y - CGFloat(startRow) * B) < abs($1.y - CGFloat(startRow) * B) })!.x / B).rounded())
        let fromLeft = riverCol - 6 >= margin + 1 && (rng.unit() < 0.5 || riverCol + 6 > cols - margin - 1)
        let firstCol = min(max(fromLeft ? riverCol - 6 : riverCol + 6, margin + 1), cols - margin - 1)
        var at = Node(i: firstCol, j: startRow)
        var dir = (fromLeft ? 1 : -1, 0)
        var visited: Set<Node> = [at]
        var route = [pos(at)]
        var bridges = Path()
        var heading = dir                 // the journey's overall direction; flips at the city's edge
        for _ in 0..<total {
            if (heading.0 > 0 && at.i >= cols - margin - 2) || (heading.0 < 0 && at.i <= margin + 2) { heading.0 = -heading.0 }
            let turns = rng.unit() < 0.5 ? [(dir.1, -dir.0), (-dir.1, dir.0)] : [(-dir.1, dir.0), (dir.1, -dir.0)]
            let options = rng.unit() < 0.58 ? [dir] + turns : turns + [dir]
            func score(_ d: (Int, Int)) -> Int? {
                let n = Node(i: at.i + d.0, j: at.j + d.1)
                guard n.i >= margin, n.i <= cols - margin, n.j >= margin, n.j <= rows - margin else { return nil }
                let mid = CGPoint(x: (pos(at).x + pos(n).x) / 2, y: (pos(at).y + pos(n).y) / 2)
                let back = d.0 != 0 && d.0 == -heading.0 ? 3 : 0
                return (visited.contains(n) ? 5 : 0) + (wet(mid) ? 1 : 0) + back
            }
            var best: (Int, Int)? = nil, bestScore = Int.max
            for d in options { if let sc = score(d), sc < bestScore { best = d; bestScore = sc } }
            if best == nil { best = (-dir.0, -dir.1) }
            let d = best!
            let n = Node(i: at.i + d.0, j: at.j + d.1)
            let mid = CGPoint(x: (pos(at).x + pos(n).x) / 2, y: (pos(at).y + pos(n).y) / 2)
            if wet(mid) { bridges.move(to: pos(at)); bridges.addLine(to: pos(n)) }
            at = n; dir = d
            visited.insert(n)
            route.append(pos(n))
        }
        // Bridges on the avenues too.
        for i in stride(from: mx, through: cols, by: majorEvery) {
            for j in 0..<rows {
                let a = CGPoint(x: CGFloat(i) * B, y: CGFloat(j) * B), b = CGPoint(x: a.x, y: a.y + B)
                if wet(CGPoint(x: a.x, y: a.y + B / 2)) { bridges.move(to: a); bridges.addLine(to: b) }
            }
        }
        for j in stride(from: my, through: rows, by: majorEvery) {
            for i in 0..<cols {
                let a = CGPoint(x: CGFloat(i) * B, y: CGFloat(j) * B), b = CGPoint(x: a.x + B, y: a.y)
                if wet(CGPoint(x: a.x + B / 2, y: a.y)) { bridges.move(to: a); bridges.addLine(to: b) }
            }
        }

        var lengths: [CGFloat] = [0]
        for k in 1..<route.count {
            let a = route[k - 1], b = route[k]
            lengths.append(lengths[k - 1] + hypot(b.x - a.x, b.y - a.y))
        }
        var stops = [0]
        for s in steps { stops.append(min(stops.last! + s, route.count - 1)) }

        // Place the names on dry blocks near the walk so they pass through the camera's view.
        let labelBlocks = dry.map { i, j in
            CGPoint(x: (CGFloat(i) + 0.5) * B, y: (CGFloat(j) + 0.5) * B)
        }
        var labels: [Label] = []
        let labelDistances = lengths.map { Double($0) }
        let totalLength = labelDistances.last ?? 0
        let names = DistrictGeography.umedaLandmarks.map(\.title)
        for (index, name) in names.enumerated() {
            let distance = totalLength * Double(index) / Double(names.count)
            let stop = max(0, PhoneKit.lastIndex(labelDistances, atOrBefore: distance))
            let target = route[stop] + CGPoint(x: 0, y: (index.isMultiple(of: 2) ? -1 : 1) * B * 1.6)
            let available = labelBlocks.filter { point in
                labels.allSatisfy { hypot($0.at.x - point.x, $0.at.y - point.y) >= 3.2 * B }
            }
            if let anchor = available.min(by: { hypot($0.x - target.x, $0.y - target.y) < hypot($1.x - target.x, $1.y - target.y) }) {
                labels.append(Label(text: name, at: anchor))
            }
        }

        return City(size: size, blockSize: B, street: sw, tiles: tiles, tileCols: tileCols, tileRows: tileRows,
                    tileSize: tSize, river: river, riverWidth: riverWidth, riverCurrents: riverCurrents,
                    bridges: bridges, majors: majors,
                    boulevard: boulevard, labels: labels, route: route, routeLength: lengths, stops: stops)
    }

    /// A curve through the sampled shore positions, with continuous tangents at the joins.
    private static func smoothLine(_ points: [CGPoint]) -> Path {
        var path = Path()
        path.move(to: points[0])
        for i in 0..<(points.count - 1) {
            let before = points[max(0, i - 1)], a = points[i]
            let b = points[i + 1], after = points[min(i + 2, points.count - 1)]
            path.addCurve(to: b,
                          control1: CGPoint(x: a.x + (b.x - before.x) / 6, y: a.y + (b.y - before.y) / 6),
                          control2: CGPoint(x: b.x - (after.x - a.x) / 6, y: b.y - (after.y - a.y) / 6))
        }
        return path
    }
}
