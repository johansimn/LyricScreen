import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../color_utils.dart';
import 'fx_kit.dart';
import 'mac_kit.dart';

/// Halo, ported from HaloFX.swift: a living ribbon of light around every word. On the frame a word
/// is sung a comet draws a ribbon around it in step with the voice, a thinner counter-ribbon turns
/// the other way, a colour wash breathes behind the line and a ripple leaves each word at onset.
class HaloStyle extends FxStyle {
  const HaloStyle();

  @override
  String get id => 'halo';

  @override
  List<EffectSpan> spans(List<ELine> lines) => EffectTiming.standard(lines, enter: enter, wordAfter: 0.85, exit: exit);

  @override
  double? get ambient => 120;

  @override
  FxOptions get options => const FxOptions(baseSize: 54, wrap: 0.66, lineSpacing: 1.68);

  static const enter = 0.55, exit = 0.75, spinRate = 0.55;

  static double _show(OnStage s) => LineHandoff.show(s.appear, s.leave);

  @override
  void paint(Canvas canvas, Size size, EffectLayout p, double t, MacEnv env) {
    final fs = p.fontSize;
    final cy = p.centreY();
    final stage = p.onStage(t, enter: enter, exit: exit);
    if (stage.isEmpty) return;
    final pal = _Palette(env.colors.highlight);
    final motion = env.reduceMotion ? 0.0 : 1.0;
    final full = Offset.zero & size;

    // 1. The colour wash.
    for (final s in stage) {
      final dy = s.shift(p.lineHeight * 0.9);
      final op = 0.58 * _show(s);
      if (op > 0.002) {
        canvas.save();
        canvas.translate(p.W / 2, cy + dy);
        canvas.scale(1.9, 0.82);
        final R = fs * 4.3;
        canvas.drawCircle(
          Offset.zero,
          R,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.radial(Offset.zero, R, [
              pal.accent.alpha(0.21 * op).color,
              pal.pink.alpha(0.11 * op).color,
              pal.blue.alpha(0.05 * op).color,
              pal.blue.alpha(0).color,
            ], const [0, 0.4, 0.68, 1]),
        );
        canvas.restore();
      }
      for (final w in s.line.words) {
        final age = t - w.start;
        if (age < 0 || age >= w.end - w.start + 0.9) continue;
        final o = p.origin(s.line, w, p.W / 2, cy);
        final k = Attack.light(age, tau: 0.03) * (0.55 + 0.45 * math.exp(-age / 0.5)) * _show(s);
        if (k <= 0.01) continue;
        final gx0 = w.letters.isEmpty ? 0.0 : w.letters.first.x0;
        final gx1 = w.letters.isEmpty ? w.width : w.letters.last.x1;
        final c = Offset(o.dx + (gx0 + gx1) / 2, o.dy + dy);
        final rr = fs * 2.0;
        canvas.drawCircle(
          c,
          rr,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.radial(c, rr, [
              pal.accent.mix(pal.pink, 0.35).alpha(0.22 * k).color,
              pal.violet.alpha(0.08 * k).color,
              pal.blue.alpha(0).color,
            ], const [0, 0.5, 1]),
        );
      }
    }

    // 2. Every ribbon on stage.
    final rings = <_Ring>[];
    for (final s in stage) {
      final pres = _show(s);
      if (pres <= 0.002) continue;
      final dy = s.shift(p.lineHeight * 0.9);
      for (var wi = 0; wi < s.line.words.length; wi++) {
        final w = s.line.words[wi];
        final age = t - w.start;
        if (age < 0) continue;
        final dur = math.max(w.end - w.start, 0.1);
        final gx0 = w.letters.isEmpty ? 0.0 : w.letters.first.x0;
        final gx1 = w.letters.isEmpty ? w.width : w.letters.last.x1;
        final seg = math.max(gx1 - gx0, 1.0);
        final o = p.origin(s.line, w, p.W / 2, cy);
        final center = Offset(o.dx + (gx0 + gx1) / 2, o.dy + dy + fs * 0.01);
        final (h1, h2, h3) = hash3(s.line.index, wi, 41, p.seed);
        final settle = 1 - 0.56 * smoothstep(w.end + 0.15, w.end + 1.05, t);
        final fresh = 0.72 + 0.28 * math.exp(-math.max(age - dur, 0) / 0.55);
        final rx = math.max(seg / 2 + fs * 0.36, fs * 0.62) * (0.98 + 0.05 * h3);
        final ry = fs * (0.56 + 0.06 * h2);
        final tilt = (h1 - 0.5) * 0.34;
        final start = math.pi + (h3 - 0.5) * 0.6 + s.line.index * 0.7;
        final spin = motion * (t - w.start) * spinRate * (0.76 + 0.36 * h3);
        final eased = Ease.inOutCubic(w.progress(t));
        final headK = Attack.light(age, tau: 0.02) * pres * (0.55 * settle + 0.45 * fresh);
        rings.add(_Ring(center, rx, ry, tilt, start + spin, eased, math.max(1.3, fs * 0.07) * fresh, pres * settle, headK));
        final a2 = pres * Attack.light(age, tau: 0.14) * 0.56 * settle;
        if (a2 > 0.004) {
          final spin2 = -motion * (t - w.start) * spinRate * (0.55 + 0.3 * h1) + 1.3 * h2;
          rings.add(_Ring(center, rx * 1.09 + fs * 0.04, ry * 1.16 + fs * 0.03, -tilt * 0.9 + (h2 - 0.5) * 0.16, start + 2.2 + spin2, 1,
              math.max(0.8, fs * 0.033), a2, 0));
        }
        if (age < 0.75) {
          final e = Ease.outCubic(age / 0.75);
          final ra = pres * Attack.light(age, tau: 0.02) * (1 - smoothstep(0, 0.75, age)) * 0.5;
          if (ra > 0.004) {
            rings.add(_Ring(center, rx * (1 + 0.42 * e), ry * (1 + 0.52 * e), tilt * 0.6, start, 1, math.max(0.8, fs * 0.03), ra, 0));
          }
        }
      }
    }

    // 3. The ribbons' diffuse glow (one additive blurred layer), then the crisp ribbons.
    if (rings.isNotEmpty) {
      final sigma = fs * 0.24;
      canvas.saveLayer(
          full,
          Paint()
            ..blendMode = BlendMode.plus
            ..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma));
      for (final r in rings) {
        _paintRing(canvas, r, pal, glow: true);
      }
      canvas.restore();
      canvas.saveLayer(full, Paint()..blendMode = BlendMode.plus);
      for (final r in rings) {
        _paintRing(canvas, r, pal, glow: false);
      }
      canvas.restore();
    }

    // 4. Text: quiet until sung, then lit letter by letter with a short white-hot flash.
    final unlit = env.colors.secondary.mix(env.colors.text, 0.14).alpha(0.95);
    final lit = env.colors.text.mix(pal.hot, 0.14);
    final touch = <(FxLetter, Offset)>[];
    final flash = <(FxLetter, Offset)>[];
    for (final s in stage) {
      final a = _show(s);
      if (a <= 0.002) continue;
      final dy = s.shift(p.lineHeight * 0.9);
      for (final w in s.line.words) {
        var o = p.origin(s.line, w, p.W / 2, cy);
        o = Offset(o.dx, o.dy + dy);
        final dur = math.max(w.end - w.start, 0.1);
        final span = math.max(w.letters.isEmpty ? w.width : w.letters.last.x1, 1.0);
        for (final letter in w.letters) {
          final at = w.start + 0.94 * dur * clamp01(letter.x0 / span);
          final age = t - at;
          final l = Attack.light(age, tau: 0.028);
          final fl = age > 0 ? l * math.exp(-age / 0.32) : 0.0;
          final col = unlit.mix(lit, l).mix(pal.hot, 0.28 * fl);
          p.drawLetter(canvas, letter, o, _q(col.alpha(a).color));
          if (l * a > 0.05) touch.add((letter, o));
          if (fl * a > 0.16) flash.add((letter, o));
        }
      }
    }
    void glowLayer(List<(FxLetter, Offset)> letters, double radius, Color color) {
      if (letters.isEmpty) return;
      canvas.saveLayer(full, Paint()..blendMode = BlendMode.plus);
      final paint = Paint()
        ..color = color
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius);
      for (final (l, o) in letters) {
        MacText.drawWith(canvas, l.text, p.font, paint, 'halo${radius.toStringAsFixed(1)}|${color.toARGB32()}', Offset(o.dx + l.x0, o.dy),
            anchor: MacAnchor.leading);
      }
      canvas.restore();
    }

    glowLayer(touch, fs * 0.2, pal.accent.mix(pal.hot, 0.5).alpha(0.18).color);
    glowLayer(flash, fs * 0.42, pal.pink.mix(pal.hot, 0.35).alpha(0.28).color);
  }

  static Color _q(Color c) => c.withValues(alpha: (c.a * 64).roundToDouble() / 64);

  static void _paintRing(Canvas canvas, _Ring ring, _Palette pal, {required bool glow}) {
    final a = clamp01(ring.alpha * (glow ? 0.62 : 1));
    if (a <= 0.003) return;
    final path = _arc(ring.rx, ring.ry, ring.start, ring.sweep);
    if (path == null) return;
    canvas.save();
    canvas.translate(ring.center.dx, ring.center.dy);
    canvas.rotate(ring.tilt);
    final colors = [for (final c in pal.stops) c.alpha(a).color];
    final stops = [for (var i = 0; i < colors.length; i++) i / (colors.length - 1)];
    canvas.drawPath(
      path,
      macStroke(const Color(0xFFFFFFFF), ring.width * (glow ? 2.2 : 1), cap: StrokeCap.round, join: StrokeJoin.round)
        ..shader = ui.Gradient.sweep(Offset.zero, colors, stops, TileMode.clamp, 0, 2 * math.pi,
            Matrix4.rotationZ(ring.start).storage),
    );
    if (ring.head > 0.015 && !glow) {
      final ang = ring.start + 2 * math.pi * clamp01(ring.sweep);
      final pt = Offset(math.cos(ang) * ring.rx, math.sin(ang) * ring.ry);
      final r = math.max(1.1, ring.width * 1.25);
      final halo = r * 3.8;
      final hk = clamp01(ring.head);
      canvas.drawCircle(
          pt,
          halo,
          Paint()
            ..shader = ui.Gradient.radial(pt, halo, [
              pal.hot.alpha(hk * a).color,
              pal.accent.alpha(0.8 * hk * a).color,
              pal.pink.alpha(0.28 * hk * a).color,
              pal.pink.alpha(0).color,
            ], const [0, 0.28, 0.62, 1]));
      canvas.drawCircle(pt, r * 0.56, Paint()..color = pal.hot.alpha((0.55 + 0.45 * hk) * a).color);
    }
    canvas.restore();
  }

  static Path? _arc(double rx, double ry, double start, double fraction) {
    final f = clamp01(fraction);
    if (f <= 0.0005) return null;
    if (f >= 0.999) return Path()..addOval(Rect.fromLTRB(-rx, -ry, rx, ry));
    final path = Path();
    final n = math.max(3, (58 * f).ceil());
    for (var i = 0; i <= n; i++) {
      final a = start + 2 * math.pi * f * i / n;
      final x = math.cos(a) * rx, y = math.sin(a) * ry;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    return path;
  }
}

class _Ring {
  const _Ring(this.center, this.rx, this.ry, this.tilt, this.start, this.sweep, this.width, this.alpha, this.head);
  final Offset center;
  final double rx, ry, tilt, start, sweep, width, alpha, head;
}

class _Palette {
  factory _Palette(RGBA h) {
    final mx = math.max(h.r, math.max(h.g, h.b)), mn = math.min(h.r, math.min(h.g, h.b));
    final sat = mx > 0 ? (mx - mn) / mx : 0.0;
    RGBA base;
    if (sat < 0.12) {
      base = rgbaHsv(0.61, 0.86, 1);
    } else {
      final d = mx - mn;
      var hue = 0.0;
      if (d > 0) {
        if (mx == h.r) {
          hue = (h.g - h.b) / d;
        } else if (mx == h.g) {
          hue = (h.b - h.r) / d + 2;
        } else {
          hue = (h.r - h.g) / d + 4;
        }
        hue /= 6;
        if (hue < 0) hue += 1;
      }
      base = rgbaHsv(hue, sat.clamp(0.78, 0.92), 1);
    }
    final pink = rgbaHsv(0.91, 0.8, 1), violet = rgbaHsv(0.75, 0.76, 1), blue = rgbaHsv(0.57, 0.84, 1);
    return _Palette._(base, pink, violet, blue, const RGBA(1, 1, 1),
        [base, base.mix(pink, 0.58), pink.mix(violet, 0.62), violet.mix(blue, 0.62), blue.mix(base, 0.38), base]);
  }
  const _Palette._(this.accent, this.pink, this.violet, this.blue, this.hot, this.stops);
  final RGBA accent, pink, violet, blue, hot;
  final List<RGBA> stops;
}
