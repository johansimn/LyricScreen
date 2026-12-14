import AppKit
import SwiftUI

// Headless frame renderer for styles: tools/render.sh <style> <outdir> [t1 t2 ...]
// Draws the style over a lock-screen-like wallpaper at the given song times (default: a spread
// over the preview sample), checks determinism, and reports the CPU cost of a frame.
let args = CommandLine.arguments
guard args.count >= 3, let style = StyleID(rawValue: args[1]) else {
    print("usage: render <style> <outdir> [times...]   styles: \(StyleID.allCases.map(\.rawValue).joined(separator: " "))")
    exit(2)
}
let outDir = args[2]
let times = args.count > 3 ? args[3...].compactMap(Double.init) : [0.3, 0.9, 1.6, 2.6, 4.6, 5.8, 9.3, 12.6, 15.9, 18.4, 22.0, 25.5, 29.0]
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

let sample = StyleSample.lyrics
let timeline = LyricsTimeline(songID: "style-preview", lines: sample.lines, duration: StyleSample.length)

@MainActor func png<V: View>(_ v: V, size: CGSize) -> Data? {
    let wallpaper = LinearGradient(colors: [Color(red: 0.08, green: 0.10, blue: 0.20), Color(red: 0.28, green: 0.14, blue: 0.30)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
    let r = ImageRenderer(content: v.frame(width: size.width, height: size.height).background(wallpaper))
    r.scale = 1
    guard let cg = r.cgImage else { return nil }
    return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
}

MainActor.assumeIsolated {
    // The lock screen gives lyrics a wide band between the clock and the password field; the window
    // preview is a similar shape. Override with CANVAS=WxH.
    let dims = (ProcessInfo.processInfo.environment["CANVAS"] ?? "1512x560").split(separator: "x").compactMap { Double($0) }
    var env = StyleEnvironment(canvas: CGSize(width: dims.count == 2 ? dims[0] : 1512, height: dims.count == 2 ? dims[1] : 560))
    env.seed = stableHash(timeline.songID)
    if ProcessInfo.processInfo.environment["SURFACE"] == "fullScreen" { env.surface = .fullScreen }   // full screen
    let t0 = Date()
    let stage = PreparedStage.make(style, timeline, env)
    print(String(format: "%@ prepare: %.1f ms", style.rawValue, Date().timeIntervalSince(t0) * 1000))
    for t in times {
        let data = png(StageFrame(stage: stage, env: env, t: t), size: env.canvas)
        let path = "\(outDir)/\(style.rawValue)_\(String(format: "%05.2f", t)).png"
        try? data?.write(to: URL(fileURLWithPath: path))
        print("  t=\(t) demand=\(stage.demand(at: t, env: env)) -> \(path)")
    }
    let probe = times[times.count / 2]
    let a = png(StageFrame(stage: stage, env: env, t: probe), size: env.canvas)
    _ = png(StageFrame(stage: stage, env: env, t: probe + 7.3), size: env.canvas)
    let b = png(StageFrame(stage: stage, env: env, t: probe), size: env.canvas)
    print("  deterministic: \(a != nil && a == b)")
    var total = 0.0
    for i in 0..<20 {
        let r = ImageRenderer(content: StageFrame(stage: stage, env: env, t: probe + Double(i) / 60))
        let t1 = Date(); _ = r.cgImage; total += Date().timeIntervalSince(t1)
    }
    print(String(format: "  CPU frame (CoreGraphics, %.0fx%.0f@1x): %.2f ms avg", env.canvas.width, env.canvas.height, total / 20 * 1000))
}
