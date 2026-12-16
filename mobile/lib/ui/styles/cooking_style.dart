import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../color_utils.dart';
import 'effect_stage.dart';
import 'style_paint_utils.dart';

/// Cooking: a stylised night kitchen where the song cooks a steak dinner from start to
/// finish. Five stages follow the lyric timeline: seasoning a raw steak on a board, searing
/// and flipping it in a cast-iron pan, slicing it, plating it with sauce and sides, and
/// serving the full dinner with wine, candle, steam and sparkle. Lyrics sit in a dark
/// caption plate near the bottom and stay crisp and readable.
class CookingStage extends StatelessWidget {
  const CookingStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: args.line.displayText,
      child: SizedBox(
        width: args.canvas.width,
        height: args.canvas.height,
        child: RepaintBoundary(
          child: CustomPaint(
            size: args.canvas,
            painter: _CookingPainter(args),
          ),
        ),
      ),
    );
  }
}

class _CookingPainter extends CustomPainter {
  _CookingPainter(this.args);

  final EffectStageArgs args;
  static const double bpm = 104.0;
  static const List<String> stageLabels = ['SEASON', 'SEAR', 'SLICE', 'PLATE', 'SERVE'];

  double get _t => args.time;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w < 2 || h < 2) return;
    final lyrics = args.lyrics;
    if (lyrics.lines.isEmpty) return;

    final c = args.colors;
    final bg = args.albumBackground;
    final reduce = args.settings.reduceMotion;
    final motion = reduce ? 0.20 : 1.0;
    final quality = args.preview ? 0.68 : (reduce ? 0.55 : 1.0);
    final top = 0.0;
    final counterY = top + h * 0.635;
    final surfaceY = counterY + h * 0.032;
    final captionTop = top + h * 0.72;
    final k = math.max(0.28, w * 0.82 / 430.0);

    // Palette, album tinted.
    final shadow = bg?.shadow.color ?? const Color(0xFF0A0809);
    final surface = bg?.surface.color ?? const Color(0xFF141013);
    final albumLight = bg?.light.color ?? const Color(0xFF94827A);
    final hi = c.highlight.color;
    final second = c.secondary.color;
    final sat = _saturation(hi);
    final hot = sat < 0.16 ? const Color(0xFFFF943F) : mixColor(const Color(0xFFFF8E3D), hi, 0.62);
    final cool = mixColor(mixColor(const Color(0xFF4E8FA6), hi, 0.25), second, 0.30);
    final cream = mixColor(const Color(0xFFF7E8CC), albumLight, 0.12);
    final white = const Color(0xFFFFFBEC);
    final steel = mixColor(const Color(0xFF9EA8B2), albumLight, 0.20);
    final steelDark = mixColor(const Color(0xFF262B33), shadow, 0.32);
    final iron = mixColor(const Color(0xFF121418), shadow, 0.28);
    final ironLight = mixColor(const Color(0xFF353A42), steel, 0.22);
    final bgTop = mixColor(shadow, const Color(0xFF060507), 0.30);
    final bgMid = mixColor(mixColor(shadow, surface, 0.55), hot, 0.035);
    final bgBottom = mixColor(shadow, const Color(0xFF060404), 0.42);
    final tile = mixColor(const Color(0xFF16191C), surface, 0.30);
    final tileLine = mixColor(const Color(0xFF33363B), albumLight, 0.16);
    final counterTop = mixColor(mixColor(const Color(0xFF261D18), surface, 0.34), hot, 0.05);
    final counterBottom = mixColor(const Color(0xFF0A0808), shadow, 0.25);
    final woodTop = mixColor(const Color(0xFF7D4F2B), hot, 0.14);
    final woodBottom = mixColor(const Color(0xFF402414), shadow, 0.14);
    final woodEdge = const Color(0xFF1F120B);
    final boardTop = mixColor(const Color(0xFF664226), albumLight, 0.06);
    final boardBottom = mixColor(const Color(0xFF30201A), shadow, 0.20);
    final meatRaw = mixColor(const Color(0xFFC7363B), hot, 0.08);
    final meatRawDark = const Color(0xFF78161C);
    final meatPink = mixColor(const Color(0xFFF06E6E), hot, 0.08);
    final meatCrust = mixColor(const Color(0xFF593021), hot, 0.12);
    final meatCrustDark = const Color(0xFF29130C);
    final fat = const Color(0xFFF5D9AB);
    final butter = const Color(0xFFFFD45C);
    final flame = mixColor(const Color(0xFFFF8C2B), hot, 0.30);
    final asparagus = mixColor(const Color(0xFF41752A), cool, 0.10);
    final asparagusTip = const Color(0xFF619C36);
    final tomato = mixColor(const Color(0xFFE6311F), hot, 0.16);
    final potato = mixColor(const Color(0xFFF5E6C7), cream, 0.25);
    final sauce = mixColor(const Color(0xFF5A1F0E), hot, 0.22);
    final wine = const Color(0xFF661624);

    // Stage clock: each line advances the recipe proportionally.
    final stagePos = _stagePosition(lyrics);
    final stageIdx = stagePos.floor().clamp(0, 4);
    final beats = _t * (bpm / 60.0);
    final energy = _energy(lyrics);
    final prepW = 1 - smoothstep(0.62, 1.15, stagePos);
    final searW = smoothstep(0.62, 1.12, stagePos) * (1 - smoothstep(1.60, 2.18, stagePos));
    final sliceW = smoothstep(1.62, 2.12, stagePos) * (1 - smoothstep(2.60, 3.15, stagePos));
    final plateW = smoothstep(2.60, 3.12, stagePos);

    // Kitchen backdrop.
    _drawKitchen(canvas, size, k, top, counterY, surfaceY, captionTop, motion, energy, quality, bgTop, bgMid,
        bgBottom, hot, second, tile, tileLine, iron, counterTop, counterBottom, woodTop, woodBottom, woodEdge,
        cream, steel, steelDark);

    final cx = w * 0.5;
    if (prepW > 0.008) {
      canvas.saveLayer(null, Paint()..color = withA(Colors.white, prepW));
      canvas.translate(0, (1 - prepW) * 10 * k);
      _drawSeasoning(canvas, cx, surfaceY, k, motion, quality, prepW, beats, energy, woodTop, woodBottom, woodEdge,
          boardTop, boardBottom, fat, meatRaw, meatRawDark, meatPink, cream, white, hot);
      canvas.restore();
    }
    if (searW > 0.008) {
      canvas.saveLayer(null, Paint()..color = withA(Colors.white, searW));
      canvas.translate(0, (1 - searW) * 9 * k);
      _drawSear(canvas, cx, surfaceY, k, motion, quality, searW, beats, energy, iron, ironLight, steel, steelDark,
          butter, flame, meatRaw, meatRawDark, meatCrust, meatCrustDark, meatPink, hot, cream, white);
      canvas.restore();
    }
    if (sliceW > 0.008) {
      canvas.saveLayer(null, Paint()..color = withA(Colors.white, sliceW));
      canvas.translate(0, (1 - sliceW) * 9 * k);
      _drawSlice(canvas, cx, surfaceY, k, motion, quality, sliceW, beats, energy, woodTop, woodBottom, woodEdge,
          boardTop, boardBottom, fat, meatCrust, meatCrustDark, meatPink, meatRaw, hot, steel, steelDark, cream,
          white);
      canvas.restore();
    }
    if (plateW > 0.008) {
      final q = clamp01((stagePos - 2.85) / 1.40);
      final finalQ = smoothstep(3.95, 4.55, stagePos);
      canvas.saveLayer(null, Paint()..color = withA(Colors.white, plateW));
      canvas.translate(0, (1 - plateW) * 10 * k);
      _drawPlated(canvas, cx, surfaceY, k, motion, quality, q, finalQ, beats, energy, cream, white, meatCrust,
          meatCrustDark, meatPink, meatRaw, fat, sauce, hot, asparagus, asparagusTip, tomato, potato, wine,
          butter, flame, steel, steelDark, albumLight);
      canvas.restore();
    }

    _drawStageHud(canvas, size, k, stagePos, stageIdx, hot, cream, white, steel, motion);
    _drawCaptionBand(canvas, size, k, captionTop, hot, cream, white, bgTop, motion);
    _drawVignette(canvas, size);
  }

  double _stagePosition(Lyrics lyrics) {
    final lines = lyrics.lines;
    if (lines.isEmpty) return 0;
    if (_t < lines.first.start - 0.45) return 0;
    var idx = args.lineIndex.clamp(0, lines.length - 1);
    for (var i = lines.length - 1; i >= 0; i--) {
      if (lines[i].start <= _t) {
        idx = i;
        break;
      }
    }
    final line = lines[idx];
    final nextStart = idx + 1 < lines.length ? lines[idx + 1].start : math.max(line.start + 0.8, line.end + 0.45);
    final span = math.max(nextStart - line.start, 0.8);
    var local = clamp01((_t - line.start) / span);
    if (idx == lines.length - 1) {
      final endAt = math.max(line.end, line.words.isNotEmpty ? line.words.last.end : line.end);
      local = clamp01((_t - line.start) / math.max(endAt - line.start, 0.8));
    }
    final progress = (idx + local) / lines.length;
    return clamp01(progress) * 5.0;
  }

  double _energy(Lyrics lyrics) {
    var energy = 0.0;
    if (args.lineIndex >= 0 && args.lineIndex < lyrics.lines.length) {
      for (final w in lyrics.lines[args.lineIndex].words) {
        final age = _t - w.start;
        if (age >= -0.10 && age < 1.4) {
          energy = math.max(energy, math.exp(-math.max(0, age) / 0.42));
        }
      }
    }
    return math.min(1.7, energy + 0.10);
  }

  double _saturation(Color c) {
    final mx = math.max(c.r, math.max(c.g, c.b));
    final mn = math.min(c.r, math.min(c.g, c.b));
    return mx > 0 ? (mx - mn) / mx : 0;
  }

  void _drawKitchen(Canvas canvas, Size size, double k, double top, double counterY, double surfaceY,
      double captionTop, double motion, double energy, double quality, Color bgTop, Color bgMid, Color bgBottom,
      Color hot, Color second, Color tile, Color tileLine, Color iron, Color counterTop, Color counterBottom,
      Color woodTop, Color woodBottom, Color woodEdge, Color cream, Color steel, Color steelDark) {
    final w = size.width;
    final h = size.height;
    final full = Rect.fromLTWH(0, 0, w, h);
    // Deep kitchen wall.
    canvas.drawRect(
      full,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment(0.25, 1),
          colors: [bgTop, bgMid, bgBottom],
          stops: const [0, 0.46, 1],
        ).createShader(full),
    );
    // Warm glow behind the pass.
    final glowC = Offset(w * 0.5, top + h * 0.44);
    canvas.drawRect(
      full,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(
          colors: [withA(hot, 0.16 + 0.04 * energy), withA(hot, 0.05), Colors.transparent],
          stops: const [0, 0.48, 1],
        ).createShader(Rect.fromCircle(center: glowC, radius: math.max(w, h) * 0.58)),
    );
    // Tile backsplash panel.
    final panel = RRect.fromRectAndRadius(
      Rect.fromLTRB(w * 0.055, top + h * 0.155, w * 0.945, counterY),
      Radius.circular(10 * k),
    );
    canvas.drawRRect(panel, Paint()..color = withA(tile, 0.70));
    canvas.save();
    canvas.clipRRect(panel);
    final step = math.max(18.0, 34 * k);
    final grid = Paint()
      ..color = withA(tileLine, 0.22)
      ..strokeWidth = 1;
    for (double y = top + h * 0.155; y < counterY + step; y += step * 0.62) {
      canvas.drawLine(Offset(w * 0.055, y), Offset(w * 0.945, y), grid);
    }
    for (double x = w * 0.055; x < w * 0.945 + step; x += step) {
      canvas.drawLine(Offset(x, top + h * 0.155), Offset(x, counterY), grid);
    }
    // Subtle diamond accents.
    for (double y = top + h * 0.155 + step * 0.31; y < counterY; y += step * 0.62) {
      final rowShift = (((y - top) / (step * 0.62)).floor()).isEven ? 0.0 : step * 0.5;
      for (double x = w * 0.055 + rowShift; x < w * 0.945; x += step) {
        final d = Path()
          ..moveTo(x + step * 0.25, y)
          ..lineTo(x + step * 0.5, y + step * 0.16)
          ..lineTo(x + step * 0.25, y + step * 0.32)
          ..lineTo(x, y + step * 0.16)
          ..close();
        canvas.drawPath(d, Paint()..color = withA(tileLine, 0.055));
      }
    }
    canvas.restore();
    canvas.drawRRect(
      panel,
      Paint()
        ..color = withA(cream, 0.08)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    // Warm under-cabinet strip light.
    canvas.drawRect(
      Rect.fromLTWH(w * 0.08, top + h * 0.150, w * 0.84, math.max(2.0, 3 * k)),
      Paint()..color = withA(const Color(0xFFFFE2AE), 0.36 + 0.06 * energy),
    );

    // Hanging utensil rail and shelf with jars (kept clear of the stage centre).
    _drawWallDecor(canvas, size, k, motion, cream, steel, steelDark, hot, woodTop, woodBottom, second);

    // Counter top and cabinets.
    canvas.drawRect(
      Rect.fromLTWH(0, counterY, w, surfaceY - counterY),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [cream.withValues(alpha: 0.92), mixColor(cream, woodTop, 0.62), woodEdge],
          stops: const [0, 0.50, 1],
        ).createShader(Rect.fromLTWH(0, counterY, w, surfaceY - counterY)),
    );
    canvas.drawRect(Rect.fromLTWH(0, counterY, w, 1.4), Paint()..color = withA(Colors.white, 0.45));
    // Inset cooktop under the pan.
    final cookRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(w * 0.5, counterY + (surfaceY - counterY) * 0.46), width: w * 0.56, height: (surfaceY - counterY) * 0.62),
      Radius.circular(6 * k),
    );
    canvas.drawRRect(cookRect, Paint()..color = withA(iron, 0.78));
    canvas.drawRRect(
      RRect.fromRectAndRadius(cookRect.outerRect.deflate(3 * k), Radius.circular(4 * k)),
      Paint()
        ..color = withA(hot, 0.20 + 0.10 * energy)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    // Cabinets below.
    final cabRect = Rect.fromLTWH(0, surfaceY, w, h - surfaceY);
    canvas.drawRect(
      cabRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [mixColor(woodTop, woodBottom, 0.45), counterBottom, mixColor(counterBottom, bgBottom, 0.5)],
          stops: const [0, 0.45, 1],
        ).createShader(cabRect),
    );
    final cabinetLine = Paint()
      ..color = withA(woodEdge, 0.55)
      ..strokeWidth = 1.4;
    canvas.drawLine(Offset(0, surfaceY), Offset(w, surfaceY), cabinetLine);
    // Drawer fronts either side of the caption.
    for (final f in [0.035, 0.69]) {
      final r = Rect.fromLTWH(w * f, surfaceY + h * 0.028, w * 0.275, h * 0.16);
      canvas.drawRRect(
        RRect.fromRectAndRadius(r, Radius.circular(5 * k)),
        Paint()
          ..color = withA(cream, 0.05)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(r.center.dx, r.top + r.height * 0.26), width: w * 0.09, height: math.max(3.0, 5 * k)),
          Radius.circular(3 * k),
        ),
        Paint()..color = withA(cream, 0.30),
      );
    }
    // Soft scrim behind the caption plate.
    final scrimTop = captionTop - 8 * k;
    if (scrimTop < h) {
      final sr = Rect.fromLTWH(0, scrimTop, w, h - scrimTop);
      canvas.drawRect(
        sr,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.transparent, withA(Colors.black, 0.36)],
          ).createShader(sr),
      );
    }
  }

  void _drawWallDecor(Canvas canvas, Size size, double k, double motion, Color cream, Color steel, Color steelDark,
      Color hot, Color woodTop, Color woodBottom, Color second) {
    final w = size.width;
    final h = size.height;
    final railY = h * 0.165;
    // Rail with hanging utensils at the left and right edges, above the stage.
    canvas.drawRect(Rect.fromLTWH(w * 0.06, railY, w * 0.88, math.max(2.0, 3.2 * k)), Paint()..color = withA(steel, 0.42));
    for (final fx in [0.065, 0.935]) {
      canvas.drawCircle(Offset(w * fx, railY + 1.5 * k), math.max(2.6, 4.2 * k), Paint()..color = withA(steelDark, 0.9));
    }
    final sway = math.sin(_t * 1.05) * 0.03 * motion;
    for (var i = 0; i < 3; i++) {
      final side = i == 1 ? 1.0 : -1.0;
      final x = side < 0 ? w * (0.13 + i * 0.055) : w * (0.87 - i * 0.045);
      final len = h * (0.085 + 0.012 * (i % 2));
      canvas.save();
      canvas.translate(x, railY + 2 * k);
      canvas.rotate(sway * side + math.sin(_t * 1.6 + i) * 0.03 * motion);
      final steelPaint = Paint()
        ..color = withA(steel, 0.68)
        ..strokeWidth = math.max(1.8, 3.0 * k)
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset.zero, Offset(0, len * 0.58), steelPaint);
      if (i == 0) {
        // Ladle.
        canvas.drawArc(Rect.fromCircle(center: Offset(0, len * 0.74), radius: len * 0.17), 0.1, math.pi - 0.2, false,
            steelPaint..style = PaintingStyle.stroke..strokeWidth = math.max(1.4, 2.4 * k));
      } else if (i == 1) {
        // Slotted spatula.
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(0, len * 0.76), width: len * 0.34, height: len * 0.36),
            Radius.circular(len * 0.06),
          ),
          Paint()..color = withA(steel, 0.68),
        );
        for (var s = -1; s <= 1; s++) {
          canvas.drawLine(
            Offset(s * len * 0.07, len * 0.66),
            Offset(s * len * 0.07, len * 0.86),
            Paint()..color = withA(steelDark, 0.72)..strokeWidth = 1.2,
          );
        }
      } else {
        // Small copper pan.
        canvas.drawCircle(Offset(0, len * 0.76), len * 0.24, Paint()..color = mixColor(hot, second, 0.35));
        canvas.drawCircle(Offset(-len * 0.05, len * 0.70), len * 0.13, Paint()..color = withA(cream, 0.16));
      }
      canvas.restore();
    }

    // Shelf with jars on the left.
    final shelfY = h * 0.295;
    final shelfRect = Rect.fromLTWH(w * 0.045, shelfY, w * 0.27, math.max(4.0, 6 * k));
    canvas.drawRect(shelfRect, Paint()..color = woodBottom);
    canvas.drawRect(Rect.fromLTWH(shelfRect.left, shelfY, shelfRect.width, 1.6), Paint()..color = withA(woodTop, 0.8));
    final jarCols = [hot, second, cream];
    for (var i = 0; i < 3; i++) {
      final x = w * (0.085 + i * 0.075);
      final jh = h * (0.052 + 0.010 * (i % 2));
      final jw = w * 0.050;
      final col = jarCols[i];
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x - jw / 2, shelfY - jh, jw, jh), Radius.circular(jw * 0.24)),
        Paint()..color = withA(col, 0.52),
      );
      canvas.drawRect(
        Rect.fromLTWH(x - jw * 0.38, shelfY - jh - jh * 0.10, jw * 0.76, jh * 0.16),
        Paint()..color = withA(cream, 0.62),
      );
      canvas.drawRect(
        Rect.fromLTWH(x - jw * 0.32, shelfY - jh * 0.58, jw * 0.64, jh * 0.24),
        Paint()..color = withA(cream, 0.55),
      );
      canvas.drawRect(
        Rect.fromLTWH(x - jw * 0.32, shelfY - jh * 0.86, jw * 0.10, jh * 0.58),
        Paint()..color = withA(Colors.white, 0.22),
      );
    }
    // Small herb pot on the right shelf.
    final hs = Rect.fromLTWH(w * 0.72, shelfY, w * 0.23, math.max(4.0, 6 * k));
    canvas.drawRect(hs, Paint()..color = woodBottom);
    canvas.drawRect(Rect.fromLTWH(hs.left, shelfY, hs.width, 1.6), Paint()..color = withA(woodTop, 0.8));
    final potC = Offset(w * 0.84, shelfY - h * 0.024);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: potC, width: w * 0.070, height: h * 0.048),
        Radius.circular(w * 0.014),
      ),
      Paint()..color = mixColor(hot, woodBottom, 0.5),
    );
    for (var i = 0; i < 5; i++) {
      final a = -0.7 + i * 0.35 + math.sin(_t * 1.2 + i) * 0.05 * motion;
      final lc = Offset(potC.dx + math.sin(a) * w * 0.035, potC.dy - h * 0.032 - math.cos(a) * h * 0.010);
      canvas.save();
      canvas.translate(lc.dx, lc.dy);
      canvas.rotate(a * 0.8);
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: w * 0.036, height: w * 0.015),
        Paint()..color = withA(mixColor(const Color(0xFF5E9A44), second, 0.18), 0.85),
      );
      canvas.restore();
    }
  }

  void _drawBoard(Canvas canvas, Rect rect, double k, Color woodTop, Color woodBottom, Color woodEdge,
      bool handleLeft, Color boardTop, Color boardBottom, Color cream) {
    final radius = math.min(rect.height * 0.26, 22 * k);
    // Drop shadow.
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.shift(Offset(0, 6 * k)), Radius.circular(radius)),
      Paint()..color = withA(Colors.black, 0.36),
    );
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [boardTop, boardBottom],
        ).createShader(rect),
    );
    // Wood grain.
    canvas.save();
    canvas.clipRRect(rrect);
    for (var i = 0; i < 5; i++) {
      final y = rect.top + rect.height * (0.18 + i * 0.17);
      final path = Path()..moveTo(rect.left + rect.width * 0.06, y);
      path.cubicTo(rect.left + rect.width * 0.34, y - 5 * k, rect.left + rect.width * 0.62, y + 5 * k,
          rect.right - rect.width * 0.06, y - 1 * k);
      canvas.drawPath(
        path,
        Paint()
          ..color = withA(withA(woodEdge, 0.28), 0.5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.0, 1.6 * k),
      );
    }
    canvas.restore();
    // Edge.
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = LinearGradient(
          colors: [withA(cream, 0.30), withA(woodEdge, 0.5)],
        ).createShader(rect)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.2, 2.0 * k),
    );
    // Handle hole.
    final holeC = Offset(handleLeft ? rect.left + rect.width * 0.065 : rect.right - rect.width * 0.065, rect.center.dy);
    canvas.drawCircle(holeC, math.max(2.6, 5.5 * k), Paint()..color = withA(Colors.black, 0.55));
    canvas.drawCircle(
      holeC,
      math.max(2.6, 5.5 * k),
      Paint()
        ..color = withA(cream, 0.28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  Path _steakPath(Offset c, double w, double h) {
    final p = Path();
    p.moveTo(c.dx - w * 0.46, c.dy + h * 0.02);
    p.cubicTo(c.dx - w * 0.52, c.dy - h * 0.36, c.dx - w * 0.26, c.dy - h * 0.52, c.dx - w * 0.02, c.dy - h * 0.46);
    p.cubicTo(c.dx + w * 0.24, c.dy - h * 0.56, c.dx + w * 0.52, c.dy - h * 0.28, c.dx + w * 0.46, c.dy + h * 0.04);
    p.cubicTo(c.dx + w * 0.42, c.dy + h * 0.44, c.dx + w * 0.14, c.dy + h * 0.54, c.dx - w * 0.06, c.dy + h * 0.44);
    p.cubicTo(c.dx - w * 0.26, c.dy + h * 0.54, c.dx - w * 0.44, c.dy + h * 0.34, c.dx - w * 0.46, c.dy + h * 0.02);
    p.close();
    return p;
  }

  void _rawSteak(Canvas canvas, Offset c, double w, double h, double k, Color fat, Color meatRaw, Color meatRawDark,
      Color meatPink, Color cream, Color white) {
    // Contact shadow.
    canvas.drawOval(
      Rect.fromCenter(center: c + Offset(0, h * 0.52), width: w * 1.10, height: h * 0.42),
      Paint()..color = withA(Colors.black, 0.42),
    );
    // Fat rim.
    final rim = _steakPath(c, w * 1.07, h * 1.13);
    canvas.drawPath(
      rim,
      Paint()
        ..shader = LinearGradient(
          colors: [fat, mixColor(fat, meatRaw, 0.28)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(Rect.fromCenter(center: c, width: w * 1.1, height: h * 1.15)),
    );
    canvas.drawPath(
      rim,
      Paint()
        ..color = withA(white, 0.42)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, 1.3 * k),
    );
    // Beef.
    final beef = _steakPath(c, w, h);
    canvas.drawPath(
      beef,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [mixColor(meatRaw, white, 0.10), meatRaw, meatRawDark],
          stops: const [0, 0.45, 1],
        ).createShader(Rect.fromCenter(center: c, width: w * 1.05, height: h * 1.1)),
    );
    // Marbling and sheen clipped to the meat.
    canvas.save();
    canvas.clipPath(beef);
    for (var i = 0; i < 4; i++) {
      final f = (i + 0.5) / 4;
      final y0 = c.dy - h * 0.38 + h * 0.76 * f;
      final path = Path()..moveTo(c.dx - w * 0.44, y0);
      path.cubicTo(c.dx - w * 0.18, y0 - h * 0.10, c.dx + w * 0.10, y0 + h * 0.12, c.dx + w * 0.44, y0 - h * 0.03);
      canvas.drawPath(
        path,
        Paint()
          ..color = withA(mixColor(meatPink, white, 0.5), 0.34)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.4, 3.2 * k)
          ..strokeCap = StrokeCap.round,
      );
    }
    for (var i = 0; i < 6; i++) {
      final x = c.dx + (hashUnit(i, 1, 2, 44) - 0.5) * w * 0.78;
      final y = c.dy + (hashUnit(i, 3, 4, 44) - 0.5) * h * 0.66;
      canvas.drawCircle(Offset(x, y), (1.0 + 2.0 * hashUnit(i, 5, 6, 44)) * k, Paint()..color = withA(cream, 0.16));
    }
    canvas.drawOval(
      Rect.fromCenter(center: Offset(c.dx - w * 0.20, c.dy - h * 0.26), width: w * 0.32, height: h * 0.12),
      Paint()..color = withA(white, 0.18),
    );
    canvas.restore();
  }

  void _drawSeasoning(Canvas canvas, double cx, double surfaceY, double k, double motion, double quality,
      double layerAlpha, double beats, double energy, Color woodTop, Color woodBottom, Color woodEdge,
      Color boardTop, Color boardBottom, Color fat, Color meatRaw, Color meatRawDark, Color meatPink, Color cream,
      Color white, Color hot) {
    final boardW = 430 * k;
    final boardH = 138 * k;
    final boardRect = Rect.fromLTWH(cx - boardW / 2, surfaceY - boardH, boardW, boardH);
    _drawBoard(canvas, boardRect, k, woodTop, woodBottom, woodEdge, true, boardTop, boardBottom, cream);
    final q = clamp01((_stagePosition(args.lyrics) / 0.9));
    final settle = 0.94 + 0.06 * _outBack(clamp01(q * 2.0));
    final sw = 228 * k * settle;
    final sh = 98 * k * settle;
    final sc = Offset(boardRect.center.dx + 10 * k, boardRect.center.dy - 8 * k);
    _rawSteak(canvas, sc, sw, sh, k, fat, meatRaw, meatRawDark, meatPink, cream, white);

    // Rosemary sprig and garlic clove on the board edge.
    final sprigBase = Offset(boardRect.left + boardW * 0.84, boardRect.top + boardH * 0.36);
    canvas.drawLine(
      sprigBase,
      sprigBase + Offset(-boardW * 0.12, boardH * 0.10),
      Paint()
        ..color = const Color(0xFF4F7D39)
        ..strokeWidth = math.max(1.6, 2.4 * k)
        ..strokeCap = StrokeCap.round,
    );
    for (var i = 0; i < 5; i++) {
      final f = (i + 0.5) / 5;
      final p = Offset.lerp(sprigBase, sprigBase + Offset(-boardW * 0.12, boardH * 0.10), f)!;
      for (final s in [-1.0, 1.0]) {
        canvas.save();
        canvas.translate(p.dx, p.dy);
        canvas.rotate(s * 0.7 - 0.5);
        canvas.drawOval(
          Rect.fromCenter(center: Offset(0, s * 7 * k), width: 16 * k, height: 6 * k),
          Paint()..color = withA(mixColor(const Color(0xFF639A4A), hot, 0.10), 0.9),
        );
        canvas.restore();
      }
    }
    final garlicC = Offset(boardRect.left + boardW * 0.80, boardRect.bottom - boardH * 0.20);
    canvas.drawPath(
      Path()
        ..moveTo(garlicC.dx, garlicC.dy - 12 * k)
        ..quadraticBezierTo(garlicC.dx + 16 * k, garlicC.dy + 2 * k, garlicC.dx + 4 * k, garlicC.dy + 12 * k)
        ..quadraticBezierTo(garlicC.dx, garlicC.dy + 15 * k, garlicC.dx - 5 * k, garlicC.dy + 12 * k)
        ..quadraticBezierTo(garlicC.dx - 16 * k, garlicC.dy + 2 * k, garlicC.dx, garlicC.dy - 12 * k)
        ..close(),
      Paint()..color = withA(cream, 0.92),
    );

    // Falling salt and pepper grains.
    final grains = (26 * quality).round().clamp(8, 28);
    for (var i = 0; i < grains; i++) {
      final period = 1.5 + 1.1 * hashUnit(i, 1, 2, 410);
      final age = (_t * (0.55 + 0.35 * motion) + hashUnit(i, 3, 4, 410) * period) % period;
      final f = age / period;
      if (f > 0.78) continue;
      final x0 = sc.dx + (hashUnit(i, 5, 6, 410) - 0.5) * sw * 0.95;
      final fall = clamp01(f / 0.72);
      final y = sc.dy - sh * 1.55 + fall * sh * 1.45;
      if (y > sc.dy + sh * 0.32) continue;
      final x = x0 + math.sin(f * 6 + i) * 3 * k;
      final isSalt = i.isEven;
      canvas.drawCircle(
        Offset(x, y),
        math.max(0.8, (isSalt ? 1.5 : 1.7) * k),
        Paint()..color = withA(isSalt ? white : const Color(0xFF2E241E), 0.78 * layerAlpha),
      );
    }
    // Settled seasoning specks.
    for (var i = 0; i < 18; i++) {
      final x = sc.dx + (hashUnit(i, 7, 8, 410) - 0.5) * sw * 0.72;
      final y = sc.dy + (hashUnit(i, 9, 10, 410) - 0.5) * sh * 0.58;
      canvas.drawCircle(
        Offset(x, y),
        math.max(0.6, (0.8 + 0.9 * hashUnit(i, 11, 12, 410)) * k),
        Paint()..color = withA(i.isEven ? white : const Color(0xFF2A1C15), 0.62 * layerAlpha),
      );
    }
  }

  void _drawSear(Canvas canvas, double cx, double surfaceY, double k, double motion, double quality,
      double layerAlpha, double beats, double energy, Color iron, Color ironLight, Color steel, Color steelDark,
      Color butter, Color flame, Color meatRaw, Color meatRawDark, Color meatCrust, Color meatCrustDark,
      Color meatPink, Color hot, Color cream, Color white) {
    final stagePos = _stagePosition(args.lyrics);
    const fat = Color(0xFFF5D9AB);
    final q = clamp01((stagePos - 0.95) / 1.05);
    final panC = Offset(cx, surfaceY - 54 * k);
    final panR = 140 * k;
    final beatHit = math.pow(0.5 + 0.5 * math.sin(beats * 2 * math.pi), 2).toDouble();

    // Glow and shadow under pan.
    canvas.drawOval(
      Rect.fromCenter(center: panC + Offset(0, panR * 0.42), width: panR * 2.30, height: panR * 0.62),
      Paint()..color = withA(Colors.black, 0.42),
    );
    canvas.drawOval(
      Rect.fromCenter(center: Offset(panC.dx, panC.dy + panR * 0.10), width: panR * 2.40, height: panR * 0.72),
      Paint()
        ..blendMode = BlendMode.plus
        ..color = withA(hot, (0.14 + 0.10 * energy + 0.06 * beatHit) * layerAlpha),
    );

    // Flames licking around the pan rim.
    final flameCount = (11 * quality).round().clamp(6, 12);
    for (var i = 0; i < flameCount; i++) {
      final a = math.pi + (i / (flameCount - 1)) * math.pi;
      final bx = panC.dx + math.cos(a) * panR * 1.02;
      final by = panC.dy + panR * 0.34 + math.sin(a) * panR * 0.20;
      final flick = 0.55 + 0.45 * math.sin(_t * (7.5 + i * 0.7) * (0.35 + 0.65 * motion) + i * 1.7);
      final fh = panR * (0.20 + 0.20 * flick) * (0.65 + 0.5 * energy);
      final fw = panR * 0.07;
      final fpath = Path()
        ..moveTo(bx - fw, by)
        ..quadraticBezierTo(bx - fw * 0.8, by - fh * 0.55, bx + math.sin(_t * 5 + i) * fw * 0.5, by - fh)
        ..quadraticBezierTo(bx + fw * 0.8, by - fh * 0.55, bx + fw, by)
        ..close();
      canvas.drawPath(
        fpath,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [withA(flame, 0.85), withA(butter, 0.85), withA(Colors.transparent, 0.0)],
          ).createShader(Rect.fromLTWH(bx - fw, by - fh, fw * 2, fh)),
      );
    }

    // Handle pointing right.
    final handleAng = -0.16;
    canvas.save();
    canvas.translate(panC.dx, panC.dy);
    canvas.rotate(handleAng);
    final handleRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(panR * 0.92, -panR * 0.10, panR * 0.86, panR * 0.20),
      Radius.circular(panR * 0.10),
    );
    canvas.drawRRect(
      handleRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [ironLight, iron, steelDark],
        ).createShader(handleRect.outerRect),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(panR * 1.58, -panR * 0.075, panR * 0.10, panR * 0.15),
        Radius.circular(panR * 0.08),
      ),
      Paint()..color = iron,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(panR * 1.05, -panR * 0.035, panR * 0.44, panR * 0.035),
        Radius.circular(panR * 0.03),
      ),
      Paint()..color = withA(white, 0.22),
    );
    canvas.restore();

    // Pan body, wall, inner well, rim.
    final panRect = Rect.fromCircle(center: panC, radius: panR);
    canvas.drawCircle(
      panC,
      panR,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.25, -0.30),
          colors: [ironLight, iron, const Color(0xFF050506)],
          stops: const [0, 0.58, 1],
        ).createShader(panRect),
    );
    canvas.drawCircle(panC, panR * 0.87, Paint()..color = const Color(0xFF08090B));
    canvas.drawCircle(
      panC,
      panR * 0.87,
      Paint()
        ..shader = RadialGradient(
          colors: [withA(hot, 0.16 + 0.08 * energy), Colors.transparent],
        ).createShader(panRect),
    );
    canvas.drawCircle(
      panC,
      panR * 0.97,
      Paint()
        ..color = withA(steel, 0.34)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.4, 3.0 * k),
    );
    canvas.drawArc(
      Rect.fromCircle(center: panC, radius: panR * 0.94),
      math.pi * 1.08,
      math.pi * 0.5,
      false,
      Paint()
        ..color = withA(white, 0.30)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.6, 3.6 * k)
        ..strokeCap = StrokeCap.round,
    );

    // Butter pat melting in the pan.
    final butterC = panC + Offset(panR * 0.42, -panR * 0.36);
    final butterR = panR * (0.11 - 0.03 * q);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: butterC, width: butterR * 1.6, height: butterR * 1.05),
        Radius.circular(butterR * 0.25),
      ),
      Paint()..color = withA(butter, 0.94),
    );
    canvas.drawCircle(butterC + Offset(-butterR * 0.35, -butterR * 0.2), butterR * 0.30, Paint()..color = withA(white, 0.48));
    canvas.drawOval(
      Rect.fromCenter(center: butterC + Offset(0, butterR * 0.7), width: panR * (0.5 + 0.4 * q), height: panR * 0.10),
      Paint()..color = withA(butter, 0.20),
    );

    // Sizzle droplets around the steak.
    for (var i = 0; i < 10; i++) {
      final phase = (_t * (0.9 + 0.3 * (i % 3)) + i * 0.37) % 1.0;
      final ang = i * 1.9 + phase * 0.8;
      final rad = panR * (0.30 + 0.35 * hashUnit(i, 1, 2, 880) + phase * 0.16);
      if (rad > panR * 0.80) continue;
      final dropC = panC + Offset(math.cos(ang) * rad, math.sin(ang) * rad * 0.72);
      canvas.drawCircle(
        dropC,
        math.max(1.0, panR * 0.022 * (1 - phase * 0.5)),
        Paint()..color = withA(butter, (1 - phase) * 0.78),
      );
    }

    // Steak with a flip arc.
    final flipT = clamp01((q - 0.34) / 0.36);
    final flipAngle = flipT * math.pi;
    final squash = math.max(0.10, math.cos(flipAngle).abs());
    final lift = math.sin(flipAngle) * panR * 0.62 * motion;
    final sear = clamp01(0.25 + 0.75 * q);
    final sw = 198 * k;
    final sh = 92 * k * squash;
    final sc = Offset(panC.dx + math.sin(_t * 0.7) * 3 * k * motion, panC.dy - lift + 2 * k);
    // Sear marks underneath.
    if (flipT > 0.42) {
      final crust = _steakPath(sc, sw * 1.02, sh * 1.06);
      canvas.drawPath(crust, Paint()..color = mixColor(meatRaw, meatCrust, sear));
      canvas.save();
      canvas.clipPath(crust);
      for (var i = -2; i <= 2; i++) {
        canvas.drawLine(
          Offset(sc.dx + i * sw * 0.16 - sw * 0.3, sc.dy - sh * 0.6),
          Offset(sc.dx + i * sw * 0.16 + sw * 0.3, sc.dy + sh * 0.6),
          Paint()
            ..color = withA(meatCrustDark, 0.62)
            ..strokeWidth = math.max(2.0, 6 * k)
            ..strokeCap = StrokeCap.round,
        );
      }
      canvas.restore();
    } else {
      _cookedSteak(canvas, sc, sw, sh, k, sear, meatRaw, meatRawDark, meatCrust, meatCrustDark, meatPink, fat, white);
    }
    // Flip dust / steam at the apex.
    if (flipT > 0.15 && flipT < 0.88) {
      final puff = math.sin(flipT * math.pi);
      for (var i = 0; i < 3; i++) {
        canvas.drawCircle(
          Offset(panC.dx + (i - 1) * panR * 0.35, panC.dy - panR * (0.5 + 0.5 * i * 0.2) - lift * 0.35),
          panR * 0.09 * puff,
          Paint()..color = withA(white, 0.16 * puff * layerAlpha),
        );
      }
    }

    // Rising steam wisps.
    _steam(canvas, panC + Offset(0, -panR * 0.6), panR * 1.1, k, motion, 5, layerAlpha, white);
  }

  void _cookedSteak(Canvas canvas, Offset c, double w, double h, double k, double sear, Color meatRaw,
      Color meatRawDark, Color meatCrust, Color meatCrustDark, Color meatPink, Color fat, Color white) {
    _rawSteak(canvas, c, w, h, k, fat, mixColor(meatRaw, meatCrust, sear * 0.78), meatCrustDark, meatPink,
        mixColor(meatPink, white, 0.2), white);
    final body = _steakPath(c, w, h);
    canvas.save();
    canvas.clipPath(body);
    // Crust gradient overlay with sear stripes.
    canvas.drawPath(
      body,
      Paint()
        ..color = withA(mixColor(meatCrust, meatCrustDark, 0.35), 0.46 * sear),
    );
    for (var i = -2; i <= 2; i++) {
      final x = c.dx + i * w * 0.18;
      canvas.drawLine(
        Offset(x - w * 0.10, c.dy - h * 0.6),
        Offset(x + w * 0.14, c.dy + h * 0.6),
        Paint()
          ..color = withA(meatCrustDark, 0.38 * sear)
          ..strokeWidth = math.max(2.0, 5.5 * k)
          ..strokeCap = StrokeCap.round,
      );
    }
    canvas.restore();
  }

  void _drawSlice(Canvas canvas, double cx, double surfaceY, double k, double motion, double quality,
      double layerAlpha, double beats, double energy, Color woodTop, Color woodBottom, Color woodEdge,
      Color boardTop, Color boardBottom, Color fat, Color meatCrust, Color meatCrustDark, Color meatPink,
      Color meatRaw, Color hot, Color steel, Color steelDark, Color cream, Color white) {
    final stagePos = _stagePosition(args.lyrics);
    final q = clamp01((stagePos - 2.0) / 1.0);
    final boardW = 440 * k;
    final boardH = 148 * k;
    final boardRect = Rect.fromLTWH(cx - boardW / 2, surfaceY - boardH, boardW, boardH);
    _drawBoard(canvas, boardRect, k, woodTop, woodBottom, woodEdge, false, boardTop, boardBottom, cream);

    final sc = Offset(boardRect.center.dx - 10 * k, boardRect.center.dy - 6 * k);
    final sw = 250 * k;
    final sh = 98 * k;
    final slices = 4;
    final gap = q * 24 * k;
    final spread = q * 44 * k;
    for (var i = 0; i < slices; i++) {
      final f = (i + 0.5) / slices;
      final sliceC = Offset(sc.dx - sw * 0.40 + sw * 0.80 * f + (f - 0.5) * (gap + spread), sc.dy + (f - 0.5) * 4 * k * q);
      final sliceW = sw / slices * 0.98;
      final bounds = Rect.fromCenter(center: sliceC, width: sliceW, height: sh * 0.96);
      canvas.save();
      canvas.clipRect(bounds.inflate(1));
      // Crust body clipped to the slice column.
      final body = _steakPath(sliceC, sw * 1.08, sh * 1.02);
      canvas.drawPath(body, Paint()..color = mixColor(meatCrust, meatCrustDark, 0.25));
      // Pink interior.
      final inner = _steakPath(sliceC, sw * 0.94, sh * 0.76);
      canvas.drawPath(
        inner,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [mixColor(meatPink, meatRaw, 0.35), meatPink, mixColor(meatPink, meatCrustDark, 0.28)],
            stops: const [0, 0.45, 1],
          ).createShader(Rect.fromCenter(center: sliceC, width: sliceW, height: sh)),
      );
      // Fat seams.
      for (var s = -1; s <= 1; s++) {
        canvas.drawLine(
          Offset(sliceC.dx + s * sliceW * 0.18, sliceC.dy - sh * 0.28),
          Offset(sliceC.dx + s * sliceW * 0.10, sliceC.dy + sh * 0.30),
          Paint()
            ..color = withA(fat, 0.62)
            ..strokeWidth = math.max(1.2, 2.4 * k)
            ..strokeCap = StrokeCap.round,
        );
      }
      canvas.restore();
      // Cut face highlight.
      if (i < slices - 1 && q > 0.05) {
        canvas.drawLine(
          Offset(sliceC.dx + sliceW * 0.50 + gap * 0.30, sliceC.dy - sh * 0.32),
          Offset(sliceC.dx + sliceW * 0.50 + gap * 0.30, sliceC.dy + sh * 0.34),
          Paint()
            ..color = withA(meatPink, 0.42 * q)
            ..strokeWidth = math.max(1.0, 2.0 * k),
        );
      }
    }

    // Chef knife sweeping across the steak.
    final knifeX = sc.dx - sw * 0.58 + sw * 1.18 * _easeInOutCubic(clamp01(q * 1.15));
    final knifeLift = math.sin(clamp01(q * 1.15) * math.pi) * sh * 0.35;
    final knifeAlpha = q <= 0.02 ? 0.0 : (q >= 0.98 ? 0.35 : 1.0);
    if (knifeAlpha > 0.02) {
      canvas.save();
      canvas.translate(knifeX, sc.dy - sh * 0.55 - knifeLift);
      canvas.rotate(-0.28 + 0.18 * q);
      final blade = Path()
        ..moveTo(-sw * 0.16, 0)
        ..lineTo(sw * 0.22, sh * 0.05)
        ..lineTo(sw * 0.24, sh * 0.34)
        ..lineTo(-sw * 0.16, sh * 0.26)
        ..close();
      canvas.drawPath(
        blade,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [withA(white, 0.96 * knifeAlpha), withA(steel, 0.92 * knifeAlpha), withA(steelDark, 0.88 * knifeAlpha)],
            stops: const [0, 0.35, 1],
          ).createShader(Rect.fromLTWH(-sw * 0.16, 0, sw * 0.40, sh * 0.34)),
      );
      canvas.drawLine(
        Offset(-sw * 0.16, sh * 0.27),
        Offset(sw * 0.24, sh * 0.35),
        Paint()
          ..color = withA(white, 0.72 * knifeAlpha)
          ..strokeWidth = math.max(1.2, 2.2 * k),
      );
      // Handle.
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(-sw * 0.42, sh * 0.05, sw * 0.28, sh * 0.17),
          Radius.circular(sh * 0.06),
        ),
        Paint()..color = withA(const Color(0xFF2B2019), knifeAlpha),
      );
      canvas.drawCircle(Offset(-sw * 0.32, sh * 0.11), math.max(1.4, 2.4 * k), Paint()..color = withA(steel, knifeAlpha));
      canvas.drawCircle(Offset(-sw * 0.24, sh * 0.14), math.max(1.4, 2.4 * k), Paint()..color = withA(steel, knifeAlpha));
      canvas.restore();
    }
  }

  void _drawPlated(Canvas canvas, double cx, double surfaceY, double k, double motion, double quality, double q,
      double finalQ, double beats, double energy, Color cream, Color white, Color meatCrust, Color meatCrustDark,
      Color meatPink, Color meatRaw, Color fat, Color sauce, Color hot, Color asparagus, Color asparagusTip,
      Color tomato, Color potato, Color wine, Color butter, Color flame, Color steel, Color steelDark,
      Color albumLight) {
    final plateC = Offset(cx, surfaceY - 48 * k);
    final rx = 196 * k;
    final ry = 68 * k;

    // Candle on the left (serve stage).
    if (finalQ > 0.02) {
      final ca = smoothstep(0.0, 0.5, finalQ);
      final candleC = Offset(cx - 224 * k, plateC.dy - 22 * k);
      canvas.drawOval(
        Rect.fromCenter(center: Offset(candleC.dx, surfaceY + 2 * k), width: 46 * k, height: 12 * k),
        Paint()..color = withA(Colors.black, 0.34 * ca),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(candleC.dx, candleC.dy + 20 * k), width: 20 * k, height: 70 * k),
          Radius.circular(4 * k),
        ),
        Paint()..color = withA(cream, 0.86 * ca),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(candleC.dx, candleC.dy + 18 * k), width: 21 * k, height: 4 * k),
          Radius.circular(2 * k),
        ),
        Paint()..color = withA(hot, 0.55 * ca),
      );
      // Flame.
      final sway = math.sin(_t * 7.0) * 3.0 * k * motion + math.sin(_t * 2.3) * 2.0 * k * motion;
      final fh = 28 * k * (0.88 + 0.12 * math.sin(_t * 11 + 0.6) * motion);
      final fpath = Path()
        ..moveTo(candleC.dx - 6 * k, candleC.dy - 18 * k)
        ..quadraticBezierTo(candleC.dx - 7 * k + sway * 0.4, candleC.dy - 18 * k - fh * 0.55, candleC.dx + sway, candleC.dy - 18 * k - fh)
        ..quadraticBezierTo(candleC.dx + 7 * k + sway * 0.4, candleC.dy - 18 * k - fh * 0.55, candleC.dx + 6 * k, candleC.dy - 18 * k)
        ..close();
      canvas.drawCircle(
        Offset(candleC.dx + sway * 0.2, candleC.dy - 18 * k - fh * 0.42),
        44 * k,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = RadialGradient(
            colors: [withA(butter, 0.26 * ca), Colors.transparent],
          ).createShader(Rect.fromCircle(center: Offset(candleC.dx, candleC.dy - 18 * k - fh * 0.35), radius: 44 * k)),
      );
      canvas.drawPath(
        fpath,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [withA(flame, 0.95 * ca), withA(butter, 0.95 * ca), withA(white, 0.7 * ca)],
            stops: const [0, 0.55, 1],
          ).createShader(Rect.fromLTWH(candleC.dx - 10 * k, candleC.dy - 18 * k - fh, 20 * k, fh)),
      );
    }

    // Wine glass on the right (serve stage).
    if (finalQ > 0.02) {
      final ca = smoothstep(0.0, 0.5, finalQ);
      final wc = Offset(cx + 226 * k, plateC.dy - 48 * k);
      // Stem and foot.
      canvas.drawLine(
        Offset(wc.dx, wc.dy + 2 * k),
        Offset(wc.dx, surfaceY - 6 * k),
        Paint()
          ..color = withA(steel, 0.70 * ca)
          ..strokeWidth = math.max(2.0, 3.6 * k),
      );
      canvas.drawOval(
        Rect.fromCenter(center: Offset(wc.dx, surfaceY - 5 * k), width: 52 * k, height: 11 * k),
        Paint()..color = withA(steel, 0.50 * ca),
      );
      final bowl = Path()
        ..moveTo(wc.dx - 28 * k, wc.dy - 44 * k)
        ..quadraticBezierTo(wc.dx - 31 * k, wc.dy + 12 * k, wc.dx, wc.dy + 16 * k)
        ..quadraticBezierTo(wc.dx + 31 * k, wc.dy + 12 * k, wc.dx + 28 * k, wc.dy - 44 * k)
        ..close();
      canvas.drawPath(bowl, Paint()..color = withA(white, 0.10 * ca));
      canvas.save();
      canvas.clipPath(bowl);
      canvas.drawRect(
        Rect.fromLTWH(wc.dx - 34 * k, wc.dy - 8 * k, 68 * k, 32 * k),
        Paint()
          ..shader = LinearGradient(
            colors: [withA(wine, 0.92 * ca), withA(mixColor(wine, hot, 0.25), 0.92 * ca)],
          ).createShader(Rect.fromLTWH(wc.dx - 34 * k, wc.dy - 8 * k, 68 * k, 32 * k)),
      );
      canvas.drawOval(
        Rect.fromCenter(center: Offset(wc.dx, wc.dy - 8 * k), width: 44 * k, height: 8 * k),
        Paint()..color = withA(mixColor(wine, const Color(0xFFFF9AA8), 0.35), 0.75 * ca),
      );
      canvas.restore();
      canvas.drawPath(
        bowl,
        Paint()
          ..color = withA(white, 0.46 * ca)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.4, 2.4 * k),
      );
      canvas.drawLine(
        Offset(wc.dx - 20 * k, wc.dy - 34 * k),
        Offset(wc.dx - 22 * k, wc.dy - 6 * k),
        Paint()
          ..color = withA(white, 0.34 * ca)
          ..strokeWidth = math.max(1.6, 3.0 * k)
          ..strokeCap = StrokeCap.round,
      );
    }

    // Plate shadow and body.
    canvas.drawOval(
      Rect.fromCenter(center: plateC + Offset(0, ry * 0.42), width: rx * 2.08, height: ry * 1.55),
      Paint()..color = withA(Colors.black, 0.46),
    );
    canvas.drawOval(
      Rect.fromCenter(center: plateC, width: rx * 2, height: ry * 2),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [white, cream, mixColor(cream, albumLight, 0.35)],
          stops: const [0, 0.55, 1],
        ).createShader(Rect.fromCenter(center: plateC, width: rx * 2, height: ry * 2)),
    );
    canvas.drawOval(
      Rect.fromCenter(center: plateC, width: rx * 1.72, height: ry * 1.68),
      Paint()..color = withA(mixColor(cream, albumLight, 0.18), 0.88),
    );
    canvas.drawOval(
      Rect.fromCenter(center: plateC, width: rx * 1.72, height: ry * 1.68),
      Paint()
        ..color = withA(white, 0.36)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.2, 2.4 * k),
    );
    canvas.drawArc(
      Rect.fromCenter(center: plateC, width: rx * 1.94, height: ry * 1.94),
      math.pi * 1.08,
      math.pi * 0.42,
      false,
      Paint()
        ..color = withA(white, 0.62)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2.0, 4.0 * k)
        ..strokeCap = StrokeCap.round,
    );

    final appear = smoothstep(0.10, 0.72, q);

    // Sauce swoosh.
    final saucePath = Path()
      ..moveTo(plateC.dx - rx * 0.62, plateC.dy + ry * 0.34)
      ..cubicTo(plateC.dx - rx * 0.40, plateC.dy + ry * 0.72, plateC.dx - rx * 0.02, plateC.dy + ry * 0.56,
          plateC.dx + rx * 0.20, plateC.dy + ry * 0.30);
    canvas.drawPath(
      saucePath,
      Paint()
        ..color = withA(sauce, 0.80 * appear)
        ..style = PaintingStyle.stroke
        ..strokeWidth = rx * 0.11
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawPath(
      saucePath..shift(const Offset(0, -2)),
      Paint()
        ..color = withA(mixColor(sauce, hot, 0.30), 0.28 * appear)
        ..style = PaintingStyle.stroke
        ..strokeWidth = rx * 0.03
        ..strokeCap = StrokeCap.round,
    );

    // Potato mash quenelle top-left.
    if (appear > 0.02) {
      final mashC = Offset(plateC.dx - rx * 0.42, plateC.dy - ry * 0.16);
      canvas.save();
      canvas.translate(mashC.dx, mashC.dy);
      canvas.rotate(-0.35);
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: 92 * k * appear, height: 44 * k * appear),
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.25, -0.35),
            colors: [white, potato, mixColor(potato, albumLight, 0.35)],
            stops: const [0, 0.6, 1],
          ).createShader(Rect.fromCenter(center: Offset.zero, width: 92 * k, height: 44 * k)),
      );
      for (var s = -1; s <= 1; s++) {
        canvas.drawArc(
          Rect.fromCenter(center: Offset(s * 8 * k, 2 * k), width: 58 * k, height: 22 * k),
          math.pi * 1.05,
          math.pi * 0.75,
          false,
          Paint()
            ..color = withA(mixColor(potato, albumLight, 0.5), 0.45 * appear)
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(1.0, 1.8 * k),
        );
      }
      canvas.restore();
      // Chive specks.
      for (var i = 0; i < 5; i++) {
        canvas.drawCircle(
          mashC + Offset((hashUnit(i, 1, 2, 74) - 0.5) * 46 * k, (hashUnit(i, 3, 4, 74) - 0.5) * 18 * k),
          math.max(1.0, 1.8 * k),
          Paint()..color = withA(asparagus, 0.76 * appear),
        );
      }
    }

    // Fanned steak slices centre-left.
    if (appear > 0.02) {
      final fanC = Offset(plateC.dx - rx * 0.02, plateC.dy - ry * 0.02);
      final sliceW = 112 * k;
      final sliceH = 62 * k;
      for (var i = 0; i < 4; i++) {
        final t = i / 3;
        final ang = -0.38 + 0.26 * i + (1 - appear) * 0.12;
        final pos = Offset(
          fanC.dx - 46 * k + i * 30 * k + (1 - appear) * (i - 1.5) * 14 * k,
          fanC.dy - 12 * k + t * 20 * k + (1 - appear) * 12 * k,
        );
        canvas.save();
        canvas.translate(pos.dx, pos.dy);
        canvas.rotate(ang);
        // Contact shadow.
        canvas.drawOval(
          Rect.fromCenter(center: Offset(0, sliceH * 0.34), width: sliceW * 0.96, height: sliceH * 0.78),
          Paint()..color = withA(Colors.black, 0.22 * appear),
        );
        // Crust edge and pink interior.
        final edge = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: sliceW, height: sliceH),
          Radius.circular(sliceH * 0.48),
        );
        canvas.drawRRect(
          edge,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [mixColor(meatCrust, meatCrustDark, 0.15), meatCrustDark],
            ).createShader(Rect.fromCenter(center: Offset.zero, width: sliceW, height: sliceH)),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(0, -sliceH * 0.02), width: sliceW * 0.88, height: sliceH * 0.66),
            Radius.circular(sliceH * 0.33),
          ),
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [mixColor(meatPink, meatRaw, 0.26), meatPink, mixColor(meatPink, meatCrustDark, 0.22)],
              stops: const [0, 0.5, 1],
            ).createShader(Rect.fromCenter(center: Offset.zero, width: sliceW, height: sliceH)),
        );
        // Fat seam and sheen.
        canvas.drawLine(
          Offset(-sliceW * 0.20, -sliceH * 0.20),
          Offset(-sliceW * 0.06, sliceH * 0.20),
          Paint()
            ..color = withA(fat, 0.72)
            ..strokeWidth = math.max(1.2, 2.2 * k)
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawOval(
          Rect.fromCenter(center: Offset(-sliceW * 0.16, -sliceH * 0.15), width: sliceW * 0.28, height: sliceH * 0.10),
          Paint()..color = withA(white, 0.24),
        );
        canvas.restore();
      }
    }

    // Asparagus bundle on the right.
    if (appear > 0.02) {
      final base = Offset(plateC.dx + rx * 0.36, plateC.dy + ry * 0.18);
      for (var i = 0; i < 4; i++) {
        canvas.save();
        canvas.translate(base.dx + (i - 1.5) * 8 * k, base.dy - i * 2 * k + (1 - appear) * 18 * k);
        canvas.rotate(-0.52 + i * 0.07);
        final len = (128 - i * 7) * k;
        canvas.drawLine(
          Offset.zero,
          Offset(len, 0),
          Paint()
            ..color = mixColor(asparagus, const Color(0xFF000000), 0.10 * (i % 2))
            ..strokeWidth = math.max(4.0, 9 * k)
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawLine(
          Offset(len * 0.10, -1.6 * k),
          Offset(len * 0.94, -1.6 * k),
          Paint()
            ..color = withA(white, 0.22)
            ..strokeWidth = math.max(1.0, 2.0 * k)
            ..strokeCap = StrokeCap.round,
        );
        // Tip.
        final tipPath = Path()
          ..moveTo(len, -5 * k)
          ..quadraticBezierTo(len + 22 * k, -4 * k, len + 26 * k, 0)
          ..quadraticBezierTo(len + 20 * k, 5 * k, len, 5 * k)
          ..close();
        canvas.drawPath(tipPath, Paint()..color = withA(asparagusTip, 0.95 * appear));
        canvas.restore();
      }
    }

    // Roasted tomato halves.
    if (appear > 0.02) {
      for (var i = 0; i < 2; i++) {
        final tc = Offset(plateC.dx + rx * 0.34 + i * 42 * k, plateC.dy - ry * 0.34 + i * 10 * k);
        final tr = 25 * k;
        canvas.drawCircle(
          tc + Offset(0, tr * 0.28),
          tr * 0.95,
          Paint()..color = withA(Colors.black, 0.20 * appear),
        );
        canvas.drawCircle(
          tc,
          tr * appear,
          Paint()
            ..shader = RadialGradient(
              center: const Alignment(-0.3, -0.35),
              colors: [mixColor(tomato, const Color(0xFFFF8A70), 0.40), tomato,
                mixColor(tomato, const Color(0xFF5F120A), 0.45)],
              stops: const [0, 0.55, 1],
            ).createShader(Rect.fromCircle(center: tc, radius: tr)),
        );
        canvas.drawCircle(
          tc,
          tr * 0.66 * appear,
          Paint()..color = withA(mixColor(tomato, butter, 0.30), 0.70),
        );
        for (var s = 0; s < 4; s++) {
          final a = s * math.pi / 2 + 0.6;
          canvas.drawCircle(
            tc + Offset(math.cos(a) * tr * 0.34, math.sin(a) * tr * 0.34),
            math.max(1.0, tr * 0.11),
            Paint()..color = withA(const Color(0xFFF8DA7A), 0.85 * appear),
          );
        }
        canvas.drawArc(
          Rect.fromCircle(center: tc, radius: tr * 0.86),
          math.pi * 1.08,
          math.pi * 0.45,
          false,
          Paint()
            ..color = withA(const Color(0xFF1C0D08), 0.32 * appear)
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(2.0, 4.0 * k),
        );
      }
    }

    // Steam wisps and sparkles for the serve stage.
    if (finalQ > 0.05) {
      _steam(canvas, Offset(plateC.dx - rx * 0.04, plateC.dy - ry * 0.25), rx * 0.45, k, motion, 4, finalQ, white);
      for (var i = 0; i < 6; i++) {
        final blink = 0.5 + 0.5 * math.sin(_t * (2.2 + i * 0.3) + i * 1.7);
        final sx = plateC.dx + (hashUnit(i, 1, 2, 990) - 0.5) * rx * 1.65;
        final sy = plateC.dy - ry * 0.30 - hashUnit(i, 3, 4, 990) * ry * 0.95;
        final r = (4.0 + 6.0 * hashUnit(i, 5, 6, 990)) * k * (0.5 + 0.5 * blink) * finalQ;
        if (r <= 0.4) continue;
        final star = _star4(Offset(sx, sy), r, r * 0.22);
        canvas.drawPath(star, Paint()..color = withA(white, (0.35 + 0.50 * blink) * finalQ));
        canvas.drawCircle(
          Offset(sx, sy),
          r * 1.6,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = RadialGradient(
              colors: [withA(butter, 0.22 * finalQ * blink), Colors.transparent],
            ).createShader(Rect.fromCircle(center: Offset(sx, sy), radius: r * 1.6)),
        );
      }
    }
  }

  void _steam(Canvas canvas, Offset base, double width, double k, double motion, int count, double alpha,
      Color white) {
    for (var i = 0; i < count; i++) {
      final speed = 0.15 + 0.05 * (i % 3);
      final phase = (i / count + (_t * speed * (0.35 + 0.65 * motion))) % 1.0;
      final x = base.dx + (i - (count - 1) / 2) * width / math.max(1, count) +
          math.sin(_t * 1.4 + i * 1.8 + phase * 4) * width * 0.06 * motion;
      final y = base.dy - phase * math.max(46.0, width * 0.72);
      final r = math.max(4.0, width * (0.05 + 0.07 * phase));
      final a = math.sin(phase * math.pi) * 0.20 * alpha;
      canvas.drawCircle(
        Offset(x, y),
        r,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = RadialGradient(
            colors: [withA(white, a), withA(white, a * 0.35), Colors.transparent],
          ).createShader(Rect.fromCircle(center: Offset(x, y), radius: r)),
      );
    }
  }

  void _drawStageHud(Canvas canvas, Size size, double k, double stagePos, int stageIdx, Color hot, Color cream,
      Color white, Color steel, double motion) {
    final w = size.width;
    final h = size.height;
    final isSmall = w < 260;
    // Title.
    final title = textPainterFor(
      'STEAK NIGHT',
      size: isSmall ? 7.0 : 11.0,
      weight: FontWeight.w800,
      color: withA(cream, 0.72),
      letterSpacing: 2.2,
      fontFamily: args.settings.font.family,
    );
    title.paint(canvas, Offset(w * 0.055, h * 0.045));
    title.dispose();
    // Recipe progress caption.
    final sub = textPainterFor(
      'RECIPE ${stageIdx + 1} / 5',
      size: isSmall ? 5.8 : 8.2,
      weight: FontWeight.w700,
      color: withA(cream, 0.40),
      letterSpacing: 1.2,
      fontFamily: args.settings.font.family,
    );
    sub.paint(canvas, Offset(w * 0.945 - sub.width, h * 0.048));
    sub.dispose();

    // Stage labels.
    final rowY = h * 0.095;
    final stepW = w * 0.90 / 5;
    final startX = w * 0.05;
    final fontSize = isSmall ? 5.8 : 8.8;
    // Connecting track.
    canvas.drawLine(
      Offset(startX + stepW * 0.5, rowY + fontSize * 0.55),
      Offset(startX + stepW * 4.5, rowY + fontSize * 0.55),
      Paint()
        ..color = withA(cream, 0.14)
        ..strokeWidth = math.max(1.0, 1.6 * k),
    );
    final doneK = clamp01(stagePos / 5.0);
    canvas.drawLine(
      Offset(startX + stepW * 0.5, rowY + fontSize * 0.55),
      Offset(startX + stepW * (0.5 + 4.0 * doneK), rowY + fontSize * 0.55),
      Paint()
        ..color = withA(hot, 0.58)
        ..strokeWidth = math.max(1.2, 2.0 * k)
        ..strokeCap = StrokeCap.round,
    );
    for (var i = 0; i < 5; i++) {
      final active = i == stageIdx;
      final done = i < stageIdx || doneK >= (i + 1) / 5.0 - 0.001;
      final label = textPainterFor(
        stageLabels[i],
        size: active ? fontSize * 1.08 : fontSize,
        weight: active ? FontWeight.w900 : FontWeight.w700,
        color: active
            ? withA(white, 0.98)
            : (done ? withA(mixColor(cream, hot, 0.30), 0.78) : withA(cream, 0.28)),
        letterSpacing: 0.8,
        fontFamily: args.settings.font.family,
      );
      final cx = startX + stepW * (i + 0.5);
      label.paint(canvas, Offset(cx - label.width / 2, rowY));
      label.dispose();
      // Dot.
      final dotC = Offset(cx, rowY + fontSize * 0.55);
      canvas.drawCircle(
        dotC,
        active ? 3.6 : 2.3,
        Paint()
          ..color = active ? withA(white, 0.96) : (done ? withA(hot, 0.82) : withA(cream, 0.26)),
      );
      if (active) {
        final pulse = 0.5 + 0.5 * math.sin(_t * 5.0) * motion;
        canvas.drawCircle(
          dotC,
          7.0 + 2.0 * pulse,
          Paint()
            ..color = withA(hot, 0.16 + 0.12 * pulse)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2,
        );
      }
    }
  }

  void _drawCaptionBand(Canvas canvas, Size size, double k, double captionTop, Color hot, Color cream, Color white,
      Color bgTop, double motion) {
    final w = size.width;
    final h = size.height;
    final plate = RRect.fromRectAndRadius(
      Rect.fromLTRB(w * 0.045, captionTop, w * 0.955, h - h * 0.035),
      Radius.circular(14 * k),
    );
    canvas.drawRRect(plate, Paint()..color = withA(mixColor(bgTop, const Color(0xFF050405), 0.35), 0.80));
    canvas.drawRRect(
      plate,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [withA(cream, 0.20), withA(hot, 0.16), withA(cream, 0.05)],
        ).createShader(plate.outerRect)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.2, 1.8 * k),
    );
    // Warm underline accent at the top edge.
    canvas.drawLine(
      Offset(plate.outerRect.left + 22 * k, captionTop + 1),
      Offset(plate.outerRect.left + 60 * k, captionTop + 1),
      Paint()
        ..color = withA(hot, 0.72)
        ..strokeWidth = math.max(1.6, 2.6 * k)
        ..strokeCap = StrokeCap.round,
    );

    final lyrics = args.lyrics;
    final fs = math.max(11.0, math.min(w * 0.082, (h - captionTop) * 0.235) * (args.preview ? 1.0 : args.settings.textScale));
    final wraps = wrapLyrics(
      lyrics,
      fontSize: fs,
      maxWidth: plate.outerRect.width * 0.84,
      fontFamily: args.settings.font.family,
      weight: FontWeight.w700,
    );
    if (wraps.isEmpty) return;
    var current = 0;
    for (var i = 0; i < wraps.length; i++) {
      if (wraps[i].start - 0.22 <= _t) {
        current = i;
      } else {
        break;
      }
    }
    final cur = wraps[current];
    final next = current + 1 < wraps.length ? wraps[current + 1] : null;
    final cy = plate.outerRect.center.dy;
    final enter = smoothstep(cur.start - 0.22, cur.start - 0.02, _t);
    final leaveStart = next == null ? cur.end + 2.0 : math.min(cur.end - 0.05, next.start - 0.20);
    final leave = next == null ? 0.0 : smoothstep(leaveStart, leaveStart + 0.28, _t);
    if (current > 0) {
      final prev = wraps[current - 1];
      final prevLeave = smoothstep(cur.start - 0.22, cur.start + 0.16, _t);
      if (prevLeave < 0.99) {
        paintWrappedLine(
          canvas,
          prev,
          centerX: plate.outerRect.center.dx,
          centerY: cy - prevLeave * fs * 1.12,
          fontSize: fs,
          lineHeight: fs * 1.18,
          lit: withA(cream, 0.78),
          unlit: withA(cream, 0.38),
          accent: hot,
          time: _t,
          opacity: (1 - prevLeave) * 0.42,
          fontFamily: args.settings.font.family,
          weight: FontWeight.w700,
          glow: false,
          shadowY: 0,
        );
      }
    }
    final alpha = enter * (1 - leave);
    if (alpha > 0.01) {
      final rise = (1 - easeOutCubic(enter)) * fs * 0.35 - leave * fs * 0.32;
      paintWrappedLine(
        canvas,
        cur,
        centerX: plate.outerRect.center.dx,
        centerY: cy + rise,
        fontSize: fs,
        lineHeight: fs * 1.18,
        lit: white,
        unlit: withA(cream, 0.56),
        accent: hot,
        time: _t,
        opacity: alpha,
        fontFamily: args.settings.font.family,
        weight: FontWeight.w700,
        glow: true,
        shadowY: 1.5,
      );
    }
  }

  void _drawVignette(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = Rect.fromLTWH(0, 0, w, h);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          radius: 1.0,
          colors: [Colors.transparent, withA(Colors.black, 0.34)],
          stops: const [0.66, 1],
        ).createShader(rect),
    );
  }

  double _outBack(double t) {
    final x = clamp01(t);
    const c1 = 1.70158;
    const c3 = c1 + 1;
    return 1 + c3 * math.pow(x - 1, 3) + c1 * math.pow(x - 1, 2);
  }

  double _easeInOutCubic(double t) => easeInOutCubic(t);

  Path _star4(Offset c, double outer, double inner) {
    final path = Path();
    for (var i = 0; i < 8; i++) {
      final r = i.isEven ? outer : inner;
      final a = i * math.pi / 4;
      final p = Offset(c.dx + math.cos(a) * r, c.dy + math.sin(a) * r);
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    path.close();
    return path;
  }

  @override
  bool shouldRepaint(covariant _CookingPainter oldDelegate) =>
      oldDelegate.args.time != args.time ||
      oldDelegate.args.lineIndex != args.lineIndex ||
      oldDelegate.args.canvas != args.canvas;
}
