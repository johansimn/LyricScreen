// ignore_for_file: library_private_types_in_public_api
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../color_utils.dart';
import 'effect_stage.dart';
import 'fx_kit.dart';
import 'mac_kit.dart';

/// Hyperspace, ported from HyperspaceStyle.swift: a warp jump through a dark, storming corridor.
/// The camera races down a tunnel of streaking stars and jump gates while the lyric word rides a
/// calm holo-plane in the centre: large, upright and white-hot, igniting with a shockwave,
/// chromatic ghosts and a lens flare on the frame it is sung.
class HyperspaceStage extends StatelessWidget {
  const HyperspaceStage({super.key, required this.args});
  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) =>
      MacStyleStage<HyperspacePrepared>(style: const HyperspaceStyle(), args: args);
}

class _Word {
  _Word(this.text, this.start, this.end, this.enterStart, this.enterDur, this.exitStart, this.exitDur, this.turnDir,
      this.fit, this.width);
  final String text;
  final double start, end, enterStart, enterDur, exitStart, exitDur, turnDir, fit, width;
}

class _Star {
  _Star(this.angle, this.radius, this.phase, this.speed, this.size, this.heat, this.brightness);
  final double angle, radius, phase, speed, size, heat, brightness;
}

class HyperspacePrepared {
  HyperspacePrepared(this.words, this.stars, this.font, this.fontSize, this.unit, this.duration);
  final List<_Word> words;
  final List<_Star> stars;
  final MacFont font;
  final double fontSize, unit, duration;
}

class _Camera {
  _Camera(this.cx, this.cy, this.focal, this.roll, this.yaw, this.pitch, this.stretchX);
  final double cx, cy, focal, roll, yaw, pitch, stretchX;

  Offset? project(double x, double y, double z) {
    final cr = math.cos(roll), sr = math.sin(roll);
    final xr = x * cr - y * sr, yr = x * sr + y * cr;
    final cyaw = math.cos(yaw), syaw = math.sin(yaw);
    final x1 = xr * cyaw + z * syaw;
    final z1 = -xr * syaw + z * cyaw;
    final cp = math.cos(pitch), sp = math.sin(pitch);
    final y2 = yr * cp - z1 * sp;
    final z2 = yr * sp + z1 * cp;
    if (z2 <= 0.16) return null;
    final s = focal / z2;
    return Offset(cx + x1 * s * stretchX, cy + y2 * s);
  }
}

const _clear = Color(0x00000000);

class HyperspaceStyle extends MacStyle<HyperspacePrepared> {
  const HyperspaceStyle();

  @override
  String get id => 'hyperspace';

  @override
  HyperspacePrepared prepare(MacTimeline tl, MacEnv env) {
    final W = env.W, H = env.H;
    final unit = math.max(math.min(math.min(W / 1512, H / 560), env.maxContentScale), 0.18);
    final fullBoost = env.fullScreen ? 1.22 : 1.0;
    final fontSize = math.max(18.0, math.min(math.min(W * 0.17, H * 0.22), 118 * unit * env.sizeScale * fullBoost));
    final font = MacFont.lyric(env.font, fontSize);

    final raw = <(String, double, double)>[];
    for (final line in tl.lines) {
      if (line.words.isEmpty) {
        final text = line.text.trim();
        if (text.isEmpty) continue;
        raw.add((text, line.start, math.max(line.end, line.start + 0.65)));
      } else {
        for (final w in line.words) {
          final text = w.text.trim();
          if (text.isEmpty) continue;
          raw.add((text, w.start, math.max(w.end, w.start + 0.20)));
        }
      }
    }
    raw.sort((a, b) => a.$2.compareTo(b.$2));
    final n = raw.length;
    final outStarts = List<double>.filled(n, 0), outDurs = List<double>.filled(n, 0);
    for (var i = 0; i < n; i++) {
      final item = raw[i];
      if (i + 1 < n) {
        final nextStart = raw[i + 1].$2;
        final gapNext = math.max(nextStart - item.$3, 0.0);
        if (gapNext >= 0.32) {
          outDurs[i] = 0.20;
          outStarts[i] = item.$3 + 0.06;
        } else {
          final d = math.min(0.16, math.max(0.06, 0.05 + gapNext * 0.35));
          outDurs[i] = d;
          outStarts[i] = math.min(item.$3 + 0.04, math.max(item.$2 + 0.06, nextStart - 0.06 - d));
        }
      } else {
        outDurs[i] = 0.24;
        outStarts[i] = item.$3 + 0.08;
      }
    }
    final words = <_Word>[];
    for (var i = 0; i < n; i++) {
      final item = raw[i];
      final gapPrev = i == 0 ? math.max(item.$2, 0.40) : math.max(item.$2 - raw[i - 1].$3, 0.0);
      final naturalLead = math.min(0.28, math.max(0.06, math.min(gapPrev, 0.60) * 0.48));
      var enterStart = item.$2 - naturalLead;
      if (i > 0) enterStart = math.max(enterStart, outStarts[i - 1] + outDurs[i - 1]);
      enterStart = math.min(enterStart, item.$2 - 0.05);
      final enterDur = math.min(0.24, math.max(0.05, item.$2 - enterStart));
      final width = MacText.measure(item.$1, font).width;
      final fit = math.min(1.0, (W * 0.82) / math.max(width, 1));
      final dir = (i.isEven ? 1.0 : -1.0) * (i % 4 < 2 ? 1.0 : 0.78);
      words.add(_Word(item.$1, item.$2, item.$3, enterStart, enterDur, outStarts[i], outDurs[i], dir, fit, width));
    }
    final rng = SeededRandom(env.seed, 0x48595045);
    final count = env.reduceMotion ? 72 : (env.fullScreen ? 230 : 155);
    final stars = [
      for (var i = 0; i < count; i++)
        _Star(rng.range(0, 2 * math.pi), 0.20 + 1.58 * math.sqrt(rng.unit()), rng.unit(), rng.range(0.40, 1.0),
            rng.range(0.45, 2.1), rng.unit(), rng.range(0.40, 1.0))
    ];
    return HyperspacePrepared(words, stars, font, fontSize, unit, math.max(tl.duration, 1));
  }

  static double _frac(double x) => x - x.floorToDouble();
  static double _outCubic(double x) {
    final u = 1 - clamp01(x);
    return 1 - u * u * u;
  }

  static double _inOutCubic(double x) {
    final u = clamp01(x);
    return u < 0.5 ? 4 * u * u * u : 1 - math.pow(-2 * u + 2, 3) / 2;
  }

  static double _outBack(double x) {
    final u = clamp01(x);
    const s = 1.12;
    final v = u - 1;
    return 1 + v * v * ((s + 1) * v + s);
  }

  static (double, double) _state(double t, HyperspacePrepared p) {
    var pulse = 0.0, turn = 0.0;
    for (final w in p.words) {
      final exitEnd = w.exitStart + w.exitDur;
      if (t < w.enterStart - 0.12 || t > exitEnd + 0.5) continue;
      final enter = clamp01((t - w.enterStart) / math.max(w.enterDur, 0.05));
      final exit = clamp01((t - w.exitStart) / math.max(w.exitDur, 0.05));
      turn += w.turnDir * (0.90 * (1 - _outCubic(enter)) - 0.46 * _inOutCubic(exit));
      final age = t - w.start;
      if (age > -0.08 && age < 1.5) pulse += Attack.light(age, tau: 0.065) * math.exp(-math.max(age, 0) / 0.42);
    }
    return (math.min(pulse, 1.8), turn.clamp(-1.0, 1.0));
  }

  static _Camera _camera(double t, HyperspacePrepared p, MacEnv env, double pulse, double turn) {
    final motion = env.reduceMotion ? 0.22 : 1.0;
    final W = env.W, H = env.H;
    final roll = (math.sin(t * 0.23) * 0.040 + math.sin(t * 0.57 + 0.8) * 0.012 + turn * 0.060 + math.sin(t * 2.1) * 0.008 * math.min(pulse, 1)) * motion;
    final yaw = (math.sin(t * 0.19 + 1.3) * 0.034 - turn * 0.026) * motion;
    final pitch = (math.cos(t * 0.17 + 0.4) * 0.022) * motion;
    final cx = W * 0.5 + math.sin(t * 0.16) * W * 0.008 * motion;
    final cy = H * 0.50 + math.cos(t * 0.21) * H * 0.007 * motion;
    final focal = math.min(W, H) * (env.fullScreen ? 0.64 : 0.58);
    final stretchX = math.min(1.46, math.max(1.0, (W / math.max(H, 1)) / 2.2));
    return _Camera(cx, cy, focal, roll, yaw, pitch, stretchX);
  }

  static Paint _line(Color c, double w, {StrokeCap cap = StrokeCap.round, StrokeJoin join = StrokeJoin.round}) =>
      macStroke(c, w, cap: cap, join: join);

  @override
  FrameDemand demand(HyperspacePrepared p, double t, MacEnv env) {
    if (p.words.isEmpty) return const FrameIdle(null);
    final first = p.words.first, last = p.words.last;
    final start = first.enterStart - 0.06;
    final end = last.exitStart + last.exitDur + 0.34;
    if (t < start) return FrameIdle(start);
    if (t > end) return const FrameIdle(null);
    if (env.reduceMotion) return const FrameAnimating(30);
    return FrameAnimating(env.lowPower ? 60 : 120);
  }

  @override
  void paint(Canvas canvas, Size size, HyperspacePrepared p, double t, MacEnv env) {
    final W = size.width, H = size.height;
    if (W <= 1 || H <= 1) return;
    final u = p.unit, fs = p.fontSize;
    final rect = Offset.zero & size;
    final center = Offset(W / 2, H * 0.50);
    const white = RGBA(1, 1, 1);
    const ice = RGBA(0.56, 0.82, 1.0);
    const violet = RGBA(0.62, 0.48, 1.0);
    final hot = env.colors.highlight;
    final cool = env.colors.secondary;
    final reduce = env.reduceMotion;
    final detail = reduce ? 0.55 : (env.lowPower ? 0.72 : 1.0);
    final (pulse, turn) = _state(t, p);
    final cam = _camera(t, p, env, pulse, turn);
    final rush = math.min(1.0, pulse * 0.9 + 0.22 + 0.18 * math.sin(t * 0.45 + 0.5));

    final deepA = const RGBA(0.006, 0.008, 0.026).mix(hot, 0.028);
    final deepB = const RGBA(0.030, 0.020, 0.086).mix(violet, 0.050);
    final deepC = const RGBA(0.006, 0.014, 0.030).mix(ice, 0.035);
    canvas.drawRect(rect, Paint()..shader = ui.Gradient.linear(Offset(W * 0.15, 0), Offset(W * 0.85, H), [deepA.color, deepB.color, deepC.color], const [0, 0.5, 1]));

    final veilCount = reduce ? 3 : 5;
    for (var i = 0; i < veilCount; i++) {
      final phase = i * 1.9 + t * (reduce ? 0.012 : 0.028);
      final orbit = 0.24 + 0.055 * (i % 3);
      final c = Offset(W * (0.5 + orbit * math.cos(phase) + 0.04 * math.sin(cam.yaw * 3)), H * (0.5 + orbit * 0.62 * math.sin(phase * 0.83 + 0.7)));
      final radius = math.min(W, H) * (0.56 + 0.08 * i) * (1 + 0.035 * math.sin(t * 0.42 + i));
      final tint = i.isEven ? hot.mix(violet, 0.34) : ice.mix(hot, 0.32);
      canvas.drawCircle(c, radius, Paint()..shader = ui.Gradient.radial(c, radius, [tint.alpha(0.105 + 0.035 * pulse).color, cool.alpha(0.035).color, _clear], const [0, 0.5, 1]));
    }

    final dustCount = reduce ? 34 : (env.fullScreen ? 110 : 72);
    final dustIce = Path(), dustHot = Path();
    for (var i = 0; i < dustCount; i++) {
      final (a, b, c) = hash3(i, 77, 11, env.seed);
      final r = (0.45 + 1.0 * c * c) * math.max(u, 0.7);
      (c > 0.58 ? dustHot : dustIce).addOval(Rect.fromCircle(center: Offset(a * W, b * H), radius: r));
    }
    canvas.drawPath(dustIce, Paint()..color = ice.alpha(0.15).color);
    canvas.drawPath(dustHot, Paint()..color = hot.mix(white, 0.35).alpha(0.16).color);

    _drawGates(canvas, p, cam, t, env, rush, detail, ice, hot, white);
    _drawStars(canvas, p, cam, t, env, W, H, rush, ice, hot, violet, white, detail);
    _drawVortex(canvas, p, t, env, center, pulse, turn, rush, fs, W, H, ice, hot, violet, white, detail);
    _drawLens(canvas, p, cam, t, center, pulse, ice, hot, violet, white, reduce);

    final calmR = math.min(W * 0.40, math.max(H * 0.60, fs * 4.4));
    canvas.drawRect(rect, Paint()..shader = ui.Gradient.radial(center, calmR, const [Color.fromRGBO(0, 0, 0, 0.42), Color.fromRGBO(0, 0, 0, 0.24), _clear], const [0, 0.5, 1]));

    // Shockwave and lens flare on every word onset.
    for (final w in p.words) {
      final age = t - w.start;
      if (age <= -0.09 || age >= 0.72) continue;
      final a = smoothstep(-0.09, 0.00, age) * (1 - smoothstep(0.02, 0.72, age));
      if (a <= 0.004) continue;
      final progress = clamp01((age + 0.09) / 0.81);
      final rx = fs * 1.25 + w.width * 0.28 + progress * W * 0.32;
      final ry = fs * 0.92 + progress * H * 0.30;
      canvas.drawOval(Rect.fromCenter(center: center, width: rx * 2, height: ry * 2),
          _line(hot.mix(white, 0.35).alpha(0.42 * a).color, math.max(0.8, (1.6 + 2.2 * (1 - progress)) * u)));
      canvas.drawOval(Rect.fromCenter(center: center, width: rx * 2.36, height: ry * 2.36), _line(ice.alpha(0.18 * a).color, math.max(0.5, 1.05 * u)));
      final half = fs * 2.2 + progress * W * 0.30;
      final l = Offset(center.dx - half, center.dy), r = Offset(center.dx + half, center.dy);
      canvas.drawLine(
          l,
          r,
          _line(white.color, math.max(0.6, (1.0 + 1.4 * (1 - progress)) * u))
            ..shader = ui.Gradient.linear(l, r, [_clear, ice.alpha(0.18 * a).color, white.alpha(0.44 * a).color, hot.alpha(0.24 * a).color, _clear], const [0, 0.25, 0.5, 0.75, 1]));
    }

    // Visible words.
    for (final w in p.words) {
      if (t < w.enterStart - 0.02 || t > w.exitStart + w.exitDur + 0.02) continue;
      final enter = clamp01((t - w.enterStart) / math.max(w.enterDur, 0.05));
      final exit = clamp01((t - w.exitStart) / math.max(w.exitDur, 0.05));
      final alpha = (0.55 + 0.45 * smoothstep(0.0, 0.45, enter)) * (1 - smoothstep(0.18, 0.92, exit));
      if (alpha <= 0.004) continue;
      final motion = reduce ? 0.25 : 1.0;
      final enterEase = _outCubic(enter), exitEase = _inOutCubic(exit);
      final lit = smoothstep(-0.05, 0.12, t - w.start);
      final scale = w.fit * (0.70 + 0.30 * _outBack(enter) - 0.08 * exitEase);
      final roll = w.turnDir * (0.085 * (1 - enterEase) - 0.050 * exitEase) * motion;
      final shear = w.turnDir * (0.10 * (1 - enterEase) - 0.06 * exitEase) * motion;
      final drop = (1 - enterEase) * fs * 0.10 + exitEase * fs * 0.06;
      final wc = Offset(center.dx, center.dy + drop);

      final plateW = w.width * scale * 0.5 + fs * 1.05, plateH = fs * 1.02;
      final plateR = math.max(plateW, plateH);
      canvas.drawOval(
          Rect.fromCenter(center: wc, width: plateW * 2, height: plateH * 2),
          Paint()
            ..shader = ui.Gradient.radial(wc, plateR, [
              RGBA(0.005, 0.006, 0.016, 0.80 * alpha).color,
              RGBA(0.005, 0.006, 0.016, 0.80 * alpha).color,
              RGBA(0.005, 0.006, 0.016, 0.62 * alpha).color,
              const RGBA(0.005, 0.006, 0.016, 0).color,
            ], [0, fs * 0.15 / plateR, (fs * 0.15 / plateR + 1) / 2, 1]));

      canvas.save();
      canvas.translate(wc.dx, wc.dy);
      canvas.rotate(roll);
      canvas.transform(Float64List.fromList([1, shear * 0.12, 0, 0, shear, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]));
      canvas.scale(scale);
      final dash = math.max(1 - enterEase, exitEase);
      final chroma = dash * dash * fs * 0.075 * motion;
      if (chroma > 0.35) {
        final ghostA = alpha * (0.22 + 0.28 * dash);
        MacText.draw(canvas, w.text, p.font, ice.alpha(ghostA).color, Offset(-chroma, 0));
        MacText.draw(canvas, w.text, p.font, hot.mix(white, 0.2).alpha(ghostA * 0.92).color, Offset(chroma, -chroma * 0.22));
      }
      final unlit = cool.mix(ice, 0.34);
      MacText.draw(canvas, w.text, p.font, unlit.alpha(alpha * (0.46 + 0.18 * lit)).color, Offset.zero);
      final glowColor = hot.mix(ice, 0.22).mix(white, 0.35);
      final faceA = alpha * (0.55 + 0.42 * lit);
      final ga = _q(0.78 * (0.45 + 0.55 * lit) * faceA);
      if (ga > 0) {
        final gc = glowColor.alpha(ga).color;
        MacText.drawWith(
            canvas,
            w.text,
            p.font,
            Paint()
              ..color = gc
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, Shadow.convertRadiusToSigma(fs * (0.28 + 0.12 * lit))),
            'hyg|${gc.toARGB32()}|${(lit * 16).round()}',
            Offset.zero);
      }
      MacText.draw(canvas, w.text, p.font, env.colors.text.mix(white, 0.72).alpha(faceA).color, Offset.zero);
      MacText.draw(canvas, w.text, p.font, white.mix(env.colors.text, 0.10).alpha(alpha * (0.64 + 0.34 * lit)).color, Offset.zero);

      final halfLine = math.min(W * 0.36, math.max(w.width * 0.52, fs * 1.45));
      final l = Offset(-halfLine, fs * 0.62), r = Offset(halfLine, fs * 0.62);
      canvas.drawLine(
          l,
          r,
          _line(white.color, math.max(0.7, 1.05 * u))
            ..shader = ui.Gradient.linear(l, r, [_clear, ice.alpha(alpha * 0.30).color, white.alpha(alpha * (0.34 + 0.24 * lit)).color, hot.alpha(alpha * 0.28).color, _clear],
                const [0, 0.25, 0.5, 0.75, 1]));
      for (final side in const [-1.0, 1.0]) {
        canvas.drawLine(Offset(side * halfLine, fs * 0.54), Offset(side * halfLine, fs * 0.70), _line(ice.alpha(alpha * 0.34).color, math.max(0.6, 0.9 * u)));
      }
      canvas.restore();
    }

    canvas.drawRect(
        rect,
        Paint()
          ..shader = ui.Gradient.radial(center, math.max(W, H) * 0.70, const [_clear, _clear, Color.fromRGBO(0, 0, 0, 0.30), Color.fromRGBO(0, 0, 0, 0.66)],
              [0, (math.min(W, H) * 0.30) / (math.max(W, H) * 0.70), ((math.min(W, H) * 0.30) / (math.max(W, H) * 0.70) + 1) / 2, 1]));
    _drawHUD(canvas, p, cam, t, env, W, H, center, pulse, ice, hot, white);
  }

  static double _q(double a) => (a.clamp(0.0, 1.0) * 64).roundToDouble() / 64;

  void _drawStars(Canvas canvas, HyperspacePrepared p, _Camera cam, double t, MacEnv env, double W, double H, double rush, RGBA ice, RGBA hot,
      RGBA violet, RGBA white, double detail) {
    final u = p.unit;
    const margin = 90.0;
    final motion = env.reduceMotion ? 0.16 : 1.0;
    for (final s in p.stars) {
      final speedScale = (0.34 + 0.52 * s.speed) * (0.76 + 0.38 * rush) * motion;
      final flow = _frac(s.phase + t * speedScale);
      final zHead = 0.38 + 6.0 * (1 - flow);
      final trail = math.min(0.20, (0.045 + 0.075 * s.speed) * (0.82 + 0.45 * rush));
      final zTail = 0.38 + 6.0 * (1 - math.max(0.0, flow - trail));
      final xw = math.cos(s.angle) * s.radius, yw = math.sin(s.angle) * s.radius;
      final head = cam.project(xw, yw, zHead), tail = cam.project(xw, yw, zTail);
      if (head == null || tail == null) continue;
      if ((head.dx < -margin && tail.dx < -margin) || (head.dx > W + margin && tail.dx > W + margin) ||
          (head.dy < -margin && tail.dy < -margin) || (head.dy > H + margin && tail.dy > H + margin)) {
        continue;
      }
      final fadeIn = smoothstep(0.0, 0.07, flow);
      final fadeOut = 1 - smoothstep(0.88, 0.995, flow);
      final nearK = 1 - smoothstep(0.9, 6.2, zHead);
      final alpha = fadeIn * fadeOut * s.brightness * (0.15 + 0.70 * nearK);
      if (alpha <= 0.008) continue;
      final tint = ice.mix(hot, s.heat * 0.56).mix(white, 0.10 + 0.12 * nearK);
      final width = math.max(0.55, (0.42 + 1.10 * s.size) * math.max(u, 0.55) * (0.50 + 1.05 * nearK));
      if (nearK > 0.36 && s.brightness > 0.54) {
        canvas.drawLine(tail, head, _line(violet.mix(ice, 0.35).alpha(alpha * 0.16).color, width * 3.0));
      }
      canvas.drawLine(tail, head, _line(tint.alpha(alpha * 0.88).color, width));
      if (nearK > 0.50 && s.brightness > 0.50) {
        final coreR = width * (1.10 + 0.55 * nearK);
        canvas.drawCircle(head, coreR, Paint()..color = white.mix(tint, 0.22).alpha(math.min(1, alpha * 1.25)).color);
        if (nearK > 0.72 && s.brightness > 0.72 && detail > 0.6) {
          final arm = width * 4.0;
          final cross = Path()
            ..moveTo(head.dx - arm, head.dy)
            ..lineTo(head.dx + arm, head.dy)
            ..moveTo(head.dx, head.dy - arm * 0.55)
            ..lineTo(head.dx, head.dy + arm * 0.55);
          canvas.drawPath(cross, _line(tint.alpha(alpha * 0.48).color, math.max(0.45, width * 0.42)));
        }
      }
    }
  }

  void _drawGates(Canvas canvas, HyperspacePrepared p, _Camera cam, double t, MacEnv env, double rush, double detail, RGBA ice, RGBA hot, RGBA white) {
    final u = p.unit;
    final count = env.reduceMotion ? 3 : (env.lowPower ? 4 : 5);
    final flow = env.reduceMotion ? 0.025 : 0.052 + 0.020 * rush;
    for (var i = 0; i < count; i++) {
      final seed = i * 1.731;
      final phase = _frac(i / count + t * flow + 0.06);
      final z = 0.52 + 5.8 * (1 - phase);
      final fade = smoothstep(0, 0.12, phase) * (1 - smoothstep(0.74, 1.0, phase));
      if (fade <= 0.006) continue;
      final nearK = smoothstep(0.35, 1.0, phase);
      const sides = 12;
      final baseRadius = 1.42 + 0.08 * math.sin(seed + t * 0.2);
      final spin = seed * 0.45 + (i.isEven ? 1 : -1) * t * 0.055;
      final tint = i.isEven ? ice.mix(white, 0.25) : hot.mix(white, 0.18);
      final ring = _polygon(cam, baseRadius, z, sides, spin);
      if (ring == null) continue;
      final lineW = math.max(0.55, (0.70 + 2.05 * nearK) * math.max(u, 0.55));
      if (nearK > 0.25) canvas.drawPath(ring.$2, _line(tint.alpha(0.11 * fade).color, lineW * 4.4, cap: StrokeCap.butt));
      canvas.drawPath(ring.$2, _line(tint.alpha((0.23 + 0.28 * nearK) * fade).color, lineW, cap: StrokeCap.butt));
      final inner = _polygon(cam, baseRadius * 0.83, z, 24, -spin * 0.6 + 0.12);
      if (inner == null) continue;
      final dashes = Path();
      for (var k = 0; k < 24; k += 2) {
        final a = inner.$1[k], b = inner.$1[(k + 1) % 24];
        dashes
          ..moveTo(a.dx, a.dy)
          ..lineTo(b.dx, b.dy);
      }
      canvas.drawPath(dashes, _line(ice.mix(tint, 0.3).alpha(0.34 * fade * (0.6 + 0.4 * nearK)).color, math.max(0.5, lineW * 0.62)));
      final nodeR = math.max(0.8, (1.05 + 1.75 * nearK) * math.max(u, 0.55));
      final nodes = Path();
      for (var k = 0; k < sides; k += 3) {
        nodes.addOval(Rect.fromCircle(center: ring.$1[k], radius: nodeR));
      }
      canvas.drawPath(nodes, Paint()..color = white.mix(tint, 0.25).alpha((0.42 + 0.32 * nearK) * fade).color);
      if (detail > 0.6) {
        final chevron = _polygon(cam, baseRadius * 0.94, z, 48, spin * 1.6 + seed);
        if (chevron != null) {
          final start = (seed * 9).round() % 36;
          final arc = Path();
          for (var k = 0; k <= 5; k++) {
            final q = chevron.$1[(start + k) % 48];
            if (k == 0) {
              arc.moveTo(q.dx, q.dy);
            } else {
              arc.lineTo(q.dx, q.dy);
            }
          }
          canvas.drawPath(arc, _line(tint.alpha(0.42 * fade).color, math.max(0.7, lineW * 0.9)));
        }
      }
    }
  }

  static (List<Offset>, Path)? _polygon(_Camera cam, double radius, double z, int sides, double rotation) {
    final pts = <Offset>[];
    for (var k = 0; k < sides; k++) {
      final a = rotation + 2 * math.pi * k / sides;
      final q = cam.project(math.cos(a) * radius, math.sin(a) * radius, z);
      if (q == null) return null;
      pts.add(q);
    }
    return (pts, Path()..addPolygon(pts, true));
  }

  static Path _ellipseArc(Offset c, double rx, double ry, double from, double to, double rotation, [int steps = 28]) {
    final path = Path();
    final cr = math.cos(rotation), sr = math.sin(rotation);
    for (var i = 0; i <= steps; i++) {
      final a = from + (to - from) * i / steps;
      final x = math.cos(a) * rx, y = math.sin(a) * ry;
      final px = c.dx + x * cr - y * sr, py = c.dy + x * sr + y * cr;
      if (i == 0) {
        path.moveTo(px, py);
      } else {
        path.lineTo(px, py);
      }
    }
    return path;
  }

  void _drawLens(Canvas canvas, HyperspacePrepared p, _Camera cam, double t, Offset center, double pulse, RGBA ice, RGBA hot, RGBA violet, RGBA white, bool reduce) {
    final u = p.unit, fs = p.fontSize;
    final rx = fs * 3.25 + pulse * fs * 0.16, ry = fs * 1.30 + pulse * fs * 0.07;
    final baseRot = cam.roll * 0.35 + math.sin(t * 0.23) * 0.045;
    final pm = math.min(pulse, 1.0);
    for (var i = 0; i < 3; i++) {
      final k = 1 - i * 0.17;
      final rot = baseRot + i * 0.16;
      canvas.drawPath(_ellipseArc(center, rx * k, ry * k, 0, 2 * math.pi, rot, 64),
          _line(ice.alpha((0.09 + 0.04 * (2 - i)) * (0.8 + 0.4 * pm)).color, math.max(0.55, (0.7 + 0.35 * (2 - i)) * u), cap: StrokeCap.butt, join: StrokeJoin.miter));
      if (reduce) continue;
      final arcs = i == 0 ? 3 : 2;
      for (var j = 0; j < arcs; j++) {
        final speed = (i.isEven ? 1.0 : -0.78) * (0.22 + 0.12 * j);
        final start = t * speed + j * (2 * math.pi / arcs) + i * 0.9;
        final span = 0.52 + 0.18 * j;
        final tint = i == 0 && j == 1 ? hot.mix(white, 0.35) : (j == 0 ? ice : violet.mix(white, 0.15));
        canvas.drawPath(_ellipseArc(center, rx * k, ry * k, start, start + span, rot, 16),
            _line(tint.alpha((0.34 - 0.07 * i) * (0.78 + 0.40 * pm)).color, math.max(0.9, (1.20 + 0.55 * (arcs - j)) * u)));
      }
    }
    final ticks = Path();
    final tickR = fs * 2.10;
    for (final a in const [0.0, math.pi, math.pi / 2, -math.pi / 2]) {
      final long = a == 0 || a == math.pi;
      final outer = long ? tickR * 1.24 : tickR * 0.78;
      final inner = long ? tickR * 1.08 : tickR * 0.69;
      ticks
        ..moveTo(center.dx + math.cos(a) * inner, center.dy + math.sin(a) * inner)
        ..lineTo(center.dx + math.cos(a) * outer, center.dy + math.sin(a) * outer);
    }
    canvas.drawPath(ticks, _line(ice.alpha(0.22 + 0.10 * pm).color, math.max(0.55, 0.9 * u)));
  }

  void _drawVortex(Canvas canvas, HyperspacePrepared p, double t, MacEnv env, Offset center, double pulse, double turn, double rush, double fs, double W,
      double H, RGBA ice, RGBA hot, RGBA violet, RGBA white, double detail) {
    final u = p.unit;
    final reduce = env.reduceMotion;
    final motion = reduce ? 0.22 : 1.0;
    final energy = math.min(1.8, 0.35 + pulse * 0.95 + turn.abs() * 0.35);
    final minDim = math.min(W, H), maxDim = math.max(W, H);
    final calm = math.max(minDim * 0.36, fs * 3.1);

    // 1. Plasma ribbons.
    final armCount = reduce ? 3 : 5;
    canvas.saveLayer(null, Paint()
      ..blendMode = BlendMode.plus
      ..imageFilter = ui.ImageFilter.blur(sigmaX: 7 * math.max(u, 0.55), sigmaY: 7 * math.max(u, 0.55), tileMode: TileMode.decal));
    for (var arm = 0; arm < armCount; arm++) {
      final sgn = arm.isEven ? 1 : -1;
      final base = arm * (2 * math.pi / armCount) + t * (0.34 + 0.10 * sgn) * motion;
      final path = Path();
      const steps = 34;
      for (var k = 0; k <= steps; k++) {
        final f = k / steps;
        final radius = fs * 2.15 + math.pow(f, 1.28) * maxDim * 0.72;
        final angle = base + f * 2.1 * sgn;
        final x = center.dx + math.cos(angle) * radius * 1.20, y = center.dy + math.sin(angle) * radius * 0.62;
        if (k == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      final cols = switch (arm % 3) {
        0 => [hot.alpha(0).color, hot.mix(white, 0.25).alpha(0.20 * energy).color, violet.alpha(0.04).color],
        1 => [ice.alpha(0).color, ice.mix(white, 0.3).alpha(0.18 * energy).color, hot.alpha(0.04).color],
        _ => [violet.alpha(0).color, violet.mix(hot, 0.35).alpha(0.20 * energy).color, ice.alpha(0.03).color],
      };
      canvas.drawPath(
          path,
          _line(white.color, (2.2 + 3.4 * (arm % 2)) * math.max(u, 0.6))
            ..shader = ui.Gradient.linear(center, Offset(center.dx + math.cos(base) * maxDim, center.dy + math.sin(base) * maxDim * 0.6), cols, const [0, 0.5, 1]));
    }
    canvas.restore();

    // 2. Speed lines.
    final streakCount = reduce ? 20 : ((env.lowPower ? 44 : (env.fullScreen ? 92 : 68)) * detail).floor();
    final streaks = Path(), streaksHot = Path();
    for (var i = 0; i < streakCount; i++) {
      final (a, b, c) = hash3(i, 13, 91, env.seed);
      final ang = a * 2 * math.pi + t * (0.05 + 0.10 * b) * motion;
      final flow = _frac(b + t * (0.16 + 0.22 * c) * (0.55 + rush * 0.75) * motion);
      final rx = W * 0.5, ry = H * 0.52;
      final r0 = 0.48 + 0.30 * flow;
      final r1 = r0 + 0.035 + 0.09 * flow * (0.45 + rush * 0.75);
      final c0 = Offset(center.dx + math.cos(ang) * rx * r0, center.dy + math.sin(ang) * ry * r0);
      final c1 = Offset(center.dx + math.cos(ang) * rx * r1, center.dy + math.sin(ang) * ry * r1);
      if (!((c0.dx - center.dx).abs() > fs * 2.8 || (c0.dy - center.dy).abs() > fs * 1.6)) continue;
      (c > 0.55 ? streaksHot : streaks)
        ..moveTo(c0.dx, c0.dy)
        ..lineTo(c1.dx, c1.dy);
    }
    canvas.saveLayer(null, Paint()..blendMode = BlendMode.plus);
    canvas.drawPath(streaks, _line(ice.alpha(0.20 + 0.26 * math.min(pulse, 1.4)).color, math.max(0.55, 1.0 * u)));
    canvas.drawPath(streaksHot, _line(hot.mix(white, 0.35).alpha(0.22 + 0.34 * math.min(pulse, 1.4)).color, math.max(0.65, 1.25 * u)));
    canvas.restore();

    // 3. Crystalline debris.
    final shardCount = reduce ? 6 : (env.lowPower ? 12 : 20);
    for (var i = 0; i < shardCount; i++) {
      final (a, b, c) = hash3(i, 29, 53, env.seed);
      final cycle = _frac(b + t * (0.065 + 0.075 * a) * (0.55 + rush * 0.55) * motion);
      final ang = a * 2 * math.pi + cycle * (0.55 + 0.35 * c) + t * 0.04 * motion;
      final orbit = 0.48 + 0.56 * cycle;
      final px = center.dx + math.cos(ang) * W * 0.52 * orbit;
      final py = center.dy + math.sin(ang) * H * 0.50 * orbit;
      if (px <= -40 || px >= W + 40 || py <= -40 || py >= H + 40) continue;
      if ((Offset(px, py) - center).distance < calm * 0.92) continue;
      final sz = (fs * 0.09 + fs * 0.22 * c) * (0.45 + 0.95 * cycle);
      final rot = a * 6.283 + t * (0.55 + 0.8 * b) * motion;
      final shard = Path()
        ..moveTo(-sz * 1.15, 0)
        ..lineTo(-sz * 0.15, -sz * 0.62)
        ..lineTo(sz * 1.30, -sz * 0.08)
        ..lineTo(sz * 0.20, sz * 0.68)
        ..close();
      // CGAffineTransform(rotationAngle:).translatedBy(x:y:) translates in the rotated frame.
      final placed = shard.transform(Matrix4.rotationZ(rot).multiplied(Matrix4.translationValues(px, py, 0)).storage);
      final tint = i % 3 == 0 ? hot.mix(white, 0.25) : (i % 3 == 1 ? ice : violet.mix(white, 0.15));
      final alpha = clamp01(0.20 + 0.62 * cycle) * (0.55 + 0.45 * detail);
      canvas.drawPath(placed, Paint()..color = tint.alpha(alpha * 0.70).color);
      canvas.drawPath(placed, _line(white.mix(tint, 0.25).alpha(alpha * 0.85).color, math.max(0.5, 0.75 * u), cap: StrokeCap.butt));
      canvas.drawLine(Offset(px, py), Offset(px - math.cos(ang) * sz * 3.2, py - math.sin(ang) * sz * 2.0), _line(tint.alpha(alpha * 0.30).color, math.max(0.5, 0.85 * u)));
    }

    // 4. Lightning arcs.
    if (!reduce && pulse > 0.10) {
      final bs = 3.2 * math.max(u, 0.6);
      canvas.saveLayer(null, Paint()
        ..blendMode = BlendMode.plus
        ..imageFilter = ui.ImageFilter.blur(sigmaX: bs, sigmaY: bs, tileMode: TileMode.decal));
      for (var arc = 0; arc < 4; arc++) {
        final seed = arc * 97 + 11;
        final (a, b, c) = hash3(seed, 7, 43, env.seed);
        final topSide = arc.isEven;
        final startX = W * (topSide ? (0.02 + 0.22 * a) : (0.76 + 0.22 * a));
        final startY = topSide ? H * (0.08 + 0.20 * b) : H * (0.62 + 0.30 * b);
        final dirX = topSide ? 1.0 : -1.0;
        final bolt = Path()..moveTo(startX, startY);
        for (var k = 1; k <= 6; k++) {
          final f = k / 6;
          final jitter = (hash3(seed + k, 3, 19, env.seed).$1 - 0.5) * minDim * 0.085;
          bolt.lineTo(startX + dirX * minDim * 0.16 * f + jitter * 0.4, startY + (0.5 - c) * minDim * 0.18 * f + jitter);
        }
        canvas.drawPath(bolt, _line(ice.mix(white, 0.55).alpha(math.min(0.85, 0.42 * pulse)).color, (1.4 + 1.3 * b) * math.max(u, 0.6)));
        canvas.drawPath(bolt, _line(violet.alpha(math.min(0.65, 0.30 * pulse)).color, (3.4 + 2.0 * b) * math.max(u, 0.6)));
      }
      canvas.restore();
    }

    // 5. Chromatic fringes, flare beads and edge glitches.
    if (pulse > 0.02) {
      final rx = fs * 3.5 + pulse * fs * 0.34, ry = fs * 1.42 + pulse * fs * 0.16;
      final rot = math.sin(t * 0.31) * 0.12;
      final tints = [ice, hot, violet];
      for (var k = 0; k < 3; k++) {
        final off = (k - 1.0) * fs * 0.12 * math.min(pulse, 1.4);
        canvas.drawPath(_ellipseArc(Offset(center.dx + off, center.dy), rx, ry, -math.pi, math.pi, rot, 58),
            _line(tints[k].alpha((0.12 + 0.22 * math.min(pulse, 1.3)) * (0.7 + 0.15 * k)).color, math.max(0.55, 1.0 * u), join: StrokeJoin.miter));
      }
      final pm = math.min(pulse, 1.3);
      for (var i = 0; i < 7; i++) {
        final f = i / 6.0;
        final side = i.isEven ? 1.0 : -1.0;
        final dist = fs * (1.7 + 4.2 * f + 1.4 * pm);
        final bx = center.dx + side * dist;
        final r = fs * (0.045 + 0.075 * math.pow(f, 1.4)) * (0.65 + 0.55 * pm);
        final tint = i % 3 == 0 ? hot : (i % 3 == 1 ? ice : violet);
        final gcenter = Offset(bx, center.dy);
        canvas.drawCircle(Offset(bx, center.dy + math.sin(t * 0.6 + i) * fs * 0.1), r * 2.1,
            Paint()..shader = ui.Gradient.radial(gcenter, r * 2.1, [tint.alpha(0.34 * pm).color, _clear]));
        canvas.drawCircle(gcenter, r * 0.5, Paint()..color = white.mix(tint, 0.3).alpha(0.55 * pm).color);
      }
      for (var g = 0; g < 6; g++) {
        final (a, b, _) = hash3(g, 41, 63, env.seed);
        final appear = _frac(a + t * (0.70 + 0.5 * b));
        if (appear >= 0.30 * math.min(pulse, 1.4)) continue;
        final wBar = W * (0.045 + 0.11 * b);
        final yBar = H * (0.18 + 0.66 * hash3(g, 3, 17, env.seed).$1);
        final xBar = g.isEven ? 0.0 : W - wBar;
        final tint = g % 3 == 0 ? ice : (g % 3 == 1 ? hot : violet);
        canvas.drawRect(Rect.fromLTWH(xBar, yBar, wBar, math.max(1.2, 2.2 * u)),
            Paint()..shader = ui.Gradient.linear(Offset(xBar, yBar), Offset(xBar + wBar, yBar), [tint.alpha(0.34 * math.min(pulse, 1.4)).color, _clear]));
      }
    }
  }

  void _drawHUD(Canvas canvas, HyperspacePrepared p, _Camera cam, double t, MacEnv env, double W, double H, Offset center, double pulse, RGBA ice, RGBA hot,
      RGBA white) {
    final u = p.unit;
    final inset = math.max(14 * u, 12.0);
    final topY = inset + math.max(8 * u, 7.0);
    final hud = ice.mix(white, 0.22);
    final arm = math.max(12 * u, 10.0);
    final brackets = Path();
    for (final (sx, sy, x, y) in [(1.0, 1.0, inset, topY), (-1.0, 1.0, W - inset, topY), (1.0, -1.0, inset, H - inset), (-1.0, -1.0, W - inset, H - inset)]) {
      brackets
        ..moveTo(x + sx * arm, y)
        ..lineTo(x, y)
        ..lineTo(x, y + sy * arm * 0.72);
    }
    canvas.drawPath(brackets, _line(hud.alpha(0.30).color, math.max(0.7, 1.0 * u)));
    final ticks = Path();
    final tickGap = math.max(13 * u, 10.0);
    for (var k = -3; k <= 3; k++) {
      final len = (k == 0 ? 10.0 : 5.5) * math.max(u, 0.7);
      final y = center.dy + k * tickGap;
      ticks
        ..moveTo(inset, y)
        ..lineTo(inset + len, y)
        ..moveTo(W - inset, y)
        ..lineTo(W - inset - len, y);
    }
    canvas.drawPath(ticks, _line(hud.alpha(0.22).color, math.max(0.55, 0.8 * u)));
    final font = MacFont.system(math.max(8, 10.5 * u), weight: FontWeight.w600, mono: true);
    final progress = clamp01(t / math.max(p.duration, 1));
    final warp = 0.62 + 0.31 * math.min(1.0, 0.4 + pulse * 0.5);
    final jump = 'JUMP ${(progress * 100).floor().toString().padLeft(3, '0')}  //  WARP ${warp.toStringAsFixed(2)}c';
    MacText.draw(canvas, jump, font, hud.alpha(0.42).color, Offset(inset + arm + 10 * u, topY + 2 * u), anchor: MacAnchor.topLeading);
    final v = cam.roll;
    final vector = 'VECTOR ${v >= 0 ? '+' : '-'}${v.abs().toStringAsFixed(2)}';
    MacText.draw(canvas, vector, font, hud.alpha(0.32).color, Offset(W - inset - arm - 10 * u, topY + 2 * u), anchor: MacAnchor.topTrailing);
    final railW = math.min(W * 0.24, math.max(180 * u, 140.0));
    final railY = H - inset - 2 * u;
    final x0 = center.dx - railW / 2;
    canvas.drawLine(Offset(x0, railY), Offset(x0 + railW, railY), _line(hud.alpha(0.18).color, math.max(0.6, 0.9 * u)));
    canvas.drawLine(Offset(x0, railY), Offset(x0 + railW * progress, railY), _line(hot.mix(white, 0.35).alpha(0.70).color, math.max(0.8, 1.35 * u)));
    canvas.drawCircle(Offset(x0 + railW * progress, railY), 2.2 * u, Paint()..color = white.alpha(0.86).color);
  }
}
