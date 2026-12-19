import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../color_utils.dart';
import 'effect_stage.dart';
import 'fx_kit.dart';
import 'mac_kit.dart';

/// Orbit, ported from OrbitFX.swift: a cinematic orrery seen from above the orbital plane. The
/// song's words are worlds on a tilted ring; the sung word turns to the front exactly on its start,
/// sung words recede round the back with depth of field, the next ones wait on the right. A living
/// star, dust, moons, shadows and light trails give depth; the camera tilts and banks gently.
class OrbitStage extends StatelessWidget {
  const OrbitStage({super.key, required this.args});
  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) => MacStyleStage<EffectLayout>(style: const OrbitStyle(), args: args);
}

typedef _Project = (Offset, double) Function(double th);

class _Item {
  _Item(this.z, this.th, this.pt, this.f, this.line, this.k, this.w, this.vis, this.current);
  final double z, th;
  final Offset pt;
  final double f;
  final ELine line;
  final int k;
  final EWord w;
  final double vis;
  final bool current;
}

/// A bloom source: text drawn at [at] (leading anchor) under a translate-scale transform.
class _Glow {
  _Glow(this.text, this.at, this.lc, this.sz, this.visW, this.g);
  final String text;
  final Offset at, lc;
  final double sz, visW, g;
}

class OrbitStyle extends FxStyle {
  const OrbitStyle();

  @override
  String get id => 'orbit';

  /// Keep the camera, dust and rings alive for the whole line so the scene never freezes
  /// between words, then sleep through instrumental gaps.
  @override
  List<EffectSpan> spans(List<ELine> lines) => [
        for (final l in lines) EffectSpan(l.start - gateInFrom - 0.02, math.max(l.end, l.lastWordEnd + glowOut) + gateOut + 0.04, 120),
      ];

  @override
  FxOptions get options => const FxOptions(baseSize: 46, wrap: 50);

  static const step = 2 * math.pi / 7, window = 3.15;
  static const gateInFrom = 1.2, gateInTo = 0.35, gateOut = 0.6, glowOut = 0.45, pulseLife = 0.75;

  static double turn(double? prevStart, double start) => prevStart == null ? 0.5 : ((start - prevStart) * 0.6).clamp(0.12, 0.45);

  static double gate(ELine l, double t) => smoothstep(l.start - gateInFrom, l.start - gateInTo, t) * (1 - smoothstep(l.end, l.end + gateOut, t));

  @override
  void paint(Canvas canvas, Size size, EffectLayout p, double t, MacEnv env) {
    final u = p.unit, fs = p.fontSize;
    const top = 0.0;
    final availH = p.H - top;
    final full = env.fullScreen;
    final reduce = env.reduceMotion;
    final detail = reduce ? 0.55 : (env.lowPower ? 0.72 : 1.0);
    const D = 3.25;
    final a = p.W * 0.325;
    final baseSinE = math.min(0.42, 0.30 * availH / (a * 1.4));
    final tiltWave = reduce ? 0.0 : math.sin(t * 0.25) * 0.028 + math.sin(t * 0.61) * 0.008;
    final sinE = (baseSinE + tiltWave).clamp(0.16, 0.47);
    final cosE = math.sqrt(1 - sinE * sinE);
    final roll = reduce ? 0.0 : math.sin(t * 0.19) * 0.042 + math.sin(t * 0.47) * 0.011;
    final drift = reduce ? 0.0 : math.sin(t * 0.16) * p.W * 0.012;
    final cx = p.W / 2 + drift;
    final cy = top + availH * 0.52;
    final cosR = math.cos(roll), sinR = math.sin(roll);
    final fFront = D / (D - cosE), fBack = D / (D + cosE);

    (Offset, double) projectR(double radius, double th) {
      final f = D / (D - math.sin(th) * cosE);
      final lx = radius * f * math.cos(th);
      final ly = radius * f * math.sin(th) * sinE;
      return (Offset(cx + lx * cosR - ly * sinR, cy + lx * sinR + ly * cosR), f);
    }

    (Offset, double) project(double th) => projectR(a, th);

    final pal = _Palette(env);
    final R = math.max(2.8, math.min(34 * u, a * sinE * 0.23));
    _drawNebula(canvas, p, pal, detail, size);
    _drawStars(canvas, p, Offset(cx, cy), R, t, detail, full ? 1 : 0.72);

    final lines = p.lines;
    if (lines.isEmpty) return;
    final iL = p.line(t);
    final centre = math.max(iL, 0);
    final base = List.filled(lines.length, 0);
    var total = 0;
    for (var j = 0; j < lines.length; j++) {
      base[j] = total;
      total += lines[j].words.length;
    }
    double? prevStart(int j, int k) {
      if (k > 0) return lines[j].words[k - 1].start;
      for (var jj = j - 1; jj >= 0; jj--) {
        if (lines[jj].words.isNotEmpty) return lines[jj].words.last.start;
      }
      return null;
    }

    final jStart = math.max(0, centre - 1), jEnd = math.min(lines.length - 1, centre + 2);
    var pos = -1.0 + base[jStart];
    for (var j = jStart; j <= jEnd; j++) {
      for (var k = 0; k < lines[j].words.length; k++) {
        final w = lines[j].words[k];
        final T = turn(prevStart(j, k), w.start);
        pos += Ease.inOutCubic(clamp01((t - (w.start - T)) / T));
      }
    }

    final jLo = math.max(0, centre - 2), jHi = math.min(lines.length - 1, centre + 2);
    final items = <_Item>[];
    var ringA = 0.0, pulse = 0.0;
    for (var j = jLo; j <= jHi; j++) {
      final l = lines[j];
      final lg = gate(l, t);
      if ((j - centre).abs() <= 1) ringA = math.max(ringA, lg);
      for (var k = 0; k < l.words.length; k++) {
        final w = l.words[k];
        final age = t - w.start;
        if (age > 0 && age < pulseLife) pulse += Attack.light(age, tau: 0.04) * (1 - smoothstep(0.05, pulseLife, age));
        if (lg <= 0.002) continue;
        final d = (base[j] + k) - pos;
        final vis = lg * (1 - smoothstep(window - 1, window, d.abs()));
        if (vis <= 0.002) continue;
        final th = math.pi / 2 - d * step;
        final (pt, f) = project(th);
        items.add(_Item(math.sin(th), th, pt, f, l, k, w, vis, j == iL || (age >= 0 && t < w.end + glowOut)));
      }
    }
    pulse = math.min(pulse, 1.5);

    void guideRing(double radius, double alpha, double widthScale) {
      if (alpha <= 0.002) return;
      final w = math.max(0.35, 0.42 * u) * widthScale;
      canvas.drawPath(_ribbon(math.pi, 2 * math.pi, 56, (th) => projectR(radius, th), (f) => w * f), Paint()..color = pal.dust.alpha(0.12 * alpha).color);
      canvas.drawPath(_ribbon(0, math.pi, 56, (th) => projectR(radius, th), (f) => w * f), Paint()..color = pal.dust.alpha(0.20 * alpha).color);
    }

    final ringW = math.max(0.55, 0.72 * u);
    final backY = cy - a * fBack * sinE, frontY = cy + a * fFront * sinE;
    Paint ringShading(double alpha) => Paint()
      ..shader = ui.Gradient.linear(Offset(cx, backY), Offset(cx, frontY),
          [pal.ring.alpha(0.06 * alpha).color, pal.ring.alpha(0.17 * alpha).color, pal.ring.alpha(0.46 * alpha).color], const [0, 0.5, 1]);

    guideRing(a * 1.18, ringA * 0.42, 0.9);
    guideRing(a * 0.62, ringA * 0.26, 0.75);
    if (ringA > 0.002) {
      canvas.drawPath(_ribbon(math.pi, 2 * math.pi, 64, project, (f) => ringW * f), ringShading(ringA));
      _drawOrbitDust(canvas, p, project, pal, ringA, t, detail);
    }

    final sorted = [...items]..sort((x, y) => x.z.compareTo(y.z));
    final glows = <_Glow>[];
    void drawItem(_Item it) {
      final near = clamp01((it.f - fBack) / (fFront - fBack));
      final blur = (!reduce && near < 0.4) ? fs * 0.055 * math.pow(1 - near / 0.4, 1.25) : 0.0;
      if (blur > 0.25) {
        canvas.saveLayer(Offset.zero & size, Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur));
        _drawWorld(canvas, it, p, pal, sinE, cosE, t, project, fFront, fBack, detail, glows);
        canvas.restore();
      } else {
        _drawWorld(canvas, it, p, pal, sinE, cosE, t, project, fFront, fBack, detail, glows);
      }
    }

    for (final it in sorted) {
      if (it.z < 0) drawItem(it);
    }
    _drawSun(canvas, Offset(cx, cy), R, pal, pulse, t, p.seed, reduce);
    if (ringA > 0.002) {
      canvas.drawPath(_ribbon(0, math.pi, 64, project, (f) => ringW * f), ringShading(ringA));
      _drawOrbitDust(canvas, p, project, pal, ringA * 0.8, t, detail);
    }
    for (final it in sorted) {
      if (it.z >= 0) drawItem(it);
    }
    _drawForegroundDust(canvas, p, pal, t, detail, reduce);

    if (glows.isNotEmpty) {
      canvas.saveLayer(Offset.zero & size, Paint()..blendMode = BlendMode.plus);
      for (final g in glows) {
        final c = _q(pal.bloom.alpha(0.58 * g.g).color);
        if (c.a <= 0) continue;
        canvas.save();
        canvas.translate(g.lc.dx, g.lc.dy);
        canvas.scale(g.sz);
        canvas.translate(-g.visW / 2, 0);
        final paint = Paint()
          ..color = c
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, fs * 0.24 / g.sz);
        MacText.drawWith(canvas, g.text, p.font, paint, 'orb${(fs * 0.24 / g.sz).toStringAsFixed(1)}|${c.toARGB32()}', g.at, anchor: MacAnchor.leading);
        canvas.restore();
      }
      canvas.restore();
    }
  }

  static Color _q(Color c) => c.withValues(alpha: (c.a * 64).roundToDouble() / 64);

  static Path _ribbon(double th0, double th1, int n, _Project project, double Function(double) width) {
    final outer = <Offset>[], inner = <Offset>[];
    const eps = 0.002;
    for (var i = 0; i <= n; i++) {
      final th = th0 + (th1 - th0) * i / n;
      final (pt, f) = project(th);
      final pa = project(th - eps).$1, pb = project(th + eps).$1;
      var nx = -(pb.dy - pa.dy), ny = pb.dx - pa.dx;
      final len = math.max(math.sqrt(nx * nx + ny * ny), 1e-9);
      nx /= len;
      ny /= len;
      final hw = width(f) / 2;
      outer.add(Offset(pt.dx + nx * hw, pt.dy + ny * hw));
      inner.add(Offset(pt.dx - nx * hw, pt.dy - ny * hw));
    }
    return Path()..addPolygon([...outer, ...inner.reversed], true);
  }

  static RGBA _albedo(_Palette pal, double a, double b) {
    final comp = b < 0.22;
    final h = (pal.hue + (comp ? 0.5 + (a - 0.5) * 0.1 : (a - 0.5) * 0.18) + 2) % 1;
    final s = pal.sat < 0.1 ? 0.06 + 0.06 * b : 0.2 + 0.28 * b;
    return rgbaHsv(h, s, 0.72 + 0.24 * a);
  }

  static void _drawWorld(Canvas canvas, _Item it, EffectLayout p, _Palette pal, double sinE, double cosE, double t, _Project project, double fFront,
      double fBack, double detail, List<_Glow> glows) {
    final fs = p.fontSize, u = p.unit;
    final near = clamp01((it.f - fBack) / (fFront - fBack));
    final (h1, h2, h3) = hash3(it.line.index, it.k, 31, p.seed);
    final pr = math.max(1.25, fs * 0.135 * it.f * (0.8 + 0.45 * h1));
    final body = _albedo(pal, h2, h3);
    final pt = it.pt, vis = it.vis;
    final ringW = math.max(0.55, 0.72 * u);
    const white = RGBA(1, 1, 1), black = RGBA(0, 0, 0);

    final tailAngle = it.th - (near > 0.55 ? 0.72 : 0.52);
    final tail = project(tailAngle).$1;
    final trailPath = _ribbon(tailAngle, it.th, 14, project, (f) => ringW * 1.85 * f);
    final trailColor = body.mix(white, 0.55);
    canvas.drawPath(
        trailPath, Paint()..shader = ui.Gradient.linear(tail, pt, [trailColor.alpha(0).color, trailColor.alpha(0.62 * vis * (0.35 + 0.65 * near)).color]));
    if (near > 0.45 && detail > 0.6) {
      canvas.drawPath(
          trailPath,
          Paint()
            ..blendMode = BlendMode.plus
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(0.8, pr * 0.24))
            ..shader = ui.Gradient.linear(tail, pt, [trailColor.alpha(0).color, trailColor.alpha(0.22 * vis * near).color]));
    }
    if (near > 0.3 && detail > 0.55) {
      final sw = pr * 3.4, sh = math.max(1.0, pr * 0.62);
      canvas.drawOval(
          Rect.fromCenter(center: pt, width: sw, height: sh),
          Paint()..shader = ui.Gradient.radial(pt, math.max(sw, sh) / 2, [RGBA(0, 0, 0, 0.42 * vis * near).color, const RGBA(0, 0, 0, 0).color]));
    }
    final moonActive = near > 0.35 && pr > 4.5 && h2 > 0.48 && detail > 0.55;
    final moonPhase = t * (0.55 + 0.45 * h1) + h3 * 6.283;
    final moonRadius = pr * (1.9 + 0.35 * h2);
    final moonPt = Offset(pt.dx + math.cos(moonPhase) * moonRadius, pt.dy + math.sin(moonPhase) * moonRadius * math.max(0.28, sinE * 1.2) - pr * 0.25);
    final moonR = math.max(0.65, pr * 0.17);
    void drawMoon() {
      canvas.drawCircle(moonPt, moonR, Paint()..color = body.mix(white, 0.55).alpha(0.86 * vis).color);
      canvas.drawCircle(Offset(moonPt.dx - moonR * 0.25, moonPt.dy - moonR * 0.3), moonR * 0.45, Paint()..color = RGBA(1, 1, 1, 0.42 * vis).color);
    }

    if (moonActive && math.sin(moonPhase) < 0) drawMoon();

    final lx = -math.cos(it.th), ly = math.sin(it.th) * sinE, lz = -math.sin(it.th) * cosE;
    final dx = lx, dy = -ly;
    final dl = math.sqrt(dx * dx + dy * dy);
    final c = lz;
    canvas.drawCircle(pt, pr, Paint()..color = RGBA(body.r * 0.055 + 0.012, body.g * 0.055 + 0.018, body.b * 0.055 + 0.032, vis).color);
    canvas.drawCircle(pt, pr, macStroke(body.mix(white, 0.15).alpha(0.16 * vis).color, math.max(0.4, pr * 0.06)));
    if (dl > 1e-3) {
      final ux = dx / dl, uy = dy / dl, vx = -uy, vy = ux;
      final pts = <Offset>[];
      final n = pr > 6 ? 20 : 12;
      for (var i = 0; i <= n; i++) {
        final al = -math.pi / 2 + math.pi * i / n;
        pts.add(Offset(pt.dx + pr * (math.cos(al) * ux + math.sin(al) * vx), pt.dy + pr * (math.cos(al) * uy + math.sin(al) * vy)));
      }
      for (var i = 0; i <= n; i++) {
        final be = math.pi / 2 - math.pi * i / n;
        pts.add(Offset(pt.dx + pr * (-c * math.cos(be) * ux + math.sin(be) * vx), pt.dy + pr * (-c * math.cos(be) * uy + math.sin(be) * vy)));
      }
      final sub = Offset(pt.dx + pr * dx, pt.dy + pr * dy);
      canvas.drawPath(
          Path()..addPolygon(pts, true),
          Paint()
            ..shader = ui.Gradient.radial(sub, pr * 2, [
              body.mix(white, 0.24).alpha(vis).color,
              body.alpha(vis).color,
              body.mix(black, 0.42).alpha(vis).color,
              body.mix(black, 0.84).alpha(vis).color,
            ], const [0, 0.30, 0.68, 1]));
      if (pr > 5.5 && detail > 0.6) {
        for (var band = 0; band < 3; band++) {
          final off = (band - 1) * pr * 0.28 + pr * 0.06 * math.sin(it.th * 2 + band);
          final cloud = body.mix(white, band == 1 ? 0.38 : 0.20);
          canvas.drawOval(Rect.fromLTWH(pt.dx - pr * 0.85, pt.dy + off - pr * 0.11, pr * 1.7, pr * 0.22),
              Paint()..color = cloud.alpha((0.12 + 0.05 * band) * vis).color);
        }
      }
      if (pr > 1.8) {
        final atm = body.mix(const RGBA(0.75, 0.88, 1), 0.35).mix(white, 0.3);
        final lw = math.max(0.5, pr * 0.15);
        canvas.drawCircle(
            pt,
            pr - lw * 0.4,
            macStroke(const Color(0xFFFFFFFF), lw)
              ..shader = ui.Gradient.linear(Offset(pt.dx + ux * pr, pt.dy + uy * pr), Offset(pt.dx - ux * pr * 0.1, pt.dy - uy * pr * 0.1),
                  [atm.alpha(0.92 * vis).color, atm.alpha(0).color]));
        final back = clamp01((-c - 0.35) / 0.65);
        if (back > 0.01) canvas.drawCircle(pt, pr + lw * 0.25, macStroke(atm.alpha(0.34 * back * back * vis).color, lw * 0.8));
      }
      final hx = lx, hy = ly, hz = lz + 1;
      final hl = math.max(math.sqrt(hx * hx + hy * hy + hz * hz), 1e-6);
      final spec = math.pow((1 + c) / 2, 1.5).toDouble();
      if (pr > 3 && spec > 0.02) {
        final sp = Offset(pt.dx + pr * 0.8 * hx / hl, pt.dy - pr * 0.8 * hy / hl);
        final sr = math.max(0.8, pr * 0.25);
        canvas.drawCircle(sp, sr, Paint()..shader = ui.Gradient.radial(sp, sr, [RGBA(1, 1, 1, 0.68 * spec * vis).color, const RGBA(1, 1, 1, 0).color]));
      }
    } else if (c > 0) {
      canvas.drawCircle(pt, pr, Paint()..color = body.alpha(vis).color);
    }

    if (h3 > 0.72 && near > 0.28 && pr > 4.2 && detail > 0.55) {
      final tilt = -0.42 + h1 * 0.84;
      final rc = body.mix(white, 0.45);
      canvas.save();
      canvas.translate(pt.dx, pt.dy);
      canvas.rotate(tilt);
      final ringRect = Rect.fromCenter(center: Offset.zero, width: pr * 3.8, height: pr * 1.24);
      canvas.drawOval(ringRect, macStroke(rc.alpha(0.48 * vis).color, math.max(0.5, pr * 0.12))..blendMode = BlendMode.plus);
      canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: pr * 3.8 - pr * 0.48, height: pr * 1.24 - pr * 0.32), macStroke(rc.alpha(0.24 * vis).color, math.max(0.35, pr * 0.07))..blendMode = BlendMode.plus);
      canvas.restore();
    }
    if (moonActive && math.sin(moonPhase) >= 0) drawMoon();

    // The word label.
    final w = it.w;
    if (w.letters.isEmpty) return;
    final visW = w.letters.last.x1;
    final sz = (0.50 + 0.62 * math.pow(near, 0.82)) * (it.current ? 1.12 : 0.94);
    final alpha = (0.14 + 0.86 * math.pow(near, 1.32)) * vis * (it.current ? 1.0 : 0.82);
    if (alpha <= 0.015) return;
    final labelY = math.min(p.H - fs * 0.68, math.max(fs * 0.62, pt.dy - pr - fs * sz * 0.68));
    final lc = Offset(pt.dx, labelY);
    final age = t - w.start;
    final dur = math.max(w.end - w.start, 0.1);
    final glow = Attack.light(age) * (1 - smoothstep(w.end, w.end + glowOut, t)) * vis;
    if (near > 0.3) {
      final a0 = Offset(pt.dx, pt.dy - pr - 2), a1 = Offset(lc.dx, lc.dy + fs * sz * 0.42);
      canvas.drawLine(
          a0,
          a1,
          macStroke(const Color(0xFFFFFFFF), math.max(0.45, 0.6 * u))
            ..shader = ui.Gradient.linear(pt, lc, [pal.lit.alpha(0.32 * vis * near).color, pal.lit.alpha(0).color]));
    }
    if (near > 0.45) {
      final srX = math.max(visW * sz * 1.05, fs * 2.2), srY = fs * sz * 1.25;
      canvas.save();
      canvas.translate(lc.dx, lc.dy);
      canvas.scale(srX, srY);
      canvas.drawCircle(
          Offset.zero,
          1,
          Paint()
            ..shader = ui.Gradient.radial(Offset.zero, 1, [
              RGBA(0.01, 0.01, 0.03, 0.34 * near * alpha).color,
              RGBA(0.01, 0.01, 0.03, 0.14 * near * alpha).color,
              const RGBA(0.01, 0.01, 0.03, 0).color,
            ], const [0, 0.45, 1]));
      canvas.restore();
    }
    canvas.save();
    canvas.translate(lc.dx, lc.dy);
    canvas.scale(sz);
    canvas.translate(-visW / 2, 0);
    final shadowOffset = math.max(0.8, fs * 0.042 * sz) / sz;
    p.drawWord(canvas, w.text, Offset(0, shadowOffset), _q(RGBA(0, 0, 0, 0.65 * alpha).color));
    if (near > 0.55) {
      final stroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = math.max(0.7, fs * 0.030 * sz) / sz
        ..color = _q(RGBA(0.01, 0.01, 0.03, 0.50 * alpha).color);
      MacText.drawWith(canvas, w.text, p.font, stroke, 'orbs|${stroke.color.toARGB32()}|${stroke.strokeWidth.toStringAsFixed(2)}', Offset.zero,
          anchor: MacAnchor.leading);
    }
    if (age <= 0) {
      p.drawWord(canvas, w.text, Offset.zero, _q(pal.unlit.alpha(alpha).color));
    } else if (t > w.end + 0.25) {
      p.drawWord(canvas, w.text, Offset.zero, _q(pal.lit.alpha(alpha).color));
      if (glow > 0.004) glows.add(_Glow(w.text, Offset.zero, lc, sz, visW, glow));
    } else {
      for (final l in w.letters) {
        final onset = w.start + dur * 0.88 * (l.x0 / math.max(visW, 1));
        final lv = Attack.light(t - onset, tau: 0.03);
        p.drawLetter(canvas, l, Offset.zero, _q(pal.unlit.mix(pal.lit, lv).alpha(alpha).color));
        if (lv * glow > 0.004) glows.add(_Glow(l.text, Offset(l.x0, 0), lc, sz, visW, lv * glow));
      }
    }
    canvas.restore();
  }

  static void _drawSun(Canvas canvas, Offset c, double R, _Palette pal, double pulse, double t, int seed, bool reduce) {
    final pk = pulse.clamp(0.0, 1.4);
    final live = 1 + 0.16 * pk;
    final core = pal.sunCore, warm = pal.sun, limb = pal.sunLimb;
    final haloR = R * 9.0;
    final edgeFall = math.pow(R / haloR, 2.4).toDouble();
    final hc = <Color>[], hs = <double>[];
    for (var i = 0; i <= 20; i++) {
      final x = i / 20;
      final q = math.max(R / math.max(x * haloR, R), R / haloR);
      final f = math.max(0.0, (math.pow(q, 2.4) - edgeFall) / math.max(1 - edgeFall, 1e-5));
      hc.add(warm.alpha(0.20 * live * f).color);
      hs.add(x);
    }
    canvas.drawCircle(c, haloR, Paint()
      ..blendMode = BlendMode.plus
      ..shader = ui.Gradient.radial(c, haloR, hc, hs));
    final bloomR = R * 3.2;
    canvas.drawCircle(
        c,
        bloomR,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(c, bloomR, [core.alpha(0.52 * live).color, warm.alpha(0.30 * live).color, warm.alpha(0.09 * live).color, warm.alpha(0).color],
              const [0, 0.34, 0.68, 1]));
    if (!reduce && R > 6) {
      for (var i = 0; i < 4; i++) {
        final (a, b, s) = hash3(i, 19, 7, seed);
        final start = t * (0.08 + 0.05 * a) + b * 6.283;
        final span = 0.5 + 0.5 * s;
        final rr = R * (1.05 + 0.07 * b);
        final col = pal.corona.mix(limb, 0.35).alpha(0.20 + 0.10 * pk);
        canvas.drawArc(
            Rect.fromCircle(center: c, radius: rr),
            start,
            span,
            false,
            macStroke(col.color, math.max(0.8, R * 0.07), cap: StrokeCap.round)
              ..blendMode = BlendMode.plus
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(0.8, R * 0.22)));
      }
    }
    if (!reduce && R > 5) {
      for (var i = 0; i < 10; i++) {
        final (a, b, c3) = hash3(i, 5, 29, seed);
        final angle = i / 10 * 2 * math.pi + t * 0.028 + (a - 0.5) * 0.24;
        final long = i.isEven;
        final length = R * ((long ? 4.2 : 2.6) + (b - 0.5) * 1.1 + 0.45 * pk);
        final base = R * 1.04;
        final spread = 0.035 + 0.02 * c3;
        Offset polar(double r, double da) => Offset(c.dx + math.cos(angle + da) * r, c.dy + math.sin(angle + da) * r);
        final p0 = polar(base, -spread), q1 = polar(base + (length - base) * 0.42, -spread * 0.55), tip = polar(length, 0);
        final q2 = polar(base + (length - base) * 0.42, spread * 0.55), p1 = polar(base, spread);
        final ray = Path()
          ..moveTo(p0.dx, p0.dy)
          ..quadraticBezierTo(q1.dx, q1.dy, tip.dx, tip.dy)
          ..quadraticBezierTo(q2.dx, q2.dy, p1.dx, p1.dy)
          ..close();
        final rayAlpha = (0.16 + 0.07 * pk) * (long ? 1.0 : 0.72);
        canvas.drawPath(ray, Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.linear(c, tip, [core.alpha(rayAlpha).color, warm.alpha(0).color]));
      }
    }
    final discR = R * 1.07;
    canvas.drawCircle(
        c,
        discR,
        Paint()
          ..shader = ui.Gradient.radial(c, discR, [
            core.color,
            core.mix(warm, 0.35).color,
            warm.mix(limb, 0.20).color,
            warm.mix(limb, 0.62).color,
            limb.color,
            limb.alpha(0.65).color,
            limb.alpha(0).color,
          ], const [0, 0.22, 0.46, 0.72, 0.86, 0.93, 1]));
    if (R >= 8) {
      final cells = Path();
      final n = math.min(110, (R * R * 0.10).floor());
      for (var i = 0; i < n; i++) {
        final (a, b, s) = hash3(i, 3, 17, seed);
        final rr = 0.82 * math.sqrt(a), ang = b * 2 * math.pi;
        final mu = math.sqrt(1 - rr * rr);
        final sz = R * 0.06 * (0.6 + 0.8 * s);
        final m = Matrix4.translationValues(c.dx + R * rr * math.cos(ang), c.dy + R * rr * math.sin(ang), 0)
          ..rotateZ(ang)
          ..scaleByDouble(math.max(mu, 0.3), 1, 1, 1);
        cells.addPath(Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: sz)), Offset.zero, matrix4: m.storage);
      }
      canvas.drawPath(cells, Paint()..color = limb.mix(const RGBA(0, 0, 0), 0.15).alpha(0.09).color);
    }
    canvas.drawCircle(c, R * 0.72, Paint()
      ..blendMode = BlendMode.plus
      ..shader = ui.Gradient.radial(c, R * 0.72, [core.alpha(0.26 * live).color, core.alpha(0).color]));
  }

  static void _drawNebula(Canvas canvas, EffectLayout p, _Palette pal, double detail, Size size) {
    final W = p.W, H = p.H;
    final spots = [(0.18, 0.22, pal.dust, 0.18), (0.82, 0.28, pal.accent, 0.15), (0.50, 0.85, pal.sun, 0.10), (0.10, 0.78, pal.dust, 0.09)];
    for (var i = 0; i < spots.length; i++) {
      if (!(detail > 0.4 || i < 2)) continue;
      final s = spots[i];
      final c = Offset(W * s.$1 + math.sin(i * 2.1) * W * 0.03, H * s.$2 + math.cos(i * 1.7) * H * 0.02);
      final radius = math.max(W, H) * (0.42 + 0.12 * (i % 2));
      final a = s.$4 * detail;
      canvas.drawCircle(c, radius, Paint()..shader = ui.Gradient.radial(c, radius, [s.$3.alpha(a).color, s.$3.alpha(a * 0.42).color, s.$3.alpha(0).color], const [0, 0.42, 1]));
    }
    if (detail > 0.6) {
      final sigma = math.max(8.0, math.min(W, H) * 0.035);
      canvas.saveLayer(Offset.zero & size, Paint()
        ..blendMode = BlendMode.plus
        ..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma));
      for (var i = 0; i < 3; i++) {
        final (a, b, c) = hash3(i, 23, 9, p.seed);
        final y0 = H * (0.2 + 0.6 * a);
        final lane = Path()
          ..moveTo(-W * 0.1, y0)
          ..cubicTo(W * 0.3, y0 - H * (0.1 + 0.15 * c), W * 0.65, y0 + H * (0.08 + 0.12 * b), W * 1.1, y0 + H * (b - 0.5) * 0.3);
        canvas.drawPath(lane, macStroke(pal.dust.alpha(0.055 * detail).color, math.max(2, 16 * (0.5 + c)), cap: StrokeCap.round));
      }
      canvas.restore();
    }
  }

  static void _drawStars(Canvas canvas, EffectLayout p, Offset sunC, double R, double t, double detail, double strength) {
    final n = (math.min(320, (p.W * p.H / 5200).floor()) * detail).floor();
    if (n <= 4) return;
    final paths = [Path(), Path(), Path()];
    final glints = <(Offset, double, int)>[];
    final cx = p.W / 2;
    final m = math.max(p.unit, 0.7);
    for (var i = 0; i < n; i++) {
      final (a, b, c) = hash3(i, 7, 91, p.seed);
      final (d, e, f) = hash3(i, 8, 91, p.seed);
      final x = a * p.W, y = b * p.H;
      final nx = (x - cx) / (p.W * 0.5), ny = (y - sunC.dy) / (p.H * 0.5);
      final edge = 1 - smoothstep(0.5, 0.98, math.sqrt(nx * nx + ny * ny));
      final ds = math.sqrt((x - sunC.dx) * (x - sunC.dx) + (y - sunC.dy) * (y - sunC.dy));
      final fade = edge * smoothstep(R * 2.5, R * 6.5, ds);
      if (d >= fade) continue;
      final mag = c * c * c;
      final twinkle = 0.55 + 0.45 * math.pow(math.max(0.0, math.sin(t * (0.35 + 0.75 * f) + a * 6.283 + b * 2.3)), 5);
      final k = mag > 0.42 ? 2 : (mag > 0.1 ? 1 : 0);
      final r = (0.38 + 0.55 * mag + 0.10 * e) * m;
      paths[k].addOval(Rect.fromCircle(center: Offset(x, y), radius: r * (0.72 + 0.28 * twinkle)));
      if (mag > 0.52 && twinkle > 0.52 && detail > 0.5) glints.add((Offset(x, y), r, k));
    }
    const tint = [RGBA(0.80, 0.86, 1), RGBA(0.92, 0.95, 1), RGBA(1, 0.97, 0.92)];
    const alpha = [0.20, 0.38, 0.72];
    for (var k = 0; k < 3; k++) {
      canvas.drawPath(paths[k], Paint()..color = tint[k].alpha(alpha[k] * strength).color);
    }
    for (final (pt, r, k) in glints) {
      final arm = math.max(1.5, r * 5.5);
      final g = Path()
        ..moveTo(pt.dx - arm, pt.dy)
        ..lineTo(pt.dx + arm, pt.dy)
        ..moveTo(pt.dx, pt.dy - arm)
        ..lineTo(pt.dx, pt.dy + arm);
      canvas.drawPath(g, macStroke(tint[k].alpha(0.42 * strength).color, math.max(0.45, r * 0.5), cap: StrokeCap.round)..blendMode = BlendMode.plus);
      canvas.drawCircle(pt, r * 0.55, Paint()
        ..blendMode = BlendMode.plus
        ..color = RGBA(1, 1, 1, 0.55 * strength).color);
    }
  }

  static void _drawOrbitDust(Canvas canvas, EffectLayout p, _Project project, _Palette pal, double ringA, double t, double detail) {
    final count = (76 * detail).floor();
    if (count <= 4 || ringA <= 0.003) return;
    final motes = [Path(), Path()];
    for (var i = 0; i < count; i++) {
      final (a, b, c) = hash3(i, 12, 47, p.seed);
      final (pt, f) = project(a * 2 * math.pi);
      final alpha = ringA * (0.14 + 0.46 * c * c) * (0.5 + 0.5 * math.sin(t * (0.3 + c) + b * 6.283));
      if (alpha <= 0.02) continue;
      final r = (0.45 + 1.1 * c * c) * math.max(p.unit, 0.65) * f;
      motes[c > 0.62 ? 1 : 0].addOval(Rect.fromCircle(center: pt, radius: r));
    }
    canvas.drawPath(motes[0], Paint()..color = pal.dust.alpha(0.22 * ringA).color);
    canvas.drawPath(motes[1], Paint()..color = pal.lit.alpha(0.50 * ringA).color);
  }

  static void _drawForegroundDust(Canvas canvas, EffectLayout p, _Palette pal, double t, double detail, bool reduce) {
    if (detail <= 0.56 || reduce) return;
    final count = (14 * detail).floor();
    for (var i = 0; i < count; i++) {
      final (a, b, c) = hash3(i, 31, 13, p.seed);
      final x = (a * p.W + t * (2 + 3 * b) * math.max(p.unit, 0.5)).remainder(math.max(p.W, 1));
      final y = (b * p.H - t * (1.5 + 2.5 * c) * math.max(p.unit, 0.5)).remainder(math.max(p.H, 1));
      final pt = Offset(x < 0 ? x + p.W : x, y < 0 ? y + p.H : y);
      final r = math.max(1.2, (2.2 + 4.5 * c * c) * math.max(p.unit, 0.8));
      final col = pal.dust.mix(pal.lit, a > 0.5 ? 0.45 : 0.15);
      canvas.drawCircle(pt, r, Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(pt, r, [col.alpha(0.16 * c).color, col.alpha(0).color]));
    }
  }
}

class _Palette {
  factory _Palette(MacEnv env) {
    final h = env.colors.highlight;
    final mx = math.max(h.r, math.max(h.g, h.b)), mn = math.min(h.r, math.min(h.g, h.b)), d = mx - mn;
    var hh = 0.0;
    if (d > 0) {
      if (mx == h.r) {
        hh = (h.g - h.b) / d;
      } else if (mx == h.g) {
        hh = (h.b - h.r) / d + 2;
      } else {
        hh = (h.r - h.g) / d + 4;
      }
      hh /= 6;
      if (hh < 0) hh += 1;
    }
    final ss = mx == 0 ? 0.0 : d / mx;
    final star = ss < 0.1 ? const RGBA(1, 0.80, 0.55) : rgbaHsv(hh, ss.clamp(0.55, 0.85), 1);
    const white = RGBA(1, 1, 1);
    return _Palette._(
      sun: star,
      sunCore: star.mix(white, 0.82),
      sunLimb: rgbaHsv(ss < 0.1 ? 0.06 : hh, math.min(1, ss.clamp(0.55, 0.85) * 1.12), 0.76),
      corona: star.mix(white, 0.22),
      bloom: star.mix(white, 0.35),
      ring: env.colors.text.mix(star, 0.28),
      lit: env.colors.text,
      unlit: env.colors.secondary,
      accent: env.colors.highlight.mix(const RGBA(0.75, 0.88, 1), 0.35),
      dust: (env.album?.light ?? env.colors.highlight).mix(star, 0.35),
      hue: ss < 0.1 ? 0.09 : hh,
      sat: ss,
    );
  }
  const _Palette._(
      {required this.sun,
      required this.sunCore,
      required this.sunLimb,
      required this.corona,
      required this.bloom,
      required this.ring,
      required this.lit,
      required this.unlit,
      required this.accent,
      required this.dust,
      required this.hue,
      required this.sat});
  final RGBA sun, sunCore, sunLimb, corona, bloom, ring, lit, unlit, accent, dust;
  final double hue, sat;
}
