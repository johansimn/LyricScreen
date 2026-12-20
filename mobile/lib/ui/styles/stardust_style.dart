import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../color_utils.dart';
import 'effect_stage.dart';
import 'fx_kit.dart';
import 'mac_kit.dart';

/// Stardust, ported from StardustFX.swift: words condense out of a living cosmic dust field. Nebula
/// clouds, parallax stars and bokeh sit behind; every grain is born in a loose orbit round its word,
/// spirals in, locks onto a glyph sample, shimmers as the voice crosses it, and is blown out by a
/// spiral breeze when the line ends.
class StardustStage extends StatelessWidget {
  const StardustStage({super.key, required this.args});
  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) => MacStyleStage<EffectLayout>(style: const StardustStyle(), args: args);
}

class StardustStyle extends FxStyle {
  const StardustStyle();

  @override
  String get id => 'stardust';

  @override
  List<EffectSpan> spans(List<ELine> lines) {
    final end = lines.isEmpty ? 0.0 : lines.last.end;
    return [
      for (final l in lines) EffectSpan(l.start - enter - 0.02, l.end + 2.0, 120),
      // The dust field keeps breathing between lines, at a lower rate.
      if (end > 0) EffectSpan(0, end + 2, 60),
    ];
  }

  @override
  FxOptions get options => const FxOptions(baseSize: 74, wrap: 0.76, lineSpacing: 1.24, weight: FontWeight.w800);

  static const dotPitch = 0.044;
  static const enter = 1.4, push = 0.85, blowTime = 1.25, blowSpread = 0.45;
  static const levels = 16, temps = 3, depths = 3;

  static double dissolveStart(ELine l) => math.min(l.end, math.max(l.lastWordEnd - 0.1, l.end - 0.4));

  @override
  void paint(Canvas canvas, Size size, EffectLayout p, double t, MacEnv env) {
    final fs = p.fontSize, u = p.unit;
    final motion = env.reduceMotion ? 0.28 : 1.0;
    final pitch = dotPitch * fs;
    final cy = p.centreY();
    final shutter = 1.0 / 60 * motion;
    const white = RGBA(1, 1, 1);
    const warm = RGBA(1.0, 0.83, 0.64), cool = RGBA(0.70, 0.83, 1.0);
    final text = RGBA(env.colors.text.r, env.colors.text.g, env.colors.text.b);
    final flare = env.colors.highlight.saturated(0.35, value: 1);
    final unlitCol = [text.mix(cool, 0.22), text, text.mix(warm, 0.2)];
    final litCol = [flare.mix(white, 0.55).mix(cool, 0.12), flare.mix(white, 0.5), flare.mix(white, 0.42).mix(warm, 0.14)];
    final haloCol = flare;
    final album = env.album;
    final bokehBase = album != null ? album.light.mix(flare, 0.5) : flare.mix(white, 0.35);
    final nebulaA = album != null ? album.light.mix(flare, 0.35) : flare.mix(cool, 0.35);
    final nebulaB = album != null ? album.surface.mix(flare, 0.28) : flare.mix(warm, 0.25);

    final last = p.line(t, lead: enter);
    if (last < 0) return;
    final stage = <ELine>[];
    var sceneVis = 0.0;
    for (var j = math.max(0, last - 4); j <= last; j++) {
      final l = p.lines[j];
      final ds = dissolveStart(l);
      if (t < l.start - enter || t >= ds + blowSpread + blowTime + 0.05) continue;
      stage.add(l);
      sceneVis = math.max(sceneVis, smoothstep(l.start - enter, l.start - enter + 1.0, t) * (1 - smoothstep(ds, ds + 1.7, t)));
    }
    if (stage.isEmpty) return;

    // Nebula clouds.
    if (sceneVis > 0.01) {
      for (var i = 0; i < 4; i++) {
        final (a, b, c) = hash3(i, 701, 4, p.seed);
        final (d, e, _) = hash3(i, 702, 4, p.seed);
        final R = (p.W * (0.22 + 0.22 * c) + p.H * 0.1) * (env.fullScreen ? 1.15 : 1);
        final drift = t * (0.008 + 0.012 * d) * motion;
        final x = p.W * (0.12 + 0.76 * a) + math.sin(drift + e * 9) * p.W * 0.06;
        final y = cy + (b - 0.5) * p.H * 0.55 + math.cos(drift * 0.8 + c * 7) * p.H * 0.04;
        final tint = i.isEven ? nebulaA : nebulaB;
        final alpha = (0.045 + 0.045 * e) * sceneVis * (env.lowPower ? 0.7 : 1);
        final ctr = Offset(x, y);
        canvas.drawCircle(
            ctr,
            R,
            Paint()
              ..blendMode = BlendMode.plus
              ..shader = ui.Gradient.radial(ctr, R, [
                tint.alpha(alpha * 0.9).color,
                tint.alpha(alpha * 0.55).color,
                tint.alpha(alpha * 0.18).color,
                tint.alpha(0).color,
              ], const [0, 0.35, 0.72, 1]));
      }
    }

    // Parallax stars and shooting stars.
    if (sceneVis > 0.01) {
      final starCount = env.lowPower ? 90 : 220;
      final stars = List.generate(depths * 4, (_) => Path());
      for (var i = 0; i < starCount; i++) {
        final (a, b, c) = hash3(i, 811, 5, p.seed);
        final (d, e, g) = hash3(i, 812, 5, p.seed);
        final depth = math.min(depths - 1, (e * depths).floor());
        final speed = (0.8 + 2.8 * d) * motion;
        final span = p.W + 40;
        final x = (a * span + t * speed * u) % span - 20;
        final y = cy + (b - 0.5) * p.H * 1.05 + math.sin(t * (0.12 + 0.2 * c) * motion + g * 18) * (2 + 4 * depth) * u;
        final twinkle = 0.55 + 0.45 * math.sin(t * (0.9 + 2.1 * d) * motion + c * 37);
        final alpha = (0.12 + 0.38 * c) * twinkle * sceneVis * (0.55 + 0.15 * depth);
        final r = (0.35 + 1.1 * c * c) * u * (0.65 + 0.25 * depth);
        final lv = math.min(3, (alpha * 4).floor());
        if (alpha > 0.02) stars[depth * 4 + lv].addOval(Rect.fromCircle(center: Offset(x, y), radius: r));
      }
      for (var depth = 0; depth < depths; depth++) {
        for (var lv = 1; lv < 4; lv++) {
          canvas.drawPath(
              stars[depth * 4 + lv],
              Paint()
                ..blendMode = BlendMode.plus
                ..color = white.mix(cool, 0.18).alpha(lv / 4 * 0.55).color);
        }
      }
      for (var i = 0; i < 2; i++) {
        final (a, b, c) = hash3(i, 821, 2, p.seed);
        final phase = (t * (0.045 + 0.025 * a) + b * 0.73 + i * 0.41) % 1;
        if (phase >= 0.11) continue;
        final k = phase / 0.11;
        final x0 = p.W * (0.08 + 0.84 * c), y0 = cy - p.H * (0.18 + 0.25 * a);
        final dx = p.W * 0.22, dy = p.H * 0.1;
        final head = Offset(x0 + dx * k, y0 + dy * k);
        final tail = Offset(head.dx - dx * 0.22, head.dy - dy * 0.22);
        canvas.drawLine(
            tail,
            head,
            macStroke(const Color(0xFFFFFFFF), 1.1 * u)
              ..blendMode = BlendMode.plus
              ..shader = ui.Gradient.linear(tail, head, [white.alpha(0).color, white.alpha(0.55 * sceneVis).color]));
      }
    }

    // Bokeh: flat discs with a brighter rim.
    if (sceneVis > 0.01) {
      final count = env.lowPower ? 7 : 14;
      for (var i = 0; i < count; i++) {
        final (a, b, c) = hash3(i, 911, 3, p.seed);
        final (d, e, _) = hash3(i, 912, 3, p.seed);
        final R = (7 + 34 * c * c) * u * (env.fullScreen ? 1.25 : 1);
        final span = p.W + 4 * R;
        final x = (a * span + t * (1.8 + 5.5 * d) * u * motion) % span - 2 * R;
        final y = cy + (b - 0.5) * math.min(p.H * 0.95, fs * 10) + math.sin(t * 0.21 * motion + e * 12) * 10 * u;
        final tint = e < 0.33 ? bokehBase.mix(cool, 0.35) : (e > 0.7 ? bokehBase.mix(warm, 0.35) : bokehBase);
        final a0 = (0.04 + 0.07 * b * (1 - c)) * sceneVis;
        final ctr = Offset(x, y);
        canvas.drawCircle(
            ctr,
            R,
            Paint()
              ..shader = ui.Gradient.radial(ctr, R, [
                tint.alpha(a0 * 0.58).color,
                tint.alpha(a0 * 0.72).color,
                tint.alpha(a0).color,
                tint.alpha(0).color,
              ], const [0, 0.76, 0.93, 1]));
      }
    }

    // Grains.
    final unlit = List.generate(temps * levels, (_) => Path());
    final lit = List.generate(temps * levels, (_) => Path());
    final bloom = List.generate(8, (_) => Path());
    final bodyLit = <(FxLetter, Offset, int)>[];
    final bodyHot = <(FxLetter, Offset, int)>[];
    final haze = <(EWord, Offset)>[];
    var hazeAlpha = 0.0;
    final glints = <(Offset, double, double)>[];
    final wells = <(Offset, double, double)>[];
    int level(double a) => math.min(levels - 1, (a * (levels - 1) + 0.5).floor());
    final unlitDepthK = [for (var i = 0; i < depths; i++) 0.68 + 0.16 * i];
    final litDepthK = [for (var i = 0; i < depths; i++) 0.82 + 0.14 * i];

    void grain(Path path, Offset p1, Offset p0, double r) {
      final dx = p1.dx - p0.dx, dy = p1.dy - p0.dy;
      final len = math.sqrt(dx * dx + dy * dy);
      if (len < r * 0.9) {
        if (r < 0.85) {
          final s = r * 1.77;
          path.addRect(Rect.fromCenter(center: p1, width: s, height: s));
        } else {
          final q = r * 0.4142;
          path
            ..moveTo(p1.dx + r, p1.dy - q)
            ..lineTo(p1.dx + r, p1.dy + q)
            ..lineTo(p1.dx + q, p1.dy + r)
            ..lineTo(p1.dx - q, p1.dy + r)
            ..lineTo(p1.dx - r, p1.dy + q)
            ..lineTo(p1.dx - r, p1.dy - q)
            ..lineTo(p1.dx - q, p1.dy - r)
            ..lineTo(p1.dx + q, p1.dy - r)
            ..close();
        }
        return;
      }
      final ux = dx / len, uy = dy / len, nx = -uy * r, ny = ux * r;
      final mx = (p0.dx + p1.dx) / 2, my = (p0.dy + p1.dy) / 2;
      path
        ..moveTo(p0.dx - ux * r * 0.5, p0.dy - uy * r * 0.5)
        ..lineTo(mx + nx * 0.6, my + ny * 0.6)
        ..lineTo(p1.dx + nx, p1.dy + ny)
        ..lineTo(p1.dx + ux * r, p1.dy + uy * r)
        ..lineTo(p1.dx - nx, p1.dy - ny)
        ..lineTo(mx - nx * 0.6, my - ny * 0.6)
        ..close();
    }

    for (final l in stage) {
      final li = l.index;
      var lift = 0.0;
      if (li + 1 < p.lines.length) {
        for (var j = li + 1; j <= math.min(li + 4, p.lines.length - 1); j++) {
          final nl = p.lines[j];
          final d = (p.lines[j - 1].rows + nl.rows) / 2 * p.lineHeight;
          lift += d * Ease.inOutCubic(clamp01((t - (nl.start - push - 0.05)) / push));
        }
      }
      final ds = dissolveStart(l);
      final appear = smoothstep(l.start - enter, l.start - enter + 0.7, t);

      for (var wi = 0; wi < l.words.length; wi++) {
        final w = l.words[wi];
        final points = GlyphSampler.points(w.text, p.font, w.width, p.ascent, p.descent, pitch);
        if (points == null || points.isEmpty) continue;
        final base = p.origin(l, w, p.W / 2, cy);
        final ox = base.dx, oy = base.dy - lift;
        final dur = math.max(w.end - w.start, 0.1);
        final formEnd = math.min(w.start - 0.04, l.start + 0.1 + 0.14 * wi);
        final lead = 0.3 * fs;
        final span = math.max(w.width - lead, 1.0);
        wells.add((Offset(ox + w.width / 2, oy), w.width, appear));

        final fWord = Ease.inOutCubic(clamp01((t - (formEnd - 0.42)) / 0.42));
        final blWord = smoothstep(ds + blowSpread * 0.45, ds + blowSpread * 0.45 + blowTime * 0.52, t);
        final hz = fWord * (1 - blWord);
        if (hz > 0.01) {
          hazeAlpha = math.max(hazeAlpha, hz);
          haze.add((w, Offset(ox, oy)));
          for (final letter in w.letters) {
            final tr = w.start + dur * clamp01((letter.x0 + 0.25 * (letter.x1 - letter.x0) - lead) / span);
            final L = Attack.light(t - tr, tau: 0.03) * hz;
            if (L > 0.01) bodyLit.add((letter, Offset(ox, oy), math.min(7, (L * 7 + 0.5).floor())));
            final hot = L * math.exp(-math.max(t - tr, 0) / 0.3);
            if (hot > 0.06) bodyHot.add((letter, Offset(ox, oy), math.min(7, (hot * 7 + 0.5).floor())));
          }
        }

        final satellites = env.lowPower ? 1 : 2;
        for (var i = 0; i < points.length; i++) {
          final pt = points[i];
          for (var s = 0; s <= satellites; s++) {
            final salt = s * 0x9E3779B97F4A7C15;
            final (a, b, c) = hash3(li, wi, i + s * 7919, p.seed + salt);
            final (d, e, g) = hash3(li, wi, i + s * 7919, (p.seed ^ 0x5D5DA3A3) + salt);
            final orbit = s == 0 ? 0.0 : pitch * (0.24 + 0.38 * d);
            final orbitAngle = a * 2 * math.pi + t * (0.25 + 0.35 * b) * motion;
            final hx = pt.dx + math.cos(orbitAngle) * orbit + (d - 0.5) * pitch * 0.55;
            final hy = pt.dy + math.sin(orbitAngle) * orbit * 0.8 + (e - 0.5) * pitch * 0.55;
            final sz = math.min(math.pow(1 - g * 0.995, -0.42).toDouble(), 3.0) * (s == 0 ? 1 : 0.62);
            final mag = math.min((sz - 1) / 1.4, 1.0);
            final tb = c < 0.3 ? 0 : (c > 0.72 ? 2 : 1);
            final ang = a * 2 * math.pi;
            final g0 = formEnd - 0.78 + 0.32 * c;
            final blow0 = ds + blowSpread * a;
            final depth = (1.2 + 3.2 * e) * u;
            final depthBucket = math.min(depths - 1, (e * depths).floor());

            (Offset, double, double) place(double tt) {
              final f = Ease.inOutCubic(clamp01((tt - g0) / 0.46));
              final swirl = (1 - f) * (1.1 + 1.8 * b) + tt * 0.12 * motion;
              final looseR = (1 - f) * (0.55 + 1.9 * b);
              final wx = math.cos(ang + swirl) * fs * looseR * 1.35;
              final wy = math.sin(ang + swirl) * fs * looseR * 0.62 + fs * 0.35 * (1 - f);
              final bl = smoothstep(blow0, blow0 + blowTime, tt);
              final b2 = bl * bl;
              final blowAng = ang + bl * (2.4 + 1.8 * c);
              final blowR = b2 * fs * (1.4 + 2.8 * b) * motion;
              final curl = math.sin(bl * 3.4 + a * 11) * fs * 0.28 * bl;
              final x = ox + hx + wx + math.cos(blowAng) * blowR + curl * 0.4;
              final y = oy + hy + wy + math.sin(blowAng) * blowR * 0.62 - b2 * fs * (0.6 + 1.8 * c) * motion + curl;
              return (Offset(x, y), f, bl);
            }

            final settled = t >= g0 + 0.46 && t <= blow0;
            final (p1, f, bl) = settled ? (Offset(ox + hx, oy + hy), 1.0, 0.0) : place(t);
            if (bl >= 1) continue;
            final thin = s < 2 ? 1.0 : smoothstep(0.2, 0.8, f) * (1 - smoothstep(0.2, 0.55, bl));
            final vis = appear * (1 - bl) * (1 - bl) * (0.28 + 0.72 * smoothstep(-0.3, 0.4, f)) * thin;
            if (vis <= 0.01) continue;
            final p0 = settled && t - shutter >= g0 + 0.46 ? p1 : place(t - shutter).$1;
            final tr = w.start + dur * clamp01((hx - lead) / span);
            final L = Attack.light(t - tr, tau: 0.03);
            final heat = L * math.exp(-math.max(t - tr, 0) / 0.3);
            final shimmer = 0.86 + 0.14 * math.sin(t * (1.5 + 2.4 * b) * motion + a * 40 + (hx + hy) * 0.018);
            final coc = math.min(depth * ((1 - f) + bl * 1.4), 3.2 * u);
            final r0 = 0.62 * u * sz * (0.72 + 0.22 * depthBucket) * (1 + 0.35 * heat);
            final r = math.sqrt(r0 * r0 + coc * coc);
            final focus = (r0 * r0 + 0.25) / (r * r + 0.25);
            final dim = 0.22 + 0.78 * focus;
            if (L < 0.985) {
              final aU = (0.40 + 0.46 * mag) * vis * dim * shimmer * (1 - L);
              if (aU > 0.02) grain(unlit[tb * levels + level(aU * unlitDepthK[depthBucket])], p1, p0, r);
            }
            if (L > 0.015) {
              final aL = math.min(1.0, 0.88 + 0.24 * mag + 0.35 * heat) * vis * dim * L * shimmer;
              if (aL > 0.02) grain(lit[tb * levels + level(math.min(1.0, aL * litDepthK[depthBucket]))], p1, p0, r);
              final bAmt = bl < 0.12 && s == 0 ? math.min(1.0, 1.7 * L * (0.28 + 0.38 * mag + 0.7 * heat) * vis * focus) : 0.0;
              if (bAmt > 0.06) grain(bloom[math.min(7, (bAmt * 7 + 0.5).floor())], p1, p0, r * 2.0);
              if (d < 0.035 && sz > 1.2 && glints.length < 36) {
                final tw = math.pow(math.max(0.0, math.sin(t * (0.8 + 1.3 * e) * motion + a * 50)), 40).toDouble();
                final gi = (heat * 1.15 + L * tw * 0.7) * vis * focus;
                if (gi > 0.05) glints.add((p1, gi, sz));
              }
            }
          }
        }
      }
    }

    // Composite: a dark velvet veil behind the words, then the halo pool.
    for (final (c, width, vis) in wells) {
      if (vis <= 0.02) continue;
      final rx = math.max(width * 0.95, fs * 2.2), ry = fs * 1.45;
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.scale(rx, ry);
      canvas.drawCircle(
          Offset.zero,
          1,
          Paint()
            ..shader = ui.Gradient.radial(Offset.zero, 1, [
              RGBA(0.01, 0.015, 0.03, 0.34 * vis).color,
              RGBA(0.01, 0.015, 0.03, 0.14 * vis).color,
              const RGBA(0.01, 0.015, 0.03, 0).color,
            ], const [0, 0.45, 1]));
      canvas.restore();
    }
    for (final (c, width, vis) in wells) {
      if (vis <= 0.02) continue;
      final R = math.max(width * 0.7, fs * 2.2);
      canvas.drawCircle(
          c,
          R,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.radial(c, R, [haloCol.alpha(0.055 * vis).color, haloCol.alpha(0.028 * vis).color, haloCol.alpha(0).color], const [0, 0.55, 1]));
    }

    Rect? bloomClip;
    if (wells.isNotEmpty) {
      var r = Rect.fromLTWH(wells.first.$1.dx - wells.first.$2 / 2, wells.first.$1.dy, wells.first.$2, 0);
      for (final (c, width, _) in wells) {
        r = r.expandToInclude(Rect.fromLTWH(c.dx - width / 2, c.dy, width, 0));
      }
      bloomClip = r.inflate(fs * 1.6);
    }
    final anyLit = bloom.any((x) => x.getBounds() != Rect.zero) || bodyLit.isNotEmpty;
    // Both blooms are GraphicsContext.drawLayer layers whose own context is plusLighter: what is
    // drawn inside adds up, but the layer itself is composited normally (source-over) through
    // the clip. Over the lit letters that tints them toward the halo colour instead of adding
    // white, and around them it leaves the saturated highlight-coloured halo.
    void letterGlow(List<(FxLetter, Offset, int)> items, RGBA col, double k, double radius) {
      for (final (l, o, lv) in items) {
        final cc = col.alpha(k * lv / 7).color;
        final paint = Paint()
          ..color = cc
          ..blendMode = BlendMode.plus
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius);
        MacText.drawWith(canvas, l.text, p.font, paint, 'sd${radius.toStringAsFixed(1)}|${cc.toARGB32()}|plus', Offset(o.dx + l.x0, o.dy),
            anchor: MacAnchor.leading);
      }
    }

    if (anyLit && bloomClip != null) {
      canvas.save();
      canvas.clipRect(bloomClip);
      canvas.saveLayer(bloomClip, Paint());
      letterGlow(bodyLit, haloCol, 0.95, fs * 0.3);
      letterGlow(bodyHot, haloCol.mix(white, 0.2), 1.0, fs * 0.3);
      canvas.restore();
      canvas.restore();
    }
    if (hazeAlpha > 0.01) {
      final outline = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, fs * 0.05)
        ..strokeJoin = StrokeJoin.round
        ..color = Color.fromRGBO(0, 0, 0, 0.45 * hazeAlpha);
      final ok = 'sdo|${outline.color.toARGB32()}|${outline.strokeWidth.toStringAsFixed(2)}';
      for (final (w, o) in haze) {
        MacText.drawWith(canvas, w.text, p.font, outline, ok, o, anchor: MacAnchor.leading);
      }
      for (final (w, o) in haze) {
        p.drawWord(canvas, w.text, o, text.alpha(0.42 * hazeAlpha).color);
      }
    }
    for (final (l, o, lv) in bodyLit) {
      p.drawLetter(canvas, l, o, flare.mix(white, 0.52).alpha(0.68 * lv / 7 * hazeAlpha).color);
    }
    for (var k = 0; k < temps; k++) {
      for (var lv = 1; lv < levels; lv++) {
        canvas.drawPath(unlit[k * levels + lv], Paint()..color = unlitCol[k].alpha(lv / (levels - 1)).color);
      }
    }
    for (var k = 0; k < temps; k++) {
      for (var lv = 1; lv < levels; lv++) {
        canvas.drawPath(lit[k * levels + lv], Paint()..color = litCol[k].alpha(lv / (levels - 1)).color);
      }
    }
    if (anyLit && bloomClip != null) {
      // Tight bloom: the halo right around bright grains (a normally composited layer, as above).
      final sigma = math.max(1.0, fs * 0.05);
      canvas.save();
      canvas.clipRect(bloomClip);
      canvas.saveLayer(bloomClip, Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma));
      for (var i = 1; i < 8; i++) {
        canvas.drawPath(
            bloom[i],
            Paint()
              ..blendMode = BlendMode.plus
              ..color = haloCol.mix(white, 0.3).alpha(0.95 * i / 7).color);
      }
      canvas.restore();
      canvas.restore();
    }
    for (final (c, gi, s) in glints) {
      final k = math.min(gi, 1.3);
      final len = (5 + 16 * k) * u * (0.7 + 0.3 * s);
      final lh = len, lv = len * 0.78, q = math.max(0.35, 0.5 * u * s);
      final star = Path()
        ..moveTo(c.dx + lh, c.dy)
        ..lineTo(c.dx + q, c.dy + q)
        ..lineTo(c.dx, c.dy + lv)
        ..lineTo(c.dx - q, c.dy + q)
        ..lineTo(c.dx - lh, c.dy)
        ..lineTo(c.dx - q, c.dy - q)
        ..lineTo(c.dx, c.dy - lv)
        ..lineTo(c.dx + q, c.dy - q)
        ..close();
      final a = math.min(k, 1.0);
      canvas.drawPath(
          star,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.radial(c, lh, [
              white.alpha(a).color,
              litCol[1].alpha(a * 0.75).color,
              haloCol.alpha(a * 0.28).color,
              haloCol.alpha(0).color,
            ], const [0, 0.12, 0.45, 1]));
      final hr = len * 0.32;
      canvas.drawCircle(
          c,
          hr,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.radial(c, hr, [haloCol.alpha(0.3 * a).color, haloCol.alpha(0).color]));
    }
  }
}
