// ignore_for_file: library_private_types_in_public_api
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../color_utils.dart';
import 'mac_kit.dart';

/// Ship, ported from ShipStyle.swift: the whole song is set as a wall of text on a plane in 3D.
/// Each word flies in from the camera and lands in its slot as it is sung; the camera glides row
/// to row and the wall drifts. Each word is drawn with the affine that best matches the plane's
/// projection at its centre (the Jacobian), so text stays sharp at every scale.
class ShipStyle extends MacStyle<ShipPrepared> {
  const ShipStyle();

  @override
  String get id => 'ship';

  static const flight = 0.34;
  static const approachDepth = 340.0;
  static const focal = 1250.0;
  static const restMin = 3.0;
  static const fadeOutDuration = 1.6;

  @override
  ShipPrepared prepare(MacTimeline tl, MacEnv env) {
    final fit = math.min(math.min(env.W / 1100, env.H / 560), env.maxContentScale);
    final size = math.max(9.0, (50 * env.sizeScale * fit).roundToDouble());
    final unit = size / 48;
    final font = MacFont.lyric(env.font, size);
    final lineH = size * 1.16;
    final wallW = math.min(env.W * 0.78, size * 24);
    final space = MacText.measure(' ', font).width;
    final words = <ShipWord>[];
    final rowFirst = <int>[];
    final rowV = <double>[];
    final rng = SeededRandom(env.seed, 7);
    final launches = [for (final l in tl.lines) l.words.isEmpty ? double.infinity : l.words.first.start - flight];
    final nextLaunch = List<double>.filled(tl.lines.length, double.infinity);
    for (var li = tl.lines.length - 2; li >= 0; li--) {
      nextLaunch[li] = math.min(launches[li + 1], nextLaunch[li + 1]);
    }
    for (var li = 0; li < tl.lines.length; li++) {
      final line = tl.lines[li];
      var x = 0.0;
      rowFirst.add(words.length);
      rowV.add(rowV.length * lineH);
      for (final w in line.words) {
        final ww = MacText.measure(w.text, font).width;
        if (x > 0 && x + ww > wallW) {
          x = 0;
          rowFirst.add(words.length);
          rowV.add(rowV.length * lineH);
        }
        words.add(ShipWord(
          text: w.text,
          line: li,
          start: w.start,
          end: w.end,
          recede: nextLaunch[li].isFinite ? math.max(line.end, nextLaunch[li]) + 0.2 : 1e9,
          u: x + ww / 2 - wallW / 2,
          v: rowV.last,
          width: ww,
          side: rng.range(0.4, 1),
        ));
        x += ww + space;
      }
    }
    rowFirst.add(words.length);
    final times = [for (final w in words) w.start - 0.45];
    final focusU = SettledSteps(
        times: times, values: [for (final w in words) w.u * 0.5], initial: words.isEmpty ? 0 : words.first.u * 0.5, duration: 0.9);
    final focusV = SettledSteps(times: times, values: [for (final w in words) w.v], initial: words.isEmpty ? 0 : words.first.v, duration: 0.8);
    final rests = <ShipRest>[];
    if (words.isNotEmpty) rests.add(ShipRest(0, words.first.start - flight, 0));
    for (var k = 1; k < words.length; k++) {
      if (words[k].start - words[k - 1].end >= restMin) rests.add(ShipRest(words[k - 1].end + 1.0, words[k].start - flight, k));
    }
    final lastEnd = words.fold<double>(0, (m, w) => math.max(m, w.end));
    var fadeOut = lastEnd + 2.5, fadeLength = fadeOutDuration;
    if (tl.duration > lastEnd) {
      fadeOut = math.max(math.min(fadeOut, tl.duration - fadeLength), lastEnd);
      fadeLength = math.min(fadeLength, math.max(tl.duration - fadeOut, 0.3));
    }
    // Reduce motion: everything that still changes without the drift, for demand().
    final calm = <(double, double)>[];
    for (final w in words) {
      calm.add((w.start - 0.45, w.start + 0.6)); // focus pan, flight, fade-in, landing
      calm.add((w.end, w.end + 0.9)); // afterglow
      calm.add((w.recede, w.recede + 1.4)); // recede to secondary
    }
    for (final l in tl.lines) {
      calm.add((l.start - 0.45, l.start + 0.75)); // dolly bump
    }
    for (final r in rests) {
      calm.add((r.from, r.from + 0.5));
      calm.add((r.to - 0.35, r.to));
    }
    calm.add((fadeOut, fadeOut + fadeLength));
    calm.sort((a, b) => a.$1.compareTo(b.$1));
    return ShipPrepared(
      words: words,
      rowFirstWord: rowFirst,
      rowV: rowV,
      font: font,
      fontSize: size,
      unit: unit,
      focusU: focusU,
      focusV: focusV,
      lineChanges: [for (final l in tl.lines) l.start],
      flightStarts: [for (final w in words) w.start - flight],
      rests: rests,
      fadeOut: fadeOut,
      fadeLength: fadeLength,
      calm: calm,
    );
  }

  @override
  FrameDemand demand(ShipPrepared p, double t, MacEnv env) {
    if (p.words.isEmpty || t >= p.fadeOut + p.fadeLength) return const FrameIdle(null);
    // Landing words move fast. flightStarts is sorted: the word in the air is the last launched.
    final k = lowerBound(p.flightStarts, t + 1e-9) - 1;
    if (k >= 0 && t < p.words[k].start + 0.6) return const FrameAnimating(120);
    if (t >= p.fadeOut) return const FrameAnimating(60);
    if (env.reduceMotion) {
      // No drift and no breathing: sleep between changes.
      double? next;
      for (final (from, to) in p.calm) {
        if (from > t) {
          next = from;
          break;
        }
        if (t < to) return const FrameAnimating(60);
      }
      return FrameIdle(next);
    }
    return const FrameAnimating(60); // drift is slow; 60 is plenty
  }

  static ShipCamera camera(ShipPrepared p, double t, MacEnv env, Size size) {
    final m = env.reduceMotion ? 0.0 : 1.0;
    const tau = 2 * math.pi;
    final yaw = -0.08 + m * (0.20 * math.sin(tau * t / 23) + 0.05 * math.sin(tau * t / 11.3 + 1.1));
    final pitch = 0.13 + m * (0.08 * math.sin(tau * t / 29 + 0.4));
    final roll = m * 0.025 * math.sin(tau * t / 19 + 2);
    var rest = 1.0;
    var li = lowerBound(p.lineChanges, t + 0.45 + 1e-9) - 1;
    while (li >= 0) {
      final x = (t - (p.lineChanges[li] - 0.45)) / 1.2;
      if (x >= 1) break;
      final s = math.sin(math.pi * x);
      rest *= 1 - s * s;
      li--;
    }
    final bump = 1 - rest;
    final f = focal * p.unit;
    final dist = f * (1 + m * 0.035 * math.sin(tau * t / 17)) * (1 + 0.07 * bump);
    final rot = _mul(_mul(_rotZ(roll), _rotX(pitch)), _rotY(yaw));
    return ShipCamera(rot, dist, f, Offset(size.width / 2, size.height * 0.56));
  }

  @override
  void paint(Canvas canvas, Size size, ShipPrepared p, double t, MacEnv env) {
    if (p.words.isEmpty) return;
    final ending = 1 - smoothstep(p.fadeOut, p.fadeOut + p.fadeLength, t);
    if (ending <= 0.001) return;
    final cam = camera(p, t, env, size);
    final fu = p.focusU.valueAt(t), fv = p.focusV.valueAt(t);
    final c = env.colors;
    final u = p.unit;
    final edgeY = size.height * 0.17, edgeX = size.width * 0.07;
    double edgeFade(_Affine xf, double halfW) {
      final hx = xf.a.abs() * halfW + xf.c.abs() * p.fontSize * 0.5;
      final hy = xf.b.abs() * halfW + xf.d.abs() * p.fontSize * 0.5;
      return smoothstep(hy * 0.6, hy * 0.6 + edgeY, xf.ty) *
          smoothstep(hy * 0.6, hy * 0.6 + edgeY, size.height - xf.ty) *
          smoothstep(hx * 0.8, hx * 0.8 + edgeX, xf.tx) *
          smoothstep(hx * 0.8, hx * 0.8 + edgeX, size.width - xf.tx);
    }

    final reach = size.height * 0.9 + p.fontSize * 2;
    final firstRow = math.max(lowerBound(p.rowV, fv - reach) - 1, 0);
    final lastRow = math.min(lowerBound(p.rowV, fv + reach), p.rowV.length - 1);
    final launched = lowerBound(p.flightStarts, t + 1e-9) - 1;
    final currentLine = launched >= 0 ? p.words[launched].line : -1;

    if (firstRow <= lastRow) {
      for (var wi = p.rowFirstWord[firstRow]; wi < p.rowFirstWord[lastRow + 1]; wi++) {
        final w = p.words[wi];
        final launch = w.start - flight;
        if (t < launch) continue;
        if (w.line > currentLine + 1) continue;
        final age = t - launch;
        final e = env.reduceMotion ? smoothstep(0, flight, age) : Ease.spring(age, response: 0.46, damping: 0.62);
        final dz = -approachDepth * u * (1 - e);
        final k = (cam.dist + dz) / cam.dist;
        final du = (w.u - fu) * k + w.side * 40 * u * (1 - e);
        final dv = (w.v - fv) * k - 24 * u * (1 - e);
        final xf = cam.place(du, dv, dz);
        if (xf == null) continue;
        final afterglow = 1 - smoothstep(w.end, w.end + 0.9, t);
        final col = c.text.mix(c.highlight, t < w.start ? 1 : afterglow).mix(c.secondary, smoothstep(w.recede, w.recede + 1.4, t));
        final alpha = smoothstep(0, 0.12, age) * edgeFade(xf, w.width / 2) * ending;
        if (alpha <= 0.01) continue;
        canvas.save();
        canvas.transform(xf.matrix);
        if (!env.reduceMotion) canvas.rotate(w.side * 0.12 * (1 - e));
        MacText.draw(
          canvas,
          w.text,
          p.font,
          col.alpha(alpha).color,
          Offset.zero,
          shadow: afterglow > 0.02 ? c.highlight.alpha(0.75 * afterglow * alpha).color : null,
          shadowRadius: p.fontSize * 0.22,
        );
        canvas.restore();
      }
    }
    _drawRest(canvas, p, t, env, cam, fu, fv, edgeFade);
  }

  /// Three dots breathing, one after another, on the wall where the next word will land.
  void _drawRest(Canvas canvas, ShipPrepared p, double t, MacEnv env, ShipCamera cam, double fu, double fv,
      double Function(_Affine, double) fade) {
    ShipRest? rest;
    for (final r in p.rests) {
      if (t >= r.from && t < r.to) {
        rest = r;
        break;
      }
    }
    if (rest == null) return;
    final vis = smoothstep(rest.from, rest.from + 0.5, t) * (1 - smoothstep(rest.to - 0.35, rest.to - 0.02, t));
    if (vis <= 0.01) return;
    final w = p.words[rest.next];
    final left = w.u - w.width / 2;
    final r = p.fontSize * 0.075;
    for (var i = 0; i < 3; i++) {
      final du = left + r + i * p.fontSize * 0.34 - fu;
      final xf = cam.place(du, w.v - fv + p.fontSize * 0.08, 0);
      if (xf == null) continue;
      final phase = env.reduceMotion ? 0.5 : 0.5 + 0.5 * math.sin(2 * math.pi * (t / 1.5 - i * 0.16));
      final a = vis * (0.3 + 0.55 * phase) * fade(xf, p.fontSize);
      final s = r * (0.85 + 0.25 * phase);
      canvas.save();
      canvas.transform(xf.matrix);
      canvas.drawOval(Rect.fromCircle(center: Offset.zero, radius: s), Paint()..color = env.colors.text.alpha(a).color);
      canvas.restore();
    }
  }
}

class ShipPrepared {
  ShipPrepared({
    required this.words,
    required this.rowFirstWord,
    required this.rowV,
    required this.font,
    required this.fontSize,
    required this.unit,
    required this.focusU,
    required this.focusV,
    required this.lineChanges,
    required this.flightStarts,
    required this.rests,
    required this.fadeOut,
    required this.fadeLength,
    required this.calm,
  });

  final List<ShipWord> words;
  final List<int> rowFirstWord;
  final List<double> rowV;
  final MacFont font;
  final double fontSize;
  final double unit;
  final SettledSteps focusU;
  final SettledSteps focusV;
  final List<double> lineChanges;
  final List<double> flightStarts;
  final List<ShipRest> rests;
  final double fadeOut;
  final double fadeLength;

  /// Spans in which something changes without the drift (Reduce Motion's demand), sorted by start.
  final List<(double, double)> calm;
}

class ShipWord {
  ShipWord({
    required this.text,
    required this.line,
    required this.start,
    required this.end,
    required this.recede,
    required this.u,
    required this.v,
    required this.width,
    required this.side,
  });
  final String text;
  final int line;
  final double start, end, recede, u, v, width, side;
}

class ShipRest {
  ShipRest(this.from, this.to, this.next);
  final double from, to;
  final int next;
}

/// CGAffineTransform: x' = a x + c y + tx, y' = b x + d y + ty.
class _Affine {
  _Affine(this.a, this.b, this.c, this.d, this.tx, this.ty);
  final double a, b, c, d, tx, ty;

  Float64List get matrix => Float64List.fromList([a, b, 0, 0, c, d, 0, 0, 0, 0, 1, 0, tx, ty, 0, 1]);
}

typedef _M3 = List<double>; // row-major 3x3

_M3 _rotX(double a) => [1, 0, 0, 0, math.cos(a), -math.sin(a), 0, math.sin(a), math.cos(a)];
_M3 _rotY(double a) => [math.cos(a), 0, math.sin(a), 0, 1, 0, -math.sin(a), 0, math.cos(a)];
_M3 _rotZ(double a) => [math.cos(a), -math.sin(a), 0, math.sin(a), math.cos(a), 0, 0, 0, 1];
_M3 _mul(_M3 x, _M3 y) => [
      for (var r = 0; r < 3; r++)
        for (var c = 0; c < 3; c++) x[r * 3] * y[c] + x[r * 3 + 1] * y[3 + c] + x[r * 3 + 2] * y[6 + c],
    ];

class ShipCamera {
  ShipCamera(this.rot, this.dist, this.f, this.center);
  final _M3 rot;
  final double dist;
  final double f;
  final Offset center;

  /// World point relative to the focus -> screen, with the projection's Jacobian as an affine.
  _Affine? place(double du, double dv, double dz) {
    final r = rot;
    final px = r[0] * du + r[1] * dv + r[2] * dz;
    final py = r[3] * du + r[4] * dv + r[5] * dz;
    final pz = r[6] * du + r[7] * dv + r[8] * dz + dist;
    if (pz <= dist * 0.05) return null;
    final c0x = r[0], c0y = r[3], c0z = r[6];
    final c1x = r[1], c1y = r[4], c1z = r[7];
    final iz2 = f / (pz * pz);
    return _Affine(
      (c0x * pz - px * c0z) * iz2,
      (c0y * pz - py * c0z) * iz2,
      (c1x * pz - px * c1z) * iz2,
      (c1y * pz - py * c1z) * iz2,
      center.dx + f * px / pz,
      center.dy + f * py / pz,
    );
  }
}
