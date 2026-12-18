// ignore_for_file: library_private_types_in_public_api
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../color_utils.dart';
import 'mac_kit.dart';
import 'phone_kit.dart';

/// Map, ported from MapStyle.swift and MapBackdrop.swift (Phone Screens): a night walk across an
/// invented city. A position dot walks the route in step with the words; each lyric line drops a
/// pin where the dot stands, with a callout holding the line, lit word by word. The camera glides
/// and zooms to frame each leg, pulls back through long instrumental breaks, and the walked route
/// trails behind the dot.
class _Tile {
  _Tile();
  final blocks = Path(), buildings = Path(), buildingsLit = Path(), parks = Path();
  final rooftopDetails = Path(), parkDetails = Path(), roofShadows = Path(), roofFixtures = Path();
  final treeCanopies = Path(), streetMarkings = Path(), blockCurbs = Path(), parkWater = Path();
  final roofExtras = Path(), crosswalks = Path();
}

class _Label {
  const _Label(this.text, this.at);
  final String text;
  final Offset at;
}

class MapCity {
  MapCity._(this.size, this.tiles, this.tileCols, this.tileRows, this.tileSize, this.river, this.riverWidth, this.riverCurrents, this.riverGlints,
      this.bridges, this.majors, this.boulevard, this.boulevardDashes, this.labels, this.route, this.routeLength, this.stops);
  final Size size;
  static const double blockSize = MapBackdrop.streetPitch;
  static const double street = 26;
  final List<_Tile> tiles;
  final int tileCols, tileRows;
  final double tileSize;
  final Path river;
  final double riverWidth;
  final Path riverCurrents, riverGlints, bridges, majors, boulevard, boulevardDashes;
  final List<_Label> labels;
  final List<Offset> route;
  final List<double> routeLength;
  final List<int> stops;

  List<_Tile> tilesIn(Rect r) {
    final c0 = math.max((r.left / tileSize).floor(), 0), c1 = math.min((r.right / tileSize).floor(), tileCols - 1);
    final r0 = math.max((r.top / tileSize).floor(), 0), r1 = math.min((r.bottom / tileSize).floor(), tileRows - 1);
    if (c0 > c1 || r0 > r1) return const [];
    return [
      for (var row = r0; row <= r1; row++)
        for (var col = c0; col <= c1; col++) tiles[row * tileCols + col],
    ];
  }

  /// Point and unit direction at arc length [s] along the route.
  (Offset, Offset) along(double s) {
    if (route.length <= 1) return (route.isEmpty ? Offset.zero : route.first, const Offset(1, 0));
    final x = s.clamp(0.0, routeLength.last);
    var lo = 0, hi = routeLength.length - 1;
    while (lo + 1 < hi) {
      final m = (lo + hi) >> 1;
      if (routeLength[m] <= x) {
        lo = m;
      } else {
        hi = m;
      }
    }
    final a = route[lo], b = route[hi];
    final len = math.max(routeLength[hi] - routeLength[lo], 0.001);
    final k = (x - routeLength[lo]) / len;
    return (Offset(a.dx + (b.dx - a.dx) * k, a.dy + (b.dy - a.dy) * k), Offset((b.dx - a.dx) / len, (b.dy - a.dy) / len));
  }
}

abstract final class MapBackdrop {
  static const double streetPitch = 150;
  static const landmarks = ['Umeda Sky Building', 'Hanano Garden', 'Chuu Shizen no Mori', 'Takimi Koji Alley', 'Umekita Park'];

  static Rect _inset(Rect r, double dx, double dy) => Rect.fromLTRB(r.left + dx, r.top + dy, r.right - dx, r.bottom - dy);
  static RRect _rr(Rect r, double c) => RRect.fromRectAndRadius(r, Radius.circular(math.max(0, math.min(c, math.min(r.width, r.height) / 2))));

  /// [steps]: how many blocks the walk covers during each line (one entry per line).
  static MapCity city(int seed, List<int> steps, bool fineDetail) {
    final rng = SeededRandom(seed, 0x6369747920);
    final detailRng = SeededRandom(seed, 0x726574696E61);
    const B = streetPitch, sw = 26.0;
    final total = math.max(steps.fold(0, (a, b) => a + b), 1);
    final cols = math.max(30, (math.sqrt(total) * 3.4).round());
    final rows = math.max(20, (cols * 0.64).round());
    final size = Size(cols * B, rows * B);

    final riverWidth = B * rng.range(1.15, 1.5);
    final rx0 = size.width * rng.range(0.3, 0.7);
    final riverPts = <Offset>[];
    final amp = size.width * rng.range(0.08, 0.16);
    final ph = rng.range(0, 6.28), freq = rng.range(1.1, 1.8);
    final drift = size.width * rng.range(-0.15, 0.15);
    for (var k = 0; k <= 160; k++) {
      final v = k / 160;
      final x = rx0 + drift * (v - 0.5) + amp * math.sin(v * freq * 2 * math.pi + ph) + amp * 0.35 * math.sin(v * freq * 5.3 * math.pi + ph * 1.7);
      riverPts.add(Offset(x, -B + (size.height + 2 * B) * v));
    }
    final river = smoothLine(riverPts);
    final riverCurrents = Path();
    final riverGlints = Path();
    final currentOffsets = fineDetail ? const [-0.42, -0.30, -0.18, -0.06, 0.08, 0.20, 0.32, 0.43] : const [-0.38, -0.16, 0.10, 0.34];
    for (final offset in currentOffsets) {
      final pts = <Offset>[];
      for (var index = 0; index < riverPts.length; index++) {
        final a = riverPts[math.max(index - 1, 0)], b = riverPts[math.min(index + 1, riverPts.length - 1)];
        final p = riverPts[index];
        final length = math.sqrt((b.dx - a.dx) * (b.dx - a.dx) + (b.dy - a.dy) * (b.dy - a.dy));
        final distance = riverWidth * offset + 2.5 * math.sin(index * 0.65 + offset * 8);
        pts.add(Offset(p.dx + (b.dy - a.dy) * distance / length, p.dy - (b.dx - a.dx) * distance / length));
      }
      riverCurrents.addPath(smoothLine(pts), Offset.zero);
    }
    final glintStride = fineDetail ? 3 : 6;
    for (var index = 3; index < riverPts.length - 3; index += glintStride) {
      final p = riverPts[index];
      final a = riverPts[index - 1], b = riverPts[index + 1];
      final length = math.max(math.sqrt((b.dx - a.dx) * (b.dx - a.dx) + (b.dy - a.dy) * (b.dy - a.dy)), 0.001);
      final nx = (b.dy - a.dy) / length, ny = -(b.dx - a.dx) / length;
      for (final lane in const [-0.28, 0.02, 0.27]) {
        final h = ((index * 37 + (lane * 100).truncate()) % 23) / 23.0;
        final cx = p.dx + nx * riverWidth * lane + (h - 0.5) * 16;
        final cy = p.dy + ny * riverWidth * lane + (h - 0.5) * 10;
        final half = riverWidth * (0.035 + 0.030 * h);
        final lift = riverWidth * 0.018;
        riverGlints
          ..moveTo(cx - half, cy)
          ..quadraticBezierTo(cx, cy - lift * 2, cx + half, cy);
      }
    }
    double riverDistance(Offset p) {
      final stepY = (size.height + 2 * B) / 160;
      final k = ((p.dy + B) / stepY).round();
      var best = double.infinity;
      for (var j = math.max(k - 6, 0); j <= math.min(k + 6, riverPts.length - 2); j++) {
        final a = riverPts[j], b = riverPts[j + 1];
        final abx = b.dx - a.dx, aby = b.dy - a.dy;
        final tt = (((p.dx - a.dx) * abx + (p.dy - a.dy) * aby) / math.max(abx * abx + aby * aby, 0.001)).clamp(0.0, 1.0);
        final dx = p.dx - (a.dx + abx * tt), dy = p.dy - (a.dy + aby * tt);
        best = math.min(best, math.sqrt(dx * dx + dy * dy));
      }
      return best;
    }

    bool wet(Offset p) => riverDistance(p) < riverWidth / 2 + 4;

    const majorEvery = 4;
    final mx = PhoneKit.umod(rng.next(), 4), my = PhoneKit.umod(rng.next(), 4);
    final majors = Path();
    for (var i = mx; i <= cols; i += majorEvery) {
      majors
        ..moveTo(i * B, 0)
        ..lineTo(i * B, size.height);
    }
    for (var j = my; j <= rows; j += majorEvery) {
      majors
        ..moveTo(0, j * B)
        ..lineTo(size.width, j * B);
    }
    final by0 = size.height * rng.range(0.1, 0.4), by1 = size.height * rng.range(0.6, 0.95);
    final flip = rng.unit() < 0.5;
    final blStart = Offset(0, flip ? by1 : by0);
    final blEnd = Offset(size.width, flip ? by0 : by1);
    final boulevard = Path()
      ..moveTo(blStart.dx, blStart.dy)
      ..lineTo(blEnd.dx, blEnd.dy);
    final boulevardDashes = Path();
    final blLen = (blEnd - blStart).distance;
    final blDir = Offset((blEnd.dx - blStart.dx) / math.max(blLen, 1), (blEnd.dy - blStart.dy) / math.max(blLen, 1));
    final blN = Offset(blDir.dy, -blDir.dx);
    const blStep = B * 0.30;
    var blS = blStep * 0.5;
    while (blS < blLen - blStep) {
      final a = blStart + blDir * blS;
      final b = blStart + blDir * (blS + blStep * 0.48);
      boulevardDashes
        ..moveTo(a.dx + blN.dx * 2.2, a.dy + blN.dy * 2.2)
        ..lineTo(b.dx + blN.dx * 2.2, b.dy + blN.dy * 2.2)
        ..moveTo(a.dx - blN.dx * 2.2, a.dy - blN.dy * 2.2)
        ..lineTo(b.dx - blN.dx * 2.2, b.dy - blN.dy * 2.2);
      blS += blStep;
    }

    const tileBlocks = 4;
    final tileCols = (cols + tileBlocks - 1) ~/ tileBlocks, tileRows = (rows + tileBlocks - 1) ~/ tileBlocks;
    final tiles = List<_Tile>.generate(tileCols * tileRows, (_) => _Tile());
    final dry = <(int, int)>[];
    const inset = sw / 2;
    for (var j = 0; j < rows; j++) {
      for (var i = 0; i < cols; i++) {
        final cell = Rect.fromLTWH(i * B + inset, j * B + inset, B - sw, B - sw);
        final d = riverDistance(cell.center);
        if (d < riverWidth / 2 + B * 0.42) continue;
        final tile = tiles[(j ~/ tileBlocks) * tileCols + i ~/ tileBlocks];
        if (i % majorEvery == mx) {
          final roadX = cell.left - inset;
          final dashCount = fineDetail ? 6 : 4;
          for (var k = 0; k < dashCount; k++) {
            final y = cell.top + 6 + k * (cell.height - 10) / math.max(dashCount - 1, 1);
            tile.streetMarkings.addRect(Rect.fromLTWH(roadX - 0.5, y, 1, fineDetail ? 9 : 7));
          }
        }
        if (j % majorEvery == my) {
          final roadY = cell.top - inset;
          final dashCount = fineDetail ? 6 : 4;
          for (var k = 0; k < dashCount; k++) {
            final x = cell.left + 6 + k * (cell.width - 10) / math.max(dashCount - 1, 1);
            tile.streetMarkings.addRect(Rect.fromLTWH(x, roadY - 0.5, fineDetail ? 9 : 7, 1));
          }
        }
        if (i % majorEvery == mx && j % majorEvery == my) {
          final ax = i * B, ay = j * B;
          tile.streetMarkings.addRect(Rect.fromLTWH(ax - 1.5, ay + 4, 3, 7));
          tile.crosswalks.addRect(Rect.fromLTWH(ax - sw * 0.5 + 2, ay + 12.5, sw - 4, 1.6));
          for (var k = 0; k < 4; k++) {
            final off = 4.5 + k * 3.0;
            tile.crosswalks
              ..addRect(Rect.fromLTWH(ax - sw * 0.5 + 2.5, ay - off - 1.2, sw - 5, 1.4))
              ..addRect(Rect.fromLTWH(ax - off - 1.2, ay - sw * 0.5 + 2.5, 1.4, sw - 5))
              ..addRect(Rect.fromLTWH(ax + off, ay + sw * 0.5 - 3, 1.4, 2));
          }
        }
        if (rng.unit() < 0.085) {
          tile.parks.addRRect(_rr(cell, 10));
          tile.blockCurbs.addRRect(_rr(cell.inflate(2), 11));
          final inner = cell.deflate(11);
          tile.parkDetails
            ..moveTo(inner.left, inner.center.dy)
            ..quadraticBezierTo(inner.center.dx, inner.top - 4, inner.right, inner.center.dy)
            ..moveTo(inner.center.dx - inner.width * 0.34, inner.top)
            ..quadraticBezierTo(inner.center.dx - 20, inner.center.dy, inner.center.dx + inner.width * 0.32, inner.bottom)
            ..moveTo(inner.left + 6, inner.bottom - 10)
            ..quadraticBezierTo(inner.center.dx + 16, inner.center.dy + 8, inner.right - 5, inner.top + 12);
          final pondW = inner.width * detailRng.range(0.28, 0.42);
          final pondH = inner.height * detailRng.range(0.22, 0.34);
          final pcx = inner.center.dx + detailRng.range(-inner.width * 0.16, inner.width * 0.16);
          final pcy = inner.center.dy + detailRng.range(-inner.height * 0.12, inner.height * 0.18);
          final pond = Rect.fromCenter(center: Offset(pcx, pcy), width: pondW, height: pondH);
          tile.parkWater.addOval(pond);
          tile.parkDetails.addOval(pond.inflate(3.5));
          if (fineDetail) tile.parkDetails.addOval(_inset(pond, 3.5, 3));
          final treeCount = fineDetail ? 26 : 13;
          for (var k = 0; k < treeCount; k++) {
            final angle = k * 2.399 + detailRng.range(0, 0.4);
            final ring = 0.26 + 0.50 * (k % 3) / 2 + detailRng.range(-0.08, 0.08);
            final tx = inner.center.dx + math.cos(angle) * inner.width * 0.46 * ring + detailRng.range(-4, 4);
            final ty = inner.center.dy + math.sin(angle) * inner.height * 0.46 * ring + detailRng.range(-4, 4);
            if (pond.deflate(3).contains(Offset(tx, ty))) continue;
            final radius = detailRng.range(2.6, fineDetail ? 6.4 : 5.6);
            final crown = Rect.fromCircle(center: Offset(tx, ty), radius: radius);
            tile.roofShadows.addOval(crown.shift(const Offset(2, 2.6)));
            tile.treeCanopies.addOval(crown);
          }
          if (fineDetail) {
            for (var k = 0; k < 3; k++) {
              final bx = inner.left + 15 + k * (inner.width - 30) / 2;
              tile.roofFixtures.addRect(Rect.fromLTWH(bx, inner.bottom - 5, 10, 2.4));
            }
            tile.rooftopDetails.addOval(Rect.fromLTWH(inner.left + 13 - 8, inner.top + 13 - 6, 16, 12));
          }
          continue;
        }
        dry.add((i, j));
        tile.blocks.addRRect(_rr(cell, 6));
        tile.blockCurbs.addRRect(_rr(cell.inflate(2.2), 7));
        void add(Rect r) {
          if (rng.unit() < 0.3) {
            tile.buildingsLit.addRect(r);
          } else {
            tile.buildings.addRect(r);
          }
          final rim = r.deflate(3.5);
          tile.rooftopDetails
            ..addRect(rim)
            ..addRect(rim.deflate(2.2));
          final style = (detailRng.unit() * 6).truncate();
          if (r.width >= 32 && r.height >= 30) {
            tile.rooftopDetails.addRRect(_rr(Rect.fromLTWH(r.center.dx - 7, r.center.dy - 4, 14, 8), 1.5));
          }
          if (style == 0 && r.width > 26 && r.height > 22) {
            final cs = r.width > 46 ? 4 : 2;
            const rs = 2;
            final cellW = math.min(10.0, (r.width - 14) / cs);
            final cellH = math.min(7.0, (r.height - 14) / rs);
            for (var y = 0; y < rs; y++) {
              for (var x = 0; x < cs; x++) {
                tile.roofExtras.addRect(Rect.fromLTWH(rim.left + 4 + x * (cellW + 2.5), rim.top + 4 + y * (cellH + 2.5), cellW, cellH));
              }
            }
          } else if (style == 1 && r.width > 30 && r.height > 28) {
            final pw = math.min(r.width * 0.42, 24.0), ph = math.min(r.height * 0.32, 15.0);
            tile.roofExtras.addRRect(_rr(Rect.fromCenter(center: r.center, width: pw, height: ph), 2.5));
          } else if (style == 2 && r.width > 32 && r.height > 30) {
            final rr = math.min(r.width, r.height) * 0.26;
            tile.rooftopDetails.addOval(Rect.fromCircle(center: r.center, radius: rr));
          }
          tile.roofShadows
            ..addRect(Rect.fromLTWH(r.right, r.top + 3, 3, r.height))
            ..addRect(Rect.fromLTWH(r.left + 3, r.bottom, r.width - 3, 3));
          if (r.width < 24 || r.height < 22) return;
          final length = detailRng.range(4, math.min(14, r.width - 12));
          final x = r.left + 7;
          final y = detailRng.unit() < 0.5 ? r.top + 7 : r.bottom - 12;
          final units = fineDetail ? 3 : 2;
          for (var k = 0; k < units; k++) {
            tile.roofFixtures.addRect(Rect.fromLTWH(x + k * length / units, y, length / units - 0.6, 4));
          }
          if (r.width > 38 && r.height > 30) tile.roofFixtures.addRect(Rect.fromLTWH(rim.right - 12, rim.bottom - 11, 8, 7));
        }

        const g = 7.0;
        final inner = cell.deflate(9);
        if (rng.unit() < 0.5) {
          final k = inner.width * rng.range(0.35, 0.65);
          final a = Rect.fromLTWH(inner.left, inner.top, k - g / 2, inner.height);
          final b = Rect.fromLTWH(inner.left + k + g / 2, inner.top, inner.width - k - g / 2, inner.height);
          for (final r in [a, b]) {
            if (rng.unit() < 0.55) {
              final h = r.height * rng.range(0.35, 0.65);
              add(Rect.fromLTWH(r.left, r.top, r.width, h - g / 2));
              add(Rect.fromLTWH(r.left, r.top + h + g / 2, r.width, r.height - h - g / 2));
            } else {
              add(r);
            }
          }
        } else {
          final k = inner.height * rng.range(0.35, 0.65);
          add(Rect.fromLTWH(inner.left, inner.top, inner.width, k - g / 2));
          add(Rect.fromLTWH(inner.left, inner.top + k + g / 2, inner.width, inner.height - k - g / 2));
        }
      }
    }
    const tSize = tileBlocks * B;

    // The walk: block by block along the streets, preferring dry streets it has not used.
    const margin = 2;
    Offset pos(int i, int j) => Offset(i * B, j * B);
    final startRow = rows ~/ 2 + PhoneKit.umod(rng.next(), 3) - 1;
    var nearest = riverPts.first;
    for (final p in riverPts) {
      if ((p.dy - startRow * B).abs() < (nearest.dy - startRow * B).abs()) nearest = p;
    }
    final riverCol = (nearest.dx / B).round();
    final fromLeft = riverCol - 6 >= margin + 1 && (rng.unit() < 0.5 || riverCol + 6 > cols - margin - 1);
    final firstCol = math.min(math.max(fromLeft ? riverCol - 6 : riverCol + 6, margin + 1), cols - margin - 1);
    var ai = firstCol, aj = startRow;
    var dir = (fromLeft ? 1 : -1, 0);
    final visited = <int>{ai * 100000 + aj};
    final route = [pos(ai, aj)];
    final bridges = Path();
    var heading = dir;
    for (var step = 0; step < total; step++) {
      if ((heading.$1 > 0 && ai >= cols - margin - 2) || (heading.$1 < 0 && ai <= margin + 2)) heading = (-heading.$1, heading.$2);
      final turns = rng.unit() < 0.5 ? [(dir.$2, -dir.$1), (-dir.$2, dir.$1)] : [(-dir.$2, dir.$1), (dir.$2, -dir.$1)];
      final options = rng.unit() < 0.58 ? [dir, ...turns] : [...turns, dir];
      int? score((int, int) d) {
        final ni = ai + d.$1, nj = aj + d.$2;
        if (ni < margin || ni > cols - margin || nj < margin || nj > rows - margin) return null;
        final mid = Offset((ai + ni) * B / 2, (aj + nj) * B / 2);
        final back = d.$1 != 0 && d.$1 == -heading.$1 ? 3 : 0;
        return (visited.contains(ni * 100000 + nj) ? 5 : 0) + (wet(mid) ? 1 : 0) + back;
      }

      (int, int)? best;
      var bestScore = 1 << 30;
      for (final d in options) {
        final sc = score(d);
        if (sc != null && sc < bestScore) {
          best = d;
          bestScore = sc;
        }
      }
      final d = best ?? (-dir.$1, -dir.$2);
      final ni = ai + d.$1, nj = aj + d.$2;
      final mid = Offset((ai + ni) * B / 2, (aj + nj) * B / 2);
      if (wet(mid)) {
        bridges
          ..moveTo(ai * B, aj * B)
          ..lineTo(ni * B, nj * B);
      }
      ai = ni;
      aj = nj;
      dir = d;
      visited.add(ni * 100000 + nj);
      route.add(pos(ni, nj));
    }
    for (var i = mx; i <= cols; i += majorEvery) {
      for (var j = 0; j < rows; j++) {
        if (wet(Offset(i * B, j * B + B / 2))) {
          bridges
            ..moveTo(i * B, j * B)
            ..lineTo(i * B, j * B + B);
        }
      }
    }
    for (var j = my; j <= rows; j += majorEvery) {
      for (var i = 0; i < cols; i++) {
        if (wet(Offset(i * B + B / 2, j * B))) {
          bridges
            ..moveTo(i * B, j * B)
            ..lineTo(i * B + B, j * B);
        }
      }
    }
    final lengths = <double>[0];
    for (var k = 1; k < route.length; k++) {
      lengths.add(lengths[k - 1] + (route[k] - route[k - 1]).distance);
    }
    final stops = [0];
    for (final s in steps) {
      stops.add(math.min(stops.last + s, route.length - 1));
    }
    final labelBlocks = [for (final (i, j) in dry) Offset((i + 0.5) * B, (j + 0.5) * B)];
    final labels = <_Label>[];
    final totalLength = lengths.last;
    for (var index = 0; index < landmarks.length; index++) {
      final distance = totalLength * index / landmarks.length;
      final stop = math.max(0, PhoneKit.lastIndex(lengths, distance));
      final target = route[stop] + Offset(0, (index.isEven ? -1 : 1) * B * 1.6);
      Offset? anchor;
      var bestD = double.infinity;
      for (final point in labelBlocks) {
        if (!labels.every((l) => (l.at - point).distance >= 3.2 * B)) continue;
        final dd = (point - target).distance;
        if (dd < bestD) {
          bestD = dd;
          anchor = point;
        }
      }
      if (anchor != null) labels.add(_Label(landmarks[index], anchor));
    }
    return MapCity._(size, tiles, tileCols, tileRows, tSize, river, riverWidth, riverCurrents, riverGlints, bridges, majors, boulevard, boulevardDashes, labels,
        route, lengths, stops);
  }

  /// A curve through the sampled points, with continuous tangents at the joins.
  static Path smoothLine(List<Offset> points) {
    final path = Path()..moveTo(points[0].dx, points[0].dy);
    for (var i = 0; i < points.length - 1; i++) {
      final before = points[math.max(0, i - 1)], a = points[i];
      final b = points[i + 1], after = points[math.min(i + 2, points.length - 1)];
      path.cubicTo(a.dx + (b.dx - before.dx) / 6, a.dy + (b.dy - before.dy) / 6, b.dx - (after.dx - a.dx) / 6, b.dy - (after.dy - a.dy) / 6, b.dx, b.dy);
    }
    return path;
  }
}

class _Stop {
  _Stop(this.para, this.pin, this.sStart, this.sEnd, this.start, this.next, this.above, this.callout, this.header);
  final PhonePara para;
  final Offset pin;
  final double sStart, sEnd, start, next;
  final bool above;
  final Size callout;
  final String header;
}

class MapPrepared {
  MapPrepared(this.city, this.stops, this.total, this.card, this.theta, this.camX, this.camY, this.camZ, this.pulses, this.schedule, this.s, this.hud)
      : starts = [for (final st in stops) st.start];
  final MapCity city;
  final List<_Stop> stops;
  final List<double> starts;
  final double total;
  final Rect card;
  final double theta;
  final SettledSteps camX, camY, camZ;
  final List<(double, double)> pulses;
  final PhoneSchedule schedule;
  final double s, hud;
}

class MapStyle extends MacStyle<MapPrepared> {
  const MapStyle();

  @override
  String get id => 'map';

  static final streetInk = PhoneKit.rgba(0x25262A), blockInk = PhoneKit.rgba(0x111215), buildingInk = PhoneKit.rgba(0x18191C);
  static final buildingLitInk = PhoneKit.rgba(0x202126), parkInk = PhoneKit.rgba(0x14251D), waterInk = PhoneKit.rgba(0x10232D);
  static final shoreInk = PhoneKit.rgba(0x1E3540), majorInk = PhoneKit.rgba(0x34353B), boulevardInk = PhoneKit.rgba(0x404047);
  static final route = PhoneKit.rgba(0x38C2FF), routeCasing = PhoneKit.rgba(0x0A2A40), pinInk = PhoneKit.rgba(0xFF6B6B);
  static final hot = PhoneKit.rgba(0x7EDBFF), calloutFill = PhoneKit.rgba(0x121317, 0.95);
  static const metersPerUnit = 0.42, pinLift = 44.0, pointer = 10.0, camTime = 1.4;

  static int blocks(int count) => (count / 2.2).round().clamp(1, 4);

  /// [pitch] squashes the rotated frame vertically (Japan Map's tilted camera; 1 for Map).
  static (Offset, double, bool) legFraming(List<Offset> points, Offset pin, Size callout, double s, double theta, double initialZoom, double minimumZoom, Size fit,
      {double pitch = 1}) {
    final c = math.cos(theta), sn = math.sin(theta);
    Offset proj(Offset v) => Offset(v.dx * c - v.dy * sn, (v.dx * sn + v.dy * c) * pitch);
    Offset unproj(Offset v) {
      final y = v.dy / pitch;
      return Offset(v.dx * c + y * sn, -v.dx * sn + y * c);
    }
    final end = proj((points.isEmpty ? pin : points.last) - pin);
    final above = !(end.dy < -end.dx.abs() * 0.6);
    var z = initialZoom;
    var box = Rect.zero;
    for (var it = 0; it < 8; it++) {
      box = Rect.fromLTWH(-16 * s, -16 * s, 32 * s, 32 * s);
      for (final q in points) {
        final v = proj((q - pin) * z);
        box = box.expandToInclude(Rect.fromLTWH(v.dx - 24 * s, v.dy - 24 * s, 48 * s, 48 * s));
      }
      final cy = above ? -(pinLift + pointer) * s - callout.height : 16 * s + pointer * s;
      box = box.expandToInclude(Rect.fromLTWH(-callout.width / 2, cy, callout.width, callout.height));
      if ((box.width <= fit.width && box.height <= fit.height) || z <= minimumZoom) break;
      z = math.max(z * 0.82, minimumZoom);
    }
    final offset = unproj(Offset(box.center.dx / z, box.center.dy / z));
    return (pin + offset, z, above);
  }

  @override
  MapPrepared prepare(MacTimeline tl, MacEnv env) {
    final u = PhoneKit.unit(env);
    final immersive = env.fullScreen;
    final s = u * env.sizeScale * (immersive ? 0.85 : 1);
    final hud = immersive ? math.min(u, 1.0) : s;
    final W = env.W, H = env.H;
    final m = immersive ? 0.0 : 14 * u;
    final cardH = H - 2 * m;
    final cardW = immersive ? W : math.min(W - 2 * m, math.max(cardH * 1.95, math.min(W - 2 * m, 900 * u)));
    final card = Rect.fromLTWH((W - cardW) / 2, m, cardW, cardH);
    final rng = SeededRandom(env.seed, 0x6D6170);
    final theta = rng.range(-0.24, 0.24);
    final steps = [for (final l in tl.lines) blocks(l.words.length)];
    final city = MapBackdrop.city(env.seed, steps, immersive);
    final total = city.routeLength.isEmpty ? 1.0 : city.routeLength.last;
    final zBase = (immersive ? 0.57 : 0.66) * u, zMin = 0.24 * u;
    final fit = Size(card.width - 36 * s, card.height - 36 * s);
    final lyricMax = math.min(440 * s, card.width * 0.62);
    final stops = <_Stop>[];
    final times = <double>[], xs = <double>[], ys = <double>[], zs = <double>[];
    final pulses = <(double, double)>[];
    final windows = <(double, double, double)>[];
    for (var li = 0; li < tl.lines.length; li++) {
      final line = tl.lines[li];
      final para = PhoneKit.layout(line.words, 32 * s, FontWeight.w600, lyricMax - 32 * s, 3, minScale: 0.7, leading: 1.16);
      final a = city.stops[li], b = city.stops[li + 1];
      final pin = city.route[a];
      final seg = city.route.sublist(a, b + 1);
      final callout = Size(math.max(para.width + 32 * s, 170 * s), para.height + 24 * s + 22 * s);
      final next = li + 1 < tl.lines.length ? tl.lines[li + 1].words.first.start : line.end;
      final (cam, z, above) = legFraming(seg, pin, callout, s, theta, zBase, zMin, fit);
      final km = city.routeLength[a] * metersPerUnit / 1000;
      stops.add(_Stop(para, pin, city.routeLength[a], city.routeLength[b], line.words.first.start, next, above, callout, 'STOP ${li + 1}  ·  ${km.toStringAsFixed(1)} km'));
      if (li == 0) {
        times.add(line.words.first.start - 2.2);
        xs.add(pin.dx);
        ys.add(pin.dy);
        zs.add(math.log(z * 0.6));
      }
      times.add(line.words.first.start - 0.9);
      xs.add(cam.dx);
      ys.add(cam.dy);
      zs.add(math.log(z));
      windows.add((line.words.first.start - 0.95, line.words.first.start + camTime, 60));
      for (final w in line.words) {
        windows.add((w.start - 0.02, w.end + 0.5, 60));
      }

      // A long break: pull back to an overview around where the walk paused.
      final lastEnd = line.words.last.end;
      if (li + 1 < tl.lines.length && next - lastEnd > 6.5) {
        final rest = city.route[b];
        times.add(lastEnd + 1.0);
        xs.add(rest.dx);
        ys.add(rest.dy);
        zs.add(math.log(z * 0.62));
        windows.add((lastEnd + 0.98, lastEnd + 1.0 + camTime, 60));
        pulses.add((lastEnd + 0.6, next));
      }
    }
    final start0 = city.route.isEmpty ? Offset.zero : city.route.first;
    final z0 = math.log(zBase * 0.55);
    if (stops.isNotEmpty) pulses.insert(0, (-1e9, stops.first.start));
    if (!env.reduceMotion) {
      for (final (a, b) in pulses) {
        windows.add((math.max(a, -1), b, 30));
      }
    }
    return MapPrepared(
      city,
      stops,
      total,
      card,
      theta,
      SettledSteps(times: times, values: xs, initial: start0.dx, duration: camTime),
      SettledSteps(times: times, values: ys, initial: start0.dy, duration: camTime),
      SettledSteps(times: times, values: zs, initial: z0, duration: camTime),
      pulses,
      PhoneSchedule(windows),
      s,
      hud,
    );
  }

  @override
  FrameDemand demand(MapPrepared p, double t, MacEnv env) => p.schedule.demand(t);

  static double _walked(MapPrepared p, double t) {
    final li = PhoneKit.lastIndex(p.starts, t);
    if (li < 0) return 0;
    final st = p.stops[li];
    final n = st.para.words.length.toDouble();
    var frac = 0.0;
    for (var k = 0; k < st.para.words.length; k++) {
      final w = st.para.words[k];
      if (t >= w.end) {
        frac = (k + 1) / n;
        continue;
      }
      if (t > w.start) frac = (k + smoothstep(w.start, w.end, t)) / n;
      break;
    }
    return st.sStart + (st.sEnd - st.sStart) * frac;
  }

  static Paint _stroke(Color c, double w, {StrokeCap cap = StrokeCap.butt, StrokeJoin join = StrokeJoin.miter}) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = cap
    ..strokeJoin = join
    ..color = c;

  /// CoreGraphics dashing: [phase] is how far into the on/off pattern the path starts.
  static Path dashed(Path path, double on, double off, double phase) {
    final out = Path();
    final period = on + off;
    if (period <= 0) return path;
    for (final m in path.computeMetrics()) {
      var d = -(phase % period);
      if (d > 0) d -= period;
      while (d < m.length) {
        final a = math.max(d, 0.0), b = math.min(d + on, m.length);
        if (b > a) out.addPath(m.extractPath(a, b), Offset.zero);
        d += period;
      }
    }
    return out;
  }

  /// The route polyline between arc lengths [a] and [b], in world space.
  static Path _trim(MapCity city, double a, double b) {
    final path = Path();
    if (b <= a || city.route.length < 2) return path;
    final (pa, _) = city.along(a);
    path.moveTo(pa.dx, pa.dy);
    for (var k = 0; k < city.route.length; k++) {
      final l = city.routeLength[k];
      if (l <= a) continue;
      if (l >= b) break;
      path.lineTo(city.route[k].dx, city.route[k].dy);
    }
    final (pb, _) = city.along(b);
    path.lineTo(pb.dx, pb.dy);
    return path;
  }

  @override
  void paint(Canvas canvas, Size size, MapPrepared p, double t, MacEnv env) {
    final s = p.s;
    final motion = !env.reduceMotion;
    final card = p.card;
    final immersive = env.fullScreen;
    final cardRR = immersive ? RRect.fromRectAndRadius(card, Radius.zero) : RRect.fromRectAndRadius(card, Radius.circular(30 * s));
    final cam = Offset(p.camX.valueAt(t), p.camY.valueAt(t));
    final z = math.exp(p.camZ.valueAt(t));
    final ct = math.cos(p.theta), st = math.sin(p.theta);
    Offset T(Offset q) {
      final x = (q.dx - cam.dx) * z, y = (q.dy - cam.dy) * z;
      return Offset(x * ct - y * st + card.center.dx, x * st + y * ct + card.center.dy);
    }

    Offset invT(Offset q) {
      final x = q.dx - card.center.dx, y = q.dy - card.center.dy;
      return Offset((x * ct + y * st) / z + cam.dx, (-x * st + y * ct) / z + cam.dy);
    }

    final city = p.city;
    canvas.save();
    canvas.clipRRect(cardRR);
    canvas.drawRect(card, Paint()..color = streetInk.color);
    final corners = [invT(card.topLeft), invT(card.topRight), invT(card.bottomLeft), invT(card.bottomRight)];
    final view = Rect.fromLTRB(corners.map((c) => c.dx).reduce(math.min), corners.map((c) => c.dy).reduce(math.min), corners.map((c) => c.dx).reduce(math.max),
        corners.map((c) => c.dy).reduce(math.max));
    final tiles = city.tilesIn(view);
    canvas.drawRect(card, Paint()..shader = ui.Gradient.linear(card.topLeft, card.bottomRight, [PhoneKit.color(0x0A0C10), PhoneKit.color(0x12161C)]));

    canvas.save();
    canvas.translate(card.center.dx, card.center.dy);
    canvas.rotate(p.theta);
    canvas.scale(z);
    canvas.translate(-cam.dx, -cam.dy);
    void fillAll(Path Function(_Tile) f, Color c) {
      final paint = Paint()..color = c;
      for (final tile in tiles) {
        canvas.drawPath(f(tile), paint);
      }
    }

    fillAll((x) => x.blocks, blockInk.color);
    fillAll((x) => x.buildings, buildingInk.color);
    fillAll((x) => x.buildingsLit, buildingLitInk.color);
    fillAll((x) => x.parks, parkInk.color);
    final detail = smoothstep(0.2, 0.58, z);
    final fine = smoothstep(0.42, 0.86, z);
    final pixel = 1 / (z * 2);
    final curbPaint = _stroke(PhoneKit.color(0x3B3F47, 0.42 + 0.20 * detail), math.max(1.2, MapCity.street * 0.075));
    final parkWaterFill = Paint()..color = PhoneKit.color(0x1E4C63);
    final parkWaterEdge = _stroke(PhoneKit.color(0x6DB7D2, 0.30 + 0.26 * detail), math.max(0.8, pixel));
    for (final tile in tiles) {
      canvas.drawPath(tile.blockCurbs, curbPaint);
      canvas.drawPath(tile.parkWater, parkWaterFill);
      canvas.drawPath(tile.parkWater, parkWaterEdge);
    }
    if (detail > 0) {
      final roofEdge = _stroke(PhoneKit.color(0xBAC0C7, detail * (immersive ? 0.30 : 0.22)), math.max(1.05, immersive ? 1.15 : 1.0));
      final parkPath = _stroke(PhoneKit.color(0x9CCCAC, detail * (immersive ? 0.42 : 0.32)), math.max(1.4, pixel));
      final shadows = Paint()..color = PhoneKit.color(0x07080B, detail * 0.62);
      final fixtures = Paint()..color = PhoneKit.color(0x8A9297, detail * 0.34);
      final extras = Paint()..color = PhoneKit.color(0x587486, detail * 0.56);
      final foliageShadow = Paint()..color = PhoneKit.color(0x0B1A12, detail * 0.46);
      final foliage = Paint()..color = PhoneKit.color(0x4D8A5F, detail * 0.78);
      final foliageLight = Paint()..color = PhoneKit.color(0x77B786, detail * 0.46);
      for (final tile in tiles) {
        canvas.drawPath(tile.roofShadows, shadows);
        canvas.drawPath(tile.roofFixtures, fixtures);
        canvas.drawPath(tile.roofExtras, extras);
        canvas.drawPath(tile.rooftopDetails, roofEdge);
        canvas.drawPath(tile.parkDetails, parkPath);
        canvas.drawPath(tile.treeCanopies.shift(const Offset(1.5, 1.9)), foliageShadow);
        canvas.drawPath(tile.treeCanopies, foliage);
        if (fine > 0.05) canvas.drawPath(tile.treeCanopies.shift(const Offset(-0.9, -1.1)), foliageLight);
      }
    }
    const street = MapCity.street;
    final avenue = majorInk.color;
    final roadCasing = PhoneKit.color(0x0C0E12);
    canvas.drawPath(city.majors, _stroke(roadCasing.withValues(alpha: 0.92), street * 1.52, join: StrokeJoin.round));
    canvas.drawPath(city.majors, _stroke(avenue, street * 1.25));
    canvas.drawPath(city.boulevard, _stroke(roadCasing.withValues(alpha: 0.95), street * 1.88));
    canvas.drawPath(city.boulevard, _stroke(boulevardInk.color, street * 1.6));
    final laneAlpha = 0.24 + 0.22 * detail;
    fillAll((x) => x.streetMarkings, PhoneKit.color(0xC8D4E4, laneAlpha));
    canvas.drawPath(city.boulevardDashes, _stroke(PhoneKit.color(0xE2E7EE, laneAlpha * 0.85), math.max(0.8, street * 0.045)));
    if (detail > 0.15) fillAll((x) => x.crosswalks, PhoneKit.color(0xD8DFE8, detail * 0.52));
    final rw = city.riverWidth;
    Paint riverPaint(Color c, double w) => _stroke(c, w, cap: StrokeCap.round, join: StrokeJoin.round);
    canvas.drawPath(city.river, riverPaint(PhoneKit.color(0x0E1D26), rw + 14));
    canvas.drawPath(city.river, riverPaint(shoreInk.color, rw + 10));
    canvas.drawPath(city.river, riverPaint(PhoneKit.color(0x35647A, 0.55), rw + 4));
    canvas.drawPath(city.river, riverPaint(waterInk.color, rw));
    canvas.drawPath(city.river, riverPaint(PhoneKit.color(0x1B4C63, 0.72), rw * 0.78));
    canvas.drawPath(city.river, riverPaint(PhoneKit.color(0x65B7DF, 0.08), rw * 0.46));
    canvas.drawPath(city.riverCurrents, riverPaint(PhoneKit.color(0x86C9E5, 0.14 + detail * 0.10), math.max(1.1, pixel)));
    const bs = MapCity.blockSize;
    if (motion) {
      canvas.drawPath(dashed(city.riverCurrents, bs * 0.10, bs * 0.30, -t * bs * 0.16), riverPaint(PhoneKit.color(0xB8E4F4, 0.10 + detail * 0.12), math.max(1.0, street * 0.035)));
    }
    canvas.drawPath(city.riverGlints, _stroke(PhoneKit.color(0xCBEEFF, 0.22 + detail * 0.22), math.max(0.85, street * 0.040), cap: StrokeCap.round));
    if (motion && detail > 0.08) {
      canvas.drawPath(dashed(city.riverGlints, bs * 0.045, bs * 0.19, -t * bs * 0.34),
          _stroke(Color.fromRGBO(255, 255, 255, 0.10 + 0.12 * detail), math.max(0.7, street * 0.026), cap: StrokeCap.round));
    }
    canvas.drawPath(city.bridges, _stroke(PhoneKit.color(0x080A0D), street * 1.72));
    canvas.drawPath(city.bridges, _stroke(PhoneKit.color(0x4A5563), street * 1.46));
    canvas.drawPath(city.bridges, _stroke(avenue, street * 1.18));
    canvas.drawPath(dashed(city.bridges, street * 0.55, street * 0.95, 0), _stroke(PhoneKit.color(0xA9B7C7, 0.34), math.max(0.85, street * 0.055)));
    canvas.restore();
    canvas.drawRect(
        card,
        Paint()
          ..shader = ui.Gradient.linear(card.topCenter, card.bottomCenter, const [Color.fromRGBO(0, 0, 0, 0.22), Color(0x00000000), Color.fromRGBO(0, 0, 0, 0.18)], const [0, 0.5, 1]));

    final labelAlpha = 0.62 * (1 - 0.44 * smoothstep(0.75, 1.1, z / math.max(s, 0.01)));
    if (labelAlpha > 0.02) {
      final font = PhoneKit.font(12 * s, FontWeight.w600).tracking(1.35 * s);
      for (final l in city.labels) {
        if (!view.inflate(200).contains(l.at)) continue;
        MacText.draw(canvas, l.text, font, Color.fromRGBO(255, 255, 255, labelAlpha), T(l.at));
      }
    }

    // Route: walked part solid, the next legs dotted ahead of the dot.
    final li = PhoneKit.lastIndex(p.starts, t);
    final sNow = _walked(p, t);
    final ahead = li + 1 < p.stops.length ? p.stops[li + 1].sEnd : (p.stops.isEmpty ? p.total : p.stops.last.sEnd);
    final ta = z * ct, tb = -z * st, tc = z * st, td = z * ct;
    final screenM = Float64List(16)
      ..[0] = ta
      ..[1] = tc
      ..[4] = tb
      ..[5] = td
      ..[10] = 1
      ..[12] = card.center.dx - (ta * cam.dx + tb * cam.dy)
      ..[13] = card.center.dy - (tc * cam.dx + td * cam.dy)
      ..[15] = 1;
    Path toScreen(Path world) => world.transform(screenM);

    if (ahead > sNow + 0.0001 * p.total) {
      final dots = toScreen(_trim(city, sNow, ahead));
      final paint = Paint()..color = const Color.fromRGBO(255, 255, 255, 0.55);
      for (final m in dots.computeMetrics()) {
        for (var d = 0.0; d <= m.length; d += 11 * s) {
          final tan = m.getTangentForOffset(d);
          if (tan != null) canvas.drawCircle(tan.position, 2.25 * s, paint);
        }
      }
    }
    if (sNow > 0.0001 * p.total) {
      final walked = toScreen(_trim(city, 0, sNow));
      canvas.drawPath(walked, _stroke(route.alpha(0.16).color, 22 * s, cap: StrokeCap.round, join: StrokeJoin.round));
      canvas.drawPath(walked, _stroke(routeCasing.color, 11 * s, cap: StrokeCap.round, join: StrokeJoin.round));
      canvas.drawPath(walked, _stroke(route.color, 6.5 * s, cap: StrokeCap.round, join: StrokeJoin.round));
    }
    if (city.route.isNotEmpty) {
      final q = T(city.route.last);
      if (card.inflate(40 * s).contains(q)) drawFlag(canvas, q, s, li == p.stops.length - 1);
    }
    if (li >= 1) {
      for (var k = math.max(0, li - 30); k < li; k++) {
        final q = T(p.stops[k].pin);
        if (!card.inflate(20).contains(q)) continue;
        drawMarker(canvas, q, s, 0.9);
      }
    }
    if (li >= 0) {
      final stp = p.stops[li];
      final q = T(stp.pin);
      final landAt = stp.start - 0.12;
      final rk = (t - landAt) / 0.7;
      if (rk > 0 && rk < 1 && motion) {
        final r = (8 + 34 * Ease.outCubic(rk)) * s;
        canvas.drawOval(Rect.fromCenter(center: q, width: 2 * r, height: r), _stroke(pinInk.alpha(0.7 * (1 - rk)).color, 2 * s));
      }
      final settle = smoothstep(stp.next - 0.3, stp.next, t);
      if (settle > 0) drawMarker(canvas, q, s, 0.9 * settle);
      if (settle < 1) {
        final age = t - (stp.start - 0.42);
        final drop = motion ? Ease.spring(age, response: 0.42, damping: 0.55) : smoothstep(0, 0.3, age);
        drawPin(canvas, q, (1 - drop) * 70 * s, 1 - 0.4 * settle, smoothstep(0, 0.12, age) * (1 - settle), s);
      }
    }
    final (pos, _) = city.along(sNow);
    final ahead1 = city.along(sNow + 30).$1, behind = city.along(sNow - 30).$1;
    var hd = ahead1 - behind;
    if (hd.distance < 0.01) hd = city.along(sNow + 1).$2;
    final dq = T(pos);
    final hv = Offset(hd.dx * ct - hd.dy * st, hd.dx * st + hd.dy * ct);
    final heading = math.atan2(hv.dy, hv.dx);
    var breathe = 0.0;
    if (motion) {
      for (final (a, b) in p.pulses) {
        if (t >= a && t < b) {
          breathe = (0.5 + 0.5 * math.sin(t * 2 * math.pi / 2.2)) * smoothstep(a, a + 0.6, t) * (1 - smoothstep(b - 0.4, b, t));
          break;
        }
      }
    }
    drawDot(canvas, dq, heading, breathe, s);
    if (li >= 0) {
      if (li >= 1) _drawCallout(canvas, p.stops[li - 1], p, T, t);
      _drawCallout(canvas, p.stops[li], p, T, t);
    }
    canvas.drawRect(card, Paint()..shader = macRadial(card.center, card.height * 0.45, card.width * 0.62, const [Color(0x00000000), Color.fromRGBO(0, 0, 0, 0.32)]));
    _drawChrome(canvas, p, immersive, z, sNow);
    canvas.restore();
    canvas.drawRRect(cardRR.deflate(math.max(1.5 * s, 0.75) / 2), _stroke(const Color.fromRGBO(255, 255, 255, 0.14), math.max(1.5 * s, 0.75)));
  }

  static void drawMarker(Canvas canvas, Offset q, double s, double alpha) {
    final r = 7 * s;
    canvas.drawCircle(q, r + 2 * s, Paint()..color = Color.fromRGBO(255, 255, 255, alpha));
    canvas.drawCircle(q, r, Paint()..color = pinInk.alpha(alpha).color);
  }

  static void drawPin(Canvas canvas, Offset q, double lift, double scale, double alpha, double s) {
    if (alpha <= 0.01) return;
    // `g.opacity` fades each drawing on its own (CoreGraphics alpha), not the pin as one layer.
    final a = alpha.clamp(0.0, 1.0);
    canvas.save();
    final sh = 11 * s * (1 - math.min(lift / (90 * s), 0.6));
    canvas.drawOval(Rect.fromCenter(center: q, width: 2 * sh, height: sh * 0.64), Paint()..color = Color.fromRGBO(0, 0, 0, 0.35 * a));
    canvas.translate(q.dx, q.dy - lift);
    canvas.scale(scale);
    final r = 13 * s, cy = -31 * s;
    final pin = Path()
      ..moveTo(0, 0)
      ..lineTo(-r * 0.62, cy + r * 0.62)
      ..arcTo(Rect.fromCircle(center: Offset(0, cy), radius: r), 135 * math.pi / 180, 270 * math.pi / 180, false)
      ..close();
    canvas.drawPath(
        pin,
        Paint()
          ..color = Color.fromRGBO(0, 0, 0, a)
          ..shader = ui.Gradient.linear(Offset(0, cy - r), Offset.zero, [PhoneKit.color(0xFF8A7A), pinInk.color]));
    canvas.drawPath(pin, _stroke(Color.fromRGBO(255, 255, 255, 0.9 * a), 1.6 * s));
    canvas.drawCircle(Offset(0, cy), r * 0.38, Paint()..color = Color.fromRGBO(255, 255, 255, a));
    canvas.restore();
  }

  static void drawFlag(Canvas canvas, Offset q, double s, bool lit) {
    final a = lit ? 1.0 : 0.6;
    canvas.drawOval(Rect.fromCenter(center: q, width: 18 * s, height: 6 * s), Paint()..color = Color.fromRGBO(0, 0, 0, 0.35 * a));
    canvas.drawLine(q, Offset(q.dx, q.dy - 34 * s), _stroke(Color.fromRGBO(255, 255, 255, a), 2.4 * s, cap: StrokeCap.round));
    final flag = Path()
      ..moveTo(q.dx, q.dy - 34 * s)
      ..lineTo(q.dx + 22 * s, q.dy - 27 * s)
      ..lineTo(q.dx, q.dy - 20 * s)
      ..close();
    canvas.drawPath(flag, Paint()..color = route.alpha(a).color);
  }

  static void drawDot(Canvas canvas, Offset q, double heading, double breathe, double s) {
    final r = 46 * s;
    const half = 0.48;
    final cone = Path()
      ..moveTo(q.dx, q.dy)
      ..arcTo(Rect.fromCircle(center: q, radius: r), heading - half, 2 * half, false)
      ..close();
    canvas.drawPath(cone, Paint()..shader = macRadial(q, 6 * s, r, [route.alpha(0.5).color, route.alpha(0).color]));
    final hr = (20 + 10 * breathe) * s;
    canvas.drawCircle(q, hr, Paint()..color = route.alpha(0.16 + 0.1 * (1 - breathe)).color);
    canvas.drawCircle(q, 10.5 * s, Paint()..color = const Color(0xFFFFFFFF));
    canvas.drawCircle(q, 7.5 * s, Paint()..color = PhoneKit.color(0x1E9BFF));
  }

  static void _drawCallout(Canvas canvas, _Stop st, MapPrepared p, Offset Function(Offset) T, double t) {
    final s = p.s;
    final inK = smoothstep(st.start - 0.2, st.start + 0.15, t);
    final outK = smoothstep(st.next - 0.4, st.next - 0.1, t);
    final alpha = inK * (1 - outK);
    if (alpha <= 0.01) return;
    final q = T(st.pin);
    final sz = st.callout;
    final card = p.card.deflate(12 * s);
    final tipY = st.above ? q.dy - (pinLift + 2) * s : q.dy + 14 * s;
    var x = q.dx - sz.width / 2;
    var y = st.above ? tipY - pointer * s - sz.height : tipY + pointer * s;
    x = math.min(math.max(x, card.left), card.right - sz.width);
    y = math.min(math.max(y, card.top), card.bottom - sz.height);
    final rect = Rect.fromLTWH(x, y, sz.width, sz.height);
    final tipX = math.min(math.max(q.dx, rect.left + 24 * s), rect.right - 24 * s);
    canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, alpha.clamp(0.0, 1.0)));
    final pop = 0.86 + 0.14 * Ease.outBack(inK, 1.4) - 0.06 * outK;
    canvas.translate(tipX, tipY);
    canvas.scale(pop);
    canvas.translate(-tipX, -tipY);
    final rr = RRect.fromRectAndRadius(rect, Radius.circular(18 * s));
    final edgeY = st.above ? rect.bottom : rect.top;
    final shape = Path()
      ..addRRect(rr)
      ..moveTo(tipX - 11 * s, edgeY)
      ..lineTo(tipX, tipY)
      ..lineTo(tipX + 11 * s, edgeY)
      ..close();
    canvas.drawPath(shape, Paint()..color = calloutFill.color);
    canvas.drawRRect(rr.deflate(math.max(s, 0.5) / 2), _stroke(const Color.fromRGBO(255, 255, 255, 0.1), math.max(s, 0.5)));
    MacText.draw(canvas, st.header, PhoneKit.font(12.5 * s, FontWeight.w700).tracking(1.2 * s), route.color, Offset(rect.left + 16 * s, rect.top + 21 * s), anchor: MacAnchor.leading);
    PhoneKit.paint(canvas, st.para, Offset(rect.left + 16 * s, rect.top + 34 * s), t,
        dim: const Color.fromRGBO(255, 255, 255, 0.32), lit: const Color(0xFFFFFFFF), hot: hot.color, afterglow: 0.5);
    canvas.restore();
  }

  static void _drawChrome(Canvas canvas, MapPrepared p, bool immersive, double z, double sNow) {
    final s = p.hud;
    final card = p.card;
    final left = math.max(p.total - sNow, 0) * metersPerUnit;
    final dist = left >= 1000 ? '${(left / 1000).toStringAsFixed(1)} km left' : '${(left / 10).truncate() * 10} m left';
    final chipFont = PhoneKit.font(14 * s, FontWeight.w600), subFont = PhoneKit.font(13 * s, FontWeight.w400);
    final String first;
    final String second;
    if (immersive) {
      first = '';
      second = dist;
    } else {
      first = 'Walking';
      second = '  ·  $dist';
    }
    final w1 = first.isEmpty ? 0.0 : MacText.measure(first, chipFont).width;
    final w2 = MacText.measure(second, subFont).width;
    final chipY = immersive ? card.bottom - 68 * s : card.top + 16 * s;
    final chip = Rect.fromLTWH(card.left + 16 * s, chipY, w1 + w2 + 42 * s, 30 * s);
    canvas.drawRRect(RRect.fromRectAndRadius(chip, Radius.circular(15 * s)), Paint()..color = PhoneKit.color(0x0D121B, 0.9));
    final gc = Offset(chip.left + 18 * s, chip.center.dy);
    canvas.drawCircle(gc, 6 * s, Paint()..color = route.alpha(0.35).color);
    canvas.drawCircle(gc, 3.5 * s, Paint()..color = route.color);
    if (first.isNotEmpty) MacText.draw(canvas, first, chipFont, const Color(0xFFFFFFFF), Offset(chip.left + 32 * s, chip.center.dy), anchor: MacAnchor.leading);
    MacText.draw(canvas, second, subFont, Color.fromRGBO(255, 255, 255, immersive ? 0.84 : 0.62), Offset(chip.left + 32 * s + w1, chip.center.dy), anchor: MacAnchor.leading);

    final ptPerMeter = z / metersPerUnit;
    var meters = 50.0;
    for (final c in const [50.0, 100.0, 200.0, 250.0, 500.0, 1000.0]) {
      if (c * ptPerMeter <= 120 * s) meters = c;
    }
    final len = meters * ptPerMeter;
    final base = Offset(card.left + 20 * s, card.bottom - 20 * s);
    final bar = Path()
      ..moveTo(base.dx, base.dy - 6 * s)
      ..lineTo(base.dx, base.dy)
      ..lineTo(base.dx + len, base.dy)
      ..lineTo(base.dx + len, base.dy - 6 * s);
    canvas.drawPath(bar, _stroke(const Color.fromRGBO(0, 0, 0, 0.5), 4 * s, cap: StrokeCap.round, join: StrokeJoin.round));
    canvas.drawPath(bar, _stroke(const Color.fromRGBO(255, 255, 255, 0.85), 1.8 * s, cap: StrokeCap.round, join: StrokeJoin.round));
    final ml = meters >= 1000 ? '${(meters / 1000).toStringAsFixed(0)} km' : '${meters.toStringAsFixed(0)} m';
    MacText.draw(canvas, ml, PhoneKit.font(11 * s, FontWeight.w600), const Color.fromRGBO(255, 255, 255, 0.85), Offset(base.dx + len + 7 * s, base.dy - 3 * s), anchor: MacAnchor.leading);

    final cc = Offset(card.right - 34 * s, card.bottom - 34 * s);
    final cr = 17 * s;
    canvas.drawCircle(cc, cr, Paint()..color = PhoneKit.color(0x0D121B, 0.9));
    canvas.save();
    canvas.translate(cc.dx, cc.dy);
    canvas.rotate(p.theta);
    final north = Path()
      ..moveTo(0, -cr * 0.78)
      ..lineTo(cr * 0.26, 0)
      ..lineTo(-cr * 0.26, 0)
      ..close();
    final south = Path()
      ..moveTo(0, cr * 0.78)
      ..lineTo(cr * 0.26, 0)
      ..lineTo(-cr * 0.26, 0)
      ..close();
    canvas.drawPath(north, Paint()..color = pinInk.color);
    canvas.drawPath(south, Paint()..color = const Color.fromRGBO(255, 255, 255, 0.55));
    canvas.restore();
  }
}
