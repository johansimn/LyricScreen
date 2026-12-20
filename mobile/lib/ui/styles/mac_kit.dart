import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/demo_content.dart';

import '../../core/album_colors.dart';
import '../../core/apple_assets.dart';
import '../../core/models.dart';
import '../color_utils.dart';
import '../../core/style_catalog.dart';
import 'effect_stage.dart';
import 'glyph_fx.dart';

/// The Mac's style contract, in Dart, so Swift styles port line by line:
///   prepare(timeline, env) -> P     (layout and measuring; once per song + environment)
///   paint(canvas, P, t, env)        (a picture of song time t; pure)
/// plus Dart twins of StyleKit's helpers (smoothstep, Ease, SettledSteps, RGBA mixing) and a
/// text drawer that matches SwiftUI's `GraphicsContext.draw(Text, at:anchor:)`.

// MARK: - Environment and timeline

/// `StyleEnvironment`.
class MacEnv {
  MacEnv({
    required this.canvas,
    required this.font,
    required this.sizeScale,
    required this.colors,
    required this.album,
    required this.fullScreen,
    required this.reduceMotion,
    required this.lowPower,
    required this.seed,
    this.topInset = 0,
  });

  final Size canvas;
  final LyricFontChoice font;
  final double sizeScale;
  final LyricColors colors;
  final AlbumBackground? album;

  /// Surface: fullScreen, else the preview surface (window stage and tiles).
  final bool fullScreen;
  final bool reduceMotion;

  /// Gallery tiles: the lighter paths (the Mac's lowPower).
  final bool lowPower;
  final int seed;

  /// The full-screen safe area's top inset (a notch or status bar), as the Mac's `topInset`.
  final double topInset;

  double get W => canvas.width;
  double get H => canvas.height;

  /// A full-screen scene fills the display while keeping its typography comfortably sized.
  double get maxContentScale =>
      fullScreen ? math.max(0.3, math.min(math.min(W / 1100, H / 760), 1.35)) : double.infinity;

  static MacEnv of(EffectStageArgs a) => MacEnv(
        canvas: a.canvas,
        font: a.settings.font,
        sizeScale: a.settings.textScale,
        colors: a.colors,
        album: a.albumBackground,
        fullScreen: a.fullScreen,
        reduceMotion: a.settings.reduceMotion,
        lowPower: a.preview,
        // The demo song's ID is "style-preview" on the Mac, so layouts match it exactly.
        seed: identical(a.lyrics, StyleSample.lyrics) ? macStableHash('style-preview') : fxSongSeed(a.lyrics),
        topInset: a.fullScreen ? a.topInset : 0,
      );

  /// Everything prepare() may depend on.
  String get key =>
      '${canvas.width.toStringAsFixed(1)}x${canvas.height.toStringAsFixed(1)}|${font.name}|${sizeScale.toStringAsFixed(3)}|$fullScreen|$reduceMotion|$lowPower|$seed|${topInset.toStringAsFixed(1)}|'
      '${colors.text.color.toARGB32()}|${colors.highlight.color.toARGB32()}|${colors.secondary.color.toARGB32()}|'
      '${album?.surface.color.toARGB32()}|${album?.light.color.toARGB32()}|${album?.shadow.color.toARGB32()}';
}

class MacWord {
  const MacWord(this.text, this.start, this.end);
  final String text;
  final double start;
  final double end;
}

class MacLine {
  const MacLine(this.start, this.end, this.words, this.text);
  final double start;
  final double end;
  final List<MacWord> words;
  final String text;
}

/// `LyricsTimeline`.
class MacTimeline {
  MacTimeline(this.lines, this.duration);
  final List<MacLine> lines;
  final double duration;

  /// `LyricsTimeline.init`: trimmed words, repaired starts and ends, sorted lines.
  factory MacTimeline.of(Lyrics lyrics, double duration) {
    final raw = <(double, double, List<MacWord>, String)>[];
    for (final l in lyrics.lines) {
      final ls = l.start.isFinite ? math.max(0.0, l.start) : 0.0;
      final words = <MacWord>[];
      for (final w in l.words) {
        final text = w.text.trim();
        if (text.isEmpty) continue;
        words.add(MacWord(text, w.start.isFinite ? math.max(0.0, w.start) : ls, w.end));
      }
      if (words.isEmpty) continue;
      var le = l.end;
      if (!le.isFinite || le < ls) le = math.max(words.last.start, ls) + 0.25;
      raw.add((ls, le, words, l.displayText));
    }
    raw.sort((a, b) => a.$1.compareTo(b.$1));
    var floor = 0.0;
    final lines = <MacLine>[];
    for (var li = 0; li < raw.length; li++) {
      final nextLineStart = li + 1 < raw.length ? raw[li + 1].$1 : duration;
      final ws = raw[li].$3;
      final fixed = <MacWord>[];
      for (var wi = 0; wi < ws.length; wi++) {
        final w = ws[wi];
        final start = math.max(w.start, floor);
        final nextStart = wi + 1 < ws.length ? ws[wi + 1].start : nextLineStart;
        final end = w.end.isFinite ? w.end : math.min(start + 0.35, nextStart);
        final limit = nextStart > start ? nextStart : start + 0.025;
        fixed.add(MacWord(w.text, start, math.min(math.max(end, start + 0.025), limit)));
        floor = start;
      }
      lines.add(MacLine(raw[li].$1, raw[li].$2, fixed, raw[li].$4));
    }
    return MacTimeline(lines, duration);
  }

}

/// FNV-1a over UTF-8, as `stableHash` in StyleKit.swift.
int macStableHash(String s) {
  var h = 0xcbf29ce484222325;
  for (final b in s.codeUnits) {
    if (b < 0x80) {
      h = (h ^ b) * 0x100000001b3;
    } else {
      for (final u in String.fromCharCode(b).runes) {
        h = (h ^ (u & 0xFF)) * 0x100000001b3;
      }
    }
  }
  return h;
}

// MARK: - Animation primitives

double clamp01(double x) => x < 0 ? 0 : (x > 1 ? 1 : x);
double lerpD(double a, double b, double t) => a + (b - a) * t;
double smoothstep(double e0, double e1, double x) {
  if (e1 == e0) return x < e0 ? 0 : 1;
  final t = clamp01((x - e0) / (e1 - e0));
  return t * t * (3 - 2 * t);
}

abstract final class Ease {
  static double outCubic(double t) {
    final u = 1 - clamp01(t);
    return 1 - u * u * u;
  }

  static double inOutCubic(double t) {
    final x = clamp01(t);
    return x < 0.5 ? 4 * x * x * x : 1 - math.pow(-2 * x + 2, 3) / 2;
  }

  static double outBack(double t, [double s = 1.70158]) {
    final u = clamp01(t);
    final x = u * u * (2 - u) - 1;
    return 1 + x * x * ((s + 1) * x + s);
  }

  /// Closed-form damped spring from 0 to 1, `age` seconds after release.
  static double spring(double age, {double response = 0.42, double damping = 0.72}) {
    if (age <= 0) return 0;
    final w0 = 2 * math.pi / response;
    final wd = w0 * math.sqrt(math.max(1 - damping * damping, 1e-6));
    return 1 - math.exp(-damping * w0 * age) * (math.cos(wd * age) + damping * w0 / wd * math.sin(wd * age));
  }
}

/// A value that steps to `values[k]` at `times[k]`, each step eased over `duration`.
class SettledSteps {
  SettledSteps({required this.times, required this.values, required this.initial, required this.duration, this.ease = Ease.inOutCubic});
  final List<double> times;
  final List<double> values;
  final double initial;
  final double duration;
  final double Function(double) ease;

  double valueAt(double t) {
    var lo = 0, hi = times.length;
    while (lo < hi) {
      final m = (lo + hi) >> 1;
      if (times[m] + duration <= t) {
        lo = m + 1;
      } else {
        hi = m;
      }
    }
    var v = lo > 0 ? values[lo - 1] : initial;
    var k = lo;
    while (k < times.length && times[k] <= t) {
      final prev = k > 0 ? values[k - 1] : initial;
      v += (values[k] - prev) * ease((t - times[k]) / duration);
      k++;
    }
    return v;
  }
}

/// First index whose value is >= x.
int lowerBound(List<double> a, double x) {
  var lo = 0, hi = a.length;
  while (lo < hi) {
    final m = (lo + hi) >> 1;
    if (a[m] < x) {
      lo = m + 1;
    } else {
      hi = m;
    }
  }
  return lo;
}

/// `SeededRandom`.
typedef SeededRandom = FxRandom;

extension RGBAMac on RGBA {
  RGBA alpha(double x) => RGBA(r, g, b, a * x);
}

// MARK: - Fonts and text

/// `FontChoice.nsFont(size:bold:)`: the user's lyric font at a size, bold (or medium).
class MacFont {
  const MacFont(this.size, {this.family, this.weight = FontWeight.w700, this.letterSpacing, this.fontFeatures, this.variable = false});

  final double size;
  final String? family;
  final FontWeight weight;
  final double? letterSpacing;
  final List<FontFeature>? fontFeatures;

  /// Also ask a variable font for this weight on its wght axis (static faces ignore it).
  final bool variable;

  List<FontVariation>? get variations => variable ? [FontVariation('wght', weight.value.toDouble()), FontVariation('opsz', size)] : null;

  factory MacFont.lyric(LyricFontChoice choice, double size, {bool bold = true}) {
    final weight = bold ? FontWeight.w700 : FontWeight.w500;
    return MacFont(size, family: choice.family, weight: weight, variable: true);
  }

  /// The system font (Phone Screen styles, labels).
  factory MacFont.system(double size, {FontWeight weight = FontWeight.w400, bool mono = false, bool rounded = false}) {
    final family = mono
        ? macMonoFamily
        : rounded
            ? LyricFontChoice.sfRounded.family
            : LyricFontChoice.sfPro.family;
    return MacFont(size, family: family, weight: weight, fontFeatures: mono ? const [FontFeature.tabularFigures()] : null, variable: true);
  }

  MacFont withSize(double s) => MacFont(s, family: family, weight: weight, letterSpacing: letterSpacing, fontFeatures: fontFeatures, variable: variable);
  MacFont withWeight(FontWeight w) => MacFont(size, family: family, weight: w, letterSpacing: letterSpacing, fontFeatures: fontFeatures, variable: variable);
  MacFont tracking(double t) => MacFont(size, family: family, weight: weight, letterSpacing: t, fontFeatures: fontFeatures, variable: variable);

  String get key => '${size.toStringAsFixed(2)}|$family|${weight.value}|$letterSpacing|${fontFeatures?.length}|$variable';

  TextStyle style(Color color, {List<Shadow>? shadows}) => TextStyle(
        color: color,
        fontSize: size,
        fontFamily: family,
        fontWeight: weight,
        letterSpacing: letterSpacing,
        fontFeatures: fontFeatures,
        fontVariations: variations,
        height: null,
        shadows: shadows,
      );
}

/// SF Mono where the phone handed it over (iOS, see [AppleAssets]), its stand-in elsewhere.
String get macMonoFamily => switch (defaultTargetPlatform) {
      TargetPlatform.windows => 'Cascadia Mono',
      TargetPlatform.linux => 'DejaVu Sans Mono',
      TargetPlatform.android => 'monospace',
      TargetPlatform.iOS when AppleAssets.loadedFamilies.contains('SF Mono') => 'SF Mono',
      _ => 'Menlo',
    };

class TextMetrics {
  const TextMetrics(this.width, this.ascent, this.descent, this.height);
  final double width;
  final double ascent;
  final double descent;

  /// The line box SwiftUI frames a Text with.
  final double height;
}

/// Where a drawn text sits relative to its point (SwiftUI `UnitPoint`).
class MacAnchor {
  const MacAnchor(this.x, this.y);
  final double x;
  final double y;
  static const center = MacAnchor(0.5, 0.5);
  static const leading = MacAnchor(0, 0.5);
  static const trailing = MacAnchor(1, 0.5);
  static const topLeading = MacAnchor(0, 0);
  static const top = MacAnchor(0.5, 0);
  static const bottom = MacAnchor(0.5, 1);
  static const bottomLeading = MacAnchor(0, 1);
  static const topTrailing = MacAnchor(1, 0);
}

abstract final class MacText {
  static final LinkedHashMap<String, TextPainter> _cache = LinkedHashMap();
  static final Map<String, TextMetrics> _metrics = {};

  static TextPainter _painter(String text, MacFont font, Color color, List<Shadow>? shadows) {
    final sh = shadows == null
        ? ''
        : shadows.map((s) => '${s.color.toARGB32()}/${s.blurRadius.toStringAsFixed(1)}/${s.offset.dx.toStringAsFixed(1)},${s.offset.dy.toStringAsFixed(1)}').join(';');
    final key = '$text|${font.key}|${color.toARGB32()}|$sh';
    final hit = _cache.remove(key);
    if (hit != null) {
      _cache[key] = hit;
      return hit;
    }
    final tp = TextPainter(
      text: TextSpan(text: text, style: font.style(color, shadows: shadows)),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    _cache[key] = tp;
    if (_cache.length > 900) _cache.remove(_cache.keys.first)?.dispose();
    return tp;
  }

  /// `measure(_:_:)`: typographic width, ascent and descent.
  static TextMetrics measure(String text, MacFont font) {
    final key = '$text|${font.key}';
    final hit = _metrics[key];
    if (hit != null) return hit;
    final tp = TextPainter(
      text: TextSpan(text: text.isEmpty ? ' ' : text, style: font.style(const Color(0xFFFFFFFF))),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final lm = tp.computeLineMetrics();
    final m = TextMetrics(
      text.isEmpty ? 0 : tp.width,
      lm.isEmpty ? font.size * 0.95 : lm.first.ascent,
      lm.isEmpty ? font.size * 0.25 : lm.first.descent,
      tp.height,
    );
    tp.dispose();
    if (_metrics.length > 4000) _metrics.clear();
    return _metrics[key] = m;
  }

  /// `GraphicsContext.draw(Text(...), at:, anchor:)`, with an optional `.shadow` filter
  /// (SwiftUI's shadow radius is the blur radius).
  static void draw(
    Canvas canvas,
    String text,
    MacFont font,
    Color color,
    Offset at, {
    MacAnchor anchor = MacAnchor.center,
    Color? shadow,
    double shadowRadius = 0,
    Offset shadowOffset = Offset.zero,
  }) {
    if (text.isEmpty || color.a <= 0.002) return;
    final shadows = shadow != null && shadow.a > 0.004 && shadowRadius > 0
        ? [Shadow(color: shadow, blurRadius: shadowRadius, offset: shadowOffset)]
        : null;
    final tp = _painter(text, font, color, shadows);
    tp.paint(canvas, Offset(at.dx - tp.width * anchor.x, at.dy - tp.height * anchor.y));
  }

  static final LinkedHashMap<String, TextPainter> _paintCache = LinkedHashMap();

  /// Text drawn with an arbitrary paint (a stroke, a blur, a blend mode). [key] must describe the
  /// paint fully: painters are cached by text, font and key.
  static void drawWith(Canvas canvas, String text, MacFont font, Paint paint, String key, Offset at,
      {MacAnchor anchor = MacAnchor.center}) {
    if (text.isEmpty) return;
    final k = '$text|${font.key}|$key';
    var tp = _paintCache.remove(k);
    tp ??= TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          foreground: paint,
          fontSize: font.size,
          fontFamily: font.family,
          fontWeight: font.weight,
          letterSpacing: font.letterSpacing,
          fontFeatures: font.fontFeatures,
          fontVariations: font.variations,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    _paintCache[k] = tp;
    if (_paintCache.length > 600) _paintCache.remove(_paintCache.keys.first)?.dispose();
    tp.paint(canvas, Offset(at.dx - tp.width * anchor.x, at.dy - tp.height * anchor.y));
  }

  /// [drawWith], placed like [drawOnBaseline]: the alphabetic baseline at y, the left edge at x.
  static void drawOnBaselineWith(Canvas canvas, String text, MacFont font, Paint paint, String key, Offset leftBaseline) {
    if (text.isEmpty) return;
    final k = '$text|${font.key}|$key';
    var tp = _paintCache.remove(k);
    tp ??= TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          foreground: paint,
          fontSize: font.size,
          fontFamily: font.family,
          fontWeight: font.weight,
          letterSpacing: font.letterSpacing,
          fontFeatures: font.fontFeatures,
          fontVariations: font.variations,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    _paintCache[k] = tp;
    if (_paintCache.length > 600) _paintCache.remove(_paintCache.keys.first)?.dispose();
    final base = tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    tp.paint(canvas, Offset(leftBaseline.dx, leftBaseline.dy - base));
  }

  /// Draws text so its alphabetic baseline sits at y and its left edge at x.
  static void drawOnBaseline(Canvas canvas, String text, MacFont font, Color color, Offset leftBaseline,
      {Color? shadow, double shadowRadius = 0}) {
    if (text.isEmpty || color.a <= 0.002) return;
    final shadows = shadow != null && shadow.a > 0.004 && shadowRadius > 0 ? [Shadow(color: shadow, blurRadius: shadowRadius)] : null;
    final tp = _painter(text, font, color, shadows);
    final base = tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    tp.paint(canvas, Offset(leftBaseline.dx, leftBaseline.dy - base));
  }
}

// MARK: - Shapes

/// SwiftUI's `.radialGradient(Gradient(colors:), center:, startRadius:, endRadius:)`: evenly spaced
/// colours (or [stops]) from startRadius to endRadius.
Shader macRadial(Offset c, double startR, double endR, List<Color> colors, [List<double>? stops]) {
  final s0 = endR <= 0 ? 0.0 : (startR / endR).clamp(0.0, 1.0);
  final base = stops ?? [for (var i = 0; i < colors.length; i++) colors.length == 1 ? 0.0 : i / (colors.length - 1)];
  return ui.Gradient.radial(c, math.max(endR, 0.001), colors, [for (final x in base) s0 + (1 - s0) * x]);
}

/// `Path(roundedRect:cornerRadius:style: .continuous)`: Apple's smooth corners, with the control
/// points SwiftUI produces. A corner runs 1.52866 r along each side in three cubics; on a side too
/// short for that the outer cubics tighten toward a circular corner, and below 2 r the radius
/// shrinks to half the side, exactly as SwiftUI does.
Path macContinuousRect(Rect rect, double radius) {
  final w = rect.width, h = rect.height;
  final r = math.max(0.0, math.min(radius, math.min(w, h) / 2));
  if (r <= 0) return Path()..addRect(rect);
  const ext = 1.52866495, d = 0.0749114, e = 0.631494, f = 0.16906001, g = 0.372824;
  double tight(double half) => ((math.min(ext * r, half) - r) / ((ext - 1) * r)).clamp(0.0, 1.0);
  final tx = tight(w / 2), ty = tight(h / 2);
  // Per side: how far the corner reaches, and its two outer control points.
  final x = (r + tx * (ext - 1) * r, (0.96 + 0.12849001 * tx) * r, (0.82 + 0.04840701 * tx) * r);
  final y = (r + ty * (ext - 1) * r, (0.96 + 0.12849001 * ty) * r, (0.82 + 0.04840701 * ty) * r);
  final path = Path();
  var first = true;
  void corner(Offset c, Offset inward, Offset outward, (double, double, double) sideIn, (double, double, double) sideOut) {
    Offset pt(double a, double b) => c + inward * a + outward * b;
    final start = pt(sideIn.$1, 0);
    if (first) {
      path.moveTo(start.dx, start.dy);
      first = false;
    } else {
      path.lineTo(start.dx, start.dy);
    }
    void cubic(Offset p1, Offset p2, Offset p3) => path.cubicTo(p1.dx, p1.dy, p2.dx, p2.dy, p3.dx, p3.dy);
    cubic(pt(sideIn.$2, 0), pt(sideIn.$3, 0), pt(e * r, d * r));
    cubic(pt(g * r, f * r), pt(f * r, g * r), pt(d * r, e * r));
    cubic(pt(0, sideOut.$3), pt(0, sideOut.$2), pt(0, sideOut.$1));
  }

  corner(rect.bottomRight, const Offset(0, -1), const Offset(-1, 0), y, x);
  corner(rect.bottomLeft, const Offset(1, 0), const Offset(0, -1), x, y);
  corner(rect.topLeft, const Offset(0, 1), const Offset(1, 0), y, x);
  corner(rect.topRight, const Offset(-1, 0), const Offset(0, 1), x, y);
  return path..close();
}

Path macCircle(Offset c, double r) => Path()..addOval(Rect.fromCircle(center: c, radius: r));

Paint macFill(Color c) => Paint()..color = c;

Paint macStroke(Color c, double width, {StrokeCap cap = StrokeCap.butt, StrokeJoin join = StrokeJoin.miter}) => Paint()
  ..color = c
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = cap
  ..strokeJoin = join;

/// A soft glow like `.shadow(color:radius:)` for a shape: drawn under it with a blur.
Paint macGlow(Color c, double radius) => Paint()
  ..color = c
  ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.5);

// MARK: - The stage

/// `FrameDemand`: how often the stage must redraw at song time t.
sealed class FrameDemand {
  const FrameDemand();
}

/// Nothing moves until song time [until] (null: nothing moves again).
final class FrameIdle extends FrameDemand {
  const FrameIdle(this.until);
  final double? until;
}

/// Something moves; [fps] is the lowest rate at which it still looks smooth.
final class FrameAnimating extends FrameDemand {
  const FrameAnimating(this.fps);
  final double fps;
}

/// A ported style: `prepare` once per song and environment, `paint` per frame.
abstract class MacStyle<P> {
  const MacStyle();
  String get id;
  P prepare(MacTimeline tl, MacEnv env);
  void paint(Canvas canvas, Size size, P p, double t, MacEnv env);

  /// What the frame driver needs at t (`LyricStyle.demand`). Default: always animating at 60.
  FrameDemand demand(P p, double t, MacEnv env) => const FrameAnimating(60);
}

/// The Mac's frame driver (`StageClock`): it sleeps while a style is idle, and with Reduce Motion
/// on it draws an animating style at the style's own rate, at most 60 fps; otherwise every
/// display frame. [last] is the song time of the frame on screen.
bool macFrameDue<P>(MacStyle<P> style, P p, MacEnv env, double last, double t) =>
    macDemandDue((at) => style.demand(p, at, env), env.reduceMotion, last, t);

/// [macFrameDue] for a stage that is not a [MacStyle]: [demand] is its port of the Mac style's
/// `demand(_:at:env:)`, asked at [last], the song time of the frame on screen.
bool macDemandDue(FrameDemand Function(double t) demand, bool reduceMotion, double last, double t) {
  if (t < last) return true; // a seek or a loop
  if (t == last) return false;
  switch (demand(last)) {
    case FrameIdle(:final until):
      return until != null && t >= until;
    case FrameAnimating(:final fps):
      if (!reduceMotion) return true;
      final rate = math.min(fps, 60.0);
      // A little slack so a 60 Hz display does not drop a frame to timer jitter.
      return rate <= 0 || t - last >= 1 / rate - 0.004;
  }
}

/// The song time of the frame on screen, shared by a stage's successive painters (kept in the
/// stage's State, so each stage on screen has its own).
class MacShownFrame {
  double? t;
}

class _Prepared {
  _Prepared(this.key, this.value);
  final String key;
  final Object? value;
}

final LinkedHashMap<String, _Prepared> _preparedCache = LinkedHashMap();

/// Draws a [MacStyle] for the stage arguments, keeping its prepared layout across frames.
class MacStyleStage<P> extends StatefulWidget {
  const MacStyleStage({super.key, required this.style, required this.args});

  final MacStyle<P> style;
  final EffectStageArgs args;

  @override
  State<MacStyleStage<P>> createState() => _MacStyleStageState<P>();
}

class _MacStyleStageState<P> extends State<MacStyleStage<P>> {
  final _shown = MacShownFrame();

  MacStyle<P> get style => widget.style;
  EffectStageArgs get args => widget.args;

  @override
  Widget build(BuildContext context) {
    final env = MacEnv.of(args);
    final lyrics = args.lyrics;
    final duration = args.duration ?? (lyrics.lines.isEmpty ? 0.0 : lyrics.lines.last.end + 4);
    final key = '${style.id}|${identityHashCode(lyrics)}|$duration|${env.key}';
    var hit = _preparedCache.remove(key);
    hit ??= _Prepared(key, style.prepare(MacTimeline.of(lyrics, duration), env));
    _preparedCache[key] = hit;
    if (_preparedCache.length > 90) _preparedCache.remove(_preparedCache.keys.first);
    // Its own layer: the stage around it relays out every tick, which would repaint a shared
    // layer and draw the frames the demand skips.
    return RepaintBoundary(
      child: CustomPaint(
        size: args.canvas,
        painter: _MacPainter<P>(style, hit.value as P, args.time, env, _shown, GlyphSampler.revision),
      ),
    );
  }
}

class _MacPainter<P> extends CustomPainter {
  _MacPainter(this.style, this.prepared, this.t, this.env, this.shown, Listenable repaint) : super(repaint: repaint);
  final MacStyle<P> style;
  final P prepared;
  final double t;
  final MacEnv env;
  final MacShownFrame shown;

  @override
  void paint(Canvas canvas, Size size) {
    shown.t = t;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    style.paint(canvas, size, prepared, t, env);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MacPainter<P> old) {
    if (!identical(old.prepared, prepared) || old.env.key != env.key || !identical(old.style, style)) return true;
    final last = shown.t;
    return last == null || macFrameDue(style, prepared, env, last, t);
  }
}

// MARK: - Glyph samples

/// Points inside a word's glyphs on a square grid of `pitch` (EffectBuilder.samples in Swift): the
/// word is rasterised at 3x3 pixels per cell and a cell counts when over 38 % covered. Flutter reads
/// pixels asynchronously, so [points] returns null the first time, samples in the background and
/// bumps [revision] (which repaints every Mac style stage) when the points are ready.
abstract final class GlyphSampler {
  static final ValueNotifier<int> revision = ValueNotifier(0);
  static final Map<String, List<Offset>> _done = {};
  static final Set<String> _pending = {};

  static List<Offset>? points(String text, MacFont font, double width, double ascent, double descent, double pitch) {
    final key = '$text|${font.family}|${font.weight.value}|${font.size}|${pitch.toStringAsFixed(3)}';
    final hit = _done[key];
    if (hit != null) return hit;
    if (_pending.add(key)) {
      _sample(text, font, width, ascent, descent, pitch).then((pts) {
        _pending.remove(key);
        if (_done.length > 600) _done.remove(_done.keys.first);
        _done[key] = pts;
        revision.value++;
      }, onError: (Object _) {
        _pending.remove(key);
      });
    }
    return null;
  }

  static Future<List<Offset>> _sample(String text, MacFont font, double width, double ascent, double descent, double pitch) async {
    const ss = 3;
    final scale = ss / pitch;
    final h = ascent + descent;
    final pw = (width * scale).ceil() + 2, ph = (h * scale).ceil() + 2;
    if (pw <= 0 || ph <= 0 || pw * ph >= 4000000) return const [];
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.drawRect(Rect.fromLTWH(0, 0, pw.toDouble(), ph.toDouble()), Paint()..color = const Color(0xFF000000));
    c.scale(scale);
    MacText.drawOnBaseline(c, text, font, const Color(0xFFFFFFFF), Offset(0, ascent));
    final image = await rec.endRecording().toImage(pw, ph);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    if (data == null) return const [];
    final out = <Offset>[];
    final cols = (width / pitch).floor() + 1, rows = (h / pitch).floor() + 1;
    for (var r = 0; r < rows; r++) {
      for (var col = 0; col < cols; col++) {
        var sum = 0;
        for (var dy = 0; dy < ss; dy++) {
          for (var dx = 0; dx < ss; dx++) {
            final x = col * ss + dx, y = r * ss + dy;
            if (x >= pw || y >= ph) continue;
            sum += data.getUint8((y * pw + x) * 4);
          }
        }
        if (sum / (ss * ss * 255) > 0.38) out.add(Offset((col + 0.5) * pitch, (r + 0.5) * pitch - h / 2));
      }
    }
    return out;
  }
}
