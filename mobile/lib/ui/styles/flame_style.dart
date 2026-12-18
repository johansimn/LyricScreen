// ignore_for_file: library_private_types_in_public_api
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../color_utils.dart';
import 'effect_stage.dart';
import 'mac_kit.dart';

/// Flame, ported from FlameStyle.swift: each lyric line burns above a full-width fire bed and a
/// roaring wall of side flames. Large, widely spaced words stay crisp and white-hot in a protected
/// reading corridor, while layered tongues, smoke, heat ribbons, embers and word-ignition jets fill
/// the stage. A 120 bpm beat and every sung word drive the fire's height and brightness.
class FlameStage extends StatelessWidget {
  const FlameStage({super.key, required this.args});
  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) => MacStyleStage<FlamePrepared>(style: const FlameStyle(), args: args);
}

class _FWord {
  _FWord(this.word, this.width, this.x, this.row);
  final MacWord word;
  final double width, x;
  final int row;
}

class _FLine {
  _FLine(this.index, this.start, this.lastWordEnd, this.words, this.rows, this.enter, this.exit);
  final int index;
  final double start, lastWordEnd;
  final List<_FWord> words;
  final int rows;
  final double enter, exit;
}

class FlamePrepared {
  FlamePrepared(this.lines, this.font, this.fontSize, this.ascent, this.descent, this.lineHeight, this.unit);
  final List<_FLine> lines;
  final MacFont font;
  final double fontSize, ascent, descent, lineHeight, unit;
}

class _Geo {
  _Geo(this.W, this.H, this.top, this.fs, this.halfGlyph, this.lineHeight, this.centerX, this.cy, this.rows, this.enter, this.exit, this.textLeft,
      this.textRight, this.textTop, this.textBottom, this.safeBottom, this.floorY);
  final double W, H, top, fs, halfGlyph, lineHeight, centerX, cy;
  final int rows;
  final double enter, exit, textLeft, textRight, textTop, textBottom, safeBottom, floorY;
  double rowY(int row) => cy + (row - (rows - 1) / 2) * lineHeight;
}

const _clear = Color(0x00000000);

/// The Mac draws Flame in extended linear light, where additive fire saturates far more slowly
/// than an sRGB plus; the layers are composited at reduced strength to keep the same orange body.
double flameAddStrength = 0.6;
Paint _add() => Paint()
  ..blendMode = BlendMode.plus
  ..color = Color.fromRGBO(0, 0, 0, flameAddStrength);

/// FlameStyle.hashUnit: a splitmix-style hash of three ints and the seed, in [0, 1).
double _hashUnit(int a, int b, int c, int seed) {
  var z = seed + a * 0x9E3779B97F4A7C15 + b * 0xC2B2AE3D27D4EB4F + c * 0x165667B19E3779F9;
  z = z + 0x9E3779B97F4A7C15;
  var x = z;
  x = (x ^ (x >>> 30)) * 0xBF58476D1CE4E5B9;
  x = (x ^ (x >>> 27)) * 0x94D049BB133111EB;
  return ((x ^ (x >>> 31)) >>> 11) / 9007199254740992.0;
}

Shader _vgrad(double y0, double y1, List<Color> colors, List<double> stops) =>
    ui.Gradient.linear(Offset(0, y0), Offset(0, y1), colors, stops);

class FlameStyle extends MacStyle<FlamePrepared> {
  const FlameStyle();

  @override
  String get id => 'flame';

  static const enterLead = 0.44, exitTail = 1.0, beatBPM = 120.0;

  @override
  FlamePrepared prepare(MacTimeline tl, MacEnv env) {
    final W = env.W;
    final unit = math.max(math.min(math.min(env.W / 1512, env.H / 560), env.maxContentScale), 0.18);
    final fontSize = math.max(12.0, (90 * unit * env.sizeScale).roundToDouble());
    final font = MacFont.lyric(env.font, fontSize);
    final m = MacText.measure('Mg', font);
    final space = MacText.measure(' ', font).width;
    final wordGap = math.max(space * 1.08, fontSize * 0.34);
    final lineHeight = fontSize * 1.34;
    final maxRow = W * (env.fullScreen ? 0.85 : 0.81);
    final lines = <_FLine>[];
    for (var li = 0; li < tl.lines.length; li++) {
      final line = tl.lines[li];
      if (line.words.isEmpty) continue;
      final widths = [for (final w in line.words) MacText.measure(w.text, font).width];
      final rows = <List<int>>[[]];
      var rowWidth = 0.0;
      for (var i = 0; i < widths.length; i++) {
        final add = rows.last.isEmpty ? widths[i] : widths[i] + wordGap;
        if (rowWidth + add > maxRow && rows.last.isNotEmpty) {
          rows.add([i]);
          rowWidth = widths[i];
        } else {
          rows.last.add(i);
          rowWidth += add;
        }
      }
      final placed = List<_FWord?>.filled(line.words.length, null);
      for (var r = 0; r < rows.length; r++) {
        final row = rows[r];
        final total = row.fold(0.0, (s, i) => s + widths[i]) + wordGap * math.max(row.length - 1, 0);
        var x = -total / 2;
        for (final i in row) {
          placed[i] = _FWord(line.words[i], widths[i], x, r);
          x += widths[i] + wordGap;
        }
      }
      final lastEnd = line.words.last.end;
      var exit = math.max(line.end, lastEnd + 0.35);
      if (li + 1 == tl.lines.length && tl.duration > lastEnd) {
        exit = math.max(math.min(math.max(exit, lastEnd + 0.2), tl.duration - 0.15), lastEnd);
      }
      lines.add(_FLine(li, line.start, lastEnd, [for (final w in placed) w!], rows.length, line.start - enterLead, exit));
    }
    return FlamePrepared(lines, font, fontSize, m.ascent, m.descent, lineHeight, unit);
  }

  @override
  FrameDemand demand(FlamePrepared p, double t, MacEnv env) {
    if (p.lines.isEmpty) return const FrameIdle(null);
    final first = p.lines.first, last = p.lines.last;
    if (t < first.enter) return FrameIdle(first.enter);
    if (t > last.exit + exitTail) return const FrameIdle(null);
    final idx = _lineOnStage(p, t);
    if (idx < 0) {
      double? next;
      for (final l in p.lines) {
        if (l.enter > t) {
          next = l.enter;
          break;
        }
      }
      return FrameIdle(next);
    }
    final line = p.lines[idx];
    final active = line.words.any((w) => t >= w.word.start - 0.20 && t <= w.word.end + 0.35);
    if (active) return FrameAnimating(env.lowPower || env.reduceMotion ? 60 : 120);
    return FrameAnimating(env.lowPower || env.reduceMotion ? 24 : 60);
  }

  static int _lineOnStage(FlamePrepared p, double t) {
    if (p.lines.isEmpty || t < p.lines[0].enter) return -1;
    var lo = 0, hi = p.lines.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (p.lines[mid].enter <= t) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final i = lo - 1;
    if (i < 0 || t > p.lines[i].exit + exitTail) return -1;
    return i;
  }

  static double _beatPulse(double t, double anchor) {
    final beats = (t - anchor) * (beatBPM / 60.0);
    final wave = 0.5 + 0.5 * math.cos(2 * math.pi * beats);
    return wave * wave * wave;
  }

  static double _ignition(MacWord w, double t) {
    final age = t - w.start;
    if (age < -0.04) return 0;
    return math.exp(-math.max(age, 0) / 0.24) * smoothstep(-0.04, 0.02, age);
  }

  static double _heat(MacWord w, double t, double lineEnd) {
    final rise = smoothstep(w.start - 0.22, w.start + 0.06, t);
    final fall = 1 - smoothstep(math.max(w.end, w.start + 0.2), lineEnd + 0.8, t);
    return rise * fall;
  }

  static _Geo _layout(_FLine line, FlamePrepared p, MacEnv env, double t, bool isPrevious) {
    const top = 0.0;
    final W = env.W, H = env.H;
    final usableH = math.max(H - top, 1.0);
    final baseCy = top + usableH * 0.425;
    final enter = smoothstep(line.enter, line.enter + 0.44, t);
    double exit;
    if (isPrevious) {
      final start = math.max(line.lastWordEnd, line.exit - enterLead);
      final end = math.max(start + 0.22, line.exit - 0.14);
      exit = smoothstep(start, end, t);
    } else {
      exit = smoothstep(line.exit - 0.08, line.exit + exitTail * 0.78, t);
    }
    final shift = isPrevious ? -Ease.outCubic(exit) * p.lineHeight * 1.05 : (1 - enter) * p.lineHeight * 0.26 - exit * p.lineHeight * 0.32;
    final cy = baseCy + shift;
    final halfGlyph = (p.ascent + p.descent) * 0.5;
    var minX = double.infinity, maxX = -double.infinity;
    for (final w in line.words) {
      minX = math.min(minX, w.x);
      maxX = math.max(maxX, w.x + w.width);
    }
    if (!minX.isFinite) {
      minX = -p.fontSize;
      maxX = p.fontSize;
    }
    final centerX = W / 2;
    final rowTop = cy - (line.rows - 1) / 2 * p.lineHeight;
    final rowBottom = cy + (line.rows - 1) / 2 * p.lineHeight;
    final pad = p.fontSize * 0.16;
    final textBottom = rowBottom + halfGlyph + p.fontSize * 0.10;
    return _Geo(W, H, top, p.fontSize, halfGlyph, p.lineHeight, centerX, cy, line.rows, enter, exit, centerX + minX - pad, centerX + maxX + pad,
        rowTop - halfGlyph - p.fontSize * 0.04, textBottom, textBottom + p.fontSize * 0.34, H * 0.975);
  }

  @override
  void paint(Canvas canvas, Size size, FlamePrepared p, double t, MacEnv env) {
    if (p.lines.isEmpty) return;
    final current = _lineOnStage(p, t);
    if (current < 0) return;
    final line = p.lines[current];
    final beat = _beatPulse(t, line.start);
    final motion = env.reduceMotion ? 0.24 : 1.0;
    final detail = env.reduceMotion ? 0.36 : (env.lowPower ? 0.58 : 1.0);
    final geo = _layout(line, p, env, t, false);
    _drawBackdrop(canvas, p, geo, t, env, beat, motion, detail);
    _drawFireWall(canvas, p, geo, t, env, beat, motion, detail);
    _drawForegroundBed(canvas, p, geo, t, env, beat, motion, detail);
    if (current > 0) {
      final prev = p.lines[current - 1];
      if (t < prev.exit + exitTail) {
        _drawLine(canvas, prev, _layout(prev, p, env, t, true), p, t, env, beat, motion, detail, true);
      }
    }
    _drawLine(canvas, line, geo, p, t, env, beat, motion, detail, false);
    _drawForegroundSparks(canvas, p, geo, t, env, beat, motion, detail);
    if (!env.fullScreen && env.W >= 900) {
      final reach = math.max(620 * math.max(p.unit, 0.8), env.H * 1.20).toDouble();
      canvas.save();
      canvas.translate(0, env.H);
      canvas.scale(1, 0.36);
      canvas.drawRect(
          Rect.fromLTWH(0, -reach, reach, reach),
          Paint()
            ..shader = ui.Gradient.radial(Offset.zero, reach, [
              const RGBA(0.02, 0.01, 0.01, 0.86).color,
              const RGBA(0.02, 0.01, 0.01, 0.70).color,
              const RGBA(0.02, 0.01, 0.01, 0.30).color,
              const RGBA(0.02, 0.01, 0.01, 0).color,
            ], const [0, 0.42, 0.74, 1]));
      canvas.restore();
    }
  }

  // MARK: - Atmosphere

  void _drawBackdrop(Canvas canvas, FlamePrepared p, _Geo geo, double t, MacEnv env, double beat, double motion, double detail) {
    final W = env.W, H = env.H, u = p.unit;
    final c = env.colors;
    final hot = const RGBA(1.0, 0.95, 0.84).mix(c.text, 0.14);
    final amber = const RGBA(1.0, 0.52, 0.16).mix(c.highlight, 0.34);
    final ember = const RGBA(1.0, 0.23, 0.10).mix(c.highlight, 0.22);
    final deep = const RGBA(0.10, 0.035, 0.02).mix(c.secondary, 0.12);
    final smoke = const RGBA(0.13, 0.085, 0.075).mix(c.secondary, 0.24);
    final full = Rect.fromLTWH(0, 0, W, H);
    canvas.drawRect(full, Paint()..shader = _vgrad(0, H, [const RGBA(0.015, 0.012, 0.020, 0.34).color, deep.alpha(0.24).color, deep.alpha(0.48).color], const [0, 0.56, 1]));
    final furnaceC = Offset(W * 0.5, H * 0.86);
    final furnaceR = math.max(W, H) * (0.72 + 0.035 * beat);
    canvas.drawRect(
        full,
        Paint()
          ..shader = ui.Gradient.radial(furnaceC, furnaceR, [
            amber.alpha((0.24 + 0.10 * beat) * c.highlight.a).color,
            ember.alpha(0.16 + 0.05 * beat).color,
            ember.alpha(0.045).color,
            ember.alpha(0).color,
          ], const [0, 0.30, 0.62, 1]));

    final blockCenter = Offset((geo.textLeft + geo.textRight) / 2, (geo.textTop + geo.textBottom) / 2);
    final veilW = math.max(geo.textRight - geo.textLeft + p.fontSize * 2.0, p.fontSize * 4);
    final veilH = math.max(geo.textBottom - geo.textTop + p.fontSize * 1.4, p.fontSize * 2.8);
    final blur = math.max(14.0, 30 * p.unit);
    canvas.drawOval(Rect.fromCenter(center: blockCenter, width: veilW * 0.84, height: veilH * 0.80),
        Paint()
          ..color = const RGBA(0.025, 0.015, 0.015, 0.44).color
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur));

    final plumes = env.reduceMotion ? 2 : (env.lowPower ? 3 : 5);
    for (var i = 0; i < plumes; i++) {
      final a = _hashUnit(i, 3, 17, env.seed), b = _hashUnit(i, 4, 18, env.seed);
      final x = W * (0.04 + 0.92 * a) + math.sin(t * (0.12 + 0.09 * b) + a * 8) * W * 0.045 * motion;
      final y = geo.top + H * (0.04 + 0.26 * b) - math.sin(t * 0.17 + b * 5) * H * 0.02 * motion;
      final rx = p.fontSize * (2.3 + 3.0 * a) * (0.75 + 0.25 * motion);
      final ry = p.fontSize * (1.6 + 2.2 * b);
      canvas.drawOval(Rect.fromCenter(center: Offset(x, y), width: rx * 2, height: ry * 2),
          Paint()..shader = ui.Gradient.radial(Offset(x, y), math.max(rx, ry), [smoke.alpha(0.13 + 0.07 * a).color, smoke.alpha(0.05).color, smoke.alpha(0).color], const [0, 0.5, 1]));
    }

    final ribbons = env.reduceMotion ? 2 : (env.lowPower ? 3 : 5);
    for (var i = 0; i < ribbons; i++) {
      final k = i + 1.0;
      final baseY = H * (0.62 + 0.072 * k);
      final band = Path()..moveTo(-W * 0.04, baseY);
      const steps = 30;
      for (var s = 1; s <= steps; s++) {
        final x = -W * 0.04 + W * 1.08 * s / steps;
        final phase = s / steps * 2 * math.pi * (1.25 + 0.17 * k);
        final y = baseY + math.sin(phase + t * (0.46 + 0.08 * k) + k * 1.5) * H * 0.020 * motion + math.sin(phase * 2.2 - t * 0.31 + k * 2.1) * H * 0.008 * motion;
        band.lineTo(x, y);
      }
      final alpha = (0.10 + 0.045 * beat) * (i.isEven ? 1.0 : 0.72);
      canvas.drawPath(
          band,
          macStroke(_clear, (1.1 + 0.65 * k) * math.max(u, 0.65), cap: StrokeCap.round)
            ..shader = ui.Gradient.linear(Offset(0, baseY), Offset(W, baseY), [_clear, amber.alpha(alpha).color, hot.alpha(alpha * 0.55).color, ember.alpha(alpha * 0.7).color, _clear],
                const [0, 0.25, 0.5, 0.75, 1]));
    }

    for (var i = 0; i < 4; i++) {
      final side = i.isEven ? 0.08 : 0.92;
      final h = _hashUnit(i, 29, 31, env.seed);
      final x = W * side + math.sin(t * 0.22 + h * 7) * W * 0.05 * motion;
      final y = H * (0.86 + 0.06 * h);
      final rx = p.fontSize * (2.8 + 1.6 * h), ry = p.fontSize * (0.9 + 0.5 * h);
      canvas.drawOval(Rect.fromCenter(center: Offset(x, y), width: rx * 2, height: ry * 2),
          Paint()..shader = ui.Gradient.radial(Offset(x, y), math.max(rx, ry), [smoke.alpha(0.20).color, smoke.alpha(0.07).color, smoke.alpha(0).color], const [0, 0.5, 1]));
    }
    _drawAmbientEmbers(canvas, p, t, env, beat, motion, detail, false);
  }

  void _drawAmbientEmbers(Canvas canvas, FlamePrepared p, double t, MacEnv env, double beat, double motion, double detail, bool front) {
    final W = env.W, H = env.H;
    final c = env.colors;
    final hot = const RGBA(1.0, 0.95, 0.84).mix(c.text, 0.14);
    final amber = const RGBA(1.0, 0.54, 0.17).mix(c.highlight, 0.34);
    final ember = const RGBA(1.0, 0.22, 0.10).mix(c.highlight, 0.22);
    final count = ((front ? 30.0 : 74.0) * detail).floor();
    if (count <= 0) return;
    final buckets = [Path(), Path(), Path()];
    final strokes = [Path(), Path(), Path()];
    for (var i = 0; i < count; i++) {
      final salt = front ? 700 : 600;
      final a = _hashUnit(i, salt + 1, 11, env.seed), b = _hashUnit(i, salt + 2, 12, env.seed), c2 = _hashUnit(i, salt + 3, 13, env.seed);
      final period = 3.0 + 4.2 * a;
      final speed = front ? (0.80 + 0.45 * b) : (0.42 + 0.38 * b);
      final raw = t * speed * (front ? 1 : 0.85 + 0.15 * motion) + c2 * period;
      final age = raw.remainder(period);
      final life = age / period;
      final x0 = W * (front ? (0.02 + 0.96 * b) : (0.02 + 0.96 * a));
      final x = x0 + math.sin(t * (0.22 + 0.34 * c2) + a * 19) * W * (front ? 0.055 : 0.035) * motion;
      final y = H * (0.99 - 1.04 * life) + math.sin(t * 0.42 + c2 * 11) * 8 * p.unit * motion;
      final fade = math.sin(math.pi * clamp01(life)) * (0.42 + 0.46 * c2) * (0.68 + 0.32 * beat);
      if (fade <= 0.015) continue;
      final r = (front ? 0.75 + 2.25 * c2 * c2 : 0.55 + 1.65 * c2 * c2) * math.max(p.unit, 0.55) * (front ? 1.0 : 0.88);
      final bucket = math.min(2, (fade * 3).floor());
      final px = x.clamp(-10.0, W + 10), py = y.clamp(-10.0, H + 10);
      buckets[bucket].addOval(Rect.fromCircle(center: Offset(px, py), radius: r));
      if (c2 > (front ? 0.62 : 0.70)) {
        final dx = math.sin(t * (1.1 + a) + c2 * 9) * r * (front ? 1.7 : 1.0);
        strokes[bucket]
          ..moveTo(px + dx, py + r * (front ? 3.4 : 2.6))
          ..lineTo(px, py);
      }
    }
    canvas.saveLayer(null, _add());
    final cols = [ember, amber, hot];
    for (var i = 0; i < 3; i++) {
      final col = cols[i].alpha((front ? 0.36 : 0.26) + 0.16 * i).color;
      canvas.drawPath(buckets[i], Paint()..color = col);
    }
    canvas.restore();
  }

  // MARK: - Fire wall

  static double _clearance(double x, _Geo geo, double baseY) {
    final margin = geo.fs * 0.62;
    final inside = x > geo.textLeft - margin && x < geo.textRight + margin;
    final tipLimit = inside ? geo.safeBottom : geo.top + geo.fs * 0.12;
    return math.max(0, baseY - tipLimit);
  }

  void _drawFireWall(Canvas canvas, FlamePrepared p, _Geo geo, double t, MacEnv env, double beat, double m, double detail) {
    final W = env.W, H = env.H, fs = p.fontSize;
    final c = env.colors;
    final hot = const RGBA(1.0, 0.96, 0.86).mix(c.text, 0.14);
    final amber = const RGBA(1.0, 0.54, 0.17).mix(c.highlight, 0.34);
    final ember = const RGBA(1.0, 0.23, 0.10).mix(c.highlight, 0.22);
    final rose = const RGBA(1.0, 0.31, 0.23).mix(c.secondary, 0.16);
    final floorY = geo.floorY;
    final farOuter = Path(), farMid = Path(), farCore = Path();
    final nearOuter = Path(), nearMid = Path(), nearCore = Path();
    final scratch = Path();

    final wallCount = math.max(9, ((W / (fs * 0.52)) * detail).floor());
    for (var i = 0; i < wallCount; i++) {
      final h1 = _hashUnit(i, 11, 1, env.seed), h2 = _hashUnit(i, 12, 2, env.seed), h3 = _hashUnit(i, 13, 3, env.seed);
      final x = -fs * 0.45 + (W + fs * 0.9) * (i + 0.5 + (h1 - 0.5) * 0.55) / wallCount;
      final baseY = floorY + fs * (0.05 + 0.10 * h3);
      final maxH = _clearance(x, geo, baseY);
      if (maxH <= fs * 0.16) continue;
      final beatLift = 0.86 + 0.28 * beat;
      final body = (0.36 + 0.58 * math.pow(h2, 0.72)) * beatLift;
      final tall = math.min(maxH, maxH * body + fs * 0.44 * beat * h3);
      final flick = 1 +
          m * (0.16 * math.sin(t * (3.1 + 2.6 * h1) + h2 * 17) + 0.085 * math.sin(t * (6.4 + 2.0 * h3) + h1 * 11) + 0.045 * math.cos(t * (10.2 + h2 * 3.0) + h3 * 7));
      final height = math.max(fs * 0.36, tall * flick * 1.12);
      final sway = math.sin(t * (1.8 + 1.8 * h2) + h3 * 13) * fs * (0.16 + 0.22 * h1) * m + math.sin(t * 4.4 + h1 * 8) * fs * 0.065 * m + beat * fs * 0.06 * (h3 - 0.5);
      final width = fs * (0.26 + 0.26 * h1) * (0.88 + 0.24 * beat);
      _addFlame(farOuter, farMid, farCore, Offset(x, baseY), width, height, sway, false);
      final side = (h3 > 0.5 ? 1.0 : -1.0) * width * (0.75 + 0.35 * h2);
      final sx = x + side;
      final sMax = _clearance(sx, geo, baseY);
      if (sMax > fs * 0.22) {
        final sHeight = math.min(sMax, height * (0.48 + 0.34 * h2) + fs * 0.1 * beat);
        final sSway = -sway * 0.52 + math.sin(t * (2.2 + 1.7 * h3) + h1 * 7) * fs * 0.08 * m;
        _addFlame(farOuter, farMid, scratch, Offset(sx, baseY + fs * 0.02), width * 0.62, sHeight, sSway, false);
      }
    }

    final margin = fs * 0.62;
    final leftEnd = geo.textLeft - margin, rightStart = geo.textRight + margin;
    final heroBase = floorY + fs * 0.06;
    for (var side = 0; side < 2; side++) {
      final zoneStart = side == 0 ? math.max(-fs * 0.15, 0.0) : rightStart;
      final zoneEnd = side == 0 ? leftEnd : math.min(W + fs * 0.15, W);
      final zone = zoneEnd - zoneStart;
      if (zone <= fs * 0.34) continue;
      final count = env.reduceMotion ? 1 : (zone > fs * 1.2 ? 3 : 2);
      for (var k = 0; k < count; k++) {
        final h1 = _hashUnit(side, 71 + k, 41, env.seed), h2 = _hashUnit(side, 72 + k, 42, env.seed), h3 = _hashUnit(side, 73 + k, 43, env.seed);
        final x = zoneStart + zone * ((k + 0.5 + (h1 - 0.5) * 0.35) / count);
        final maxH = _clearance(x, geo, heroBase);
        if (maxH <= fs * 0.5) continue;
        final height = maxH * (0.62 + 0.34 * h2) * (0.84 + 0.30 * beat) * (1 + m * 0.085 * math.sin(t * (2.0 + 1.3 * h1) + h2 * 14));
        final sway = math.sin(t * (1.15 + 0.9 * h2) + h3 * 9 + side) * fs * (0.26 + 0.20 * h1) * m + (side == 0 ? -1 : 1) * fs * 0.12 * (1 + 0.3 * beat);
        final width = fs * (0.34 + 0.20 * h1) * (0.90 + 0.16 * beat);
        _addFlame(farOuter, farMid, farCore, Offset(x, heroBase), width, height, sway, true);
      }
    }

    final blue = const RGBA(0.20, 0.50, 1.0).mix(c.highlight, 0.08);
    const whiteHot = RGBA(1.0, 0.97, 0.90);
    // Blue gas root and the white-hot seam at the floor.
    canvas.saveLayer(null, _add());
    final rootTop = floorY - fs * 0.28;
    canvas.drawRect(Rect.fromLTWH(0, rootTop, W, H - rootTop),
        Paint()
          ..shader = _vgrad(rootTop, H, [blue.alpha(0).color, blue.alpha(0.16 + 0.08 * beat).color, const RGBA(0.55, 0.75, 1.0).alpha(0.26 + 0.12 * beat).color, blue.alpha(0.05).color],
              const [0, 0.40, 0.72, 1]));
    canvas.drawLine(Offset(0, floorY + fs * 0.04), Offset(W, floorY + fs * 0.04),
        macStroke(whiteHot.alpha(0.30 + 0.14 * beat).color, math.max(1.2, fs * 0.055), cap: StrokeCap.round)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(1.2, fs * 0.06)));
    canvas.restore();
    // Furnace glow behind the wall.
    final fb = math.max(8.0, fs * 0.55);
    canvas.saveLayer(null, _add()
      ..imageFilter = ui.ImageFilter.blur(sigmaX: fb, sigmaY: fb, tileMode: TileMode.decal));
    canvas.drawOval(
        Rect.fromLTWH(-W * 0.10, geo.top + (H - geo.top) * 0.34, W * 1.20, (H - geo.top) * 0.95),
        Paint()
          ..shader = ui.Gradient.radial(Offset(W * 0.5, H * 0.92), math.max(W * 0.62, H * 0.8),
              [ember.alpha(0.16 + 0.10 * beat).color, amber.alpha(0.10 + 0.07 * beat).color, ember.alpha(0).color], const [0, 0.55, 1]));
    canvas.restore();
    // Far fire: one soft additive layer.
    final farBlur = math.max(2.0, fs * (env.lowPower ? 0.13 : 0.19));
    canvas.saveLayer(null, _add()
      ..imageFilter = ui.ImageFilter.blur(sigmaX: farBlur, sigmaY: farBlur, tileMode: TileMode.decal));
    canvas.drawPath(
        farOuter,
        Paint()
          ..shader = _vgrad(H, geo.top - fs * 0.2, [
            ember.alpha(0.48 * (0.8 + 0.3 * beat)).color,
            amber.alpha(0.56 * (0.8 + 0.3 * beat)).color,
            hot.alpha(0.52).color,
            amber.alpha(0).color,
          ], const [0, 0.42, 0.72, 1]));
    canvas.restore();
    canvas.saveLayer(null, _add());
    canvas.drawPath(farMid,
        Paint()..shader = _vgrad(H, geo.top - fs * 0.1, [hot.alpha(0.58 + 0.12 * beat).color, amber.alpha(0.52 + 0.10 * beat).color, rose.alpha(0).color], const [0, 0.48, 1]));
    canvas.drawPath(farCore, Paint()..shader = _vgrad(H, geo.top + fs * 0.5, [hot.alpha(0.72).color, amber.alpha(0.46).color, amber.alpha(0).color], const [0, 0.55, 1]));
    canvas.restore();

    // Near fire bed.
    final nearCount = math.max(10, ((W / (fs * 0.46)) * detail).floor());
    for (var i = 0; i < nearCount; i++) {
      final h1 = _hashUnit(i, 21, 51, env.seed), h2 = _hashUnit(i, 22, 52, env.seed), h3 = _hashUnit(i, 23, 53, env.seed);
      final x = -fs * 0.2 + (W + fs * 0.4) * (i + 0.5 + (h1 - 0.5) * 0.5) / nearCount;
      final baseY = H + fs * (0.12 + 0.10 * h3);
      final maxH = _clearance(x, geo, baseY);
      if (maxH <= fs * 0.22) continue;
      final body = (0.28 + 0.42 * math.pow(h2, 0.8)) * (0.90 + 0.24 * beat);
      final flick = 1 + m * (0.14 * math.sin(t * (3.2 + 2.1 * h1) + h2 * 13) + 0.06 * math.sin(t * 6.4 + h3 * 9));
      final height = math.min(maxH, maxH * body * flick + fs * 0.18 * beat);
      final sway = math.sin(t * (1.8 + 1.4 * h2) + h3 * 11) * fs * (0.14 + 0.16 * h1) * m + beat * fs * 0.04 * (h2 - 0.5);
      final width = fs * (0.16 + 0.15 * h1) * (0.86 + 0.22 * beat);
      _addFlame(nearOuter, nearMid, nearCore, Offset(x, baseY), width, height, sway, true);
    }
    canvas.saveLayer(null, _add());
    final nearTop = geo.top + fs * 0.5;
    canvas.drawPath(nearOuter, Paint()..shader = _vgrad(H, nearTop, [ember.alpha(0.42).color, amber.alpha(0.56).color, amber.alpha(0).color], const [0, 0.46, 1]));
    canvas.drawPath(nearMid, Paint()..shader = _vgrad(H, nearTop, [hot.alpha(0.72).color, amber.alpha(0.50).color, rose.alpha(0).color], const [0, 0.48, 1]));
    canvas.drawPath(nearCore, Paint()..shader = _vgrad(H, geo.top + fs * 0.8, [hot.alpha(0.86).color, amber.alpha(0.44).color, amber.alpha(0).color], const [0, 0.55, 1]));
    canvas.restore();

    canvas.saveLayer(null, _add());
    final rootH = fs * (0.58 + 0.22 * beat);
    canvas.drawRect(Rect.fromLTWH(0, H - rootH, W, rootH),
        Paint()
          ..shader = _vgrad(H - rootH, H, [blue.alpha(0).color, blue.alpha(0.08 + 0.04 * beat).color, blue.alpha(0.22 + 0.08 * beat).color, whiteHot.alpha(0.40 + 0.14 * beat).color],
              const [0, 0.35, 0.68, 1]));
    final embers = Path();
    final emberCount = env.reduceMotion ? 12 : (56 * detail).floor();
    for (var i = 0; i < emberCount; i++) {
      final a = _hashUnit(i, 311, 7, env.seed), b = _hashUnit(i, 312, 9, env.seed), c2 = _hashUnit(i, 313, 11, env.seed);
      final rise = (t * (0.28 + 0.45 * a) + c2).remainder(1.0);
      final x = W * a + math.sin(t * 0.8 + c2 * 12) * fs * 0.5;
      final y = H * (1.0 - 0.42 * b) - rise * fs * (0.25 + 0.75 * b);
      final r = math.max(0.55, fs * (0.008 + 0.014 * c2) * (0.7 + 0.5 * math.sin(math.pi * rise)));
      embers.addOval(Rect.fromCircle(center: Offset(x, y), radius: r));
    }
    canvas.drawPath(embers, Paint()..color = whiteHot.alpha(0.50 + 0.20 * beat).color);
    canvas.drawPath(embers, Paint()..color = amber.alpha(0.30).color);
    canvas.restore();
  }

  void _drawForegroundBed(Canvas canvas, FlamePrepared p, _Geo geo, double t, MacEnv env, double beat, double motion, double detail) {
    final W = env.W, H = env.H, fs = p.fontSize;
    final c = env.colors;
    final amber = const RGBA(1.0, 0.55, 0.17).mix(c.highlight, 0.34);
    final ember = const RGBA(1.0, 0.24, 0.10).mix(c.highlight, 0.22);
    final top = H - fs * 1.08;
    canvas.drawRect(Rect.fromLTWH(0, top, W, fs * 1.45),
        Paint()..shader = _vgrad(top, top + fs * 1.45, [ember.alpha(0).color, ember.alpha(0.20 + 0.08 * beat).color, amber.alpha(0.32 + 0.10 * beat).color], const [0, 0.58, 1]));
    final sparks = ((env.reduceMotion ? 6.0 : (env.lowPower ? 14.0 : 30.0)) * detail).floor();
    final path = Path();
    for (var i = 0; i < sparks; i++) {
      final a = _hashUnit(i, 41, 91, env.seed), b = _hashUnit(i, 42, 92, env.seed), c2 = _hashUnit(i, 43, 93, env.seed);
      final x = W * (0.02 + 0.96 * a) + math.sin(t * (0.8 + b) + c2 * 8) * fs * 0.18 * motion;
      final lift = (b * 0.8 + 0.05) * fs * (0.8 + 0.4 * beat);
      final y = H - lift + math.sin(t * 1.9 + a * 10) * fs * 0.04 * motion;
      path.addOval(Rect.fromCircle(center: Offset(x, y), radius: fs * (0.012 + 0.022 * c2 * c2)));
    }
    canvas.saveLayer(null, _add());
    canvas.drawPath(path, Paint()..color = amber.alpha(0.48 + 0.14 * beat).color);
    canvas.restore();
  }

  void _drawForegroundSparks(Canvas canvas, FlamePrepared p, _Geo geo, double t, MacEnv env, double beat, double motion, double detail) {
    final fs = p.fontSize;
    final c = env.colors;
    final hot = const RGBA(1.0, 0.95, 0.84).mix(c.text, 0.14);
    final amber = const RGBA(1.0, 0.54, 0.17).mix(c.highlight, 0.34);
    final count = ((env.reduceMotion ? 8.0 : (env.lowPower ? 16.0 : 42.0)) * detail).floor();
    if (count <= 0) return;
    final path = Path();
    for (var i = 0; i < count; i++) {
      final a = _hashUnit(i, 91, 131, env.seed), b = _hashUnit(i, 92, 132, env.seed), c2 = _hashUnit(i, 93, 133, env.seed);
      final period = 1.8 + 2.4 * a;
      final age = (t * (0.75 + 0.45 * b) + c2 * period).remainder(period);
      final life = age / period;
      final x = geo.W * (0.02 + 0.96 * (a < 0.5 ? c2 : 0.52 + 0.46 * c2)) + math.sin(t * 0.9 + a * 12) * fs * 0.35 * motion;
      final y = geo.H * (0.92 - 1.02 * life) + math.sin(t * 1.3 + b * 9) * fs * 0.12 * motion;
      final fade = math.sin(math.pi * life) * (0.55 + 0.35 * c2) * (0.75 + 0.25 * beat);
      if (fade <= 0.02) continue;
      path.addOval(Rect.fromCircle(center: Offset(x, y), radius: fs * (0.012 + 0.022 * c2 * c2) * (0.7 + 0.5 * fade)));
    }
    canvas.saveLayer(null, _add());
    canvas.drawPath(path, Paint()..color = hot.alpha(0.42).color);
    canvas.drawPath(path, Paint()..color = amber.alpha(0.26).color);
    canvas.restore();
  }

  static void _addFlame(Path outer, Path mid, Path core, Offset base, double width, double height, double sway, bool hot) {
    final tip = Offset(base.dx + sway, base.dy - height);
    _addTongue(outer, base, width * 1.38, tip, sway * 0.38, width * 0.42);
    _addTongue(mid, Offset(base.dx, base.dy + width * 0.08), width * 0.78, Offset(base.dx + sway * 0.80, base.dy - height * 0.86), sway * 0.22, width * 0.20);
    _addTongue(core, Offset(base.dx, base.dy + width * 0.16), width * 0.42, Offset(base.dx + sway * 0.58, base.dy - height * (hot ? 0.66 : 0.56)), sway * 0.12,
        width * 0.10);
  }

  static void _addTongue(Path path, Offset base, double width, Offset tip, double lean, double curl) {
    final left = Offset(base.dx - width, base.dy), right = Offset(base.dx + width, base.dy);
    final dy = tip.dy - base.dy;
    final shoulderY = base.dy + dy * 0.28, waistY = base.dy + dy * 0.56, neckY = base.dy + dy * 0.80;
    final waistL = Offset(base.dx - width * 0.48 + lean * 0.45 - curl * 0.25, waistY);
    final waistR = Offset(base.dx + width * 0.48 + lean * 0.45 + curl * 0.20, waistY);
    path
      ..moveTo(left.dx, left.dy)
      ..cubicTo(left.dx - width * 0.44 + lean * 0.35, shoulderY, waistL.dx - width * 0.26, waistY - dy * 0.12, waistL.dx, waistL.dy)
      ..cubicTo(waistL.dx + curl * 0.55, neckY, tip.dx - width * 0.22 + curl * 0.70, tip.dy - dy * 0.08, tip.dx, tip.dy)
      ..cubicTo(tip.dx + width * 0.20 + curl * 0.35, tip.dy - dy * 0.08, waistR.dx + curl * 0.25, neckY, waistR.dx, waistR.dy)
      ..cubicTo(waistR.dx + width * 0.28, waistY - dy * 0.12, right.dx + width * 0.42 + lean * 0.25, shoulderY, right.dx, right.dy)
      ..quadraticBezierTo(base.dx, base.dy + width * 0.36, left.dx, left.dy)
      ..close();
  }

  // MARK: - Words

  void _drawLine(Canvas canvas, _FLine line, _Geo geo, FlamePrepared p, double t, MacEnv env, double beat, double motion, double detail, bool isPrevious) {
    final opacity = geo.enter * (1 - geo.exit) * (isPrevious ? 0.72 : 1.0) * (1 - 0.10 * geo.exit);
    if (opacity <= 0.008) return;
    final c = env.colors;
    final fs = p.fontSize;
    final hot = const RGBA(1.0, 0.97, 0.90).mix(c.text, 0.14);
    final amber = const RGBA(1.0, 0.56, 0.20).mix(c.highlight, 0.35);
    final ember = const RGBA(1.0, 0.23, 0.11).mix(c.highlight, 0.22);
    final rose = const RGBA(1.0, 0.30, 0.22).mix(c.secondary, 0.18);
    final unlit = c.text.mix(c.secondary, 0.58).alpha(0.34);
    final halfGlyph = geo.halfGlyph;
    final centerX = geo.centerX, cy = geo.cy;
    final scale = 1.0 + 0.025 * geo.enter - 0.025 * geo.exit;
    final baselineOff = (p.ascent - p.descent) / 2;

    canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, opacity.clamp(0.0, 1.0)));
    canvas.translate(centerX, cy);
    canvas.scale(scale);
    canvas.translate(-centerX, -cy);

    final energy = (0.42 + 0.58 * beat) * geo.enter * (1 - geo.exit);
    final blockCenter = Offset(centerX, cy);
    final lineW = math.max(geo.textRight - geo.textLeft, fs * 2.4);
    final haloR = math.max(lineW * 0.62, fs * 3.8);
    canvas.drawOval(Rect.fromLTWH(blockCenter.dx - haloR, blockCenter.dy - haloR * 0.42, haloR * 2, haloR * 0.84),
        Paint()
          ..shader = ui.Gradient.radial(blockCenter, haloR, [amber.alpha(0.16 + 0.07 * energy).color, ember.alpha(0.055 + 0.03 * energy).color, ember.alpha(0).color], const [0, 0.5, 1]));

    final jetOuter = Path(), jetMid = Path();
    final wordEmbers = [Path(), Path(), Path()];
    final wordJetBase = math.max(geo.textBottom + fs * 0.16, geo.floorY - fs * 0.06);
    final jetLimit = geo.safeBottom + fs * 0.04;
    for (var wi = 0; wi < line.words.length; wi++) {
      final w = line.words[wi];
      if (t < w.word.start - 0.24) continue;
      final heat = _heat(w.word, t, line.exit);
      if (heat <= 0.02) continue;
      final burst = _ignition(w.word, t);
      final ox = centerX + w.x, oy = geo.rowY(w.row);
      final intensity = heat * (0.30 + 0.70 * burst) * (isPrevious ? 0.45 : 1.0);
      final jetCount = env.reduceMotion ? 2 : (env.lowPower ? 3 : 5);
      for (var k = 0; k < jetCount; k++) {
        final h1 = _hashUnit(line.index, wi, 300 + k, env.seed), h2 = _hashUnit(line.index, wi, 330 + k, env.seed), h3 = _hashUnit(line.index, wi, 360 + k, env.seed);
        final uPos = (k + 0.5 + (h1 - 0.5) * 0.5) / jetCount;
        final flank = k == 0 ? -fs * 0.22 : (k == 1 ? w.width + fs * 0.22 : -fs * 0.10 + (w.width + fs * 0.20) * uPos);
        final x = ox + flank;
        final baseY = wordJetBase + fs * (0.06 + 0.12 * h3);
        final maxH = math.max(0.0, baseY - jetLimit);
        if (maxH <= fs * 0.12) continue;
        final flare = (0.24 + 0.48 * burst + 0.20 * heat) * (0.80 + 0.42 * beat);
        final height = math.min(maxH, fs * (0.30 + 0.60 * h2) * flare * (1 + 0.12 * math.sin(t * (4.0 + 2.3 * h1) + h2 * 9)));
        final sway = math.sin(t * (3.4 + 2.1 * h2) + h3 * 12) * fs * (0.10 + 0.10 * h1) * motion;
        final width = fs * (0.10 + 0.10 * h1) * (0.7 + 0.5 * intensity);
        _addTongue(jetOuter, Offset(x, baseY), width * 1.25, Offset(x + sway, baseY - height), sway * 0.3, width * 0.3);
        _addTongue(jetMid, Offset(x, baseY + width * 0.08), width * 0.72, Offset(x + sway * 0.75, baseY - height * 0.82), sway * 0.2, width * 0.14);
      }
      final emberCount = env.reduceMotion ? 5 : (env.lowPower ? 10 : 20);
      for (var k = 0; k < emberCount; k++) {
        final h1 = _hashUnit(line.index, wi, 400 + k, env.seed), h2 = _hashUnit(line.index, wi, 450 + k, env.seed), h3 = _hashUnit(line.index, wi, 500 + k, env.seed);
        final period = 1.35 + 1.75 * h1;
        final elapsed = math.max(0.0, t - w.word.start + 0.12);
        final age = (elapsed + h2 * period).remainder(period);
        final life = clamp01(age / period);
        final spawnX = ox + w.width * (0.04 + 0.92 * h3) + (h1 - 0.5) * fs * 0.12;
        final drift = math.sin(age * (1.25 + 1.65 * h2) + h1 * 15 + wi) * fs * (0.13 + 0.18 * h2) * motion;
        final x = spawnX + drift * (0.35 + life);
        final y = (oy + halfGlyph + fs * 0.02) - age * fs * (0.62 + 0.62 * h2) + math.cos(age * 1.6 + h3 * 9) * fs * 0.05 * motion;
        final fade = math.sin(math.pi * life) * (0.62 + 0.32 * burst) * (0.55 + 0.45 * heat);
        if (fade <= 0.02) continue;
        final r = fs * (0.010 + 0.022 * h1 * h1) * (0.8 + 0.5 * burst);
        wordEmbers[math.min(2, (fade * 3).floor())].addOval(Rect.fromCircle(center: Offset(x, y), radius: r));
      }
    }
    if (!jetOuter.getBounds().isEmpty) {
      canvas.saveLayer(null, _add());
      canvas.drawPath(jetOuter,
          Paint()..shader = _vgrad(geo.floorY, jetLimit - fs, [ember.alpha(0.42 * (0.8 + 0.3 * beat)).color, amber.alpha(0.54 * (0.8 + 0.3 * beat)).color, amber.alpha(0).color], const [0, 0.48, 1]));
      canvas.drawPath(jetMid, Paint()..shader = _vgrad(geo.floorY, jetLimit - fs, [hot.alpha(0.78).color, amber.alpha(0.50).color, rose.alpha(0).color], const [0, 0.50, 1]));
      canvas.restore();
    }

    // Bloom for every glyph that has begun burning.
    if (!env.reduceMotion) {
      final bloom = amber.alpha(0.46 + 0.16 * beat).color;
      final key = 'flb|${(bloom.a * 64).round()}|${bloom.toARGB32() & 0xFFFFFF}';
      final q = bloom.withValues(alpha: (bloom.a * 64).roundToDouble() / 64);
      final blurPaint = Paint()
        ..color = q
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(1.4, fs * 0.15));
      var any = false;
      for (final w in line.words) {
        if (smoothstep(w.word.start - 0.12, w.word.start + 0.05, t) <= 0.01) continue;
        if (!any) {
          canvas.saveLayer(null, _add());
          any = true;
        }
        MacText.drawOnBaselineWith(canvas, w.word.text, p.font, blurPaint, key, Offset(centerX + w.x, geo.rowY(w.row) + baselineOff));
      }
      if (any) canvas.restore();
    }

    var heldClips = 0;
    for (final w in line.words) {
      final w0 = w.word;
      final ox = centerX + w.x, oy = geo.rowY(w.row);
      final at = Offset(ox, oy + baselineOff);
      final lit = smoothstep(w0.start - 0.12, w0.start + 0.05, t);
      final progress = lit <= 0 ? 0.0 : clamp01((t - w0.start + 0.08) / math.max(w0.end - w0.start, 0.12));
      final burst = _ignition(w0, t);
      final heat = _heat(w0, t, line.exit);
      MacText.drawOnBaseline(canvas, w0.text, p.font, const Color.fromRGBO(0, 0, 0, 0.42), at.translate(0, fs * 0.045));
      MacText.drawOnBaseline(canvas, w0.text, p.font, unlit.color, at);
      final box = Rect.fromLTRB(ox - fs * 0.3, oy - halfGlyph - fs * 0.6, ox + w.width + fs * 0.3, oy + halfGlyph + fs * 0.6);
      if (progress >= 0.999) {
        _gradientText(canvas, w0.text, p.font, at, box,
            _vgrad(oy + halfGlyph, oy - halfGlyph, [hot.color, hot.mix(amber, 0.20 + 0.12 * beat).color, c.highlight.mix(amber, 0.42).color], const [0, 0.44, 1]));
        MacText.drawOnBaseline(canvas, w0.text, p.font, const RGBA(1, 0.985, 0.95).alpha(0.30 + 0.12 * heat).color, at);
        final rim = const RGBA(1, 0.93, 0.75).alpha(_q(0.22 + 0.10 * heat)).color;
        MacText.drawOnBaselineWith(
            canvas, w0.text, p.font, macStroke(rim, math.max(0.6, fs * 0.018), join: StrokeJoin.round), 'flr|${rim.toARGB32()}|${fs.toStringAsFixed(1)}', at);
      } else if (progress > 0.001) {
        final edge = ox - fs * 0.10 + (w.width + fs * 0.20) * progress;
        final yTop = oy - halfGlyph - fs * 0.42;
        final yHeight = (halfGlyph + fs * 0.42) * 2;
        // As on the Mac, the karaoke clip is never lifted: every later word of the line (and
        // the word embers) stays inside it until that word is sung (clipToLayer on the shared
        // context in FlameStyle.drawLine).
        canvas.save();
        heldClips++;
        canvas.clipRect(Rect.fromLTWH(ox - fs * 0.14, yTop, math.max(0, edge - (ox - fs * 0.14)), yHeight));
        _gradientText(canvas, w0.text, p.font, at, box,
            _vgrad(oy + halfGlyph, oy - halfGlyph, [hot.color, hot.mix(amber, 0.22).color, c.highlight.mix(amber, 0.44).color], const [0, 0.48, 1]));
        final wx = math.max(ox, math.min(ox + w.width, edge));
        final wr = fs * (0.16 + 0.07 * burst);
        canvas.drawOval(Rect.fromLTWH(wx - wr, oy - halfGlyph * 0.9 - wr * 1.7, wr * 2, halfGlyph * 1.8 + wr * 3.4),
            Paint()
              ..shader = ui.Gradient.radial(Offset(wx, oy), math.max(wr * 1.8, halfGlyph), [const RGBA(1, 0.98, 0.90).alpha(0.82).color, amber.alpha(0.38).color, amber.alpha(0).color],
                  const [0, 0.5, 1]));
      }
      if (burst > 0.02 && !env.reduceMotion && !isPrevious) {
        final ringAge = t - w0.start;
        if (ringAge >= 0 && ringAge < 0.42) {
          final r = fs * (0.24 + 1.15 * Ease.outCubic(ringAge / 0.42));
          final ringAlpha = (1 - smoothstep(0.20, 0.42, ringAge)) * 0.30;
          canvas.drawOval(Rect.fromLTWH(ox + w.width * 0.5 - r, oy - r * 0.62, r * 2, r * 1.24), macStroke(amber.alpha(ringAlpha).color, math.max(0.8, fs * 0.030)));
        }
      }
    }

    canvas.saveLayer(null, _add());
    final cols = [rose, amber, hot];
    for (var i = 0; i < 3; i++) {
      canvas.drawPath(wordEmbers[i], Paint()..color = cols[i].alpha(0.34 + 0.20 * i).color);
    }
    canvas.restore();
    for (var i = 0; i < heldClips; i++) {
      canvas.restore();
    }
    canvas.restore();
  }

  static double _q(double a) => (a.clamp(0.0, 1.0) * 64).roundToDouble() / 64;

  /// Text filled with a shader: the glyphs as a mask, the gradient composited into them.
  static void _gradientText(Canvas canvas, String text, MacFont font, Offset at, Rect box, Shader shader) {
    canvas.saveLayer(box, Paint());
    MacText.drawOnBaseline(canvas, text, font, const Color(0xFFFFFFFF), at);
    canvas.drawRect(
        box,
        Paint()
          ..shader = shader
          ..blendMode = BlendMode.srcIn);
    canvas.restore();
  }
}
