// ignore_for_file: library_private_types_in_public_api
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../color_utils.dart';
import 'effect_stage.dart';
import 'fx_kit.dart';
import 'mac_kit.dart';

/// Cables, ported from CablesStyle.swift: a wall of stacked industrial, braided and coaxial
/// cables across overlapping depth strata, all lit by one work light from above that falls off
/// toward the edges. The lyrics lie in the wall: every word is moulded in cream rubber in the
/// user's font, shaded like the cables' jackets (a dark rounded rim, a darker lower edge, a gloss
/// line along the top), resting on the deep trunks that run behind it and casting a contact
/// shadow onto them. The surface bundle and the binder cables lie over the lettering: they part
/// around each word as it arrives, bunch up against its row and close over it as it goes. Sung
/// letters light up from inside and spill warm light onto the jackets around them.
///
/// Flutter has no glyph outlines, so the shading inside the letters is built from the text
/// itself: a solid shade with the (blurred, offset) lettering cut out of it is the Mac's blurred
/// inverse of the lettering.
class CablesStage extends StatelessWidget {
  const CablesStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) => MacStyleStage<CablesPrepared>(style: const CablesStyle(), args: args);
}

/// The stage's picture and frame demand at song time t, for tests.
@visibleForTesting
({void Function(Canvas canvas, Size size, double t) paint, FrameDemand Function(double t) demand}) debugCablesFrames(EffectStageArgs args) {
  const style = CablesStyle();
  final env = MacEnv.of(args);
  final lyrics = args.lyrics;
  final duration = args.duration ?? (lyrics.lines.isEmpty ? 0.0 : lyrics.lines.last.end + 4);
  final p = style.prepare(MacTimeline.of(lyrics, duration), env);
  return (
    paint: (canvas, size, t) => style.paint(canvas, size, p, t, env),
    demand: (t) => style.demand(p, t, env),
  );
}

class _StratumCable {
  const _StratumCable(this.y0, this.y1, this.sag, this.width, this.phase, this.speed, this.colorSlot, this.braided, this.clamped,
      this.clampU);

  final double y0, y1, sag, width, phase, speed;
  final int colorSlot;
  final bool braided, clamped;
  final double clampU;
}

class CablesPrepared {
  CablesPrepared(this.layout, this.truss, this.trunks, this.surface, this.binders, this.width, this.height, this.unit, this.fontSize,
      this.firstEvent, this.lastEvent);

  final EffectLayout layout;
  final List<_StratumCable> truss, trunks, surface, binders;
  final double width, height, unit, fontSize, firstEvent, lastEvent;
}

class _Palette {
  _Palette(MacEnv env) {
    final h = env.colors.highlight.alpha(1);
    final s = env.colors.secondary.alpha(1);
    final sh = env.album?.shadow ?? const RGBA(0.015, 0.018, 0.028);
    final su = env.album?.surface ?? const RGBA(0.045, 0.055, 0.075);
    backplane = sh.mix(const RGBA(0.010, 0.012, 0.020), 0.72).alpha(1);
    rackDark = sh.mix(const RGBA(0.022, 0.026, 0.036), 0.65).alpha(1);
    steel = su.mix(const RGBA(0.24, 0.27, 0.34), 0.56).alpha(1);
    rubber = const RGBA(0.075, 0.085, 0.105).mix(sh, 0.30).alpha(1);
    slate = const RGBA(0.14, 0.17, 0.22).mix(su, 0.35).alpha(1);
    copper = const RGBA(0.68, 0.40, 0.22).mix(h, 0.24).alpha(1);
    hot = h.saturated(0.70, value: 1.0);
    second = (s.luminance < 0.16 ? h.hueShifted(0.36) : s).saturated(0.62, value: 0.98);
    final text = env.colors.text.alpha(1);
    jacket = const RGBA(0.90, 0.88, 0.83).mix(text, 0.30).mix(env.album?.light ?? cream, 0.08);
    // The jacket before its word is sung (unpowered, a little greyer) and lit from inside.
    unlit = jacket.mix(const RGBA(0.36, 0.36, 0.38), 0.24);
    glowing = cream.mix(hot, 0.30);
  }

  late final RGBA backplane, rackDark, steel, rubber, slate, copper, hot, second, jacket, unlit, glowing;
  static const cream = RGBA(0.98, 0.96, 0.92);

  RGBA jacketOf(int slot) => switch (slot % 6) {
        0 => rubber,
        1 => slate,
        2 => hot.mix(rubber, 0.42),
        3 => second.mix(rubber, 0.46),
        4 => copper.mix(rubber, 0.40),
        _ => steel.mix(rubber, 0.52),
      };
}

/// A word on screen and its pocket in the wall.
class _Gap {
  _Gap(this.rect, this.center, this.open, this.active, this.progress, this.hit, this.word, this.alpha);
  final Rect rect;
  final Offset center;
  final double open, active, progress, hit, alpha;
  final EWord word;
}

/// One row of words on screen: the cables lying over it keep clear of its letters.
class _Band {
  _Band(this.y, this.lo, this.hi, this.reach, this.gaps);
  final double y, reach;
  double lo, hi;
  final List<int> gaps;
  double get mid => (lo + hi) * 0.5;
}

class _LineStage {
  _LineStage(this.presence, this.gaps);
  final double presence;
  final List<_Gap> gaps;
}

const _black = RGBA(0, 0, 0);
const _white = RGBA(1, 1, 1);

class CablesStyle extends MacStyle<CablesPrepared> {
  const CablesStyle();

  static const enterLead = 0.58;
  static const exitTail = 0.78;

  @override
  String get id => 'cables';

  // MARK: - Preparation

  @override
  CablesPrepared prepare(MacTimeline tl, MacEnv env) {
    final W = env.W, H = env.H;
    final unit = math.max(math.min(math.min(W / 1512, H / 560), env.maxContentScale), 0.18);
    final full = env.fullScreen;
    final low = env.lowPower;
    final reduce = env.reduceMotion;

    final baseSize = (full ? 84.0 : 76.0) * (env.maxContentScale > 1.2 ? 0.94 : 1.0);
    final layout = EffectLayout.build(tl, env, FxOptions(baseSize: baseSize, wrap: full ? 0.80 : 0.78, lineSpacing: 1.34));

    final rng = SeededRandom(env.seed, 0xCA81E5);
    final scaleK = math.max(unit, H > W ? 0.72 : 0.56);

    // 1. Deep diagonal crisscrossing trunk cables spanning screen.
    final trussCount = reduce ? 16 : (low ? 20 : math.max(full ? 32 : 24, math.min(H / 22, 34).round()));
    final truss = <_StratumCable>[];
    for (var i = 0; i < trussCount; i++) {
      final yBase = rng.range(-0.15, 1.15) * H;
      final slope = rng.range(-0.34, 0.34) * H;
      final sag = rng.range(-0.08, 0.10) * H;
      final width = rng.range(12, 24) * scaleK;
      final phase = rng.range(0, 6.283);
      final speed = rng.range(0.28, 0.72);
      final clampU = rng.range(0.14, 0.86);
      truss.add(_StratumCable(yBase - slope, yBase + slope, sag, width, phase, speed, i % 6, i % 3 == 0, i % 4 == 0, clampU));
    }

    // 2. Heavy overlapping horizontal trunks that run behind the words.
    final trunkCount = reduce ? 22 : (low ? 26 : math.max(full ? 34 : 28, math.min(H / 16, 44).round()));
    final trunks = <_StratumCable>[];
    for (var i = 0; i < trunkCount; i++) {
      final frac = (i + rng.range(-0.22, 0.22)) / math.max(1, trunkCount - 1);
      final yMid = frac * H;
      final tilt = rng.range(-0.055, 0.055) * H;
      final sag = rng.range(-0.028, 0.042) * H;
      final width = rng.range(14, 26) * scaleK;
      final phase = rng.range(0, 6.283);
      final speed = rng.range(0.32, 0.85);
      final clampU = rng.range(0.12, 0.88);
      trunks.add(_StratumCable(yMid - tilt, yMid + tilt, sag, width, phase, speed, (i * 5 + 1) % 6, i % 2 == 0, i % 3 == 0, clampU));
    }

    // 3. Dense surface cables covering the canvas and parting around the words.
    final surfaceCount = reduce ? 28 : (low ? 34 : math.max(full ? 48 : 38, math.min(H / 11.5, 60).round()));
    final surface = <_StratumCable>[];
    for (var i = 0; i < surfaceCount; i++) {
      final frac = (i + rng.range(-0.18, 0.18)) / math.max(1, surfaceCount - 1);
      final yMid = frac * H;
      final tilt = rng.range(-0.035, 0.035) * H;
      final sag = rng.range(-0.022, 0.030) * H;
      final width = rng.range(8, 17) * scaleK;
      final phase = rng.range(0, 6.283);
      final speed = rng.range(0.42, 0.95);
      final clampU = rng.range(0.18, 0.82);
      surface.add(_StratumCable(yMid - tilt, yMid + tilt, sag, width, phase, speed, (i * 7 + 2) % 6, i % 3 != 1, i % 5 == 0, clampU));
    }

    // 4. Binder cables gathered in the lyric band: they lie tightly over and under each row.
    final fs = layout.fontSize;
    final cy = _centreY(env);
    final binderCount = reduce ? 8 : (low ? 6 : 12);
    final binders = <_StratumCable>[];
    for (var i = 0; i < binderCount; i++) {
      final side = i % 2 == 0 ? -1.0 : 1.0;
      final rank = (i ~/ 2).toDouble();
      final yMid = cy + side * fs * (0.30 + 0.34 * rank + rng.range(-0.10, 0.10));
      final tilt = rng.range(-0.018, 0.018) * H;
      final sag = rng.range(-0.012, 0.016) * H;
      final width = rng.range(6, 12) * scaleK;
      final phase = rng.range(0, 6.283);
      final speed = rng.range(0.40, 0.90);
      final clampU = rng.range(0.15, 0.85);
      binders.add(_StratumCable(yMid - tilt, yMid + tilt, sag, width, phase, speed, (i * 5 + 3) % 6, i % 3 == 0, i % 4 == 1, clampU));
    }

    final firstStart = layout.lines.isEmpty ? 0.0 : layout.lines.first.start;
    final lastEnd = layout.lines.isEmpty ? 0.0 : math.max(layout.lines.last.end, layout.lines.last.lastWordEnd);
    return CablesPrepared(layout, truss, trunks, surface, binders, W, H, unit, fs, firstStart - enterLead - 0.3, lastEnd + exitTail + 0.4);
  }

  /// `EffectLayout.centreY(env, at: 0.5)`: the middle of the area below the top inset.
  static double _centreY(MacEnv env) => env.topInset + (env.H - env.topInset) * 0.5;

  @override
  FrameDemand demand(CablesPrepared p, double t, MacEnv env) {
    if (p.layout.lines.isEmpty) return const FrameIdle(null);
    if (t < p.firstEvent) return FrameIdle(p.firstEvent);
    if (t > p.lastEvent) return const FrameIdle(null);
    return FrameAnimating(env.reduceMotion ? 30 : (env.lowPower ? 60 : 120));
  }

  // MARK: - Scene

  @override
  void paint(Canvas canvas, Size size, CablesPrepared p, double t, MacEnv env) {
    final W = p.width, H = p.height, u = p.unit;
    final pal = _Palette(env);
    final reduce = env.reduceMotion;
    final motion = reduce ? 0.25 : 1.0;
    final detail = env.lowPower ? 0.68 : 1.0;
    final lyricEnergy = math.min(1.4, EffectTiming.energy(p.layout, t, decay: 0.28));
    final musicHit = lyricEnergy * 0.72 * motion;
    final fs = p.fontSize;
    final cy = _centreY(env);

    // 1. Dark anodized steel chassis behind the wall.
    canvas.drawRect(
        Rect.fromLTWH(0, 0, W, H),
        Paint()
          ..shader = ui.Gradient.linear(
              Offset.zero, Offset(W, H), [pal.backplane.color, pal.rackDark.color, pal.backplane.color], const [0, 0.5, 1]));

    // Gather the visible lines and their word pockets.
    final visible = p.layout.onStage(t, enter: enterLead, exit: exitTail);
    final gaps = <_Gap>[];
    final stages = <_LineStage>[];
    for (final st in visible) {
      final line = st.line;
      final presence = LineHandoff.show(st.appear, st.leave);
      if (presence <= 0.004) continue;
      final lineShift = reduce ? 0.0 : st.shift(p.layout.lineHeight * 0.58);
      final leaveClose = clamp01(st.leave * 1.25);
      final lineGaps = <_Gap>[];
      for (final w in line.words) {
        final age = t - w.start;
        final emerge = smoothstep(-enterLead, 0.06, age);
        final open = emerge * (1 - Ease.inOutCubic(leaveClose)) * presence;
        if (open <= 0.004) continue;
        final activeEnd = math.max(w.end, w.start + 0.16);
        final active = smoothstep(-0.08, 0.08, age) * (1 - smoothstep(activeEnd - 0.04, activeEnd + 0.26, t));
        final burst = smoothstep(0, 0.06, age) * math.exp(-math.max(0.0, age) / 0.28);
        final origin = p.layout.origin(line, w, W * 0.5, cy).translate(0, lineShift);
        final center = Offset(origin.dx + w.width * 0.5, origin.dy);
        final rect = Rect.fromLTWH(origin.dx - fs * 0.18, center.dy - fs * 0.58, w.width + fs * 0.36, fs * 1.16);
        lineGaps.add(_Gap(rect, center, open, active * presence, w.progress(t), burst * presence, w, presence * emerge));
      }
      gaps.addAll(lineGaps);
      stages.add(_LineStage(presence, lineGaps));
    }

    // 2. Rack traces on the chassis.
    _drawRackTraces(canvas, W, H, u, pal, musicHit);

    // Rows of words, for the cables that lie over them.
    final bands = <_Band>[];
    for (var gi = 0; gi < gaps.length; gi++) {
      final g = gaps[gi];
      final k = bands.indexWhere((b) => (b.y - g.center.dy).abs() < 1);
      if (k >= 0) {
        bands[k].gaps.add(gi);
        bands[k].lo = math.min(bands[k].lo, g.rect.left);
        bands[k].hi = math.max(bands[k].hi, g.rect.right);
      } else {
        bands.add(_Band(g.center.dy, g.rect.left, g.rect.right, math.max(48 * u, fs * 0.9), [gi]));
      }
    }
    bands.sort((a, b) => a.y.compareTo(b.y));

    // 3. The wall, back to front: diagonal truss and heavy trunks behind the words.
    final seg = env.lowPower;
    _drawCableWall(canvas, p.truss, gaps, W, u, t, pal, musicHit, motion, detail,
        pushRadius: math.max(fs * 0.92, 24), pushScale: 0.72, segments: seg ? 14 : 20, depth: 0.62);
    _drawCableWall(canvas, p.trunks, gaps, W, u, t, pal, musicHit, motion, detail,
        pushRadius: math.max(fs * 0.95, 28), pushScale: 0.30, segments: seg ? 18 : 26, depth: 0.36);
    // The work light over the lyric band falls off toward the edges of the wall.
    _drawFalloff(canvas, W, H, cy, fs, 1);
    // The surface bundle's shade on the deeper cables in each pocket, and the bay's warm light.
    _drawPocketShade(canvas, gaps, fs);
    _drawBayLight(canvas, gaps, fs, pal);

    // 4. The lettering lies in the wall, under the surface bundle and the binders.
    for (final stage in stages) {
      _drawLine(canvas, stage, p, env, pal, fs);
    }
    _drawCableWall(canvas, p.surface, gaps, W, u, t, pal, musicHit, motion, detail,
        pushRadius: math.max(fs * 0.76, 22), pushScale: 1, segments: seg ? 20 : 28, depth: 0.08, fs: fs, bands: bands);
    _drawCableWall(canvas, p.binders, gaps, W, u, t, pal, musicHit, motion, detail,
        pushRadius: math.max(fs * 0.80, 22), pushScale: 1, segments: seg ? 22 : 32, depth: 0, fs: fs, bands: bands);
    _drawFalloff(canvas, W, H, cy, fs, 0.8);

    // 5. The sung letters throw their light on the jackets around them.
    _drawSpill(canvas, gaps, fs, pal);
  }

  /// The work light's falloff: clear over the lyric band, darker toward the top, bottom and sides.
  void _drawFalloff(Canvas canvas, double W, double H, double cy, double fs, double a) {
    canvas.save();
    canvas.translate(W * 0.5, cy);
    canvas.scale(W * 0.78, math.max(H * 0.56, fs * 2.2));
    canvas.drawRect(
        const Rect.fromLTRB(-2, -2, 2, 2),
        Paint()
          ..shader = ui.Gradient.radial(Offset.zero, 1.8, [
            const RGBA(0, 0, 0, 0).color,
            RGBA(0, 0, 0, 0.05 * a).color,
            RGBA(0, 0, 0, 0.34 * a).color,
            RGBA(0, 0, 0, 0.56 * a).color,
          ], const [0, 0.30, 0.55, 1]));
    canvas.restore();
  }

  // MARK: - Light in the bays

  /// Bus traces on the chassis, seen between the deep cables.
  void _drawRackTraces(Canvas canvas, double W, double H, double u, _Palette pal, double hit) {
    final paint = macStroke(pal.steel.alpha(0.10 + 0.06 * hit).color, math.max(0.7, 1.0 * u));
    for (var i = 1; i < 7; i++) {
      final y = H * i / 7;
      canvas.drawLine(Offset(0, y), Offset(W, y), paint);
    }
  }

  /// Soft ellipses of light (one per pocket), summed in their own layer as on the Mac.
  void _lightLayer(Canvas canvas, List<(Offset, double, double, List<Color>)> spots) {
    if (spots.isEmpty) return;
    var bounds = Rect.zero;
    for (final (c, rx, ry, _) in spots) {
      final r = Rect.fromLTRB(c.dx - rx, c.dy - ry, c.dx + rx, c.dy + ry);
      bounds = bounds.isEmpty ? r : bounds.expandToInclude(r);
    }
    canvas.saveLayer(bounds, Paint());
    for (final (c, rx, ry, colors) in spots) {
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.scale(rx, ry);
      canvas.drawOval(
          const Rect.fromLTRB(-1, -1, 1, 1),
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.radial(Offset.zero, 1, colors, const [0, 0.5, 1]));
      canvas.restore();
    }
    canvas.restore();
  }

  /// The warm light gathered in each opened bay, on the deep cables behind the word.
  void _drawBayLight(Canvas canvas, List<_Gap> gaps, double fs, _Palette pal) {
    final spots = <(Offset, double, double, List<Color>)>[];
    for (final g in gaps) {
      final strength = g.open * (0.16 + 0.26 * g.active + 0.20 * g.hit);
      if (strength <= 0.01) continue;
      spots.add((
        g.center,
        g.rect.width * 0.72,
        fs * 1.45,
        [
          pal.hot.mix(_Palette.cream, 0.24).alpha(math.min(1.0, strength)).color,
          pal.second.alpha(math.min(1.0, strength * 0.42)).color,
          pal.second.alpha(0).color,
        ]
      ));
    }
    _lightLayer(canvas, spots);
  }

  /// The surface bundle's shadow on the deeper cables seen through a word's pocket.
  void _drawPocketShade(Canvas canvas, List<_Gap> gaps, double fs) {
    for (final g in gaps) {
      final a = 0.62 * g.open;
      if (a <= 0.01) continue;
      canvas.save();
      canvas.translate(g.center.dx, g.center.dy);
      canvas.scale(g.rect.width * 0.62 + fs * 0.6, fs * 1.05);
      canvas.drawOval(
          const Rect.fromLTRB(-1, -1, 1, 1),
          Paint()
            ..shader = ui.Gradient.radial(Offset.zero, 1, [
              RGBA(0.01, 0.01, 0.015, a).color,
              RGBA(0.01, 0.01, 0.015, a * 0.8).color,
              const RGBA(0.01, 0.01, 0.015, 0).color,
            ], const [0, 0.55, 1]));
      canvas.restore();
    }
  }

  /// Warm light thrown by the glowing letters onto the cables around them (after the wall).
  void _drawSpill(Canvas canvas, List<_Gap> gaps, double fs, _Palette pal) {
    final spots = <(Offset, double, double, List<Color>)>[];
    for (final g in gaps) {
      final lit = g.open * (0.10 * smoothstep(0, 0.3, g.progress) + 0.22 * g.active + 0.18 * g.hit);
      if (lit <= 0.01) continue;
      spots.add((
        g.center.translate(0, fs * 0.08),
        g.rect.width * 0.62 + fs * 0.5,
        fs * 1.05,
        [
          pal.hot.mix(_Palette.cream, 0.35).alpha(math.min(1.0, lit)).color,
          pal.hot.alpha(math.min(1.0, lit * 0.35)).color,
          pal.hot.alpha(0).color,
        ]
      ));
    }
    _lightLayer(canvas, spots);
  }

  // MARK: - Lettering

  /// Each word rises out of the wall as its pocket opens, from slightly sunk (smaller, lower, its
  /// shadow tight under it) to lying proud of the cables.
  static double _rise(_Gap g) => Ease.outCubic(clamp01(g.open * 1.15));
  static double _scale(_Gap g, bool reduce) => reduce ? 1 : 0.94 + 0.06 * _rise(g);

  /// Moves the canvas so the word's left edge / vertical centre is at the origin, where it lies now.
  static void _place(Canvas canvas, _Gap g, double fs, bool reduce, {double dy = 0}) {
    final s = _scale(g, reduce);
    canvas.translate(g.center.dx, g.center.dy + (1 - _rise(g)) * fs * 0.06 + dy);
    canvas.scale(s);
    canvas.translate(-g.word.width * 0.5, 0);
  }

  /// Quantised alpha (1/64): text paints are cached by colour.
  static double _q(double a) => (clamp01(a) * 64).roundToDouble() / 64;

  /// The word's text drawn with a blur (`sigma`) and a blend mode, at its placement.
  static void _text(Canvas canvas, EffectLayout layout, _Gap g, double fs, bool reduce, RGBA c,
      {double blur = 0, BlendMode mode = BlendMode.srcOver, double dy = 0}) {
    final a = _q(c.a);
    if (a <= 0) return;
    final col = RGBA(c.r, c.g, c.b, a).color;
    final s = (blur * 2).roundToDouble() / 2;
    final paint = Paint()
      ..color = col
      ..blendMode = mode;
    if (s > 0) paint.maskFilter = MaskFilter.blur(BlurStyle.normal, s);
    canvas.save();
    _place(canvas, g, fs, reduce, dy: dy);
    MacText.drawWith(canvas, g.word.text, layout.font, paint, 'cb|${col.toARGB32()}|$s|${mode.index}', Offset.zero,
        anchor: MacAnchor.leading);
    canvas.restore();
  }

  /// A line in cream rubber: a contact shadow on the cables below, the light bleeding from the
  /// sung letters, and the jacket lit from inside to the singing's edge and shaded like the
  /// cables (light from above: a dark rim, a darker lower edge, a gloss line along the top).
  void _drawLine(Canvas canvas, _LineStage stage, CablesPrepared p, MacEnv env, _Palette pal, double fs) {
    final gaps = stage.gaps;
    if (gaps.isEmpty) return;
    final reduce = env.reduceMotion;
    final layout = p.layout;
    var bounds = gaps.first.rect;
    for (final g in gaps) {
      bounds = bounds.expandToInclude(g.rect);
    }
    bounds = bounds.inflate(fs * 0.6);
    canvas.save();
    canvas.clipRect(bounds);

    // Contact shadow and ambient occlusion on the bed below (light from above).
    for (final g in gaps) {
      _text(canvas, layout, g, fs, reduce, RGBA(0, 0, 0, 0.50 * g.alpha), blur: fs * 0.18, dy: fs * 0.10 * _rise(g));
    }
    for (final g in gaps) {
      _text(canvas, layout, g, fs, reduce, RGBA(0, 0, 0, 0.70 * g.alpha), blur: fs * 0.05, dy: fs * (0.02 + 0.05 * _rise(g)));
    }

    // Light from inside the sung letters bleeds out around them.
    for (final g in gaps) {
      final lit = (0.26 * g.active + 0.40 * g.hit) * g.alpha;
      if (lit <= 0.01) continue;
      _text(canvas, layout, g, fs, reduce, pal.hot.alpha(math.min(1.0, lit)), blur: fs * 0.16);
    }

    canvas.saveLayer(bounds, Paint());
    // Jacket: cream rubber, lit from inside to the singing's edge.
    for (final g in gaps) {
      final unlit = pal.unlit.alpha(g.alpha);
      final lit = pal.glowing.mix(_white, 0.10 * g.hit).alpha(g.alpha);
      final s = _scale(g, reduce);
      canvas.save();
      _place(canvas, g, fs, reduce);
      FX.wipe(canvas, layout, g.word.text, Offset.zero, g.word.width, g.progress,
          unlit: _quant(unlit), lit: _quant(lit), feather: math.max(3, fs * 0.12) / s);
      canvas.restore();
    }
    // The jacket's sheen: lighter on top, falling off below.
    for (final g in gaps) {
      final r = Rect.fromLTWH(g.rect.left, g.center.dy - fs * 0.40, g.rect.width, fs * 0.80);
      canvas.drawRect(
          r,
          Paint()
            ..blendMode = BlendMode.srcATop
            ..shader = ui.Gradient.linear(r.topLeft, r.bottomLeft, [
              const RGBA(1, 1, 1, 0.10).color,
              const RGBA(1, 1, 1, 0).color,
              const RGBA(0.12, 0.08, 0.06, 0.22).color,
            ], const [0, 0.40, 1]));
    }
    // Rounded edges: a dark rim all round, deeper on the lower edges. Each is a solid shade with
    // the blurred, offset lettering cut out of it, kept inside the letters.
    void shade(RGBA color, double blur, double dy) {
      canvas.saveLayer(bounds, Paint()..blendMode = BlendMode.srcATop);
      canvas.drawRect(bounds, Paint()..color = color.color);
      for (final g in gaps) {
        _text(canvas, layout, g, fs, reduce, _black, blur: blur, mode: BlendMode.dstOut, dy: dy);
      }
      canvas.restore();
    }

    shade(const RGBA(0.10, 0.07, 0.05, 0.50), fs * 0.032, 0);
    shade(const RGBA(0.08, 0.05, 0.04, 0.62), fs * 0.040, -fs * 0.045);
    // A gloss line just inside the top edges.
    canvas.saveLayer(bounds, Paint()..blendMode = BlendMode.srcATop);
    canvas.drawRect(bounds, Paint()..color = const RGBA(1, 1, 1, 0.60).color);
    for (final g in gaps) {
      _text(canvas, layout, g, fs, reduce, _black, blur: fs * 0.012, mode: BlendMode.dstOut, dy: fs * 0.048);
    }
    canvas.saveLayer(bounds, Paint()..blendMode = BlendMode.dstIn);
    for (final g in gaps) {
      _text(canvas, layout, g, fs, reduce, _black, blur: fs * 0.012, dy: fs * 0.014);
    }
    canvas.restore();
    canvas.restore();

    canvas.restore();
    canvas.restore();
  }

  static RGBA _quant(RGBA c) => RGBA(c.r, c.g, c.b, _q(c.a));

  // MARK: - Cables

  /// One cable's jacket as a lit cylinder: a contact shadow on whatever lies beneath, a dark rim,
  /// the body brightening toward the top, a diagonal weave on braided sleeves, and a glossy
  /// specular line. [depth] (0...1) darkens the cables lying deeper in the wall.
  void _strokeCableBody(Canvas canvas, Path path, double w, RGBA base, bool braided, double phase, double hit, double depth) {
    Paint style(RGBA c, double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.5, width)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = c.color;
    final col = base.mix(_black, depth * 0.50);
    canvas.drawPath(path.shift(Offset(0, w * 0.26)), style(const RGBA(0, 0, 0, 0.40), w * 1.22));
    canvas.drawPath(path, style(col.mix(_black, 0.58), w));
    canvas.drawPath(path.shift(Offset(0, -w * 0.07)), style(col, w * 0.70));
    // The lit upper band and the weave only show on the cables nearer the light.
    if (depth >= 0.5) {
      canvas.drawPath(path.shift(Offset(0, -w * 0.24)), style(RGBA(1, 1, 1, (0.30 + 0.12 * hit) * (1 - 0.5 * depth)), w * 0.08));
      return;
    }
    canvas.drawPath(path.shift(Offset(0, -w * 0.15)), style(col.mix(_white, 0.15 + 0.06 * hit), w * 0.30));
    if (braided && w > 5.5) {
      // Woven sleeve: fine diagonal ribs, dark in the weave.
      final rib = math.max(2.2, w * 0.30);
      final x0 = phase * 12;
      const dark = Color.fromRGBO(0, 0, 0, 0.24), clear = Color(0x00000000);
      canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * 0.78
            ..strokeCap = StrokeCap.butt
            ..strokeJoin = StrokeJoin.round
            ..shader = ui.Gradient.linear(
                Offset(x0, 0), Offset(x0 + rib * 1.8, rib * 0.9), const [dark, dark, clear, clear], const [0, 0.5, 0.5, 1], TileMode.repeated));
    }
    canvas.drawPath(path.shift(Offset(0, -w * 0.24)), style(RGBA(1, 1, 1, (0.30 + 0.12 * hit) * (1 - 0.5 * depth)), w * 0.08));
  }

  void _drawCableWall(Canvas canvas, List<_StratumCable> cables, List<_Gap> gaps, double W, double u, double t, _Palette pal,
      double musicHit, double motion, double detail,
      {required double pushRadius,
      required double pushScale,
      required int segments,
      required double depth,
      double fs = 0,
      List<_Band> bands = const []}) {
    final oneSide = bands.isNotEmpty;
    const margin = 44.0;
    final span = W + margin * 2;
    for (final cable in cables) {
      final pts = <Offset>[];
      final idleVib = math.sin(t * cable.speed + cable.phase) * cable.width * 0.14 * motion;
      final sagBase = math.sin(cable.phase * 1.7 + t * 0.35) * cable.sag;
      double base(double f) =>
          lerpD(cable.y0, cable.y1, f) +
          math.sin(f * math.pi) * (cable.sag + sagBase * 0.35) +
          math.sin(f * 8.0 + t * cable.speed + cable.phase) * (2.6 * u + 1.8 * u * musicHit) * motion +
          idleVib * math.sin(f * math.pi);
      // Cables lying over the words keep to one side of each row of words (the side they are on
      // at its middle) and clear its letters, bunching up against it.
      final sides = oneSide ? [for (final b in bands) base((b.mid + margin) / span) >= b.y ? 1.0 : -1.0] : const <double>[];
      for (var s = 0; s <= segments; s++) {
        final f = s / segments;
        final x = -margin + span * f;
        final baseY = base(f);
        var deflectY = 0.0;
        if (oneSide) {
          var y = baseY;
          for (var bi = 0; bi < bands.length; bi++) {
            final band = bands[bi];
            var h = 0.0, hit = 0.0;
            for (final gi in band.gaps) {
              final g = gaps[gi];
              final out = (x - g.center.dx).abs() - g.rect.width * 0.5 + fs * 0.12;
              final k = (1 - smoothstep(0, band.reach, out)) * g.open;
              if (k > h) {
                h = k;
                hit = g.hit;
              }
            }
            if (h <= 0.001) continue;
            final sign = sides[bi];
            final clear = (sign < 0 ? fs * 0.47 : fs * 0.66) + cable.width * 0.5;
            final o = sign * (y - band.y);
            final pushed = o >= 2 * clear ? o : clear + 0.5 * o.abs() * (o >= 0 ? 1 : 0.5);
            y = band.y + sign * (o + (pushed + 0.10 * clear * hit - o) * h * pushScale);
          }
          deflectY = y - baseY;
        } else {
          // Deeper cables bow up or down away from each opened word pocket.
          for (final g in gaps) {
            final dxWord = (x - g.center.dx).abs();
            final halfW = g.rect.width * 0.5 + 48 * u;
            if (dxWord < halfW) {
              final hx = 1 - smoothstep(halfW * 0.42, halfW, dxWord);
              final dy = baseY - g.center.dy;
              final ady = dy.abs();
              if (ady < pushRadius * 1.55) {
                final sign = dy >= 0 ? 1.0 : -1.0;
                final fall = math.exp(-math.pow(ady / math.max(1, pushRadius), 2.0) * 0.85);
                final bump = (pushRadius * 0.86 + cable.width * 0.45) * pushScale * fall * hx * g.open * (1 + 0.12 * g.hit);
                deflectY += sign * bump;
              }
            }
          }
        }
        pts.add(Offset(x, baseY + deflectY));
      }

      final path = _smoothOpenPath(pts);
      final w = cable.width;
      final baseCol = pal.jacketOf(cable.colorSlot);
      final mainCol = baseCol.mix(pal.hot, cable.colorSlot == 2 ? 0.20 + 0.08 * musicHit : 0.03);
      _strokeCableBody(canvas, path, w, mainCol, cable.braided && detail > 0.7, cable.phase, musicHit, depth);

      // Brushed steel collar clamping select cables.
      if (cable.clamped && pts.length >= 4) {
        final idx = math.min(pts.length - 2, math.max(1, (cable.clampU * (pts.length - 1)).toInt()));
        final pA = pts[idx], pB = pts[idx + 1];
        final ang = math.atan2(pB.dy - pA.dy, pB.dx - pA.dx);
        final cw = math.max(8.0, w * 0.78), ch = w * 1.24;
        canvas.save();
        canvas.translate(pA.dx, pA.dy);
        canvas.rotate(ang);
        final collar = RRect.fromRectAndRadius(Rect.fromLTWH(-cw * 0.5, -ch * 0.5, cw, ch), Radius.circular(cw * 0.22));
        canvas.drawRRect(collar.shift(Offset(0, w * 0.22)), Paint()..color = const RGBA(0, 0, 0, 0.40).color);
        canvas.drawRRect(
            collar,
            Paint()
              ..shader = ui.Gradient.linear(Offset(0, -ch * 0.5), Offset(0, ch * 0.5), [
                pal.steel.mix(_Palette.cream, 0.30).color,
                pal.steel.color,
                pal.rackDark.color,
                pal.rackDark.mix(_black, 0.4).color,
              ], const [0, 1 / 3, 2 / 3, 1]));
        canvas.drawRRect(
            collar,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = math.max(0.7, 1.0 * u)
              ..color = const RGBA(0, 0, 0, 0.65).color);
        canvas.restore();
      }
    }
  }

  static Path _smoothOpenPath(List<Offset> pts) {
    final n = pts.length;
    final p = Path();
    if (n < 2) return p;
    p.moveTo(pts[0].dx, pts[0].dy);
    if (n == 2) {
      p.lineTo(pts[1].dx, pts[1].dy);
      return p;
    }
    for (var i = 0; i < n - 1; i++) {
      final p0 = pts[math.max(0, i - 1)], p1 = pts[i], p2 = pts[i + 1], p3 = pts[math.min(n - 1, i + 2)];
      p.cubicTo(p1.dx + (p2.dx - p0.dx) / 6, p1.dy + (p2.dy - p0.dy) / 6, p2.dx - (p3.dx - p1.dx) / 6, p2.dy - (p3.dy - p1.dy) / 6,
          p2.dx, p2.dy);
    }
    return p;
  }
}
