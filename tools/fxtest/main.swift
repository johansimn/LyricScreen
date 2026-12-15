import Foundation

// Small timing tests for the new Visualizers (pure; no window or SwiftUI needed):
//   tools/fxtest.sh
//
// 1. Line hand-off: adjacent lines never show together (no ghosting) and no 120 fps frame at the
//    hand-off is blank (no flicker).
// 2. Lens fade: the Liquid Glass lens follows its line's fade, a line's first word fades in with
//    the line, and the base cut-out mask stays fully opaque at every lens alpha (no leak).

var checks = 0, failures = 0
func check(_ ok: Bool, _ what: String) {
    checks += 1
    if !ok {
        failures += 1
        print("FAIL  \(what)")
    }
}
func fmt(_ x: Double) -> String { String(format: "%.4f", x) }

let FPS = 120.0
let sample = StyleSample.lyrics.lines
let lines = sample.map { LiquidGlassTiming.Line(start: $0.start, end: $0.end, words: $0.words.map(\.start)) }

func gate(_ line: Int, _ t: Double) -> Double { LiquidGlassTiming.gate(line, at: t, lines: lines) }

// MARK: 1. Line hand-off

for i in 1..<sample.count {
    let old = sample[i - 1], next = sample[i]
    let start = next.start
    let enter = LiquidGlassTiming.enter, exit = LiquidGlassTiming.exit
    var overlap = 0, blank = 0, oldAfterStart = 0, newBeforeStart = 0

    // Scan one second either side of the boundary at the app's top frame rate.
    let lo = Int(((start - 1.0) * FPS).rounded(.up))
    let hi = Int(((start + 1.0) * FPS).rounded(.down))
    for f in lo...hi {
        let t = Double(f) / FPS
        let o = LineHandoff.show(lineStart: old.start, lineEnd: old.end, at: t, enter: enter, exit: exit)
        let n = LineHandoff.show(lineStart: next.start, lineEnd: next.end, at: t, enter: enter, exit: exit)
        if o > 0.002 && n > 0.002 { overlap += 1 }
        if o <= 0.002 && n <= 0.002 { blank += 1 }
        if t >= start, o > 0.002 { oldAfterStart += 1 }
        if t < start - enter, n > 0.002 { newBeforeStart += 1 }
    }
    check(overlap == 0, "line \(i - 1)->\(i) (\(next.text)): old and new show on the same frame (\(overlap) frames)")
    check(blank == 0, "line \(i - 1)->\(i) (\(next.text)): blank hand-off frame (\(blank) frames)")
    check(oldAfterStart == 0, "line \(i - 1)->\(i) (\(next.text)): old line still visible at the new start")
    check(newBeforeStart == 0, "line \(i - 1)->\(i) (\(next.text)): new line shows before its arrival")

    let oAt = LineHandoff.show(lineStart: old.start, lineEnd: old.end, at: start, enter: enter, exit: exit)
    let nAt = LineHandoff.show(lineStart: next.start, lineEnd: next.end, at: start, enter: enter, exit: exit)
    check(oAt <= 1e-9, "line \(i - 1)->\(i): old line must be gone at \(fmt(start)) s (alpha \(fmt(oAt)))")
    check(abs(nAt - 1) <= 1e-9, "line \(i - 1)->\(i): new line must be full at \(fmt(start)) s (alpha \(fmt(nAt)))")
}

// MARK: 2. Liquid Glass lens fade at the check frames

struct FrameCase {
    let frame: Int
    let line: Int
    let word: Int
    let fresh: Bool
    let alpha: Double
    let previousLineGone: Bool
}

let frames: [FrameCase] = [
    FrameCase(frame: 61, line: 0, word: 0, fresh: true, alpha: 0.4564, previousLineGone: false),
    FrameCase(frame: 507, line: 0, word: 1, fresh: false, alpha: 0.5211, previousLineGone: false),
    FrameCase(frame: 517, line: 1, word: 0, fresh: true, alpha: 0.4564, previousLineGone: true),
    FrameCase(frame: 963, line: 1, word: 4, fresh: false, alpha: 0.5211, previousLineGone: false),
    FrameCase(frame: 973, line: 2, word: 0, fresh: true, alpha: 0.4564, previousLineGone: true),
    FrameCase(frame: 982, line: 2, word: 0, fresh: true, alpha: 0.9989, previousLineGone: true),
    FrameCase(frame: 1371, line: 2, word: 2, fresh: false, alpha: 0.5211, previousLineGone: false),
    FrameCase(frame: 1381, line: 3, word: 0, fresh: true, alpha: 0.4564, previousLineGone: true),
]

for c in frames {
    let t = Double(c.frame) / FPS
    let label = "frame \(c.frame) (t=\(fmt(t)) s)"
    guard let lens = LiquidGlassTiming.lens(at: t, lines: lines) else {
        check(false, "\(label): lens missing")
        continue
    }
    check(lens.line == c.line && lens.word == c.word, "\(label): lens on line \(lens.line) word \(lens.word), expected \(c.line)/\(c.word)")
    check(lens.fresh == c.fresh, "\(label): fresh=\(lens.fresh), expected \(c.fresh)")
    check(abs(lens.alpha - c.alpha) <= 0.003, "\(label): lens alpha \(fmt(lens.alpha)), expected about \(fmt(c.alpha))")
    check(LiquidGlassTiming.cutoutOpacity(lensAlpha: lens.alpha) == 1, "\(label): cut-out mask must be fully opaque")
    if c.previousLineGone {
        let old = c.line - 1
        check(gate(old, t) <= 0.002, "\(label): previous line still visible (alpha \(fmt(gate(old, t))))")
    }
}

// MARK: 3. Lens fade invariants across the whole demo loop at 120 fps

var alphaMatchesLine = true, lensOnOtherLine = false, cutoutLeak = false, lensMissing = false
var oldVisibleWithNewLens = 0
var firstBad = ""

for f in 0..<Int(StyleSample.length * FPS) {
    let t = Double(f) / FPS
    let visible = (0..<sample.count).filter { gate($0, t) > 0.002 }
    let lens = LiquidGlassTiming.lens(at: t, lines: lines)
    guard let lens else {
        if !visible.isEmpty {
            lensMissing = true
            if firstBad.isEmpty { firstBad = "missing at frame \(f) (t=\(fmt(t)) s), line \(visible) visible" }
        }
        continue
    }
    let g = gate(lens.line, t)
    if lens.first {
        if lens.alpha > g + 1e-9 { alphaMatchesLine = false }
    } else if abs(lens.alpha - g) > 1e-9 {
        alphaMatchesLine = false
        if firstBad.isEmpty { firstBad = "alpha \(fmt(lens.alpha)) vs line \(fmt(g)) at frame \(f) (t=\(fmt(t)) s)" }
    }
    if lens.alpha <= 0.002 { lensMissing = true }
    if visible.contains(where: { $0 != lens.line }) { lensOnOtherLine = true }
    if lens.fresh, lens.line > 0, gate(lens.line - 1, t) > 0.002 { oldVisibleWithNewLens += 1 }
    if LiquidGlassTiming.cutoutOpacity(lensAlpha: lens.alpha) != 1 { cutoutLeak = true }
}

check(alphaMatchesLine, "lens alpha must follow its line's fade\(firstBad.isEmpty ? "" : " — \(firstBad)")")
check(!lensOnOtherLine, "lens must never sit on one line while another line is visible")
check(!lensMissing, "lens must be present whenever a line is visible\(firstBad.isEmpty ? "" : " — \(firstBad)")")
check(oldVisibleWithNewLens == 0, "outgoing line must be gone while the new line's lens fades in (\(oldVisibleWithNewLens) frames)")
check(!cutoutLeak, "cut-out opacity must stay 1 at every lens alpha")

// Cut-out mask guard over every lens alpha, including fades and full glass.
for i in 0...100 {
    let a = Double(i) / 100
    if LiquidGlassTiming.cutoutOpacity(lensAlpha: a) != 1 {
        cutoutLeak = true
    }
}
check(!cutoutLeak, "cut-out opacity must stay 1 across 0...1 (no fade leak)")

print(failures == 0 ? "fxtest: \(checks) checks passed" : "fxtest: \(failures) of \(checks) checks FAILED")
exit(failures == 0 ? 0 : 1)
