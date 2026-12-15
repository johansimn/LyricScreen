import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../color_utils.dart';
import 'effect_stage.dart';

/// Hyperspace: a cinematic wormhole where every lyric word arrives after a camera bank and
/// roll. The tunnel, rings, filaments and 3D star streaks live in one deterministic projection;
/// the current word faces the viewer in white-hot album light, then exits as the tunnel turns.
class HyperspaceStage extends StatelessWidget {
  const HyperspaceStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) {
    final W = args.canvas.width;
    final H = args.canvas.height;
    if (W <= 1 || H <= 1 || args.lyrics.lines.isEmpty) {
      return const SizedBox.expand();
    }
    final unit = math.min(math.min(W / 412, H / 800), 1.25);
    final baseSize = (math.min(math.min(W * 0.17, H * 0.12), 112 * unit) * args.settings.textScale)
        .clamp(20.0, 120.0)
        .toDouble();
    final reduceMotion =
        args.settings.reduceMotion || (args.preview && !args.settings.showPreviewAnimations);
    final words = _visibleWords(baseSize, reduceMotion);
    return RepaintBoundary(
      child: CustomPaint(
        painter: _HyperspacePainter(
          args: args,
          words: words,
          unit: unit,
          fontSize: baseSize,
          reduceMotion: reduceMotion,
        ),
        size: Size.infinite,
      ),
    );
  }

  List<_HyperspaceWord> _visibleWords(double fontSize, bool reduceMotion) {
    final lines = args.lyrics.lines;
    final from = math.max(0, args.lineIndex - 1);
    final to = math.min(lines.length, args.lineIndex + 3);
    final refs = <_WordRef>[];
    for (var li = from; li < to; li++) {
      final line = lines[li];
      if (line.words.isEmpty) {
        final text = line.displayText;
        if (text.isNotEmpty) {
          refs.add(_WordRef(
            text: text,
            start: line.start,
            end: math.max(line.end, line.start + 0.65),
          ));
        }
      } else {
        for (final w in line.words) {
          final text = w.display.isEmpty ? w.text.trim() : w.display;
          if (text.isEmpty) continue;
          refs.add(_WordRef(
            text: text,
            start: w.start,
            end: math.max(w.end, w.start + 0.20),
          ));
        }
      }
    }
    refs.sort((a, b) => a.start.compareTo(b.start));

    double? followingStart(int afterLine) {
      for (var li = afterLine; li < lines.length; li++) {
        final line = lines[li];
        if (line.words.isNotEmpty) return line.words.first.start;
        if (line.displayText.isNotEmpty) return line.start;
      }
      return null;
    }

    final nextAfterWindow = followingStart(to);
    final visible = <_HyperspaceWord>[];
    for (var i = 0; i < refs.length; i++) {
      final r = refs[i];
      final nextStart = i + 1 < refs.length ? refs[i + 1].start : nextAfterWindow;
      final exitStart = math.max(
        r.start + 0.13,
        nextStart != null
            ? math.max(r.end - 0.10, math.min(r.end + 0.42, nextStart - 0.24))
            : r.end + 0.38,
      );
      if (args.time < r.start - 0.60 || args.time > exitStart + 0.72) continue;
      final painter = TextPainter(
        text: TextSpan(
          text: r.text,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w800,
            fontFamily: args.settings.font.family,
            letterSpacing: -fontSize * 0.024,
            height: 1.0,
            color: Colors.white,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        textAlign: TextAlign.center,
      )..layout();
      final fit = math.min(1.0, args.canvas.width * 0.84 / math.max(painter.width, 1.0));
      final dir = (i.isEven ? 1.0 : -1.0) * (i % 4 < 2 ? 1.0 : 0.82);
      visible.add(_HyperspaceWord(
        text: r.text,
        start: r.start,
        end: r.end,
        nextStart: nextStart,
        exitStart: exitStart,
        turnDir: dir,
        fit: fit,
        seed: i * 1.618,
        painter: painter,
      ));
    }
    return visible;
  }
}

class _WordRef {
  const _WordRef({required this.text, required this.start, required this.end});
  final String text;
  final double start;
  final double end;
}

class _HyperspaceWord {
  const _HyperspaceWord({
    required this.text,
    required this.start,
    required this.end,
    required this.nextStart,
    required this.exitStart,
    required this.turnDir,
    required this.fit,
    required this.seed,
    required this.painter,
  });

  final String text;
  final double start;
  final double end;
  final double? nextStart;
  final double exitStart;
  final double turnDir;
  final double fit;
  final double seed;
  final TextPainter painter;
}

class _Camera {
  const _Camera({
    required this.cx,
    required this.cy,
    required this.focal,
    required this.roll,
    required this.yaw,
    required this.pitch,
  });

  final double cx;
  final double cy;
  final double focal;
  final double roll;
  final double yaw;
  final double pitch;

  Offset? project(double x, double y, double z) {
    final cr = math.cos(roll), sr = math.sin(roll);
    final xr = x * cr - y * sr;
    final yr = x * sr + y * cr;
    final cyaw = math.cos(yaw), syaw = math.sin(yaw);
    final x1 = xr * cyaw + z * syaw;
    final z1 = -xr * syaw + z * cyaw;
    final cp = math.cos(pitch), sp = math.sin(pitch);
    final y2 = yr * cp - z1 * sp;
    final z2 = yr * sp + z1 * cp;
    if (z2 <= 0.14) return null;
    final s = focal / z2;
    return Offset(cx + x1 * s, cy + y2 * s);
  }
}

class _HyperspacePainter extends CustomPainter {
  _HyperspacePainter({
    required this.args,
    required this.words,
    required this.unit,
    required this.fontSize,
    required this.reduceMotion,
  });

  final EffectStageArgs args;
  final List<_HyperspaceWord> words;
  final double unit;
  final double fontSize;
  final bool reduceMotion;

  static const double enterLead = 0.48;
  static const double enterTime = 0.52;
  static const double exitTime = 0.34;

  static double _frac(double x) => x - x.floorToDouble();
  static double _clamp01(double x) => x.clamp(0.0, 1.0).toDouble();
  static double _smooth(double a, double b, double x) {
    if (a == b) return x < a ? 0 : 1;
    final t = _clamp01((x - a) / (b - a));
    return t * t * (3 - 2 * t);
  }

  static double _easeOut(double x) {
    final u = 1 - _clamp01(x);
    return 1 - u * u * u;
  }

  static double _easeInOut(double x) {
    final u = _clamp01(x);
    return u < 0.5
        ? 4 * u * u * u
        : (1 - math.pow(-2 * u + 2, 3).toDouble() / 2).toDouble();
  }

  static double _easeOutBack(double x) {
    final u = _clamp01(x) - 1;
    const s = 1.30;
    return 1 + u * u * ((s + 1) * u + s);
  }

  static double _hash(int i, int salt) {
    final v = math.sin(i * 12.9898 + salt * 78.233 + 1.618) * 43758.5453;
    return v - v.floorToDouble();
  }

  _Camera _camera(double t, double W, double H) {
    final motion = reduceMotion ? 0.22 : 1.0;
    var roll = 0.0, yaw = 0.0, pitch = 0.0;
    for (final w in words) {
      final enterStart = w.start - enterLead;
      if (t < enterStart - 0.08 || t > w.end + 0.85) continue;
      final enter = _clamp01((t - enterStart) / enterTime);
      final exit = _easeInOut((t - w.exitStart) / exitTime);
      final residual = 1 - _easeOut(enter);
      final bounce = math.sin(math.min(enter, 1.0) * math.pi) * 0.08;
      roll += w.turnDir * (0.98 * residual - 0.52 * exit) * motion;
      yaw += w.turnDir * (-0.36 * residual + 0.22 * exit) * motion;
      pitch += (w.turnDir * 0.13 * residual + bounce * (w.turnDir > 0 ? -1 : 1)) * motion;
    }
    roll += math.sin(t * 0.34) * 0.055 * motion;
    yaw += math.sin(t * 0.22 + 1.3) * 0.040 * motion;
    pitch += math.cos(t * 0.19 + 0.4) * 0.028 * motion;
    final focal = math.min(W, H) * 0.58;
    final shiftX = -math.sin(yaw) * focal * 0.62;
    final shiftY = math.sin(pitch) * focal * 0.46;
    return _Camera(
      cx: W * 0.5 + shiftX,
      cy: H * 0.5 + shiftY,
      focal: focal,
      roll: roll.clamp(-1.08, 1.08).toDouble(),
      yaw: yaw.clamp(-0.44, 0.44).toDouble(),
      pitch: pitch.clamp(-0.30, 0.30).toDouble(),
    );
  }

  double _turnPulse(double t) {
    var pulse = 0.0;
    for (final w in words) {
      final enterStart = w.start - enterLead;
      if (t < enterStart - 0.08 || t > w.end + 0.85) continue;
      final enter = _clamp01((t - enterStart) / enterTime);
      final exit = _clamp01((t - w.exitStart) / exitTime);
      pulse += math.max(1 - _easeOut(enter), math.sin(exit * math.pi) * 0.7);
    }
    return math.min(pulse, 1.8);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final W = size.width;
    final H = size.height;
    if (W <= 1 || H <= 1) return;
    final t = args.time;
    final rect = Offset.zero & size;
    final colors = args.colors;
    final white = Colors.white;
    final ice = const Color(0xFFA3D6FF);
    final hot = colors.highlight.color;
    final cool = colors.secondary.color;
    final deepA = Color.lerp(const Color(0xFF03030C), hot, 0.035)!;
    final deepB = Color.lerp(const Color(0xFF08061C), hot, 0.08)!;
    final deepC = Color.lerp(const Color(0xFF02060B), ice, 0.035)!;

    canvas.save();
    canvas.clipRect(rect);

    // Backdrop.
    final bgPaint = Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(W, H),
        [deepA, deepB, deepC],
        const [0.0, 0.56, 1.0],
      );
    canvas.drawRect(rect, bgPaint);

    final cam = _camera(t, W, H);
    final pulse = _turnPulse(t);

    // Nebula haze.
    final hazeCount = reduceMotion ? 3 : 5;
    for (var i = 0; i < hazeCount; i++) {
      final phase = i * 1.7 + t * (reduceMotion ? 0.015 : 0.040);
      final orbit = 0.24 + 0.05 * (i % 3);
      final c = Offset(
        W * (0.5 + orbit * math.cos(phase) + 0.05 * math.sin(cam.yaw)),
        H * (0.5 + orbit * math.sin(phase * 0.83 + 0.7) + 0.04 * math.sin(cam.pitch)),
      );
      final radius = math.min(W, H) * (0.52 + 0.085 * i) * (1 + 0.035 * math.sin(t * 0.5 + i));
      final tint = i.isEven ? Color.lerp(hot, cool, 0.25)! : Color.lerp(ice, hot, 0.35)!;
      final hazePaint = Paint()
        ..shader = ui.Gradient.radial(
          c,
          radius,
          [
            tint.withValues(alpha: 0.115 + 0.035 * pulse),
            cool.withValues(alpha: 0.045),
            cool.withValues(alpha: 0),
          ],
          const [0.0, 0.48, 1.0],
        );
      canvas.drawCircle(c, radius, hazePaint);
    }

    // Guide filaments.
    final filamentCount = reduceMotion ? 8 : 16;
    for (var i = 0; i < filamentCount; i++) {
      final angle = i * 2 * math.pi / filamentCount + t * 0.055;
      final radius = 1.34 + 0.10 * math.sin(i * 2.1 + t * 0.4);
      final far = cam.project(math.cos(angle) * radius, math.sin(angle) * radius, 6.1);
      final near = cam.project(math.cos(angle) * radius, math.sin(angle) * radius, 0.95);
      if (far == null || near == null) continue;
      final tint = i % 3 == 0 ? hot : ice;
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = math.max(0.55, 1.05 * unit)
        ..shader = ui.Gradient.linear(far, near, [
          tint.withValues(alpha: 0),
          tint.withValues(alpha: 0.24),
          tint.withValues(alpha: 0.42),
        ], const [0.0, 0.55, 1.0]);
      canvas.drawLine(far, near, p);
    }

    // Rings, far to near.
    final ringCount = reduceMotion ? 7 : 10;
    final flow = reduceMotion ? 0.035 : 0.115;
    final rings = <({double z, int index, double fade, double spin})>[];
    for (var i = 0; i < ringCount; i++) {
      final u = _frac(i / ringCount + t * flow);
      final z = 0.68 + (1 - u) * 6.0;
      final fade = _smooth(0.0, 0.08, u) * (1 - _smooth(0.83, 1.0, u));
      rings.add((z: z, index: i, fade: fade, spin: i * 0.91 + t * 0.28));
    }
    rings.sort((a, b) => b.z.compareTo(a.z));
    for (final ring in rings) {
      if (ring.fade <= 0.005) continue;
      final radius = 1.34 + 0.075 * math.sin(ring.index * 1.8 + t * 0.8);
      final tint = Color.lerp(hot, cool, 0.38 + 0.28 * math.sin(ring.index * 1.3 + 1.1))!;
      final nearK = 1 - _smooth(0.8, 4.8, ring.z);
      final alpha = ring.fade * (0.30 + 0.56 * nearK);
      final width = math.max(0.65, (1.25 + 2.1 * nearK) * unit);
      for (var arc = 0; arc < 2; arc++) {
        final span = arc == 0 ? 4.35 : 1.05;
        final start = ring.spin + arc * 4.55;
        final path = Path();
        var started = false;
        final segments = arc == 0 ? 46 : 14;
        for (var j = 0; j <= segments; j++) {
          final a = start + span * j / segments;
          final q = cam.project(math.cos(a) * radius, math.sin(a) * radius, ring.z);
          if (q == null) {
            started = false;
            continue;
          }
          if (!started) {
            path.moveTo(q.dx, q.dy);
            started = true;
          } else {
            path.lineTo(q.dx, q.dy);
          }
        }
        if (!started) continue;
        Paint stroke(Color c, double w) => Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = w
          ..color = c;
        canvas.drawPath(path, stroke(tint.withValues(alpha: alpha * 0.16), width * 5.8));
        canvas.drawPath(path, stroke(tint.withValues(alpha: alpha * 0.34), width * 2.3));
        canvas.drawPath(
          path,
          stroke(Color.lerp(white, tint, 0.62)!.withValues(alpha: alpha), width),
        );
      }
    }

    // 3D star streaks.
    final starCount = reduceMotion ? 80 : (args.preview ? 100 : 175);
    final motionSpeed = reduceMotion ? 0.26 : 1.0;
    for (var i = 0; i < starCount; i++) {
      final angle = _hash(i, 1) * 2 * math.pi;
      final radius = 0.22 + 1.60 * math.sqrt(_hash(i, 2));
      final phase = _hash(i, 3);
      final speed = 0.075 + 0.110 * _hash(i, 4);
      final starSize = 0.50 + 1.75 * _hash(i, 5);
      final heat = _hash(i, 6);
      final brightness = 0.42 + 0.58 * _hash(i, 7);
      final u = _frac(phase + t * speed * motionSpeed);
      final zNear = 0.34 + (1 - u) * 6.65;
      final zFar = zNear + 0.34 + (1 - u) * 0.72;
      final x = math.cos(angle) * radius;
      final y = math.sin(angle) * radius;
      final near = cam.project(x, y, zNear);
      final far = cam.project(x, y, zFar);
      if (near == null || far == null) continue;
      final depthFade = _smooth(0.0, 0.10, u) * (1 - _smooth(0.80, 1.0, u));
      if (depthFade <= 0.005) continue;
      final nearK = _smooth(0.48, 1.0, u);
      final tint = Color.lerp(ice, hot, heat * 0.62)!;
      final alpha = depthFade * brightness * (0.36 + 0.58 * nearK);
      final width = math.max(0.55, (0.7 + 1.45 * starSize) * unit * (0.55 + 1.25 * nearK));
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = width
        ..color = tint.withValues(alpha: (alpha * 0.78).clamp(0.0, 1.0));
      canvas.drawLine(far, near, p);
      if (nearK > 0.42 && brightness > 0.55) {
        final coreR = width * (1.4 + 1.5 * nearK);
        final glowR = coreR * 4.2;
        final glowPaint = Paint()
          ..shader = ui.Gradient.radial(
            near,
            glowR,
            [
              tint.withValues(alpha: (alpha * 0.44).clamp(0.0, 1.0)),
              tint.withValues(alpha: (alpha * 0.12).clamp(0.0, 1.0)),
              tint.withValues(alpha: 0),
            ],
            const [0.0, 0.42, 1.0],
          );
        canvas.drawCircle(near, glowR, glowPaint);
        canvas.drawCircle(
          near,
          coreR,
          Paint()
            ..color = Color.lerp(white, tint, 0.22)!
                .withValues(alpha: math.min(1.0, alpha * 1.15)),
        );
      }
    }

    // Wormhole throat.
    final throat = cam.project(0, 0, 2.05);
    if (throat != null) {
      final r = math.min(W, H) * (0.24 + 0.025 * math.sin(t * 3.0) + 0.045 * pulse);
      final throatPaint = Paint()
        ..shader = ui.Gradient.radial(throat, r, [
          white.withValues(alpha: 0.86),
          Color.lerp(white, hot, 0.42)!.withValues(alpha: 0.66),
          hot.withValues(alpha: 0.26),
          hot.withValues(alpha: 0),
        ], const [0.0, 0.32, 0.68, 1.0]);
      canvas.drawCircle(throat, r, throatPaint);
      final streak = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = math.max(0.7, 1.2 * unit)
        ..shader = ui.Gradient.linear(
          Offset(throat.dx - r * 1.8, throat.dy),
          Offset(throat.dx + r * 1.8, throat.dy),
          [
            white.withValues(alpha: 0),
            white.withValues(alpha: (0.42 + 0.16 * pulse).clamp(0.0, 1.0)),
            white.withValues(alpha: 0),
          ],
          const [0.0, 0.5, 1.0],
        );
      canvas.drawLine(
        Offset(throat.dx - r * 1.8, throat.dy),
        Offset(throat.dx + r * 1.8, throat.dy),
        streak,
      );
    }

    // White-hot foreground rim arc.
    final rimPhase = t * 0.34 + 0.5;
    final rimPath = Path();
    var rimStarted = false;
    for (var j = 0; j <= 44; j++) {
      final a = rimPhase + j * 0.14;
      final q = cam.project(math.cos(a) * 1.34, math.sin(a) * 1.34, 0.79);
      if (q == null) {
        rimStarted = false;
        continue;
      }
      if (!rimStarted) {
        rimPath.moveTo(q.dx, q.dy);
        rimStarted = true;
      } else {
        rimPath.lineTo(q.dx, q.dy);
      }
    }
    if (rimStarted) {
      final rimA = reduceMotion ? 0.22 : 0.28 + 0.10 * pulse;
      Paint rimPaint(Color c, double w) => Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = w
        ..color = c;
      canvas.drawPath(rimPath, rimPaint(white.withValues(alpha: rimA * 0.20), math.max(5, 20 * unit)));
      canvas.drawPath(rimPath, rimPaint(white.withValues(alpha: rimA * 0.62), math.max(1.2, 2.4 * unit)));
      canvas.drawPath(
        rimPath,
        rimPaint(Color.lerp(hot, white, 0.35)!.withValues(alpha: rimA * 0.46), math.max(2.8, 7.0 * unit)),
      );
    }

    // Word turns.
    final center = Offset(cam.cx, cam.cy);
    final motion = reduceMotion ? 0.25 : 1.0;
    for (final w in words) {
      final enterStart = w.start - enterLead;
      if (t < enterStart - 0.05 || t > w.exitStart + exitTime + 0.30) continue;
      final enter = _clamp01((t - enterStart) / enterTime);
      final exit = _easeInOut((t - w.exitStart) / exitTime);
      final enterEase = _easeOut(enter);
      final alpha = _smooth(0.0, 0.36, enter) * (1 - _smooth(0.0, 0.84, exit));
      if (alpha <= 0.006) continue;
      final lit = _smooth(-0.05, 0.12, t - w.start);
      final wordRoll = w.turnDir * (0.86 * (1 - enterEase) - 0.43 * exit) * motion +
          math.sin(t * 0.40 + w.seed) * 0.012 * motion;
      final shear = w.turnDir * (0.34 * (1 - enterEase) - 0.16 * exit) * motion;
      final scale = (0.64 + 0.36 * _easeOutBack(enter) - 0.14 * exit) * w.fit;
      final lift = (1 - enterEase) * 0.08 + exit * 0.05;
      final renderScale = scale * (1 + lift);

      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(wordRoll);
      final m = Matrix4.identity()
        ..setEntry(0, 1, shear)
        ..setEntry(1, 0, shear * 0.20);
      canvas.transform(m.storage);
      canvas.scale(renderScale, renderScale * (1 - 0.06 * shear.abs()));

      final tp = w.painter;
      final chroma = (1 - enterEase + exit) * 0.020 * W * motion;
      if (chroma > 0.35) {
        final fringeA = alpha * (0.26 + 0.26 * (1 - enterEase));
        canvas.save();
        canvas.translate(-chroma, 0);
        _paintTintedText(canvas, tp, ice.withValues(alpha: fringeA.clamp(0.0, 1.0)));
        canvas.restore();
        canvas.save();
        canvas.translate(chroma, 0);
        _paintTintedText(canvas, tp, hot.withValues(alpha: (fringeA * 0.92).clamp(0.0, 1.0)));
        canvas.restore();
      }

      _paintTintedText(
        canvas,
        tp,
        Color.lerp(cool, ice, 0.35)!.withValues(alpha: (alpha * 0.48).clamp(0.0, 1.0)),
      );

      // Two soft glow passes: album colour halo + tight white-hot rim.
      _paintTintedText(
        canvas,
        tp,
        cool.withValues(alpha: (alpha * (0.26 + 0.22 * lit)).clamp(0.0, 1.0)),
        blur: fontSize * 0.62,
      );
      _paintTintedText(
        canvas,
        tp,
        hot.withValues(alpha: (alpha * (0.48 + 0.42 * lit)).clamp(0.0, 1.0)),
        blur: fontSize * 0.30,
      );

      // Lifelike face passes: tinted body first, then a crisp white edge pass.
      final body = Color.lerp(colors.text.color, white, 0.62)!;
      _paintTintedText(
        canvas,
        tp,
        body.withValues(alpha: (alpha * (0.42 + 0.58 * lit)).clamp(0.0, 1.0)),
      );
      _paintTintedText(
        canvas,
        tp,
        white.withValues(alpha: (alpha * (0.30 + 0.64 * lit)).clamp(0.0, 1.0)),
      );

      // Cockpit-style rule under the word.
      final lineW = math.max(fontSize * 1.9, 74 * unit);
      final y = fontSize * 0.63;
      final rulePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = math.max(0.7, 1.15 * unit)
        ..shader = ui.Gradient.linear(
          Offset(-lineW / 2, y),
          Offset(lineW / 2, y),
          [
            hot.withValues(alpha: 0),
            Color.lerp(hot, white, 0.55)!
                .withValues(alpha: (alpha * (0.34 + 0.30 * lit)).clamp(0.0, 1.0)),
            hot.withValues(alpha: 0),
          ],
          const [0.0, 0.5, 1.0],
        );
      canvas.drawLine(Offset(-lineW / 2, y), Offset(lineW / 2, y), rulePaint);
      canvas.restore();
    }

    // Vignette.
    final vignette = Paint()
      ..shader = ui.Gradient.radial(
        Offset(W * 0.5, H * 0.5),
        math.max(W, H) * 0.72,
        [
          Colors.black.withValues(alpha: 0),
          Colors.black.withValues(alpha: 0),
          Colors.black.withValues(alpha: 0.44),
          Colors.black.withValues(alpha: 0.82),
        ],
        const [0.0, 0.30, 0.67, 1.0],
      );
    canvas.drawRect(rect, vignette);

    canvas.restore();
  }

  /// Paints [tp] with a tint (srcIn keeps the glyph alpha), optionally blurred for a halo.
  void _paintTintedText(Canvas canvas, TextPainter tp, Color color, {double blur = 0}) {
    if (color.a <= 0.001) return;
    final margin = blur * 3.2 + 26;
    final bounds = Rect.fromCenter(
      center: Offset.zero,
      width: tp.width + margin * 2,
      height: tp.height + margin * 2,
    );
    final paint = Paint()..colorFilter = ColorFilter.mode(color, BlendMode.srcIn);
    if (blur > 0) {
      paint.imageFilter = ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur, tileMode: ui.TileMode.decal);
    }
    canvas.saveLayer(bounds, paint);
    tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HyperspacePainter oldDelegate) =>
      oldDelegate.args.time != args.time ||
      oldDelegate.args.lineIndex != args.lineIndex ||
      oldDelegate.args.colors != args.colors ||
      oldDelegate.fontSize != fontSize ||
      oldDelegate.words.length != words.length ||
      oldDelegate.reduceMotion != reduceMotion;
}
