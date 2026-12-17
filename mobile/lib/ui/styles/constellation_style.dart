import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../color_utils.dart';
import 'effect_stage.dart';
import 'style_paint_utils.dart';

/// Constellation: every lyric phrase is traced across a deep star-filled sky as a growing
/// constellation. Upcoming stars shimmer faintly ahead of the line; each sung word ignites its
/// star with a nova burst, orbital ring, connecting star-thread and crisp glowing label beside
/// the star tip before the figure fades and drifts softly into space.
class ConstellationStage extends StatelessWidget {
  const ConstellationStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) {
    final layout = _constellationLayoutFor(args);
    return SizedBox(
      width: args.canvas.width,
      height: args.canvas.height,
      child: RepaintBoundary(
        child: CustomPaint(
          size: args.canvas,
          painter: _ConstellationPainter(args: args, layout: layout),
        ),
      ),
    );
  }
}

const double _appearLead = 0.5;
const double _linkTime = 0.25;
const double _flare = 0.6;
const double _leave = 0.9;
final double _flareFloor = math.exp(-5.5 * _flare);

class _RealConstellation {
  const _RealConstellation({
    required this.name,
    required this.subtitle,
    required this.stars,
    required this.edges,
  });

  final String name;
  final String subtitle;
  final List<(double x, double y, double mag)> stars;
  final List<(int, int)> edges;
}

const List<_RealConstellation> _realConstellations = [
  _RealConstellation(name: 'ARIES', subtitle: 'THE RAM', stars: [
    (0.10, -0.04, 0.18), (-0.26, -0.28, 0.48), (-0.54, -0.44, 0.68),
    (0.48, -0.36, 0.76), (0.88, 0.04, 0.80), (0.62, 0.42, 0.88), (0.26, 0.24, 0.86),
  ], edges: [(0, 1), (1, 2), (1, 3), (3, 4), (4, 5), (5, 0), (0, 6)]),
  _RealConstellation(name: 'CANCER', subtitle: 'THE CRAB', stars: [
    (-0.76, 0.36, 0.72), (0.14, 0.26, 0.52), (0.06, -0.14, 0.58),
    (0.72, -0.52, 0.78), (-0.52, -0.56, 0.78), (0.86, 0.16, 0.88),
    (-0.18, -0.82, 0.86), (0.44, 0.72, 0.84),
  ], edges: [(0, 1), (1, 2), (2, 4), (1, 5), (1, 3), (2, 6), (1, 7)]),
  _RealConstellation(name: 'LIBRA', subtitle: 'THE SCALES', stars: [
    (-0.44, -0.72, 0.48), (-0.72, -0.24, 0.52), (0.64, 0.56, 0.62),
    (0.14, 0.12, 0.68), (0.30, -0.16, 0.76), (0.44, 0.82, 0.78),
    (-0.18, 0.64, 0.84), (0.86, 0.06, 0.84),
  ], edges: [(0, 1), (0, 4), (1, 3), (4, 3), (3, 2), (3, 5), (2, 5), (1, 6), (2, 7)]),
  _RealConstellation(name: 'CASSIOPEIA', subtitle: 'THE QUEEN', stars: [
    (-0.78, -0.38, 0.48), (-0.36, 0.10, 0.24), (0.02, -0.38, 0.30),
    (0.42, 0.18, 0.48), (0.82, -0.30, 0.54), (-0.10, 0.56, 0.82),
    (0.52, 0.68, 0.82), (0.24, -0.08, 0.86),
  ], edges: [(0, 1), (1, 2), (2, 3), (3, 4), (1, 5), (3, 6), (2, 7)]),
  _RealConstellation(name: 'CYGNUS', subtitle: 'THE SWAN', stars: [
    (-0.20, -0.86, 0.14), (0.02, 0.02, 0.38), (0.68, -0.10, 0.44),
    (-0.62, -0.08, 0.54), (0.12, 0.88, 0.38), (-0.08, 0.52, 0.76),
    (0.56, 0.24, 0.72), (0.50, 0.50, 0.82), (-0.34, 0.74, 0.80),
  ], edges: [(0, 1), (1, 4), (3, 1), (1, 2), (2, 6), (6, 7), (7, 4), (1, 5), (5, 8), (8, 4)]),
  _RealConstellation(name: 'LYRA', subtitle: 'THE LYRE', stars: [
    (0.00, -0.78, 0.10), (-0.28, -0.28, 0.62), (-0.22, 0.02, 0.58),
    (-0.05, 0.35, 0.62), (-0.35, 0.65, 0.52), (0.25, 0.55, 0.46),
    (0.18, 0.18, 0.62), (0.22, -0.20, 0.58), (0.44, -0.44, 0.82), (0.38, 0.74, 0.86),
  ], edges: [(0, 1), (1, 2), (2, 3), (2, 4), (4, 3), (3, 5), (5, 6), (6, 2), (1, 7), (7, 6), (7, 8), (5, 9)]),
  _RealConstellation(name: 'GEMINI', subtitle: 'THE TWINS', stars: [
    (0.34, -0.86, 0.34), (0.04, -0.42, 0.24), (-0.16, 0.84, 0.44),
    (-0.04, 0.22, 0.58), (0.38, 0.06, 0.64), (-0.44, 0.26, 0.68),
    (-0.54, 0.56, 0.78), (0.60, 0.54, 0.78), (0.12, 0.56, 0.82), (-0.64, -0.06, 0.82),
  ], edges: [(0, 1), (1, 3), (3, 2), (0, 4), (4, 3), (1, 5), (5, 6), (4, 7), (3, 8), (1, 9)]),
  _RealConstellation(name: 'PISCES', subtitle: 'THE FISH', stars: [
    (0.05, 0.45, 0.42), (-0.66, -0.42, 0.44), (-0.78, -0.15, 0.62),
    (-0.10, -0.68, 0.68), (-0.45, -0.72, 0.62), (0.28, 0.15, 0.68),
    (0.60, 0.25, 0.72), (0.78, 0.55, 0.68), (0.55, 0.82, 0.78), (0.15, 0.92, 0.68),
  ], edges: [(0, 1), (1, 2), (1, 3), (3, 4), (0, 5), (5, 6), (6, 7), (7, 8), (8, 9)]),
  _RealConstellation(name: 'LEO', subtitle: 'THE LION', stars: [
    (-0.86, 0.48, 0.14), (-0.50, 0.22, 0.62), (-0.28, -0.04, 0.28),
    (-0.04, -0.22, 0.62), (-0.18, -0.48, 0.68), (-0.42, -0.68, 0.54),
    (0.22, -0.28, 0.44), (0.48, -0.12, 0.54), (0.92, -0.20, 0.24),
    (0.66, 0.28, 0.82), (0.20, 0.50, 0.86),
  ], edges: [(0, 1), (1, 2), (2, 3), (3, 4), (4, 5), (2, 6), (6, 7), (7, 8), (3, 6), (6, 9), (6, 10)]),
  _RealConstellation(name: 'ORION', subtitle: 'THE HUNTER', stars: [
    (-0.42, -0.62, 0.14), (0.42, -0.58, 0.34), (-0.18, 0.00, 0.44),
    (0.00, 0.02, 0.34), (0.18, 0.04, 0.44), (-0.36, 0.68, 0.40),
    (0.42, 0.72, 0.10), (0.02, -0.30, 0.58), (-0.30, 0.30, 0.52),
    (0.02, -0.78, 0.66), (0.64, -0.20, 0.78), (-0.76, -0.06, 0.80),
  ], edges: [(0, 7), (7, 1), (0, 2), (1, 4), (2, 3), (3, 4), (2, 5), (4, 6), (5, 6), (3, 8), (2, 8), (1, 7), (7, 9), (0, 11), (1, 10)]),
  _RealConstellation(name: 'URSA MAJOR', subtitle: 'THE GREAT BEAR', stars: [
    (-0.84, -0.42, 0.28), (-0.72, 0.10, 0.38), (-0.36, 0.20, 0.44),
    (-0.22, -0.18, 0.54), (0.12, -0.25, 0.28), (0.42, -0.20, 0.34),
    (0.80, -0.05, 0.34), (-0.96, 0.28, 0.74), (0.10, -0.62, 0.78),
    (0.08, -0.12, 0.84), (0.66, 0.42, 0.86), (-0.50, 0.60, 0.84), (0.36, -0.68, 0.72),
  ], edges: [(0, 1), (1, 2), (2, 3), (3, 0), (3, 4), (4, 5), (5, 6), (1, 7), (4, 8), (5, 12), (6, 10), (1, 11), (2, 11), (4, 9)]),
  _RealConstellation(name: 'SAGITTARIUS', subtitle: 'THE ARCHER', stars: [
    (-0.16, -0.46, 0.42), (-0.46, -0.10, 0.52), (-0.56, 0.34, 0.28),
    (-0.10, 0.20, 0.42), (0.26, -0.18, 0.32), (0.42, -0.02, 0.58),
    (0.18, -0.38, 0.56), (0.56, 0.30, 0.58), (0.12, 0.52, 0.62),
    (0.56, -0.48, 0.52), (0.74, -0.20, 0.68), (0.68, -0.62, 0.62), (0.90, -0.42, 0.80),
  ], edges: [(1, 2), (2, 3), (3, 1), (3, 8), (1, 0), (0, 6), (6, 4), (4, 5), (5, 7), (4, 7), (7, 8), (0, 1), (4, 9), (9, 11), (11, 10), (10, 12), (5, 10)]),
  _RealConstellation(name: 'DRACO', subtitle: 'THE DRAGON', stars: [
    (-0.84, 0.16, 0.34), (-0.72, -0.18, 0.38), (-0.56, -0.44, 0.42),
    (-0.46, -0.14, 0.48), (-0.30, 0.22, 0.52), (-0.12, 0.46, 0.44),
    (0.14, 0.34, 0.54), (0.34, 0.02, 0.40), (0.28, -0.34, 0.46),
    (0.50, -0.54, 0.32), (0.76, -0.42, 0.48), (0.88, -0.68, 0.26), (0.68, -0.78, 0.44), (-0.08, -0.02, 0.64),
  ], edges: [(0, 1), (1, 2), (2, 3), (3, 0), (3, 4), (4, 5), (5, 6), (6, 7), (7, 8), (8, 9), (9, 10), (10, 11), (11, 12), (12, 9), (7, 13)]),
  _RealConstellation(name: 'SCORPIUS', subtitle: 'THE SCORPION', stars: [
    (-0.04, 0.04, 0.12), (-0.26, -0.56, 0.42), (0.06, -0.46, 0.48),
    (0.26, -0.22, 0.68), (-0.44, -0.70, 0.62), (0.06, -0.14, 0.74),
    (0.24, 0.30, 0.58), (0.16, 0.56, 0.52), (0.06, 0.78, 0.58),
    (0.36, 0.88, 0.52), (0.64, 0.82, 0.62), (0.84, 0.60, 0.42),
    (0.86, 0.34, 0.62), (0.74, 0.04, 0.52), (0.60, -0.12, 0.28), (0.52, -0.24, 0.58),
  ], edges: [(4, 1), (1, 2), (2, 3), (3, 0), (2, 5), (0, 6), (6, 7), (7, 8), (8, 9), (9, 10), (10, 11), (11, 12), (12, 13), (13, 14), (14, 15), (0, 5), (0, 3)]),
];

class _StarNode {
  const _StarNode({
    required this.word,
    required this.pos,
    required this.labelOffset,
    required this.labelAbove,
    required this.maxFitScale,
    required this.size,
  });

  final LyricWord word;
  final Offset pos;
  final Offset labelOffset;
  final bool labelAbove;
  final double maxFitScale;
  final double size;
}

class _ConstellationFigure {
  _ConstellationFigure({
    required this.name,
    required this.subtitle,
    required this.start,
    required this.end,
    required this.leave,
    required this.guideStars,
    required this.guideEdges,
    required this.stars,
    required this.drift,
  });

  final String name;
  final String subtitle;
  final double start;
  double end;
  double leave;
  final List<(Offset pos, double size)> guideStars;
  final List<(int, int)> guideEdges;
  final List<_StarNode> stars;
  final Offset drift;
}

class _Speck {
  const _Speck(this.pos, this.r, this.phase, this.tint);
  final Offset pos;
  final double r;
  final double phase;
  final double tint;
}

class _Meteor {
  const _Meteor(this.time, this.start, this.drift);
  final double time;
  final Offset start;
  final Offset drift;
}

class _ConstellationLayout {
  const _ConstellationLayout({
    required this.figures,
    required this.specks,
    required this.dust,
    required this.galaxy,
    required this.meteors,
    required this.rests,
    required this.fontSize,
    required this.fontFamily,
    required this.unit,
  });

  final List<_ConstellationFigure> figures;
  final List<_Speck> specks;
  final List<Path> dust;
  final List<Path> galaxy;
  final List<_Meteor> meteors;
  final List<(double, double)> rests;
  final double fontSize;
  final String? fontFamily;
  final double unit;
}

final Map<String, _ConstellationLayout> _constellationCache = <String, _ConstellationLayout>{};

_ConstellationLayout _constellationLayoutFor(EffectStageArgs args) {
  final W = args.canvas.width;
  final H = args.canvas.height;
  final key = '${W.toStringAsFixed(1)}x${H.toStringAsFixed(1)}|'
      '${args.settings.textScale.toStringAsFixed(2)}|${args.settings.font.name}|'
      '${args.preview ? 1 : 0}|${args.settings.reduceMotion ? 1 : 0}|'
      '${identityHashCode(args.lyrics)}';
  final hit = _constellationCache[key];
  if (hit != null) return hit;

  final unit = math.max(math.min(W / 1512.0, H / 560.0), 0.18);
  final typeScale = math.min(W / 1100.0, H / 550.0);
  final scale = args.preview ? 1.0 : args.settings.textScale.clamp(0.65, 1.45).toDouble();
  final fontSize = math.min(H * 0.086, math.max(10.0, 38.0 * typeScale * scale * (args.preview ? 1.25 : 1.0)));
  final family = args.settings.font.family;
  final immersive = !args.preview && !args.settings.reduceMotion;

  const skySeed = 0x57A4F1E;
  double skyRand(int a, int b) => hashUnit(a, b, 21, skySeed);
  double skyRange(int a, int b, double lo, double hi) => lo + (hi - lo) * skyRand(a, b);

  final speckCount = args.settings.reduceMotion ? 24 : (args.preview ? 44 : 88);
  final specks = List<_Speck>.generate(speckCount, (i) {
    return _Speck(
      Offset(skyRange(i, 1, 0, W), skyRange(i, 2, 0, H)),
      skyRange(i, 3, 0.52, 1.65) * math.max(unit, 0.5),
      skyRange(i, 4, 0, math.pi * 2),
      skyRand(i, 5),
    );
  });

  final dustCount = args.preview ? 180 : 620;
  final dust = List<Path>.generate(5, (_) => Path());
  for (var i = 0; i < dustCount; i++) {
    final along = skyRand(i, 11);
    final scatter = (skyRand(i, 12) + skyRand(i, 13) - 1.0) * H * 0.34;
    final x = W * along;
    final y = i % 4 == 0 ? H * skyRand(i, 14) : H * (0.72 - 0.43 * along) + scatter + math.sin(along * 6.0) * H * 0.09;
    final r = (0.26 + 1.25 * math.pow(skyRand(i, 15), 3.6)) * math.max(unit, 0.49);
    dust[i % dust.length].addOval(Rect.fromCircle(center: Offset(x, y), radius: r));
  }

  final galaxy = List<Path>.generate(5, (_) => Path());
  if (immersive) {
    for (var i = 0; i < 650; i++) {
      final arm = (i % 4) * math.pi / 2;
      final r = math.pow(skyRand(i, 21), 1.1).toDouble();
      final spread = (skyRand(i, 22) + skyRand(i, 23) - 1.0) * (0.15 + 0.69 * r);
      final angle = arm + r * 5.4 + spread;
      final gx = math.cos(angle) * r * W * 0.46;
      final gy = math.sin(angle) * r * H * 0.24;
      const rotation = -0.27;
      final c = Offset(
        W * 0.54 + gx * math.cos(rotation) - gy * math.sin(rotation),
        H * 0.52 + gx * math.sin(rotation) + gy * math.cos(rotation),
      );
      final s = (0.31 + 1.29 * math.pow(skyRand(i, 24), 3.4)) * math.max(unit, 0.5);
      galaxy[i % galaxy.length].addOval(Rect.fromCircle(center: c, radius: s));
    }
  }

  final meteors = <_Meteor>[];
  final duration = args.lyrics.lines.isEmpty
      ? 30.0
      : args.lyrics.lines.fold<double>(0.0, (m, l) => math.max(m, math.max(l.end, l.words.isEmpty ? 0 : l.words.last.end)));
  var mIdx = 0;
  var nextMeteor = skyRange(mIdx, 30, 2.4, 4.8);
  while (immersive && nextMeteor < math.min(duration + 4, 3600)) {
    meteors.add(_Meteor(
      nextMeteor,
      Offset(W * skyRange(mIdx, 31, 0.21, 0.88), H * skyRange(mIdx, 32, 0.05, 0.57)),
      Offset(-W * skyRange(mIdx, 33, 0.09, 0.17), H * skyRange(mIdx, 34, 0.09, 0.20)),
    ));
    nextMeteor += skyRange(mIdx, 35, 5.6, 9.8);
    mIdx++;
  }

  final figures = <_ConstellationFigure>[];
  final safeLeft = W * 0.14;
  final safeRight = W * 0.86;
  final safeTop = H * 0.17;
  final safeBottom = H * 0.83;
  final safeSpanX = math.max(40.0, safeRight - safeLeft);
  final safeSpanY = math.max(40.0, safeBottom - safeTop);
  var lastName = '';

  _RealConstellation pickReal(int count, int fi, double pickRnd) {
    final cands = _realConstellations.where((c) => c.stars.length >= count).toList();
    List<_RealConstellation> pool;
    if (cands.isEmpty) {
      pool = (_realConstellations.toList()..sort((a, b) => b.stars.length.compareTo(a.stars.length))).take(3).toList();
    } else if (count <= 7) {
      final compact = cands.where((c) => c.stars.length <= 10).toList();
      pool = compact.isEmpty ? cands : compact;
    } else if (count <= 11) {
      final mid = cands.where((c) => c.stars.length <= 13).toList();
      pool = mid.isEmpty ? cands : mid;
    } else {
      pool = cands;
    }
    final nonRepeat = pool.where((c) => c.name != lastName).toList();
    final source = nonRepeat.isEmpty ? pool : nonRepeat;
    final picked = source[(fi + (pickRnd * source.length).floor()) % source.length];
    lastName = picked.name;
    return picked;
  }

  List<int> walkStars(_RealConstellation c, int count) {
    final total = c.stars.length;
    if (total == 0) return [];
    final adj = List.generate(total, (_) => <int>[]);
    for (final e in c.edges) {
      if (e.$1 < total && e.$2 < total) {
        adj[e.$1].add(e.$2);
        adj[e.$2].add(e.$1);
      }
    }
    var startIdx = 0;
    var bestScore = double.infinity;
    for (var i = 0; i < total; i++) {
      final sc = c.stars[i].$1 + c.stars[i].$2 * 0.55;
      if (sc < bestScore) {
        bestScore = sc;
        startIdx = i;
      }
    }
    final visited = <int>{startIdx};
    final order = <int>[startIdx];
    var cur = startIdx;
    while (order.length < math.min(count, total)) {
      final neigh = adj[cur].where((x) => !visited.contains(x)).toList();
      final candList = neigh.isNotEmpty ? neigh : [for (var i = 0; i < total; i++) if (!visited.contains(i)) i];
      if (candList.isEmpty) break;
      int nextNode = candList.first;
      var bestDist = double.infinity;
      for (final x in candList) {
        final dist = math.sqrt(math.pow(c.stars[x].$1 - c.stars[cur].$1, 2) + math.pow(c.stars[x].$2 - c.stars[cur].$2, 2));
        if (dist < bestDist) {
          bestDist = dist;
          nextNode = x;
        }
      }
      visited.add(nextNode);
      order.add(nextNode);
      cur = nextNode;
    }
    return order;
  }

  for (final line in args.lyrics.lines) {
    final words = line.words;
    if (words.isEmpty) continue;
    final widths = <double>[];
    for (final w in words) {
      final tp = textPainterFor(w.display, size: fontSize, fontFamily: family, weight: FontWeight.w700);
      widths.add(math.max(1.0, tp.width));
      tp.dispose();
    }
    var first = 0;
    while (first < words.length) {
      final fi = figures.length;
      double r(int step) => hashUnit(fi, first + step, words.length, 0xC0457);
      final chunkMax = math.min(15, words.length - first);
      final c = pickReal(chunkMax, fi, r(1));
      final count = math.min(chunkMax, c.stars.length);
      final limit = first + count;

      final minSX = c.stars.map((s) => s.$1).reduce(math.min);
      final maxSX = c.stars.map((s) => s.$1).reduce(math.max);
      final minSY = c.stars.map((s) => s.$2).reduce(math.min);
      final maxSY = c.stars.map((s) => s.$2).reduce(math.max);
      final spanSX = math.max(0.35, maxSX - minSX);
      final spanSY = math.max(0.35, maxSY - minSY);
      final rot = -0.10 + 0.20 * r(2);
      final cosR = math.cos(rot), sinR = math.sin(rot);
      final shiftX = (-0.04 + 0.08 * r(3)) * W;
      final shiftY = (fi.isEven ? -0.025 : 0.025) * H;

      final guideStars = <(Offset, double)>[];
      var cenX = 0.0, cenY = 0.0;
      for (final st in c.stars) {
        final nx = ((st.$1 - minSX) / spanSX) - 0.5;
        final ny = ((st.$2 - minSY) / spanSY) - 0.5;
        final rx = nx * cosR - ny * sinR;
        final ry = nx * sinR + ny * cosR;
        final pt = Offset(
          (W * 0.5 + shiftX + rx * safeSpanX).clamp(safeLeft, safeRight).toDouble(),
          (H * 0.50 + shiftY + ry * safeSpanY).clamp(safeTop, safeBottom).toDouble(),
        );
        cenX += pt.dx;
        cenY += pt.dy;
        guideStars.add((pt, math.max(0.75, 1.35 - st.$3 * 0.55)));
      }
      final cen = Offset(cenX / math.max(1, guideStars.length), cenY / math.max(1, guideStars.length));
      final walk = walkStars(c, count);
      final placedRects = <Rect>[];
      final stars = <_StarNode>[];
      for (var i = 0; i < count; i++) {
        final gs = guideStars[walk[i % walk.length]];
        final mw = widths[first + i];
        final fitScale = math.min(1.0, (W * 0.42) / math.max(1.0, mw * 1.46));
        final dyMag = fontSize * 0.96;
        final cands = [
          Offset(0, -dyMag),
          Offset(0, dyMag),
          Offset(mw * 0.34, -dyMag * 0.78),
          Offset(-mw * 0.34, -dyMag * 0.78),
          Offset(mw * 0.34, dyMag * 0.78),
          Offset(-mw * 0.34, dyMag * 0.78),
        ];
        var best = gs.$1.dy < cen.dy ? cands[0] : cands[1];
        var bestPen = double.infinity;
        final estW = mw * 0.85 * fitScale;
        final estH = fontSize * 0.95 * fitScale;
        for (final off in cands) {
          final lx = gs.$1.dx + off.dx, ly = gs.$1.dy + off.dy;
          final rect = Rect.fromCenter(center: Offset(lx, ly), width: estW, height: estH);
          var pen = 0.0;
          if (rect.left < W * 0.04) pen += (W * 0.04 - rect.left) * 8;
          if (rect.right > W * 0.96) pen += (rect.right - W * 0.96) * 8;
          if (rect.top < 12) pen += (12 - rect.top) * 8;
          if (rect.bottom > H - 12) pen += (rect.bottom - (H - 12)) * 8;
          for (final pr in placedRects) {
            final inf = pr.inflate(6);
            if (inf.overlaps(rect)) {
              final inter = inf.intersect(rect);
              pen += inter.width * inter.height * 0.25;
            }
          }
          if (((lx - gs.$1.dx) * (gs.$1.dx - cen.dx) + (ly - gs.$1.dy) * (gs.$1.dy - cen.dy)) > 0) pen -= 18;
          if (pen < bestPen) {
            bestPen = pen;
            best = off;
          }
        }
        final lx = (gs.$1.dx + best.dx).clamp(W * 0.08 + estW * 0.45, W * 0.92 - estW * 0.45).toDouble();
        final ly = (gs.$1.dy + best.dy).clamp(estH * 0.7, H - estH * 0.7).toDouble();
        placedRects.add(Rect.fromCenter(center: Offset(lx, ly), width: estW, height: estH));
        stars.add(_StarNode(
          word: words[first + i],
          pos: gs.$1,
          labelOffset: Offset(lx - gs.$1.dx, ly - gs.$1.dy),
          labelAbove: ly < gs.$1.dy,
          maxFitScale: fitScale,
          size: gs.$2,
        ));
      }

      final last = words[limit - 1];
      var end = limit < words.length ? words[limit].start : math.max(line.end, last.end);
      if (limit == words.length && line.end > duration && last.end < duration) {
        end = math.max(last.end, duration - _leave);
      }
      final shift = fi.isEven ? -1.0 : 1.0;
      final drift = Offset((-0.02 + 0.04 * r(90)) * W, shift * H * 0.045);
      figures.add(_ConstellationFigure(
        name: c.name,
        subtitle: c.subtitle,
        start: words[first].start,
        end: end,
        leave: _leave,
        guideStars: guideStars,
        guideEdges: c.edges,
        stars: stars,
        drift: drift,
      ));
      first = limit;
    }
  }
  for (var i = 0; i + 1 < figures.length; i++) {
    final onset = figures[i + 1].start;
    figures[i].end = math.min(figures[i].end, onset);
    if (i + 2 < figures.length) {
      final room = (figures[i + 2].start - onset) * 0.8;
      figures[i].leave = math.max(0.015, math.min(_leave, room));
    }
  }

  final rests = <(double, double)>[];
  var previousEnd = 0.0;
  for (final f in figures) {
    if (f.start - _appearLead - previousEnd > 1.0) {
      rests.add((previousEnd, f.start - _appearLead));
    }
    previousEnd = f.end + f.leave;
  }
  if (figures.isNotEmpty) {
    rests.add((figures.last.end + figures.last.leave, double.infinity));
  }

  final built = _ConstellationLayout(
    figures: figures,
    specks: specks,
    dust: dust,
    galaxy: galaxy,
    meteors: meteors,
    rests: rests,
    fontSize: fontSize,
    fontFamily: family,
    unit: unit,
  );
  if (_constellationCache.length >= 4) {
    _constellationCache.remove(_constellationCache.keys.first);
  }
  _constellationCache[key] = built;
  return built;
}

class _ConstellationPainter extends CustomPainter {
  const _ConstellationPainter({required this.args, required this.layout});

  final EffectStageArgs args;
  final _ConstellationLayout layout;

  static final Path _lensStar = (() {
    const pts = [
      Offset(0, -1),
      Offset(0.10, -0.16),
      Offset(0.78, 0),
      Offset(0.09, 0.10),
      Offset(0, 1),
      Offset(-0.09, 0.10),
      Offset(-0.78, 0),
      Offset(-0.10, -0.16),
    ];
    final p = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final pt in pts.skip(1)) {
      p.lineTo(pt.dx, pt.dy);
    }
    return p..close();
  })();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 1 || size.height <= 1) return;
    final t = args.time;
    _drawSky(canvas, size, t);

    var current = -1;
    for (var i = layout.figures.length - 1; i >= 0; i--) {
      if (layout.figures[i].start <= t) {
        current = i;
        break;
      }
    }
    if (current > 0) _drawFigure(canvas, size, layout.figures[current - 1], t);
    if (current >= 0) _drawFigure(canvas, size, layout.figures[current], t);
    if (current + 1 < layout.figures.length && t >= layout.figures[current + 1].start - _appearLead) {
      _drawFigure(canvas, size, layout.figures[current + 1], t);
    }
    for (final r in layout.rests) {
      if (t >= r.$1 && t < r.$2) {
        _drawRest(canvas, size, t, r.$1, r.$2);
        break;
      }
    }
  }

  void _drawSky(Canvas canvas, Size size, double t) {
    final W = size.width;
    final H = size.height;
    final reduce = args.settings.reduceMotion;
    final bg = args.albumBackground;
    final shadow = bg?.shadow.color ?? const Color(0xFF040611);
    final surface = bg?.surface.color ?? const Color(0xFF141136);
    final full = Offset.zero & size;
    canvas.drawRect(
      full,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [mixColor(surface, const Color(0xFF060718), 0.52), mixColor(shadow, const Color(0xFF02030A), 0.55)],
        ).createShader(full),
    );

    const ice = Color(0xFFA3DBFF);
    final hi = args.colors.highlight.color;
    final rose = mixColor(const Color(0xFFFF94CC), hi, 0.22);
    const white = Color(0xFFE8F7FF);

    final core = Offset(W * 0.54, H * 0.52);
    final rad = math.min(W, H) * 0.45;
    canvas.drawOval(
      Rect.fromCircle(center: core, radius: rad),
      Paint()
        ..shader = RadialGradient(
          colors: [withA(rose, 0.16), withA(ice, 0.06), Colors.transparent],
          stops: const [0, 0.5, 1],
        ).createShader(Rect.fromCircle(center: core, radius: rad)),
    );

    final dx = reduce ? 0.0 : math.sin(t * 0.085) * 1.8 * layout.unit;
    final dy = reduce ? 0.0 : math.cos(t * 0.071) * 1.1 * layout.unit;
    canvas.save();
    canvas.translate(dx, dy);
    for (var i = 0; i < layout.dust.length; i++) {
      final depth = i / (layout.dust.length - 1);
      final col = withA(mixColor(ice, rose, depth * 0.65), 0.24 + depth * 0.42);
      canvas.drawPath(layout.dust[i], Paint()..color = col);
    }
    canvas.restore();

    if (!args.preview && !reduce) {
      const galaxyInk = [Color(0xFF5987FF), Color(0xFFA363FF), Color(0xFFFC8FA8), Color(0xFF85CCFF), Color(0xFFF0D1F0)];
      final gx = 4.2 * math.sin(t * 0.072 + 3);
      final gy = 2.4 * math.cos(t * 0.065 + 3);
      canvas.save();
      canvas.translate(gx, gy);
      for (var i = 0; i < layout.galaxy.length; i++) {
        final col = mixColor(galaxyInk[i], hi, 0.19);
        canvas.drawPath(layout.galaxy[i], Paint()..color = withA(col, 0.24 + 0.07 * (i + 1)));
      }
      canvas.restore();
    }

    for (final star in layout.specks) {
      final amp = reduce ? 0.56 : 0.5 + 0.5 * math.sin(t * (1.0 + star.tint) + star.phase);
      final light = mixColor(ice, rose, star.tint);
      final glow = star.r * (2.5 + 2.0 * amp);
      if (star.r > 1.2) {
        canvas.drawCircle(
          star.pos,
          glow,
          Paint()
            ..shader = RadialGradient(
              colors: [withA(light, 0.43 + amp * 0.26), Colors.transparent],
            ).createShader(Rect.fromCircle(center: star.pos, radius: glow)),
        );
        canvas.save();
        canvas.translate(star.pos.dx, star.pos.dy);
        canvas.scale(glow * 0.9, glow * 1.24);
        canvas.drawPath(_lensStar, Paint()..color = withA(light, 0.41 + amp * 0.49));
        canvas.restore();
      }
      canvas.drawCircle(star.pos, star.r * (0.80 + amp * 0.18), Paint()..color = withA(mixColor(white, light, 0.23), 0.60 + 0.35 * amp));
    }

    for (final meteor in layout.meteors) {
      if (t >= meteor.time && t < meteor.time + 1.18) {
        final age = clamp01((t - meteor.time) / 1.18);
        final head = meteor.start + meteor.drift * age;
        final tail = meteor.start + meteor.drift * math.max(0.0, age - 0.39);
        final light = math.sin(math.pi * age);
        canvas.drawLine(
          tail,
          head,
          Paint()
            ..strokeWidth = math.max(1.0, 1.8 * layout.unit)
            ..strokeCap = StrokeCap.round
            ..shader = LinearGradient(
              colors: [Colors.transparent, withA(ice, 0.84 * light)],
            ).createShader(Rect.fromPoints(tail, head)),
        );
        canvas.drawCircle(head, 2.1 * math.max(layout.unit, 0.6), Paint()..color = withA(white, light));
      }
    }
  }

  void _drawFigure(Canvas canvas, Size size, _ConstellationFigure f, double t) {
    final appear = smoothstep(f.start - _appearLead, f.start + 0.2, t);
    final gone = clamp01((t - f.end) / f.leave);
    if (appear <= 0 || gone >= 1) return;
    final fade = (1 - gone) * (1 - gone);
    final reduce = args.settings.reduceMotion;
    final shift = reduce ? 0.0 : easeInOutCubic(gone);
    final delta = f.drift * shift;
    Offset at(_StarNode s) => s.pos + delta;

    final u = layout.unit;
    const icy = Color(0xFF7AC7FF);
    final text = args.colors.text.color;
    final hi = args.colors.highlight.color;
    final ambient = mixColor(icy, hi, 0.45);

    // Real constellation chart guide lines & subtle astronomical badge.
    for (final e in f.guideEdges) {
      if (e.$1 >= f.guideStars.length || e.$2 >= f.guideStars.length) continue;
      final pa = f.guideStars[e.$1].$1 + delta;
      final pb = f.guideStars[e.$2].$1 + delta;
      final d = (pb - pa).distance;
      final dotStep = math.max(4.0, 7.0 * u);
      final steps = math.max(1, (d / dotStep).floor());
      final guidePaint = Paint()
        ..color = withA(ambient, 0.30 * appear * fade)
        ..strokeWidth = math.max(0.75, 1.0 * u)
        ..strokeCap = StrokeCap.round;
      for (var k = 0; k < steps; k += 2) {
        final p0 = Offset.lerp(pa, pb, k / steps)!;
        final p1 = Offset.lerp(pa, pb, math.min(1.0, (k + 0.6) / steps))!;
        canvas.drawLine(p0, p1, guidePaint);
      }
    }
    for (final gs in f.guideStars) {
      canvas.drawCircle(
        gs.$1 + delta,
        math.max(1.3, 1.75 * gs.$2 * math.max(u, 0.55)),
        Paint()..color = withA(icy, 0.42 * appear * fade),
      );
    }
    if (appear > 0.05) {
      final badge = TextPainter(
        text: TextSpan(
          text: '${f.name} · ${f.subtitle}',
          style: TextStyle(
            fontSize: math.max(9.0, layout.fontSize * 0.34),
            fontWeight: FontWeight.w600,
            letterSpacing: 1.6,
            color: withA(icy, 0.34 * appear * fade),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      badge.paint(canvas, Offset((size.width - badge.width) / 2, size.height - math.max(20.0, layout.fontSize * 0.72)));
      badge.dispose();
    }

    // Solo-word leading star tail.
    if (f.stars.length == 1) {
      final s = f.stars.first;
      final c = at(s);
      final dx = size.width * 0.117;
      final dy = size.height * (s.labelAbove ? 0.05 : -0.05);
      final a = Offset(c.dx - dx * 1.85, c.dy - dy * 0.32);
      final b = Offset(c.dx - dx, c.dy + dy);
      final flight = reduce ? 1.0 : smoothstep(f.start - 0.35, f.start, t);
      final path = Path()
        ..moveTo(a.dx, a.dy)
        ..lineTo(a.dx + (b.dx - a.dx) * math.min(1, flight * 2), a.dy + (b.dy - a.dy) * math.min(1, flight * 2));
      if (flight > 0.5) {
        path.lineTo(b.dx + (c.dx - b.dx) * (flight * 2 - 1), b.dy + (c.dy - b.dy) * (flight * 2 - 1));
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.8, u * 1.45)
          ..shader = LinearGradient(
            colors: [withA(icy, 0.23 * fade * appear), withA(ambient, 0.78 * fade * appear)],
          ).createShader(Rect.fromPoints(a, c)),
      );
      canvas.drawCircle(a, math.max(1.0, u * 1.7), Paint()..color = withA(icy, 0.55 * fade * appear));
      canvas.drawCircle(b, math.max(1.0, u * 2.4), Paint()..color = withA(icy, 0.85 * fade * appear * flight));
    }

    // Glowing star-thread links joining ignited stars.
    for (var j = 1; j < f.stars.length; j++) {
      final s = f.stars[j];
      final flight = math.min(_linkTime, s.word.start - f.stars[j - 1].word.start);
      final q = reduce || flight <= 0 ? (t >= s.word.start ? 1.0 : 0.0) : clamp01(1 + (t - s.word.start) / flight);
      if (q <= 0) continue;
      final a = at(f.stars[j - 1]), b = at(s);
      final tip = Offset.lerp(a, b, smoothstep(0, 1, q))!;
      final accent = mixColor(hi, icy, 0.40);
      canvas.drawLine(
        a,
        tip,
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = math.max(1.5, 6.2 * u)
          ..color = withA(accent, 0.13 * fade),
      );
      canvas.drawLine(
        a,
        tip,
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = math.max(0.8, 1.2 * u)
          ..shader = LinearGradient(
            colors: [withA(icy, 0.32 * fade), withA(accent, 0.87 * fade)],
          ).createShader(Rect.fromPoints(a, tip)),
      );
      if (!reduce && q < 1) {
        final r = math.max(1.0, 2.8 * u * math.sin(q * math.pi));
        canvas.drawCircle(tip, r, Paint()..color = withA(accent, fade * math.sin(q * math.pi)));
      }
    }

    // Star nodes + crisp typography: newest arrived word pops BIGGEST, prior words shrink smaller.
    final pendingLabels = <({TextPainter tp, Offset anchor, double scale})>[];
    for (var j = 0; j < f.stars.length; j++) {
      final s = f.stars[j];
      final c = at(s);
      final age = t - s.word.start;
      final ign = smoothstep(-0.04, 0.03, age);
      final faintR = 1.6 * math.max(u, 0.6);
      if (ign < 1) {
        canvas.drawCircle(c, faintR, Paint()..color = withA(text, 0.28 * appear * fade * (1 - ign)));
        if (ign <= 0) continue;
      }
      final next = j + 1 < f.stars.length ? math.min(f.stars[j + 1].word.start, f.end) : f.end;
      final cur = smoothstep(-0.04, 0.06, age) * (1 - smoothstep(next - 0.04, next + 0.08, t));
      final tint = mixColor(mixColor(text, icy, 0.17), hi, cur);
      final flare = reduce ? 0.0 : math.max(0.0, (math.exp(-math.max(age, 0.0) * 5.5) - _flareFloor) / (1 - _flareFloor));
      final r = (3.2 + 4.5 * flare) * s.size * math.max(u, 0.5);

      if (!reduce && age > 0 && age < 1.23) {
        _drawNova(canvas, c, tint, ambient, age, math.max(u, 0.5), j, fade);
      }
      if (cur > 0.008 && !reduce) {
        final orbitR = (layout.fontSize * 0.52 + 5 * u * flare) * (0.80 + 0.14 * s.size);
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.rotate(-0.43 + 0.15 * math.sin(t + j));
        canvas.drawOval(
          Rect.fromCenter(center: Offset.zero, width: orbitR * 2.4, height: orbitR * 1.04),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.6, u * 0.92)
            ..color = withA(ambient, cur * fade * 0.42),
        );
        for (var k = 0; k < 2; k++) {
          final ang = t * (k == 0 ? 1.60 : -1.10) + (j * 2 + k * 3);
          final q = Offset(math.cos(ang) * orbitR * 1.2, math.sin(ang) * orbitR * 0.52);
          canvas.drawCircle(q, math.max(1.3, 2.0 * u), Paint()..color = withA(icy, cur * fade * 0.96));
        }
        canvas.restore();
      }

      final glowR = r * (4.6 + 3.3 * cur);
      canvas.drawCircle(
        c,
        glowR,
        Paint()
          ..shader = RadialGradient(
            colors: [withA(tint, (0.30 + 0.32 * cur) * fade * ign), withA(ambient, (0.08 + 0.13 * cur) * fade * ign), Colors.transparent],
          ).createShader(Rect.fromCircle(center: c, radius: glowR)),
      );
      final core = faintR + (r - faintR) * ign;
      canvas.drawCircle(c, core * 0.5, Paint()..color = withA(mixColor(Colors.white, tint, 0.35), fade * ign));

      final spikeA = 0.8 * flare * fade * ign * smoothstep(0.05, 0.12, flare);
      if (spikeA > 0.003) {
        final len = r * (2.2 + 3.0 * flare);
        final star = starPath(c, len, r * 0.52, points: 8, rotation: 0);
        canvas.drawPath(
          star,
          Paint()
            ..shader = RadialGradient(
              colors: [withA(Colors.white, spikeA), withA(tint, spikeA), Colors.transparent],
            ).createShader(Rect.fromCircle(center: c, radius: len)),
        );
        if (!reduce) {
          final spread = easeOutCubic(age / _flare);
          final waveR = math.max(u, 0.4) * (7 + spread * 38);
          canvas.drawCircle(
            c,
            waveR,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.0
              ..color = withA(tint, 0.42 * spikeA * (1 - spread)),
          );
        }
      }

      if (age >= 0) {
        final handoffOut = j + 1 < f.stars.length
            ? smoothstep(next - 0.04, next + 0.22, t)
            : smoothstep(f.end - 0.12, f.end + 0.25, t);
        final heroWeight = 1.0 - handoffOut;
        final popX = clamp01((age + 0.08) / 0.28) - 1.0;
        final pop = reduce ? 1.0 : (popX * popX * (2.4 * popX + 1.4) + 1.0);
        final olderShrink = j + 1 < f.stars.length ? math.max(0.58, 0.72 - 0.03 * math.max(0, f.stars.length - 1 - j)) : 0.66;
        final dynScale = heroWeight * (1.44 * (0.72 + 0.28 * pop) + 0.06 * flare) + handoffOut * olderShrink;
        final labelScale = s.maxFitScale * dynScale;
        final alpha = (0.64 + 0.36 * heroWeight) * smoothstep(-0.02, 0.065, age) * fade;
        final labelColor = mixColor(tint, Colors.white, 0.35 * heroWeight);
        final tp = TextPainter(
          text: TextSpan(
            text: s.word.display,
            style: TextStyle(
              color: withA(labelColor, alpha),
              fontSize: layout.fontSize,
              fontWeight: FontWeight.w800,
              fontFamily: layout.fontFamily,
              shadows: [
                Shadow(
                  color: Colors.black.withValues(alpha: 0.90 * fade),
                  blurRadius: math.max(2.0, layout.fontSize * 0.095),
                  offset: const Offset(0, 1.5),
                ),
              ],
            ),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        final anchor = c + s.labelOffset * (0.85 + 0.22 * heroWeight);
        pendingLabels.add((tp: tp, anchor: anchor, scale: labelScale));
      }
    }
    pendingLabels.sort((a, b) => a.scale.compareTo(b.scale));
    for (final item in pendingLabels) {
      canvas.save();
      canvas.translate(item.anchor.dx, item.anchor.dy);
      canvas.scale(item.scale);
      item.tp.paint(canvas, Offset(-item.tp.width / 2, -item.tp.height / 2));
      canvas.restore();
      item.tp.dispose();
    }
  }

  void _drawNova(Canvas canvas, Offset center, Color tint, Color ice, double age, double unit, int index, double fade) {
    final decay = fade * 0.68 * (1 - smoothstep(0.04, 1.23, age));
    for (var k = 0; k < 3; k++) {
      final local = clamp01((age - k * 0.10) / 1.07);
      if (local <= 0) continue;
      final size = (7 + 95 * easeOutCubic(local)) * unit;
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(k * math.pi / 3.6 - 0.28);
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: size * 2, height: size * 0.86),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.94 + decay * 0.9
          ..color = withA(tint, decay * 0.58),
      );
      canvas.restore();
    }
    final sparkles = Path();
    for (var i = 0; i < 24; i++) {
      final phase = i * 2.399963 + index * 1.77;
      final speed = 0.48 + 0.48 * math.sin(i * 1.89 + index).abs();
      final reach = easeOutCubic(age / 1.23) * speed * 108 * unit;
      final p = center + Offset(math.cos(phase) * reach, math.sin(phase) * reach * 0.71);
      final r = (i % 5 == 0 ? 2.15 : 0.86) * unit;
      sparkles.addOval(Rect.fromCircle(center: p, radius: r));
    }
    canvas.drawPath(sparkles, Paint()..color = withA(mixColor(ice, tint, 0.22), decay * 0.84));
  }

  void _drawRest(Canvas canvas, Size size, double t, double since, double until) {
    final fadeOut = until.isFinite ? 1 - smoothstep(until - 0.35, until, t) : 1.0;
    final fadeIn = smoothstep(since, since + 0.6, t) * fadeOut;
    if (fadeIn <= 0.004) return;
    final centre = Offset(size.width / 2, size.height / 2);
    final gap = 26 * math.max(layout.unit, 0.4);
    for (var k = 0; k < 3; k++) {
      final phase = args.settings.reduceMotion ? 0.6 : 0.5 + 0.5 * math.sin((t * 1.4 - k * 0.33) * 2 * math.pi);
      final r = (2 + 2.2 * phase) * math.max(layout.unit, 0.5);
      final c = Offset(centre.dx + (k - 1) * gap, centre.dy + (k == 1 ? -gap * 0.35 : 0));
      canvas.drawCircle(
        c,
        r * 3,
        Paint()
          ..shader = RadialGradient(
            colors: [withA(args.colors.highlight.color, 0.35 * phase * fadeIn), Colors.transparent],
          ).createShader(Rect.fromCircle(center: c, radius: r * 3)),
      );
      canvas.drawCircle(c, r * 0.5, Paint()..color = withA(args.colors.text.color, (0.4 + 0.6 * phase) * fadeIn));
    }
  }

  @override
  bool shouldRepaint(covariant _ConstellationPainter oldDelegate) =>
      oldDelegate.args.time != args.time ||
      oldDelegate.args.lineIndex != args.lineIndex ||
      oldDelegate.args.canvas != args.canvas ||
      oldDelegate.args.preview != args.preview ||
      oldDelegate.args.colors != args.colors ||
      oldDelegate.args.settings.reduceMotion != args.settings.reduceMotion ||
      oldDelegate.layout != layout;
}
