import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../color_utils.dart';
import '../../core/style_catalog.dart';
import 'glyph_fx.dart' show fxHash3;
import 'mac_kit.dart';

/// Dart twin of the Mac's EffectKit (Sources/Styles/Effects/EffectKit.swift): the Visualizers'
/// shared layout (lines wrapped and measured once), stage timing (onStage, energy, Attack) and the
/// drawing helpers. Words are text here (the Mac draws glyph outlines); letters carry their extents
/// so letter-by-letter lighting works the same way.

class FxOptions {
  const FxOptions({
    this.baseSize = 46,
    this.wrap = 0.78,
    this.lineSpacing = 1.22,
    this.rounded = false,
    this.weight = FontWeight.w700,
  });
  final double baseSize, wrap, lineSpacing;
  final bool rounded;
  final FontWeight weight;
}

class FxLetter {
  const FxLetter(this.text, this.x0, this.x1);
  final String text;
  final double x0, x1;
  double get mid => (x0 + x1) / 2;
}

class EWord {
  EWord(this.text, this.start, this.end, this.width, this.x, this.row, this.letters);
  final String text;
  final double start, end, width;

  /// Left edge, relative to the centre of its row.
  final double x;
  final int row;
  final List<FxLetter> letters;

  double progress(double t) => clamp01((t - start) / math.max(end - start, 0.1));
}

class ELine {
  ELine(this.index, this.start, this.end, this.lastWordEnd, this.words, this.rows);
  final int index;
  final double start, end, lastWordEnd;
  final List<EWord> words;
  final int rows;
}

class OnStage {
  const OnStage(this.line, this.appear, this.leave);
  final ELine line;
  final double appear, leave;
  double get presence => appear * (1 - leave);
  double shift(double distance) => (1 - Ease.outCubic(appear)) * distance - Ease.outCubic(leave) * distance;
}

/// A stretch of motion (`EffectSpan`): the stage draws at least [fps] from [from] to [to].
class EffectSpan {
  const EffectSpan(this.from, this.to, this.fps);
  final double from, to, fps;
}

class EffectLayout {
  EffectLayout({
    required this.lines,
    required this.font,
    required this.fontSize,
    required this.ascent,
    required this.descent,
    required this.lineHeight,
    required this.unit,
    required this.size,
    required this.seed,
    required this.duration,
    this.spans = const [],
  });

  final List<ELine> lines;
  final MacFont font;
  final double fontSize, ascent, descent, lineHeight, unit;
  final Size size;
  final int seed;
  final double duration;

  /// When something moves, sorted by start (the Mac's per-effect `spans`, for demand()).
  final List<EffectSpan> spans;

  double get W => size.width;
  double get H => size.height;

  static EffectLayout build(MacTimeline tl, MacEnv env, FxOptions o, {List<EffectSpan> Function(List<ELine> lines)? spans}) {
    final W = env.W, H = env.H;
    final unit = math.max(math.min(math.min(W / 1512, H / 560), env.maxContentScale), 0.16);
    final fontSize = math.max(7.0, (o.baseSize * unit * env.sizeScale).roundToDouble());
    final MacFont font;
    if (o.rounded) {
      font = MacFont(fontSize, family: LyricFontChoice.sfRounded.family, weight: o.weight == FontWeight.w700 ? FontWeight.w800 : o.weight, variable: true);
    } else if (o.weight != FontWeight.w700 &&
        (env.font == LyricFontChoice.sfPro || env.font == LyricFontChoice.sfRounded || env.font == LyricFontChoice.newYork)) {
      font = MacFont(fontSize, family: env.font.family, weight: o.weight, variable: true);
    } else {
      font = MacFont.lyric(env.font, fontSize);
    }
    final probe = MacText.measure('Hg', font);
    final ascent = fontSize * 0.952, descent = fontSize * 0.241;
    final space = MacText.measure(' ', font).width;
    final maxRow = W * o.wrap;
    final lines = <ELine>[];
    for (var li = 0; li < tl.lines.length; li++) {
      final line = tl.lines[li];
      final widths = [for (final w in line.words) MacText.measure(w.text, font).width];
      final rows = <List<int>>[[]];
      var rowW = 0.0;
      for (var i = 0; i < widths.length; i++) {
        final add = rows.last.isEmpty ? widths[i] : widths[i] + space;
        if (rowW + add > maxRow && rows.last.isNotEmpty) {
          rows.add([i]);
          rowW = widths[i];
        } else {
          rows.last.add(i);
          rowW += add;
        }
      }
      final words = List<EWord?>.filled(line.words.length, null);
      for (var r = 0; r < rows.length; r++) {
        final row = rows[r];
        final total = row.fold<double>(0, (s, i) => s + widths[i]) + space * math.max(row.length - 1, 0);
        var x = -total / 2;
        for (final i in row) {
          final w = line.words[i];
          words[i] = EWord(w.text, w.start, w.end, widths[i], x, r, letters(w.text, font));
          x += widths[i] + space;
        }
      }
      final lastEnd = line.words.isEmpty ? line.start : line.words.last.end;
      final next = li + 1 < tl.lines.length ? tl.lines[li + 1].start : double.infinity;
      final end = next - lastEnd < 4 ? next : lastEnd + 1.2;
      lines.add(ELine(li, line.start, math.max(end, lastEnd), lastEnd, [for (final w in words) ?w], rows.length));
    }
    assert(probe.width >= 0);
    return EffectLayout(
      lines: lines,
      font: font,
      fontSize: fontSize,
      ascent: ascent,
      descent: descent,
      lineHeight: fontSize * o.lineSpacing,
      unit: unit,
      size: env.canvas,
      seed: env.seed,
      duration: tl.duration,
      spans: spans == null ? const [] : (spans(lines)..sort((a, b) => a.from.compareTo(b.from))),
    );
  }

  /// Letters with their horizontal extents (advance-based), from the word's left edge.
  static List<FxLetter> letters(String text, MacFont font) {
    final out = <FxLetter>[];
    var prefix = '';
    var x = 0.0;
    for (final ch in text.characters) {
      prefix += ch;
      final nx = MacText.measure(prefix, font).width;
      if (ch.trim().isNotEmpty) out.add(FxLetter(ch, x, nx));
      x = nx;
    }
    return out;
  }

  int line(double t, {double lead = 0}) {
    var lo = 0, hi = lines.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (lines[mid].start - lead <= t) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo - 1;
  }

  double rowY(ELine line, int row, double cy) => cy + (row - (line.rows - 1) / 2) * lineHeight;

  Offset origin(ELine line, EWord w, double cx, double cy) => Offset(cx + w.x, rowY(line, w.row, cy));

  List<OnStage> onStage(double t, {required double enter, required double exit}) {
    final i = line(t, lead: enter);
    if (i < 0) return const [];
    final out = <OnStage>[];
    for (var j = math.max(0, i - 3); j <= i; j++) {
      final l = lines[j];
      final leaveAt = l.end - enter * 0.5;
      if (!(t >= l.start - enter && t < leaveAt + exit)) continue;
      out.add(OnStage(l, smoothstep(l.start - enter, l.start, t), smoothstep(leaveAt, leaveAt + exit, t)));
    }
    return out;
  }

  double centreY([double fraction = 0.5]) => H * fraction;

  /// Draws a word's text with its left edge / vertical centre at [o] (the Mac's WordShape origin).
  void drawWord(Canvas canvas, String text, Offset o, Color color, {Color? glow, double radius = 0}) =>
      MacText.draw(canvas, text, font, color, o, anchor: MacAnchor.leading, shadow: glow, shadowRadius: radius);

  /// Draws one letter of a word placed at [o].
  void drawLetter(Canvas canvas, FxLetter l, Offset o, Color color, {Color? glow, double radius = 0}) =>
      MacText.draw(canvas, l.text, font, color, Offset(o.dx + l.x0, o.dy), anchor: MacAnchor.leading, shadow: glow, shadowRadius: radius);
}

abstract final class EffectTiming {
  /// Demand from spans; [ambient] keeps a floor rate while lyrics are around (visualizer effects).
  static FrameDemand demand(EffectLayout p, double t, {double? ambient, required bool reduceMotion}) =>
      spansDemand(p.spans, t, ambient: ambient, reduceMotion: reduceMotion);

  /// [demand] over a sorted span list (Departures builds its spans without an EffectLayout).
  static FrameDemand spansDemand(List<EffectSpan> spans, double t, {double? ambient, required bool reduceMotion}) {
    var fps = 0.0;
    var next = double.infinity;
    for (final s in spans) {
      if (s.from > t) {
        next = math.min(next, s.from);
        break;
      }
      if (t < s.to) fps = math.max(fps, s.fps);
    }
    if (ambient != null && !reduceMotion) fps = math.max(fps, ambient);
    if (reduceMotion && fps > 0) fps = math.min(fps, 30);
    return fps > 0 ? FrameAnimating(fps) : FrameIdle(next.isFinite ? next : null);
  }

  /// The common shape: a line arrives, each word lights and settles, the line leaves.
  static List<EffectSpan> standard(List<ELine> lines, {required double enter, required double wordAfter, required double exit, double fps = 120}) => [
        for (final l in lines) ...[
          EffectSpan(l.start - enter, l.start + 0.05, fps),
          for (final w in l.words) EffectSpan(w.start - 0.04, w.start + wordAfter, fps),
          EffectSpan(l.end - enter * 0.5 - 0.02, l.end - enter * 0.5 + exit, fps),
        ],
      ];

  static double energyLine(ELine? line, double t, {double decay = 0.45}) {
    if (line == null) return 0;
    var e = 0.0;
    for (final w in line.words) {
      if (w.start <= t && t - w.start < decay * 6) {
        final age = t - w.start;
        e += smoothstep(0, 0.09, age) * math.exp(-age / decay);
      }
    }
    return e;
  }

  static double energy(EffectLayout p, double t, {double decay = 0.45}) {
    final i = p.line(t);
    if (i < 0) return 0;
    var e = 0.0;
    for (var j = math.max(0, i - 1); j <= i; j++) {
      e += energyLine(p.lines[j], t, decay: decay);
    }
    return 1.6 * (1 - math.exp(-e / 1.6));
  }
}

abstract final class Attack {
  static double light(double age, {double tau = 0.035}) => age <= 0 ? 0 : 1 - math.exp(-age / tau);
}

abstract final class LineHandoff {
  static const leaveFade = 0.10;
  static double show(double appear, double leave) => smoothstep(0.86, 1, appear) * (1 - smoothstep(0, leaveFade, leave));
}

abstract final class FX {
  /// A word drawn unlit, then lit from the left to [progress] with a soft edge (karaoke wipe).
  static void wipe(Canvas canvas, EffectLayout p, String text, Offset o, double width, double progress,
      {required RGBA unlit, required RGBA lit, RGBA? glow, double radius = 0, double feather = 10}) {
    if (progress < 1) p.drawWord(canvas, text, o, unlit.color);
    if (progress <= 0) return;
    final x = o.dx;
    if (progress >= 1) {
      p.drawWord(canvas, text, o, lit.color, glow: glow?.color, radius: radius);
      return;
    }
    final edge = x - feather + (width + feather * 2) * progress;
    final bounds = Rect.fromLTRB(x - feather * 2 - radius * 2, o.dy - p.fontSize * 2, x + width + feather * 2 + radius * 2, o.dy + p.fontSize * 2);
    canvas.saveLayer(bounds, Paint());
    p.drawWord(canvas, text, o, lit.color, glow: glow?.color, radius: radius);
    canvas.drawRect(
      bounds,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = ui.Gradient.linear(Offset(edge - feather, 0), Offset(edge + feather, 0), const [Color(0xFFFFFFFF), Color(0x00FFFFFF)]),
    );
    canvas.restore();
  }

  static double letterLit(FxLetter l, double wordX, double width, double progress, {double feather = 8}) {
    if (progress <= 0) return 0;
    final edge = wordX - feather + (width + feather * 2) * progress;
    return smoothstep(wordX + l.x0 - feather, wordX + l.x0 + feather, edge);
  }

  static Path circle(Offset c, double r) => Path()..addOval(Rect.fromCircle(center: c, radius: r));
}

(double, double, double) hash3(int a, int b, int c, int seed) => fxHash3(a, b, c, seed);

/// Cheap smooth 1-D value noise (deterministic), as `valueNoise` in EffectKit.swift.
double valueNoise(double x, int seed) {
  final i = x.floorToDouble(), f = x - i;
  double h(double n) {
    var z = n.toInt() * 0x9E3779B97F4A7C15 + seed;
    z = (z ^ (z >>> 30)) * 0xBF58476D1CE4E5B9;
    z = (z ^ (z >>> 27)) * 0x94D049BB133111EB;
    return ((z ^ (z >>> 31)) >>> 11) / 9007199254740992.0;
  }

  final u = f * f * (3 - 2 * f);
  return h(i) * (1 - u) + h(i + 1) * u;
}

extension RGBAFx on RGBA {
  double get luminance => 0.2126 * r + 0.7152 * g + 0.0722 * b;

  (double, double, double) get _hsv {
    final mx = math.max(r, math.max(g, b)), mn = math.min(r, math.min(g, b)), d = mx - mn;
    var h = 0.0;
    if (d > 0) {
      if (mx == r) {
        h = (g - b) / d;
      } else if (mx == g) {
        h = (b - r) / d + 2;
      } else {
        h = (r - g) / d + 4;
      }
      h /= 6;
      if (h < 0) h += 1;
    }
    return (h, mx == 0 ? 0 : d / mx, mx);
  }

  RGBA hueShifted(double turns) {
    final (h, s, v) = _hsv;
    return rgbaHsv((h + turns) % 1, s, v, a);
  }

  RGBA saturated(double minS, {double? value}) {
    final (h, s, mx) = _hsv;
    return rgbaHsv(h, math.max(s, minS), value ?? math.max(mx, 0.6), a);
  }
}

RGBA rgbaHsv(double h, double s, double v, [double a = 1]) {
  final i = (h * 6).floor() % 6, f = h * 6 - (h * 6).floorToDouble();
  final p = v * (1 - s), q = v * (1 - f * s), u = v * (1 - (1 - f) * s);
  return switch ((i + 6) % 6) {
    0 => RGBA(v, u, p, a),
    1 => RGBA(q, v, p, a),
    2 => RGBA(p, v, u, a),
    3 => RGBA(p, q, v, a),
    4 => RGBA(u, p, v, a),
    _ => RGBA(v, p, q, a),
  };
}

/// A ported Visualizer: the shared layout plus its own draw.
abstract class FxStyle extends MacStyle<EffectLayout> {
  const FxStyle();
  FxOptions get options;

  /// The Mac effect's spans of motion (`XFX.spans`).
  List<EffectSpan> spans(List<ELine> lines) => const [];

  /// Aurora, Rain, Vinyl and Halo are living scenes: they keep moving between words.
  double? get ambient => null;

  @override
  EffectLayout prepare(MacTimeline tl, MacEnv env) => EffectLayout.build(tl, env, options, spans: spans);

  @override
  FrameDemand demand(EffectLayout p, double t, MacEnv env) => EffectTiming.demand(p, t, ambient: ambient, reduceMotion: env.reduceMotion);
}
