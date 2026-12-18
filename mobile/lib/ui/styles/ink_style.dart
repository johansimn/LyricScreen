import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../color_utils.dart';
import 'effect_stage.dart';
import 'fx_kit.dart';
import 'mac_kit.dart';

/// Ink, ported from InkFX.swift: each sung word is laid down in watercolour on warm paper. A drop
/// lands under the first letter as the word starts and the wash runs under the letters with the
/// voice: a coffee-ring rim, a tide line, granulation, a dilute bleed with fibre tendrils, satellite
/// drops, a brush tail and a wet sheen that dries off. Letters over the ink take the pigment.
class InkStage extends StatelessWidget {
  const InkStage({super.key, required this.args});
  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) => MacStyleStage<EffectLayout>(style: const InkStyle(), args: args);
}

class InkStyle extends FxStyle {
  const InkStyle();

  @override
  String get id => 'ink';

  @override
  List<EffectSpan> spans(List<ELine> lines) {
    final out = EffectTiming.standard(lines, enter: enter, wordAfter: 0.3, exit: exit);
    for (final l in lines) {
      for (final w in l.words) {
        final dur = math.max(w.end - w.start, 0.1);
        // The wash travels with the voice: full rate.
        out.add(EffectSpan(w.start - 0.04, w.start + dur + 0.45, 120));
        // Then a slow creep and drying.
        out.add(EffectSpan(w.start + dur + 0.45, w.start + math.max(creep, dur + dry) + 0.03, 60));
      }
    }
    return out;
  }

  @override
  FxOptions get options => const FxOptions(baseSize: 54, wrap: 0.74, lineSpacing: 1.5);

  static const enter = 0.35, exit = 0.85, creep = 2.6, dry = 1.6;

  @override
  void paint(Canvas canvas, Size size, EffectLayout p, double t, MacEnv env) {
    final fs = p.fontSize;
    final ink = _Pigment(env.colors.highlight);
    final detail = env.lowPower || env.reduceMotion ? 0.55 : 1.0;
    _Paper(env).draw(canvas, p, detail);
    final cy = p.centreY();
    final hair = math.max(0.5, fs * 0.012);
    Color c(RGBA x, double a) => x.alpha(a).color;
    Paint fill(Color col) => Paint()..color = col;

    for (final s in p.onStage(t, enter: enter, exit: exit)) {
      final fade = 1 - s.leave;
      final li = s.line.index;
      final origins = <Offset>[];
      final blots = <(int, _Blot)>[];
      final union = Path(), fringe = Path(), tide = Path(), hairs = Path(), grains = Path();
      final drops = Path(), dropLights = Path();
      final tails = Path(), tailHalo = Path(), tailDrops = Path(), tailLights = Path();

      for (var wi = 0; wi < s.line.words.length; wi++) {
        final w = s.line.words[wi];
        var o = p.origin(s.line, w, p.W / 2, cy);
        o = Offset(o.dx, o.dy + s.shift(p.lineHeight * 0.90));
        origins.add(o);
        if (t - w.start <= 0 || w.letters.isEmpty) continue;
        final b = _Blot(p, li, wi, w, w.letters.first, o, t, s.leave);
        blots.add((wi, b));
        union.addPath(b.body, Offset.zero);
        fringe.addPath(b.fringe, Offset.zero);
        tide.addPath(b.tide, Offset.zero);
        hairs.addPath(b.hairs, Offset.zero);
        grains.addPath(b.grains, Offset.zero);
        drops.addPath(b.drops, Offset.zero);
        dropLights.addPath(b.dropLights, Offset.zero);

        final age = t - w.start;
        final grow = Ease.outCubic(clamp01(age / 0.30));
        final h = hash3(li, wi, 501, p.seed);
        final left = o.dx - fs * 0.08;
        final tailLen = fs * (0.32 + 0.58 * h.$1) * grow;
        for (var bristle = 0; bristle < 6; bristle++) {
          final y = o.dy + (bristle - 2.5) * fs * 0.034;
          final endX = left - tailLen * (0.62 + 0.38 * h.$2);
          final endY = y + (h.$3 - 0.5) * fs * 0.16 + (bristle - 2.5) * fs * 0.012;
          tails
            ..moveTo(left, y)
            ..quadraticBezierTo(left - tailLen * 0.45, y + (h.$3 - 0.5) * fs * 0.10, endX, endY);
        }
        final pool = Rect.fromLTWH(left - fs * 0.13, o.dy - fs * 0.10, fs * 0.26, fs * 0.20);
        tailHalo.addOval(Rect.fromLTRB(pool.left - fs * 0.05, pool.top - fs * 0.04, pool.right + fs * 0.05, pool.bottom + fs * 0.04));
        tailDrops.addOval(pool);
        if (grow > 0.7) tailLights.addOval(Rect.fromLTWH(pool.left + fs * 0.035, pool.top + fs * 0.035, fs * 0.055, fs * 0.035));
      }

      if (blots.isNotEmpty) {
        canvas.drawPath(
            tailHalo,
            fill(c(ink.dilute, 0.30 * fade))
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(0.8, fs * 0.035)));
        canvas.drawPath(tails, macStroke(c(ink.body, 0.72 * fade), math.max(0.7, fs * 0.018), cap: StrokeCap.round, join: StrokeJoin.round));
        canvas.drawPath(tails, macStroke(c(ink.rim, 0.22 * fade), math.max(0.4, fs * 0.006), cap: StrokeCap.round));
        canvas.drawPath(tailDrops, fill(c(ink.dense, 0.92 * fade)));
        canvas.drawPath(tailLights, fill(Color.fromRGBO(255, 255, 255, 0.55 * fade)));

        canvas.drawPath(
            fringe,
            fill(c(ink.dilute, 0.30 * fade))
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(0.6, fs * 0.028)));
        canvas.drawPath(hairs, macStroke(c(ink.dilute, 0.42 * fade), hair, cap: StrokeCap.round, join: StrokeJoin.round));
        for (final (wi, b) in blots) {
          final dryness = smoothstep(s.line.words[wi].end + 0.15, s.line.words[wi].end + 2.4, t);
          final wash = fade * (1 - 0.18 * dryness);
          canvas.drawPath(
              b.body,
              Paint()
                ..shader = ui.Gradient.linear(
                    Offset(b.left, 0), Offset(b.right, 0), [c(ink.dense, 0.96 * wash), c(ink.body, 0.93 * wash)]));
        }
        canvas.save();
        canvas.clipPath(union);
        canvas.drawPath(
            union,
            macStroke(c(ink.rim, 0.55 * fade), fs * 0.13)
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(0.8, fs * 0.04)));
        canvas.drawPath(union, macStroke(c(ink.rim, 0.85 * fade), math.max(1.0, fs * 0.026)));
        canvas.drawPath(tide, macStroke(c(ink.rim, 0.28 * fade), math.max(0.6, fs * 0.014)));
        canvas.drawPath(grains, fill(c(ink.grain, 0.34 * fade)));
        if (blots.any((b) => b.$2.wet > 0.01)) {
          final bounds = union.getBounds().inflate(fs);
          canvas.saveLayer(bounds, Paint());
          for (final (_, b) in blots) {
            if (b.wet > 0.01) canvas.drawPath(b.body, fill(Color.fromRGBO(255, 255, 255, 0.30 * b.wet * fade)));
          }
          canvas.drawPath(union.shift(Offset(fs * 0.01, fs * 0.045)), Paint()..blendMode = BlendMode.dstOut);
          canvas.restore();
          canvas.drawPath(
              union,
              Paint()
                ..blendMode = BlendMode.plus
                ..shader = ui.Gradient.linear(Offset.zero, Offset(p.W, p.H),
                    [c(ink.iridA, 0.10 * fade), c(ink.iridB, 0.16 * fade), c(ink.iridA, 0.08 * fade)], const [0, 0.5, 1]));
          canvas.drawPath(union, macStroke(Color.fromRGBO(255, 255, 255, 0.18 * fade), math.max(0.5, fs * 0.010)));
        }
        final lineDry = smoothstep(s.line.lastWordEnd + 0.2, s.line.lastWordEnd + 2.8, t);
        if (lineDry > 0.01) {
          canvas.drawPath(union, macStroke(c(ink.dryEdge, 0.20 * lineDry * fade), math.max(0.5, fs * 0.012)));
        }
        canvas.restore();
        canvas.drawPath(drops, fill(c(ink.dense, 0.95 * fade)));
        canvas.drawPath(drops, macStroke(c(ink.rim, 0.8 * fade), math.max(0.5, fs * 0.012)));
        canvas.drawPath(dropLights, fill(Color.fromRGBO(255, 255, 255, 0.7 * fade)));
      }

      // Letters: resting colour until sung; at its moment each letter takes the ink.
      final over = <(FxLetter, Offset, Color)>[];
      for (var wi = 0; wi < s.line.words.length; wi++) {
        final w = s.line.words[wi];
        final o = origins[wi];
        final dur = math.max(w.end - w.start, 0.1);
        final dryness = smoothstep(w.end + 0.15, w.end + 2.4, t);
        for (final l in w.letters) {
          final at = w.start + clamp01(l.x0 / math.max(w.width, 1)) * dur * 0.92;
          final lit = Attack.light(t - at);
          p.drawLetter(canvas, l, o, _q(env.colors.secondary.mix(ink.offInk, lit).alpha(s.appear * fade * (1 - 0.16 * dryness)).color));
          if (t > w.start) over.add((l, o, _q(ink.onInk.alpha((0.55 + 0.45 * lit) * fade * (1 - 0.20 * dryness)).color)));
        }
      }
      if (over.isNotEmpty && blots.isNotEmpty) {
        canvas.save();
        canvas.clipPath(union);
        for (final (l, o, col) in over) {
          p.drawLetter(canvas, l, o, col);
        }
        canvas.restore();
      }
    }
  }

  static Color _q(Color c) => c.withValues(alpha: (c.a * 64).roundToDouble() / 64);
}

class _Paper {
  factory _Paper(MacEnv env) {
    final tint = env.album?.light ?? env.colors.highlight;
    return _Paper._(
      const RGBA(0.972, 0.952, 0.914).mix(tint, 0.075),
      const RGBA(0.905, 0.862, 0.790).mix(tint, 0.10),
      const RGBA(0.48, 0.40, 0.32).mix(tint, 0.12).alpha(0.16),
      const RGBA(0.38, 0.30, 0.24).mix(tint, 0.10).alpha(0.13),
      const RGBA(0.12, 0.08, 0.06).alpha(0.30),
      const RGBA(0.30, 0.22, 0.16).alpha(0.16),
    );
  }
  const _Paper._(this.base, this.warm, this.fibre, this.grain, this.shadow, this.edge);
  final RGBA base, warm, fibre, grain, shadow, edge;

  void draw(Canvas canvas, EffectLayout p, double detail) {
    final full = Offset.zero & Size(p.W, p.H);
    final fs = p.fontSize;
    canvas.drawRect(full, Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(p.W, p.H), [base.color, warm.color]));
    canvas.drawRect(
        full,
        Paint()
          ..shader = ui.Gradient.radial(Offset(p.W * 0.46, p.H * 0.40), math.max(p.W, p.H) * 0.72,
              [const RGBA(1, 1, 1, 0.20).color, const RGBA(1, 1, 1, 0).color]));
    final fibres = Path();
    for (var i = 0; i < (92 * detail).floor(); i++) {
      final h = hash3(i, 0, 17, p.seed);
      final x = h.$1 * p.W, y = h.$2 * p.H;
      final len = fs * (0.16 + 0.55 * h.$3);
      final bend = (h.$1 - 0.5) * fs * 0.16;
      fibres
        ..moveTo(x, y)
        ..quadraticBezierTo(x + len * 0.5, y - bend * 0.6, x + len, y + bend);
    }
    canvas.drawPath(fibres, macStroke(fibre.color, math.max(0.35, fs * 0.005), cap: StrokeCap.round));
    final tooth = Path();
    for (var i = 0; i < (190 * detail).floor(); i++) {
      final h = hash3(i, 1, 29, p.seed);
      final r = fs * (0.004 + 0.010 * h.$3);
      tooth.addOval(Rect.fromLTWH(h.$1 * p.W, h.$2 * p.H, r * 2, r * 1.4));
    }
    canvas.drawPath(tooth, Paint()..color = grain.color);
    final c = Offset(p.W * 0.5, p.H * 0.48);
    canvas.drawRect(
        full,
        Paint()
          ..shader = macRadial(c, math.min(p.W, p.H) * 0.28, math.max(p.W, p.H) * 0.78, [const RGBA(0, 0, 0, 0).color, const RGBA(0, 0, 0, 0).color, shadow.color],
              const [0, 0.52, 1]));
    canvas.drawRect(full, macStroke(edge.color, math.max(0.5, fs * 0.012)));
  }
}

class _Pigment {
  factory _Pigment(RGBA h) {
    final mx = math.max(h.r, math.max(h.g, h.b)), mn = math.min(h.r, math.min(h.g, h.b));
    final sat = mx > 0 ? (mx - mn) / mx : 0.0;
    final T = sat < 0.1 ? const RGBA(0.86, 0.88, 0.92) : h.saturated(math.max(sat, 0.45), value: 0.96);
    RGBA layer(double k, [double paper = 0.97]) => RGBA(
        paper * math.pow(math.max(T.r, 0.001), k), paper * math.pow(math.max(T.g, 0.001), k), paper * math.pow(math.max(T.b, 0.001), k));
    final body = layer(0.8);
    final deep = layer(6, 0.28);
    const paper = RGBA(0.985, 0.975, 0.955);
    return _Pigment._(
      body: body,
      dense: layer(1.2),
      rim: layer(2.6, 0.9),
      dilute: layer(0.55),
      grain: layer(3.4, 0.75),
      offInk: layer(0.9),
      dryEdge: layer(2.0, 0.82),
      iridA: T.hueShifted(0.07).saturated(0.55, value: 0.98),
      iridB: T.hueShifted(-0.08).saturated(0.55, value: 0.98),
      onInk: _contrast(deep, body) >= _contrast(paper, body) ? deep : paper,
    );
  }
  const _Pigment._(
      {required this.body,
      required this.dense,
      required this.rim,
      required this.dilute,
      required this.grain,
      required this.onInk,
      required this.offInk,
      required this.dryEdge,
      required this.iridA,
      required this.iridB});
  final RGBA body, dense, rim, dilute, grain, onInk, offInk, dryEdge, iridA, iridB;

  static double _contrast(RGBA a, RGBA b) {
    double lin(double c) => c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
    double L(RGBA c) => 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b);
    final x = L(a), y = L(b);
    return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
  }
}

class _Blot {
  final body = Path(), fringe = Path(), tide = Path(), hairs = Path(), grains = Path(), drops = Path(), dropLights = Path();
  double left = 0, right = 0, wet = 0;

  _Blot(EffectLayout p, int li, int wi, EWord w, FxLetter? first, Offset o, double t, double leave) {
    final fs = p.fontSize;
    final age = t - w.start;
    final dur = math.max(w.end - w.start, 0.1);
    final seed = p.seed + (li * 977 + wi * 131 + 17) * 0x2545F4914F6CDD1D;
    final land = Attack.light(age, tau: 0.03);
    final creepK = math.sqrt(clamp01(age / InkStyle.creep));
    final g = land * (1 + 0.06 * creepK) * (1 + 0.08 * Ease.inOutCubic(leave));
    final amp = math.min(1.0, land);
    wet = land * (1 - smoothstep(dur * 0.5, dur + InkStyle.dry, age));

    final firstMid = first != null ? (first.x0 + first.x1) / 2 : fs * 0.2;
    final xa = math.min(firstMid, w.width / 2) - fs * 0.05;
    final span = math.max(w.width + fs * 0.08 - xa, 0.0);
    final xb = xa + span * w.progress(t);
    double hTop(double x) => fs * (0.5 + 0.1 * (valueNoise(x / (fs * 1.1), seed) * 2 - 1)) * g;
    double hBot(double x) => fs * (0.6 + 0.1 * (valueNoise(x / (fs * 0.9) + 31.7, seed) * 2 - 1)) * g;
    const capK = 0.7;
    final step = math.max(1.3, fs * 0.05);

    final base = <(double, double, double, double, int)>[];
    var k = 0;
    while (true) {
      final x = xa + k * step;
      if (x >= xb - 1e-6) break;
      base.add((x, -hTop(x), 0, -1, k));
      k++;
    }
    base.add((xb, -hTop(xb), 0, -1, -1));
    void cap(double cx, double from, double to) {
      final rt = hTop(cx), rb = hBot(cx);
      final r = math.max(rt, rb);
      final n = math.max(6, (math.pi * r * (1 + capK) / 2 / step).floor());
      for (var i = 1; i < n; i++) {
        final th = from + (to - from) * i / n;
        final hy = math.sin(th) < 0 ? rt : rb;
        final rx = hy * capK;
        final cs = math.cos(th), sn = math.sin(th);
        final nx = hy * cs, ny = rx * sn, nl = math.max(math.sqrt(nx * nx + ny * ny), 1e-9);
        base.add((cx + rx * cs, hy * sn, nx / nl, ny / nl, -1));
      }
    }

    cap(xb, -math.pi / 2, math.pi / 2);
    base.add((xb, hBot(xb), 0, 1, -1));
    var kb = ((xb - xa) / step).ceil() - 1;
    while (kb >= 0) {
      final x = xa + kb * step;
      if (x < xb - 1e-6) base.add((x, hBot(x), 0, 1, 100000 + kb));
      kb--;
    }
    cap(xa, math.pi / 2, 3 * math.pi / 2);

    final q = 1 / fs;
    final bodyPts = <Offset>[], fringePts = <Offset>[], tidePts = <Offset>[];
    final bleed = 0.35 + 0.65 * creepK;
    for (var i = 0; i < base.length; i++) {
      final (bx, by, bnx, bny, bk) = base[i];
      final X = bx * q, Y = by * q;
      final n1 = _noise2(X * 1.3, Y * 1.3, seed);
      final n2 = _noise2(X * 3.4 + 7.1, Y * 3.4, seed + 1).abs();
      final n3 = _noise2(X * 8.5, Y * 8.5, seed + 2);
      final n4 = _noise2(X * 19, Y * 19, seed + 3);
      final d = fs * amp * (0.055 * n1 + 0.06 * (n2 - 0.3) + 0.016 * n3 + 0.007 * n4);
      final px = o.dx + bx + bnx * d, py = o.dy + by + bny * d;
      bodyPts.add(Offset(px, py));
      final sp = math.max(0.0, _noise2(X * 6 + 3.3, Y * 6, seed + 4));
      final e = fs * amp * bleed * (0.025 + 0.11 * sp * sp * sp);
      fringePts.add(Offset(px + bnx * e, py + bny * e));
      if (i.isEven) {
        final inset = fs * amp * (0.1 + 0.04 * _noise2(X * 2.2, Y * 2.2, seed + 5));
        tidePts.add(Offset(o.dx + bx + bnx * (d * 0.5 - inset), o.dy + by + bny * (d * 0.5 - inset)));
      }
      if (bk >= 0) {
        final (h1, h2, h3) = hash3(li, wi * 4096 + bk, 77, p.seed);
        if (h1 < 0.075) {
          final passed = w.start + clamp01((bx - xa) / math.max(span, 1)) * dur;
          final grow = math.sqrt(clamp01((t - passed) / (InkStyle.dry + 0.4)));
          final len = fs * (0.05 + 0.17 * h2) * grow * amp;
          if (len > 0.4) {
            final ang = math.atan2(bny, bnx) + (h3 - 0.5) * 1.1;
            final dx = math.cos(ang), dy = math.sin(ang);
            final bend = (h2 - 0.5) * 0.5;
            hairs
              ..moveTo(px - bnx * fs * 0.02, py - bny * fs * 0.02)
              ..quadraticBezierTo(px + (dx - dy * bend) * len * 0.5, py + (dy + dx * bend) * len * 0.5, px + dx * len, py + dy * len);
          }
        }
      }
    }
    _closedCurve(bodyPts, body);
    _closedCurve(fringePts, fringe);
    if (amp > 0.6) _closedCurve(tidePts, tide);
    left = o.dx + xa - fs * 0.3;
    right = o.dx + xb + fs * 0.4;

    final gw = w.width + fs * 0.9;
    final count = math.min(70, math.max(8, (gw / (fs * 0.06)).floor()));
    for (var i = 0; i < count; i++) {
      final (a, b, c) = hash3(li, wi * 4096 + i, 91, p.seed);
      final gx = xa - fs * 0.45 + a * gw;
      if (gx > xb + fs * 0.4) continue;
      final r = fs * (0.006 + 0.016 * c * c);
      final gy = (b - 0.45) * fs * 1.1;
      grains.addOval(Rect.fromLTWH(o.dx + gx - r, o.dy + gy - r * 0.8, r * 2, r * 1.6));
    }

    final (c0, _, _) = hash3(li, wi, 900, p.seed);
    final n = wi == 0 ? 2 + (c0 * 3).floor() : (c0 * c0 * 3.2).floor();
    final rt0 = fs * 0.5 * g, rx0 = rt0 * capK;
    for (var i = 0; i < n; i++) {
      final (a, b, c) = hash3(li, wi, 910 + i, p.seed);
      final th = wi == 0 ? math.pi + (a - 0.5) * 2.6 : (a < 0.5 ? -1 : 1) * math.pi / 2 + (b - 0.5) * 1.2;
      final ex = rx0 * math.cos(th), ey = rt0 * math.sin(th);
      final dist = math.sqrt(ex * ex + ey * ey) * (1.12 + 0.9 * b) + fs * 0.04;
      final r = fs * (0.012 + 0.05 * math.pow(c, 2.5)) * land;
      if (r <= 0.25) continue;
      final cx = o.dx + xa + math.cos(th) * dist, cyy = o.dy + math.sin(th) * dist * 0.9;
      final m = Matrix4.translationValues(cx, cyy, 0)..rotateZ(th);
      drops.addPath(Path()..addOval(Rect.fromLTWH(-r * 1.25, -r, r * 2.5, r * 2)), Offset.zero, matrix4: m.storage);
      if (r > 1.1) dropLights.addOval(Rect.fromLTWH(cx - r * 0.55, cyy - r * 0.6, r * 0.55, r * 0.4));
    }
  }
}

double _lattice(int x, int y, int s) {
  var z = s + x * 0x9E3779B97F4A7C15 + y * 0xC2B2AE3D27D4EB4F;
  z = (z ^ (z >>> 30)) * 0xBF58476D1CE4E5B9;
  z = (z ^ (z >>> 27)) * 0x94D049BB133111EB;
  z ^= z >>> 31;
  return (z >>> 11) * (1.0 / 9007199254740992.0);
}

double _noise2(double x, double y, int s) {
  final fx = x.floorToDouble(), fy = y.floorToDouble();
  final ix = fx.toInt(), iy = fy.toInt();
  final u = x - fx, v = y - fy;
  final su = u * u * (3 - 2 * u), sv = v * v * (3 - 2 * v);
  final a = _lattice(ix, iy, s), b = _lattice(ix + 1, iy, s), c = _lattice(ix, iy + 1, s), d = _lattice(ix + 1, iy + 1, s);
  final top = a + (b - a) * su, bottom = c + (d - c) * su;
  return (top + (bottom - top) * sv) * 2 - 1;
}

void _closedCurve(List<Offset> pts, Path path) {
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
