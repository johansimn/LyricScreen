import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../color_utils.dart';
import 'effect_stage.dart';

/// Web: a living silk orb web spun around the lyric line. Every word shoots a braided radial
/// strand from the hub, lands at its tip as a bright readable node, and then capture threads fill
/// the sectors between landed strands. Dew beads catch album light, the web twangs when a word
/// lands, and the whole web lifts away as the next line begins.
class WebStage extends StatelessWidget {
  const WebStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) {
    if (args.canvas.width <= 1 || args.canvas.height <= 1 || args.lyrics.lines.isEmpty) {
      return const SizedBox.expand();
    }
    final reduceMotion =
        args.settings.reduceMotion || (args.preview && !args.settings.showPreviewAnimations);
    final current = _WebLayoutCache.forArgs(args, args.lineIndex, reduceMotion);
    _WebLayout? previous;
    if (args.lineIndex > 0) {
      final prev = _WebLayoutCache.forArgs(args, args.lineIndex - 1, reduceMotion);
      if (args.time < prev.exit + _WebPainter.exitTime + 0.15) previous = prev;
    }
    return SizedBox.expand(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _WebPainter(
            args: args,
            current: current,
            previous: previous,
            reduceMotion: reduceMotion,
          ),
        ),
      ),
    );
  }
}

const double _shoot = 0.24;
const double _rungStagger = 0.045;
const double _rungDraw = 0.14;
const double _enterTime = 0.50;

class _WebLayoutCache {
  static final Map<String, _WebLayout> _entries = {};

  static _WebLayout forArgs(EffectStageArgs args, int index, bool reduceMotion) {
    final w = args.canvas.width.round();
    final h = args.canvas.height.round();
    final key = '${identityHashCode(args.lyrics)}|$index|$w|$h|${args.settings.font.name}|'
        '${args.settings.textScale.toStringAsFixed(3)}|${args.preview ? 1 : 0}|${reduceMotion ? 1 : 0}';
    final hit = _entries[key];
    if (hit != null) return hit;
    final made = _WebLayout.build(args, index, reduceMotion);
    if (_entries.length > 8) _entries.remove(_entries.keys.first);
    _entries[key] = made;
    return made;
  }
}

class _Spoke {
  const _Spoke({
    required this.angle,
    required this.length,
    required this.appear,
    required this.word,
    required this.rungs,
  });

  final double angle;
  final double length;
  final double appear;
  final int? word;
  final List<double> rungs;
}

class _Dew {
  const _Dew({required this.point, required this.r, required this.phase, required this.tint});

  final Offset point;
  final double r;
  final double phase;
  final double tint;
}

class _WordSlot {
  const _WordSlot({
    required this.text,
    required this.start,
    required this.end,
    required this.width,
    required this.height,
  });

  final String text;
  final double start;
  final double end;
  final double width;
  final double height;
}

class _WebLayout {
  _WebLayout({
    required this.index,
    required this.enter,
    required this.exit,
    required this.center,
    required this.radius,
    required this.phase,
    required this.spokes,
    required this.words,
    required this.dew,
    required this.motes,
    required this.fontSize,
    required this.unit,
    required this.size,
    required this.reduceMotion,
    required this.preview,
  });

  final int index;
  final double enter;
  final double exit;
  final Offset center;
  final double radius;
  final double phase;
  final List<_Spoke> spokes;
  final List<_WordSlot> words;
  final List<_Dew> dew;
  final List<_Dew> motes;
  final double fontSize;
  final double unit;
  final Size size;
  final bool reduceMotion;
  final bool preview;

  static _WebLayout build(EffectStageArgs args, int index, bool reduceMotion) {
    final size = args.canvas;
    final W = size.width;
    final H = size.height;
    final lines = args.lyrics.lines;
    final line = lines[index];
    final preview = args.preview;
    final detail = reduceMotion ? 0.52 : (preview ? 0.68 : 1.0);

    final unit = math.min(math.max(math.min(W / 412, H / 760), 0.35), 1.25);
    final textScale = preview ? 1.0 : args.settings.textScale.clamp(0.85, 1.30).toDouble();
    final baseFs = preview
        ? math.min(W * 0.090, H * 0.200)
        : math.min(W * 0.075, H * 0.130) * textScale;
    final fontSize = baseFs.clamp(preview ? 9.0 : 15.0, preview ? 24.0 : 48.0).toDouble();
    final style = TextStyle(
      fontSize: fontSize,
      fontFamily: args.settings.font.family,
      fontWeight: FontWeight.w800,
      height: 1.0,
      letterSpacing: -fontSize * 0.018,
    );

    var rng = _Seeded((index + 1) * 0x9E3779B9 + 17);
    final words = line.words;
    final wordCount = words.length;
    final actualCount = wordCount == 0 ? 1 : wordCount;
    final count = math.max(actualCount, ((preview ? 8 : (W < 480 ? 10 : 14)) * detail).round());
    final base = -math.pi / 2; // Lock word 0 cleanly to 12 o'clock clockwise start
    final step = 2 * math.pi / count;

    final slots = <int>[];
    for (var k = 0; k < wordCount; k++) {
      slots.add((k * count / actualCount).floor());
    }
    final wordAt = List<int?>.filled(count, null);
    for (var k = 0; k < slots.length; k++) {
      wordAt[slots[k]] = k;
    }

    final radius = math.min(W, H) *
        (preview ? 0.275 : 0.305) *
        (0.88 + 0.12 * textScale) *
        (H > W * 1.45 ? 1.04 : 1.0);
    final enter = line.start - 0.50;
    var exit = index + 1 < lines.length ? lines[index + 1].start - 0.50 : line.end + 4.0;
    final lastEnd = words.isEmpty ? line.start : words.last.end;
    final duration = args.lyrics.lines.isEmpty
        ? 0.0
        : math.max(lines.last.end, lastEnd) + 4.0;
    if (index + 1 == lines.length && duration > lastEnd + _WebPainter.exitTime) {
      exit = math.max(math.min(exit, duration - _WebPainter.exitTime), lastEnd);
    }

    final center = Offset(
      W * 0.5 + rng.range(-0.04, 0.04) * W,
      (preview ? H * 0.48 : H * 0.46) + rng.range(-0.035, 0.035) * H,
    );

    final ringCount = math.max(5, ((preview ? 7 : 10) * detail).round());
    final spokes = <_Spoke>[];
    for (var j = 0; j < count; j++) {
      final isWordZero = wordAt[j] == 0;
      final angleJitter = isWordZero ? 0.0 : rng.range(wordAt[j] != null ? -0.10 : -0.22, wordAt[j] != null ? 0.10 : 0.22) * step;
      final angle = base + j * step + angleJitter;
      final length = radius * rng.range(0.84, 1.08);
      final wordIndex = wordAt[j];
      final appear = wordIndex != null
          ? words[wordIndex].start - _shoot
          : enter + 0.05 * j;
      final rungs = <double>[];
      for (var m = 0; m < ringCount; m++) {
        rungs.add(0.26 +
            0.66 * m / math.max(ringCount - 1, 1) +
            rng.range(-0.025, 0.025));
      }
      spokes.add(_Spoke(
        angle: angle,
        length: length,
        appear: appear,
        word: wordIndex,
        rungs: rungs,
      ));
    }

    final wordSlots = <_WordSlot>[];
    for (var i = 0; i < words.length; i++) {
      final display = words[i].display.isEmpty ? words[i].text.trim() : words[i].display;
      final painter = _measure(display.isEmpty ? ' ' : display, style);
      wordSlots.add(_WordSlot(
        text: display,
        start: words[i].start,
        end: math.max(words[i].end, words[i].start + 0.08),
        width: painter.width,
        height: math.max(painter.height, fontSize),
      ));
    }

    // Dew sits where capture silk meets radial silk, plus a few beads along the strands.
    final dew = <_Dew>[];
    final maxDew = preview ? 44 : 110;
    for (var j = 0; j < count && dew.length < maxDew; j++) {
      final a = spokes[j];
      final b = spokes[(j + 1) % count];
      final ringPairs = math.min(a.rungs.length, b.rungs.length);
      for (var k = 0; k < ringPairs && dew.length < maxDew; k++) {
        if ((j + k) % 2 != 0) continue;
        final ra = a.rungs[k], rb = b.rungs[k];
        final pa = _dir(a.angle) * (ra * a.length);
        final pb = _dir(b.angle) * (rb * b.length);
        final mid = (pa + pb) * 0.5;
        final sag = mid * (-0.07 - 0.015 * math.sin(j + k.toDouble()));
        for (final f in const [0.27, 0.63]) {
          if (dew.length >= maxDew) break;
          final q = Offset.lerp(pa, pb, f)! + sag * (1 - (f - 0.5).abs() * 2);
          dew.add(_Dew(
            point: q,
            r: rng.range(0.65, 1.75) * unit,
            phase: rng.range(0, 6.28),
            tint: rng.unit(),
          ));
        }
      }
      for (final f in const [0.34, 0.71]) {
        if (dew.length >= maxDew) break;
        final q = _dir(a.angle) * (a.length * f);
        dew.add(_Dew(
          point: q,
          r: rng.range(0.50, 1.35) * unit,
          phase: rng.range(0, 6.28),
          tint: rng.unit(),
        ));
      }
    }

    final moteRng = _Seeded((index + 3) * 0x85EBCA6B + 41);
    final moteCount = ((preview ? 12 : 38) * detail).round();
    final motes = <_Dew>[];
    for (var i = 0; i < math.max(6, moteCount); i++) {
      motes.add(_Dew(
        point: Offset(moteRng.range(0, W), moteRng.range(0, H)),
        r: moteRng.range(0.45, 1.7) * math.max(unit, 0.55),
        phase: moteRng.range(0, 6.28),
        tint: moteRng.unit(),
      ));
    }

    return _WebLayout(
      index: index,
      enter: enter,
      exit: exit,
      center: center,
      radius: radius,
      phase: rng.range(0, 6.28),
      spokes: spokes,
      words: wordSlots,
      dew: dew,
      motes: motes,
      fontSize: fontSize,
      unit: unit,
      size: size,
      reduceMotion: reduceMotion,
      preview: preview,
    );
  }
}

class _WebPainter extends CustomPainter {
  _WebPainter({
    required this.args,
    required this.current,
    required this.previous,
    required this.reduceMotion,
  });

  final EffectStageArgs args;
  final _WebLayout current;
  final _WebLayout? previous;
  final bool reduceMotion;

  static const double exitTime = 0.60;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 1 || size.height <= 1) return;
    final W = size.width;
    final H = size.height;
    final t = args.time;
    final cText = args.colors.text.color;
    final cHighlight = args.colors.highlight.color;
    final cSecondary = args.colors.secondary.color;
    final frost = Color.lerp(cText, const Color(0xFF76BDED), 0.38)!;
    final thread = Color.lerp(frost, cHighlight, 0.20)!;
    final violet = Color.lerp(const Color(0xFF8770FF), cHighlight, 0.31)!;
    final unit = math.min(math.max(math.min(W / 412, H / 760), 0.35), 1.25);

    canvas.save();
    canvas.clipRect(Offset.zero & size);

    // Soft moonlit pool behind the web.
    final glowCenter = Offset(W * 0.5, H * 0.46);
    final glowR = math.min(W, H) * 0.64;
    canvas.drawCircle(
      glowCenter,
      glowR,
      Paint()
        ..shader = ui.Gradient.radial(glowCenter, glowR, [
          cHighlight.withValues(alpha: 0.10),
          cSecondary.withValues(alpha: 0.045),
          cSecondary.withValues(alpha: 0),
        ], const [0.0, 0.48, 1.0]),
    );

    // Slow silk ribbons crossing the space behind the web.
    final motion = reduceMotion ? 0.0 : 1.0;
    for (var i = 0; i < 3; i++) {
      final k = i + 1.0;
      final phase = current.phase * 0.6 + i * 1.9;
      final rise = (0.06 + 0.29 * i) * H;
      final drift = (i.isEven ? 1 : -1) * (0.10 + 0.05 * i) * H;
      final path = Path()
        ..moveTo(-W * 0.08, rise)
        ..cubicTo(
          W * 0.16,
          rise - (0.16 + 0.06 * i) * H + math.sin(t * 0.17 + phase) * 10 * unit * motion,
          W * 0.72,
          rise + drift + (0.18 + 0.07 * i) * H + math.cos(t * 0.20 + phase) * 12 * unit * motion,
          W * 1.08,
          rise + drift * 0.62,
        );
      final cool = Color.lerp(const Color(0xFF75B8F7), cHighlight, k * 0.17)!;
      final hot = Color.lerp(const Color(0xFFDE73D9), cHighlight, 0.41)!;
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = (0.55 + 0.32 * k) * unit
        ..shader = ui.Gradient.linear(
          Offset(0, rise),
          Offset(W, H * 0.48),
          [
            cool.withValues(alpha: 0),
            cool.withValues(alpha: 0.22),
            hot.withValues(alpha: 0.24),
            hot.withValues(alpha: 0),
          ],
          const [0.0, 0.28, 0.72, 1.0],
        );
      canvas.drawPath(path, p);
    }

    _drawMotes(canvas, current, t, cHighlight, unit, motion);

    if (previous != null) {
      _drawWeb(canvas, previous!, t, cText, cHighlight, cSecondary, frost, thread, violet, unit, motion);
    }
    _drawWeb(canvas, current, t, cText, cHighlight, cSecondary, frost, thread, violet, unit, motion);

    // Gentle vignette keeps focus on the silk and words.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(W * 0.5, H * 0.5),
          math.max(W, H) * 0.72,
          [
            Colors.black.withValues(alpha: 0),
            Colors.black.withValues(alpha: 0),
            Colors.black.withValues(alpha: 0.20),
          ],
          const [0.0, 0.58, 1.0],
        ),
    );
    canvas.restore();
  }

  void _drawMotes(Canvas canvas, _WebLayout layout, double t, Color cHighlight, double unit, double motion) {
    final ice = const Color(0xFFA3DBFF);
    final rose = Color.lerp(const Color(0xFFFF94CC), cHighlight, 0.22)!;
    for (final mote in layout.motes) {
      final x = mote.point.dx + math.sin(t * 0.21 + mote.phase) * 7 * unit * motion;
      final y = mote.point.dy + math.cos(t * 0.17 + mote.phase * 1.3) * 5 * unit * motion;
      final pulse = layout.reduceMotion ? 0.55 : 0.50 + 0.50 * math.sin(t * 1.1 + mote.phase);
      final tint = Color.lerp(ice, rose, mote.tint)!;
      final r = mote.r * (0.70 + 0.60 * pulse);
      final center = Offset(x, y);
      canvas.drawCircle(
        center,
        r * 3.0,
        Paint()
          ..shader = ui.Gradient.radial(center, r * 3.0, [
            tint.withValues(alpha: 0.18 * pulse),
            tint.withValues(alpha: 0),
          ]),
      );
      canvas.drawCircle(center, r * 0.55, Paint()..color = tint.withValues(alpha: 0.38 + 0.42 * pulse));
    }
  }

  void _drawWeb(
    Canvas canvas,
    _WebLayout web,
    double t,
    Color cText,
    Color cHighlight,
    Color cSecondary,
    Color frost,
    Color thread,
    Color violet,
    double unit,
    double motion,
  ) {
    if (t < web.enter || t >= web.exit + exitTime) return;
    final enterK = _easeOutCubic(((t - web.enter) / _enterTime).clamp(0.0, 1.0));
    final exitK = _easeInOutCubic(((t - web.exit) / exitTime).clamp(0.0, 1.0));
    final alpha = (enterK * (1 - exitK)).clamp(0.0, 1.0);
    if (alpha <= 0.002) return;

    final scale = (0.90 + 0.10 * enterK) * (1 - 0.08 * exitK);
    final sway = motion * 0.018 * math.sin(2 * math.pi * t / 6.1 + web.phase);
    final radius = web.radius;

    canvas.save();
    canvas.translate(web.center.dx, web.center.dy - 34 * unit * exitK);
    canvas.rotate(sway);
    canvas.scale(scale, scale);
    if (alpha < 0.998) {
      canvas.saveLayer(
        Rect.fromCircle(center: Offset.zero, radius: math.max(web.size.width, web.size.height) * 1.25),
        Paint()..color = Color.fromRGBO(255, 255, 255, alpha),
      );
    }

    final mistR = radius * 1.25;
    canvas.drawCircle(
      Offset.zero,
      mistR,
      Paint()
        ..shader = ui.Gradient.radial(Offset.zero, mistR, [
          frost.withValues(alpha: 0.15),
          cHighlight.withValues(alpha: 0.06),
          cHighlight.withValues(alpha: 0),
        ], const [0.0, 0.48, 1.0]),
    );

    final spokes = web.spokes;
    final n = spokes.length;
    double grown(_Spoke s) => _easeOutBack(((t - s.appear) / _shoot).clamp(0.0, 1.35), 1.1);

    // 1. Capture threads, filled sector by sector as both neighbouring radial strands land.
    final rungs = Path();
    for (var j = 0; j < n; j++) {
      final a = spokes[j], b = spokes[(j + 1) % n];
      final ready = math.max(a.appear, b.appear) + _shoot;
      if (t <= ready) continue;
      final pairs = math.min(a.rungs.length, b.rungs.length);
      for (var k = 0; k < pairs; k++) {
        final local = (t - ready - (pairs - 1 - k) * _rungStagger) / _rungDraw;
        if (local <= 0) continue;
        final ra = a.rungs[k], rb = b.rungs[k];
        final pa = _dir(a.angle) * (ra * a.length);
        final pb = _dir(b.angle) * (rb * b.length);
        final mid = (pa + pb) * 0.5;
        final sag = mid * (-0.07 - motion * 0.015 * math.sin(t * 1.7 + j + web.phase));
        final ctl = mid + sag;
        final e = _easeOutCubic(local.clamp(0.0, 1.0));
        final q1 = Offset.lerp(pa, ctl, e)!;
        final q2 = Offset.lerp(ctl, pb, e)!;
        final end = Offset.lerp(q1, q2, e)!;
        rungs.moveTo(pa.dx, pa.dy);
        rungs.quadraticBezierTo(q1.dx, q1.dy, end.dx, end.dy);
      }
    }

    if (!rungs.getBounds().isEmpty) {
      canvas.drawPath(
        rungs,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 3.4 * unit
          ..color = Colors.black.withValues(alpha: 0.28),
      );

      // Depth echoes of the web, offset and skewed like a second plane of silk.
      canvas.save();
      canvas.scale(1.18, 0.81);
      canvas.rotate(-0.24 + motion * math.sin(t * 0.32) * 0.09);
      canvas.translate(radius * 0.10, radius * 0.31);
      canvas.drawPath(
        rungs,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 0.82 * unit
          ..color = violet.withValues(alpha: 0.56),
      );
      canvas.restore();

      canvas.save();
      canvas.scale(0.87, 1.28);
      canvas.rotate(-0.10 - motion * math.sin(t * 0.25) * 0.06);
      canvas.translate(radius * 0.05, radius * 0.10);
      canvas.drawPath(
        rungs,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 0.71 * unit
          ..color = frost.withValues(alpha: 0.32),
      );
      canvas.restore();

      canvas.drawPath(
        rungs,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 4.2 * unit
          ..color = cHighlight.withValues(alpha: 0.17),
      );
      canvas.drawPath(
        rungs,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.12 * unit
          ..shader = ui.Gradient.sweep(
            Offset.zero,
            [
              thread.withValues(alpha: 0.28),
              frost.withValues(alpha: 0.61),
              cHighlight.withValues(alpha: 0.85),
              thread.withValues(alpha: 0.28),
            ],
            const [0.0, 0.33, 0.66, 1.0],
            TileMode.clamp,
            (web.phase + motion * t * 0.28) % (2 * math.pi),
          ),
      );
      canvas.save();
      canvas.translate(0.55 * unit, -0.45 * unit);
      canvas.drawPath(
        rungs,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 0.42 * unit
          ..color = frost.withValues(alpha: 0.24),
      );
      canvas.restore();
    }

    if (motion > 0 && web.words.isNotEmpty) {
      var active = -1;
      for (var i = 0; i < web.words.length; i++) {
        if (web.words[i].start <= t) active = i;
      }
      if (active >= 0) {
        final age = t - web.words[active].start;
        if (age >= 0 && age < 1.1) {
          _ripple(canvas, spokes, radius, age, web.phase, cHighlight, frost, unit);
        }
      }
    }

    // 2. Radial strands. Each word's strand shoots out, twangs, and burns bright while sung.
    const hub = 0.07;
    for (final s in spokes) {
      if (t < s.appear) continue;
      final e = grown(s);
      final d = _dir(s.angle);
      final from = d * (s.length * hub);
      final to = d * (s.length * e);
      final age = t - s.appear - _shoot;
      final twang = age > 0 && motion > 0
          ? 8.5 * unit * math.exp(-age / 0.20) * math.sin(2 * math.pi * 10 * age)
          : 0.0;
      final normal = Offset(-d.dy, d.dx);
      final wind = motion * 1.8 * unit * math.sin(t * 0.9 + s.angle * 3.1 + web.phase);
      final ctl = (from + to) * 0.5 + normal * (twang + wind);
      final path = Path()
        ..moveTo(from.dx, from.dy)
        ..quadraticBezierTo(ctl.dx, ctl.dy, to.dx, to.dy);

      var lit = 0.0;
      if (s.word != null) {
        final w = web.words[s.word!];
        lit = t <= w.end ? _onset(w.start, w.end, t) : 1 - _smoothstep(w.end, w.end + 0.8, t);
      }
      final baseCol = s.word == null
          ? thread.withValues(alpha: 0.45)
          : thread.withValues(alpha: 0.85);
      final col = Color.lerp(baseCol, cHighlight, lit)!;

      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.2 * unit
          ..strokeCap = StrokeCap.round
          ..color = Colors.black.withValues(alpha: 0.34),
      );

      if (lit > 0.01) {
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (1.2 + 1.0 * lit) * unit
            ..strokeCap = StrokeCap.round
            ..color = cHighlight.withValues(alpha: 0.75 * lit)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, 6 * unit),
        );
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (1.2 + 1.0 * lit) * unit
            ..strokeCap = StrokeCap.round
            ..color = col,
        );
      } else {
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (s.word == null ? 0.9 : 1.2) * unit
            ..strokeCap = StrokeCap.round
            ..color = col,
        );
      }

      canvas.drawPath(
        Path()
          ..moveTo(from.dx, from.dy)
          ..quadraticBezierTo(
            ctl.dx + normal.dx * 0.62 * unit,
            ctl.dy + normal.dy * 0.62 * unit,
            to.dx,
            to.dy,
          ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.42 * unit
          ..strokeCap = StrokeCap.round
          ..color = frost.withValues(alpha: 0.28 + 0.28 * lit),
      );

      if (s.word != null && t >= s.appear + _shoot * 0.75) {
        final knotR = (1.7 + 1.4 * lit) * unit;
        canvas.drawCircle(to, knotR, Paint()..color = Color.lerp(frost, cHighlight, 0.5)!.withValues(alpha: 0.78));
        final tailCtl = to + d * (web.fontSize * 0.20) + normal * (2.2 * unit * math.sin(t * 1.3 + s.word!));
        final tailEnd = to + d * (web.fontSize * 0.42);
        canvas.drawPath(
          Path()
            ..moveTo(to.dx, to.dy)
            ..quadraticBezierTo(tailCtl.dx, tailCtl.dy, tailEnd.dx, tailEnd.dy),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.62 * unit
            ..strokeCap = StrokeCap.round
            ..color = thread.withValues(alpha: 0.42),
        );
      }

      if (motion > 0 && s.word != null) {
        final w = web.words[s.word!];
        final k = (t - w.start + 0.20) / 0.56;
        if (k > 0 && k < 1) {
          final travel = _easeOutCubic(k);
          final spark = d * (s.length * (0.08 + travel * 0.92));
          final tail = d * (s.length * math.max(0.04, 0.82 * travel));
          final strength = math.sin(k * math.pi);
          canvas.drawLine(
            tail,
            spark,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3.4 * unit
              ..strokeCap = StrokeCap.round
              ..shader = ui.Gradient.linear(
                tail,
                spark,
                [
                  cHighlight.withValues(alpha: 0),
                  cHighlight.withValues(alpha: strength),
                ],
              ),
          );
          canvas.drawCircle(
            spark,
            2.2 * unit,
            Paint()..color = Color.lerp(frost, cHighlight, 0.44)!.withValues(alpha: strength),
          );
        }
      }
    }

    // 3. Hub: a tight little spiral, spun as the web appears.
    final hubR = radius * 0.07;
    final hubK = _clamp01((t - web.enter) / 0.6);
    final hubU = 48 * hubK;
    if (hubU > 1) {
      final hubPath = Path();
      final steps = hubU.ceil();
      for (var i = 0; i <= steps; i++) {
        final u = math.min(i.toDouble(), hubU) / 48.0;
        final pt = _dir(u * 2.5 * 2 * math.pi) * (hubR * (0.2 + 0.8 * u));
        if (i == 0) {
          hubPath.moveTo(pt.dx, pt.dy);
        } else {
          hubPath.lineTo(pt.dx, pt.dy);
        }
      }
      canvas.drawPath(
        hubPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8 * unit
          ..strokeCap = StrokeCap.round
          ..color = thread.withValues(alpha: 0.72),
      );
    }

    // 4. Dew: beads on the threads, glinting as the light moves.
    for (final bead in web.dew) {
      final glint = motion > 0 ? math.pow(math.max(0.0, math.sin(t * 2.3 + bead.phase)), 9).toDouble() : 0.35;
      final r = bead.r * (0.82 + 0.5 * glint);
      final tint = Color.lerp(frost, cHighlight, bead.tint * 0.55 + glint * 0.35)!;
      canvas.drawCircle(
        bead.point,
        r * 2.8,
        Paint()
          ..shader = ui.Gradient.radial(bead.point, r * 2.8, [
            tint.withValues(alpha: 0.22 * glint + 0.08),
            tint.withValues(alpha: 0),
          ]),
      );
      canvas.drawCircle(bead.point, r, Paint()..color = tint.withValues(alpha: 0.34 + 0.58 * glint));
      if (glint > 0.72) {
        final p = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8 * unit
          ..strokeCap = StrokeCap.round
          ..color = frost.withValues(alpha: glint * 0.62);
        canvas.drawLine(
          Offset(bead.point.dx - r * 2.2, bead.point.dy),
          Offset(bead.point.dx + r * 2.2, bead.point.dy),
          p,
        );
        canvas.drawLine(
          Offset(bead.point.dx, bead.point.dy - r * 2.7),
          Offset(bead.point.dx, bead.point.dy + r * 2.7),
          p,
        );
      }
    }

    // 5. Words at the strand tips: newest word pops BIGGEST & ultra-legible, prior words shrink clockwise.
    final wordDraws = <({
      _WordSlot word,
      Offset tip,
      double appear,
      double scale,
      double alpha,
      double glow,
      Color col,
      bool isOrigin,
    })>[];
    for (final s in spokes) {
      if (s.word == null || t < s.appear + _shoot * 0.55) continue;
      final k = s.word!;
      final w = web.words[k];
      final d = _dir(s.angle);
      final age = t - w.start;
      final nextStart = k + 1 < web.words.length ? math.min(web.words[k + 1].start, web.exit) : web.exit;
      final handoffOut = k + 1 < web.words.length ? _smoothstep(nextStart - 0.04, nextStart + 0.20, t) : 0.0;
      final isNewest = 1.0 - handoffOut;
      final pop = reduceMotion ? 1.0 : _easeOutBack(((age + 0.08) / 0.28).clamp(0.0, 1.0), 1.4);
      final olderScale = math.max(0.62, 0.74 - 0.025 * math.max(0, web.words.length - 1 - k));
      final dynScale = (isNewest * (1.34 * (0.76 + 0.24 * pop)) + handoffOut * olderScale).clamp(0.60, 1.42);

      final rawTip = d * (s.length * grown(s) + web.fontSize * (0.58 + 0.22 * isNewest));
      final half = math.min(web.size.width * 0.44, w.width * dynScale * 0.52 + 12 * unit);
      final left = half + 8 * unit - web.center.dx;
      final right = web.size.width - web.center.dx - half - 8 * unit;
      final vPad = web.fontSize * (0.72 + 0.24 * isNewest);
      final top = vPad - web.center.dy;
      final bottom = web.size.height - web.center.dy - vPad;
      final tip = Offset(
        (rawTip.dx + d.dx * half * 0.44).clamp(math.min(left, right), math.max(left, right)).toDouble(),
        (rawTip.dy + d.dy * web.fontSize * 0.24).clamp(math.min(top, bottom), math.max(top, bottom)).toDouble(),
      );
      final appear = _smoothstep(s.appear + _shoot * 0.55, s.appear + _shoot + 0.08, t);
      if (appear <= 0.001) continue;
      final on = _onset(w.start, w.end, t);
      final glow = on * isNewest;
      final col = Color.lerp(
        cText,
        cHighlight,
        t < w.end ? 0.30 + 0.70 * on : 0.25 * isNewest,
      )!;
      wordDraws.add((
        word: w,
        tip: tip,
        appear: appear,
        scale: dynScale,
        alpha: appear * (0.66 + 0.34 * isNewest),
        glow: glow,
        col: col,
        isOrigin: k == 0,
      ));
    }
    wordDraws.sort((a, b) => a.scale.compareTo(b.scale));
    for (final item in wordDraws) {
      if (item.isOrigin) {
        canvas.drawCircle(
          Offset(item.tip.dx, item.tip.dy - web.fontSize * item.scale * 0.66),
          3.4 * unit,
          Paint()..color = cHighlight.withValues(alpha: 0.78 * item.alpha),
        );
      }
      _drawWord(
        canvas: canvas,
        web: web,
        word: item.word,
        tip: item.tip,
        scale: item.scale,
        appear: item.alpha,
        glow: item.glow,
        col: item.col,
        cHighlight: cHighlight,
        unit: unit,
      );
    }

    if (alpha < 0.998) canvas.restore();
    canvas.restore();
  }

  void _drawWord({
    required Canvas canvas,
    required _WebLayout web,
    required _WordSlot word,
    required Offset tip,
    required double scale,
    required double appear,
    required double glow,
    required Color col,
    required Color cHighlight,
    required double unit,
  }) {
    final maxLabelWidth = web.size.width * 0.84;
    final baseStyle = TextStyle(
      fontSize: web.fontSize,
      fontFamily: args.settings.font.family,
      fontWeight: FontWeight.w800,
      height: 1.0,
      letterSpacing: -web.fontSize * 0.018,
    );
    final measurePainter = _measure(word.text, baseStyle);
    final fit = math.min(1.0, maxLabelWidth / math.max(measurePainter.width * scale, 1.0));
    final fs = web.fontSize * fit * scale;

    // Dark obsidian radial scrim behind label for maximum legibility over silk lines.
    final scrimRx = math.max(fs * 1.4, measurePainter.width * scale * 0.70);
    final scrimRy = fs * 0.74;
    final scrimRect = Rect.fromCenter(center: tip, width: scrimRx * 2, height: scrimRy * 2);
    canvas.drawOval(
      scrimRect,
      Paint()
        ..shader = ui.Gradient.radial(
          tip,
          math.max(scrimRx, scrimRy),
          [
            Colors.black.withValues(alpha: 0.58 * appear),
            Colors.transparent,
          ],
        ),
    );

    final fillPainter = TextPainter(
      text: TextSpan(
        text: word.text,
        style: baseStyle.copyWith(
          fontSize: fs,
          letterSpacing: fs * -0.018,
          color: col.withValues(alpha: appear),
          shadows: [
            Shadow(
              color: Colors.black.withValues(alpha: 0.92 * appear),
              blurRadius: 2.6 * unit,
              offset: Offset(0, 1.2 * unit),
            ),
            if (glow > 0.01)
              Shadow(
                color: cHighlight.withValues(alpha: 0.75 * glow * appear),
                blurRadius: fs * 0.24,
              ),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    fillPainter.paint(canvas, Offset(tip.dx - fillPainter.width / 2, tip.dy - fillPainter.height / 2));
  }

  void _ripple(
    Canvas canvas,
    List<_Spoke> spokes,
    double radius,
    double age,
    double phase,
    Color accent,
    Color ice,
    double unit,
  ) {
    final travel = _easeOutCubic((age / 1.08).clamp(0.0, 1.0));
    final pulse = _smoothstep(0, 0.09, age) * (1 - _smoothstep(0.28, 1.08, age));
    if (pulse <= 0.002) return;
    for (var front = 0; front < 3; front++) {
      final reach = math.max(0.05, travel - front * 0.14);
      final pts = [
        for (final s in spokes) _dir(s.angle) * (s.length * reach),
      ];
      if (pts.isEmpty) continue;
      final wave = Path()..moveTo(pts[0].dx, pts[0].dy);
      for (var i = 0; i < pts.length; i++) {
        final a = pts[i], b = pts[(i + 1) % pts.length];
        final control = (a + b) * (0.54 + 0.035 * math.sin(phase + i * 2.7 - age * 18));
        wave.quadraticBezierTo(control.dx, control.dy, b.dx, b.dy);
      }
      final glow = Color.lerp(accent, ice, 0.26 + front * 0.29)!;
      final alpha = pulse * (1 - front * 0.23);
      canvas.drawPath(
        wave,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 9 * unit
          ..color = glow.withValues(alpha: alpha * 0.23),
      );
      canvas.drawPath(
        wave,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.3 * unit
          ..shader = ui.Gradient.sweep(
            Offset.zero,
            [
              ice.withValues(alpha: alpha * 0.88),
              glow.withValues(alpha: alpha * 0.5),
              Colors.white.withValues(alpha: alpha),
              ice.withValues(alpha: alpha * 0.88),
            ],
            const [0.0, 0.33, 0.66, 1.0],
            TileMode.clamp,
          ),
      );
    }
    for (var i = 0; i < 24; i++) {
      final a = i * 2.3999 + phase;
      final reach = radius * travel * (0.48 + 0.18 * math.sin(i * 12.1));
      final center = Offset(math.cos(a) * reach, math.sin(a) * reach);
      final r = (0.9 + 1.3 * math.sin(i + phase).abs()) * unit * (1 - age * 0.45);
      if (r <= 0.1) continue;
      canvas.drawCircle(center, r, Paint()..color = ice.withValues(alpha: pulse * 0.82));
    }
  }

  @override
  bool shouldRepaint(covariant _WebPainter oldDelegate) =>
      oldDelegate.args.time != args.time ||
      oldDelegate.args.lineIndex != args.lineIndex ||
      oldDelegate.args.colors != args.colors ||
      oldDelegate.args.canvas != args.canvas ||
      oldDelegate.args.settings.reduceMotion != args.settings.reduceMotion ||
      oldDelegate.args.settings.font != args.settings.font ||
      oldDelegate.args.settings.textScale != args.settings.textScale ||
      oldDelegate.reduceMotion != reduceMotion ||
      oldDelegate.current.index != current.index;
}

Offset _dir(double angle) => Offset(math.cos(angle), math.sin(angle));

double _clamp01(double x) => x.clamp(0.0, 1.0).toDouble();

double _smoothstep(double e0, double e1, double x) {
  if (e1 == e0) return x < e0 ? 0 : 1;
  final t = _clamp01((x - e0) / (e1 - e0));
  return t * t * (3 - 2 * t);
}

double _easeOutCubic(double t) {
  final u = 1 - _clamp01(t);
  return 1 - u * u * u;
}

double _easeInOutCubic(double t) {
  final x = _clamp01(t);
  return x < 0.5 ? 4 * x * x * x : 1 - math.pow(-2 * x + 2, 3).toDouble() / 2;
}

double _easeOutBack(double t, double s) {
  final x = _clamp01(t) - 1;
  return 1 + x * x * ((s + 1) * x + s);
}

double _onset(double start, double end, double t) {
  final h = math.min(0.05, math.max((end - start) / 2, 0.005));
  return _smoothstep(start - h, start + h, t);
}

TextPainter _measure(String text, TextStyle style) => TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();

class _Seeded {
  _Seeded(this._state);
  int _state;

  int _next() {
    _state = (_state * 1664525 + 1013904223) & 0x7fffffff;
    return _state;
  }

  double unit() => _next() / 0x7fffffff;

  double range(double a, double b) => a + (b - a) * unit();
}
