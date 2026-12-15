import Foundation

/// Perceptual OKLab colour, kept in step with BeatBorder/Sources/ColorScience.swift so both apps
/// derive the same album palette colours. Display P3 is used during analysis and shaping, then
/// mapped to sRGB for LyricScreen's RGBA renderer.
struct OKLab: Equatable, Sendable {
    enum Gamut { case srgb, displayP3 }

    var L: Float, a: Float, b: Float

    init(L: Float, a: Float, b: Float) { self.L = L; self.a = a; self.b = b }

    /// From gamma-encoded Display P3 (the sRGB transfer function).
    init(displayP3 c: SIMD3<Float>) {
        self.init(linearP3: SIMD3(OKLab.linear(c.x), OKLab.linear(c.y), OKLab.linear(c.z)))
    }

    /// From linear Display P3 (unclamped, supports wide-gamut values).
    init(linearP3 c: SIMD3<Float>) {
        let l = cbrtf(max(0.4813873939 * c.x + 0.4621125371 * c.y + 0.0565000705 * c.z, 0))
        let m = cbrtf(max(0.2288225632 * c.x + 0.6532215125 * c.y + 0.1179559252 * c.z, 0))
        let s = cbrtf(max(0.0839493105 * c.x + 0.2241824719 * c.y + 0.6918682323 * c.z, 0))
        L = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        b = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
    }

    var linearRGB: SIMD3<Float> {
        let l = L + 0.3963377774 * a + 0.2158037573 * b
        let m = L - 0.1055613458 * a - 0.0638541728 * b
        let s = L - 0.0894841775 * a - 1.2914855480 * b
        let l3 = l * l * l, m3 = m * m * m, s3 = s * s * s
        return SIMD3(4.0767416621 * l3 - 3.3077115913 * m3 + 0.2309699292 * s3,
                     -1.2684380046 * l3 + 2.6097574011 * m3 - 0.3413193965 * s3,
                     -0.0041960863 * l3 - 0.7034186147 * m3 + 1.7076147010 * s3)
    }

    var linearP3: SIMD3<Float> {
        let l = L + 0.3963377774 * a + 0.2158037573 * b
        let m = L - 0.1055613458 * a - 0.0638541728 * b
        let s = L - 0.0894841775 * a - 1.2914855480 * b
        let l3 = l * l * l, m3 = m * m * m, s3 = s * s * s
        return SIMD3(3.1275980365 * l3 - 2.2569789321 * m3 + 0.1293808914 * s3,
                     -1.0908951434 * l3 + 2.4132402457 * m3 - 0.3223450984 * s3,
                     -0.0260167007 * l3 - 0.5080943481 * m3 + 1.5341110270 * s3)
    }

    func inGamut(_ gamut: Gamut) -> Bool {
        let c = gamut == .displayP3 ? linearP3 : linearRGB
        return c.x >= -0.0005 && c.y >= -0.0005 && c.z >= -0.0005
            && c.x <= 1.0005 && c.y <= 1.0005 && c.z <= 1.0005
    }

    /// Gamma-encoded sRGB, clamped.
    var srgb: SIMD3<Float> {
        let c = linearRGB
        return SIMD3(OKLab.gamma(c.x), OKLab.gamma(c.y), OKLab.gamma(c.z))
    }

    var chroma: Float { (a * a + b * b).squareRoot() }
    var hue: Float { atan2(b, a) }

    static func lch(_ L: Float, _ C: Float, _ h: Float) -> OKLab {
        OKLab(L: L, a: C * cos(h), b: C * sin(h))
    }

    /// The same lightness and hue with chroma reduced just enough to display in `gamut`.
    func gamutMapped(_ gamut: Gamut = .srgb) -> OKLab {
        if inGamut(gamut) { return self }
        var lo: Float = 0, hi = chroma
        let h = hue
        for _ in 0..<18 {
            let mid = (lo + hi) / 2
            if OKLab.lch(L, mid, h).inGamut(gamut) { lo = mid } else { hi = mid }
        }
        return OKLab.lch(L, lo, h)
    }

    static func maxChroma(L: Float, h: Float, gamut: Gamut = .srgb) -> Float {
        var lo: Float = 0, hi: Float = gamut == .displayP3 ? 0.5 : 0.4
        for _ in 0..<16 {
            let mid = (lo + hi) / 2
            if lch(L, mid, h).inGamut(gamut) { lo = mid } else { hi = mid }
        }
        return lo
    }

    func distance(_ o: OKLab) -> Float {
        let dl = L - o.L, da = a - o.a, db = b - o.b
        return (dl * dl + da * da + db * db).squareRoot()
    }

    /// Perceptual blend; hue travels the short way round and chroma stays steady.
    func mix(_ o: OKLab, _ t: Float) -> OKLab {
        let c0 = chroma, c1 = o.chroma
        if c0 < 0.02 || c1 < 0.02 {
            return OKLab(L: L + (o.L - L) * t, a: a + (o.a - a) * t, b: b + (o.b - b) * t)
        }
        var dh = o.hue - hue
        if dh > .pi { dh -= 2 * .pi } else if dh < -.pi { dh += 2 * .pi }
        return OKLab.lch(L + (o.L - L) * t, c0 + (c1 - c0) * t, hue + dh * t)
    }

    static func linear(_ x: Float) -> Float { x <= 0.04045 ? x / 12.92 : powf((x + 0.055) / 1.055, 2.4) }

    static func gamma(_ x: Float) -> Float {
        let c = min(max(x, 0), 1)
        return c <= 0.0031308 ? 12.92 * c : 1.055 * powf(c, 1 / 2.4) - 0.055
    }
}

/// Smallest angle between two hues (radians, 0...pi).
func hueGap(_ a: Float, _ b: Float) -> Float {
    var d = abs(a - b).truncatingRemainder(dividingBy: 2 * .pi)
    if d > .pi { d = 2 * .pi - d }
    return d
}
