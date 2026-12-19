import 'dart:collection';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'district_gpu.dart';
import 'mac_kit.dart';

/// Japan Map's world, ported from DistrictGeography.swift and DistrictRelief.swift: the Osaka
/// (Umeda) survey decoded from `assets/district/District-osaka.json` (OpenStreetMap contributors,
/// ODbL; elevation from GSI Japan, see District-data-NOTICE.txt).
///
/// The Mac bakes one 6144 px basemap and rasterises the buildings with Metal against a depth
/// buffer. Here the basemap is cut into 8 x 8 tiles rendered on demand at the Mac's resolution
/// (lighter tiles when zoomed out), kept in an LRU. The buildings go through Flutter GPU with a
/// depth buffer like the Mac's ([DistrictGpu]); without it they are one `drawVertices` call per
/// frame in painter's order (far to near, back faces culled).

// MARK: - Decoded data (built in a background isolate; plain Dart only)

/// Every extruded volume as small pieces: wall strips and roof triangles at most
/// [DistrictVolumeBuilder.piece] metres across, each with the ground point it sorts by. Along any
/// viewing ray the nearer surface has the larger ground depth (its distance toward the viewer),
/// so drawing small pieces far to near reproduces the Mac's depth buffer closely.
class DistrictVolumes {
  DistrictVolumes(this.pts, this.counts, this.colors, this.normals, this.keys, this.bounds, this.ranges, this.mesh);

  /// 12 floats per piece: up to four x, y, z points.
  final Float32List pts;

  /// 3 (triangle) or 4 (quad) points per piece.
  final Uint8List counts;
  final Int32List colors;

  /// Outward ground normal per piece; (0, 0) for roofs and caps, which always face up.
  final Float32List normals;

  /// Ground point (x, y) per piece that it sorts by.
  final Float32List keys;

  /// Per volume: ground bounds and heights (l, t, r, b, lowest z, highest z) and its piece range
  /// [start, end).
  final Float32List bounds;
  final Int32List ranges;

  /// The same faces whole, as the Mac's Metal mesh holds them, for a depth-buffered GPU pass:
  /// triangles of three vertices, each x, y, z, r, g, b, a.
  final Float32List mesh;
  int get count => counts.length;
  int get volumeCount => ranges.length ~/ 2;
}

class DistrictVolumeBuilder {
  static const piece = 24.0;
  final _pts = <double>[], _counts = <int>[], _colors = <int>[], _normals = <double>[], _keys = <double>[];
  final _bounds = <double>[], _ranges = <int>[];
  final _mesh = <double>[];
  int _start = 0;

  void _meshVertex(double x, double y, double z, int color) {
    _mesh.addAll([x, y, z, ((color >> 16) & 0xFF) / 255, ((color >> 8) & 0xFF) / 255, (color & 0xFF) / 255, ((color >> 24) & 0xFF) / 255]);
  }

  void begin() => _start = _counts.length;

  void end(Rect r) {
    if (_counts.length == _start) return;
    var lo = double.infinity, hi = -double.infinity;
    for (var i = _start; i < _counts.length; i++) {
      for (var q = 0; q < _counts[i]; q++) {
        final z = _pts[12 * i + 3 * q + 2];
        if (z < lo) lo = z;
        if (z > hi) hi = z;
      }
    }
    _bounds.addAll([r.left, r.top, r.right, r.bottom, lo, hi]);
    _ranges.addAll([_start, _counts.length]);
  }

  void _item(List<double> p, int color, double nx, double ny, double kx, double ky) {
    _pts.addAll(p);
    for (var i = p.length; i < 12; i++) {
      _pts.add(0);
    }
    _counts.add(p.length ~/ 3);
    _colors.add(color.toSigned(32));
    _normals.addAll([nx, ny]);
    _keys.addAll([kx, ky]);
  }

  /// A wall from a to b between heights (za0, za1) at a and (zb0, zb1) at b, cut into strips.
  /// [bias] pushes the sort point along the normal (window panes laid on a wall).
  void wall(double ax, double ay, double bx, double by, double za0, double za1, double zb0, double zb1, int color, double nx, double ny, {double bias = 0}) {
    _meshVertex(ax, ay, za0, color);
    _meshVertex(bx, by, zb0, color);
    _meshVertex(bx, by, zb1, color);
    _meshVertex(ax, ay, za0, color);
    _meshVertex(bx, by, zb1, color);
    _meshVertex(ax, ay, za1, color);
    final len = math.sqrt((bx - ax) * (bx - ax) + (by - ay) * (by - ay));
    final k = math.max(1, (len / piece).ceil());
    for (var i = 0; i < k; i++) {
      final t0 = i / k, t1 = (i + 1) / k;
      final x0 = ax + (bx - ax) * t0, y0 = ay + (by - ay) * t0, x1 = ax + (bx - ax) * t1, y1 = ay + (by - ay) * t1;
      final b0 = za0 + (zb0 - za0) * t0, b1 = za0 + (zb0 - za0) * t1, u0 = za1 + (zb1 - za1) * t0, u1 = za1 + (zb1 - za1) * t1;
      _item([x0, y0, b0, x1, y1, b1, x1, y1, u1, x0, y0, u0], color, nx, ny, (x0 + x1) / 2 + nx * bias, (y0 + y1) / 2 + ny * bias);
    }
  }

  /// An upward-facing triangle, split into four until its sides are at most [piece] metres.
  void tri(double ax, double ay, double az, double bx, double by, double bz, double cx, double cy, double cz, int color, [int depth = 0]) {
    if (depth == 0) {
      _meshVertex(ax, ay, az, color);
      _meshVertex(bx, by, bz, color);
      _meshVertex(cx, cy, cz, color);
    }
    double d(double px, double py, double qx, double qy) => (px - qx) * (px - qx) + (py - qy) * (py - qy);
    final longest = math.max(d(ax, ay, bx, by), math.max(d(bx, by, cx, cy), d(cx, cy, ax, ay)));
    if (longest > piece * piece && depth < 7) {
      final abx = (ax + bx) / 2, aby = (ay + by) / 2, abz = (az + bz) / 2;
      final bcx = (bx + cx) / 2, bcy = (by + cy) / 2, bcz = (bz + cz) / 2;
      final cax = (cx + ax) / 2, cay = (cy + ay) / 2, caz = (cz + az) / 2;
      tri(ax, ay, az, abx, aby, abz, cax, cay, caz, color, depth + 1);
      tri(abx, aby, abz, bx, by, bz, bcx, bcy, bcz, color, depth + 1);
      tri(cax, cay, caz, bcx, bcy, bcz, cx, cy, cz, color, depth + 1);
      tri(abx, aby, abz, bcx, bcy, bcz, cax, cay, caz, color, depth + 1);
      return;
    }
    _item([ax, ay, az, bx, by, bz, cx, cy, cz], color, 0, 0, (ax + bx + cx) / 3, (ay + by + cy) / 3);
  }

  DistrictVolumes build() => DistrictVolumes(Float32List.fromList(_pts), Uint8List.fromList(_counts), Int32List.fromList(_colors),
      Float32List.fromList(_normals), Float32List.fromList(_keys), Float32List.fromList(_bounds), Int32List.fromList(_ranges),
      Float32List.fromList(_mesh));
}

class DistrictTerrain {
  DistrictTerrain(this.step, this.extent, this.side, this.heights, this.measured);
  final double step, extent;
  final int side;
  final Float64List heights;
  final int measured;

  double elevation(double px, double py) {
    final x = (px + extent) / step, y = (py + extent) / step;
    if (!(x >= 0 && y >= 0 && x < side - 1 && y < side - 1)) return 0;
    final a = x.toInt(), b = y.toInt();
    final j = b * side + a;
    final k = x - a, l = y - b;
    double lerp(double p, double q, double f) => p + (q - p) * f;
    return lerp(lerp(heights[j], heights[j + 1], k), lerp(heights[j + side], heights[j + side + 1], k), l);
  }
}

/// A polyline or ring with its bounds, for tile culling.
class DistrictLine {
  DistrictLine(this.xy, this.bounds);
  final Float64List xy;
  final Rect bounds;
}

class DistrictSource {
  DistrictSource(this.volumes, this.roads, this.areas, this.footprints, this.dashes, this.relief, this.terrain, this.route);

  /// The extruded city plus the Umeda Sky Building.
  final DistrictVolumes volumes;

  /// Street classes 0...7.
  final List<List<DistrictLine>> roads;

  /// 0: parks, 1: water.
  final List<List<DistrictLine>> areas;

  /// Flat building footprints by kind 0...2.
  final List<List<DistrictLine>> footprints;

  /// Pre-dashed strokes: 0 lane marks (classes 3...5), 1 rail (class 6), 2 major centre line (class 7).
  final List<List<DistrictLine>> dashes;

  /// Terrain shade cells by tone 0...7: x, y origins.
  final List<Float64List> relief;
  final DistrictTerrain terrain;

  /// The walk, reversed and with rounded turns, x0 y0 x1 y1 ...
  final Float64List route;
}

const _umedaRoof = 173.0;

Rect _boundsOf(Float64List xy) {
  var l = double.infinity, t = double.infinity, r = -double.infinity, b = -double.infinity;
  for (var i = 0; i + 1 < xy.length; i += 2) {
    l = math.min(l, xy[i]);
    r = math.max(r, xy[i]);
    t = math.min(t, xy[i + 1]);
    b = math.max(b, xy[i + 1]);
  }
  return Rect.fromLTRB(l, t, r, b);
}

int _argb(int rgb, [double gain = 1]) {
  int ch(int shift) => math.min(((rgb >> shift) & 0xFF) * gain, 255.0).round();
  return 0xFF000000 | (ch(16) << 16) | (ch(8) << 8) | ch(0);
}

/// DistrictGeography.triangulate: ear clipping over the ring.
Int32List districtTriangulate(List<double> xs, List<double> ys) {
  final n = xs.length;
  double cross(int a, int b, int c) => (xs[b] - xs[a]) * (ys[c] - ys[a]) - (ys[b] - ys[a]) * (xs[c] - xs[a]);
  var hull = List<int>.generate(n, (i) => i);
  var area = 0.0;
  for (var i = 0; i < n; i++) {
    final j = (i + 1) % n;
    area += xs[i] * ys[j] - ys[i] * xs[j];
  }
  if (area < 0) hull = hull.reversed.toList();
  final result = <int>[];
  while (hull.length > 3) {
    var cut = false;
    for (var i = 0; i < hull.length; i++) {
      final a = hull[(i - 1 + hull.length) % hull.length];
      final b = hull[i], c = hull[(i + 1) % hull.length];
      final turn = cross(a, b, c);
      if (turn.abs() < 0.00001) {
        hull.removeAt(i);
        cut = true;
        break;
      }
      if (!(turn > 0)) continue;
      final blocked = hull.any((d) => d != a && d != b && d != c && cross(a, b, d) > 0.001 && cross(b, c, d) > 0.001 && cross(c, a, d) > 0.001);
      if (blocked) continue;
      result.addAll([a, b, c]);
      hull.removeAt(i);
      cut = true;
      break;
    }
    if (!cut) break;
  }
  if (hull.length == 3) result.addAll(hull);
  return Int32List.fromList(result);
}

/// DistrictGeography.roundTurns: replace each corner with a quadratic curve of up to 7 m.
Float64List _roundTurns(List<double> pts) {
  final n = pts.length ~/ 2;
  if (n < 3) return Float64List.fromList(pts);
  final out = <double>[pts[0], pts[1]];
  for (var i = 1; i < n - 1; i++) {
    final cx = pts[2 * i], cy = pts[2 * i + 1];
    final ix = pts[2 * i - 2] - cx, iy = pts[2 * i - 1] - cy;
    final ox = pts[2 * i + 2] - cx, oy = pts[2 * i + 3] - cy;
    final a = math.sqrt(ix * ix + iy * iy), b = math.sqrt(ox * ox + oy * oy);
    final radius = math.min(7.0, math.min(a * 0.4, b * 0.4));
    if (radius < 0.15) {
      out.addAll([cx, cy]);
      continue;
    }
    final sx = cx + ix * (radius / a), sy = cy + iy * (radius / a);
    final ex = cx + ox * (radius / b), ey = cy + oy * (radius / b);
    for (var step = 0; step <= 10; step++) {
      final t = step / 10;
      final p = (1 - t) * (1 - t), q = 2 * t * (1 - t), r = t * t;
      out.addAll([sx * p + cx * q + ex * r, sy * p + cy * q + ey * r]);
    }
  }
  out.addAll([pts[2 * n - 2], pts[2 * n - 1]]);
  return Float64List.fromList(out);
}

/// CoreGraphics dashing of a polyline (phase 0): the "on" pieces as separate polylines.
List<Float64List> _dashPolyline(Float64List xy, double on, double off) {
  final out = <Float64List>[];
  final period = on + off;
  var d = 0.0; // distance into the pattern
  var cur = <double>[];
  var drawing = true;
  for (var i = 0; i + 3 < xy.length; i += 2) {
    var ax = xy[i], ay = xy[i + 1];
    final bx = xy[i + 2], by = xy[i + 3];
    var len = math.sqrt((bx - ax) * (bx - ax) + (by - ay) * (by - ay));
    if (len <= 0) continue;
    final ux = (bx - ax) / len, uy = (by - ay) / len;
    while (len > 0) {
      final left = (drawing ? on : period) - d;
      if (drawing && cur.isEmpty) cur.addAll([ax, ay]);
      if (left >= len) {
        d += len;
        ax = bx;
        ay = by;
        if (drawing) cur.addAll([ax, ay]);
        len = 0;
      } else {
        ax += ux * left;
        ay += uy * left;
        len -= left;
        d += left;
        if (drawing) {
          cur.addAll([ax, ay]);
          if (cur.length >= 4) out.add(Float64List.fromList(cur));
          cur = <double>[];
          drawing = false;
        } else {
          d = 0;
          drawing = true;
        }
      }
    }
  }
  if (drawing && cur.length >= 4) out.add(Float64List.fromList(cur));
  return out;
}

/// Decodes the JSON survey into plain data. Runs in a background isolate.
DistrictSource decodeDistrict(Uint8List bytes) {
  final j = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
  List<double> flat(List<dynamic> raw) {
    final out = <double>[];
    for (final p in raw) {
      final q = p as List<dynamic>;
      if (q.length == 2) out.addAll([(q[0] as num).toDouble(), (q[1] as num).toDouble()]);
    }
    return out;
  }

  final t = j['terrain'] as Map<String, dynamic>;
  final terrain = DistrictTerrain(
    (t['step'] as num).toDouble(),
    (t['extent'] as num).toDouble(),
    (t['side'] as num).toInt(),
    Float64List.fromList([for (final h in t['heights'] as List<dynamic>) (h as num).toDouble()]),
    (t['measured'] as num).toInt(),
  );

  const caps = [0x4C5563, 0x485565, 0x536474];
  const walls = [0x384351, 0x3B4959, 0x435160];
  final volumes = DistrictVolumeBuilder();
  final footprints = [<DistrictLine>[], <DistrictLine>[], <DistrictLine>[]];
  final parts = <_Footprint>[];
  for (final raw in j['buildings'] as List<dynamic>) {
    final b = raw as Map<String, dynamic>;
    final kind = (b['k'] as num).toInt();
    final pts = flat(b['p'] as List<dynamic>);
    final xs = <double>[], ys = <double>[];
    for (var i = 0; i + 1 < pts.length; i += 2) {
      if (xs.isNotEmpty && xs.last == pts[i] && ys.last == pts[i + 1]) continue;
      xs.add(pts[i]);
      ys.add(pts[i + 1]);
    }
    if (xs.length < 3 || kind < 0 || kind > 2) continue;
    final xy = Float64List(xs.length * 2);
    for (var i = 0; i < xs.length; i++) {
      xy[2 * i] = xs[i];
      xy[2 * i + 1] = ys[i];
    }
    final ground = terrain.elevation(xs[0], ys[0]);
    final part = _Footprint(xs, ys, xy, _boundsOf(xy), kind, ground + (b['b'] as num).toDouble(), ground + (b['z'] as num).toDouble());
    parts.add(part);
    footprints[kind].add(DistrictLine(xy, part.bounds));
  }
  _hideNestedParts(parts);
  for (final f in parts) {
    if (f.hidden) continue;
    final xs = f.xs, ys = f.ys, kind = f.kind, roof = f.roof, wallFloor = f.wallFloor;
    var area = 0.0;
    for (var i = 0; i < xs.length; i++) {
      final k = (i + 1) % xs.length;
      area += xs[i] * ys[k] - ys[i] * xs[k];
    }
    final sign = area > 0 ? 1.0 : -1.0;
    volumes.begin();
    if (wallFloor < roof) {
      for (var i = 0; i < xs.length; i++) {
        final k = (i + 1) % xs.length;
        final ex = xs[k] - xs[i], ey = ys[k] - ys[i];
        final len = math.sqrt(ex * ex + ey * ey);
        if (len <= 0) continue;
        final color = _argb(walls[kind], 0.83 + 0.16 * math.cos(math.atan2(ey, ex) - 0.4));
        // Outward normal: (e.y, -e.x) for a ring that winds counter-clockwise in a y-up frame.
        volumes.wall(xs[i], ys[i], xs[k], ys[k], wallFloor, roof, wallFloor, roof, color, sign * ey / len, -sign * ex / len);
      }
    }
    final ids = districtTriangulate(xs, ys);
    final cap = _argb(caps[kind]);
    for (var t = 0; t + 2 < ids.length; t += 3) {
      volumes.tri(xs[ids[t]], ys[ids[t]], roof, xs[ids[t + 1]], ys[ids[t + 1]], roof, xs[ids[t + 2]], ys[ids[t + 2]], roof, cap);
    }
    volumes.end(f.bounds);
  }
  _umeda(volumes);

  final roads = List.generate(8, (_) => <DistrictLine>[]);
  for (final raw in j['roads'] as List<dynamic>) {
    final f = raw as Map<String, dynamic>;
    final k = (f['k'] as num).toInt();
    if (k < 0 || k >= 8) continue;
    final xy = Float64List.fromList(flat(f['p'] as List<dynamic>));
    if (xy.length < 4) continue;
    roads[k].add(DistrictLine(xy, _boundsOf(xy)));
  }
  final areas = [<DistrictLine>[], <DistrictLine>[]];
  for (final raw in j['areas'] as List<dynamic>) {
    final f = raw as Map<String, dynamic>;
    final k = (f['k'] as num).toInt();
    if (k < 0 || k >= 2) continue;
    final xy = Float64List.fromList(flat(f['p'] as List<dynamic>));
    if (xy.length < 4) continue;
    areas[k].add(DistrictLine(xy, _boundsOf(xy)));
  }

  final dashes = [<DistrictLine>[], <DistrictLine>[], <DistrictLine>[]];
  void dash(int into, List<DistrictLine> lines, double on, double off) {
    for (final l in lines) {
      for (final d in _dashPolyline(l.xy, on, off)) {
        dashes[into].add(DistrictLine(d, _boundsOf(d)));
      }
    }
  }

  for (var k = 3; k < 6; k++) {
    dash(0, roads[k], 3.6, 6.2);
  }
  dash(1, roads[6], 2.5, 4);
  dash(2, roads[7], 5.5, 6.0);

  final relief = List.generate(8, (_) => <double>[]);
  if (terrain.heights.length == terrain.side * terrain.side && terrain.measured > 0) {
    for (var i = 0; i < terrain.heights.length; i++) {
      final tone = ((terrain.heights[i] + 9) / 5).floor().clamp(0, 7);
      relief[tone].addAll([(i % terrain.side) * terrain.step - terrain.extent, (i ~/ terrain.side) * terrain.step - terrain.extent]);
    }
  }

  final routePts = flat(j['route'] as List<dynamic>);
  final reversed = <double>[];
  for (var i = routePts.length - 2; i >= 0; i -= 2) {
    reversed.addAll([routePts[i], routePts[i + 1]]);
  }

  return DistrictSource(volumes.build(), roads, areas, footprints, dashes, [for (final r in relief) Float64List.fromList(r)], terrain, _roundTurns(reversed));
}

class _Footprint {
  _Footprint(this.xs, this.ys, this.xy, this.bounds, this.kind, this.floor, this.roof) : wallFloor = floor;
  final List<double> xs, ys;
  final Float64List xy;
  final Rect bounds;
  final int kind;
  final double floor, roof;

  /// Where its walls start: raised to the roof of a part it stands inside.
  double wallFloor;

  /// Wholly inside another part and no taller: never seen, even with the Mac's depth buffer.
  bool hidden = false;

  /// Place in the tallest-first order.
  int rank = 0;

  /// [x, y] is inside the ring or within 5 cm of its edge.
  bool covers(double x, double y) {
    var inside = false;
    final n = xs.length;
    for (var i = 0, j = n - 1; i < n; j = i++) {
      final xi = xs[i], yi = ys[i], xj = xs[j], yj = ys[j];
      if ((yi > y) != (yj > y) && x < (xj - xi) * (y - yi) / (yj - yi) + xi) inside = !inside;
      final dx = xj - xi, dy = yj - yi;
      final len2 = dx * dx + dy * dy;
      final t = len2 == 0 ? 0.0 : (((x - xi) * dx + (y - yi) * dy) / len2).clamp(0.0, 1.0);
      final px = xi + dx * t - x, py = yi + dy * t - y;
      if (px * px + py * py < 0.0025) return true;
    }
    return inside;
  }
}

/// OpenStreetMap maps building parts inside their outline. Painter's order cannot hide a part's
/// walls behind the roof of the volume around it, so drop parts that are wholly inside another
/// and no taller, and start a taller part's walls at that roof: what the Mac's depth buffer shows.
void _hideNestedParts(List<_Footprint> parts) {
  // A grid over the footprints' bounds finds the candidates.
  const cell = 40.0;
  final grid = <int, List<int>>{};
  int key(int i, int j) => (i + 4096) * 8192 + (j + 4096);
  for (var k = 0; k < parts.length; k++) {
    final r = parts[k].bounds;
    for (var i = (r.left / cell).floor(); i <= (r.right / cell).floor(); i++) {
      for (var j = (r.top / cell).floor(); j <= (r.bottom / cell).floor(); j++) {
        (grid[key(i, j)] ??= []).add(k);
      }
    }
  }
  List<_Footprint> around(_Footprint inner) {
    final r = inner.bounds;
    final out = <_Footprint>[];
    for (final k in grid[key((r.left / cell).floor(), (r.top / cell).floor())] ?? const <int>[]) {
      final outer = parts[k];
      if (identical(outer, inner)) continue;
      final o = outer.bounds;
      if (o.left > r.left + 0.05 || o.top > r.top + 0.05 || o.right < r.right - 0.05 || o.bottom < r.bottom - 0.05) continue;
      if (outer.floor > inner.floor + 0.5 || outer.roof <= inner.floor) continue;
      var all = true;
      for (var q = 0; q < inner.xs.length && all; q++) {
        all = outer.covers(inner.xs[q], inner.ys[q]);
      }
      if (all) out.add(outer);
    }
    return out;
  }

  // Tallest first, so a part is only hidden inside one that is still drawn. Of two parts with the
  // same footprint and roof, the earlier one stays.
  final order = List<int>.generate(parts.length, (i) => i)..sort((a, b) {
      final c = parts[b].roof.compareTo(parts[a].roof);
      return c != 0 ? c : a.compareTo(b);
    });
  for (var i = 0; i < order.length; i++) {
    parts[order[i]].rank = i;
  }
  final containers = <_Footprint, List<_Footprint>>{};
  for (final k in order) {
    final inner = parts[k];
    final outers = containers[inner] = around(inner);
    for (final outer in outers) {
      if (!outer.hidden && outer.roof >= inner.roof - 0.01 && outer.rank < inner.rank) {
        inner.hidden = true;
        break;
      }
    }
  }
  // A taller part standing in a drawn one: its walls start at that roof.
  for (final inner in parts) {
    if (inner.hidden) continue;
    for (final outer in containers[inner]!) {
      if (!outer.hidden && outer.roof < inner.roof) inner.wallFloor = math.max(inner.wallFloor, outer.roof);
    }
  }
}

// MARK: - The Umeda Sky Building (DistrictRelief.Mesh.umeda)

void _umeda(DistrictVolumeBuilder v) {
  const windowColors = [0x698CA0, 0x749AAD, 0x557D99, 0xADB18F, 0x566F81, 0xA49874];
  v.begin();

  void prism(Rect r, double base, double top, int color, int cap, double bevel) {
    final b = math.min(bevel, math.min(r.width * 0.33, r.height * 0.33));
    final fp = b > 0
        ? [
            Offset(r.left + b, r.top), Offset(r.right - b, r.top), Offset(r.right, r.top + b), Offset(r.right, r.bottom - b),
            Offset(r.right - b, r.bottom), Offset(r.left + b, r.bottom), Offset(r.left, r.bottom - b), Offset(r.left, r.top + b),
          ]
        : [Offset(r.left, r.top), Offset(r.right, r.top), Offset(r.right, r.bottom), Offset(r.left, r.bottom)];
    // This ring winds counter-clockwise in a y-up frame: edge e's outward normal is (e.y, -e.x).
    for (var i = 0; i < fp.length; i++) {
      final a = fp[i], c = fp[(i + 1) % fp.length];
      final e = c - a;
      final lit = 0.86 + 0.18 * math.cos(math.atan2(e.dy, e.dx) - 0.65);
      v.wall(a.dx, a.dy, c.dx, c.dy, base, top, base, top, _argb(color, lit), e.dy / e.distance, -e.dx / e.distance);
    }
    for (var i = 1; i + 1 < fp.length; i++) {
      v.tri(fp[0].dx, fp[0].dy, top, fp[i].dx, fp[i].dy, top, fp[i + 1].dx, fp[i + 1].dy, top, _argb(cap));
    }
  }

  void windows(Rect r, double z, double top, double spacing, int shift) {
    final levels = math.max(0, math.min(39, ((top - z) / spacing).floor()));
    final columns = math.max(2, math.min(7, (r.width / 5).floor()));
    final pitch = (r.width - 7) / columns;
    for (var floor = 0; floor < levels; floor++) {
      for (var i = 0; i < columns; i++) {
        final x = r.left + 3.5 + i * pitch;
        final y = r.bottom + 0.42;
        final h = z + floor * spacing + 0.6;
        final w = math.max(1.0, pitch * 0.73);
        final c = _argb(windowColors[(shift + floor * 5 + i * 3) % windowColors.length], 1.14);
        final t = h + 2.5;
        v.wall(x, y, x + w, y, h, t, h, t, c, 0, 1, bias: 1);
        final xx = r.right + 0.47;
        final yy = r.top + 3 + i * (r.height - 6) / columns;
        v.wall(xx, yy, xx, yy + w, h, t, h, t, c, 1, 0, bias: 1);
      }
    }
  }

  void ring(double qx, double qy, double inner, double outer, double bottom, double top) {
    const count = 48;
    for (var i = 0; i < count; i++) {
      final a0 = i * 2 * math.pi / count, a1 = (i + 1) * 2 * math.pi / count, mid = (a0 + a1) / 2;
      final ax = qx + math.cos(a0) * outer, ay = qy + math.sin(a0) * outer;
      final bx = qx + math.cos(a1) * outer, by = qy + math.sin(a1) * outer;
      final cx = qx + math.cos(a1) * inner, cy = qy + math.sin(a1) * inner;
      final dx = qx + math.cos(a0) * inner, dy = qy + math.sin(a0) * inner;
      final topInk = _argb(0xB6C9D3);
      v.tri(ax, ay, top, bx, by, top, cx, cy, top, topInk);
      v.tri(ax, ay, top, cx, cy, top, dx, dy, top, topInk);
      v.wall(ax, ay, bx, by, bottom, top, bottom, top, _argb(0x7694A8), math.cos(mid), math.sin(mid));
      v.wall(dx, dy, cx, cy, bottom, top, bottom, top, _argb(0x5D7589), -math.cos(mid), -math.sin(mid));
      // The underside (0x65778D) faces down, away from every camera pitch.
    }
  }

  void ramp(Offset a, Offset b, double low, double high, double halfWidth) {
    final d = b - a;
    final n = Offset(-d.dy, d.dx) * (halfWidth / d.distance);
    final p = a + n, q = b + n, r = b - n, s = a - n;
    final nl = n / n.distance;
    const drop = 3.4;
    final deck = _argb(0xA1BFCB);
    v.tri(p.dx, p.dy, low, q.dx, q.dy, high, r.dx, r.dy, high, deck);
    v.tri(p.dx, p.dy, low, r.dx, r.dy, high, s.dx, s.dy, low, deck);
    v.wall(p.dx, p.dy, q.dx, q.dy, low - drop, low, high - drop, high, _argb(0x7695AA), nl.dx, nl.dy);
    v.wall(s.dx, s.dy, r.dx, r.dy, low - drop, low, high - drop, high, _argb(0x627C92), -nl.dx, -nl.dy);
  }

  prism(const Rect.fromLTWH(-57, -47, 114, 94), 0, 4, 0x4C5462, 0x3A4D53, 8);
  for (final i in const [-1.0, 1.0]) {
    final tower = Rect.fromLTWH(i * 38 - 19, -22, 38, 51);
    prism(tower.inflate(2), 4, 16, 0x58677B, 0x71869A, 3);
    prism(tower, 16, 151, 0x526D88, 0x8194A5, 3);
    windows(tower, 17, 151, 3.6, i < 0 ? 1 : 4);
    for (final x in [tower.left + 6, tower.right - 8]) {
      prism(Rect.fromLTWH(x, tower.bottom - 0.3, 1.5, 1.5), 18, 151, 0x8399AD, 0xB5C3CB, 0);
    }
    prism(Rect.fromLTWH(i * 39 - 22, -26, 44, 58), 151, 159, 0x8297A8, 0xA6B5BE, 4);
  }
  ring(0, 3, 21, 43, 153, _umedaRoof - 1.5);
  ring(0, 3, 41.8, 43, 171.5, _umedaRoof);
  for (final offset in const [-5.0, 5.0]) {
    ramp(Offset(-29, offset + 7), Offset(8, offset - 9), 134, 157, 2.2);
  }
  v.end(const Rect.fromLTWH(-88, -88, 176, 176));
}

// MARK: - The geography on the UI thread

class DistrictLocation {
  const DistrictLocation(this.point, this.title, [this.elevation = 0]);
  final Offset point;
  final String title;
  final double elevation;
}

class DistrictGeography {
  DistrictGeography._(this.source, this.route, this.routeDistance) : terrain = source.terrain;

  static const umedaRoof = _umedaRoof;
  static const basemapExtent = 1380.0;

  /// Local metres relative to Umeda Sky Building, from the embedded OpenStreetMap survey.
  static const umedaLandmarks = [
    DistrictLocation(Offset.zero, 'Umeda Sky Building', _umedaRoof),
    DistrictLocation(Offset(51, -84), 'Hanano Garden'),
    DistrictLocation(Offset(36, 86), 'Chuu Shizen no Mori'),
    DistrictLocation(Offset(84, 81), 'Takimi Koji Alley'),
    DistrictLocation(Offset(289, -6), 'Umekita Park'),
  ];

  final DistrictSource source;
  final DistrictTerrain terrain;
  final List<Offset> route;
  final List<double> routeDistance;
  late final DistrictBasemap basemap = DistrictBasemap(source);
  late final DistrictRelief relief = DistrictRelief(source.volumes);

  double get length => routeDistance.isEmpty ? 0 : routeDistance.last;

  factory DistrictGeography.from(DistrictSource source) {
    final route = <Offset>[for (var i = 0; i + 1 < source.route.length; i += 2) Offset(source.route[i], source.route[i + 1])];
    final length = <double>[0];
    for (var i = 1; i < route.length; i++) {
      length.add(length.last + (route[i] - route[i - 1]).distance);
    }
    return DistrictGeography._(source, route, length);
  }

  /// Lists the survey's OpenStreetMap (ODbL) and GSI Japan terms with the app's licenses.
  static void registerLicense() {
    LicenseRegistry.addLicense(() async* {
      final notice = await rootBundle.loadString('assets/district/District-data-NOTICE.txt');
      yield LicenseEntryWithLineBreaks(const ['Japan Map: OpenStreetMap and GSI Japan data'], notice);
    });
  }

  // Loading: once per process, decoded off the UI thread.
  static DistrictGeography? _osaka;
  static bool _loading = false;
  static int _attempts = 0;

  /// The Osaka survey, or null while it loads (a repaint follows when it is ready).
  static DistrictGeography? get osaka {
    if (_osaka == null && !_loading && _attempts < 3) _load();
    return _osaka;
  }

  /// For tests: decode synchronously.
  @visibleForTesting
  static void installForTest(DistrictGeography g) => _osaka = g;

  @visibleForTesting
  static void resetForTest() {
    _osaka = null;
    _attempts = 0;
  }

  static Future<void> _load() async {
    _loading = true;
    _attempts++;
    try {
      final data = await rootBundle.load('assets/district/District-osaka.json');
      final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      final source = await Isolate.run(() => decodeDistrict(bytes));
      _osaka = DistrictGeography.from(source);
      GlyphSampler.revision.value++; // repaints every Mac style stage
    } catch (e) {
      debugPrint('Japan Map: could not load the Osaka survey: $e');
    } finally {
      _loading = false;
    }
  }

  int _routeIndex(double distance) => math.max(0, math.min(route.length - 2, _lastIndex(routeDistance, distance)));

  static int _lastIndex(List<double> a, double t) {
    var lo = 0, hi = a.length;
    while (lo < hi) {
      final m = (lo + hi) >> 1;
      if (a[m] <= t) {
        lo = m + 1;
      } else {
        hi = m;
      }
    }
    return lo - 1;
  }

  /// The walker at [progress] laps of the loop.
  Offset position(double progress) {
    if (route.length < 2 || length <= 0) return Offset.zero;
    final offset = progress - progress.floorToDouble();
    return _positionAt(offset * length);
  }

  Offset _positionAt(double distance) {
    final i = _routeIndex(distance);
    final span = math.max(0.001, routeDistance[i + 1] - routeDistance[i]);
    return route[i] + (route[i + 1] - route[i]) * ((distance - routeDistance[i]) / span);
  }

  /// Exactly the visible leg between two points on the surveyed street loop.
  Path trail(double lower, double upper) {
    final result = Path();
    if (route.length < 2 || length <= 0 || upper <= lower) return result;
    final end = math.min(upper, lower + 1);
    final s = position(lower);
    result.moveTo(s.dx, s.dy);
    for (var lap = lower.floor(); lap <= end.floor(); lap++) {
      final begin = math.max(0.0, lower - lap) * length;
      final finish = math.min(1.0, end - lap) * length;
      if (finish <= begin) continue;
      final first = _routeIndex(begin) + 1;
      final last = _routeIndex(finish);
      for (var i = first; i <= last; i++) {
        result.lineTo(route[i].dx, route[i].dy);
      }
      final f = _positionAt(finish);
      result.lineTo(f.dx, f.dy);
    }
    return result;
  }
}

// MARK: - Camera (DistrictCamera)

class DistrictFraming {
  const DistrictFraming(this.center, this.zoom, this.heading, this.pitch);
  final Offset center;
  final double zoom, heading, pitch;
}

class DistrictCamera {
  DistrictCamera._(this.center, this.zoom, this.angle, this.pitch, this.size)
      : altitudeScale = math.sqrt(math.max(0, 1 - pitch * pitch)),
        cosA = math.cos(angle),
        sinA = math.sin(angle);

  final Offset center;
  final double zoom, angle, pitch, altitudeScale, cosA, sinA;
  final Size size;
  late final Rect visible = _visible();

  factory DistrictCamera(double progress, DistrictGeography area, Size size, DistrictFraming? framing) {
    final angle = framing?.heading ?? 0.34;
    final pitch = framing?.pitch ?? 0.82;
    final w = math.sqrt(math.max(0, 1 - pitch * pitch));
    final distance = math.max(1.0, area.length);
    // Average a spatial window around the traveller: the camera leads by 11 m and eases around
    // corners across the whole window, independent of frame rate.
    const weights = [1.0, 4, 6, 4, 1];
    var focus = Offset.zero;
    for (var k = 0; k < weights.length; k++) {
      final offset = (k - 2) * 21.0 + 11;
      focus += area.position(progress + offset / distance) * (weights[k] / 16);
    }
    final ground = framing?.center ?? focus;
    final nearLandmark = 1 - smoothstep(65, 235, ground.distance);
    final vertical = -DistrictGeography.umedaRoof * w * 0.22 * nearLandmark;
    // projection⁻¹ applied to (0, vertical): undo the pitch, then the heading.
    final c = math.cos(angle), s = math.sin(angle);
    final lift = Offset(vertical / pitch * s, vertical / pitch * c);
    final streetScale = math.max(size.width / 730, size.height / 640);
    final zoom = (framing?.zoom ?? streetScale) * (1 - 0.12 * nearLandmark);
    return DistrictCamera._(ground + lift, zoom, angle, pitch, size);
  }

  /// World (ground) point to screen.
  Offset apply(Offset q) {
    final dx = q.dx - center.dx, dy = q.dy - center.dy;
    return Offset(size.width / 2 + zoom * (cosA * dx - sinA * dy), size.height / 2 + zoom * pitch * (sinA * dx + cosA * dy));
  }

  Offset invert(Offset p) {
    final x = (p.dx - size.width / 2) / zoom, y = (p.dy - size.height / 2) / (zoom * pitch);
    return Offset(center.dx + cosA * x + sinA * y, center.dy - sinA * x + cosA * y);
  }

  /// The world-to-screen transform as a column-major 4x4 matrix.
  Float64List get matrix {
    final m00 = zoom * cosA, m01 = -zoom * sinA, m10 = zoom * pitch * sinA, m11 = zoom * pitch * cosA;
    final tx = size.width / 2 - (m00 * center.dx + m01 * center.dy);
    final ty = size.height / 2 - (m10 * center.dx + m11 * center.dy);
    return Float64List.fromList([m00, m10, 0, 0, m01, m11, 0, 0, 0, 0, 1, 0, tx, ty, 0, 1]);
  }

  Rect _visible() {
    final pts = [invert(Offset.zero), invert(Offset(size.width, 0)), invert(Offset(0, size.height)), invert(Offset(size.width, size.height))];
    var r = Rect.fromPoints(pts[0], pts[1]);
    for (final p in pts.skip(2)) {
      r = r.expandToInclude(Rect.fromPoints(p, p));
    }
    return r;
  }
}

// MARK: - Basemap tiles (DistrictGeography.renderBasemap)

class DistrictBasemap {
  DistrictBasemap(this.source) {
    // The tree canopies: the Mac's LCG, scattered across the whole basemap, clipped to parks.
    var seed = 0x5EED1234;
    double next() {
      seed = seed * 6364136223846793005 + 1442695040888963407;
      return ((seed >>> 11) & 0x1FFFFFFF) / 0x20000000;
    }

    const e = DistrictGeography.basemapExtent;
    for (var i = 0; i < 520; i++) {
      final x = -e + next() * 2 * e, y = -e + next() * 2 * e;
      final r = 2.4 + next() * 5.6;
      final light = next() > 0.55;
      _trees.add((Offset(x, y), r, light));
    }
  }

  final DistrictSource source;
  final _trees = <(Offset, double, bool)>[];

  static const tiles = 8;
  static const tileSpan = 2 * DistrictGeography.basemapExtent / tiles;

  /// Pixels of margin around each tile so neighbours sample cleanly at the seams.
  static const pad = 2;

  final LinkedHashMap<int, ui.Image> _cache = LinkedHashMap();
  final Set<int> _pending = {};
  int _used = 0;
  /// Tile memory: about 26 full-resolution tiles on phones, 40 on desktops (the Mac keeps all 64).
  static final _budget = switch (defaultTargetPlatform) {
    TargetPlatform.android || TargetPlatform.iOS => 64 * 1024 * 1024,
    _ => 96 * 1024 * 1024,
  };
  ui.Image? _overview;
  bool _overviewPending = false;

  /// Tile sizes: the Mac's own 2.23 px per metre, and two lighter ones for zoomed-out views.
  static const levels = [768, 576, 384];
  static int _bytes(int px) => (px + 2 * pad) * (px + 2 * pad) * 4;

  /// Tiles the last frame showed, and their size, for tests.
  int lastVisible = 0, lastLevel = 0;

  static int _key(int lod, int i, int j) => (lod << 16) | (i << 8) | j;

  Rect tileRect(int i, int j) => Rect.fromLTWH(-DistrictGeography.basemapExtent + i * tileSpan, -DistrictGeography.basemapExtent + j * tileSpan, tileSpan, tileSpan);

  /// Draws the basemap under [camera], sampled bilinearly as the Mac draws its one 6144 px image.
  /// Tiles keep the Mac's resolution wherever the screen ([pixelsPerMeter] device pixels a metre)
  /// can show it; a lighter level stands in only when the screen cannot, or when the visible tiles
  /// would not fit in memory.
  void draw(Canvas canvas, DistrictCamera camera, double pixelsPerMeter) {
    const e = DistrictGeography.basemapExtent;
    canvas.save();
    canvas.transform(camera.matrix);
    final v = camera.visible;
    final i0 = ((v.left + e) / tileSpan).floor().clamp(0, tiles - 1), i1 = ((v.right + e) / tileSpan).floor().clamp(0, tiles - 1);
    final j0 = ((v.top + e) / tileSpan).floor().clamp(0, tiles - 1), j1 = ((v.bottom + e) / tileSpan).floor().clamp(0, tiles - 1);
    var visible = 0;
    for (var i = i0; i <= i1; i++) {
      for (var j = j0; j <= j1; j++) {
        if (tileRect(i, j).overlaps(v)) visible++;
      }
    }
    var lod = 0;
    while (lod < levels.length - 1 && (levels[lod + 1] >= pixelsPerMeter * tileSpan || visible * _bytes(levels[lod]) > _budget * 0.8)) {
      lod++;
    }
    lastVisible = visible;
    lastLevel = levels[lod];
    final px = levels[lod];
    final paint = Paint()..filterQuality = FilterQuality.low;
    final wanted = <int>{};
    final ready = <(ui.Image, Rect)>[];
    var missing = false;
    for (var i = i0; i <= i1; i++) {
      for (var j = j0; j <= j1; j++) {
        final r = tileRect(i, j);
        if (!r.overlaps(v)) continue;
        final key = _key(lod, i, j);
        wanted.add(key);
        var image = _cache.remove(key);
        if (image != null) {
          _cache[key] = image; // most recent last
        } else {
          for (var other = 0; image == null && other < levels.length; other++) {
            image = _cache[_key(other, i, j)];
          }
          _request(lod, i, j, px);
        }
        if (image == null) {
          missing = true;
        } else {
          ready.add((image, r));
        }
      }
    }
    // The whole-map overview stands in only while a visible tile is still rendering.
    final overview = _overview;
    if (overview == null) _renderOverview();
    if (missing && overview != null) {
      canvas.drawImageRect(overview, Rect.fromLTWH(0, 0, overview.width.toDouble(), overview.height.toDouble()), const Rect.fromLTWH(-e, -e, 2 * e, 2 * e),
          paint);
    }
    final p = pad.toDouble();
    for (final (image, r) in ready) {
      canvas.drawImageRect(image, Rect.fromLTWH(p, p, image.width - 2 * p, image.height - 2 * p), r, paint);
    }
    canvas.restore();
    _evict(wanted);
  }

  void _evict(Set<int> keep) {
    while (_used > _budget && _cache.isNotEmpty) {
      final victim = _cache.keys.firstWhere((k) => !keep.contains(k), orElse: () => -1);
      if (victim < 0) break;
      final image = _cache.remove(victim)!;
      _used -= image.width * image.height * 4;
      image.dispose();
    }
  }

  void _request(int lod, int i, int j, int px) {
    final key = _key(lod, i, j);
    if (_pending.length >= 3 || !_pending.add(key)) return;
    final r = tileRect(i, j);
    final scale = px / tileSpan;
    final world = r.inflate(pad / scale);
    final picture = record(world, scale);
    final size = px + 2 * pad;
    picture.toImage(size, size).then((image) {
      picture.dispose();
      _pending.remove(key);
      _cache[key] = image;
      _used += image.width * image.height * 4;
      GlyphSampler.revision.value++;
    }, onError: (Object _) {
      picture.dispose();
      _pending.remove(key);
    });
  }

  void _renderOverview() {
    if (_overviewPending) return;
    _overviewPending = true;
    const e = DistrictGeography.basemapExtent;
    const px = 1024;
    final picture = record(const Rect.fromLTWH(-e, -e, 2 * e, 2 * e), px / (2 * e));
    picture.toImage(px, px).then((image) {
      picture.dispose();
      _overview = image;
      GlyphSampler.revision.value++;
    }, onError: (Object _) {
      picture.dispose();
    });
  }

  /// The Mac builds its basemap inks with `CGColor(red:green:blue:alpha:)`, which is Generic RGB
  /// (gamma 1.8), and draws them into an sRGB bitmap. These are those inks as they land in sRGB.
  static const _genericRGB = {
    0x202834: 0x2A3544,
    0x9AB9D8: 0xAAC6E0,
    0x27423A: 0x33534B,
    0x537A62: 0x658B75,
    0x406B4F: 0x507D62,
    0x1E342C: 0x27433A,
    0x173B52: 0x1C4C65,
    0x4E87A2: 0x5F99B2,
    0x93C6DC: 0xA3D0E3,
    0x69A8C5: 0x7AB7D0,
    0x0E1722: 0x101F2D,
    0x56697A: 0x697D8D,
    0x2E5367: 0x3B667A,
    0xD3DFEA: 0xDBE5EE,
    0x4A5967: 0x5C6C7A,
    0x3D4B5D: 0x4E5E70,
    0x455362: 0x576675,
    0x535B68: 0x666E7B,
    0x655F67: 0x78737A,
    0x73666C: 0x867A7F,
    0x0C131D: 0x0D1927,
    0x3C4A5B: 0x4C5D6E,
    0xD9E3EE: 0xE0E9F1,
    0x9C86A0: 0xAD99B0,
    0x333F50: 0x425163,
    0x374858: 0x475A6B,
    0x465669: 0x58697C,
    0x8493A6: 0x96A4B5,
    0xB4C6D8: 0xC1D1E0,
    0x4B6377: 0x5D778A,
    0xB7D3E6: 0xC3DBEB,
  };
  static const _reliefTones = [0x232E39, 0x28313D, 0x2C3541, 0x303944, 0x343D48, 0x37414B, 0x3B444F, 0x3F4852];

  static Color _c(int rgb, [double a = 1]) {
    final v = _genericRGB[rgb] ?? rgb;
    return Color.fromRGBO((v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF, a);
  }

  static Paint _stroke(Color c, double w) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..color = c;

  static Path _lines(Iterable<DistrictLine> lines, Rect r, double margin, {bool close = false}) {
    final path = Path();
    final area = r.inflate(margin);
    for (final l in lines) {
      if (!l.bounds.overlaps(area)) continue;
      path.moveTo(l.xy[0], l.xy[1]);
      for (var i = 2; i + 1 < l.xy.length; i += 2) {
        path.lineTo(l.xy[i], l.xy[i + 1]);
      }
      if (close) path.close();
    }
    return path;
  }

  /// Records the basemap over world rect [r] at [scale] pixels per metre, origin at r's corner.
  ui.Picture record(Rect r, double scale) {
    const e = DistrictGeography.basemapExtent;
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.scale(scale);
    c.translate(-r.left, -r.top);
    c.clipRect(r);
    c.drawRect(r, Paint()..color = _c(0x202834));
    for (var i = 0; i < source.relief.length; i++) {
      final cells = source.relief[i];
      if (cells.isEmpty) continue;
      final paint = Paint()..color = Color(0xFF000000 | _reliefTones[i]);
      final path = Path();
      final step = source.terrain.step;
      for (var k = 0; k + 1 < cells.length; k += 2) {
        final cell = Rect.fromLTWH(cells[k], cells[k + 1], step, step);
        if (cell.overlaps(r)) path.addRect(cell);
      }
      c.drawPath(path, paint);
    }
    // Faint metre grid under the city, like a surveyed base map.
    final grid = Path();
    for (var g = -e; g <= e; g += 86) {
      if (g >= r.left - 1 && g <= r.right + 1) {
        grid
          ..moveTo(g, -e)
          ..lineTo(g, e);
      }
      if (g >= r.top - 1 && g <= r.bottom + 1) {
        grid
          ..moveTo(-e, g)
          ..lineTo(e, g);
      }
    }
    c.drawPath(grid, _stroke(_c(0x9AB9D8, 0.055), 0.55));

    // Parks: fill, soft inner edge, scattered tree canopies.
    final parks = _lines(source.areas[0], r, 4, close: true);
    c.drawPath(parks, Paint()..color = _c(0x27423A));
    c.drawPath(parks, _stroke(_c(0x537A62, 0.72), 2.2));
    c.save();
    c.clipPath(parks);
    final lightTree = Paint()..color = _c(0x406B4F, 0.65), darkTree = Paint()..color = _c(0x1E342C, 0.72);
    for (final (q, rad, light) in _trees) {
      if (!r.inflate(rad).contains(q)) continue;
      c.drawCircle(q, rad, light ? lightTree : darkTree);
    }
    c.restore();

    // Water: shoreline, deep fill, clipped ripple lines.
    final water = _lines(source.areas[1], r, 4, close: true);
    c.drawPath(water, Paint()..color = _c(0x173B52));
    c.drawPath(water, _stroke(_c(0x4E87A2, 0.78), 2.4));
    c.save();
    c.clipPath(water);
    var row = 0;
    for (var yy = -e; yy <= e; yy += 15, row++) {
      if (yy < r.top - 6 || yy > r.bottom + 6) continue;
      final ripple = Path()..moveTo(-e, yy);
      for (var xx = -e; xx <= e; xx += 26) {
        if (xx < r.left - 30 || xx > r.right + 30) continue;
        ripple.lineTo(xx, yy + math.sin((xx + yy * 0.45) / 21.0) * 3.0);
      }
      c.drawPath(ripple, row % 3 == 0 ? _stroke(_c(0x93C6DC, 0.26), 1.3) : _stroke(_c(0x69A8C5, 0.15), 0.8));
    }
    c.restore();

    // Major road with sidewalks, casing, fill and lane dashes.
    final major = _lines(source.roads[7], r, 10);
    c.drawPath(major, _stroke(_c(0x0E1722), 16.5));
    c.drawPath(major, _stroke(_c(0x56697A, 0.85), 13.8));
    c.drawPath(major, _stroke(_c(0x2E5367), 11));
    c.drawPath(_lines(source.dashes[2], r, 2), _stroke(_c(0xD3DFEA, 0.38), 0.9));
    const widths = [1.15, 2.8, 5.4, 7.9, 10.2, 13.7];
    const inks = [0x4A5967, 0x3D4B5D, 0x455362, 0x535B68, 0x655F67, 0x73666C];
    final streets = [for (var i = 0; i < widths.length; i++) _lines(source.roads[i], r, 10)];
    for (var i = 0; i < widths.length; i++) {
      c.drawPath(streets[i], _stroke(_c(0x0C131D), widths[i] + 3.0));
    }
    for (var i = 0; i < widths.length; i++) {
      c.drawPath(streets[i], _stroke(_c(0x3C4A5B, 0.85), widths[i] + 1.35));
    }
    for (var i = 0; i < widths.length; i++) {
      c.drawPath(streets[i], _stroke(_c(inks[i]), widths[i]));
    }
    // Lane markings on the widest streets, then the rail line.
    c.drawPath(_lines(source.dashes[0], r, 2), _stroke(_c(0xD9E3EE, 0.25), 0.62));
    c.drawPath(_lines(source.dashes[1], r, 2), _stroke(_c(0x9C86A0, 0.78), 1.9));

    // Building blocks, roof edge highlights and clipped diagonal roof hatching.
    const buildingInks = [0x333F50, 0x374858, 0x465669];
    final all = Path();
    for (var k = 0; k < source.footprints.length; k++) {
      final path = _lines(source.footprints[k], r, 2, close: true);
      c.drawPath(path, Paint()..color = _c(buildingInks[k]));
      c.drawPath(path, _stroke(_c(0x8493A6, 0.68), 1.15));
      all.addPath(path, Offset.zero);
    }
    c.save();
    c.clipPath(all);
    final hatch = Path();
    for (var h = -e * 1.6; h <= e * 1.6; h += 11.5) {
      // The line from (h, -e) to (h + 2e, e) crosses r's rows between x = h + (y + e).
      if (h + (r.top + e) > r.right + 2 || h + (r.bottom + e) < r.left - 2) continue;
      hatch
        ..moveTo(h, -e)
        ..lineTo(h + e * 2, e);
    }
    c.drawPath(hatch, _stroke(_c(0xB4C6D8, 0.10), 0.7));
    c.restore();
    // Subtle district centre plate.
    final plate = RRect.fromRectAndRadius(const Rect.fromLTWH(-36, -23, 72, 46), const Radius.circular(6));
    if (plate.outerRect.overlaps(r)) {
      c.drawRRect(plate, Paint()..color = _c(0x4B6377));
      c.drawRRect(plate, _stroke(_c(0xB7D3E6, 0.55), 1.1));
    }
    return rec.endRecording();
  }
}

// MARK: - Extruded city (DistrictRelief, drawn in painter's order)

class DistrictRelief {
  DistrictRelief(this.volumes);
  final DistrictVolumes volumes;
  var _pos = Float32List(1 << 17);
  var _col = Int32List(1 << 16);

  /// Kept pieces this frame: the piece index, its depth and its projected points (8 floats).
  var _ids = Int32List(1 << 14);
  var _keys = Float64List(1 << 14);
  var _proj = Float32List(8 << 14);
  var _order = Int32List(1 << 14);
  var _bucket = Int32List(1 << 12);

  ui.Vertices? _vertices;
  List<double>? _cameraKey;

  DistrictGpu? _gpu;
  bool _gpuStarted = false;

  /// Whether the last frame came from the depth-buffered GPU pass (for tests).
  bool lastOnGpu = false;

  /// Pieces drawn in the last frame (for tests and tuning).
  int lastPieces = 0;

  void _growPieces() {
    final n = _ids.length * 2;
    _ids = Int32List(n)..setRange(0, _ids.length, _ids);
    _keys = Float64List(n)..setRange(0, _keys.length, _keys);
    _proj = Float32List(n * 8)..setRange(0, _proj.length, _proj);
  }

  /// Draws the city volumes for [cam]: through Flutter GPU against a depth buffer, as the Mac
  /// does, when it is available ([pixelRatio] device pixels a point); otherwise, and until its
  /// shaders load, as small pieces in painter's order.
  void draw(Canvas canvas, DistrictCamera cam, {double pixelRatio = 1}) {
    if (!_gpuStarted) {
      _gpuStarted = true;
      DistrictGpu.start(volumes, DistrictGpu.repaint)?.then((g) => _gpu = g);
    }
    final image = _gpu?.render(cam, pixelRatio);
    lastOnGpu = image != null;
    if (image != null) {
      canvas.drawImageRect(image, Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()), Offset.zero & cam.size,
          Paint()..filterQuality = FilterQuality.low);
      lastPieces = 0;
      return;
    }
    final key = [cam.center.dx, cam.center.dy, cam.zoom, cam.angle, cam.pitch, cam.size.width, cam.size.height];
    final last = _cameraKey;
    var same = last != null && _vertices != null;
    for (var k = 0; same && k < key.length; k++) {
      same = last![k] == key[k];
    }
    if (!same) {
      _vertices?.dispose();
      _vertices = _build(cam);
      _cameraKey = key;
    }
    final vertices = _vertices;
    if (vertices != null) canvas.drawVertices(vertices, BlendMode.dst, Paint());
  }

  ui.Vertices? _build(DistrictCamera cam) {
    final c = cam.cosA, s = cam.sinA, p = cam.pitch, w = cam.altitudeScale, z = cam.zoom;
    final width = cam.size.width, height = cam.size.height;
    final hw = width / 2, hh = height / 2;
    final cx = cam.center.dx, cy = cam.center.dy;
    final v = volumes;
    final bounds = v.bounds, ranges = v.ranges, normals = v.normals, keys = v.keys, pts = v.pts, counts = v.counts;
    // Screen x and y of ground point (x, y) at height h.
    double sx(double x, double y) => hw + z * (c * (x - cx) - s * (y - cy));
    double sy(double x, double y, double h) => hh + z * (p * (s * (x - cx) + c * (y - cy)) - w * h);

    // Front-facing, on-screen pieces with their ground depth toward the viewer.
    var n = 0;
    var kmin = double.infinity, kmax = -double.infinity;
    for (var b = 0; b < v.volumeCount; b++) {
      final o = 6 * b;
      final l = bounds[o], t = bounds[o + 1], r = bounds[o + 2], bt = bounds[o + 3], zlo = bounds[o + 4], zhi = bounds[o + 5];
      // The volume's screen box: its ground rectangle's corners, raised from its lowest to highest z.
      final x0 = sx(l, t), x1 = sx(r, t), x2 = sx(l, bt), x3 = sx(r, bt);
      if (math.max(math.max(x0, x1), math.max(x2, x3)) < 0 || math.min(math.min(x0, x1), math.min(x2, x3)) > width) continue;
      final y0 = sy(l, t, 0), y1 = sy(r, t, 0), y2 = sy(l, bt, 0), y3 = sy(r, bt, 0);
      final ylo = math.min(math.min(y0, y1), math.min(y2, y3)), yhi = math.max(math.max(y0, y1), math.max(y2, y3));
      if (ylo - z * w * zhi > height || yhi - z * w * zlo < 0) continue;
      for (var i = ranges[2 * b]; i < ranges[2 * b + 1]; i++) {
        final nx = normals[2 * i], ny = normals[2 * i + 1];
        if ((nx != 0 || ny != 0) && nx * s + ny * c <= 0) continue;
        if (n == _ids.length) _growPieces();
        final count = counts[i];
        final q0 = 12 * i, d0 = 8 * n;
        var minX = double.infinity, maxX = -double.infinity, minY = double.infinity, maxY = -double.infinity;
        for (var q = 0; q < count; q++) {
          final px = pts[q0 + 3 * q], py = pts[q0 + 3 * q + 1];
          final X = sx(px, py), Y = sy(px, py, pts[q0 + 3 * q + 2]);
          _proj[d0 + 2 * q] = X;
          _proj[d0 + 2 * q + 1] = Y;
          if (X < minX) minX = X;
          if (X > maxX) maxX = X;
          if (Y < minY) minY = Y;
          if (Y > maxY) maxY = Y;
        }
        if (maxX < 0 || minX > width || maxY < 0 || minY > height) continue;
        if (count == 3) {
          _proj[d0 + 6] = double.nan; // marks a triangle
        }
        final k = s * (keys[2 * i] - cx) + c * (keys[2 * i + 1] - cy);
        _ids[n] = i;
        _keys[n] = k;
        n++;
        if (k < kmin) kmin = k;
        if (k > kmax) kmax = k;
      }
    }
    lastPieces = n;
    if (n == 0) return null;

    // Far to near: a counting sort on the depth in 0.25 m steps.
    final buckets = ((kmax - kmin) * 4).floor() + 2;
    if (_bucket.length < buckets + 1) _bucket = Int32List(buckets + 1);
    if (_order.length < n) _order = Int32List(_ids.length);
    _bucket.fillRange(0, buckets + 1, 0);
    for (var k = 0; k < n; k++) {
      _bucket[((_keys[k] - kmin) * 4).floor() + 1]++;
    }
    for (var k = 1; k <= buckets; k++) {
      _bucket[k] += _bucket[k - 1];
    }
    for (var k = 0; k < n; k++) {
      _order[_bucket[((_keys[k] - kmin) * 4).floor()]++] = k;
    }

    // Emit triangles (a quad is two).
    final colors = v.colors;
    var m = 0; // vertices written
    if (_col.length < n * 6) {
      _pos = Float32List(n * 12);
      _col = Int32List(n * 6);
    }
    for (var k = 0; k < n; k++) {
      final slot = _order[k];
      final d0 = 8 * slot;
      final color = colors[_ids[slot]];
      final quad = !_proj[d0 + 6].isNaN;
      final j = m * 2;
      _pos[j] = _proj[d0];
      _pos[j + 1] = _proj[d0 + 1];
      _pos[j + 2] = _proj[d0 + 2];
      _pos[j + 3] = _proj[d0 + 3];
      _pos[j + 4] = _proj[d0 + 4];
      _pos[j + 5] = _proj[d0 + 5];
      _col[m] = color;
      _col[m + 1] = color;
      _col[m + 2] = color;
      m += 3;
      if (quad) {
        final j2 = m * 2;
        _pos[j2] = _proj[d0];
        _pos[j2 + 1] = _proj[d0 + 1];
        _pos[j2 + 2] = _proj[d0 + 4];
        _pos[j2 + 3] = _proj[d0 + 5];
        _pos[j2 + 4] = _proj[d0 + 6];
        _pos[j2 + 5] = _proj[d0 + 7];
        _col[m] = color;
        _col[m + 1] = color;
        _col[m + 2] = color;
        m += 3;
      }
    }
    // Vertices copies the lists, so the scratch buffers are free for the next frame.
    return ui.Vertices.raw(VertexMode.triangles, Float32List.sublistView(_pos, 0, m * 2), colors: Int32List.sublistView(_col, 0, m));
  }
}
