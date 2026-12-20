// Records LyricScreen's Full Screen frame by frame at 3840 × 2160 for the README.
//
//   tools/capture4k.sh <out-dir> [--styles aurora,flame] [--seconds 5] [--verify]
//
// A virtual 1920 × 1080 HiDPI display (3840 × 2160 pixels) is added while it runs, so the app draws
// every pixel itself and nothing appears on the real screens. The app is launched in capture mode
// (Sources/UI/CaptureMode.swift) on that display. For every frame the recorder asks for a style
// and an exact demo time and waits for the app to say the frame is on screen. A ScreenCaptureKit
// stream of the window runs throughout; the frame recorded is the newest one it shows once the
// stream has moved past the request. When the stream shows nothing new (the picture may not have
// changed, or the stream is late) the window is screenshot instead. It is appended at frame n / 60 s. No frame is dropped or repeated, however long rendering or recording
// takes. Out: <style>.mov (HEVC, 60 fps) and <style>.png (the hero frame) per style, plus frames.log.
//
// --verify also screenshots every frame 120 ms later and counts frames that differ from what was
// recorded (a frame that was not settled, or a stale one). It should print 0.

import AppKit
import AVFoundation
import CoreImage
import CoreMedia
import CoreVideo
import ScreenCaptureKit
import UniformTypeIdentifiers

setvbuf(stdout, nil, _IOLBF, 0)

// MARK: Styles

/// README order. `hero` is the frame used as the still; the clip covers the lyric line around it.
let allStyles: [(id: String, hero: Double)] = [
    ("ship", 5.2), ("fisheye", 5.2), ("visual", 5.2), ("fisheyeVisual", 5.2),
    ("codestyle", 5.2), ("codestyleVisual", 5.2), ("branches", 5.2), ("web", 5.2), ("constellation", 26.0),
    ("typeset", 5.2), ("typesetInverted", 5.2),
    ("messages", 5.2), ("money", 5.2), ("map", 22.0), ("japanMap", 21.8), ("notifications", 5.2),
    ("aurora", 5.2), ("ink", 5.2), ("neon", 5.2), ("matrix", 9.2), ("vinyl", 5.2), ("stardust", 5.2),
    ("prism", 5.2), ("rain", 5.2), ("orbit", 5.2), ("scope", 5.2), ("liquidGlass", 5.2), ("halo", 5.2),
    ("spatial", 5.2),
    ("construction", 5.2), ("cables", 5.2), ("hyperspace", 5.2), ("flame", 5.6), ("origami", 5.2),
    ("mosaic", 5.2), ("djBooth", 5.8), ("darts", 5.15), ("slime", 5.4), ("cereal", 5.4),
    ("stainedGlass", 5.6), ("fireworks", 5.4),
]

/// Line starts of the demo lyrics (Sources/Core/StyleSample.swift).
let lineStarts = [0.6, 4.4, 8.2, 11.6, 15.4, 17.8, 20.8, 24.6, 28.2]

/// The clip starts just before the line that holds the hero frame, so it shows the line arrive,
/// play and leave.
func clipStart(hero: Double) -> Double {
    (lineStarts.last { $0 <= hero } ?? 0) - 0.4
}

// MARK: Arguments

var args = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    let value = args[i + 1]
    args.removeSubrange(i...(i + 1))
    return value
}
let verify = args.contains("--verify")
args.removeAll { $0 == "--verify" }
let seconds = option("--seconds").flatMap(Double.init) ?? 5.0
let only = option("--styles").map { Set($0.split(separator: ",").map(String.init)) }
let appPath = option("--app") ?? "build/LyricScreen.app"
guard let outDir = args.first else {
    print("usage: capture4k <out-dir> [--styles a,b] [--seconds 5] [--verify] [--app build/LyricScreen.app]")
    exit(2)
}
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
let fps = 60
let pixelsWide = 3840, pixelsHigh = 2160
let styles = allStyles.filter { only?.contains($0.id) ?? true }
guard !styles.isEmpty else { print("no such styles"); exit(2) }

let logURL = URL(fileURLWithPath: outDir).appendingPathComponent("frames.log")
FileManager.default.createFile(atPath: logURL.path, contents: nil)
let logHandle = try FileHandle(forWritingTo: logURL)
func log(_ s: String) {
    print(s)
    logHandle.write((s + "\n").data(using: .utf8)!)
}

// MARK: Virtual display

@MainActor func makeVirtualDisplay() -> CGVirtualDisplay? {
    let descriptor = CGVirtualDisplayDescriptor()
    descriptor.queue = DispatchQueue.main
    descriptor.name = "LyricScreen 4K capture"
    descriptor.maxPixelsWide = UInt32(pixelsWide)
    descriptor.maxPixelsHigh = UInt32(pixelsHigh)
    descriptor.sizeInMillimeters = CGSize(width: 600, height: 340)
    descriptor.productID = 0x4C53
    descriptor.vendorID = 0x4C53
    descriptor.serialNum = 0x0004
    descriptor.terminationHandler = { _, _ in }
    guard let display = CGVirtualDisplay(descriptor: descriptor) else { return nil }
    let settings = CGVirtualDisplaySettings()
    settings.hiDPI = 1
    // Listing the half-size mode makes macOS offer it at 2x: 1920 × 1080 points, 3840 × 2160 pixels.
    settings.modes = [CGVirtualDisplayMode(width: UInt32(pixelsWide), height: UInt32(pixelsHigh), refreshRate: 60),
                      CGVirtualDisplayMode(width: UInt32(pixelsWide / 2), height: UInt32(pixelsHigh / 2), refreshRate: 60)]
    guard display.apply(settings) else { return nil }
    return display
}

/// Switches only the virtual display to 1920 × 1080 points at 2x, for this login session. Its
/// modes appear a few seconds after it is created.
func useHiDPIMode(_ id: CGDirectDisplayID) async -> Bool {
    let opts = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
    var found: CGDisplayMode?
    for _ in 0..<40 {
        let modes = (CGDisplayCopyAllDisplayModes(id, opts) as? [CGDisplayMode]) ?? []
        found = modes.first { $0.width == pixelsWide / 2 && $0.height == pixelsHigh / 2 && $0.pixelWidth == pixelsWide }
        if found != nil { break }
        try? await Task.sleep(for: .milliseconds(250))
    }
    guard let mode = found else { return false }
    var config: CGDisplayConfigRef?
    CGBeginDisplayConfiguration(&config)
    CGConfigureDisplayWithDisplayMode(config, id, mode, nil)
    return CGCompleteDisplayConfiguration(config, .forSession) == .success
}

// MARK: Talking to the app

let requestName = Notification.Name("local.lyricscreen.capture.frame")
let shownName = Notification.Name("local.lyricscreen.capture.shown")

@MainActor final class Acks {
    var waiting: [Int: CheckedContinuation<Bool, Never>] = [:]
    var nextID = 1

    init() {
        DistributedNotificationCenter.default().addObserver(forName: shownName, object: nil, queue: .main) { note in
            let id = note.userInfo?["id"] as? Int
            MainActor.assumeIsolated {
                guard let id, let c = self.waiting.removeValue(forKey: id) else { return }
                c.resume(returning: true)
            }
        }
    }

    /// Asks for one frame and returns once the app has it on screen (false after `timeout`).
    func show(style: String, t: Double, timeout: Double) async -> Bool {
        let id = nextID
        nextID += 1
        return await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            waiting[id] = c
            DistributedNotificationCenter.default().postNotificationName(
                requestName, object: nil, userInfo: ["id": id, "style": style, "t": t], deliverImmediately: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) {
                MainActor.assumeIsolated {
                    if let c = self.waiting.removeValue(forKey: id) { c.resume(returning: false) }
                }
            }
        }
    }
}

// MARK: Writing

final class ClipWriter {
    let writer: AVAssetWriter
    let input: AVAssetWriterInput
    let adaptor: AVAssetWriterInputPixelBufferAdaptor
    var frames = 0

    init(url: URL) throws {
        try? FileManager.default.removeItem(at: url)
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: pixelsWide,
            AVVideoHeightKey: pixelsHigh,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 160_000_000,
                AVVideoExpectedSourceFrameRateKey: fps,
                AVVideoMaxKeyFrameIntervalKey: fps,
            ],
        ])
        input.expectsMediaDataInRealTime = false
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? NSError(domain: "capture4k", code: 1) }
        writer.startSession(atSourceTime: .zero)
    }

    func append(_ buffer: CVPixelBuffer) async throws {
        while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)) }
        guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frames), timescale: CMTimeScale(fps))) else {
            throw writer.error ?? NSError(domain: "capture4k", code: 2)
        }
        frames += 1
    }

    func finish() async {
        input.markAsFinished()
        await writer.finishWriting()
    }
}

func writePNG(_ buffer: CVPixelBuffer, to url: URL) {
    let image = CIImage(cvPixelBuffer: buffer)
    let context = CIContext()
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    try? context.writePNGRepresentation(of: image, to: url, format: .RGBA8, colorSpace: space)
}

/// Fraction of sampled pixels that differ between two frames (cheap, every 7th pixel of every 5th row).
func difference(_ a: CVPixelBuffer, _ b: CVPixelBuffer) -> Double {
    CVPixelBufferLockBaseAddress(a, .readOnly); CVPixelBufferLockBaseAddress(b, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(a, .readOnly); CVPixelBufferUnlockBaseAddress(b, .readOnly) }
    guard let pa = CVPixelBufferGetBaseAddress(a), let pb = CVPixelBufferGetBaseAddress(b) else { return 1 }
    let w = CVPixelBufferGetWidth(a), h = CVPixelBufferGetHeight(a)
    let ra = CVPixelBufferGetBytesPerRow(a), rb = CVPixelBufferGetBytesPerRow(b)
    var differ = 0, total = 0
    for y in stride(from: 0, to: h, by: 5) {
        let rowA = pa.advanced(by: y * ra).assumingMemoryBound(to: UInt32.self)
        let rowB = pb.advanced(by: y * rb).assumingMemoryBound(to: UInt32.self)
        for x in stride(from: 0, to: w, by: 7) {
            total += 1
            if rowA[x] != rowB[x] { differ += 1 }
        }
    }
    return Double(differ) / Double(max(total, 1))
}

// MARK: Stream

/// Keeps the newest complete frame of the window's stream, with the host time it was displayed.
final class StreamTap: NSObject, SCStreamOutput, @unchecked Sendable {
    private let lock = NSLock()
    private var latest: (buffer: CVPixelBuffer, displayed: UInt64)?

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sample.isValid,
              let infos = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let info = infos.first, let raw = info[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
              let buffer = sample.imageBuffer else { return }
        let displayed = (info[.displayTime] as? UInt64) ?? mach_absolute_time()
        lock.lock(); latest = (buffer, displayed); lock.unlock()
    }

    /// The newest frame, and whether it was displayed at or after `host`.
    func newest(since host: UInt64) -> (CVPixelBuffer, Bool)? {
        lock.lock(); defer { lock.unlock() }
        return latest.map { ($0.buffer, $0.displayed >= host) }
    }
}

/// A private copy, so the stream's buffer goes straight back to it.
func copied(_ src: CVPixelBuffer, pool: CVPixelBufferPool) -> CVPixelBuffer? {
    var out: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out)
    guard let dst = out else { return nil }
    CVPixelBufferLockBaseAddress(src, .readOnly); CVPixelBufferLockBaseAddress(dst, [])
    defer { CVPixelBufferUnlockBaseAddress(src, .readOnly); CVPixelBufferUnlockBaseAddress(dst, []) }
    guard let s = CVPixelBufferGetBaseAddress(src), let d = CVPixelBufferGetBaseAddress(dst) else { return nil }
    let rs = CVPixelBufferGetBytesPerRow(src), rd = CVPixelBufferGetBytesPerRow(dst)
    let row = min(rs, rd, pixelsWide * 4)
    for y in 0..<min(CVPixelBufferGetHeight(src), pixelsHigh) {
        memcpy(d.advanced(by: y * rd), s.advanced(by: y * rs), row)
    }
    CVBufferPropagateAttachments(src, dst)
    return dst
}

// MARK: Run

@MainActor func run() async -> Int32 {
    guard let display = makeVirtualDisplay() else { log("could not create the virtual display"); return 1 }
    let displayID = display.displayID
    guard await useHiDPIMode(displayID) else { log("no 1920x1080 HiDPI mode on the virtual display"); return 1 }
    try? await Task.sleep(for: .seconds(1.5))
    log("virtual display \(displayID): \(CGDisplayPixelsWide(displayID))x\(CGDisplayPixelsHigh(displayID)) pt")

    // Launch the app in capture mode on that display.
    let app = Process()
    app.executableURL = URL(fileURLWithPath: appPath).appendingPathComponent("Contents/MacOS/LyricScreen")
    var env = ProcessInfo.processInfo.environment
    env["LYRICSCREEN_CAPTURE"] = "1"
    env["LYRICSCREEN_CAPTURE_DISPLAY"] = String(displayID)
    app.environment = env
    let appLog = URL(fileURLWithPath: outDir).appendingPathComponent("app.log")
    FileManager.default.createFile(atPath: appLog.path, contents: nil)
    app.standardOutput = try? FileHandle(forWritingTo: appLog)
    app.standardError = app.standardOutput
    do { try app.run() } catch { log("could not launch \(appPath): \(error)"); return 1 }
    defer { app.terminate() }

    // Find its window.
    var window: SCWindow?
    for _ in 0..<60 {
        try? await Task.sleep(for: .milliseconds(500))
        let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        window = content?.windows.first {
            $0.owningApplication?.processID == app.processIdentifier && $0.frame.width >= 1900 && $0.frame.height >= 1000
        }
        if window != nil { break }
    }
    guard let window else { log("the app's capture window never appeared (see app.log)"); return 1 }
    log("window \(window.windowID): \(Int(window.frame.width))x\(Int(window.frame.height)) pt")

    let filter = SCContentFilter(desktopIndependentWindow: window)
    let config = SCStreamConfiguration()
    config.width = pixelsWide
    config.height = pixelsHigh
    config.pixelFormat = kCVPixelFormatType_32BGRA
    config.colorSpaceName = CGColorSpace.sRGB
    config.showsCursor = false
    config.scalesToFit = false
    config.ignoreShadowsSingleWindow = true
    config.captureResolution = .best
    config.minimumFrameInterval = CMTime(value: 1, timescale: 240)
    config.queueDepth = 6

    let tap = StreamTap()
    let stream = SCStream(filter: filter, configuration: config, delegate: nil)
    do {
        try stream.addStreamOutput(tap, type: .screen, sampleHandlerQueue: DispatchQueue(label: "capture4k.stream"))
        try await stream.startCapture()
    } catch { log("could not start the stream: \(error.localizedDescription)"); return 1 }
    defer { Task { try? await stream.stopCapture() } }
    var poolOut: CVPixelBufferPool?
    CVPixelBufferPoolCreate(nil, nil, [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: pixelsWide, kCVPixelBufferHeightKey as String: pixelsHigh,
        kCVPixelBufferIOSurfacePropertiesKey as String: [:],
    ] as CFDictionary, &poolOut)
    guard let pool = poolOut else { log("no pixel buffer pool"); return 1 }

    /// The frame on screen after a request sent at `host` that the app has answered. Once the stream
    /// shows anything from then on, a little more time lets it catch up with the app's last change
    /// and its newest frame is taken. If it shows nothing new within 150 ms, the window is screenshot.
    func frame(since host: UInt64) async throws -> (CVPixelBuffer, fresh: Bool) {
        let deadline = Date().addingTimeInterval(0.15)
        while Date() < deadline {
            if let (_, fresh) = tap.newest(since: host), fresh {
                try await Task.sleep(for: .milliseconds(25))
                guard let (buffer, _) = tap.newest(since: host) else { break }
                return (try checked(buffer), true)
            }
            try await Task.sleep(for: .milliseconds(1))
        }
        return (try await grab(), false)
    }

    func checked(_ buffer: CVPixelBuffer) throws -> CVPixelBuffer {
        guard CVPixelBufferGetWidth(buffer) == pixelsWide, CVPixelBufferGetHeight(buffer) == pixelsHigh else {
            throw NSError(domain: "capture4k", code: 4, userInfo: [NSLocalizedDescriptionKey:
                "frame is \(CVPixelBufferGetWidth(buffer))x\(CVPixelBufferGetHeight(buffer))"])
        }
        guard let own = copied(buffer, pool: pool) else { throw NSError(domain: "capture4k", code: 6) }
        return own
    }

    @Sendable func grab() async throws -> CVPixelBuffer {
        let sample = try await SCScreenshotManager.captureSampleBuffer(contentFilter: filter, configuration: config)
        guard let buffer = sample.imageBuffer else { throw NSError(domain: "capture4k", code: 3) }
        guard CVPixelBufferGetWidth(buffer) == pixelsWide, CVPixelBufferGetHeight(buffer) == pixelsHigh else {
            throw NSError(domain: "capture4k", code: 4, userInfo: [NSLocalizedDescriptionKey:
                "frame is \(CVPixelBufferGetWidth(buffer))x\(CVPixelBufferGetHeight(buffer))"])
        }
        return buffer
    }

    let acks = Acks()
    let frameCount = Int((seconds * Double(fps)).rounded())
    var unsettled = 0
    for (index, style) in styles.enumerated() {
        let start = clipStart(hero: style.hero)
        let heroFrame = Int(((style.hero - start) * Double(fps)).rounded())
        // Warm up: lay the style out and let it settle on its first frame.
        guard await acks.show(style: style.id, t: start, timeout: 30) else { log("\(style.id): no answer"); return 1 }
        try? await Task.sleep(for: .milliseconds(400))
        _ = await acks.show(style: style.id, t: start, timeout: 10)

        let url = URL(fileURLWithPath: outDir).appendingPathComponent("\(style.id).mov")
        let writer: ClipWriter
        do { writer = try ClipWriter(url: url) } catch { log("\(style.id): \(error)"); return 1 }
        let began = Date()
        var slowest = 0.0, waitTotal = 0.0, grabTotal = 0.0, screenshots = 0
        for f in 0..<frameCount {
            let t = start + Double(f) / Double(fps)
            let asked = Date()
            let host = mach_absolute_time()
            var ok = await acks.show(style: style.id, t: t, timeout: 10)
            if !ok { ok = await acks.show(style: style.id, t: t, timeout: 20) }
            guard ok else { log("\(style.id): frame \(f) never shown"); return 1 }
            let shown = Date()
            waitTotal += shown.timeIntervalSince(asked)
            do {
                let (buffer, fresh) = try await frame(since: host)
                if !fresh { screenshots += 1 }
                grabTotal += Date().timeIntervalSince(shown)
                if verify {
                    try? await Task.sleep(for: .milliseconds(120))
                    let again = try await grab()
                    let d = difference(buffer, again)
                    if d > 0 {
                        unsettled += 1
                        log(String(format: "  %@ frame %d (%@) differs from a later screenshot (%.4f)", style.id, f,
                                   fresh ? "stream" : "screenshot", d))
                    }
                }
                try await writer.append(buffer)
                if f == heroFrame {
                    writePNG(buffer, to: URL(fileURLWithPath: outDir).appendingPathComponent("\(style.id).png"))
                }
            } catch {
                log("\(style.id): frame \(f): \(error.localizedDescription)")
                return 1
            }
            slowest = max(slowest, Date().timeIntervalSince(asked))
        }
        await writer.finish()
        let took = Date().timeIntervalSince(began)
        log(String(format: "%2d/%d %@: %d frames from t=%.2f s, %d screenshot, %.0f ms a frame (app %.0f, frame %.0f, slowest %.0f ms)",
                   index + 1, styles.count, style.id, writer.frames, start, screenshots, 1000 * took / Double(frameCount),
                   1000 * waitTotal / Double(frameCount), 1000 * grabTotal / Double(frameCount), 1000 * slowest))
    }
    if verify { log("frames that differ from a later screenshot: \(unsettled)") }
    _ = display   // keep the virtual display alive until here
    return 0
}

Task { @MainActor in
    let code = await run()
    exit(code)
}
dispatchMain()
