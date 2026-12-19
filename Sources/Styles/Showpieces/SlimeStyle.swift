import AppKit
import SwiftUI
import simd

/// Slime: every word is a body of glossy, translucent goo. A bead of slime condenses out of
/// nothing where each letter will be, swells and merges with its neighbours, and the letters
/// inflate out of the beads from the bottom up, webbed together while they pull apart; the word
/// settles with a viscous wobble. On release gravity takes over: the letters slump and run down,
/// each stem at its own pace, thinning as they stretch until they tear, while the slime gathers
/// into drops at their feet whose necks thin until they snap and the drops fall away. One
/// signed-distance surface describes beads, letters and drips, and the shading follows its
/// changing normal: a rounded body, thick wet highlights, light scattered through its thin edges
/// and a few suspended bubbles.
struct SlimeStyle: LyricStyle {
  /// Beads start to condense this long before a word is sung.
  static let lead = 0.55
  static let wobbleTime = 1.3
  /// The letters run and tear over this long; their drops let go on the way.
  static let meltTime = 0.9
  /// Falling drops accelerate at this many em per second².
  static let gravity = 9.0
  /// A torn thread snaps back up this fast.
  static let recoil = 0.2
  /// Every drop has let go and its thread has snapped back this long after the melt began.
  static let meltEnd: Double = meltTime * 0.95 + recoil + 0.02

  struct Palette: Sendable {
    let base, accent, night: RGBA
  }

  struct WordClock: Sendable {
    let rise, formed, melt: Double
    let salt: UInt64
  }

  struct LineClock: Sendable {
    let words: [WordClock]
    /// The last drop has left the screen.
    let end: Double
  }

  struct Prepared: Sendable {
    let score: MaterialLyrics
    let clocks: [LineClock]
    let cache: Cache
    let pal: Palette
  }

  final class Cache: @unchecked Sendable {
    let fields = NSCache<NSString, Field>()
    let images = NSCache<NSString, CGImage>()
    var dropRects: [Float: CGRect] = [:]
    init() {
      fields.totalCostLimit = 48 << 20
      images.totalCostLimit = 32 << 20
    }
  }

  /// What a word looks like at one instant.
  struct Look {
    var grow: Float = 1  // 0 nothing ... 1 letters formed
    var clock: Float = -1  // seconds since the melt began (< 0 before it)
    var heat: Float = 0
    var phase: Float = 0
    var drips: [SIMD4<Float>] = []
    var melt: Float { clock > 0 ? clock / Float(SlimeStyle.meltTime) : 0 }
  }

  /// The colours of one word's goo.
  struct Inks {
    var core, light, glow, sky: SIMD3<Float>
    var emit: Float

    init(_ ink: RGBA, heat: Double) {
      let c = SIMD3<Float>(Float(ink.r), Float(ink.g), Float(ink.b))
      let white = SIMD3<Float>(1, 1, 1)
      core = c + (c * c * 0.9 - c) * 0.55
      light = c + (white - c) * 0.32
      glow = simd_min(white, (c + (white - c) * 0.12) * 1.08)
      sky = white + (c - white) * 0.22
      emit = Float(heat) * 0.18
    }
  }

  // MARK: - Field

  /// One word's signed distance in em (negative inside) on a bitmap with room for the beads and
  /// for drips below the baseline, plus the static features of its goo: suspended bubbles, one
  /// bead per letter (as much slime as the letter's ink) and the feet it drips from.
  final class Field: @unchecked Sendable {
    let cols, rows: Int
    let rect: CGRect
    let em: Float
    let base, cap, left, right: Float
    let glyph: [Float]
    let bubbles: [Float]
    /// One per letter: x, y (px, the ink's centre), radius (em, the same area as the ink), order
    /// (0...1, a shuffled stagger).
    let beads: [SIMD4<Float>]
    /// Drips from the letters' feet: x, y (px, the bottom of the ink), size (0...1), order (0...1).
    let drips: [SIMD4<Float>]

    init?(_ shape: WordShape, width: Double, fs: Double, baseline: Double, low: Bool, seed: UInt64) {
      let path = shape.glyphs
      let bounds = path.boundingRect
      guard bounds.width > 0, bounds.height > 0 else { return nil }
      let capTop = baseline - 0.71 * fs
      let minX = min(bounds.minX, 0) - 0.24 * fs
      let maxX = max(bounds.maxX, width) + 0.24 * fs
      let minY = min(bounds.minY, capTop) - 0.2 * fs
      let maxY = max(bounds.maxY, baseline) + 0.8 * fs
      let box = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
      let scale = min(low ? 1.2 : 2.0, (low ? 86 : 164) / fs, 2600 / box.width)
      let w = max(5, Int(ceil(box.width * scale)))
      let h = max(5, Int(ceil(box.height * scale)))
      guard w * h < 2_400_000,
        let cg = CGContext(
          data: nil, width: w, height: h, bitsPerComponent: 8,
          bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
          bitmapInfo: CGImageAlphaInfo.none.rawValue)
      else { return nil }
      cols = w
      rows = h
      rect = CGRect(x: box.minX, y: box.minY, width: Double(w) / scale, height: Double(h) / scale)
      let em = Float(fs * scale)
      self.em = em
      base = Float((baseline - box.minY) * scale)
      cap = Float((capTop - box.minY) * scale)
      left = Float(-box.minX * scale)
      right = Float((width - box.minX) * scale)
      cg.translateBy(x: -box.minX * scale, y: Double(h) + box.minY * scale)
      cg.scaleBy(x: scale, y: -scale)
      cg.setFillColor(gray: 1, alpha: 1)
      cg.addPath(path.cgPath)
      cg.fillPath()
      guard let px = cg.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
      var d = [Float](repeating: 10000, count: w * h)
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
      for k in 0..<(w * h) {
        d[k] = (px[k] >= 128 ? -d[k] : d[k]) / em
      }
      Self.clampBorder(&d, w, h)
      // Two small binomial blurs round off the chamfer's facets, so highlights glide smoothly.
      Self.soften(&d, w, h)
      Self.soften(&d, w, h)
      // A slight, slow unevenness of the surface, so the highlights wander like on real goo.
      for y in 0..<h {
        let v = Float(y) / em
        for x in 0..<w {
          let u = Float(x) / em
          d[y * w + x] += Self.lumps(u, v)
        }
      }
      Self.clampBorder(&d, w, h)
      glyph = d

      var rng = SeededRandom(seed, 0xB0BB1E)
      // Bubbles: a few beads of air held in the goo, a lit rim and a glint each.
      var bub = [Float](repeating: 0, count: w * h)
      let want = Int(width / fs * 2.2) + 1
      var placed = 0
      var tries = 0
      while placed < want && tries < want * 60 {
        tries += 1
        let bx = Float(rng.range(Double(left), Double(right)))
        let by = Float(rng.range(Double(cap), Double(base) + 0.15 * Double(em)))
        let br = Float(rng.range(0.013, 0.024)) * em
        let ix = Int(bx)
        let iy = Int(by)
        guard ix > 0, iy > 0, ix < w - 1, iy < h - 1, d[iy * w + ix] < -(br / em + 0.014) else { continue }
        placed += 1
        for y in max(0, Int(by - br - 2))...min(h - 1, Int(by + br + 2)) {
          for x in max(0, Int(bx - br - 2))...min(w - 1, Int(bx + br + 2)) {
            let dx = (Float(x) - bx) / br
            let dy = (Float(y) - by) / br
            let r = (dx * dx + dy * dy).squareRoot()
            guard r < 1.1 else { continue }
            let ring = Self.step(0.6, 0.92, r) * (1 - Self.step(0.92, 1.08, r)) * 0.32
            let sx = dx + 0.34
            let sy = dy + 0.4
            let spot = 0.85 * (1 - Self.step(0, 0.36, (sx * sx + sy * sy).squareRoot()))
            let v = ring + spot
            let k = y * w + x
            if abs(v) > abs(bub[k]) { bub[k] = v }
          }
        }
      }
      bubbles = bub

      // One bead per letter, holding as much slime as its ink, centred on the ink.
      let letters = shape.letters.filter { $0.x1 > $0.x0 }
      var spans: [(Int, Int)] = letters.map {
        (max(0, Int(Float(($0.x0 - box.minX) * scale))), min(w - 1, Int(Float(($0.x1 - box.minX) * scale))))
      }
      while spans.count > 14 {
        // Long words: neighbours share a bead.
        var merged: [(Int, Int)] = []
        var i = 0
        while i < spans.count {
          if i + 1 < spans.count { merged.append((spans[i].0, spans[i + 1].1)); i += 2 } else { merged.append(spans[i]); i += 1 }
        }
        spans = merged
      }
      // Beads and drips draw from their own streams, so a slightly different raster (and with it
      // a different number of bubble tries) cannot reshuffle them.
      rng = SeededRandom(seed, 0xBEAD5)
      var beads: [SIMD4<Float>] = []
      for (x0, x1) in spans where x1 > x0 {
        var area: Float = 0
        var sx: Float = 0
        var sy: Float = 0
        for y in 0..<h {
          for x in x0...x1 where px[y * w + x] >= 128 {
            area += 1
            sx += Float(x)
            sy += Float(y)
          }
        }
        guard area > 4 else { continue }
        let r = (area / .pi).squareRoot() / em
        beads.append(SIMD4(sx / area, sy / area, min(max(r, 0.07), 0.26), Float(rng.unit())))
      }
      self.beads = beads

      // Small drips hang from the low points of the letters: their feet and descenders.
      var bottom = [Float](repeating: -1, count: w)
      for x in 0..<w {
        var y = h - 1
        while y >= 0 && px[y * w + x] < 128 { y -= 1 }
        bottom[x] = Float(y)
      }
      var sites: [SIMD2<Float>] = []
      for (x0, x1) in spans where x1 > x0 {
        var low: Float = -1
        for x in x0...x1 { low = max(low, bottom[x]) }
        guard low > 0 else { continue }
        let parts = Float(x1 - x0) > 0.32 * em ? 2 : 1
        for part in 0..<parts {
          let a = x0 + (x1 - x0) * part / parts
          let b = x0 + (x1 - x0) * (part + 1) / parts
          var best = -1
          var depth: Float = -1
          for x in a...b where bottom[x] > depth {
            depth = bottom[x]
            best = x
          }
          if best >= 0, depth >= low - 0.05 * em,
            sites.last.map({ abs($0.x - Float(best)) > 0.1 * em }) ?? true
          {
            sites.append(SIMD2(Float(best), depth))
          }
        }
      }
      rng = SeededRandom(seed, 0xD819)
      var drips: [SIMD4<Float>] = []
      for s in sites where drips.count < 16 {
        drips.append(SIMD4(s.x, s.y, Float(rng.range(0.3, 1)), Float(rng.unit())))
      }
      self.drips = drips
    }

    @inline(__always) static func step(_ a: Float, _ b: Float, _ x: Float) -> Float {
      let t = min(max((x - a) / (b - a), 0), 1)
      return t * t * (3 - 2 * t)
    }

    /// The border copies its neighbours (the chamfer leaves it unset), so blurring and sampling
    /// past the edge stay smooth.
    static func clampBorder(_ d: inout [Float], _ w: Int, _ h: Int) {
      for x in 0..<w {
        d[x] = d[w + x]
        d[(h - 1) * w + x] = d[(h - 2) * w + x]
      }
      for y in 0..<h {
        d[y * w] = d[y * w + 1]
        d[y * w + w - 1] = d[y * w + w - 2]
      }
    }

    /// Surface unevenness in em at (u, v) em.
    @inline(__always) static func lumps(_ u: Float, _ v: Float) -> Float {
      0.0017 * (sin(u * 9.7 + v * 4.1) + sin(v * 12.3 - u * 5.3 + 1.3) + sin((u + v) * 7.1 + 2.9))
    }

    /// A separable [1 4 6 4 1] / 16 blur, edges clamped.
    static func soften(_ d: inout [Float], _ w: Int, _ h: Int) {
      var t = d
      for y in 0..<h {
        let r = y * w
        for x in 0..<w {
          let a = d[r + max(x - 2, 0)] + d[r + min(x + 2, w - 1)]
          let b = d[r + max(x - 1, 0)] + d[r + min(x + 1, w - 1)]
          t[r + x] = (a + 4 * b + 6 * d[r + x]) / 16
        }
      }
      for y in 0..<h {
        let y0 = max(y - 2, 0) * w
        let y1 = max(y - 1, 0) * w
        let y3 = min(y + 1, h - 1) * w
        let y4 = min(y + 2, h - 1) * w
        let r = y * w
        for x in 0..<w {
          d[r + x] = (t[y0 + x] + t[y4 + x] + 4 * (t[y1 + x] + t[y3 + x]) + 6 * t[r + x]) / 16
        }
      }
    }

    /// The drip sites of one occurrence of the word: the same feet, their own timing and size.
    func drips(salt: UInt64) -> [SIMD4<Float>] {
      drips.enumerated().map { i, d in
        let (a, b, _) = hash3(i, 0, 0, salt)
        var out = d
        out.w = (d.w + Float(a)) * 0.5
        out.z = min(1, max(0.2, d.z + Float(b - 0.5) * 0.4))
        return out
      }
    }

    /// A hanging drop at one instant (px / em): its top, the neck radius there, the bulb's radius
    /// and how far below the top the bulb hangs; `fall` is the time since it let go (or < 0).
    struct Hang { var x, top, r1, r2, len, fall: Float }

    /// How a melting word runs: each stem stretches down at its own pace from an anchor above
    /// the caps that itself sinks, and the slime thins as it stretches.
    struct Run {
      /// `drain`: the height (0 baseline, 1 caps) above which the slime has run off.
      let melt, strain, anchor, sink, thin, drain, fat, phase: Float

      init(_ melt: Float, cap: Float, em: Float, phase: Float) {
        self.melt = melt
        strain = 0.62 * pow(Field.step(0, 0.95, melt), 1.35)
        anchor = cap - 0.05 * em
        sink = 0.5 * em * pow(Field.step(0.12, 0.9, melt), 1.6)
        thin = 0.07 * Field.step(0.7, 1, melt)
        drain = 1.3 - 1.75 * Field.step(0.12, 1, melt)
        fat = Field.step(0.15, 0.55, melt) * (1 - Field.step(0.7, 1, melt))
        self.phase = phase
      }

      /// How fast the column at x runs (about 0.4...1.4).
      @inline(__always) func pace(_ x: Float, em: Float) -> Float {
        let u = x / em
        return 0.9 + 0.32 * sin(u * 6.1 + phase) + 0.22 * sin(u * 13.7 + 1.9 * phase)
      }
    }

    /// A drip at a letter's foot: it rides the run down, gathers slime into a bulb, hangs, thins
    /// at the neck and lets go; the thread it leaves snaps back.
    func drip(_ d: SIMD4<Float>, run: Run) -> Hang? {
      let m = run.melt
      let start = 0.1 + 0.22 * d.w
      let snap = 0.66 + 0.26 * d.w
      guard m > start else { return nil }
      let s = run.strain * run.pace(d.x, em: em)
      let top = run.anchor + run.sink + (d.y - run.anchor) * (1 + s) - 0.01 * em
      let reach = min(0.1 + 0.2 * d.z, (Float(rows) - 2 - top) / em - 0.1)
      guard reach > 0.02 else { return nil }
      let bulb = (0.032 + 0.04 * d.z) * Self.step(start, start + 0.3, m)
      if m < snap {
        let h = Self.step(start, snap, m)
        let neck = bulb * (0.72 - 0.6 * Self.step(0.55, 1, h))
        return Hang(x: d.x, top: top, r1: neck, r2: bulb, len: reach * pow(h, 1.3), fall: -1)
      }
      let fall = (m - snap) * Float(SlimeStyle.meltTime)
      let back = 1 - Self.step(0, Float(SlimeStyle.recoil), fall)
      let neck = bulb * 0.14 * back - 0.02 * (1 - back)
      return Hang(x: d.x, top: top, r1: neck, r2: neck + bulb * 0.35 * back, len: reach * 0.45 * back, fall: fall)
    }

    /// A letter's bead while the word condenses: it swells out of nothing a little low and rises
    /// into place.
    func bead(_ b: SIMD4<Float>, grow: Float) -> Hang {
      let on = Self.step(b.w * 0.3, b.w * 0.3 + 0.4, grow)
      let r = (b.z + 0.03) * on - 0.03
      let y = b.y + 0.14 * em * (1 - Self.step(0, 0.7, grow))
      // Each bead quivers as it swells: `len` carries its vertical squash (1 round).
      let quiver = 1 + 0.16 * sin(grow * 17 + b.w * 6.3) * (1 - grow)
      return Hang(x: b.x, top: y, r1: r, r2: r, len: quiver * quiver, fall: -1)
    }

    /// The field at every pixel, in em, and the bubbles carried along with the slime.
    func shape(_ look: Look, into out: UnsafeMutablePointer<Float>, bubbles bubOut: UnsafeMutablePointer<Float>) {
      let w = cols
      let h = rows
      let em = self.em
      let base = self.base
      let height = max(1, base - cap)
      let growing = look.grow < 1 && look.clock <= 0
      let melting = look.clock > 0
      let gq = min(max((look.grow - 0.3) / 0.7, 0), 1)
      let stretch: Float = 0.45 + 0.55 * pow(gq, 0.85)
      let middle = base - 0.3 * em
      let run = Run(look.melt, cap: cap, em: em, phase: look.phase)
      let beads = growing ? self.beads.map { bead($0, grow: look.grow) } : []
      let reach = (beads.map { max($0.r1, $0.r2) }.max() ?? 0) + 0.5
      var drips: [Hang] = []
      if melting {
        for d in look.drips {
          if let n = drip(d, run: run), n.r1 > -0.015 || n.r2 > 0.002 { drips.append(n) }
        }
      }
      let bridge: Float = 0.045
      let strains = melting ? (0..<w).map { run.strain * run.pace(Float($0), em: em) } : [0]
      let beadList = beads.isEmpty ? [Hang(x: -1e6, top: 0, r1: 0, r2: 0, len: 0, fall: 0)] : beads
      let dripList = drips.isEmpty ? [Hang(x: -1e6, top: 0, r1: 0, r2: 0, len: 0, fall: 0)] : drips
      let beadCount = beads.count
      let dripCount = drips.count
      // Raw pointers in the loop: no reference counting per pixel.
      glyph.withUnsafeBufferPointer { gp in
        bubbles.withUnsafeBufferPointer { bp in
          strains.withUnsafeBufferPointer { sp in
            beadList.withUnsafeBufferPointer { bdp in
              dripList.withUnsafeBufferPointer { dp in
                let g = gp.baseAddress!
                let bub = bp.baseAddress!
                let st = sp.baseAddress!
                let bd = bdp.baseAddress!
                let dr = dp.baseAddress!
                let chunks = max(1, min(10, h / 20))
                DispatchQueue.concurrentPerform(iterations: chunks) { c in
                  let y0 = h * c / chunks
                  let y1 = h * (c + 1) / chunks
                  for iy in y0..<y1 {
                    let y = Float(iy)
                    let up = min(max((base - y) / height, 0), 1)
                    for ix in 0..<w {
                      let x = Float(ix)
                      var sy = y
                      var f: Float
                      var q: Float = 1
                      if growing {
                        sy = middle + (y - middle) / stretch
                        let gd = Self.sample(g, w, h, x, sy) * stretch
                        var pool: Float = 0.5
                        for i in 0..<beadCount {
                          let b = bd[i]
                          let ex = (x - b.x) / em
                          if abs(ex) > reach { continue }
                          let ey = (y - b.top) / em
                          pool = Self.smin(pool, (ex * ex + ey * ey * b.len).squareRoot() - b.r1, 0.13)
                        }
                        q = Self.step(0, 1, gq * 1.6 - 0.6 * up)
                        f = pool + (gd - pool) * q - bridge * 4 * q * (1 - q)
                      } else if melting {
                        // The slime stretches down from the anchor and drains from the top first.
                        let s = st[ix]
                        sy = run.anchor + (y - run.anchor - run.sink) / (1 + s)
                        let high = min(max((base - sy) / height, 0), 1)
                        // Graded: the tops thin to threads first, faster where the column runs
                        // faster, while the slime gathers low down and feeds the drips.
                        let front = run.drain - 0.3 * (s / max(run.strain, 0.001) - 0.9) * min(run.strain * 4, 1)
                        let gone = 0.12 * Self.step(front - 0.65, front + 0.2, high)
                        let gather = 0.022 * (1 - high) * run.fat
                        f = Self.sample(g, w, h, x, sy) + run.thin + gone - gather + 0.01 * s
                        q = 1 - Self.step(0.5, 1, run.melt)
                      } else {
                        f = g[iy * w + ix]
                      }
                      for i in 0..<dripCount {
                        let d = dr[i]
                        let ex = (x - d.x) / em
                        if abs(ex) > max(d.r1, d.r2) + 0.07 { continue }
                        f = Self.smin(f, Self.capsule(ex, (y - d.top) / em, d.r1, d.r2, d.len), 0.045)
                      }
                      let k = iy * w + ix
                      out[k] = f
                      let by = min(max(Int(sy + 0.5), 0), h - 1)
                      bubOut[k] = bub[by * w + ix] * q
                    }
                  }
                }
              }
            }
          }
        }
      }
    }

    @inline(__always) static func sample(_ g: UnsafePointer<Float>, _ w: Int, _ h: Int, _ x: Float, _ y: Float) -> Float {
      let fx = min(max(x, 0), Float(w - 1) - 0.001)
      let fy = min(max(y, 0), Float(h - 1) - 0.001)
      let ix = Int(fx)
      let iy = Int(fy)
      let ax = fx - Float(ix)
      let ay = fy - Float(iy)
      let k = iy * w + ix
      let a = g[k] + (g[k + 1] - g[k]) * ax
      let b = g[k + w] + (g[k + w + 1] - g[k + w]) * ax
      return a + (b - a) * ay
    }

    @inline(__always) static func smin(_ a: Float, _ b: Float, _ k: Float) -> Float {
      let h = max(k - abs(a - b), 0) / k
      return min(a, b) - h * h * k * 0.25
    }

    /// A hanging drop: a neck of radius r1 at the top, a bulb of radius r2 `len` below it.
    @inline(__always) static func capsule(_ px: Float, _ py: Float, _ r1: Float, _ r2: Float, _ len: Float) -> Float {
      let x = abs(px)
      let h = max(len, abs(r1 - r2) + 0.0005)
      let b = (r1 - r2) / h
      let a = max(0, 1 - b * b).squareRoot()
      let k = -b * x + a * py
      if k < 0 { return (x * x + py * py).squareRoot() - r1 }
      if k > a * h {
        let dy = py - h
        return (x * x + dy * dy).squareRoot() - r2
      }
      return x * a + py * b - r1
    }

    // MARK: Shading

    func image(_ look: Look, inks: Inks) -> CGImage? {
      let w = cols
      let h = rows
      let field = UnsafeMutablePointer<Float>.allocate(capacity: w * h)
      let bub = UnsafeMutablePointer<Float>.allocate(capacity: w * h)
      defer {
        field.deallocate()
        bub.deallocate()
      }
      shape(look, into: field, bubbles: bub)
      // The light the goo lets through fades as it thins away.
      let gain = (1 + 2 * inks.emit) * (1 - Self.step(0.12, 0.5, look.melt))
      return Self.shade(field, bub, w, h, em: em, inks: inks, glow: gain)
    }

    /// A free drop of slime, shaded like the words: radius 0.07 em at this field's resolution.
    func dropImage(inks: Inks) -> (CGImage, CGRect)? {
      let r: Float = 0.07
      let side = Int(ceil(2 * (r + 0.18) * em)) | 1
      let c = Float(side) / 2
      let field = UnsafeMutablePointer<Float>.allocate(capacity: side * side)
      defer { field.deallocate() }
      for y in 0..<side {
        for x in 0..<side {
          let dx = Float(x) + 0.5 - c
          let dy = Float(y) + 0.5 - c
          field[y * side + x] = (dx * dx + dy * dy).squareRoot() / em - r
        }
      }
      guard let image = Self.shade(field, nil, side, side, em: em, inks: inks) else { return nil }
      let pt = Double(side) / Double(em) / Double(r)
      return (image, CGRect(x: -pt / 2, y: -pt / 2, width: pt, height: pt))
    }

    /// Shades a field (em) into premultiplied sRGB: a rounded body lit from the upper left, with
    /// thick wet highlights, a sky reflection at grazing angles, light scattered out through the
    /// thin lower edges, bubbles, and a faint glow of light that the goo lets through.
    static func shade(
      _ field: UnsafePointer<Float>, _ bub: UnsafePointer<Float>?, _ w: Int, _ h: Int, em: Float, inks: Inks,
      glow glowGain: Float = 1
    ) -> CGImage? {
      guard
        let space = CGColorSpace(name: CGColorSpace.sRGB),
        let cg = CGContext(
          data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 4 * w,
          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
        let pixels = cg.data?.assumingMemoryBound(to: UInt8.self)
      else { return nil }
      let bevel: Float = 0.06
      let light = simd_normalize(SIMD3<Float>(-0.42, -0.7, 0.58))
      let half = simd_normalize(light + SIMD3<Float>(0, 0, 1))
      let rim = simd_normalize(simd_normalize(SIMD3<Float>(0.5, 0.62, 0.6)) + SIMD3<Float>(0, 0, 1))
      let chunks = max(1, min(8, h / 24))
      DispatchQueue.concurrentPerform(iterations: chunks) { c in
        let y0 = max(1, h * c / chunks)
        let y1 = min(h - 1, h * (c + 1) / chunks)
        for iy in y0..<y1 {
          for ix in 1..<(w - 1) {
            let k = iy * w + ix
            let f = field[k]
            if f > 0.2 { continue }
            var col = SIMD3<Float>(0, 0, 0)
            var alpha: Float = 0
            let cov = min(max(0.5 - f * em, 0), 1)
            if cov > 0 {
              let gx = (field[k + 1] - field[k - 1]) * 0.5 * em
              let gy = (field[k + w] - field[k - w]) * 0.5 * em
              let glen = max((gx * gx + gy * gy).squareRoot(), 1e-4)
              let nx = gx / glen
              let ny = gy / glen
              let depth = min(max(-f / max(glen, 0.25), 0), bevel)
              let rise = max(bevel * bevel - (bevel - depth) * (bevel - depth), 1e-7).squareRoot()
              let slope = min((bevel - depth) / max(rise, 0.2 * bevel), 4.5)
              let n = simd_normalize(SIMD3<Float>(nx * slope, ny * slope, 1))
              let thick = rise / bevel
              let diffuse = max(simd_dot(n, light), 0)
              let nh = max(simd_dot(n, half), 0)
              let nh2 = max(simd_dot(n, rim), 0)
              // Integer powers by squaring: the same numbers on every platform, and cheap.
              let h2 = nh * nh
              let h4 = h2 * h2
              let h8 = h4 * h4
              let h16 = h8 * h8
              let h64 = h16 * h16 * h16 * h16
              let r2 = nh2 * nh2
              let r4 = r2 * r2
              let r8 = r4 * r4
              let r16 = r8 * r8
              let spec = 1.05 * h64 + 0.3 * h16
              let spec2 = 0.36 * r16 * r16
              let edge = 1 - n.z
              let fres = edge * edge * edge
              let sky = step(-0.3, 0.75, -n.y)
              let thin = 1 - thick
              let scatter = thin * thin.squareRoot() * max(0, 0.5 * nx + 0.85 * ny)
              let tq = thick.squareRoot()
              var albedo = inks.light + (inks.core - inks.light) * (tq * tq.squareRoot())
              albedo += inks.glow * inks.emit
              col = albedo * (0.42 + 0.68 * diffuse) + inks.glow * (scatter * 0.55 + spec2)
              col += SIMD3<Float>(repeating: spec) + inks.sky * (fres * (0.05 + 0.42 * sky))
              if let bub { col += SIMD3<Float>(repeating: bub[k] * 0.4 * thick) }
              col = simd_clamp(col, SIMD3<Float>(repeating: 0), SIMD3<Float>(repeating: 1))
              alpha = cov * (0.9 + 0.1 * thick)
              col *= alpha
            }
            let fall = max(0, 1 - max(f, 0) / 0.2)
            let glow = 0.13 * fall * fall * fall * fall * (1 - alpha) * glowGain
            col += inks.glow * glow
            alpha += glow
            let j = k * 4
            pixels[j] = UInt8(min(col.x, 1) * 255)
            pixels[j + 1] = UInt8(min(col.y, 1) * 255)
            pixels[j + 2] = UInt8(min(col.z, 1) * 255)
            pixels[j + 3] = UInt8(min(alpha, 1) * 255)
          }
        }
      }
      return cg.makeImage()
    }
  }

  // MARK: - Prepare

  private static func opaque(_ c: RGBA) -> RGBA { RGBA(c.r, c.g, c.b) }

  func prepare(_ tl: LyricsTimeline, env: StyleEnvironment) -> Prepared {
    let album = env.albumBackground
    // The goo takes the album's own hue at the saturation of slime; the default is lime-teal.
    let base: RGBA
    if let light = album?.light {
      base = Self.opaque(light).saturated(0.6, value: 0.86)
    } else {
      base = RGBA(0.30, 0.84, 0.62).mix(Self.opaque(env.colors.secondary), 0.10)
    }
    let accent = base.mix(RGBA(1, 1, 1), 0.40).mix(Self.opaque(env.colors.highlight), 0.22)
    let night = RGBA(0.012, 0.028, 0.038).mix(album?.shadow ?? RGBA(0.02, 0.06, 0.08), 0.42)
    let score = MaterialLyrics(tl, env, pointSize: 84)
    let l = score.layout
    let fs = l.fontSize
    let baseline = (l.ascent - l.descent) / 2
    var clocks: [LineClock] = []
    for (li, line) in score.lines.enumerated() {
      let words = line.source.words
      let n = words.count
      var out: [WordClock] = []
      for (i, w) in words.enumerated() {
        let formed = w.start + 0.02
        let rise = min(max(line.enter, w.start - Self.lead), formed - 0.22)
        let stagger = n > 1 ? Double(i) / Double(n - 1) * min(0.2, 0.05 * Double(n - 1)) : 0
        let (h1, _, _) = hash3(li, i, 0, 0x511E)
        let melt = max(formed + 0.3, line.release - 0.1 + stagger + 0.04 * h1)
        out.append(WordClock(rise: rise, formed: formed, melt: melt, salt: env.seed &+ UInt64(li * 131 + i)))
      }
      // Drops fall from the lowest row until they leave the screen.
      let low = l.rowY(line.source, line.source.rows - 1, cy: 0) + baseline
      let drop = (Double(env.canvas.height) - score.center.y) / line.scale - low
      let fall = min(2.0, (2 * max(drop, fs) / (Self.gravity * fs)).squareRoot() + 0.12)
      let last = out.map(\.melt).max() ?? line.gone
      clocks.append(LineClock(words: out, end: max(line.gone, last + Self.meltTime * 0.92 + fall)))
    }
    return Prepared(score: score, clocks: clocks, cache: Cache(), pal: Palette(base: base, accent: accent, night: night))
  }

  func demand(_ p: Prepared, at t: Double, env: StyleEnvironment) -> FrameDemand {
    if env.reduceMotion { return p.score.demand(t, env: env) }
    let i = PhoneKit.lastIndex(p.score.starts, atOrBefore: t)
    if i >= 0 {
      for j in max(0, i - 2)...i where t < p.clocks[j].end {
        return .animating(fps: env.lowPower ? 60 : 120)
      }
    }
    return .idle(until: i + 1 < p.score.starts.count ? p.score.starts[i + 1] : nil)
  }

  // MARK: - View

  private static func field(_ p: Prepared, _ line: MaterialLyrics.Line, _ i: Int, env: StyleEnvironment) -> Field? {
    let w = line.source.words[i]
    let key = w.text as NSString
    if let hit = p.cache.fields.object(forKey: key) { return hit }
    let l = p.score.layout
    guard
      let built = Field(
        l.shapes[line.source.index][i], width: w.width, fs: l.fontSize, baseline: (l.ascent - l.descent) / 2,
        low: env.lowPower || env.surface == .preview, seed: stableHash(w.text))
    else { return nil }
    p.cache.fields.setObject(built, forKey: key, cost: built.cols * built.rows * 8)
    return built
  }

  /// The settled word, cached: plain and lit.
  private static func settled(_ p: Prepared, _ f: Field, _ text: String, lit: Bool) -> CGImage? {
    let id = "\(lit ? 1 : 0)|\(text)" as NSString
    if let hit = p.cache.images.object(forKey: id) { return hit }
    guard let image = f.image(Look(), inks: Inks(lit ? p.pal.accent : p.pal.base, heat: lit ? 1 : 0)) else { return nil }
    p.cache.images.setObject(image, forKey: id, cost: image.bytesPerRow * image.height)
    return image
  }

  func view(_ p: Prepared, at t: Double, env: StyleEnvironment) -> some View {
    Canvas { ctx, size in
      let score = p.score
      let l = score.layout
      let fs = l.fontSize
      let baseline = (l.ascent - l.descent) / 2
      ctx.fill(
        Path(CGRect(origin: .zero, size: size)),
        with: .radialGradient(
          Gradient(colors: [
            p.pal.night.mix(p.pal.base, 0.12).color, p.pal.night.color, RGBA(0.004, 0.008, 0.016).color,
          ]),
          center: score.center, startRadius: 0, endRadius: max(l.W, l.H) * 0.68))
      let current = PhoneKit.lastIndex(score.starts, atOrBefore: t)
      guard current >= 0 else { return }
      for li in max(0, current - 2)...current {
        let line = score.lines[li]
        let clock = p.clocks[li]
        guard t < (env.reduceMotion ? line.gone : clock.end) else { continue }
        var scene = ctx
        scene.translateBy(x: score.center.x, y: score.center.y)
        scene.scaleBy(x: line.scale, y: line.scale)
        for (i, w) in line.source.words.enumerated() {
          let c = clock.words[i]
          let heat = smoothstep(w.start - 0.07, w.start + 0.07, t) * (1 - smoothstep(w.end, w.end + 0.24, t))
          let y = l.rowY(line.source, w.row, cy: 0)
          if env.reduceMotion {
            let a = smoothstep(w.start - 0.4, w.start - 0.05, t) * (1 - smoothstep(line.release, line.gone, t))
            guard a > 0.002, let f = Self.field(p, line, i, env: env) else { continue }
            var word = scene
            word.translateBy(x: w.x, y: y)
            word.opacity = a
            Self.drawSettled(&word, p, f, w.text, heat: heat)
            continue
          }
          guard t >= c.rise, let f = Self.field(p, line, i, env: env) else { continue }
          var word = scene
          word.translateBy(x: w.x, y: y)
          var look = Look()
          look.heat = Float(heat)
          look.grow = Float(clamp01((t - c.rise) / (c.formed - c.rise)))
          look.clock = Float(t - c.melt)
          look.phase = Float(c.salt % 997) * 0.37
          if t > c.melt {
            look.drips = f.drips(salt: c.salt)
            if env.lowPower { look.drips = look.drips.enumerated().filter { $0.offset.isMultiple(of: 2) }.map(\.element) }
            Self.drawDrops(&word, p, f, look, fs: fs)
          }
          guard t - c.melt < Self.meltEnd else { continue }
          // A viscous wobble once the word has formed: it squashes and stretches about its feet.
          let age = t - c.formed
          if age > 0, age < Self.wobbleTime {
            let sy = 1 + 0.07 * exp(-age / 0.26) * sin(2 * .pi * 2.7 * age)
            word.translateBy(x: w.width / 2, y: baseline)
            word.scaleBy(x: 1 - 0.5 * (sy - 1), y: sy)
            word.translateBy(x: -w.width / 2, y: -baseline)
          }
          if look.grow >= 1 && look.clock <= 0 {
            Self.drawSettled(&word, p, f, w.text, heat: heat)
          } else if let image = f.image(look, inks: Inks(p.pal.base.mix(p.pal.accent, heat), heat: heat)) {
            word.draw(Image(decorative: image, scale: 1), in: f.rect)
          }
        }
      }
    }.clipped()
  }

  private static func drawSettled(_ ctx: inout GraphicsContext, _ p: Prepared, _ f: Field, _ text: String, heat: Double) {
    if heat < 0.999, let image = settled(p, f, text, lit: false) {
      ctx.draw(Image(decorative: image, scale: 1), in: f.rect)
    }
    if heat > 0.001, let image = settled(p, f, text, lit: true) {
      var lit = ctx
      lit.opacity *= heat
      lit.draw(Image(decorative: image, scale: 1), in: f.rect)
    }
  }

  /// The shaded drop sprite for a field's resolution, cached.
  private static func dropArt(_ p: Prepared, _ f: Field) -> (CGImage, CGRect)? {
    let id = "drop|\(f.em)" as NSString
    if let hit = p.cache.images.object(forKey: id), let rect = p.cache.dropRects[f.em] { return (hit, rect) }
    guard let (image, rect) = f.dropImage(inks: Inks(p.pal.base, heat: 0)) else { return nil }
    p.cache.images.setObject(image, forKey: id, cost: image.bytesPerRow * image.height)
    p.cache.dropRects[f.em] = rect
    return (image, rect)
  }

  /// Drops that have let go fall on their own, stretched along their speed.
  private static func drawDrops(_ ctx: inout GraphicsContext, _ p: Prepared, _ f: Field, _ look: Look, fs: Double) {
    guard look.clock > 0, let (art, unit) = dropArt(p, f) else { return }
    let scale = Double(f.em) / fs
    let run = Field.Run(look.melt, cap: f.cap, em: f.em, phase: look.phase)
    for d in look.drips {
      guard let n = f.drip(d, run: run), n.fall > 0 else { continue }
      let fall = Double(n.fall)
      let reach = Double(min(0.1 + 0.2 * d.z, (Float(f.rows) - 2 - n.top) / f.em - 0.1))
      let r = Double(0.032 + 0.04 * d.z) * fs
      let speed = 0.6 + gravity * fall
      let drop = (0.6 * fall + 0.5 * gravity * fall * fall) * fs
      let x = f.rect.minX + Double(n.x) / scale
      let y = f.rect.minY + Double(n.top) / scale + reach * fs + drop
      let stretch = 1 + min(0.5, 0.045 * speed)
      var g = ctx
      g.translateBy(x: x, y: y)
      g.scaleBy(x: r / stretch.squareRoot(), y: r * stretch)
      g.draw(Image(decorative: art, scale: 1), in: unit)
    }
  }
}
