import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/apple_assets.dart';
import '../../core/symbol_matcher.dart';
import '../color_utils.dart';
import 'mac_kit.dart';

/// Visual, ported from VisualStyle.swift: a poster stack of at most three words of the current line.
///   top     the word before last, shrunk and quiet
///   middle  the word just sung, the largest (about 2x), in the text colour
///   bottom  the word being sung: small, cut out of a skewed highlight slab that sweeps in
/// Words with a pictogram get it beside them, springing in.
class VisualStyle extends MacStyle<VisualPrepared> {
  const VisualStyle();

  @override
  String get id => 'visual';

  static const bottom = 0.95, middle = 1.95, top = 0.8, gone = 0.6;
  static const lead = 0.05;
  static const busy = 1.0; // a word's springs (stack, icon) settle within this

  @override
  VisualPrepared prepare(MacTimeline tl, MacEnv env) {
    final W = env.W, H = env.H;
    final fit = math.min(math.min(H / 560, W / 900), env.maxContentScale);
    var unit = 52 * env.sizeScale * fit;
    unit = math.max(5.0, math.min(unit, H * 0.84 / 4.9));
    final fontSize = (unit * middle).roundToDouble();
    final font = MacFont.lyric(env.font, fontSize);
    const matcher = SymbolMatcher();
    final lines = <VisualLine>[];
    final dots = <(double, double)>[];
    final events = <double>[];
    final all = tl.lines.where((l) => l.words.isNotEmpty).toList();
    if (all.isNotEmpty && all.first.words.first.start >= 2.5) dots.add((0, all.first.words.first.start - lead));
    const deg = math.pi / 180;
    for (var li = 0; li < all.length; li++) {
      final line = all[li];
      final symbols = matcher.symbols([for (final w in line.words) w.text]);
      SymbolImages.preload(symbols, weight: 700); // ready before the words arrive
      final words = <VisualWord>[];
      for (var wi = 0; wi < line.words.length; wi++) {
        final w = line.words[wi];
        final rng = SeededRandom(env.seed, li << 16 | wi);
        final sign = (wi % 2 == 0 ? 1.0 : -1.0) * (rng.unit() < 0.8 ? 1 : -1);
        final iconSide = rng.unit() < 0.5 ? -1.0 : 1.0;
        final tilt = sign * rng.range(1.2, 3.6) * deg;
        final skew = -sign * math.tan(rng.range(3, 8) * deg);
        final slabTilt = rng.range(-1.6, 1.6) * deg;
        final sweep = rng.unit() < 0.5 ? -1.0 : 1.0;
        words.add(VisualWord(w.text, w.start, w.end, MacText.measure(w.text, font).width, materialForSymbol(symbols[wi]), iconSide, tilt,
            skew, slabTilt, sweep, symbol: symbols[wi]));
        events.add(w.start - lead);
      }
      final lastEnd = line.words.last.end;
      final enter = line.words.first.start - lead;
      double exitAt, exitDur;
      if (li + 1 < all.length) {
        final nextEnter = all[li + 1].words.first.start - lead;
        if (nextEnter - lastEnd >= 3.5) {
          exitAt = lastEnd + 1.6;
          exitDur = 0.6;
          dots.add((exitAt + 0.3, nextEnter));
        } else {
          exitAt = nextEnter - 0.16;
          exitDur = 0.32;
        }
      } else {
        exitAt = lastEnd + 2.5;
        exitDur = 0.8;
        final room = tl.duration - lastEnd;
        if (room > 0.3 && room < 3.3) {
          exitDur = math.min(0.8, room);
          exitAt = tl.duration - exitDur;
        }
      }
      exitAt = math.max(exitAt, enter + 0.05);
      lines.add(VisualLine(words, enter, exitAt, exitDur));
      events.add(exitAt);
    }
    events.addAll([for (final d in dots) d.$1]);
    final m = MacText.measure('H', font);
    return VisualPrepared(
      lines: lines,
      enters: [for (final l in lines) l.enter],
      font: font,
      fontSize: fontSize,
      unit: unit,
      capHeight: fontSize * 0.705,
      descent: m.descent,
      dots: dots,
      events: events..sort(),
      maxWidth: W * 0.9,
      reduceMotion: env.reduceMotion,
    );
  }

  @override
  FrameDemand demand(VisualPrepared p, double t, MacEnv env) {
    if (p.lines.isEmpty || t >= p.lines.last.exitAt + p.lines.last.exitDur) return const FrameIdle(null);
    final i = lowerBound(p.events, t - busy);
    if (i < p.events.length && p.events[i] <= t) return const FrameAnimating(120);
    if (p.dots.any((d) => t >= d.$1 && t < d.$2)) return FrameAnimating(env.reduceMotion ? 10 : 30);
    final next = lowerBound(p.events, t + 1e-6);
    return FrameIdle(next < p.events.length ? p.events[next] : null);
  }

  @override
  void paint(Canvas canvas, Size size, VisualPrepared p, double t, MacEnv env) {
    final centre = Offset(size.width / 2, size.height / 2);
    for (final (a, b) in p.dots) {
      if (t >= a && t < b) {
        final k = smoothstep(a, a + 0.5, t) * (1 - smoothstep(b - 0.45, b - 0.05, t));
        drawDots(canvas, centre, p.unit, t, k, env);
      }
    }
    final li = lowerBound(p.enters, t + 1e-9) - 1;
    if (li < 0) return;
    if (li > 0) _drawLine(canvas, p.lines[li - 1], p, t, env, centre);
    _drawLine(canvas, p.lines[li], p, t, env, centre);
  }

  static double scale(double s, bool first) {
    final b0 = first ? middle : bottom;
    if (s <= 0) return b0;
    if (s < 1) return lerpD(b0, middle, s);
    if (s < 2) return lerpD(middle, top, s - 1);
    return lerpD(top, gone, math.min(s - 2, 1.4));
  }

  static double slabAmount(double s) => 1 - smoothstep(0.02, 0.55, s);
  static double arrivalPresence(double age, bool rm) =>
      rm ? smoothstep(0, 0.28, age) : settledSpring(age, response: 0.22, damping: 1, settle: 0.5);

  void _drawLine(Canvas canvas, VisualLine line, VisualPrepared p, double t, MacEnv env, Offset centre) {
    if (!(t < line.exitAt + line.exitDur && t >= line.enter)) return;
    final rm = p.reduceMotion;
    final tf = math.min(t, line.exitAt);
    final exitK = rm ? smoothstep(line.exitAt, line.exitAt + line.exitDur, t) : Ease.inOutCubic((t - line.exitAt) / line.exitDur);
    final words = line.words;
    var k = -1;
    for (var i = 0; i < words.length; i++) {
      if (words[i].start - lead <= tf) k = i;
    }
    if (k < 0) return;
    double arrival(int j) {
      final age = tf - (words[j].start - lead);
      return rm ? smoothstep(0, 0.28, age) : settledSpring(age, response: 0.36, damping: 0.8);
    }

    final placed = <_Placed>[];
    var slot = 0.0;
    for (var j = k; j >= 0 && j >= k - 6; j--) {
      if (slot < 3) placed.add(_Placed(words[j], slot, tf - (words[j].start - lead), j == 0));
      slot += arrival(j);
    }
    final ordered = placed.reversed.toList();

    final gap = p.unit * 0.12;
    final heights = <double>[], presences = <double>[];
    var total = 0.0;
    for (var n = 0; n < ordered.length; n++) {
      final pw = ordered[n];
      final sc = scale(pw.slot, pw.first);
      final slab = slabAmount(pw.slot);
      final h = (p.capHeight + p.descent * 0.55 + p.fontSize * 0.26 * slab) * sc * p.unit / p.fontSize;
      final presence = (1 - smoothstep(2, 3, pw.slot)) * clamp01(arrivalPresence(pw.age, rm));
      total += h * presence + (n > 0 ? gap * presence * presences[n - 1] : 0);
      heights.add(h * presence);
      presences.add(presence);
    }
    var y = centre.dy - total / 2;
    for (var n = 0; n < ordered.length; n++) {
      ordered[n].cy = y + heights[n] / 2;
      y += heights[n] + (n + 1 < ordered.length ? gap * presences[n + 1] * presences[n] : 0);
    }

    var layered = false;
    if (exitK > 0) {
      final a = (1 - exitK) * (1 - exitK);
      final paint = Paint()..color = Color.fromRGBO(0, 0, 0, a);
      if (!rm && exitK > 0.02) paint.imageFilter = ui.ImageFilter.blur(sigmaX: p.unit * 0.22 * exitK, sigmaY: p.unit * 0.22 * exitK);
      canvas.saveLayer(null, paint);
      canvas.translate(0, -p.unit * 3.2 * exitK);
      layered = true;
    }
    // A soft scrim under the stack keeps it legible on bright wallpapers.
    final sw = math.min(p.maxWidth * 0.55, p.fontSize * 4.2), sh = math.max(total, p.unit * 2) * 0.95;
    final scrimA = smoothstep(line.enter, line.enter + 0.25, t);
    if (scrimA > 0.002) {
      canvas.save();
      canvas.translate(centre.dx, centre.dy);
      canvas.scale(1, sh / sw);
      canvas.drawRect(
        Rect.fromLTRB(-sw, -sw, sw, sw),
        Paint()
          ..shader = ui.Gradient.radial(Offset.zero, sw, [
            Color.fromRGBO(0, 0, 0, 0.26 * scrimA),
            Color.fromRGBO(0, 0, 0, 0.10 * scrimA),
            const Color(0x00000000),
          ], [0, 0.5, 1]),
      );
      canvas.restore();
    }
    for (final pw in ordered) {
      _drawWord(canvas, pw, p, t, env, centre);
    }
    if (layered) canvas.restore();
  }

  void _drawWord(Canvas canvas, _Placed pw, VisualPrepared p, double t, MacEnv env, Offset centre) {
    final c = env.colors;
    final w = pw.word;
    final rm = p.reduceMotion;
    final s = pw.slot;
    final leave = smoothstep(2, 3, s);
    if (!(leave < 0.995 && pw.age > 0)) return;
    final slab = slabAmount(s);
    var fs = scale(s, pw.first) * p.unit / p.fontSize;

    final iconAge = pw.age - 0.08;
    final iconOn = iconAge <= 0 ? 0.0 : (rm ? smoothstep(0, 0.3, iconAge) : settledSpring(iconAge, response: 0.5, damping: 0.5));
    final iconGap = p.fontSize * (0.14 + 0.16 * slab);
    final iconSize = p.fontSize * 0.74;
    // The SF Symbol itself where the phone draws it (iOS), as wide as the Mac measures it; the
    // Material stand-in elsewhere.
    final sym = w.symbol == null ? null : SymbolImages.get(w.symbol!, weight: 700);
    final hasIcon = sym != null || w.icon != null;
    final iconW = sym != null ? sym.width * iconSize / SymbolImages.renderSize : (w.icon == null ? 0.0 : iconSize);
    final iconSpace = !hasIcon ? 0.0 : (iconW + iconGap) * math.min(1.0, iconOn);
    final unitWidth = w.width + 2 * p.fontSize * 0.16 * slab + iconSpace;
    fs = math.min(fs, p.maxWidth / math.max(unitWidth, 1));

    final enter = rm ? 1.0 : settledSpring(pw.age, response: 0.34, damping: 0.72);
    final reveal = rm ? smoothstep(0, 0.2, pw.age) : Ease.outCubic(pw.age / 0.2);
    final slideX = rm ? 0.0 : w.sweep * p.unit * 1.1 * (1 - enter);
    final spin = rm ? 0.0 : w.sweep * 0.13 * (1 - enter);

    final alpha = (1 - leave) * smoothstep(0, 0.06, pw.age);
    if (alpha <= 0.002) return;
    final layer = Paint()..color = Color.fromRGBO(0, 0, 0, alpha);
    if (leave > 0.01 && !rm) layer.imageFilter = ui.ImageFilter.blur(sigmaX: p.unit * 0.3 * leave, sigmaY: p.unit * 0.3 * leave);
    canvas.saveLayer(null, layer);
    final cx = centre.dx - w.iconSide * iconSpace / 2 * fs + slideX;
    canvas.translate(cx, pw.cy - p.unit * 0.9 * leave);
    canvas.rotate(w.tilt + spin);
    canvas.scale(fs, fs);

    // Word frame (drawing units): visual centre at 0, baseline at +capHeight/2.
    final baseline = Offset(-w.width / 2, p.capHeight / 2);
    final shear = Matrix4.identity()..setEntry(0, 1, w.skew);

    if (hasIcon && iconOn > 0.001) {
      canvas.save();
      final ix = w.iconSide * (w.width / 2 + iconGap + iconW / 2);
      canvas.translate(ix, 0);
      canvas.scale(iconOn, iconOn);
      if (!rm) canvas.rotate(-w.iconSide * 0.6 * (1 - iconOn));
      final ia = clamp01(iconOn * 3);
      if (!SymbolImages.draw(canvas, w.symbol, iconSize, c.highlight.alpha(ia).color, Offset.zero, weight: 700)) {
        final icon = w.icon!;
        MacText.draw(
          canvas,
          String.fromCharCode(icon.codePoint),
          MacFont(iconSize, family: icon.fontFamily, weight: FontWeight.w400),
          c.highlight.alpha(ia).color,
          Offset.zero,
        );
      }
      canvas.restore();
    }

    final padX = p.fontSize * 0.16, padY = p.fontSize * 0.11;
    final slabRect = Rect.fromLTWH(-w.width / 2 - padX, -p.capHeight / 2 - padY, w.width + 2 * padX, p.capHeight + p.descent * 0.85 + padY * 1.5);
    canvas.save();
    if (reveal < 1) {
      final wv = slabRect.width * 1.3 * reveal;
      final clip = w.sweep < 0
          ? Rect.fromLTWH(slabRect.left - slabRect.width * 0.15, -p.fontSize, wv, p.fontSize * 2)
          : Rect.fromLTWH(slabRect.right + slabRect.width * 0.15 - wv, -p.fontSize, wv, p.fontSize * 2);
      canvas.clipRect(clip);
    }
    if (slab > 0.005) {
      var kept = slabRect;
      if (slab < 1) {
        final cut = slabRect.width * (1 - slab);
        kept = w.sweep < 0
            ? Rect.fromLTWH(slabRect.left + cut, slabRect.top, slabRect.width - cut, slabRect.height)
            : Rect.fromLTWH(slabRect.left, slabRect.top, slabRect.width - cut, slabRect.height);
      }
      canvas.saveLayer(null, Paint());
      canvas.save();
      canvas.transform(shear.storage);
      canvas.rotate(w.slabTilt);
      canvas.drawRect(kept, Paint()..color = c.highlight.color);
      canvas.restore();
      canvas.save();
      canvas.transform(shear.storage);
      canvas.saveLayer(null, Paint()..blendMode = BlendMode.dstOut);
      MacText.drawOnBaseline(canvas, w.text, p.font, const Color(0xFFFFFFFF), baseline);
      canvas.restore();
      canvas.restore();
      canvas.restore();
    }
    final quiet = smoothstep(1.1, 2, s);
    final col = c.secondary.mix(c.text, 1 - slab).mix(c.secondary, 0.35 * quiet);
    canvas.transform(shear.storage);
    MacText.drawOnBaseline(canvas, w.text, p.font, col.color, baseline);
    canvas.restore();
    canvas.restore();
  }

  static void drawDots(Canvas canvas, Offset centre, double unit, double t, double alpha, MacEnv env) {
    if (alpha <= 0.005) return;
    for (var k = 0; k < 3; k++) {
      final breathe = env.reduceMotion ? 0.5 : 0.5 + 0.5 * math.sin(2 * math.pi * t / 1.8 - k * 0.9);
      final r = unit * (0.11 + 0.04 * breathe);
      final x = centre.dx + (k - 1) * unit * 0.62;
      softDot(canvas, Offset(x, centre.dy), r, env.colors.text.alpha(alpha * (0.4 + 0.5 * breathe)).color);
    }
  }

  static void softDot(Canvas canvas, Offset c, double r, Color color) {
    final edge = r * 1.15;
    canvas.drawRect(
      Rect.fromCircle(center: c, radius: edge),
      Paint()..shader = ui.Gradient.radial(c, edge, [color, color, color.withValues(alpha: 0)], [0, 0.8, 1]),
    );
  }
}

/// Ease.spring that lands exactly on 1 by `settle` seconds.
double settledSpring(double age, {required double response, required double damping, double settle = 0.9}) {
  if (age >= settle) return 1;
  final s = Ease.spring(age, response: response, damping: damping);
  return 1 - (1 - s) * (1 - smoothstep(settle * 0.6, settle, age));
}

class VisualWord {
  VisualWord(this.text, this.start, this.end, this.width, this.icon, this.iconSide, this.tilt, this.skew, this.slabTilt, this.sweep,
      {this.symbol});
  final String text;
  final double start, end, width;
  final IconData? icon;

  /// The SF Symbol the Mac draws beside this word.
  final String? symbol;
  final double iconSide, tilt, skew, slabTilt, sweep;
}

class VisualLine {
  VisualLine(this.words, this.enter, this.exitAt, this.exitDur);
  final List<VisualWord> words;
  final double enter, exitAt, exitDur;
}

class VisualPrepared {
  VisualPrepared({
    required this.lines,
    required this.enters,
    required this.font,
    required this.fontSize,
    required this.unit,
    required this.capHeight,
    required this.descent,
    required this.dots,
    required this.events,
    required this.maxWidth,
    required this.reduceMotion,
  });
  final List<VisualLine> lines;
  final List<double> enters;
  final MacFont font;
  final double fontSize, unit, capHeight, descent;
  final List<(double, double)> dots; // calm windows (intro, long gaps)
  final List<double> events; // sorted: everything that starts motion
  final double maxWidth;
  final bool reduceMotion;
}

class _Placed {
  _Placed(this.word, this.slot, this.age, this.first);
  final VisualWord word;
  final double slot, age;
  final bool first;
  double cy = 0;
}
