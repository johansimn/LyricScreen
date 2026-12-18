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
    required this.start,
    required this.end,
    required this.leave,
    required this.stars,
    required this.drift,
  });

  final double start;
  double end;
  double leave;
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
  final fontSize = math.min(H * 0.086, math.max(10.0, 40.0 * typeScale * scale * (args.preview ? 1.25 : 1.0)));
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
  final width = math.max(1.0, W * 0.89);
  final gap = math.min(width * 0.14, fontSize * 0.88);
  for (final line in args.lyrics.lines) {
    final words = line.words;
    if (words.isEmpty) continue;
    final widths = <double>[];
    for (final w in words) {
      final tp = textPainterFor(w.display, size: fontSize, fontFamily: family, weight: FontWeight.w800);
      widths.add(math.max(1.0, tp.width * 1.24));
      tp.dispose();
    }
    var first = 0;
    while (first < words.length) {
      final fi = figures.length;
      double r(int step) => hashUnit(fi, first + step, words.length, 0xC0457);
      var limit = first;
      var used = 0.0;
      while (limit < words.length && limit - first < 10) {
        final slot = math.min(width, widths[limit]) + (limit == first ? 0 : gap);
        if (limit > first && used + slot > width) break;
        used += slot;
        limit++;
      }
      final space = math.max(0.0, width - used) / (limit - first);
      final middle = H * (fi.isEven ? 0.306 : 0.694);
      final swing = math.max(0.0, math.min(H * 0.14, 0.181 * H - fontSize * 1.68));
      var x = (W - width) / 2;
      var above = r(0) < 0.5;
      final stars = <_StarNode>[];
      for (var i = first; i < limit; i++) {
        final w = math.min(width, widths[i]);
        final sign = above ? -1.0 : 1.0;
        final jitter = limit - first == 1 ? 0.0 : (r(4*i+1)-0.5) * space * 0.32;
        stars.add(_StarNode(
          word: words[i],
          pos: Offset(x + (w + space) * 0.5 + jitter, middle + sign * swing * (0.38 + 0.62*r(4*i+2))),
          labelOffset: Offset(0, sign * fontSize * 1.02),
          labelAbove: above,
          maxFitScale: w / widths[i],
          size: 0.88 + r(4*i+3)*0.28,
        ));
        x += w + space + gap;
        if (i == first || stars[stars.length - 2].labelAbove == above || r(4*i+4) < 0.73) above = !above;
      }

      final last = words[limit - 1];
      var end = limit < words.length ? words[limit].start : math.max(line.end, last.end);
      if (limit == words.length && line.end > duration && last.end < duration) {
        end = math.max(last.end, duration - _leave);
      }
      final shift = fi.isEven ? -1.0 : 1.0;
      final drift = Offset((-0.02 + 0.04 * r(90)) * W, shift * H * 0.045);
      figures.add(_ConstellationFigure(
        start: words[first].start,
        end: end,
        leave: _leave,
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
        final dynScale = reduce ? 1.0 : 1 + 0.15 * heroWeight + 0.07 * flare;
        final labelScale = s.maxFitScale * dynScale;
        final alpha = (0.87 + 0.13 * heroWeight) * (0.72 + 0.28 * smoothstep(0, 0.065, age)) * fade;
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
        final anchor = c + s.labelOffset;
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
