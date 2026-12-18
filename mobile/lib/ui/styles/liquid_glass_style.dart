import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../color_utils.dart';
import 'fx_kit.dart';
import 'mac_kit.dart';

/// Pure timing of the Liquid Glass lens, ported from LiquidGlassTiming.swift.
abstract final class LiquidGlassTiming {
  static const enter = 0.55, exit = 0.75, leadIn = 0.5, lineLead = 0.13, glideMin = 0.16, glideMax = 0.44;
  static const firstFadeIn = 0.55, minAlpha = 0.002;

  static double glide(double? prev, double start) => prev == null ? leadIn : ((start - prev) * 0.55).clamp(glideMin, glideMax);

  static double gate(int line, double t, List<ELine> lines) {
    if (line < 0 || line >= lines.length) return 0;
    final l = lines[line];
    final leaveAt = l.end - enter * 0.5;
    if (t < l.start - enter || t >= leaveAt + exit) return 0;
    return LineHandoff.show(smoothstep(l.start - enter, l.start, t), smoothstep(leaveAt, leaveAt + exit, t));
  }

  /// (line, word, fresh, first, travel, alpha) of the lens at t, or null when it is invisible.
  static (int, int, bool, bool, double, double)? lens(double t, List<ELine> lines) {
    (int, int, double, double, bool, bool, int)? active;
    var activeFrom = double.negativeInfinity;
    double? prevStart;
    var prevLine = 0, count = 0;
    for (var li = 0; li < lines.length; li++) {
      final words = lines[li].words;
      for (var wi = 0; wi < words.length; wi++) {
        final start = words[wi].start;
        final fresh = wi == 0;
        final T = fresh ? (count == 0 ? leadIn : lineLead) : glide(prevStart, start);
        final from = start - T;
        if (from <= t && from >= activeFrom) {
          activeFrom = from;
          active = (li, wi, T, from, count == 0, fresh, prevLine);
        }
        prevStart = start;
        prevLine = li;
        count++;
      }
    }
    final a = active;
    if (a == null) return null;
    final u = ((t - a.$4) / math.max(a.$3, 0.001)).clamp(0.0, 1.0);
    final g = gate(a.$1, t, lines);
    double alpha;
    if (a.$5) {
      alpha = smoothstep(0, firstFadeIn, u) * g;
    } else if (a.$6) {
      alpha = g;
    } else {
      final fromGate = gate(a.$7, t, lines);
      alpha = (fromGate + (g - fromGate) * smoothstep(0, 1, u)).clamp(0.0, 1.0);
    }
    if (alpha <= minAlpha) return null;
    return (a.$1, a.$2, a.$6, a.$5, u, alpha);
  }
}

/// Liquid Glass, ported from LiquidGlassFX.swift: one capsule of liquid glass rides the lyric,
/// gliding word to word just ahead of the voice; the word under it is magnified, lit letter by
/// letter, with a contact shadow, a caustic pool, gloss and a lit rim.
class LiquidGlassStyle extends FxStyle {
  const LiquidGlassStyle();

  @override
  String get id => 'liquidGlass';

  @override
  List<EffectSpan> spans(List<ELine> lines) {
    final out = <EffectSpan>[];
    double? prev;
    for (final l in lines) {
      out.add(EffectSpan(l.start - enter - 0.02, l.start + 0.12, 120));
      for (final w in l.words) {
        final T = LiquidGlassTiming.glide(prev, w.start);
        // The beam and fresh-letter bloom fade out by w.end + 1.0 s, so keep the display
        // link awake until they are completely gone.
        out.add(EffectSpan(w.start - T - 0.03, math.max(w.end, w.start + 0.1) + 1.04, 120));
        prev = w.start;
      }
      final leaveAt = l.end - enter * 0.5;
      out.add(EffectSpan(leaveAt - 0.03, leaveAt + exit + 0.03, 120));
    }
    return out;
  }

  @override
  FxOptions get options => const FxOptions(baseSize: 58, wrap: 0.70, lineSpacing: 1.46);

  static const enter = LiquidGlassTiming.enter, exit = LiquidGlassTiming.exit;
  static const magnification = 1.12, padX = 0.62, lensHeight = 1.72;

  static double _show(OnStage s) => LineHandoff.show(s.appear, s.leave);

  static RGBA _tint(RGBA h) {
    final mx = math.max(h.r, math.max(h.g, h.b)), mn = math.min(h.r, math.min(h.g, h.b));
    final s = mx > 0 ? (mx - mn) / mx : 0.0;
    if (s < 0.1) return const RGBA(0.44, 0.68, 1);
    var hue = 0.0;
    final d = mx - mn;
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
    return rgbaHsv(hue, s.clamp(0.62, 0.9), 1);
  }

  /// cx, cy, width, height, alpha, travel.
  (double, double, double, double, double, double)? _lens(EffectLayout p, double t, List<OnStage> stage, double cy, MacEnv env) {
    final fs = p.fontSize;
    final pad = fs * padX, height = fs * lensHeight;
    final a = LiquidGlassTiming.lens(t, p.lines);
    if (a == null) return null;
    double rise(int line) {
      for (final s in stage) {
        if (s.line.index == line) return s.shift(p.lineHeight * 0.92);
      }
      return 0;
    }

    (double, double, double, double) spot(int li, int wi) {
      final l = p.lines[li];
      final w = l.words[wi];
      final x0 = w.letters.isEmpty ? 0.0 : w.letters.first.x0;
      final x1 = w.letters.isEmpty ? w.width : w.letters.last.x1;
      return (p.W / 2 + w.x + (x0 + x1) / 2, p.rowY(l, w.row, cy) + rise(l.index), math.max(x1 - x0, 1.0) + 2 * pad, height);
    }

    final (line, word, fresh, first, u, alpha) = a;
    final cur = spot(line, word);
    final e = env.reduceMotion ? smoothstep(0, 1, u) : Ease.outBack(clamp01(u), 1.08);
    (double, double, double, double) from;
    if (fresh) {
      final wK = first ? 0.52 : 0.80, hK = first ? 0.72 : 0.88;
      from = (cur.$1, cur.$2, cur.$3 * wK, cur.$4 * hK);
    } else if (word > 0) {
      from = spot(line, word - 1);
    } else {
      from = cur;
    }
    return (
      lerpD(from.$1, cur.$1, e),
      lerpD(from.$2, cur.$2, e),
      math.max(fs * 0.5, lerpD(from.$3, cur.$3, e)),
      math.max(fs * 0.5, lerpD(from.$4, cur.$4, e)),
      alpha,
      u,
    );
  }

  @override
  void paint(Canvas canvas, Size size, EffectLayout p, double t, MacEnv env) {
    final fs = p.fontSize;
    final cy = p.centreY();
    final stage = p.onStage(t, enter: enter, exit: exit);
    if (stage.isEmpty) return;
    final full = Offset.zero & size;
    final lens = _lens(p, t, stage, cy, env);
    if (lens == null) {
      _drawText(canvas, p, stage, t, env, cy, lensed: false, full: full);
      return;
    }
    final (lcx, lcy, lw, lh, alpha, travel) = lens;
    const white = RGBA(1, 1, 1);
    final hl = _tint(env.colors.highlight);
    final rect = Rect.fromCenter(center: Offset(lcx, lcy), width: lw, height: lh);
    final radius = math.min(lh / 2, lw * 0.48);
    RRect rr(Rect r, double rad) => RRect.fromRectAndRadius(r, Radius.circular(rad));
    final shape = rr(rect, radius);

    // 1. Contact shadow.
    canvas.drawRRect(
        rr(Rect.fromLTRB(rect.left + fs * 0.08, rect.top + fs * 0.19, rect.right - fs * 0.08, rect.bottom + fs * 0.19), radius),
        Paint()
          ..color = Color.fromRGBO(0, 0, 0, 0.46 * alpha)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, fs * 0.36));

    // 2. Album-coloured caustic under the lower rim.
    {
      final r = math.max(lw * 0.48, fs * 0.6);
      canvas.saveLayer(
          full,
          Paint()
            ..blendMode = BlendMode.plus
            ..color = Color.fromRGBO(0, 0, 0, alpha)
            ..imageFilter = ui.ImageFilter.blur(sigmaX: fs * 0.24, sigmaY: fs * 0.24));
      canvas.translate(lcx, rect.bottom + fs * 0.03);
      canvas.scale(1, 0.3);
      canvas.drawCircle(Offset.zero, r,
          Paint()..shader = ui.Gradient.radial(Offset.zero, r, [hl.alpha(0.5).color, hl.alpha(0.18).color, hl.alpha(0).color], const [0, 0.45, 1]));
      canvas.restore();
    }

    // 3. Scattered light just outside the rim.
    canvas.drawRRect(
        shape,
        macStroke(hl.alpha(0.2 * alpha).color, math.max(1.5, fs * 0.05))
          ..blendMode = BlendMode.plus
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, fs * 0.3));

    // 4. Text outside the glass, with the capsule cut out.
    canvas.save();
    canvas.clipPath(Path.combine(PathOperation.difference, Path()..addRect(full.inflate(fs * 2)), Path()..addRRect(shape)));
    _drawText(canvas, p, stage, t, env, cy, lensed: false, full: full);
    canvas.restore();

    // 5. The glass body, clipped to the capsule and faded as one.
    canvas.save();
    canvas.clipRRect(shape);
    canvas.saveLayer(rect.inflate(2), Paint()..color = Color.fromRGBO(0, 0, 0, alpha));
    canvas.drawRect(
        rect,
        Paint()
          ..shader = ui.Gradient.linear(rect.topLeft, rect.bottomRight, [white.alpha(0.25).color, hl.alpha(0.11).color, white.alpha(0.06).color],
              const [0, 0.46, 1]));
    canvas.saveLayer(
        rect.inflate(fs),
        Paint()
          ..blendMode = BlendMode.plus
          ..imageFilter = ui.ImageFilter.blur(sigmaX: fs * 0.42, sigmaY: fs * 0.42));
    canvas.drawCircle(Offset(rect.left + lw * 0.2, rect.top + lh * 0.24), fs * 0.52, Paint()..color = white.alpha(0.17).color);
    canvas.drawCircle(Offset(rect.right - lw * 0.18, rect.bottom - lh * 0.14), fs * 0.58, Paint()..color = hl.alpha(0.24).color);
    canvas.restore();

    // 6. Refracted lyrics, magnified about the glass centre.
    canvas.save();
    canvas.translate(lcx, lcy);
    canvas.scale(magnification);
    canvas.translate(-lcx, -lcy);
    _drawText(canvas, p, stage, t, env, cy, lensed: true, full: full);
    canvas.restore();

    // 7. The voice beam at the leading letter.
    _drawVoiceBeam(canvas, p, stage, t, cy, lcx, lcy, hl);

    // 8. Gloss and rim.
    canvas.saveLayer(
        rect.inflate(fs),
        Paint()
          ..blendMode = BlendMode.plus
          ..imageFilter = ui.ImageFilter.blur(sigmaX: fs * 0.045, sigmaY: fs * 0.045));
    canvas.drawRRect(rr(Rect.fromLTWH(rect.left + lw * 0.16, rect.top + lh * 0.135, lw * 0.38, fs * 0.105), fs * 0.052),
        Paint()..color = white.alpha(0.36).color);
    final k = math.sin(math.pi * clamp01(travel));
    if (k > 0.01) {
      final sx = rect.left + lw * (0.1 + 0.8 * clamp01(travel));
      canvas.drawRRect(rr(Rect.fromLTWH(sx - fs * 0.3, rect.top + lh * 0.13, fs * 0.6, fs * 0.09), fs * 0.045),
          Paint()..color = hl.mix(white, 0.45).alpha(0.62 * k).color);
    }
    canvas.restore();

    final rimW = math.max(1.0, fs * 0.03);
    canvas.drawRRect(
        rr(rect.deflate(rimW * 0.5), math.max(1, radius - rimW * 0.5)),
        macStroke(const Color(0xFFFFFFFF), rimW)
          ..shader = ui.Gradient.linear(rect.topLeft, rect.bottomRight,
              [white.alpha(0.94).color, white.alpha(0.4).color, hl.alpha(0.55).color, white.alpha(0.74).color], const [0, 0.34, 0.68, 1]));
    final bevel = math.max(1.8, fs * 0.065);
    final inner = rect.deflate(bevel);
    if (inner.width > 4 && inner.height > 4) {
      canvas.drawRRect(
          rr(inner, math.max(1, radius - bevel)),
          macStroke(const Color(0xFFFFFFFF), math.max(0.7, fs * 0.018))
            ..shader = ui.Gradient.linear(rect.topLeft, rect.bottomRight,
                [white.alpha(0.26).color, white.alpha(0.025).color, hl.alpha(0.26).color], const [0, 0.5, 1]));
    }
    canvas.restore(); // opacity layer
    canvas.restore(); // clip
  }

  void _drawVoiceBeam(Canvas canvas, EffectLayout p, List<OnStage> stage, double t, double cy, double lcx, double lcy, RGBA hl) {
    final fs = p.fontSize;
    for (final s in stage) {
      final rise = s.shift(p.lineHeight * 0.92);
      for (final w in s.line.words) {
        if (t < w.start || t > w.end + 1.0) continue;
        final age = t - w.start, tail = t - w.end;
        final tailFade = tail <= 0 ? 1.0 : math.exp(-tail / 0.22) * (1 - smoothstep(0.82, 1.0, tail));
        final strength = Attack.light(age, tau: 0.03) * tailFade * _show(s);
        if (strength <= 0.01) continue;
        final x0 = w.letters.isEmpty ? 0.0 : w.letters.first.x0;
        final x1 = w.letters.isEmpty ? w.width : w.letters.last.x1;
        final rawX = p.W / 2 + w.x + x0 + (x1 - x0) * w.progress(t);
        final rawY = p.rowY(s.line, w.row, cy) + rise;
        final x = lcx + (rawX - lcx) * magnification;
        final y = lcy + (rawY - lcy) * magnification;
        final h = fs * 1.02 * magnification;
        final blur = fs * 0.1;
        canvas.saveLayer(
            Rect.fromLTWH(x - fs, y - h, fs * 2, h * 2),
            Paint()
              ..blendMode = BlendMode.plus
              ..imageFilter = ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur));
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x - fs * 0.07, y - h / 2, fs * 0.14, h), Radius.circular(fs * 0.07)),
            Paint()..color = hl.alpha(0.7 * strength).color);
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x - fs * 0.028, y - h * 0.45, fs * 0.056, h * 0.9), Radius.circular(fs * 0.028)),
            Paint()..color = RGBA(1, 1, 1, 0.85 * strength).color);
        canvas.restore();
      }
    }
  }

  void _drawText(Canvas canvas, EffectLayout p, List<OnStage> stage, double t, MacEnv env, double cy, {required bool lensed, required Rect full}) {
    final fs = p.fontSize;
    const white = RGBA(1, 1, 1);
    final hl = _tint(env.colors.highlight);
    final unlit = env.colors.secondary.mix(env.colors.text, 0.12).alpha(0.95);
    final lit = env.colors.text.mix(white, 0.1);
    for (final s in stage) {
      final a = _show(s);
      if (a <= 0.002) continue;
      final rise = s.shift(p.lineHeight * 0.92);
      for (final w in s.line.words) {
        var o = p.origin(s.line, w, p.W / 2, cy);
        o = Offset(o.dx, o.dy + rise);
        final dur = math.max(w.end - w.start, 0.1);
        final span = math.max(w.letters.isEmpty ? w.width : w.letters.last.x1, 1.0);
        if (lensed && t >= w.start && t <= w.end + 0.9) {
          final fresh = [
            for (final l in w.letters)
              if (t >= w.start + clamp01(l.x0 / span) * dur * 0.96) l
          ];
          if (fresh.isNotEmpty) {
            final age = t - w.start;
            final tail = math.max(t - w.end, 0.0);
            final fade = 1 - smoothstep(0.55, 0.9, tail);
            final k = Attack.light(age, tau: 0.03) * (0.35 + 0.65 * math.exp(-math.max(age, 0) / 0.45)) * fade;
            final c = hl.mix(white, 0.2).alpha(0.46 * k).color;
            final q = c.withValues(alpha: (c.a * 64).roundToDouble() / 64);
            if (q.a > 0) {
              final paint = Paint()
                ..color = q
                ..blendMode = BlendMode.plus
                ..maskFilter = MaskFilter.blur(BlurStyle.normal, fs * 0.2);
              for (final l in fresh) {
                MacText.drawWith(canvas, l.text, p.font, paint, 'lg|${q.toARGB32()}', Offset(o.dx + l.x0, o.dy), anchor: MacAnchor.leading);
              }
            }
          }
        }
        for (final l in w.letters) {
          final at = w.start + clamp01(l.x0 / span) * dur * 0.96;
          final k = Attack.light(t - at, tau: 0.028);
          final col = unlit.mix(lit, k);
          final c = col.alpha(a).color;
          p.drawLetter(canvas, l, o, c.withValues(alpha: (c.a * 64).roundToDouble() / 64));
        }
      }
    }
  }
}
