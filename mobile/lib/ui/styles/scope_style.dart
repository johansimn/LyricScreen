import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/album_colors.dart';
import '../../core/models.dart';
import '../color_utils.dart';
import 'fx_kit.dart';
import 'mac_kit.dart';

/// Scope, ported from ScopeFX.swift: an analog storage oscilloscope. A recessed CRT in a graphite
/// bezel, an etched graticule, readouts written by the beam. The beam sweeps each row in from the
/// left, reaching each word's first letter as it is sung, lighting letters as it crosses them and
/// writing the word's waveform under it; the trace is phosphor that decays from when it was written.
class ScopeStyle extends FxStyle {
  const ScopeStyle();

  @override
  String get id => 'scope';

  @override
  List<EffectSpan> spans(List<ELine> lines) => [
        for (final l in lines)
          EffectSpan(math.min(l.start - 0.5, (l.words.isEmpty ? l.start : l.words.first.start) - sweepIn) - 0.02, l.end + 0.9, 120),
      ];

  @override
  FxOptions get options => const FxOptions(baseSize: 46, wrap: 0.70, lineSpacing: 2.5);

  static const sweepIn = 0.45, sweepOut = 0.35, persistence = 1.1;

  @override
  void paint(Canvas canvas, Size size, EffectLayout p, double t, MacEnv env) {
    final g = _Geo(p);
    final ph = _Phosphor(env.colors);
    final u = p.unit, fs = p.fontSize;
    final screen = g.screen;
    final glass = _rrect(screen, g.radius);
    final full = Offset.zero & size;

    _drawBezel(canvas, g, env, u);

    final substrate = ph.hue.mix(const RGBA(0.5, 0.5, 0.5), 0.6).mix(const RGBA(0, 0, 0), 0.9);
    canvas.drawRRect(glass, Paint()..color = substrate.alpha(0.97).color);
    canvas.save();
    canvas.clipRRect(glass);
    _ellipticalGlow(canvas, screen, [const Color.fromRGBO(255, 255, 255, 0.022), const Color.fromRGBO(255, 255, 255, 0)], null, 0.62);

    final rows = <_Row>[];
    for (final s in p.onStage(t, enter: 0.5, exit: 0.7)) {
      final presence = s.presence;
      if (presence <= 0.002) continue;
      final lift = s.shift(fs * 1.15);
      final cy = s.line.rows == 1 ? g.grid.center.dy - fs * 1.3 : g.grid.center.dy - fs * 0.65;
      for (var r = 0; r < s.line.rows; r++) {
        final ry = p.rowY(s.line, r, cy) + lift;
        final row = _Row.make(p, s.line, r, ry, presence, g.sweepLo, g.sweepHi);
        if (row != null) rows.add(row);
      }
    }

    // Veiling glare around the spot.
    for (final row in rows) {
      final b = row.spot(t);
      if (b == null) continue;
      final rr = screen.height * 0.45;
      canvas.drawCircle(
          b.$1,
          rr,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.radial(b.$1, rr, [ph.hue.alpha(0.05 * b.$2).color, ph.hue.alpha(0).color]));
    }

    // The trace: halo (one blurred layer), then the sharp core.
    final traces = [for (final r in rows) r.trace(t)];
    final haloSigma = 3.2 * u;
    canvas.saveLayer(
        full,
        Paint()
          ..blendMode = BlendMode.plus
          ..imageFilter = ui.ImageFilter.blur(sigmaX: haloSigma, sigmaY: haloSigma));
    for (var i = 0; i < rows.length; i++) {
      final tr = traces[i];
      if (tr == null) continue;
      for (var k = 0; k < _Trace.levels; k++) {
        if (tr.empty[k]) continue;
        canvas.drawPath(
            tr.buckets[k],
            macStroke(const Color(0xFFFFFFFF), 3.6 * u, cap: StrokeCap.butt, join: StrokeJoin.round)
              ..shader = tr.shading(rows[i], t, ph, 0.55 * _Trace.weight(k) * rows[i].presence));
      }
    }
    canvas.restore();
    for (var i = 0; i < rows.length; i++) {
      final tr = traces[i];
      if (tr == null) continue;
      for (var k = 0; k < _Trace.levels; k++) {
        if (tr.empty[k]) continue;
        canvas.drawPath(
            tr.buckets[k],
            macStroke(const Color(0xFFFFFFFF), math.max(1.35 * u, 0.7), cap: StrokeCap.butt, join: StrokeJoin.round)
              ..shader = tr.shading(rows[i], t, ph, 1.05 * _Trace.weight(k) * rows[i].presence));
      }
    }

    _drawWords(canvas, p, rows, t, ph, full);

    // The spot: core, bloom and a faint halation ring.
    for (final row in rows) {
      final b = row.spot(t);
      if (b == null) continue;
      final pt = b.$1, level = b.$2;
      final ring = 30 * u;
      canvas.drawCircle(
          pt,
          ring,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.radial(
                pt, ring, [ph.hue.alpha(0).color, ph.hue.alpha(0.07 * level).color, ph.hue.alpha(0).color], const [0.52, 0.72, 1]));
      final bloom = 13 * u;
      canvas.drawCircle(
          pt,
          bloom,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.radial(pt, bloom, [
              RGBA(1, 1, 1, 0.95 * level).color,
              ph.light(0.9 * level, hot: 0.5).color,
              ph.hue.alpha(0.28 * level).color,
              ph.hue.alpha(0.07 * level).color,
              ph.hue.alpha(0).color,
            ], const [0, 0.1, 0.3, 0.6, 1]));
    }

    _drawGraticule(canvas, g, rows, t, ph, u);
    _drawReadouts(canvas, p, g, rows, ph);
    _drawGlass(canvas, g, u);
    canvas.restore();

    final lip = screen.inflate(1.5 * u);
    canvas.drawRRect(
        _rrect(lip, g.radius + 1.5 * u),
        macStroke(const Color(0xFFFFFFFF), math.max(1 * u, 0.5))
          ..shader = ui.Gradient.linear(Offset(0, screen.top), Offset(0, screen.bottom), [
            const Color.fromRGBO(0, 0, 0, 0.6),
            const Color.fromRGBO(255, 255, 255, 0.02),
            const Color.fromRGBO(255, 255, 255, 0.09),
          ], const [0, 0.5, 1]));
  }

  static RRect _rrect(Rect r, double radius) => RRect.fromRectAndRadius(r, Radius.circular(radius));

  /// A radial gradient centred on [s], stretched to its aspect ratio (SwiftUI scaleBy around the centre).
  static void _ellipticalGlow(Canvas canvas, Rect s, List<Color> colors, List<double>? stops, double endFraction) {
    canvas.save();
    canvas.translate(s.center.dx, s.center.dy);
    canvas.scale(s.width / s.height, 1);
    final r = s.height;
    canvas.drawRect(Rect.fromLTRB(-r, -r, r, r), Paint()..shader = ui.Gradient.radial(Offset.zero, r * endFraction, colors, stops));
    canvas.restore();
  }

  static void _drawWords(Canvas canvas, EffectLayout p, List<_Row> rows, double t, _Phosphor ph, Rect full) {
    final fs = p.fontSize;
    final letters = <(FxLetter, Offset, double, double, double)>[]; // letter, origin, lit, flash, presence
    for (final row in rows) {
      for (final w in row.words) {
        final dur = math.max(w.w.end - w.w.start, 0.05), span = math.max(w.x1 - w.x0, 1.0);
        for (final l in w.w.letters) {
          final at = w.w.start + clamp01((w.origin.dx + l.x0 - w.x0) / span) * dur;
          final age = t - at;
          final lit = Attack.light(age);
          final flash = age > 0 ? lit * math.exp(-age / 0.22) : 0.0;
          letters.add((l, w.origin, lit, flash, row.presence));
        }
      }
    }
    void blurred(double radius, Iterable<(FxLetter, Offset, Color)> items) {
      final list = items.where((e) => e.$3.a > 0.004).toList();
      if (list.isEmpty) return;
      canvas.saveLayer(full, Paint()..blendMode = BlendMode.plus);
      for (final (l, o, c) in list) {
        final q = c.withValues(alpha: (c.a * 64).roundToDouble() / 64);
        final paint = Paint()
          ..color = q
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius);
        MacText.drawWith(canvas, l.text, p.font, paint, 'sc${radius.toStringAsFixed(1)}|${q.toARGB32()}', Offset(o.dx + l.x0, o.dy),
            anchor: MacAnchor.leading);
      }
      canvas.restore();
    }

    blurred(fs * 0.14, [
      for (final L in letters)
        if (L.$3 > 0.01) (L.$1, L.$2, ph.hue.alpha((0.34 * L.$3 + 0.5 * L.$4) * L.$5).color)
    ]);
    for (final L in letters) {
      final settled = ph.text.mix(const RGBA(1, 1, 1), 0.75 * L.$4);
      final col = ph.ghost.mix(settled, L.$3);
      final c = col.alpha(L.$5).color;
      p.drawLetter(canvas, L.$1, L.$2, c.withValues(alpha: (c.a * 64).roundToDouble() / 64));
    }
    blurred(fs * 0.42, [
      for (final L in letters)
        if (L.$4 > 0.03) (L.$1, L.$2, ph.light(0.55 * L.$4 * L.$5, hot: 0.2).color)
    ]);
  }

  static void _drawGraticule(Canvas canvas, _Geo g, List<_Row> rows, double t, _Phosphor ph, double u) {
    final gr = g.grid, d = g.div;
    final lines = Path(), ticks = Path(), dots = Path();
    for (var i = 0; i <= g.cols; i++) {
      final x = gr.left + d * i;
      lines
        ..moveTo(x, gr.top)
        ..lineTo(x, gr.bottom);
    }
    for (var i = 0; i <= g.rows; i++) {
      final y = gr.top + d * i;
      lines
        ..moveTo(gr.left, y)
        ..lineTo(gr.right, y);
    }
    final tl = math.max(d * 0.07, 1.5 * u);
    for (var i = 0; i <= g.cols * 5; i++) {
      if (i % 5 == 0) continue;
      final x = gr.left + d * i / 5;
      ticks
        ..moveTo(x, gr.center.dy - tl)
        ..lineTo(x, gr.center.dy + tl);
    }
    for (var i = 0; i <= g.rows * 5; i++) {
      if (i % 5 == 0) continue;
      final y = gr.top + d * i / 5;
      ticks
        ..moveTo(gr.center.dx - tl, y)
        ..lineTo(gr.center.dx + tl, y);
    }
    final half = g.rows / 2;
    for (final k in const [-2.5, -2.0, 2.0, 2.5]) {
      if (k.abs() >= half) continue;
      final y = gr.center.dy + k * d;
      var x = gr.left + d / 5;
      while (x < gr.right - 1) {
        if ((x - gr.center.dx).abs() > 1) dots.addOval(Rect.fromCircle(center: Offset(x, y), radius: 0.6 * u));
        x += d / 5;
      }
    }
    final w = math.max(0.8 * u, 0.5);
    canvas.save();
    canvas.translate(1.0 * u, 1.6 * u);
    canvas.drawPath(lines, macStroke(const Color.fromRGBO(0, 0, 0, 0.35), w * 1.4));
    canvas.restore();
    final etch = const RGBA(0.78, 0.8, 0.8).mix(ph.hue, 0.18);
    canvas.drawPath(lines, macStroke(etch.alpha(0.105).color, w));
    canvas.drawPath(ticks, macStroke(etch.alpha(0.16).color, w));
    canvas.drawPath(dots, Paint()..color = etch.alpha(0.18).color);
    for (final row in rows) {
      final s = row.spot(t);
      if (s == null) continue;
      final r = d * 2.4, pt = s.$1;
      final shader = ui.Gradient.radial(pt, r, [ph.light(0.42 * s.$2, hot: 0.2).color, ph.hue.alpha(0).color]);
      canvas.save();
      canvas.clipPath(FX.circle(pt, r));
      canvas.drawPath(lines, macStroke(const Color(0xFFFFFFFF), w)
        ..shader = shader
        ..blendMode = BlendMode.plus);
      canvas.drawPath(ticks, macStroke(const Color(0xFFFFFFFF), w)
        ..shader = shader
        ..blendMode = BlendMode.plus);
      canvas.restore();
    }
  }

  static void _drawReadouts(Canvas canvas, EffectLayout p, _Geo g, List<_Row> rows, _Phosphor ph) {
    final size = (g.div * 0.21).roundToDouble();
    if (size < 8) return;
    final mono = MacFont.system(size, weight: FontWeight.w500, mono: true);
    final col = ph.light(0.62, hot: 0.18);
    final gr = g.grid;
    final ty = gr.top + g.div * 0.36, by = gr.bottom - g.div * 0.36;
    final inset = g.div * 0.3;
    void text(String s, Offset at, MacAnchor anchor, [double a = 1]) =>
        MacText.draw(canvas, s, mono, col.alpha(a).color, at, anchor: anchor);
    text('CH1  500mV   BW', Offset(gr.left + inset, ty), MacAnchor.leading);
    text('A  250ms   CH1 \u2197 120mV', Offset(gr.right - inset, ty), MacAnchor.trailing);
    text('STORE  PERSIST 1.1s', Offset(gr.right - inset, by), MacAnchor.trailing);
    final seen = <int>{};
    for (final row in rows) {
      if (!seen.add(row.line)) continue;
      String two(int n) => n.toString().padLeft(2, '0');
      text('SEQ ${two(row.line + 1)} / ${two(p.lines.length)}', Offset(gr.left + inset, by), MacAnchor.leading, row.presence);
    }
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      final y = row.base, x = gr.left - g.div * 0.02;
      final h = size * 0.42;
      final tri = Path()
        ..moveTo(x - h * 1.3, y - h)
        ..lineTo(x, y)
        ..lineTo(x - h * 1.3, y + h)
        ..close();
      canvas.drawPath(tri, Paint()..color = col.alpha(0.8 * row.presence).color);
      final ch = rows.take(i).where((r) => r.line == row.line).length + 1;
      text('$ch', Offset(x - h * 1.3 - size * 0.25, y), MacAnchor.trailing, 0.8 * row.presence);
    }
  }

  static void _drawGlass(Canvas canvas, _Geo g, double u) {
    final s = g.screen;
    _ellipticalGlow(canvas, s, const [Color.fromRGBO(0, 0, 0, 0), Color.fromRGBO(0, 0, 0, 0.22), Color.fromRGBO(0, 0, 0, 0.5)],
        const [0.45, 0.78, 1], 0.74);
    final shadeH = 22 * u;
    canvas.drawRect(
        Rect.fromLTWH(s.left, s.top, s.width, shadeH),
        Paint()
          ..shader = ui.Gradient.linear(
              Offset(0, s.top), Offset(0, s.top + shadeH), const [Color.fromRGBO(0, 0, 0, 0.55), Color.fromRGBO(0, 0, 0, 0)]));
    canvas.drawOval(
        Rect.fromLTWH(s.left - s.width * 0.1, s.top - s.height * 0.95, s.width * 0.95, s.height * 1.45),
        Paint()
          ..shader = ui.Gradient.linear(Offset(s.left, s.top), Offset(s.left + s.width * 0.25, s.top + s.height * 0.55), const [
            Color.fromRGBO(255, 255, 255, 0.045),
            Color.fromRGBO(255, 255, 255, 0.012),
            Color.fromRGBO(255, 255, 255, 0),
          ], const [0, 0.5, 1]));
    final y = s.top + 2.2 * u;
    canvas.drawLine(
        Offset(s.left + g.radius, y),
        Offset(s.right - g.radius, y),
        macStroke(const Color(0xFFFFFFFF), math.max(0.8 * u, 0.5))
          ..shader = ui.Gradient.linear(Offset(s.left, 0), Offset(s.right, 0), const [
            Color.fromRGBO(255, 255, 255, 0),
            Color.fromRGBO(255, 255, 255, 0.10),
            Color.fromRGBO(255, 255, 255, 0.05),
            Color.fromRGBO(255, 255, 255, 0),
          ], const [0, 0.3, 0.7, 1]));
  }

  static void _drawBezel(Canvas canvas, _Geo g, MacEnv env, double u) {
    final s = g.screen, b = g.bezel;
    final outer = s.inflate(b);
    final shape = _rrect(outer, g.radius + b * 0.8);
    var top = const RGBA(0.155, 0.157, 0.165), bottom = const RGBA(0.075, 0.076, 0.08);
    final album = env.album;
    if (album != null) {
      top = top.mix(album.shadow.alpha(1), 0.22);
      bottom = bottom.mix(album.shadow.alpha(1), 0.22);
    }
    final shadowR = 22 * u;
    canvas.drawRRect(
        shape.shift(Offset(0, 12 * u)),
        Paint()
          ..color = const Color.fromRGBO(0, 0, 0, 0.55)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, Shadow.convertRadiusToSigma(shadowR)));
    canvas.drawRRect(shape, Paint()..shader = ui.Gradient.linear(Offset(0, outer.top), Offset(0, outer.bottom), [top.color, bottom.color]));
    canvas.drawRRect(
        _rrect(outer.deflate(0.5 * u), g.radius + b * 0.8 - 0.5 * u),
        macStroke(const Color(0xFFFFFFFF), math.max(1 * u, 0.5))
          ..shader = ui.Gradient.linear(Offset(0, outer.top), Offset(0, outer.bottom), const [
            Color.fromRGBO(255, 255, 255, 0.26),
            Color.fromRGBO(255, 255, 255, 0.05),
            Color.fromRGBO(255, 255, 255, 0.02),
          ], const [0, 0.35, 1]));
    canvas.drawRRect(_rrect(s, g.radius), macStroke(const Color.fromRGBO(0, 0, 0, 0.85), 6 * u));
  }
}

class _Geo {
  factory _Geo(EffectLayout p) {
    final u = p.unit, W = p.W;
    const top = 0.0;
    final avail = p.H - top;
    final bezel = 15 * u;
    final sw = (W * 0.88).roundToDouble();
    final sh = math.min(avail * 0.8, avail - 2 * bezel - 30 * u).roundToDouble();
    final screen = Rect.fromLTWH(((W - sw) / 2).roundToDouble(), (top + (avail - sh) / 2).roundToDouble(), sw, sh);
    final radius = math.min(30 * u, sh * 0.09);
    final rows = sw / sh > 2.2 ? 6 : 8;
    final div = sh * 0.86 / rows;
    var n = (sw * 0.94 / div).floor();
    n -= n % 2;
    final cols = math.max(n, 2);
    final gw = cols * div, gh = rows * div;
    final grid = Rect.fromLTWH(screen.center.dx - gw / 2, screen.center.dy - gh / 2, gw, gh);
    return _Geo._(screen, radius, bezel, grid, div, cols, rows, grid.left - div * 0.2, grid.right + div * 0.2);
  }
  const _Geo._(this.screen, this.radius, this.bezel, this.grid, this.div, this.cols, this.rows, this.sweepLo, this.sweepHi);
  final Rect screen, grid;
  final double radius, bezel, div, sweepLo, sweepHi;
  final int cols, rows;
}

class _RowWord {
  const _RowWord(this.index, this.w, this.x0, this.x1, this.origin);
  final int index;
  final EWord w;
  final double x0, x1;
  final Offset origin;
}

class _Row {
  _Row(this.line, this.words, this.kt, this.kx, this.base, this.presence, this.fs, this.u, this.seed);

  static _Row? make(EffectLayout p, ELine l, int row, double textY, double presence, double lo, double hi) {
    final ws = <_RowWord>[];
    for (var i = 0; i < l.words.length; i++) {
      final w = l.words[i];
      if (w.row != row) continue;
      final o = Offset(p.W / 2 + w.x, textY);
      final a = w.letters.isEmpty ? 0.0 : w.letters.first.x0;
      final b = w.letters.isEmpty ? w.width : w.letters.last.x1;
      ws.add(_RowWord(i, w, o.dx + a, o.dx + math.max(b, a + 1), o));
    }
    if (ws.isEmpty) return null;
    final kt = <double>[ws.first.w.start - ScopeStyle.sweepIn], kx = <double>[math.min(lo, ws.first.x0 - 1)];
    void add(double t, double x) {
      kt.add(math.max(t, kt.last + 0.001));
      kx.add(math.max(x, kx.last + 0.01));
    }

    for (final w in ws) {
      add(w.w.start, w.x0);
      add(math.max(w.w.end, w.w.start + 0.05), w.x1);
    }
    add(ws.last.w.end + ScopeStyle.sweepOut, math.max(hi, ws.last.x1 + 1));
    return _Row(l.index, ws, kt, kx, textY + p.fontSize * 1.3, presence, p.fontSize, p.unit, p.seed);
  }

  final int line;
  final List<_RowWord> words;
  final List<double> kt, kx;
  final double base, presence, fs, u;
  final int seed;

  double? x(double t) {
    if (t < kt[0]) return null;
    for (var i = 1; i < kt.length; i++) {
      if (t < kt[i]) return kx[i - 1] + (kx[i] - kx[i - 1]) * (t - kt[i - 1]) / (kt[i] - kt[i - 1]);
    }
    return kx.last;
  }

  (Offset, double)? spot(double t) {
    final t0 = kt.first, t1 = kt.last;
    if (t <= t0 || t >= t1) return null;
    final bx = x(t);
    if (bx == null) return null;
    final level = smoothstep(t0, t0 + 0.05, t) * (1 - smoothstep(t1 - 0.06, t1, t)) * presence;
    if (level <= 0.004) return null;
    return (Offset(bx, base - signal(bx)), level);
  }

  double signal(double x) {
    var v = (valueNoise(x / (2.6 * u), seed + line) - 0.5) * 0.9 * u;
    for (final w in words) {
      if (x <= w.x0 - 1 || x >= w.x1 + 1) continue;
      final span = math.max(w.x1 - w.x0, 1.0), q = (x - w.x0) / span;
      final (a, f, ph) = hash3(line, w.index, 31, seed);
      final env = smoothstep(0, 0.05, q) * (0.62 + 0.38 * math.exp(-q * 4)) * (1 - smoothstep(0.84, 1, q));
      final lambda = fs * (0.36 + 0.22 * f);
      final phase = (x - w.x0) / lambda * 2 * math.pi;
      final wobble = 1 + 0.18 * (valueNoise(x / (fs * 0.5), _wrap64(seed + w.index * 77)) - 0.5);
      v += fs * (0.22 + 0.12 * a) * env * wobble * (math.sin(phase) + 0.32 * math.sin(2.02 * phase + 6.283 * ph)) / 1.2;
    }
    return v;
  }

  static int _wrap64(int v) => v.toSigned(64);

  _Trace? trace(double t) {
    final bx = x(t);
    if (bx == null) return null;
    final x0 = kx.first;
    if (bx - x0 <= 0.5) return null;
    return _Trace(this, x0, bx);
  }
}

class _Trace {
  static const levels = 5;
  static double weight(int k) => 0.16 + 0.84 * math.pow((k + 0.5) / levels, 1.2);

  _Trace(_Row row, this.from, this.to) {
    var last = -1;
    final step = math.max(1.2 * row.u, 0.75);
    var x = from;
    var y = row.base - row.signal(x);
    var n = 1.0;
    while (x < to) {
      final nx = math.min(from + n * step, to);
      n += 1;
      final ny = row.base - row.signal(nx);
      final s = (ny - y) / math.max(nx - x, 0.01);
      final speed = 1 / math.sqrt(1 + s * s);
      final k = math.min(levels - 1, (speed * levels).floor());
      if (k != last) buckets[k].moveTo(x, y);
      buckets[k].lineTo(nx, ny);
      empty[k] = false;
      last = k;
      x = nx;
      y = ny;
    }
  }

  final double from, to;
  final buckets = List.generate(levels, (_) => Path());
  final empty = List.filled(levels, true);

  static const _ages = [0.0, 0.006, 0.014, 0.025, 0.04, 0.06, 0.09, 0.13, 0.19, 0.27, 0.38, 0.52, 0.7, 0.95, 1.3, 1.8, 2.5, 3.5, 5.0];

  Shader shading(_Row row, double t, _Phosphor ph, double scale) {
    final span = math.max(to - from, 0.5);
    final colors = <Color>[], locs = <double>[];
    var lastLoc = 2.0;
    for (final a in _ages) {
      final x = row.x(t - a) ?? from;
      final loc = clamp01((x - from) / span);
      if (!(loc < lastLoc - 0.0005)) {
        if (loc <= 0) break;
        continue;
      }
      final level = math.exp(-a / ScopeStyle.persistence);
      colors.add(ph.light(level * scale, hot: math.exp(-a / 0.035)).color);
      locs.add(loc);
      lastLoc = loc;
      if (loc <= 0) break;
    }
    if (lastLoc > 0 && colors.isNotEmpty) {
      colors.add(colors.last);
      locs.add(0);
    }
    if (colors.length < 2) {
      final c = colors.isEmpty ? const Color(0x00000000) : colors.first;
      return ui.Gradient.linear(Offset(from, 0), Offset(from + span, 0), [c, c]);
    }
    return ui.Gradient.linear(Offset(from, 0), Offset(from + span, 0), colors.reversed.toList(), locs.reversed.toList());
  }
}

class _Phosphor {
  factory _Phosphor(LyricColors colors) {
    final h = colors.highlight;
    final mx = math.max(h.r, math.max(h.g, h.b)), mn = math.min(h.r, math.min(h.g, h.b));
    final sat = mx > 0 ? (mx - mn) / mx : 0.0;
    final hh = sat < 0.16 ? const RGBA(0.36, 1, 0.52) : h.saturated(0.72, value: 1);
    final hue = RGBA(hh.r, hh.g, hh.b, 1);
    final text = colors.text.alpha(1).mix(hue, 0.32).mix(const RGBA(1, 1, 1), 0.12);
    final ghost = colors.secondary.alpha(1).mix(hue, 0.4).mix(const RGBA(0.5, 0.5, 0.5), 0.2).alpha(0.42);
    return _Phosphor._(hue, text, ghost);
  }
  const _Phosphor._(this.hue, this.text, this.ghost);
  final RGBA hue, text, ghost;

  RGBA light(double level, {double hot = 0}) {
    final w = math.min(0.92, 0.85 * clamp01(hot) + 0.5 * smoothstep(0.9, 1.6, level));
    return hue.mix(const RGBA(1, 1, 1), w).alpha(clamp01(level));
  }
}
