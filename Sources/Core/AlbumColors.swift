import AppKit
import ImageIO

struct AlbumBackground: Hashable, Sendable {
    let shadow: RGBA
    let surface: RGBA
    let light: RGBA
}

/// Lyric colours taken from album art: the cover's most vivid hue becomes the highlight, the resting
/// text is a light tint of it, and the secondary colour a softer, dimmer one. Contrast is enforced so
/// the words stay readable over a dark lock screen.
enum AlbumColors {
    struct Palette: Sendable {
        let lyrics: LyricColors
        let background: AlbumBackground
    }

    static func colors(from image: NSImage) -> LyricColors? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return colors(from: cg)
    }

    /// From encoded image data (thread-safe; ImageIO decodes straight to a small thumbnail, so a
    /// 640 px cover is never fully decoded just to be averaged down to 40 x 40).
    static func colors(from data: Data) -> LyricColors? {
        palette(from: data)?.lyrics
    }

    static func palette(from data: Data) -> Palette? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceThumbnailMaxPixelSize: 120,
                                     kCGImageSourceShouldCacheImmediately: true]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
                ?? CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        return palette(from: cg)
    }

    static func colors(from cg: CGImage) -> LyricColors? {
        palette(from: cg)?.lyrics
    }

    static func palette(from cg: CGImage) -> Palette? {
        let side = 64
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let ctx = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))

        // Hue histogram weighted by chroma: vivid, bright pixels dominate.
        let bins = 24
        var weight = [Double](repeating: 0, count: bins)
        var sx = [Double](repeating: 0, count: bins), sy = sx, ss = sx, sv = sx
        var area = sx
        var brightness = 0.0
        var sampleCount = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let a = Double(pixels[i + 3]) / 255
            guard a > 0.5 else { continue }
            let (h, s, v) = hsv(Double(pixels[i]) / 255 / a, Double(pixels[i + 1]) / 255 / a, Double(pixels[i + 2]) / 255 / a)
            brightness += v
            sampleCount += 1
            let chroma = s * v
            guard chroma > 0.12, v > 0.18 else { continue }
            let w = chroma * chroma * (0.5 + 0.5 * v)
            let k = min(Int(h * Double(bins)), bins - 1)
            area[k] += sqrt(chroma) * (0.65 + 0.35 * v)
            weight[k] += w
            sx[k] += cos(h * 2 * .pi) * w; sy[k] += sin(h * 2 * .pi) * w
            ss[k] += s * w; sv[k] += v * w
        }
        guard sampleCount > 0 else { return nil }
        let luminance = brightness / sampleCount
        guard let best = weight.indices.max(by: { weight[$0] < weight[$1] }), weight[best] > 0,
              let dominant = area.indices.max(by: { area[$0] < area[$1] }) else {
            let level = 0.20 + 0.19 * luminance
            let neutral = AlbumBackground(shadow: RGBA(0.05, 0.05, 0.05), surface: RGBA(level, level, level),
                                          light: RGBA(level + 0.13, level + 0.13, level + 0.13))
            let lyrics = LyricColors(text: RGBA(0.94, 0.95, 1.0), highlight: RGBA(0.72, 0.80, 1.0),
                                     secondary: RGBA(0.86, 0.88, 0.95, 0.55))
            return Palette(lyrics: lyrics, background: neutral)
        }

        func hue(at index: Int) -> Double {
            let hue = atan2(sy[index], sx[index]) / (2 * .pi)
            return hue < 0 ? hue + 1 : hue
        }
        let sat = ss[best] / weight[best]

        func rgba(_ h: Double, _ s: Double, _ v: Double, _ a: Double = 1) -> RGBA {
            let c = NSColor(hue: h, saturation: s, brightness: v, alpha: 1).usingColorSpace(.sRGB)!
            return RGBA(c.redComponent, c.greenComponent, c.blueComponent, a)
        }
        let lyricHue = hue(at: best)
        let lyrics = LyricColors(
            text: rgba(lyricHue, min(sat * 0.42, 0.28), 1.0),
            highlight: rgba(lyricHue, min(max(sat * 1.18, 0.65), 0.96), 1.0),
            secondary: rgba(lyricHue, min(sat * 0.55, 0.36), 0.92, 0.62)
        )
        // A small vivid logo can color the lyrics, while the full-screen backdrop follows the
        // hue that occupies the artwork. Use a distinct hue for the glow only if it has real area.
        let alternate = area.indices.filter { index in
            let distance = abs(index - dominant)
            return min(distance, bins - distance) >= 4 && area[index] >= area[dominant] * 0.26
        }.max(by: { area[$0] < area[$1] }) ?? dominant
        let baseHue = hue(at: dominant), lightHue = hue(at: alternate)
        let surfaceSat = min(ss[dominant] / weight[dominant], 0.86)
        let lightSat = min(ss[alternate] / weight[alternate], 0.80)
        let value = sv[dominant] / weight[dominant]
        let background = AlbumBackground(shadow: rgba(baseHue, surfaceSat * 0.5, 0.09),
                                         surface: rgba(baseHue, surfaceSat, 0.24 + value * 0.18),
                                         light: rgba(lightHue, lightSat, 0.40 + luminance * 0.25))
        return Palette(lyrics: lyrics, background: background)
    }

    private static func hsv(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        var h = 0.0
        if d > 0 {
            if mx == r { h = (g - b) / d } else if mx == g { h = (b - r) / d + 2 } else { h = (r - g) / d + 4 }
            h /= 6
            if h < 0 { h += 1 }
        }
        return (h, mx == 0 ? 0 : d / mx, mx)
    }
}
