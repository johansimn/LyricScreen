import 'dart:math' as math;
import 'dart:typed_data';

/// The wall behind Mosaic, rendered per pixel once per canvas and palette (prepare time): a field
/// of fish scales (opus circumactum, each scale laid in courses that follow its arc and outlined in
/// gold-leaf smalti) inside a border of straight courses, and in the middle an inscription tablet
/// with dovetail handles (tabula ansata): gold and red courses following its outline around a
/// plain dark ground laid in straight courses, where the lyrics are inlaid. Every tessera is cut a
/// little irregularly (its own grout width, wavering edges), sits at its own slight tilt, so the
/// key light picks out an uneven surface, and is domed into recessed grout.
///
/// The gold tesserae that show are listed (centre, size, tilt) so the stage can glint them as the
/// light moves. Line-for-line port of Sources/Styles/Showpieces/MosaicWall.swift: the same bits.
class MosaicWallInput {
  const MosaicWallInput({
    required this.width,
    required this.height,
    required this.top,
    required this.tile,
    required this.lowPower,
    required this.field,
    required this.pale,
    required this.gold,
    required this.accent,
    required this.grout,
    required this.textY,
    required this.panel,
  });

  final double width, height, top;

  /// Tessera size in points.
  final double tile;
  final bool lowPower;

  /// Linear colours: the field's dark, mid and light smalti, the scales' pale course, gold leaf,
  /// the tablet's accent and the grout.
  final List<double> field, pale, gold, accent, grout;

  /// Vertical centre of the lyrics (the wall is calmer and darker behind them).
  final double textY;

  /// The tablet around the lyrics (without its handles): x0, y0, x1, y1.
  final List<double> panel;
}

class MosaicWallOutput {
  const MosaicWallOutput(this.plate, this.plateW, this.plateH, this.glints);

  final Uint8List plate;
  final int plateW, plateH;

  /// Six numbers per visible gold tessera: x, y, radius, tilt x, tilt y, kind (0 field, 1 border).
  final Float64List glints;
}

// MARK: - Hash and noise (identical bits to Swift)

double mosaicHash(int x, int y, int salt) {
  var b = x * -7046029254386353131; // 0x9E3779B97F4A7C15
  b = b + y * -4658895280553007687; // 0xBF58476D1CE4E5B9
  b = b + salt;
  b = (b ^ (b >>> 30)) * -4658895280553007687;
  b = (b ^ (b >>> 27)) * -7723592293110705685; // 0x94D049BB133111EB
  return ((b ^ (b >>> 31)) & 0xffff) / 65535;
}

double _noise(double x, double y, int salt) {
  final fx = x.floorToDouble(), fy = y.floorToDouble();
  final ix = fx.toInt(), iy = fy.toInt();
  final u = x - fx, v = y - fy;
  final su = u * u * (3 - 2 * u), sv = v * v * (3 - 2 * v);
  final a = mosaicHash(ix, iy, salt), b = mosaicHash(ix + 1, iy, salt);
  final c = mosaicHash(ix, iy + 1, salt), d = mosaicHash(ix + 1, iy + 1, salt);
  return a + (b - a) * su + (c - a) * sv + (a - b - c + d) * su * sv;
}

double _smooth(double e0, double e1, double x) {
  final t = math.min(math.max((x - e0) / (e1 - e0), 0.0), 1.0);
  return t * t * (3 - 2 * t);
}

// MARK: - Layout

class _Geo {
  _Geo(this.W, this.H, this.top, this.h, this.t, this.R, this.V, this.band, this.textY, this.poly, this.cum);

  final double W, H, top, h;
  final double t; // tessera
  final double R; // scale radius
  final double V; // scale row spacing
  final double band; // border width
  final double textY;

  /// The tablet's outline (clockwise), each edge's start along it.
  final List<double> poly, cum;
}

_Geo _geometry(MosaicWallInput input) {
  final t = math.max(input.tile, 2.0);
  final R = t * 7.5;
  final x0 = input.panel[0], y0 = input.panel[1], x1 = input.panel[2], y1 = input.panel[3];
  final cy = (y0 + y1) / 2;
  final eh = (y1 - y0) * 0.17;
  final ew = math.max(0.0, math.min(t * 6, x0 - t * 4.5));
  final pts = <double>[x0, y0, x1, y0, x1, cy - eh, x1 + ew, cy - eh * 1.6, x1 + ew, cy + eh * 1.6, x1, cy + eh, //
      x1, y1, x0, y1, x0, cy + eh, x0 - ew, cy + eh * 1.6, x0 - ew, cy - eh * 1.6, x0, cy - eh];
  final cum = <double>[];
  var acc = 0.0;
  final n = pts.length ~/ 2;
  for (var i = 0; i < n; i++) {
    cum.add(acc);
    final j = (i + 1) % n;
    final ex = pts[j * 2] - pts[i * 2], ey = pts[j * 2 + 1] - pts[i * 2 + 1];
    acc += math.sqrt(ex * ex + ey * ey);
  }
  return _Geo(input.width, input.height, input.top, math.max(input.height - input.top, 1.0), t, R, R * 0.55, t * 3,
      input.textY, pts, cum);
}

/// Signed distance to the tablet's outline (negative inside), the nearest edge, the distance
/// along the outline there, and the distance to the second nearest edge where both are nearest
/// along their length (a mitre; around a corner's tip the courses simply turn).
class _Outline {
  double sd = 0, along = 0, d2 = 0;
  int edge = 0;
}

void _outline(double x, double y, _Geo g, _Outline o) {
  final v = g.poly;
  final n = v.length ~/ 2;
  var d1 = 1e18, d2 = 1e18, along = 0.0;
  var edge = 0;
  var in1 = false, in2 = false;
  var sgn = 1.0;
  for (var i = 0; i < n; i++) {
    final ax = v[i * 2], ay = v[i * 2 + 1];
    final k = (i + 1) % n;
    final bx = v[k * 2], by = v[k * 2 + 1];
    final ex = bx - ax, ey = by - ay;
    final wx = x - ax, wy = y - ay;
    final ee = ex * ex + ey * ey;
    final tt = ee > 0 ? math.min(math.max((wx * ex + wy * ey) / ee, 0.0), 1.0) : 0.0;
    final qx = wx - ex * tt, qy = wy - ey * tt;
    final d = math.sqrt(qx * qx + qy * qy);
    final inner = tt > 0 && tt < 1;
    if (d < d1) {
      d2 = d1;
      in2 = in1;
      d1 = d;
      in1 = inner;
      edge = i;
      if (inner) {
        along = g.cum[i] + tt * math.sqrt(ee);
      } else {
        // Around a corner's tip: along the arc at this distance.
        final vx = tt > 0 ? bx : ax, vy = tt > 0 ? by : ay;
        along = g.cum[i] + (tt > 0 ? math.sqrt(ee) : 0) + math.atan2(y - vy, x - vx) * math.max(d, g.t * 0.5);
      }
    } else if (d < d2) {
      d2 = d;
      in2 = inner;
    }
    // Crossings of a ray to the right (even-odd inside test).
    final j = (i + n - 1) % n;
    final px = v[j * 2], py = v[j * 2 + 1];
    final c1 = y >= ay, c2 = y < py, c3 = (px - ax) * wy > (py - ay) * wx;
    if ((c1 && c2 && c3) || (!c1 && !c2 && !c3)) sgn = -sgn;
  }
  o
    ..sd = sgn * d1
    ..edge = edge
    ..along = along
    ..d2 = in1 && in2 ? d2 : 1e18;
}

/// What one point of the wall shows.
class _Cell {
  int key = 0; // the tessera's identity
  int tone = 0; // 0...2 field, 3 pale, 4 gold, 5 accent, 6 dark, 7/8 the tablet's ground
  double dEdge = 1e9; // points to the tessera's edge
  double cx = 0, cy = 0; // its centre

  void reset() {
    key = 0;
    tone = 0;
    dEdge = 1e9;
    cx = 0;
    cy = 0;
  }
}

/// The tessera under (x, y).
void _cellAt(double x, double y, _Geo g, _Cell c, _Outline o) {
  c.reset();
  final t = g.t;
  // The border: three straight courses around the panel, mitred at the corners.
  final dl = x, dr = g.W - x, dt = y - g.top, db = g.H - y;
  final d = math.min(math.min(dl, dr), math.min(dt, db));
  if (d < g.band) {
    final horizontal = math.min(dt, db) <= math.min(dl, dr);
    final second = horizontal ? math.min(dl, dr) : math.min(dt, db);
    final course = math.min(2, (d / t).floor());
    final along = horizontal ? x : y;
    final len = t * 1.15;
    final off = mosaicHash(course, horizontal ? 1 : 2, 701) * len;
    final q = (along + off) / len;
    final k = q.floor();
    final f = q - k;
    final fr = d / t - course;
    c.dEdge = math.min(math.min(f, 1 - f) * len, math.min(fr, 1 - fr) * t);
    // The mitre between two sides.
    c.dEdge = math.min(c.dEdge, (second - d).abs() * 0.70710678);
    final side = horizontal ? (dt < db ? 0 : 1) : (dl < dr ? 2 : 3);
    c.key = 900000 + side * 100000 + course * 20000 + k;
    c.tone = course == 1 ? 4 : (course == 0 ? 6 : 0);
    final ca = (k + 0.5) * len - off;
    final cd = (course + 0.5) * t;
    switch (side) {
      case 0:
        c.cx = ca;
        c.cy = g.top + cd;
      case 1:
        c.cx = ca;
        c.cy = g.H - cd;
      case 2:
        c.cx = cd;
        c.cy = ca;
      default:
        c.cx = g.W - cd;
        c.cy = ca;
    }
    return;
  }
  // The tablet: gold, red and dark courses along its outline, then a plain ground.
  _outline(x, y, g, o);
  final sd = o.sd;
  if (sd < 0) {
    final di = -sd;
    if (di < g.band) {
      final course = math.min(2, (di / t).floor());
      final len = t * 1.15;
      final off = mosaicHash(course, 3, 721) * len;
      final q = (o.along + off) / len;
      final k = q.floor();
      final f = q - k;
      final fr = di / t - course;
      c.dEdge = math.min(math.min(f, 1 - f) * len, math.min(fr, 1 - fr) * t);
      c.dEdge = math.min(c.dEdge, (o.d2 - di).abs() * 0.70710678);
      c.key = 800000 + course * 60000 + k;
      c.tone = course == 0 ? 4 : (course == 1 ? 5 : 6);
      // Its centre, on the edge it belongs to.
      final n = g.poly.length ~/ 2;
      final edge = o.edge;
      final ax = g.poly[edge * 2], ay = g.poly[edge * 2 + 1];
      final k2 = (edge + 1) % n;
      final ex = g.poly[k2 * 2] - ax, ey = g.poly[k2 * 2 + 1] - ay;
      final el = math.max(math.sqrt(ex * ex + ey * ey), 1e-6);
      final a = (k + 0.5) * len - off - g.cum[edge];
      final inset = (course + 0.5) * t;
      c.cx = ax + ex / el * a - ey / el * inset;
      c.cy = ay + ey / el * a + ex / el * inset;
      return;
    }
    // The ground: straight courses of plain dark tesserae.
    final ry = (y - g.top) / t;
    final row = ry.floor();
    final fy = ry - row;
    final len = t * (0.95 + 0.3 * mosaicHash(row, 5, 723));
    final rx = (x + mosaicHash(row, 6, 723) * len) / len;
    final col = rx.floor();
    final fx = rx - col;
    c.dEdge = math.min(math.min(fy, 1 - fy) * t, math.min(fx, 1 - fx) * len);
    c.dEdge = math.min(c.dEdge, (di - g.band).abs());
    c.key = 700000 + row * 4099 + col;
    c.tone = mosaicHash(c.key, 4, 725) < 0.10 ? 8 : 7;
    c.cx = (col + 0.5) * len - mosaicHash(row, 6, 723) * len;
    c.cy = g.top + (row + 0.5) * t;
    return;
  }
  // The field: fish scales, later (lower) rows overlapping earlier ones.
  final R = g.R, V = g.V;
  final oy = g.top + g.band - R * 0.35;
  final j0 = ((y - oy) / V).ceil() + 2;
  var si = 0, sj = 0;
  var scx = 0.0, scy = 0.0;
  var found = false;
  var j = j0;
  while (j >= j0 - 5 && !found) {
    final off = (j & 1) == 1 ? R : 0.0;
    final i0 = ((x - off) / (2 * R)).round();
    for (var i = i0 - 1; i <= i0 + 1; i++) {
      final cx = i.toDouble() * 2 * R + off, cy = oy + j.toDouble() * V;
      final dx = x - cx, dy = y - cy;
      if (dx * dx + dy * dy < R * R) {
        si = i;
        sj = j;
        scx = cx;
        scy = cy;
        found = true;
        break;
      }
    }
    j -= 1;
  }
  final dx = x - scx, dy = y - scy;
  final r = math.sqrt(dx * dx + dy * dy);
  // Its visible edge: where the scales of the rows below cover it.
  var dOcc = 1e9;
  for (var jj = sj + 1; jj <= sj + 2; jj++) {
    final off = (jj & 1) == 1 ? R : 0.0;
    final i0 = ((x - off) / (2 * R)).round();
    for (var i = i0 - 1; i <= i0 + 1; i++) {
      final cx = i.toDouble() * 2 * R + off, cy = oy + jj.toDouble() * V;
      final ex = x - cx, ey = y - cy;
      dOcc = math.min(dOcc, math.sqrt(ex * ex + ey * ey) - R);
    }
  }
  final scale = si * 7919 + sj * 104729;
  final rings = (R / t).floor();
  final k = math.min(rings - 1, ((R - r) / t).floor());
  final fr = (R - r) / t - k;
  var dRad = math.min(fr, 1 - fr) * t;
  if (k == rings - 1) dRad = fr * t;
  final rm = math.max(R - (k + 0.5) * t, t * 0.5);
  final n = math.max(3, (2 * math.pi * rm / (t * 1.05)).round());
  final phase = mosaicHash(scale, k, 703);
  final theta = math.atan2(dy, dx);
  final q = (theta + math.pi) / (2 * math.pi) * n + phase;
  final s = q.floor();
  final f = q - s;
  final dAng = math.min(f, 1 - f) * 2 * math.pi * math.max(R - (k + 0.5) * t, 0.0) / n;
  c.dEdge = math.min(math.min(dRad, dAng), math.max(dOcc, 0.0));
  c.dEdge = math.min(c.dEdge, (math.min(math.min(dl, dr), math.min(dt, db)) - g.band).abs());
  c.dEdge = math.min(c.dEdge, sd);
  final sw = ((s.remainder(n)) + n).remainder(n);
  c.key = scale * 64 + k * 4099 + sw;
  final hv = mosaicHash(c.key, 1, 705);
  if (k == 0) {
    c.tone = 4;
  } else if (k == 1) {
    c.tone = 3;
  } else {
    // Light to dark towards the scale's heart, with strays.
    final depth = (k - 2) / math.max(rings - 3, 1);
    c.tone = depth < 0.34 ? 2 : (depth < 0.67 ? 1 : 0);
    if (hv < 0.05) {
      c.tone = 4;
    } else if (hv < 0.10) {
      c.tone = math.max(0, c.tone - 1);
    }
  }
  final am = (sw + 0.5 - phase) / n * 2 * math.pi - math.pi;
  c.cx = scx + rm * math.cos(am);
  c.cy = scy + rm * math.sin(am);
}

/// The key light, the vignette and the calm behind the lyrics.
double _light(double x, double y, _Geo g) {
  final lx = (x - g.W * 0.18) / (g.W * 0.9), ly = (y - (g.top - g.h * 0.2)) / (g.h * 1.3);
  final key = 0.30 + 0.42 * math.exp(-(lx * lx + ly * ly));
  final dx = (x - g.W * 0.5) / (g.W * 0.42), dy = (y - g.textY) / (g.h * 0.22);
  final calm = 1 - 0.30 * math.exp(-(dx * dx + dy * dy));
  final vx = (x - g.W * 0.5) / (g.W * 0.5), vy = (y - (g.top + g.h * 0.5)) / (g.h * 0.5);
  final vr = math.sqrt(vx * vx * 0.7 + vy * vy * 0.7);
  return key * calm * (1 - 0.55 * _smooth(0.5, 1.45, vr));
}

/// A tessera's tilt (each sits a little askew in its bed).
double mosaicTiltX(int key) => (mosaicHash(key, 7, 707) - 0.5) * 0.6;
double mosaicTiltY(int key) => (mosaicHash(key, 8, 707) - 0.5) * 0.6;

/// Radiance at one point (linear), into [out].
void _sample(double x, double y, _Geo g, MosaicWallInput input, double aa, _Cell c, _Outline o, Float64List out) {
  _cellAt(x, y, g, c, o);
  final t = g.t;
  final gap = t * (0.07 + 0.07 * mosaicHash(c.key, 9, 709));
  final wobble = (_noise(x / (t * 0.45), y / (t * 0.45), 711) - 0.5) * t * 0.10;
  final cov = _smooth(gap - aa, gap + aa, c.dEdge + wobble);
  double b0, b1, b2;
  switch (c.tone) {
    case 0:
    case 1:
    case 2:
      b0 = input.field[c.tone * 3];
      b1 = input.field[c.tone * 3 + 1];
      b2 = input.field[c.tone * 3 + 2];
    case 3:
      b0 = input.pale[0];
      b1 = input.pale[1];
      b2 = input.pale[2];
    case 4:
      b0 = input.gold[0];
      b1 = input.gold[1];
      b2 = input.gold[2];
    case 5:
      b0 = input.accent[0];
      b1 = input.accent[1];
      b2 = input.accent[2];
    case 7:
      b0 = input.field[0] * 0.62;
      b1 = input.field[1] * 0.62;
      b2 = input.field[2] * 0.62;
    case 8:
      b0 = input.field[3] * 0.50;
      b1 = input.field[4] * 0.50;
      b2 = input.field[5] * 0.50;
    default:
      b0 = input.field[0] * 0.55;
      b1 = input.field[1] * 0.55;
      b2 = input.field[2] * 0.55;
  }
  // Smalti are never one colour: each tessera a little lighter or darker, warmer or cooler.
  final v = 0.82 + 0.36 * mosaicHash(c.key, 2, 713);
  final w = (mosaicHash(c.key, 3, 713) - 0.5) * 0.16;
  final nx = mosaicTiltX(c.key), ny = mosaicTiltY(c.key);
  final facing = 1 + 0.75 * (nx * -0.55 + ny * -0.83);
  final dome = 0.80 + 0.20 * _smooth(gap, gap + 0.45 * t, c.dEdge);
  final grain = 0.92 + 0.16 * _noise(x / 1.3, y / 1.3, 715);
  final k = v * facing * dome * grain;
  final gold = c.tone == 4;
  // The key light's highlight on tesserae tilted towards it, strongest on gold leaf.
  final hx = nx + 0.16, hy = ny + 0.24;
  // (The tablet's dark ground is matt: only a faint sheen, so the inscription stays clear.)
  final shine = gold ? 1.1 : (c.tone >= 7 ? 0.06 : 0.22);
  final spec = math.exp(-(hx * hx + hy * hy) / 0.018) * shine * _smooth(gap, gap + 0.3 * t, c.dEdge);
  final lt = _light(x, y, g);
  final gr = 0.75 + 0.5 * _noise(x / 0.9, y / 0.9, 717);
  out[0] = (cov * (b0 * k * (1 + w) + spec * 0.9) + (1 - cov) * input.grout[0] * gr) * lt;
  out[1] = (cov * (b1 * k + spec * 0.82) + (1 - cov) * input.grout[1] * gr) * lt;
  out[2] = (cov * (b2 * k * (1 - w) + spec * 0.62) + (1 - cov) * input.grout[2] * gr) * lt;
}

// MARK: - Tone

const double _lutMax = 3.2;
final Float64List _lut = Float64List.fromList([
  for (var i = 0; i < 4096; i++) 255 * math.pow(1 - math.exp(-(i / 4095 * 3.2) * (i / 4095 * 3.2) * 1.08), 1 / 2.2).toDouble(),
]);

int _encode(double v, double dither) {
  final s = math.sqrt(math.max(v, 0.0)) / _lutMax * 4095;
  final i = math.min(4094, s.toInt());
  final f = s - i;
  final out = _lut[i] + (_lut[i + 1] - _lut[i]) * math.min(f, 1.0) + dither;
  return math.max(0.0, math.min(255.0, out.floorToDouble())).toInt();
}

// MARK: - Bake

MosaicWallOutput bakeMosaicWall(MosaicWallInput input) {
  final W = math.max(input.width, 1.0), H = math.max(input.height, 1.0);
  final g = _geometry(input);
  final ps = input.lowPower ? 1.0 : math.min(1.5, 2048 / math.max(W, H));
  final pw = math.max(1, (W * ps).round()), ph = math.max(1, (H * ps).round());
  final plate = Uint8List(pw * ph * 4)..fillRange(0, pw * ph * 4, 255);
  final aa = 0.6 / ps;
  final c = _Cell();
  final o = _Outline();
  final rgb = Float64List(3);
  for (var j = 0; j < ph; j++) {
    final y = (j + 0.5) / ps;
    for (var i = 0; i < pw; i++) {
      final x = (i + 0.5) / ps;
      _sample(x, y, g, input, aa, c, o, rgb);
      final d = mosaicHash(i, j, 1901) - 0.5;
      final at = (j * pw + i) * 4;
      plate[at] = _encode(rgb[0], d);
      plate[at + 1] = _encode(rgb[1], d);
      plate[at + 2] = _encode(rgb[2], d);
    }
  }
  // The gold tesserae that show, for the glints: every tessera's centre once.
  final glints = <double>[];
  final t = g.t;
  final step = t * 0.5;
  final seen = <int>{};
  final probe = _Cell();
  var y = step * 0.5;
  while (y < H) {
    var x = step * 0.5;
    while (x < W) {
      _cellAt(x, y, g, c, o);
      if (c.tone == 4 && !seen.contains(c.key)) {
        seen.add(c.key);
        // Only if its centre is its own (not covered by the scale below).
        if (c.cx > 0 && c.cx < W && c.cy > g.top && c.cy < H) {
          _cellAt(c.cx, c.cy, g, probe, o);
          if (probe.key == c.key) {
            glints.addAll([c.cx, c.cy, t * 0.5, mosaicTiltX(c.key), mosaicTiltY(c.key), c.key >= 800000 ? 1 : 0]);
          }
        }
      }
      x += step;
    }
    y += step;
  }
  return MosaicWallOutput(plate, pw, ph, Float64List.fromList(glints));
}
