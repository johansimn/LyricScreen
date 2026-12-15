import Foundation

/// Shared line hand-off timing for the new Visualizers. Pure (Foundation only) so the timing tests
/// can run without SwiftUI or a window.
enum LineHandoff {
    /// The leaving line reaches zero during this fraction of its exit progress (0...1). It is gone
    /// just before the arriving line starts to show, so the two lines never ghost or leave a gap.
    static let leaveFade = 0.10

    /// Opacity of a line from its `onStage` appear / leave progress (both 0...1).
    @inline(__always) static func show(appear: Double, leave: Double) -> Double {
        smooth(0.86, 1, appear) * (1 - smooth(0, leaveFade, leave))
    }

    /// Opacity of a line at time t, matching `EffectLayout.onStage` and the shared show rule.
    @inline(__always) static func show(lineStart: Double, lineEnd: Double, at t: Double, enter: Double, exit: Double) -> Double {
        let leaveAt = lineEnd - enter * 0.5
        guard t >= lineStart - enter, t < leaveAt + exit else { return 0 }
        return show(appear: smooth(lineStart - enter, lineStart, t),
                    leave: smooth(leaveAt, leaveAt + exit, t))
    }

    /// The common smoothstep, kept local so this file has no SwiftUI dependency.
    @inline(__always) static func smooth(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
        guard e1 != e0 else { return x < e0 ? 0 : 1 }
        let t = clamp01((x - e0) / (e1 - e0))
        return t * t * (3 - 2 * t)
    }

    @inline(__always) private static func clamp01(_ x: Double) -> Double { min(max(x, 0), 1) }
}
