import 'dart:math' as math;
import 'dart:typed_data';

/// The nave behind Stained Glass, rendered per pixel once per canvas and palette, off the UI
/// isolate. Nothing in it emits light but the sky behind the glass: the antique glass of a rose and
/// four lancets transmits it (streaky and seedy, deeper where it is thicker, darker by the leads,
/// grisaille-painted, held by thick slightly irregular cames with soldered joints and iron saddle
/// bars), the brightest panes halate over their leads, and that light is all the stone receives:
/// jambs and tracery glow near the glass, the masonry falls into deep shadow, shafts carry each
/// pane's colour out of the windows through the dusty air, and land as coloured pools on the floor,
/// which faintly mirrors the windows. Radiance is computed in linear light and tone-mapped like
/// film, so bright glass saturates to white while deep blue stays deep.
///
/// Twin of `Sources/Styles/Showpieces/StainedGlassNave.swift`, line for line (same hashes, same
/// maths, same order), so both platforms bake the same pixels.
class GlassNaveInput {
  const GlassNaveInput({
    required this.width,
    required this.height,
    required this.top,
    required this.unit,
    required this.lowPower,
    required this.jewels,
    required this.sun,
    required this.stone,
    required this.textY,
  });

  final double width, height, top, unit;
  final bool lowPower;

  /// Six glass colours (primary, secondary, partner, gold, pale, accent) as linear transmittance.
  final List<double> jewels;

  /// The light behind the glass, linear.
  final List<double> sun;

  /// Stone albedo, linear.
  final List<double> stone;

  /// Vertical centre of the lyrics (the nave is darkest behind them).
  final double textY;
}

class GlassNaveOutput {
  const GlassNaveOutput({
    required this.plate,
    required this.plateW,
    required this.plateH,
    required this.shaft,
    required this.field,
    required this.fieldW,
    required this.fieldH,
    required this.fieldScale,
    required this.tex,
    required this.texN,
  });

  /// Opaque RGBA bytes.
  final Uint8List plate;
  final int plateW, plateH;

  /// The shafts (opaque RGBA, fieldW x fieldH), added by the stage.
  final Uint8List shaft;

  /// The shafts' radiance (linear, 3 floats per cell) for the dust.
  final Float32List field;
  final int fieldW, fieldH;
  final double fieldScale;

  /// Antique-glass texture tiles (premultiplied RGBA, texN x texN), one per streak direction.
  final List<Uint8List> tex;
  final int texN;
}

/// One window: a lancet (kind 0: centre x, arch tip `top`, sill `bottom`, half width `hw`) or the
/// rose (kind 1: centre (cx, cy), radius `hw`).
class _Win {
  const _Win(this.kind, this.cx, this.cy, this.top, this.bottom, this.hw, this.power, this.salt, this.hotU, this.hotV);
  final int kind;
  final double cx, cy, top, bottom, hw;
  final double power;
  final int salt;
  final double hotU, hotV;
}

/// The camera, the sun and the floor.
class _Geo {
  const _Geo({
    required this.W,
    required this.H,
    required this.top,
    required this.h,
    required this.cx,
    required this.horizon,
    required this.focal,
    required this.floorY,
    required this.eye,
    required this.lx,
    required this.ly,
    required this.lz,
    required this.spx,
    required this.spy,
    required this.textY,
    required this.portrait,
  });
  // ignore: non_constant_identifier_names
  final double W, H, top, h;
  final double cx, horizon, focal, floorY, eye;
  final double lx, ly, lz;
  final double spx, spy;
  final double textY;
  final bool portrait;
}

/// A colour (or any three numbers) handed back by a helper.
class _V3 {
  double r = 0, g = 0, b = 0;
}

/// What one point of a window shows: light through the glass (e) and the lit surface of lead,
/// iron or stone (s); `inside` is 1 on the window (glass, leads, tracery), 0 on the wall.
class _Px {
  double er = 0, eg = 0, eb = 0;
  double sr = 0, sg = 0, sb = 0;
  double inside = 0;
  double dGlass = 0; // tracery: distance to the nearest glass (points)

  void reset() {
    er = 0;
    eg = 0;
    eb = 0;
    sr = 0;
    sg = 0;
    sb = 0;
    inside = 0;
    dGlass = 0;
  }
}

class _Pane {
  int jewel = 0;
  int key = 0;
  double dLead = 1e9; // points to the nearest lead centre line
  double dJoint = 1e9; // points: small near a soldered joint
  double paint = 0; // grisaille
  double iron = 1e9; // points to the nearest saddle bar centre line
  // The rose's tracery: whether the point is stone, and how far the nearest glass is.
  bool stone = false;
  double dGlass = 0;

  void reset() {
    jewel = 0;
    key = 0;
    dLead = 1e9;
    dJoint = 1e9;
    paint = 0;
    iron = 1e9;
    stone = false;
    dGlass = 0;
  }
}

class _Vor {
  int id = 0;
  double e1 = 0, e2 = 0;
}

const double _rt3 = 1.7320508075688772;
const double _zMin = 0.22;

// MARK: - Hash and noise (identical bits in Swift)

double glassHash(int x, int y, int salt) {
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
  final a = glassHash(ix, iy, salt), b = glassHash(ix + 1, iy, salt);
  final c = glassHash(ix, iy + 1, salt), d = glassHash(ix + 1, iy + 1, salt);
  return a + (b - a) * su + (c - a) * sv + (a - b - c + d) * su * sv;
}

double _fbm(double x, double y, int salt) =>
    _noise(x, y, salt) * 0.5 +
    _noise(x * 2.03 + 17.1, y * 2.03 - 3.7, salt + 1) * 0.3 +
    _noise(x * 4.11 - 9.3, y * 4.11 + 5.9, salt + 2) * 0.2;

double glassSmooth(double e0, double e1, double x) {
  final t = math.min(math.max((x - e0) / (e1 - e0), 0.0), 1.0);
  return t * t * (3 - 2 * t);
}

/// Jittered-grid Voronoi: the cell's id and the distances to its nearest and second nearest edge.
void _voronoi(double x, double y, int salt, _Vor out) {
  final ix = x.floorToDouble().toInt(), iy = y.floorToDouble().toInt();
  var best = 1e9, bx = 0.0, by = 0.0, bi = 0, bj = 0;
  for (var j = -1; j <= 1; j++) {
    for (var i = -1; i <= 1; i++) {
      final cx = ix + i, cy = iy + j;
      final px = cx + 0.12 + 0.76 * glassHash(cx, cy, salt);
      final py = cy + 0.12 + 0.76 * glassHash(cx, cy, salt + 1);
      final dx = px - x, dy = py - y;
      final d = dx * dx + dy * dy;
      if (d < best) {
        best = d;
        bx = px;
        by = py;
        bi = cx;
        bj = cy;
      }
    }
  }
  var e1 = 1e9, e2 = 1e9;
  for (var j = -1; j <= 1; j++) {
    for (var i = -1; i <= 1; i++) {
      if (i == 0 && j == 0) continue;
      final cx = bi + i, cy = bj + j;
      final px = cx + 0.12 + 0.76 * glassHash(cx, cy, salt);
      final py = cy + 0.12 + 0.76 * glassHash(cx, cy, salt + 1);
      var nx = px - bx, ny = py - by;
      final l = math.sqrt(nx * nx + ny * ny);
      nx /= l;
      ny /= l;
      final e = ((px + bx) * 0.5 - x) * nx + ((py + by) * 0.5 - y) * ny;
      if (e < e1) {
        e2 = e1;
        e1 = e;
      } else if (e < e2) {
        e2 = e;
      }
    }
  }
  out.id = (bi * 73856093) ^ (bj * 19349663);
  out.e1 = e1;
  out.e2 = e2;
}

// MARK: - Layout

List<_Win> _windows(double W, double H, double top) {
  final h = math.max(H - top, 1.0);
  final out = <_Win>[];
  if (W < H * 0.9) {
    final R = math.min(W * 0.30, h * 0.11);
    out.add(_Win(1, W * 0.5, top + h * 0.13, 0, 0, R, 1.35, 501, -0.22, -0.18));
    final hw = W * 0.05;
    out.add(_Win(0, W * 0.085, 0, top + h * 0.30, top + h * 0.84, hw, 1.0, 101, 0.3, 2.2));
    out.add(_Win(0, W * 0.915, 0, top + h * 0.30, top + h * 0.84, hw, 0.92, 157, -0.2, 3.4));
  } else {
    final R = math.min(W * 0.105, h * 0.17);
    out.add(_Win(1, W * 0.5, top + h * 0.15, 0, 0, R, 1.35, 501, -0.22, -0.18));
    final ow = math.min(W * 0.034, h * 0.085);
    out.add(_Win(0, W * 0.068, 0, top + h * 0.10, top + h * 0.80, ow, 1.0, 101, 0.3, 2.4));
    out.add(_Win(0, W * 0.932, 0, top + h * 0.10, top + h * 0.80, ow, 0.92, 157, -0.25, 3.6));
    out.add(_Win(0, W * 0.185, 0, top + h * 0.24, top + h * 0.74, ow * 0.72, 0.74, 211, 0.1, 2.0));
    out.add(_Win(0, W * 0.815, 0, top + h * 0.24, top + h * 0.74, ow * 0.72, 0.70, 263, -0.3, 2.9));
  }
  return out;
}

_Geo _geometry(double W, double H, double top, double textY) {
  final h = math.max(H - top, 1.0);
  final portrait = W < H * 0.9;
  final horizon = top + h * 0.46;
  final focal = math.max(W, h) * 0.95;
  final floorY = top + h * (portrait ? 0.90 : 0.885);
  var lx = -0.22, ly = 0.80, lz = 0.56;
  final l = math.sqrt(lx * lx + ly * ly + lz * lz);
  lx /= l;
  ly /= l;
  lz /= l;
  return _Geo(
    W: W,
    H: H,
    top: top,
    h: h,
    cx: W * 0.5,
    horizon: horizon,
    focal: focal,
    floorY: floorY,
    eye: (floorY - horizon) / focal,
    lx: lx,
    ly: ly,
    lz: lz,
    spx: W * 0.5 + focal * lx / lz,
    spy: horizon - focal * ly / lz,
    textY: textY,
    portrait: portrait,
  );
}

/// Signed distance (points) to a window's opening: a lancet's pointed arch, the rose's outer ring.
double _sd(_Win w, double x, double y) {
  if (w.kind == 1) {
    final dx = x - w.cx, dy = y - w.cy;
    return math.sqrt(dx * dx + dy * dy) - w.hw * 1.04;
  }
  final vs = w.top + w.hw * _rt3;
  double d;
  if (y >= vs) {
    d = (x - w.cx).abs() - w.hw;
  } else {
    final ax = x - (w.cx - w.hw), bx = x - (w.cx + w.hw), dy = y - vs;
    d = math.max(math.sqrt(ax * ax + dy * dy), math.sqrt(bx * bx + dy * dy)) - 2 * w.hw;
  }
  return math.max(d, y - w.bottom);
}

/// A window's bounding box with its jamb, in points: (x0, y0, x1, y1).
List<double> _box(_Win w) {
  if (w.kind == 1) {
    final r = w.hw * 1.22;
    return [w.cx - r, w.cy - r, w.cx + r, w.cy + r];
  }
  final m = _jamb(w) + 3;
  return [w.cx - w.hw - m, w.top - m, w.cx + w.hw + m, w.bottom + m];
}

double _jamb(_Win w) => w.kind == 1 ? w.hw * 0.14 : w.hw * 0.30;

// MARK: - Glass

/// The pane under a point of a lancet (inside the opening).
void _lancetPane(_Win w, double x, double y, double di, _Pane p) {
  p.reset();
  final hw = w.hw;
  final wx = x + (_noise(x / 9, y / 9, w.salt + 11) - 0.5) * 0.9;
  final wy = y + (_noise(x / 9 + 5.2, y / 9, w.salt + 12) - 0.5) * 0.9;
  final u = (wx - w.cx) / hw, v = (wy - w.top) / hw;
  final vbN = (w.bottom - w.top) / hw;
  final bw = 0.17 * hw;
  // The inner pair is glazed the other way round: ruby ground, blue fillets, eight petals.
  final alt = w.salt > 200;
  // Saddle bars: between the medallions, at the springing and through the head.
  const rm = 0.62, pitch = 2 * rm + 0.78;
  const first = _rt3 + rm + 0.16;
  var count = 0;
  while (first + count * pitch + rm < vbN - 0.2) {
    count += 1;
  }
  var iron = (v - _rt3).abs();
  for (var k = 0; k <= math.max(count, 0); k++) {
    final vb = first - rm - 0.39 + k * pitch;
    if (vb > _rt3 + 0.2 && vb < vbN - 0.15) iron = math.min(iron, (v - vb).abs());
  }
  p.iron = iron * hw;
  if (di < bw) {
    // Border: a string of pearls and ruby around the opening.
    final vs = w.top + hw * _rt3;
    double s;
    if (wy >= vs) {
      s = (wy - vs) + 2 * hw * 1.0471975511965976;
    } else {
      final ax = x >= w.cx ? wx - (w.cx - hw) : (w.cx + hw) - wx;
      s = 2 * hw * (math.atan2(wy - vs, ax) + 1.0471975511965976);
    }
    final seg = 0.52 * hw;
    final q = s / seg;
    final k = q.floorToDouble().toInt();
    final f = q - k;
    final along = math.min(f, 1 - f) * seg;
    final across = math.min(bw - di, di);
    p.dLead = math.min(along, across);
    p.dJoint = math.max(along, bw - di);
    p.key = k * 2 + (x >= w.cx ? 1 : 0) + 7919;
    if (k.remainder(2) == 0) {
      p.jewel = 4;
      // A painted pearl on the pale glass.
      final cy = (k + 0.5) * seg;
      final dr = math.sqrt((s - cy) * (s - cy) + (di - bw * 0.5) * (di - bw * 0.5));
      p.paint = 0.75 * (1 - glassSmooth(0.10 * hw, 0.13 * hw, (dr - 0.17 * hw).abs()));
    } else {
      p.jewel = k.remainder(6) == 3 ? 3 : 1;
    }
    return;
  }
  final dInner = di - bw;
  // Medallions down the light.
  var mk = ((v - first) / pitch).round();
  mk = math.max(0, math.min(count - 1, mk));
  final mcy = first + mk * pitch;
  final dx = u, dy = v - mcy;
  final rr = math.sqrt(dx * dx + dy * dy);
  if (count > 0 && rr < rm) {
    const ringIn = rm - 0.13;
    final phi = math.atan2(dy, dx);
    if (rr > ringIn) {
      final segs = alt ? 12.0 : 10.0;
      final q = (phi / (2 * math.pi) + 0.5) * segs;
      final ks = q.floorToDouble().toInt();
      final f = q - ks;
      final edge = math.min(f, 1 - f) * (2 * math.pi / segs) * rr;
      p.dLead = math.min(math.min(rm - rr, rr - ringIn), edge) * hw;
      p.dJoint = math.max(edge, math.min(rm - rr, rr - ringIn)) * hw;
      p.jewel = ks.remainder(2) == 0 ? 3 : (alt ? 0 : 1);
      p.key = 3001 + mk * 40 + ks;
    } else if (rr < 0.19) {
      p.dLead = (0.19 - rr) * hw;
      p.jewel = 4;
      p.key = 3500 + mk;
      // A painted rosette.
      final petal = math.sin(phi * 3 + mk).abs() * 0.13;
      p.paint = 0.8 * (1 - glassSmooth(0.012, 0.03, (rr - petal).abs())) + 0.5 * (1 - glassSmooth(0.02, 0.035, rr));
    } else {
      final petals = alt ? 8.0 : 6.0;
      final q = ((phi + mk * 0.5) / (2 * math.pi) + 0.5) * petals;
      final ks = q.floorToDouble().toInt();
      final f = q - ks;
      final edge = math.min(f, 1 - f) * (2 * math.pi / petals) * rr;
      final inner = rr < 0.40;
      p.dLead = math.min(math.min(edge, (rr - 0.40).abs()), math.min(rr - 0.19, ringIn - rr)) * hw;
      p.dJoint = math.max(edge, math.min((rr - 0.40).abs(), math.min(rr - 0.19, ringIn - rr))) * hw;
      if (alt) {
        p.jewel = inner ? (ks.remainder(2) == 0 ? 3 : 2) : (ks.remainder(2) == 0 ? 0 : 5);
      } else {
        p.jewel = inner ? (ks.remainder(2) == 0 ? 5 : 2) : (ks.remainder(2) == 0 ? 1 : 3);
      }
      p.key = 3600 + mk * 40 + ks * 2 + (inner ? 1 : 0);
      if (!inner) {
        // Grisaille foliage on the outer petals.
        final vein = math.sin(rr * 46 + phi * 2 + ks).abs();
        p.paint = 0.55 * (1 - glassSmooth(0.05, 0.16, vein)) * glassSmooth(0.42, 0.47, rr);
      }
    }
    return;
  }
  // A roundel in the arch head.
  const hcy = _rt3 - 0.70;
  final hdx = u, hdy = v - hcy;
  final hr = math.sqrt(hdx * hdx + hdy * hdy);
  if (v < _rt3 && hr < 0.40) {
    final phi = math.atan2(hdy, hdx);
    final q = (phi / (2 * math.pi) + 0.5) * 8;
    final ks = q.floorToDouble().toInt();
    final f = q - ks;
    if (hr < 0.15) {
      p.jewel = 3;
      p.key = 4100;
      p.dLead = (0.15 - hr) * hw;
    } else {
      final edge = math.min(f, 1 - f) * (2 * math.pi / 8) * hr;
      p.jewel = ks.remainder(2) == 0 ? 1 : 5;
      p.key = 4101 + ks;
      p.dLead = math.min(edge, math.min(hr - 0.15, 0.40 - hr)) * hw;
      p.dJoint = math.max(edge, math.min(hr - 0.15, 0.40 - hr)) * hw;
    }
    p.dLead = math.min(p.dLead, dInner);
    return;
  }
  // Ground: a diaper of ruby fillets with pearls at the crossings, blue mosaic between.
  final lp = alt ? 0.56 : 0.66;
  final a = (u + v) * 0.70710678 / lp, b = (u - v) * 0.70710678 / lp;
  final ra = a.roundToDouble(), rb = b.roundToDouble();
  final la = (a - ra).abs() * lp, lb = (b - rb).abs() * lp;
  const fh = 0.05;
  double dl;
  final toMed = count > 0 ? (rr - rm) : 1e9;
  final toHead = v < _rt3 + 0.2 ? hr - 0.40 : 1e9;
  if (la < 0.085 && lb < 0.085) {
    p.jewel = (ra.toInt() + rb.toInt()).remainder(2) == 0 ? 4 : 3;
    p.key = 5000 + ra.toInt() * 131 + rb.toInt();
    dl = 0.085 - math.max(la, lb);
  } else if (la < fh || lb < fh) {
    p.jewel = alt ? 0 : 1;
    final near = math.min(la, lb);
    p.key = la < fh ? 6000 + ra.toInt() * 61 + b.floorToDouble().toInt() : 6500 + rb.toInt() * 61 + a.floorToDouble().toInt();
    dl = math.min(fh - near, math.max(la, lb) - 0.085);
    p.dJoint = math.max(fh - near, math.max(la, lb) - 0.085) * hw;
  } else {
    final vor = _vorScratch;
    _voronoi(u / 0.30, v / 0.30, w.salt + 21, vor);
    final id = vor.id, e1 = vor.e1, e2 = vor.e2;
    final fil = math.min(la, lb) - fh;
    p.key = id;
    final hv = glassHash(id, 3, w.salt);
    p.jewel = alt ? (hv < 0.08 ? 3 : 1) : (hv < 0.07 ? 5 : 0);
    dl = math.min(e1 * 0.30, fil);
    p.dJoint = math.max(e2 * 0.30, math.min(e1 * 0.30, fil)) * hw;
    if (fil < e1 * 0.30) p.dJoint = math.max(fil, e1 * 0.30) * hw;
  }
  p.dLead = math.min(math.min(dl * hw, dInner), math.min(toMed, toHead) * hw);
}

final _Vor _vorScratch = _Vor();

/// The rose: what lies under a point within its outer ring.
void _rosePane(_Win w, double x, double y, _Pane p) {
  p.reset();
  final R = w.hw;
  final wx = x + (_noise(x / 8, y / 8, w.salt + 11) - 0.5) * 0.8;
  final wy = y + (_noise(x / 8 + 5.2, y / 8, w.salt + 12) - 0.5) * 0.8;
  final dx = wx - w.cx, dy = wy - w.cy;
  final rr = math.sqrt(dx * dx + dy * dy) / R;
  final phi = math.atan2(dy, dx) + math.pi / 2;
  p.iron = math.min((rr - 0.50).abs(), (rr - 0.235).abs()) * R;
  p.stone = false;
  if (rr > 0.965) {
    p.stone = true;
    p.dGlass = (rr - 0.947) * R;
    return;
  }
  if (rr > 0.785) {
    // Plate tracery pierced by 24 roundels.
    const step = 2 * math.pi / 24;
    final k = (phi / step).roundToDouble();
    final a = phi - k * step;
    final px = rr * math.cos(a) - 0.875, py = rr * math.sin(a);
    final dr = math.sqrt(px * px + py * py);
    if (dr >= 0.072) {
      p.stone = true;
      p.dGlass = math.min((dr - 0.072) * R, (rr - 0.785) * R + 2);
      return;
    }
    final ki = k.toInt();
    if (dr < 0.03) {
      p.jewel = 4;
      p.key = 9000 + ki;
      p.dLead = (0.03 - dr) * R;
    } else {
      final q = (math.atan2(py, px) / (2 * math.pi) + 0.5) * 4;
      final ks = q.floorToDouble().toInt();
      final f = q - ks;
      final edge = math.min(f, 1 - f) * (math.pi / 2) * dr;
      p.jewel = (ki + ks).remainder(2) == 0 ? 0 : 1;
      p.key = 9100 + ki * 8 + ks;
      p.dLead = math.min(edge, math.min(dr - 0.03, 0.072 - dr)) * R;
      p.dJoint = math.max(edge, math.min(dr - 0.03, 0.072 - dr)) * R;
    }
    p.iron = 1e9;
    return;
  }
  if (rr > 0.735 || (rr > 0.19 && rr < 0.235)) {
    p.stone = true;
    p.dGlass = rr > 0.5 ? math.min(rr - 0.735, 0.785 - rr) * R : math.min(rr - 0.19, 0.235 - rr) * R;
    return;
  }
  if (rr <= 0.19) {
    // The oculus.
    final q = (phi / (2 * math.pi) + 0.5) * 8;
    final ks = q.floorToDouble().toInt();
    final f = q - ks;
    if (rr < 0.075) {
      p.jewel = 3;
      p.key = 9500;
      p.dLead = (0.075 - rr) * R;
      p.paint = 0.7 * (1 - glassSmooth(0.006, 0.014, (rr - 0.04 - 0.012 * math.sin(phi * 6)).abs()));
    } else {
      final edge = math.min(f, 1 - f) * (2 * math.pi / 8) * rr;
      final inner = rr < 0.135;
      p.jewel = inner ? (ks.remainder(2) == 0 ? 2 : 5) : (ks.remainder(2) == 0 ? 1 : 0);
      p.key = 9600 + ks * 2 + (inner ? 1 : 0);
      p.dLead = math.min(math.min(edge, (rr - 0.135).abs()), math.min(rr - 0.075, 0.19 - rr)) * R;
      p.dJoint = math.max(edge, math.min((rr - 0.135).abs(), math.min(rr - 0.075, 0.19 - rr))) * R;
    }
    return;
  }
  // Twelve pointed petal lights between stone spokes.
  const step = math.pi / 6;
  final k = (phi / step).roundToDouble();
  final d = phi - k * step;
  final c = rr * math.sin(d), along = rr * math.cos(d);
  var hp = along * 0.26795 - 0.024;
  if (along > 0.60) hp *= math.sqrt(math.max(0.0, 1 - math.pow((along - 0.60) / 0.135, 2).toDouble()));
  if (along < 0.27) hp *= math.sqrt(math.max(0.0, (along - 0.235) / 0.035));
  final ac = c.abs();
  if (ac >= hp || along > 0.735) {
    p.stone = true;
    p.dGlass = math.max(ac - hp, 0.0) * R + 0.5;
    return;
  }
  final ki = k.toInt() + 12;
  const fil = 0.015;
  if (hp - ac < fil) {
    final q = along / 0.055;
    final ks = q.floorToDouble().toInt();
    final f = q - ks;
    final e = math.min(f, 1 - f) * 0.055;
    p.jewel = ks.remainder(2) == 0 ? 4 : 3;
    p.key = 9800 + ki * 64 + ks * 2 + (c > 0 ? 1 : 0);
    p.dLead = math.min(e, math.min(hp - ac, fil - (hp - ac))) * R;
    p.dJoint = math.max(e, math.min(hp - ac, fil - (hp - ac))) * R;
    return;
  }
  final mr = math.sqrt((along - 0.50) * (along - 0.50) + c * c);
  if (mr < 0.052) {
    p.jewel = mr < 0.022 ? 4 : 3;
    p.key = 9900 + ki * 2 + (mr < 0.022 ? 1 : 0);
    p.dLead = (mr < 0.022 ? 0.022 - mr : math.min(mr - 0.022, 0.052 - mr)) * R;
    return;
  }
  final vor = _vorScratch;
  _voronoi(along / 0.072 + ki * 7.3, c / 0.072, w.salt + 31, vor);
  final id = vor.id, e1 = vor.e1, e2 = vor.e2;
  p.key = id;
  p.jewel = ki.remainder(2) == 0 ? 0 : 1;
  if (glassHash(id, 5, w.salt) < 0.08) p.jewel = ki.remainder(2) == 0 ? 5 : 3;
  final toFil = hp - ac - fil;
  p.dLead = math.min(math.min(e1 * 0.072, toFil), mr - 0.052) * R;
  p.dJoint = math.max(e2 * 0.072, math.min(e1 * 0.072, toFil)) * R;
}

final _Pane _paneScratch = _Pane();

/// Light through the glass and the lit surfaces at one point of a window.
void _sampleWindow(_Win w, double x, double y, double aa, Float64List jl, Float64List ju, List<double> sun,
    Float64List avg, int wi, _Px o) {
  o.reset();
  final pane = _paneScratch;
  final s = _sd(w, x, y);
  if (w.kind == 1) {
    if (s > 0) return;
    _rosePane(w, x, y, pane);
  } else {
    if (s > 0) return;
    _lancetPane(w, x, y, -s, pane);
  }
  o.inside = 1;
  final size = w.hw;
  final wl = w.kind == 1 ? 0.45 + 0.0065 * size : 0.55 + 0.017 * size;
  if (pane.stone) {
    // Tracery: carved stone, dark but for a rim of light where it meets the glass.
    final dGlass = pane.dGlass;
    o.dGlass = dGlass;
    final rim = math.exp(-dGlass / (0.018 * size)) * 0.55 + math.exp(-dGlass / (0.07 * size)) * 0.10;
    final a = 0.034 + rim;
    final ar = avg[wi * 3], ag = avg[wi * 3 + 1], ab = avg[wi * 3 + 2];
    final grain = 0.85 + 0.3 * _noise(x / 3, y / 3, 77);
    o.sr = a * ar * grain * 0.9 + 0.0015;
    o.sg = a * ag * grain * 0.9 + 0.0014;
    o.sb = a * ab * grain * 0.9 + 0.0016;
    return;
  }
  // The pane's glass: its own depth and sky, streaks, seeds, paint, leads.
  final hp1 = glassHash(pane.key, 1, w.salt), hp2 = glassHash(pane.key, 2, w.salt), hp3 = glassHash(pane.key, 3, w.salt);
  final depth = 0.72 + 0.62 * hp1;
  final ang = hp3 * math.pi;
  final ca = math.cos(ang), sa = math.sin(ang);
  final along = (x * ca + y * sa) / 26, across = (-x * sa + y * ca) / 2.1;
  final streak = _noise(along, across, w.salt + 41);
  final mottle = _noise(x / 11, y / 11, w.salt + 43);
  final thick = depth * (1.0 + 0.55 * (streak - 0.5) + 0.35 * (mottle - 0.5));
  final j = pane.jewel * 3;
  var tr = math.exp(thick * jl[j]) * 0.94 + 0.018;
  var tg = math.exp(thick * jl[j + 1]) * 0.94 + 0.018;
  var tb = math.exp(thick * jl[j + 2]) * 0.94 + 0.018;
  // A touch of a neighbouring colour in some panes (pot metal is never uniform).
  if (hp2 > 0.78) {
    final m = (hp2 - 0.78) * 1.2;
    final j2 = ((pane.jewel + 1) % 6) * 3;
    tr += (ju[j2] - tr) * m * 0.35;
    tg += (ju[j2 + 1] - tg) * m * 0.35;
    tb += (ju[j2 + 2] - tb) * m * 0.35;
  }
  // Sky behind the window: brighter up high, a blaze where the sun stands behind it.
  double sky;
  if (w.kind == 1) {
    final dx = (x - w.cx) / w.hw, dy = (y - w.cy) / w.hw;
    final rr = math.sqrt(dx * dx + dy * dy);
    final hx = dx - w.hotU, hy = dy - w.hotV;
    sky = 1.25 - 0.45 * rr + 1.5 * math.exp(-(hx * hx + hy * hy) / 0.10);
  } else {
    final u = (x - w.cx) / w.hw, v = (y - w.top) / w.hw;
    final vn = (y - w.top) / math.max(w.bottom - w.top, 1.0);
    final hx = u - w.hotU, hy = v - w.hotV;
    sky = 0.95 + 0.85 * (1 - vn) * (1 - vn) + 1.25 * math.exp(-(hx * hx + hy * hy * 0.35) / 1.4);
    sky *= 0.72 + 0.28 * glassSmooth(1.0, 0.82, vn);
  }
  sky *= w.power * (0.86 + 0.28 * glassHash(pane.key, 4, w.salt));
  var er = tr * sky * sun[0], eg = tg * sky * sun[1], eb = tb * sky * sun[2];
  // Darker by the leads (paint and thicker glass at the edges), grisaille, seeds.
  final lead = pane.dLead + (_noise(x / 4.5, y / 4.5, w.salt + 51) - 0.5) * 0.7 * wl;
  final edge = 0.42 + 0.58 * glassSmooth(0, 0.08 * size + 2.5, lead - wl);
  final paint = 1 - pane.paint * 0.88;
  const cell = 2.6;
  final gx = (x / cell).floorToDouble(), gy = (y / cell).floorToDouble();
  final hb = glassHash(gx.toInt(), gy.toInt(), w.salt + 61);
  var seed = 1.0;
  if (hb < 0.11) {
    final bx = (gx + 0.2 + 0.6 * glassHash(gx.toInt(), gy.toInt(), w.salt + 62)) * cell;
    final by = (gy + 0.2 + 0.6 * glassHash(gx.toInt(), gy.toInt(), w.salt + 63)) * cell;
    final br = 0.28 + 0.55 * hb / 0.11;
    final dd = math.sqrt((x - bx) * (x - bx) + (y - by) * (y - by));
    if (dd < br) seed = 1 + 0.9 * glassSmooth(0.35 * br, br, dd) - 0.35 * (1 - glassSmooth(0, 0.5 * br, dd));
  }
  final k = edge * paint * seed;
  er *= k;
  eg *= k;
  eb *= k;
  // Lead cames, solder at the joints, iron bars.
  final leadCov = 1 - glassSmooth(wl - aa, wl + aa, lead);
  final jr = wl * 1.45;
  final solder = pane.dJoint < 1e8 ? 1 - glassSmooth(jr - aa, jr + aa, pane.dJoint) : 0.0;
  final metal = math.max(leadCov, solder * math.sqrt(leadCov));
  final ironW = wl * 1.9;
  final ironCov = 1 - glassSmooth(ironW - aa, ironW + aa, pane.iron);
  final glass = (1 - metal) * (1 - ironCov);
  o.er = er * glass;
  o.eg = eg * glass;
  o.eb = eb * glass;
  // Lead: dark with a dull ridge; solder a little brighter; iron darkest. Lit by the glass.
  final ar = avg[wi * 3], ag = avg[wi * 3 + 1], ab = avg[wi * 3 + 2];
  final ridge = math.max(0.0, 1 - (lead / math.max(wl, 0.1)) * (lead / math.max(wl, 0.1)));
  final lv = 0.010 + 0.030 * ridge + 0.05 * solder;
  final iv = 0.006 + 0.012 * math.max(0.0, 1 - pane.iron / ironW);
  final lm = metal * (1 - ironCov);
  o.sr = (lv * lm + iv * ironCov) * (0.5 + ar * 0.5);
  o.sg = (lv * lm + iv * ironCov) * (0.5 + ag * 0.5);
  o.sb = (lv * lm + iv * ironCov) * (0.5 + ab * 0.5);
}

// MARK: - Stone and floor

void _wallAlbedo(double x, double y, _Geo g, double u, List<double> st, _V3 out) {
  final ch = 34 * u;
  final ry = (y - g.top + (_noise(x / 70, y / 50, 903) - 0.5) * 3 * u) / ch + 40;
  final row = ry.floorToDouble().toInt();
  final fy = ry - row;
  final bl = ch * (1.7 + 0.9 * glassHash(row, 3, 901));
  final rx = (x + glassHash(row, 7, 901) * bl) / bl + 40;
  final col = rx.floorToDouble().toInt();
  final fx = rx - col;
  final dj = math.min(math.min(fy, 1 - fy) * ch, math.min(fx, 1 - fx) * bl);
  final mortar = 0.42 + 0.58 * glassSmooth(0.5, 1.8, dj);
  final tone = 0.74 + 0.4 * glassHash(col, row, 905);
  final grain = 0.86 + 0.28 * _noise(x / 4, y / 4, 907);
  final stain = 0.78 + 0.44 * _fbm(x / 80, y / 130, 909);
  final k = tone * grain * stain * mortar;
  // Each block a little warmer or cooler.
  final warm = (glassHash(col, row, 911) - 0.5) * 0.12;
  out.r = st[0] * k * (1 + warm);
  out.g = st[1] * k;
  out.b = st[2] * k * (1 - warm);
}

/// Light falling on the wall at (x, y): a little ambient, and the windows' own light.
void _wallLight(double x, double y, _Geo g, List<_Win> wins, Float64List avg, List<double> sun, _V3 out) {
  final low = glassSmooth(g.top, g.floorY, y);
  final amb = 0.0016 + 0.0045 * low;
  var r = amb * (0.55 + 0.45 * sun[0]), gg = amb * (0.55 + 0.45 * sun[1]), b = amb * (0.62 + 0.38 * sun[2]);
  for (var i = 0; i < wins.length; i++) {
    final w = wins[i];
    final d = math.max(_sd(w, x, y), 0.0);
    final s = w.hw;
    final near = 1 / (1 + (d / (0.55 * s)) * (d / (0.55 * s)));
    final far = 1 / (1 + (d / (2.4 * s)) * (d / (2.4 * s)));
    var k = 0.16 * near + 0.012 * far;
    final jw = _jamb(w);
    if (d < jw) {
      final f = 1 - d / jw;
      k += 0.42 * math.pow(f, 1.6).toDouble();
      // The arris between jamb and wall catches a line of light.
      k += 0.10 * math.exp(-(d - jw).abs() / 1.2);
    }
    // The glazing groove: a dark line where the glass sits in the stone.
    k *= 0.35 + 0.65 * glassSmooth(0.6, 2.2, d);
    k *= w.power;
    r += avg[i * 3] * k;
    gg += avg[i * 3 + 1] * k;
    b += avg[i * 3 + 2] * k;
  }
  out.r = r;
  out.g = gg;
  out.b = b;
}

/// Bilinear lookup in a 3-channel float buffer (pixel centres at (i + 0.5) / scale).
void _bilinear(Float32List buf, int w, int h, double px, double py, _V3 out) {
  final fx = px - 0.5, fy = py - 0.5;
  final x0f = fx.floorToDouble(), y0f = fy.floorToDouble();
  final tx = fx - x0f, ty = fy - y0f;
  final x0 = math.max(0, math.min(w - 1, x0f.toInt())), x1 = math.max(0, math.min(w - 1, x0f.toInt() + 1));
  final y0 = math.max(0, math.min(h - 1, y0f.toInt())), y1 = math.max(0, math.min(h - 1, y0f.toInt() + 1));
  final a = (y0 * w + x0) * 3, b = (y0 * w + x1) * 3, c = (y1 * w + x0) * 3, d = (y1 * w + x1) * 3;
  final w00 = (1 - tx) * (1 - ty), w10 = tx * (1 - ty), w01 = (1 - tx) * ty, w11 = tx * ty;
  out.r = buf[a] * w00 + buf[b] * w10 + buf[c] * w01 + buf[d] * w11;
  out.g = buf[a + 1] * w00 + buf[b + 1] * w10 + buf[c + 1] * w01 + buf[d + 1] * w11;
  out.b = buf[a + 2] * w00 + buf[b + 2] * w10 + buf[c + 2] * w01 + buf[d + 2] * w11;
}

/// The shafts' radiance at a point of [field] (cells of 1 / [scale] points), for the dust: r, g, b
/// into [out] (a list of at least three).
void glassFieldAt(Float32List field, int w, int h, double scale, double x, double y, List<double> out) {
  if (w <= 1 || h <= 1) {
    out[0] = 0;
    out[1] = 0;
    out[2] = 0;
    return;
  }
  final v = _fieldScratch;
  _bilinear(field, w, h, x * scale, y * scale, v);
  out[0] = v.r;
  out[1] = v.g;
  out[2] = v.b;
}

final _V3 _fieldScratch = _V3();

/// Three box-blur passes (close to a Gaussian of sigma ~ radius) over a 3-channel buffer.
Float32List _blur(Float32List src, int w, int h, int radius) {
  if (radius <= 0) return src;
  final a = Float32List.fromList(src);
  final b = Float32List(src.length);
  final norm = 1 / (2 * radius + 1);
  for (var pass = 0; pass < 3; pass++) {
    // Horizontal: a -> b.
    for (var y = 0; y < h; y++) {
      final row = y * w;
      for (var c = 0; c < 3; c++) {
        var acc = 0.0;
        for (var i = -radius; i <= radius; i++) {
          acc += a[(row + math.max<int>(0, math.min(w - 1, i))) * 3 + c];
        }
        for (var x = 0; x < w; x++) {
          b[(row + x) * 3 + c] = acc * norm;
          final add = math.max(0, math.min(w - 1, x + radius + 1)), sub = math.max(0, math.min(w - 1, x - radius));
          acc += a[(row + add) * 3 + c] - a[(row + sub) * 3 + c];
        }
      }
    }
    // Vertical: b -> a.
    for (var x = 0; x < w; x++) {
      for (var c = 0; c < 3; c++) {
        var acc = 0.0;
        for (var i = -radius; i <= radius; i++) {
          acc += b[(math.max(0, math.min(h - 1, i)) * w + x) * 3 + c];
        }
        for (var y = 0; y < h; y++) {
          a[(y * w + x) * 3 + c] = acc * norm;
          final add = math.max(0, math.min(h - 1, y + radius + 1)), sub = math.max(0, math.min(h - 1, y - radius));
          acc += b[(add * w + x) * 3 + c] - b[(sub * w + x) * 3 + c];
        }
      }
    }
  }
  return a;
}

/// Film-like tone curve and sRGB encoding, indexed by the square root of radiance.
const double _lutMax = 3.2; // sqrt of the brightest radiance in the table
final Float64List _lut = () {
  final out = Float64List(4096);
  for (var i = 0; i < 4096; i++) {
    final s = i / 4095 * 3.2;
    final x = s * s;
    final t = 1 - math.exp(-x * 1.08);
    out[i] = 255 * math.pow(t, 1 / 2.2).toDouble();
  }
  return out;
}();

int _encode(double v, double dither) {
  final s = math.sqrt(math.max(v, 0.0)) / _lutMax * 4095;
  final i = math.min(4094, s.toInt());
  final f = s - i;
  final out = _lut[i] + (_lut[i + 1] - _lut[i]) * math.min(f, 1.0) + dither;
  return math.max(0.0, math.min(255.0, out.floorToDouble())).toInt();
}

// MARK: - Antique glass texture

/// Tileable antique-glass texture (identical bytes on the Mac, StainedGlassStyle.textureBytes),
/// premultiplied: black where the glass is thicker (long streaks and mottling), white where thin
/// streaks and the rims of seed bubbles let more light through. [vertical] turns the streaks a
/// quarter turn.
Uint8List glassTextureBytes(int n, {required bool vertical}) {
  final out = Uint8List(n * n * 4);
  double pnoise(double x, double y, int px, int py, int salt) {
    final fx = x.floorToDouble(), fy = y.floorToDouble();
    final ix = fx.toInt(), iy = fy.toInt();
    final u = x - fx, v = y - fy;
    final su = u * u * (3 - 2 * u), sv = v * v * (3 - 2 * v);
    double h(int a, int b) => glassHash((a.remainder(px) + px).remainder(px), (b.remainder(py) + py).remainder(py), salt);
    final a = h(ix, iy), b = h(ix + 1, iy), c = h(ix, iy + 1), d = h(ix + 1, iy + 1);
    return a + (b - a) * su + (c - a) * sv + (a - b - c + d) * su * sv;
  }

  const cell = 9.0;
  final cols = math.max((n / cell).floorToDouble().toInt(), 1);
  for (var j = 0; j < n; j++) {
    for (var i = 0; i < n; i++) {
      final a = (vertical ? j : i) / n, b = (vertical ? i : j) / n;
      final streak = pnoise(a * 3, b * 22, 3, 22, 71);
      final mottle = pnoise(a * 5, b * 5, 5, 5, 73);
      final fine = pnoise(a * 13, b * 13, 13, 13, 75);
      final t = 0.55 * streak + 0.30 * mottle + 0.15 * fine;
      final dark = math.max(0.0, math.min(0.24, (t - 0.46) * 0.8));
      var l = math.max(0.0, math.min(0.20, (0.40 - t) * 0.75));
      // Seed bubbles: a bright rim, a darker heart.
      final gx = (i / cell).floorToDouble(), gy = (j / cell).floorToDouble();
      final hb = glassHash(gx.toInt().remainder(cols), gy.toInt().remainder(cols), 77);
      if (hb < 0.22) {
        final bx = (gx + 0.3 + 0.4 * glassHash(gx.toInt(), gy.toInt(), 78)) * cell;
        final by = (gy + 0.3 + 0.4 * glassHash(gx.toInt(), gy.toInt(), 79)) * cell;
        final r = 0.9 + 2.2 * hb / 0.22;
        final dx = i + 0.5 - bx, dy = j + 0.5 - by;
        final d = math.sqrt(dx * dx + dy * dy);
        if (d < r + 0.8) l += 0.55 * (1 - glassSmooth(0, 0.9, (d - r * 0.8).abs()));
      }
      // Black at `dark` under white at `lite`, as one premultiplied pixel.
      final lite = math.max(0.0, math.min(1.0, l * 0.85));
      final alpha = 1 - (1 - dark) * (1 - lite);
      final o = (j * n + i) * 4;
      final v = (lite * 255).toInt();
      out[o] = v;
      out[o + 1] = v;
      out[o + 2] = v;
      out[o + 3] = (alpha * 255).toInt();
    }
  }
  return out;
}

// MARK: - Bake

GlassNaveOutput bakeGlassNave(GlassNaveInput input) {
  final W = math.max(input.width, 1.0), H = math.max(input.height, 1.0);
  final top = input.top;
  final low = input.lowPower;
  final g = _geometry(W, H, top, input.textY);
  final wins = _windows(W, H, top);
  final u = math.max(input.unit, 0.45);
  final sun = input.sun;
  // Transmittance as logs (Beer-Lambert: thicker glass, deeper colour) and as is.
  final jl = Float64List(18), ju = Float64List(18);
  for (var i = 0; i < 18; i++) {
    ju[i] = input.jewels[i];
    jl[i] = math.log(math.max(input.jewels[i], 0.002));
  }
  final px = _Px();

  // 1. The windows' light at low resolution (2x2 supersampled), and each window's average.
  final es = low ? 0.35 : 0.5;
  final ew = math.max(1, (W * es).ceil()), eh = math.max(1, (H * es).ceil());
  final emit = Float32List(ew * eh * 3);
  final avg = Float64List(wins.length * 3);
  final zero = Float64List(wins.length * 3);
  for (var wi = 0; wi < wins.length; wi++) {
    final w = wins[wi];
    final bx = _box(w);
    final i0 = math.max(0, (bx[0] * es).floor()), i1 = math.min(ew - 1, (bx[2] * es).ceil());
    final j0 = math.max(0, (bx[1] * es).floor()), j1 = math.min(eh - 1, (bx[3] * es).ceil());
    if (i0 > i1 || j0 > j1) continue;
    var sr = 0.0, sg = 0.0, sb = 0.0, n = 0.0;
    for (var j = j0; j <= j1; j++) {
      for (var i = i0; i <= i1; i++) {
        var r = 0.0, gg = 0.0, b = 0.0, inside = 0.0;
        for (var sy = 0; sy < 2; sy++) {
          for (var sx = 0; sx < 2; sx++) {
            final x = (i + 0.25 + 0.5 * sx) / es;
            final y = (j + 0.25 + 0.5 * sy) / es;
            _sampleWindow(w, x, y, 0.5 / es, jl, ju, sun, zero, wi, px);
            r += px.er;
            gg += px.eg;
            b += px.eb;
            inside += px.inside;
          }
        }
        final o = (j * ew + i) * 3;
        emit[o] += r * 0.25;
        emit[o + 1] += gg * 0.25;
        emit[o + 2] += b * 0.25;
        sr += r;
        sg += gg;
        sb += b;
        n += inside;
      }
    }
    final m = 1 / math.max(n, 1.0);
    avg[wi * 3] = sr * m;
    avg[wi * 3 + 1] = sg * m;
    avg[wi * 3 + 2] = sb * m;
  }
  final pxs = es; // points -> emission pixels
  final pen = _blur(emit, ew, eh, math.max(1, (1.5 * u * pxs * 2).round()));
  final halo = _blur(emit, ew, eh, math.max(1, (5 * u * pxs).round()));
  final glow = _blur(emit, ew, eh, math.max(2, (22 * u * pxs).round()));
  final glare = _blur(glow, ew, eh, math.max(3, (48 * u * pxs).round()));

  // 2. Shafts: light leaving each window point travels away from the sun's vanishing point; a
  // pixel sees the integral of it along its line of sight. Prefix sums along rays from the
  // vanishing point make that one lookup per pixel.
  final corners = [(0.0, 0.0), (W, 0.0), (0.0, H), (W, H)];
  var th0 = double.infinity, th1 = double.negativeInfinity, rMax = 0.0;
  for (final (cx, cy) in corners) {
    final a = math.atan2(cy - g.spy, cx - g.spx);
    th0 = math.min(th0, a);
    th1 = math.max(th1, a);
    rMax = math.max(rMax, math.sqrt((cx - g.spx) * (cx - g.spx) + (cy - g.spy) * (cy - g.spy)));
  }
  th0 -= 0.02;
  th1 += 0.02;
  // Rays start where they enter the canvas: nothing shines before it.
  final nx = math.max(0.0, math.min(W, g.spx)), ny = math.max(0.0, math.min(H, g.spy));
  final rMin = math.max(0.0, math.sqrt((nx - g.spx) * (nx - g.spx) + (ny - g.spy) * (ny - g.spy)) - 4);
  final rStep = 1 / es;
  final nr = math.max(2, ((rMax - rMin) / rStep).ceil() + 2);
  final nb = math.max(8, math.min(1400, ((th1 - th0) * rMax / (1.6 / es)).ceil()));
  final prefix = Float32List(nb * nr * 3);
  final e = _V3();
  for (var bi = 0; bi < nb; bi++) {
    final th = th0 + (bi + 0.5) / nb * (th1 - th0);
    final dx = math.cos(th), dy = math.sin(th);
    var ar = 0.0, ag = 0.0, ab = 0.0;
    final base = bi * nr * 3;
    for (var k = 1; k < nr; k++) {
      final r = rMin + (k - 0.5) * rStep;
      final x = g.spx + dx * r, y = g.spy + dy * r;
      if (x >= -2 && x <= W + 2 && y >= -2 && y <= H + 2) {
        _bilinear(pen, ew, eh, x * es, y * es, e);
        ar += e.r * rStep;
        ag += e.g * rStep;
        ab += e.b * rStep;
      }
      prefix[base + k * 3] = ar;
      prefix[base + k * 3 + 1] = ag;
      prefix[base + k * 3 + 2] = ab;
    }
  }
  void cum(int bi, double r, _V3 out) {
    final q = math.max(0.0, math.min(nr - 1 - 0.001, (r - rMin) / rStep));
    final k = q.floorToDouble().toInt();
    final f = q - k;
    final o = (bi * nr + k) * 3;
    out.r = prefix[o] + (prefix[o + 3] - prefix[o]) * f;
    out.g = prefix[o + 1] + (prefix[o + 4] - prefix[o + 1]) * f;
    out.b = prefix[o + 2] + (prefix[o + 5] - prefix[o + 2]) * f;
  }

  final fs = low ? 0.2 : 0.25;
  final fw = math.max(1, (W * fs).ceil()), fh = math.max(1, (H * fs).ceil());
  final field = Float32List(fw * fh * 3);
  const shaftGain = 0.85;
  final a0 = _V3(), z0 = _V3(), a1 = _V3(), z1 = _V3();
  for (var j = 0; j < fh; j++) {
    for (var i = 0; i < fw; i++) {
      final x = (i + 0.5) / fs, y = (j + 0.5) / fs;
      final dx = x - g.spx, dy = y - g.spy;
      final rho = math.sqrt(dx * dx + dy * dy);
      final th = math.atan2(dy, dx);
      var zs = 1.0;
      if (y > g.floorY) zs = math.min(1.0, math.max(_zMin + 0.01, g.eye / ((y - g.horizon) / g.focal)));
      final q = (th - th0) / (th1 - th0) * nb - 0.5;
      final b0 = math.max(0, math.min(nb - 1, q.floorToDouble().toInt())), b1 = math.min(nb - 1, b0 + 1);
      final bf = math.max(0.0, math.min(1.0, q - b0));
      cum(b0, rho * zs, a0);
      cum(b0, rho * _zMin, z0);
      cum(b1, rho * zs, a1);
      cum(b1, rho * _zMin, z1);
      var sr = ((a0.r - z0.r) * (1 - bf) + (a1.r - z1.r) * bf) / rho;
      var sg = ((a0.g - z0.g) * (1 - bf) + (a1.g - z1.g) * bf) / rho;
      var sb = ((a0.b - z0.b) * (1 - bf) + (a1.b - z1.b) * bf) / rho;
      // Dust: denser in streaks along the rays and low in the nave.
      final haze = 0.45 + 0.9 * _fbm(th * 260, rho / 150, 1201) * (0.75 + 0.5 * glassSmooth(g.top, g.floorY, y));
      const k = shaftGain;
      sr *= k * haze;
      sg *= k * haze;
      sb *= k * haze;
      final o = (j * fw + i) * 3;
      field[o] = sr;
      field[o + 1] = sg;
      field[o + 2] = sb;
    }
  }

  // 3. The nave at low resolution: stone, floor, pools, reflections and halation.
  final nave = _NaveLight(g, wins, avg, sun, input.stone, u, pen, halo, glow, glare, ew, eh, es);
  final bs = low ? 0.35 : 0.5;
  final bw = math.max(1, (W * bs).ceil()), bh = math.max(1, (H * bs).ceil());
  final bg = Float32List(bw * bh * 3);
  final rad = _V3();
  for (var j = 0; j < bh; j++) {
    for (var i = 0; i < bw; i++) {
      final x = (i + 0.5) / bs, y = (j + 0.5) / bs;
      nave.radiance(x, y, rad);
      final o = (j * bw + i) * 3;
      bg[o] = rad.r;
      bg[o + 1] = rad.g;
      bg[o + 2] = rad.b;
    }
  }

  // 4. The plate: the nave upsampled, the windows and their surrounds at full resolution.
  final ps = low ? 1.0 : math.min(1.5, 2048 / math.max(W, H));
  final pw = math.max(1, (W * ps).round()), ph = math.max(1, (H * ps).round());
  final plate = Uint8List(pw * ph * 4)..fillRange(0, pw * ph * 4, 255);
  final aa = 0.55 / ps;
  final boxes = <List<int>>[];
  for (final w in wins) {
    final bx = _box(w);
    boxes.add([
      math.max(0, (bx[0] * ps).floor()),
      math.max(0, (bx[1] * ps).floor()),
      math.min(pw - 1, (bx[2] * ps).ceil()),
      math.min(ph - 1, (bx[3] * ps).ceil()),
    ]);
  }
  final base = _V3(), hv = _V3(), gv = _V3(), lv = _V3(), cv = _V3();
  for (var j = 0; j < ph; j++) {
    final y = (j + 0.5) / ps;
    for (var i = 0; i < pw; i++) {
      final x = (i + 0.5) / ps;
      _bilinear(bg, bw, bh, x * bs, y * bs, base);
      var r = base.r, gg = base.g, b = base.b;
      for (var wi = 0; wi < wins.length; wi++) {
        final bx = boxes[wi];
        if (!(i >= bx[0] && i <= bx[2] && j >= bx[1] && j <= bx[3])) continue;
        final w = wins[wi];
        final s = _sd(w, x, y);
        final jw = _jamb(w) + 2.5;
        if (!(s < jw)) continue;
        double cr, cg, cb;
        _sampleWindow(w, x, y, aa, jl, ju, sun, avg, wi, px);
        _bilinear(halo, ew, eh, x * es, y * es, hv);
        _bilinear(glow, ew, eh, x * es, y * es, gv);
        _bilinear(glare, ew, eh, x * es, y * es, lv);
        final shade = _naveShade(x, y, g);
        if (px.inside > 0) {
          cr = (px.er + px.sr + hv.r * 0.20 + gv.r * 0.10 + lv.r * 0.05) * shade;
          cg = (px.eg + px.sg + hv.g * 0.20 + gv.g * 0.10 + lv.g * 0.05) * shade;
          cb = (px.eb + px.sb + hv.b * 0.20 + gv.b * 0.10 + lv.b * 0.05) * shade;
        } else {
          nave.radiance(x, y, cv);
          cr = cv.r;
          cg = cv.g;
          cb = cv.b;
        }
        final t = 1 - glassSmooth(jw - 2.5, jw, s);
        r += (cr - r) * t;
        gg += (cg - gg) * t;
        b += (cb - b) * t;
      }
      final d = glassHash(i, j, 1301) - 0.5;
      final o = (j * pw + i) * 4;
      plate[o] = _encode(r, d);
      plate[o + 1] = _encode(gg, d);
      plate[o + 2] = _encode(b, d);
    }
  }

  // 5. The shafts as their own layer (added by the stage), darker behind the lyrics.
  final shaft = Uint8List(fw * fh * 4)..fillRange(0, fw * fh * 4, 255);
  for (var j = 0; j < fh; j++) {
    for (var i = 0; i < fw; i++) {
      final x = (i + 0.5) / fs, y = (j + 0.5) / fs;
      final k = _naveShade(x, y, g);
      final o = (j * fw + i) * 3;
      final d = glassHash(i, j, 1303) - 0.5;
      final q = (j * fw + i) * 4;
      shaft[q] = _encode(field[o] * k, d);
      shaft[q + 1] = _encode(field[o + 1] * k, d);
      shaft[q + 2] = _encode(field[o + 2] * k, d);
    }
  }
  final texN = low ? 64 : 128;
  return GlassNaveOutput(
    plate: plate,
    plateW: pw,
    plateH: ph,
    shaft: shaft,
    field: field,
    fieldW: fw,
    fieldH: fh,
    fieldScale: fs,
    tex: [for (final v in const [false, true]) glassTextureBytes(texN, vertical: v)],
    texN: texN,
  );
}

/// Deep shadow in the middle of the nave (behind the lyrics) and a lens vignette.
double _naveShade(double x, double y, _Geo g) {
  final dx = (x - g.cx) / (g.W * 0.36), dy = (y - g.textY) / (g.h * 0.20);
  final deep = 1 - 0.55 * math.exp(-(dx * dx + dy * dy));
  final vx = (x - g.cx) / (g.W * 0.5), vy = (y - (g.top + g.h * 0.5)) / (g.h * 0.5);
  final vr = math.sqrt(vx * vx * 0.8 + vy * vy * 0.6);
  return deep * (1 - 0.55 * glassSmooth(0.55, 1.45, vr));
}

/// The nave's radiance at a point that is not a window: wall or floor, halation included.
class _NaveLight {
  _NaveLight(this.g, this.wins, this.avg, this.sun, this.stone, this.u, this.pen, this.halo, this.glow, this.glare, this.ew,
      this.eh, this.es);

  final _Geo g;
  final List<_Win> wins;
  final Float64List avg;
  final List<double> sun, stone;
  final double u;
  final Float32List pen, halo, glow, glare;
  final int ew, eh;
  final double es;
  final _V3 _al = _V3(), _li = _V3(), _p = _V3(), _m = _V3(), _h = _V3(), _gl = _V3(), _gr = _V3();

  void radiance(double x, double y, _V3 out) {
    double r, gg, b;
    if (y < g.floorY) {
      _wallAlbedo(x, y, g, u, stone, _al);
      _wallLight(x, y, g, wins, avg, sun, _li);
      r = _al.r * _li.r;
      gg = _al.g * _li.g;
      b = _al.b * _li.b;
    } else {
      // Floor slabs in perspective, lit by the pools the shafts cast, mirroring the windows.
      final zs = g.eye / math.max((y - g.horizon) / g.focal, 1e-4);
      final X = (x - g.cx) / g.focal * zs;
      final qz = zs / 0.075;
      final sz = qz.floorToDouble();
      final qx = X / 0.11 + glassHash(sz.toInt(), 1, 1401) * 0.5;
      final sx = qx.floorToDouble();
      final fz = qz - sz, fx = qx - sx;
      final jz = math.min(fz, 1 - fz) * 0.075 * g.focal * g.eye / (zs * zs);
      final jx = math.min(fx, 1 - fx) * 0.11 * g.focal / zs;
      final joint = 0.35 + 0.65 * glassSmooth(0.4, 1.6, math.min(jz, jx));
      final tone = (0.72 + 0.4 * glassHash(sx.toInt(), sz.toInt(), 1403)) * (0.85 + 0.3 * _noise(X * 60, zs * 60, 1405)) * joint;
      final alb = 0.75 * tone;
      // The pool: the window point that lights this slab, by the sun's direction.
      final wx = g.spx + zs * (x - g.spx), wy = g.spy + zs * (y - g.spy);
      _bilinear(pen, ew, eh, wx * es, wy * es, _p);
      final pool = 0.55 * g.ly;
      // Ambient bounce near the wall.
      var lr = 0.006, lg = 0.0056, lb = 0.0052;
      for (var i = 0; i < wins.length; i++) {
        final w = wins[i];
        final dx = (x - w.cx) / (w.hw * 5), dz = (y - g.floorY) / (g.h * 0.12);
        final k = 0.05 * w.power / (1 + dx * dx + dz * dz);
        lr += avg[i * 3] * k;
        lg += avg[i * 3 + 1] * k;
        lb += avg[i * 3 + 2] * k;
      }
      r = stone[0] * alb * (lr + _p.r * pool);
      gg = stone[1] * alb * (lg + _p.g * pool);
      b = stone[2] * alb * (lb + _p.b * pool);
      // Polished stone mirrors the windows faintly.
      final my = 2 * g.floorY - y;
      _bilinear(glow, ew, eh, x * es, my * es, _m);
      final fres = 0.06 + 0.10 * glassSmooth(g.floorY, g.H, y);
      r += _m.r * fres;
      gg += _m.g * fres;
      b += _m.b * fres;
    }
    _bilinear(halo, ew, eh, x * es, y * es, _h);
    _bilinear(glow, ew, eh, x * es, y * es, _gl);
    _bilinear(glare, ew, eh, x * es, y * es, _gr);
    final shade = _naveShade(x, y, g);
    out.r = (r + _h.r * 0.20 + _gl.r * 0.10 + _gr.r * 0.05) * shade;
    out.g = (gg + _h.g * 0.20 + _gl.g * 0.10 + _gr.g * 0.05) * shade;
    out.b = (b + _h.b * 0.20 + _gl.b * 0.10 + _gr.b * 0.05) * shade;
  }
}
