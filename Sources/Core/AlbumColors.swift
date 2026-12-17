import AppKit
import ImageIO

struct AlbumBackground: Hashable, Sendable {
    let shadow: RGBA
    let surface: RGBA
    let light: RGBA
}

/// Matches BeatBorder's Color match setting when lyrics follow the album cover.
enum ColorMatch: String, CaseIterable, Identifiable, Sendable {
    case trueMatch, vibrant, trueNeutrals, manual

    var id: String { rawValue }

    var title: String {
        switch self {
        case .trueMatch: return "True Match"
        case .vibrant: return "Vibrant"
        case .trueNeutrals: return "True Whites & Blacks"
        case .manual: return "Manual"
        }
    }

    var shortTitle: String {
        switch self {
        case .trueMatch: return "True Match"
        case .vibrant: return "Vibrant"
        case .trueNeutrals: return "True B&W"
        case .manual: return "Manual"
        }
    }

    var detail: String {
        switch self {
        case .trueMatch: return "Faithful album colors like BeatBorder's True Match, lifted for readable lyrics."
        case .vibrant: return "Vivid color boost like BeatBorder's Vibrant, lifted for readable lyrics."
        case .trueNeutrals: return "True Whites & Blacks: keeps album whites and blacks pure while preserving vivid colors."
        case .manual: return "Use your own lyric, highlight and secondary colors in every style. They are remembered with this mode."
        }
    }
}

/// Lyric colors taken from album art. Uses BeatBorder's Display P3 OKLab analysis and True Match /
/// Vibrant shaping, so the lyrics and the BeatBorder rim show the same album colors. Both modes
/// keep BeatBorder's hues and lift dark highlight and secondary colours to a readable contrast
/// against the lyric backdrop.
enum AlbumColors {
    struct Palette: Sendable {
        let lyrics: LyricColors
        let background: AlbumBackground
    }

    /// Both BeatBorder modes are built from one analysis, so changing Color match is instant.
    struct Palettes: Sendable {
        let trueMatch: Palette
        let vibrant: Palette
        let trueNeutrals: Palette

        subscript(match: ColorMatch) -> Palette {
            switch match {
            case .trueMatch: return trueMatch
            case .vibrant: return vibrant
            case .trueNeutrals: return trueNeutrals
            case .manual: return vibrant
            }
        }
    }

    private struct Region: Equatable {
        var lab: OKLab
        var share: Float
        var isWhite = false
    }

    private static let fallback: Palette = {
        let level = 0.20 + 0.19 * 0.5
        let background = AlbumBackground(shadow: RGBA(0.05, 0.05, 0.05),
                                         surface: RGBA(level, level, level),
                                         light: RGBA(level + 0.13, level + 0.13, level + 0.13))
        let lyrics = LyricColors(text: RGBA(0.94, 0.95, 1.0), highlight: RGBA(0.72, 0.80, 1.0),
                                 secondary: RGBA(0.86, 0.88, 0.95, 0.55))
        return Palette(lyrics: lyrics, background: background)
    }()

    // MARK: Public API

    static func palettes(from image: NSImage) -> Palettes? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return palettes(from: cg)
    }

    /// From encoded image data (thread-safe; ImageIO decodes straight to a thumbnail).
    static func palettes(from data: Data) -> Palettes? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        // Same sampling size as BeatBorder's analyse: native up to 640 px, 512 px max side above.
        var maxPixel = 640
        if let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
           let w = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
           let h = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
           max(w, h) > 640 {
            maxPixel = 512
        }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceThumbnailMaxPixelSize: maxPixel,
                                     kCGImageSourceShouldCacheImmediately: true]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
                ?? CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        return palettes(from: cg)
    }

    static func palettes(from cg: CGImage) -> Palettes? {
        let regions = analyse(cg)
        guard !regions.isEmpty else {
            return Palettes(trueMatch: fallback, vibrant: fallback, trueNeutrals: fallback)
        }
        // Like BeatBorder's accent option for white covers, drop dominant whites for True Match when
        // real accent colours are present so the palette stays colourful and legible.
        let trueRegions = accentRegions(for: lights(from: regions, style: .trueMatch))
        let trueMatch = palette(from: trueRegions, match: .trueMatch)
        let vibrant = palette(from: lights(from: regions, style: .vibrant), match: .vibrant)
        let trueNeutrals = palette(from: lights(from: regions, style: .trueNeutrals), match: .trueNeutrals)
        return Palettes(trueMatch: trueMatch, vibrant: vibrant, trueNeutrals: trueNeutrals)
    }

    /// Manual Color match: the chosen lyric colors plus a matching backdrop derived from them.
    /// A dark text color gets a light tinted backdrop; a light text color gets a dark one.
    static func manual(text: RGBA, highlight: RGBA, secondary: RGBA) -> Palette {
        func luminance(_ c: RGBA) -> Double {
            func linear(_ x: Double) -> Double { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(min(max(c.r, 0), 1)) + 0.7152 * linear(min(max(c.g, 0), 1)) + 0.0722 * linear(min(max(c.b, 0), 1))
        }
        let lightBackdrop = luminance(text) < 0.45
        let base = lightBackdrop ? RGBA(1, 1, 1) : RGBA(0.045, 0.05, 0.065)
        let shadow = base.mix(highlight, lightBackdrop ? 0.10 : 0.06)
        let surface = base.mix(highlight, lightBackdrop ? 0.18 : 0.18)
        let light = surface.mix(secondary, 0.22).mix(highlight, lightBackdrop ? 0.22 : 0.32)
        let background = AlbumBackground(shadow: shadow, surface: surface, light: light)
        return Palette(lyrics: LyricColors(text: text, highlight: highlight, secondary: secondary), background: background)
    }

    /// Legacy helpers used by tools/clocksim: vibrant is the closest match to the old vivid colours.
    static func colors(from data: Data) -> LyricColors? { palettes(from: data)?.vibrant.lyrics }
    static func colors(from image: NSImage) -> LyricColors? { palettes(from: image)?.vibrant.lyrics }

    // MARK: Dense wide-gamut analysis (same as BeatBorder/Sources/Palette.swift)

    private static func analyse(_ cg: CGImage) -> [Region] {
        let srcW = max(cg.width, 1), srcH = max(cg.height, 1)
        let maxSrc = max(srcW, srcH)
        let width: Int
        let height: Int
        if maxSrc <= 640 {
            width = srcW
            height = srcH
        } else {
            let scale = 512.0 / Double(maxSrc)
            width = max(1, Int((Double(srcW) * scale).rounded()))
            height = max(1, Int((Double(srcH) * scale).rounded()))
        }

        let count = width * height
        var px = [Float](repeating: 0, count: count * 4)
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
            | CGBitmapInfo.floatComponents.rawValue
            | CGImageByteOrderInfo.order32Host.rawValue
        guard let space = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3),
              let ctx = CGContext(data: &px, width: width, height: height, bitsPerComponent: 32,
                                  bytesPerRow: width * 16, space: space, bitmapInfo: bitmapInfo) else { return [] }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))

        // Accumulate pixels into 32×32×32 OKLab micro-cells preserving exact weighted sums.
        let bins = 32
        var grid = [SIMD3<Float>](repeating: .zero, count: bins * bins * bins)
        var weights = [Float](repeating: 0, count: bins * bins * bins)
        var occupied: [Int] = []
        occupied.reserveCapacity(4096)

        px.withUnsafeBufferPointer { buf in
            for idx in 0..<count {
                let off = idx * 4
                let a = buf[off + 3]
                guard a > 0.05 else { continue }
                let invA = 1 / a
                let c = SIMD3(buf[off] * invA, buf[off + 1] * invA, buf[off + 2] * invA)
                let lab = OKLab(linearP3: c)
                guard lab.L.isFinite, lab.a.isFinite, lab.b.isFinite else { continue }
                let qL = min(max(Int(lab.L / 1.05 * Float(bins)), 0), bins - 1)
                let qA = min(max(Int((lab.a + 0.45) / 0.90 * Float(bins)), 0), bins - 1)
                let qB = min(max(Int((lab.b + 0.45) / 0.90 * Float(bins)), 0), bins - 1)
                let key = (qL << 10) | (qA << 5) | qB
                if weights[key] == 0 { occupied.append(key) }
                grid[key] += SIMD3(lab.L, lab.a, lab.b) * a
                weights[key] += a
            }
        }

        guard !occupied.isEmpty else { return [] }
        var points: [(OKLab, Float)] = []
        points.reserveCapacity(occupied.count)
        var total: Float = 0
        var mean = SIMD3<Float>.zero
        for key in occupied {
            let w = weights[key]
            let m = grid[key] / w
            points.append((OKLab(L: m.x, a: m.y, b: m.z), w))
            mean += grid[key]
            total += w
        }
        guard total > 16 else { return [] }
        mean /= total

        // Deterministic k-means++ seeding (k = 24) preserves small vibrant accents and subtle shades.
        let k = min(24, points.count)
        var centres: [OKLab] = [OKLab(L: mean.x, a: mean.y, b: mean.z)]
        var nearest = points.map { $0.0.distance(centres[0]) }
        while centres.count < k {
            var best = 0
            var bestScore: Float = -1
            for i in points.indices {
                let s = nearest[i] * nearest[i] * points[i].1
                if s > bestScore { bestScore = s; best = i }
            }
            guard bestScore > 1e-6 else { break }
            let chosen = points[best].0
            centres.append(chosen)
            for i in points.indices { nearest[i] = min(nearest[i], points[i].0.distance(chosen)) }
        }

        var assign = [Int](repeating: 0, count: points.count)
        for _ in 0..<14 {
            var sums = [SIMD3<Float>](repeating: .zero, count: centres.count)
            var weightsByCentre = [Float](repeating: 0, count: centres.count)
            for (i, (p, w)) in points.enumerated() {
                var bi = 0
                var bd = Float.infinity
                for (j, c) in centres.enumerated() {
                    let d = p.distance(c)
                    if d < bd { bd = d; bi = j }
                }
                assign[i] = bi
                sums[bi] += SIMD3(p.L, p.a, p.b) * w
                weightsByCentre[bi] += w
            }
            for j in centres.indices where weightsByCentre[j] > 0 {
                let m = sums[j] / weightsByCentre[j]
                centres[j] = OKLab(L: m.x, a: m.y, b: m.z)
            }
        }

        var shares = [Float](repeating: 0, count: centres.count)
        for (i, (_, w)) in points.enumerated() { shares[assign[i]] += w }
        return centres.indices
            .filter { shares[$0] > 0 }
            .map { Region(lab: centres[$0], share: shares[$0] / total) }
            .sorted { $0.share > $1.share }
    }

    // MARK: Choosing and shaping light colours (same as BeatBorder)

    private static func lights(from regions: [Region], style: ColorMatch) -> [Region] {
        var families: [Region] = []
        for region in regions.sorted(by: { $0.share > $1.share }) where region.share > 0 {
            if let i = families.firstIndex(where: { family in
                if family.lab.chroma < 0.032 || region.lab.chroma < 0.032 {
                    return family.lab.chroma < 0.032 && region.lab.chroma < 0.032
                        && abs(family.lab.L - region.lab.L) < 0.14
                }
                return hueGap(family.lab.hue, region.lab.hue) < 0.22
                    && abs(family.lab.L - region.lab.L) < 0.22
            }) {
                let share = families[i].share + region.share
                families[i].lab = families[i].lab.mix(region.lab, region.share / share)
                families[i].share = share
            } else {
                families.append(region)
            }
        }
        families.sort { $0.share > $1.share }
        guard let main = families.first else { return [] }

        var picked = [main]
        for family in families.dropFirst() {
            if picked.count < 12, family.share >= 0.004 {
                picked.append(family)
            } else if let i = picked.indices.min(by: { picked[$0].lab.distance(family.lab) < picked[$1].lab.distance(family.lab) }) {
                picked[i].share += family.share
            }
        }

        let chromatic = picked.filter { $0.lab.chroma >= 0.035 }
        let chromaticShare = chromatic.reduce(Float(0)) { $0 + $1.share }
        let dominantChromatic = chromatic.max(by: { $0.share < $1.share })
        switch style {
        case .trueMatch:
            return shapeTrueMatch(picked: picked, chromaticShare: chromaticShare, dominantChromatic: dominantChromatic)
        case .vibrant:
            return shapeVibrant(picked: picked, chromatic: chromatic, chromaticShare: chromaticShare)
        case .trueNeutrals:
            return shapeTrueNeutrals(picked: picked, chromaticShare: chromaticShare, dominantChromatic: dominantChromatic)
        case .manual:
            return shapeTrueMatch(picked: picked, chromaticShare: chromaticShare, dominantChromatic: dominantChromatic)
        }
    }

    private static func shapeTrueMatch(picked: [Region], chromaticShare: Float, dominantChromatic: Region?) -> [Region] {
        var working = picked
        // Prevent large black/white borders from washing out the palette when the cover has colour.
        if chromaticShare >= 0.04 {
            let neutralShare = 1 - chromaticShare
            if neutralShare > 0.25 {
                let neutralScale: Float = 0.20 / neutralShare
                let colorScale: Float = 0.80 / chromaticShare
                for i in working.indices {
                    working[i].share *= working[i].lab.chroma < 0.035 ? neutralScale : colorScale
                }
            }
        }

        let total = max(working.reduce(Float(0)) { $0 + $1.share }, 1e-6)
        working = sortAroundHueWheel(working)

        return working.map { region in
            let share = region.share / total
            let c = region.lab
            let color: OKLab
            if c.chroma < 0.035 {
                // Tint neutrals in the dominant hue so effects avoid chalky white haze.
                if let tint = dominantChromatic, chromaticShare >= 0.04 {
                    let h = tint.lab.hue
                    if c.L < 0.35 {
                        let L = max(0.22, min(0.34, 0.18 + c.L * 0.42))
                        let C = min(OKLab.maxChroma(L: L, h: h, gamut: .displayP3), max(c.chroma, 0.045))
                        color = OKLab.lch(L, C, h).gamutMapped(.displayP3)
                    } else {
                        let L = min(0.52, max(0.32, c.L * 0.56))
                        let C = min(OKLab.maxChroma(L: L, h: h, gamut: .displayP3), max(c.chroma, 0.055))
                        color = OKLab.lch(L, C, h).gamutMapped(.displayP3)
                    }
                } else {
                    // Truly monochrome artwork: clean cool slate instead of stark white glare.
                    let L = max(0.26, min(0.56, 0.22 + c.L * 0.38))
                    color = OKLab.lch(L, max(c.chroma, 0.035), 4.25).gamutMapped(.displayP3)
                }
            } else {
                let h = c.hue
                var L = c.L
                if L < 0.30 { L = 0.24 + (L / 0.30) * 0.10 }
                if L > 0.78 { L = 0.78 - (L - 0.78) * 0.40 }
                let room = OKLab.maxChroma(L: L, h: h, gamut: .displayP3)
                let C = min(room, max(c.chroma * 1.12, c.chroma))
                color = OKLab.lch(L, C, h).gamutMapped(.displayP3)
            }
            return Region(lab: color, share: share, isWhite: c.L >= 0.80 && c.chroma < 0.045)
        }
    }

    /// Keeps true album whites and blacks pure, while coloured regions use the same faithful
    /// True Match shaping. Unlike True Match, neutral regions are not down-weighted away: a
    /// mostly white or mostly black cover should read as true white or true black.
    private static func shapeTrueNeutrals(picked: [Region], chromaticShare: Float, dominantChromatic: Region?) -> [Region] {
        let total = max(picked.reduce(Float(0)) { $0 + $1.share }, 1e-6)
        let shaped = picked.map { region -> Region in
            let share = region.share / total
            let c = region.lab
            if isSourcePureWhite(c) {
                return Region(lab: OKLab(L: 1, a: 0, b: 0), share: share, isWhite: true)
            }
            if isSourcePureBlack(c) {
                return Region(lab: OKLab(L: 0, a: 0, b: 0), share: share)
            }
            let color: OKLab
            if c.chroma < 0.035 {
                if let tint = dominantChromatic, chromaticShare >= 0.04 {
                    let h = tint.lab.hue
                    if c.L < 0.35 {
                        let L = max(0.22, min(0.34, 0.18 + c.L * 0.42))
                        let C = min(OKLab.maxChroma(L: L, h: h, gamut: .displayP3), max(c.chroma, 0.045))
                        color = OKLab.lch(L, C, h).gamutMapped(.displayP3)
                    } else {
                        let L = min(0.52, max(0.32, c.L * 0.56))
                        let C = min(OKLab.maxChroma(L: L, h: h, gamut: .displayP3), max(c.chroma, 0.055))
                        color = OKLab.lch(L, C, h).gamutMapped(.displayP3)
                    }
                } else {
                    let L = max(0.26, min(0.56, 0.22 + c.L * 0.38))
                    color = OKLab.lch(L, max(c.chroma, 0.035), 4.25).gamutMapped(.displayP3)
                }
            } else {
                let h = c.hue
                var L = c.L
                if L < 0.30 { L = 0.24 + (L / 0.30) * 0.10 }
                if L > 0.78 { L = 0.78 - (L - 0.78) * 0.40 }
                let room = OKLab.maxChroma(L: L, h: h, gamut: .displayP3)
                let C = min(room, max(c.chroma * 1.12, c.chroma))
                color = OKLab.lch(L, C, h).gamutMapped(.displayP3)
            }
            return Region(lab: color, share: share, isWhite: c.L >= 0.80 && c.chroma < 0.045)
        }
        return sortAroundHueWheel(shaped)
    }

    private static func isSourcePureWhite(_ c: OKLab) -> Bool {
        c.L >= 0.982 && c.chroma <= 0.008
    }

    private static func isSourcePureBlack(_ c: OKLab) -> Bool {
        c.L <= 0.018 && c.chroma <= 0.008
    }

    private static func isExactWhite(_ c: OKLab) -> Bool {
        c.L >= 0.999 && c.chroma <= 0.002
    }

    private static func isExactBlack(_ c: OKLab) -> Bool {
        c.L <= 0.001 && c.chroma <= 0.002
    }

    /// BeatBorder's accent palette for mostly white covers (its "Use accent colors on white covers" option).
    private static func accentRegions(for regions: [Region]) -> [Region] {
        let whiteShare = regions.filter(\.isWhite).reduce(Float(0)) { $0 + $1.share }
        guard whiteShare >= 0.5 else { return regions }
        let accents = regions.filter { !$0.isWhite && $0.lab.chroma >= 0.05 }
        let total = accents.reduce(Float(0)) { $0 + $1.share }
        guard total >= 0.01 else { return regions }
        return accents.map { Region(lab: $0.lab, share: $0.share / total) }
    }

    private static func shapeVibrant(picked: [Region], chromatic: [Region], chromaticShare: Float) -> [Region] {
        var working: [Region]
        if chromaticShare >= 0.025, !chromatic.isEmpty {
            working = chromatic
        } else {
            working = picked.map { r in
                let L = max(0.42, min(0.68, 0.34 + r.lab.L * 0.38))
                let hue: Float = r.lab.L < 0.45 ? 4.55 : 3.95
                let C = min(OKLab.maxChroma(L: L, h: hue, gamut: .displayP3), 0.14)
                return Region(lab: OKLab.lch(L, C, hue).gamutMapped(.displayP3), share: r.share)
            }
        }

        working = working.map { Region(lab: $0.lab, share: powf(max($0.share, 1e-4), 0.65)) }
        let rawTotal = max(working.reduce(Float(0)) { $0 + $1.share }, 1e-6)
        working = working.map { Region(lab: $0.lab, share: $0.share / rawTotal) }
        working = sortAroundHueWheel(working)

        var shaped: [Region] = working.map { region in
            let c = region.lab
            if chromaticShare < 0.025 { return region }
            let h = c.hue
            let cusp = cuspLightness(h, gamut: .displayP3)
            let L = min(max(cusp + (c.L - cusp) * 0.22, 0.38), 0.78)
            let room = OKLab.maxChroma(L: L, h: h, gamut: .displayP3)
            let vivid = smoothstep(0.025, 0.12, c.chroma)
            let C = min(room, max(c.chroma * 1.9, room * (0.72 + 0.26 * vivid)))
            return Region(lab: OKLab.lch(L, C, h).gamutMapped(.displayP3), share: region.share)
        }

        // Single-hue cover: add a vivid harmonic companion so the palette stays colourful.
        if shaped.count == 1, let only = shaped.first {
            let h2 = only.lab.hue + 0.32
            let cusp2 = cuspLightness(h2, gamut: .displayP3)
            let L2 = min(max(cusp2, 0.42), 0.78)
            let C2 = OKLab.maxChroma(L: L2, h: h2, gamut: .displayP3) * 0.92
            shaped = [
                Region(lab: only.lab, share: 0.68),
                Region(lab: OKLab.lch(L2, C2, h2).gamutMapped(.displayP3), share: 0.32),
            ]
        }
        return shaped
    }

    private static func sortAroundHueWheel(_ regions: [Region]) -> [Region] {
        guard let main = regions.max(by: { $0.share < $1.share }) else { return regions }
        let rest = regions.filter { $0 != main }.sorted {
            angle(from: main.lab.hue, to: $0.lab.hue) < angle(from: main.lab.hue, to: $1.lab.hue)
        }
        return [main] + rest
    }

    private static func cuspLightness(_ h: Float, gamut: OKLab.Gamut) -> Float {
        var best: Float = 0.7, bestC: Float = 0
        var L: Float = 0.32
        while L <= 0.97 {
            let c = OKLab.maxChroma(L: L, h: h, gamut: gamut)
            if c > bestC { bestC = c; best = L }
            L += 0.02
        }
        return best
    }

    private static func angle(from a: Float, to b: Float) -> Float {
        var d = b - a
        while d < 0 { d += 2 * .pi }
        return d
    }

    private static func smoothstep(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
        let t = min(max((x - e0) / (e1 - e0), 0), 1)
        return t * t * (3 - 2 * t)
    }

    // MARK: Lyric colours from the shaped palette

    private static func palette(from regions: [Region], match: ColorMatch = .trueMatch) -> Palette {
        if match == .trueNeutrals { return trueNeutralPalette(from: regions) }
        // Manual palettes are built separately by manual(text:highlight:secondary:).
        _ = match
        guard let first = regions.first else { return fallback }
        let primary = first.lab
        let second = regions.count > 1 ? regions[1].lab : primary
        let accentBase: OKLab = regions.count > 1
            ? second
            : OKLab.lch(min(primary.L + 0.18, 0.86), primary.chroma * 0.85, primary.hue).gamutMapped(.srgb)
        let accent = regions.dropFirst().first(where: { $0.lab.chroma > primary.chroma + 0.015 })?.lab ?? accentBase

        let text = OKLab.lch(0.94, min(max(primary.chroma * 0.34, 0.012), 0.055), primary.hue).gamutMapped(.srgb)
        let shadow = OKLab.lch(0.075, min(primary.chroma * 0.30, 0.035), primary.hue).gamutMapped(.srgb)
        let surface = OKLab.lch(0.22, min(primary.chroma * 0.58, 0.085), primary.hue).gamutMapped(.srgb)
        let light = OKLab.lch(max(0.54, min(0.66, accent.L)), min(max(accent.chroma * 0.75, 0.035), 0.13), accent.hue).gamutMapped(.srgb)
        let background = AlbumBackground(shadow: toRGBA(shadow), surface: toRGBA(surface), light: toRGBA(light))

        // Both modes keep BeatBorder's hue, but lift dark colours just enough to read on the dark
        // lyric backdrop. Secondary is a softer tint and keeps its existing 62% opacity.
        let highlight = legible(primary, over: background.surface, minContrast: 4.5)
        let secondary = legible(second, over: background.surface, alpha: 0.62, minContrast: 4.5, chromaCap: 0.085)
        return Palette(
            lyrics: LyricColors(text: toRGBA(text), highlight: toRGBA(highlight), secondary: toRGBA(secondary, alpha: 0.62)),
            background: background
        )
    }

    /// True Whites & Blacks: a mostly white cover gets a clean pure-white backdrop with dark ink;
    /// a mostly black cover gets a pure-black backdrop with pure-white text. Colored regions keep
    /// their faithful album hue, and mixed covers choose light or dark from their dominant neutral.
    private static func trueNeutralPalette(from regions: [Region]) -> Palette {
        guard !regions.isEmpty else { return fallback }
        let whiteShare = regions.filter { isExactWhite($0.lab) }.reduce(Float(0)) { $0 + $1.share }
        let blackShare = regions.filter { isExactBlack($0.lab) }.reduce(Float(0)) { $0 + $1.share }
        var colors = regions.filter {
            !isExactWhite($0.lab) && !isExactBlack($0.lab) && $0.lab.chroma >= 0.035
        }
        // Put the strongest real accent first; the rest keep their hue-wheel order so colored
        // covers match True Match exactly. This avoids a tiny blended edge becoming the accent.
        if let primaryIndex = colors.indices.max(by: { colors[$0].share < colors[$1].share }) {
            let primaryRegion = colors.remove(at: primaryIndex)
            colors.insert(primaryRegion, at: 0)
        }
        let lightMode = whiteShare >= 0.5
        let pureBlackMode = !lightMode && blackShare >= 0.5
        if lightMode {
            let background = AlbumBackground(shadow: RGBA(1, 1, 1), surface: RGBA(1, 1, 1), light: RGBA(1, 1, 1))
            let text = RGBA(0, 0, 0)
            let highlight: OKLab
            let secondary: OKLab
            if let first = colors.first {
                let second = colors.dropFirst().first?.lab ?? first.lab
                highlight = legibleDark(first.lab, over: background.surface, minContrast: 4.5)
                secondary = legibleDark(second, over: background.surface, alpha: 0.62, minContrast: 4.5, chromaCap: 0.085)
            } else {
                highlight = OKLab(L: 0, a: 0, b: 0)
                secondary = OKLab(L: 0, a: 0, b: 0)
            }
            return Palette(
                lyrics: LyricColors(text: text, highlight: toRGBA(highlight), secondary: toRGBA(secondary, alpha: 0.62)),
                background: background
            )
        }
        if pureBlackMode {
            let background = AlbumBackground(shadow: RGBA(0, 0, 0), surface: RGBA(0, 0, 0), light: RGBA(0, 0, 0))
            let text = RGBA(1, 1, 1)
            let highlight: OKLab
            let secondary: OKLab
            if let first = colors.first {
                let second = colors.dropFirst().first?.lab ?? first.lab
                highlight = legible(first.lab, over: background.surface, minContrast: 4.5)
                secondary = legible(second, over: background.surface, alpha: 0.62, minContrast: 4.5, chromaCap: 0.085)
            } else {
                highlight = OKLab(L: 1, a: 0, b: 0)
                secondary = OKLab(L: 1, a: 0, b: 0)
            }
            return Palette(
                lyrics: LyricColors(text: text, highlight: toRGBA(highlight), secondary: toRGBA(secondary, alpha: 0.62)),
                background: background
            )
        }
        // Colored cover with no dominant pure neutral: keep the dark album-tinted backdrop and
        // pure-white text, but use faithful True Match hues for the accents.
        let primary = colors.first?.lab ?? regions.first!.lab
        let second = colors.dropFirst().first?.lab ?? (regions.count > 1 ? regions[1].lab : primary)
        let accentBase: OKLab = colors.count > 1
            ? second
            : OKLab.lch(min(primary.L + 0.18, 0.86), primary.chroma * 0.85, primary.hue).gamutMapped(.srgb)
        let accent = colors.dropFirst().first(where: { $0.lab.chroma > primary.chroma + 0.015 })?.lab ?? accentBase
        let shadow = OKLab.lch(0.075, min(primary.chroma * 0.30, 0.035), primary.hue).gamutMapped(.srgb)
        let surface = OKLab.lch(0.22, min(primary.chroma * 0.58, 0.085), primary.hue).gamutMapped(.srgb)
        let light = OKLab.lch(max(0.54, min(0.66, accent.L)), min(max(accent.chroma * 0.75, 0.035), 0.13), accent.hue).gamutMapped(.srgb)
        let background = AlbumBackground(shadow: toRGBA(shadow), surface: toRGBA(surface), light: toRGBA(light))
        let highlight = legible(primary, over: background.surface, minContrast: 4.5)
        let secondary = legible(second, over: background.surface, alpha: 0.62, minContrast: 4.5, chromaCap: 0.085)
        return Palette(
            lyrics: LyricColors(text: RGBA(1, 1, 1), highlight: toRGBA(highlight), secondary: toRGBA(secondary, alpha: 0.62)),
            background: background
        )
    }

    /// Darkens a colour while keeping its hue until it reaches `minContrast` over a light surface.
    private static func legibleDark(_ lab: OKLab, over background: RGBA, alpha: Double = 1,
                                    minContrast: Double, chromaCap: Float? = nil) -> OKLab {
        let h = lab.hue
        let C = min(lab.chroma, chromaCap ?? lab.chroma)
        var L = min(lab.L, 0.90)
        var candidate = OKLab.lch(L, C, h).gamutMapped(.srgb)
        while L > 0.02 {
            candidate = OKLab.lch(L, C, h).gamutMapped(.srgb)
            if contrastOver(toRGBA(candidate, alpha: alpha), background: background) >= minContrast { break }
            L -= 0.01
        }
        return candidate
    }

    /// Lifts OKLab lightness, keeping hue (and optionally capping chroma) until the colour has
    /// `minContrast` WCAG contrast against `background` at the given alpha.
    private static func legible(_ lab: OKLab, over background: RGBA, alpha: Double = 1,
                                minContrast: Double, chromaCap: Float? = nil) -> OKLab {
        let h = lab.hue
        let C = min(lab.chroma, chromaCap ?? lab.chroma)
        var L = lab.L
        var candidate = OKLab.lch(L, C, h).gamutMapped(.srgb)
        while L < 0.98 {
            candidate = OKLab.lch(L, C, h).gamutMapped(.srgb)
            if contrastOver(toRGBA(candidate, alpha: alpha), background: background) >= minContrast { break }
            L += 0.01
        }
        return candidate
    }

    private static func contrastOver(_ foreground: RGBA, background: RGBA) -> Double {
        let a = max(0, min(foreground.a, 1))
        let blended = RGBA(foreground.r * a + background.r * (1 - a),
                           foreground.g * a + background.g * (1 - a),
                           foreground.b * a + background.b * (1 - a))
        let l1 = luminance(blended), l2 = luminance(background)
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    private static func luminance(_ c: RGBA) -> Double {
        func linear(_ x: Double) -> Double { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(min(max(c.r, 0), 1)) + 0.7152 * linear(min(max(c.g, 0), 1)) + 0.0722 * linear(min(max(c.b, 0), 1))
    }

    private static func toRGBA(_ lab: OKLab, alpha: Double = 1) -> RGBA {
        let c = lab.gamutMapped(.srgb).srgb
        return RGBA(Double(c.x), Double(c.y), Double(c.z), alpha)
    }
}
