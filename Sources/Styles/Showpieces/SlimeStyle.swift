import AppKit
import SwiftUI

/// The same signed-distance surface describes the pool, its necks and the
/// final letterforms. Shading follows the changing normal, even between words.
struct SlimeStyle: LyricStyle {
  struct Prepared: Sendable {
    let score: MaterialLyrics
    let cache: Cache
    let base, accent, night: RGBA
  }

  final class Cache: @unchecked Sendable {
    let fields = NSCache<NSString, Field>()
    let images = NSCache<NSString, CGImage>()
    init() {
      fields.totalCostLimit = 24 << 20
      images.totalCostLimit = 24 << 20
    }
  }

  /// Local coordinates follow the shaped word, including counters and accents.
  /// A two-pass chamfer transform keeps work proportional to the covered area.
  final class Field {
    let cols, rows: Int
    let rect: CGRect
    let em: Float
    let glyph, pool: [Float]

    init?(_ path: Path, width: Double, fs: Double, low: Bool) {
      let bounds = path.boundingRect
      guard bounds.width > 0, bounds.height > 0 else { return nil }
      let box = bounds.union(CGRect(x: 0, y: -0.51 * fs, width: width, height: fs * 1.02))
        .insetBy(dx: -fs * 0.11, dy: -fs * 0.07)
      let scale = min(low ? 1.2 : 2.0, (low ? 86 : 164) / fs, 2600 / box.width)
      let w = max(5, Int(ceil(box.width * scale)))
      let h = max(5, Int(ceil(box.height * scale)))
      guard w * h < 1_800_000,
        let cg = CGContext(
          data: nil, width: w, height: h, bitsPerComponent: 8,
          bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
          bitmapInfo: CGImageAlphaInfo.none.rawValue)
      else { return nil }
      cols = w
      rows = h
      rect = CGRect(x: box.minX, y: box.minY, width: Double(w) / scale, height: Double(h) / scale)
      em = Float(fs * scale)
      cg.translateBy(x: -box.minX * scale, y: Double(h) + box.minY * scale)
      cg.scaleBy(x: scale, y: -scale)
      cg.setFillColor(gray: 1, alpha: 1)
      cg.addPath(path.cgPath)
      cg.fillPath()
      guard let px = cg.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
      var d = [Float](repeating: 10000, count: w * h)
      var b = d
      for y in 1..<(h - 1) {
        for x in 1..<(w - 1) {
          let k = y * w + x
          let a = px[k]
          if a != 0 && a != 255 || px[k - 1] != a || px[k + 1] != a || px[k - w] != a
            || px[k + w] != a
          {
            d[k] = abs(Float(a) / 255 - 0.5)
          }
          let edge = min(d[k - 1], d[k - w]) + 1
          let diag = min(d[k - w - 1], d[k - w + 1]) + 1.4142
          d[k] = min(d[k], edge, diag)
        }
      }
      for y in stride(from: h - 2, through: 1, by: -1) {
        for x in stride(from: w - 2, through: 1, by: -1) {
          let k = y * w + x
          d[k] = min(d[k], min(d[k + 1], d[k + w]) + 1, min(d[k + w - 1], d[k + w + 1]) + 1.4142)
        }
      }
      for x in 0..<w {
        let u = (Float(x) + 0.5) / Float(w) * 2 - 1
        let bend = 0.034 * sin(u * 5.7) + 0.042 * cos(u * 3.8)
        let radius = 0.265 + 0.032 * cos(8 * u + 0.6) + 0.018 * sin(12 * u)
        for y in 0..<h {
          let k = y * w + x
          if px[k] >= 128 { d[k] = -d[k] }
          let v = ((Float(y) + 0.5) - Float(h) * 0.5) / max(1, em) + bend
          b[k] = (sqrt(u * u * 0.112 + v * v) - radius) * em
        }
      }
      glyph = d
      pool = b
    }

    func image(progress: Double, ink: RGBA) -> CGImage? {
      let w = cols
      let h = rows
      guard
        let cg = CGContext(
          data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 4 * w,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
        let pixels = cg.data?.assumingMemoryBound(to: UInt8.self)
      else { return nil }
      let q = Float(progress)
      var field = glyph
      if q < 1 {
        // Midway through the transition, surface tension joins adjacent stems.
        let bridge = 0.087 * em * q * (1 - q)
        for i in field.indices {
          field[i] = glyph[i] * q + pool[i] * (1 - q) - bridge
        }
      }
      let radius = max(1.4, em * (0.135 - 0.091 * q))
      let r = Float(ink.r)
      let g = Float(ink.g)
      let b = Float(ink.b)
      for y in 1..<(h - 1) {
        let vertical = Float(y) / Float(h)
        let sky = 0.64 + 0.16 * cos(vertical * 8 - 2.8) + 0.09 * cos(vertical * 17 + 0.6)
        for x in 1..<(w - 1) {
          let k = y * w + x
          let f = field[k]
          if f >= 0.55 { continue }
          let nx = (field[k + 1] - field[k - 1]) * 0.5
          let ny = (field[k + w] - field[k - w]) * 0.5
          let rim = max(0, min(1, 1 + f / radius))
          let n = (-0.46 * nx - 0.88 * ny) * rim
          let band = max(0, 1 - abs(n - 0.53) * 4.7)
          let glint = band * band * 0.80 + max(0, -n) * 0.26
          let light = sky + 0.35 * n + 0.18 * (1 - rim) + 0.12 * q
          let a = min(1, 0.55 - f) * 255
          let j = k * 4
          pixels[j] = UInt8(min(1, max(0, r * light + glint)) * a)
          pixels[j + 1] = UInt8(min(1, max(0, g * light + glint)) * a)
          pixels[j + 2] = UInt8(min(1, max(0, b * light + glint)) * a)
          pixels[j + 3] = UInt8(a)
        }
      }
      return cg.makeImage()
    }
  }

  func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
    let base = RGBA(0.32, 0.83, 0.69).mix(
      env.colors.secondary, env.albumBackground == nil ? 0.12 : 0.40)
    let accent = RGBA(0.82, 1, 0.94).mix(env.colors.highlight, 0.24)
    let night = RGBA(0.013, 0.033, 0.046).mix(
      env.albumBackground?.shadow ?? RGBA(0.02, 0.06, 0.08), 0.35)
    return Prepared(
      score: MaterialLyrics(tl, env, pointSize: 84), cache: Cache(), base: base, accent: accent,
      night: night)
  }

  func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
    p.score.demand(t, env: env)
  }

  // One continuous pool feeds each row. Its left edge follows the syllables
  // as they take shape. The surface contracts to the center on release.
  private static func reservoir(
    _ ctx: inout GraphicsContext, p: Prepared, line: MaterialLyrics.Line,
    t: Double, spread: Double, opening: Double, closing: Double
  ) {
    let l = p.score.layout
    let fs = l.fontSize
    for row in 0..<line.source.rows {
      let words = line.source.words.filter { $0.row == row }
      guard let first = words.first, let last = words.last else { continue }
      var left = first.x
      let end = last.x + last.width
      for (i, w) in words.enumerated() {
        let edge = i + 1 < words.count ? words[i + 1].x : end
        left += (edge - w.x) * smoothstep(w.start - 0.43, w.start - 0.07, t)
      }
      let release = smoothstep(0.15, 0.57, closing)
      let fill = max(1 - smoothstep(0.40, 0.80, opening), release)
      left += (first.x - left) * fill
      let width = max(0, end - left)
      let fade = smoothstep(0, 0.45 * fs, width)
      guard fade > 0.002 else { continue }
      let shrink = smoothstep(0, 0.18, opening) * (1 - smoothstep(0.85, 1, closing))
      let rx = (width * spread * 0.5 + (1 - spread) * fs * 1.45) * shrink
      let ry = fs * (0.13 + 0.19 * (1 - spread) + 0.055 * fill) * shrink
      let center = CGPoint(
        x: (left + end) * 0.5 * spread, y: l.rowY(line.source, row, cy: 0) * spread)
      var g = ctx
      g.translateBy(x: center.x, y: center.y)
      g.opacity *= fade
      var body = Path()
      var crest = Path()
      var edge = Path()
      let phase = t * 2.3
      for j in 0...112 {
        let a = Double(j) * .pi / 56
        let u = cos(a)
        let f =
          0.82 + 0.14 * cos(10 * u + phase) + 0.11 * sin(16 * u - phase * 0.7) + 0.065
          * cos(24 * u + phase)
        let h = ry * (sin(a) * f + 0.11 * sin(u * 9 + phase))
        let v = CGPoint(x: rx * u, y: h)
        if j == 0 { body.move(to: v) } else { body.addLine(to: v) }
        if j >= 56 {
          let point = CGPoint(x: v.x * 0.996, y: v.y * 0.80)
          if j == 56 { crest.move(to: point) } else { crest.addLine(to: point) }
        } else {
          if j == 0 { edge.move(to: v) } else { edge.addLine(to: v) }
        }
      }
      body.closeSubpath()
      let deep = p.base.mix(p.night, 0.72)
      let colors = [p.accent, p.base, deep, p.base.mix(deep, 0.43), p.accent]
      g.fill(
        body,
        with: .linearGradient(
          Gradient(colors: colors.map { $0.color }),
          startPoint: CGPoint(x: 0, y: -ry), endPoint: CGPoint(x: 0, y: ry)))
      let shine = 0.57 * rx * cos(phase * 0.63)
      g.stroke(
        crest,
        with: .radialGradient(
          Gradient(colors: [.white, p.accent.alpha(0.16).color, .clear]),
          center: CGPoint(x: shine, y: 0), startRadius: 0, endRadius: max(fs, rx * 0.70)),
        lineWidth: fs * 0.022)
      g.stroke(edge, with: .color(p.base.alpha(0.5).color), lineWidth: fs * 0.009)
    }
  }

  func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
    Canvas { ctx, size in
      let score = p.score
      let l = score.layout
      let fs = l.fontSize
      ctx.fill(
        Path(CGRect(origin: .zero, size: size)),
        with: .radialGradient(
          Gradient(colors: [
            p.night.mix(p.base, 0.13).color, p.night.color, RGBA(0.005, 0.010, 0.022).color,
          ]),
          center: score.center, startRadius: 0, endRadius: max(l.W, l.H) * 0.65))
      for line in score.active(t) where t < line.gone {
        let (opening, closing) = line.progress(t)
        let spread =
          env.reduceMotion
          ? 1 : smoothstep(0.055, 0.71, opening) * (1 - smoothstep(0.27, 0.95, closing))
        let alpha = smoothstep(0, 0.23, opening) * (1 - smoothstep(0.78, 1, closing))
        var scene = ctx
        scene.translateBy(x: score.center.x, y: score.center.y)
        scene.scaleBy(x: line.scale, y: line.scale)
        scene.opacity = alpha
        if !env.reduceMotion {
          Self.reservoir(
            &scene, p: p, line: line, t: t, spread: spread, opening: opening, closing: closing)
        }
        for (i, w) in line.source.words.enumerated() {
          let onset = smoothstep(w.start - 0.44, w.start, t)
          let form =
            env.reduceMotion
            ? 1 : onset * smoothstep(0.36, 0.97, opening) * (1 - smoothstep(0, 0.53, closing))
          guard form > 0.002 else { continue }
          let path = l.shapes[line.source.index][i].glyphs
          let key = w.text as NSString
          let field: Field
          if let hit = p.cache.fields.object(forKey: key) {
            field = hit
          } else if let built = Field(
            path, width: w.width, fs: fs, low: env.lowPower || env.surface == .preview)
          {
            field = built
            p.cache.fields.setObject(built, forKey: key, cost: built.cols * built.rows * 8)
          } else {
            continue
          }
          let heat =
            smoothstep(w.start - 0.07, w.start + 0.07, t) * (1 - smoothstep(w.end, w.end + 0.24, t))
          let x = (w.x + w.width / 2) * spread
          let y = l.rowY(line.source, w.row, cy: 0) * spread
          let waiting = (1 - onset) * (1 - closing)
          let wobble =
            env.reduceMotion ? 0 : sin(t * 2.2 + Double(i) * 1.7) * (1 - form) * fs * 0.032 * spread
          let length = max(0.025, spread + (1 - spread) * 0.48 * min(1, fs / max(1, w.width)))
          var word = scene
          word.translateBy(x: x, y: y + wobble)
          word.scaleBy(
            x: length * (1 - 0.37 * waiting * spread),
            y: (0.34 + 0.66 * spread) * (1 - 0.58 * waiting * spread))
          word.translateBy(x: -w.width / 2, y: 0)
          func paint(_ ink: RGBA, _ high: Bool, _ opacity: Double) {
            let id = "\(high ? 1 : 0):\(form == 1 ? 1 : 0):\(w.text)" as NSString
            let stable = form == 1
            let cached = stable ? p.cache.images.object(forKey: id) : nil
            guard let image = cached ?? field.image(progress: form, ink: ink) else { return }
            if stable && cached == nil {
              p.cache.images.setObject(image, forKey: id, cost: image.bytesPerRow * image.height)
            }
            var layer = word
            layer.opacity *= opacity
            layer.draw(Image(decorative: image, scale: 1), in: field.rect)
          }
          if form == 1 {
            if heat < 0.999 { paint(p.base, false, 1) }
            if heat > 0.001 { paint(p.accent, true, heat) }
          } else {
            paint(p.base.mix(p.accent, heat), false, smoothstep(0, 0.32, form))
          }
        }
      }
    }.clipped()
  }
}
