import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../color_utils.dart';
import 'fx_kit.dart';
import 'mac_kit.dart';

/// Prism, ported from PrismFX.swift: a line waits as dispersed light (seven spectral images summed
/// additively); as the voice reaches each letter its images converge into one white-hot letter, bloom
/// gathers around it, and a spectral fan leaves the glass behind the line.
class PrismStyle extends FxStyle {
  const PrismStyle();

  @override
  String get id => 'prism';

  @override
  List<EffectSpan> spans(List<ELine> lines) => [
        for (final l in lines) ...[
          EffectSpan(l.start - enter - 0.02, l.start + 0.05, 120),
          for (final w in l.words) EffectSpan(w.start - 0.04, math.max(w.end, w.start + 0.1) + coolTo + 0.05, 120),
          EffectSpan(l.end - enter * 0.5 - 0.02, l.end - enter * 0.5 + exit + 0.02, 120),
        ],
      ];

  @override
  FxOptions get options => const FxOptions(baseSize: 56, wrap: 0.76, lineSpacing: 1.45);

  static const enter = 0.5, exit = 0.6, coolFrom = 0.25, coolTo = 1.2;

  static const spectrum = [
    RGBA(1.0, 0.08, 0.0), RGBA(1.0, 0.42, 0.0), RGBA(1.0, 0.80, 0.0), RGBA(0.55, 1.0, 0.0),
    RGBA(0.0, 1.0, 0.55), RGBA(0.0, 0.55, 1.0), RGBA(0.45, 0.0, 1.0),
  ];
  static final List<RGBA> bands = () {
    final r = spectrum.fold<double>(0, (s, c) => s + c.r), g = spectrum.fold<double>(0, (s, c) => s + c.g), b = spectrum.fold<double>(0, (s, c) => s + c.b);
    return [for (final c in spectrum) RGBA(c.r / r, c.g / g, c.b / b)];
  }();
  static const deviation = [-1.0, -0.7, -0.45, -0.16, 0.18, 0.56, 1.0];
  static final Offset axis = Offset(math.cos(0.33), math.sin(0.33));

  @override
  void paint(Canvas canvas, Size size, EffectLayout p, double t, MacEnv env) {
    final stage = p.onStage(t, enter: enter, exit: exit);
    if (stage.isEmpty) return;
    final fs = p.fontSize;
    final cy = p.centreY();
    final text = env.colors.text.alpha(1);
    final hot = const RGBA(1, 1, 1).mix(text, 0.12);
    final restCore = text.alpha(0.13);
    const restLight = 0.42;
    final restSpread = fs * 0.05;

    final placed = [
      for (final s in stage) (s, s.shift(p.lineHeight * 0.85), restSpread * (1 + 2.4 * (1 - Ease.outCubic(s.appear)) + 3.2 * Ease.inOutCubic(s.leave))),
    ];

    // 1. The refracted fan behind the line.
    var beams = <(Offset, double, double)>[];
    for (final (s, rise, _) in placed) {
      for (final w in s.line.words) {
        if (t < w.start) continue;
        final fade = 1 - smoothstep(-0.02, 0.42, t - w.end);
        if (fade <= 0 || w.letters.isEmpty) continue;
        final age = t - w.start;
        final k = Attack.light(age) * (0.62 + 0.38 * math.exp(-age / 0.3)) * fade * s.presence;
        if (k <= 0.01) continue;
        final o = p.origin(s.line, w, p.W / 2, cy);
        final edge = math.min(math.max(w.width * w.progress(t), w.letters.first.x0), w.letters.last.x1);
        beams.add((Offset(o.dx + edge, o.dy + rise + fs * 0.06), k, age));
      }
    }
    if (beams.length > 2) beams = beams.sublist(beams.length - 2);
    for (final b in beams) {
      _fan(canvas, b.$1, b.$2, fs, size);
    }

    // 2. The words: dispersed glass that converges letter by letter.
    final bloom = <(FxLetter, Offset, double)>[];
    for (final (s, rise, spread) in placed) {
      final a = s.presence;
      if (a <= 0.003) continue;
      for (final w in s.line.words) {
        var o = p.origin(s.line, w, p.W / 2, cy);
        o = Offset(o.dx, o.dy + rise);
        final dur = math.max(w.end - w.start, 0.1);
        final cool = smoothstep(coolFrom, coolTo, t - w.end);
        if (t < w.start) {
          _glassWord(canvas, p, w.text, o, restCore.alpha(a), restLight * a, spread);
        } else if (t - w.end >= coolTo) {
          final lv = s.leave;
          _glassWord(canvas, p, w.text, o, text.alpha(a * (1 - 0.55 * lv)), 0.4 * lv * a, spread);
        } else {
          for (final letter in w.letters) {
            final age = t - (w.start + letter.x0 / w.width * dur);
            final lit = Attack.light(age);
            final focus = age <= 0 ? 1.0 : math.exp(-age / 0.09);
            final core = restCore.mix(hot.mix(text, cool), lit);
            final light = restLight * (1 - lit) + lit * 0.9 * math.exp(-math.max(age, 0) / 0.22);
            _glassLetter(canvas, p, letter, o, core.alpha(a), light * a, spread * focus);
            final heat = lit * (0.3 + 0.7 * math.exp(-math.max(age, 0) / 0.4)) * (1 - cool) * a;
            if (heat > 0.01) bloom.add((letter, o, heat));
          }
        }
      }
    }

    // 3. Bloom only where the light is hot.
    if (bloom.isNotEmpty) {
      final tight = const RGBA(1, 1, 1).mix(env.colors.highlight.alpha(1), 0.25);
      final wideBase = env.album?.light.alpha(1).mix(env.colors.highlight.alpha(1), 0.5) ?? env.colors.highlight.alpha(1);
      final wide = wideBase.saturated(0.45, value: 1).mix(const RGBA(1, 1, 1), 0.25);
      for (final (sigma, col, k) in [(fs * 0.09, tight, 0.5), (fs * 0.5, wide, 0.3)]) {
        for (final (letter, o, h) in bloom) {
          final paint = Paint()
            ..color = _q(col.alpha(k * h).color)
            ..blendMode = BlendMode.plus
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma);
          MacText.drawWith(canvas, letter.text, p.font, paint, 'b${sigma.toStringAsFixed(1)}|${paint.color.toARGB32()}', Offset(o.dx + letter.x0, o.dy),
              anchor: MacAnchor.leading);
        }
      }
    }

    // 4. The caustic: a pinpoint where the light leaves the glass.
    if (beams.isNotEmpty) {
      final b = beams.last;
      _glint(canvas, b.$1, b.$2 * (0.55 + 0.45 * math.exp(-b.$3 / 0.25)), fs);
    }
  }

  static Color _q(Color c) => c.withValues(alpha: (c.a * 64).roundToDouble() / 64);

  void _add(Canvas canvas, EffectLayout p, String text, Offset at, Color c) {
    final q = _q(c);
    if (q.a <= 0) return;
    final paint = Paint()
      ..color = q
      ..blendMode = BlendMode.plus;
    MacText.drawWith(canvas, text, p.font, paint, 'a|${q.toARGB32()}', at, anchor: MacAnchor.leading);
  }

  void _glassWord(Canvas canvas, EffectLayout p, String text, Offset o, RGBA core, double light, double spread) {
    if (core.a > 0.003) p.drawWord(canvas, text, o, _q(core.color));
    if (light <= 0.004) return;
    if (spread < 0.2) {
      _add(canvas, p, text, o, RGBA(1, 1, 1, light).color);
      return;
    }
    for (var k = 0; k < 7; k++) {
      final d = deviation[k] * spread;
      _add(canvas, p, text, o + axis * d, bands[k].alpha(light).color);
    }
  }

  void _glassLetter(Canvas canvas, EffectLayout p, FxLetter l, Offset o, RGBA core, double light, double spread) =>
      _glassWord(canvas, p, l.text, Offset(o.dx + l.x0, o.dy), core, light, spread);

  static double _at(double a) {
    const turn = 2 * math.pi;
    return ((a % turn) + turn) % turn / turn;
  }

  static void _fan(Canvas canvas, Offset apex, double k, double fs, Size size) {
    final length = math.min(fs * 7.5, size.width * 0.45);
    const theta = 0.33 + 0.12, half = 0.075, inAngle = math.pi + 0.14, beamHalf = 0.012;
    final stops = <(double, Color)>[(0, const Color(0x00000000))];
    final fanStops = [
      (-1.5, const RGBA(1, 0, 0), 0.0), (-1.0, spectrum[0], 0.45), (-0.66, spectrum[1], 0.75), (-0.33, spectrum[2], 0.85),
      (0.0, spectrum[3], 0.85), (0.33, spectrum[4], 0.8), (0.66, spectrum[5], 0.85), (1.0, spectrum[6], 0.55), (1.5, const RGBA(0.4, 0, 1), 0.0),
    ];
    for (final (f, c, al) in fanStops) {
      stops.add((_at(theta + f * half), c.alpha(al).color));
    }
    stops.add((_at(inAngle - beamHalf * 2), const Color(0x00000000)));
    stops.add((_at(inAngle), const RGBA(1, 1, 1, 0.5).color));
    stops.add((_at(inAngle + beamHalf * 2), const Color(0x00000000)));
    stops.add((1, const Color(0x00000000)));
    stops.sort((a, b) => a.$1.compareTo(b.$1));
    final box = Rect.fromLTWH(apex.dx - length, apex.dy - length, length * 2, length * 2);
    canvas.saveLayer(box, Paint()..color = Color.fromRGBO(0, 0, 0, (0.26 * k).clamp(0, 1)));
    canvas.drawRect(box, Paint()..shader = ui.Gradient.sweep(apex, [for (final s in stops) s.$2], [for (final s in stops) s.$1]));
    canvas.drawRect(
      box,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = ui.Gradient.radial(apex, length, const [Color(0x00FFFFFF), Color(0xFFFFFFFF), Color(0x8CFFFFFF), Color(0x00FFFFFF)], const [0, 0.05, 0.3, 1]),
    );
    canvas.restore();
  }

  static void _glint(Canvas canvas, Offset c, double k, double fs) {
    if (k <= 0.01) return;
    final r = fs * 0.5;
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = ui.Gradient.radial(c, r, [
            RGBA(1, 1, 1, 0.9 * k).color, RGBA(1, 1, 1, 0.35 * k).color, RGBA(1, 0.97, 0.92, 0.08 * k).color, const Color(0x00FFFFFF),
          ], const [0, 0.08, 0.35, 1])
          ..blendMode = BlendMode.plus);
    final fw = fs * 1.8, fh = fs * 0.035;
    canvas.drawOval(
        Rect.fromLTRB(c.dx - fw, c.dy - fh, c.dx + fw, c.dy + fh),
        Paint()
          ..shader = ui.Gradient.linear(Offset(c.dx - fw, c.dy), Offset(c.dx + fw, c.dy),
              [const Color(0x00FFFFFF), RGBA(1, 1, 1, 0.3 * k).color, const Color(0x00FFFFFF)], const [0, 0.5, 1])
          ..blendMode = BlendMode.plus);
  }
}
