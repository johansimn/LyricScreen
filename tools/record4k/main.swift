import AppKit
import AVFoundation
import Foundation
import SwiftUI

// Offline 4K renderer for LyricScreen media: stills, a 38-style wall, and style reels.
// Usage:
//   record4k wall <out.png>
//   record4k stills <outdir>
//   record4k reel <out.mp4> all|showpieces [secondsPerStyle] [bitrateMbps]
//   record4k bench

let vw = 3840
let vh = 2160
let fps: Int32 = 30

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
        ZStack(alignment: .bottomLeading) {
            if let brand {
                brand
            } else {
                Wallpaper()
                StageContentView(entry: entry, time: time)
                LinearGradient(
                    colors: [.clear, .black.opacity(0.74)],
                    startPoint: .center,
                    endPoint: .bottom
                )
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.id.family.uppercased())
                        .font(.system(size: 12, weight: .bold))
                        .tracking(1.2)
                        .foregroundStyle(.white.opacity(0.7))
                    Text(entry.id.title)
                        .font(.system(size: 25, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .padding(14)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 1.5)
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
        footer: "3840 × 2160  ·  30 fps  ·  Style preview",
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
        (.djBooth, "lyricscreen-dj-booth-4k.png"),
        (.darts, "lyricscreen-darts-4k.png"),
        (.cooking, "lyricscreen-cooking-4k.png"),
        (.flame, "lyricscreen-flame-4k.png"),
        (.mosaic, "lyricscreen-mosaic-4k.png"),
        (.constellation, "lyricscreen-constellation-4k.png"),
    ]
    let total = picks.count
    for (i, pick) in picks.enumerated() {
        let entry = makeEntry(pick.0, canvas: CGSize(width: CGFloat(vw), height: CGFloat(vh)))
        let view = ReelFrameView(entry: entry, time: heroTime(pick.0), index: i, total: total, badge: "4K SCREENSHOT", overlayOpacity: 1.0)
        guard let img = renderImage(view) else { continue }
        let path = "\(outDir)/\(pick.1)"
        try writePNG(img, to: path)
        print("wrote \(path)")
    }
}

let args = CommandLine.arguments
MainActor.assumeIsolated {
    do {
        guard args.count >= 2 else {
            print("usage: record4k wall <out.png> | stills <outdir> | reel <out.mp4> all|showpieces [sec] [mbps] | bench")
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
            try makeWallVideo(path: args[2], seconds: sec, bitrateMbps: mbps)
        case "stills":
            guard args.count >= 3 else { exit(2) }
            try renderStills(args[2])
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
