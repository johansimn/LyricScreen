import AppKit
import CoreText
import SwiftUI

/// Mosaic: the lyrics are inlaid in a mosaic wall. Every letter is laid in courses of hand-cut
/// tesserae (marble and glass, now and then gold leaf) that run on from letter to letter, each cut
/// a little irregularly, set at its own slight tilt and bevelled into a dark grout bed. A line's
/// tesserae drop onto the wall and settle into their bed; the sung word lights up in smalti of the
/// highlight colour as a gleam runs along it; at the end of the line the tiles pop loose and fall
/// away, leaving the empty bed for a moment. Behind them the wall itself (MosaicWall, baked once)
/// in colours taken from the album, its gold leaf glinting as the light slowly moves.
struct MosaicStyle: LyricStyle {
    /// RGBA bytes (opaque) to a CGImage.
    private static func image(_ px: [UInt8], _ w: Int, _ h: Int) -> CGImage? {
        guard w > 0, h > 0, px.count == w * h * 4, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(px) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private static func songSeed(_ layout: EffectLayout) -> UInt64 {
        var h: UInt64 = 0x51A1E5
        for line in layout.lines {
            for w in line.words {
                h = (h ^ fnv(w.text)) &* 0x100000001b3
                h ^= UInt64(bitPattern: Int64((w.start * 1000).rounded()))
            }
        }
        return h
    }

    /// FNV-1a over UTF-16 code units (Dart's `fxStableHash`).
    private static func fnv(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        for c in s.utf16 { h = (h ^ UInt64(c)) &* 0x100000001b3 }
        return h
    }


  struct Tile: Sendable {
    /// The piece (glyph ∩ tessera), relative to the tessera's centre.
    let path: Path
    /// The tessera's centre, word-local.
    let center: CGPoint
    /// 0...5 marble or glass, 6 gold leaf.
    let tone: Int
    /// How it faces the key light (0 away, 1 square on, 2 towards).
    let tilt: Int
    /// Its tilt, for the moving glints.
    let nx: Double, ny: Double
    let seed: Double
    let spin: Double
  }

  struct Prepared: Sendable {
    let score: MaterialLyrics
    let words: [String: [Tile]]
    /// Each word's glyphs (word-local): the grout bed its tesserae sit in.
    let beds: [String: Path]
    let plate: CGImage?
    /// MosaicWall's gold tesserae: x, y, radius, tilt x, tilt y, kind.
    let glints: [Double]
    /// Bucket colours: (state * 7 + tone) * 3 + tilt, state 0 unsung, 1 sung.
    let colors: [RGBA]
    let grout: RGBA
    let gleam: RGBA
    let pitch: Double
    let span: (Double, Double)
  }

  // MARK: - Cutting

  /// A letter laid in tesserae: courses of height `pitch` shared by the whole line (rows anchored
  /// at the word's centre line), each course its own brick offset, each tessera its own width and
  /// its corners cut inward by its own amounts (the grout between them). Returns quads
  /// (letter-local corners: top-left, top-right, bottom-right, bottom-left) with their keys.
  /// Identical numbers in mobile/lib/ui/styles/mosaic_style.dart.
  static func tesserae(box: CGRect, pitch p: Double, key: Int) -> [([CGPoint], Int)] {
    var out: [([CGPoint], Int)] = []
    let k0 = Int((box.minY / p).rounded(.down)), k1 = Int((box.maxY / p).rounded(.down))
    guard k1 >= k0 else { return out }
    for k in k0...k1 {
      let y0 = Double(k) * p, y1 = y0 + p
      var x = -MosaicWall.hash(key, k, 31) * p
      var j = 0
      while x < box.maxX && j < 400 {
        let w = p * (0.80 + 0.45 * MosaicWall.hash(key, k * 97 + j, 33))
        let x1 = x + w
        if x1 > box.minX {
          let id = (k + 64) * 512 + j
          func jit(_ s: Int) -> Double { p * (0.045 + 0.07 * MosaicWall.hash(key, id * 8 + s, 35)) }
          out.append(([
            CGPoint(x: x + jit(0), y: y0 + jit(1)), CGPoint(x: x1 - jit(2), y: y0 + jit(3)),
            CGPoint(x: x1 - jit(4), y: y1 - jit(5)), CGPoint(x: x + jit(6), y: y1 - jit(7)),
          ], id))
        }
        x = x1
        j += 1
      }
    }
    return out
  }

  private func signature(_ path: Path) -> Int {
    var hash = Hasher()
    func add(_ p: CGPoint) {
      hash.combine(Int((p.x * 1024).rounded()))
      hash.combine(Int((p.y * 1024).rounded()))
    }
    path.forEach { e in
      switch e {
      case .move(let a): hash.combine(0); add(a)
      case .line(let a): hash.combine(1); add(a)
      case .quadCurve(let a, let b): hash.combine(2); add(a); add(b)
      case .curve(let a, let b, let c): hash.combine(3); add(a); add(b); add(c)
      case .closeSubpath: hash.combine(4)
      }
    }
    return hash.finalize()
  }

  // MARK: - Palette

  /// sRGB to linear.
  static func lin(_ c: RGBA) -> [Double] { [pow(max(c.r, 0), 2.2), pow(max(c.g, 0), 2.2), pow(max(c.b, 0), 2.2)] }

  static func hue(_ c: RGBA) -> Double {
    let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b), d = mx - mn
    guard d > 0 else { return 0 }
    var h: Double
    if mx == c.r { h = (c.g - c.b) / d } else if mx == c.g { h = (c.b - c.r) / d + 2 } else { h = (c.r - c.g) / d + 4 }
    h /= 6
    return h < 0 ? h + 1 : h
  }

  /// The wall's smalti (linear): field dark, mid, light; pale course; gold; accent; grout.
  static func wallColors(_ env: StyleEnvironment) -> ([Double], [Double], [Double], [Double], [Double]) {
    if let bg = env.albumBackground {
      let s = bg.surface.alpha(1).saturated(0.45, value: 0.55)
      let ls = lin(s)
      let field = [ls[0] * 0.17, ls[1] * 0.17, ls[2] * 0.17, ls[0] * 0.30, ls[1] * 0.30, ls[2] * 0.30,
                   ls[0] * 0.50, ls[1] * 0.50, ls[2] * 0.50]
      let pl = lin(bg.light.alpha(1).saturated(0.3, value: 0.75))
      let pale = [pl[0] * 0.22, pl[1] * 0.22, pl[2] * 0.22]
      let gold = lin(RGBA(0.86, 0.66, 0.30).mix(bg.light.alpha(1), 0.15))
      let ac = lin(RGBA.hsv(wrap(hue(s) + 0.5), 0.6, 0.45))
      return (field, pale, gold, [ac[0] * 0.5, ac[1] * 0.5, ac[2] * 0.5], [0.018, 0.016, 0.014])
    }
    return ([0.010, 0.022, 0.060, 0.018, 0.040, 0.105, 0.035, 0.075, 0.17], [0.11, 0.15, 0.20], [0.62, 0.42, 0.12],
            [0.12, 0.025, 0.02], [0.018, 0.016, 0.014])
  }

  static func wrap(_ h: Double) -> Double { h - h.rounded(.down) }

  /// The tesserae's colours: marble and glass in the lyric colour, smalti in the highlight colour,
  /// gold leaf; each in three facings.
  static func tileColors(_ env: StyleEnvironment) -> [RGBA] {
    let text = env.colors.text.alpha(1)
    let hi = env.colors.highlight.alpha(1)
    let album = env.albumBackground?.light.alpha(1)
    var marble = [RGBA(0.86, 0.82, 0.74), RGBA(0.91, 0.88, 0.81), RGBA(0.72, 0.76, 0.80),
                  RGBA(0.82, 0.74, 0.64), RGBA(0.74, 0.80, 0.75), RGBA(0.64, 0.65, 0.68)]
    marble = marble.map { m in
      var c = m.mix(text, 0.22)
      if let album { c = c.mix(album, 0.16) }
      return c
    }
    let hv = hi.saturated(0.55, value: 1)
    let h = hue(hv)
    let smalti = [hv, RGBA.hsv(h, 0.80, 0.78), hv.mix(RGBA(1, 1, 1), 0.30), RGBA.hsv(wrap(h + 0.03), 0.92, 0.92),
                  RGBA.hsv(wrap(h - 0.03), 0.70, 0.96), hv.mix(RGBA(1.0, 0.80, 0.42), 0.40)]
    let goldDim = RGBA(0.80, 0.64, 0.34), goldLit = RGBA(1.0, 0.84, 0.48).mix(hi, 0.15)
    let facing = [0.80, 0.97, 1.10]
    var out: [RGBA] = []
    for state in 0..<2 {
      for tone in 0..<7 {
        let c = tone == 6 ? (state == 0 ? goldDim : goldLit) : (state == 0 ? marble[tone] : smalti[tone])
        for f in facing { out.append(RGBA(min(1, c.r * f), min(1, c.g * f), min(1, c.b * f))) }
      }
    }
    return out
  }

  // MARK: - Preparation

  func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
    let score = MaterialLyrics(tl, env, pointSize: 90)
    let l = score.layout
    let fs = l.fontSize
    let pitch = fs * (env.lowPower || env.surface == .preview ? 0.17 : 0.118)
    // Seeded from the words and their onsets as laid out (Flutter computes the same).
    let songSeed = Int(truncatingIfNeeded: Self.songSeed(l))
    let font = env.font.nsFont(size: CGFloat(fs))
    // Pieces per glyph (the cut is the expensive part), tiles per word.
    var alphabet: [Int: [(Path, CGPoint, Int)]] = [:]
    var words: [String: [Tile]] = [:]
    var beds: [String: Path] = [:]
    for line in l.lines {
      for (i, w) in line.words.enumerated() where words[w.text] == nil {
        let shape = l.shapes[line.index][i]
        let carets = Self.carets(w.text, font)
        let wordSeed = Int(truncatingIfNeeded: Self.fnv(w.text)) ^ songSeed
        var tiles: [Tile] = []
        for (li, letter) in shape.letters.enumerated() {
          // Letter-local from its caret (as Flutter measures letters), else from its ink.
          let byChar = carets.count == shape.letters.count
          let x0 = byChar ? carets[li].1 : letter.x0
          let outline = letter.path.offsetBy(dx: -x0, dy: 0)
          // The letter's own course pattern (the same for the same character on both platforms).
          let key = byChar ? Int(truncatingIfNeeded: Self.fnv(carets[li].0)) : signature(outline)
          let pieces: [(Path, CGPoint, Int)]
          if let hit = alphabet[key] {
            pieces = hit
          } else {
            var cut: [(Path, CGPoint, Int)] = []
            let glyph = outline.cgPath
            let box = glyph.boundingBoxOfPath
            if !box.isNull, box.width > 0, box.height > 0 {
              for (quad, id) in Self.tesserae(box: box, pitch: pitch, key: key) {
                let poly = CGMutablePath()
                poly.addLines(between: quad)
                poly.closeSubpath()
                let part = glyph.intersection(poly, using: .winding)
                if part.isEmpty { continue }
                let c = CGPoint(x: (quad[0].x + quad[1].x + quad[2].x + quad[3].x) / 4,
                                y: (quad[0].y + quad[1].y + quad[2].y + quad[3].y) / 4)
                cut.append((Path(part).offsetBy(dx: -c.x, dy: -c.y), c, id))
              }
            }
            alphabet[key] = cut
            pieces = cut
          }
          for (path, c, id) in pieces {
            let tk = li * 1_048_576 + id
            let h0 = MosaicWall.hash(wordSeed, tk, 51)
            let nx = (MosaicWall.hash(wordSeed, tk, 52) - 0.5) * 0.6
            let ny = (MosaicWall.hash(wordSeed, tk, 53) - 0.5) * 0.6
            let facing = nx * -0.55 + ny * -0.83
            tiles.append(Tile(path: path, center: CGPoint(x: x0 + c.x, y: c.y),
                              tone: h0 < 0.12 ? 6 : min(5, Int((h0 - 0.12) / 0.88 * 6)),
                              tilt: facing < -0.07 ? 0 : (facing > 0.07 ? 2 : 1), nx: nx, ny: ny,
                              seed: MosaicWall.hash(wordSeed, tk, 54), spin: (MosaicWall.hash(wordSeed, tk, 55) - 0.5) * 2))
          }
        }
        words[w.text] = tiles
        beds[w.text] = shape.glyphs
      }
    }
    // The wall, baked once per canvas and palette.
    let (field, pale, gold, accent, grout) = Self.wallColors(env)
    let top = Double(env.topInset)
    let wallTile = max(fs * 0.085, 3.2)
    let baked = MosaicWall.bake(MosaicWall.Input(width: l.W, height: l.H, top: top, tile: wallTile,
                                                 lowPower: env.lowPower, field: field, pale: pale, gold: gold,
                                                 accent: accent, grout: grout, textY: score.center.y,
                                                 panel: Self.panel(score, fs: fs, tile: wallTile, top: top)))
    let first = score.lines.first?.enter ?? 0, last = score.lines.last?.gone ?? 0
    return Prepared(score: score, words: words, beds: beds, plate: Self.image(baked.plate, baked.plateW, baked.plateH),
                    glints: baked.glints, colors: Self.tileColors(env), grout: RGBA(0.075, 0.068, 0.062),
                    gleam: RGBA(1, 0.97, 0.88).mix(env.colors.highlight.alpha(1), 0.25), pitch: pitch,
                    span: (first - 0.05, last + 0.1))
  }

  /// Each visible character of `text` and its caret offset (where its advance starts).
  static func carets(_ text: String, _ font: NSFont) -> [(String, Double)] {
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
    var out: [(String, Double)] = []
    var offset = 0
    for ch in text {
      let x = Double(CTLineGetOffsetForStringIndex(line, offset, nil))
      if !ch.isWhitespace { out.append((String(ch), x)) }
      offset += String(ch).utf16.count
    }
    return out
  }

  /// The inscription tablet: room for the widest line and the most rows, inside the wall's border.
  static func panel(_ score: MaterialLyrics, fs: Double, tile t: Double, top: Double) -> [Double] {
    let l = score.layout
    var half = 0.0, tall = 0.0
    for line in score.lines {
      let w = line.source.words.map { max(abs($0.x), abs($0.x + $0.width)) }.max() ?? 0
      half = max(half, w * line.scale)
      tall = max(tall, Double(line.source.rows) * l.lineHeight * line.scale)
    }
    let h = max(l.H - top, 1)
    let cx = l.W / 2, cy = score.center.y
    let hw = min(l.W / 2 - t * 11, max(half + fs * 0.55, l.W * 0.30))
    let hh = min(h / 2 - t * 7, max(tall / 2 + fs * 0.40, h * 0.17))
    return [cx - max(hw, t * 4), cy - max(hh, t * 4), cx + max(hw, t * 4), cy + max(hh, t * 4)]
  }

  // MARK: - Demand

  func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
    let d = p.score.demand(t, env: env)
    // Between lines the gold still glints as the light moves (frozen with Reduce Motion or low power).
    if case .idle(let until) = d, !env.reduceMotion, !env.lowPower {
      if t >= p.span.0 && t <= p.span.1 { return .animating(fps: 20) }
      // Before the song the light starts moving at the span's start.
      if t < p.span.0 { return .idle(until: min(until ?? p.span.0, p.span.0)) }
    }
    return d
  }

  // MARK: - Frame

  /// Where the moving light's highlight falls in tilt space at t: a tessera tilted this way flashes.
  static func gleamAt(_ t: Double) -> (Double, Double) {
    (0.20 * sin(t * 0.19 + 0.4) + 0.08 * sin(t * 0.47), 0.18 * cos(t * 0.15 + 1.1) + 0.06 * sin(t * 0.53 + 2))
  }

  /// One tessera on its way in, at rest, or falling away: its offset, turn, scale and height.
  struct Pose { var dx = 0.0, dy = 0.0, rot = 0.0, scale = 1.0, z = 0.0, shown = true }

  static func pose(_ tile: Tile, x: Double, y: Double, along: Double, half: Double, line: MaterialLyrics.Line,
                   t: Double, fs: Double, reduce: Bool) -> Pose {
    var p = Pose()
    if reduce { return p }
    // Arrival: dropped onto the wall in reading order, then a small hop as it beds in.
    let span = max(line.ready - line.enter, 0.2)
    let drop = min(0.46, max(0.2, span * 0.62))
    let t0 = line.enter + max(0, span - drop + 0.12) * (0.62 * along + 0.38 * tile.seed)
    let e = (t - t0) / drop
    if e <= 0 { p.shown = false; return p }
    let a = tile.spin * 2.6
    if e < 1 {
      let z = 1 - e * e
      let r = fs * (0.35 + 0.6 * tile.seed) * z
      p.dx = cos(a) * r
      p.dy = (sin(a) - 0.6) * r
      p.rot = tile.spin * 1.3 * z
      p.scale = 1 + 0.6 * z
      p.z = z
    } else {
      let tau = t - t0 - drop
      let u = min(tau / 0.18, 1)
      p.z = 0.06 * sin(.pi * u) * (1 - u)
      p.scale = 1 + 0.6 * p.z
      p.rot = tile.spin * 0.06 * sin(tau * 38) * exp(-tau / 0.07)
    }
    // Departure: loosened from the middle of the line outwards, popped off and falling.
    if t > line.release {
      let span2 = max(line.gone - line.release, 0.1)
      let rel = min(1, abs(x) / max(half, 1))
      let tau = t - line.release - span2 * (0.25 * rel + 0.12 * tile.seed)
      if tau > 0 {
        let pop = min(1, tau / 0.07) * 0.30
        let side = x >= 0 ? 1.0 : -1.0
        p.dx += (side * rel * 1.6 + (tile.seed - 0.5) * 0.8) * fs * tau
        p.dy += -fs * (1.2 + 1.2 * tile.seed) * tau + 0.5 * fs * 22 * tau * tau
        p.rot += tile.spin * 7 * tau
        p.z = max(p.z, pop)
        p.scale = 1 + 0.5 * p.z
      }
    }
    return p
  }

  func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
    Canvas { ctx, size in
      Self.draw(&ctx, size: size, p: p, t: t, env: env)
    }.clipped()
  }

  static func draw(_ ctx: inout GraphicsContext, size: CGSize, p: Prepared, t: Double, env: StyleEnvironment) {
    let score = p.score
    let l = score.layout
    let fs = l.fontSize
    let reduce = env.reduceMotion
    let full = CGRect(origin: .zero, size: size)
    if let plate = p.plate {
      ctx.draw(Image(decorative: plate, scale: 1).interpolation(.high), in: full)
    } else {
      ctx.fill(Path(full), with: .color(RGBA(0.02, 0.03, 0.05).color))
    }
    // The light moves only while the stage is awake.
    let ta = reduce || env.lowPower ? p.span.0 : min(max(t, p.span.0), p.span.1)
    let (hx, hy) = gleamAt(ta)
    var add = ctx
    add.blendMode = .plusLighter

    // Gold leaf on the wall catching the light.
    var soft = Path(), core = Path()
    var i = 0
    while i + 5 < p.glints.count {
      let dx = p.glints[i + 3] - hx, dy = p.glints[i + 4] - hy
      let s = exp(-(dx * dx + dy * dy) / 0.0035)
      if s > 0.25 {
        let x = p.glints[i], y = p.glints[i + 1], r = p.glints[i + 2]
        let rr = r * (0.9 + 0.8 * s)
        soft.addEllipse(in: CGRect(x: x - rr, y: y - rr, width: rr * 2, height: rr * 2))
        if s > 0.7 { core.addEllipse(in: CGRect(x: x - r * 0.45, y: y - r * 0.45, width: r * 0.9, height: r * 0.9)) }
      }
      i += 6
    }
    add.fill(soft, with: .color(RGBA(1, 0.86, 0.55).alpha(0.30).color))
    add.fill(core, with: .color(RGBA(1, 0.97, 0.88).alpha(0.75).color))

    for line in score.active(t) where t < line.gone {
      var scene = ctx
      scene.translateBy(x: score.center.x, y: score.center.y)
      scene.scaleBy(x: line.scale, y: line.scale)
      let (open, close) = line.progress(t)
      // The line fades in as its first tesserae drop, and out as the last ones fall.
      scene.opacity = reduce
        ? smoothstep(0, 0.26, open) * (1 - smoothstep(0.7, 1, close))
        : smoothstep(0, 0.26, open) * (1 - smoothstep(0.45, 1, (t - line.release) / max(line.gone - line.release, 0.1)))
      var sceneAdd = scene
      sceneAdd.blendMode = .plusLighter
      let half = (line.source.words.map { max(abs($0.x), abs($0.x + $0.width)) }.max() ?? 1)
      let pitch = p.pitch
      // Buckets: bodies per colour, settled tiles (their rims and shadow drawn from the buckets),
      // shadows of tiles in the air, the gleam and the glints.
      var bodies = [Path](repeating: Path(), count: 42)
      var settled = Path()
      var lifted = [Path(), Path()]
      var hotPath = Path(), glintPath = Path(), glintCore = Path()
      // The grout bed: as the tiles arrive, and until they have gone.
      let bedAlpha = reduce ? 1 : smoothstep(0.0, 0.55, open) * (1 - smoothstep(0.15, 0.85, close))
      var bed = Path()
      for w in line.source.words {
        let row = l.rowY(line.source, w.row, cy: 0)
        if let b = p.beds[w.text] { bed.addPath(b, transform: CGAffineTransform(translationX: w.x, y: row)) }
      }
      if bedAlpha > 0.003 { scene.fill(bed, with: .color(p.grout.alpha(bedAlpha).color)) }

      for w in line.source.words {
        let row = l.rowY(line.source, w.row, cy: 0)
        let hot = smoothstep(w.start - 0.1, w.start + 0.04, t) * (1 - smoothstep(w.end, w.end + 0.16, t))
        let progress = clamp01((t - w.start) / max(0.1, w.end - w.start))
        for tile in p.words[w.text] ?? [] {
          let x = w.x + tile.center.x
          let y = row + tile.center.y
          let along = clamp01(tile.center.x / max(1, w.width))
          var ps = pose(tile, x: x, y: y, along: along, half: half, line: line, t: t, fs: fs, reduce: reduce)
          if !ps.shown { continue }
          // The gleam running along the sung word lifts its tesserae a little.
          let gleam = max(0, 1 - abs(progress - along) * 6) * hot
          if !reduce { ps.z += gleam * 0.12 }
          let m = CGAffineTransform(translationX: x + ps.dx, y: y + ps.dy - (reduce ? 0 : gleam * 0.04 * fs))
            .rotated(by: ps.rot).scaledBy(x: ps.scale, y: ps.scale)
          let sung = hot > 0.22 && along <= progress + 0.15
          let index = ((sung ? 7 : 0) + tile.tone) * 3 + tile.tilt
          bodies[index].addPath(tile.path, transform: m)
          if ps.z > 0.004 {
            let off = fs * 0.16 * ps.z
            lifted[ps.z > 0.25 ? 1 : 0].addPath(tile.path, transform: m.concatenating(
              CGAffineTransform(translationX: off * 0.6, y: off)))
          } else {
            settled.addPath(tile.path, transform: m)
          }
          if gleam > 0.54 { hotPath.addPath(tile.path, transform: m) }
          // The moving light on tesserae tilted its way (gold leaf flashes).
          let gx = tile.nx - hx, gy = tile.ny - hy
          let s = exp(-(gx * gx + gy * gy) / (tile.tone == 6 ? 0.006 : 0.0035))
          if s > 0.35 {
            glintPath.addPath(tile.path, transform: m)
            if s > 0.75 && tile.tone == 6 { glintCore.addPath(tile.path, transform: m) }
          }
        }
      }
      var all = Path()
      for b in bodies where !b.isEmpty { all.addPath(b) }
      // Shadows: settled tiles close to the bed, lifted ones further and softer.
      let sh = fs * 0.012
      scene.fill(settled.offsetBy(dx: sh * 0.6, dy: sh), with: .color(RGBA(0, 0, 0).alpha(0.45).color))
      if !lifted[0].isEmpty { scene.fill(lifted[0], with: .color(RGBA(0, 0, 0).alpha(0.35).color)) }
      if !lifted[1].isEmpty { scene.fill(lifted[1], with: .color(RGBA(0, 0, 0).alpha(0.18).color)) }
      // Bevels: a dark lower rim and a light upper one where each tessera meets the grout.
      scene.fill(all.offsetBy(dx: pitch * 0.030, dy: pitch * 0.045), with: .color(RGBA(0, 0, 0).alpha(0.55).color))
      scene.fill(all.offsetBy(dx: -pitch * 0.025, dy: -pitch * 0.035), with: .color(RGBA(1, 1, 1).alpha(0.30).color))
      for (k, path) in bodies.enumerated() where !path.isEmpty {
        scene.fill(path, with: .color(p.colors[k].color))
      }
      if !hotPath.isEmpty { sceneAdd.fill(hotPath, with: .color(p.gleam.alpha(0.42).color)) }
      if !glintPath.isEmpty { sceneAdd.fill(glintPath, with: .color(RGBA(1, 0.95, 0.82).alpha(0.22).color)) }
      if !glintCore.isEmpty { sceneAdd.fill(glintCore, with: .color(RGBA(1, 0.97, 0.9).alpha(0.35).color)) }
    }
  }
}
