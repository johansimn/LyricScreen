import AppKit
import Foundation

// Stand-in for the app's timeline type; StyleKit only names it in the LyricStyle protocol.
struct LyricsTimeline: Sendable {}

private struct Shape {
    let x, y, w, h: Double
    let hex: String
}

private struct Fixture {
    let name: String
    let base: String
    let shapes: [Shape]
    let hues: [ColorMatch: (highlight: Float, secondary: Float)]
}

// Small synthetic covers that exercise dark, mostly white, monochrome and bright artwork.
// Expected hues come from BeatBorder's raw shaped palette for the same artwork (white-cover
// accent palette enabled for True Match). Readability may lift lightness but must keep the hue.
private let fixtures: [Fixture] = [
    Fixture(name: "darkNavy", base: "#0B1D30", shapes: [
        Shape(x: 0.18, y: 0.25, w: 0.64, h: 0.50, hex: "#1D354F"),
        Shape(x: 0.05, y: 0.05, w: 0.20, h: 0.20, hex: "#112438"),
        Shape(x: 0.72, y: 0.68, w: 0.18, h: 0.14, hex: "#7A5B45"),
        Shape(x: 0.35, y: 0.55, w: 0.12, h: 0.10, hex: "#E6E1DA"),
    ], hues: [
        .trueMatch: (highlight: -1.89566, secondary: -1.89566),
        .vibrant: (highlight: -1.89566, secondary: 0.98681),
    ]),
    Fixture(name: "darkOlive", base: "#1A190C", shapes: [
        Shape(x: 0.15, y: 0.15, w: 0.70, h: 0.70, hex: "#3B371B"),
        Shape(x: 0.10, y: 0.55, w: 0.25, h: 0.25, hex: "#768768"),
        Shape(x: 0.60, y: 0.20, w: 0.25, h: 0.25, hex: "#6F3814"),
        Shape(x: 0.35, y: 0.40, w: 0.18, h: 0.18, hex: "#99B4A0"),
    ], hues: [
        .trueMatch: (highlight: 1.76823, secondary: 1.76823),
        .vibrant: (highlight: 1.76823, secondary: 2.26289),
    ]),
    Fixture(name: "whitePortrait", base: "#F2F0EB", shapes: [
        Shape(x: 0.25, y: 0.15, w: 0.50, h: 0.70, hex: "#C7B8A6"),
        Shape(x: 0.35, y: 0.35, w: 0.15, h: 0.12, hex: "#3F5261"),
        Shape(x: 0.52, y: 0.35, w: 0.15, h: 0.12, hex: "#3F5261"),
        Shape(x: 0.44, y: 0.44, w: 0.10, h: 0.10, hex: "#243544"),
        Shape(x: 0.32, y: 0.68, w: 0.36, h: 0.10, hex: "#5A6E7E"),
    ], hues: [
        .trueMatch: (highlight: -2.03319, secondary: -2.03319),
        .vibrant: (highlight: -2.33319, secondary: -2.33319),
    ]),
    Fixture(name: "whitePurple", base: "#F7F5F0", shapes: [
        Shape(x: 0.12, y: 0.15, w: 0.28, h: 0.70, hex: "#8E3C81"),
        Shape(x: 0.55, y: 0.20, w: 0.30, h: 0.30, hex: "#E0A23C"),
        Shape(x: 0.55, y: 0.65, w: 0.30, h: 0.12, hex: "#2A2020"),
        Shape(x: 0.45, y: 0.45, w: 0.06, h: 0.10, hex: "#8E3C81"),
    ], hues: [
        .trueMatch: (highlight: -0.45301, secondary: -0.40053),
        .vibrant: (highlight: -0.45301, secondary: -0.40053),
    ]),
    Fixture(name: "whiteMono", base: "#F7F7F4", shapes: [
        Shape(x: 0.25, y: 0.48, w: 0.50, h: 0.04, hex: "#2A2A2C"),
        Shape(x: 0.42, y: 0.30, w: 0.16, h: 0.40, hex: "#EAEAE6"),
    ], hues: [
        .trueMatch: (highlight: -2.03319, secondary: -2.03319),
        .vibrant: (highlight: -2.33319, secondary: -2.33319),
    ]),
    Fixture(name: "darkRed", base: "#1B0A0F", shapes: [
        Shape(x: 0.12, y: 0.15, w: 0.76, h: 0.70, hex: "#2A0F17"),
        Shape(x: 0.28, y: 0.20, w: 0.15, h: 0.10, hex: "#E80012"),
        Shape(x: 0.55, y: 0.22, w: 0.20, h: 0.20, hex: "#7C545E"),
        Shape(x: 0.35, y: 0.55, w: 0.30, h: 0.25, hex: "#D9D2CE"),
    ], hues: [
        .trueMatch: (highlight: 0.02188, secondary: 0.05221),
        .vibrant: (highlight: 0.02188, secondary: 0.05221),
    ]),
    Fixture(name: "brightAqua", base: "#18B7C9", shapes: [
        Shape(x: 0.20, y: 0.20, w: 0.60, h: 0.60, hex: "#F2D36B"),
        Shape(x: 0.35, y: 0.35, w: 0.30, h: 0.30, hex: "#E6559A"),
    ], hues: [
        .trueMatch: (highlight: -2.66087, secondary: -0.10274),
        .vibrant: (highlight: -2.66087, secondary: -0.10274),
    ]),
]

private func makeCover(_ fixture: Fixture) -> CGImage {
    let n = 64
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    func color(_ hex: String) -> CGColor {
        let v = Int(hex.dropFirst(), radix: 16)!
        return CGColor(colorSpace: space, components: [CGFloat((v >> 16) & 0xFF) / 255,
                                                       CGFloat((v >> 8) & 0xFF) / 255,
                                                       CGFloat(v & 0xFF) / 255, 1])!
    }
    ctx.setFillColor(color(fixture.base))
    ctx.fill(CGRect(x: 0, y: 0, width: n, height: n))
    for shape in fixture.shapes {
        ctx.setFillColor(color(shape.hex))
        ctx.fill(CGRect(x: shape.x * Double(n), y: shape.y * Double(n),
                        width: shape.w * Double(n), height: shape.h * Double(n)))
    }
    return ctx.makeImage()!
}

private func luminance(_ c: RGBA) -> Double {
    func linear(_ x: Double) -> Double { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
    return 0.2126 * linear(min(max(c.r, 0), 1)) + 0.7152 * linear(min(max(c.g, 0), 1))
        + 0.0722 * linear(min(max(c.b, 0), 1))
}

private func contrastOver(_ foreground: RGBA, background: RGBA) -> Double {
    let a = min(max(foreground.a, 0), 1)
    let blended = RGBA(foreground.r * a + background.r * (1 - a),
                       foreground.g * a + background.g * (1 - a),
                       foreground.b * a + background.b * (1 - a))
    let l1 = luminance(blended), l2 = luminance(background)
    return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
}

// OKLab hue of an sRGB colour: undo the sRGB transfer, convert linear sRGB to linear Display P3,
// then use LyricScreen's OKLab, so it compares directly with BeatBorder's raw palette hue.
private func hue(_ c: RGBA) -> Float {
    func linear(_ x: Double) -> Float {
        let v = Float(min(max(x, 0), 1))
        return v <= 0.04045 ? v / 12.92 : powf((v + 0.055) / 1.055, 2.4)
    }
    let r = linear(c.r), g = linear(c.g), b = linear(c.b)
    let p3 = SIMD3(0.8224619687 * r + 0.1775380313 * g,
                   0.0331941988 * r + 0.9668058012 * g,
                   0.0170826307 * r + 0.0723974407 * g + 0.9105199286 * b)
    return OKLab(linearP3: p3).hue
}

@MainActor private func run() -> Int32 {
    var checks = 0
    var failures: [String] = []
    func check(_ condition: Bool, _ message: String) {
        checks += 1
        if !condition { failures.append(message) }
    }
    for fixture in fixtures {
        let palettes = AlbumColors.palettes(from: makeCover(fixture))!
        for match in [ColorMatch.trueMatch, .vibrant] {
            let expected = fixture.hues[match]!
            let palette = palettes[match]
            let lyrics = palette.lyrics
            let surface = palette.background.surface
            let label = "\(fixture.name)/\(match.rawValue)"
            check(hueGap(hue(lyrics.highlight), expected.highlight) < 0.015,
                  "\(label): highlight hue moved from BeatBorder's hue")
            check(hueGap(hue(lyrics.secondary), expected.secondary) < 0.015,
                  "\(label): secondary hue moved from BeatBorder's hue")
            check(contrastOver(lyrics.highlight, background: surface) >= 4.49,
                  "\(label): highlight contrast below 4.5:1")
            check(contrastOver(lyrics.secondary, background: surface) >= 4.49,
                  "\(label): secondary contrast below 4.5:1")
            check(contrastOver(lyrics.text, background: surface) >= 7,
                  "\(label): text contrast below 7:1")
            check(abs(lyrics.secondary.a - 0.62) < 0.001,
                  "\(label): secondary opacity changed from 0.62")
        }
    }

    // True Whites & Blacks: pure neutral preservation, readability and faithful color accents.
    func near(_ a: Double, _ b: Double, _ eps: Double = 0.002) -> Bool { abs(a - b) <= eps }
    func rgbNear(_ c: RGBA, _ v: Double) -> Bool { near(c.r, v) && near(c.g, v) && near(c.b, v) }
    func neutralPalette(_ fixture: Fixture) -> AlbumColors.Palette {
        AlbumColors.palettes(from: makeCover(fixture))!.trueNeutrals
    }

    check(ColorMatch.trueNeutrals.title == "True Whites & Blacks",
          "trueNeutrals: title changed")

    let pureWhite = neutralPalette(Fixture(name: "pureWhite", base: "#FFFFFF", shapes: [], hues: [:]))
    check(rgbNear(pureWhite.background.surface, 1), "pureWhite: backdrop is not pure white")
    check(rgbNear(pureWhite.background.shadow, 1), "pureWhite: shadow is not pure white")
    check(rgbNear(pureWhite.background.light, 1), "pureWhite: glow is not pure white")
    check(rgbNear(pureWhite.lyrics.text, 0), "pureWhite: text is not dark ink")
    check(rgbNear(pureWhite.lyrics.highlight, 0), "pureWhite: highlight is not pure black")
    check(contrastOver(pureWhite.lyrics.text, background: pureWhite.background.surface) >= 15,
          "pureWhite: text contrast below 15:1")
    check(contrastOver(pureWhite.lyrics.highlight, background: pureWhite.background.surface) >= 4.49,
          "pureWhite: highlight contrast below 4.5:1")
    check(contrastOver(pureWhite.lyrics.secondary, background: pureWhite.background.surface) >= 4.49,
          "pureWhite: secondary contrast below 4.5:1")
    check(abs(pureWhite.lyrics.secondary.a - 0.62) < 0.001,
          "pureWhite: secondary opacity changed from 0.62")

    let pureBlack = neutralPalette(Fixture(name: "pureBlack", base: "#000000", shapes: [], hues: [:]))
    check(rgbNear(pureBlack.background.surface, 0), "pureBlack: backdrop is not pure black")
    check(rgbNear(pureBlack.background.shadow, 0), "pureBlack: shadow is not pure black")
    check(rgbNear(pureBlack.background.light, 0), "pureBlack: glow is not pure black")
    check(rgbNear(pureBlack.lyrics.text, 1), "pureBlack: text is not pure white")
    check(rgbNear(pureBlack.lyrics.highlight, 1), "pureBlack: highlight is not pure white")
    check(contrastOver(pureBlack.lyrics.text, background: pureBlack.background.surface) >= 15,
          "pureBlack: text contrast below 15:1")
    check(contrastOver(pureBlack.lyrics.secondary, background: pureBlack.background.surface) >= 4.49,
          "pureBlack: secondary contrast below 4.5:1")

    let whiteRed = neutralPalette(Fixture(name: "whiteRed", base: "#FFFFFF", shapes: [
        Shape(x: 0.65, y: 0.2, w: 0.25, h: 0.6, hex: "#FF0000"),
    ], hues: [:]))
    check(rgbNear(whiteRed.background.surface, 1), "whiteRed: backdrop is not pure white")
    check(rgbNear(whiteRed.lyrics.text, 0), "whiteRed: text is not dark ink")
    check(whiteRed.lyrics.highlight.r > whiteRed.lyrics.highlight.g * 1.5
          && whiteRed.lyrics.highlight.r > whiteRed.lyrics.highlight.b * 1.5,
          "whiteRed: red accent lost its hue")
    check(contrastOver(whiteRed.lyrics.highlight, background: whiteRed.background.surface) >= 4.49,
          "whiteRed: highlight contrast below 4.5:1")
    check(contrastOver(whiteRed.lyrics.secondary, background: whiteRed.background.surface) >= 4.49,
          "whiteRed: secondary contrast below 4.5:1")

    let blackRed = neutralPalette(Fixture(name: "blackRed", base: "#000000", shapes: [
        Shape(x: 0.65, y: 0.2, w: 0.25, h: 0.6, hex: "#FF0000"),
    ], hues: [:]))
    check(rgbNear(blackRed.background.surface, 0), "blackRed: backdrop is not pure black")
    check(rgbNear(blackRed.lyrics.text, 1), "blackRed: text is not pure white")
    check(blackRed.lyrics.highlight.r > blackRed.lyrics.highlight.g * 1.5
          && blackRed.lyrics.highlight.r > blackRed.lyrics.highlight.b * 1.5,
          "blackRed: red accent lost its hue")
    check(contrastOver(blackRed.lyrics.highlight, background: blackRed.background.surface) >= 4.49,
          "blackRed: highlight contrast below 4.5:1")
    check(contrastOver(blackRed.lyrics.secondary, background: blackRed.background.surface) >= 4.49,
          "blackRed: secondary contrast below 4.5:1")

    let aquaFixture = fixtures.first { $0.name == "brightAqua" }!
    let aquaPalettes = AlbumColors.palettes(from: makeCover(aquaFixture))!
    let aquaTM = aquaPalettes.trueMatch
    let aquaTN = aquaPalettes.trueNeutrals
    check(hueGap(hue(aquaTN.lyrics.highlight), hue(aquaTM.lyrics.highlight)) < 0.015,
          "brightAqua/trueNeutrals: highlight hue moved from True Match")
    check(hueGap(hue(aquaTN.lyrics.secondary), hue(aquaTM.lyrics.secondary)) < 0.015,
          "brightAqua/trueNeutrals: secondary hue moved from True Match")
    check(contrastOver(aquaTN.lyrics.highlight, background: aquaTN.background.surface) >= 4.49,
          "brightAqua/trueNeutrals: highlight contrast below 4.5:1")
    check(contrastOver(aquaTN.lyrics.secondary, background: aquaTN.background.surface) >= 4.49,
          "brightAqua/trueNeutrals: secondary contrast below 4.5:1")
    check(contrastOver(aquaTN.lyrics.text, background: aquaTN.background.surface) >= 7,
          "brightAqua/trueNeutrals: text contrast below 7:1")

    if failures.isEmpty {
        print("palettetest: \(checks) checks passed")
        return 0
    }
    for failure in failures { print("FAIL \(failure)") }
    print("palettetest: \(failures.count) of \(checks) checks failed")
    return 1
}

exit(MainActor.assumeIsolated { run() })
