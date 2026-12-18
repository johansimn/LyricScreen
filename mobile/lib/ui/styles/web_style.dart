// ignore_for_file: library_private_types_in_public_api
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../color_utils.dart';
import 'constellation_style.dart' show nebulaPlatePixels;
import 'effect_stage.dart';
import 'mac_kit.dart';

/// Web, ported from WebStyle.swift: each lyric line is spun as a silk orb web. Every word shoots a
/// braided radial strand from the hub, lands at its tip and becomes a bright label; the sectors
/// between landed strands fill with sagging capture silk and dew. The web breathes, twangs when a
/// word lands, and lifts away as the next line is spun.
class WebStage extends StatelessWidget {
  const WebStage({super.key, required this.args});
  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) => MacStyleStage<WebPrepared>(style: const WebStyle(), args: args);
}

class _Spoke {
  _Spoke(this.angle, this.length, this.appear, this.word, this.rungs);
  final double angle, length, appear;
  final int? word;
  final List<double> rungs;
}

class _Dot {
  _Dot(this.p, this.r, this.phase, this.tint);
  final Offset p;
  final double r, phase, tint;
}

class _Web {
  _Web(this.center, this.radius, this.spokes, this.words, this.labelWidths, this.dew, this.enter, this.exit, this.phase);
  final Offset center;
  final double radius;
  final List<_Spoke> spokes;
  final List<MacWord> words;
  late final List<double> starts = [for (final w in words) w.start];
  final List<double> labelWidths;
  final List<_Dot> dew;
  final double enter, exit, phase;
}

class WebPrepared {
  WebPrepared(this.webs, this.font, this.fontSize, this.eventTimes, this.silk, this.motes, this.hazeKey);
  final List<_Web> webs;
  final MacFont font;
  final double fontSize;

  /// Every strand/rung/label start, sorted (for demand).
  final List<double> eventTimes;
  late final List<double> starts = [for (final w in webs) w.enter];
  final List<Path> silk;
  final List<_Dot> motes;
  final String hazeKey;
}

/// The nebula plate (NebulaTexture.swift), generated in the background and cached.
abstract final class NebulaPlate {
  static final Map<String, ui.Image> _done = {};
  static final Set<String> _pending = {};

  static String key(Size size, int seed, RGBA accent) =>
      '${size.width.round()}x${size.height.round()}|$seed|${accent.color.toARGB32()}';

  static ui.Image? image(Size size, int seed, RGBA accent) {
    final k = key(size, seed, accent);
    final hit = _done[k];
    if (hit != null) return hit;
    if (_pending.add(k)) {
      final width = math.max(120, math.min(2048, (size.width * 1.25).round()));
      final height = math.max(90, math.min(1320, (width * size.height / math.max(size.width, 1)).round()));
      final ar = accent.r, ag = accent.g, ab = accent.b;
      Isolate.run(() => nebulaPlatePixels(width, height, seed, ar, ag, ab)).then((pixels) {
        ui.decodeImageFromPixels(pixels, width, height, ui.PixelFormat.rgba8888, (img) {
          _pending.remove(k);
          if (_done.length > 6) _done.remove(_done.keys.first);
          _done[k] = img;
          GlyphSampler.revision.value++;
        });
      }, onError: (Object _) {
        _pending.remove(k);
      });
    }
    return null;
  }
}

class WebStyle extends MacStyle<WebPrepared> {
  const WebStyle();

  @override
  String get id => 'web';

  static const shoot = 0.24, rungStagger = 0.045, rungDraw = 0.14, exitTime = 0.6;

  @override
  WebPrepared prepare(MacTimeline tl, MacEnv env) {
    final immersive = env.fullScreen;
    final detail = env.lowPower ? 0.58 : 1.0;
    final unit = math.max(math.min(math.min(env.W / 1512, env.H / 560), env.maxContentScale), 0.25);
    final size = math.max(9.0, (34 * unit * env.sizeScale).roundToDouble());
    final font = MacFont.lyric(env.font, size);
    final W = env.W, H = env.H;
    final webs = <_Web>[];
    final events = <double>[];
    for (var li = 0; li < tl.lines.length; li++) {
      final line = tl.lines[li];
      final rng = SeededRandom(env.seed, li + 1);
      final n = line.words.length;
      final count = math.max(n, ((immersive ? 15 : 10) * detail).floor());
      const base = -math.pi / 2;
      final step = 2 * math.pi / count;
      final wordAt = List<int?>.filled(count, null);
      for (var k = 0; k < n; k++) {
        wordAt[(k * count / n).floor()] = k;
      }
      final radius = math.min(W, H) * (immersive ? 0.34 : 0.30) * env.sizeScale.clamp(0.6, 1.33);
      final enter = line.start - 0.5;
      final spokes = <_Spoke>[];
      for (var j = 0; j < count; j++) {
        final isWord = wordAt[j] != null;
        final jitter = (isWord && wordAt[j] == 0) ? 0.0 : rng.range(isWord ? -0.10 : -0.22, isWord ? 0.10 : 0.22) * step;
        final angle = base + j * step + jitter;
        final length = radius * rng.range(0.84, 1.08);
        final appear = wordAt[j] != null ? line.words[wordAt[j]!].start - shoot : enter + 0.05 * j;
        final ringCount = math.max(5, ((immersive ? 13 : 8) * detail).floor());
        final rungs = [for (var m = 0; m < ringCount; m++) 0.26 + 0.66 * m / math.max(ringCount - 1, 1) + rng.range(-0.025, 0.025)];
        spokes.add(_Spoke(angle, length, appear, wordAt[j], rungs));
        events.add(appear);
      }
      events.addAll([for (final w in line.words) w.end]); // glow decay after each word
      var exit = li + 1 < tl.lines.length ? tl.lines[li + 1].start - 0.5 : line.end + 4;
      final lastEnd = line.words.isNotEmpty ? line.words.last.end : line.start;
      if (li + 1 == tl.lines.length && tl.duration > lastEnd) exit = math.max(math.min(exit, tl.duration - exitTime), lastEnd);
      final center = Offset(W / 2 + rng.range(-0.05, 0.05) * W, H * 0.47 + rng.range(-0.04, 0.04) * H);
      final widths = [for (final w in line.words) MacText.measure(w.text, font).width];
      final dew = <_Dot>[];
      for (var j = 0; j < count; j++) {
        final a = spokes[j], b = spokes[(j + 1) % count];
        for (var k = 0; k < math.min(a.rungs.length, b.rungs.length); k++) {
          if ((j + k).isOdd) continue;
          final ra = a.rungs[k], rb = b.rungs[k];
          final pa = Offset(math.cos(a.angle) * ra * a.length, math.sin(a.angle) * ra * a.length);
          final pb = Offset(math.cos(b.angle) * rb * b.length, math.sin(b.angle) * rb * b.length);
          final mid = (pa + pb) * 0.5;
          final sag = mid * (-0.07 - 0.015 * math.sin(j + k.toDouble()));
          for (final f in const [0.27, 0.63]) {
            final q = pa + (pb - pa) * f + sag * (1 - (f - 0.5).abs() * 2);
            dew.add(_Dot(q, rng.range(0.7, 1.9), rng.range(0, 6.28), rng.unit()));
          }
        }
        for (final f in const [0.34, 0.71]) {
          final q = Offset(math.cos(a.angle) * a.length * f, math.sin(a.angle) * a.length * f);
          dew.add(_Dot(q, rng.range(0.55, 1.45), rng.range(0, 6.28), rng.unit()));
        }
      }
      webs.add(_Web(center, radius, spokes, line.words, widths, dew, enter, exit, rng.range(0, 6.28)));
      events.add(exit);
    }
    final silk = [Path(), Path(), Path()];
    final rng = SeededRandom(env.seed, 0x53494C4B);
    for (var i = 0; i < math.max(8, ((immersive ? 76 : 23) * detail).floor()); i++) {
      final rise = rng.range(-0.48, 1.38) * H;
      final drift = rng.range(-0.66, 0.66) * H;
      final c1 = rise - rng.range(0.10, 0.62) * H;
      final c2 = rise + drift + rng.range(0.16, 0.84) * H;
      silk[i % 3]
        ..moveTo(-W * 0.07, rise)
        ..cubicTo(W * 0.16, c1, W * 0.72, c2, W * 1.07, rise + drift);
    }
    final moteRng = SeededRandom(env.seed, 0x4D4F5445);
    final motes = [
      for (var i = 0; i < math.max(12, ((immersive ? 92 : 34) * detail).floor()); i++)
        _Dot(Offset(moteRng.range(0, W), moteRng.range(0, H)), moteRng.range(0.45, 1.7) * math.max(unit, 0.5), moteRng.range(0, 6.28), moteRng.unit())
    ];
    return WebPrepared(webs, font, size, events..sort(), silk, motes, '');
  }

  static int _lastIndex(List<double> a, double t) {
    var lo = 0, hi = a.length;
    while (lo < hi) {
      final m = (lo + hi) >> 1;
      if (a[m] <= t) {
        lo = m + 1;
      } else {
        hi = m;
      }
    }
    return lo - 1;
  }

  @override
  FrameDemand demand(WebPrepared p, double t, MacEnv env) {
    // Fast while a strand, rung or label is in motion; 30 fps for the wind sway; sleep otherwise.
    final busyWindow = math.max(shoot + 0.2 + 8 * rungStagger + rungDraw, 0.95);
    final i = lowerBound(p.eventTimes, t - busyWindow);
    if (i < p.eventTimes.length && p.eventTimes[i] <= t) return const FrameAnimating(120);
    final visible = p.webs.any((w) => t >= w.enter && t < w.exit + exitTime);
    if (visible && !env.reduceMotion) return const FrameAnimating(30);
    return FrameIdle(i < p.eventTimes.length ? p.eventTimes[i] : null);
  }

  static double onset(MacWord w, double t) {
    final h = math.min(0.05, math.max((w.end - w.start) / 2, 0.005));
    return smoothstep(w.start - h, w.start + h, t);
  }

  @override
  void paint(Canvas canvas, Size size, WebPrepared p, double t, MacEnv env) {
    final haze = NebulaPlate.image(size, env.seed ^ 0xEB551, env.colors.highlight);
    if (haze != null) {
      canvas.drawImageRect(haze, Rect.fromLTWH(0, 0, haze.width.toDouble(), haze.height.toDouble()), Offset.zero & size,
          Paint()
            ..color = const Color.fromRGBO(0, 0, 0, 0.61)
            ..filterQuality = FilterQuality.medium);
    }
    final gc = Offset(size.width * 0.5, size.height * 0.46);
    final gr = math.min(size.width, size.height) * 0.62;
    canvas.drawCircle(gc, gr,
        Paint()..shader = ui.Gradient.radial(gc, gr, [env.colors.highlight.alpha(0.075).color, env.colors.secondary.alpha(0.035).color, const Color(0x00000000)], const [0, 0.5, 1]));
    for (var i = 0; i < p.silk.length; i++) {
      final k = i + 1.0;
      canvas.save();
      if (!env.reduceMotion) canvas.translate(16 * math.sin(t * 0.19 + k), 31 * math.cos(t * 0.23 + k));
      final cool = const RGBA(0.46, 0.72, 0.98).mix(env.colors.highlight, k * 0.17);
      final hot = const RGBA(0.87, 0.45, 0.85).mix(env.colors.highlight, 0.41);
      canvas.drawPath(
          p.silk[i],
          macStroke(const Color(0xFFFFFFFF), 0.32 + 0.20 * k)
            ..shader = ui.Gradient.linear(Offset.zero, Offset(size.width, size.height * 0.44),
                [const Color(0x00000000), cool.alpha(0.22).color, hot.alpha(0.26).color, const Color(0x00000000)], const [0, 1 / 3, 2 / 3, 1]));
      canvas.restore();
    }
    _drawMotes(canvas, p.motes, t, env);
    final current = _lastIndex(p.starts, t);
    if (current > 0) _drawWeb(canvas, p.webs[current - 1], p, t, env, size);
    if (current >= 0) _drawWeb(canvas, p.webs[current], p, t, env, size);
  }

  static Offset _dir(double a) => Offset(math.cos(a), math.sin(a));

  void _drawWeb(Canvas canvas, _Web web, WebPrepared p, double t, MacEnv env, Size size) {
    if (t < web.enter || t >= web.exit + exitTime) return;
    final c = env.colors;
    final m = env.reduceMotion ? 0.0 : 1.0;
    final enterK = Ease.outCubic((t - web.enter) / 0.5);
    final exitK = Ease.inOutCubic((t - web.exit) / exitTime);
    final scale = (0.9 + 0.1 * enterK) * (1 - 0.08 * exitK);
    final sway = m * 0.018 * math.sin(2 * math.pi * t / 6.1 + web.phase);
    final opacity = (enterK * (1 - exitK)).clamp(0.0, 1.0);
    if (opacity <= 0.002) return;
    canvas.save();
    canvas.translate(web.center.dx, web.center.dy - 36 * exitK);
    canvas.rotate(sway);
    canvas.scale(scale);
    canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, opacity));

    final spokes = web.spokes;
    final n = spokes.length;
    final frost = c.text.mix(const RGBA(0.46, 0.74, 0.93), 0.38);
    final thread = frost.mix(c.highlight, 0.20);
    final violet = const RGBA(0.53, 0.42, 1).mix(c.highlight, 0.31);
    final mistR = web.radius * 1.25;
    canvas.drawCircle(Offset.zero, mistR,
        Paint()..shader = ui.Gradient.radial(Offset.zero, mistR, [frost.alpha(0.14).color, c.highlight.alpha(0.055).color, const Color(0x00000000)], const [0, 0.5, 1]));
    double grown(_Spoke s) => Ease.outBack((t - s.appear) / shoot, 1.1);

    // 1. Capture threads.
    final rungs = Path();
    for (var j = 0; j < n; j++) {
      final a = spokes[j], b = spokes[(j + 1) % n];
      final ready = math.max(a.appear, b.appear) + shoot;
      if (t <= ready) continue;
      for (var k = 0; k < math.min(a.rungs.length, b.rungs.length); k++) {
        final local = (t - ready - (a.rungs.length - 1 - k) * rungStagger) / rungDraw;
        if (local <= 0) continue;
        final pa = _dir(a.angle) * (a.rungs[k] * a.length), pb = _dir(b.angle) * (b.rungs[k] * b.length);
        final mid = (pa + pb) * 0.5;
        final sag = mid * (-0.07 - m * 0.015 * math.sin(t * 1.7 + j + web.phase));
        final ctl = mid + sag;
        final e = Ease.outCubic(local);
        final q1 = pa + (ctl - pa) * e, q2 = ctl + (pb - ctl) * e;
        final end = q1 + (q2 - q1) * e;
        rungs
          ..moveTo(pa.dx, pa.dy)
          ..quadraticBezierTo(q1.dx, q1.dy, end.dx, end.dy);
      }
    }
    canvas.drawPath(rungs, macStroke(const Color.fromRGBO(0, 0, 0, 0.28), 3.4));
    canvas.save();
    canvas.scale(1.18, 0.81);
    canvas.rotate(-0.24 + m * math.sin(t * 0.32) * 0.09);
    canvas.translate(web.radius * 0.10, web.radius * 0.31);
    canvas.drawPath(rungs, macStroke(violet.alpha(0.56).color, 0.82));
    canvas.scale(0.74, 1.58);
    canvas.translate(-web.radius * 0.27, -web.radius * 0.31);
    canvas.drawPath(rungs, macStroke(frost.alpha(0.32).color, 0.71));
    canvas.restore();
    canvas.drawPath(rungs, macStroke(c.highlight.alpha(0.17).color, 4.2));
    canvas.drawPath(
        rungs,
        macStroke(const Color(0xFFFFFFFF), 1.12)
          ..shader = ui.Gradient.sweep(Offset.zero, [thread.alpha(0.28).color, frost.alpha(0.61).color, c.highlight.alpha(0.85).color, thread.alpha(0.28).color],
              const [0, 1 / 3, 2 / 3, 1], TileMode.clamp, 0, 2 * math.pi, Matrix4.rotationZ(web.phase + m * t * 0.28).storage));
    canvas.save();
    canvas.translate(0.55, -0.45);
    canvas.drawPath(rungs, macStroke(frost.alpha(0.24).color, 0.42));
    canvas.restore();

    if (m > 0) {
      final active = _lastIndex(web.starts, t);
      if (active >= 0) {
        final age = t - web.words[active].start;
        if (age < 1.1) _ripple(canvas, spokes, web.radius, age, web.phase, c.highlight, frost);
      }
    }

    // 2. Radial strands.
    const hub = 0.07;
    for (final s in spokes) {
      if (t < s.appear) continue;
      final e = grown(s);
      final d = _dir(s.angle);
      final from = d * (s.length * hub), to = d * (s.length * e);
      final age = t - s.appear - shoot;
      final twang = age > 0 ? 9 * math.exp(-age / 0.2) * math.sin(2 * math.pi * 10 * age) * m : 0.0;
      final normal = Offset(-d.dy, d.dx);
      final wind = m * 1.8 * math.sin(t * 0.9 + s.angle * 3.1 + web.phase);
      final ctl = (from + to) * 0.5 + normal * (twang + wind);
      final path = Path()
        ..moveTo(from.dx, from.dy)
        ..quadraticBezierTo(ctl.dx, ctl.dy, to.dx, to.dy);
      var lit = 0.0;
      if (s.word != null) {
        final w = web.words[s.word!];
        lit = t <= w.end ? onset(w, t) : 1 - smoothstep(w.end, w.end + 0.8, t);
      }
      final col = thread.alpha(s.word == null ? 0.45 : 0.85).mix(c.highlight, lit);
      canvas.drawPath(path, macStroke(const Color.fromRGBO(0, 0, 0, 0.34), 3.2));
      if (lit > 0.01) {
        canvas.drawPath(
            path,
            macStroke(c.highlight.alpha(0.8 * lit).color, 1.2 + 1.0 * lit)
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, Shadow.convertRadiusToSigma(6)));
        canvas.drawPath(path, macStroke(col.color, 1.2 + 1.0 * lit));
      } else {
        canvas.drawPath(path, macStroke(col.alpha(0.66).color, s.word == null ? 0.9 : 1.2));
      }
      canvas.save();
      canvas.translate(normal.dx * 0.62, normal.dy * 0.62);
      canvas.drawPath(path, macStroke(frost.alpha(0.28 + 0.28 * lit).color, 0.42));
      canvas.restore();
      if (s.word != null && t >= s.appear + shoot * 0.75) {
        final knot = to;
        final r = 1.7 + 1.4 * lit;
        canvas.drawCircle(knot, r, Paint()..color = frost.mix(c.highlight, 0.5).alpha(0.72).color);
        final tailEnd = knot + d * (p.fontSize * 0.42);
        final tailCtl = knot + d * (p.fontSize * 0.2) + normal * (2.2 * math.sin(t * 1.3 + s.word!));
        canvas.drawPath(
            Path()
              ..moveTo(knot.dx, knot.dy)
              ..quadraticBezierTo(tailCtl.dx, tailCtl.dy, tailEnd.dx, tailEnd.dy),
            macStroke(thread.alpha(0.42).color, 0.62));
      }
      if (m > 0 && s.word != null) {
        final w = web.words[s.word!];
        final k = (t - w.start + 0.20) / 0.56;
        if (k > 0 && k < 1) {
          final travel = Ease.outCubic(k);
          final spark = d * (s.length * (0.08 + travel * 0.92));
          final tail = d * (s.length * math.max(0.04, 0.82 * travel));
          final strength = math.sin(k * math.pi);
          canvas.drawLine(
              tail,
              spark,
              macStroke(const Color(0xFFFFFFFF), 3.4, cap: StrokeCap.round)
                ..shader = ui.Gradient.linear(tail, spark, [const Color(0x00000000), c.highlight.alpha(strength).color]));
          canvas.drawCircle(spark, 2.2, Paint()..color = frost.mix(c.highlight, 0.44).alpha(strength).color);
        }
      }
    }

    // 3. Hub spiral.
    final hubR = web.radius * 0.07;
    final hubU = 48 * clamp01((t - web.enter) / 0.6);
    if (hubU > 1) {
      final hubPath = Path();
      final steps = hubU.ceil();
      for (var i = 0; i <= steps; i++) {
        final u = math.min(i.toDouble(), hubU) / 48;
        final pt = _dir(u * 2.5 * 2 * math.pi) * (hubR * (0.2 + 0.8 * u));
        if (i == 0) {
          hubPath.moveTo(pt.dx, pt.dy);
        } else {
          hubPath.lineTo(pt.dx, pt.dy);
        }
      }
      canvas.drawPath(hubPath, macStroke(thread.alpha(0.7).color, 0.8));
    }

    // 4. Dew.
    for (final bead in web.dew) {
      final glint = m > 0 ? math.pow(math.max(0.0, math.sin(t * 2.3 + bead.phase)), 9).toDouble() : 0.35;
      final r = bead.r * (0.82 + 0.5 * glint);
      final tint = frost.mix(c.highlight, bead.tint * 0.55 + glint * 0.35);
      canvas.drawCircle(bead.p, r, Paint()..color = tint.alpha(0.34 + 0.58 * glint).color);
      if (glint > 0.72) {
        final cross = Path()
          ..moveTo(bead.p.dx - r * 2.2, bead.p.dy)
          ..lineTo(bead.p.dx + r * 2.2, bead.p.dy)
          ..moveTo(bead.p.dx, bead.p.dy - r * 2.7)
          ..lineTo(bead.p.dx, bead.p.dy + r * 2.7);
        canvas.drawPath(cross, macStroke(frost.alpha(glint * 0.62).color, 0.8));
      }
    }

    // 5. Words at the strand tips.
    final draws = <(Offset, MacWord, double, double, double, double, RGBA, bool)>[];
    for (final s in spokes) {
      final k = s.word;
      if (k == null || t < s.appear + shoot * 0.55) continue;
      final w = web.words[k];
      final d = _dir(s.angle);
      final age = t - w.start;
      final nextStart = k + 1 < web.words.length ? math.min(web.words[k + 1].start, web.exit) : web.exit;
      final handoffOut = k + 1 < web.words.length ? smoothstep(nextStart - 0.04, nextStart + 0.20, t) : 0.0;
      final isNewest = 1.0 - handoffOut;
      final pop = env.reduceMotion ? 1.0 : Ease.spring(math.max(0, age) + 0.08, response: 0.28, damping: 0.58);
      final olderScale = math.max(0.62, 0.74 - 0.025 * math.max(0, web.words.length - 1 - k));
      final dynScale = (isNewest * (1.36 * (0.76 + 0.24 * pop)) + handoffOut * olderScale).clamp(0.60, 1.44);
      final rawTip = d * (s.length * grown(s) + p.fontSize * (0.58 + 0.22 * isNewest));
      final labelW = web.labelWidths[k];
      final half = math.min(size.width * 0.44, labelW * dynScale * 0.52 + 12);
      final left = half - web.center.dx, right = size.width - web.center.dx - half;
      final vPad = p.fontSize * (0.68 + 0.24 * isNewest);
      final top = math.max(env.topInset + vPad, vPad) - web.center.dy, bottom = size.height - web.center.dy - vPad;
      final tip = Offset((rawTip.dx + d.dx * half * 0.44).clamp(left, math.max(left, right)), (rawTip.dy + d.dy * p.fontSize * 0.24).clamp(top, math.max(top, bottom)));
      final appear = smoothstep(s.appear + shoot * 0.55, s.appear + shoot + 0.08, t);
      final on = onset(w, t);
      final col = c.text.mix(c.highlight, t < w.end ? 0.30 + 0.70 * on : 0.25 * isNewest);
      draws.add((tip, w, labelW, dynScale, appear * (0.66 + 0.34 * isNewest), on * isNewest, col, k == 0));
    }
    draws.sort((a, b) => a.$4.compareTo(b.$4));
    for (final (tip, w, width, sc, alpha, glow, col, isOrigin) in draws) {
      if (alpha <= 0.002) continue;
      canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, alpha.clamp(0, 1)));
      if (isOrigin) {
        canvas.drawCircle(Offset(tip.dx, tip.dy - p.fontSize * sc * 0.68), 3.5, Paint()..color = c.highlight.alpha(0.75 * alpha).color);
      }
      final rx = math.max(p.fontSize * 1.55, width * 0.70) * sc, ry = p.fontSize * 0.74 * sc;
      canvas.save();
      canvas.translate(tip.dx, tip.dy);
      canvas.scale(rx, ry);
      canvas.drawCircle(Offset.zero, 1, Paint()..shader = ui.Gradient.radial(Offset.zero, 1, const [Color.fromRGBO(0, 0, 0, 0.60), Color(0x00000000)], const [0.1, 1]));
      canvas.restore();
      canvas.save();
      canvas.translate(tip.dx, tip.dy);
      canvas.scale(sc);
      if (glow > 0.01) {
        final gcol = c.highlight.alpha(0.75 * glow).color;
        final q = gcol.withValues(alpha: (gcol.a * 32).roundToDouble() / 32);
        if (q.a > 0) {
          MacText.drawWith(canvas, w.text, p.font,
              Paint()
                ..color = q
                ..maskFilter = MaskFilter.blur(BlurStyle.normal, Shadow.convertRadiusToSigma(p.fontSize * 0.24)),
              'webg|${q.toARGB32()}', Offset.zero, anchor: MacAnchor.center);
        }
      }
      MacText.draw(canvas, w.text, p.font, col.color, Offset.zero,
          anchor: MacAnchor.center, shadow: const Color.fromRGBO(0, 0, 0, 0.92), shadowRadius: 2.6, shadowOffset: const Offset(0, 1.5));
      canvas.restore();
      canvas.restore();
    }
    canvas.restore();
    canvas.restore();
  }

  static void _drawMotes(Canvas canvas, List<_Dot> motes, double t, MacEnv env) {
    const ice = RGBA(0.64, 0.86, 1.0);
    final rose = const RGBA(1.0, 0.58, 0.8).mix(env.colors.highlight, 0.22);
    final drift = env.reduceMotion ? 0.0 : 1.0;
    for (final mote in motes) {
      final x = mote.p.dx + math.sin(t * 0.21 + mote.phase) * 7 * drift;
      final y = mote.p.dy + math.cos(t * 0.17 + mote.phase * 1.3) * 5 * drift;
      final pulse = env.reduceMotion ? 0.55 : 0.5 + 0.5 * math.sin(t * 1.1 + mote.phase);
      final tint = ice.mix(rose, mote.tint);
      final r = mote.r * (0.7 + 0.6 * pulse);
      final ctr = Offset(x, y);
      canvas.drawCircle(ctr, r * 3, Paint()..shader = ui.Gradient.radial(ctr, r * 3, [tint.alpha(0.18 * pulse).color, const Color(0x00000000)]));
      canvas.drawCircle(ctr, r * 0.5, Paint()..color = tint.alpha(0.38 + 0.42 * pulse).color);
    }
  }

  static void _ripple(Canvas canvas, List<_Spoke> spokes, double radius, double age, double phase, RGBA accent, RGBA ice) {
    final travel = Ease.outCubic(age / 1.08);
    final pulse = smoothstep(0, 0.09, age) * (1 - smoothstep(0.28, 1.08, age));
    for (var front = 0; front < 3; front++) {
      final reach = math.max(0.05, travel - front * 0.14);
      final pts = [for (final s in spokes) _dir(s.angle) * (s.length * reach)];
      final wave = Path()..moveTo(pts[0].dx, pts[0].dy);
      for (var i = 0; i < pts.length; i++) {
        final a = pts[i], b = pts[(i + 1) % pts.length];
        final ctl = (a + b) * (0.54 + 0.035 * math.sin(phase + i * 2.7 - age * 18));
        wave.quadraticBezierTo(ctl.dx, ctl.dy, b.dx, b.dy);
      }
      final glow = accent.mix(ice, 0.26 + front * 0.29);
      final alpha = pulse * (1 - front * 0.23);
      canvas.drawPath(wave, macStroke(glow.alpha(alpha * 0.23).color, 9));
      canvas.drawPath(
          wave,
          macStroke(const Color(0xFFFFFFFF), 1.3, cap: StrokeCap.round)
            ..shader = ui.Gradient.sweep(Offset.zero, [ice.alpha(alpha * 0.88).color, glow.alpha(alpha * 0.5).color, RGBA(1, 1, 1, alpha).color, ice.alpha(alpha * 0.88).color],
                const [0, 1 / 3, 2 / 3, 1]));
    }
    for (var i = 0; i < 29; i++) {
      final a = i * 2.3999 + phase;
      final reach = radius * travel * (0.48 + 0.18 * math.sin(i * 12.1));
      final r = (0.9 + 1.3 * math.sin(i + phase).abs()) * (1 - age * 0.45);
      if (r <= 0) continue;
      canvas.drawCircle(Offset(math.cos(a) * reach, math.sin(a) * reach), r, Paint()..color = ice.alpha(pulse * 0.82).color);
    }
  }
}
