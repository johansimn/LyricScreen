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

let albumPresets: [String: (LyricColors, AlbumBackground)] = [
    "warm": (LyricColors(text: RGBA(1, 0.95, 0.90, 0.94), highlight: RGBA(1.0, 0.62, 0.30), secondary: RGBA(1, 0.86, 0.76, 0.40)),
             AlbumBackground(shadow: RGBA(0.10, 0.04, 0.03), surface: RGBA(0.34, 0.13, 0.07), light: RGBA(0.96, 0.64, 0.40))),
    "blue": (LyricColors(text: RGBA(0.92, 0.96, 1, 0.94), highlight: RGBA(0.42, 0.78, 1.0), secondary: RGBA(0.78, 0.88, 1, 0.40)),
             AlbumBackground(shadow: RGBA(0.02, 0.05, 0.10), surface: RGBA(0.07, 0.20, 0.36), light: RGBA(0.55, 0.78, 0.98))),
    "green": (LyricColors(text: RGBA(0.93, 1, 0.92, 0.94), highlight: RGBA(0.58, 0.95, 0.48), secondary: RGBA(0.82, 0.95, 0.80, 0.40)),
              AlbumBackground(shadow: RGBA(0.03, 0.07, 0.04), surface: RGBA(0.10, 0.26, 0.14), light: RGBA(0.70, 0.92, 0.55))),
    "pink": (LyricColors(text: RGBA(1, 0.92, 0.97, 0.94), highlight: RGBA(1.0, 0.45, 0.78), secondary: RGBA(1, 0.80, 0.92, 0.40)),
             AlbumBackground(shadow: RGBA(0.09, 0.02, 0.07), surface: RGBA(0.34, 0.08, 0.28), light: RGBA(1.0, 0.60, 0.85))),
]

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
    if ProcessInfo.processInfo.environment["REDUCE_MOTION"] == "1" { env.reduceMotion = true }
    if ProcessInfo.processInfo.environment["LOW_POWER"] == "1" { env.lowPower = true }
    // ALBUM=warm|blue|green|pink renders with lyric colors and a backdrop taken from a typical cover of
    // that hue, the way Match the album cover feeds a style (mobile test harnesses use the same values).
    if let name = ProcessInfo.processInfo.environment["ALBUM"], let preset = albumPresets[name] {
        env.colors = preset.0
        env.albumBackground = preset.1
    }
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
