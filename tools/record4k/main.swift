import AppKit
import AVFoundation
import Foundation
import SwiftUI

// Offline 4K renderer for LyricScreen media: stills, a 38-style wall, and style reels.
// Usage:
//   record4k wall <out.png>
//   record4k stills <outdir>
//   record4k posters <outdir>
//   record4k lock <out.jpg>
//   record4k diagram <out.png>
//   record4k images <outdir>
//   record4k wallvideo <out.mp4> [seconds] [Mbps] [fps]
//   record4k reel <out.mp4> all|showpieces [secondsPerStyle] [Mbps] [fps]
//   record4k bench

let vw = 3840
let vh = 2160
var fps: Int32 = 60

let sample = StyleSample.lyrics
let timeline = LyricsTimeline(songID: "style-preview", lines: sample.lines, duration: StyleSample.length)

let wallpaperColors = [
    Color(red: 0.035, green: 0.055, blue: 0.145),
    Color(red: 0.16, green: 0.065, blue: 0.24),
    Color(red: 0.025, green: 0.035, blue: 0.085),
]

struct Wallpaper: View {
    var body: some View {
        LinearGradient(colors: wallpaperColors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

func heroTime(_ id: StyleID) -> Double {
    switch id {
    case .cooking: return 22.0
    case .darts: return 5.15
    case .djBooth: return 5.8
    case .flame: return 5.6
    case .japanMap: return 21.8
    case .map: return 22.0
    case .matrix: return 9.2
    case .constellation: return 26.0
    default: return 5.2
    }
}

struct Entry {
    let id: StyleID
    let env: StyleEnvironment
    let stage: PreparedStage
}

@MainActor func makeEntry(_ id: StyleID, canvas: CGSize, surface: Surface = .fullScreen) -> Entry {
    var env = StyleEnvironment(canvas: canvas, surface: surface)
    env.seed = stableHash(timeline.songID)
    return Entry(id: id, env: env, stage: PreparedStage.make(id, timeline, env))
}

@MainActor func renderImage<V: View>(_ view: V, width: Int = vw, height: Int = vh) -> CGImage? {
    let r = ImageRenderer(content: view.frame(width: CGFloat(width), height: CGFloat(height)).environment(\.colorScheme, .dark))
    r.scale = 1
    return r.cgImage
}

func writePNG(_ image: CGImage, to path: String) throws {
    let rep = NSBitmapImageRep(cgImage: image)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "record4k", code: 1, userInfo: [NSLocalizedDescriptionKey: "PNG encode failed"])
    }
    let url = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: url)
}

func writeJPEG(_ image: CGImage, to path: String, quality: CGFloat = 0.9) throws {
    let rep = NSBitmapImageRep(cgImage: image)
    guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: quality]) else {
        throw NSError(domain: "record4k", code: 1, userInfo: [NSLocalizedDescriptionKey: "JPEG encode failed"])
    }
    let url = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: url)
}

struct StyleOverlay: View {
    let index: Int
    let total: Int
    let style: StyleID
    let badge: String

    private var metaLine: String {
        let family = style.family.uppercased()
        return badge == family ? family : "\(badge)  ·  \(family)"
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .black.opacity(0.0), location: 0.42),
                    .init(color: .black.opacity(0.78), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 18) {
                    Text(String(format: "%02d / %02d", index + 1, total))
                        .font(.system(size: 28, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.78))
                    Text(metaLine)
                        .font(.system(size: 25, weight: .bold))
                        .tracking(2.6)
                        .foregroundStyle(.white.opacity(0.72))
                }
                Text(style.title)
                    .font(.system(size: 112, weight: .heavy))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.55), radius: 18, y: 6)
                Text(style.blurb)
                    .font(.system(size: 35, weight: .medium))
                    .foregroundStyle(.white.opacity(0.84))
                    .lineLimit(2)
                    .shadow(color: .black.opacity(0.55), radius: 10, y: 3)
            }
            .padding(.leading, 120)
            .padding(.bottom, 88)
            .padding(.trailing, 420)

            VStack {
                HStack(spacing: 14) {
                    Circle()
                        .fill(LinearGradient(colors: [Color(red: 0.45, green: 0.72, blue: 1), Color(red: 0.74, green: 0.36, blue: 1)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 24, height: 24)
                    Text("LyricScreen")
                        .font(.system(size: 31, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer()
                    Text("4K  ·  3840 × 2160")
                        .font(.system(size: 23, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.62))
                }
                .padding(.horizontal, 120)
                .padding(.top, 68)
                Spacer()
            }
        }
        .frame(width: CGFloat(vw), height: CGFloat(vh))
    }
}

struct JapanFlatView: View {
    let prepared: DistrictMapStyle.Prepared
    let env: StyleEnvironment
    let time: Double

    var body: some View {
        let place = JapanDistrict.osaka
        let walk = DistrictMapStyle.walking(prepared, at: time)
        let cameraTime = env.reduceMotion ? time + 0.5 : time
        let framing: DistrictCamera.Framing? = prepared.lines.isEmpty ? nil : DistrictCamera.Framing(
            center: CGPoint(x: prepared.cameraX.value(at: cameraTime), y: prepared.cameraY.value(at: cameraTime)),
            zoom: exp(prepared.cameraZoom.value(at: cameraTime)),
            heading: prepared.cameraHeading.value(at: cameraTime),
            pitch: min(0.96, max(0.76, prepared.cameraPitch.value(at: cameraTime)))
        )
        let immersive = env.surface == .fullScreen
        ZStack(alignment: .topTrailing) {
            Color(red: 0.071, green: 0.091, blue: 0.129)
            if let geography = prepared.cities[place] {
                // The offline renderer cannot snapshot the Metal relief layer, so show the
                // map ground, route and lyrics drawn by the same style.
                DistrictTerrainLayer(city: geography, world: nil, walk: walk, framing: framing,
                                     lyricScale: prepared.scale, size: env.canvas, fullscreen: immersive,
                                     topInset: env.topInset, reduceMotion: env.reduceMotion)
            }
            if immersive {
                Canvas { ctx, size in
                    let source = Text("© OpenStreetMap contributors · Elevation GSI Japan")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.59))
                    ctx.draw(source, at: CGPoint(x: 16, y: size.height - 12), anchor: .bottomLeading)
                }
            }
        }
        .environment(\.colorScheme, .dark)
    }
}

struct StageContentView: View {
    let entry: Entry
    let time: Double

    var body: some View {
        if case .districtMap(let p) = entry.stage {
            JapanFlatView(prepared: p, env: entry.env, time: time)
        } else {
            StageFrame(stage: entry.stage, env: entry.env, t: time)
        }
    }
}

struct ReelFrameView: View {
    let entry: Entry
    let time: Double
    let index: Int
    let total: Int
    let badge: String
    let overlayOpacity: Double

    var body: some View {
        ZStack {
            Wallpaper()
            StageContentView(entry: entry, time: time)
            if overlayOpacity > 0.001 {
                StyleOverlay(index: index, total: total, style: entry.id, badge: badge)
                    .opacity(overlayOpacity)
            }
        }
        .frame(width: CGFloat(vw), height: CGFloat(vh))
    }
}

struct TitleCardView: View {
    let eyebrow: String
    let title: String
    let subtitle: String
    let footer: String
    let mark: String

    var body: some View {
        ZStack(alignment: .trailing) {
            Wallpaper()
            RadialGradient(
                colors: [Color(red: 0.38, green: 0.2, blue: 0.68).opacity(0.5), .clear],
                center: .init(x: 0.72, y: 0.42),
                startRadius: 20,
                endRadius: 1650
            )
            Text(mark)
                .font(.system(size: 760, weight: .black, design: .rounded))
                .foregroundStyle(
                    LinearGradient(colors: [.white.opacity(0.18), .white.opacity(0.03)], startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                .padding(.trailing, 80)
                .offset(y: 28)
            VStack(alignment: .leading, spacing: 30) {
                Text(eyebrow)
                    .font(.system(size: 34, weight: .bold))
                    .tracking(5)
                    .foregroundStyle(Color(red: 0.64, green: 0.76, blue: 1))
                Text(title)
                    .font(.system(size: 196, weight: .heavy))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.system(size: 52, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.86))
                    .lineSpacing(8)
                Spacer()
                Text(footer)
                    .font(.system(size: 29, weight: .medium))
                    .foregroundStyle(.white.opacity(0.58))
            }
            .padding(.leading, 150)
            .padding(.trailing, 900)
            .padding(.vertical, 130)
            .frame(width: CGFloat(vw), height: CGFloat(vh), alignment: .leading)
        }
        .frame(width: CGFloat(vw), height: CGFloat(vh))
    }
}

struct BrandTile: View {
    let big: String
    let lines: [String]
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: [Color(red: 0.19, green: 0.16, blue: 0.42), Color(red: 0.08, green: 0.1, blue: 0.22)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            VStack(alignment: .leading, spacing: 6) {
                Text(big)
                    .font(.system(size: 104, weight: .heavy))
                    .foregroundStyle(.white)
                ForEach(lines, id: \.self) { line in
                    Text(line)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            .padding(18)
        }
    }
}

struct WallTile: View {
    let entry: Entry
    let time: Double
    let size: CGSize
    let brand: BrandTile?

    var body: some View {
        let s = max(1.0, size.width / 444.0)
        let radius = 18 * s
        ZStack(alignment: .bottomLeading) {
            if let brand {
                LinearGradient(
                    colors: [Color(red: 0.19, green: 0.16, blue: 0.42), Color(red: 0.08, green: 0.1, blue: 0.22)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                VStack(alignment: .leading, spacing: 6 * s) {
                    Text(brand.big)
                        .font(.system(size: 104 * s, weight: .heavy))
                        .foregroundStyle(.white)
                    ForEach(brand.lines, id: \.self) { line in
                        Text(line)
                            .font(.system(size: 22 * s, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
                .padding(18 * s)
            } else {
                Wallpaper()
                StageContentView(entry: entry, time: time)
                LinearGradient(
                    colors: [.clear, .black.opacity(0.74)],
                    startPoint: .center,
                    endPoint: .bottom
                )
                VStack(alignment: .leading, spacing: 4 * s) {
                    Text(entry.id.family.uppercased())
                        .font(.system(size: 12 * s, weight: .bold))
                        .tracking(1.2 * s)
                        .foregroundStyle(.white.opacity(0.7))
                    Text(entry.id.title)
                        .font(.system(size: 25 * s, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .padding(14 * s)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 1.5 * s)
        )
    }
}

struct WallView: View {
    let tiles: [Entry]
    let tileSize: CGSize
    let time: Double

    var body: some View {
        let cols = 8
        let rows = 5
        let gap: CGFloat = 20
        VStack(alignment: .leading, spacing: 32) {
            HStack(alignment: .firstTextBaseline) {
                Text("LyricScreen")
                    .font(.system(size: 78, weight: .heavy))
                    .foregroundStyle(.white)
                Spacer()
                Text("38 styles  ·  4K wall")
                    .font(.system(size: 31, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.72))
            }
            .padding(.horizontal, 4)
            VStack(spacing: gap) {
                ForEach(0..<rows, id: \.self) { row in
                    HStack(spacing: gap) {
                        ForEach(0..<cols, id: \.self) { col in
                            let idx = row * cols + col
                            if idx < tiles.count {
                                let entry = tiles[idx]
                                WallTile(entry: entry, time: time, size: tileSize, brand: nil)
                            } else if idx == tiles.count {
                                WallTile(entry: tiles[0], time: time, size: tileSize, brand: BrandTile(big: "38", lines: ["styles", "5 families", "word by word"]))
                            } else {
                                WallTile(entry: tiles[0], time: time, size: tileSize, brand: BrandTile(big: "4K", lines: ["3840 × 2160", "LyricScreen 1.1.23", "Mac · phone · desktop"]))
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 72)
        .padding(.top, 62)
        .padding(.bottom, 60)
        .frame(width: CGFloat(vw), height: CGFloat(vh), alignment: .topLeading)
        .background(Wallpaper())
    }
}

@MainActor func wallSetup() -> (tiles: [Entry], tile: CGSize) {
    let cols = 8
    let rows = 5
    let margin: CGFloat = 72
    let gap: CGFloat = 20
    let tileW = (CGFloat(vw) - margin * 2 - CGFloat(cols - 1) * gap) / CGFloat(cols)
    let header: CGFloat = 112 + 32
    let tileH = (CGFloat(vh) - 62 - 60 - header - CGFloat(rows - 1) * gap) / CGFloat(rows)
    let tile = CGSize(width: tileW, height: tileH)
    let tiles = StyleID.allCases.map { makeEntry($0, canvas: tile) }
    return (tiles, tile)
}

@MainActor func wallImage(time: Double) -> CGImage? {
    let setup = wallSetup()
    return renderImage(WallView(tiles: setup.tiles, tileSize: setup.tile, time: time))
}

// MARK: - 4K family posters

struct PosterSpec {
    let filename: String
    let title: String
    let subtitle: String
    let ids: [StyleID]
    let columns: Int
    let tile: CGSize
    let brandTiles: [BrandTile]
}

func posterSpecs() -> [PosterSpec] {
    let kinetic = StyleID.allCases.filter { ["Kinetic Type", "Motion Scenes", "Phone Screens"].contains($0.family) }
    let visuals = StyleID.allCases.filter { $0.family == "Visualizers" }
    let shows = StyleID.allCases.filter { $0.family == "Showpieces" }
    return [
        PosterSpec(
            filename: "lyricscreen-family-kinetic-motion-phone-4k",
            title: "Kinetic Type · Motion Scenes · Phone Screens",
            subtitle: "16 of 38 styles · every preview drawn by the real style engine",
            ids: kinetic,
            columns: 4,
            tile: CGSize(width: 760, height: 428),
            brandTiles: []
        ),
        PosterSpec(
            filename: "lyricscreen-family-visualizers-4k",
            title: "Visualizers",
            subtitle: "13 of 38 styles · light, glass and audio-reactive type",
            ids: visuals,
            columns: 4,
            tile: CGSize(width: 760, height: 428),
            brandTiles: [
                BrandTile(big: "38", lines: ["styles", "5 families", "60 fps"]),
                BrandTile(big: "13", lines: ["visualizers", "glass · light", "audio reactive"]),
                BrandTile(big: "4K", lines: ["3840 × 2160", "LyricScreen 1.1.23", "Mac · phone · desktop"]),
            ]
        ),
        PosterSpec(
            filename: "lyricscreen-family-showpieces-4k",
            title: "Showpieces",
            subtitle: "9 of 38 styles · full scenes that move with every word",
            ids: shows,
            columns: 3,
            tile: CGSize(width: 1000, height: 562),
            brandTiles: []
        ),
    ]
}

struct FamilyPosterView: View {
    let spec: PosterSpec
    let tiles: [Entry]

    var body: some View {
        let gap: CGFloat = 20
        let rows = (tiles.count + spec.columns - 1) / spec.columns
        VStack(alignment: .leading, spacing: 30) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("LYRICSCREEN")
                        .font(.system(size: 30, weight: .bold, design: .monospaced))
                        .tracking(5)
                        .foregroundStyle(Color(red: 0.64, green: 0.76, blue: 1))
                    Text(spec.title)
                        .font(.system(size: spec.columns == 3 ? 96 : 88, weight: .heavy))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(spec.subtitle)
                        .font(.system(size: 34, weight: .medium))
                        .foregroundStyle(.white.opacity(0.72))
                }
                Spacer()
                Text("4K · 60 FPS")
                    .font(.system(size: 28, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.55))
            }
            VStack(spacing: gap) {
                ForEach(0..<rows, id: \.self) { row in
                    HStack(spacing: gap) {
                        ForEach(0..<spec.columns, id: \.self) { col in
                            let idx = row * spec.columns + col
                            if idx < tiles.count {
                                WallTile(entry: tiles[idx], time: heroTime(tiles[idx].id), size: spec.tile, brand: nil)
                            } else {
                                let b = idx - tiles.count
                                if b < spec.brandTiles.count {
                                    WallTile(entry: tiles[0], time: 5.2, size: spec.tile, brand: spec.brandTiles[b])
                                } else {
                                    Color.clear.frame(width: spec.tile.width, height: spec.tile.height)
                                }
                            }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 80)
        .padding(.top, 66)
        .padding(.bottom, 50)
        .frame(width: CGFloat(vw), height: CGFloat(vh), alignment: .topLeading)
        .background(Wallpaper())
    }
}

@MainActor func familyPosterImage(_ spec: PosterSpec) -> CGImage? {
    let entries = spec.ids.map { makeEntry($0, canvas: spec.tile) }
    return renderImage(FamilyPosterView(spec: spec, tiles: entries))
}

// MARK: - 4K lock screen hero

struct LockScreenMockView: View {
    let entry: Entry
    let time: Double

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.055, green: 0.085, blue: 0.20),
                    Color(red: 0.11, green: 0.10, blue: 0.29),
                    Color(red: 0.035, green: 0.045, blue: 0.12),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            RadialGradient(colors: [Color(red: 0.45, green: 0.32, blue: 0.95).opacity(0.30), .clear],
                           center: UnitPoint(x: 0.2, y: 0.34), startRadius: 20, endRadius: 1300)
            RadialGradient(colors: [Color(red: 0.20, green: 0.42, blue: 0.95).opacity(0.28), .clear],
                           center: UnitPoint(x: 0.82, y: 0.72), startRadius: 20, endRadius: 1300)

            VStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(.black)
                    .frame(width: 560, height: 62)
                Spacer(minLength: 0)
            }

            VStack(spacing: 0) {
                Spacer().frame(height: 150)
                Text("Monday, December 14")
                    .font(.system(size: 54, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.86))
                Text("3:58")
                    .font(.system(size: 300, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.top, 4)
                StageContentView(entry: entry, time: time)
                    .frame(width: 2300, height: 820)
                    .scaleEffect(1.6)
                    .padding(.top, 10)
                Spacer(minLength: 0)
                ZStack {
                    Circle().fill(.white.opacity(0.16)).frame(width: 94, height: 94)
                    Image(systemName: "person.fill")
                        .font(.system(size: 40, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.84))
                }
                Text("Johan Simon")
                    .font(.system(size: 27, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.84))
                    .padding(.top, 12)
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(.white.opacity(0.13))
                    .frame(width: 370, height: 60)
                    .overlay(Text("Enter Password").font(.system(size: 23, weight: .medium)).foregroundStyle(.white.opacity(0.76)))
                    .padding(.top, 12)
                Spacer().frame(height: 100)
            }

            VStack {
                Spacer()
                HStack(alignment: .bottom) {
                    HStack(spacing: 18) {
                        Circle().fill(Color(red: 0.44, green: 0.36, blue: 1)).frame(width: 26, height: 26)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Lock Screen Mode — Visual (SF Symbols)")
                                .font(.system(size: 24, weight: .bold))
                                .foregroundStyle(.white)
                            Text("Lyrics float between the clock and password field · word-by-word sync")
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(.white.opacity(0.7))
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 18)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.black.opacity(0.72)))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(.white.opacity(0.10), lineWidth: 2))
                    Spacer()
                    HStack(spacing: 16) {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(LinearGradient(colors: [Color(red: 0.35, green: 0.25, blue: 0.9), Color(red: 0.95, green: 0.35, blue: 0.7)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 74, height: 74)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Midnight Horizon").font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                            Text("Aether Waves").font(.system(size: 17, weight: .medium)).foregroundStyle(.white.opacity(0.68))
                        }
                        Image(systemName: "waveform").font(.system(size: 28, weight: .semibold)).foregroundStyle(.white.opacity(0.8)).padding(.leading, 18)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.black.opacity(0.72)))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(.white.opacity(0.10), lineWidth: 2))
                }
                .padding(.horizontal, 84)
                .padding(.bottom, 74)
            }
        }
        .frame(width: CGFloat(vw), height: CGFloat(vh))
    }
}

@MainActor func lockScreenImage() -> CGImage? {
    let canvas = CGSize(width: 1900, height: 760)
    let entry = makeEntry(.visual, canvas: canvas, surface: .lockScreen)
    return renderImage(LockScreenMockView(entry: entry, time: 5.2))
}

// MARK: - 4K how-it-works diagram

struct DiagramBullet {
    let title: String
    let text: String
}

struct DiagramCard: View {
    let title: String
    let tag: String
    let accent: Color
    let bullets: [DiagramBullet]

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            Capsule().fill(accent).frame(width: 250, height: 9)
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.system(size: 48, weight: .heavy))
                    .foregroundStyle(.white)
                Text(tag)
                    .font(.system(size: 26, weight: .bold))
                    .tracking(1.6)
                    .foregroundStyle(accent)
            }
            VStack(spacing: 20) {
                ForEach(bullets.indices, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(bullets[i].title)
                            .font(.system(size: 33, weight: .bold))
                            .foregroundStyle(.white)
                        Text(bullets[i].text)
                            .font(.system(size: 25, weight: .regular))
                            .foregroundStyle(.white.opacity(0.66))
                            .lineSpacing(5)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(26)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.05)))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(36)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 34, style: .continuous).fill(Color(red: 0.07, green: 0.085, blue: 0.15)))
        .overlay(RoundedRectangle(cornerRadius: 34, style: .continuous).stroke(accent.opacity(0.5), lineWidth: 3))
    }
}

struct FamilyLegendRow: View {
    let name: String
    let styles: String
    let color: Color

    var body: some View {
        HStack(spacing: 22) {
            RoundedRectangle(cornerRadius: 5, style: .continuous).fill(color).frame(width: 20, height: 20)
            Text(name)
                .font(.system(size: 29, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 290, alignment: .leading)
            Text(styles)
                .font(.system(size: 25, weight: .semibold))
                .foregroundStyle(.white.opacity(0.68))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }
}

struct HowItWorksView: View {
    private let cyan = Color(red: 0.21, green: 0.78, blue: 1.0)
    private let purple = Color(red: 0.65, green: 0.49, blue: 1.0)
    private let pink = Color(red: 1.0, green: 0.37, blue: 0.64)
    private let green = Color(red: 0.31, green: 0.90, blue: 0.66)

    var body: some View {
        VStack(alignment: .leading, spacing: 46) {
            VStack(alignment: .leading, spacing: 14) {
                Text("How LyricScreen Works — Audio-Synced Lyrics")
                    .font(.system(size: 96, weight: .heavy))
                    .foregroundStyle(.white)
                Text("Zero external servers for your audio. Private lock-screen space. Pure f(t) rendering at up to 120 fps. On-Mac vocal alignment.")
                    .font(.system(size: 34, weight: .medium))
                    .foregroundStyle(.white.opacity(0.68))
            }
            HStack(alignment: .top, spacing: 32) {
                DiagramCard(title: "1. Music & Lyrics", tag: "LRCLIB + ON-DEVICE GEN", accent: cyan, bullets: [
                    DiagramBullet(title: "Player Polling", text: "Targeted Apple Events to Spotify & Music with midpoint clock smoothing (never launches closed apps)."),
                    DiagramBullet(title: "LRCLIB + Syllable Timing", text: "Fetches word-timed lyrics from LRCLIB, or estimates per-word timing from line timestamps by syllables."),
                    DiagramBullet(title: "Live Speech Lyrics", text: "Missing lyrics? On-device SpeechAnalyzer listens to Spotify, Music, or any browser tab live."),
                ])
                DiagramCard(title: "2. Vocal Audio Sync", tag: "SUB-FRAME PRECISION", accent: purple, bullets: [
                    DiagramBullet(title: "Process Audio Tap", text: "Private Core Audio tap isolates only the player's audio stream in memory — nothing saved."),
                    DiagramBullet(title: "HPSS Vocal Onsets", text: "Harmonic/percussive separation + semitone-band onset curve finds where sung words really start."),
                    DiagramBullet(title: "Latency & Memory", text: "Smoothly slews clock offsets, remembers per-line lags, and compensates AirPods/AirPlay latency."),
                ])
                DiagramCard(title: "3. Pure f(t) Engine", tag: "38 STYLES · 5 FAMILIES", accent: pink, bullets: [
                    DiagramBullet(title: "Stateless Layout", text: "CoreText widths, SF Symbol matching (NLTagger), and SettledSteps curves computed once off-main-thread."),
                    DiagramBullet(title: "Album Art Palette", text: "Dominant & vivid artwork colors drive text, highlights, and Full Screen radial backdrops."),
                    DiagramBullet(title: "120 Hz + Idle Sleep", text: "FrameDriver targets ProMotion 120 fps during motion and sleeps CPU between words."),
                ])
                DiagramCard(title: "4. Lock & Full Screen", tag: "LOCK SCREEN SPACE LEVEL 400", accent: green, bullets: [
                    DiagramBullet(title: "Above Lock Screen", text: "Moves click-through, non-focusing panels into SkyLight NotificationCenter@AtScreenLock space."),
                    DiagramBullet(title: "Smart Banding", text: "Sits cleanly between the clock and password field, or expands across the whole lock screen."),
                    DiagramBullet(title: "Full Screen (⌃⌘F)", text: "Edge-to-edge Space beside the MacBook notch with keyboard & trackpad HUD controls."),
                ])
            }
            .frame(height: 1060)
            VStack(alignment: .leading, spacing: 16) {
                Text("38 Styles Across 5 Families")
                    .font(.system(size: 40, weight: .heavy))
                    .foregroundStyle(.white)
                FamilyLegendRow(name: "Kinetic Type (4)", styles: "Ship · Fisheye · Visual · Fisheye Visual", color: cyan)
                FamilyLegendRow(name: "Motion Scenes (7)", styles: "Codestyle · Codestyle Visual · Branches · Web · Constellation · Typeset · Typeset Inverted", color: purple)
                FamilyLegendRow(name: "Phone Screens (5)", styles: "Messages · Money · Map · Japan 3D (Metal Osaka relief) · Notifications", color: pink)
                FamilyLegendRow(name: "Visualizers (13)", styles: "Aurora · Ink · Neon · Dot Matrix · Vinyl · Stardust · Prism · Rain · Orbit · Scope · Liquid Glass · Halo · Spatial", color: green)
                FamilyLegendRow(name: "Showpieces (9)", styles: "Construction · Snakes · Hyperspace · Flame · Origami · Mosaic · DJ Booth · Darts · Cooking", color: Color(red: 1.0, green: 0.72, blue: 0.30))
            }
            .padding(.horizontal, 38)
            .padding(.vertical, 32)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 30, style: .continuous).fill(Color(red: 0.07, green: 0.085, blue: 0.15)))
            .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 2))
        }
        .padding(.horizontal, 96)
        .padding(.vertical, 60)
        .frame(width: CGFloat(vw), height: CGFloat(vh), alignment: .center)
        .background(Color(red: 0.035, green: 0.045, blue: 0.085))
    }
}

@MainActor func diagramImage() -> CGImage? {
    renderImage(HowItWorksView())
}

final class VideoWriter {
    let writer: AVAssetWriter
    let input: AVAssetWriterInput
    let adaptor: AVAssetWriterInputPixelBufferAdaptor
    var frameIndex: Int64 = 0

    init(path: String, bitrateMbps: Int = 14) throws {
        let url = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: url)
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let compression: [String: Any] = [
            AVVideoAverageBitRateKey: bitrateMbps * 1_000_000,
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            AVVideoMaxKeyFrameIntervalKey: NSNumber(value: Int(fps) * 2),
            AVVideoExpectedSourceFrameRateKey: NSNumber(value: fps),
            AVVideoAllowFrameReorderingKey: true,
        ]
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: vw,
            AVVideoHeightKey: vh,
            AVVideoCompressionPropertiesKey: compression,
        ]
        input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferWidthKey as String: vw,
            kCVPixelBufferHeightKey as String: vh,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ]
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: attrs)
        writer.add(input)
        guard writer.startWriting() else {
            throw writer.error ?? NSError(domain: "record4k", code: 2, userInfo: [NSLocalizedDescriptionKey: "AVAssetWriter start failed"])
        }
        writer.startSession(atSourceTime: .zero)
    }

    func append(_ image: CGImage) throws {
        while !input.isReadyForMoreMediaData {
            Thread.sleep(forTimeInterval: 0.002)
        }
        guard let pool = adaptor.pixelBufferPool else {
            throw NSError(domain: "record4k", code: 3, userInfo: [NSLocalizedDescriptionKey: "No pixel buffer pool"])
        }
        var pbOut: CVPixelBuffer?
        let status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pbOut)
        guard status == kCVReturnSuccess, let pb = pbOut else {
            throw NSError(domain: "record4k", code: 4, userInfo: [NSLocalizedDescriptionKey: "Pixel buffer create failed \(status)"])
        }
        CVPixelBufferLockBaseAddress(pb, [])
        if let base = CVPixelBufferGetBaseAddress(pb) {
            let ctx = CGContext(
                data: base,
                width: vw,
                height: vh,
                bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(pb),
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            )
            ctx?.draw(image, in: CGRect(x: 0, y: 0, width: vw, height: vh))
        }
        CVPixelBufferUnlockBaseAddress(pb, [])
        let pts = CMTime(value: frameIndex, timescale: fps)
        if !adaptor.append(pb, withPresentationTime: pts) {
            throw writer.error ?? NSError(domain: "record4k", code: 5, userInfo: [NSLocalizedDescriptionKey: "append failed at frame \(frameIndex)"])
        }
        frameIndex += 1
    }

    func finish() throws {
        input.markAsFinished()
        let sem = DispatchSemaphore(value: 0)
        writer.finishWriting { sem.signal() }
        sem.wait()
        if writer.status != .completed {
            throw writer.error ?? NSError(domain: "record4k", code: 6, userInfo: [NSLocalizedDescriptionKey: "writer status \(writer.status.rawValue)"])
        }
    }
}

@MainActor func makeReel(path: String, ids: [StyleID], badge: String, secondsPerStyle: Double, bitrateMbps: Int) throws {
    let entries = ids.map { makeEntry($0, canvas: CGSize(width: CGFloat(vw), height: CGFloat(vh))) }
    let writer = try VideoWriter(path: path, bitrateMbps: bitrateMbps)
    let introFrames = Int(2.5 * Double(fps))
    let outroFrames = Int(1.8 * Double(fps))
    let perStyle = Int((secondsPerStyle * Double(fps)).rounded())
    let introCard = renderImage(TitleCardView(
        eyebrow: "LYRICSCREEN 1.1.23",
        title: badge == "SHOWPIECES" ? "Nine Showpieces" : "\(ids.count) Styles",
        subtitle: badge == "SHOWPIECES" ? "Construction, Snakes, Hyperspace, Flame, Origami, Mosaic, DJ Booth, Darts and Cooking." : "Word-by-word lyrics for Spotify and Apple Music, in 4K.",
        footer: "3840 × 2160  ·  \(fps) fps  ·  Style preview",
        mark: badge == "SHOWPIECES" ? "09" : "\(ids.count)"
    ))!
    let outroCard = renderImage(TitleCardView(
        eyebrow: "LYRICSCREEN 1.1.23",
        title: "LyricScreen",
        subtitle: "38 styles for Mac, Android, Windows and Linux.\nFree on GitHub.",
        footer: "github.com/johansimn/LyricScreen",
        mark: "38"
    ))!
    for _ in 0..<introFrames { try writer.append(introCard) }
    for (i, entry) in entries.enumerated() {
        let start = heroTime(entry.id) - min(0.9, secondsPerStyle * 0.4)
        for f in 0..<perStyle {
            let local = Double(f) / Double(fps)
            let t = start + local
            let fadeIn = min(1.0, max(0.0, local / 0.28))
            let fadeOut = min(1.0, max(0.0, (secondsPerStyle - local) / 0.32))
            let opacity = Double(min(fadeIn, fadeOut))
            let view = ReelFrameView(entry: entry, time: t, index: i, total: entries.count, badge: badge, overlayOpacity: opacity)
            guard let img = renderImage(view) else {
                throw NSError(domain: "record4k", code: 7, userInfo: [NSLocalizedDescriptionKey: "render failed \(entry.id.rawValue)"])
            }
            try writer.append(img)
        }
        print(String(format: "  rendered %@ (%d/%d)", entry.id.rawValue, i + 1, entries.count))
    }
    for _ in 0..<outroFrames { try writer.append(outroCard) }
    try writer.finish()
    let total = Double(writer.frameIndex) / Double(fps)
    print(String(format: "wrote %@  %.1fs  %d frames", path, total, writer.frameIndex))
}

@MainActor func makeWallVideo(path: String, seconds: Double, bitrateMbps: Int) throws {
    let setup = wallSetup()
    let writer = try VideoWriter(path: path, bitrateMbps: bitrateMbps)
    let frames = Int(seconds * Double(fps))
    let startT = 4.25
    let endT = 14.45
    for f in 0..<frames {
        let local = Double(f) / Double(max(frames - 1, 1))
        let t = startT + (endT - startT) * local
        let view = WallView(tiles: setup.tiles, tileSize: setup.tile, time: t)
        guard let img = renderImage(view) else {
            throw NSError(domain: "record4k", code: 8, userInfo: [NSLocalizedDescriptionKey: "wall render failed at \(f)"])
        }
        try writer.append(img)
        if f % 60 == 0 { print("  wall frame \(f)/\(frames)") }
    }
    try writer.finish()
    print(String(format: "wrote %@  %.1fs  %d frames", path, Double(writer.frameIndex) / Double(fps), writer.frameIndex))
}

@MainActor func renderStills(_ outDir: String) throws {
    let picks: [(StyleID, String)] = [
        (.djBooth, "lyricscreen-dj-booth-4k"),
        (.darts, "lyricscreen-darts-4k"),
        (.cooking, "lyricscreen-cooking-4k"),
        (.flame, "lyricscreen-flame-4k"),
        (.mosaic, "lyricscreen-mosaic-4k"),
        (.constellation, "lyricscreen-constellation-4k"),
    ]
    let total = picks.count
    for (i, pick) in picks.enumerated() {
        let entry = makeEntry(pick.0, canvas: CGSize(width: CGFloat(vw), height: CGFloat(vh)))
        let view = ReelFrameView(entry: entry, time: heroTime(pick.0), index: i, total: total, badge: "4K SCREENSHOT", overlayOpacity: 1.0)
        guard let img = renderImage(view) else { continue }
        let base = "\(outDir)/\(pick.1)"
        try writePNG(img, to: "\(base).png")
        try writeJPEG(img, to: "\(base).jpg")
        print("wrote \(base).png and .jpg")
    }
}

@MainActor func renderPosters(_ outDir: String) throws {
    for spec in posterSpecs() {
        guard let img = familyPosterImage(spec) else { continue }
        let base = "\(outDir)/\(spec.filename)"
        try writePNG(img, to: "\(base).png")
        try writeJPEG(img, to: "\(base).jpg")
        print("wrote \(base).png and .jpg")
    }
}

@MainActor func renderLockScreen(_ outDir: String) throws {
    guard let img = lockScreenImage() else { return }
    let base = "\(outDir)/lyricscreen-lockscreen-4k"
    try writePNG(img, to: "\(base).png")
    try writeJPEG(img, to: "\(base).jpg")
    print("wrote \(base).png and .jpg")
}

@MainActor func renderDiagram(_ outDir: String) throws {
    guard let img = diagramImage() else { return }
    let path = "\(outDir)/lyricscreen-how-it-works-4k.png"
    try writePNG(img, to: path)
    print("wrote \(path)")
}

@MainActor func renderAllImages(_ outDir: String) throws {
    try FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
    guard let wall = wallImage(time: 5.2) else { return }
    let wallBase = "\(outDir)/lyricscreen-38-styles-wall-4k"
    try writePNG(wall, to: "\(wallBase).png")
    try writeJPEG(wall, to: "\(wallBase).jpg")
    print("wrote \(wallBase).png and .jpg")
    try renderStills(outDir)
    try renderPosters(outDir)
    try renderLockScreen(outDir)
    try renderDiagram(outDir)
}

let args = CommandLine.arguments
MainActor.assumeIsolated {
    do {
        guard args.count >= 2 else {
            print("usage: record4k wall <out.png> | stills <outdir> | posters <outdir> | lock <out.jpg> | diagram <out.png> | images <outdir> | wallvideo <out.mp4> [sec] [mbps] [fps] | reel <out.mp4> all|showpieces [sec] [mbps] [fps] | bench")
            exit(2)
        }
        switch args[1] {
        case "wall":
            guard args.count >= 3, let img = wallImage(time: 5.2) else { exit(2) }
            try writePNG(img, to: args[2])
            print("wrote \(args[2])")
        case "wallvideo":
            guard args.count >= 3 else { exit(2) }
            let sec = args.count > 3 ? Double(args[3]) ?? 18.0 : 18.0
            let mbps = args.count > 4 ? Int(args[4]) ?? 14 : 14
            if args.count > 5, let f = Int32(args[5]), f > 0 { fps = f }
            try makeWallVideo(path: args[2], seconds: sec, bitrateMbps: mbps)
        case "stills":
            guard args.count >= 3 else { exit(2) }
            try renderStills(args[2])
        case "posters":
            guard args.count >= 3 else { exit(2) }
            try renderPosters(args[2])
        case "lock":
            guard args.count >= 3 else { exit(2) }
            guard let img = lockScreenImage() else { exit(2) }
            try writeJPEG(img, to: args[2])
            print("wrote \(args[2])")
        case "diagram":
            guard args.count >= 3 else { exit(2) }
            guard let img = diagramImage() else { exit(2) }
            try writePNG(img, to: args[2])
            print("wrote \(args[2])")
        case "images":
            guard args.count >= 3 else { exit(2) }
            try renderAllImages(args[2])
        case "reel":
            guard args.count >= 4 else { exit(2) }
            let ids: [StyleID]
            let badge: String
            if args[3] == "showpieces" {
                ids = [.construction, .cables, .hyperspace, .flame, .origami, .mosaic, .djBooth, .darts, .cooking]
                badge = "SHOWPIECES"
            } else {
                ids = StyleID.allCases
                badge = "38 STYLES"
            }
            let seconds = args.count > 4 ? Double(args[4]) ?? 2.2 : 2.2
            let mbps = args.count > 5 ? Int(args[5]) ?? 14 : 14
            if args.count > 6, let f = Int32(args[6]), f > 0 { fps = f }
            try makeReel(path: args[2], ids: ids, badge: badge, secondsPerStyle: seconds, bitrateMbps: mbps)
        case "bench":
            let ids: [StyleID] = [.darts, .djBooth, .cooking, .flame, .constellation]
            for id in ids {
                let entry = makeEntry(id, canvas: CGSize(width: CGFloat(vw), height: CGFloat(vh)))
                let t0 = Date()
                var ok = 0
                for f in 0..<8 {
                    let view = ReelFrameView(entry: entry, time: heroTime(id) + Double(f) / Double(fps), index: 0, total: 38, badge: "BENCH", overlayOpacity: 1)
                    if renderImage(view) != nil { ok += 1 }
                }
                print(String(format: "%@ %.1f ms/frame (%d/8)", id.rawValue, Date().timeIntervalSince(t0) / 8 * 1000, ok))
            }
        default:
            exit(2)
        }
    } catch {
        fputs("error: \(error)\n", stderr)
        exit(1)
    }
}
