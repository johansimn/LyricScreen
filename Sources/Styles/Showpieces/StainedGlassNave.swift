import CoreGraphics
import Foundation

/// The nave behind Stained Glass, rendered per pixel once per canvas and palette (prepare time).
/// Nothing in it emits light but the sky behind the glass: the antique glass of a rose and four
/// lancets transmits it (streaky and seedy, deeper where it is thicker, darker by the leads,
/// grisaille-painted, held by thick slightly irregular cames with soldered joints and iron saddle
/// bars), the brightest panes halate over their leads, and that light is all the stone receives:
/// jambs and tracery glow near the glass, the masonry falls into deep shadow, shafts carry each
/// pane's colour out of the windows through the dusty air, and land as coloured pools on the floor,
/// which faintly mirrors the windows. Radiance is computed in linear light and tone-mapped like
/// film, so bright glass saturates to white while deep blue stays deep.
///
/// The shafts are a separate low-resolution layer (the stage lets them breathe) and their radiance
/// field is kept so the dust can glint only where the light is.
///
/// mobile/lib/ui/styles/stained_glass_nave.dart mirrors this file line for line (same hashes, same
/// maths, same order), so the Flutter port bakes the same pixels in a background isolate.
enum GlassNave {
    struct Input: Sendable {
        var width: Double, height: Double, top: Double, unit: Double
        var lowPower: Bool
        /// Six glass colours (primary, secondary, partner, gold, pale, accent) as linear transmittance.
        var jewels: [Double]
        /// The light behind the glass, linear.
        var sun: [Double]
        /// Stone albedo, linear.
        var stone: [Double]
        /// Vertical centre of the lyrics (the nave is darkest behind them).
        var textY: Double
    }

    struct Output: Sendable {
        var plate: [UInt8]
        var plateW: Int, plateH: Int
        var shaft: [UInt8]
        var field: [Float]
        var fieldW: Int, fieldH: Int
        var fieldScale: Double
    }

    /// One window: a lancet (kind 0: centre x, arch tip `top`, sill `bottom`, half width `hw`) or the
    /// rose (kind 1: centre (cx, cy), radius `hw`).
    struct Win: Sendable {
        var kind: Int
        var cx: Double, cy: Double, top: Double, bottom: Double, hw: Double
        var power: Double
        var salt: Int
        var hotU: Double, hotV: Double
    }

    /// The camera, the sun and the floor.
    struct Geo: Sendable {
        var W: Double, H: Double, top: Double, h: Double
        var cx: Double, horizon: Double, focal: Double, floorY: Double, eye: Double
        var lx: Double, ly: Double, lz: Double
        var spx: Double, spy: Double
        var textY: Double
        var portrait: Bool
    }

    static let rt3 = 1.7320508075688772
    static let zMin = 0.22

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

    @inline(__always) static func fbm(_ x: Double, _ y: Double, _ salt: Int) -> Double {
        noise(x, y, salt) * 0.5 + noise(x * 2.03 + 17.1, y * 2.03 - 3.7, salt + 1) * 0.3
            + noise(x * 4.11 - 9.3, y * 4.11 + 5.9, salt + 2) * 0.2
    }

    @inline(__always) static func smooth(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
        let t = min(max((x - e0) / (e1 - e0), 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// Jittered-grid Voronoi: the cell's id and the distances to its nearest and second nearest edge.
    @inline(__always) static func voronoi(_ x: Double, _ y: Double, _ salt: Int) -> (Int, Double, Double) {
        let ix = Int(x.rounded(.down)), iy = Int(y.rounded(.down))
        var best = 1e9, bx = 0.0, by = 0.0, bi = 0, bj = 0
        for j in -1...1 {
            for i in -1...1 {
                let cx = ix + i, cy = iy + j
                let px = Double(cx) + 0.12 + 0.76 * hash(cx, cy, salt)
                let py = Double(cy) + 0.12 + 0.76 * hash(cx, cy, salt + 1)
                let dx = px - x, dy = py - y
                let d = dx * dx + dy * dy
                if d < best { best = d; bx = px; by = py; bi = cx; bj = cy }
            }
        }
        var e1 = 1e9, e2 = 1e9
        for j in -1...1 {
            for i in -1...1 where i != 0 || j != 0 {
                let cx = bi + i, cy = bj + j
                let px = Double(cx) + 0.12 + 0.76 * hash(cx, cy, salt)
                let py = Double(cy) + 0.12 + 0.76 * hash(cx, cy, salt + 1)
                var nx = px - bx, ny = py - by
                let l = (nx * nx + ny * ny).squareRoot()
                nx /= l; ny /= l
                let e = ((px + bx) * 0.5 - x) * nx + ((py + by) * 0.5 - y) * ny
                if e < e1 { e2 = e1; e1 = e } else if e < e2 { e2 = e }
            }
        }
        return ((bi &* 73856093) ^ (bj &* 19349663), e1, e2)
    }

    // MARK: - Layout

    static func windows(_ W: Double, _ H: Double, _ top: Double) -> [Win] {
        let h = max(H - top, 1)
        var out: [Win] = []
        if W < H * 0.9 {
            let R = min(W * 0.30, h * 0.11)
            out.append(Win(kind: 1, cx: W * 0.5, cy: top + h * 0.13, top: 0, bottom: 0, hw: R, power: 1.35, salt: 501,
                           hotU: -0.22, hotV: -0.18))
            let hw = W * 0.05
            out.append(Win(kind: 0, cx: W * 0.085, cy: 0, top: top + h * 0.30, bottom: top + h * 0.84, hw: hw, power: 1.0,
                           salt: 101, hotU: 0.3, hotV: 2.2))
            out.append(Win(kind: 0, cx: W * 0.915, cy: 0, top: top + h * 0.30, bottom: top + h * 0.84, hw: hw, power: 0.92,
                           salt: 157, hotU: -0.2, hotV: 3.4))
        } else {
            let R = min(W * 0.105, h * 0.17)
            out.append(Win(kind: 1, cx: W * 0.5, cy: top + h * 0.15, top: 0, bottom: 0, hw: R, power: 1.35, salt: 501,
                           hotU: -0.22, hotV: -0.18))
            let ow = min(W * 0.034, h * 0.085)
            out.append(Win(kind: 0, cx: W * 0.068, cy: 0, top: top + h * 0.10, bottom: top + h * 0.80, hw: ow, power: 1.0,
                           salt: 101, hotU: 0.3, hotV: 2.4))
            out.append(Win(kind: 0, cx: W * 0.932, cy: 0, top: top + h * 0.10, bottom: top + h * 0.80, hw: ow, power: 0.92,
                           salt: 157, hotU: -0.25, hotV: 3.6))
            out.append(Win(kind: 0, cx: W * 0.185, cy: 0, top: top + h * 0.24, bottom: top + h * 0.74, hw: ow * 0.72, power: 0.74,
                           salt: 211, hotU: 0.1, hotV: 2.0))
            out.append(Win(kind: 0, cx: W * 0.815, cy: 0, top: top + h * 0.24, bottom: top + h * 0.74, hw: ow * 0.72, power: 0.70,
                           salt: 263, hotU: -0.3, hotV: 2.9))
        }
        return out
    }

    static func geometry(_ W: Double, _ H: Double, _ top: Double, _ textY: Double) -> Geo {
        let h = max(H - top, 1)
        let portrait = W < H * 0.9
        let horizon = top + h * 0.46
        let focal = max(W, h) * 0.95
        let floorY = top + h * (portrait ? 0.90 : 0.885)
        var lx = -0.22, ly = 0.80, lz = 0.56
        let l = (lx * lx + ly * ly + lz * lz).squareRoot()
        lx /= l; ly /= l; lz /= l
        return Geo(W: W, H: H, top: top, h: h, cx: W * 0.5, horizon: horizon, focal: focal, floorY: floorY,
                   eye: (floorY - horizon) / focal, lx: lx, ly: ly, lz: lz,
                   spx: W * 0.5 + focal * lx / lz, spy: horizon - focal * ly / lz, textY: textY, portrait: portrait)
    }

    /// Signed distance (points) to a window's opening: a lancet's pointed arch, the rose's outer ring.
    @inline(__always) static func sd(_ w: Win, _ x: Double, _ y: Double) -> Double {
        if w.kind == 1 {
            let dx = x - w.cx, dy = y - w.cy
            return (dx * dx + dy * dy).squareRoot() - w.hw * 1.04
        }
        let vs = w.top + w.hw * rt3
        var d: Double
        if y >= vs {
            d = abs(x - w.cx) - w.hw
        } else {
            let ax = x - (w.cx - w.hw), bx = x - (w.cx + w.hw), dy = y - vs
            d = max((ax * ax + dy * dy).squareRoot(), (bx * bx + dy * dy).squareRoot()) - 2 * w.hw
        }
        return max(d, y - w.bottom)
    }

    /// A window's bounding box with its jamb, in points.
    static func box(_ w: Win) -> (Double, Double, Double, Double) {
        if w.kind == 1 {
            let r = w.hw * 1.22
            return (w.cx - r, w.cy - r, w.cx + r, w.cy + r)
        }
        let m = jamb(w) + 3
        return (w.cx - w.hw - m, w.top - m, w.cx + w.hw + m, w.bottom + m)
    }

    @inline(__always) static func jamb(_ w: Win) -> Double { w.kind == 1 ? w.hw * 0.14 : w.hw * 0.30 }

    // MARK: - Glass

    /// What one point of a window shows: light through the glass (e) and the lit surface of lead,
    /// iron or stone (s); `inside` is 1 on the window (glass, leads, tracery), 0 on the wall.
    struct Px {
        var er = 0.0, eg = 0.0, eb = 0.0
        var sr = 0.0, sg = 0.0, sb = 0.0
        var inside = 0.0
        var dGlass = 0.0 // tracery: distance to the nearest glass (points)
    }

    struct Pane {
        var jewel = 0
        var key = 0
        var dLead = 1e9   // points to the nearest lead centre line
        var dJoint = 1e9  // points: small near a soldered joint
        var paint = 0.0   // grisaille
        var iron = 1e9    // points to the nearest saddle bar centre line
    }

    /// The pane under a point of a lancet (inside the opening).
    @inline(__always) static func lancetPane(_ w: Win, _ x: Double, _ y: Double, _ di: Double) -> Pane {
        var p = Pane()
        let hw = w.hw
        let wx = x + (noise(x / 9, y / 9, w.salt + 11) - 0.5) * 0.9
        let wy = y + (noise(x / 9 + 5.2, y / 9, w.salt + 12) - 0.5) * 0.9
        let u = (wx - w.cx) / hw, v = (wy - w.top) / hw
        let vbN = (w.bottom - w.top) / hw
        let bw = 0.17 * hw
        // The inner pair is glazed the other way round: ruby ground, blue fillets, eight petals.
        let alt = w.salt > 200
        // Saddle bars: between the medallions, at the springing and through the head.
        let rm = 0.62, pitch = 2 * rm + 0.78
        let first = rt3 + rm + 0.16
        var count = 0
        while first + Double(count) * pitch + rm < vbN - 0.2 { count += 1 }
        var iron = abs(v - rt3)
        for k in 0...max(count, 0) {
            let vb = first - rm - 0.39 + Double(k) * pitch
            if vb > rt3 + 0.2 && vb < vbN - 0.15 { iron = min(iron, abs(v - vb)) }
        }
        p.iron = iron * hw
        if di < bw {
            // Border: a string of pearls and ruby around the opening.
            let vs = w.top + hw * rt3
            var s: Double
            if wy >= vs {
                s = (wy - vs) + 2 * hw * 1.0471975511965976
            } else {
                let ax = x >= w.cx ? wx - (w.cx - hw) : (w.cx + hw) - wx
                s = 2 * hw * (atan2(wy - vs, ax) + 1.0471975511965976)
            }
            let seg = 0.52 * hw
            let q = s / seg
            let k = Int(q.rounded(.down))
            let f = q - Double(k)
            let along = min(f, 1 - f) * seg
            let across = min(bw - di, di)
            p.dLead = min(along, across)
            p.dJoint = max(along, bw - di)
            p.key = k * 2 + (x >= w.cx ? 1 : 0) + 7919
            if k % 2 == 0 {
                p.jewel = 4
                // A painted pearl on the pale glass.
                let cy = (Double(k) + 0.5) * seg
                let dr = ((s - cy) * (s - cy) + (di - bw * 0.5) * (di - bw * 0.5)).squareRoot()
                p.paint = 0.75 * (1 - smooth(0.10 * hw, 0.13 * hw, abs(dr - 0.17 * hw)))
            } else {
                p.jewel = k % 6 == 3 ? 3 : 1
            }
            return p
        }
        let dInner = di - bw
        // Medallions down the light.
        var mk = Int(((v - first) / pitch).rounded())
        mk = max(0, min(count - 1, mk))
        let mcy = first + Double(mk) * pitch
        let dx = u, dy = v - mcy
        let rr = (dx * dx + dy * dy).squareRoot()
        if count > 0 && rr < rm {
            let ringIn = rm - 0.13
            let phi = atan2(dy, dx)
            if rr > ringIn {
                let segs = alt ? 12.0 : 10.0
                let q = (phi / (2 * Double.pi) + 0.5) * segs
                let ks = Int(q.rounded(.down))
                let f = q - Double(ks)
                let edge = min(f, 1 - f) * (2 * Double.pi / segs) * rr
                p.dLead = min(min(rm - rr, rr - ringIn), edge) * hw
                p.dJoint = max(edge, min(rm - rr, rr - ringIn)) * hw
                p.jewel = ks % 2 == 0 ? 3 : (alt ? 0 : 1)
                p.key = 3001 + mk * 40 + ks
            } else if rr < 0.19 {
                p.dLead = (0.19 - rr) * hw
                p.jewel = 4
                p.key = 3500 + mk
                // A painted rosette.
                let petal = abs(sin(phi * 3 + Double(mk))) * 0.13
                p.paint = 0.8 * (1 - smooth(0.012, 0.03, abs(rr - petal))) + 0.5 * (1 - smooth(0.02, 0.035, rr))
            } else {
                let petals = alt ? 8.0 : 6.0
                let q = ((phi + Double(mk) * 0.5) / (2 * Double.pi) + 0.5) * petals
                let ks = Int(q.rounded(.down))
                let f = q - Double(ks)
                let edge = min(f, 1 - f) * (2 * Double.pi / petals) * rr
                let inner = rr < 0.40
                p.dLead = min(min(edge, abs(rr - 0.40)), min(rr - 0.19, ringIn - rr)) * hw
                p.dJoint = max(edge, min(abs(rr - 0.40), min(rr - 0.19, ringIn - rr))) * hw
                if alt {
                    p.jewel = inner ? (ks % 2 == 0 ? 3 : 2) : (ks % 2 == 0 ? 0 : 5)
                } else {
                    p.jewel = inner ? (ks % 2 == 0 ? 5 : 2) : (ks % 2 == 0 ? 1 : 3)
                }
                p.key = 3600 + mk * 40 + ks * 2 + (inner ? 1 : 0)
                if !inner {
                    // Grisaille foliage on the outer petals.
                    let vein = abs(sin(rr * 46 + phi * 2 + Double(ks)))
                    p.paint = 0.55 * (1 - smooth(0.05, 0.16, vein)) * smooth(0.42, 0.47, rr)
                }
            }
            return p
        }
        // A roundel in the arch head.
        let hcy = rt3 - 0.70
        let hdx = u, hdy = v - hcy
        let hr = (hdx * hdx + hdy * hdy).squareRoot()
        if v < rt3 && hr < 0.40 {
            let phi = atan2(hdy, hdx)
            let q = (phi / (2 * Double.pi) + 0.5) * 8
            let ks = Int(q.rounded(.down))
            let f = q - Double(ks)
            if hr < 0.15 {
                p.jewel = 3
                p.key = 4100
                p.dLead = (0.15 - hr) * hw
            } else {
                let edge = min(f, 1 - f) * (2 * Double.pi / 8) * hr
                p.jewel = ks % 2 == 0 ? 1 : 5
                p.key = 4101 + ks
                p.dLead = min(edge, min(hr - 0.15, 0.40 - hr)) * hw
                p.dJoint = max(edge, min(hr - 0.15, 0.40 - hr)) * hw
            }
            p.dLead = min(p.dLead, dInner)
            return p
        }
        // Ground: a diaper of ruby fillets with pearls at the crossings, blue mosaic between.
        let lp = alt ? 0.56 : 0.66
        let a = (u + v) * 0.70710678 / lp, b = (u - v) * 0.70710678 / lp
        let ra = a.rounded(), rb = b.rounded()
        let la = abs(a - ra) * lp, lb = abs(b - rb) * lp
        let fh = 0.05
        var dl: Double
        let toMed = count > 0 ? (rr - rm) : 1e9
        let toHead = v < rt3 + 0.2 ? hr - 0.40 : 1e9
        if la < 0.085 && lb < 0.085 {
            p.jewel = (Int(ra) + Int(rb)) % 2 == 0 ? 4 : 3
            p.key = 5000 + Int(ra) * 131 + Int(rb)
            dl = 0.085 - max(la, lb)
        } else if la < fh || lb < fh {
            p.jewel = alt ? 0 : 1
            let near = min(la, lb)
            p.key = la < fh ? 6000 + Int(ra) * 61 + Int(b.rounded(.down)) : 6500 + Int(rb) * 61 + Int(a.rounded(.down))
            dl = min(fh - near, max(la, lb) - 0.085)
            p.dJoint = max(fh - near, max(la, lb) - 0.085) * hw
        } else {
            let (id, e1, e2) = voronoi(u / 0.30, v / 0.30, w.salt + 21)
            let fil = min(la, lb) - fh
            p.key = id
            let hv = hash(id, 3, w.salt)
            p.jewel = alt ? (hv < 0.08 ? 3 : 1) : (hv < 0.07 ? 5 : 0)
            dl = min(e1 * 0.30, fil)
            p.dJoint = max(e2 * 0.30, min(e1 * 0.30, fil)) * hw
            if fil < e1 * 0.30 { p.dJoint = max(fil, e1 * 0.30) * hw }
        }
        p.dLead = min(min(dl * hw, dInner), min(toMed, toHead) * hw)
        return p
    }

    /// The rose: what lies under a point within its outer ring.
    @inline(__always) static func rosePane(_ w: Win, _ x: Double, _ y: Double, _ out: inout Bool, _ dGlass: inout Double) -> Pane {
        var p = Pane()
        let R = w.hw
        let wx = x + (noise(x / 8, y / 8, w.salt + 11) - 0.5) * 0.8
        let wy = y + (noise(x / 8 + 5.2, y / 8, w.salt + 12) - 0.5) * 0.8
        let dx = wx - w.cx, dy = wy - w.cy
        let rr = (dx * dx + dy * dy).squareRoot() / R
        let phi = atan2(dy, dx) + Double.pi / 2
        p.iron = min(abs(rr - 0.50), abs(rr - 0.235)) * R
        out = false
        if rr > 0.965 {
            out = true
            dGlass = (rr - 0.947) * R
            return p
        }
        if rr > 0.785 {
            // Plate tracery pierced by 24 roundels.
            let step = 2 * Double.pi / 24
            let k = (phi / step).rounded()
            let a = phi - k * step
            let px = rr * cos(a) - 0.875, py = rr * sin(a)
            let dr = (px * px + py * py).squareRoot()
            if dr >= 0.072 {
                out = true
                dGlass = min((dr - 0.072) * R, (rr - 0.785) * R + 2)
                return p
            }
            let ki = Int(k)
            if dr < 0.03 {
                p.jewel = 4
                p.key = 9000 + ki
                p.dLead = (0.03 - dr) * R
            } else {
                let q = (atan2(py, px) / (2 * Double.pi) + 0.5) * 4
                let ks = Int(q.rounded(.down))
                let f = q - Double(ks)
                let edge = min(f, 1 - f) * (Double.pi / 2) * dr
                p.jewel = (ki + ks) % 2 == 0 ? 0 : 1
                p.key = 9100 + ki * 8 + ks
                p.dLead = min(edge, min(dr - 0.03, 0.072 - dr)) * R
                p.dJoint = max(edge, min(dr - 0.03, 0.072 - dr)) * R
            }
            p.iron = 1e9
            return p
        }
        if rr > 0.735 || (rr > 0.19 && rr < 0.235) {
            out = true
            dGlass = rr > 0.5 ? min(rr - 0.735, 0.785 - rr) * R : min(rr - 0.19, 0.235 - rr) * R
            return p
        }
        if rr <= 0.19 {
            // The oculus.
            let q = (phi / (2 * Double.pi) + 0.5) * 8
            let ks = Int(q.rounded(.down))
            let f = q - Double(ks)
            if rr < 0.075 {
                p.jewel = 3
                p.key = 9500
                p.dLead = (0.075 - rr) * R
                p.paint = 0.7 * (1 - smooth(0.006, 0.014, abs(rr - 0.04 - 0.012 * sin(phi * 6))))
            } else {
                let edge = min(f, 1 - f) * (2 * Double.pi / 8) * rr
                let inner = rr < 0.135
                p.jewel = inner ? (ks % 2 == 0 ? 2 : 5) : (ks % 2 == 0 ? 1 : 0)
                p.key = 9600 + ks * 2 + (inner ? 1 : 0)
                p.dLead = min(min(edge, abs(rr - 0.135)), min(rr - 0.075, 0.19 - rr)) * R
                p.dJoint = max(edge, min(abs(rr - 0.135), min(rr - 0.075, 0.19 - rr))) * R
            }
            return p
        }
        // Twelve pointed petal lights between stone spokes.
        let step = Double.pi / 6
        let k = (phi / step).rounded()
        let d = phi - k * step
        let c = rr * sin(d), along = rr * cos(d)
        var hp = along * 0.26795 - 0.024
        if along > 0.60 { hp *= max(0, 1 - pow((along - 0.60) / 0.135, 2)).squareRoot() }
        if along < 0.27 { hp *= max(0, (along - 0.235) / 0.035).squareRoot() }
        let ac = abs(c)
        if ac >= hp || along > 0.735 {
            out = true
            dGlass = max(ac - hp, 0) * R + 0.5
            return p
        }
        let ki = Int(k) + 12
        let fil = 0.015
        if hp - ac < fil {
            let q = along / 0.055
            let ks = Int(q.rounded(.down))
            let f = q - Double(ks)
            let e = min(f, 1 - f) * 0.055
            p.jewel = ks % 2 == 0 ? 4 : 3
            p.key = 9800 + ki * 64 + ks * 2 + (c > 0 ? 1 : 0)
            p.dLead = min(e, min(hp - ac, fil - (hp - ac))) * R
            p.dJoint = max(e, min(hp - ac, fil - (hp - ac))) * R
            return p
        }
        let mr = ((along - 0.50) * (along - 0.50) + c * c).squareRoot()
        if mr < 0.052 {
            p.jewel = mr < 0.022 ? 4 : 3
            p.key = 9900 + ki * 2 + (mr < 0.022 ? 1 : 0)
            p.dLead = (mr < 0.022 ? 0.022 - mr : min(mr - 0.022, 0.052 - mr)) * R
            return p
        }
        let (id, e1, e2) = voronoi(along / 0.072 + Double(ki) * 7.3, c / 0.072, w.salt + 31)
        p.key = id
        p.jewel = ki % 2 == 0 ? 0 : 1
        if hash(id, 5, w.salt) < 0.08 { p.jewel = ki % 2 == 0 ? 5 : 3 }
        let toFil = hp - ac - fil
        p.dLead = min(min(e1 * 0.072, toFil), mr - 0.052) * R
        p.dJoint = max(e2 * 0.072, min(e1 * 0.072, toFil)) * R
        return p
    }

    /// Light through the glass and the lit surfaces at one point of a window.
    @inline(__always) static func sampleWindow(_ w: Win, _ x: Double, _ y: Double, aa: Double, jl: [Double], ju: [Double],
                                               sun: [Double], avg: [Double], wi: Int) -> Px {
        var o = Px()
        var pane: Pane
        var stone = false
        var dGlass = 0.0
        let s = sd(w, x, y)
        if w.kind == 1 {
            if s > 0 { return o }
            pane = rosePane(w, x, y, &stone, &dGlass)
        } else {
            if s > 0 { return o }
            pane = lancetPane(w, x, y, -s)
        }
        o.inside = 1
        let size = w.hw
        let wl = w.kind == 1 ? 0.45 + 0.0065 * size : 0.55 + 0.017 * size
        if stone {
            // Tracery: carved stone, dark but for a rim of light where it meets the glass.
            o.dGlass = dGlass
            let rim = exp(-dGlass / (0.018 * size)) * 0.55 + exp(-dGlass / (0.07 * size)) * 0.10
            let a = 0.034 + rim
            let ar = avg[wi * 3], ag = avg[wi * 3 + 1], ab = avg[wi * 3 + 2]
            let grain = 0.85 + 0.3 * noise(x / 3, y / 3, 77)
            o.sr = a * ar * grain * 0.9 + 0.0015
            o.sg = a * ag * grain * 0.9 + 0.0014
            o.sb = a * ab * grain * 0.9 + 0.0016
            return o
        }
        // The pane's glass: its own depth and sky, streaks, seeds, paint, leads.
        let hp1 = hash(pane.key, 1, w.salt), hp2 = hash(pane.key, 2, w.salt), hp3 = hash(pane.key, 3, w.salt)
        let depth = 0.72 + 0.62 * hp1
        let ang = hp3 * Double.pi
        let ca = cos(ang), sa = sin(ang)
        let along = (x * ca + y * sa) / 26, across = (-x * sa + y * ca) / 2.1
        let streak = noise(along, across, w.salt + 41)
        let mottle = noise(x / 11, y / 11, w.salt + 43)
        let thick = depth * (1.0 + 0.55 * (streak - 0.5) + 0.35 * (mottle - 0.5))
        let j = pane.jewel * 3
        var tr = exp(thick * jl[j]) * 0.94 + 0.018
        var tg = exp(thick * jl[j + 1]) * 0.94 + 0.018
        var tb = exp(thick * jl[j + 2]) * 0.94 + 0.018
        // A touch of a neighbouring colour in some panes (pot metal is never uniform).
        if hp2 > 0.78 {
            let m = (hp2 - 0.78) * 1.2
            let j2 = ((pane.jewel + 1) % 6) * 3
            tr += (ju[j2] - tr) * m * 0.35; tg += (ju[j2 + 1] - tg) * m * 0.35; tb += (ju[j2 + 2] - tb) * m * 0.35
        }
        // Sky behind the window: brighter up high, a blaze where the sun stands behind it.
        var sky: Double
        if w.kind == 1 {
            let dx = (x - w.cx) / w.hw, dy = (y - w.cy) / w.hw
            let rr = (dx * dx + dy * dy).squareRoot()
            let hx = dx - w.hotU, hy = dy - w.hotV
            sky = 1.25 - 0.45 * rr + 1.5 * exp(-(hx * hx + hy * hy) / 0.10)
        } else {
            let u = (x - w.cx) / w.hw, v = (y - w.top) / w.hw
            let vn = (y - w.top) / max(w.bottom - w.top, 1)
            let hx = u - w.hotU, hy = v - w.hotV
            sky = 0.95 + 0.85 * (1 - vn) * (1 - vn) + 1.25 * exp(-(hx * hx + hy * hy * 0.35) / 1.4)
            sky *= 0.72 + 0.28 * smooth(1.0, 0.82, vn)
        }
        sky *= w.power * (0.86 + 0.28 * hash(pane.key, 4, w.salt))
        var er = tr * sky * sun[0], eg = tg * sky * sun[1], eb = tb * sky * sun[2]
        // Darker by the leads (paint and thicker glass at the edges), grisaille, seeds.
        let lead = pane.dLead + (noise(x / 4.5, y / 4.5, w.salt + 51) - 0.5) * 0.7 * wl
        let edge = 0.42 + 0.58 * smooth(0, 0.08 * size + 2.5, lead - wl)
        let paint = 1 - pane.paint * 0.88
        let cell = 2.6
        let gx = (x / cell).rounded(.down), gy = (y / cell).rounded(.down)
        let hb = hash(Int(gx), Int(gy), w.salt + 61)
        var seed = 1.0
        if hb < 0.11 {
            let bx = (gx + 0.2 + 0.6 * hash(Int(gx), Int(gy), w.salt + 62)) * cell
            let by = (gy + 0.2 + 0.6 * hash(Int(gx), Int(gy), w.salt + 63)) * cell
            let br = 0.28 + 0.55 * hb / 0.11
            let dd = ((x - bx) * (x - bx) + (y - by) * (y - by)).squareRoot()
            if dd < br { seed = 1 + 0.9 * smooth(0.35 * br, br, dd) - 0.35 * (1 - smooth(0, 0.5 * br, dd)) }
        }
        let k = edge * paint * seed
        er *= k; eg *= k; eb *= k
        // Lead cames, solder at the joints, iron bars.
        let leadCov = 1 - smooth(wl - aa, wl + aa, lead)
        let jr = wl * 1.45
        let solder = pane.dJoint < 1e8 ? 1 - smooth(jr - aa, jr + aa, pane.dJoint) : 0
        let metal = max(leadCov, solder * leadCov.squareRoot())
        let ironW = wl * 1.9
        let ironCov = 1 - smooth(ironW - aa, ironW + aa, pane.iron)
        let glass = (1 - metal) * (1 - ironCov)
        o.er = er * glass; o.eg = eg * glass; o.eb = eb * glass
        // Lead: dark with a dull ridge; solder a little brighter; iron darkest. Lit by the glass.
        let ar = avg[wi * 3], ag = avg[wi * 3 + 1], ab = avg[wi * 3 + 2]
        let ridge = max(0, 1 - (lead / max(wl, 0.1)) * (lead / max(wl, 0.1)))
        let lv = 0.010 + 0.030 * ridge + 0.05 * solder
        let iv = 0.006 + 0.012 * max(0, 1 - pane.iron / ironW)
        let lm = metal * (1 - ironCov)
        o.sr = (lv * lm + iv * ironCov) * (0.5 + ar * 0.5)
        o.sg = (lv * lm + iv * ironCov) * (0.5 + ag * 0.5)
        o.sb = (lv * lm + iv * ironCov) * (0.5 + ab * 0.5)
        return o
    }

    // MARK: - Stone and floor

    @inline(__always) static func wallAlbedo(_ x: Double, _ y: Double, _ g: Geo, _ u: Double, _ st: [Double]) -> (Double, Double, Double) {
        let ch = 34 * u
        let ry = (y - g.top + (noise(x / 70, y / 50, 903) - 0.5) * 3 * u) / ch + 40
        let row = Int(ry.rounded(.down))
        let fy = ry - Double(row)
        let bl = ch * (1.7 + 0.9 * hash(row, 3, 901))
        let rx = (x + hash(row, 7, 901) * bl) / bl + 40
        let col = Int(rx.rounded(.down))
        let fx = rx - Double(col)
        let dj = min(min(fy, 1 - fy) * ch, min(fx, 1 - fx) * bl)
        let mortar = 0.42 + 0.58 * smooth(0.5, 1.8, dj)
        let tone = 0.74 + 0.4 * hash(col, row, 905)
        let grain = 0.86 + 0.28 * noise(x / 4, y / 4, 907)
        let stain = 0.78 + 0.44 * fbm(x / 80, y / 130, 909)
        let k = tone * grain * stain * mortar
        // Each block a little warmer or cooler.
        let warm = (hash(col, row, 911) - 0.5) * 0.12
        return (st[0] * k * (1 + warm), st[1] * k, st[2] * k * (1 - warm))
    }

    /// Light falling on the wall at (x, y): a little ambient, and the windows' own light.
    @inline(__always) static func wallLight(_ x: Double, _ y: Double, _ g: Geo, _ wins: [Win], _ avg: [Double],
                                            _ sun: [Double]) -> (Double, Double, Double) {
        let low = smooth(g.top, g.floorY, y)
        let amb = 0.0016 + 0.0045 * low
        var r = amb * (0.55 + 0.45 * sun[0]), gg = amb * (0.55 + 0.45 * sun[1]), b = amb * (0.62 + 0.38 * sun[2])
        for (i, w) in wins.enumerated() {
            let d = max(sd(w, x, y), 0)
            let s = w.hw
            let near = 1 / (1 + (d / (0.55 * s)) * (d / (0.55 * s)))
            let far = 1 / (1 + (d / (2.4 * s)) * (d / (2.4 * s)))
            var k = 0.16 * near + 0.012 * far
            let jw = jamb(w)
            if d < jw {
                let f = 1 - d / jw
                k += 0.42 * pow(f, 1.6)
                // The arris between jamb and wall catches a line of light.
                k += 0.10 * exp(-abs(d - jw) / 1.2)
            }
            // The glazing groove: a dark line where the glass sits in the stone.
            k *= 0.35 + 0.65 * smooth(0.6, 2.2, d)
            k *= w.power
            r += avg[i * 3] * k; gg += avg[i * 3 + 1] * k; b += avg[i * 3 + 2] * k
        }
        return (r, gg, b)
    }

    /// Bilinear lookup in a 3-channel float buffer (pixel centres at (i + 0.5) / scale).
    @inline(__always) static func bilinear(_ buf: UnsafePointer<Float>, _ w: Int, _ h: Int, _ px: Double, _ py: Double) -> (Double, Double, Double) {
        let fx = px - 0.5, fy = py - 0.5
        let x0f = fx.rounded(.down), y0f = fy.rounded(.down)
        let tx = fx - x0f, ty = fy - y0f
        let x0 = max(0, min(w - 1, Int(x0f))), x1 = max(0, min(w - 1, Int(x0f) + 1))
        let y0 = max(0, min(h - 1, Int(y0f))), y1 = max(0, min(h - 1, Int(y0f) + 1))
        let a = (y0 * w + x0) * 3, b = (y0 * w + x1) * 3, c = (y1 * w + x0) * 3, d = (y1 * w + x1) * 3
        let w00 = (1 - tx) * (1 - ty), w10 = tx * (1 - ty), w01 = (1 - tx) * ty, w11 = tx * ty
        return (Double(buf[a]) * w00 + Double(buf[b]) * w10 + Double(buf[c]) * w01 + Double(buf[d]) * w11,
                Double(buf[a + 1]) * w00 + Double(buf[b + 1]) * w10 + Double(buf[c + 1]) * w01 + Double(buf[d + 1]) * w11,
                Double(buf[a + 2]) * w00 + Double(buf[b + 2]) * w10 + Double(buf[c + 2]) * w01 + Double(buf[d + 2]) * w11)
    }

    /// Three box-blur passes (close to a Gaussian of sigma ~ radius) over a 3-channel buffer.
    static func blur(_ src: [Float], _ w: Int, _ h: Int, _ radius: Int) -> [Float] {
        guard radius > 0 else { return src }
        var a = src
        var b = [Float](repeating: 0, count: src.count)
        // Sums run in Double (as in Dart, whose Float32List only stores floats).
        let norm = 1 / Double(2 * radius + 1)
        for _ in 0..<3 {
            // Horizontal: a -> b.
            for y in 0..<h {
                let row = y * w
                for c in 0..<3 {
                    var acc = 0.0
                    for i in -radius...radius { acc += Double(a[(row + max(0, min(w - 1, i))) * 3 + c]) }
                    for x in 0..<w {
                        b[(row + x) * 3 + c] = Float(acc * norm)
                        let add = max(0, min(w - 1, x + radius + 1)), sub = max(0, min(w - 1, x - radius))
                        acc += Double(a[(row + add) * 3 + c]) - Double(a[(row + sub) * 3 + c])
                    }
                }
            }
            // Vertical: b -> a.
            for x in 0..<w {
                for c in 0..<3 {
                    var acc = 0.0
                    for i in -radius...radius { acc += Double(b[(max(0, min(h - 1, i)) * w + x) * 3 + c]) }
                    for y in 0..<h {
                        a[(y * w + x) * 3 + c] = Float(acc * norm)
                        let add = max(0, min(h - 1, y + radius + 1)), sub = max(0, min(h - 1, y - radius))
                        acc += Double(b[(add * w + x) * 3 + c]) - Double(b[(sub * w + x) * 3 + c])
                    }
                }
            }
        }
        return a
    }

    /// Film-like tone curve and sRGB encoding, indexed by the square root of radiance.
    static let lutSize = 4096
    static let lutMax = 3.2 // sqrt of the brightest radiance in the table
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
        let top = input.top
        let low = input.lowPower
        let g = geometry(W, H, top, input.textY)
        let wins = windows(W, H, top)
        let u = max(input.unit, 0.45)
        let sun = input.sun
        // Transmittance as logs (Beer-Lambert: thicker glass, deeper colour) and as is.
        var jl = [Double](repeating: 0, count: 18), ju = [Double](repeating: 0, count: 18)
        for i in 0..<18 {
            ju[i] = input.jewels[i]
            jl[i] = log(max(input.jewels[i], 0.002))
        }

        // 1. The windows' light at low resolution (2x2 supersampled), and each window's average.
        let es = low ? 0.35 : 0.5
        let ew = max(1, Int((W * es).rounded(.up))), eh = max(1, Int((H * es).rounded(.up)))
        var emit = [Float](repeating: 0, count: ew * eh * 3)
        var avg = [Double](repeating: 0, count: wins.count * 3)
        let zero = [Double](repeating: 0, count: wins.count * 3)
        for (wi, w) in wins.enumerated() {
            let (bx0, by0, bx1, by1) = box(w)
            let i0 = max(0, Int((bx0 * es).rounded(.down))), i1 = min(ew - 1, Int((bx1 * es).rounded(.up)))
            let j0 = max(0, Int((by0 * es).rounded(.down))), j1 = min(eh - 1, Int((by1 * es).rounded(.up)))
            guard i0 <= i1, j0 <= j1 else { continue }
            var sr = 0.0, sg = 0.0, sb = 0.0, n = 0.0
            for j in j0...j1 {
                for i in i0...i1 {
                    var r = 0.0, gg = 0.0, b = 0.0, inside = 0.0
                    for sy in 0..<2 {
                        for sx in 0..<2 {
                            let x = (Double(i) + 0.25 + 0.5 * Double(sx)) / es
                            let y = (Double(j) + 0.25 + 0.5 * Double(sy)) / es
                            let p = sampleWindow(w, x, y, aa: 0.5 / es, jl: jl, ju: ju, sun: sun, avg: zero, wi: wi)
                            r += p.er; gg += p.eg; b += p.eb; inside += p.inside
                        }
                    }
                    let o = (j * ew + i) * 3
                    emit[o] += Float(r * 0.25); emit[o + 1] += Float(gg * 0.25); emit[o + 2] += Float(b * 0.25)
                    sr += r; sg += gg; sb += b; n += inside
                }
            }
            let m = 1 / max(n, 1)
            avg[wi * 3] = sr * m; avg[wi * 3 + 1] = sg * m; avg[wi * 3 + 2] = sb * m
        }
        let px = es // points -> emission pixels
        let pen = blur(emit, ew, eh, max(1, Int((1.5 * u * px * 2).rounded())))
        let halo = blur(emit, ew, eh, max(1, Int((5 * u * px).rounded())))
        let glow = blur(emit, ew, eh, max(2, Int((22 * u * px).rounded())))
        let glare = blur(glow, ew, eh, max(3, Int((48 * u * px).rounded())))

        // 2. Shafts: light leaving each window point travels away from the sun's vanishing point; a
        // pixel sees the integral of it along its line of sight. Prefix sums along rays from the
        // vanishing point make that one lookup per pixel.
        let corners = [(0.0, 0.0), (W, 0.0), (0.0, H), (W, H)]
        var th0 = Double.infinity, th1 = -Double.infinity, rMax = 0.0
        for (cx, cy) in corners {
            let a = atan2(cy - g.spy, cx - g.spx)
            th0 = min(th0, a); th1 = max(th1, a)
            rMax = max(rMax, ((cx - g.spx) * (cx - g.spx) + (cy - g.spy) * (cy - g.spy)).squareRoot())
        }
        th0 -= 0.02; th1 += 0.02
        // Rays start where they enter the canvas: nothing shines before it.
        let nx = max(0, min(W, g.spx)), ny = max(0, min(H, g.spy))
        let rMin = max(0, ((nx - g.spx) * (nx - g.spx) + (ny - g.spy) * (ny - g.spy)).squareRoot() - 4)
        let rStep = 1 / es
        let nr = max(2, Int(((rMax - rMin) / rStep).rounded(.up)) + 2)
        let nb = max(8, min(1400, Int(((th1 - th0) * rMax / (1.6 / es)).rounded(.up))))
        var prefix = [Float](repeating: 0, count: nb * nr * 3)
        pen.withUnsafeBufferPointer { pb in
            let pp = pb.baseAddress!
            for bi in 0..<nb {
                let th = th0 + (Double(bi) + 0.5) / Double(nb) * (th1 - th0)
                let dx = cos(th), dy = sin(th)
                var ar = 0.0, ag = 0.0, ab = 0.0
                let base = bi * nr * 3
                for k in 1..<nr {
                    let r = rMin + (Double(k) - 0.5) * rStep
                    let x = g.spx + dx * r, y = g.spy + dy * r
                    if x >= -2 && x <= W + 2 && y >= -2 && y <= H + 2 {
                        let (er, eg, eb) = bilinear(pp, ew, eh, x * es, y * es)
                        ar += er * rStep; ag += eg * rStep; ab += eb * rStep
                    }
                    prefix[base + k * 3] = Float(ar); prefix[base + k * 3 + 1] = Float(ag); prefix[base + k * 3 + 2] = Float(ab)
                }
            }
        }
        func cum(_ bi: Int, _ r: Double) -> (Double, Double, Double) {
            let q = max(0, min(Double(nr - 1) - 0.001, (r - rMin) / rStep))
            let k = Int(q.rounded(.down))
            let f = q - Double(k)
            let o = (bi * nr + k) * 3
            return (Double(prefix[o]) + Double(prefix[o + 3] - prefix[o]) * f,
                    Double(prefix[o + 1]) + Double(prefix[o + 4] - prefix[o + 1]) * f,
                    Double(prefix[o + 2]) + Double(prefix[o + 5] - prefix[o + 2]) * f)
        }
        let fs = low ? 0.2 : 0.25
        let fw = max(1, Int((W * fs).rounded(.up))), fh = max(1, Int((H * fs).rounded(.up)))
        var field = [Float](repeating: 0, count: fw * fh * 3)
        let shaftGain = 0.85
        for j in 0..<fh {
            for i in 0..<fw {
                let x = (Double(i) + 0.5) / fs, y = (Double(j) + 0.5) / fs
                let dx = x - g.spx, dy = y - g.spy
                let rho = (dx * dx + dy * dy).squareRoot()
                let th = atan2(dy, dx)
                var zs = 1.0
                if y > g.floorY { zs = min(1, max(zMin + 0.01, g.eye / ((y - g.horizon) / g.focal))) }
                let q = (th - th0) / (th1 - th0) * Double(nb) - 0.5
                let b0 = max(0, min(nb - 1, Int(q.rounded(.down)))), b1 = min(nb - 1, b0 + 1)
                let bf = max(0, min(1, q - Double(b0)))
                let (a0r, a0g, a0b) = cum(b0, rho * zs), (z0r, z0g, z0b) = cum(b0, rho * zMin)
                let (a1r, a1g, a1b) = cum(b1, rho * zs), (z1r, z1g, z1b) = cum(b1, rho * zMin)
                var sr = ((a0r - z0r) * (1 - bf) + (a1r - z1r) * bf) / rho
                var sg = ((a0g - z0g) * (1 - bf) + (a1g - z1g) * bf) / rho
                var sb = ((a0b - z0b) * (1 - bf) + (a1b - z1b) * bf) / rho
                // Dust: denser in streaks along the rays and low in the nave.
                let haze = 0.45 + 0.9 * fbm(th * 260, rho / 150, 1201) * (0.75 + 0.5 * smooth(g.top, g.floorY, y))
                let k = shaftGain * haze
                sr *= k; sg *= k; sb *= k
                let o = (j * fw + i) * 3
                field[o] = Float(sr); field[o + 1] = Float(sg); field[o + 2] = Float(sb)
            }
        }

        // 3. The nave at low resolution: stone, floor, pools, reflections and halation.
        let bs = low ? 0.35 : 0.5
        let bw = max(1, Int((W * bs).rounded(.up))), bh = max(1, Int((H * bs).rounded(.up)))
        var bg = [Float](repeating: 0, count: bw * bh * 3)
        pen.withUnsafeBufferPointer { penB in
            glow.withUnsafeBufferPointer { glowB in
                glare.withUnsafeBufferPointer { glareB in
                    halo.withUnsafeBufferPointer { haloB in
                        for j in 0..<bh {
                            for i in 0..<bw {
                                let x = (Double(i) + 0.5) / bs, y = (Double(j) + 0.5) / bs
                                let (r, gg, b) = naveRadiance(x, y, g, wins, avg, sun, input.stone, u,
                                                              penB.baseAddress!, haloB.baseAddress!, glowB.baseAddress!,
                                                              glareB.baseAddress!, ew, eh, es)
                                let o = (j * bw + i) * 3
                                bg[o] = Float(r); bg[o + 1] = Float(gg); bg[o + 2] = Float(b)
                            }
                        }
                    }
                }
            }
        }

        // 4. The plate: the nave upsampled, the windows and their surrounds at full resolution.
        let ps = low ? 1.0 : min(1.5, 2048 / max(W, H))
        let pw = max(1, Int((W * ps).rounded())), ph = max(1, Int((H * ps).rounded()))
        var plate = [UInt8](repeating: 255, count: pw * ph * 4)
        let aa = 0.55 / ps
        var boxes: [(Int, Int, Int, Int)] = []
        for w in wins {
            let (bx0, by0, bx1, by1) = box(w)
            boxes.append((max(0, Int((bx0 * ps).rounded(.down))), max(0, Int((by0 * ps).rounded(.down))),
                          min(pw - 1, Int((bx1 * ps).rounded(.up))), min(ph - 1, Int((by1 * ps).rounded(.up)))))
        }
        bg.withUnsafeBufferPointer { bgB in
            pen.withUnsafeBufferPointer { penB in
                glow.withUnsafeBufferPointer { glowB in
                    glare.withUnsafeBufferPointer { glareB in
                        halo.withUnsafeBufferPointer { haloB in
                            for j in 0..<ph {
                                let y = (Double(j) + 0.5) / ps
                                for i in 0..<pw {
                                    let x = (Double(i) + 0.5) / ps
                                    var (r, gg, b) = bilinear(bgB.baseAddress!, bw, bh, x * bs, y * bs)
                                    for (wi, w) in wins.enumerated() {
                                        let bx = boxes[wi]
                                        guard i >= bx.0 && i <= bx.2 && j >= bx.1 && j <= bx.3 else { continue }
                                        let s = sd(w, x, y)
                                        let jw = jamb(w) + 2.5
                                        guard s < jw else { continue }
                                        var cr: Double, cg: Double, cb: Double
                                        let p = sampleWindow(w, x, y, aa: aa, jl: jl, ju: ju, sun: sun, avg: avg, wi: wi)
                                        let (hr, hg, hb) = bilinear(haloB.baseAddress!, ew, eh, x * es, y * es)
                                        let (gr, gl, gb) = bilinear(glowB.baseAddress!, ew, eh, x * es, y * es)
                                        let (lr, lg, lb) = bilinear(glareB.baseAddress!, ew, eh, x * es, y * es)
                                        let shade = naveShade(x, y, g)
                                        if p.inside > 0 {
                                            cr = (p.er + p.sr + hr * 0.20 + gr * 0.10 + lr * 0.05) * shade
                                            cg = (p.eg + p.sg + hg * 0.20 + gl * 0.10 + lg * 0.05) * shade
                                            cb = (p.eb + p.sb + hb * 0.20 + gb * 0.10 + lb * 0.05) * shade
                                        } else {
                                            (cr, cg, cb) = naveRadiance(x, y, g, wins, avg, sun, input.stone, u,
                                                                        penB.baseAddress!, haloB.baseAddress!, glowB.baseAddress!,
                                                                        glareB.baseAddress!, ew, eh, es)
                                        }
                                        let t = 1 - smooth(jw - 2.5, jw, s)
                                        r += (cr - r) * t; gg += (cg - gg) * t; b += (cb - b) * t
                                    }
                                    let d = hash(i, j, 1301) - 0.5
                                    let o = (j * pw + i) * 4
                                    plate[o] = encode(r, d); plate[o + 1] = encode(gg, d); plate[o + 2] = encode(b, d)
                                }
                            }
                        }
                    }
                }
            }
        }

        // 5. The shafts as their own layer (added by the stage), darker behind the lyrics.
        var shaft = [UInt8](repeating: 255, count: fw * fh * 4)
        for j in 0..<fh {
            for i in 0..<fw {
                let x = (Double(i) + 0.5) / fs, y = (Double(j) + 0.5) / fs
                let k = naveShade(x, y, g)
                let o = (j * fw + i) * 3
                let d = hash(i, j, 1303) - 0.5
                let q = (j * fw + i) * 4
                shaft[q] = encode(Double(field[o]) * k, d)
                shaft[q + 1] = encode(Double(field[o + 1]) * k, d)
                shaft[q + 2] = encode(Double(field[o + 2]) * k, d)
            }
        }
        return Output(plate: plate, plateW: pw, plateH: ph, shaft: shaft, field: field, fieldW: fw, fieldH: fh, fieldScale: fs)
    }

    /// Deep shadow in the middle of the nave (behind the lyrics) and a lens vignette.
    @inline(__always) static func naveShade(_ x: Double, _ y: Double, _ g: Geo) -> Double {
        let dx = (x - g.cx) / (g.W * 0.36), dy = (y - g.textY) / (g.h * 0.20)
        let deep = 1 - 0.55 * exp(-(dx * dx + dy * dy))
        let vx = (x - g.cx) / (g.W * 0.5), vy = (y - (g.top + g.h * 0.5)) / (g.h * 0.5)
        let vr = (vx * vx * 0.8 + vy * vy * 0.6).squareRoot()
        return deep * (1 - 0.55 * smooth(0.55, 1.45, vr))
    }

    /// The nave's radiance at a point that is not a window: wall or floor, halation included.
    @inline(__always) static func naveRadiance(_ x: Double, _ y: Double, _ g: Geo, _ wins: [Win], _ avg: [Double], _ sun: [Double],
                                               _ stone: [Double], _ u: Double,
                                               _ pen: UnsafePointer<Float>, _ halo: UnsafePointer<Float>, _ glow: UnsafePointer<Float>,
                                               _ glare: UnsafePointer<Float>, _ ew: Int, _ eh: Int, _ es: Double) -> (Double, Double, Double) {
        var r: Double, gg: Double, b: Double
        if y < g.floorY {
            let (ar, ag, ab) = wallAlbedo(x, y, g, u, stone)
            let (lr, lg, lb) = wallLight(x, y, g, wins, avg, sun)
            r = ar * lr; gg = ag * lg; b = ab * lb
        } else {
            // Floor slabs in perspective, lit by the pools the shafts cast, mirroring the windows.
            let zs = g.eye / max((y - g.horizon) / g.focal, 1e-4)
            let X = (x - g.cx) / g.focal * zs
            let qz = zs / 0.075
            let sz = qz.rounded(.down)
            let qx = X / 0.11 + hash(Int(sz), 1, 1401) * 0.5
            let sx = qx.rounded(.down)
            let fz = qz - sz, fx = qx - sx
            let jz = min(fz, 1 - fz) * 0.075 * g.focal * g.eye / (zs * zs)
            let jx = min(fx, 1 - fx) * 0.11 * g.focal / zs
            let joint = 0.35 + 0.65 * smooth(0.4, 1.6, min(jz, jx))
            let tone = (0.72 + 0.4 * hash(Int(sx), Int(sz), 1403)) * (0.85 + 0.3 * noise(X * 60, zs * 60, 1405)) * joint
            let alb = 0.75 * tone
            // The pool: the window point that lights this slab, by the sun's direction.
            let wx = g.spx + zs * (x - g.spx), wy = g.spy + zs * (y - g.spy)
            let (pr, pg, pb) = bilinear(pen, ew, eh, wx * es, wy * es)
            let pool = 0.55 * g.ly
            // Ambient bounce near the wall.
            var lr = 0.006, lg = 0.0056, lb = 0.0052
            for (i, w) in wins.enumerated() {
                let dx = (x - w.cx) / (w.hw * 5), dz = (y - g.floorY) / (g.h * 0.12)
                let k = 0.05 * w.power / (1 + dx * dx + dz * dz)
                lr += avg[i * 3] * k; lg += avg[i * 3 + 1] * k; lb += avg[i * 3 + 2] * k
            }
            r = stone[0] * alb * (lr + pr * pool)
            gg = stone[1] * alb * (lg + pg * pool)
            b = stone[2] * alb * (lb + pb * pool)
            // Polished stone mirrors the windows faintly.
            let my = 2 * g.floorY - y
            let (mr, mg, mb) = bilinear(glow, ew, eh, x * es, my * es)
            let fres = 0.06 + 0.10 * smooth(g.floorY, g.H, y)
            r += mr * fres; gg += mg * fres; b += mb * fres
        }
        let (hr, hg, hb) = bilinear(halo, ew, eh, x * es, y * es)
        let (gr, gl, gb) = bilinear(glow, ew, eh, x * es, y * es)
        let (lr, lg, lb) = bilinear(glare, ew, eh, x * es, y * es)
        let shade = naveShade(x, y, g)
        return ((r + hr * 0.20 + gr * 0.10 + lr * 0.05) * shade,
                (gg + hg * 0.20 + gl * 0.10 + lg * 0.05) * shade,
                (b + hb * 0.20 + gb * 0.10 + lb * 0.05) * shade)
    }

    /// Black with alpha (premultiplied) to a CGImage.
    static func alphaImage(_ px: [UInt8], _ w: Int, _ h: Int) -> CGImage? {
        guard w > 0, h > 0, px.count == w * h * 4, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(px) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// RGBA bytes (opaque) to a CGImage.
    static func image(_ px: [UInt8], _ w: Int, _ h: Int) -> CGImage? {
        guard w > 0, h > 0, px.count == w * h * 4, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(px) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
