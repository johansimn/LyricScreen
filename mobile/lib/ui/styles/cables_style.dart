import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../color_utils.dart';
import 'effect_stage.dart';
import 'glyph_fx.dart';
import 'mac_kit.dart' show FrameAnimating, FrameDemand, FrameIdle, MacShownFrame, macDemandDue;
import 'style_paint_utils.dart';

/// Cables: dozens of stacked industrial, braided, coaxial and fiber-optic cables blanket the
/// frame across three overlapping depth strata. As each line approaches, heavy cable bundles
/// physically flex, bow and bunch above and below the word channels while dense foreground cables
/// split open into glowing negative-space gaps forming the words themselves before snapping back
/// over the rack.
class CablesStage extends StatefulWidget {
  const CablesStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  State<CablesStage> createState() => _CablesStageState();
}

/// The stage's picture and frame demand at song time t, for tests.
@visibleForTesting
({void Function(Canvas canvas, Size size, double t) paint, FrameDemand Function(double t) demand}) debugCablesFrames(EffectStageArgs args) {
  final layout = _cablesLayoutFor(args);
  return (
    paint: (canvas, size, t) =>
        _CablesPainter(args: args.atTime(t), layout: layout, shown: MacShownFrame()).paint(canvas, size),
    demand: (t) => layout.demand(t, reduceMotion: args.settings.reduceMotion, lowPower: args.preview),
  );
}

class _CablesStageState extends State<CablesStage> {
  final _shown = MacShownFrame();

  @override
  Widget build(BuildContext context) {
    final args = widget.args;
    final layout = _cablesLayoutFor(args);
    return RepaintBoundary(
      child: SizedBox(
        width: args.canvas.width,
        height: args.canvas.height,
        child: CustomPaint(
          size: args.canvas,
          painter: _CablesPainter(args: args, layout: layout, shown: _shown),
        ),
      ),
    );
  }
}

const double _enterLead = 0.58;
const double _exitTail = 0.78;

class _StratumCable {
  const _StratumCable({
    required this.y0,
    required this.y1,
    required this.sag,
    required this.width,
    required this.phase,
    required this.speed,
    required this.colorSlot,
    required this.braided,
    required this.clamped,
    required this.clampU,
  });

  final double y0;
  final double y1;
  final double sag;
  final double width;
  final double phase;
  final double speed;
  final int colorSlot;
  final bool braided;
  final bool clamped;
  final double clampU;
}

class _CablesLayout {
  const _CablesLayout({
    required this.lines,
    required this.truss,
    required this.trunks,
    required this.surface,
    required this.width,
    required this.height,
    required this.unit,
    required this.fontSize,
    required this.lineHeight,
    required this.fontFamily,
    required this.firstEvent,
    required this.lastEvent,
  });

  final List<WrappedLyricLine> lines;
  final List<_StratumCable> truss;
  final List<_StratumCable> trunks;
  final List<_StratumCable> surface;
  final double width;
  final double height;
  final double unit;
  final double fontSize;
  final double lineHeight;
  final String? fontFamily;
  final double firstEvent;
  final double lastEvent;

  /// CablesStyle.demand: asleep before the first line's lead-in and after the last one's tail.
  FrameDemand demand(double t, {required bool reduceMotion, required bool lowPower}) {
    if (lines.isEmpty) return const FrameIdle(null);
    if (t < firstEvent) return FrameIdle(firstEvent);
    if (t > lastEvent) return const FrameIdle(null);
    return FrameAnimating(reduceMotion ? 30 : (lowPower ? 60 : 120));
  }
}

final Map<String, _CablesLayout> _cablesLayoutCache = <String, _CablesLayout>{};

_CablesLayout _cablesLayoutFor(EffectStageArgs args) {
  final W = args.canvas.width;
  final H = args.canvas.height;
  final key = '${W.toStringAsFixed(1)}x${H.toStringAsFixed(1)}|'
      '${args.settings.textScale.toStringAsFixed(2)}|${args.settings.font.name}|'
      '${args.preview ? 1 : 0}|${args.settings.reduceMotion ? 1 : 0}|'
      '${identityHashCode(args.lyrics)}';
  final hit = _cablesLayoutCache[key];
  if (hit != null) return hit;

  final unit = math.max(math.min(W / 1512.0, H / 560.0), 0.18);
  final full = !args.preview;
  final reduce = args.settings.reduceMotion;
  // 1.1.27: EffectBuilder at 84 pt (76 in previews), the user's lyric font in bold, 1.26 leading.
  final maxContent = full ? math.max(0.3, math.min(math.min(W / 1100, H / 760), 1.35)) : double.infinity;
  final fs = macEffectFontSize(full ? 84 : 76, args.canvas, preview: !args.fullScreen, sizeScale: args.settings.textScale) *
      (maxContent > 1.2 ? 0.94 : 1.0);
  final lineHeight = fs * 1.26;
  final family = args.settings.font.family;

  final wrapped = wrapLyrics(
    args.lyrics,
    fontSize: fs,
    maxWidth: W * (args.preview ? 0.78 : 0.80),
    fontFamily: family,
    weight: FontWeight.w700,
  );

  const seed = 0xCA81E5;
  double rng(int i, int ch) => hashUnit(i, ch, wrapped.length, seed);

  // Stratum 0: deep crossed diagonal truss cables behind the trunks.
  final trussCount = reduce ? 10 : (full ? 24 : 14);
  final truss = <_StratumCable>[];
  for (var i = 0; i < trussCount; i++) {
    final down = i.isEven;
    final baseY = (i + 0.4) / trussCount * H;
    final slant = (down ? 1 : -1) * H * (0.09 + 0.16 * rng(i, 1));
    truss.add(_StratumCable(
      y0: baseY - slant,
      y1: baseY + slant,
      sag: (rng(i, 2) - 0.5) * H * 0.08,
      width: math.max(2.6, (5.5 + 9.0 * rng(i, 3)) * unit),
      phase: rng(i, 4) * math.pi * 2,
      speed: 0.25 + 0.35 * rng(i, 5),
      colorSlot: i % 6,
      braided: i % 4 == 0,
      clamped: false,
      clampU: 0.5,
    ));
  }

  // Stratum 1: heavy industrial trunks that noticeably bow around open word pockets.
  final trunkCount = reduce ? 14 : (full ? 32 : 18);
  final trunks = <_StratumCable>[];
  for (var i = 0; i < trunkCount; i++) {
    final yBase = ((i + 0.5) / trunkCount) * (H * 1.06) - H * 0.03;
    final tilt = (rng(i, 11) - 0.5) * H * 0.055;
    trunks.add(_StratumCable(
      y0: yBase - tilt,
      y1: yBase + tilt,
      sag: (rng(i, 12) - 0.5) * H * 0.06,
      width: math.max(4.0, (9.5 + 11.5 * rng(i, 13)) * unit),
      phase: rng(i, 14) * math.pi * 2,
      speed: 0.32 + 0.40 * rng(i, 15),
      colorSlot: (i * 5 + 1) % 6,
      braided: i % 2 == 0,
      clamped: i % 6 == 0,
      clampU: 0.16 + 0.68 * rng(i, 16),
    ));
  }

  // Stratum 2: dense foreground surface cable mat partitioned straight by letter cutouts.
  final surfaceCount = reduce ? 18 : (full ? 42 : 24);
  final surface = <_StratumCable>[];
  for (var i = 0; i < surfaceCount; i++) {
    final yBase = ((i + 0.5) / surfaceCount) * (H * 1.04) - H * 0.02;
    final tilt = (rng(i, 21) - 0.5) * H * 0.032;
    surface.add(_StratumCable(
      y0: yBase - tilt,
      y1: yBase + tilt,
      sag: (rng(i, 22) - 0.5) * H * 0.038,
      width: math.max(3.2, (7.0 + 9.0 * rng(i, 23)) * unit),
      phase: rng(i, 24) * math.pi * 2,
      speed: 0.42 + 0.53 * rng(i, 25),
      colorSlot: (i * 7 + 2) % 6,
      braided: i % 3 != 1,
      clamped: i % 5 == 0,
      clampU: 0.18 + 0.64 * rng(i, 26),
    ));
  }

  final built = _CablesLayout(
    lines: wrapped,
    truss: truss,
    trunks: trunks,
    surface: surface,
    width: W,
    height: H,
    unit: unit,
    fontSize: fs,
    lineHeight: lineHeight,
    fontFamily: family,
    firstEvent: (wrapped.isEmpty ? 0.0 : wrapped.first.start) - _enterLead - 0.3,
    lastEvent: (wrapped.isEmpty ? 0.0 : math.max(wrapped.last.end, wrapped.last.lastWordEnd)) + _exitTail + 0.4,
  );
  if (_cablesLayoutCache.length >= 4) {
    _cablesLayoutCache.remove(_cablesLayoutCache.keys.first);
  }
  _cablesLayoutCache[key] = built;
  return built;
}

class _CablesPalette {
  const _CablesPalette({
    required this.backplane,
    required this.rackDark,
    required this.steel,
    required this.rubber,
    required this.slate,
    required this.copper,
    required this.hot,
    required this.second,
    required this.cream,
    required this.arc,
  });

  final Color backplane;
  final Color rackDark;
  final Color steel;
  final Color rubber;
  final Color slate;
  final Color copper;
  final Color hot;
  final Color second;
  final Color cream;
  final Color arc;

  factory _CablesPalette.fromArgs(EffectStageArgs args) {
    final h = args.colors.highlight.color.withValues(alpha: 1);
    final s = args.colors.secondary.color.withValues(alpha: 1);
    final bg = args.albumBackground;
    final sh = bg?.shadow.color ?? const Color(0xFF040507);
    final su = bg?.surface.color ?? const Color(0xFF0B0E13);
    final hot = _boostSaturation(h, 0.72, 1.0);
    final secHsv = HSVColor.fromColor(s);
    final sec = (secHsv.value < 0.28 ? HSVColor.fromColor(hot).withHue((HSVColor.fromColor(hot).hue + 130) % 360).toColor() : s);
    final second = _boostSaturation(sec, 0.64, 0.98);
    const cream = Color(0xFFFAF5EB);
    return _CablesPalette(
      backplane: mixColor(sh, const Color(0xFF030305), 0.72),
      rackDark: mixColor(sh, const Color(0xFF060709), 0.65),
      steel: mixColor(su, const Color(0xFF3D4557), 0.56),
      rubber: mixColor(const Color(0xFF13161B), sh, 0.30),
      slate: mixColor(const Color(0xFF242B38), su, 0.35),
      copper: mixColor(const Color(0xFFAD6638), hot, 0.24),
      hot: hot,
      second: second,
      cream: cream,
      arc: mixColor(hot, cream, 0.48),
    );
  }

  static Color _boostSaturation(Color c, double minSat, double value) {
    final hsv = HSVColor.fromColor(c);
    return hsv.withSaturation(math.max(hsv.saturation, minSat)).withValue(value).toColor();
  }

  Color jacket(int slot) {
    switch (slot % 6) {
      case 0:
        return rubber;
      case 1:
        return slate;
      case 2:
        return mixColor(hot, rubber, 0.42);
      case 3:
        return mixColor(second, rubber, 0.46);
      case 4:
        return mixColor(copper, rubber, 0.40);
      default:
        return mixColor(steel, rubber, 0.52);
    }
  }
}

class _GapAnchor {
  const _GapAnchor({
    required this.index,
    required this.lineIndex,
    required this.word,
    required this.center,
    required this.rect,
    required this.open,
    required this.active,
    required this.progress,
    required this.hit,
    required this.alpha,
  });

  final int index;
  final int lineIndex;
  final LyricWord word;
  final Offset center;
  final Rect rect;
  final double open;
  final double active;
  final double progress;
  final double hit;
  final double alpha;
}

class _CablesPainter extends CustomPainter {
  const _CablesPainter({required this.args, required this.layout, required this.shown});

  final EffectStageArgs args;
  final _CablesLayout layout;
  final MacShownFrame shown;

  @override
  void paint(Canvas canvas, Size size) {
    shown.t = args.time;
    final W = size.width;
    final H = size.height;
    if (W < 2 || H < 2) return;
    final pal = _CablesPalette.fromArgs(args);
    final t = args.time;
    final u = layout.unit;
    final fs = layout.fontSize;
    final reduce = args.settings.reduceMotion;
    final motion = reduce ? 0.25 : 1.0;
    final full = !args.preview;
    final cy = H * 0.50;

    // 1. Dark anodized chassis rack backplane.
    final fullRect = Offset.zero & size;
    canvas.drawRect(
      fullRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [pal.backplane, pal.rackDark, pal.backplane],
        ).createShader(fullRect),
    );

    // Subtle rack traces running behind the cable mat.
    var energy = 0.0;
    final gaps = <_GapAnchor>[];
    final lines = layout.lines;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final nextStart = i + 1 < lines.length ? lines[i + 1].start : double.infinity;
      final leaveAt = math.min(nextStart, math.max(line.end, line.lastWordEnd + 0.12));
      if (t < line.start - _enterLead || t > leaveAt + _exitTail) continue;
      final appear = smoothstep(line.start - _enterLead, line.start + 0.12, t);
      final leave = t >= leaveAt ? smoothstep(leaveAt, leaveAt + _exitTail, t) : 0.0;
      final presence = appear * (1 - leave);
      if (presence <= 0.004) continue;
      final shift = reduce ? 0.0 : (leave - (1 - appear)) * layout.lineHeight * 0.52;
      final leaveClose = clamp01(leave * 1.25);
      final rowTop = cy + shift - (line.rows - 1) * layout.lineHeight * 0.5;

      for (final w in line.words) {
        final age = t - w.word.start;
        final emerge = smoothstep(-_enterLead, 0.06, age);
        final open = emerge * (1 - easeInOutCubic(leaveClose)) * presence;
        if (open <= 0.004) continue;
        final activeEnd = math.max(w.word.end, w.word.start + 0.16);
        final active =
            smoothstep(-0.08, 0.08, age) * (1 - smoothstep(activeEnd - 0.04, activeEnd + 0.26, t));
        final burst = age >= 0 ? smoothstep(0, 0.06, age) * math.exp(-age / 0.28) : 0.0;
        energy = math.max(energy, active * 0.72 + burst * 0.85);
        final center = Offset(W * 0.5 + w.x + w.width * 0.5, rowTop + w.row * layout.lineHeight);
        final rect = Rect.fromCenter(center: center, width: w.width + fs * 0.36, height: fs * 1.16);
        gaps.add(_GapAnchor(
          index: w.index,
          lineIndex: line.index,
          word: w.word,
          center: center,
          rect: rect,
          open: open,
          active: active * presence,
          progress: w.word.progressAt(t),
          hit: burst * presence,
          alpha: presence * emerge,
        ));
      }
    }

    final musicHit = energy * motion;

    // 2. Chassis bus lines + radiant bay illumination inside parted pockets.
    final busPaint = Paint()
      ..color = withA(pal.steel, 0.10 + 0.06 * musicHit)
      ..strokeWidth = math.max(0.7, 1.0 * u);
    for (var i = 1; i < 7; i++) {
      final y = H * i / 7;
      canvas.drawLine(Offset(0, y), Offset(W, y), busPaint);
    }
    for (final g in gaps) {
      final rx = g.rect.width * 0.74;
      final ry = fs * 1.45;
      final strength = g.open * (0.26 + 0.34 * g.active + 0.25 * g.hit);
      if (strength <= 0.01) continue;
      canvas.drawOval(
        Rect.fromCenter(center: g.center, width: rx * 2, height: ry * 2),
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = RadialGradient(
            colors: [
              withA(mixColor(pal.hot, pal.cream, 0.24), math.min(1, strength)),
              withA(pal.second, math.min(1, strength * 0.42)),
              Colors.transparent,
            ],
            stops: const [0, 0.52, 1],
          ).createShader(Rect.fromCenter(center: g.center, width: rx * 2, height: ry * 2)),
      );
    }

    // 3. Stratum 0: Deep diagonal truss cables flexing softly away from word pockets.
    _drawCableWall(
      canvas,
      cables: layout.truss,
      gaps: gaps,
      W: W,
      u: u,
      t: t,
      pal: pal,
      musicHit: musicHit,
      motion: motion,
      rich: full && !reduce,
      pushRadius: math.max(fs * 0.92, 24),
      pushScale: 0.72,
      segments: full ? 18 : 12,
    );

    // 4. Stratum 1: Heavy trunks visibly bowing & pilling above and below active pockets.
    _drawCableWall(
      canvas,
      cables: layout.trunks,
      gaps: gaps,
      W: W,
      u: u,
      t: t,
      pal: pal,
      musicHit: musicHit,
      motion: motion,
      rich: full && !reduce,
      pushRadius: math.max(fs * 1.05, 30),
      pushScale: 1.08,
      segments: full ? 22 : 14,
    );

    // 5. Recessed backlit letter wells lying beneath the foreground surface cable mat.
    _drawBacklitWells(canvas, gaps: gaps, fs: fs);

    // 6. Stratum 2: Dense surface cable wall partitioned into negative-space lyric gaps (`dstOut`).
    canvas.saveLayer(fullRect, Paint());
    _drawCableWall(
      canvas,
      cables: layout.surface,
      gaps: gaps,
      W: W,
      u: u,
      t: t,
      pal: pal,
      musicHit: musicHit,
      motion: motion,
      rich: full && !reduce,
      pushRadius: math.max(fs * 0.68, 20),
      pushScale: 0.56,
      segments: full ? 24 : 16,
    );
    for (final g in gaps) {
      final punchScaleY = clamp01(easeOutCubic(g.open) * 1.12);
      if (punchScaleY <= 0.02) continue;
      final text = g.word.display;
      final tpProbe = _wordPainter(text, fs, Paint()..color = Colors.white);
      final wW = tpProbe.width;
      final wH = tpProbe.height;
      tpProbe.dispose();
      final origin = Offset(-wW / 2, -wH / 2);

      canvas.save();
      canvas.translate(g.center.dx, g.center.dy);
      canvas.scale(1.0, punchScaleY);

      // Cut rubber jacket rim around the parted word opening.
      final rimDark = _wordPainter(
        text,
        fs,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(2.4, fs * 0.145)
          ..strokeJoin = StrokeJoin.round
          ..color = Colors.black.withValues(alpha: 0.95 * g.alpha),
      );
      rimDark.paint(canvas, origin);
      rimDark.dispose();

      final rimBevel = _wordPainter(
        text,
        fs,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.2, fs * 0.058)
          ..strokeJoin = StrokeJoin.round
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              withA(mixColor(pal.steel, pal.cream, 0.35), 0.72 * g.alpha),
              withA(pal.copper, 0.45 * g.alpha),
              withA(pal.steel, 0.55 * g.alpha),
            ],
          ).createShader(Rect.fromLTWH(-wW / 2, -wH / 2, wW, wH)),
      );
      rimBevel.paint(canvas, origin);
      rimBevel.dispose();

      final rimHot = _wordPainter(
        text,
        fs,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.8, fs * 0.024)
          ..strokeJoin = StrokeJoin.round
          ..color = withA(mixColor(pal.hot, pal.cream, 0.42), (0.28 + 0.52 * g.active) * g.alpha),
      );
      rimHot.paint(canvas, origin);
      rimHot.dispose();

      // Carve the exact letter cutout through Stratum 2 so the glowing cavity word shines through.
      final cutBounds = Rect.fromCenter(center: Offset.zero, width: wW + fs * 0.4, height: wH + fs * 0.4);
      canvas.saveLayer(cutBounds, Paint()..blendMode = BlendMode.dstOut);
      final punchTp = _wordPainter(
        text,
        fs,
        Paint()..color = Colors.black.withValues(alpha: math.min(1.0, g.open * 1.35)),
      );
      punchTp.paint(canvas, origin);
      punchTp.dispose();
      canvas.restore();

      canvas.restore();
    }
    canvas.restore();

    // 7. Active edge spill & ionized sparks along opened cable shoulders.
    for (final g in gaps) {
      final punchScaleY = clamp01(easeOutCubic(g.open) * 1.12);
      if (punchScaleY <= 0.02) continue;
      if (g.active > 0.03 || g.hit > 0.03) {
        final text = g.word.display;
        final tp = _wordPainter(
          text,
          fs,
          Paint()
            ..blendMode = BlendMode.plus
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.8, fs * 0.032)
            ..strokeJoin = StrokeJoin.round
            ..color = withA(pal.arc, math.min(1, (0.28 * g.active + 0.38 * g.hit) * g.alpha)),
        );
        canvas.save();
        canvas.translate(g.center.dx, g.center.dy);
        canvas.scale(1.0, punchScaleY);
        tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
        canvas.restore();
        tp.dispose();
      }
      final age = t - g.word.start;
      if (!reduce && age >= -0.06 && age < 0.32) {
        final norm = clamp01((age + 0.06) / 0.38);
        final sparkA = math.sin(norm * math.pi) * g.alpha;
        for (var k = 0; k < 8; k++) {
          final h0 = hashUnit(g.index, k, g.lineIndex + 11, 0x59A4C);
          final h1 = hashUnit(g.index, k, g.lineIndex + 29, 0x59A4C);
          final h2 = hashUnit(g.index, k, g.lineIndex + 47, 0x59A4C);
          final sx = g.center.dx + (h0 - 0.5) * g.rect.width * 0.78;
          final side = k.isEven ? -1.0 : 1.0;
          final sy = g.center.dy + side * fs * (0.44 + 0.22 * h1 + norm * 0.14);
          final r = math.max(0.8, (1.1 + 1.5 * h2) * u * (1 - 0.5 * norm));
          canvas.drawCircle(
            Offset(sx, sy),
            r,
            Paint()
              ..blendMode = BlendMode.plus
              ..color = withA(pal.arc, sparkA * 0.85),
          );
        }
      }
    }
  }

  TextPainter _wordPainter(String text, double fs, Paint foreground) {
    return TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fs,
          fontWeight: FontWeight.w700,
          fontFamily: layout.fontFamily,
          height: 1.02,
          foreground: foreground,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
  }

  void _drawBacklitWells(Canvas canvas, {required List<_GapAnchor> gaps, required double fs}) {
    final pal = _CablesPalette.fromArgs(args);
    for (final g in gaps) {
      final punchScaleY = clamp01(easeOutCubic(g.open) * 1.12);
      if (punchScaleY <= 0.02) continue;
      final text = g.word.display;
      final probe = _wordPainter(text, fs, Paint()..color = Colors.white);
      final wW = probe.width;
      final wH = probe.height;
      probe.dispose();
      final origin = Offset(-wW / 2, -wH / 2);

      canvas.save();
      canvas.translate(g.center.dx, g.center.dy);
      canvas.scale(1.0, punchScaleY);

      final underGlow = _wordPainter(
        text,
        fs,
        Paint()
          ..blendMode = BlendMode.plus
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(2.0, fs * 0.20)
          ..strokeJoin = StrokeJoin.round
          ..color = withA(pal.hot, (0.20 + 0.34 * g.active + 0.22 * g.hit) * g.open),
      );
      underGlow.paint(canvas, origin);
      underGlow.dispose();

      final unlit = withA(mixColor(pal.hot, pal.steel, 0.48), 0.74 * g.alpha);
      final lit = withA(mixColor(pal.cream, pal.hot, 0.18 - 0.12 * g.hit), math.min(1, (0.96 + 0.08 * g.active) * g.alpha));

      final pocketShadow = _wordPainter(text, fs, Paint()..color = Colors.black.withValues(alpha: 0.55 * g.alpha));
      pocketShadow.paint(canvas, origin + Offset(0, fs * 0.032));
      pocketShadow.dispose();

      final unlitTp = _wordPainter(text, fs, Paint()..color = unlit);
      unlitTp.paint(canvas, origin);
      unlitTp.dispose();

      if (g.progress > 0.001) {
        final feather = math.max(3.0, fs * 0.12);
        canvas.save();
        canvas.clipRect(Rect.fromLTRB(-wW / 2 - feather, -wH / 2 - fs * 0.2,
            -wW / 2 + (wW + feather * 2) * g.progress, wH / 2 + fs * 0.2));
        final litTp = _wordPainter(text, fs, Paint()..color = lit);
        litTp.paint(canvas, origin);
        litTp.dispose();
        canvas.restore();
      }
      final topSheen = _wordPainter(
        text,
        fs,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [withA(pal.cream, (0.24 + 0.34 * g.active) * g.alpha), Colors.transparent],
            stops: const [0.0, 0.46],
          ).createShader(Rect.fromLTWH(-wW / 2, -wH / 2, wW, wH)),
      );
      topSheen.paint(canvas, origin);
      topSheen.dispose();
      canvas.restore();
    }
  }

  void _drawCableWall(
    Canvas canvas, {
    required List<_StratumCable> cables,
    required List<_GapAnchor> gaps,
    required double W,
    required double u,
    required double t,
    required _CablesPalette pal,
    required double musicHit,
    required double motion,
    required bool rich,
    required double pushRadius,
    required double pushScale,
    required int segments,
  }) {
    const margin = 44.0;
    final span = W + margin * 2;
    for (final cable in cables) {
      final pts = <Offset>[];
      final idleVib = math.sin(t * cable.speed + cable.phase) * cable.width * 0.14 * motion;
      final sagBase = math.sin(cable.phase * 1.7 + t * 0.35) * cable.sag;

      for (var s = 0; s <= segments; s++) {
        final f = s / segments;
        final x = -margin + span * f;
        final baseY = cable.y0 +
            (cable.y1 - cable.y0) * f +
            math.sin(f * math.pi) * (cable.sag + sagBase * 0.35) +
            math.sin(f * 8.0 + t * cable.speed + cable.phase) * (2.6 * u + 1.8 * u * musicHit) * motion +
            idleVib * math.sin(f * math.pi);
        var deflectY = 0.0;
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
        pts.add(Offset(x, baseY + deflectY));
      }

      final path = _smoothOpenPath(pts);
      final w = cable.width;
      final baseCol = pal.jacket(cable.colorSlot);
      final tintBoost = 0.08 * musicHit;
      final mainCol = mixColor(baseCol, pal.hot, cable.colorSlot == 2 ? 0.20 + tintBoost : 0.03);
      final hiCol = mixColor(mainCol, pal.cream, 0.34 + 0.12 * musicHit);

      // Contact shadow.
      canvas.drawPath(
        path.shift(Offset(0, math.max(1.5, w * 0.24))),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = w * 1.16
          ..color = Colors.black.withValues(alpha: 0.62),
      );
      // Rubber outer core + jacket volume.
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = w
          ..color = mixColor(mainCol, pal.backplane, 0.48),
      );
      canvas.drawPath(
        path.shift(Offset(0, -w * 0.07)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = math.max(1.0, w * 0.72)
          ..color = mainCol,
      );
      // Specular top ridge.
      canvas.drawPath(
        path.shift(Offset(0, -w * 0.23)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = math.max(0.7, w * 0.16)
          ..color = withA(hiCol, 0.32 + 0.16 * musicHit),
      );
      // Optional collar clamp.
      if (rich && cable.clamped && pts.length >= 4) {
        final idx = (cable.clampU * (pts.length - 1)).round().clamp(1, pts.length - 2);
        final pA = pts[idx], pB = pts[idx + 1];
        final ang = math.atan2(pB.dy - pA.dy, pB.dx - pA.dx);
        final cw = math.max(8.0, w * 0.78), ch = w * 1.24;
        final collar = Rect.fromCenter(center: Offset.zero, width: cw, height: ch);
        canvas.save();
        canvas.translate(pA.dx, pA.dy);
        canvas.rotate(ang);
        final rr = RRect.fromRectAndRadius(collar, Radius.circular(cw * 0.22));
        canvas.drawRRect(
          rr,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [pal.steel, pal.rackDark, mixColor(pal.steel, pal.cream, 0.25), pal.rackDark],
            ).createShader(collar),
        );
        canvas.drawRRect(
          rr,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.7, 1.0 * u)
            ..color = Colors.black.withValues(alpha: 0.65),
        );
        canvas.restore();
      }
    }
  }

  Path _smoothOpenPath(List<Offset> pts) {
    final p = Path();
    if (pts.length < 2) return p;
    p.moveTo(pts.first.dx, pts.first.dy);
    if (pts.length == 2) {
      p.lineTo(pts[1].dx, pts[1].dy);
      return p;
    }
    for (var i = 0; i < pts.length - 1; i++) {
      final p0 = pts[math.max(0, i - 1)];
      final p1 = pts[i];
      final p2 = pts[i + 1];
      final p3 = pts[math.min(pts.length - 1, i + 2)];
      final c1 = Offset(p1.dx + (p2.dx - p0.dx) / 6, p1.dy + (p2.dy - p0.dy) / 6);
      final c2 = Offset(p2.dx - (p3.dx - p1.dx) / 6, p2.dy - (p3.dy - p1.dy) / 6);
      p.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
    }
    return p;
  }

  @override
  bool shouldRepaint(covariant _CablesPainter oldDelegate) {
    if (oldDelegate.args.lineIndex != args.lineIndex ||
      oldDelegate.args.colors != args.colors ||
      oldDelegate.args.albumBackground != args.albumBackground ||
      oldDelegate.args.canvas != args.canvas ||
      oldDelegate.args.preview != args.preview ||
      oldDelegate.args.settings.reduceMotion != args.settings.reduceMotion ||
      oldDelegate.args.settings.font != args.settings.font ||
      oldDelegate.args.settings.textScale != args.settings.textScale ||
        oldDelegate.layout != layout) {
      return true;
    }
    // The Mac's frame driver: sleep while CablesStyle.demand says nothing moves.
    final last = shown.t;
    final rm = args.settings.reduceMotion;
    return last == null ||
        macDemandDue((at) => layout.demand(at, reduceMotion: rm, lowPower: args.preview), rm, last, args.time);
  }
}
