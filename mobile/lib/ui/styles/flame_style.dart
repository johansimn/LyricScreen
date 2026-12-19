// ignore_for_file: library_private_types_in_public_api
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/album_colors.dart';
import '../../core/models.dart';
import '../color_utils.dart';
import 'effect_stage.dart';
import 'fx_kit.dart';
import 'mac_kit.dart';

/// Flame, ported from FlameStyle.swift: each lyric line hangs in the dark above a real fire. A bed
/// of glowing coals runs along the bottom; out of it rise turbulent flame sheets coloured like a
/// flame really is (a pale yellow-white core at the root, orange bodies, deep red tips), their
/// outlines pushed by noise that travels up the flame, so tongues lick, neck and tear off as
/// flamelets. Brightness and height flicker on several time scales, smoke rises off the tips,
/// sparks fly up cooling from yellow to red, and the firelight lights the words from below.
///
/// The lyrics feed the fire, frame for frame as on the Mac: a sung word heats like metal (white-hot
/// as it is sung, cooling to a warm glow), its letters lick with small flames, the fire under it
/// flares and throws sparks, and every new line arrives with a surge. Flames stay below a clear gap
/// under the words and rise tall only beside them.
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
  FlamePrepared(this.lines, this.font, this.fontSize, this.ascent, this.descent, this.lineHeight, this.unit, this.fire);
  final List<_FLine> lines;
  final MacFont font;
  final double fontSize, ascent, descent, lineHeight, unit;

  /// Size of the fire: the room between the words and the bottom.
  final double fire;
}

class _Geo {
  _Geo(this.W, this.H, this.top, this.fs, this.halfGlyph, this.lineHeight, this.centerX, this.cy, this.rows, this.enter, this.exit, this.isPrevious,
      this.textLeft, this.textRight, this.textTop, this.textBottom);
  final double W, H, top, fs, halfGlyph, lineHeight, centerX, cy;
  final int rows;
  final double enter, exit;
  final bool isPrevious;
  final double textLeft, textRight, textTop, textBottom;
  double rowY(int row) => cy + (row - (rows - 1) / 2) * lineHeight;
}

class _Corridor {
  const _Corridor(this.left, this.right, this.bottom);
  final double left, right, bottom;
}

class _Flare {
  const _Flare(this.x, this.sigma, this.a);
  final double x, sigma, a;
}

class _Activity {
  final flares = <_Flare>[];
  double surge = 0;
  double flare(double x) {
    var s = 0.0;
    for (final f in flares) {
      final d = (x - f.x) / f.sigma;
      s += f.a * math.exp(-d * d);
    }
    return s;
  }
}

class _Flame {
  const _Flame(this.x, this.base, this.halfW, this.height, this.heat, this.sway, this.limit, this.speed, this.phase, this.seed, this.layers);
  final double x, base, halfW, height, heat, sway, limit, speed, phase;
  final int seed;
  final int layers;
}

/// A colour at full float precision (faint additive light loses too much in 8 bits).
Color _fc(RGBA c) => Color.from(alpha: c.a.clamp(0.0, 1.0), red: c.r.clamp(0.0, 1.0), green: c.g.clamp(0.0, 1.0), blue: c.b.clamp(0.0, 1.0));

Paint _plus() => Paint()..blendMode = BlendMode.plus;

double _tanh(double x) {
  final e = math.exp(2 * x);
  return (e - 1) / (e + 1);
}

class FlameStyle extends MacStyle<FlamePrepared> {
  const FlameStyle();

  @override
  String get id => 'flame';

  static const enterLead = 0.44, exitTail = 1.0, igniteLead = 1.0, igniteTime = 1.6, wordLife = 1.8, surgeLife = 2.6;

  @override
  FlamePrepared prepare(MacTimeline tl, MacEnv env) {
    final W = env.W, H = env.H;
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
    final top = env.topInset;
    final room = H - (top + math.max(H - top, 1.0) * 0.425 + (m.ascent + m.descent) * 0.5 + fontSize * 0.44);
    return FlamePrepared(lines, font, fontSize, m.ascent, m.descent, lineHeight, unit, math.max(fontSize * 0.8, room / 2.6));
  }

  @override
  FrameDemand demand(FlamePrepared p, double t, MacEnv env) {
    if (p.lines.isEmpty) return const FrameIdle(null);
    final last = p.lines.last;
    final start = _fireStart(p);
    if (t < start) return FrameIdle(start);
    if (t > last.exit + exitTail) return const FrameIdle(null);
    final slow = env.lowPower || env.reduceMotion;
    return FrameAnimating(_lively(p, t) ? (slow ? 60 : 120) : (slow ? 24 : 60));
  }

  // MARK: - Timing

  static double _fireStart(FlamePrepared p) => math.max(0, (p.lines.isEmpty ? 0 : p.lines.first.enter) - igniteLead);

  static int _lineOnStage(FlamePrepared p, double t) {
    final i = _lastEntered(p, t);
    if (i < 0 || t > p.lines[i].exit + exitTail) return -1;
    return i;
  }

  static int _lastEntered(FlamePrepared p, double t) {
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
    return lo - 1;
  }

  static bool _lively(FlamePrepared p, double t) {
    final i = _lastEntered(p, t);
    if (i < 0) return false;
    for (var j = math.max(0, i - 1); j <= i; j++) {
      final l = p.lines[j];
      if (l.words.isNotEmpty) {
        final s0 = l.words.first.word.start;
        if (t >= s0 - 0.2 && t <= s0 + surgeLife) return true;
      }
      for (final w in l.words) {
        if (t >= w.word.start - 0.2 && t <= math.max(w.word.end, w.word.start + wordLife)) return true;
      }
    }
    return false;
  }

  static (double, double) _fireLevel(FlamePrepared p, double t) {
    if (p.lines.isEmpty) return (0, 0);
    final first = p.lines.first, last = p.lines.last;
    final start = _fireStart(p);
    final grow = smoothstep(start, math.max(start + igniteTime, first.enter + 0.4), t) * (1 - smoothstep(last.exit, last.exit + exitTail, t));
    var level = grow;
    final i = _lastEntered(p, t);
    if (i >= 0 && i + 1 < p.lines.length) {
      final gap = smoothstep(p.lines[i].exit, p.lines[i].exit + 1.5, t) * (1 - smoothstep(p.lines[i + 1].enter - 0.8, p.lines[i + 1].enter, t));
      level *= 1 - 0.3 * gap;
    }
    return (grow, level);
  }

  static double _flicker(double tt, int seed) =>
      0.78 + 0.12 * valueNoise(tt * 0.7, seed + 11) + 0.07 * valueNoise(tt * 2.3 + 4.1, seed + 12) + 0.05 * valueNoise(tt * 6.1 + 9.7, seed + 13);

  static _Activity _activity(FlamePrepared p, double t, double W) {
    final a = _Activity();
    final i = _lastEntered(p, t);
    if (i < 0) return a;
    for (var j = math.max(0, i - 1); j <= i; j++) {
      final l = p.lines[j];
      for (final w in l.words) {
        final age = t - w.word.start;
        if (!(age > 0 && age < wordLife)) continue;
        final k = Attack.light(age, tau: 0.05) * math.exp(-age / 0.55) * smoothstep(wordLife, wordLife * 0.6, age);
        a.flares.add(_Flare(W / 2 + w.x + w.width / 2, p.fontSize * 0.9 + w.width * 0.5, k));
      }
      if (l.words.isEmpty) continue;
      final s0 = l.words.first.word.start;
      final age = t - s0;
      if (age > 0 && age < surgeLife) {
        final gap = j > 0 ? s0 - p.lines[j - 1].lastWordEnd : 4.0;
        final strength = 0.6 + 0.4 * smoothstep(0.3, 3, gap);
        a.surge += strength * Attack.light(age, tau: 0.1) * math.exp(-age / 0.9) * smoothstep(surgeLife, surgeLife * 0.55, age);
      }
    }
    return a;
  }

  // MARK: - Stage geometry

  static double _baseCenterY(FlamePrepared p, MacEnv env) => env.topInset + math.max(env.H - env.topInset, 1.0) * 0.425;

  static (double, double) _extent(_FLine line, FlamePrepared p) {
    var minX = double.infinity, maxX = -double.infinity;
    for (final w in line.words) {
      minX = math.min(minX, w.x);
      maxX = math.max(maxX, w.x + w.width);
    }
    if (!minX.isFinite) {
      minX = -p.fontSize;
      maxX = p.fontSize;
    }
    return (minX, maxX);
  }

  static _Geo _layout(_FLine line, FlamePrepared p, MacEnv env, double t, bool isPrevious) {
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
    final cy = _baseCenterY(p, env) + shift;
    final halfGlyph = (p.ascent + p.descent) * 0.5;
    final (minX, maxX) = _extent(line, p);
    final centerX = env.W / 2;
    final rowTop = cy - (line.rows - 1) / 2 * p.lineHeight;
    final rowBottom = cy + (line.rows - 1) / 2 * p.lineHeight;
    final pad = p.fontSize * 0.16;
    return _Geo(env.W, env.H, env.topInset, p.fontSize, halfGlyph, p.lineHeight, centerX, cy, line.rows, enter, exit, isPrevious, centerX + minX - pad,
        centerX + maxX + pad, rowTop - halfGlyph - p.fontSize * 0.04, rowBottom + halfGlyph + p.fontSize * 0.10);
  }

  static _Corridor _settledCorridor(_FLine line, FlamePrepared p, MacEnv env) {
    final (minX, maxX) = _extent(line, p);
    final halfGlyph = (p.ascent + p.descent) * 0.5;
    final rowBottom = _baseCenterY(p, env) + (line.rows - 1) / 2 * p.lineHeight;
    final pad = p.fontSize * 0.16;
    return _Corridor(env.W / 2 + minX - pad, env.W / 2 + maxX + pad, rowBottom + halfGlyph + p.fontSize * 0.10 + p.fontSize * 0.34);
  }

  static _Corridor _corridor(FlamePrepared p, double t, MacEnv env) {
    final i = math.max(_lastEntered(p, t), 0);
    final cur = _settledCorridor(p.lines[i], p, env);
    if (i == 0) return cur;
    final prev = _settledCorridor(p.lines[i - 1], p, env);
    final k = smoothstep(p.lines[i].enter, p.lines[i].enter + 0.7, t);
    return _Corridor(prev.left + (cur.left - prev.left) * k, prev.right + (cur.right - prev.right) * k, prev.bottom + (cur.bottom - prev.bottom) * k);
  }

  static double _capY(double x, _Corridor c, FlamePrepared p, double H, double top) {
    final fs = p.fontSize;
    final dx = math.max(math.max(c.left - x, x - c.right), 0.0);
    final r = smoothstep(fs * 0.35, fs * 2.8, dx);
    final side = top + (H - top) * 0.20;
    return c.bottom + (math.min(side, c.bottom) - c.bottom) * r;
  }

  // MARK: - Frame

  @override
  void paint(Canvas canvas, Size size, FlamePrepared p, double t, MacEnv env) {
    if (p.lines.isEmpty) return;
    final last = p.lines.last;
    if (t < _fireStart(p) || t > last.exit + exitTail) return;
    final pal = _FlamePalette(env.colors, env.album);
    final rm = env.reduceMotion;
    final tt = rm ? t * 0.3 : t;
    final detail = env.lowPower ? 0.6 : 1.0;
    final (grow, level) = _fireLevel(p, t);
    final act = _activity(p, t, env.W);
    final light = level * _flicker(tt, env.seed) * (1 + 0.22 * act.surge);
    final corridor = _corridor(p, t, env);
    final top = env.topInset;

    final current = _lineOnStage(p, t);
    final visible = <(_FLine, _Geo)>[];
    if (current >= 0) {
      if (current > 0) {
        final prev = p.lines[current - 1];
        if (t < prev.exit + exitTail) visible.add((prev, _layout(prev, p, env, t, true)));
      }
      final line = p.lines[current];
      visible.add((line, _layout(line, p, env, t, false)));
    }

    _drawBackdrop(canvas, p, env, top, pal, light);
    _drawSmoke(canvas, p, env, corridor, top, tt, pal, level, detail);
    for (final (_, geo) in visible) {
      _drawVeil(canvas, geo, p, pal);
    }
    // The window stage lays its white title and family label over the bottom-left of the
    // preview: the fire burns low there, and that corner is kept smoky.
    final corner = !env.fullScreen && env.W >= 900 ? math.max(620 * math.max(p.unit, 0.8), env.H * 1.20).toDouble() : 0.0;
    final flames = _mainFlames(p, env, corridor, top, tt, act, grow, light, detail, !rm, corner);
    if (!rm) {
      for (final (line, geo) in visible) {
        flames.addAll(_wordFlames(line, geo, p, env, t, tt));
      }
    }
    _drawFire(canvas, p, env, flames, top, pal, light, tt);
    _drawBed(canvas, p, env, tt, pal, light, detail);
    _drawSparks(canvas, p, env, t, tt, pal, level, visible, detail, rm);
    for (final (line, geo) in visible) {
      _drawLine(canvas, line, geo, p, t, pal, light);
    }
    _drawBokeh(canvas, p, env, tt, pal, level, rm);

    if (corner > 0) {
      final reach = corner;
      canvas.save();
      canvas.translate(0, env.H);
      canvas.scale(1, 0.36);
      canvas.drawRect(
          Rect.fromLTWH(0, -reach, reach, reach),
          Paint()
            ..shader = ui.Gradient.radial(Offset.zero, reach, [
              const RGBA(0.02, 0.01, 0.01, 0.66).color,
              const RGBA(0.02, 0.01, 0.01, 0.52).color,
              const RGBA(0.02, 0.01, 0.01, 0.22).color,
              const RGBA(0.02, 0.01, 0.01, 0).color,
            ], const [0, 0.42, 0.74, 1]));
      canvas.restore();
    }
  }

  // MARK: - Night, smoke and veil

  static void _drawBackdrop(Canvas canvas, FlamePrepared p, MacEnv env, double top, _FlamePalette pal, double light) {
    final W = env.W, H = env.H;
    canvas.drawRect(
        Rect.fromLTWH(0, 0, W, H),
        Paint()
          ..shader = ui.Gradient.linear(
              Offset.zero, Offset(0, H), [_fc(pal.skyTop.alpha(0.62)), _fc(pal.skyMid.alpha(0.80)), _fc(pal.skyLow.alpha(0.92))], const [0, 0.55, 1]));
    final rx = W * 0.78, ry = math.max(H - top, 1.0) * 0.95;
    canvas.save();
    canvas.translate(W / 2, H + p.fire * 0.5);
    canvas.scale(1, ry / rx);
    canvas.drawCircle(
        Offset.zero,
        rx,
        _plus()
          ..shader = ui.Gradient.radial(Offset.zero, rx, [
            _fc(pal.glow.alpha(math.min(1, 0.30 * light))),
            _fc(pal.glow.alpha(math.min(1, 0.15 * light))),
            _fc(pal.glow.alpha(math.min(1, 0.05 * light))),
            _fc(pal.glow.alpha(0)),
          ], const [0, 0.35, 0.7, 1]));
    canvas.restore();
  }

  static double _windAt(double tt, int seed) => (valueNoise(tt * 0.11 + 3.3, seed + 9) - 0.5) * 0.16;

  static void _drawSmoke(Canvas canvas, FlamePrepared p, MacEnv env, _Corridor corridor, double top, double tt, _FlamePalette pal, double level, double detail) {
    final W = env.W, H = env.H, fz = p.fire;
    final count = ((env.reduceMotion ? 10.0 : 20.0) * detail).toInt();
    final wind = _windAt(tt, env.seed);
    for (var i = 0; i < count; i++) {
      final (a, b, _) = hash3(i, 91, 5, env.seed);
      final period = 6.0 + 5.0 * a;
      final phase = tt + b * period;
      final cycle = (phase / period).floor();
      final life = (phase - cycle * period) / period;
      final (xr, sr, kr) = hash3(i, cycle, 92, env.seed);
      final x0 = W * (-0.05 + 1.1 * xr);
      final base = H + fz * 0.05;
      final y0 = base - (base - _capY(x0, corridor, p, H, top)) * (0.55 + 0.3 * kr);
      final y = y0 - life * (y0 - top + fz) * 0.95;
      final x = x0 + (wind * 2.5 + 0.9 * (valueNoise(life * 1.3 + i * 2.7, env.seed + 93) - 0.5)) * fz * 3 * life;
      final r = fz * (0.8 + 2.6 * life) * (0.8 + 0.4 * sr);
      final alpha = 0.12 * math.pow(math.sin(math.pi * life), 1.5) * level;
      if (alpha <= 0.003) continue;
      final col = pal.smokeLit.mix(pal.smokeHigh, smoothstep(0, 0.7, life));
      canvas.save();
      canvas.translate(x, y);
      canvas.scale(0.8, 1.3);
      canvas.drawCircle(
          Offset.zero,
          r,
          Paint()
            ..shader = ui.Gradient.radial(
                Offset.zero, r, [_fc(col.alpha(alpha)), _fc(col.alpha(alpha * 0.6)), _fc(col.alpha(alpha * 0.2)), _fc(col.alpha(0))], const [0, 0.45, 0.75, 1]));
      canvas.restore();
    }
  }

  static void _drawVeil(Canvas canvas, _Geo geo, FlamePrepared p, _FlamePalette pal) {
    final presence = geo.enter * (1 - geo.exit) * (geo.isPrevious ? 0.8 : 1);
    if (presence <= 0.01) return;
    final fs = p.fontSize;
    final w = math.max(geo.textRight - geo.textLeft + fs * 1.6, fs * 4);
    final h = math.max(geo.textBottom - geo.textTop + fs * 1.1, fs * 2.4);
    canvas.drawOval(
        Rect.fromLTWH(geo.centerX - w / 2, (geo.textTop + geo.textBottom) / 2 - h / 2, w, h),
        Paint()
          ..color = _fc(pal.skyTop.alpha(0.42 * presence))
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(10, fs * 0.30)));
  }

  // MARK: - Fire

  static List<_Flame> _mainFlames(
      FlamePrepared p, MacEnv env, _Corridor corridor, double top, double tt, _Activity act, double grow, double light, double detail, bool motion, double corner) {
    final W = env.W, H = env.H, fs = p.fontSize, fz = p.fire;
    final base = H + fz * 0.05;
    final wind = _windAt(tt, env.seed);
    final out = <_Flame>[];
    const rows = [(0.62, 0.55, 2.0, 1.2, 1, 2), (0.40, 1.0, 1.6, 1.0, 2, 3)];
    for (final (spacing, rowHeat, tall, wide, salt, layers) in rows) {
      final step = fz * spacing / detail;
      final n = ((W + fz * 1.2) / step).ceil();
      for (var i = 0; i < n; i++) {
        final (a, b, c) = hash3(i, salt, 71, env.seed);
        final x = -fz * 0.6 + (i + 0.5 + 0.7 * (a - 0.5)) * step;
        final limit = _capY(x, corridor, p, H, top);
        final cap = base - limit;
        if (cap <= fs * 0.3) continue;
        final fseed = env.seed + (salt * 4099 + i) * 0x9E3779B9;
        final group = valueNoise(x / (fz * 2.2) + salt * 3.7, env.seed + 50);
        final flick = 0.80 + 0.16 * valueNoise(tt * 0.9 + i * 1.37, fseed + 5) + 0.10 * valueNoise(tt * 2.9 + i * 2.11, fseed + 6) - 0.04;
        final flare = act.flare(x);
        final lick = math.pow(valueNoise(tt * 0.6 + i * 3.1, fseed + 7), 3).toDouble();
        var h = cap * tall * (0.35 + 0.65 * math.pow(group, 1.5)) * (0.7 + 0.5 * b) * (flick + 0.6 * lick);
        h *= (motion ? 1 + 0.55 * flare + 0.35 * act.surge : 1) * (0.25 + 0.75 * grow);
        h = cap * 1.05 * _tanh(h / (cap * 1.05));
        final calm = corner > 0 ? smoothstep(corner * 0.25, corner, x) : 1.0;
        h *= 0.45 + 0.55 * calm;
        final halfW = (fz * 0.10 + 0.13 * h) * (0.75 + 0.5 * c) * wide * (1 + 0.15 * flare);
        final shimmer = 0.8 + 0.3 * valueNoise(tt * 2.1 + i * 1.9, fseed + 8);
        final sway = (valueNoise(tt * 0.3 + i * 0.71, fseed + 4) - 0.5) * 0.25 * h + wind * h;
        out.add(_Flame(x, base + fz * 0.04 * b, halfW, h, rowHeat * light * shimmer * (1 + 0.6 * flare) * (0.25 + 0.75 * calm), sway, limit, 2.4 + 0.8 * c,
            a * 37.1, fseed, layers));
      }
    }
    return out;
  }

  static List<_Flame> _wordFlames(_FLine line, _Geo geo, FlamePrepared p, MacEnv env, double t, double tt) {
    final presence = geo.enter * (1 - geo.exit);
    if (presence <= 0.05) return const [];
    final fs = p.fontSize;
    final out = <_Flame>[];
    for (var wi = 0; wi < line.words.length; wi++) {
      final w = line.words[wi];
      final age = t - w.word.start;
      final dur = math.max(w.word.end - w.word.start, 0.12);
      if (!(age > 0 && age < dur + 0.9)) continue;
      final k = Attack.light(age, tau: 0.06) * (1 - smoothstep(dur, dur + 0.9, age)) * presence;
      if (k <= 0.01) continue;
      final ox = geo.centerX + w.x;
      final edge = ox + w.width * clamp01(age / dur);
      final oy = geo.rowY(w.row);
      final n = math.max(1, (w.width / (fs * 0.26)).toInt());
      for (var j = 0; j < n; j++) {
        final (a, b, c) = hash3(line.index * 64 + wi, j, 131, env.seed);
        final x = ox + w.width * (j + 0.5 + 0.5 * (a - 0.5)) / n;
        if (!(x < edge)) continue;
        final lick = smoothstep(0.25, 0.75, valueNoise(tt * 1.3 + j * 2.7 + wi * 5.1, env.seed + 133));
        final near = 0.45 + 0.55 * math.exp(-math.max(0, edge - x) / (fs * 1.5));
        final h = fs * (0.25 + 0.6 * b) * k * lick * near;
        if (h <= fs * 0.06) continue;
        out.add(_Flame(x, oy - geo.halfGlyph * 0.25, fs * (0.07 + 0.04 * c), h, 0.85 * k, (valueNoise(tt * 0.8 + j, env.seed + 132) - 0.5) * 0.3 * h, -1e9,
            3.0 + 0.8 * c, a * 23.3, env.seed + (line.index * 977 + wi * 31 + j) * 0x2545F491, 3));
      }
    }
    return out;
  }

  static const _outerStops = [0.0, 0.25, 0.5, 0.72, 0.9, 1.0];
  static const _bodyStops = [0.0, 0.25, 0.5, 0.7];
  static const _coreStops = [0.0, 0.12, 0.26, 0.36];

  static List<Color> _outerColors(_FlamePalette pal, double h) => [
        _fc(pal.orange.alpha(math.min(1, 0.42 * h))),
        _fc(pal.orange.mix(pal.red, 0.5).alpha(math.min(1, 0.42 * h))),
        _fc(pal.red.alpha(math.min(1, 0.42 * h))),
        _fc(pal.deep.alpha(math.min(1, 0.38 * h))),
        _fc(pal.deep.alpha(math.min(1, 0.16 * h))),
        _fc(pal.deep.alpha(0)),
      ];

  static List<Color> _bodyColors(_FlamePalette pal, double h) => [
        _fc(pal.yellow.mix(pal.orange, 0.35).alpha(math.min(1, 0.40 * h))),
        _fc(pal.orange.alpha(math.min(1, 0.32 * h))),
        _fc(pal.orange.mix(pal.red, 0.4).alpha(math.min(1, 0.16 * h))),
        _fc(pal.red.alpha(0)),
      ];

  static List<Color> _coreColors(_FlamePalette pal, double h) => [
        _fc(pal.core.alpha(math.min(1, 0.70 * h))),
        _fc(pal.yellow.alpha(math.min(1, 0.45 * h))),
        _fc(pal.yellow.alpha(math.min(1, 0.12 * h))),
        _fc(pal.orange.alpha(0)),
      ];

  static void _drawFire(Canvas canvas, FlamePrepared p, MacEnv env, List<_Flame> flames, double top, _FlamePalette pal, double light, double tt) {
    final fs = p.fontSize, H = env.H, W = env.W;
    final n = env.lowPower ? 14 : 20;
    final shapes = <(_Flame, Path, Path, Path)>[];
    final all = Path();
    var fireTop = H;
    for (final f in flames) {
      if (!(f.height > fs * 0.05 && f.heat > 0.005)) continue;
      final (o, m, c) = _flameShape(f, tt, n);
      shapes.add((f, o, m, c));
      all.addPath(o, Offset.zero);
      fireTop = math.min(fireTop, f.base - f.height * 1.2);
    }
    if (shapes.isEmpty) return;

    final glowBlur = p.fire * 0.40;
    canvas.saveLayer(
        Rect.fromLTRB(0, math.max(0, fireTop - glowBlur * 3), W, H),
        _plus()..imageFilter = ui.ImageFilter.blur(sigmaX: glowBlur, sigmaY: glowBlur));
    canvas.drawPath(
        all,
        _plus()
          ..shader = ui.Gradient.linear(Offset(0, H), Offset(0, top + (H - top) * 0.15),
              [_fc(pal.orange.alpha(math.min(1, 0.34 * light))), _fc(pal.red.alpha(math.min(1, 0.20 * light))), _fc(pal.red.alpha(0))], const [0, 0.5, 1]));
    canvas.restore();

    final bodyBlur = math.max(1.0, p.fire * 0.04);
    canvas.saveLayer(
        Rect.fromLTRB(0, math.max(0, fireTop - bodyBlur * 3), W, H),
        _plus()..imageFilter = ui.ImageFilter.blur(sigmaX: bodyBlur, sigmaY: bodyBlur));
    for (final (f, o, m, core) in shapes) {
      final a = Offset(0, f.base), b = Offset(0, f.base - f.height * 1.2);
      canvas.drawPath(o, _plus()..shader = ui.Gradient.linear(a, b, _outerColors(pal, f.heat), _outerStops));
      canvas.drawPath(m, _plus()..shader = ui.Gradient.linear(a, b, _bodyColors(pal, f.heat), _bodyStops));
      if (f.layers > 2) canvas.drawPath(core, _plus()..shader = ui.Gradient.linear(a, b, _coreColors(pal, f.heat), _coreStops));
    }
    canvas.restore();
  }

  /// FlameStyle.flameShape: width and centre line pushed by noise travelling up the flame.
  static (Path, Path, Path) _flameShape(_Flame f, double tt, int n) {
    const sMax = 1.2;
    final xs = List<double>.filled(n, 0), ys = List<double>.filled(n, 0);
    final wo = List<double>.filled(n, 0), wm = List<double>.filled(n, 0), wc = List<double>.filled(n, 0);
    final wander = 0.5 * f.halfW + 0.16 * f.height;
    for (var j = 0; j < n; j++) {
      final s = sMax * j / (n - 1);
      final q = s * 2.0 - tt * f.speed;
      final m = valueNoise(q + f.phase, f.seed);
      final m2 = valueNoise(q * 2.2 + f.phase * 1.7 - tt * 0.8, f.seed + 1);
      final d = (s - 0.15) / 0.18;
      final prof = math.pow(math.max(0.0, 1 - s / sMax), 0.7) * (0.85 + 0.4 * math.exp(-d * d));
      final y = f.base - s * f.height;
      final w = f.halfW * (prof * (0.38 + 0.82 * m + 0.22 * m2) - 0.40 * smoothstep(0.35, 1.15, s) - 1.6 * smoothstep(f.limit + 0.22 * f.height, f.limit, y));
      final lat = wander *
          math.pow(s, 1.2) *
          (1.5 * (valueNoise(s * 1.2 - tt * 1.5 + f.phase * 2.3, f.seed + 2) - 0.5) + 0.7 * (valueNoise(s * 3.0 - tt * 3.3 + f.phase * 3.1, f.seed + 3) - 0.5));
      xs[j] = f.x + lat + f.sway * math.pow(s, 1.5);
      ys[j] = y;
      wo[j] = w;
      wm[j] = w * 0.62 - f.halfW * 0.20 * smoothstep(0.15, 0.7, s);
      wc[j] = w * 0.42 - f.halfW * 0.40 * smoothstep(0.0, 0.5, s);
    }
    final eps = f.halfW * 0.03;
    return (_runs(xs, ys, wo, eps), _runs(xs, ys, wm, eps), _runs(xs, ys, wc, eps));
  }

  static Path _runs(List<double> xs, List<double> ys, List<double> ws, double eps) {
    final path = Path();
    final n = ws.length;
    Offset crossing(int a, int b) {
      final f = (eps - ws[a]) / (ws[b] - ws[a]);
      return Offset(xs[a] + (xs[b] - xs[a]) * f, ys[a] + (ys[b] - ys[a]) * f);
    }

    var j = 0;
    while (j < n) {
      if (!(ws[j] > eps)) {
        j++;
        continue;
      }
      final s = j;
      while (j + 1 < n && ws[j + 1] > eps) {
        j++;
      }
      final e = j;
      final pts = <Offset>[];
      if (s > 0) pts.add(crossing(s - 1, s));
      for (var k = s; k <= e; k++) {
        pts.add(Offset(xs[k] - ws[k], ys[k]));
      }
      pts.add(e < n - 1 ? crossing(e + 1, e) : Offset(xs[e], ys[e]));
      for (var k = e; k >= s; k--) {
        pts.add(Offset(xs[k] + ws[k], ys[k]));
      }
      _addSmooth(path, pts);
      j = e + 1;
    }
    return path;
  }

  static void _addSmooth(Path path, List<Offset> pts) {
    final n = pts.length;
    if (n < 3) return;
    Offset mid(Offset a, Offset b) => Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
    final m0 = mid(pts[n - 1], pts[0]);
    path.moveTo(m0.dx, m0.dy);
    for (var i = 0; i < n; i++) {
      final m = mid(pts[i], pts[(i + 1) % n]);
      path.quadraticBezierTo(pts[i].dx, pts[i].dy, m.dx, m.dy);
    }
    path.close();
  }

  // MARK: - Coal bed

  static double _bedTop(double x, FlamePrepared p, MacEnv env) {
    final fz = p.fire;
    return env.H - fz * (0.10 + 0.12 * valueNoise(x / (fz * 0.5), env.seed + 60) + 0.05 * valueNoise(x / (fz * 0.17), env.seed + 61));
  }

  static void _drawBed(Canvas canvas, FlamePrepared p, MacEnv env, double tt, _FlamePalette pal, double light, double detail) {
    final W = env.W, H = env.H, fz = p.fire;
    final step = math.max(2.0, fz * 0.12);
    final ridge = <Offset>[];
    var x = -2.0;
    while (x < W + step) {
      ridge.add(Offset(x, _bedTop(x, p, env)));
      x += step;
    }
    final bed = Path()..moveTo(-2, H + 2);
    for (final pt in ridge) {
      bed.lineTo(pt.dx, pt.dy);
    }
    bed
      ..lineTo(ridge.isEmpty ? W : ridge.last.dx, H + 2)
      ..close();
    canvas.drawPath(bed, Paint()..color = _fc(pal.char));
    final rim = Path()..addPolygon(ridge, false);
    canvas.drawPath(
        rim,
        _plus()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.0, fz * 0.03)
          ..color = _fc(pal.orange.alpha(math.min(1, 0.40 * light))));
    final count = (W / (fz * 0.22) * detail).toInt();
    for (var i = 0; i < count; i++) {
      final (a, b, k) = hash3(i, 61, 3, env.seed);
      final cx = (i + a) * W / math.max(count, 1);
      final cy = _bedTop(cx, p, env) + fz * (0.03 + 0.10 * b);
      final r = fz * (0.04 + 0.07 * k);
      final nz = valueNoise(tt * (0.35 + 0.4 * k) + i * 1.91, env.seed + 62);
      final pulse = 0.35 + 0.65 * nz * nz;
      final col = pal.red.mix(pal.yellow, 0.7 * pulse);
      final alpha = math.min(1.0, (0.25 + 0.6 * pulse) * light);
      canvas.save();
      canvas.translate(cx, cy);
      canvas.scale(1.6, 1);
      canvas.drawCircle(
          Offset.zero, r, _plus()..shader = ui.Gradient.radial(Offset.zero, r, [_fc(col.alpha(alpha)), _fc(col.alpha(alpha * 0.4)), _fc(col.alpha(0))], const [0, 0.5, 1]));
      canvas.restore();
    }
  }

  // MARK: - Sparks

  static void _drawSparks(Canvas canvas, FlamePrepared p, MacEnv env, double t, double tt, _FlamePalette pal, double level, List<(_FLine, _Geo)> visible,
      double detail, bool rm) {
    final W = env.W, H = env.H, fz = p.fire;
    final wind = _windAt(tt, env.seed);
    final buckets = List.generate(12, (_) => Path());

    void add(int i, double age, double life, double x0, double y0, double v0, double vT, double vx, bool big, double fade) {
      if (!(age > 0 && age < life)) return;
      Offset pos(double a) {
        const tau = 0.35;
        final y = y0 - (vT * a + (v0 - vT) * tau * (1 - math.exp(-a / tau)));
        final x = x0 +
            vx * 0.5 * (1 - math.exp(-a / 0.5)) +
            wind * a * fz * 1.6 +
            fz * 0.9 * (valueNoise(a * 1.1 + i * 3.3, env.seed + 84) - 0.5) * a +
            fz * 0.12 * math.sin(a * (3 + 2.5 * (i % 7) / 7) + i);
        return Offset(x, y);
      }

      final head = pos(age), tail = pos(math.max(0, age - 0.022));
      final temp = 1 - age / life;
      final alpha = smoothstep(0, 0.06, age) * (1 - smoothstep(life * 0.7, life, age)) * fade * (0.75 + 0.25 * math.sin(age * 23 + i * 1.7));
      if (!(alpha > 0.04 && head.dy > -fz && head.dy < H + fz)) return;
      final colour = temp > 0.62 ? 2 : (temp > 0.3 ? 1 : 0);
      final bucket = colour * 4 + (big ? 2 : 0) + (alpha > 0.5 ? 1 : 0);
      buckets[bucket]
        ..moveTo(tail.dx, tail.dy)
        ..lineTo(head.dx, head.dy);
    }

    final ambient = ((rm ? 20.0 : 56.0) * detail).toInt();
    for (var i = 0; i < ambient; i++) {
      final (a, b, d) = hash3(i, 81, 7, env.seed);
      final period = 2.2 + 2.6 * a;
      final phase = tt + b * period;
      final cycle = (phase / period).floor();
      final age = phase - cycle * period;
      final (xr, vr, lr) = hash3(i, cycle, 83, env.seed);
      final life = period * (0.35 + 0.4 * lr);
      add(i, age, life, W * (-0.02 + 1.04 * xr), H - fz * (0.2 + 0.6 * d), fz * (2.5 + 3 * vr), fz * (0.5 + 0.7 * d), 0, lr > 0.8, level);
    }
    if (!rm) {
      for (final (line, geo) in visible) {
        final presence = geo.enter * (1 - geo.exit);
        for (var wi = 0; wi < line.words.length; wi++) {
          final w = line.words[wi];
          final age = t - w.word.start;
          if (!(age > 0 && age < wordLife)) continue;
          final count = (10 * detail).toInt();
          for (var k = 0; k < count; k++) {
            final (a, b, c) = hash3(line.index * 64 + wi, k, 87, env.seed);
            final x0 = geo.centerX + w.x + w.width * (-0.1 + 1.2 * a);
            add(1000 + line.index * 97 + wi * 13 + k, age - 0.03 * (k % 4), wordLife * (0.55 + 0.4 * c), x0, H - fz * (0.5 + 0.9 * b), fz * (5 + 4 * c),
                fz * (1.2 + 0.8 * b), fz * 2.4 * (a - 0.5), c > 0.7, presence);
          }
        }
      }
    }
    final cols = [pal.red, pal.orange, pal.yellow.mix(pal.core, 0.5)];
    for (var k = 0; k < 12; k++) {
      final width = (k ~/ 2) % 2 == 1 ? math.max(1.2, fz * 0.030) : math.max(0.8, fz * 0.018);
      canvas.drawPath(
          buckets[k],
          _plus()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = width
            ..color = _fc(cols[k ~/ 4].alpha(k % 2 == 1 ? 0.9 : 0.45)));
    }
  }

  static void _drawBokeh(Canvas canvas, FlamePrepared p, MacEnv env, double tt, _FlamePalette pal, double level, bool rm) {
    final W = env.W, H = env.H, fz = p.fire;
    final count = rm ? 2 : (env.lowPower ? 3 : 6);
    for (var i = 0; i < count; i++) {
      final (a, b, k) = hash3(i, 95, 3, env.seed);
      final period = 7.0 + 4.0 * a;
      final phase = tt + k * period;
      final cycle = (phase / period).floor();
      final life = (phase - cycle * period) / period;
      final (xr, _, _) = hash3(i, cycle, 96, env.seed);
      final side = xr < 0.5 ? 0.02 + 0.40 * xr : 0.78 + 0.40 * (xr - 0.5);
      final x = W * side + math.sin(life * 5 + i) * fz * 0.4;
      final y = H * (1.02 - 0.75 * life);
      final r = fz * (0.07 + 0.10 * b);
      final alpha = 0.30 * math.sin(math.pi * life) * level;
      if (alpha <= 0.005) continue;
      canvas.drawCircle(
          Offset(x, y),
          r,
          _plus()
            ..shader = ui.Gradient.radial(Offset(x, y), r, [_fc(pal.orange.mix(pal.yellow, 0.4).alpha(alpha)), _fc(pal.orange.alpha(alpha * 0.7)), _fc(pal.orange.alpha(0))],
                const [0, 0.6, 1]));
    }
  }

  // MARK: - Words

  static double _wordHeat(MacWord w, double t) {
    final on = Attack.light(t - w.start);
    return on * (0.22 + 0.78 * math.exp(-math.max(0, t - w.end) / 0.9));
  }

  static RGBA _litColor(_FlamePalette pal, double heat) => pal.lit.mix(pal.whiteHot, math.pow(clamp01(heat), 1.6).toDouble());

  static RGBA _glowColor(_FlamePalette pal, double heat) {
    final h = clamp01(heat);
    return pal.red.mix(pal.orange, h).mix(pal.yellow, h * h * 0.6);
  }

  void _drawLine(Canvas canvas, _FLine line, _Geo geo, FlamePrepared p, double t, _FlamePalette pal, double light) {
    final opacity = geo.enter * (1 - geo.exit) * (geo.isPrevious ? 0.8 : 1);
    if (opacity <= 0.008) return;
    final fs = p.fontSize, halfGlyph = geo.halfGlyph;
    final scale = 1 + 0.02 * geo.enter - 0.02 * geo.exit;
    final feather = fs * 0.12;
    final baselineOff = (p.ascent - p.descent) / 2;

    final placed = <(_FWord, double, double, double, double, double, bool)>[];
    for (final w in line.words) {
      final ox = geo.centerX + w.x, oy = geo.rowY(w.row);
      final on = Attack.light(t - w.word.start);
      final prog = clamp01((t - w.word.start) / math.max(w.word.end - w.word.start, 0.12));
      final edge = ox + w.width * prog + feather * on;
      placed.add((w, ox, oy, on, edge, _wordHeat(w.word, t), on > 0 && edge - feather >= ox + w.width + 1));
    }
    final bounds = Rect.fromLTRB(geo.textLeft - fs * 2, geo.textTop - fs * 1.5, geo.textRight + fs * 2, geo.textBottom + fs * 1.5);

    canvas.saveLayer(bounds, Paint()..color = Color.fromRGBO(0, 0, 0, opacity.clamp(0.0, 1.0)));
    canvas.translate(geo.centerX, geo.cy);
    canvas.scale(scale);
    canvas.translate(-geo.centerX, -geo.cy);

    // The sung letters glow like hot metal.
    final gb = fs * 0.20;
    canvas.saveLayer(bounds, _plus()..imageFilter = ui.ImageFilter.blur(sigmaX: gb, sigmaY: gb));
    for (final (w, ox, oy, on, edge, heat, _) in placed) {
      if (on <= 0) continue;
      canvas.save();
      canvas.clipRect(Rect.fromLTRB(ox - fs, -1e5, edge, 1e5));
      MacText.drawOnBaseline(canvas, w.word.text, p.font, _fc(_glowColor(pal, heat).alpha(math.min(1, 0.20 + 0.55 * heat))), Offset(ox, oy + baselineOff));
      canvas.restore();
    }
    canvas.restore();

    for (final (w, ox, oy, on, edge, heat, done) in placed) {
      final at = Offset(ox, oy + baselineOff);
      if (!done) MacText.drawOnBaseline(canvas, w.word.text, p.font, pal.unsung.color, at);
      if (on <= 0) continue;
      final lit = _litColor(pal, heat).color;
      if (done) {
        MacText.drawOnBaseline(canvas, w.word.text, p.font, lit, at);
        continue;
      }
      final box = Rect.fromLTRB(ox - feather * 2, oy - fs * 1.2, ox + w.width + feather * 3, oy + fs * 1.2);
      canvas.saveLayer(box, Paint());
      MacText.drawOnBaseline(canvas, w.word.text, p.font, lit, at);
      canvas.drawRect(
          box,
          Paint()
            ..blendMode = BlendMode.dstIn
            ..shader = ui.Gradient.linear(Offset(edge - feather, 0), Offset(edge + feather, 0), const [Color(0xFFFFFFFF), Color(0x00FFFFFF)]));
      canvas.restore();
    }

    // Firelight from below.
    canvas.saveLayer(bounds, _plus());
    for (final (w, ox, oy, _, _, _, _) in placed) {
      MacText.drawOnBaseline(canvas, w.word.text, p.font, const Color(0xFFFFFFFF), Offset(ox, oy + baselineOff));
    }
    final fl0 = _fc(pal.firelight.alpha(math.min(1, 0.34 * light))), fl1 = _fc(pal.firelight.alpha(0));
    for (var r = 0; r < line.rows; r++) {
      final oy = geo.rowY(r);
      final y0 = r == 0 ? bounds.top - fs : oy - geo.lineHeight / 2;
      final y1 = r == line.rows - 1 ? bounds.bottom + fs : oy + geo.lineHeight / 2;
      canvas.drawRect(
          Rect.fromLTRB(bounds.left - fs, y0, bounds.right + fs, y1),
          Paint()
            ..blendMode = BlendMode.srcIn
            ..shader = ui.Gradient.linear(Offset(0, oy + halfGlyph), Offset(0, oy - halfGlyph), [fl0, fl1]));
    }
    canvas.restore();

    // The hottest point is the leading edge of the word being sung.
    for (final (w, ox, oy, on, edge, _, done) in placed) {
      if (!(on > 0 && !done)) continue;
      final e = edge - feather;
      final box = Rect.fromLTRB(ox - fs * 0.5, oy - fs * 1.2, ox + w.width + fs * 0.5, oy + fs * 1.2);
      canvas.saveLayer(box, _plus());
      MacText.drawOnBaseline(canvas, w.word.text, p.font, const Color(0xFFFFFFFF), Offset(ox, oy + baselineOff));
      final hot = pal.whiteHot;
      canvas.drawRect(
          box,
          Paint()
            ..blendMode = BlendMode.srcIn
            ..shader = ui.Gradient.linear(Offset(e - fs * 0.45, 0), Offset(e + feather * 1.6, 0), [_fc(hot.alpha(0)), _fc(hot.alpha(0.55 * on)), _fc(hot.alpha(0))],
                const [0, 0.75, 1]));
      canvas.restore();
    }
    canvas.restore();
  }
}

double _wrapHue(double h) => h - h.floorToDouble();

double _hueDelta(double a, double b) {
  var d = _wrapHue(b - a);
  if (d > 0.5) d -= 1;
  return d;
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

/// FlamePalette: a flame's own colours, leaning a little to a warm album, and the night around it.
class _FlamePalette {
  factory _FlamePalette(LyricColors colors, AlbumBackground? background) {
    final hl = RGBA(colors.highlight.r, colors.highlight.g, colors.highlight.b);
    var (hue, sat, _) = _hsvOf(hl);
    if (sat < 0.15 && background != null) {
      for (final c in [background.light, background.surface]) {
        final v = _hsvOf(RGBA(c.r, c.g, c.b));
        if (v.$2 >= 0.15) {
          hue = v.$1;
          sat = v.$2;
          break;
        }
      }
    }
    final pull = (background == null ? 0.35 : 0.9) * smoothstep(0.12, 0.45, sat);
    double near(double c, double w) {
      final d = _hueDelta(hue, c).abs() / w;
      return math.exp(-d * d);
    }

    final warm = math.min(1.0, near(0.07, 0.09) + near(0.0, 0.05));
    final rose = pull * near(0.92, 0.06);
    final lean = pull * warm * _hueDelta(0.07, hue).clamp(-0.06, 0.06);
    RGBA shift(RGBA c, double k, double toward) {
      final (h, s, v) = _hsvOf(c);
      return rgbaHsv(_wrapHue(h + lean * k - rose * 0.035 * toward), s, v);
    }

    const core = RGBA(1.0, 0.95, 0.82);
    final yellow = shift(const RGBA(1.0, 0.80, 0.38), 0.6, 0);
    final orange = shift(const RGBA(1.0, 0.50, 0.10), 1.0, 0.4);
    final red = shift(const RGBA(0.92, 0.24, 0.05), 1.0, 1.0);
    final deep = shift(const RGBA(0.55, 0.08, 0.03), 1.0, 1.2);

    RGBA toLum(RGBA c, double l) {
      final cur = math.max(0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b, 1e-4);
      final k = l / cur;
      return RGBA(math.min(1, c.r * k), math.min(1, c.g * k), math.min(1, c.b * k));
    }

    var top = const RGBA(0.010, 0.009, 0.016), mid = const RGBA(0.030, 0.016, 0.016), low = const RGBA(0.080, 0.030, 0.016);
    var high = const RGBA(0.16, 0.15, 0.17);
    if (background != null) {
      final sh = RGBA(background.shadow.r, background.shadow.g, background.shadow.b);
      final su = RGBA(background.surface.r, background.surface.g, background.surface.b);
      top = top.mix(toLum(sh.mix(su, 0.4), 0.016), 0.85);
      mid = mid.mix(toLum(su, 0.026), 0.55);
      low = low.mix(toLum(su.mix(orange, 0.5), 0.05), 0.3);
      high = high.mix(toLum(su, 0.15), 0.4);
    }
    return _FlamePalette._(
      core: core,
      yellow: yellow,
      orange: orange,
      red: red,
      deep: deep,
      glow: orange.mix(red, 0.35),
      firelight: const RGBA(1.0, 0.62, 0.28).mix(orange, 0.3),
      smokeLit: const RGBA(0.36, 0.24, 0.18),
      smokeHigh: high,
      skyTop: top,
      skyMid: mid,
      skyLow: low,
      char: const RGBA(0.035, 0.020, 0.016),
      unsung: colors.text.mix(colors.secondary, 0.7),
      lit: const RGBA(1.0, 0.72, 0.40).mix(yellow, 0.25).mix(RGBA(colors.text.r, colors.text.g, colors.text.b), 0.18),
      whiteHot: const RGBA(1.0, 0.95, 0.80),
    );
  }

  const _FlamePalette._({
    required this.core,
    required this.yellow,
    required this.orange,
    required this.red,
    required this.deep,
    required this.glow,
    required this.firelight,
    required this.smokeLit,
    required this.smokeHigh,
    required this.skyTop,
    required this.skyMid,
    required this.skyLow,
    required this.char,
    required this.unsung,
    required this.lit,
    required this.whiteHot,
  });

  final RGBA core, yellow, orange, red, deep, glow, firelight, smokeLit, smokeHigh, skyTop, skyMid, skyLow, char, unsung, lit, whiteHot;
}
