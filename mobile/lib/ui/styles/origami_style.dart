import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/album_colors.dart';
import '../../core/models.dart';
import '../color_utils.dart';
import 'effect_stage.dart';

/// Origami: each word unfolds from a folded paper sheet into faceted letters. Creases, grain,
/// lit paper edges and soft shadows use the album palette. Finished lines fold into a crane.
class OrigamiStage extends StatelessWidget {
  const OrigamiStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) {
    final layout = _OrigamiLayout.forArgs(args);
    _OrigamiLayout? previous;
    if (args.lineIndex > 0) {
      final prev = _OrigamiLayout.forArgs(args, lineIndexOverride: args.lineIndex - 1);
      if (args.time < prev.exit + _exitTime + 1.0) previous = prev;
    }
    final palette = _OrigamiPalette(args.colors);
    return SizedBox.expand(
      child: CustomPaint(
        painter: _OrigamiPainter(
          layout: layout,
          previous: previous,
          time: args.time,
          palette: palette,
          unit: layout.unit,
          reduceMotion: args.settings.reduceMotion,
          lowPower: args.preview || args.settings.reduceMotion,
          preview: args.preview,
        ),
      ),
    );
  }
}

const double _enterLead = 0.72;
const double _wordLead = 0.64;
const double _foldTime = 0.62;
const double _exitTime = 0.68;

class _OrigamiPalette {
  _OrigamiPalette(LyricColors c)
      : text = c.text.color,
        highlight = c.highlight.color,
        secondary = c.secondary.color {
    paperLight = Color.lerp(Colors.white, text, 0.28)!;
    paperMid = Color.lerp(text, highlight, 0.22)!;
    paperWarm = Color.lerp(highlight, Colors.white, 0.30)!;
    paperDeep = Color.lerp(highlight, Colors.black, 0.46)!;
  }

  final Color text;
  final Color highlight;
  final Color secondary;
  late final Color paperLight;
  late final Color paperMid;
  late final Color paperWarm;
  late final Color paperDeep;
}

class _GrainLine {
  const _GrainLine(this.a, this.b, this.light);
  final Offset a;
  final Offset b;
  final bool light;
}

class _OrigamiWord {
  _OrigamiWord({
    required this.text,
    required this.start,
    required this.end,
    required this.width,
    required this.height,
    required this.center,
    required this.phase,
    required this.grain,
    required this.basePainter,
    required this.glowPainter,
    required this.shadowPainter,
    required this.edgePainter,
    required this.thicknessPainter,
  });

  final String text;
  final double start;
  final double end;
  final double width;
  final double height;
  final Offset center;
  final double phase;
  final List<_GrainLine> grain;
  final TextPainter basePainter;
  final TextPainter glowPainter;
  final TextPainter shadowPainter;
  final TextPainter edgePainter;
  final TextPainter thicknessPainter;
}

class _OrigamiLayout {
  _OrigamiLayout({
    required this.key,
    required this.lineIndex,
    required this.words,
    required this.enter,
    required this.exit,
    required this.unit,
    required this.fontSize,
    required this.size,
  });

  final String key;
  final int lineIndex;
  final List<_OrigamiWord> words;
  final double enter;
  final double exit;
  final double unit;
  final double fontSize;
  final Size size;

  static final Map<String, _OrigamiLayout> _cache = {};

  static String _key(EffectStageArgs args, int lineIndex) {
    final c = args.colors;
    return '${identityHashCode(args.lyrics)}|$lineIndex|${args.canvas.width.toStringAsFixed(1)}x${args.canvas.height.toStringAsFixed(1)}'
        '|${args.settings.textScale.toStringAsFixed(3)}|${args.settings.font.name}|${args.preview}'
        '|${c.text.argb}|${c.highlight.argb}|${c.secondary.argb}';
  }

  static _OrigamiLayout forArgs(EffectStageArgs args, {int? lineIndexOverride}) {
    final index = lineIndexOverride ?? args.lineIndex;
    final key = _key(args, index);
    final hit = _cache[key];
    if (hit != null) return hit;
    final built = _build(args, index, key);
    if (_cache.length > 10) _cache.remove(_cache.keys.first);
    _cache[key] = built;
    return built;
  }

  static _OrigamiLayout _build(EffectStageArgs args, int lineIndex, String key) {
    final canvas = args.canvas;
    final preview = args.preview;
    final settings = args.settings;
    final line = args.lyrics.lines[lineIndex];
    final nextLine = lineIndex + 1 < args.lyrics.lines.length ? args.lyrics.lines[lineIndex + 1] : null;
    final base = preview ? math.min(canvas.width * 0.16, canvas.height * 0.24) : math.min(canvas.width * 0.15, canvas.height * 0.20);
    final fontSize = (base * (preview ? 1.0 : settings.textScale)).clamp(11.0, 64.0).toDouble();
    final unit = fontSize / 40.0;
    final family = settings.font.family;
    final palette = _OrigamiPalette(args.colors);
    final space = fontSize * 0.28;

    final rawWords = line.words.where((w) => w.display.isNotEmpty).toList();
    final list = rawWords.isEmpty ? <LyricWord>[LyricWord(text: line.displayText, start: line.start, end: line.end)] : rawWords;
    final painters = <({TextPainter base, TextPainter glow, TextPainter shadow, TextPainter edge, TextPainter thickness})>[];
    final widths = <double>[];
    final heights = <double>[];
    for (final w in list) {
      TextPainter make({
        required Color color,
        required List<Shadow> shadows,
      }) {
        final tp = TextPainter(
          text: TextSpan(
            text: w.display,
            style: TextStyle(
              color: color,
              fontSize: fontSize,
              height: 1.0,
              fontFamily: family,
              fontWeight: FontWeight.w700,
              shadows: shadows,
            ),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        return tp;
      }

      final basePainter = make(color: palette.paperMid, shadows: const []);
      final glowPainter = make(
        color: Colors.transparent,
        shadows: [Shadow(color: palette.highlight.withValues(alpha: 0.72), blurRadius: 13 * unit)],
      );
      final shadowPainter = make(
        color: Colors.transparent,
        shadows: [Shadow(color: Colors.black.withValues(alpha: 0.44), blurRadius: 11 * unit, offset: Offset(4 * unit, 7 * unit))],
      );
      final edgePainter = make(
        color: Colors.transparent,
        shadows: [Shadow(color: palette.paperLight.withValues(alpha: 0.62), blurRadius: 1.0 * unit)],
      );
      final thicknessPainter = make(color: palette.paperDeep.withValues(alpha: 0.58), shadows: const []);
      painters.add((base: basePainter, glow: glowPainter, shadow: shadowPainter, edge: edgePainter, thickness: thicknessPainter));
      widths.add(basePainter.width);
      heights.add(math.max(basePainter.height, fontSize));
    }

    final maxWidth = canvas.width * (preview ? 0.86 : 0.80);
    final gap = math.max(space, fontSize * 0.18);
    final rows = <List<int>>[];
    final rowWidths = <double>[];
    var row = <int>[];
    var rowWidth = 0.0;
    for (var i = 0; i < list.length; i++) {
      final add = row.isEmpty ? widths[i] : gap + widths[i];
      if (row.isNotEmpty && rowWidth + add > maxWidth) {
        rows.add(row);
        rowWidths.add(rowWidth);
        row = [i];
        rowWidth = widths[i];
      } else {
        row.add(i);
        rowWidth += add;
      }
    }
    if (row.isNotEmpty) {
      rows.add(row);
      rowWidths.add(rowWidth);
    }

    final rowGap = fontSize * 0.40;
    final rowHeights = [for (final r in rows) r.map((i) => heights[i]).reduce(math.max)];
    final blockHeight = rowHeights.fold<double>(0, (a, b) => a + b) + math.max(0, rows.length - 1) * rowGap;
    var yCursor = -blockHeight / 2;
    final words = <_OrigamiWord>[];
    for (var ri = 0; ri < rows.length; ri++) {
      final indices = rows[ri];
      var xCursor = -rowWidths[ri] / 2;
      final rowHeight = rowHeights[ri];
      for (final i in indices) {
        final w = list[i];
        final p = painters[i];
        final center = Offset(xCursor + widths[i] / 2, yCursor + rowHeight / 2);
        final rng = math.Random(0x0A11 + lineIndex * 7919 + i * 131 + w.text.hashCode.abs() % 100000);
        final grainCount = preview ? 5 : 14;
        final grain = <_GrainLine>[];
        for (var g = 0; g < grainCount; g++) {
          final gx = (0.06 + rng.nextDouble() * 0.88) * widths[i];
          final gy = (0.12 + rng.nextDouble() * 0.76) * rowHeight;
          final len = (2.0 + rng.nextDouble() * 6.0) * unit;
          final tilt = -0.55 + rng.nextDouble() * 1.1;
          grain.add(_GrainLine(
            Offset(gx, gy),
            Offset(gx + len * math.cos(tilt), gy + len * math.sin(tilt)),
            rng.nextBool(),
          ));
        }
        words.add(_OrigamiWord(
          text: w.display,
          start: w.start,
          end: w.end,
          width: widths[i],
          height: rowHeight,
          center: center,
          phase: rng.nextDouble() * math.pi * 2,
          grain: grain,
          basePainter: p.base,
          glowPainter: p.glow,
          shadowPainter: p.shadow,
          edgePainter: p.edge,
          thicknessPainter: p.thickness,
        ));
        xCursor += widths[i] + gap;
      }
      yCursor += rowHeight + rowGap;
    }

    final firstWordStart = list.first.start;
    final enter = math.min(line.start, firstWordStart) - _enterLead;
    final lastWordEnd = list.map((w) => w.end).reduce(math.max);
    final exit = nextLine != null
        ? math.max(enter + 0.9, nextLine.start - 0.95)
        : math.max(lastWordEnd + 1.15, enter + 1.2);
    return _OrigamiLayout(
      key: key,
      lineIndex: lineIndex,
      words: words,
      enter: enter,
      exit: exit,
      unit: unit,
      fontSize: fontSize,
      size: canvas,
    );
  }
}

class _OrigamiPainter extends CustomPainter {
  _OrigamiPainter({
    required this.layout,
    required this.previous,
    required this.time,
    required this.palette,
    required this.unit,
    required this.reduceMotion,
    required this.lowPower,
    required this.preview,
  });

  final _OrigamiLayout layout;
  final _OrigamiLayout? previous;
  final double time;
  final _OrigamiPalette palette;
  final double unit;
  final bool reduceMotion;
  final bool lowPower;
  final bool preview;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final halo = math.min(size.width, size.height) * 0.62;
    canvas.drawCircle(
      center,
      halo,
      Paint()
        ..shader = RadialGradient(colors: [
          palette.paperWarm.withValues(alpha: 0.075),
          palette.highlight.withValues(alpha: 0.025),
          Colors.transparent,
        ]).createShader(Rect.fromCircle(center: center, radius: halo)),
    );

    _drawBits(canvas, size);

    final target = Offset(size.width * 0.77, size.height * 0.29);
    if (previous != null) {
      _drawFigure(canvas, size, previous!, target);
    }
    if (time >= layout.enter - 0.2) {
      _drawFigure(canvas, size, layout, target);
    }
  }

  void _drawBits(Canvas canvas, Size size) {
    final count = preview ? 7 : (lowPower ? 10 : 22);
    final rng = math.Random(0x0A16A11);
    for (var i = 0; i < count; i++) {
      final nx = -0.05 + rng.nextDouble() * 1.10;
      final ny = 0.02 + rng.nextDouble() * 0.96;
      final s = (4 + rng.nextDouble() * 10) * unit;
      final rot = rng.nextDouble() * math.pi * 2;
      final phase = rng.nextDouble() * math.pi * 2;
      final speed = 0.18 + rng.nextDouble() * 0.44;
      final bob = reduceMotion ? 0.0 : math.sin(time * speed + phase) * 10 * unit;
      final sway = reduceMotion ? 0.0 : math.cos(time * speed * 0.7 + phase) * 8 * unit;
      final c = Offset(nx * size.width + sway, ny * size.height + bob);
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(rot + (reduceMotion ? 0 : time * 0.04 * speed));
      final path = Path()
        ..moveTo(0, -s * 0.78)
        ..lineTo(s * 0.72, s * 0.58)
        ..lineTo(-s * 0.58, s * 0.44)
        ..close();
      final a = reduceMotion ? 0.22 : 0.16 + 0.10 * (0.5 + 0.5 * math.sin(time * speed + phase));
      canvas.drawPath(
        path,
        Paint()..color = Color.lerp(palette.paperDeep, palette.paperWarm, 0.55)!.withValues(alpha: a * 0.72),
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.6, unit * 0.6)
          ..color = palette.paperLight.withValues(alpha: a * 2.2),
      );
      canvas.restore();
    }
  }

  void _drawFigure(Canvas canvas, Size size, _OrigamiLayout fig, Offset craneTarget) {
    final center = Offset(size.width / 2, size.height / 2);
    final fadeAway = _easeInOutCubic(((time - fig.exit) / _exitTime).clamp(0.0, 1.0));
    final craneVisible = time >= fig.exit - 0.08 && time < fig.exit + _exitTime + 0.95;

    if (craneVisible) {
      final fly = ((time - fig.exit) / (_exitTime + 0.95)).clamp(0.0, 1.0);
      final appear = _smoothstep(0, 0.22, fly);
      final leave = 1 - _smoothstep(0.58, 1.0, fly);
      final travel = _easeOutCubic((fly / 0.82).clamp(0.0, 1.0));
      final arc = math.sin(math.min(fly, 0.86) / 0.86 * math.pi) * -46 * unit;
      final at = Offset(
        center.dx + (craneTarget.dx - center.dx) * travel,
        center.dy + (craneTarget.dy - center.dy) * travel + arc,
      );
      final flap = reduceMotion ? 0.10 : 0.10 + 0.16 * math.sin(time * 5.2) * (1 - fly * 0.5);
      final scale = unit * (preview ? 0.72 : 0.86) * (1.25 - 0.28 * fly);
      _drawCrane(
        canvas,
        at,
        scale: scale,
        flap: flap,
        opacity: appear * leave,
        rotation: 0.10 + 0.22 * (1 - travel) + (reduceMotion ? 0 : 0.03 * math.sin(time * 1.8)),
      );
    }

    for (final w in fig.words) {
      final age = time - (w.start - _wordLead);
      if (age <= 0) continue;
      final openRaw = (age / _foldTime).clamp(0.0, 1.0);
      final open = _easeOutCubic(openRaw);
      final pop = math.max(0.0, math.min(1.035, _easeOutBack(openRaw, 1.05)));
      final reveal = _smoothstep(0.02, 0.45, openRaw);
      final glow = _smoothstep(w.start - 0.10, w.start + 0.18, time) *
          (1 - _smoothstep(w.end, w.end + 0.46, time));
      final activeLift = glow * -4.2 * unit;
      final floatY = reduceMotion ? 0.0 : math.sin(time * 0.92 + w.phase) * 2.1 * unit;
      final floatRot = reduceMotion ? 0.0 : math.sin(time * 0.58 + w.phase * 1.3) * 0.011;
      final leaveFade = 1 - _smoothstep(0.52, 1.0, fadeAway);
      final opacity = reveal * leaveFade;
      if (opacity <= 0.002) continue;

      final base = Offset(center.dx + w.center.dx, center.dy + w.center.dy);
      final pull = fadeAway * 0.52;
      final pos = Offset(
        base.dx + (craneTarget.dx - base.dx) * pull,
        base.dy + (craneTarget.dy - base.dy) * pull + floatY + activeLift + (1 - open) * 12 * unit,
      );
      final rotate = (1 - openRaw) * -0.20 + floatRot + fadeAway * (w.center.dx >= 0 ? 0.28 : -0.28);
      final shrink = 1 - 0.80 * fadeAway;
      final scaleY = math.max(0.055, open) * (1 - 0.55 * fadeAway) * shrink;

      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(rotate);
      final layerBounds = Rect.fromCenter(
        center: Offset.zero,
        width: w.width + 120 * unit,
        height: w.height + 120 * unit,
      );
      canvas.saveLayer(layerBounds, Paint()..color = Colors.white.withValues(alpha: opacity));

      // 1. The folded sheet that opens before the letters settle.
      final sheetFade = 1 - _smoothstep(0.24, 0.72, openRaw);
      if (sheetFade > 0.01) {
        canvas.save();
        canvas.scale(pop * shrink, 1.0);
        final hw = w.width / 2;
        final sheetH = math.max(3.2 * unit, w.height * (0.10 + 0.56 * (1 - openRaw)));
        final hh = sheetH / 2;
        final outline = Path()
          ..moveTo(-hw, 0)
          ..lineTo(-hw * 0.34, -hh)
          ..lineTo(hw * 0.58, -hh * 0.78)
          ..lineTo(hw, 0)
          ..lineTo(hw * 0.34, hh)
          ..lineTo(-hw * 0.34, hh * 0.82)
          ..close();
        final rect = Rect.fromLTWH(-hw, -hh, hw * 2, sheetH);
        canvas.drawPath(
          outline,
          Paint()
            ..shader = LinearGradient(
              colors: [
                palette.paperLight.withValues(alpha: 0.96),
                palette.paperWarm.withValues(alpha: 0.90),
                palette.paperLight.withValues(alpha: 0.72),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ).createShader(rect),
        );
        final flap = Path()
          ..moveTo(-hw, 0)
          ..lineTo(-hw * 0.34, -hh)
          ..lineTo(hw * 0.58, -hh * 0.78)
          ..close();
        canvas.drawPath(flap, Paint()..color = palette.paperWarm.withValues(alpha: 0.36));
        canvas.drawPath(
          outline,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.7, unit * 0.72)
            ..color = palette.paperLight.withValues(alpha: 0.74),
        );
        canvas.drawLine(
          Offset(-hw, 0),
          Offset(hw, 0),
          Paint()
            ..strokeWidth = math.max(0.65, unit * 0.68)
            ..color = palette.paperDeep.withValues(alpha: 0.38),
        );
        canvas.drawLine(
          Offset(-hw * 0.34, -hh),
          Offset(hw * 0.34, hh),
          Paint()
            ..strokeWidth = math.max(0.55, unit * 0.55)
            ..color = palette.paperLight.withValues(alpha: 0.42),
        );
        canvas.restore();
      }

      // 2. Letters with clipped folded facets, creases and grain.
      canvas.save();
      canvas.scale(pop * shrink, scaleY);
      canvas.translate(-w.width / 2, -w.height / 2);

      if (!lowPower) {
        w.shadowPainter.paint(canvas, Offset.zero);
      }
      canvas.save();
      canvas.translate(1.35 * unit, 2.3 * unit);
      w.thicknessPainter.paint(canvas, Offset.zero);
      canvas.restore();
      if (glow > 0.015) {
        canvas.saveLayer(
          Rect.fromLTWH(-20 * unit, -20 * unit, w.width + 40 * unit, w.height + 40 * unit),
          Paint()..color = Colors.white.withValues(alpha: glow),
        );
        w.glowPainter.paint(canvas, Offset.zero);
        canvas.restore();
      }

      canvas.saveLayer(
        Rect.fromLTWH(-8 * unit, -8 * unit, w.width + 16 * unit, w.height + 16 * unit),
        Paint(),
      );
      w.basePainter.paint(canvas, Offset.zero);
      _drawFacets(canvas, w);
      canvas.restore();

      w.edgePainter.paint(canvas, Offset.zero);
      canvas.restore();

      canvas.restore();
      canvas.restore();
    }
  }

  void _drawFacets(Canvas canvas, _OrigamiWord w) {
    final rect = Rect.fromLTWH(0, 0, w.width, w.height);
    final rng = math.Random(0x0F01D + w.text.hashCode.abs() % 100000);
    final cols = w.width > 28 * unit ? 2 : 1;
    final rows = 2;
    final grid = <List<Offset>>[];
    for (var r = 0; r <= rows; r++) {
      final row = <Offset>[];
      for (var c = 0; c <= cols; c++) {
        var x = rect.left + rect.width * c / cols;
        var y = rect.top + rect.height * r / rows;
        if (c > 0 && c < cols) x += (rng.nextDouble() - 0.5) * 0.16 * rect.width / cols;
        if (r > 0 && r < rows) y += (rng.nextDouble() - 0.5) * 0.20 * rect.height / rows;
        row.add(Offset(x, y));
      }
      grid.add(row);
    }
    final facetPaint = Paint()..blendMode = BlendMode.srcATop;
    final creasePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.55, 0.66 * unit)
      ..strokeCap = StrokeCap.round
      ..blendMode = BlendMode.srcATop;
    final grainPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.45, 0.50 * unit)
      ..blendMode = BlendMode.srcATop;

    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final p00 = grid[r][c], p10 = grid[r][c + 1];
        final p01 = grid[r + 1][c], p11 = grid[r + 1][c + 1];
        final flip = (r + c) % 2 == 0;
        final shadeA = 0.30 + 0.68 * rng.nextDouble();
        final shadeB = 0.24 + 0.70 * rng.nextDouble();
        void tri(Offset a, Offset b, Offset d, double shade) {
          final col = Color.lerp(palette.paperDeep, palette.paperLight, 0.04 + 0.96 * shade)!;
          facetPaint.color = Color.fromRGBO(
            (col.r * 255).round().clamp(0, 255),
            (col.g * 255).round().clamp(0, 255),
            (col.b * 255).round().clamp(0, 255),
            1.0,
          );
          canvas.drawPath(
            Path()
              ..moveTo(a.dx, a.dy)
              ..lineTo(b.dx, b.dy)
              ..lineTo(d.dx, d.dy)
              ..close(),
            facetPaint,
          );
        }

        if (flip) {
          tri(p00, p10, p11, shadeA);
          tri(p00, p11, p01, shadeB);
          creasePaint.color = (rng.nextBool() ? palette.paperLight : palette.paperDeep).withValues(alpha: 0.55);
          canvas.drawLine(p00, p11, creasePaint);
        } else {
          tri(p00, p10, p01, shadeA);
          tri(p10, p11, p01, shadeB);
          creasePaint.color = (rng.nextBool() ? palette.paperLight : palette.paperDeep).withValues(alpha: 0.55);
          canvas.drawLine(p10, p01, creasePaint);
        }
        if (c == 0) {
          creasePaint.color = palette.paperDeep.withValues(alpha: 0.52);
          canvas.drawLine(p00, p01, creasePaint);
        }
      }
      creasePaint.color = (r >= rows / 2 ? palette.paperLight : palette.paperDeep).withValues(alpha: 0.52);
      canvas.drawLine(grid[r][0], grid[r][cols], creasePaint);
    }
    for (final g in w.grain) {
      grainPaint.color = (g.light ? palette.paperLight : palette.paperDeep).withValues(alpha: 0.28);
      canvas.drawLine(g.a, g.b, grainPaint);
    }
  }

  void _drawCrane(
    Canvas canvas,
    Offset at, {
    required double scale,
    required double flap,
    required double opacity,
    required double rotation,
  }) {
    if (opacity <= 0.002) return;
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.rotate(rotation);
    canvas.scale(scale);
    canvas.saveLayer(
      const Rect.fromLTWH(-150, -190, 300, 310),
      Paint()..color = Colors.white.withValues(alpha: opacity),
    );

    Path poly(List<Offset> pts, Color color, {bool stroke = false}) {
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final p in pts.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      path.close();
      if (stroke) {
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.05
            ..strokeJoin = StrokeJoin.round
            ..color = color,
        );
      } else {
        canvas.drawPath(path, Paint()..color = color);
      }
      return path;
    }

    Color opaque(Color c) => Color.fromRGBO((c.r * 255).round(), (c.g * 255).round(), (c.b * 255).round(), 1);
    final wingL = Offset(-112, -72 - flap * 88);
    final wingR = Offset(108, -84 - flap * 86);
    const bodyTop = Offset(0, -25);
    const bodyRight = Offset(28, 4);
    const bodyBottom = Offset(0, 33);
    const bodyLeft = Offset(-27, 4);
    const neck = Offset(86, -66);
    const head = Offset(106, -40);
    const tail = Offset(-82, -34);

    canvas.drawOval(
      const Rect.fromLTWH(-86, -48, 184, 92),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.34)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 10),
    );

    poly([bodyTop, bodyLeft, wingL], opaque(Color.lerp(palette.paperDeep, palette.paperWarm, 0.24)!));
    poly([bodyTop, bodyRight, wingR], opaque(Color.lerp(palette.paperLight, palette.paperWarm, 0.18)!));
    poly([bodyTop, bodyRight, bodyBottom, bodyLeft], opaque(palette.paperMid));
    poly([bodyTop, bodyLeft, tail], opaque(Color.lerp(palette.paperDeep, palette.paperMid, 0.42)!));
    poly([bodyTop, bodyRight, neck, head, const Offset(78, -40)], opaque(Color.lerp(palette.paperLight, palette.paperMid, 0.34)!));

    poly([bodyTop, bodyLeft, const Offset(-4, 8)], palette.paperDeep.withValues(alpha: 0.42));
    poly([bodyTop, bodyRight, const Offset(7, 10)], palette.paperLight.withValues(alpha: 0.38));
    poly([wingL, bodyLeft, const Offset(-24, -8)], palette.paperDeep.withValues(alpha: 0.34));
    poly([wingR, bodyRight, const Offset(24, -10)], palette.paperLight.withValues(alpha: 0.36));
    poly([bodyLeft, bodyBottom, bodyTop, bodyRight], palette.paperLight.withValues(alpha: 0.72), stroke: true);
    poly([bodyTop, wingL], palette.paperLight.withValues(alpha: 0.58), stroke: true);
    poly([bodyTop, wingR], palette.paperLight.withValues(alpha: 0.58), stroke: true);
    poly([bodyTop, neck], palette.paperLight.withValues(alpha: 0.48), stroke: true);
    poly([bodyLeft, tail], palette.paperDeep.withValues(alpha: 0.55), stroke: true);
    poly([neck, head], palette.paperLight.withValues(alpha: 0.74), stroke: true);
    poly([bodyBottom, bodyLeft, const Offset(-3, 19)], palette.paperDeep.withValues(alpha: 0.24));

    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _OrigamiPainter oldDelegate) =>
      oldDelegate.time != time ||
      oldDelegate.layout.key != layout.key ||
      oldDelegate.previous?.key != previous?.key ||
      oldDelegate.palette.text != palette.text ||
      oldDelegate.reduceMotion != reduceMotion ||
      oldDelegate.lowPower != lowPower ||
      oldDelegate.preview != preview;
}

double _smoothstep(double e0, double e1, double x) {
  if (e1 == e0) return x < e0 ? 0 : 1;
  final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

double _easeOutCubic(double t) {
  final x = t.clamp(0.0, 1.0);
  final u = 1 - x;
  return 1 - u * u * u;
}

double _easeInOutCubic(double t) {
  final x = t.clamp(0.0, 1.0);
  return x < 0.5 ? 4 * x * x * x : 1 - math.pow(-2 * x + 2, 3) / 2;
}

double _easeOutBack(double t, double s) {
  final u = t.clamp(0.0, 1.0);
  final x = u * u * (2 - u) - 1;
  return 1 + x * x * ((s + 1) * x + s);
}
