import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../color_utils.dart';
import 'effect_stage.dart';
import 'mac_kit.dart' show FrameDemand, MacShownFrame, macDemandDue;
import 'phone_kit.dart' show PhoneSchedule;
import 'style_paint_utils.dart';

/// Darts ("og og" oblique board): each sung word throws a steel-tip dart that lands on the
/// angled pub dartboard right on word onset — with the last word of every line landing dead on
/// the bullseye — while the cumulative caption grows cleanly below.
class DartsStage extends StatefulWidget {
  const DartsStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  State<DartsStage> createState() => _DartsStageState();
}

/// The stage's picture and frame demand at song time t, for tests.
@visibleForTesting
({void Function(Canvas canvas, Size size, double t) paint, FrameDemand Function(double t) demand}) debugDartsFrames(EffectStageArgs args) {
  final layout = _dartsLayoutFor(args);
  return (
    paint: (canvas, size, t) =>
        _DartsPainter(args: args.atTime(t), layout: layout, shown: MacShownFrame()).paint(canvas, size),
    demand: layout.schedule(args.settings.reduceMotion).demand,
  );
}

class _DartsStageState extends State<DartsStage> {
  final _shown = MacShownFrame();

  @override
  Widget build(BuildContext context) {
    final args = widget.args;
    final layout = _dartsLayoutFor(args);
    return Semantics(
      label: args.line.displayText,
      child: SizedBox(
        width: args.canvas.width,
        height: args.canvas.height,
        child: RepaintBoundary(
          child: CustomPaint(
            size: args.canvas,
            painter: _DartsPainter(args: args, layout: layout, shown: _shown),
          ),
        ),
      ),
    );
  }
}

const double _flightTime = 0.27;
const List<int> _boardScores = [20, 1, 18, 4, 13, 6, 10, 15, 2, 17, 3, 19, 7, 16, 8, 11, 14, 9, 12, 5];

class _Shot {
  const _Shot({
    required this.start,
    required this.next,
    required this.fade,
    required this.target,
    required this.angle,
    required this.wordText,
    required this.captionText,
  });

  final double start;
  final double next;
  final double fade;
  final Offset target;
  final double angle;
  final String wordText;
  final String captionText;
}

class _DartsLayout {
  const _DartsLayout({
    required this.center,
    required this.radius,
    required this.shots,
    required this.starts,
    required this.barrelFontSize,
    required this.captionFontSize,
    required this.fontFamily,
    required this.motionSchedule,
    required this.reduceSchedule,
  });

  final Offset center;
  final double radius;
  final List<_Shot> shots;
  final List<double> starts;
  final double barrelFontSize;
  final double captionFontSize;
  final String? fontFamily;

  /// DartsStyle's frame schedule, with and without Reduce Motion (its windows depend on it).
  final PhoneSchedule motionSchedule, reduceSchedule;

  PhoneSchedule schedule(bool reduceMotion) => reduceMotion ? reduceSchedule : motionSchedule;
}

final Map<String, _DartsLayout> _dartsCache = <String, _DartsLayout>{};

_DartsLayout _dartsLayoutFor(EffectStageArgs args) {
  final W = args.canvas.width;
  final H = args.canvas.height;
  final key = '${W.toStringAsFixed(1)}x${H.toStringAsFixed(1)}|'
      '${args.settings.textScale.toStringAsFixed(2)}|${args.settings.font.name}|'
      '${args.preview ? 1 : 0}|${identityHashCode(args.lyrics)}';
  final hit = _dartsCache[key];
  if (hit != null) return hit;

  final portrait = W < H * 0.85;
  final center = portrait ? Offset(W * 0.34, H * 0.42) : Offset(W * 0.255, H * 0.46);
  final radius = portrait ? math.min(H * 0.30, W * 0.38) : math.min(H * 0.405, W * 0.30);
  final sizeScale = args.preview ? 1.0 : args.settings.textScale.clamp(0.65, 1.45).toDouble();
  final barrelFs = math.max(12.0, 57.0 * sizeScale);
  final captionFs = math.max(10.0, math.min(W * 0.038, H * 0.067) * sizeScale * (args.preview ? 1.25 : 1.0));
  final family = args.settings.font.family;

  const distances = [0.45, 0.67, 0.29, 0.51];
  final shots = <_Shot>[];
  // DartsStyle.prepare's windows: each throw from its lead-in through the impact's wobble, and
  // each line's fade. Reduce Motion has no flight and a shorter settle, at 30 fps.
  final motion = <(double, double, double)>[], reduce = <(double, double, double)>[];
  final fps = args.preview ? 60.0 : 120.0;
  final lines = args.lyrics.lines;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final nextLine = (i + 1 < lines.length && lines[i + 1].words.isNotEmpty) ? lines[i + 1].words.first.start : null;
    final last = line.words.isEmpty ? line.end : line.words.last.end;
    final fade = math.min(nextLine ?? double.infinity, math.max(line.end, last));
    for (var j = 0; j < line.words.length; j++) {
      final word = line.words[j];
      final distance = j == line.words.length - 1 ? 0.0 : distances[j % 4];
      final angle = (j * 7 + i * 3) * math.pi / 10 - math.pi / 2;
      final target = Offset(
        center.dx + radius * 0.64 * distance * math.cos(angle),
        center.dy + radius * distance * math.sin(angle),
      );
      final next = j + 1 < line.words.length ? line.words[j + 1].start : fade;
      final fromIdx = math.max(0, j - 8);
      final caption = line.words.sublist(fromIdx, j + 1).map((w) => w.display).where((s) => s.isNotEmpty).join(' ');
      shots.add(_Shot(
        start: word.start,
        next: next,
        fade: fade,
        target: target,
        angle: angle,
        wordText: word.display,
        captionText: caption,
      ));
      motion.add((word.start - _flightTime, word.start + 0.64, fps));
      reduce.add((word.start, word.start + 0.22, 30));
    }
    motion.add((fade, fade + 0.36, fps));
    reduce.add((fade, fade + 0.36, 30));
  }

  final built = _DartsLayout(
    center: center,
    radius: radius,
    shots: shots,
    starts: shots.map((s) => s.start).toList(),
    barrelFontSize: barrelFs,
    captionFontSize: captionFs,
    fontFamily: family,
    motionSchedule: PhoneSchedule(motion),
    reduceSchedule: PhoneSchedule(reduce),
  );
  if (_dartsCache.length >= 4) {
    _dartsCache.remove(_dartsCache.keys.first);
  }
  _dartsCache[key] = built;
  return built;
}

class _DartsPainter extends CustomPainter {
  const _DartsPainter({required this.args, required this.layout, required this.shown});

  final EffectStageArgs args;
  final _DartsLayout layout;
  final MacShownFrame shown;

  int _lastAtOrBefore(List<double> list, double t) {
    var lo = 0;
    var hi = list.length - 1;
    var found = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (list[mid] <= t) {
        found = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return found;
  }

  @override
  void paint(Canvas canvas, Size size) {
    shown.t = args.time;
    final W = size.width;
    final H = size.height;
    final center = layout.center;
    final r = layout.radius;
    if (W <= 1 || H <= 1 || r <= 0) return;

    final t = args.time;
    final reduce = args.settings.reduceMotion;

    // 1. Classic deep teal pub wall radial glow behind oblique board.
    final full = Offset.zero & size;
    canvas.drawRect(
      full,
      Paint()
        ..shader = RadialGradient(
          center: Alignment((center.dx / W) * 2 - 1, (center.dy / H) * 2 - 1),
          radius: 0.9,
          colors: const [Color(0xFF335559), Color(0xFF11272C), Color(0xFF060F16)],
        ).createShader(full),
    );

    // 2. Oblique 20-sector championship board (`scale(0.64, 1.0)`).
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(r * 0.64 / 200.0, r / 200.0);
    _drawBoardFace(canvas);
    canvas.restore();

    final current = _lastAtOrBefore(layout.starts, t);
    final lead = reduce ? 0.0 : _flightTime;
    final last = _lastAtOrBefore(layout.starts, t + lead);
    if (last < 0) return;

    for (var j = math.max(0, current - 3); j <= last; j++) {
      final shot = layout.shots[j];
      final age = t - shot.start;
      final fade = 1 - smoothstep(shot.fade, shot.fade + 0.36, t);
      if (fade <= 0.004) continue;
      final x = shot.target.dx;
      final y = shot.target.dy;
      final flight = reduce ? 0.0 : clamp01(-age / _flightTime);
      final swing = reduce || age < 0 || age >= 0.63 ? 0.0 : math.sin(age * 52) * math.exp(-age * 12) * 0.075;
      final old = smoothstep(0, 0.21, t - shot.next);
      final opacity = (1 - 0.80 * old) * fade;
      final length = math.min(W * 0.57, W * 0.96 - x);
      final shrink = 1 - 0.51 * old;

      canvas.save();
      canvas.translate(x + flight * W * 0.87, y - math.sin(flight * 2.4) * r * 0.31);
      canvas.rotate(swing - 0.07 - 0.12 * flight + 0.26 * old * math.sin(shot.angle));
      canvas.scale(length / 560.0 * shrink, math.min(length / 560.0, H / 310.0) * shrink);
      _drawDart(canvas, shot.wordText, opacity);
      canvas.restore();

      if (!reduce && age >= 0 && age < 0.32) {
        final f = age / 0.32;
        canvas.drawCircle(
          shot.target,
          r * 0.24 * f,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0 * (1 - f)
            ..color = Colors.white.withValues(alpha: (1 - f) * 0.75),
        );
      }
    }

    // 3. Bottom word caption advancing cleanly at impact.
    if (current >= 0) {
      final shot = layout.shots[current];
      final fade = 1 - smoothstep(shot.fade, shot.fade + 0.36, t);
      if (fade > 0.01 && shot.captionText.isNotEmpty) {
        final tp = TextPainter(
          text: TextSpan(
            text: shot.captionText,
            style: TextStyle(
              color: Colors.white.withValues(alpha: fade),
              fontSize: layout.captionFontSize,
              fontWeight: FontWeight.w700,
              fontFamily: layout.fontFamily,
              shadows: [Shadow(color: Colors.black.withValues(alpha: 0.75 * fade), blurRadius: 4)],
            ),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        final scale = math.min(1.0, (W * 0.90) / math.max(1.0, tp.width));
        canvas.save();
        canvas.translate(W * 0.5, H * 0.925);
        canvas.scale(scale);
        tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
        canvas.restore();
        tp.dispose();
      }
    }
  }

  void _drawBoardFace(Canvas canvas) {
    const red = Color(0xFFD23B31);
    const green = Color(0xFF14866C);
    const ivory = Color(0xFFEDDCB7);
    const dark = Color(0xFF131918);

    // Sculpted oblique thickness discs.
    for (var x = -22; x <= 0; x += 2) {
      canvas.drawCircle(
        Offset(x.toDouble(), 0),
        201,
        Paint()..color = x % 6 == 0 ? const Color(0xFF293335) : const Color(0xFF111516),
      );
    }
    canvas.drawCircle(Offset.zero, 198, Paint()..color = dark);

    const ringRadii = [164.0, 155.0, 101.0, 92.0];
    const ringFlags = [true, false, true, false];
    for (var i = 0; i < _boardScores.length; i++) {
      final theta = i * math.pi / 10 - math.pi / 2;
      final even = i.isEven;
      for (var ri = 0; ri < ringRadii.length; ri++) {
        final rr = ringRadii[ri];
        final isRing = ringFlags[ri];
        final col = isRing ? (even ? red : green) : (even ? dark : ivory);
        final sector = Path()
          ..moveTo(0, 0)
          ..arcTo(Rect.fromCircle(center: Offset.zero, radius: rr), theta - math.pi / 20, math.pi / 10, false)
          ..close();
        canvas.drawPath(sector, Paint()..color = col);
        canvas.drawPath(
          sector,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.75
            ..color = Colors.white.withValues(alpha: 0.42),
        );
      }
      final tp = textPainterFor('${_boardScores[i]}', size: 19, weight: FontWeight.w600, color: ivory);
      tp.paint(canvas, Offset(180 * math.cos(theta) - tp.width / 2, 180 * math.sin(theta) - tp.height / 2));
      tp.dispose();
    }

    for (final (rr, ink) in [(16.0, green), (7.0, red)]) {
      canvas.drawCircle(Offset.zero, rr, Paint()..color = ink);
      canvas.drawCircle(
        Offset.zero,
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.3
          ..color = ivory,
      );
    }
    canvas.drawCircle(
      Offset.zero,
      199,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment(-0.4, -1.0),
          end: Alignment(0.25, 1.0),
          colors: [Color(0x26FFFFFF), Color(0x00FFFFFF), Color(0x78000000)],
        ).createShader(const Rect.fromLTWH(-199, -199, 398, 398)),
    );
    canvas.drawCircle(
      Offset.zero,
      199,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = Colors.white.withValues(alpha: 0.38),
    );
  }

  void _drawDart(Canvas canvas, String word, double opacity) {
    final tint = args.colors.highlight.color;
    canvas.saveLayer(const Rect.fromLTWH(-10, -100, 620, 200), Paint()..color = withA(Colors.white, opacity));

    const steelColors = [Color(0xFF888E96), Color(0xFFFFFFFF), Color(0xFF888E96), Color(0xFF0A0C0E)];
    final tip = Path()
      ..moveTo(0, 0)
      ..lineTo(90, -9)
      ..lineTo(90, 9)
      ..close();
    canvas.drawPath(
      tip,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: steelColors,
        ).createShader(const Rect.fromLTWH(0, -9, 90, 18)),
    );

    for (final (x, w, h) in [(65.0, 110.0, 34.0), (153.0, 383.0, 16.0)]) {
      final rr = RRect.fromRectAndRadius(Rect.fromLTWH(x, -h / 2, w, h), Radius.circular(h / 2));
      canvas.drawRRect(
        rr,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: steelColors,
          ).createShader(Rect.fromLTWH(x, -h / 2, w, h)),
      );
    }

    for (var i = 0; i < 14; i++) {
      canvas.drawRect(Rect.fromLTWH(80 + i * 5.0, -17, 2, 34), Paint()..color = Colors.black.withValues(alpha: 0.65));
    }

    for (final sign in [-1.0, 1.0]) {
      final fin = Path()
        ..moveTo(356, 0)
        ..lineTo(460, sign * 67)
        ..lineTo(549, sign * 55)
        ..lineTo(524, 0)
        ..close();
      canvas.drawPath(
        fin,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [tint, mixColor(tint, const Color(0xFF0F141E), 0.65)],
          ).createShader(const Rect.fromLTWH(356, -67, 193, 134)),
      );
      canvas.drawPath(
        fin,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = Colors.white.withValues(alpha: 0.45),
      );
    }

    final barrelRect = const Rect.fromLTWH(160, -38, 289, 76);
    final barrelRRect = RRect.fromRectAndRadius(barrelRect, const Radius.circular(20));
    canvas.drawRRect(
      barrelRRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF50606A), Color(0xFF192A31), Colors.black],
        ).createShader(barrelRect),
    );
    canvas.drawRRect(
      barrelRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = tint,
    );

    if (word.isNotEmpty) {
      final tp = TextPainter(
        text: TextSpan(
          text: word,
          style: TextStyle(
            color: Colors.white,
            fontSize: layout.barrelFontSize,
            fontWeight: FontWeight.w800,
            fontFamily: layout.fontFamily,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      final scale = math.min(1.0, math.min(262.0 / math.max(1.0, tp.width), 70.0 / math.max(1.0, tp.height)));
      canvas.save();
      canvas.translate(304, -1);
      canvas.scale(scale);
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      canvas.restore();
      tp.dispose();
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _DartsPainter oldDelegate) {
    if (oldDelegate.args.lineIndex != args.lineIndex ||
        oldDelegate.args.colors != args.colors ||
        oldDelegate.args.canvas != args.canvas ||
        oldDelegate.args.preview != args.preview ||
        oldDelegate.args.settings.reduceMotion != args.settings.reduceMotion ||
        oldDelegate.layout != layout) {
      return true;
    }
    // The Mac's frame driver: sleep while DartsStyle.demand says nothing moves.
    final last = shown.t;
    final rm = args.settings.reduceMotion;
    return last == null || macDemandDue(layout.schedule(rm).demand, rm, last, args.time);
  }
}
