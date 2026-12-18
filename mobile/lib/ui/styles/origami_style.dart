// ignore_for_file: library_private_types_in_public_api
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../color_utils.dart';
import 'effect_stage.dart';
import 'fx_kit.dart';
import 'mac_kit.dart';

/// Origami, ported from OrigamiStyle.swift: a paper world where every word unfolds from a folded
/// sheet. Letters carry faceted creases, cut-paper edges and a soft shadow, then fold away into a
/// crane, plane, star or boat while paper flyers cross the stage. The Mac folds glyph outlines;
/// here each letter is its own text mask with the same facets, creases and fold.
class OrigamiStage extends StatelessWidget {
  const OrigamiStage({super.key, required this.args});
  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) => MacStyleStage<OrigamiPrepared>(style: const OrigamiStyle(), args: args);
}

class _Tri {
  _Tri(this.a, this.b, this.c, this.shade);
  final Offset a, b, c;
  final double shade;
}

class _Fold {
  _Fold(this.a, this.b, this.light);
  final Offset a, b;
  final bool light;
}

class _Glyph {
  _Glyph(this.text, this.x, this.box, this.tris, this.creases);
  final String text;
  final double x; // pen position (left of the advance) in the word
  final Rect box;
  final List<_Tri> tris;
  final List<_Fold> creases;
}

class _OWord {
  _OWord(this.text, this.start, this.end, this.width, this.height, this.cx, this.cy, this.glyphs, this.grain, this.phase);
  final String text;
  final double start, end, width, height, cx, cy;
  final List<_Glyph> glyphs;
  final List<_Fold> grain;
  final double phase;
}

class _Figure {
  _Figure(this.words, this.center, this.enter, this.exit, this.exitKind, this.exitDir);
  final List<_OWord> words;
  final Offset center;
  final double enter, exit;
  final int exitKind;
  final double exitDir;
}

class _Bit {
  _Bit(this.x, this.y, this.size, this.rotation, this.phase, this.speed);
  final double x, y, size, rotation, phase, speed;
}

enum _Kind { crane, plane, star, boat }

class _Flyer {
  _Flyer(this.kind, this.y, this.scale, this.period, this.phase, this.direction, this.tilt, this.wobble, this.tint);
  final _Kind kind;
  final double y, scale, period, phase, direction, tilt, wobble, tint;
}

class OrigamiPrepared {
  OrigamiPrepared(this.figures, this.bits, this.flyers, this.unit, this.font, this.ascent, this.starts, this.firstEvent, this.lastEvent);
  final List<_Figure> figures;
  final List<_Bit> bits;
  final List<_Flyer> flyers;
  final double unit;
  final MacFont font;
  final double ascent;
  final List<double> starts;
  final double firstEvent, lastEvent;
}

class _Paper {
  _Paper(MacEnv env)
      : highlight = env.colors.highlight,
        light = const RGBA(1, 1, 1).mix(env.colors.text, 0.28),
        mid = env.colors.text.mix(env.colors.highlight, 0.22),
        warm = env.colors.highlight.mix(const RGBA(1, 1, 1), 0.30),
        deep = env.colors.highlight.mix(const RGBA(0, 0, 0, 1), 0.46) {
    ink = deep.mix(const RGBA(0.025, 0.025, 0.055, 1), 0.76);
  }
  final RGBA highlight, light, mid, warm, deep;
  late final RGBA ink;
}

const _clear = Color(0x00000000);
const _tall = 'bdfhiklt';
const _descending = 'gjpqy';

Path _poly(List<Offset> pts, {bool close = true}) {
  final q = Path()..moveTo(pts[0].dx, pts[0].dy);
  for (final p in pts.skip(1)) {
    q.lineTo(p.dx, p.dy);
  }
  if (close) q.close();
  return q;
}

class OrigamiStyle extends MacStyle<OrigamiPrepared> {
  const OrigamiStyle();

  @override
  String get id => 'origami';

  static const enterLead = 0.78, wordLead = 0.70, foldTime = 0.64, exitTime = 0.72;

  @override
  OrigamiPrepared prepare(MacTimeline tl, MacEnv env) {
    final W = env.W, H = env.H;
    final topInset = env.topInset;
    final usableH = math.max(H - topInset, 1.0);
    final unit = math.max(math.min(math.min(W / 1512, H / 560), env.maxContentScale), 0.24);
    final fontSize = math.max(11.0, (76 * unit * env.sizeScale).roundToDouble());
    final font = MacFont.lyric(env.font, fontSize);
    final metrics = MacText.measure('Mg', font);
    final ascent = metrics.ascent, descent = metrics.descent;
    final wordH = math.max(ascent + descent, fontSize);
    final space = MacText.measure(' ', font).width;
    final maxWidth = W * (env.fullScreen ? 0.82 : 0.80);
    final rowGap = fontSize * 0.36;
    final blockCenterY = topInset + usableH * (env.fullScreen ? 0.51 : 0.50);
    final figures = <_Figure>[];
    final starts = <double>[];
    final events = <double>[];
    for (var li = 0; li < tl.lines.length; li++) {
      final line = tl.lines[li];
      final words = [for (final w in line.words) if (w.text.trim().isNotEmpty) w];
      if (words.isEmpty) continue;
      final display = [for (final w in words) w.text.trim()];
      final widths = [for (final d in display) MacText.measure(d, font).width];
      final gap = math.max(space * 0.95, fontSize * 0.24);
      final rows = <List<int>>[], rowWidths = <double>[];
      var current = <int>[];
      var currentWidth = 0.0;
      for (var i = 0; i < words.length; i++) {
        final addition = current.isEmpty ? widths[i] : gap + widths[i];
        if (current.isNotEmpty && currentWidth + addition > maxWidth) {
          rows.add(current);
          rowWidths.add(currentWidth);
          current = [i];
          currentWidth = widths[i];
        } else {
          current.add(i);
          currentWidth += addition;
        }
      }
      if (current.isNotEmpty) {
        rows.add(current);
        rowWidths.add(currentWidth);
      }
      final blockHeight = rows.length * wordH + math.max(rows.length - 1, 0) * rowGap;
      final top = blockCenterY - blockHeight / 2;
      final placed = <_OWord>[];
      for (var row = 0; row < rows.length; row++) {
        final rowTop = top + row * (wordH + rowGap);
        final cy = rowTop + wordH / 2 - blockCenterY;
        var cursor = -rowWidths[row] / 2;
        for (final i in rows[row]) {
          final w = words[i];
          final glyphs = _glyphShapes(display[i], font, fontSize, ascent, env.seed, li, i);
          final rng = SeededRandom(env.seed, li * 131 + i * 17 + 0x0A11);
          final grain = <_Fold>[];
          for (var g = 0; g < (env.lowPower ? 8 : 20); g++) {
            final gx = rng.range(0.06, 0.94) * widths[i];
            final gy = rng.range(0.10, 0.90) * wordH;
            final len = rng.range(2.0, 7.5) * unit;
            final tilt = rng.range(-0.55, 0.55);
            grain.add(_Fold(Offset(gx, gy), Offset(gx + len * math.cos(tilt), gy + len * math.sin(tilt)), rng.unit() > 0.45));
          }
          placed.add(_OWord(display[i], w.start, w.end, widths[i], wordH, cursor + widths[i] / 2, cy, glyphs, grain, rng.range(0, 6.283)));
          cursor += widths[i] + gap;
        }
      }
      final enter = math.min(line.start, words.first.start) - enterLead;
      final lastWordEnd = words.map((w) => w.end).reduce(math.max);
      final exit = li + 1 < tl.lines.length ? math.max(enter + 0.95, tl.lines[li + 1].start - 0.94) : math.max(lastWordEnd + 1.20, enter + 1.25);
      figures.add(_Figure(placed, Offset(W / 2, blockCenterY), enter, exit, li % 4, li.isEven ? 1 : -1));
      starts.add(enter);
      events.add(enter - 0.35);
      for (final w in placed) {
        events
          ..add(w.start - wordLead)
          ..add(w.end);
      }
      events
        ..add(exit)
        ..add(exit + exitTime + 1.05);
    }
    final bitRng = SeededRandom(env.seed, 0x0A16A11);
    final bits = [
      for (var i = 0; i < (env.lowPower ? 14 : (env.fullScreen ? 42 : 28)); i++)
        _Bit(bitRng.range(-0.05, 1.05), bitRng.range(0.04, 0.96), bitRng.range(4, 13) * unit, bitRng.range(0, 6.28), bitRng.range(0, 6.28), bitRng.range(0.16, 0.58))
    ];
    final flyRng = SeededRandom(env.seed, 0x0F1E5);
    const kinds = [_Kind.plane, _Kind.crane, _Kind.star, _Kind.boat, _Kind.plane, _Kind.star, _Kind.crane, _Kind.plane, _Kind.boat, _Kind.star, _Kind.crane, _Kind.plane];
    final flyers = <_Flyer>[];
    final flyerCount = env.lowPower ? 5 : (env.fullScreen ? 11 : 8);
    for (var i = 0; i < flyerCount; i++) {
      final kind = kinds[i % kinds.length];
      final topLane = i.isOdd;
      final (lo, hi) = switch (kind) {
        _Kind.crane => (0.54, 0.78),
        _Kind.plane => (0.58, 0.88),
        _Kind.star => (0.50, 0.76),
        _Kind.boat => (0.50, 0.72),
      };
      final fullBoost = env.fullScreen ? 1.06 : 1.0;
      final y = topLane ? flyRng.range(0.15, 0.24) : flyRng.range(0.79, 0.90);
      final scale = flyRng.range(lo, hi) * unit * fullBoost;
      final period = flyRng.range(8.5, 16.5);
      final phase = flyRng.range(0, 16);
      final tilt = flyRng.range(-0.22, 0.22);
      final wobble = flyRng.range(4.5, 12) * unit;
      flyers.add(_Flyer(kind, y, scale, period, phase, i.isEven ? 1 : -1, tilt, wobble, flyRng.unit()));
    }
    return OrigamiPrepared(figures, bits, flyers, unit, font, ascent, starts,
        events.isEmpty ? 0 : events.reduce(math.min), events.isEmpty ? 0 : events.reduce(math.max));
  }

  @override
  FrameDemand demand(OrigamiPrepared p, double t, MacEnv env) {
    if (p.figures.isEmpty) return const FrameIdle(null);
    if (t < p.firstEvent - 0.9) return FrameIdle(p.firstEvent - 0.9);
    if (t > p.lastEvent + 1.4) return const FrameIdle(null);
    return FrameAnimating(env.reduceMotion ? 30 : (env.lowPower ? 60 : 120));
  }

  /// Per-letter fold geometry. The Mac takes each glyph's outline bounds; the letter's advance
  /// and its typographic extent (cap, x-height, descender) stand in for them here.
  static List<_Glyph> _glyphShapes(String text, MacFont font, double fontSize, double ascent, int seed, int line, int word) {
    final out = <_Glyph>[];
    var k = 0;
    for (final letter in EffectLayout.letters(text, font)) {
      final ch = letter.text;
      final kk = k;
      k++;
      final upper = ch.toUpperCase() == ch && ch.toLowerCase() != ch;
      final digit = RegExp(r'[0-9]').hasMatch(ch);
      final tall = upper || digit || _tall.contains(ch);
      final topY = ascent - fontSize * (tall ? 0.72 : 0.53);
      final bottomY = ascent + (_descending.contains(ch) ? fontSize * 0.21 : 0.0);
      final inset = math.min(fontSize * 0.04, (letter.x1 - letter.x0) * 0.2);
      final box = Rect.fromLTRB(letter.x0 + inset, topY, letter.x1 - inset, bottomY);
      if (box.width <= 0.2 || box.height <= 0.2) continue;
      final rng = SeededRandom(seed, line * 257 + word * 31 + kk + 0x0F01D);
      final cols = box.width > fontSize * 0.54 ? 2 : 1;
      const rows = 2;
      final grid = <List<Offset>>[];
      for (var r = 0; r <= rows; r++) {
        final row = <Offset>[];
        for (var c = 0; c <= cols; c++) {
          var x = box.left + box.width * c / cols;
          var y = box.top + box.height * r / rows;
          if (c > 0 && c < cols) x += rng.range(-0.08, 0.08) * box.width / cols;
          if (r > 0 && r < rows) y += rng.range(-0.10, 0.10) * box.height / rows;
          row.add(Offset(x, y));
        }
        grid.add(row);
      }
      final tris = <_Tri>[], creases = <_Fold>[];
      for (var r = 0; r < rows; r++) {
        for (var c = 0; c < cols; c++) {
          final p00 = grid[r][c], p10 = grid[r][c + 1], p01 = grid[r + 1][c], p11 = grid[r + 1][c + 1];
          final flip = (r + c + kk) % 2 == 0;
          final shadeA = 0.30 + 0.68 * rng.unit();
          final shadeB = 0.24 + 0.70 * rng.unit();
          if (flip) {
            tris
              ..add(_Tri(p00, p10, p11, shadeA))
              ..add(_Tri(p00, p11, p01, shadeB));
            creases.add(_Fold(p00, p11, rng.unit() > 0.4));
          } else {
            tris
              ..add(_Tri(p00, p10, p01, shadeA))
              ..add(_Tri(p10, p11, p01, shadeB));
            creases.add(_Fold(p10, p01, rng.unit() > 0.4));
          }
          if (c == 0) creases.add(_Fold(p00, p01, false));
        }
        creases.add(_Fold(grid[r][0], grid[r][cols], r >= rows / 2));
      }
      out.add(_Glyph(ch, letter.x0, box, tris, creases));
    }
    return out;
  }

  static int _lastIndex(List<double> a, double t) {
    var lo = 0, hi = a.length;
    while (lo < hi) {
      final m = (lo + hi) >> 1;
      if (a[m] <= t) {
        lo = m + 1;
      } else {
        hi = m;
      }
    }
    return lo - 1;
  }

  static double _sceneAlpha(OrigamiPrepared p, double t) {
    var out = 0.0;
    for (final fig in p.figures) {
      final come = smoothstep(fig.enter - 0.45, fig.enter + 0.12, t);
      final go = 1 - smoothstep(fig.exit + exitTime + 0.35, fig.exit + exitTime + 1.0, t);
      out = math.max(out, come * go);
    }
    return out;
  }

  @override
  void paint(Canvas canvas, Size size, OrigamiPrepared p, double t, MacEnv env) {
    final W = size.width, H = size.height;
    final paper = _Paper(env);
    final scene = _sceneAlpha(p, t);
    final center = Offset(W / 2, H / 2);
    _drawBackdrop(canvas, p, t, env, paper, scene, center, W, H);
    _drawFlyers(canvas, p, t, env, paper, scene, W, H);
    _drawBits(canvas, p, t, env, paper, W, H);
    final current = _lastIndex(p.starts, t);
    if (current > 0) {
      final prev = p.figures[current - 1];
      if (t < prev.exit + exitTime + 1.05) _drawFigure(canvas, prev, p, t, env, paper, W, H);
    }
    if (current >= 0) {
      final fig = p.figures[current];
      if (t >= fig.enter - 0.25) _drawFigure(canvas, fig, p, t, env, paper, W, H);
    }
  }

  // MARK: - Backdrop

  void _drawBackdrop(Canvas canvas, OrigamiPrepared p, double t, MacEnv env, _Paper paper, double scene, Offset center, double W, double H) {
    final unit = p.unit;
    final rm = env.reduceMotion;
    const top = 0.0;
    final halo = math.min(W, H) * 0.66;
    canvas.drawOval(Rect.fromLTWH(center.dx - halo, center.dy - halo * 0.56, halo * 2, halo * 1.12),
        Paint()..shader = ui.Gradient.radial(center, halo, [paper.warm.alpha(0.095 + 0.025 * scene).color, paper.highlight.alpha(0.022).color, _clear], const [0, 0.5, 1]));
    final drift = rm ? 0.0 : math.sin(t * 0.16) * W * 0.012;
    for (var layer = 0; layer < 2; layer++) {
      final base = top + (H - top) * (layer == 0 ? 0.835 : 0.885);
      final amp = (layer == 0 ? 38 : 46) * unit;
      final step = W / 7.0;
      final peaks = <Offset>[];
      final ridge = Path()..moveTo(-step * 0.4 + drift, H + 20);
      for (var i = 0; i <= 7; i++) {
        final x = -step * 0.4 + step * i + drift + (layer == 1 ? step * 0.35 : 0);
        final jag = (i.isEven ? 0.95 : 0.42) - (layer == 0 ? 0.0 : 0.18);
        final y = base - amp * jag + math.sin(t * 0.31 + i * 0.8 + layer) * 4 * unit;
        peaks.add(Offset(x, y));
        ridge.lineTo(x, y);
      }
      ridge
        ..lineTo(W + step, H + 20)
        ..close();
      final fill = layer == 0 ? paper.ink.mix(paper.deep, 0.14) : paper.ink.mix(paper.mid, 0.08);
      canvas.drawPath(ridge, Paint()..shader = ui.Gradient.linear(Offset(0, base - amp), Offset(0, H), [fill.alpha(0.42).color, fill.alpha(0.72).color]));
      final ridgeTop = Path()
        ..moveTo(peaks.first.dx, H + 20)
        ..lineTo(peaks.first.dx, peaks.first.dy);
      for (var i = 1; i < peaks.length; i++) {
        final prev = peaks[i - 1], pt = peaks[i];
        final mid = Offset((prev.dx + pt.dx) / 2, math.min(prev.dy, pt.dy) + 14 * unit);
        if (i.isOdd) canvas.drawPath(_poly([prev, pt, mid]), Paint()..color = paper.light.alpha(layer == 0 ? 0.055 : 0.045).color);
        ridgeTop.lineTo(pt.dx, pt.dy);
      }
      ridgeTop
        ..lineTo(W + step, H + 20)
        ..close();
      canvas.drawPath(ridgeTop, macStroke(paper.light.alpha(0.12).color, math.max(0.7, 0.8 * unit)));
    }
    final seedFrac = ((((env.seed >>> 1) % 500) * 2 + (env.seed & 1)) % 1000) / 1000.0;
    for (var i = 0; i < 3; i++) {
      final phase = i * 2.3 + seedFrac;
      final sweep = rm ? 0.0 : math.sin(t * 0.19 + phase) * 26 * unit;
      final x0 = (i == 1 ? 0.72 : 0.04 + i * 0.18) * W + sweep;
      final y0 = top + (i == 1 ? 0.16 : 0.11 + (i % 2) * 0.05) * H;
      final len = (i == 1 ? 0.20 : 0.29) * W;
      final thick = (i == 1 ? 15 : 11) * unit;
      final tilt = i == 1 ? -0.12 : 0.16 + i * 0.03;
      final dir = i == 1 ? -1.0 : 1.0;
      final tip = Offset(x0 + len * dir, y0 + len * tilt);
      final strip = _poly([Offset(x0, y0), Offset((x0 + tip.dx) / 2, (y0 + tip.dy) / 2 - thick), tip, Offset((x0 + tip.dx) / 2, (y0 + tip.dy) / 2 + thick)]);
      canvas.drawPath(strip, Paint()..shader = ui.Gradient.linear(Offset(x0, y0), tip, [paper.warm.alpha(0.16).color, paper.mid.alpha(0.07).color, _clear], const [0, 0.5, 1]));
      canvas.drawPath(strip, macStroke(paper.light.alpha(0.10).color, math.max(0.6, 0.6 * unit)));
    }
  }

  void _drawBits(Canvas canvas, OrigamiPrepared p, double t, MacEnv env, _Paper paper, double W, double H) {
    final unit = p.unit, rm = env.reduceMotion;
    for (final bit in p.bits) {
      final bob = rm ? 0.0 : math.sin(t * bit.speed + bit.phase) * 12 * unit;
      final sway = rm ? 0.0 : math.cos(t * bit.speed * 0.7 + bit.phase) * 9 * unit;
      final rot = bit.rotation + (rm ? 0 : t * 0.055 * bit.speed * (bit.phase > 3 ? -1 : 1));
      final op = rm ? 0.20 : 0.18 + 0.12 * (0.5 + 0.5 * math.sin(t * bit.speed + bit.phase));
      final s = bit.size;
      canvas.save();
      canvas.translate(bit.x * W + sway, bit.y * H + bob);
      canvas.rotate(rot);
      final path = _poly([Offset(0, -s * 0.82), Offset(s * 0.74, s * 0.56), Offset(0, s * 0.22), Offset(-s * 0.60, s * 0.44)]);
      canvas.drawPath(path, Paint()..color = paper.deep.mix(paper.warm, 0.45).alpha(0.60 * op).color);
      canvas.drawLine(Offset(0, -s * 0.82), Offset(0, s * 0.22), macStroke(paper.light.alpha(0.36 * op).color, math.max(0.5, 0.6 * unit)));
      canvas.drawPath(path, macStroke(paper.light.alpha(0.42 * op).color, math.max(0.55, 0.6 * unit)));
      canvas.restore();
    }
  }

  // MARK: - Flyers

  void _drawFlyers(Canvas canvas, OrigamiPrepared p, double t, MacEnv env, _Paper paper, double scene, double W, double H) {
    if (scene <= 0.002) return;
    final unit = p.unit, rm = env.reduceMotion;
    for (final f in p.flyers) {
      var r = (t + f.phase).remainder(f.period);
      if (r < 0) r += f.period;
      final pass = r / f.period;
      final u = f.direction > 0 ? pass : 1 - pass;
      final margin = 110 * unit;
      final pt = Offset(-margin + u * (W + 2 * margin), f.y * H + math.sin(t * 0.62 + f.phase * 1.7) * f.wobble + math.sin(t * 0.27 + f.phase) * f.wobble * 0.45);
      final fade = smoothstep(0, 0.085, pass) * (1 - smoothstep(0.915, 1, pass));
      if (fade <= 0.002) continue;
      final bob = rm ? 0.0 : math.sin(t * 0.52 + f.phase) * 0.085;
      final alpha = scene * fade * (rm ? 0.34 : 0.68) * (0.78 + 0.22 * f.tint);
      switch (f.kind) {
        case _Kind.crane:
          final flap = rm ? 0.10 : 0.07 + 0.16 * (0.5 + 0.5 * math.sin(t * 4.6 + f.phase));
          _crane(canvas, pt, f.scale, flap, alpha, f.tilt + bob, f.direction < 0, paper);
        case _Kind.plane:
          final bank = rm ? 0.90 : 0.82 + 0.18 * math.sin(t * 1.05 + f.phase);
          _plane(canvas, pt, f.scale, bank, alpha, f.tilt + bob * 0.75, f.direction < 0, paper);
        case _Kind.star:
          final spin = rm ? 0.0 : t * 2.15 * (f.direction >= 0 ? 1 : -1);
          _star(canvas, pt, f.scale, f.tilt + spin, alpha, paper);
        case _Kind.boat:
          final rock = rm ? 0.0 : math.sin(t * 0.85 + f.phase) * 0.12;
          _boat(canvas, pt, f.scale, alpha, f.tilt * 0.4 + rock, f.direction < 0, paper);
      }
    }
  }

  // MARK: - Figure

  void _drawFigure(Canvas canvas, _Figure fig, OrigamiPrepared p, double t, MacEnv env, _Paper paper, double W, double H) {
    final unit = p.unit, rm = env.reduceMotion;
    final fadeAway = Ease.inOutCubic(clamp01((t - fig.exit) / exitTime));
    final fadeIn = smoothstep(fig.enter - 0.15, fig.enter + 0.22, t);
    final exitStart = fig.exit + exitTime * 0.30;
    final exitLife = exitTime * 0.80 + 0.78;
    if (t >= exitStart - 0.05 && t < exitStart + exitLife) {
      final fly = clamp01((t - exitStart) / exitLife);
      final appear = smoothstep(0, 0.18, fly), leave = 1 - smoothstep(0.76, 1, fly);
      final travel = Ease.inOutCubic(fly);
      final targetX = fig.center.dx + fig.exitDir * W * 0.56;
      final targetY = fig.center.dy + (fig.exitKind.isEven ? -H * 0.26 : H * 0.24);
      final arc = math.sin(fly * math.pi) * (fig.exitKind.isEven ? -42 : 34) * unit;
      final at = Offset(fig.center.dx + (targetX - fig.center.dx) * travel, fig.center.dy + (targetY - fig.center.dy) * travel + arc);
      final baseScale = (env.fullScreen ? 0.92 : 0.72) * unit * (0.72 + 0.42 * Ease.outCubic(fly));
      final opacity = appear * leave * (rm ? 0.65 : 0.95);
      switch (fig.exitKind) {
        case 0:
          final flap = rm ? 0.10 : 0.08 + 0.16 * (0.5 + 0.5 * math.sin(t * 5.2));
          _crane(canvas, at, baseScale, flap, opacity, fig.exitDir > 0 ? 0.12 + math.sin(t * 1.8) * 0.04 : -0.12, fig.exitDir < 0, paper);
        case 1:
          _plane(canvas, at, baseScale * 1.05, 0.82 + 0.18 * math.sin(t * 1.2), opacity, fig.exitDir > 0 ? -0.18 : 0.18, fig.exitDir < 0, paper);
        case 2:
          _star(canvas, at, baseScale * 1.05, t * 2.4 * fig.exitDir, opacity, paper);
        default:
          _boat(canvas, at, baseScale * 0.98, opacity, math.sin(t * 1.2) * 0.10, fig.exitDir < 0, paper);
      }
    }

    for (final w in fig.words) {
      final age = t - (w.start - wordLead);
      if (age <= 0) continue;
      final openRaw = clamp01(age / foldTime);
      final open = Ease.outCubic(openRaw);
      final pop = math.max(0.0, math.min(1.035, Ease.outBack(openRaw, 1.05)));
      final reveal = smoothstep(0.02, 0.42, openRaw);
      final wordGlow = smoothstep(w.start - 0.10, w.start + 0.18, t) * (1 - smoothstep(w.end, w.end + 0.46, t));
      final activeLift = wordGlow * -4.5 * unit;
      final floatY = rm ? 0.0 : math.sin(t * 0.92 + w.phase) * 2.2 * unit;
      final floatRot = rm ? 0.0 : math.sin(t * 0.58 + w.phase * 1.3) * 0.012;
      final leaveFade = 1 - smoothstep(0.54, 1.0, fadeAway);
      final totalOpacity = reveal * fadeIn * leaveFade;
      if (totalOpacity <= 0.002) continue;
      final base = Offset(fig.center.dx + w.cx, fig.center.dy + w.cy);
      final pull = fadeAway * 0.30;
      final x = base.dx + (fig.center.dx - base.dx) * pull;
      final y = base.dy + (fig.center.dy - base.dy) * pull + floatY + activeLift + (1 - open) * 14 * unit;
      final rotate = (1 - openRaw) * -0.16 + floatRot + fadeAway * (w.cx >= 0 ? 0.16 : -0.16);
      final shrinkX = 1 - 0.62 * fadeAway, shrinkY = 1 - 0.52 * fadeAway;

      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(rotate);

      // 1. The folded sheet that opens into the word.
      final sheetFade = 1 - smoothstep(0.22, 0.70, openRaw);
      if (sheetFade > 0.01) {
        canvas.save();
        canvas.scale(pop * shrinkX, shrinkY);
        canvas.rotate(rm ? 0 : math.sin(openRaw * math.pi * 2.0) * 0.035);
        final hw = w.width / 2;
        final hh = math.max(3.2 * unit, w.height * (0.10 + 0.60 * (1 - openRaw))) / 2;
        canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, (totalOpacity * sheetFade * 0.88).clamp(0.0, 1.0)));
        final outline = _poly([Offset(-hw, 0), Offset(-hw * 0.34, -hh), Offset(hw * 0.58, -hh * 0.78), Offset(hw, 0), Offset(hw * 0.34, hh), Offset(-hw * 0.34, hh * 0.82)]);
        canvas.drawPath(outline,
            Paint()..shader = ui.Gradient.linear(Offset(-hw, -hh), Offset(hw, hh), [paper.light.alpha(0.96).color, paper.warm.alpha(0.90).color, paper.mid.alpha(0.76).color], const [0, 0.5, 1]));
        canvas.drawPath(_poly([Offset(-hw, 0), Offset(-hw * 0.34, -hh), Offset(hw * 0.58, -hh * 0.78), Offset(hw * 0.12, -hh * 0.14)]), Paint()..color = paper.warm.alpha(0.34).color);
        canvas.drawPath(_poly([Offset(-hw, 0), Offset(hw, 0), Offset(hw * 0.34, hh), Offset(-hw * 0.34, hh * 0.82)]), Paint()..color = paper.deep.alpha(0.22).color);
        canvas.drawPath(outline, macStroke(paper.light.alpha(0.78).color, math.max(0.7, unit * 0.72)));
        canvas.drawLine(Offset(-hw, 0), Offset(hw, 0), macStroke(paper.deep.alpha(0.42).color, math.max(0.65, unit * 0.68)));
        canvas.drawLine(Offset(-hw * 0.34, -hh), Offset(hw * 0.34, hh), macStroke(paper.light.alpha(0.46).color, math.max(0.55, unit * 0.55)));
        canvas.restore();
        canvas.restore();
      }
      canvas.restore();

      // Early folded seal.
      final sealFade = (1 - smoothstep(0.05, 0.42, openRaw)) * smoothstep(0.0, 0.08, openRaw);
      if (sealFade > 0.01) {
        final sealScale = math.min(w.height * 0.46, 30 * unit) * (1.0 - 0.35 * openRaw);
        _star(canvas, Offset(x, y), sealScale / 52.0, rm ? 0 : openRaw * 2.6 + w.phase, totalOpacity * sealFade * 0.95, paper);
      }

      // 2. Letters, folded and shaded as cut-paper facets.
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(rotate);
      canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, totalOpacity.clamp(0.0, 1.0)));
      canvas.scale(pop * shrinkX, shrinkY);
      canvas.translate(-w.width / 2, -w.height / 2);
      final count = math.max(w.glyphs.length, 1);
      if (!env.lowPower) {
        final sigma = Shadow.convertRadiusToSigma(11 * unit);
        for (var gi = 0; gi < w.glyphs.length; gi++) {
          final g = w.glyphs[gi];
          canvas.save();
          _applyFold(canvas, g, gi, count, openRaw);
          final at = Offset(g.x, p.ascent);
          MacText.drawOnBaselineWith(canvas, g.text, p.font,
              Paint()
                ..color = const Color.fromRGBO(0, 0, 0, 0.16)
                ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma),
              'ors|${sigma.toStringAsFixed(2)}', at.translate(4 * unit, 8 * unit));
          MacText.drawOnBaseline(canvas, g.text, p.font, const Color.fromRGBO(0, 0, 0, 0.40), at);
          canvas.restore();
        }
      }
      if (wordGlow > 0.015 && !env.lowPower) {
        final ga = (0.44 * wordGlow * 0.55 * 32).roundToDouble() / 32;
        final glowCol = env.colors.highlight.alpha(1).color.withValues(alpha: ga);
        final sigma = Shadow.convertRadiusToSigma(12 * unit * (0.7 + 0.3 * wordGlow));
        for (var gi = 0; gi < w.glyphs.length; gi++) {
          final g = w.glyphs[gi];
          canvas.save();
          _applyFold(canvas, g, gi, count, openRaw);
          final at = Offset(g.x, p.ascent);
          if (ga > 0) {
            MacText.drawOnBaselineWith(canvas, g.text, p.font,
                Paint()
                  ..color = glowCol
                  ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma),
                'org|${glowCol.toARGB32()}|${(sigma * 4).round()}', at);
          }
          MacText.drawOnBaseline(canvas, g.text, p.font, paper.mid.alpha(0.55).color, at);
          canvas.restore();
        }
      }
      for (var gi = 0; gi < w.glyphs.length; gi++) {
        final g = w.glyphs[gi];
        canvas.save();
        _applyFold(canvas, g, gi, count, openRaw);
        final at = Offset(g.x, p.ascent);
        MacText.drawOnBaseline(canvas, g.text, p.font, paper.deep.alpha(0.58).color, at.translate(1.35 * unit, 2.3 * unit));
        // The faceted face: the letter as a mask, the facets composited into it.
        final bounds = g.box.inflate(p.font.size * 0.4);
        canvas.saveLayer(bounds, Paint());
        MacText.drawOnBaseline(canvas, g.text, p.font, const Color(0xFFFFFFFF), at);
        final atop = Paint()..blendMode = BlendMode.srcATop;
        canvas.drawRect(bounds, atop..color = paper.mid.color);
        for (final tri in g.tris) {
          final shade = (tri.shade + (wordGlow - 0.5) * 0.08).clamp(0.0, 1.0);
          final col = paper.deep.mix(paper.light, 0.04 + 0.96 * shade);
          canvas.drawPath(_poly([tri.a, tri.b, tri.c]),
              Paint()
                ..blendMode = BlendMode.srcATop
                ..color = RGBA(col.r, col.g, col.b, 1).color);
        }
        final creaseW = math.max(0.65, 0.82 * unit);
        for (final l in g.creases) {
          canvas.drawLine(l.a, l.b,
              macStroke((l.light ? paper.light.alpha(0.56) : paper.deep.alpha(0.52)).color, creaseW, cap: StrokeCap.round)..blendMode = BlendMode.srcATop);
        }
        final grainW = math.max(0.50, 0.58 * unit);
        for (final l in w.grain) {
          canvas.drawLine(l.a, l.b, macStroke((l.light ? paper.light.alpha(0.30) : paper.deep.alpha(0.25)).color, grainW)..blendMode = BlendMode.srcATop);
        }
        canvas.restore();
        final edge = paper.light.alpha(0.62).color;
        MacText.drawOnBaselineWith(canvas, g.text, p.font, macStroke(edge, math.max(0.55, 0.70 * unit), join: StrokeJoin.round), 'ore|${edge.toARGB32()}|${unit.toStringAsFixed(2)}', at);
        final rim = paper.warm.mix(env.colors.highlight, 0.38 + 0.25 * wordGlow).alpha(0.22 + 0.25 * wordGlow);
        final rimC = rim.color.withValues(alpha: (rim.a * 32).roundToDouble() / 32);
        MacText.drawOnBaselineWith(canvas, g.text, p.font, macStroke(rimC, math.max(0.45, 0.42 * unit), join: StrokeJoin.round), 'orr|${rimC.toARGB32()}|${unit.toStringAsFixed(2)}', at);
        canvas.restore();
      }
      canvas.restore();
      canvas.restore();
    }
  }

  static void _applyFold(Canvas canvas, _Glyph g, int gi, int count, double openRaw) {
    final frac = count <= 1 ? 0.0 : gi / (count - 1);
    final delay = frac * 0.11;
    final local = clamp01((openRaw - delay) / math.max(0.65, 1 - delay));
    final yOpen = math.min(1.025, math.max(0.035, Ease.outBack(local, 1.15)));
    final settle = Ease.outCubic(local);
    final tilt = (1 - settle) * (gi.isEven ? -0.18 : 0.18);
    final pivot = g.box.center;
    canvas.translate(pivot.dx, pivot.dy);
    canvas.rotate(tilt);
    canvas.scale(0.72 + 0.28 * settle, yOpen);
    canvas.translate(-pivot.dx, -pivot.dy);
  }

  // MARK: - Origami shapes

  static void _begin(Canvas canvas, Offset c, double rotation, double sx, double sy, double opacity) {
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(rotation);
    canvas.scale(sx, sy);
    canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, opacity.clamp(0.0, 1.0)));
  }

  static void _end(Canvas canvas) {
    canvas.restore();
    canvas.restore();
  }

  static void _shadow(Canvas canvas, Offset off, double alpha, Path path) {
    canvas.save();
    canvas.translate(off.dx, off.dy);
    canvas.drawPath(path, Paint()..color = Color.fromRGBO(0, 0, 0, alpha));
    canvas.restore();
  }

  void _crane(Canvas canvas, Offset c, double scale, double flap, double opacity, double rotation, bool mirror, _Paper paper) {
    if (opacity <= 0.002) return;
    _begin(canvas, c, rotation, mirror ? -scale : scale, scale, opacity);
    void poly(List<Offset> pts, RGBA col, {bool stroke = false, double width = 1.05}) {
      final q = _poly(pts);
      canvas.drawPath(q, stroke ? macStroke(col.color, width, cap: StrokeCap.round, join: StrokeJoin.round) : (Paint()..color = col.color));
    }

    final wingL = Offset(-112, -72 - flap * 88), wingR = Offset(108, -84 - flap * 86);
    const bodyTop = Offset(0, -25), bodyRight = Offset(28, 4), bodyBottom = Offset(0, 33), bodyLeft = Offset(-27, 4);
    const neck = Offset(86, -66), head = Offset(106, -40), tail = Offset(-82, -34);
    _shadow(canvas, const Offset(9, 14), 0.30, _poly([bodyTop, wingL, bodyLeft, tail, bodyBottom, bodyRight, wingR]));
    poly([bodyTop, bodyLeft, wingL], paper.deep.mix(paper.warm, 0.24));
    poly([bodyTop, bodyRight, wingR], paper.light.mix(paper.warm, 0.18));
    poly([bodyTop, bodyRight, bodyBottom, bodyLeft], paper.mid);
    poly([bodyTop, bodyLeft, tail], paper.deep.mix(paper.mid, 0.42));
    poly([bodyTop, bodyRight, neck, head, const Offset(78, -40)], paper.light.mix(paper.mid, 0.34));
    poly([bodyTop, bodyLeft, const Offset(-4, 8)], paper.deep.alpha(0.42));
    poly([bodyTop, bodyRight, const Offset(7, 10)], paper.light.alpha(0.38));
    poly([wingL, bodyLeft, const Offset(-24, -8)], paper.deep.alpha(0.34));
    poly([wingR, bodyRight, const Offset(24, -10)], paper.light.alpha(0.36));
    poly([bodyLeft, bodyBottom, bodyTop, bodyRight], paper.light, stroke: true, width: 1.3);
    poly([bodyTop, wingL], paper.light.alpha(0.62), stroke: true, width: 1.15);
    poly([bodyTop, wingR], paper.light.alpha(0.62), stroke: true, width: 1.15);
    poly([bodyTop, neck], paper.light.alpha(0.50), stroke: true);
    poly([bodyLeft, tail], paper.deep.alpha(0.55), stroke: true);
    poly([neck, head], paper.light.alpha(0.76), stroke: true);
    poly([bodyBottom, bodyLeft, const Offset(-3, 19)], paper.deep.alpha(0.24));
    poly([tail, const Offset(-122, -52), const Offset(-84, -22)], paper.warm.alpha(0.26));
    _end(canvas);
  }

  void _plane(Canvas canvas, Offset c, double scale, double bank, double opacity, double rotation, bool mirror, _Paper paper) {
    if (opacity <= 0.002) return;
    _begin(canvas, c, rotation, mirror ? -scale : scale, scale * bank, opacity);
    final flutter = math.sin(c.dx * 0.02) * 4.0;
    canvas.drawPath(_poly([const Offset(-58, -8), Offset(-168, -16 + flutter), Offset(-118, 2 + flutter * 0.5), const Offset(-58, 8)]),
        Paint()..shader = ui.Gradient.linear(const Offset(-58, 0), const Offset(-168, 0), [paper.light.alpha(0.26).color, paper.warm.alpha(0).color]));
    _shadow(canvas, const Offset(8, 11), 0.28, _poly(const [Offset(84, 0), Offset(-64, -38), Offset(-28, 0), Offset(-64, 38)]));
    final upper = _poly(const [Offset(84, 0), Offset(-64, -40), Offset(-22, -2)]);
    final lower = _poly(const [Offset(84, 0), Offset(-64, 40), Offset(-22, 2)]);
    final keel = _poly(const [Offset(84, 0), Offset(-22, -2), Offset(-58, 0), Offset(-22, 2)]);
    canvas.drawPath(upper, Paint()..shader = ui.Gradient.linear(const Offset(84, -30), const Offset(-60, 0), [paper.light.color, paper.mid.color]));
    canvas.drawPath(lower, Paint()..shader = ui.Gradient.linear(const Offset(84, 0), const Offset(-60, 32), [paper.deep.mix(paper.mid, 0.35).color, paper.deep.alpha(0.88).color]));
    canvas.drawPath(keel, Paint()..color = paper.warm.alpha(0.86).color);
    final crease = Path()
      ..moveTo(84, 0)
      ..lineTo(-22, -2)
      ..moveTo(84, 0)
      ..lineTo(-22, 2);
    canvas.drawPath(crease, macStroke(paper.deep.alpha(0.55).color, 1.1, cap: StrokeCap.round));
    canvas.drawPath(upper, macStroke(paper.light.alpha(0.72).color, 1.25, join: StrokeJoin.round));
    canvas.drawPath(lower, macStroke(paper.deep.alpha(0.52).color, 1.0, join: StrokeJoin.round));
    canvas.drawLine(const Offset(-22, -2), const Offset(-48, -27), macStroke(paper.light.alpha(0.34).color, 0.9));
    _end(canvas);
  }

  void _star(Canvas canvas, Offset c, double scale, double rotation, double opacity, _Paper paper) {
    if (opacity <= 0.002) return;
    _begin(canvas, c, rotation, scale, scale, opacity);
    const outer = 52.0, inner = 17.0;
    final pts = [for (var i = 0; i < 8; i++) Offset(math.cos(i * math.pi / 4) * (i.isEven ? outer : inner), math.sin(i * math.pi / 4) * (i.isEven ? outer : inner))];
    _shadow(canvas, const Offset(8, 11), 0.28, _poly(pts));
    final shades = [paper.light, paper.mid, paper.warm, paper.deep, paper.light.mix(paper.mid, 0.35), paper.mid, paper.deep.mix(paper.warm, 0.28), paper.warm];
    for (var i = 0; i < 8; i++) {
      final a = pts[i], b = pts[(i + 1) % 8];
      final col = shades[i % shades.length];
      canvas.drawPath(_poly([Offset.zero, a, b]), Paint()..color = RGBA(col.r, col.g, col.b, 1).color);
      canvas.drawLine(Offset.zero, b, macStroke((i.isEven ? paper.deep : paper.light).alpha(0.42).color, 0.9));
    }
    canvas.drawPath(_poly(pts), macStroke(paper.light.alpha(0.62).color, 1.3, join: StrokeJoin.round));
    canvas.drawCircle(Offset.zero, 7.2, Paint()..color = paper.ink.alpha(0.88).color);
    canvas.drawCircle(Offset.zero, 7.2, macStroke(paper.light.alpha(0.56).color, 1.1));
    canvas.drawCircle(const Offset(-1.6, -1.8), 2.1, Paint()..color = paper.light.alpha(0.32).color);
    _end(canvas);
  }

  void _boat(Canvas canvas, Offset c, double scale, double opacity, double rotation, bool mirror, _Paper paper) {
    if (opacity <= 0.002) return;
    _begin(canvas, c, rotation, mirror ? -scale : scale, scale, opacity);
    final hull = _poly(const [Offset(-62, 4), Offset(-36, 34), Offset(36, 34), Offset(64, 4), Offset(0, 12)]);
    _shadow(canvas, const Offset(7, 10), 0.27, hull);
    canvas.drawPath(hull, Paint()..shader = ui.Gradient.linear(Offset.zero, const Offset(0, 34), [paper.mid.color, paper.deep.color]));
    canvas.drawPath(_poly(const [Offset(-62, 4), Offset(0, 12), Offset(-36, 34)]), Paint()..color = paper.light.alpha(0.24).color);
    final sail = _poly(const [Offset(0, -68), Offset(46, 2), Offset(0, 4)]);
    final backSail = _poly(const [Offset(0, -50), Offset(-34, 2), Offset(0, 4)]);
    canvas.drawPath(sail, Paint()..shader = ui.Gradient.linear(const Offset(10, -68), const Offset(30, 4), [paper.light.color, paper.warm.color]));
    canvas.drawPath(backSail, Paint()..shader = ui.Gradient.linear(const Offset(-30, -50), const Offset(-6, 4), [paper.mid.color, paper.deep.alpha(0.92).color]));
    canvas.drawLine(const Offset(0, -68), const Offset(0, 12), macStroke(paper.deep.alpha(0.55).color, 1.1));
    canvas.drawPath(sail, macStroke(paper.light.alpha(0.68).color, 1.1, join: StrokeJoin.round));
    canvas.drawPath(backSail, macStroke(paper.light.alpha(0.42).color, 1.0, join: StrokeJoin.round));
    canvas.drawLine(const Offset(0, 12), const Offset(0, 34), macStroke(paper.light.alpha(0.34).color, 1.0));
    canvas.drawPath(hull, macStroke(paper.light.alpha(0.60).color, 1.2, join: StrokeJoin.round));
    _end(canvas);
  }
}
