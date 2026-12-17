import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../../core/style_catalog.dart';
import 'effect_stage.dart';
import 'style_paint_utils.dart';

/// Kintsugi: golden repair on a hand-thrown ceramic plate. A glazed platter fills the stage in
/// album-matched colours; every sung word cracks the ceramic, molten gold races through the seams
/// and the word pops in as gold-leaf porcelain lettering with a spring overshoot. Finished lines
/// stay veined in gold while gold dust drifts across the glaze.
///
/// Mirrors the macOS `KintsugiStyle`. Layout, per-word crack webs and plate crackle are cached
/// per timeline/canvas; every frame is a pure function of song time with batched paths.
class KintsugiStage extends StatelessWidget {
  const KintsugiStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) {
    final layout = _kintsugiLayoutFor(args);
    return SizedBox(
      width: args.canvas.width,
      height: args.canvas.height,
      child: RepaintBoundary(
        child: CustomPaint(
          size: args.canvas,
          painter: _KintsugiPainter(args: args, layout: layout),
        ),
      ),
    );
  }
}

const double _enterLead = 0.80;
const double _exitTail = 0.95;

Color _rgba(RGBA c, [double alpha = 1]) {
  final a = (c.a * alpha).clamp(0.0, 1.0);
  return Color.fromARGB(
    (a * 255).round(),
    (c.r.clamp(0.0, 1.0) * 255).round(),
    (c.g.clamp(0.0, 1.0) * 255).round(),
    (c.b.clamp(0.0, 1.0) * 255).round(),
  );
}

double _spring(double age, {double response = 0.44, double damping = 0.56}) {
  if (age <= 0) return 0;
  final w0 = 2 * math.pi / response;
  final wd = w0 * math.sqrt(math.max(1 - damping * damping, 1e-6));
  return 1 - math.exp(-damping * w0 * age) * (math.cos(wd * age) + damping * w0 / wd * math.sin(wd * age));
}

class _KintsugiPalette {
  const _KintsugiPalette({
    required this.bgTop,
    required this.bgBottom,
    required this.ceramicLight,
    required this.ceramicMid,
    required this.ceramicDark,
    required this.glazeA,
    required this.glazeB,
    required this.goldHot,
    required this.goldDeep,
    required this.goldWhite,
    required this.porcelain,
    required this.dust,
    required this.shadow,
    required this.highlight,
    required this.secondary,
  });

  final Color bgTop, bgBottom;
  final Color ceramicLight, ceramicMid, ceramicDark;
  final Color glazeA, glazeB;
  final Color goldHot, goldDeep, goldWhite;
  final Color porcelain, dust, shadow, highlight, secondary;

  factory _KintsugiPalette.fromArgs(EffectStageArgs a) {
    final h = _rgba(a.colors.highlight, 1);
    final second = _rgba(a.colors.secondary, 1);
    final bg = a.albumBackground;
    final sh = bg != null ? _rgba(bg.shadow, 1) : const Color(0xFF09080A);
    final surface = bg != null ? _rgba(bg.surface, 1) : const Color(0xFF131012);
    final light = bg != null ? _rgba(bg.light, 1) : const Color(0xFF8C858A);
    final bgTop = mixColor(sh, const Color(0xFF040305), 0.38);
    final bgBottom = mixColor(sh, const Color(0xFF050405), 0.48);
    final ceramicDark = mixColor(mixColor(sh, const Color(0xFF0A0809), 0.32), h, 0.12);
    final ceramicMid = mixColor(mixColor(mixColor(surface, h, 0.30), second, 0.16), light, 0.10);
    final ceramicLight = mixColor(mixColor(light, h, 0.36), second, 0.22);
    final glazeA = mixColor(h, const Color(0xFF6B431F), 0.32);
    final glazeB = mixColor(second, const Color(0xFF1A2933), 0.26);
    final goldHot = mixColor(const Color(0xFFFFDB7A), h, 0.30);
    final goldDeep = mixColor(const Color(0xFFB85E13), second, 0.18);
    const goldWhite = Color(0xFFF7EED4);
    final porcelain = mixColor(const Color(0xFFF2E8D9), light, 0.18);
    final dust = mixColor(h, goldHot, 0.58);
    return _KintsugiPalette(
      bgTop: bgTop,
      bgBottom: bgBottom,
      ceramicLight: ceramicLight,
      ceramicMid: ceramicMid,
      ceramicDark: ceramicDark,
      glazeA: glazeA,
      glazeB: glazeB,
      goldHot: goldHot,
      goldDeep: goldDeep,
      goldWhite: goldWhite,
      porcelain: porcelain,
      dust: dust,
      shadow: sh,
      highlight: h,
      secondary: second,
    );
  }
}

class _KintsugiCrack {
  const _KintsugiCrack(this.points, this.delay, this.width);
  final List<Offset> points;
  final double delay;
  final double width;
}

class _KintsugiPlateCrack {
  const _KintsugiPlateCrack(this.points, this.delay, this.width);
  final List<Offset> points; // normalised -1...1 inside the plate ellipse
  final double delay;
  final double width;
}

class _KintsugiLayoutKey {
  const _KintsugiLayoutKey({
    required this.lyrics,
    required this.lineCount,
    required this.firstText,
    required this.width,
    required this.height,
    required this.textScale,
    required this.fontName,
    required this.preview,
  });

  final int lyrics, lineCount;
  final String firstText, fontName;
  final double width, height, textScale;
  final bool preview;

  @override
  bool operator ==(Object other) =>
      other is _KintsugiLayoutKey &&
      other.lyrics == lyrics &&
      other.lineCount == lineCount &&
      other.firstText == firstText &&
      other.width == width &&
      other.height == height &&
      other.textScale == textScale &&
      other.fontName == fontName &&
      other.preview == preview;

  @override
  int get hashCode => Object.hash(lyrics, lineCount, firstText, width, height, textScale, fontName, preview);
}

class _KintsugiWordArt {
  const _KintsugiWordArt({required this.veins, required this.feeders});
  final List<List<Offset>> veins;
  final List<List<Offset>> feeders;
}

class _KintsugiLayout {
  const _KintsugiLayout({
    required this.lines,
    required this.wordCracks,
    required this.wordArt,
    required this.plateCracks,
    required this.fontSize,
    required this.lineHeight,
    required this.unit,
    required this.fontFamily,
    required this.firstStart,
    required this.lastEnd,
    required this.seed,
  });

  final List<WrappedLyricLine> lines;
  final Map<int, List<List<_KintsugiCrack>>> wordCracks;
  final Map<int, List<_KintsugiWordArt>> wordArt;
  final List<_KintsugiPlateCrack> plateCracks;
  final double fontSize, lineHeight, unit, firstStart, lastEnd;
  final String? fontFamily;
  final int seed;
}

final Map<_KintsugiLayoutKey, _KintsugiLayout> _kintsugiLayoutCache = {};

int _stableHash(String s) {
  var h = 0x811C9DC5;
  for (final r in s.runes) {
    h ^= r;
    h = (h * 0x01000193) & 0x7FFFFFFF;
  }
  return h;
}

_KintsugiLayout _kintsugiLayoutFor(EffectStageArgs args) {
  final key = _KintsugiLayoutKey(
    lyrics: identityHashCode(args.lyrics),
    lineCount: args.lyrics.lines.length,
    firstText: args.lyrics.lines.isEmpty ? '' : args.lyrics.lines.first.text,
    width: args.canvas.width,
    height: args.canvas.height,
    textScale: args.settings.textScale,
    fontName: args.settings.font.name,
    preview: args.preview,
  );
  final hit = _kintsugiLayoutCache[key];
  if (hit != null) return hit;
  final built = _buildKintsugiLayout(args);
  if (_kintsugiLayoutCache.length >= 4) {
    _kintsugiLayoutCache.remove(_kintsugiLayoutCache.keys.first);
  }
  _kintsugiLayoutCache[key] = built;
  return built;
}

_KintsugiLayout _buildKintsugiLayout(EffectStageArgs args) {
  final W = args.canvas.width;
  final H = args.canvas.height;
  final unit = math.max(math.min(W / 1512, H / 560), 0.18);
  final sizeScale = args.settings.textScale.clamp(0.65, 1.45).toDouble();
  final fontSize = (68.0 * unit * sizeScale).clamp(14.0, 128.0).toDouble();
  final lineHeight = fontSize * 1.15;
  final maxWidth = W * (args.preview ? 0.78 : 0.74);
  final family = args.settings.font == LyricFontChoice.sfPro ? 'serif' : args.settings.font.family;
  final seed = _stableHash(args.lyrics.lines.map((l) => l.text).join('|'));
  final wrapped = wrapLyrics(
    args.lyrics,
    fontSize: fontSize,
    maxWidth: maxWidth,
    fontFamily: family,
    weight: FontWeight.w900,
  );

  final wordCracks = <int, List<List<_KintsugiCrack>>>{};
  final wordArt = <int, List<_KintsugiWordArt>>{};
  for (final line in wrapped) {
    final byWord = <List<_KintsugiCrack>>[];
    final artList = <_KintsugiWordArt>[];
    for (var wi = 0; wi < line.words.length; wi++) {
      final w = line.words[wi];
      final span = math.max(w.width, fontSize * 1.05);
      final cracks = <_KintsugiCrack>[];
      final veins = <List<Offset>>[];
      final feeders = <List<Offset>>[];
      for (var k = 0; k < 7; k++) {
        final h0 = hashUnit(line.index, wi, 71 + k, seed);
        final h1 = hashUnit(line.index, wi, 81 + k, seed);
        final h2 = hashUnit(line.index, wi, 91 + k, seed);
        final sx = w.width * (0.04 + 0.92 * h0) - w.width * 0.5;
        final sy = -fontSize * 0.52 + h1 * fontSize * 0.22;
        final ex = w.width * clamp01(h0 + (h2 - 0.5) * 0.42) - w.width * 0.5;
        final ey = fontSize * (0.36 + 0.22 * h2);
        final mx1 = sx + (ex - sx) * 0.34 + (h1 - 0.5) * fontSize * 0.30;
        final my1 = sy + (ey - sy) * 0.36 + (h2 - 0.5) * fontSize * 0.18;
        final mx2 = sx + (ex - sx) * 0.68 - (h2 - 0.5) * fontSize * 0.26;
        final my2 = sy + (ey - sy) * 0.68 + (h0 - 0.5) * fontSize * 0.18;
        veins.add([Offset(sx, sy), Offset(mx1, my1), Offset(mx2, my2), Offset(ex, ey)]);
        if (k < 2) {
          final dirY = k.isEven ? -1.0 : 1.0;
          var cx = sx;
          var cy = dirY * fontSize * 0.44;
          final fpts = <Offset>[Offset(cx, cy)];
          for (var step = 1; step <= 4; step++) {
            final j0 = hashUnit(line.index, wi * 13 + k, 9 + step, seed);
            final j1 = hashUnit(line.index, wi * 17 + k, 29 + step, seed);
            cx += (j0 - 0.5) * fontSize * 0.28;
            cy += dirY * fontSize * (0.06 + 0.09 * j1);
            fpts.add(Offset(cx, cy));
          }
          feeders.add(fpts);
        }
      }
      artList.add(_KintsugiWordArt(veins: veins, feeders: feeders));
      for (var k = 0; k < 11; k++) {
        final a = hashUnit(line.index, wi, 100 + k, seed);
        final b = hashUnit(line.index, wi, 130 + k, seed);
        final c = hashUnit(line.index, wi, 160 + k, seed);
        final angle = k / 11 * 2 * math.pi + (a - 0.5) * 0.62;
        final startR = span * (0.10 + 0.26 * b);
        final origin = Offset(math.cos(angle) * startR * 0.96, math.sin(angle) * startR * 0.44);
        final len = span * (0.68 + 1.20 * c) * (k % 3 == 0 ? 1.14 : 0.86);
        const steps = 5;
        final pts = <Offset>[origin];
        var dir = angle;
        var x = origin.dx, y = origin.dy;
        for (var s = 1; s <= steps; s++) {
          final ja = hashUnit(line.index, wi, 200 + k * 7 + s, seed);
          final jb = hashUnit(line.index, wi, 260 + k * 7 + s, seed);
          dir += (ja - 0.5) * 0.64;
          final stepLen = len / steps * (0.76 + 0.46 * jb);
          x += math.cos(dir) * stepLen;
          y += math.sin(dir) * stepLen * 0.72;
          pts.add(Offset(x, y));
        }
        cracks.add(_KintsugiCrack(pts, k * 0.034 + b * 0.075, k % 4 == 0 ? 1.0 : 0.72));
        if (k % 3 == 0) {
          final base = pts[math.min(2, pts.length - 1)];
          var fa = angle + (b > 0.5 ? 0.64 : -0.64);
          var fx = base.dx, fy = base.dy;
          final fpts = <Offset>[base];
          for (var s = 1; s <= 3; s++) {
            final ja = hashUnit(line.index, wi, 400 + k * 5 + s, seed);
            final jb = hashUnit(line.index, wi, 440 + k * 5 + s, seed);
            fa += (ja - 0.5) * 0.56;
            final sl = len * 0.21 * (0.68 + 0.62 * jb);
            fx += math.cos(fa) * sl;
            fy += math.sin(fa) * sl * 0.74;
            fpts.add(Offset(fx, fy));
          }
          cracks.add(_KintsugiCrack(fpts, k * 0.034 + 0.15, 0.56));
        }
      }
      byWord.add(cracks);
    }
    wordCracks[line.index] = byWord;
    wordArt[line.index] = artList;
  }

  final plateCracks = <_KintsugiPlateCrack>[];
  for (var i = 0; i < 28; i++) {
    final a = hashUnit(i, 901, 77, seed);
    final b = hashUnit(i, 902, 78, seed);
    final c = hashUnit(i, 903, 79, seed);
    final angle = a * 2 * math.pi;
    final r0 = 0.08 + 0.34 * b;
    var x = math.cos(angle) * r0;
    var y = math.sin(angle) * r0 * 0.82;
    var dir = angle + (c - 0.5) * 0.8;
    final pts = <Offset>[Offset(x, y)];
    for (var s = 1; s <= 6; s++) {
      final ja = hashUnit(i, 920 + s, 91, seed);
      final jb = hashUnit(i, 921 + s, 92, seed);
      dir += (ja - 0.5) * 0.55;
      final stepLen = (0.14 + 0.20 * b) * (0.76 + 0.42 * jb);
      x += math.cos(dir) * stepLen;
      y += math.sin(dir) * stepLen * 0.84;
      pts.add(Offset(x, y));
    }
    plateCracks.add(_KintsugiPlateCrack(pts, i / 28 * 0.74, i % 5 == 0 ? 1.0 : 0.68));
  }

  final firstStart = wrapped.isEmpty ? 0.0 : wrapped.first.start - _enterLead;
  final lastEnd = wrapped.isEmpty ? 0.0 : wrapped.last.end;
  return _KintsugiLayout(
    lines: wrapped,
    wordCracks: wordCracks,
    wordArt: wordArt,
    plateCracks: plateCracks,
    fontSize: fontSize,
    lineHeight: lineHeight,
    unit: unit,
    fontFamily: family,
    firstStart: firstStart,
    lastEnd: lastEnd,
    seed: seed,
  );
}

class _KintsugiPainter extends CustomPainter {
  _KintsugiPainter({required this.args, required this.layout});

  final EffectStageArgs args;
  final _KintsugiLayout layout;

  double get _time => args.time;

  @override
  void paint(Canvas canvas, Size size) {
    if (layout.lines.isEmpty || size.width <= 0 || size.height <= 0) return;
    final t = _time;
    final pal = _KintsugiPalette.fromArgs(args);
    final reduce = args.settings.reduceMotion;
    final motion = reduce ? 0.20 : 1.0;
    final detail = reduce ? 0.38 : (args.preview ? 0.64 : 1.0);
    final W = size.width, H = size.height;
    final u = math.max(layout.unit, 0.60);
    final beat = math.pow(0.5 + 0.5 * math.cos(2 * math.pi * (t * 2.0)), 3).toDouble();
    final plate = _plateRect(W, H);
    final cx = plate.center.dx, cy = plate.center.dy;

    // Backdrop.
    final bgRect = Offset.zero & size;
    canvas.drawRect(
      bgRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [pal.bgTop, pal.bgBottom],
        ).createShader(bgRect),
    );
    final reach = math.max(W, H) * 0.78;
    canvas.drawCircle(
      Offset(cx, cy),
      reach,
      Paint()
        ..shader = RadialGradient(
          colors: [
            withA(pal.highlight, 0.16 + 0.07 * beat),
            withA(pal.secondary, 0.10 + 0.04 * beat),
            withA(pal.secondary, 0),
          ],
          stops: const [0, 0.48, 1],
        ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: reach)),
    );

    _drawPlate(canvas, plate, pal, t, beat, motion, reduce, u);

    final baseCy = H * 0.52;
    final visible = <_KintsugiLineState>[];
    for (final line in layout.lines) {
      final enter = line.start - _enterLead;
      final leaveAt = line.end - _enterLead * 0.5;
      if (t < enter || t >= leaveAt + _exitTail) continue;
      final appear = smoothstep(enter, line.start, t);
      final leave = smoothstep(leaveAt, leaveAt + _exitTail, t);
      visible.add(_KintsugiLineState(line, appear, leave));
    }
    for (final st in visible) {
      _drawLine(canvas, size, plate, pal, st, baseCy, t, beat, motion, detail, reduce, u);
    }
    _drawDust(canvas, plate, pal, t, beat, motion, detail, reduce);
  }

  Rect _plateRect(double W, double H) {
    final cx = W * 0.5;
    final cy = H * 0.52;
    final rx = W * 0.475;
    final ry = math.min(H * 0.475, math.max(rx * 0.78, H * 0.30));
    return Rect.fromCenter(center: Offset(cx, cy), width: rx * 2, height: ry * 2);
  }

  void _drawPlate(Canvas canvas, Rect rect, _KintsugiPalette pal, double t, double beat,
      double motion, bool reduce, double u) {
    final cx = rect.center.dx, cy = rect.center.dy;
    final rx = rect.width / 2, ry = rect.height / 2;
    final oval = Path()..addOval(rect);

    // Soft shadow and halo under the platter.
    final shadowRect = Rect.fromCenter(center: Offset(cx, cy + ry * 0.07), width: rect.width * 1.07, height: rect.height * 1.15);
    canvas.drawOval(
      shadowRect,
      Paint()
        ..shader = RadialGradient(
          colors: [withA(pal.shadow, 0.62), withA(pal.shadow, 0.22), const Color(0x00000000)],
          stops: const [0, 0.62, 1],
        ).createShader(shadowRect),
    );

    canvas.save();
    canvas.clipPath(oval);

    // Deep ceramic glaze.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.30, -0.38),
          radius: 1.42,
          colors: [
            withA(pal.ceramicLight, 0.97),
            withA(pal.ceramicMid, 0.98),
            withA(pal.ceramicDark, 0.99),
            pal.bgBottom,
          ],
          stops: const [0, 0.38, 0.78, 1],
        ).createShader(rect),
    );

    // Glaze pools in album colours.
    final pools = <(double, double, double, Color)>[
      (-0.32, -0.24, 0.62, pal.glazeA),
      (0.28, 0.18, 0.70, pal.glazeB),
      (0.04, -0.42, 0.46, pal.highlight),
      (-0.44, 0.34, 0.44, pal.secondary),
    ];
    for (var i = 0; i < pools.length; i++) {
      final p = pools[i];
      final px = cx + p.$1 * rx + (reduce ? 0.0 : math.sin(t * 0.11 + i * 1.7) * rx * 0.018 * motion);
      final py = cy + p.$2 * ry + (reduce ? 0.0 : math.cos(t * 0.09 + i * 1.3) * ry * 0.018 * motion);
      final r = math.max(rx, ry) * p.$3 * (1 + 0.04 * beat);
      final rr = Rect.fromCircle(center: Offset(px, py), radius: r);
      canvas.drawOval(
        rr,
        Paint()
          ..shader = RadialGradient(
            colors: [withA(p.$4, 0.24 + 0.07 * beat), withA(p.$4, 0.075), withA(p.$4, 0)],
            stops: const [0, 0.48, 1],
          ).createShader(rr),
      );
    }

    // Wheel-thrown throwing rings.
    for (var k = 1; k <= 7; k++) {
      final f = k / 8;
      final rr = Rect.fromCenter(center: rect.center, width: rect.width * f, height: rect.height * f);
      canvas.drawOval(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.7, 1.15 * u)
          ..color = withA(pal.porcelain, (0.030 + 0.022 * (k % 2)) * (0.8 + 0.20 * beat)),
      );
    }

    // Plate crackle and slowly revealed gold seams.
    final seal = smoothstep(layout.firstStart - 0.5, layout.lastEnd + 0.2, t);
    final darkPath = Path();
    final goldPath = Path();
    for (final c in layout.plateCracks) {
      final full = <Offset>[
        for (final p in c.points) Offset(cx + p.dx * rx, cy + p.dy * ry),
      ];
      if (full.isEmpty) continue;
      darkPath.moveTo(full.first.dx, full.first.dy);
      for (var i = 1; i < full.length; i++) {
        darkPath.lineTo(full[i].dx, full[i].dy);
      }
      final q = clamp01((seal - c.delay * 0.55) / 0.55);
      if (q > 0.002) {
        goldPath.addPath(_partialPath(full, easeOutCubic(q)), Offset.zero);
      }
    }
    canvas.drawPath(
      darkPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.65, 1.05 * u)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0x57060505),
    );
    if (goldPath != Path()) {
      canvas.drawPath(
        goldPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.5, 2.4 * u)
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..blendMode = BlendMode.plus
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(1.5, 3.0 * u))
          ..color = withA(pal.goldHot, 0.24 + 0.16 * beat),
      );
      canvas.drawPath(
        goldPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.65, 0.95 * u)
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = withA(pal.goldHot, 0.58 + 0.18 * beat),
      );
    }

    // Glaze specular sheen. Radial gradients with a shifted centre read as curved ceramic.
    final hx = cx - rx * 0.34, hy = cy - ry * 0.42;
    final hr = math.min(rx, ry) * 0.62;
    final hrRect = Rect.fromCenter(center: Offset(hx, hy), width: hr * 2, height: hr * 1.24);
    canvas.drawOval(
      hrRect,
      Paint()
        ..shader = RadialGradient(
          colors: [withA(pal.porcelain, 0.24 + 0.05 * beat), withA(pal.porcelain, 0.07), withA(pal.porcelain, 0)],
          stops: const [0, 0.5, 1],
        ).createShader(hrRect),
    );
    if (!reduce) {
      final sweep = math.sin(t * 0.23) * 0.5 + 0.5;
      final sx = cx + rx * (-0.55 + 1.10 * sweep);
      final sr = math.min(rx, ry) * 0.34;
      final srRect = Rect.fromCenter(center: Offset(sx, cy - ry * 0.38), width: sr * 1.1, height: sr * 0.60);
      canvas.drawOval(
        srRect,
        Paint()
          ..shader = RadialGradient(
            colors: [withA(pal.porcelain, 0.08), withA(pal.porcelain, 0)],
          ).createShader(srRect),
      );
    }
    canvas.restore();

    // Rim and inner lip.
    canvas.drawOval(
      rect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2.0, 5.0 * u)
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            withA(pal.porcelain, 0.34 + 0.10 * beat),
            withA(pal.highlight, 0.22),
            withA(pal.shadow, 0.70),
          ],
          stops: const [0, 0.42, 1],
        ).createShader(rect),
    );
    final inner = Rect.fromCenter(center: rect.center, width: rect.width * 0.944, height: rect.height * 0.936);
    canvas.drawOval(
      inner,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, 1.4 * u)
        ..color = withA(pal.goldHot, 0.20 + 0.06 * beat),
    );
  }

  void _drawLine(Canvas canvas, Size size, Rect plate, _KintsugiPalette pal, _KintsugiLineState st,
      double baseCy, double t, double beat, double motion, double detail, bool reduce, double u) {
    final line = st.line;
    final presence = st.appear * (1 - st.leave);
    if (presence <= 0.004) return;
    final fs = layout.fontSize;
    final W = size.width;
    final cx = W * 0.5;
    final shift = (1 - easeOutCubic(st.appear)) * layout.lineHeight * 0.60 -
        easeOutCubic(st.leave) * layout.lineHeight * 0.60;
    final cy = baseCy + shift;
    final rowTop = cy - (line.rows - 1) / 2 * layout.lineHeight;

    // Word energy from the wrapped words near the current time.
    var lineEnergy = 0.0;
    for (final w in line.words) {
      if (w.word.start <= t && t - w.word.start < 2.4) {
        final age = t - w.word.start;
        lineEnergy += smoothstep(0, 0.09, age) * math.exp(-age / 0.42);
      }
    }
    lineEnergy = math.min(1.6, lineEnergy);

    final lineCracks = layout.wordCracks[line.index];

    // Crack webs clipped to the ceramic plate.
    final crackPath = Path();
    if (lineCracks != null) {
      for (var wi = 0; wi < line.words.length && wi < lineCracks.length; wi++) {
        final w = line.words[wi];
        final wc = Offset(cx + w.x + w.width / 2, rowTop + w.row * layout.lineHeight);
        final age = t - w.word.start;
        final birth = math.exp(-math.max(age, 0.0) / 0.50) * smoothstep(-0.08, 0.05, age);
        final duration = math.max(0.30, 0.64 - 0.16 * lineEnergy - 0.05 * birth);
        for (final c in lineCracks[wi]) {
          final q = clamp01((t - (w.word.start - 0.12) - c.delay * 0.32) / duration);
          if (q <= 0.002) continue;
          final pts = [for (final p in c.points) Offset(wc.dx + p.dx, wc.dy + p.dy)];
          crackPath.addPath(_partialPath(pts, easeOutCubic(q)), Offset.zero);
        }
      }
    }
    if (crackPath != Path()) {
      canvas.save();
      canvas.clipPath(Path()..addOval(plate));
      final glowA = math.min(1.0, (0.32 + 0.20 * lineEnergy + 0.12 * beat) * presence);
      canvas.drawPath(
        crackPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(2.2, 4.2 * u)
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..blendMode = BlendMode.plus
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(2.4, 5.2 * u))
          ..color = withA(pal.goldHot, glowA),
      );
      canvas.drawPath(
        crackPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.7, 2.7 * u)
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = withA(pal.goldDeep, 0.90 * presence),
      );
      canvas.drawPath(
        crackPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.85, 1.45 * u)
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              withA(pal.goldDeep, 0.92 * presence),
              withA(pal.goldHot, 0.98 * presence),
              withA(pal.goldWhite, 0.98 * presence),
            ],
            stops: const [0, 0.48, 1],
          ).createShader(plate),
      );
      canvas.restore();
    }

    final sparkPath = Path();
    final leaveP = clamp01(st.leave * 1.18);
    final shatterOut = reduce ? 0.0 : leaveP * leaveP * leaveP;
    final lineWordArt = layout.wordArt[line.index];
    for (var wi = 0; wi < line.words.length; wi++) {
      final w = line.words[wi];
      final word = w.word;
      final text = word.display;
      if (text.isEmpty) continue;
      final age = t - word.start;
      final appear = smoothstep(word.start - 0.36, word.start + 0.06, t);
      if (appear <= 0.002) continue;
      final wc = Offset(cx + w.x + w.width / 2, rowTop + w.row * layout.lineHeight);
      final active = smoothstep(-0.08, 0.10, age) *
          (1 - smoothstep(math.max(word.end, word.start + 0.16) - 0.05,
              math.max(word.end, word.start + 0.16) + 0.26, t));
      final flare = math.max(0.0, math.exp(-math.max(age, 0.0) * 4.9) - 0.045) / 0.955;
      final weldIn = smoothstep(-0.36, 0.04, age);
      final split = (reduce ? 0.0 : (1 - weldIn)) + shatterOut * 1.45;
      final spring = _spring(age + 0.10).clamp(0.0, 1.24).toDouble();
      final scale = 0.56 + 0.44 * spring + 0.060 * flare + 0.025 * active;
      final started = smoothstep(-0.08, 0.04, age);
      final progress = age < -0.06 ? 0.0 : clamp01((t - word.start + 0.05) / math.max(word.end - word.start, 0.14));
      final wordAlpha = presence * (0.58 + 0.42 * smoothstep(-0.28, 0.04, age));

      // Deep ceramic fault chasm & molten gold solder racing straight from plate cracks into every word!
      final art = lineWordArt != null && wi < lineWordArt.length ? lineWordArt[wi] : null;
      if (art != null) {
        final reach = clamp01(smoothstep(-0.42, 0.08, age)) * (1 - shatterOut * 0.4);
        if (reach > 0.01) {
          final feederPath = Path();
          for (final pts in art.feeders) {
            feederPath.addPath(
              _partialPath([for (final pt in pts) Offset(wc.dx + pt.dx, wc.dy + pt.dy)], reach),
              Offset.zero,
            );
          }
          canvas.drawPath(
            feederPath,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round
              ..strokeWidth = math.max(1.2, fs * 0.032)
              ..color = Colors.black.withValues(alpha: 0.65 * wordAlpha),
          );
          canvas.drawPath(
            feederPath,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round
              ..strokeWidth = math.max(0.7, fs * 0.018)
              ..color = withA(pal.goldHot, (0.55 + 0.45 * flare) * wordAlpha),
          );
          canvas.drawPath(
            feederPath,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeCap = StrokeCap.round
              ..strokeWidth = math.max(0.35, fs * 0.008)
              ..color = withA(pal.porcelain, (0.40 + 0.50 * flare) * wordAlpha),
          );
        }
      }

      // Warm halo behind the active word.
      final haloR = math.max(w.width * 0.88, fs * 2.6);
      final haloA = math.min(1.0, (0.08 + 0.24 * active + 0.17 * flare + 0.08 * beat * active) * presence);
      if (haloA > 0.01) {
        final hr = Rect.fromCircle(center: wc, radius: haloR);
        canvas.drawOval(
          hr,
          Paint()
            ..shader = RadialGradient(
              colors: [
                withA(pal.goldHot, haloA),
                withA(pal.highlight, haloA * 0.5),
                withA(pal.highlight, 0),
              ],
              stops: const [0, 0.5, 1],
            ).createShader(hr),
        );
      }

      final rowCenterY = rowTop + w.row * layout.lineHeight;
      final baseStyle = TextStyle(
        fontSize: fs,
        fontWeight: FontWeight.w900,
        fontFamily: layout.fontFamily,
        height: 1.0,
      );
      final unlitColor = mixColor(pal.porcelain, pal.ceramicDark, 0.22);
      final unlitA = (0.36 + 0.20 * started) * (1 - 0.25 * active) * presence * appear;
      final tpMeasure = TextPainter(
        text: TextSpan(text: text, style: baseStyle),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      final origin = Offset(cx + w.x, rowCenterY - tpMeasure.height / 2);
      final glyphsH = tpMeasure.height;
      tpMeasure.dispose();

      canvas.save();
      canvas.translate(wc.dx, wc.dy);
      canvas.scale(scale);
      canvas.translate(-wc.dx, -wc.dy);

      void paintWordText(TextStyle style, Offset offset) {
        if (split > 0.008 && text.runes.length > 1) {
          final runes = text.runes.toList();
          var cursorX = offset.dx;
          for (var li = 0; li < runes.length; li++) {
            final ch = String.fromCharCode(runes[li]);
            final tpChar = TextPainter(
              text: TextSpan(text: ch, style: style),
              textDirection: TextDirection.ltr,
              maxLines: 1,
            )..layout();
            final a = hashUnit(line.index, wi * 31 + li, 0xA147, layout.seed);
            final b = hashUnit(line.index, wi * 37 + li, 0xA148, layout.seed);
            final c = hashUnit(line.index, wi * 41 + li, 0xA149, layout.seed);
            final signY = (li + wi).isEven ? -1.0 : 1.0;
            final dx = (a - 0.5) * fs * 0.04 * split;
            final dy = signY * fs * (0.03 + 0.04 * b) * split;
            final tilt = (c - 0.5) * 0.045 * split;
            final chCenter = Offset(cursorX + tpChar.width * 0.5, offset.dy + tpChar.height * 0.5);
            canvas.save();
            canvas.translate(chCenter.dx + dx, chCenter.dy + dy);
            canvas.rotate(tilt);
            tpChar.paint(canvas, Offset(-tpChar.width * 0.5, -tpChar.height * 0.5));
            canvas.restore();
            cursorX += tpChar.width;
            tpChar.dispose();
          }
        } else {
          final tp = TextPainter(
            text: TextSpan(text: text, style: style),
            textDirection: TextDirection.ltr,
            maxLines: 1,
          )..layout();
          tp.paint(canvas, offset);
          tp.dispose();
        }
      }

      // Stoneware relief contact drop shadow & crisp dark ceramic rim.
      paintWordText(
        baseStyle.copyWith(color: withA(const Color(0xFF38190C), 0.72 * wordAlpha)),
        origin + Offset(0, fs * 0.045),
      );
      paintWordText(
        baseStyle.copyWith(
          foreground: Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(1.4, fs * 0.095)
            ..strokeJoin = StrokeJoin.round
            ..color = Colors.black.withValues(alpha: wordAlpha * 0.94),
        ),
        origin,
      );

      // Porcelain body + golden karaoke wipe + internal kintsugi gold fissures inside letters (`srcATop`).
      final wordLayerBounds = Rect.fromCenter(
        center: wc,
        width: w.width + fs * 1.4,
        height: glyphsH + fs * 1.4,
      );
      canvas.saveLayer(wordLayerBounds, Paint());
      paintWordText(baseStyle.copyWith(color: withA(unlitColor, unlitA)), origin);
      if (progress > 0.001) {
        final bloom = (0.18 + 0.36 * active + 0.34 * flare) * (0.86 + 0.22 * beat);
        final litStyle = baseStyle.copyWith(
          foreground: Paint()
            ..shader = LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                withA(pal.goldWhite, 0.99 * presence * appear),
                withA(mixColor(pal.goldWhite, pal.goldHot, 0.45), 0.99 * presence * appear),
                withA(pal.goldHot, 0.99 * presence * appear),
                withA(mixColor(pal.goldDeep, pal.highlight, 0.34), 0.99 * presence * appear),
              ],
              stops: const [0, 0.24, 0.55, 1],
            ).createShader(Rect.fromLTWH(origin.dx, origin.dy, math.max(w.width, 1), glyphsH)),
          shadows: [
            if (bloom > 0.02 && !reduce)
              Shadow(color: withA(pal.goldHot, math.min(1.0, bloom * presence * appear)), blurRadius: fs * 0.30),
            Shadow(color: withA(pal.goldWhite, (0.12 + 0.18 * active + 0.12 * beat + 0.20 * flare).clamp(0.0, 1.0) * presence), blurRadius: 1.2),
          ],
        );
        canvas.save();
        canvas.clipRect(Rect.fromLTWH(
          origin.dx - fs * 0.4,
          origin.dy - fs * 0.5,
          (w.width + fs * 0.6) * progress,
          glyphsH + fs,
        ));
        paintWordText(litStyle, origin);
        canvas.restore();
      }
      if (art != null) {
        final internal = Path();
        for (final pts in art.veins) {
          if (pts.isEmpty) continue;
          internal.moveTo(wc.dx + pts.first.dx, wc.dy + pts.first.dy);
          for (var pi = 1; pi < pts.length; pi++) {
            internal.lineTo(wc.dx + pts[pi].dx, wc.dy + pts[pi].dy);
          }
        }
        canvas.drawPath(
          internal,
          Paint()
            ..blendMode = BlendMode.srcATop
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = math.max(1.2, fs * 0.045)
            ..color = withA(pal.goldDeep, 0.94 * wordAlpha),
        );
        canvas.drawPath(
          internal,
          Paint()
            ..blendMode = BlendMode.srcATop
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = math.max(0.6, fs * 0.022)
            ..color = withA(mixColor(pal.goldHot, pal.goldWhite, 0.42 * flare), wordAlpha),
        );
      }
      canvas.restore();
      canvas.restore();

      // Gold sparks thrown off the crack birth.
      if (!reduce && age >= 0 && age < 0.86) {
        final burst = clamp01(age / 0.86);
        final decay = (1 - burst) * (1 - burst) * appear * presence;
        final reach = easeOutCubic(burst) * math.max(w.width * 0.95, fs * 2.4);
        final count = math.max(4, (16 * detail).round());
        for (var k = 0; k < count; k++) {
          if (decay <= 0.02) break;
          final a = hashUnit(line.index, wi, 600 + k, layout.seed);
          final b = hashUnit(line.index, wi, 640 + k, layout.seed);
          final c = hashUnit(line.index, wi, 680 + k, layout.seed);
          final ang = a * 2 * math.pi + wi * 0.9;
          final dist = reach * (0.35 + 0.65 * b);
          final px = wc.dx + math.cos(ang) * dist;
          final py = wc.dy + math.sin(ang) * dist * 0.68 + burst * burst * fs * 0.30;
          final pr = math.max(0.55, (k % 4 == 0 ? 0.135 : 0.070) * fs * (0.8 + 0.5 * c));
          sparkPath.addOval(Rect.fromCircle(center: Offset(px, py), radius: pr));
        }
      }
    }
    if (sparkPath != Path()) {
      canvas.save();
      canvas.clipPath(Path()..addOval(plate));
      canvas.drawPath(
        sparkPath,
        Paint()
          ..blendMode = BlendMode.plus
          ..color = withA(pal.goldWhite, 0.82 * presence),
      );
      canvas.drawPath(
        sparkPath,
        Paint()
          ..blendMode = BlendMode.plus
          ..color = withA(pal.goldHot, 0.48 * presence),
      );
      canvas.restore();
    }
  }

  void _drawDust(Canvas canvas, Rect plate, _KintsugiPalette pal, double t, double beat,
      double motion, double detail, bool reduce) {
    final cx = plate.center.dx, cy = plate.center.dy;
    final rx = plate.width / 2, ry = plate.height / 2;
    final count = math.max(8, ((reduce ? 18 : 52) * detail).round());
    final warm = Path(), bright = Path();
    final field = args.preview ? 3.0 : 4.6;
    for (var i = 0; i < count; i++) {
      final a = hashUnit(i, 811, 37, layout.seed);
      final b = hashUnit(i, 812, 38, layout.seed);
      final c = hashUnit(i, 813, 39, layout.seed);
      final ang = a * 2 * math.pi;
      final dist = math.sqrt(b) * 0.88;
      final baseX = cx + math.cos(ang) * dist * rx;
      final baseY = cy + math.sin(ang) * dist * ry;
      final driftT = reduce ? 0.0 : t;
      final dx = math.sin(driftT * (0.18 + 0.24 * c) * motion + a * 17) * rx * 0.035;
      final dy = math.cos(driftT * (0.13 + 0.19 * b) * motion + c * 13) * ry * 0.045 -
          ((t * 0.02 * field * motion + b) % 1) * ry * 0.05;
      final tw = reduce ? 0.65 : 0.45 + 0.55 * math.pow(math.max(0.0, math.sin(t * (0.8 + 1.5 * c) + a * 21)), 2.0).toDouble();
      final alpha = (0.20 + 0.42 * c * c) * tw * (0.72 + 0.32 * beat);
      if (alpha <= 0.02) continue;
      final r = math.max(0.55, (0.50 + 1.70 * c * c) * math.max(layout.unit, 0.55));
      final px = (baseX + dx).clamp(plate.left + 4, plate.right - 4).toDouble();
      final py = (baseY + dy).clamp(plate.top + 4, plate.bottom - 4).toDouble();
      final e = Rect.fromCircle(center: Offset(px, py), radius: r);
      if (c > 0.62) {
        bright.addOval(e);
      } else {
        warm.addOval(e);
      }
    }
    canvas.save();
    canvas.clipPath(Path()..addOval(plate));
    canvas.drawPath(
      warm,
      Paint()
        ..blendMode = BlendMode.plus
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(1.2, 2.8 * math.max(layout.unit, 0.55)))
        ..color = withA(pal.dust, 0.34 + 0.12 * beat),
    );
    canvas.drawPath(
      bright,
      Paint()
        ..blendMode = BlendMode.plus
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(1.2, 2.8 * math.max(layout.unit, 0.55)))
        ..color = withA(pal.goldWhite, 0.42 + 0.14 * beat),
    );
    canvas.drawPath(warm, Paint()..blendMode = BlendMode.plus..color = withA(pal.goldHot, 0.42));
    canvas.drawPath(bright, Paint()..blendMode = BlendMode.plus..color = withA(pal.goldWhite, 0.62));
    canvas.restore();
  }

  Path _partialPath(List<Offset> points, double progress) {
    final path = Path();
    if (points.isEmpty || progress <= 0) return path;
    path.moveTo(points.first.dx, points.first.dy);
    final n = points.length - 1;
    if (n <= 0) return path;
    final total = n * clamp01(progress);
    final full = math.min(n, total.floor());
    for (var i = 1; i <= full; i++) {
      path.lineTo(points[i].dx, points[i].dy);
    }
    if (full < n) {
      final frac = total - full;
      if (frac > 0.001) {
        final a = points[full], b = points[full + 1];
        path.lineTo(a.dx + (b.dx - a.dx) * frac, a.dy + (b.dy - a.dy) * frac);
      }
    }
    return path;
  }

  @override
  bool shouldRepaint(covariant _KintsugiPainter oldDelegate) =>
      oldDelegate.args.time != args.time ||
      oldDelegate.args.lineIndex != args.lineIndex ||
      oldDelegate.args.canvas != args.canvas ||
      oldDelegate.args.preview != args.preview;
}

class _KintsugiLineState {
  const _KintsugiLineState(this.line, this.appear, this.leave);
  final WrappedLyricLine line;
  final double appear, leave;
}
