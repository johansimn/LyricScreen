import SwiftUI
import AppKit

// MARK: - The contract every style implements

/// How often the stage must redraw at song time t. Styles answer this from the same pure data
/// they draw from, so the frame driver can sleep between words instead of spinning at 120 Hz.
enum FrameDemand: Sendable, Equatable {
    /// Nothing moves until song time `until` (nil: nothing ever moves again, e.g. after the end).
    case idle(until: Double?)
    /// Something moves; `fps` is the lowest rate at which it still looks smooth.
    case animating(fps: Float)
}

/// A lyric style is two pure functions:
///   prepare(timeline, env)  -> Prepared   (layout, measurement, symbol lookup; once per song+env)
///   view(prepared, t, env)  -> some View  (a picture of song time t; no @State, no animations)
/// Because the picture depends on nothing but (prepared, t, env), the settings preview, scrubbing,
/// seeking, the lock screen and offline frame tests all render identically.
protocol LyricStyle: Sendable {
    associatedtype Prepared: Sendable
    associatedtype Content: View

    /// Pure, thread-safe, cacheable. Called off the main thread (CoreText measuring is thread-safe).
    func prepare(_ timeline: LyricsTimeline, env: StyleEnvironment) -> Prepared

    /// Pure function of song time. Must not read clocks, randomness or mutable globals.
    @MainActor @ViewBuilder
    func view(_ prepared: Prepared, at t: Double, env: StyleEnvironment) -> Content

    /// What the frame driver needs at t. Default: always animating at 60.
    func demand(_ prepared: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand
}

extension LyricStyle {
    func demand(_ prepared: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand { .animating(fps: 60) }
}

// MARK: - Inputs shared by all styles

struct RGBA: Sendable, Hashable {
    var r, g, b, a: Double
    init(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) { self.r = r; self.g = g; self.b = b; self.a = a }
    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: a) }
    func mix(_ o: RGBA, _ t: Double) -> RGBA {
        RGBA(r + (o.r - r) * t, g + (o.g - g) * t, b + (o.b - b) * t, a + (o.a - a) * t)
    }
    func alpha(_ x: Double) -> RGBA { RGBA(r, g, b, a * x) }
}

struct LyricColors: Sendable, Hashable {
    var text = RGBA(1, 1, 1, 0.92)
    var highlight = RGBA(1.0, 0.86, 0.42)
    var secondary = RGBA(1, 1, 1, 0.38)
}

enum FontChoice: String, Sendable, Hashable, CaseIterable {
    case sfPro, sfRounded, newYork, helveticaNeue, avenirNext, futura, didot

    /// One NSFont feeds both measuring (prepare) and drawing (Font(ctFont)), so widths agree exactly.
    func nsFont(size: CGFloat, bold: Bool = true) -> NSFont {
        func system(_ design: NSFontDescriptor.SystemDesign) -> NSFont {
            let base = NSFont.systemFont(ofSize: size, weight: bold ? .bold : .medium)
            return base.fontDescriptor.withDesign(design).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        }
        let named: (String, String)
        switch self {
        case .sfPro: return system(.default)
        case .sfRounded: return system(.rounded)
        case .newYork: return system(.serif)
        case .helveticaNeue: named = ("HelveticaNeue-Bold", "HelveticaNeue-Medium")
        case .avenirNext: named = ("AvenirNext-Bold", "AvenirNext-DemiBold")
        case .futura: named = ("Futura-Bold", "Futura-Medium")
        case .didot: named = ("Didot-Bold", "Didot")
        }
        return NSFont(name: bold ? named.0 : named.1, size: size) ?? NSFont.systemFont(ofSize: size, weight: .bold)
    }
}

enum Surface: Sendable, Hashable { case lockScreen, desktop, preview, fullScreen }

struct StyleEnvironment: Sendable, Hashable {
    var canvas: CGSize                 // points
    var font: FontChoice = .sfPro
    var sizeScale: CGFloat = 1         // the settings slider
    var colors = LyricColors()
    var albumBackground: AlbumBackground?
    var topInset: CGFloat = 0
    var trackStartedAt: Date?
    var reduceMotion = false
    var surface: Surface = .lockScreen
    var lowPower = false
    /// Only populated on a copy of the environment at draw time, after layout and caching.
    var dynamics: VisualDynamics?
    var lyricPlaybackRange: Range<Double>?
    var seed: UInt64 = 0               // from the song ID, so layouts differ per song but never per frame
    /// Render scale for the live stage from RenderResolution. 0 uses the window's backing scale
    /// (Native); previews keep 0 so window tiles stay at display resolution.
    var renderScale: CGFloat = 0

    /// A full-screen scene fills the display while keeping its typography comfortably sized.
    var maxContentScale: CGFloat {
        surface == .fullScreen ? max(0.3, min(canvas.width / 1100, canvas.height / 760, 1.35)) : .infinity
    }
}

enum InterfaceMotion {
    static let change = Animation.timingCurve(0.25, 0.7, 0.25, 1, duration: 0.24)
}

// MARK: - Measuring (CoreText, thread-safe)

struct TextMetrics: Sendable { var width: CGFloat; var ascent: CGFloat; var descent: CGFloat }

func measure(_ s: String, _ font: NSFont) -> TextMetrics {
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: font]))
    var a: CGFloat = 0, d: CGFloat = 0, l: CGFloat = 0
    let w = CTLineGetTypographicBounds(line, &a, &d, &l)
    return TextMetrics(width: CGFloat(w), ascent: a, descent: d)
}

// MARK: - Pure-time animation primitives

@inline(__always) func clamp01(_ x: Double) -> Double { min(max(x, 0), 1) }
@inline(__always) func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
@inline(__always) func smoothstep(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
    guard e1 != e0 else { return x < e0 ? 0 : 1 }
    let t = clamp01((x - e0) / (e1 - e0)); return t * t * (3 - 2 * t)
}
enum Ease {
    static func outCubic(_ t: Double) -> Double { let u = 1 - clamp01(t); return 1 - u * u * u }
    static func inOutCubic(_ t: Double) -> Double {
        let x = clamp01(t); return x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
    }
    static func outBack(_ t: Double, _ s: Double = 1.70158) -> Double {
        let u = clamp01(t)
        // Start at rest before the overshoot, so growing elements don't kick on their first frame.
        let x = u * u * (2 - u) - 1
        return 1 + x * x * ((s + 1) * x + s)
    }
    /// Closed-form damped spring from 0 to 1, `age` seconds after release. Pure: no integration state.
    static func spring(_ age: Double, response: Double = 0.42, damping: Double = 0.72) -> Double {
        guard age > 0 else { return 0 }
        let w0 = 2 * Double.pi / response
        let wd = w0 * sqrt(max(1 - damping * damping, 1e-6))
        return 1 - exp(-damping * w0 * age) * (cos(wd * age) + damping * w0 / wd * sin(wd * age))
    }
}

/// A value that steps to `values[k]` at `times[k]`, each step eased over `duration`.
/// Evaluated as a telescoping sum of eased deltas, so it is continuous even when steps overlap
/// (fast words) and needs no memory of previous frames: f(t) depends on t alone.
struct SettledSteps: Sendable {
    let times: [Double]       // sorted
    let values: [Double]      // value reached after step k
    let initial: Double
    let duration: Double
    var ease: @Sendable (Double) -> Double = { Ease.inOutCubic($0) }

    func value(at t: Double) -> Double {
        // Last step that has fully settled.
        var lo = 0, hi = times.count
        while lo < hi { let m = (lo + hi) / 2; if times[m] + duration <= t { lo = m + 1 } else { hi = m } }
        var v = lo > 0 ? values[lo - 1] : initial
        var k = lo
        while k < times.count, times[k] <= t {
            let prev = k > 0 ? values[k - 1] : initial
            v += (values[k] - prev) * ease((t - times[k]) / duration)
            k += 1
        }
        return v
    }
}

/// Deterministic per-song/per-line randomness (SplitMix64). Never use the system RNG in a style.
struct SeededRandom: Sendable {
    private var state: UInt64
    init(_ seed: UInt64, _ salt: UInt64 = 0) { state = seed &+ salt &* 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    mutating func range(_ a: Double, _ b: Double) -> Double { a + (b - a) * unit() }
}

func stableHash(_ s: String) -> UInt64 {   // FNV-1a; String.hashValue is randomised per launch
    var h: UInt64 = 0xcbf29ce484222325
    for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
    return h
}
