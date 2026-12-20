import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../../core/style_catalog.dart';
import '../color_utils.dart';
import 'fx_kit.dart';
import 'mac_kit.dart';

/// Neon, ported from NeonFX.swift: a two-row neon sign. Every letter is one glass tube bent along a
/// hairline letter (a thin rounded face, stroked to the tube's width). Unlit tubes are clear glass;
/// a lit tube is saturated at its walls and white-hot along its axis, with bloom, halo and wall wash.
/// Lines alternate rows, so the next line already waits as unlit glass.
class NeonStyle extends FxStyle {
  const NeonStyle();

  @override
  String get id => 'neon';

  @override
  List<EffectSpan> spans(List<ELine> lines) => [
        for (var j = 0; j < lines.length; j++) ...[
          EffectSpan(glassIn(lines, j) - 0.02, glassIn(lines, j) + glassFade + 0.02, 60),
          for (final w in lines[j].words) EffectSpan(w.start - 0.03, w.end + 0.26, 120),
          EffectSpan(off(lines[j]) - 0.03, off(lines[j]) + 0.62, 120),
        ],
      ];

  @override
  FxOptions get options => const FxOptions(baseSize: 64, wrap: 0.78, lineSpacing: 1.3, rounded: true);

  static const glassFade = 0.45;

  static double glassIn(List<ELine> lines, int j) {
    final natural = j >= 2 ? lines[j - 2].end + 0.28 : lines[0].start - 1.4;
    return math.min(natural, lines[j].start - glassFade - 0.08);
  }

  static double off(ELine l) => l.end;

  static double ignite(double age, int k0, int k1, int k2, int seed, bool calm) {
    if (age <= 0) return 0;
    final on = Attack.light(age, tau: 0.014);
    if (calm || age >= 0.1) return on;
    final (a, c, e) = hash3(k0, k1, 911 + k2, seed);
    double bump(double x) {
      final u = math.max(0.0, 1 - x.abs());
      return u * u * (3 - 2 * u);
    }

    final d1 = (0.1 + 0.18 * a) * bump((age - (0.03 + 0.02 * c)) / 0.013);
    final d2 = e < 0.45 ? 0.12 * bump((age - 0.072) / 0.01) : 0.0;
    return on * (1 - d1 - d2);
  }

  static double flash(double age) {
    if (age <= 0 || age >= 0.22) return 0;
    return Attack.light(age, tau: 0.01) * (1 - smoothstep(0.02, 0.22, age));
  }

  static double powerDown(double o) {
    if (o <= 0) return 1;
    final fall = 1 - smoothstep(0, 0.16, o);
    final gasp = 1 - 0.55 * math.max(0, 1 - (o - 0.035).abs() / 0.018);
    return math.max(0, fall * gasp);
  }

  static RGBA gas(RGBA c) {
    final mx = math.max(c.r, math.max(c.g, c.b)), mn = math.min(c.r, math.min(c.g, c.b));
    final s = mx > 0 ? (mx - mn) / mx : 0.0;
    final vivid = c.saturated(0.78, value: 1);
    return const RGBA(1, 0.9, 0.78).mix(vivid, smoothstep(0.06, 0.2, s));
  }

  static MacFont skeletonFont(double size) => _HairlineFont(size);

  /// The word's letters in the hairline face, from the word's left edge: (letter, pen x, ink x0,
  /// ink x1). As on the Mac, a tube's extent is its glyph's ink (`boundingBoxOfPath`), not its
  /// advance: the strike times run across the ink, so a word's last letter strikes later than
  /// its advance box would put it. Until a letter's ink has been read back the advance box stands
  /// in (that list is not cached).
  static final Map<String, List<(String, double, double, double)>> _tubeCache = {};
  static List<(String, double, double, double)> tubes(String text, MacFont font, double track) {
    final key = '$text|${font.key}|${track.toStringAsFixed(2)}';
    final hit = _tubeCache[key];
    if (hit != null) return hit;
    final tp = TextPainter(
      text: TextSpan(text: text, style: font.style(const Color(0xFFFFFFFF))),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final out = <(String, double, double, double)>[];
    var exact = true;
    var i = 0;
    var k = 0;
    for (final ch in text.characters) {
      final n = ch.length;
      if (ch.trim().isNotEmpty) {
        // The glyph's pen position in the shaped word (kerning included, as CTRun positions).
        final boxes = tp.getBoxesForSelection(TextSelection(baseOffset: i, extentOffset: i + n));
        final x0 = boxes.isEmpty ? 0.0 : boxes.first.left, x1 = boxes.isEmpty ? x0 : boxes.last.right;
        final pen = x0 + k * track;
        final ink = GlyphInk.of(ch, font);
        if (ink == null) exact = false;
        out.add((ch, pen, ink == null ? pen : pen + ink.$1, ink == null ? x1 + k * track : pen + ink.$2));
      }
      i += n;
      k++;
    }
    tp.dispose();
    if (!exact) return out;
    if (_tubeCache.length > 2000) _tubeCache.clear();
    return _tubeCache[key] = out;
  }

  @override
  void paint(Canvas canvas, Size size, EffectLayout p, double t, MacEnv env) {
    final n = p.lines.length;
    if (n == 0) return;
    final fs = p.fontSize;
    final D = math.max(1.3, fs * 0.075);
    final font = skeletonFont(fs);
    final track = fs * 0.03;
    final neon = gas(env.colors.highlight);
    final deep = neon.saturated(0.92, value: 1);
    final warm = neon.mix(const RGBA(1, 1, 1), 0.55);
    final core = neon.mix(const RGBA(1, 1, 1), 0.9);
    final glassTint = RGBA(env.colors.text.r, env.colors.text.g, env.colors.text.b);

    final maxRows = p.lines.map((l) => l.rows).fold<int>(1, math.max).toDouble();
    final top = env.topInset;
    final cy = top + (p.H - top) * 0.5; // p.centreY(env)
    final half = p.lineHeight * maxRows / 2 + fs * 0.1;
    double rowCentre(int j) => cy + (j.isEven ? -half : half);
    canvas.save();
    if (env.fullScreen) {
      var widest = 1.0;
      for (final l in p.lines) {
        for (final w in l.words) {
          widest = math.max(widest, math.max(2 * w.x.abs(), 2 * (w.x + w.width).abs()));
        }
      }
      final tall = 2 * half + p.lineHeight * maxRows;
      final k = math.max(1.0, math.min(1.32, math.min(p.W * 0.86 / widest, (p.H - top) * 0.62 / tall)));
      canvas.translate(p.W / 2, cy);
      canvas.scale(k, k);
      canvas.translate(-p.W / 2, -cy);
    }

    final i = p.line(t);
    final lo = i < 0 ? 0 : math.max(0, i - 3), hi = i < 0 ? math.min(n - 1, 1) : math.min(n - 1, i + 2);

    // (letter, at, brightness, flash)
    final lit = <(String, Offset, double, double)>[];
    final glass = <(List<(String, Offset)>, double, double)>[];
    final far = <(Offset, double, double)>[];
    for (var j = lo; j <= hi; j++) {
      final l = p.lines[j];
      final a = glassIn(p.lines, j), cut = off(l);
      if (!(t >= a && t < cut + 0.62)) continue;
      final g = smoothstep(a, a + glassFade, t) * (1 - smoothstep(cut + 0.12, cut + 0.55, t));
      final all = <(String, Offset)>[];
      var litSum = 0.0, count = 0.0, lx0 = double.infinity, lx1 = double.negativeInfinity;
      final y = rowCentre(j);
      for (var wi = 0; wi < l.words.length; wi++) {
        final w = l.words[wi];
        if (w.letters.isEmpty) continue;
        // The layout word's ink extent (its first letter's ink left, its last letter's ink right).
        final first = w.letters.first, end = w.letters.last;
        final i0 = GlyphInk.of(first.text, p.font), i1 = GlyphInk.of(end.text, p.font);
        final h0 = i0 == null ? first.x0 : first.x0 + i0.$1, h1 = i1 == null ? end.x1 : end.x0 + i1.$2;
        final ts = tubes(w.text, font, track);
        if (ts.isEmpty) continue;
        final l0 = ts.first.$3, l1 = ts.last.$4;
        final o = p.origin(l, w, p.W / 2, y);
        final dx = o.dx + (h0 + h1) / 2 - (l0 + l1) / 2;
        final span = math.max(l1 - l0, 1), dur = math.max(w.end - w.start, 0.1);
        for (var li = 0; li < ts.length; li++) {
          final tube = ts[li];
          final at = Offset(dx + tube.$2, o.dy);
          all.add((tube.$1, at));
          count += 1;
          final strike = w.start + 0.9 * dur * (tube.$3 - l0) / span;
          final age = t - strike;
          if (age <= 0) continue;
          final cutAt = cut + 0.24 * clamp01((dx + tube.$3 - p.W * 0.1) / math.max(p.W * 0.8, 1));
          final b = ignite(age, j, wi, li, p.seed, env.reduceMotion) * powerDown(t - cutAt);
          final f = flash(age);
          if (b <= 0.004) continue;
          litSum += b;
          lx0 = math.min(lx0, dx + tube.$3);
          lx1 = math.max(lx1, dx + tube.$4);
          lit.add((tube.$1, at, b, f));
        }
      }
      if (g > 0.003) glass.add((all, g, count > 0 ? litSum / count : 0));
      if (litSum > 0.01) far.add((Offset((lx0 + lx1) / 2, y), (lx1 - lx0) / 2, litSum / 8));
    }

    void stroke(String ch, Offset at, Color c, double width, {double blur = 0, BlendMode blend = BlendMode.srcOver}) {
      final q = c.withValues(alpha: (c.a * 48).roundToDouble() / 48);
      if (q.a <= 0) return;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(width, 0.01)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = q
        ..blendMode = blend;
      if (blur > 0) paint.maskFilter = MaskFilter.blur(BlurStyle.normal, blur);
      MacText.drawWith(canvas, ch, font, paint, 's${width.toStringAsFixed(2)}|${q.toARGB32()}|${blend.index}|${blur.toStringAsFixed(1)}', at,
          anchor: MacAnchor.leading);
    }

    void fill(String ch, Offset at, Color c) => MacText.draw(canvas, ch, font, c.withValues(alpha: (c.a * 48).roundToDouble() / 48), at, anchor: MacAnchor.leading);

    // 1. Glass: contact shadow, two thin bright walls, a faint body and a specular streak.
    if (glass.isNotEmpty) {
      for (final (letters, g, _) in glass) {
        for (final (ch, at) in letters) {
          stroke(ch, at + Offset(D * 0.3, D * 0.85), RGBA(0, 0, 0, 0.32 * g).color, D * 1.1, blur: math.max(0.8, D * 0.7));
        }
      }
      final wall = math.max(0.5, D * 0.11);
      canvas.saveLayer(null, Paint());
      for (final (letters, g, tint) in glass) {
        final c = glassTint.mix(neon, 0.4 * tint);
        for (final (ch, at) in letters) {
          stroke(ch, at, c.alpha(0.26 * g).color, D);
        }
      }
      for (final (letters, _, _) in glass) {
        for (final (ch, at) in letters) {
          stroke(ch, at, const Color(0xFF000000), D - 2 * wall, blend: BlendMode.dstOut);
        }
      }
      for (final (letters, g, tint) in glass) {
        final c = glassTint.mix(neon, 0.4 * tint);
        for (final (ch, at) in letters) {
          stroke(ch, at, c.alpha(0.06 * g).color, D - 2 * wall);
          fill(ch, at + Offset(-D * 0.17, -D * 0.24), c.mix(const RGBA(1, 1, 1), 0.5).alpha(0.55 * g).color);
        }
      }
      canvas.restore();
    }
    if (lit.isEmpty) {
      canvas.restore();
      return;
    }

    // 2. Light leaving the tubes: far wall wash, halo, tight bloom (additive).
    if (far.isNotEmpty) {
      const radii = [0.0, 0.08, 0.18, 0.32, 0.5, 0.72, 1.0];
      final end = 1 / (1 + math.pow(1.0 / 0.22, 2));
      final colors = [for (final r in radii) deep.alpha((1 / (1 + math.pow(r / 0.22, 2)) - end) / (1 - end)).color];
      for (final (c, ext, amount) in far) {
        final R = fs * 3.2;
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.scale(math.max(1, ext / R + 0.55), 1);
        final paint = Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(Offset.zero, R, [for (final x in colors) x.withValues(alpha: x.a * math.min(1, amount) * 0.16)], radii);
        canvas.drawOval(Rect.fromCircle(center: Offset.zero, radius: R), paint);
        canvas.restore();
      }
    }
    // A GraphicsContext.drawLayer whose own context is plusLighter: the strokes add up inside the
    // layer, and the layer is composited normally (source-over), not added to what is under it.
    void light(double radius, double width, double alpha, RGBA color) {
      canvas.saveLayer(null, Paint());
      for (final (ch, at, b, f) in lit) {
        stroke(ch, at, color.alpha(math.min(1, alpha * b * (1 + 0.6 * f))).color, width, blur: radius, blend: BlendMode.plus);
      }
      canvas.restore();
    }

    light(fs * 0.8, fs * 0.3, 0.3, deep);
    light(fs * 0.24, D * 2.4, 0.5, deep);
    light(D * 0.85, D * 1.5, 0.85, neon);

    // 3. The tubes: saturated at the walls, white-hot along the axis.
    final stem = fs * 0.024;
    for (final (ch, at, b, f) in lit) {
      stroke(ch, at, neon.mix(warm, 0.5 * f).alpha(b).color, D);
      stroke(ch, at, warm.mix(core, 0.6 * f).alpha(b).color, D * 0.58);
      final hot = core.mix(const RGBA(1, 1, 1), 0.5 + 0.5 * f).alpha(b);
      fill(ch, at, hot.color);
      stroke(ch, at, hot.color, math.max(0.01, D * 0.26 - stem));
    }
    canvas.restore();
  }
}

/// SF Rounded Ultralight as the Mac's `NSFont.systemFont(ofSize:weight: .ultraLight)` with the
/// rounded design resolves it: the variable face at wght 28.93. (FontWeight.w100 asks for wght 100,
/// a visibly heavier and wider skeleton.) Faces without a wght axis ignore it.
class _HairlineFont extends MacFont {
  _HairlineFont(super.size) : super(family: LyricFontChoice.sfRounded.family, weight: FontWeight.w100, variable: true);

  @override
  List<FontVariation>? get variations => const [FontVariation('wght', 28.93)];

  @override
  String get key => '${super.key}|hairline';
}

/// A letter's ink extent, as the Mac reads it from the glyph's outline (`boundingBoxOfPath`).
/// Flutter has no glyph outlines, so each letter is rasterised once, magnified to about [size]
/// pixels per em, and its inked columns read back. The read-back is asynchronous: [of] is null
/// until it lands, then [GlyphSampler.revision] repaints the stages.
abstract final class GlyphInk {
  static const size = 128.0;
  static final Map<String, (double, double)?> _done = {};
  static final Set<String> _pending = {};

  /// (left, right) of [ch]'s ink from its pen position, in [font]'s points; null while unmeasured
  /// (or when it has no ink).
  static (double, double)? of(String ch, MacFont font) {
    final key = '$ch|${font.key}';
    if (_done.containsKey(key)) return _done[key];
    if (_pending.add(key)) {
      _measure(ch, font).then((ink) {
        _pending.remove(key);
        if (_done.length > 4000) _done.clear();
        _done[key] = ink;
        GlyphSampler.revision.value++;
      }, onError: (Object _) {
        _pending.remove(key);
      });
    }
    return null;
  }

  static Future<(double, double)?> _measure(String ch, MacFont font) async {
    final tp = TextPainter(
      text: TextSpan(text: ch, style: font.style(const Color(0xFFFFFFFF))),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final k = size / math.max(font.size, 1);
    final pad = font.size * 0.5;
    final w = ((tp.width + pad * 2) * k).ceil(), h = ((tp.height + pad * 2) * k).ceil();
    if (w <= 0 || h <= 0 || w * h > 4000000) {
      tp.dispose();
      return null;
    }
    final rec = ui.PictureRecorder();
    final c = Canvas(rec)..scale(k);
    tp.paint(c, Offset(pad, pad));
    tp.dispose();
    final image = await rec.endRecording().toImage(w, h);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    if (data == null) return null;
    // A column counts when one of its pixels is at least half covered: the outline's edge then
    // lies within half a pixel of the column's left (or right) side.
    var lo = -1, hi = -1;
    for (var x = 0; x < w; x++) {
      for (var y = 0; y < h; y++) {
        if (data.getUint8((y * w + x) * 4 + 3) >= 128) {
          if (lo < 0) lo = x;
          hi = x;
          break;
        }
      }
    }
    if (lo < 0) return null;
    return (lo / k - pad, (hi + 1) / k - pad);
  }
}
