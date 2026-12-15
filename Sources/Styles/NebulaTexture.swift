import CoreGraphics
import Foundation

/// A static plate for the live sky. The overlapping noisy sheets and the dark dust lane are
/// generated once when a song is laid out.
enum NebulaTexture {
    static func make(size: CGSize, seed: UInt64, accent: RGBA) -> CGImage? {
        // Higher-resolution plate: clear at Retina scale instead of a 900 px image stretched wide.
        let width = max(120, min(2048, Int(size.width * 1.25)))
        let height = max(90, min(1320, Int(Double(width) * size.height / max(size.width, 1))))
        let violet = RGBA(0.45, 0.22, 0.88).mix(accent, 0.23)
        let lagoon = RGBA(0.07, 0.59, 0.79).mix(accent, 0.18)
        let hot = RGBA(0.94, 0.42, 0.69).mix(accent, 0.25)
        let phase = Double(seed & 0xffff) / 65536 * 4
        var pixels = Data(count: width * height * 4)
        pixels.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) in
            for row in 0..<height {
                let y = Double(row) / Double(height - 1)
                for col in 0..<width {
                    let x = Double(col) / Double(width - 1)
                    let curve = 0.73 - 0.45 * x + sin(x * 5.4 + phase) * 0.095
                    let warp = octave(x * 4.4 + 11, y * 4.6, seed) - 0.5
                    let broad = octave(x * 5.9 + warp * 2.2, y * 5.0 + phase, seed &+ 49)
                    let detail = octave(x * 16 + warp * 3.7, y * 18 - phase, seed &+ 95)
                    let distance = (y - curve) + warp * 0.19
                    let blue = exp(-pow((distance - 0.057) * 5.1, 2)) * (0.20 + 0.70 * broad)
                    let purple = exp(-pow((distance + 0.12) * 5.0, 2)) * (0.23 + 0.73 * detail)
                    let filament = 0.10 + 0.90 * pow(clamp01((detail - 0.36) * 1.56), 1.3)
                    let bends = distance + 0.020 * sin(x * 15 + phase) + (detail - 0.5) * 0.07
                    let spine = exp(-pow((bends + 0.022) * 17, 2)) * filament * (0.2 + broad * 0.8)
                    let dust = 1 - 0.67 * exp(-pow((bends - 0.04) * 32, 2)) * smoothstep(0.31, 0.69, broad)
                    let atlas = (0.33 + 0.67 * sin(.pi * (0.11 + x * 0.85))) * dust
                    let opacity = clamp01(0.20 + atlas * (blue * 0.50 + purple * 0.49 + spine * 0.36))
                    let band = violet.mix(lagoon, blue / max(blue + purple, 0.001)).mix(hot, spine * 0.50)
                    let night = RGBA(0.015, 0.025, 0.056)
                    let luminance = min(0.94, atlas * (blue * 0.46 + purple * 0.46 + spine * 0.50))
                    let tone = night.mix(band, luminance)
                    let i = (row * width + col) * 4
                    buffer[i] = UInt8(clamp01(tone.r * opacity) * 255)
                    buffer[i + 1] = UInt8(clamp01(tone.g * opacity) * 255)
                    buffer[i + 2] = UInt8(clamp01(tone.b * opacity) * 255)
                    buffer[i + 3] = UInt8(opacity * 255)
                }
            }
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let provider = CGDataProvider(data: pixels as CFData)
        else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private static func octave(_ x: Double, _ y: Double, _ seed: UInt64) -> Double {
        var sum = 0.0
        var gain = 0.57
        var u = x, v = y
        for i in 0..<4 {
            let ix = Int64(floor(u)), iy = Int64(floor(v))
            let a = smoothstep(0, 1, u - Double(ix)), b = smoothstep(0, 1, v - Double(iy))
            let salt = seed &+ UInt64(i * 2915)
            let edgeA = lerp(hash(ix, iy, salt), hash(ix + 1, iy, salt), a)
            let edgeB = lerp(hash(ix, iy + 1, salt), hash(ix + 1, iy + 1, salt), a)
            sum += lerp(edgeA, edgeB, b) * gain
            gain *= 0.49
            u = u * 2.03 + 13.1
            v = v * 2.01 - 7.3
        }
        return sum
    }

    @inline(__always)
    private static func hash(_ x: Int64, _ y: Int64, _ seed: UInt64) -> Double {
        var bits = UInt64(bitPattern: x) &* 0x9E3779B97F4A7C15 &+ UInt64(bitPattern: y) &* 0xBF58476D1CE4E5B9 &+ seed
        bits = (bits ^ (bits >> 30)) &* 0xBF58476D1CE4E5B9
        bits = (bits ^ (bits >> 27)) &* 0x94D049BB133111EB
        return Double((bits ^ (bits >> 31)) & 0xffff) / 65535
    }
}
