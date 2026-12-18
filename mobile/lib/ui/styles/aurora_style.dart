import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/album_colors.dart';
import '../../core/models.dart';
import '../color_utils.dart';
import 'effect_stage.dart';
import 'fx_kit.dart';
import 'mac_kit.dart';

/// Aurora, ported from AuroraFX.swift: northern lights coloured by the album. Each curtain is a
/// folded sheet of rays seen from below, bunching and brightening in its folds, with a hot lower
/// hem; sung words swell the curtain above them. Stars, horizon haze and ice crystals fill the sky,
/// and the line sits beneath, each word filling with light as it is sung.
class AuroraStage extends StatelessWidget {
  const AuroraStage({super.key, required this.args});
  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) => MacStyleStage<EffectLayout>(style: const AuroraStyle(), args: args);
}

class AuroraStyle extends FxStyle {
  const AuroraStyle();

  @override
  String get id => 'aurora';

  @override
  List<EffectSpan> spans(List<ELine> lines) => EffectTiming.standard(lines, enter: 0.55, wordAfter: 1.4, exit: 0.7);

  @override
  double? get ambient => 120;

  @override
  FxOptions get options => const FxOptions(baseSize: 52, wrap: 0.72, lineSpacing: 1.3);

  static const _segFrac = [0.0, 0.07, 0.27, 0.56, 1.0];
  static const _segAlpha = [0.7, 0.42, 0.2, 0.09];
  static const _segLevel = [0.4, 0.68, 1.0];
  static const _curtains = [
    _Curtain(0.63, 0.12, 0.32, 10.5, 0.20, 3, 4.2),
    _Curtain(0.55, 0.17, 0.5, 7.5, 0.3, 2, 2.1),
    _Curtain(0.43, 0.36, 1.0, 6.0, 0.45, 1, 0),
  ];

  @override
  void paint(Canvas canvas, Size size, EffectLayout p, double t, MacEnv env) {
    final W = p.W, H = p.H, u = p.unit;
    const top = 0.0;
    final sky = H - top;
    final tm = env.reduceMotion ? 0.0 : t;
    final pal = _AuroraPalette(env.colors, env.album);
    final detail = env.reduceMotion ? 0.52 : (env.lowPower ? 0.74 : 1.0);
    final beatEnergy = EffectTiming.energy(p, t, decay: 0.72);
    final surge = 1 + 0.62 * math.min(beatEnergy, 1.7);
    final full = Offset.zero & size;

    if (env.fullScreen) {
      final night = pal.night;
      final horizon = night.mix(pal.lower, 0.12), midSky = night.mix(pal.upper, 0.10);
      canvas.drawRect(
          full,
          Paint()
            ..shader = ui.Gradient.linear(const Offset(0, top), Offset(0, H),
                [night.alpha(0.88).color, midSky.alpha(0.78).color, horizon.alpha(0.66).color, night.alpha(0.74).color], const [0, 0.45, 0.78, 1]));
    }
    _drawStars(canvas, p, top, sky, pal);
    _drawHorizonHaze(canvas, p, top, sky, tm, pal, detail, beatEnergy, full);
    _drawTwinkles(canvas, p, top, sky, tm, detail, beatEnergy, pal);

    final pulses = <(double, double, double)>[];
    final stage = p.onStage(t, enter: 0.55, exit: 0.7);
    for (final s in stage) {
      for (final w in s.line.words) {
        final age = t - w.start;
        if (age <= 0 || age >= 1.35) continue;
        final a = Attack.light(age, tau: 0.04) * math.exp(-age / 0.68) * smoothstep(1.35, 0.95, age);
        pulses.add((W / 2 + w.x + w.width / 2, a * 1.35, (120 + 560 * age) * u));
      }
    }
    final built = [for (final c in _curtains) _build(c, p, top, sky, tm, pulses, beatEnergy, detail)];

    // Diffuse sheet light and bloom.
    canvas.saveLayer(
        full,
        Paint()
          ..blendMode = BlendMode.plus
          ..imageFilter = ui.ImageFilter.blur(sigmaX: 10 * u, sigmaY: 10 * u));
    for (var ci = 0; ci < _curtains.length; ci++) {
      final c = _curtains[ci], b = built[ci];
      final cols = pal.segSets[ci % pal.segSets.length];
      canvas.drawPath(b.hem, Paint()..color = pal.hemColors[ci % 3].alpha(math.min(1, 0.65 * surge * c.gain * pal.gain)).color);
      const sheetA = [0.28, 0.16, 0.09];
      for (var k = 0; k < b.sheet.length; k++) {
        canvas.drawPath(b.sheet[k], Paint()..color = cols[math.min(k + 1, cols.length - 1)].alpha(math.min(1, sheetA[k] * surge * c.gain * pal.gain)).color);
      }
    }
    canvas.restore();
    // Crisp rays and hems.
    canvas.saveLayer(full, Paint()..blendMode = BlendMode.plus);
    for (var ci = 0; ci < _curtains.length; ci++) {
      final c = _curtains[ci], b = built[ci];
      final cols = pal.segSets[ci % pal.segSets.length];
      final k = surge * c.gain * pal.gain;
      for (var seg = 0; seg < 4; seg++) {
        for (var lv = 0; lv < 3; lv++) {
          canvas.drawPath(b.rays[seg * 3 + lv], Paint()..color = cols[seg].alpha(math.min(1, _segAlpha[seg] * _segLevel[lv] * k)).color);
        }
      }
      canvas.drawPath(b.fringe, Paint()..color = pal.fringeColors[ci % 3].alpha(math.min(1, 0.24 * k)).color);
      canvas.drawPath(b.hem, Paint()..color = pal.hemColors[ci % 3].alpha(math.min(1, 0.72 * k)).color);
      canvas.drawPath(b.filaments, macStroke(cols[0].alpha(math.min(1, 0.15 * k)).color, math.max(0.55, 0.8 * u), cap: StrokeCap.round));
    }
    canvas.restore();

    // Beat surge ripples.
    if (beatEnergy > 0.02) {
      canvas.saveLayer(
          full,
          Paint()
            ..blendMode = BlendMode.plus
            ..imageFilter = ui.ImageFilter.blur(sigmaX: 14 * u, sigmaY: 14 * u));
      for (var ci = 0; ci < _curtains.length; ci++) {
        canvas.drawPath(built[ci].hem, Paint()..color = pal.hemColors[ci % 3].alpha(0.17 * math.min(beatEnergy, 1.7) * _curtains[ci].gain).color);
      }
      for (var k = 0; k < 3; k++) {
        final cols = pal.segSets[k % pal.segSets.length];
        final yBase = top + sky * (0.56 + 0.06 * k);
        final wave = Path();
        for (var step = 0; step <= 40; step++) {
          final x = W * step / 40;
          final yy = yBase + math.sin(step * 0.34 + t * (1.7 + 0.4 * k) + k * 1.9) * sky * (0.035 + 0.02 * math.min(beatEnergy, 1.5));
          if (step == 0) {
            wave.moveTo(x, yy);
          } else {
            wave.lineTo(x, yy);
          }
        }
        canvas.drawPath(wave, macStroke(cols[2].alpha(0.12 * math.min(beatEnergy, 1.7)).color, (2.2 + 2.0 * k) * u, cap: StrokeCap.round));
      }
      canvas.restore();
    }

    final cy = p.centreY(0.72);
    canvas.drawOval(
        Rect.fromLTWH(W * 0.10, cy - p.lineHeight * 1.05, W * 0.80, p.lineHeight * 2.10),
        Paint()
          ..color = pal.night.mix(const RGBA(0, 0, 0), 0.35).alpha(0.34).color
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 26 * u));
    {
      canvas.saveLayer(
          full,
          Paint()
            ..blendMode = BlendMode.plus
            ..imageFilter = ui.ImageFilter.blur(sigmaX: 26 * u, sigmaY: 26 * u));
      final veil = Rect.fromLTWH(W * 0.08, cy - p.lineHeight * 1.35, W * 0.84, p.lineHeight * 2.7);
      canvas.drawOval(
          veil,
          Paint()
            ..shader = ui.Gradient.radial(Offset(W / 2, cy), W * (0.46 + 0.05 * math.min(beatEnergy, 1.5)), [
              pal.glow.alpha(0.12 + 0.16 * beatEnergy).color,
              pal.lower.alpha(0.05 + 0.04 * beatEnergy).color,
              pal.upper.alpha(0.02 * beatEnergy).color,
              pal.glow.alpha(0).color,
            ], const [0, 1 / 3, 2 / 3, 1]));
      canvas.restore();
    }

    _drawIce(canvas, p, top, sky, tm, detail, pal, false);
    final glows = <(EWord, Offset, double, double)>[];
    final fs = p.fontSize;
    for (final s in stage) {
      final alpha = s.presence;
      if (alpha <= 0.002) continue;
      final rise = s.shift(p.lineHeight * 0.95);
      for (final w in s.line.words) {
        var o = p.origin(s.line, w, W / 2, cy);
        o = Offset(o.dx, o.dy + rise);
        final age = t - w.start;
        final on = Attack.light(age);
        final feather = math.max(4.0, 9 * u);
        final edge = o.dx + w.width * w.progress(t) + feather * on;
        p.drawWord(canvas, w.text, o.translate(0, fs * 0.045), _q(Color.fromRGBO(0, 0, 0, 0.58 * alpha)));
        final unlit = env.colors.secondary.mix(env.colors.text, 0.62).alpha(alpha);
        final litC = env.colors.text.mix(const RGBA(1, 1, 1), 0.18).alpha(alpha);
        final done = edge - feather >= o.dx + w.width + 1;
        if (!done) p.drawWord(canvas, w.text, o, _q(unlit.color));
        if (on > 0) {
          if (done) {
            p.drawWord(canvas, w.text, o, _q(litC.color));
          } else {
            final bounds = Rect.fromLTRB(o.dx - feather * 2, o.dy - fs * 2, o.dx + w.width + feather * 3, o.dy + fs * 2);
            canvas.saveLayer(bounds, Paint());
            p.drawWord(canvas, w.text, o, _q(litC.color));
            canvas.drawRect(
                bounds,
                Paint()
                  ..blendMode = BlendMode.dstIn
                  ..shader = ui.Gradient.linear(Offset(edge - feather, 0), Offset(edge + feather, 0), const [Color(0xFFFFFFFF), Color(0x00FFFFFF)]));
            canvas.restore();
          }
          final rim = Paint()
            ..style = PaintingStyle.stroke
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = math.max(0.7, (1.05 + 0.35 * math.min(beatEnergy, 1.5)) * u)
            ..color = _q(pal.hot.alpha(math.min(1, (0.22 + 0.22 * math.min(beatEnergy, 1.5)) * on * alpha)).color);
          MacText.drawWith(canvas, w.text, p.font, rim, 'au|${rim.color.toARGB32()}|${rim.strokeWidth.toStringAsFixed(2)}', o, anchor: MacAnchor.leading);
          final g = on * (0.22 + 0.78 * math.exp(-age / 0.5)) * alpha * (0.9 + 0.25 * math.min(beatEnergy, 1.5));
          if (g > 0.01) glows.add((w, o, edge, g));
        }
      }
    }
    if (glows.isNotEmpty) {
      canvas.saveLayer(full, Paint()..blendMode = BlendMode.plus);
      for (final (w, o, edge, g) in glows) {
        canvas.save();
        canvas.clipRect(Rect.fromLTRB(o.dx - 50, -1e5, edge, 1e5));
        final c = _q(pal.glow.mix(pal.hot, 0.25 + 0.25 * math.min(beatEnergy, 1.5)).alpha(math.min(1, 0.5 * g * surge)).color);
        final paint = Paint()
          ..color = c
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, fs * 0.22);
        MacText.drawWith(canvas, w.text, p.font, paint, 'aug|${c.toARGB32()}', o, anchor: MacAnchor.leading);
        canvas.restore();
      }
      canvas.restore();
    }
    _drawIce(canvas, p, top, sky, tm, detail, pal, true);
  }

  static Color _q(Color c) => c.withValues(alpha: (c.a * 64).roundToDouble() / 64);

  static void _drawHorizonHaze(Canvas canvas, EffectLayout p, double top, double sky, double t, _AuroraPalette pal, double detail, double energy, Rect full) {
    final surge = 1 + 0.55 * math.min(energy, 1.6);
    final W = p.W, u = p.unit;
    final y = top + sky * 0.66;
    canvas.saveLayer(
        full,
        Paint()
          ..blendMode = BlendMode.plus
          ..imageFilter = ui.ImageFilter.blur(sigmaX: 24 * u, sigmaY: 24 * u));
    canvas.drawRect(
        Rect.fromLTWH(-W * 0.1, y, W * 1.2, sky * 0.24),
        Paint()
          ..shader = ui.Gradient.linear(Offset(0, y), Offset(0, y + sky * 0.24), [
            pal.lower.alpha(0).color,
            pal.lower.alpha(math.min(1, 0.14 * surge * detail)).color,
            pal.upper.alpha(math.min(1, 0.07 * surge * detail)).color,
            pal.lower.alpha(0).color,
          ], const [0, 0.42, 0.72, 1]));
    canvas.restore();
    final breathe = 0.5 + 0.5 * math.sin(t * 0.09 + 1.7);
    canvas.drawOval(
        Rect.fromLTWH(W * 0.12, y - sky * 0.04, W * 0.76, sky * 0.14),
        Paint()
          ..blendMode = BlendMode.plus
          ..color = pal.glow.alpha((0.025 + 0.025 * breathe) * surge * detail).color
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 42 * u));
  }

  static void _drawTwinkles(Canvas canvas, EffectLayout p, double top, double sky, double t, double detail, double energy, _AuroraPalette pal) {
    final W = p.W, u = p.unit;
    final count = ((p.W > 900 ? 26 : 16) * detail).floor();
    for (var i = 0; i < count; i++) {
      final (a, b, c) = hash3(i, 8, 41, p.seed);
      final x = a * W, y = top + sky * (0.08 + 0.52 * b);
      final phase = t * (0.35 + 0.55 * c) + a * 6.283 + b * 3.1;
      final tw = math.pow(math.max(0.0, math.sin(phase)), 7).toDouble();
      if (tw <= 0.015) continue;
      final r = (0.55 + 1.15 * c * c) * u;
      final cool = const RGBA(0.82, 0.90, 1).mix(pal.hot, 0.32);
      final warm = const RGBA(1, 0.92, 0.82).mix(pal.upper, 0.30);
      final col = (b < 0.55 ? cool : warm).alpha(math.min(1, 0.55 * tw * detail * (1 + 0.45 * math.min(energy, 1.5))));
      canvas.drawCircle(Offset(x, y), r, Paint()
        ..blendMode = BlendMode.plus
        ..color = col.color);
      if (tw > 0.55) {
        final arm = r * 4.2;
        final glint = Path()
          ..moveTo(x - arm, y)
          ..lineTo(x + arm, y)
          ..moveTo(x, y - arm)
          ..lineTo(x, y + arm);
        canvas.drawPath(glint, macStroke(col.alpha(0.35 * tw).color, math.max(0.45, 0.6 * u), cap: StrokeCap.round)..blendMode = BlendMode.plus);
      }
    }
  }

  static void _drawIce(Canvas canvas, EffectLayout p, double top, double sky, double t, double detail, _AuroraPalette pal, bool foreground) {
    final W = p.W, u = p.unit;
    final count = ((foreground ? 26 : 44) * detail).floor();
    if (count <= 0 || sky <= 1) return;
    for (var i = 0; i < count; i++) {
      final (a, b, c) = hash3(i, foreground ? 9 : 4, 23, p.seed);
      final speed = (foreground ? 0.020 : 0.010) + 0.014 * c;
      final drift = (foreground ? 12 : 7) * u * (0.4 + c);
      var x = a * W + math.sin(t * (0.10 + 0.08 * b) + c * 6.283) * drift + t * 5 * u * (0.2 + c);
      x = x % W;
      var y = top + (b * sky + t * speed * sky) % sky;
      if (y < top) y += sky;
      final r = (foreground ? 0.75 : 0.45) * (0.55 + 1.5 * c * c) * u;
      final alpha = (foreground ? 0.26 : 0.14) * (0.45 + 0.55 * a) * detail;
      final col = const RGBA(0.78, 0.90, 1.0).mix(pal.lower, 0.34).alpha(alpha);
      canvas.drawCircle(Offset(x, y), r, Paint()
        ..blendMode = BlendMode.plus
        ..color = col.color);
      if (foreground && c > 0.72) {
        final halo = r * 4.5;
        canvas.drawCircle(
            Offset(x, y),
            halo,
            Paint()
              ..blendMode = BlendMode.plus
              ..shader = ui.Gradient.radial(Offset(x, y), halo, [col.alpha(0.10).color, col.alpha(0).color]));
      }
    }
  }

  static void _drawStars(Canvas canvas, EffectLayout p, double top, double sky, _AuroraPalette pal) {
    final W = p.W, u = p.unit;
    final faint = List.generate(4, (_) => Path());
    final bright = <(Offset, double, RGBA)>[];
    final count = math.min(220.0, math.max(40.0, W * sky / 5200)).floor();
    for (var i = 0; i < count; i++) {
      final (a, b, c) = hash3(i, 3, 71, p.seed);
      final (m, tint, _) = hash3(i, 5, 13, p.seed);
      final y = top + sky * 0.64 * b;
      final fade = 1 - smoothstep(0.35, 0.64, b);
      final mag = m * m * m;
      final r = math.max(0.45, (0.5 + 1.25 * mag) * u);
      final x = a * W;
      if (mag > 0.55 && c > 0.4) {
        final cool = const RGBA(0.82, 0.88, 1).mix(pal.hot, 0.34);
        final warm = const RGBA(1, 0.93, 0.82).mix(pal.upper, 0.32);
        bright.add((Offset(x, y), r, (tint < 0.5 ? cool : warm).alpha(fade)));
      } else {
        final lv = math.min(3, ((mag * 0.6 + c * 0.4) * 4 * fade).floor());
        faint[lv].addOval(Rect.fromCircle(center: Offset(x, y), radius: r));
      }
    }
    for (var lv = 0; lv < 4; lv++) {
      canvas.drawPath(faint[lv], Paint()..color = const RGBA(0.9, 0.93, 1).alpha(0.22 + 0.17 * lv).color);
    }
    for (final (c, r, col) in bright) {
      final halo = r * 3.2;
      canvas.drawCircle(c, halo, Paint()..shader = ui.Gradient.radial(c, halo, [col.alpha(0.22).color, col.alpha(0).color]));
      canvas.drawCircle(c, r, Paint()..color = col.alpha(0.95).color);
    }
  }

  static _Built _build(_Curtain c, EffectLayout p, double top, double sky, double t, List<(double, double, double)> pulses, double beatEnergy,
      double detail) {
    final W = p.W, u = p.unit;
    final y0 = top + sky * c.hem;
    final h0 = sky * c.height;
    final ds = math.max(c.spacing * u / math.max(detail, 0.5), 1.1);
    final seed = p.seed + c.salt * 0x9E3779B9;
    const modes = [(0.042, 0.62, 0.012), (0.0115, 0.24, -0.03), (0.0017, 0.09, 0.055)];
    final rays = List.generate(12, (_) => Path());
    final hemTop = <Offset>[], hemBottom = <Offset>[], fringe = <Offset>[], fringeBottom = <Offset>[], base = <Offset>[];
    final tops = [<Offset>[], <Offset>[], <Offset>[]];
    final filaments = Path();
    final s0 = -0.1 * W;
    final n = math.min((1.2 * W / ds).floor(), 2400);
    for (var i = 0; i < n; i++) {
      final (j1, r2, r3) = hash3(i, c.salt, 31, p.seed);
      final (r4, r5, _) = hash3(i, c.salt, 37, p.seed);
      final s = s0 + (i + 0.85 * (j1 - 0.5)) * ds;
      var x = s, yh = y0;
      for (var k = 0; k < modes.length; k++) {
        final m = modes[k];
        final kappa = 2 * math.pi / (m.$2 * W);
        final th = kappa * (s - m.$3 * W * t) + c.phase * (k + 1) + c.salt * 1.3;
        x += m.$1 * W * math.sin(th);
        yh -= m.$1 * W * c.rho * math.cos(th);
      }
      final sx = s / W - 0.5;
      yh += sky * 0.06 * sx * sx * 4 + 5 * u * math.sin(s / W * 7.1 + t * 0.23 + c.phase);
      final patch = smoothstep(0.12, 0.88, valueNoise(s / W * 3.4 - t * 0.045 + c.salt * 7.7, seed));
      final flick = valueNoise(t * (0.32 + 0.3 * r5) + i * 17.31, seed + 99);
      var swell = 0.0;
      for (final q in pulses) {
        final d = (x - q.$1) / q.$3;
        swell += q.$2 * math.exp(-d * d);
      }
      final beatWave = 0.5 + 0.5 * math.sin(s / W * 9.0 - t * 2.6 + c.salt * 1.4);
      final env = 0.18 + 0.82 * patch;
      final bright = env * (0.45 + 0.85 * flick * flick) * (1 + 1.65 * swell + 0.78 * beatEnergy * (0.55 + 0.65 * beatWave));
      final persp = (1 + 1.6 * (y0 - yh) / sky).clamp(0.6, 1.5);
      final h = h0 * (0.42 + 0.78 * r2) * persp * (0.75 + 0.25 * env) * (1 + 0.38 * swell + 0.42 * beatEnergy * (0.55 + 0.65 * beatWave));
      final w = (1.6 + 5.5 * r3 * r3) * u * math.min(bright, 2.2) * (1 + 0.35 * math.min(beatEnergy, 1.5));
      final hb = h0 * persp * (0.35 + 0.65 * env) * (1 + 0.3 * swell + 0.22 * beatEnergy);
      base.add(Offset(x, yh + 0.5 * u));
      const fr = [0.12, 0.38, 0.8];
      for (var k = 0; k < 3; k++) {
        tops[k].add(Offset(x, yh - hb * fr[k] * (0.6 + 0.4 * math.min(bright, 1.4))));
      }
      final bb = math.min(bright, 1.6);
      final th = (0.15 + 1.4 * bb * bb) * u;
      hemTop.add(Offset(x, yh - th));
      hemBottom.add(Offset(x, yh + 0.4 * u));
      fringe.add(Offset(x, yh + 0.4 * u));
      fringeBottom.add(Offset(x, yh + (0.4 + 2.6 * math.min(bright, 1.4)) * u));
      if (w <= 0.12) continue;
      final lean = -(x - W / 2) / W * 0.10;
      final lv = r4 < 0.45 ? 0 : (r4 < 0.85 ? 1 : 2);
      for (var seg = 0; seg < 4; seg++) {
        final ya = yh - h * _segFrac[seg], yb = yh - h * _segFrac[seg + 1];
        final xa = x + lean * h * _segFrac[seg], xb = x + lean * h * _segFrac[seg + 1];
        final wb = seg == 3 ? w * 0.15 : w;
        rays[seg * 3 + lv].addPolygon([Offset(xa - w / 2, ya), Offset(xb - wb / 2, yb), Offset(xb + wb / 2, yb), Offset(xa + w / 2, ya)], true);
      }
      if (i.isEven) {
        final fx = x + lean * h * 0.30;
        filaments
          ..moveTo(fx, yh - 0.4 * u)
          ..lineTo(fx + lean * h * 0.58, yh - h * 0.94);
      }
    }
    Path poly(List<Offset> a, List<Offset> b) => Path()..addPolygon([...a, ...b.reversed], true);
    return _Built(rays, poly(hemTop, hemBottom), poly(fringe, fringeBottom), [for (final tp in tops) poly(tp, base)], filaments);
  }
}

class _Curtain {
  const _Curtain(this.hem, this.height, this.gain, this.spacing, this.rho, this.salt, this.phase);
  final double hem, height, gain, spacing, rho;
  final int salt;
  final double phase;
}

class _Built {
  _Built(this.rays, this.hem, this.fringe, this.sheet, this.filaments);
  final List<Path> rays;
  final Path hem, fringe;
  final List<Path> sheet;
  final Path filaments;
}

double _wrap(double h) => h - h.floorToDouble();

double _hueDelta(double a, double b) {
  var d = _wrap(b - a);
  if (d > 0.5) d -= 1;
  return d;
}

double _hueLerp(double a, double b, double f) {
  final short = _hueDelta(a, b);
  final long = short > 0 ? short - 1 : short + 1;
  bool crossesOlive(double d) {
    for (var k = 1; k < 20; k++) {
      final x = _wrap(a + d * k / 20);
      if (x > 0.12 && x < 0.24) return true;
    }
    return false;
  }

  final d = crossesOlive(short) && !crossesOlive(long) ? long : short;
  return _wrap(a + d * f);
}

(double, double, double) _hsvOf(RGBA c) {
  final mx = math.max(c.r, math.max(c.g, c.b)), mn = math.min(c.r, math.min(c.g, c.b)), d = mx - mn;
  var h = 0.0;
  if (d > 0) {
    if (mx == c.r) {
      h = (c.g - c.b) / d;
    } else if (mx == c.g) {
      h = (c.b - c.r) / d + 2;
    } else {
      h = (c.r - c.g) / d + 4;
    }
    h /= 6;
    if (h < 0) h += 1;
  }
  return (h, mx == 0 ? 0 : d / mx, mx);
}

class _AuroraPalette {
  factory _AuroraPalette(LyricColors colors, AlbumBackground? background) {
    final highlight = RGBA(colors.highlight.r, colors.highlight.g, colors.highlight.b, 1);
    final secondary = RGBA(colors.secondary.r, colors.secondary.g, colors.secondary.b, 1);
    final bgLight = background == null ? null : RGBA(background.light.r, background.light.g, background.light.b, 1);
    final bgSurface = background == null ? null : RGBA(background.surface.r, background.surface.g, background.surface.b, 1);
    final shadow = background == null ? const RGBA(0.02, 0.03, 0.07) : RGBA(background.shadow.r, background.shadow.g, background.shadow.b, 1);
    final hsvH = _hsvOf(highlight), hsvS = _hsvOf(secondary);
    final bgHsv = [for (final c in [bgLight, bgSurface]) if (c != null) _hsvOf(c)];
    var primaryHue = hsvH.$1, primarySat = hsvH.$2;
    if (primarySat < 0.12) {
      final pick = bgHsv.where((x) => x.$2 >= 0.12).firstOrNull;
      if (pick != null) {
        primaryHue = pick.$1;
        primarySat = pick.$2;
      } else if (hsvS.$2 >= 0.12) {
        primaryHue = hsvS.$1;
        primarySat = hsvS.$2;
      } else {
        primaryHue = 0.58;
        primarySat = 0.12;
      }
    }
    final colorful = primarySat >= 0.22 || hsvS.$2 >= 0.22 || bgHsv.any((x) => x.$2 >= 0.22);
    final lowerSat = colorful ? primarySat.clamp(0.62, 0.94) : 0.12;
    double? companionHue;
    var companionBaseSat = 0.0, bestScore = -1.0;
    for (final cand in [hsvS, ...bgHsv]) {
      final diff = _hueDelta(primaryHue, cand.$1).abs();
      final score = cand.$2 * (0.55 + 0.75 * diff) + 0.10 * cand.$3 + (diff > 0.04 ? 0.08 : 0);
      if (cand.$2 >= 0.10 && score > bestScore) {
        bestScore = score;
        companionHue = cand.$1;
        companionBaseSat = cand.$2;
      }
    }
    if (companionHue == null) {
      final shift = primaryHue < 0.5 ? 0.14 : -0.14;
      companionHue = _hueLerp(primaryHue, _wrap(primaryHue + shift), 1.0);
      companionBaseSat = colorful ? math.max(primarySat * 0.82, 0.58) : 0.08;
    }
    final cHue = companionHue;
    final companionSat = colorful ? companionBaseSat.clamp(0.58, 0.90) : 0.10;
    final lowerC = rgbaHsv(primaryHue, lowerSat, 1.0);
    final upperC = rgbaHsv(cHue, companionSat, 0.95);
    final hotC = lowerC.mix(const RGBA(1, 1, 1), 0.42);
    final fringeC = rgbaHsv(cHue, (companionSat * 0.95).clamp(0.42, 0.90), 0.92);
    final glowC = lowerC.mix(upperC, 0.30).mix(const RGBA(1, 1, 1), 0.22);
    final mid = rgbaHsv(_hueLerp(primaryHue, cHue, 0.50), (lowerSat + companionSat) * 0.5, 0.97);
    final whiteHot = const RGBA(1, 0.98, 1.0).mix(hotC, 0.20);
    final segC = [hotC, lowerC, lowerC.mix(mid, 0.55), mid.mix(upperC, 0.58)];
    final sets = [
      [whiteHot, upperC.mix(lowerC, 0.35), rgbaHsv(cHue, math.min(companionSat + 0.06, 1), 0.82), upperC.mix(whiteHot, 0.25)],
      [whiteHot, lowerC.mix(const RGBA(1, 1, 1), 0.08), lowerC.mix(upperC, 0.42), upperC.mix(lowerC, 0.25)],
      segC,
    ];
    final hems = [upperC.mix(whiteHot, 0.25), lowerC.mix(upperC, 0.45), lowerC.mix(whiteHot, 0.20)];
    final fringes = [upperC, upperC.mix(lowerC, 0.35), upperC.mix(whiteHot, 0.18)];
    final base = shadow.mix(const RGBA(0.004, 0.006, 0.012), 0.55);
    final tint = rgbaHsv(cHue, 0.55, 0.10);
    var sky = base.mix(tint, 0.42);
    if (sky.luminance > 0.10) sky = sky.mix(const RGBA(0.004, 0.006, 0.012), 0.55);
    final gain = math.pow(0.62 / math.max(lowerC.luminance, 0.12), 0.5).toDouble().clamp(0.8, 1.5);
    return _AuroraPalette._(lowerC, hotC, upperC, fringeC, glowC, sky, sets, hems, fringes, gain);
  }
  const _AuroraPalette._(this.lower, this.hot, this.upper, this.fringe, this.glow, this.night, this.segSets, this.hemColors, this.fringeColors, this.gain);
  final RGBA lower, hot, upper, fringe, glow, night;
  final List<List<RGBA>> segSets;
  final List<RGBA> hemColors, fringeColors;
  final double gain;
}
