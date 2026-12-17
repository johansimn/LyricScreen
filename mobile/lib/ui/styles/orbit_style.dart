import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/album_colors.dart';
import '../../core/models.dart';
import '../color_utils.dart';
import 'effect_stage.dart';

/// A cinematic orrery in true perspective. The song's words are worlds travelling a tilted ring:
/// the sung word turns to the front exactly on its start, crisp and large; neighbours recede with
/// depth-of-field. A living star, moons, planet shadows, light trails, twinkling dust and a slow
/// camera bank give the scene real depth.
class OrbitStage extends StatelessWidget {
  const OrbitStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: args.canvas.width,
      height: args.canvas.height,
      child: RepaintBoundary(
        child: CustomPaint(painter: _OrbitPainter(args)),
      ),
    );
  }
}

class _OrbitPainter extends CustomPainter {
  _OrbitPainter(this.args);

  final EffectStageArgs args;

  static const double _step = 2 * math.pi / 7;
  static const double _window = 3.5;
  static const double _gateInFrom = 1.2;
  static const double _gateInTo = 0.35;
  static const double _gateOut = 0.6;
  static const double _glowOut = 0.45;
  static const double _pulseLife = 0.75;

  double _smoothstep(double e0, double e1, double x) {
    if (e0 == e1) return x < e0 ? 0 : 1;
    final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  double _easeInOutCubic(double x) {
    final v = x.clamp(0.0, 1.0);
    return v < 0.5 ? 4 * v * v * v : 1 - math.pow(-2 * v + 2, 3) / 2;
  }

  double _turn(double? prevStart, double start) {
    if (prevStart == null) return 0.5;
    return ((start - prevStart) * 0.6).clamp(0.12, 0.45);
  }

  double _gate(LyricLine l, double t) =>
      _smoothstep(l.start - _gateInFrom, l.start - _gateInTo, t) *
      (1 - _smoothstep(l.end, l.end + _gateOut, t));

  @override
  void paint(Canvas canvas, Size size) {
    final reduce = args.settings.reduceMotion;
    final detail = args.preview ? 0.68 : (reduce ? 0.56 : 1.0);
    final t = args.time;
    final palette = _OrbitPalette(args.colors, args.albumBackground);
    final lyrics = args.lyrics;

    // Deep-space backdrop and twinkling layers.
    _paintBackdrop(canvas, size, palette, detail);
    _paintStars(canvas, size, palette, t, detail);

    final words = <_FlatWord>[];
    for (var li = 0; li < lyrics.lines.length; li++) {
      final line = lyrics.lines[li];
      for (var k = 0; k < line.words.length; k++) {
        final w = line.words[k];
        words.add(_FlatWord(li, k, w, k == 0 && li == 0 ? null : _previousStart(lyrics, li, k)));
      }
    }
    if (words.isEmpty) {
      _paintForegroundDust(canvas, size, palette, t, detail, reduce);
      return;
    }

    // Camera: a tilted orbital plane with a slow, damped bank. Every point uses this projection.
    final top = 0.0;
    final availH = size.height - top;
    final a = size.width * 0.325;
    final baseSinE = math.min(0.42, 0.30 * availH / (a * 1.4));
    final tiltWave = reduce ? 0.0 : math.sin(t * 0.25) * 0.028 + math.sin(t * 0.61) * 0.008;
    final sinE = (baseSinE + tiltWave).clamp(0.16, 0.47);
    final cosE = math.sqrt(1 - sinE * sinE);
    final roll = reduce ? 0.0 : math.sin(t * 0.19) * 0.042 + math.sin(t * 0.47) * 0.011;
    final drift = reduce ? 0.0 : math.sin(t * 0.16) * size.width * 0.012;
    final cx = size.width / 2 + drift;
    final cy = top + availH * 0.52;
    final cosR = math.cos(roll), sinR = math.sin(roll);
    final dPersp = 3.25;
    final fFront = dPersp / (dPersp - cosE);
    final fBack = dPersp / (dPersp + cosE);

    _Projected projectR(double radius, double th) {
      final f = dPersp / (dPersp - math.sin(th) * cosE);
      final lx = radius * f * math.cos(th);
      final ly = radius * f * math.sin(th) * sinE;
      return _Projected(Offset(cx + lx * cosR - ly * sinR, cy + lx * sinR + ly * cosR), f);
    }

    _Projected project(double th) => projectR(a, th);

    final u = math.max(0.5, math.min(size.width / 1512, size.height / 560) * 2.2);
    final fs = (math.max(22.0, math.min(size.width * 0.086, size.height * 0.06)) *
            args.settings.textScale)
        .clamp(18.0, 72.0);
    final starR = math.max(2.8, math.min(34 * u, a * sinE * 0.23));
    final sunC = Offset(cx, cy);

    // Carousel position: continuous across lines, with each turn landing on the word's onset.
    final centre = args.lineIndex.clamp(0, lyrics.lines.length - 1);
    var pos = -1.0;
    var pulse = 0.0;
    for (final w in words) {
      final turn = _turn(w.prevStart, w.word.start);
      pos += _easeInOutCubic((t - (w.word.start - turn)) / turn);
      final age = t - w.word.start;
      if (age > 0 && age < _pulseLife) {
        final light = 1 - math.exp(-age / 0.04);
        pulse += light * (1 - _smoothstep(0.05, _pulseLife, age));
      }
    }
    pulse = math.min(pulse, 1.5);

    var ringA = 0.0;
    for (var li = 0; li < lyrics.lines.length; li++) {
      if ((li - centre).abs() <= 1) ringA = math.max(ringA, _gate(lyrics.lines[li], t));
    }

    final items = <_OrbitItem>[];
    for (var i = 0; i < words.length; i++) {
      final w = words[i];
      if ((w.lineIndex - centre).abs() > 2) continue;
      final lg = _gate(lyrics.lines[w.lineIndex], t);
      if (lg <= 0.002) continue;
      final d = i - pos;
      final vis = lg * (1 - _smoothstep(_window - 1, _window, d.abs()));
      if (vis <= 0.002) continue;
      final th = math.pi / 2 - d * _step;
      final p = project(th);
      final age = t - w.word.start;
      items.add(_OrbitItem(
        z: math.sin(th),
        th: th,
        pt: p.pt,
        f: p.f,
        word: w,
        vis: vis,
        current: w.lineIndex == args.lineIndex || (age >= 0 && t < w.word.end + _glowOut),
      ));
    }

    // Background nebula lanes sit behind the entire machine.
    _paintNebula(canvas, size, palette, detail);

    void drawGuideRing(double radius, double alpha, double widthScale) {
      if (alpha <= 0.002) return;
      final width = math.max(0.35, 0.45 * u) * widthScale;
      final far = _ribbonPath((th) => projectR(radius, th), math.pi, 2 * math.pi, 56,
          (f) => width * f);
      final near = _ribbonPath((th) => projectR(radius, th), 0, math.pi, 56,
          (f) => width * f);
      canvas.drawPath(far, Paint()..color = palette.dust.withValues(alpha: 0.12 * alpha));
      canvas.drawPath(near, Paint()..color = palette.dust.withValues(alpha: 0.20 * alpha));
    }

    final ringW = math.max(0.55, 0.72 * u);
    final backY = cy - a * fBack * sinE;
    final frontY = cy + a * fFront * sinE;
    Paint ringPaint(double alpha) => Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, backY),
        Offset(0, frontY),
        [
          palette.ring.withValues(alpha: 0.06 * alpha),
          palette.ring.withValues(alpha: 0.17 * alpha),
          palette.ring.withValues(alpha: 0.46 * alpha),
        ],
        [0.0, 0.55, 1.0],
      );

    drawGuideRing(a * 1.18, ringA * 0.42, 0.9);
    drawGuideRing(a * 0.62, ringA * 0.26, 0.75);

    final sorted = [...items]..sort((x, y) => x.z.compareTo(y.z));

    // Far half of the ring, dusty haze and far worlds.
    if (ringA > 0.002) {
      final farRing = _ribbonPath(project, math.pi, 2 * math.pi, 64, (f) => ringW * f);
      canvas.drawPath(farRing, ringPaint(ringA));
      _paintOrbitDust(canvas, project, palette, ringA, t, detail);
    }

    final glows = <_TextGlow>[];
    for (final item in sorted) {
      if (item.z < 0) {
        _drawWorld(canvas, size, item, palette, sinE, cosE, t, project, fFront, fBack, fs, u, detail, reduce, glows);
      }
    }

    // The star sits in the middle of the orrery, behind the near half of the ring.
    _paintSun(canvas, sunC, starR, palette, pulse, t, reduce);

    // Near half of the ring, then near worlds so planets visibly cross in front of it.
    if (ringA > 0.002) {
      final nearRing = _ribbonPath(project, 0, math.pi, 64, (f) => ringW * f);
      canvas.drawPath(nearRing, ringPaint(ringA));
      _paintOrbitDust(canvas, project, palette, ringA * 0.8, t, detail);
    }
    for (final item in sorted) {
      if (item.z >= 0) {
        _drawWorld(canvas, size, item, palette, sinE, cosE, t, project, fFront, fBack, fs, u, detail, reduce, glows);
      }
    }

    _paintForegroundDust(canvas, size, palette, t, detail, reduce);

    // Bloom on the letters being sung.
    for (final g in glows) {
      if (g.alpha <= 0.004) continue;
      canvas.save();
      canvas.translate(g.origin.dx, g.origin.dy);
      canvas.scale(g.scale);
      final glowPainter = TextPainter(
        text: TextSpan(
          text: g.text,
          style: TextStyle(
            color: palette.bloom.withValues(alpha: 0.55 * g.alpha),
            fontSize: fs,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
            shadows: [
              Shadow(color: palette.bloom.withValues(alpha: 0.65 * g.alpha), blurRadius: fs * 0.42),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      glowPainter.paint(canvas, Offset.zero);
      canvas.restore();
    }
  }

  double? _previousStart(Lyrics lyrics, int li, int k) {
    if (k > 0) return lyrics.lines[li].words[k - 1].start;
    for (var j = li - 1; j >= 0; j--) {
      if (lyrics.lines[j].words.isNotEmpty) return lyrics.lines[j].words.last.start;
    }
    return null;
  }

  // MARK: - Space

  void _paintBackdrop(Canvas canvas, Size size, _OrbitPalette pal, double detail) {
    final rect = Offset.zero & size;
    final bg = args.albumBackground;
    final top = bg == null ? const Color(0xFF05040C) : Color.lerp(const Color(0xFF05040C), bg.shadow.color, 0.55)!;
    final mid = bg == null ? const Color(0xFF0D0A1E) : Color.lerp(const Color(0xFF0D0A1E), bg.surface.color, 0.40)!;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, 0),
          Offset(size.width, size.height),
          [top, mid, const Color(0xFF030308)],
          [0.0, 0.52, 1.0],
        ),
    );
  }

  void _paintNebula(Canvas canvas, Size size, _OrbitPalette pal, double detail) {
    final W = size.width, H = size.height;
    final spots = [
      (0.18, 0.22, pal.dust, 0.18),
      (0.82, 0.28, pal.accent, 0.15),
      (0.50, 0.85, pal.sun, 0.10),
      (0.10, 0.78, pal.dust, 0.09),
    ];
    for (var i = 0; i < spots.length; i++) {
      if (detail <= 0.4 && i >= 2) continue;
      final s = spots[i];
      final c = Offset(
        W * s.$1 + math.sin(i * 2.1) * W * 0.03,
        H * s.$2 + math.cos(i * 1.7) * H * 0.02,
      );
      final radius = math.max(W, H) * (0.42 + 0.12 * (i % 2));
      final a = s.$4 * detail;
      final paint = Paint()
        ..shader = ui.Gradient.radial(c, radius, [
          s.$3.withValues(alpha: a),
          s.$3.withValues(alpha: a * 0.42),
          s.$3.withValues(alpha: 0),
        ], [0.0, 0.42, 1.0]);
      canvas.drawCircle(c, radius, paint);
    }
    if (detail > 0.6) {
      // Soft dust lanes: blurred low-alpha curves that break up the gradient.
      for (var i = 0; i < 3; i++) {
        final rnd = math.Random(710 + i * 37);
        final y0 = H * (0.2 + 0.6 * rnd.nextDouble());
        final lane = Path()
          ..moveTo(-W * 0.1, y0)
          ..cubicTo(
            W * 0.3,
            y0 - H * (0.1 + 0.15 * rnd.nextDouble()),
            W * 0.65,
            y0 + H * (0.08 + 0.12 * rnd.nextDouble()),
            W * 1.1,
            y0 + H * (rnd.nextDouble() - 0.5) * 0.3,
          );
        canvas.drawPath(
          lane,
          Paint()
            ..color = pal.dust.withValues(alpha: 0.055 * detail)
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(2, 16 * (0.5 + rnd.nextDouble()))
            ..strokeCap = StrokeCap.round
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16),
        );
      }
    }
  }

  void _paintStars(Canvas canvas, Size size, _OrbitPalette pal, double t, double detail) {
    final seed = args.lyrics.lines.isEmpty
        ? 7
        : args.lyrics.lines.first.text.codeUnits.fold<int>(7, (a, b) => (a * 31 + b) & 0x7fffffff);
    final rnd = math.Random(seed);
    final n = ((size.width * size.height / 5200).round().clamp(24, 320) * detail).round();
    final tints = [
      const Color(0xFFCCDBFF),
      const Color(0xFFEBF2FF),
      const Color(0xFFFFF7EB),
    ];
    for (var i = 0; i < n; i++) {
      final x = rnd.nextDouble() * size.width;
      final y = rnd.nextDouble() * size.height;
      final mag = rnd.nextDouble();
      final mag3 = mag * mag * mag;
      final phase = rnd.nextDouble() * 6.283;
      final speed = 0.35 + rnd.nextDouble() * 0.75;
      final edge = 1 - _smoothstep(0.55, 0.98, (Offset(x - size.width / 2, y - size.height * 0.52).distance /
              (math.max(size.width, size.height) * 0.56)));
      final twinkle = 0.55 + 0.45 * math.pow(math.max(0, math.sin(t * speed + phase)), 5).toDouble();
      final r = (0.38 + 0.62 * mag3) * math.max(0.75, size.width / 900);
      final alpha = (0.20 + 0.62 * mag3) * edge * (0.72 + 0.28 * twinkle) * (0.65 + 0.35 * detail);
      final color = tints[(i % tints.length)];
      canvas.drawCircle(Offset(x, y), r, Paint()..color = color.withValues(alpha: alpha.clamp(0, 1)));
      if (mag > 0.78 && twinkle > 0.55 && detail > 0.5) {
        final arm = r * 5.2;
        final paint = Paint()
          ..color = color.withValues(alpha: 0.36 * edge * twinkle)
          ..strokeWidth = math.max(0.45, r * 0.5)
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset(x - arm, y), Offset(x + arm, y), paint);
        canvas.drawLine(Offset(x, y - arm), Offset(x, y + arm), paint);
      }
    }
  }

  void _paintOrbitDust(Canvas canvas, _Projected Function(double) project, _OrbitPalette pal,
      double ringA, double t, double detail) {
    final count = (76 * detail).round();
    if (count <= 4 || ringA <= 0.003) return;
    final rnd = math.Random(991);
    for (var i = 0; i < count; i++) {
      final th = rnd.nextDouble() * 2 * math.pi;
      final c = rnd.nextDouble();
      final phase = rnd.nextDouble() * 6.283;
      final p = project(th);
      final tw = 0.5 + 0.5 * math.sin(t * (0.3 + c) + phase);
      final alpha = ringA * (0.10 + 0.42 * c * c) * tw;
      if (alpha <= 0.02) continue;
      final r = (0.45 + 1.1 * c * c) * math.max(0.65, args.canvas.width / 1250) * p.f;
      canvas.drawCircle(
        p.pt,
        r,
        Paint()..color = (c > 0.62 ? pal.lit : pal.dust).withValues(alpha: alpha.clamp(0, 1)),
      );
    }
  }

  void _paintForegroundDust(Canvas canvas, Size size, _OrbitPalette pal, double t,
      double detail, bool reduce) {
    if (detail <= 0.56 || reduce) return;
    final count = (14 * detail).round();
    final rnd = math.Random(313);
    for (var i = 0; i < count; i++) {
      final ax = rnd.nextDouble(), ay = rnd.nextDouble();
      final b = rnd.nextDouble(), c = rnd.nextDouble();
      final x = (ax * size.width + t * (2 + 3 * b) * 1.1) % math.max(size.width, 1);
      final y = (ay * size.height - t * (1.5 + 2.5 * c) * 1.1) % math.max(size.height, 1);
      final p = Offset(x, y < 0 ? y + size.height : y);
      final r = math.max(1.2, 2.2 + 4.5 * c * c);
      final col = Color.lerp(pal.dust, pal.lit, ax > 0.5 ? 0.45 : 0.15)!;
      canvas.drawCircle(
        p,
        r,
        Paint()
          ..shader = ui.Gradient.radial(p, r, [
            col.withValues(alpha: 0.16 * b),
            col.withValues(alpha: 0),
          ]),
      );
    }
  }

  // MARK: - Worlds

  void _drawWorld(Canvas canvas, Size size, _OrbitItem it, _OrbitPalette pal, double sinE,
      double cosE, double t, _Projected Function(double) project, double fFront, double fBack,
      double fs, double u, double detail, bool reduce, List<_TextGlow> glows) {
    final near = ((it.f - fBack) / (fFront - fBack)).clamp(0.0, 1.0);
    final rnd = math.Random(3100 + it.word.lineIndex * 97 + it.word.k * 13);
    final h1 = rnd.nextDouble(), h2 = rnd.nextDouble(), h3 = rnd.nextDouble();
    final pr = math.max(1.25, fs * 0.135 * it.f * (0.8 + 0.45 * h1));
    final body = pal.albedo(h1, h2);
    final pt = it.pt;
    final vis = it.vis;
    final ringW = math.max(0.55, 0.72 * u);

    final blurred = near < 0.4;
    if (blurred) {
      final blur = fs * 0.055 * math.pow(1 - near / 0.4, 1.25).toDouble();
      final layer = Paint();
      if (blur > 0.25 && !reduce) {
        layer.imageFilter = ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur);
      }
      canvas.saveLayer(Offset.zero & size, layer);
    }

    // Orbit light trail.
    final tailAngle = it.th - (near > 0.55 ? 0.72 : 0.52);
    final tail = project(tailAngle).pt;
    final trail = _ribbonPath(project, tailAngle, it.th, 14, (f) => ringW * 1.85 * f);
    final trailColor = Color.lerp(body, Colors.white, 0.55)!;
    canvas.drawPath(
      trail,
      Paint()
        ..shader = ui.Gradient.linear(
          tail,
          pt,
          [trailColor.withValues(alpha: 0), trailColor.withValues(alpha: 0.62 * vis * (0.35 + 0.65 * near))],
        ),
    );
    if (near > 0.45 && detail > 0.6) {
      canvas.drawPath(
        trail,
        Paint()
          ..color = trailColor.withValues(alpha: 0.22 * vis * near)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(0.8, pr * 0.24)),
      );
    }

    // Soft shadow cast on the ring.
    if (near > 0.3 && detail > 0.55) {
      final sw = pr * 3.4, sh = math.max(1.0, pr * 0.62);
      canvas.drawOval(
        Rect.fromCenter(center: pt, width: sw, height: sh),
        Paint()
          ..shader = ui.Gradient.radial(pt, math.max(sw, sh) / 2, [
            Colors.black.withValues(alpha: 0.42 * vis * near),
            Colors.black.withValues(alpha: 0),
          ]),
      );
    }

    final lx = -math.cos(it.th);
    final ly = math.sin(it.th) * sinE;
    final lz = -math.sin(it.th) * cosE;
    final dx = lx, dy = -ly;
    final dl = math.sqrt(dx * dx + dy * dy);
    final lightDir = dl > 1e-3 ? Offset(dx / dl, dy / dl) : const Offset(0, -1);
    final circle = Rect.fromCircle(center: pt, radius: pr);

    // Night side + delicate rim.
    canvas.drawCircle(pt, pr, Paint()..color = Color.lerp(const Color(0xFF06070F), body, 0.10)!.withValues(alpha: vis));
    canvas.drawCircle(
      pt,
      pr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.4, pr * 0.06)
        ..color = Color.lerp(body, Colors.white, 0.15)!.withValues(alpha: 0.16 * vis),
    );

    final c = lz;
    if (c > -0.35) {
      final dayCenter = pt + lightDir * pr * (0.55 + 0.22 * c);
      final litPaint = Paint()
        ..shader = ui.Gradient.radial(dayCenter, pr * 2.0, [
          Color.lerp(body, Colors.white, 0.26)!.withValues(alpha: vis),
          body.withValues(alpha: vis),
          Color.lerp(body, Colors.black, 0.45)!.withValues(alpha: vis),
          Color.lerp(body, Colors.black, 0.84)!.withValues(alpha: vis),
        ], [0.0, 0.30, 0.68, 1.0]);
      canvas.save();
      canvas.clipPath(Path()..addOval(circle));
      canvas.drawCircle(pt, pr, litPaint);

      // Surface bands for worlds large enough to show them.
      if (pr > 5.5 && detail > 0.6) {
        for (var band = 0; band < 3; band++) {
          final off = (band - 1) * pr * 0.28 + pr * 0.06 * math.sin(it.th * 2 + band);
          final cloud = Color.lerp(body, Colors.white, band == 1 ? 0.38 : 0.20)!;
          canvas.drawOval(
            Rect.fromCenter(center: Offset(pt.dx, pt.dy + off), width: pr * 1.7, height: pr * 0.22),
            Paint()..color = cloud.withValues(alpha: (0.12 + 0.05 * band) * vis),
          );
        }
      }
      canvas.restore();

      // Atmosphere rim, brighter on the lit limb; backlit worlds get a thin all-round halo.
      final atm = Color.lerp(Color.lerp(body, const Color(0xFFBFE0FF), 0.35)!, Colors.white, 0.3)!;
      canvas.drawCircle(
        pt,
        math.max(0.1, pr - pr * 0.075),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.5, pr * 0.15)
          ..shader = ui.Gradient.linear(
            pt + lightDir * pr,
            pt - lightDir * pr * 0.1,
            [atm.withValues(alpha: 0.92 * vis), atm.withValues(alpha: 0)],
          ),
      );
      final back = ((-c - 0.35) / 0.65).clamp(0.0, 1.0);
      if (back > 0.01) {
        canvas.drawCircle(
          pt,
          pr + pr * 0.04,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.5, pr * 0.12)
            ..color = atm.withValues(alpha: 0.34 * back * back * vis),
        );
      }

      // Specular highlight where the half-vector meets the sphere.
      final spec = math.pow((1 + c) / 2, 1.5).toDouble();
      if (pr > 3 && spec > 0.02) {
        final sp = pt + lightDir * pr * 0.52;
        final sr = math.max(0.8, pr * 0.25);
        canvas.drawCircle(
          sp,
          sr,
          Paint()
            ..shader = ui.Gradient.radial(sp, sr, [
              Colors.white.withValues(alpha: 0.70 * spec * vis),
              Colors.white.withValues(alpha: 0),
            ]),
        );
      }
    }

    // A few worlds get a thin tilted ring: a tiny Saturn that sells the orrery scale.
    if (h3 > 0.72 && near > 0.28 && pr > 4.2 && detail > 0.55) {
      final tilt = -0.42 + h1 * 0.84;
      final rc = Color.lerp(body, Colors.white, 0.45)!;
      canvas.save();
      canvas.translate(pt.dx, pt.dy);
      canvas.rotate(tilt);
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: pr * 3.8, height: pr * 1.24),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.5, pr * 0.12)
          ..blendMode = BlendMode.plus
          ..color = rc.withValues(alpha: 0.48 * vis),
      );
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: pr * 3.3, height: pr * 0.9),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.35, pr * 0.07)
          ..blendMode = BlendMode.plus
          ..color = rc.withValues(alpha: 0.24 * vis),
      );
      canvas.restore();
    }

    // A small moon circles a few near worlds, with its own glint.
    if (near > 0.35 && pr > 4.5 && h2 > 0.48 && detail > 0.55) {
      final phase = t * (0.55 + 0.45 * h1) + h3 * 6.283;
      final mr = pr * (1.9 + 0.35 * h2);
      final mpt = Offset(
        pt.dx + math.cos(phase) * mr,
        pt.dy + math.sin(phase) * mr * math.max(0.28, sinE * 1.2) - pr * 0.25,
      );
      final moonR = math.max(0.65, pr * 0.17);
      void moon() {
        canvas.drawCircle(mpt, moonR,
            Paint()..color = Color.lerp(body, Colors.white, 0.55)!.withValues(alpha: 0.86 * vis));
        canvas.drawCircle(mpt - Offset(moonR * 0.25, moonR * 0.3), moonR * 0.45,
            Paint()..color = Colors.white.withValues(alpha: 0.42 * vis));
      }

      if (math.sin(phase) < 0) moon();
      // Draw label before a front moon? The moon sits outside the planet and never covers the
      // label, so drawing it here is safe and gives a pleasing foreground glint.
      if (math.sin(phase) >= 0) moon();
    }

    // Crisp word label above its world: the sung word is large & protected; far words recede softly.
    final word = it.word.word;
    final sz = (0.42 + 0.68 * math.pow(near, 1.10)) * (it.current ? 1.12 : 0.94);
    final alpha = ((0.14 + 0.86 * math.pow(near, 1.55)) * vis * (it.current ? 1.0 : 0.72)).clamp(0.0, 1.0);
    if (alpha <= 0.015) {
      if (blurred) canvas.restore();
      return;
    }
    final labelY = math.min(size.height - fs * 0.68, math.max(fs * 0.62, pt.dy - pr - fs * sz * 0.66));
    final lc = Offset(pt.dx, labelY);
    final basePainter = TextPainter(
      text: TextSpan(
        text: word.display,
        style: TextStyle(
          color: pal.unlit.withValues(alpha: alpha),
          fontSize: fs,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.5,
          shadows: [
            Shadow(
              color: Colors.black.withValues(alpha: 0.78 * alpha),
              blurRadius: 2.8,
              offset: const Offset(0, 1.2),
            ),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    var scale = sz;
    final maxW = size.width * 0.82;
    if (basePainter.width * scale > maxW) scale = maxW / basePainter.width;
    final totalW = basePainter.width * scale;
    final origin = Offset(lc.dx - totalW / 2, lc.dy - basePainter.height * scale / 2);

    // Soft seamless deep-space contrast falloff behind foreground labels so solar flare never washes out letters.
    if (near > 0.45) {
      final srX = math.max(totalW * 1.05, fs * 2.2);
      final srY = fs * scale * 1.25;
      canvas.save();
      canvas.translate(lc.dx, lc.dy);
      canvas.scale(1.0, srY / math.max(1.0, srX));
      canvas.drawCircle(
        Offset.zero,
        srX,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset.zero,
            srX,
            [
              const Color(0xFF03040A).withValues(alpha: 0.34 * near * alpha),
              const Color(0xFF03040A).withValues(alpha: 0.14 * near * alpha),
              const Color(0x0003040A),
            ],
            const [0.0, 0.45, 1.0],
          ),
      );
      canvas.restore();
    }

    // Subtle tether from world to word.
    if (near > 0.3) {
      final tetherPaint = Paint()
        ..shader = ui.Gradient.linear(
          Offset(pt.dx, pt.dy),
          lc,
          [pal.lit.withValues(alpha: 0.32 * vis * near), pal.lit.withValues(alpha: 0)],
        )
        ..strokeWidth = math.max(0.45, 0.6 * u)
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(pt.dx, pt.dy - pr - 2), Offset(lc.dx, lc.dy + fs * scale * 0.42), tetherPaint);
    }

    final age = t - word.start;
    final dur = math.max(word.end - word.start, 0.1);
    final glow = (1 - math.exp(-math.max(0, age) / 0.035)) *
        (1 - _smoothstep(word.end, word.end + _glowOut, t)) *
        vis;
    if (age <= 0) {
      canvas.save();
      canvas.translate(origin.dx, origin.dy);
      canvas.scale(scale);
      basePainter.paint(canvas, Offset.zero);
      canvas.restore();
    } else {
      final progress = (t > word.end + 0.25) ? 1.0 : ((age / dur) * 0.88).clamp(0.0, 1.0);
      final litColor = Color.lerp(pal.lit, pal.bloom, glow * 0.35)!.withValues(alpha: alpha);
      final litPainter = TextPainter(
        text: TextSpan(
          text: word.display,
          style: TextStyle(
            color: litColor,
            fontSize: fs,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
            shadows: glow > 0.004
                ? [Shadow(color: pal.bloom.withValues(alpha: 0.55 * glow), blurRadius: fs * 0.35)]
                : null,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      canvas.save();
      canvas.translate(origin.dx, origin.dy);
      canvas.scale(scale);
      basePainter.paint(canvas, Offset.zero);
      if (progress > 0) {
        if (progress < 1) {
          canvas.save();
          canvas.clipRect(Rect.fromLTWH(0, 0, basePainter.width * progress, basePainter.height));
          litPainter.paint(canvas, Offset.zero);
          canvas.restore();
        } else {
          litPainter.paint(canvas, Offset.zero);
        }
      }
      canvas.restore();
      if (glow > 0.004 && progress > 0) {
        glows.add(_TextGlow(word.display, origin, scale, glow));
      }
    }

    if (blurred) {
      canvas.restore();
    }
  }

  // MARK: - Sun

  void _paintSun(Canvas canvas, Offset c, double R, _OrbitPalette pal, double pulse, double t, bool reduce) {
    final gain = 0.62 * (1 + 0.24 * pulse);
    final outer = R * 15;
    double corona(double r) {
      final x = R / math.max(r, R);
      return 0.86 * math.pow(x, 2.6) + 0.14 * x - (0.86 * math.pow(R / outer, 2.6) + 0.14 * R / outer);
    }

    final stops = <double>[];
    final colors = <Color>[];
    for (var i = 0; i <= 18; i++) {
      final x = math.pow(i / 18, 1.8).toDouble();
      stops.add(x);
      colors.add(pal.corona.withValues(alpha: (gain * math.max(corona(x * outer), 0)).clamp(0.0, 1.0)));
    }
    canvas.drawCircle(
      c,
      outer,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(c, outer, colors, stops),
    );

    if (!reduce) {
      final streak = Rect.fromCenter(center: c, width: R * 17, height: R * 0.32);
      canvas.drawOval(
        streak,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(c, R * 8.5, [
            pal.sunCore.withValues(alpha: 0.20 * (1 + 0.25 * pulse)),
            pal.sun.withValues(alpha: 0),
          ]),
      );
      final vstreak = Rect.fromCenter(center: c, width: R * 0.28, height: R * 6.4);
      canvas.drawOval(
        vstreak,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(c, R * 3.2, [
            pal.sunCore.withValues(alpha: 0.12 * (1 + 0.2 * pulse)),
            pal.sun.withValues(alpha: 0),
          ]),
      );
      if (R > 8) {
        for (var i = 0; i < 3; i++) {
          final rnd = math.Random(1900 + i * 23);
          final a = rnd.nextDouble(), b = rnd.nextDouble(), sd = rnd.nextDouble();
          final start = t * (0.10 + 0.06 * a) + b * 6.283;
          canvas.drawArc(
            Rect.fromCircle(center: c, radius: R * (1.06 + 0.08 * b)),
            start,
            0.35 + 0.35 * sd,
            false,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = math.max(0.6, R * 0.055)
              ..strokeCap = StrokeCap.round
              ..color = Color.lerp(pal.corona, pal.sunLimb, 0.35)!.withValues(alpha: 0.30 + 0.12 * pulse),
          );
        }
      }
    }

    // Photosphere with limb darkening.
    final discStops = <double>[];
    final discColors = <Color>[];
    for (var i = 0; i <= 12; i++) {
      final x = math.sin(i / 12 * math.pi / 2);
      final mu = math.sqrt(1 - x * x);
      final intensity = (1 - 0.58 * (1 - mu) - 0.2 * (1 - mu) * (1 - mu)).clamp(0.0, 1.0);
      discStops.add(x);
      discColors.add(Color.lerp(pal.sunLimb, pal.sunCore, math.pow(intensity, 1.6).toDouble())!);
    }
    canvas.drawCircle(
      c,
      R,
      Paint()..shader = ui.Gradient.radial(c, R, discColors, discStops),
    );

    // Granulation cells.
    if (R >= 8) {
      final n = math.min(150, (R * R * 0.13).round());
      final rnd = math.Random(3017);
      final cellColor = Color.lerp(pal.sunLimb, Colors.black, 0.15)!.withValues(alpha: 0.11);
      for (var i = 0; i < n; i++) {
        final a = rnd.nextDouble(), b = rnd.nextDouble(), s = rnd.nextDouble();
        final rr = 0.9 * math.sqrt(a);
        final ang = b * 2 * math.pi;
        final px = c.dx + R * rr * math.cos(ang);
        final py = c.dy + R * rr * math.sin(ang);
        final size = R * 0.07 * (0.6 + 0.8 * s);
        canvas.drawOval(
          Rect.fromCenter(center: Offset(px, py), width: size * 2.2, height: size * 1.4),
          Paint()..color = cellColor,
        );
      }
    }

    // Halation.
    canvas.drawCircle(
      c,
      R * 2.0,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(c, R * 2.0, [
          pal.sunCore.withValues(alpha: 0.22 * (1 + 0.2 * pulse)),
          pal.sun.withValues(alpha: 0.16 * (1 + 0.2 * pulse)),
          pal.sun.withValues(alpha: 0),
        ], [0.0, 0.5, 1.0]),
    );
  }

  Path _ribbonPath(_Projected Function(double) project, double th0, double th1, int n,
      double Function(double) width) {
    final outer = <Offset>[];
    final inner = <Offset>[];
    const eps = 0.002;
    for (var i = 0; i <= n; i++) {
      final th = th0 + (th1 - th0) * i / n;
      final p = project(th);
      final pa = project(th - eps);
      final pb = project(th + eps);
      var nx = -(pb.pt.dy - pa.pt.dy);
      var ny = pb.pt.dx - pa.pt.dx;
      final len = math.max(math.sqrt(nx * nx + ny * ny), 1e-9);
      nx /= len;
      ny /= len;
      final hw = width(p.f) / 2;
      outer.add(Offset(p.pt.dx + nx * hw, p.pt.dy + ny * hw));
      inner.add(Offset(p.pt.dx - nx * hw, p.pt.dy - ny * hw));
    }
    final path = Path()..moveTo(outer.first.dx, outer.first.dy);
    for (var i = 1; i < outer.length; i++) {
      path.lineTo(outer[i].dx, outer[i].dy);
    }
    for (var i = inner.length - 1; i >= 0; i--) {
      path.lineTo(inner[i].dx, inner[i].dy);
    }
    path.close();
    return path;
  }

  @override
  bool shouldRepaint(_OrbitPainter oldDelegate) =>
      oldDelegate.args.time != args.time ||
      oldDelegate.args.lineIndex != args.lineIndex ||
      oldDelegate.args.canvas != args.canvas ||
      oldDelegate.args.preview != args.preview ||
      oldDelegate.args.settings != args.settings ||
      oldDelegate.args.colors != args.colors ||
      oldDelegate.args.albumBackground != args.albumBackground;
}

class _FlatWord {
  _FlatWord(this.lineIndex, this.k, this.word, this.prevStart);
  final int lineIndex;
  final int k;
  final LyricWord word;
  final double? prevStart;
}

class _OrbitItem {
  _OrbitItem({
    required this.z,
    required this.th,
    required this.pt,
    required this.f,
    required this.word,
    required this.vis,
    required this.current,
  });
  final double z;
  final double th;
  final Offset pt;
  final double f;
  final _FlatWord word;
  final double vis;
  final bool current;
}

class _Projected {
  const _Projected(this.pt, this.f);
  final Offset pt;
  final double f;
}

class _TextGlow {
  const _TextGlow(this.text, this.origin, this.scale, this.alpha);
  final String text;
  final Offset origin;
  final double scale;
  final double alpha;
}

class _OrbitPalette {
  _OrbitPalette(LyricColors colors, AlbumBackground? background) {
    final hsv = HSVColor.fromColor(colors.highlight.color);
    final neutral = hsv.saturation < 0.1;
    sun = neutral ? const Color(0xFFFFCC8C) : HSVColor.fromAHSV(1, hsv.hue, hsv.saturation.clamp(0.55, 0.85), 1).toColor();
    sunCore = blendColor(sun, Colors.white, 0.9);
    sunLimb = HSVColor.fromAHSV(
      1,
      neutral ? 22 : hsv.hue,
      (hsv.saturation.clamp(0.55, 0.85) * 1.12).clamp(0.0, 1.0),
      0.76,
    ).toColor();
    corona = blendColor(sun, Colors.white, 0.22);
    bloom = blendColor(sun, Colors.white, 0.35);
    ring = blendColor(colors.text.color, sun, 0.28);
    lit = colors.text.color;
    unlit = colors.secondary.color;
    accent = blendColor(colors.highlight.color, const Color(0xFFBFE0FF), 0.35);
    dust = blendColor(background?.light.color ?? colors.highlight.color, sun, 0.35);
    hue = neutral ? 0.09 : hsv.hue / 360.0;
    sat = hsv.saturation;
  }

  late final Color sun;
  late final Color sunCore;
  late final Color sunLimb;
  late final Color corona;
  late final Color bloom;
  late final Color ring;
  late final Color lit;
  late final Color unlit;
  late final Color accent;
  late final Color dust;
  late final double hue;
  late final double sat;

  Color albedo(double a, double b) {
    final comp = b < 0.22;
    final h = (hue + (comp ? 0.5 + (a - 0.5) * 0.1 : (a - 0.5) * 0.18) + 2) % 1.0;
    final s = sat < 0.1 ? 0.06 + 0.06 * b : 0.2 + 0.28 * b;
    return HSVColor.fromAHSV(1, h * 360, s.clamp(0.0, 1.0), (0.72 + 0.24 * a).clamp(0.0, 1.0)).toColor();
  }
}
