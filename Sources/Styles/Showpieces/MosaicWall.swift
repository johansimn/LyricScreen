import Foundation

/// The wall behind Mosaic, rendered per pixel once per canvas and palette (prepare time): a field
/// of fish scales (opus circumactum, each scale laid in courses that follow its arc and outlined in
/// gold-leaf smalti) inside a border of straight courses, and in the middle an inscription tablet
/// with dovetail handles (tabula ansata): gold and red courses following its outline around a
/// plain dark ground laid in straight courses, where the lyrics are inlaid. Every tessera is cut a
/// little irregularly (its own grout width, wavering edges), sits at its own slight tilt, so the
/// key light picks out an uneven surface, and is domed into recessed grout.
///
/// The gold tesserae that show are listed (centre, size, tilt) so the stage can glint them as the
/// light moves. mobile/lib/ui/styles/mosaic_wall.dart mirrors this file line for line.
enum MosaicWall {
    struct Input: Sendable {
        var width: Double, height: Double, top: Double
        /// Tessera size in points.
        var tile: Double
        var lowPower: Bool
        /// Linear colours: the field's dark, mid and light smalti, the scales' pale course, gold
        /// leaf, the border's accent and the grout.
        var field: [Double], pale: [Double], gold: [Double], accent: [Double], grout: [Double]
        /// Vertical centre of the lyrics (the wall is calmer and darker behind them).
        var textY: Double
        /// The tablet around the lyrics (without its handles).
        var panel: [Double]  // x0, y0, x1, y1
    }

    struct Output: Sendable {
        var plate: [UInt8]
        var plateW: Int, plateH: Int
        /// Six numbers per visible gold tessera: x, y, radius, tilt x, tilt y, kind (0 field, 1 border).
        var glints: [Double]
    }

    // MARK: - Hash and noise (identical bits in Dart)

    @inline(__always) static func hash(_ x: Int, _ y: Int, _ salt: Int) -> Double {
        var b = UInt64(bitPattern: Int64(x)) &* 0x9E3779B97F4A7C15
        b = b &+ UInt64(bitPattern: Int64(y)) &* 0xBF58476D1CE4E5B9
        b = b &+ UInt64(bitPattern: Int64(salt))
        b = (b ^ (b >> 30)) &* 0xBF58476D1CE4E5B9
        b = (b ^ (b >> 27)) &* 0x94D049BB133111EB
        return Double((b ^ (b >> 31)) & 0xffff) / 65535
    }

    @inline(__always) static func noise(_ x: Double, _ y: Double, _ salt: Int) -> Double {
        let fx = x.rounded(.down), fy = y.rounded(.down)
        let ix = Int(fx), iy = Int(fy)
        let u = x - fx, v = y - fy
        let su = u * u * (3 - 2 * u), sv = v * v * (3 - 2 * v)
        let a = hash(ix, iy, salt), b = hash(ix + 1, iy, salt)
        let c = hash(ix, iy + 1, salt), d = hash(ix + 1, iy + 1, salt)
        return a + (b - a) * su + (c - a) * sv + (a - b - c + d) * su * sv
    }

    @inline(__always) static func smooth(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
        let t = min(max((x - e0) / (e1 - e0), 0), 1)
        return t * t * (3 - 2 * t)
    }

    // MARK: - Layout

    struct Geo: Sendable {
        var W: Double, H: Double, top: Double, h: Double
        var t: Double        // tessera
        var R: Double        // scale radius
        var V: Double        // scale row spacing
        var band: Double     // border width
        var textY: Double
        /// The tablet's outline (clockwise), each edge's start along it, and its total length.
        var poly: [Double]
        var cum: [Double]
    }

    static func geometry(_ input: Input) -> Geo {
        let t = max(input.tile, 2)
        let R = t * 7.5
        let x0 = input.panel[0], y0 = input.panel[1], x1 = input.panel[2], y1 = input.panel[3]
        let cy = (y0 + y1) / 2
        let eh = (y1 - y0) * 0.17
        let ew = max(0, min(t * 6, x0 - t * 4.5))
        let pts: [Double] = [x0, y0, x1, y0, x1, cy - eh, x1 + ew, cy - eh * 1.6, x1 + ew, cy + eh * 1.6, x1, cy + eh,
                             x1, y1, x0, y1, x0, cy + eh, x0 - ew, cy + eh * 1.6, x0 - ew, cy - eh * 1.6, x0, cy - eh]
        var cum: [Double] = []
        var acc = 0.0
        let n = pts.count / 2
        for i in 0..<n {
            cum.append(acc)
            let j = (i + 1) % n
            let ex = pts[j * 2] - pts[i * 2], ey = pts[j * 2 + 1] - pts[i * 2 + 1]
            acc += (ex * ex + ey * ey).squareRoot()
        }
        return Geo(W: input.width, H: input.height, top: input.top, h: max(input.height - input.top, 1), t: t, R: R,
                   V: R * 0.55, band: t * 3, textY: input.textY, poly: pts, cum: cum)
    }

    /// Signed distance to the tablet's outline (negative inside), the nearest edge, the distance
    /// along the outline there, and the distance to the second nearest edge where both are nearest
    /// along their length (a mitre; around a corner's tip the courses simply turn).
    @inline(__always) static func outline(_ x: Double, _ y: Double, _ g: Geo) -> (Double, Int, Double, Double) {
        let v = g.poly
        let n = v.count / 2
        var d1 = 1e18, d2 = 1e18, edge = 0, along = 0.0
        var in1 = false, in2 = false
        var sgn = 1.0
        for i in 0..<n {
            let ax = v[i * 2], ay = v[i * 2 + 1]
            let k = (i + 1) % n
            let bx = v[k * 2], by = v[k * 2 + 1]
            let ex = bx - ax, ey = by - ay
            let wx = x - ax, wy = y - ay
            let ee = ex * ex + ey * ey
            let tt = ee > 0 ? min(max((wx * ex + wy * ey) / ee, 0), 1) : 0
            let qx = wx - ex * tt, qy = wy - ey * tt
            let d = (qx * qx + qy * qy).squareRoot()
            let inner = tt > 0 && tt < 1
            if d < d1 {
                d2 = d1
                in2 = in1
                d1 = d
                in1 = inner
                edge = i
                if inner {
                    along = g.cum[i] + tt * ee.squareRoot()
                } else {
                    // Around a corner's tip: along the arc at this distance.
                    let vx = tt > 0 ? bx : ax, vy = tt > 0 ? by : ay
                    along = g.cum[i] + (tt > 0 ? ee.squareRoot() : 0) + atan2(y - vy, x - vx) * max(d, g.t * 0.5)
                }
            } else if d < d2 {
                d2 = d
                in2 = inner
            }
            // Crossings of a ray to the right (even-odd inside test).
            let j = (i + n - 1) % n
            let px = v[j * 2], py = v[j * 2 + 1]
            let c1 = y >= ay, c2 = y < py, c3 = (px - ax) * wy > (py - ay) * wx
            if (c1 && c2 && c3) || (!c1 && !c2 && !c3) { sgn = -sgn }
        }
        return (sgn * d1, edge, along, in1 && in2 ? d2 : 1e18)
    }

    /// What one point of the wall shows.
    struct Cell {
        var key = 0          // the tessera's identity
        var tone = 0         // 0...2 field, 3 pale, 4 gold, 5 accent, 6 dark
        var dEdge = 1e9      // points to the tessera's edge
        var cx = 0.0, cy = 0.0 // its centre
    }

    /// The tessera under (x, y).
    @inline(__always) static func cell(_ x: Double, _ y: Double, _ g: Geo) -> Cell {
        var c = Cell()
        let t = g.t
        // The border: three straight courses around the panel, mitred at the corners.
        let dl = x, dr = g.W - x, dt = y - g.top, db = g.H - y
        let d = min(min(dl, dr), min(dt, db))
        if d < g.band {
            let horizontal = min(dt, db) <= min(dl, dr)
            let second = horizontal ? min(dl, dr) : min(dt, db)
            let course = min(2, Int((d / t).rounded(.down)))
            let along = horizontal ? x : y
            let len = t * 1.15
            let off = hash(course, horizontal ? 1 : 2, 701) * len
            let q = (along + off) / len
            let k = Int(q.rounded(.down))
            let f = q - Double(k)
            let fr = d / t - Double(course)
            c.dEdge = min(min(f, 1 - f) * len, min(fr, 1 - fr) * t)
            // The mitre between two sides.
            c.dEdge = min(c.dEdge, abs(second - d) * 0.70710678)
            let side = horizontal ? (dt < db ? 0 : 1) : (dl < dr ? 2 : 3)
            c.key = 900_000 + side * 100_000 + course * 20_000 + k
            c.tone = course == 1 ? 4 : (course == 0 ? 6 : 0)
            let ca = (Double(k) + 0.5) * len - off
            let cd = (Double(course) + 0.5) * t
            switch side {
            case 0: c.cx = ca; c.cy = g.top + cd
            case 1: c.cx = ca; c.cy = g.H - cd
            case 2: c.cx = cd; c.cy = ca
            default: c.cx = g.W - cd; c.cy = ca
            }
            return c
        }
        // The tablet: gold, red and dark courses along its outline, then a plain ground.
        let (sd, edge, along, d2) = outline(x, y, g)
        if sd < 0 {
            let di = -sd
            if di < g.band {
                let course = min(2, Int((di / t).rounded(.down)))
                let len = t * 1.15
                let off = hash(course, 3, 721) * len
                let q = (along + off) / len
                let k = Int(q.rounded(.down))
                let f = q - Double(k)
                let fr = di / t - Double(course)
                c.dEdge = min(min(f, 1 - f) * len, min(fr, 1 - fr) * t)
                c.dEdge = min(c.dEdge, abs(d2 - di) * 0.70710678)
                c.key = 800_000 + course * 60_000 + k
                c.tone = course == 0 ? 4 : (course == 1 ? 5 : 6)
                // Its centre, on the edge it belongs to.
                let n = g.poly.count / 2
                let ax = g.poly[edge * 2], ay = g.poly[edge * 2 + 1]
                let k2 = (edge + 1) % n
                let ex = g.poly[k2 * 2] - ax, ey = g.poly[k2 * 2 + 1] - ay
                let el = max((ex * ex + ey * ey).squareRoot(), 1e-6)
                let a = (Double(k) + 0.5) * len - off - g.cum[edge]
                let inset = (Double(course) + 0.5) * t
                c.cx = ax + ex / el * a - ey / el * inset
                c.cy = ay + ey / el * a + ex / el * inset
                return c
            }
            // The ground: straight courses of plain dark tesserae.
            let ry = (y - g.top) / t
            let row = Int(ry.rounded(.down))
            let fy = ry - Double(row)
            let len = t * (0.95 + 0.3 * hash(row, 5, 723))
            let rx = (x + hash(row, 6, 723) * len) / len
            let col = Int(rx.rounded(.down))
            let fx = rx - Double(col)
            c.dEdge = min(min(fy, 1 - fy) * t, min(fx, 1 - fx) * len)
            c.dEdge = min(c.dEdge, abs(di - g.band))
            c.key = 700_000 + row * 4099 + col
            c.tone = hash(c.key, 4, 725) < 0.10 ? 8 : 7
            c.cx = (Double(col) + 0.5) * len - hash(row, 6, 723) * len
            c.cy = g.top + (Double(row) + 0.5) * t
            return c
        }
        // The field: fish scales, later (lower) rows overlapping earlier ones.
        let R = g.R, V = g.V
        let oy = g.top + g.band - R * 0.35
        let j0 = Int(((y - oy) / V).rounded(.up)) + 2
        var si = 0, sj = 0, scx = 0.0, scy = 0.0, found = false
        var j = j0
        while j >= j0 - 5 && !found {
            let off = (j & 1) == 1 ? R : 0
            let i0 = Int(((x - off) / (2 * R)).rounded())
            for i in (i0 - 1)...(i0 + 1) {
                let cx = Double(i) * 2 * R + off, cy = oy + Double(j) * V
                let dx = x - cx, dy = y - cy
                if dx * dx + dy * dy < R * R { si = i; sj = j; scx = cx; scy = cy; found = true; break }
            }
            j -= 1
        }
        let dx = x - scx, dy = y - scy
        let r = (dx * dx + dy * dy).squareRoot()
        // Its visible edge: where the scales of the rows below cover it.
        var dOcc = 1e9
        for jj in (sj + 1)...(sj + 2) {
            let off = (jj & 1) == 1 ? R : 0
            let i0 = Int(((x - off) / (2 * R)).rounded())
            for i in (i0 - 1)...(i0 + 1) {
                let cx = Double(i) * 2 * R + off, cy = oy + Double(jj) * V
                let ex = x - cx, ey = y - cy
                dOcc = min(dOcc, (ex * ex + ey * ey).squareRoot() - R)
            }
        }
        let scale = si * 7919 + sj * 104_729
        let rings = Int((R / t).rounded(.down))
        let k = min(rings - 1, Int(((R - r) / t).rounded(.down)))
        let fr = (R - r) / t - Double(k)
        var dRad = min(fr, 1 - fr) * t
        if k == rings - 1 { dRad = fr * t }
        let rm = max(R - (Double(k) + 0.5) * t, t * 0.5)
        let n = max(3, Int((2 * Double.pi * rm / (t * 1.05)).rounded()))
        let phase = hash(scale, k, 703)
        let theta = atan2(dy, dx)
        let q = (theta + Double.pi) / (2 * Double.pi) * Double(n) + phase
        let s = Int(q.rounded(.down))
        let f = q - Double(s)
        let dAng = min(f, 1 - f) * 2 * Double.pi * max(R - (Double(k) + 0.5) * t, 0) / Double(n)
        c.dEdge = min(min(dRad, dAng), max(dOcc, 0))
        c.dEdge = min(c.dEdge, abs(min(min(dl, dr), min(dt, db)) - g.band))
        c.dEdge = min(c.dEdge, sd)
        let sw = ((s % n) + n) % n
        c.key = scale * 64 + k * 4099 + sw
        let hv = hash(c.key, 1, 705)
        if k == 0 {
            c.tone = 4
        } else if k == 1 {
            c.tone = 3
        } else {
            // Light to dark towards the scale's heart, with strays.
            let depth = Double(k - 2) / Double(max(rings - 3, 1))
            c.tone = depth < 0.34 ? 2 : (depth < 0.67 ? 1 : 0)
            if hv < 0.05 { c.tone = 4 } else if hv < 0.10 { c.tone = max(0, c.tone - 1) }
        }
        let am = (Double(sw) + 0.5 - phase) / Double(n) * 2 * Double.pi - Double.pi
        c.cx = scx + rm * cos(am)
        c.cy = scy + rm * sin(am)
        return c
    }

    /// The key light, the vignette and the calm behind the lyrics.
    @inline(__always) static func light(_ x: Double, _ y: Double, _ g: Geo) -> Double {
        let lx = (x - g.W * 0.18) / (g.W * 0.9), ly = (y - (g.top - g.h * 0.2)) / (g.h * 1.3)
        let key = 0.30 + 0.42 * exp(-(lx * lx + ly * ly))
        let dx = (x - g.W * 0.5) / (g.W * 0.42), dy = (y - g.textY) / (g.h * 0.22)
        let calm = 1 - 0.30 * exp(-(dx * dx + dy * dy))
        let vx = (x - g.W * 0.5) / (g.W * 0.5), vy = (y - (g.top + g.h * 0.5)) / (g.h * 0.5)
        let vr = (vx * vx * 0.7 + vy * vy * 0.7).squareRoot()
        return key * calm * (1 - 0.55 * smooth(0.5, 1.45, vr))
    }

    /// A tessera's tilt (each sits a little askew in its bed).
    @inline(__always) static func tilt(_ key: Int) -> (Double, Double) {
        ((hash(key, 7, 707) - 0.5) * 0.6, (hash(key, 8, 707) - 0.5) * 0.6)
    }

    /// Radiance at one point (linear).
    @inline(__always) static func sample(_ x: Double, _ y: Double, _ g: Geo, _ input: Input, aa: Double) -> (Double, Double, Double) {
        let c = cell(x, y, g)
        let t = g.t
        let gap = t * (0.07 + 0.07 * hash(c.key, 9, 709))
        let wobble = (noise(x / (t * 0.45), y / (t * 0.45), 711) - 0.5) * t * 0.10
        let cov = smooth(gap - aa, gap + aa, c.dEdge + wobble)
        var base: [Double]
        switch c.tone {
        case 0, 1, 2: base = [input.field[c.tone * 3], input.field[c.tone * 3 + 1], input.field[c.tone * 3 + 2]]
        case 3: base = input.pale
        case 4: base = input.gold
        case 5: base = input.accent
        case 7: base = [input.field[0] * 0.62, input.field[1] * 0.62, input.field[2] * 0.62]
        case 8: base = [input.field[3] * 0.50, input.field[4] * 0.50, input.field[5] * 0.50]
        default: base = [input.field[0] * 0.55, input.field[1] * 0.55, input.field[2] * 0.55]
        }
        // Smalti are never one colour: each tessera a little lighter or darker, warmer or cooler.
        let v = 0.82 + 0.36 * hash(c.key, 2, 713)
        let w = (hash(c.key, 3, 713) - 0.5) * 0.16
        let (nx, ny) = tilt(c.key)
        let facing = 1 + 0.75 * (nx * -0.55 + ny * -0.83)
        let dome = 0.80 + 0.20 * smooth(gap, gap + 0.45 * t, c.dEdge)
        let grain = 0.92 + 0.16 * noise(x / 1.3, y / 1.3, 715)
        let k = v * facing * dome * grain
        let gold = c.tone == 4
        // The key light's highlight on tesserae tilted towards it, strongest on gold leaf.
        let hx = nx + 0.16, hy = ny + 0.24
        // (The tablet's dark ground is matt: only a faint sheen, so the inscription stays clear.)
        let shine = gold ? 1.1 : (c.tone >= 7 ? 0.06 : 0.22)
        let spec = exp(-(hx * hx + hy * hy) / 0.018) * shine * smooth(gap, gap + 0.3 * t, c.dEdge)
        let lt = light(x, y, g)
        let gr = 0.75 + 0.5 * noise(x / 0.9, y / 0.9, 717)
        let r = (cov * (base[0] * k * (1 + w) + spec * 0.9) + (1 - cov) * input.grout[0] * gr) * lt
        let gg = (cov * (base[1] * k + spec * 0.82) + (1 - cov) * input.grout[1] * gr) * lt
        let b = (cov * (base[2] * k * (1 - w) + spec * 0.62) + (1 - cov) * input.grout[2] * gr) * lt
        return (r, gg, b)
    }

    // MARK: - Tone

    static let lutMax = 3.2
    static let lut: [Double] = (0..<4096).map { i in
        let s = Double(i) / 4095 * 3.2
        let x = s * s
        let t = 1 - exp(-x * 1.08)
        return 255 * pow(t, 1 / 2.2)
    }

    @inline(__always) static func encode(_ v: Double, _ dither: Double) -> UInt8 {
        let s = max(v, 0).squareRoot() / lutMax * 4095
        let i = min(4094, Int(s))
        let f = s - Double(i)
        let out = lut[i] + (lut[i + 1] - lut[i]) * min(f, 1) + dither
        return UInt8(max(0, min(255, out.rounded(.down))))
    }

    // MARK: - Bake

    static func bake(_ input: Input) -> Output {
        let W = max(input.width, 1), H = max(input.height, 1)
        let g = geometry(input)
        let ps = input.lowPower ? 1.0 : min(1.5, 2048 / max(W, H))
        let pw = max(1, Int((W * ps).rounded())), ph = max(1, Int((H * ps).rounded()))
        var plate = [UInt8](repeating: 255, count: pw * ph * 4)
        let aa = 0.6 / ps
        for j in 0..<ph {
            let y = (Double(j) + 0.5) / ps
            for i in 0..<pw {
                let x = (Double(i) + 0.5) / ps
                let (r, gg, b) = sample(x, y, g, input, aa: aa)
                let d = hash(i, j, 1901) - 0.5
                let o = (j * pw + i) * 4
                plate[o] = encode(r, d); plate[o + 1] = encode(gg, d); plate[o + 2] = encode(b, d)
            }
        }
        // The gold tesserae that show, for the glints.
        var glints: [Double] = []
        let t = g.t
        func add(_ c: Cell, _ kind: Double) {
            guard c.tone == 4 else { return }
            let (nx, ny) = tilt(c.key)
            glints += [c.cx, c.cy, t * 0.5, nx, ny, kind]
        }
        // Every tessera's centre once: the gold ones that show.
        let step = t * 0.5
        var seen = Set<Int>()
        var y = step * 0.5
        while y < H {
            var x = step * 0.5
            while x < W {
                let c = cell(x, y, g)
                if c.tone == 4 && !seen.contains(c.key) {
                    seen.insert(c.key)
                    // Only if its centre is its own (not covered by the scale below).
                    if c.cx > 0 && c.cx < W && c.cy > g.top && c.cy < H && cell(c.cx, c.cy, g).key == c.key {
                        add(c, c.key >= 800_000 ? 1 : 0)
                    }
                }
                x += step
            }
            y += step
        }
        return Output(plate: plate, plateW: pw, plateH: ph, glints: glints)
    }
}
