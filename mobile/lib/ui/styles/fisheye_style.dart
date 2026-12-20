// ignore_for_file: library_private_types_in_public_api
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../../core/apple_assets.dart';
import '../../core/symbol_matcher.dart';
import '../color_utils.dart';
import 'mac_kit.dart';
import 'visual_style.dart';

/// Fisheye, ported from FisheyeStyle.swift: the song as one tight column of words, one word per row,
/// seen through a convex lens. The sung word sits magnified at the centre; rows above and below squash
/// and bow toward the rim. On every word the column rolls up one row on a spring.
///
/// The Mac bends every glyph outline through the lens. Flutter has no glyph outlines, so each letter
/// is drawn with the lens's local affine (its Jacobian) at the letter's centre: the baselines bend and
/// the letters squash toward the rim the same way, only without the bulge inside a single letter.
class FisheyeStyle extends MacStyle<FisheyePrepared> {
  const FisheyeStyle({this.showIcons = false});

  final bool showIcons;

  @override
  String get id => showIcons ? 'fisheyeVisual' : 'fisheye';

  static const m0 = 1.85, rim = 2.25, aspect = 2.4, lead = 0.08, lineGap = 0.42, ramp = 0.035, rollDur = 0.7;
  static const recedeDelay = 0.06, recedeDur = 0.35, glowIn = 0.09, glowOut = 0.15, iconSettle = 0.9, fadeIn = 0.35;

  @override
  FisheyePrepared prepare(MacTimeline tl, MacEnv env) {
    final W = env.W, H = env.H;
    const rowFactor = 1.06;
    final fit = math.min(math.min(H / 560, W / 900), env.maxContentScale);
    var unit = 48 * env.sizeScale * fit;
    unit = math.min(unit, math.min(0.46 * H / (rim * rowFactor), 0.47 * W / (rim * aspect * rowFactor)));
    unit = math.max(unit, 5).floorToDouble();
    final rowH = unit * rowFactor;
    final font = MacFont.lyric(env.font, unit);
    final baseline = (unit * 0.705 + unit * 0.528) / 4;
    final maxFlat = rowH * aspect * 2.6;
    const matcher = SymbolMatcher();
    final rng = SeededRandom(env.seed, 0xF15E);

    final rows = <FisheyeRow>[];
    final firstStart = tl.lines.isEmpty ? 0.0 : tl.lines.first.words.first.start;
    rows.add(FisheyeRow(firstStart >= 2.5 ? _Kind.dots : _Kind.blank, 0, -1e9, firstStart, firstStart, -1, 0, 1, const [], null, 1));
    var y = 0.0;
    for (var li = 0; li < tl.lines.length; li++) {
      final line = tl.lines[li];
      final symbols = showIcons ? matcher.symbols([for (final w in line.words) w.text]) : List<String?>.filled(line.words.length, null);
      SymbolImages.preload(symbols, weight: 600); // ready before the words arrive
      final nextLineStart = li + 1 < tl.lines.length ? tl.lines[li + 1].words.first.start : null;
      y += rowH * (1 + lineGap);
      for (var wi = 0; wi < line.words.length; wi++) {
        final w = line.words[wi];
        if (wi > 0) y += rowH;
        final (glyphs, width) = _letters(w.text, font);
        final squeeze = width > maxFlat ? maxFlat / width : 1.0;
        final until = wi + 1 < line.words.length ? line.words[wi + 1].start : (nextLineStart ?? w.end + 2.5);
        rows.add(FisheyeRow(_Kind.word, y, w.start, w.end, until, li, width * squeeze, squeeze, glyphs, materialForSymbol(symbols[wi]),
            rng.unit() < 0.5 ? -1 : 1, symbol: symbols[wi]));
      }
      final lastEnd = line.words.last.end;
      if (nextLineStart != null && nextLineStart - lastEnd >= 3.5) {
        y += rowH * (1 + lineGap);
        final arrive = lastEnd + 1.2;
        rows.last.until = arrive;
        rows.add(FisheyeRow(_Kind.dots, y, arrive, nextLineStart, nextLineStart, li, 0, 1, const [], null, 1));
      }
    }
    final reduce = env.reduceMotion;
    final rollTimes = [for (final r in rows.skip(1)) r.start - lead - (reduce ? 0 : ramp)];
    final double Function(double) ease = reduce ? (x) => Ease.inOutCubic(x * rollDur / 0.3) : (x) => roll(x * rollDur);
    final focus = SettledSteps(times: rollTimes, values: [for (final r in rows.skip(1)) r.y], initial: 0, duration: rollDur, ease: ease);
    final recede = List<double>.filled(tl.lines.length, double.infinity);
    for (var k = 1; k < rows.length; k++) {
      final row = rows[k];
      if (row.kind != _Kind.word || row.line <= 0) continue;
      for (var l = 0; l < row.line; l++) {
        if (recede[l] == double.infinity) recede[l] = rollTimes[k - 1];
      }
    }
    final lastEnd = tl.lines.isEmpty ? 0.0 : tl.lines.last.words.last.end;
    var endFade = lastEnd + 2.5, endDur = 0.8;
    final room = tl.duration - lastEnd;
    if (room > 0.3 && room < 3.3) {
      endDur = math.min(0.8, room);
      endFade = tl.duration - endDur;
    }
    return FisheyePrepared(
      rows: rows,
      rowY: [for (final r in rows) r.y],
      focus: focus,
      rollTimes: rollTimes,
      recede: recede,
      unit: unit,
      rowH: rowH,
      font: font,
      baseline: baseline,
      lens: _Lens(W / 2, H / 2, rowH * aspect, rowH, m0, rim),
      endFade: endFade,
      endDur: endDur,
      showIcons: showIcons,
    );
  }

  @override
  FrameDemand demand(FisheyePrepared p, double t, MacEnv env) {
    if (t >= p.endFade + p.endDur) return const FrameIdle(null);
    if (t >= p.endFade || t < fadeIn) return const FrameAnimating(60);
    // Rolling: from a roll start until the spring has settled (exactly, at rollDur).
    final i = lowerBound(p.rollTimes, t - rollDur);
    if (i < p.rollTimes.length && p.rollTimes[i] <= t) return const FrameAnimating(120);
    final focus = p.focus.valueAt(t);
    final k = math.max(lowerBound(p.rowY, focus - 0.5 * p.rowH), 0);
    // Breathing dots anywhere in the lens.
    final reach = p.rowH * 2.8;
    var j = lowerBound(p.rowY, focus - reach);
    while (j < p.rows.length && p.rowY[j] <= focus + reach) {
      if (p.rows[j].kind == _Kind.dots) return const FrameAnimating(30);
      j++;
    }
    // The current word's wipe, its glow easing down after it, and its icon springing up.
    if (k < p.rows.length &&
        p.rows[k].kind == _Kind.word &&
        t >= p.rows[k].start - 0.02 &&
        t < math.max(p.rows[k].end + glowOut, p.showIcons && p.rows[k].symbol != null ? p.rows[k].start + iconSettle : 0)) {
      return const FrameAnimating(60);
    }
    final next = lowerBound(p.rollTimes, t + 1e-6);
    var wake = next < p.rollTimes.length ? p.rollTimes[next] : p.endFade;
    // A word whose wipe starts later than its roll settles (none today, but keep it honest).
    if (k < p.rows.length && p.rows[k].kind == _Kind.word && t < p.rows[k].start) wake = math.min(wake, p.rows[k].start);
    return FrameIdle(math.min(wake, p.endFade));
  }

  /// Letters of a word with the centre of each one's advance, from the word's centre.
  static (List<_Letter>, double) _letters(String text, MacFont font) {
    final width = MacText.measure(text, font).width;
    final out = <_Letter>[];
    final chars = text.characters.toList();
    var prefix = '';
    var x = 0.0;
    for (final ch in chars) {
      prefix += ch;
      final nx = MacText.measure(prefix, font).width;
      if (ch.trim().isNotEmpty) out.add(_Letter(ch, (x + nx) / 2 - width / 2, nx - x));
      x = nx;
    }
    return (out, width);
  }

  static double roll(double age) {
    if (age <= 0) return 0;
    if (age >= rollDur) return 1;
    final tau = age < 2 * ramp ? age * age / (4 * ramp) : age - ramp;
    final s = Ease.spring(tau, response: 0.3, damping: 0.74);
    return 1 - (1 - s) * (1 - smoothstep(rollDur * 0.6, rollDur, age));
  }

  static double _spring(double age, double response, double damping, double settle) =>
      age <= 0 ? 0 : settledSpring(age, response: response, damping: damping, settle: settle);

  @override
  void paint(Canvas canvas, Size size, FisheyePrepared p, double t, MacEnv env) {
    final master = (1 - smoothstep(p.endFade, p.endFade + p.endDur, t)) * smoothstep(0, fadeIn, t);
    if (master <= 0.004 || p.rows.isEmpty) return;
    final lens = p.lens;
    final c = env.colors;
    final focus = p.focus.valueAt(t);
    canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, master));

    // Glass: a soft dark scrim, a faint rim and a specular crescent.
    final rx = lens.rim * lens.ax * 1.08, ry = lens.rim * lens.ay * 1.2;
    final lensRect = Rect.fromLTRB(lens.cx - rx, lens.cy - ry, lens.cx + rx, lens.cy + ry);
    canvas.save();
    canvas.translate(lens.cx, lens.cy);
    canvas.scale(1, ry / rx);
    canvas.drawRect(
      Rect.fromLTRB(-rx, -rx, rx, rx),
      Paint()
        ..shader = ui.Gradient.radial(
            Offset.zero, rx, const [Color.fromRGBO(0, 0, 0, 0.30), Color.fromRGBO(0, 0, 0, 0.16), Color(0x00000000)], const [0, 0.7, 1]),
    );
    canvas.restore();
    final hair = math.max(0.75, p.unit * 0.022);
    final ring = Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(lensRect)
      ..addOval(lensRect.deflate(hair));
    canvas.drawPath(
      ring,
      Paint()
        ..shader = ui.Gradient.linear(lensRect.topLeft, lensRect.bottomRight,
            [c.text.alpha(0.22).color, c.text.alpha(0.03).color, c.text.alpha(0.13).color], const [0, 0.5, 1]),
    );
    final inner = Rect.fromLTRB(lensRect.left + p.unit * 0.12, lensRect.top + p.unit * 0.08, lensRect.right - p.unit * 0.12,
        lensRect.bottom - p.unit * 0.08);
    final shifted = inner.shift(Offset(0, p.unit * 0.22)).inflate(0);
    final crescent = Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(inner)
      ..addOval(Rect.fromLTRB(shifted.left - p.unit * 0.05, shifted.top, shifted.right + p.unit * 0.05, shifted.bottom));
    canvas.drawPath(
      crescent,
      Paint()
        ..shader = ui.Gradient.linear(Offset(lensRect.left + rx * 0.2, 0), Offset(lensRect.right - rx * 0.2, 0),
            [c.text.alpha(0).color, c.text.alpha(0.13).color, c.text.alpha(0).color], const [0, 0.5, 1]),
    );

    final reach = p.rowH * 3.2;
    var i = lowerBound(p.rowY, focus - reach);
    final order = <int>[];
    while (i < p.rows.length && p.rowY[i] <= focus + reach) {
      order.add(i);
      i++;
    }
    order.sort((a, b) => (p.rowY[b] - focus).abs().compareTo((p.rowY[a] - focus).abs()));
    for (final k in order) {
      final row = p.rows[k];
      final dy = row.y - focus;
      switch (row.kind) {
        case _Kind.word:
          _drawWord(canvas, row, dy, p, t, env);
        case _Kind.dots:
          _drawDots(canvas, row, dy, p, t, env);
        case _Kind.blank:
          break;
      }
    }
    canvas.restore();
  }

  void _drawWord(Canvas canvas, FisheyeRow row, double dy, FisheyePrepared p, double t, MacEnv env) {
    final lens = p.lens;
    final c = env.colors;
    if (lens.fade(lens.radius(0, dy)) <= 0.01) return;
    final soft = p.unit * 0.9;
    final prog = clamp01((t - row.start) / math.max(row.end - row.start, 0.05));
    final settle = smoothstep(row.until, row.until + 0.5, t);
    final sung = t >= row.start;
    var settled = c.highlight.mix(c.text, settle);
    final recedeAt = row.line >= 0 && row.line < p.recede.length ? p.recede[row.line] : double.infinity;
    final recede = smoothstep(recedeAt + recedeDelay, recedeAt + recedeDelay + recedeDur, t);
    if (recede > 0) settled = settled.mix(c.text.mix(c.secondary, 0.55), recede);
    final glowK = sung ? (1 - settle) * smoothstep(row.start, row.start + glowIn, t) * (1 - 0.25 * smoothstep(row.end, row.end + glowOut, t)) : 0.0;

    RGBA colorAt(double cx) {
      if (!sung) return c.secondary;
      if (prog >= 1) return settled;
      final u = cx * row.squeeze + row.width / 2;
      final lit = clamp01((prog * (row.width + soft) - u) / soft);
      return c.secondary.mix(settled, lit);
    }

    final glow = glowK > 0.02 ? c.highlight.alpha(0.55 * glowK).color : null;
    for (final g in row.glyphs) {
      final gx = g.cx * row.squeeze;
      final a = lens.fade(lens.radius(gx, dy));
      if (a <= 0.01) continue;
      canvas.save();
      canvas.transform(lens.affine(gx, dy));
      canvas.scale(row.squeeze, 1);
      MacText.drawOnBaseline(canvas, g.text, p.font, colorAt(g.cx).alpha(a).color, Offset(-g.advance / 2, p.baseline),
          shadow: glow, shadowRadius: p.unit * 0.3);
      canvas.restore();
    }
    if (p.showIcons && (row.icon != null || (row.symbol != null && AppleAssets.available))) _drawIcon(canvas, row, dy, p, t, env);
  }

  void _drawIcon(Canvas canvas, FisheyeRow row, double dy, FisheyePrepared p, double t, MacEnv env) {
    final lens = p.lens;
    final size = p.unit * 0.86;
    final x = row.iconSide * (row.width / 2 + p.unit * 0.34 + size * 0.55);
    final a = lens.fade(lens.radius(x, dy));
    if (a <= 0.01) return;
    final age = t - row.start;
    final on = age > 0 ? (env.reduceMotion ? smoothstep(0, 0.2, age) : _spring(age, 0.42, 0.5, iconSettle)) : 0.0;
    final scale = 0.78 + 0.22 * on;
    canvas.save();
    canvas.transform(lens.affine(x, dy));
    canvas.scale(scale, scale);
    if (!env.reduceMotion) canvas.rotate(row.iconSide * 0.35 * (1 - on));
    final col = env.colors.secondary.mix(env.colors.highlight, clamp01(on));
    // The SF Symbol where the phone draws it (iOS), semibold as on the Mac; the Material stand-in
    // elsewhere or until it arrives.
    if (!SymbolImages.draw(canvas, row.symbol, size, col.alpha(a).color, Offset.zero, weight: 600)) {
      final icon = row.icon;
      if (icon != null) {
        MacText.draw(canvas, String.fromCharCode(icon.codePoint), MacFont(size, family: icon.fontFamily, weight: FontWeight.w400),
            col.alpha(a).color, Offset.zero);
      }
    }
    canvas.restore();
  }

  void _drawDots(Canvas canvas, FisheyeRow row, double dy, FisheyePrepared p, double t, MacEnv env) {
    final lens = p.lens;
    for (var k = 0; k < 3; k++) {
      final x = (k - 1) * p.unit * 0.62;
      final a = lens.fade(lens.radius(x, dy));
      if (a <= 0.01) continue;
      final breathe = env.reduceMotion ? 0.5 : 0.5 + 0.5 * math.sin(2 * math.pi * (t / 1.8) - k * 0.9);
      final r = p.unit * (0.1 + 0.035 * breathe);
      canvas.save();
      canvas.transform(lens.affine(x, dy));
      VisualStyle.softDot(canvas, Offset.zero, r, env.colors.text.alpha(a * (0.45 + 0.45 * breathe)).color);
      canvas.restore();
    }
  }
}

enum _Kind { word, dots, blank }

class _Letter {
  const _Letter(this.text, this.cx, this.advance);
  final String text;
  final double cx;
  final double advance;
}

class FisheyeRow {
  FisheyeRow(this.kind, this.y, this.start, this.end, this.until, this.line, this.width, this.squeeze, this.glyphs, this.icon,
      this.iconSide, {this.symbol});
  final _Kind kind;
  final double y, start, end;
  double until;
  final int line;
  final double width, squeeze;
  final List<_Letter> glyphs;
  final IconData? icon;
  final double iconSide;

  /// The SF Symbol name the Mac draws (Fisheye Visual), even where no Material icon stands in.
  final String? symbol;
}

class _Lens {
  const _Lens(this.cx, this.cy, this.ax, this.ay, this.m0, this.rim);
  final double cx, cy, ax, ay, m0, rim;

  Offset map(double x, double y) {
    final qx = x / ax, qy = y / ay;
    final r = math.sqrt(qx * qx + qy * qy);
    final k = r < 1e-6 ? m0 : rim * _tanh(m0 * r / rim) / r;
    return Offset(cx + x * k, cy + y * k);
  }

  double radius(double x, double y) {
    final qx = x / ax, qy = y / ay;
    return math.sqrt(qx * qx + qy * qy);
  }

  Float64List affine(double x, double y, {double h = 0.5}) {
    final p = map(x, y), px = map(x + h, y), py = map(x, y + h);
    final a = (px.dx - p.dx) / h, b = (px.dy - p.dy) / h, c = (py.dx - p.dx) / h, d = (py.dy - p.dy) / h;
    return Float64List.fromList([a, b, 0, 0, c, d, 0, 0, 0, 0, 1, 0, p.dx, p.dy, 0, 1]);
  }

  double fade(double r) => 1 - smoothstep(1.25, 2.75, r);

  static double _tanh(double x) {
    if (x > 20) return 1;
    final e = math.exp(2 * x);
    return (e - 1) / (e + 1);
  }
}

class FisheyePrepared {
  FisheyePrepared({
    required this.rows,
    required this.rowY,
    required this.focus,
    required this.rollTimes,
    required this.recede,
    required this.unit,
    required this.rowH,
    required this.font,
    required this.baseline,
    required this.lens,
    required this.endFade,
    required this.endDur,
    required this.showIcons,
  });
  final List<FisheyeRow> rows;
  final List<double> rowY;
  final SettledSteps focus;

  /// Sorted roll starts.
  final List<double> rollTimes;
  final List<double> recede;
  final double unit, rowH;
  final MacFont font;
  final double baseline;
  final _Lens lens;
  final double endFade, endDur;
  final bool showIcons;
}
