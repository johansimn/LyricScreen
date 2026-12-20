// Turns a tools/capture4k.sh folder into the README's media (see tools/readme-media.sh).
//
//   edit stills <capture-dir> <out-dir> [--width 1920] [--quality 0.84]
//        <style>.png → <out-dir>/<kebab-style>.jpg at the given width
//   edit wall <capture-dir> <out.jpg>
//        every style's hero frame on one 3840 × 2160 sheet
//   edit clip <capture-dir> <out.mp4> --styles a,b@1.2-4.6,c [--size 1920x1080] [--mbps 6]
//        [--from 0.2] [--to 4.4] [--fade 0.3] [--max-mb 9.3]
//        the styles' clips back to back with crossfades, each labelled with its family and name,
//        H.264 at 60 fps; --from / --to (or style@from-to) pick the seconds of each capture to use;
//        --max-mb sets the bitrate from the clip's length so the file stays under that size
//
// Every output frame comes from exactly one captured frame (or two, during a crossfade), in order,
// at 60 fps: the timing of the capture is kept as it is.

import AppKit
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreMedia
import CoreVideo

setvbuf(stdout, nil, _IOLBF, 0)

let styleInfo: [String: (title: String, family: String)] = [
    "ship": ("Ship", "Kinetic Type"), "fisheye": ("Fisheye", "Kinetic Type"), "visual": ("Visual", "Kinetic Type"),
    "fisheyeVisual": ("Fisheye Visual", "Kinetic Type"),
    "codestyle": ("Codestyle", "Motion Scenes"), "codestyleVisual": ("Codestyle Visual", "Motion Scenes"),
    "branches": ("Branches", "Motion Scenes"), "web": ("Web", "Motion Scenes"), "constellation": ("Constellation", "Motion Scenes"),
    "typeset": ("Typeset", "Motion Scenes"), "typesetInverted": ("Typeset Inverted", "Motion Scenes"),
    "messages": ("Messages", "Phone Screens"), "money": ("Money", "Phone Screens"), "map": ("Map", "Phone Screens"),
    "japanMap": ("Japan 3D", "Phone Screens"), "notifications": ("Notifications", "Phone Screens"),
    "aurora": ("Aurora", "Visualizers"), "ink": ("Ink", "Visualizers"), "neon": ("Neon", "Visualizers"),
    "matrix": ("Departures", "Visualizers"), "vinyl": ("Vinyl", "Visualizers"), "stardust": ("Stardust", "Visualizers"),
    "prism": ("Prism", "Visualizers"), "rain": ("Rain", "Visualizers"), "orbit": ("Orbit", "Visualizers"),
    "scope": ("Scope", "Visualizers"), "liquidGlass": ("Liquid Glass", "Visualizers"), "halo": ("Halo", "Visualizers"),
    "spatial": ("Spatial", "Visualizers"),
    "construction": ("Construction", "Showpieces"), "cables": ("Cables", "Showpieces"), "hyperspace": ("Hyperspace", "Showpieces"),
    "flame": ("Flame", "Showpieces"), "origami": ("Origami", "Showpieces"), "mosaic": ("Mosaic", "Showpieces"),
    "djBooth": ("DJ Booth", "Showpieces"), "darts": ("Darts", "Showpieces"), "slime": ("Slime", "Showpieces"),
    "cereal": ("Cereal", "Showpieces"), "stainedGlass": ("Stained Glass", "Showpieces"), "fireworks": ("Fireworks", "Showpieces"),
]
let readmeOrder = ["ship", "fisheye", "visual", "fisheyeVisual", "codestyle", "codestyleVisual", "branches", "web",
                   "constellation", "typeset", "typesetInverted", "messages", "money", "map", "japanMap", "notifications",
                   "aurora", "ink", "neon", "matrix", "vinyl", "stardust", "prism", "rain", "orbit", "scope", "liquidGlass",
                   "halo", "spatial", "construction", "cables", "hyperspace", "flame", "origami", "mosaic", "djBooth",
                   "darts", "slime", "cereal", "stainedGlass", "fireworks"]

func kebab(_ id: String) -> String {
    id.reduce(into: "") { s, c in
        if c.isUppercase { s += "-" + c.lowercased() } else { s.append(c) }
    }
}

let fps = 60
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
let ci = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!,
                             .outputColorSpace: sRGB, .cacheIntermediates: false])

var args = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    let v = args[i + 1]
    args.removeSubrange(i...(i + 1))
    return v
}

func fail(_ s: String) -> Never { print(s); exit(1) }

func scaled(_ image: CIImage, width: CGFloat) -> CIImage {
    let s = width / image.extent.width
    guard abs(s - 1) > 0.0001 else { return image }
    let f = CIFilter.lanczosScaleTransform()
    f.inputImage = image
    f.scale = Float(s)
    f.aspectRatio = 1
    return f.outputImage!.cropped(to: CGRect(x: 0, y: 0, width: width.rounded(), height: (image.extent.height * s).rounded()))
}

/// Draws into a new CIImage with AppKit (y up), at `size` pixels.
func drawn(_ size: CGSize, _ body: (CGContext) -> Void) -> CIImage {
    let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                        space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    body(ctx)
    NSGraphicsContext.restoreGraphicsState()
    return CIImage(cgImage: ctx.makeImage()!)
}

// MARK: stills

func stills(_ dir: String, _ out: String, width: CGFloat, quality: Double) {
    try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
    for id in readmeOrder {
        let src = URL(fileURLWithPath: dir).appendingPathComponent("\(id).png")
        guard let image = CIImage(contentsOf: src) else { print("missing \(id).png"); continue }
        let dst = URL(fileURLWithPath: out).appendingPathComponent("\(kebab(id)).jpg")
        let small = scaled(image, width: width)
        let options = [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): quality]
        do { try ci.writeJPEGRepresentation(of: small, to: dst, colorSpace: sRGB, options: options) }
        catch { fail("\(id): \(error)") }
    }
    print("wrote \(readmeOrder.count) stills to \(out)")
}

// MARK: wall

func wall(_ dir: String, _ out: String) {
    let W: CGFloat = 3840, H: CGFloat = 2160
    let cols = 7, rows = 6, gap: CGFloat = 10, side: CGFloat = 40, header: CGFloat = 210
    let tileW = ((W - 2 * side - CGFloat(cols - 1) * gap) / CGFloat(cols)).rounded(.down)
    let tileH = (tileW * 9 / 16).rounded(.down)
    let gridH = CGFloat(rows) * tileH + CGFloat(rows - 1) * gap
    let top = header + ((H - header - gridH - side) / 2).rounded()
    var canvas = CIImage(color: CIColor(red: 0.035, green: 0.035, blue: 0.045)).cropped(to: CGRect(x: 0, y: 0, width: W, height: H))
    let left = ((W - CGFloat(cols) * tileW - CGFloat(cols - 1) * gap) / 2).rounded()
    func origin(_ i: Int) -> CGPoint {
        let c = i % cols, r = i / cols
        return CGPoint(x: left + CGFloat(c) * (tileW + gap), y: H - top - CGFloat(r + 1) * tileH - CGFloat(r) * gap)
    }
    for (i, id) in readmeOrder.enumerated() {
        guard let image = CIImage(contentsOf: URL(fileURLWithPath: dir).appendingPathComponent("\(id).png")) else { continue }
        let o = origin(i)
        let tile = scaled(image, width: tileW).cropped(to: CGRect(x: 0, y: 0, width: tileW, height: tileH))
        let name = styleInfo[id]?.title ?? id
        let label = drawn(CGSize(width: tileW, height: tileH)) { _ in
            let shade = NSGradient(colors: [NSColor.black.withAlphaComponent(0.62), .clear])!
            shade.draw(in: NSRect(x: 0, y: 0, width: tileW, height: 70), angle: 90)
            let text = NSAttributedString(string: name, attributes: [
                .font: NSFont.systemFont(ofSize: 25, weight: .semibold),
                .foregroundColor: NSColor.white,
            ])
            text.draw(at: NSPoint(x: 16, y: 13))
        }
        canvas = label.composited(over: tile).transformed(by: CGAffineTransform(translationX: o.x, y: o.y)).composited(over: canvas)
    }
    // The 42nd cell and the header.
    let o = origin(readmeOrder.count)
    let brand = drawn(CGSize(width: W, height: H)) { _ in
        NSColor(white: 1, alpha: 0.06).setFill()
        NSBezierPath(roundedRect: NSRect(x: o.x, y: o.y, width: tileW, height: tileH), xRadius: 18, yRadius: 18).fill()
        let big = NSAttributedString(string: "41", attributes: [.font: NSFont.systemFont(ofSize: 120, weight: .bold),
                                                                  .foregroundColor: NSColor.white])
        big.draw(at: NSPoint(x: o.x + 28, y: o.y + tileH - 158))
        let small = NSAttributedString(string: "styles · 3840 × 2160 · 60 fps", attributes: [
            .font: NSFont.systemFont(ofSize: 26, weight: .medium), .foregroundColor: NSColor(white: 1, alpha: 0.7)])
        small.draw(at: NSPoint(x: o.x + 32, y: o.y + 30))
        let title = NSAttributedString(string: "LyricScreen", attributes: [.font: NSFont.systemFont(ofSize: 76, weight: .bold),
                                                                            .foregroundColor: NSColor.white])
        title.draw(at: NSPoint(x: left, y: H - 128))
        let sub = NSAttributedString(string: "Every style, recorded from the app's Full Screen at 4K", attributes: [
            .font: NSFont.systemFont(ofSize: 34, weight: .regular), .foregroundColor: NSColor(white: 1, alpha: 0.62)])
        sub.draw(at: NSPoint(x: left + 470, y: H - 112))
    }
    canvas = brand.composited(over: canvas)
    let options = [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.86]
    do { try ci.writeJPEGRepresentation(of: canvas, to: URL(fileURLWithPath: out), colorSpace: sRGB, options: options) }
    catch { fail("\(error)") }
    print("wrote \(out)")
}

// MARK: clip

/// One capture's frames from `from` to `to` (frame indices), as CIImages in order.
final class Source {
    let reader: AVAssetReader
    let output: AVAssetReaderTrackOutput
    var index = 0
    let from: Int, to: Int

    init(_ url: URL, from: Int, to: Int) {
        let asset = AVURLAsset(url: url)
        guard let track = asset.tracks(withMediaType: .video).first else { fail("no video in \(url.path)") }
        reader = try! AVAssetReader(asset: asset)
        output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:],
        ])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        reader.startReading()
        self.from = from
        self.to = to
    }

    var count: Int { to - from }

    func next() -> CIImage? {
        while let sample = output.copyNextSampleBuffer() {
            defer { index += 1 }
            guard index >= from else { continue }
            guard index < to, let buffer = sample.imageBuffer else { return nil }
            return CIImage(cvPixelBuffer: buffer, options: [.colorSpace: sRGB])
        }
        return nil
    }
}

func label(_ id: String, size: CGSize) -> CIImage {
    let k = size.height / 2160
    let info = styleInfo[id] ?? (id, "")
    return drawn(size) { _ in
        let family = NSAttributedString(string: info.family.uppercased(), attributes: [
            .font: NSFont.systemFont(ofSize: 27 * k, weight: .semibold), .kern: 2.6 * k,
            .foregroundColor: NSColor(white: 1, alpha: 0.66)])
        let title = NSAttributedString(string: info.title, attributes: [
            .font: NSFont.systemFont(ofSize: 56 * k, weight: .semibold), .foregroundColor: NSColor.white])
        let pad = 34 * k, gapX = 22 * k
        let w = pad + family.size().width + gapX + title.size().width + pad
        let h = 104 * k
        let rect = NSRect(x: 84 * k, y: 84 * k, width: w, height: h)
        NSColor(white: 0, alpha: 0.5).setFill()
        NSBezierPath(roundedRect: rect, xRadius: h / 2, yRadius: h / 2).fill()
        family.draw(at: NSPoint(x: rect.minX + pad, y: rect.midY - family.size().height / 2 + 1 * k))
        title.draw(at: NSPoint(x: rect.minX + pad + family.size().width + gapX, y: rect.midY - title.size().height / 2))
    }
}

func alphaed(_ image: CIImage, _ a: Double) -> CIImage {
    guard a < 1 else { return image }
    return image.applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: CGFloat(max(a, 0)))])
}

func clip(_ dir: String, _ out: String, specs: [String], size: CGSize, mbps requested: Double, maxMB: Double?,
          from: Double, to: Double, fade: Double) async {
    // "id" or "id@from-to" (seconds into the capture).
    let parsed: [(id: String, a: Int, b: Int)] = specs.map { spec in
        let parts = spec.split(separator: "@")
        var range = (from, to)
        if parts.count == 2 {
            let r = parts[1].split(separator: "-").compactMap { Double($0) }
            if r.count == 2 { range = (r[0], r[1]) }
        }
        return (String(parts[0]), Int((range.0 * Double(fps)).rounded()), Int((range.1 * Double(fps)).rounded()))
    }
    let ids = parsed.map(\.id)
    let x = Int(fade * Double(fps))
    let totalFrames = parsed.reduce(0) { $0 + $1.b - $1.a } - (parsed.count - 1) * x
    let seconds = Double(totalFrames) / Double(fps)
    // H.264's rate control overshoots short clips a little; leave room for it and the container.
    let mbps = maxMB.map { min(requested, 0.93 * $0 * 8 / seconds) } ?? requested
    print(String(format: "%@: %d styles, %.2f s, %.2f Mbps", (out as NSString).lastPathComponent, ids.count, seconds, mbps))
    let url = URL(fileURLWithPath: out)
    try? FileManager.default.removeItem(at: url)
    let writer = try! AVAssetWriter(outputURL: url, fileType: .mp4)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height),
        AVVideoColorPropertiesKey: [
            AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
            AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
            AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
        ],
        AVVideoCompressionPropertiesKey: [
            AVVideoAverageBitRateKey: Int(mbps * 1_000_000),
            AVVideoExpectedSourceFrameRateKey: fps,
            AVVideoMaxKeyFrameIntervalKey: 2 * fps,
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            AVVideoH264EntropyModeKey: AVVideoH264EntropyModeCABAC,
        ],
    ])
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height),
        kCVPixelBufferIOSurfacePropertiesKey as String: [:],
    ])
    writer.add(input)
    writer.startWriting()
    writer.startSession(atSourceTime: .zero)
    var n = 0
    func emit(_ image: CIImage) async {
        while !input.isReadyForMoreMediaData { try? await Task.sleep(for: .milliseconds(2)) }
        var pb: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &pb)
        guard let pb else { fail("no pixel buffer") }
        CVBufferSetAttachment(pb, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(pb, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2, .shouldPropagate)
        ci.render(image, to: pb, bounds: CGRect(origin: .zero, size: size), colorSpace: sRGB)
        guard adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(fps))) else {
            fail("append failed: \(writer.error?.localizedDescription ?? "")")
        }
        n += 1
    }
    let black = CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: size))
    func source(_ i: Int) -> Source {
        Source(URL(fileURLWithPath: dir).appendingPathComponent("\(ids[i]).mov"), from: parsed[i].a, to: parsed[i].b)
    }
    let labels = ids.map { label($0, size: size) }
    func prepared(_ image: CIImage, _ i: Int, _ k: Int, _ count: Int) -> CIImage {
        // The label fades in after the cut and out before the next one.
        let t = Double(k) / Double(fps), left = Double(count - k) / Double(fps)
        let la = min(1, max(0, (t - 0.15) / 0.25), max(0, (left - 0.1) / 0.25))
        let frame = scaled(image, width: size.width)
        return alphaed(labels[i], la).composited(over: frame)
    }
    var current = source(0)
    for i in ids.indices {
        let count = current.count
        var upcoming: Source?
        for k in (i == 0 ? 0 : x)..<count {
            guard let frame = current.next() else { fail("\(ids[i]): ran out of frames at \(k)") }
            var image = prepared(frame, i, k, count)
            if i + 1 < ids.count, k >= count - x {
                if upcoming == nil { upcoming = source(i + 1) }
                let j = k - (count - x)
                guard let other = upcoming?.next() else { fail("\(ids[i + 1]): no frames") }
                let p = Double(j + 1) / Double(x + 1)
                image = alphaed(prepared(other, i + 1, j, upcoming!.count), p).composited(over: image)
            }
            // Fade up from black at the start and down at the end.
            let fromStart = Double(n) / Double(fps)
            if i == 0, fromStart < 0.3 { image = alphaed(black, 1 - fromStart / 0.3).composited(over: image) }
            if i == ids.count - 1, count - k <= 18 { image = alphaed(black, Double(18 - (count - k) + 1) / 18).composited(over: image) }
            await emit(image)
        }
        if let upcoming { current = upcoming }
    }
    input.markAsFinished()
    await writer.finishWriting()
    let bytes = (try? FileManager.default.attributesOfItem(atPath: out)[.size] as? Int) ?? 0
    print(String(format: "wrote %@: %d frames, %.2f s, %.1f MB", out, n, Double(n) / Double(fps), Double(bytes) / 1e6))
}

// MARK: main

guard args.count >= 3 else {
    print("usage: edit stills|wall|clip <capture-dir> <out> [options]")
    exit(2)
}
let command = args.removeFirst()
switch command {
case "stills":
    let width = option("--width").flatMap(Double.init) ?? 1920
    let quality = option("--quality").flatMap(Double.init) ?? 0.84
    stills(args[0], args[1], width: width, quality: quality)
case "wall":
    wall(args[0], args[1])
case "clip":
    let specs = option("--styles").map { $0.split(separator: ",").map(String.init) } ?? readmeOrder
    let sizeParts = (option("--size") ?? "1920x1080").split(separator: "x").compactMap { Double($0) }
    let mbps = option("--mbps").flatMap(Double.init) ?? 6
    let maxMB = option("--max-mb").flatMap(Double.init)
    let from = option("--from").flatMap(Double.init) ?? 0.2
    let to = option("--to").flatMap(Double.init) ?? 4.4
    let fade = option("--fade").flatMap(Double.init) ?? 0.3
    let (dir, out) = (args[0], args[1])
    let done = DispatchSemaphore(value: 0)
    Task {
        await clip(dir, out, specs: specs, size: CGSize(width: sizeParts[0], height: sizeParts[1]), mbps: mbps,
                   maxMB: maxMB, from: from, to: to, fade: fade)
        done.signal()
    }
    done.wait()
default:
    print("unknown command \(command)")
    exit(2)
}
