import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../color_utils.dart';
import 'fx_kit.dart';
import 'mac_kit.dart';

/// Spatial, ported from SpatialFX.swift: every word on its own visionOS-like glass tile, the focus
/// moving like an Apple TV row. The sung tile glides forward, grows, lifts, brightens its rim,
/// throws a coloured glow and catches a slanted band of glare; letters light under the voice.
class SpatialStyle extends FxStyle {
  const SpatialStyle();

  @override
  String get id => 'spatial';

  @override
  List<EffectSpan> spans(List<ELine> lines) {
    final out = <EffectSpan>[];
    for (final l in lines) {
      out.add(EffectSpan(l.start - enter - 0.02, l.start + 0.12, 120));
      for (final w in l.words) {
        final T = _turn(l, w);
        out.add(EffectSpan(w.start - math.max(T, 0.4) - 0.03, math.max(w.end, w.start + 0.1) + 0.62, 120));
      }
      final leaveAt = l.end - enter * 0.5;
      out.add(EffectSpan(leaveAt - 0.03, leaveAt + exit + 0.03, 120));
    }
    return out;
  }

  static double _turn(ELine l, EWord w) {
    final i = l.words.indexWhere((x) => x.start == w.start);
    if (i <= 0) return 0.4;
    return math.min(math.max((w.start - l.words[i - 1].start) * 0.55, glideMin), glideMax);
  }

  @override
  FxOptions get options => const FxOptions(baseSize: 52, wrap: 0.66, lineSpacing: 1.62);

  static const enter = 0.55, exit = 0.75, glideMin = 0.15, glideMax = 0.4;

  static double _glide(double a, double b) => ((b - a) * 0.55).clamp(glideMin, glideMax);

  static double _focusPosition(ELine line, double t) {
    final ws = line.words;
    if (ws.length <= 1) return 0;
    var pos = 0.0;
    for (var k = 1; k < ws.length; k++) {
      final T = _glide(ws[k - 1].start, ws[k].start);
      pos += Ease.inOutCubic(clamp01((t - (ws[k].start - T)) / T));
    }
    return pos;
  }

  static double _glint(ELine line, int k, double t) {
    final w = line.words[k];
    double t0, span;
    if (k == 0) {
      t0 = w.start - 0.4;
      span = 0.85;
    } else {
      final T = _glide(line.words[k - 1].start, w.start);
      t0 = w.start - T;
      span = T + 0.42;
    }
    if (t < t0 || t >= t0 + span) return -1;
    return (t - t0) / span;
  }

  static RGBA _tint(RGBA h) {
    final mx = math.max(h.r, math.max(h.g, h.b)), mn = math.min(h.r, math.min(h.g, h.b));
    final s = mx > 0 ? (mx - mn) / mx : 0.0;
    if (s < 0.1) return const RGBA(0.43, 0.65, 1);
    final d = mx - mn;
    var hue = 0.0;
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
    return rgbaHsv(hue, s.clamp(0.6, 0.9), 1);
  }

  static double _tileScale(double f) => 0.9 + 0.24 * f;

  static (double, double) _glyphSpan(EWord w) {
    final a = w.letters.isEmpty ? 0.0 : w.letters.first.x0;
    final b = w.letters.isEmpty ? w.width : w.letters.last.x1;
    return (a, math.max(b, a + 1));
  }

  List<_Tile> _layout(EffectLayout p, OnStage s, double t, MacEnv env, double cy) {
    final fs = p.fontSize;
    final ws = s.line.words;
    if (ws.isEmpty) return const [];
    final presence = LineHandoff.show(s.appear, s.leave);
    if (presence <= 0.002) return const [];
    final rowCY = cy + s.shift(p.lineHeight * 0.9);
    final fpos = _focusPosition(s.line, t);
    final weights = [for (var i = 0; i < ws.length; i++) math.max(0.0, 1 - (fpos - i).abs()) * presence];
    final padX = fs * 0.34, gap = fs * 0.24, tileH = fs * 1.36;
    final liftK = smoothstep(0.1, 0.9, presence);
    final rows = <int, List<int>>{};
    for (var i = 0; i < ws.length; i++) {
      rows.putIfAbsent(ws[i].row, () => []).add(i);
    }
    final out = <_Tile>[];
    for (var row = 0; row < math.max(s.line.rows, 1); row++) {
      final idxs = rows[row];
      if (idxs == null || idxs.isEmpty) continue;
      final localW = [
        for (final i in idxs)
          () {
            final (a, b) = _glyphSpan(ws[i]);
            return b - a + 2 * padX;
          }()
      ];
      final baseTotal = localW.fold(0.0, (x, y) => x + y) + gap * (idxs.length - 1);
      final fit = math.min(1.0, p.W * 0.84 / math.max(baseTotal, 1));
      final fAvg = idxs.fold(0.0, (x, i) => x + weights[i]) / idxs.length;
      final g = gap * fit * (0.88 + 0.24 * fAvg);
      var natural = g * (idxs.length - 1);
      for (var n = 0; n < idxs.length; n++) {
        natural += localW[n] * _tileScale(weights[idxs[n]]) * fit;
      }
      final squeeze = natural > p.W * 0.93 ? p.W * 0.93 / natural : 1.0;
      var total = g * (idxs.length - 1);
      for (var n = 0; n < idxs.length; n++) {
        total += localW[n] * _tileScale(weights[idxs[n]]) * fit * squeeze;
      }
      var x = p.W / 2 - total / 2;
      final rowY = p.rowY(s.line, row, rowCY);
      for (var n = 0; n < idxs.length; n++) {
        final i = idxs[n];
        final f = weights[i];
        final sc = _tileScale(f) * fit * squeeze;
        final tw = localW[n] * sc, th = tileH * sc;
        final lift = fs * 0.11 * f * liftK * fit * squeeze;
        final (ga, gb) = _glyphSpan(ws[i]);
        out.add(_Tile(s.line, i, ws[i], Offset(x + tw / 2, rowY - lift), tw, th, sc, f, presence,
            env.reduceMotion ? -1 : _glint(s.line, i, t), ga, gb));
        x += tw + g * squeeze;
      }
    }
    return out;
  }

  @override
  void paint(Canvas canvas, Size size, EffectLayout p, double t, MacEnv env) {
    final cy = p.centreY();
    final stage = p.onStage(t, enter: enter, exit: exit);
    if (stage.isEmpty) return;
    final tint = _tint(env.colors.highlight);
    final full = Offset.zero & size;
    final fs = p.fontSize;
    for (final s in stage) {
      final tiles = _layout(p, s, t, env, cy);
      if (tiles.isEmpty) continue;
      // 1. Contact shadows.
      for (final tile in tiles) {
        final r = Rect.fromCenter(center: tile.center, width: tile.width, height: tile.height);
        final cr = math.min(tile.height / 2, fs * 0.43 * tile.scale);
        canvas.drawRRect(
            RRect.fromRectAndRadius(r.shift(Offset(0, fs * 0.16 * tile.scale)), Radius.circular(cr)),
            Paint()
              ..color = Color.fromRGBO(0, 0, 0, (tile.presence * (0.34 + 0.3 * tile.focus)).clamp(0, 1))
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, fs * 0.34));
      }
      // 2. Coloured light from the focused tile.
      for (final tile in tiles) {
        if (tile.focus <= 0.02) continue;
        final grow = fs * 0.04;
        final r = Rect.fromCenter(center: tile.center, width: tile.width + grow * 2, height: tile.height + grow * 2);
        final cr = math.min(r.height / 2, fs * 0.43 * tile.scale + grow);
        canvas.drawRRect(
            RRect.fromRectAndRadius(r, Radius.circular(cr)),
            Paint()
              ..blendMode = BlendMode.plus
              ..color = tint.alpha(0.36 * tile.focus * tile.presence).color
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, fs * 0.46));
      }
      // 3. Tiles, least focused first.
      final ordered = [...tiles]..sort((a, b) => a.focus != b.focus ? a.focus.compareTo(b.focus) : a.wordIndex.compareTo(b.wordIndex));
      for (final tile in ordered) {
        _drawTile(canvas, tile, p, t, env, tint, full);
      }
    }
  }

  void _drawTile(Canvas canvas, _Tile tile, EffectLayout p, double t, MacEnv env, RGBA tint, Rect full) {
    if (tile.presence <= 0.002) return;
    final fs = p.fontSize;
    final f = tile.focus, sc = tile.scale;
    final padX = fs * 0.34;
    final localW = (tile.glyphMax - tile.glyphMin) + 2 * padX;
    final localH = fs * 1.36;
    final cr = math.min(localH / 2, fs * 0.43);
    final rect = Rect.fromLTWH(-localW / 2, -localH / 2, localW, localH);
    final card = RRect.fromRectAndRadius(rect, Radius.circular(cr));
    const white = RGBA(1, 1, 1);

    canvas.save();
    canvas.translate(tile.center.dx, tile.center.dy);
    canvas.scale(sc);
    canvas.saveLayer(rect.inflate(fs), Paint()..color = Color.fromRGBO(0, 0, 0, tile.presence.clamp(0, 1)));
    canvas.clipRRect(card);

    canvas.drawRect(
        rect,
        Paint()
          ..shader = ui.Gradient.linear(rect.topLeft, rect.bottomRight, [
            RGBA(1, 1, 1, 0.13 + 0.07 * f).color,
            const RGBA(1, 1, 1, 0.05).color,
            tint.alpha(math.min(1, 0.09 + 0.08 * f)).color,
          ], const [0, 0.5, 1]));

    final diffuse = fs * 0.36;
    canvas.saveLayer(
        rect.inflate(fs),
        Paint()
          ..blendMode = BlendMode.plus
          ..imageFilter = ui.ImageFilter.blur(sigmaX: diffuse, sigmaY: diffuse));
    canvas.drawCircle(Offset(localW * 0.33, localH * 0.27), fs * 0.56, Paint()..color = tint.alpha(0.15 + 0.22 * f).color);
    canvas.drawCircle(Offset(-localW * 0.3, -localH * 0.3), fs * 0.45, Paint()..color = RGBA(1, 1, 1, 0.08 + 0.08 * f).color);
    canvas.restore();

    canvas.drawRect(
        rect,
        Paint()
          ..shader = ui.Gradient.linear(
              rect.topLeft, rect.bottomRight, [RGBA(1, 1, 1, 0.08 + 0.07 * f).color, const RGBA(1, 1, 1, 0).color], const [0, 0.55]));

    if (tile.glint >= 0 && tile.glint < 1 && !env.reduceMotion) {
      final x = lerpD(-localW * 0.95, localW * 0.95, Ease.outCubic(tile.glint));
      final bandW = localW * 0.24 + fs * 0.24;
      final ga = 0.32 * (0.3 + 0.7 * f) * tile.presence;
      canvas.save();
      canvas.translate(x, 0);
      canvas.rotate(-0.3);
      canvas.drawRect(
          Rect.fromLTWH(-bandW / 2, -localH * 1.3, bandW, localH * 2.6),
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.linear(Offset(-bandW / 2, 0), Offset(bandW / 2, 0),
                [const RGBA(1, 1, 1, 0).color, RGBA(1, 1, 1, ga).color, const RGBA(1, 1, 1, 0).color], const [0, 0.5, 1]));
      canvas.restore();
    }

    // Text, centred on its glyphs.
    final unlit = env.colors.secondary.mix(env.colors.text, 0.12).alpha(0.95);
    final lit = env.colors.text.mix(white, 0.14);
    final w = tile.word;
    final dur = math.max(w.end - w.start, 0.1);
    final span = math.max(tile.glyphMax - tile.glyphMin, 1.0);
    final levels = <double>[], flashes = <double>[];
    for (final l in w.letters) {
      final local = (l.x0 - tile.glyphMin + 0.35 * (l.x1 - l.x0)) / span;
      final age = t - (w.start + 0.95 * dur * clamp01(local));
      final lv = Attack.light(age, tau: 0.028);
      levels.add(lv);
      flashes.add(age > 0 ? lv * math.exp(-age / 0.3) : 0);
    }
    final o = Offset(-(tile.glyphMin + tile.glyphMax) / 2, 0);
    if (f > 0.04) {
      final c = tint.mix(white, 0.4).alpha(0.44 * f).color;
      final q = c.withValues(alpha: (c.a * 64).roundToDouble() / 64);
      if (q.a > 0) {
        final paint = Paint()
          ..color = q
          ..blendMode = BlendMode.plus
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, fs * 0.16);
        for (var i = 0; i < w.letters.length; i++) {
          if (levels[i] <= 0.05) continue;
          final l = w.letters[i];
          MacText.drawWith(canvas, l.text, p.font, paint, 'sp|${q.toARGB32()}', Offset(o.dx + l.x0, o.dy), anchor: MacAnchor.leading);
        }
      }
    }
    for (var i = 0; i < w.letters.length; i++) {
      final col = unlit.mix(lit, levels[i]).mix(white, 0.24 * flashes[i] * (0.4 + 0.6 * f));
      final c = col.alpha(0.97).color;
      p.drawLetter(canvas, w.letters[i], o, c.withValues(alpha: (c.a * 64).roundToDouble() / 64));
    }

    // Rim and inner edge.
    final rimW = math.max(0.9, fs * 0.028);
    canvas.drawRRect(
        RRect.fromRectAndRadius(rect.deflate(rimW * 0.5), Radius.circular(math.max(1, cr - rimW * 0.5))),
        macStroke(const Color(0xFFFFFFFF), rimW)
          ..shader = ui.Gradient.linear(rect.topLeft, rect.bottomRight, [
            const RGBA(1, 1, 1, 0.86).color,
            const RGBA(1, 1, 1, 0.26).color,
            const RGBA(1, 1, 1, 0.18).color,
            tint.mix(white, 0.3).alpha(math.min(1, 0.55 + 0.35 * f)).color,
          ], const [0, 0.36, 0.62, 1]));
    final inset = math.max(1.6, fs * 0.075);
    final inner = rect.deflate(inset);
    if (inner.width > 3 && inner.height > 3) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(inner, Radius.circular(math.max(0.8, cr - inset))),
          macStroke(const Color(0xFFFFFFFF), math.max(0.6, fs * 0.016))
            ..shader = ui.Gradient.linear(rect.topLeft, rect.bottomRight,
                [const RGBA(1, 1, 1, 0.22).color, const RGBA(1, 1, 1, 0.02).color, tint.alpha(0.26).color], const [0, 0.5, 1]));
    }
    final gw = math.min(localW * 0.26, fs * 0.75);
    canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(rect.left + fs * 0.24, rect.top + fs * 0.095, math.max(gw, fs * 0.2), fs * 0.055), Radius.circular(fs * 0.03)),
        Paint()..color = Color.fromRGBO(255, 255, 255, 0.24 + 0.24 * f));
    canvas.restore();
    canvas.restore();
  }
}

class _Tile {
  const _Tile(this.line, this.wordIndex, this.word, this.center, this.width, this.height, this.scale, this.focus, this.presence, this.glint,
      this.glyphMin, this.glyphMax);
  final ELine line;
  final int wordIndex;
  final EWord word;
  final Offset center;
  final double width, height, scale, focus, presence, glint, glyphMin, glyphMax;
}
