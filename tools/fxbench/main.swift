import AppKit
import QuartzCore
import SwiftUI

// Real-window benchmark: plays each style over the demo song in an on-screen window driven by a
// 120 Hz display link, and reports frame pacing (dropped frames) and CPU use per style.
// usage: fxbench [seconds-per-style] [WxH] [styles...]
let args = Array(CommandLine.arguments.dropFirst())
let seconds = Double(args.first ?? "") ?? 6
let dims = (args.count > 1 ? args[1] : "1512x949").split(separator: "x").compactMap { Double($0) }
let size = CGSize(width: dims[0], height: dims[1])
let styleArgs = args.count > 2 ? Array(args[2...]) : ["aurora","ink","neon","matrix","vinyl","stardust","prism","rain","orbit","scope","liquidGlass","halo","spatial"]
let styles = styleArgs.compactMap { StyleID(rawValue: $0) }

@MainActor @Observable final class BenchClock { var t = 0.0 }

struct BenchView: View {
    let stage: PreparedStage
    let env: StyleEnvironment
    let clock: BenchClock
    var body: some View {
        StageFrame(stage: stage, env: env, t: clock.t)
            .background(LinearGradient(colors: [Color(red: 0.08, green: 0.1, blue: 0.2), Color(red: 0.28, green: 0.14, blue: 0.3)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}

func cpuSeconds() -> Double {
    var u = rusage(); getrusage(RUSAGE_SELF, &u)
    return Double(u.ru_utime.tv_sec) + Double(u.ru_utime.tv_usec) / 1e6 + Double(u.ru_stime.tv_sec) + Double(u.ru_stime.tv_usec) / 1e6
}

@MainActor final class Bench: NSObject {
    let window: NSWindow
    let clock = BenchClock()
    var host: NSHostingView<BenchView>?
    var link: CADisplayLink?
    var index = -1
    var start = 0.0, cpu0 = 0.0
    var last = 0.0
    var intervals: [Double] = []
    var work: [Double] = []
    var spikes: [String] = []
    let timeline = LyricsTimeline(songID: "style-preview", lines: StyleSample.lyrics.lines, duration: StyleSample.length)

    override init() {
        let screen = NSScreen.main!
        let frame = NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.midY - size.height / 2, width: size.width, height: size.height)
        window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.level = .floating
        super.init()
        window.makeKeyAndOrderFront(nil)
        print(String(format: "display max %d Hz, canvas %.0fx%.0f, %.0f s per style", screen.maximumFramesPerSecond, size.width, size.height, seconds))
        next()
    }

    func next() {
        if index >= 0 { report() }
        index += 1
        guard index < styles.count else { NSApp.terminate(nil); return }
        var env = StyleEnvironment(canvas: size)
        env.surface = .fullScreen
        env.seed = stableHash("style-preview")
        let stage = PreparedStage.make(styles[index], timeline, env)
        let h = NSHostingView(rootView: BenchView(stage: stage, env: env, clock: clock))
        h.frame = window.contentView?.bounds ?? .zero
        window.contentView = h
        host = h
        link?.invalidate()
        let l = h.displayLink(target: self, selector: #selector(tick(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 120, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common)
        link = l
        intervals.removeAll(); work.removeAll(); spikes.removeAll()
        start = CACurrentMediaTime(); cpu0 = cpuSeconds(); last = 0
    }

    @objc func tick(_ l: CADisplayLink) {
        let now = CACurrentMediaTime()
        let warm = now - start > 0.25          // skip the first frames after switching styles (view creation)
        if last > 0, warm { intervals.append(l.targetTimestamp - last) }
        last = l.targetTimestamp
        // Play from 1 s in, so lines and words are on stage; wrap the demo.
        clock.t = (1 + (l.targetTimestamp - start)).truncatingRemainder(dividingBy: StyleSample.length)
        let t0 = CACurrentMediaTime()
        host?.layoutSubtreeIfNeeded()
        host?.displayIfNeeded()
        CATransaction.flush()
        let spent = CACurrentMediaTime() - t0
        if warm { work.append(spent) }
        if warm, spent > 0.008 { spikes.append(String(format: "%.0fms@t=%.2f", spent * 1000, clock.t)) }
        if now - start > seconds { next() }
    }

    func report() {
        let period = 1.0 / 120
        let drops = intervals.filter { $0 > period * 1.5 }.count
        let sorted = work.sorted()
        func pct(_ p: Double) -> Double { sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * p))] * 1000 }
        let cpu = (cpuSeconds() - cpu0) / max(CACurrentMediaTime() - start, 0.001) * 100
        print(String(format: "%-10@ frames %4d  dropped %3d (%.1f%%)  main work ms p50 %.2f p95 %.2f max %.2f  CPU %.0f%%",
                     styles[index].rawValue as NSString, intervals.count, drops, Double(drops) / Double(max(intervals.count, 1)) * 100,
                     pct(0.5), pct(0.95), pct(1), cpu))
        if !spikes.isEmpty { print("    slow frames:", spikes.joined(separator: " ")) }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let bench = Bench()
    withExtendedLifetime(bench) { app.run() }
}
