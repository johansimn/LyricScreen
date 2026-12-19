import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../color_utils.dart';
import 'fx_kit.dart';
import 'mac_kit.dart';

/// Vinyl, ported from VinylFX.swift: a record turning at the bottom of the screen, the lyrics riding
/// its outer groove. Words come round from the right and light as they pass under the stylus.
class VinylStyle extends FxStyle {
  const VinylStyle();

  @override
  String get id => 'vinyl';

  @override
  List<EffectSpan> spans(List<ELine> lines) => [for (final l in lines) EffectSpan(l.start - 4, l.end + 4, 120)];

  @override
  double? get ambient => 120;

  @override
  FxOptions get options => const FxOptions(baseSize: 44, wrap: 50);

  static double speed(ELine line, EffectLayout p) {
    var v = 120 * p.unit;
    final gap = p.fontSize * 0.42;
    for (var i = 0; i < line.words.length - 1; i++) {
      final a = line.words[i], b = line.words[i + 1];
      v = math.max(v, (a.width + gap) / math.max(b.start - a.start, 0.08));
    }
    return math.min(v, 900 * p.unit);
  }

  static Color _w(double white, [double a = 1]) => Color.fromRGBO((white * 255).round(), (white * 255).round(), (white * 255).round(), a);

  static Float64List _rot(Offset c, double radians) {
    final m = Matrix4.identity()
      ..translateByDouble(c.dx, c.dy, 0, 1)
      ..rotateZ(radians)
      ..translateByDouble(-c.dx, -c.dy, 0, 1);
    return m.storage;
  }

  static Paint _shadow(double alpha, double radius) => Paint()
    ..color = Color.fromRGBO(0, 0, 0, alpha)
    ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.577);

  @override
  void paint(Canvas canvas, Size size, EffectLayout p, double t, MacEnv env) {
    final u = p.unit, W = p.W, H = p.H;
    final R = math.min(H * 0.74, W * 0.42);
    final C = Offset(W / 2, H * 0.34 + R);
    final outer = R * 1.13, labelR = R * 0.36;
    final hl = env.colors.highlight;
    final spin = env.reduceMotion ? 0.0 : -t * 2 * math.pi * (100.0 / 3.0) / 60;
    const deg = math.pi / 180;

    // The platter, with strobe dots turning with it.
    final platterR = outer * 1.045;
    canvas.drawCircle(C + Offset(0, 16 * u), platterR, _shadow(0.6, 40 * u));
    canvas.drawCircle(
        C, platterR, Paint()..shader = macRadial(C, outer * 0.98, platterR, [_w(0.2), _w(0.3), _w(0.16)]));
    canvas.save();
    canvas.clipPath(FX.circle(C, platterR));
    canvas.drawCircle(
      C,
      platterR,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.sweep(C, [
          const Color(0x00FFFFFF), _w(1, 0.22), const Color(0x00FFFFFF), const Color(0x00FFFFFF), _w(1, 0.16), const Color(0x00FFFFFF),
          const Color(0x00FFFFFF),
        ], [0, 0.1, 0.2, 0.5, 0.6, 0.7, 1], TileMode.clamp, 0, 2 * math.pi, _rot(C, -145 * deg)),
    );
    canvas.restore();
    final strobe = Path();
    const dots = 96;
    for (var i = 0; i < dots; i++) {
      final ang = i / dots * 2 * math.pi + spin;
      final rr = (outer + platterR) / 2;
      final pt = Offset(C.dx + math.cos(ang) * rr, C.dy + math.sin(ang) * rr);
      final s = math.max(0.8, 1.3 * u);
      strobe.addRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: pt, width: s * 2, height: s * 2), Radius.circular(s * 0.4)));
    }
    canvas.drawPath(strobe, Paint()..color = _w(0.08));
    canvas.drawCircle(C, platterR, macStroke(_w(1, 0.3), 0.8 * u));

    // Lacquer.
    final disc = FX.circle(C, outer);
    canvas.drawCircle(C + Offset(0, 12 * u), outer, _shadow(0.65, 34 * u));
    canvas.drawCircle(C, outer,
        Paint()..shader = macRadial(C, labelR, outer, [_w(0.085), _w(0.05), _w(0.07)]));
    final grooves = Path();
    var r = labelR * 1.12;
    while (r < outer - 4 * u) {
      grooves.addOval(Rect.fromCircle(center: C, radius: r));
      r += 1.9 * u;
    }
    canvas.drawPath(grooves, macStroke(_w(1, 0.03), 0.6));
    for (final gap in const [0.58, 0.74, 0.9]) {
      canvas.drawCircle(C, R * gap, macStroke(const Color.fromRGBO(0, 0, 0, 0.5), 2.4 * u));
      canvas.drawCircle(C, R * gap + 1.4 * u, macStroke(_w(1, 0.05), 0.8 * u));
    }
    canvas.save();
    canvas.clipPath(disc);
    canvas.drawPath(
      disc,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.sweep(C, [
          const Color(0x00FFFFFF), _w(1, 0.03), _w(1, 0.2), _w(1, 0.03), const Color(0x00FFFFFF), const Color(0x00FFFFFF), _w(1, 0.03),
          _w(1, 0.16), _w(1, 0.03), const Color(0x00FFFFFF), const Color(0x00FFFFFF),
        ], [0, 0.06, 0.105, 0.15, 0.24, 0.5, 0.56, 0.605, 0.65, 0.74, 1], TileMode.clamp, 0, 2 * math.pi, _rot(C, -145 * deg)),
    );
    canvas.restore();
    canvas.drawPath(disc, macStroke(_w(1, 0.14), 1.2 * u));
    canvas.drawCircle(C, R, macStroke(hl.alpha(0.05).color, p.fontSize * 1.15));

    // Label in the album's colours, turning.
    final bg = env.album;
    final la = bg?.light ?? hl.mix(const RGBA(1, 1, 1), 0.2), lb = bg?.surface ?? hl.mix(const RGBA(0, 0, 0), 0.35);
    canvas.drawCircle(C, labelR, Paint()..shader = ui.Gradient.radial(C, labelR, [la.color, lb.color]));
    canvas.drawCircle(C, labelR * 0.93, macStroke(_w(1, 0.35), 0.8 * u));
    canvas.drawCircle(C, labelR * 0.62, macStroke(_w(1, 0.22), 0.7 * u));
    final arcRect = Rect.fromCircle(center: C, radius: labelR * 0.78);
    canvas.drawArc(arcRect, spin, 1.1, false, macStroke(_w(1, 0.55), 2.2 * u, cap: StrokeCap.round));
    canvas.drawArc(arcRect, spin + math.pi, 0.35, false, macStroke(_w(1, 0.4), 2.2 * u, cap: StrokeCap.round));
    canvas.drawCircle(C, labelR * 0.12,
        Paint()..shader = ui.Gradient.radial(C - Offset(2 * u, 2 * u), labelR * 0.12, [_w(0.9), _w(0.45)]));
    canvas.drawCircle(C, labelR * 0.05, Paint()..color = const Color(0xFF000000));
    const print = 'LYRICSCREEN  ·  SIDE A  ·  33⅓ RPM  ·  STEREO  ·  ';
    final chars = print.characters.toList();
    final printR = labelR * 0.84;
    final printFont = MacFont.system(math.max(5, labelR * 0.085), weight: FontWeight.w600);
    final ink = (la.luminance > 0.55 ? const RGBA(0.08, 0.07, 0.07) : const RGBA(1, 1, 1)).alpha(0.7);
    for (var i = 0; i < chars.length; i++) {
      final ang = spin + i / chars.length * 2 * math.pi;
      canvas.save();
      canvas.translate(C.dx + math.cos(ang) * printR, C.dy + math.sin(ang) * printR);
      canvas.rotate(ang + math.pi / 2);
      MacText.draw(canvas, chars[i], printFont, ink.color, Offset.zero);
      canvas.restore();
    }
    canvas.save();
    canvas.translate(C.dx, C.dy);
    canvas.rotate(spin);
    MacText.draw(canvas, 'LYRICSCREEN', MacFont.system(math.max(6, labelR * 0.17), weight: FontWeight.w800).tracking(labelR * 0.012),
        ink.alpha(0.85).color, Offset(0, -labelR * 0.36));
    canvas.restore();

    // Lyrics in the groove: arc position 0 is the stylus; words arrive from the right.
    final needle = Offset(C.dx, C.dy - R);
    final li = p.line(t, lead: 4);
    final energy = EffectTiming.energy(p, t, decay: 0.35);
    final played = Rect.fromLTWH(-10, 0, needle.dx + 10, H);
    final upcoming = Rect.fromLTWH(needle.dx, 0, W - needle.dx + 10, H);
    for (var j = math.max(0, li - 2); j <= math.max(li, 0); j++) {
      if (j >= p.lines.length) continue;
      final line = p.lines[j];
      final v = speed(line, p);
      for (final w in line.words) {
        final a = (w.start - t) * v + w.width / 2;
        if (a.abs() >= R * 1.6) continue;
        final fade = 1 - smoothstep(R * 0.9, R * 1.5, a.abs());
        if (fade <= 0.003) continue;
        final theta = -math.pi / 2 + a / R;
        final age = t - w.start;
        void place() {
          canvas.translate(C.dx, C.dy);
          canvas.rotate(theta + math.pi / 2);
          canvas.translate(-w.width / 2, -R);
        }

        canvas.save();
        canvas.clipRect(upcoming);
        place();
        p.drawWord(canvas, w.text, Offset.zero, env.colors.secondary.alpha(fade).color);
        canvas.restore();
        canvas.save();
        canvas.clipRect(played);
        place();
        final glowA = age > -0.2 && age < 1.6 ? 0.9 * Attack.light(age + 0.02) * math.exp(-math.max(age, 0) / 0.5) * fade : 0.0;
        p.drawWord(canvas, w.text, Offset.zero, env.colors.text.alpha(fade).color,
            glow: glowA > 0.01 ? hl.alpha(glowA).color : null, radius: p.fontSize * 0.28);
        canvas.restore();
      }
    }

    // Tonearm.
    final pivot = Offset(C.dx + R * 1.08, math.max(40 * u, needle.dy - R * 0.5));
    final head = Offset(needle.dx + 20 * u, needle.dy - 30 * u);
    final c1 = Offset(pivot.dx - R * 0.12, pivot.dy + R * 0.34);
    final c2 = Offset(head.dx + R * 0.36, head.dy - R * 0.02);
    Path tube(double dx, double dy) => Path()
      ..moveTo(pivot.dx + dx, pivot.dy + dy)
      ..cubicTo(c1.dx + dx, c1.dy + dy, c2.dx + dx, c2.dy + dy, head.dx + dx, head.dy + dy);
    Paint style(Color c, double w) => macStroke(c, w, cap: StrokeCap.round, join: StrokeJoin.round);
    canvas.drawPath(tube(10 * u, 16 * u), style(const Color.fromRGBO(0, 0, 0, 0.5), math.max(R * 0.018, 5 * u))..maskFilter = MaskFilter.blur(BlurStyle.normal, 6 * u));
    canvas.drawCircle(Offset(pivot.dx + 10 * u, pivot.dy + 14 * u), 34 * u,
        Paint()
          ..color = const Color.fromRGBO(0, 0, 0, 0.35)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 6 * u));
    canvas.drawCircle(pivot, 34 * u, Paint()..shader = ui.Gradient.radial(Offset(pivot.dx - 10 * u, pivot.dy - 12 * u), 40 * u, [_w(0.34), _w(0.14)]));
    canvas.drawCircle(pivot, 34 * u, macStroke(_w(1, 0.16), 1 * u));
    canvas.drawCircle(
        pivot,
        20 * u,
        macStroke(_w(1), 4 * u)
          ..shader = ui.Gradient.linear(Offset(pivot.dx, pivot.dy - 20 * u), Offset(pivot.dx, pivot.dy + 20 * u), [_w(0.92), _w(0.45)]));
    final knob = Offset(pivot.dx + 26 * u, pivot.dy + 26 * u);
    canvas.drawCircle(knob, 6 * u, Paint()..shader = ui.Gradient.radial(Offset(knob.dx - 2 * u, knob.dy - 2 * u), 7 * u, [_w(0.85), _w(0.35)]));
    final dx0 = c1.dx - pivot.dx, dy0 = c1.dy - pivot.dy, dl = math.max(math.sqrt(dx0 * dx0 + dy0 * dy0), 1);
    final ux = dx0 / dl, uy = dy0 / dl;
    final wBack = Offset(pivot.dx - ux * 34 * u, pivot.dy - uy * 34 * u);
    final wFront = Offset(pivot.dx - ux * 12 * u, pivot.dy - uy * 12 * u);
    canvas.drawLine(wFront, wBack, style(_w(0.22), 22 * u));
    canvas.drawLine(wFront, wBack, style(_w(0.58), 18 * u));
    final off = Offset(-uy * 4 * u, ux * 4 * u);
    canvas.drawLine(wFront + off, wBack + off, style(_w(1, 0.4), 4 * u));
    for (var k = 0; k < 4; k++) {
      final f = 0.2 + 0.2 * k;
      final m = Offset(wFront.dx + (wBack.dx - wFront.dx) * f, wFront.dy + (wBack.dy - wFront.dy) * f);
      canvas.drawLine(Offset(m.dx - uy * 9 * u, m.dy + ux * 9 * u), Offset(m.dx + uy * 9 * u, m.dy - ux * 9 * u),
          macStroke(const Color.fromRGBO(0, 0, 0, 0.3), 0.8 * u));
    }
    final tw = math.max(R * 0.013, 3.5 * u);
    canvas.drawPath(tube(0, 0), style(_w(0.3), tw * 1.35));
    canvas.drawPath(tube(0, 0), style(_w(0.7), tw));
    canvas.drawPath(tube(0, -tw * 0.12), style(_w(0.88), tw * 0.55));
    canvas.drawPath(tube(0, -tw * 0.28), style(_w(1, 0.9), tw * 0.17));
    canvas.drawCircle(pivot, 9 * u, Paint()..shader = ui.Gradient.radial(Offset(pivot.dx - 3 * u, pivot.dy - 3 * u), 10 * u, [_w(0.97), _w(0.5)]));
    final ang = math.atan2(needle.dy - 6 * u - head.dy, needle.dx - head.dx);
    canvas.save();
    canvas.translate(head.dx, head.dy);
    canvas.rotate(ang);
    final shell = RRect.fromRectAndRadius(Rect.fromLTWH(-8 * u, -8 * u, 38 * u, 16 * u), Radius.circular(3.5 * u));
    canvas.drawRRect(shell.shift(Offset(3 * u, 5 * u)), _shadow(0.5, 4 * u));
    canvas.drawRRect(shell, Paint()..shader = ui.Gradient.linear(Offset(0, -8 * u), Offset(0, 8 * u), [_w(0.9), _w(0.6)]));
    canvas.drawRRect(shell, macStroke(_w(1, 0.55), 0.7 * u));
    final lift = Path()
      ..moveTo(2 * u, -8 * u)
      ..quadraticBezierTo(4 * u, -18 * u, 14 * u, -20 * u);
    canvas.drawPath(lift, style(_w(0.8), 2.2 * u));
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(7 * u, -6 * u, 21 * u, 12 * u), Radius.circular(2 * u)), Paint()..color = _w(0.1));
    canvas.drawRect(Rect.fromLTWH(9 * u, -6 * u, 3 * u, 12 * u), Paint()..color = hl.color);
    canvas.restore();
    final glowR = (8 + 22 * math.min(energy, 1.2)) * u;
    canvas.drawCircle(
        needle,
        glowR,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(needle, glowR, [hl.alpha(0.75).color, hl.alpha(0.12).color, hl.alpha(0).color], [0, 0.5, 1]));
    canvas.drawCircle(needle, 1.6 * u, Paint()..color = const Color(0xFFFFFFFF));
  }
}
