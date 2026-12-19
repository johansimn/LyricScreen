import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../color_utils.dart';
import 'fx_kit.dart';
import 'mac_kit.dart';

/// Rain, ported from RainFX.swift: a night window in the rain, the lyrics behind fogged glass. A
/// finger wipes the fog away in step with the voice; drops on the glass are small lenses that land,
/// sit, evaporate, or let go and run, swallowing drops and leaving clear trails that fog over again.
class RainStyle extends FxStyle {
  const RainStyle();

  @override
  String get id => 'rain';

  @override
  List<EffectSpan> spans(List<ELine> lines) => EffectTiming.standard(lines, enter: enter, wordAfter: 1.6, exit: exit);

  @override
  double? get ambient => 120;

  @override
  FxOptions get options => const FxOptions(baseSize: 54, wrap: 0.74, lineSpacing: 1.5);

  static const enter = 0.5, exit = 0.8;

  @override
  void paint(Canvas canvas, Size size, EffectLayout p, double t, MacEnv env) {
    final fs = p.fontSize, u = p.unit, W = p.W, H = p.H;
    final su = math.max(u, 0.3);
    final motion = env.reduceMotion ? 0.0 : 1.0;
    final colors = env.colors;
    final cy = p.centreY();
    const white = RGBA(1, 1, 1);
    final haze = env.album?.light.mix(white, 0.74) ?? const RGBA(0.92, 0.94, 1.0);
    final dropLight = white.mix(colors.highlight, 0.16);
    final stage = p.onStage(t, enter: enter, exit: exit);

    // ---- The lyric wipes ----
    final pad = fs * 0.32;
    final hh0 = (p.ascent + p.descent) * 0.56;
    final bands = <_Band>[];
    var lineLight = 0.0, lightWeight = 0.0, lightY = 0.0, lightW = 0.0;
    (Offset, double)? front;
    for (final s in stage) {
      final line = s.line;
      final dy = s.shift(p.lineHeight * 0.85);
      var lit = 0.0, total = 0.0;
      for (var r = 0; r < line.rows; r++) {
        final idx = [for (var i = 0; i < line.words.length; i++) if (line.words[i].row == r) i];
        if (idx.isEmpty) continue;
        final first = idx.first, last = idx.last;
        final y = p.rowY(line, r, cy) + dy;
        final left = W / 2 + line.words[first].x - pad;
        final right = W / 2 + line.words[last].x + line.words[last].width + pad * 0.6;
        double? f;
        var freshGlow = 0.0;
        for (var k = 0; k < idx.length; k++) {
          final w = line.words[idx[k]];
          total += w.width;
          final age = t - w.start;
          if (age <= 0) continue;
          lit += w.width * w.progress(t);
          freshGlow = math.max(freshGlow, Attack.light(age) * math.exp(-age / 0.9));
          final ox = W / 2 + w.x;
          final prevRight = k == 0 ? ox - pad * 0.35 : W / 2 + line.words[idx[k - 1]].x + line.words[idx[k - 1]].width;
          final L = math.min(fs * 0.62, w.width * 0.55);
          var e = prevRight + (ox + L - prevRight) * Attack.light(age, tau: 0.03) + (w.width - L) * w.progress(t);
          if (k == idx.length - 1) e += pad * 0.6 * w.progress(t);
          f = math.max(f ?? e, e);
        }
        if (f == null) continue;
        final firstAge = t - line.words[first].start;
        final b = _Band(line.index * 16 + r, y, left, f, right, hh0 * Attack.light(firstAge, tau: 0.03), s.presence, freshGlow, p.seed);
        bands.add(b);
        if (s.leave < 0.5) front = (Offset(f, y), b.fresh * s.presence);
      }
      if (total > 0 && s.presence > 0.01) {
        final share = lit / total;
        final l = s.presence * share;
        lineLight = math.max(lineLight, l);
        final w = l * l;
        if (w > 1e-6) {
          lightWeight += w;
          lightY += w * (p.rowY(line, 0, cy) + dy + (line.rows - 1) * p.lineHeight / 2);
          final maxX = line.words.isEmpty ? W * 0.3 : line.words.map((x) => x.x + x.width).reduce(math.max);
          lightW += w * math.max(maxX * 2 * share, fs);
        }
      }
    }
    final lightCentre = Offset(W / 2, lightWeight > 1e-6 ? lightY / lightWeight : cy);
    final lineWidth = lightWeight > 1e-6 ? lightW / lightWeight : W * 0.3;

    // ---- Drops ----
    final drops = _DropBatch();
    final trails = <(Path, double, double, double, double)>[];
    final rows = p.lines.map((l) => l.rows).fold<int>(1, math.max);
    final bandTop = cy - rows * p.lineHeight / 2 - fs * 0.45;
    final bandBottom = cy + rows * p.lineHeight / 2 + fs * 0.45;
    final bandHalfW = W * options.wrap / 2 + fs * 0.4;

    final runnerCount = math.min(math.max((W * H / 130000).floor(), 3), 11);
    final runners = <_Runner>[];
    for (var k = 0; k < runnerCount; k++) {
      final (a, b, c) = hash3(k, 0, 70, p.seed);
      final P = 15 + 7 * a;
      final shifted = t + c * P + 3;
      final n = (shifted / P).floorToDouble();
      final tc = shifted - n * P;
      final (h1, h2, h3) = hash3(k, n.toInt(), 71, p.seed);
      final (h4, h5, h6) = hash3(k, n.toInt(), 72, p.seed);
      var y0 = H * (0.03 + 0.5 * h1);
      final x0 = W * (0.03 + 0.94 * h2);
      if (y0 > bandTop - 12 * su && y0 < bandBottom && (x0 - W / 2).abs() < bandHalfW) y0 = math.max(bandTop - 14 * su * (1 + h3), 6 * su);
      final r0 = (5.2 + 3.6 * h3) * su;
      final hold = 0.8 + 3.0 * h4;
      final v = H * (0.12 + 0.16 * h5) * motion;
      final w1 = 2 * math.pi * (0.45 + 0.4 * h6), w2 = 2 * math.pi * (1.2 + 0.8 * b);
      final tau = math.max(tc - hold, 0.0);
      final dist = v * (tau - 0.62 * math.sin(w1 * tau) / w1 - 0.38 * math.sin(w2 * tau) / w2);
      final speed = v * (1 - 0.62 * math.cos(w1 * tau) - 0.38 * math.cos(w2 * tau)) / math.max(2 * v, 1e-6);
      final lambda = 60 * su, amp = r0 * 0.9;
      final sx = k * 13.7 + n * 3.1;
      final base = valueNoise(sx, p.seed + 991);
      double path(double y) => x0 + amp * 2 * (valueNoise((y - y0) / lambda + sx, p.seed + 991) - base);
      final y = y0 + dist;
      final r = r0 * (1 + 0.18 * math.min(dist / math.max(H, 1), 1)) * Ease.spring(tc, response: 0.22, damping: 0.55);
      final refog = smoothstep(hold + 2.5, P - 0.3, tc);
      runners.add(_Runner(path(y), y, y0, r, tau > 0 ? speed : 0, t - tc + hold, v, path, refog, tau > 0 && v > 0));
      if (tau > 0 && dist > 1 && refog < 1) {
        final tp = Path();
        final yEnd = math.min(y - r * 0.4, H + r);
        final step = math.max(4 * su, 2.0);
        var yy = y0;
        tp.moveTo(path(yy), yy);
        while (yy < yEnd) {
          yy = math.min(yy + step, yEnd);
          tp.lineTo(path(yy), yy);
        }
        trails.add((tp, r0 * 0.95, 1 - refog, y0, yEnd));
        var j = 0;
        var yy2 = y0 + r0 * 1.5;
        while (yy2 < yEnd - r * 1.2 && j < 60) {
          final (q1, q2, q3) = hash3(k * 997 + j, n.toInt(), 73, p.seed);
          final rr = (0.5 + 1.6 * q1 * q1) * su * (1 - refog * 0.6);
          if (q3 > 0.25) drops.add(_Lens(Offset(path(yy2) + (q2 - 0.5) * r0 * 0.9, yy2), rr, (q1, q2, q3)));
          yy2 += (6 + 18 * q2) * su;
          j++;
        }
      }
    }

    final settledCount = math.min(math.max((W * H / 6500).floor(), 18), 230);
    for (var j = 0; j < settledCount; j++) {
      final (a, b, c) = hash3(j, 0, 30, p.seed);
      final L = 14 + 22 * a;
      final shifted = t + b * L;
      final n = (shifted / L).floorToDouble();
      final tc = shifted - n * L;
      final (h1, h2, h3) = hash3(j, n.toInt(), 31, p.seed);
      final x = W * h1, y = H * h2;
      if (y > bandTop && y < bandBottom && (x - W / 2).abs() < bandHalfW) continue;
      final big = c > 0.9 ? 1.0 : 0.0;
      final r0 = (0.8 + 5.2 * h3 * h3 * h3 + 2.5 * big * h3) * su;
      final born = t - tc;
      var gone = false;
      for (final rn in runners) {
        if (rn.sliding && rn.y > y + r0 && rn.y0 < y) {
          final passAt = rn.start + (y - rn.y0) / math.max(rn.v, 1);
          if (passAt > born && (rn.path(y) - x).abs() < rn.r * 0.9 + r0) {
            gone = true;
            break;
          }
        }
      }
      if (gone) continue;
      final grow = env.reduceMotion ? smoothstep(0, 0.25, tc) : Ease.spring(tc, response: 0.2, damping: 0.5);
      final evap = 1 - smoothstep(L - 3, L, tc);
      final r = r0 * grow * (0.6 + 0.4 * evap) * math.sqrt(evap);
      if (r <= 0.25) continue;
      final (g1, g2, g3) = hash3(j, n.toInt(), 32, p.seed);
      drops.add(_Lens(Offset(x, y), r, (g1, g2, g3)));
      if (r0 > 3.2 * su) {
        for (var m = 0; m < 2; m++) {
          final (s1, s2, s3) = hash3(j * 7 + m, n.toInt(), 33, p.seed);
          final ang = s1 * 2 * math.pi, dd = r0 * (1.7 + 1.4 * s2);
          drops.add(_Lens(Offset(x + math.cos(ang) * dd, y + math.sin(ang) * dd), (0.5 + 0.9 * s3) * su * math.min(grow, 1.2) * evap, (s3, s1, s2)));
        }
      }
    }
    for (final rn in runners) {
      if (rn.r <= 0.3) continue;
      final s = rn.speed;
      drops.add(_Lens(Offset(rn.x, rn.y), rn.r, (0.3, 0.6, 0.5), top: 0.9 + 0.55 * s, bottom: 1.04 + 0.08 * s, taper: 0.12 + 0.4 * s));
    }
    for (final b in bands) {
      if (b.hh <= 1) continue;
      final step = math.max(fs * 0.085, 2.5);
      var i = 0;
      var x = b.left + step * 0.5;
      while (x < b.front - step * 0.3 && i < 400) {
        for (final side in const [-1.0, 1.0]) {
          final (q1, q2, q3) = hash3(b.key * 1000 + i, side > 0 ? 1 : 0, 40, p.seed);
          if (q3 <= 0.22) continue;
          final edge = b.edge(x, side);
          final rr = (0.55 + 1.9 * q1 * q1) * su * (0.75 + 0.25 * b.presence);
          final yy = edge + side * (rr * 0.6 + q2 * 2.4 * su);
          drops.add(_Lens(Offset(x + (q2 - 0.5) * step, yy), rr * b.presence, (q1, q2, q3)));
        }
        x += step;
        i++;
      }
    }
    drops.reflect(lightCentre, lineWidth, lineLight, su);

    // ---- 1. The fogged pane ----
    final full = Offset.zero & size;
    canvas.saveLayer(full, Paint());
    canvas.drawRect(full, Paint()..color = haze.alpha(0.05).color);
    canvas.drawRect(full, Paint()..shader = ui.Gradient.linear(Offset(0, H * 0.35), Offset(0, H), [haze.alpha(0).color, haze.alpha(0.045).color]));
    canvas.drawRect(
        full, Paint()..shader = macRadial(Offset(W / 2, H * 0.45), math.min(W, H) * 0.35, math.max(W, H) * 0.75, [haze.alpha(0).color, haze.alpha(0.04).color]));
    for (var k = 0; k < 3; k++) {
      final (a, b, c) = hash3(k, 0, 50, p.seed);
      final rr = math.max(W, H) * (0.18 + 0.2 * c);
      canvas.drawRect(full, Paint()..shader = ui.Gradient.radial(Offset(W * a, H * b), rr, [haze.alpha(0.03).color, haze.alpha(0).color]));
    }
    if (lineLight > 0.01) {
      canvas.save();
      canvas.translate(lightCentre.dx, lightCentre.dy);
      canvas.scale(1, 0.42);
      final rr = lineWidth * 0.75 + fs * 2;
      canvas.drawCircle(Offset.zero, rr,
          Paint()..shader = ui.Gradient.radial(Offset.zero, rr, [colors.highlight.alpha(0.09 * lineLight).color, colors.highlight.alpha(0).color]));
      canvas.restore();
    }
    if (front != null && front.$2 > 0.01) {
      final rr = fs * 2.4;
      canvas.drawCircle(front.$1, rr,
          Paint()..shader = ui.Gradient.radial(front.$1, rr, [colors.highlight.alpha(0.12 * front.$2).color, colors.highlight.alpha(0).color]));
    }
    final softBlur = math.max(fs * 0.075, 1.0);
    for (final s in stage) {
      final dy = s.shift(p.lineHeight * 0.85);
      final c = colors.text.alpha(0.42 * s.presence).color;
      final q = c.withValues(alpha: (c.a * 48).roundToDouble() / 48);
      if (q.a <= 0) continue;
      final paint = Paint()
        ..color = q
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, softBlur);
      for (final w in s.line.words) {
        final o = p.origin(s.line, w, W / 2, cy);
        MacText.drawWith(canvas, w.text, p.font, paint, 'fog${softBlur.toStringAsFixed(1)}|${q.toARGB32()}', Offset(o.dx, o.dy + dy),
            anchor: MacAnchor.leading);
      }
    }
    final beadCount = math.min(math.max((W * H / 1500).floor(), 60), 1000);
    final beads = Path(), sparks = Path();
    for (var i = 0; i < beadCount; i++) {
      final (a, b, c) = hash3(i, 13, 1, p.seed);
      final r = (0.45 + 1.15 * c * c) * su;
      final x = a * W, y = b * H;
      beads.addOval(Rect.fromCircle(center: Offset(x, y), radius: r));
      if (c > 0.45) sparks.addRect(Rect.fromLTWH(x - r * 0.35, y + r * 0.25, r * 0.7, r * 0.45));
    }
    canvas.drawPath(beads, Paint()..color = haze.alpha(0.07).color);
    canvas.drawPath(sparks, Paint()..color = white.alpha(0.2).color);
    // Wiped and run-through glass: the fog is gone there.
    final clearBlur = math.max(1.6 * su, 0.8);
    canvas.saveLayer(
        full,
        Paint()
          ..blendMode = BlendMode.dstOut
          ..imageFilter = ui.ImageFilter.blur(sigmaX: clearBlur, sigmaY: clearBlur));
    for (final b in bands) {
      if (b.hh <= 0.5) continue;
      canvas.drawPath(b.outline(), Paint()..color = Color.fromRGBO(255, 255, 255, 0.86 * b.presence));
      canvas.drawPath(b.streaks(fs), Paint()..color = Color.fromRGBO(255, 255, 255, 0.4 * b.presence));
    }
    for (final tr in trails) {
      canvas.drawPath(
          tr.$1,
          macStroke(const Color(0xFFFFFFFF), tr.$2, cap: StrokeCap.round, join: StrokeJoin.round)
            ..shader = ui.Gradient.linear(Offset(0, tr.$4), Offset(0, tr.$5),
                [Color.fromRGBO(255, 255, 255, 0.55 * tr.$3), Color.fromRGBO(255, 255, 255, 0.95 * tr.$3)]));
    }
    canvas.drawPath(drops.halos, Paint()..color = const Color.fromRGBO(255, 255, 255, 0.75));
    canvas.restore();
    canvas.restore();

    // ---- 2. The sung words through clear glass ----
    final feather = math.max(fs * 0.12, 2.0);
    for (final s in stage) {
      final dy = s.shift(p.lineHeight * 0.85);
      for (final b in bands) {
        if (b.key ~/ 16 != s.line.index) continue;
        final crisp = <(String, Offset)>[];
        final fresh = <(FxLetter, Offset, double)>[];
        for (final w in s.line.words) {
          if (w.row != b.key % 16 || t <= w.start) continue;
          var o = p.origin(s.line, w, W / 2, cy);
          o = Offset(o.dx, o.dy + dy);
          crisp.add((w.text, o));
          final L = math.min(fs * 0.62, w.width * 0.55), dur = math.max(w.end - w.start, 0.1);
          for (final letter in w.letters) {
            final tl = w.start + math.max(0, letter.mid - L) / math.max(w.width - L, 1) * dur;
            final age = t - tl;
            if (age <= 0 || age >= 2.5) continue;
            final a = Attack.light(age) * math.exp(-age / 0.55) * (1 - smoothstep(1.9, 2.5, age));
            if (a > 0.0002) fresh.add((letter, o, a));
          }
        }
        final masked = b.front < b.right + feather;
        final region = Rect.fromLTRB(b.left - fs, b.y - fs * 2, b.right + fs * 2, b.y + fs * 2);
        if (masked) canvas.saveLayer(region, Paint());
        for (final (text, o) in crisp) {
          p.drawWord(canvas, text, o, colors.text.alpha(s.presence).color);
        }
        for (final (l, o, a) in fresh) {
          p.drawLetter(canvas, l, o, _q(colors.highlight.alpha(0.85 * a * s.presence).color));
        }
        if (masked) {
          canvas.drawRect(
            region,
            Paint()
              ..blendMode = BlendMode.dstIn
              ..shader = ui.Gradient.linear(Offset(b.front - feather, 0), Offset(b.front + feather * 0.6, 0), const [Color(0xFFFFFFFF), Color(0x00FFFFFF)]),
          );
          canvas.restore();
        }
        for (final (l, o, a) in fresh) {
          final c = _q(colors.highlight.alpha(0.55 * a * s.presence).color);
          if (c.a <= 0) continue;
          final paint = Paint()
            ..color = c
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, fs * 0.22);
          MacText.drawWith(canvas, l.text, p.font, paint, 'rg|${c.toARGB32()}', Offset(o.dx + l.x0, o.dy), anchor: MacAnchor.leading);
        }
        final ridge = b.tip();
        canvas.drawPath(ridge, macStroke(white.alpha(0.32 * b.presence).color, math.max(1.1 * su, 0.6), cap: StrokeCap.round));
        canvas.drawPath(ridge.shift(Offset(-1.2 * su, 0)), macStroke(RGBA(0, 0, 0, 0.25 * b.presence).color, math.max(0.8 * su, 0.5), cap: StrokeCap.round));
      }
    }
    // ---- 3. Drops on the glass, in front of everything ----
    drops.render(canvas, dropLight, colors.highlight);
  }

  static Color _q(Color c) => c.withValues(alpha: (c.a * 64).roundToDouble() / 64);
}

class _Band {
  _Band(this.key, this.y, this.left, this.front, this.right, this.hh, this.presence, this.fresh, this.seed);
  final int key;
  final double y, left, front, right, hh, presence, fresh;
  final int seed;

  double edge(double x, double side) {
    final d = x - left;
    final drift = (valueNoise(d / (hh * 5) + key * 1.7, seed + 17) - 0.5) * hh * 0.38;
    final rough = (valueNoise(d / (hh * 0.7) + key * 3.1 + (side > 0 ? 40 : 0), seed + 29) - 0.5) * hh * 0.24 +
        (valueNoise(d / (hh * 0.22) + key * 7.7 + (side > 0 ? 90 : 0), seed + 31) - 0.5) * hh * 0.08;
    final press = 0.5 + 0.5 * smoothstep(0, hh * 3, d);
    return y + drift + side * (hh * press + rough);
  }

  Path outline() {
    final p = Path();
    final x1 = math.max(front, left + 0.5);
    final step = math.max(hh * 0.45, 2.0);
    p.moveTo(left, edge(left, -1));
    var x = left;
    while (x < x1) {
      x = math.min(x + step, x1);
      p.lineTo(x, edge(x, -1));
    }
    final top = edge(x1, -1), bottom = edge(x1, 1), mid = (top + bottom) / 2, rr = (bottom - top) / 2;
    p.cubicTo(x1 + rr * 0.5, top, x1 + rr * 0.9, mid - rr * 0.5, x1 + rr * 0.9, mid);
    p.cubicTo(x1 + rr * 0.9, mid + rr * 0.5, x1 + rr * 0.5, bottom, x1, bottom);
    while (x > left) {
      x = math.max(x - step, left);
      p.lineTo(x, edge(x, 1));
    }
    final lt = edge(left, -1), lb = edge(left, 1), lm = (lt + lb) / 2, lr = (lb - lt) / 2;
    p.cubicTo(left - lr * 0.45, lb, left - lr * 0.8, lm + lr * 0.5, left - lr * 0.8, lm);
    p.cubicTo(left - lr * 0.8, lm - lr * 0.5, left - lr * 0.45, lt, left, lt);
    p.close();
    return p;
  }

  Path streaks(double fs) {
    final p = Path();
    for (var j = 0; j < 10; j++) {
      final (a, b, c) = hash3(key, j, 45, seed);
      final side = j.isEven ? -1.0 : 1.0;
      final x0 = left + fs * (0.1 + 1.2 * a);
      final x1 = front - fs * (0.1 + 0.5 * b);
      if (x1 <= x0 + 2) continue;
      final off = hh * (0.35 + 0.7 * c) * side;
      final th = hh * (0.03 + 0.05 * b);
      p.addRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x0, y + off - th / 2, x1 - x0, th), Radius.circular(th / 2)));
    }
    return p;
  }

  Path tip() {
    final x1 = math.max(front, left + 0.5);
    final top = edge(x1, -1), bottom = edge(x1, 1), mid = (top + bottom) / 2, rr = (bottom - top) / 2;
    return Path()
      ..moveTo(x1 + rr * 0.15, top + rr * 0.12)
      ..cubicTo(x1 + rr * 0.6, top + rr * 0.1, x1 + rr * 0.95, mid - rr * 0.45, x1 + rr * 0.95, mid)
      ..cubicTo(x1 + rr * 0.95, mid + rr * 0.45, x1 + rr * 0.6, bottom - rr * 0.1, x1 + rr * 0.15, bottom - rr * 0.12);
  }
}

class _Runner {
  _Runner(this.x, this.y, this.y0, this.r, this.speed, this.start, this.v, this.path, this.refog, this.sliding);
  final double x, y, y0, r, speed, start, v;
  final double Function(double) path;
  final double refog;
  final bool sliding;
}

class _Lens {
  _Lens(this.c, this.r, this.seed, {this.top = 0.9, this.bottom = 1.05, this.taper = 0.08});
  final Offset c;
  final double r;
  final (double, double, double) seed;
  final double top, bottom, taper;

  Offset point(double th, [double k = 1, double inset = 0]) {
    final s = math.sin(th), co = math.cos(th);
    final wobble = 1 + 0.06 * (seed.$1 - 0.5) * math.cos(2 * th + seed.$2 * 6.28) + 0.05 * (seed.$3 - 0.5) * math.cos(3 * th + seed.$1 * 6.28);
    final rr = math.max(r * k * wobble - inset, 0.0);
    final sy = s < 0 ? top : bottom;
    final wx = s < 0 ? 1 - taper * s * s : 1.0;
    return Offset(c.dx + rr * co * wx, c.dy + rr * s * sy);
  }
}

class _DropBatch {
  final body = Path(),
      ring = Path()..fillType = PathFillType.evenOdd,
      lower = Path(),
      crescent = Path(),
      core = Path(),
      glint = Path(),
      halos = Path(),
      small = Path(),
      smallLight = Path(),
      image = Path();
  final lenses = <_Lens>[];

  void add(_Lens d) {
    final r = d.r;
    if (r <= 0.2) return;
    halos.addOval(Rect.fromLTWH(d.c.dx - r * 1.45, d.c.dy - r * 1.35, r * 2.9, r * 2.75));
    if (r < 2.2) {
      small.addOval(Rect.fromLTWH(d.c.dx - r, d.c.dy - r * 0.95, r * 2, r * 2));
      smallLight.addOval(Rect.fromLTWH(d.c.dx - r * 0.45, d.c.dy + r * 0.25, r * 0.9, r * 0.5));
      return;
    }
    lenses.add(d);
    final n = r > 7 ? 20 : 14;
    _closed(body, n, (th) => d.point(th));
    _closed(ring, n, (th) => d.point(th));
    _closed(ring, n, (th) => d.point(th, 1, math.max(r * 0.09, 0.7)));
    lower.addOval(Rect.fromLTWH(d.c.dx - r * 0.62, d.c.dy + r * 0.02, r * 1.24, r * 0.78 * d.bottom));
    _crescent(crescent, d, 0.26, 0.92);
    _crescent(core, d, 0.11, 0.62);
    final g = d.point(-2.2, 0.52);
    glint.addOval(Rect.fromLTWH(g.dx - r * 0.15, g.dy - r * 0.09, r * 0.3, r * 0.19));
    if (r > 6) {
      final g2 = d.point(0.55, 0.55);
      glint.addOval(Rect.fromLTWH(g2.dx - r * 0.05, g2.dy - r * 0.04, r * 0.1, r * 0.08));
    }
  }

  void reflect(Offset centre, double width, double amount, double unit) {
    if (amount <= 0.01) return;
    for (final d in lenses) {
      if (d.r <= 3.2) continue;
      final dx = centre.dx - d.c.dx, dy = centre.dy - d.c.dy;
      final dist = math.sqrt(dx * dx + dy * dy);
      final k = 1 / (dist + 240 * unit);
      final ox = -dx * k * d.r * 0.7, oy = -dy * k * d.r * 1.1;
      final len = math.min(d.r * 1.0, d.r * 1.5 * width / (dist + width + 1)) * amount;
      final th = math.max(d.r * 0.07, 0.6);
      final x = d.c.dx + ox, y = d.c.dy + oy + d.r * 0.1;
      image.addRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x - len / 2, y - th / 2, len, th), Radius.circular(th / 2)));
    }
  }

  void render(Canvas canvas, RGBA light, RGBA highlight) {
    canvas.drawPath(small, Paint()..color = const Color.fromRGBO(0, 0, 0, 0.2));
    canvas.drawPath(smallLight, Paint()..color = light.alpha(0.42).color);
    canvas.drawPath(body, Paint()..color = const Color.fromRGBO(0, 0, 0, 0.24));
    canvas.drawPath(lower, Paint()..color = light.alpha(0.07).color);
    canvas.drawPath(ring, Paint()..color = const Color.fromRGBO(0, 0, 0, 0.38));
    canvas.drawPath(crescent, Paint()..color = light.alpha(0.34).color);
    canvas.drawPath(core, Paint()..color = light.alpha(0.72).color);
    canvas.drawPath(image, Paint()..color = highlight.mix(const RGBA(1, 1, 1), 0.35).alpha(0.8).color);
    canvas.drawPath(glint, Paint()..color = const Color.fromRGBO(255, 255, 255, 0.95));
  }

  static void _crescent(Path p, _Lens d, double thick, double span) {
    const n = 10;
    final a0 = math.pi / 2 - span * math.pi / 2, a1 = math.pi / 2 + span * math.pi / 2;
    final pts = <Offset>[];
    for (var i = 0; i <= n; i++) {
      pts.add(d.point(a0 + (a1 - a0) * i / n, 0.97));
    }
    for (var i = n; i >= 0; i--) {
      final f = math.sin(i / n * math.pi);
      pts.add(d.point(a0 + (a1 - a0) * i / n, 0.97, d.r * thick * f * f));
    }
    p.moveTo(pts[0].dx, pts[0].dy);
    for (var i = 1; i < pts.length - 1; i++) {
      final m = Offset((pts[i].dx + pts[i + 1].dx) / 2, (pts[i].dy + pts[i + 1].dy) / 2);
      p.quadraticBezierTo(pts[i].dx, pts[i].dy, m.dx, m.dy);
    }
    p.lineTo(pts.last.dx, pts.last.dy);
    p.close();
  }

  static void _closed(Path p, int n, Offset Function(double) f) {
    final pts = [for (var i = 0; i < n; i++) f(i / n * 2 * math.pi)];
    Offset mid(Offset a, Offset b) => Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
    final m0 = mid(pts[n - 1], pts[0]);
    p.moveTo(m0.dx, m0.dy);
    for (var i = 0; i < n; i++) {
      final m = mid(pts[i], pts[(i + 1) % n]);
      p.quadraticBezierTo(pts[i].dx, pts[i].dy, m.dx, m.dy);
    }
    p.close();
  }
}
