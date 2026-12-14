import AppKit
import SwiftUI

// Smoothness probe: tools/smooth.sh <style> [from] [seconds] [fps]
// Renders a style frame by frame (default: the whole 32 s preview sample at 120 fps, at half size)
// and reports what a viewer would see as jank:
//   pops      a frame that changes far more than its neighbours (something jumps instead of moving)
//   holds     runs of identical frames inside motion (stepping / quantised time: looks like low fps)
//   sleeps    demand() says idle (or a low fps) while the picture is still changing: the live
//             display link would stop and the motion would freeze, then jump
//   cost      CPU time of a frame (CoreGraphics renderer, full size), p50 / p95 / max
// Env: CANVAS=WxH (default 1512x560), SCALE (render scale for the diff pass, default 0.5),
//      DUMP=dir (writes the frames around each pop as PNGs).
let args = CommandLine.arguments
guard args.count >= 2, let style = StyleID(rawValue: args[1]) else {
    print("usage: smooth <style> [from] [seconds] [fps]   styles: \(StyleID.allCases.map(\.rawValue).joined(separator: " "))")
    exit(2)
}
let from = args.count > 2 ? Double(args[2]) ?? 0 : 0
let seconds = args.count > 3 ? Double(args[3]) ?? StyleSample.length : StyleSample.length
let fps = args.count > 4 ? Double(args[4]) ?? 120 : 120
let environment = ProcessInfo.processInfo.environment
let scale = Double(environment["SCALE"] ?? "0.5") ?? 0.5
let dump = environment["DUMP"]

let timeline = LyricsTimeline(songID: "style-preview", lines: StyleSample.lyrics.lines, duration: StyleSample.length)

struct Frame { let t: Double; let pixels: [UInt8]; let demand: FrameDemand }

@MainActor func pixels(_ stage: PreparedStage, _ env: StyleEnvironment, t: Double, scale: Double) -> (bytes: [UInt8], image: CGImage)? {
    let wallpaper = LinearGradient(colors: [Color(red: 0.08, green: 0.10, blue: 0.20), Color(red: 0.28, green: 0.14, blue: 0.30)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
    let r = ImageRenderer(content: StageFrame(stage: stage, env: env, t: t)
        .frame(width: env.canvas.width, height: env.canvas.height).background(wallpaper))
    r.scale = scale
    guard let cg = r.cgImage else { return nil }
    let w = cg.width, h = cg.height
    var buf = [UInt8](repeating: 0, count: w * h * 4)
    let ok = buf.withUnsafeMutableBytes { raw -> Bool in
        guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        return true
    }
    return ok ? (buf, cg) : nil
}

/// Mean absolute difference per channel, 0...255.
func diff(_ a: [UInt8], _ b: [UInt8]) -> Double {
    guard a.count == b.count, !a.isEmpty else { return 0 }
    var s = 0
    a.withUnsafeBufferPointer { pa in b.withUnsafeBufferPointer { pb in
        for i in stride(from: 0, to: pa.count, by: 1) { s += abs(Int(pa[i]) - Int(pb[i])) }
    } }
    return Double(s) / Double(a.count)
}

func percentile(_ xs: [Double], _ p: Double) -> Double {
    guard !xs.isEmpty else { return 0 }
    let s = xs.sorted()
    return s[min(s.count - 1, Int(Double(s.count - 1) * p))]
}

func save(_ image: CGImage, _ path: String) {
    try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}

MainActor.assumeIsolated {
    let dims = (environment["CANVAS"] ?? "1512x560").split(separator: "x").compactMap { Double($0) }
    var env = StyleEnvironment(canvas: CGSize(width: dims.count == 2 ? dims[0] : 1512, height: dims.count == 2 ? dims[1] : 560))
    env.seed = stableHash(timeline.songID)
    let stage = PreparedStage.make(style, timeline, env)

    let n = Int(seconds * fps)
    var diffs: [Double] = []
    var demands: [FrameDemand] = []
    var times: [Double] = []
    var prev: [UInt8]? = nil
    var images: [Int: CGImage] = [:]
    for i in 0...n {
        let t = from + Double(i) / fps
        guard let (px, img) = pixels(stage, env, t: t, scale: scale) else { continue }
        if let p = prev { diffs.append(diff(p, px)) } else { diffs.append(0) }
        demands.append(stage.demand(at: t, env: env))
        times.append(t)
        prev = px
        if dump != nil { images[i] = img }
        if dump == nil { images.removeAll() }
    }

    // Pops: a frame-to-frame change far above the local median of its neighbours.
    var pops: [(t: Double, d: Double, ratio: Double, i: Int)] = []
    for i in 1..<diffs.count {
        let lo = max(1, i - 8), hi = min(diffs.count - 1, i + 8)
        let around = (lo...hi).filter { $0 != i }.map { diffs[$0] }
        let med = max(percentile(around, 0.5), 0.02)
        if diffs[i] > 0.35, diffs[i] / med > 5 { pops.append((times[i], diffs[i], diffs[i] / med, i)) }
    }
    // Holds: identical frames while the frames around them move (motion stepping below fps).
    var holds = 0, moving = 0
    for i in 2..<max(diffs.count - 1, 2) where diffs[i - 1] > 0.01 || diffs[i + 1] > 0.01 {
        moving += 1
        if diffs[i] == 0 { holds += 1 }
    }
    // Sleeps: demand says nothing moves (or a low rate) but the picture changes.
    var sleeps: [(t: Double, d: Double, what: String)] = []
    for i in 1..<diffs.count where diffs[i] > 0.02 {
        switch demands[i - 1] {
        case .idle(let until):
            if until == nil || times[i] < until! - 1e-6 { sleeps.append((times[i], diffs[i], "idle(until: \(until.map { String(format: "%.2f", $0) } ?? "nil"))")) }
        case .animating(let f) where f < 50 && diffs[i] > 0.25:
            sleeps.append((times[i], diffs[i], "animating(fps: \(Int(f)))"))
        default: break
        }
    }
    // Cost at full size.
    var costs: [Double] = []
    for i in stride(from: 0, to: times.count, by: max(1, times.count / 120)) {
        let r = ImageRenderer(content: StageFrame(stage: stage, env: env, t: times[i]))
        r.scale = 1
        let c0 = Date(); _ = r.cgImage; costs.append(Date().timeIntervalSince(c0) * 1000)
    }

    print(String(format: "%@  %.1f-%.1f s @ %.0f fps, canvas %.0fx%.0f", style.rawValue, from, from + seconds, fps, env.canvas.width, env.canvas.height))
    print(String(format: "  cost ms: p50 %.2f  p95 %.2f  max %.2f", percentile(costs, 0.5), percentile(costs, 0.95), costs.max() ?? 0))
    print(String(format: "  motion: %d moving frames, %d held (%.0f%%)", moving, holds, moving > 0 ? Double(holds) / Double(moving) * 100 : 0))
    print("  pops: \(pops.count)")
    for p in pops.sorted(by: { $0.ratio > $1.ratio }).prefix(12) {
        print(String(format: "    t=%.3f  diff %.2f  (%.0fx local median)", p.t, p.d, p.ratio))
        if let dir = dump {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            for k in [p.i - 1, p.i] { if let im = images[k] { save(im, String(format: "%@/%@_%07.3f.png", dir, style.rawValue, times[k])) } }
        }
    }
    print("  sleeps: \(sleeps.count)")
    for s in sleeps.prefix(12) { print(String(format: "    t=%.3f  diff %.2f  while %@", s.t, s.d, s.what)) }
}
