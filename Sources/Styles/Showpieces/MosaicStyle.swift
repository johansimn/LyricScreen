import AppKit
import SwiftUI

/// Tesserae cut from the same typeset contours as Origami. A compact rosette
/// opens into the lyric, then the tiles turn inward and rejoin at the center.
struct MosaicStyle: LyricStyle {
  struct Tile: Sendable {
    let path: Path
    let center: CGPoint
    let tone: Int
    let seed: Double
    let spin: Double
  }
  struct Prepared: Sendable {
    let score: MaterialLyrics
    let words: [String: [Tile]]
    let background: RGBA
    let stone: [RGBA]
    let lit: [RGBA]
    let flecks: [Path]
  }

  /// Cache normalized outlines per glyph so the cost of cutting a long song
  /// scales with its alphabet. A thin gap leaves the edges of the glass visible.
  private func cut(_ letter: Path, pitch: Double) -> [Path] {
    let shape = letter.cgPath
    let box = shape.boundingBoxOfPath
    guard !box.isNull, box.width > 0, box.height > 0 else { return [] }
    let rows = max(1, Int((box.height / pitch).rounded()))
    let cols = max(1, Int((box.width / pitch).rounded()))
    let dx = box.width / Double(cols)
    let dy = box.height / Double(rows)
    let gap = min(dx, dy) * 0.037
    var pieces: [Path] = []
    for y in 0..<rows {
      for x in 0..<cols {
        let r = CGRect(
          x: box.minX + Double(x) * dx, y: box.minY + Double(y) * dy, width: dx, height: dy)
        let cell = CGPath(rect: r.insetBy(dx: gap, dy: gap), transform: nil)
        let part = shape.intersection(cell, using: .winding)
        if !part.isEmpty { pieces.append(Path(part)) }
      }
    }
    return pieces.isEmpty ? [letter] : pieces
  }

  private func signature(_ path: Path) -> Int {
    var hash = Hasher()
    func add(_ p: CGPoint) {
      hash.combine(Int((p.x * 1024).rounded()))
      hash.combine(Int((p.y * 1024).rounded()))
    }
    path.forEach { e in
      switch e {
      case .move(let a):
        hash.combine(0)
        add(a)
      case .line(let a):
        hash.combine(1)
        add(a)
      case .quadCurve(let a, let b):
        hash.combine(2)
        add(a)
        add(b)
      case .curve(let a, let b, let c):
        hash.combine(3)
        add(a)
        add(b)
        add(c)
      case .closeSubpath: hash.combine(4)
      }
    }
    return hash.finalize()
  }

  func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
    let score = MaterialLyrics(tl, env, pointSize: 90)
    let l = score.layout
    let fs = l.fontSize
    let pitch = fs * (env.lowPower || env.surface == .preview ? 0.183 : 0.123)
    var alphabet: [Int: [Path]] = [:]
    var words: [String: [Tile]] = [:]
    for line in l.lines {
      for (i, w) in line.words.enumerated() where words[w.text] == nil {
        var tiles: [Tile] = []
        let seed = stableHash(w.text) ^ env.seed
        for letter in l.shapes[line.index][i].letters {
          let outline = letter.path.offsetBy(dx: -letter.x0, dy: 0)
          let key = signature(outline)
          let parts = alphabet[key] ?? cut(outline, pitch: pitch)
          alphabet[key] = parts
          for part in parts {
            let b = part.boundingRect
            guard !b.isNull else { continue }
            let a = hash3(tiles.count, i, 2, seed)
            let center = CGPoint(x: letter.x0 + b.midX, y: b.midY)
            tiles.append(
              Tile(
                path: part.offsetBy(dx: -b.midX, dy: -b.midY), center: center,
                tone: min(6, Int(a.0 * 7)), seed: a.1, spin: (a.2 - 0.5) * 3.7))
          }
        }
        words[w.text] = tiles
      }
    }
    let cool = RGBA(0.19, 0.48, 0.73).mix(env.colors.secondary, 0.26)
    let ivory = RGBA(0.92, 0.98, 1)
    let amber = env.colors.highlight.mix(RGBA(1, 0.78, 0.46), 0.28)
    let stone = [
      cool, cool.mix(RGBA(0.14, 0.88, 0.78), 0.64), cool.mix(ivory, 0.36),
      RGBA(0.60, 0.73, 0.98), cool.mix(ivory, 0.64), RGBA(0.66, 0.96, 0.94), ivory,
    ]
    let lit = (0..<7).map { amber.mix(RGBA(1, 1, 0.97), 0.13 + Double($0) * 0.135) }
    let dark = RGBA(0.016, 0.031, 0.060).mix(env.albumBackground?.shadow ?? RGBA(0, 0, 0), 0.36)
    var flecks = [Path](repeating: Path(), count: 3)
    var rng = SeededRandom(env.seed, 0xDEF)
    for i in 0..<(env.lowPower ? 36 : 104) {
      let x = rng.range(0, l.W)
      let y = rng.range(0, l.H)
      let s = fs * rng.range(0.017, 0.088)
      flecks[i % 3].addRect(CGRect(x: x, y: y, width: s, height: s))
    }
    return Prepared(
      score: score, words: words, background: dark, stone: stone, lit: lit, flecks: flecks)
  }

  func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
    p.score.demand(t, env: env)
  }

  func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
    Canvas { ctx, size in
      let score = p.score
      let l = score.layout
      ctx.fill(
        Path(CGRect(origin: .zero, size: size)),
        with: .radialGradient(
          Gradient(colors: [p.background.mix(p.stone[0], 0.20).color, p.background.color]),
          center: score.center, startRadius: 0, endRadius: max(l.W, l.H) * 0.61))
      for (k, path) in p.flecks.enumerated() {
        ctx.fill(path, with: .color(p.stone[k].alpha(0.026 * Double(k + 1)).color))
      }
      for line in score.active(t) where t < line.gone {
        var scene = ctx
        scene.translateBy(x: score.center.x, y: score.center.y)
        scene.scaleBy(x: line.scale, y: line.scale)
        let (open, close) = line.progress(t)
        scene.opacity = smoothstep(0, 0.26, open) * (1 - smoothstep(0.7, 1, close))
        var paths = [Path](repeating: Path(), count: 21)
        let fs = l.fontSize
        for w in line.source.words {
          let row = l.rowY(line.source, w.row, cy: 0)
          let hot =
            smoothstep(w.start - 0.1, w.start + 0.04, t) * (1 - smoothstep(w.end, w.end + 0.16, t))
          let progress = clamp01((t - w.start) / max(0.1, w.end - w.start))
          for tile in p.words[w.text] ?? [] {
            let x = w.x + tile.center.x
            let y = row + tile.center.y
            let along = clamp01(tile.center.x / max(1, w.width))
            let delay = 0.18 * tile.seed + 0.10 * along
            let flip = smoothstep(delay, 0.70 + delay, open)
            let turn = smoothstep(0.25 - delay * 0.8, 0.99 - delay * 0.8, close)
            let placed = env.reduceMotion ? 1 : flip * (1 - turn)
            let angle = (1 - placed) * tile.spin + turn * (1 - turn) * 1.5
            let radius = fs * (0.12 + 0.52 * tile.seed) * (1 - placed)
            let bow = placed * (1 - placed) * tile.spin
            let dx = x * placed + radius * cos(tile.spin * 5) - y * bow * 0.47
            let dy = y * placed + radius * sin(tile.spin * 5) + fs * bow * 2.4
            let glint = max(0, 1 - abs(progress - along) * 6) * hot
            let lift = env.reduceMotion ? 0 : glint * 0.047 * fs
            let scale = 0.41 + 0.59 * placed
            let sx = scale * (1 - 0.62 * sin(.pi * placed))
            let m = CGAffineTransform(
              a: sx * cos(angle), b: sx * sin(angle), c: -scale * sin(angle),
              d: scale * cos(angle), tx: dx, ty: dy - lift)
            let index =
              tile.tone + (glint > 0.54 ? 14 : (hot > 0.22 && along <= progress + 0.15 ? 7 : 0))
            paths[index].addPath(tile.path, transform: m)
          }
        }
        for (i, path) in paths.enumerated() where !path.isEmpty {
          let color = i < 7 ? p.stone[i] : (i < 14 ? p.lit[i - 7] : RGBA(1, 1, 0.96))
          scene.fill(
            path.offsetBy(dx: 0, dy: fs * 0.018), with: .color(color.mix(p.background, 0.58).color))
          let frost = color.mix(RGBA(1, 1, 1), i < 14 ? 0.26 : 0)
          scene.fill(
            path,
            with: .linearGradient(
              Gradient(colors: [frost.color, color.color]),
              startPoint: CGPoint(x: 0, y: -fs * 0.45), endPoint: CGPoint(x: 0, y: fs * 0.35)))
          scene.stroke(path, with: .color(.white.opacity(0.36)), lineWidth: max(0.2, fs * 0.0035))
        }
      }
    }.clipped()
  }
}
