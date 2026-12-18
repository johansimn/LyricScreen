import SwiftUI

/// Centered lyrics for materials that coalesce and recede in the same space.
/// Each line has two independent clocks: the common fold and the word onsets.
struct MaterialLyrics: Sendable {
  struct Line: Sendable {
    let source: ELine
    let enter, ready, release, gone, scale: Double
    func progress(_ t: Double) -> (open: Double, close: Double) {
      (smoothstep(enter, ready, t), smoothstep(release, gone, t))
    }
  }
  let layout: EffectLayout
  let lines: [Line]
  let center: CGPoint
  let starts: [Double]

  init(_ tl: LyricsTimeline, _ env: StyleEnvironment, pointSize: Double) {
    let l = EffectBuilder.build(
      .aurora, tl, env: env,
      options: .init(baseSize: pointSize, wrap: 0.81, lineSpacing: 1.24), spans: { _ in [] })
    layout = l
    let height = max(1, l.H - env.topInset)
    center = CGPoint(x: l.W / 2, y: env.topInset + height * 0.5)
    var rows: [Line] = []
    for (i, line) in l.lines.enumerated() {
      guard let first = line.words.first, let last = line.words.last else { continue }
      let next =
        i + 1 < l.lines.count
        ? l.lines[i + 1].words.first?.start ?? l.lines[i + 1].start : tl.duration
      let hold = min(0.22, max(0.065, (next - last.start) * 0.50))
      let release = max(last.start + hold, min(next - 0.71, last.end + 0.68))
      let gone = release + min(0.64, max(0.18, (next - release) * 0.65))
      let enter = max(first.start - 0.77, (rows.last?.gone ?? -1) - 0.16)
      let width = line.words.map { 2 * max(abs($0.x), abs($0.x + $0.width)) }.max() ?? 1
      let scale = min(
        1, l.W * 0.88 / max(width, 1), height * 0.8 / (Double(line.rows) * l.lineHeight))
      rows.append(
        Line(
          source: line, enter: min(enter, first.start - 0.14),
          ready: first.start, release: release, gone: gone, scale: scale))
    }
    lines = rows
    starts = rows.map(\.enter)
  }

  func active(_ t: Double) -> ArraySlice<Line> {
    let i = PhoneKit.lastIndex(starts, atOrBefore: t)
    guard i >= 0 else { return lines[0..<0] }
    return lines[max(i - 1, 0)...i]
  }

  func demand(_ t: Double, env: StyleEnvironment) -> FrameDemand {
    let i = PhoneKit.lastIndex(starts, atOrBefore: t)
    if i >= 0 && t < lines[i].gone {
      return .animating(fps: env.reduceMotion ? 30 : (env.lowPower ? 60 : 120))
    }
    return .idle(until: i + 1 < lines.count ? starts[i + 1] : nil)
  }
}
