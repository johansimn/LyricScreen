import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/album_colors.dart';
import '../../core/models.dart';
import 'mac_kit.dart' show FrameAnimating, FrameDemand, FrameIdle;

/// Shared building blocks for the showpiece styles that the macOS app draws from glyph outlines
/// (Slime, Stained Glass, Cereal). Flutter has no public glyph-outline API, so letters are drawn
/// as text, one painter per letter, at the positions the whole word was laid out with; their
/// ink boxes are estimated from the font metrics and the character's class.
///
/// Also holds Dart twins of the Swift `SeededRandom`, `hash3`, `Ease` and `RGBA` colour helpers,
/// so ports can follow the Swift code line by line.

// MARK: - Random and easing (Swift twins)

const int _golden = 0x9E3779B97F4A7C15;

int _mix64(int z) {
  z = (z ^ (z >>> 30)) * 0xBF58476D1CE4E5B9;
  z = (z ^ (z >>> 27)) * 0x94D049BB133111EB;
  return z ^ (z >>> 31);
}

/// SplitMix64, as `SeededRandom` in StyleKit.swift.
class FxRandom {
  FxRandom(int seed, [int salt = 0]) : _state = seed + salt * _golden;

  int _state;

  int next() {
    _state += _golden;
    return _mix64(_state);
  }

  double unit() => (next() >>> 11) / 9007199254740992.0;
  double range(double a, double b) => a + (b - a) * unit();
}

/// Three deterministic values in 0..<1, as `hash3` in EffectKit.swift.
(double, double, double) fxHash3(int a, int b, int c, int seed) {
  var z = seed + a * _golden + b * 0xC2B2AE3D27D4EB4F + c * 0x165667B19E3779F9;
  double next() {
    z += _golden;
    return (_mix64(z) >>> 11) / 9007199254740992.0;
  }

  final x = next();
  final y = next();
  return (x, y, next());
}

/// FNV-1a over UTF-16 code units: stable across launches (unlike `String.hashCode`).
int fxStableHash(String s) {
  var h = 0xcbf29ce484222325;
  for (final c in s.codeUnits) {
    h = (h ^ c) * 0x100000001b3;
  }
  return h;
}

/// A seed for one song: the same lyrics always animate the same way.
int fxSongSeed(Lyrics lyrics) {
  var h = 0x51A1E5;
  for (final l in lyrics.lines) {
    h = (h ^ fxStableHash(l.text)) * 0x100000001b3;
    h ^= (l.start * 1000).round();
  }
  return h;
}

double fxClamp01(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

double fxSmoothstep(double e0, double e1, double x) {
  if (e1 == e0) return x < e0 ? 0 : 1;
  final t = fxClamp01((x - e0) / (e1 - e0));
  return t * t * (3 - 2 * t);
}

double fxFract(double x) => x - x.floorToDouble();

double easeOutCubicFx(double t) {
  final u = 1 - fxClamp01(t);
  return 1 - u * u * u;
}

double easeInOutCubicFx(double t) {
  final x = fxClamp01(t);
  return x < 0.5 ? 4 * x * x * x : 1 - math.pow(-2 * x + 2, 3).toDouble() / 2;
}

/// Swift `Ease.outBack`: starts at rest before the overshoot.
double easeOutBackFx(double t, [double s = 1.70158]) {
  final u = fxClamp01(t);
  final x = u * u * (2 - u) - 1;
  return 1 + x * x * ((s + 1) * x + s);
}

/// Swift `Ease.spring`: closed-form damped spring from 0 to 1, `age` seconds after release.
double springFx(double age, {double response = 0.42, double damping = 0.72}) {
  if (age <= 0) return 0;
  final w0 = 2 * math.pi / response;
  final wd = w0 * math.sqrt(math.max(1 - damping * damping, 1e-6));
  return 1 - math.exp(-damping * w0 * age) * (math.cos(wd * age) + damping * w0 / wd * math.sin(wd * age));
}

/// Index of the last start at or before [t] (-1 when none), for sorted starts.
int fxLastIndex(List<double> starts, double t) {
  var lo = 0, hi = starts.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (starts[mid] <= t) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo - 1;
}

// MARK: - Colour (Swift RGBA helpers on Flutter colours)

Color fxRgb(double r, double g, double b, [double a = 1]) =>
    Color.from(alpha: fxClamp01(a), red: fxClamp01(r), green: fxClamp01(g), blue: fxClamp01(b));

Color fxOpaque(Color c) => c.withValues(alpha: 1);

/// Component-wise mix, alpha included (Swift `RGBA.mix`).
Color fxMix(Color a, Color b, double t) => Color.from(
      alpha: a.a + (b.a - a.a) * t,
      red: a.r + (b.r - a.r) * t,
      green: a.g + (b.g - a.g) * t,
      blue: a.b + (b.b - a.b) * t,
    );

Color fxAlpha(Color c, double a) => c.withValues(alpha: fxClamp01(a));

Color fxFromRgba(RGBA c) => Color.from(alpha: fxClamp01(c.a), red: fxClamp01(c.r), green: fxClamp01(c.g), blue: fxClamp01(c.b));

double fxLuminance(Color c) => 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b;

double fxMax3(Color c) => math.max(c.r, math.max(c.g, c.b));
double fxMin3(Color c) => math.min(c.r, math.min(c.g, c.b));

double fxSaturation(Color c) {
  final mx = fxMax3(c);
  return mx > 0 ? (mx - fxMin3(c)) / mx : 0;
}

double _hue(Color c) {
  final mx = fxMax3(c), mn = fxMin3(c), d = mx - mn;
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
  return h;
}

Color fxHsv(double h, double s, double v, [double a = 1]) {
  final hf = h * 6;
  final i = hf.floor() % 6;
  final f = hf - hf.floorToDouble();
  final p = v * (1 - s), q = v * (1 - f * s), u = v * (1 - (1 - f) * s);
  switch ((i + 6) % 6) {
    case 0:
      return fxRgb(v, u, p, a);
    case 1:
      return fxRgb(q, v, p, a);
    case 2:
      return fxRgb(p, v, u, a);
    case 3:
      return fxRgb(p, q, v, a);
    case 4:
      return fxRgb(u, p, v, a);
    default:
      return fxRgb(v, p, q, a);
  }
}

/// Swift `RGBA.saturated(_:value:)`: the same hue at least this saturated.
Color fxSaturated(Color c, double minS, [double? value]) {
  final mx = fxMax3(c);
  final s = fxSaturation(c);
  return fxHsv(_hue(c), math.max(s, minS), value ?? math.max(mx, 0.6), c.a);
}

/// Swift `RGBA.hueShifted(_:)`: hue rotated by [turns], keeping saturation and value.
Color fxHueShifted(Color c, double turns) {
  final h = (_hue(c) + turns) % 1.0;
  return fxHsv(h < 0 ? h + 1 : h, fxSaturation(c), fxMax3(c), c.a);
}

/// The macOS app's built-in lyric colours, or the mobile defaults, with no album backdrop: the
/// styles' "signature" look (Swift `album == nil && env.colors == LyricColors()`).
bool fxIsSignature(LyricColors colors, AlbumBackground? album) {
  if (album != null) return false;
  bool near(RGBA a, double r, double g, double b) =>
      (a.r - r).abs() < 0.02 && (a.g - g).abs() < 0.02 && (a.b - b).abs() < 0.02;
  final h = colors.highlight;
  // Swift LyricColors() default, the mobile manual default (#FFD60A) and the no-art fallback.
  return near(h, 1.0, 0.86, 0.42) || near(h, 1.0, 0.839, 0.039) || near(h, 0.72, 0.80, 1.0);
}

// MARK: - Fonts and letters

/// One typeface choice for glyph styles.
class GlyphFont {
  const GlyphFont({required this.size, this.family, this.weight = FontWeight.w800});

  final double size;
  final String? family;
  final FontWeight weight;

  String get key => '${size.toStringAsFixed(2)}|$family|${weight.value}';

  TextStyle style({Color? color, Paint? foreground}) => TextStyle(
        color: foreground == null ? (color ?? Colors.white) : null,
        foreground: foreground,
        fontSize: size,
        fontFamily: family,
        fontWeight: weight,
        fontVariations: [FontVariation('wght', weight.value.toDouble()), FontVariation('opsz', size)],
      );
}

/// A letter of a measured word, in word-local coordinates: the word's left edge is x = 0 and the
/// middle of its ascent/descent band is y = 0 (the Swift `WordShape` convention, y down).
class GlyphLetter {
  const GlyphLetter({required this.text, required this.x0, required this.x1, required this.box});

  final String text;

  /// Advance span along the word.
  final double x0, x1;

  /// Estimated ink box.
  final Rect box;

  bool get visible => box.width > 0.5 && box.height > 0.5;
}

class GlyphWord {
  const GlyphWord({
    required this.text,
    required this.width,
    required this.letters,
    required this.ascent,
    required this.descent,
  });

  final String text;
  final double width;
  final List<GlyphLetter> letters;
  final double ascent, descent;

  /// Baseline y in word-local coordinates.
  double get baseline => (ascent - descent) / 2;
}

const String _tall = 'bdfhklt';
const String _desc = 'gjpqy';
const String _dotted = 'ij';

/// Splits [text] into user-perceived letters (surrogate pairs and combining marks stay together).
List<String> glyphClusters(String text) {
  final out = <String>[];
  final units = text.codeUnits;
  var i = 0;
  while (i < units.length) {
    var j = i + 1;
    if (units[i] >= 0xD800 && units[i] <= 0xDBFF && j < units.length) j++;
    // Combining marks, variation selectors and zero-width joiners ride with the letter before.
    while (j < units.length) {
      final u = units[j];
      final combining = (u >= 0x0300 && u <= 0x036F) || (u >= 0xFE00 && u <= 0xFE0F) || u == 0x200D;
      if (!combining) break;
      j++;
      if (u == 0x200D && j < units.length) {
        j++;
        if (units[j - 1] >= 0xD800 && units[j - 1] <= 0xDBFF && j < units.length) j++;
      }
    }
    out.add(String.fromCharCodes(units.sublist(i, j)));
    i = j;
  }
  return out;
}

/// The ink box of [ch] between advance x0..x1, estimated from its character class.
Rect glyphInkBox(String ch, double x0, double x1, double baseline, double fs) {
  final capH = 0.71 * fs, xH = 0.53 * fs, desc = 0.21 * fs;
  final c = ch.isEmpty ? 0 : ch.codeUnitAt(0);
  final adv = math.max(x1 - x0, 0.0);
  var l = x0 + adv * 0.06, r = x1 - adv * 0.06;
  double top, bottom = baseline;
  final isUpper = c >= 0x41 && c <= 0x5A;
  final isLower = c >= 0x61 && c <= 0x7A;
  final isDigit = c >= 0x30 && c <= 0x39;
  if (ch.trim().isEmpty) return Rect.fromLTRB(x0, baseline, x0, baseline);
  if (isUpper || isDigit) {
    top = baseline - capH;
    if (ch == 'Q') bottom = baseline + desc * 0.45;
    if (ch == 'J') bottom = baseline + desc * 0.15;
  } else if (isLower) {
    top = baseline - (_tall.contains(ch) || _dotted.contains(ch) ? capH * 1.02 : xH);
    if (_desc.contains(ch)) bottom = baseline + desc;
  } else if ('.,'.contains(ch)) {
    top = baseline - 0.16 * fs;
    if (ch == ',') bottom = baseline + 0.12 * fs;
    l = x0 + adv * 0.18;
    r = x1 - adv * 0.18;
  } else if ('\'"‘’“”`´'.contains(ch)) {
    top = baseline - capH;
    bottom = baseline - capH * 0.6;
  } else if ('-–—'.contains(ch)) {
    top = baseline - 0.34 * fs;
    bottom = baseline - 0.22 * fs;
  } else if ('!?&%#@\$()[]{}/\\|'.contains(ch)) {
    top = baseline - capH;
    if ('()[]{}|'.contains(ch)) bottom = baseline + desc * 0.8;
  } else if (c > 0x2E80) {
    // CJK, kana and other full-height scripts.
    top = baseline - 0.80 * fs;
    bottom = baseline + 0.08 * fs;
  } else {
    // Accented Latin, Greek, Cyrillic and the rest: assume ascender height.
    top = baseline - capH;
    if (c >= 0x00DF && c <= 0x024F || c >= 0x0430 && c <= 0x045F) top = baseline - capH * 0.92;
  }
  return Rect.fromLTRB(l, top, math.max(l, r), bottom);
}

final Map<String, GlyphWord> _wordCache = <String, GlyphWord>{};

/// Measures [text] in [font], letter by letter. Cached.
GlyphWord measureGlyphWord(String text, GlyphFont font) {
  final key = '$text|${font.key}';
  final hit = _wordCache[key];
  if (hit != null) return hit;
  final tp = TextPainter(text: TextSpan(text: text, style: font.style()), textDirection: TextDirection.ltr, maxLines: 1)
    ..layout();
  final metrics = tp.computeLineMetrics();
  final ascent = metrics.isNotEmpty ? metrics.first.ascent : font.size * 0.95;
  final descent = metrics.isNotEmpty ? metrics.first.descent : font.size * 0.25;
  final baseline = (ascent - descent) / 2;
  final letters = <GlyphLetter>[];
  var offset = 0;
  final clusters = glyphClusters(text);
  double caret(int i) {
    if (i <= 0) return 0;
    if (i >= text.length) return tp.width;
    final boxes = tp.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: i));
    if (boxes.isEmpty) return tp.getOffsetForCaret(TextPosition(offset: i), Rect.zero).dx;
    var right = 0.0;
    for (final b in boxes) {
      right = math.max(right, b.right);
    }
    return right;
  }

  var x = 0.0;
  for (final ch in clusters) {
    final end = offset + ch.length;
    final x1 = math.max(x, caret(end));
    letters.add(GlyphLetter(text: ch, x0: x, x1: x1, box: glyphInkBox(ch, x, x1, baseline, font.size)));
    x = x1;
    offset = end;
  }
  final word = GlyphWord(text: text, width: tp.width, letters: letters, ascent: ascent, descent: descent);
  tp.dispose();
  if (_wordCache.length > 600) _wordCache.remove(_wordCache.keys.first);
  _wordCache[key] = word;
  return word;
}

// MARK: - Line layout (Swift EffectBuilder twin)

/// The Mac EffectBuilder's type unit for a canvas: `min(W / 1512, H / 560)`, capped on the live
/// (full-screen) stage so typography stays comfortable, as `StyleEnvironment.maxContentScale` does.
/// A portrait phone is narrower than any Mac canvas, so it keeps words readable with a width floor.
double macEffectUnit(Size canvas, {required bool preview}) {
  final w = math.max(canvas.width, 1.0), h = math.max(canvas.height, 1.0);
  // `preview` is the Mac's preview surface (window stage and tiles): no content cap there.
  final maxContent = preview ? double.infinity : math.max(0.3, math.min(math.min(w / 1100, h / 760), 1.35));
  var unit = math.max(math.min(math.min(w / 1512, h / 560), maxContent), 0.16);
  if (h > w && !preview) unit = math.max(unit, w / 900);
  return unit;
}

/// `EffectBuilder`'s point size: `max(7, round(baseSize * unit * sizeScale))`.
double macEffectFontSize(double baseSize, Size canvas, {required bool preview, double sizeScale = 1}) =>
    math.max(7.0, (baseSize * macEffectUnit(canvas, preview: preview) * sizeScale).roundToDouble());

/// The bold face of the user's lyric font, as `FontChoice.nsFont(size:)` picks it on the Mac.
GlyphFont macLyricFont(double size, String? family) => GlyphFont(size: size, family: family, weight: FontWeight.w700);


class GlyphLayoutWord {
  const GlyphLayoutWord({
    required this.text,
    required this.start,
    required this.end,
    required this.width,
    required this.x,
    required this.row,
    required this.shape,
  });

  final String text;
  final double start, end, width;

  /// Left edge relative to the line's centre.
  final double x;
  final int row;
  final GlyphWord shape;
}

class GlyphLayoutLine {
  const GlyphLayoutLine({
    required this.index,
    required this.start,
    required this.end,
    required this.lastWordEnd,
    required this.words,
    required this.rows,
  });

  final int index;
  final double start, end, lastWordEnd;
  final List<GlyphLayoutWord> words;
  final int rows;
}

class GlyphLayout {
  const GlyphLayout({
    required this.lines,
    required this.font,
    required this.lineHeight,
    required this.ascent,
    required this.descent,
  });

  final List<GlyphLayoutLine> lines;
  final GlyphFont font;
  final double lineHeight;
  final double ascent, descent;

  double get fontSize => font.size;
  double get baseline => (ascent - descent) / 2;

  double rowY(GlyphLayoutLine line, int row, double cy) => cy + (row - (line.rows - 1) / 2) * lineHeight;

  /// The word's left edge and vertical centre with its line centred at (cx, cy).
  Offset origin(GlyphLayoutLine line, GlyphLayoutWord w, double cx, double cy) => Offset(cx + w.x, rowY(line, w.row, cy));
}

/// Greedy-wraps every line into centred rows, measuring words in [font] (EffectBuilder.build).
GlyphLayout buildGlyphLayout(Lyrics lyrics, GlyphFont font, {required double maxRow, required double lineSpacing}) {
  final space = measureGlyphWord(' ', font).width;
  final probe = measureGlyphWord('Hg', font);
  final lines = <GlyphLayoutLine>[];
  for (var li = 0; li < lyrics.lines.length; li++) {
    final line = lyrics.lines[li];
    final source = line.words.where((w) => w.display.isNotEmpty).toList();
    if (source.isEmpty) continue;
    final shapes = [for (final w in source) measureGlyphWord(w.display, font)];
    final rows = <List<int>>[[]];
    var rowW = 0.0;
    for (var i = 0; i < shapes.length; i++) {
      final w = shapes[i].width;
      final add = rows.last.isEmpty ? w : w + space;
      if (rowW + add > maxRow && rows.last.isNotEmpty) {
        rows.add([i]);
        rowW = w;
      } else {
        rows.last.add(i);
        rowW += add;
      }
    }
    final words = List<GlyphLayoutWord?>.filled(source.length, null);
    for (var r = 0; r < rows.length; r++) {
      final row = rows[r];
      var total = space * math.max(row.length - 1, 0);
      for (final i in row) {
        total += shapes[i].width;
      }
      var x = -total / 2;
      for (final i in row) {
        words[i] = GlyphLayoutWord(
          text: source[i].display,
          start: source[i].start,
          end: source[i].end,
          width: shapes[i].width,
          x: x,
          row: r,
          shape: shapes[i],
        );
        x += shapes[i].width + space;
      }
    }
    final lastEnd = source.last.end;
    final next = li + 1 < lyrics.lines.length ? lyrics.lines[li + 1].start : double.infinity;
    final end = next - lastEnd < 4 ? next : lastEnd + 1.2;
    lines.add(GlyphLayoutLine(
      index: li,
      start: line.start,
      end: math.max(end, lastEnd),
      lastWordEnd: lastEnd,
      words: words.whereType<GlyphLayoutWord>().toList(),
      rows: rows.length,
    ));
  }
  return GlyphLayout(
    lines: lines,
    font: font,
    lineHeight: font.size * lineSpacing,
    ascent: probe.ascent,
    descent: probe.descent,
  );
}

// MARK: - Painting text

final Map<String, TextPainter> _painters = <String, TextPainter>{};

TextPainter _painter(String text, GlyphFont font, String paintKey, TextStyle Function() style) {
  final key = '$text|${font.key}|$paintKey';
  final hit = _painters.remove(key);
  if (hit != null) {
    _painters[key] = hit; // most recently used last
    return hit;
  }
  final tp = TextPainter(text: TextSpan(text: text, style: style()), textDirection: TextDirection.ltr, maxLines: 1)
    ..layout();
  _painters[key] = tp;
  if (_painters.length > 480) {
    final old = _painters.keys.first;
    _painters.remove(old)?.dispose();
  }
  return tp;
}

double _baselineOf(TextPainter tp) => tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);

/// Paints [text] filled with [color] so that its left edge sits at x and its word-local centre
/// (see [GlyphLetter]) at y. [ascent]/[descent] are the word's metrics.
void paintGlyphText(
  Canvas canvas,
  String text,
  GlyphFont font,
  Offset at,
  double baseline, {
  Color color = Colors.white,
  BlendMode blend = BlendMode.srcOver,
  double? stroke,
  StrokeJoin join = StrokeJoin.round,
}) {
  if (text.isEmpty) return;
  final argb = color.toARGB32();
  final paintKey = '${blend.index}|${stroke?.toStringAsFixed(2) ?? '-'}|$argb';
  final tp = _painter(text, font, paintKey, () {
    if (stroke == null && blend == BlendMode.srcOver) return font.style(color: color);
    final p = Paint()
      ..color = color
      ..blendMode = blend;
    if (stroke != null) {
      p
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeJoin = join
        ..strokeCap = StrokeCap.round;
    }
    return font.style(foreground: p);
  });
  tp.paint(canvas, Offset(at.dx, at.dy + baseline - _baselineOf(tp)));
}

/// Paints [text] with an arbitrary [paint] (a shader, a mask filter). Not cached: use sparingly.
void paintGlyphTextWith(Canvas canvas, String text, GlyphFont font, Offset at, double baseline, Paint paint) {
  if (text.isEmpty) return;
  final tp = TextPainter(text: TextSpan(text: text, style: font.style(foreground: paint)), textDirection: TextDirection.ltr, maxLines: 1)
    ..layout();
  tp.paint(canvas, Offset(at.dx, at.dy + baseline - _baselineOf(tp)));
  tp.dispose();
}

// MARK: - Shapes shared by the ports

/// A smooth curve through the points (quadratic segments between midpoints), as in SlimeStyle.
void fxSmoothCurve(Path path, List<Offset> pts, {required bool start}) {
  if (pts.length < 2) return;
  if (start) {
    path.moveTo(pts[0].dx, pts[0].dy);
  } else {
    path.lineTo(pts[0].dx, pts[0].dy);
  }
  for (var i = 1; i < pts.length - 1; i++) {
    final mid = Offset((pts[i].dx + pts[i + 1].dx) / 2, (pts[i].dy + pts[i + 1].dy) / 2);
    path.quadraticBezierTo(pts[i].dx, pts[i].dy, mid.dx, mid.dy);
  }
  path.lineTo(pts.last.dx, pts.last.dy);
}

/// The first [f] (0...1) of [path] by length.
Path fxTrimmed(Path path, double f) {
  if (f >= 1) return path;
  final out = Path();
  if (f <= 0) return out;
  final metrics = path.computeMetrics().toList();
  var total = 0.0;
  for (final m in metrics) {
    total += m.length;
  }
  var left = total * f;
  for (final m in metrics) {
    if (left <= 0) break;
    final take = math.min(left, m.length);
    out.addPath(m.extractPath(0, take), Offset.zero);
    left -= take;
  }
  return out;
}

/// The end point of [path] (its last contour's end), or null.
Offset? fxEndPoint(Path path) {
  Offset? end;
  for (final m in path.computeMetrics()) {
    end = m.getTangentForOffset(m.length)?.position;
  }
  return end;
}

/// Ellipse fill with a radial gradient stretched to the ellipse (Swift scaleBy + radialGradient).
void fxEllipseGlow(Canvas canvas, Offset c, double rx, double ry, List<Color> colors,
    {List<double>? stops, BlendMode blend = BlendMode.srcOver}) {
  if (rx <= 0.5 || ry <= 0.5) return;
  canvas.save();
  canvas.translate(c.dx, c.dy);
  canvas.scale(1, ry / rx);
  final rect = Rect.fromCircle(center: Offset.zero, radius: rx);
  canvas.drawCircle(
    Offset.zero,
    rx,
    Paint()
      ..blendMode = blend
      ..shader = RadialGradient(colors: colors, stops: stops).createShader(rect),
  );
  canvas.restore();
}

// MARK: - MaterialLyrics twin

/// One line of a [MaterialScore]: the common fold (enter → ready, release → gone) and its fit scale.
class MaterialLine {
  const MaterialLine({
    required this.source,
    required this.enter,
    required this.ready,
    required this.release,
    required this.gone,
    required this.scale,
  });

  final GlyphLayoutLine source;
  final double enter, ready, release, gone, scale;

  /// (open, close): how far the line has formed and how far it has receded at [t].
  (double, double) progress(double t) => (fxSmoothstep(enter, ready, t), fxSmoothstep(release, gone, t));
}

/// Centred lyrics for materials that coalesce and recede in the same space (Swift `MaterialLyrics`).
/// Each line has two independent clocks: the common fold and the word onsets.
class MaterialScore {
  MaterialScore._(this.layout, this.lines, this.center, this.starts);

  factory MaterialScore.build(Lyrics lyrics, GlyphLayout layout, Size canvas, {double? songEnd}) {
    final w = math.max(canvas.width, 1.0);
    final height = math.max(1.0, canvas.height);
    final center = Offset(w / 2, height * 0.5);
    final lastEnd = lyrics.lines.isEmpty ? 0.0 : lyrics.lines.map((l) => l.end).reduce(math.max);
    final duration = songEnd ?? math.max(lyrics.estimatedDuration ?? 0.0, lastEnd + 4);
    final rows = <MaterialLine>[];
    final ls = layout.lines;
    for (var i = 0; i < ls.length; i++) {
      final line = ls[i];
      if (line.words.isEmpty) continue;
      final first = line.words.first, last = line.words.last;
      final next = i + 1 < ls.length ? (ls[i + 1].words.isNotEmpty ? ls[i + 1].words.first.start : ls[i + 1].start) : duration;
      final hold = math.min(0.22, math.max(0.065, (next - last.start) * 0.50));
      final release = math.max(last.start + hold, math.min(next - 0.71, last.end + 0.68));
      final gone = release + math.min(0.64, math.max(0.18, (next - release) * 0.65));
      final enter = math.max(first.start - 0.77, (rows.isEmpty ? -1.0 : rows.last.gone) - 0.16);
      var width = 1.0;
      for (final wd in line.words) {
        width = math.max(width, 2 * math.max(wd.x.abs(), (wd.x + wd.width).abs()));
      }
      final scale = math.min(1.0, math.min(w * 0.88 / width, height * 0.8 / (line.rows * layout.lineHeight)));
      rows.add(MaterialLine(
        source: line,
        enter: math.min(enter, first.start - 0.14),
        ready: first.start,
        release: release,
        gone: gone,
        scale: scale,
      ));
    }
    return MaterialScore._(layout, rows, center, [for (final r in rows) r.enter]);
  }

  final GlyphLayout layout;
  final List<MaterialLine> lines;
  final Offset center;
  final List<double> starts;

  /// The previous and the current line at [t] (the two that can be on stage together).
  List<MaterialLine> active(double t) {
    final i = fxLastIndex(starts, t);
    if (i < 0) return const [];
    return lines.sublist(math.max(i - 1, 0), i + 1);
  }

  /// Swift `MaterialLyrics.demand`: animating from a line's enter until it is gone, asleep until
  /// the next line's enter otherwise.
  FrameDemand demand(double t, {required bool reduceMotion, required bool lowPower}) {
    final i = fxLastIndex(starts, t);
    if (i >= 0 && t < lines[i].gone) return FrameAnimating(reduceMotion ? 30 : (lowPower ? 60 : 120));
    return FrameIdle(i + 1 < lines.length ? starts[i + 1] : null);
  }
}
