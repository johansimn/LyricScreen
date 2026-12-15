import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/album_colors.dart';
import '../../core/models.dart';
import '../color_utils.dart';
import 'effect_stage.dart';

/// Ink on paper: a warm sheet, a wet drop under each word, a wash that follows the voice, a
/// coffee-ring edge, capillary fibres, brush tails, satellite drops and a moving iridescent film
/// while the ink is wet. The letters stay crisp and readable; old lines dry to a faint tide mark.
class InkStage extends StatelessWidget {
  const InkStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: args.canvas.width,
      height: args.canvas.height,
      child: RepaintBoundary(
        child: CustomPaint(painter: _InkPainter(args)),
      ),
    );
  }
}

class _InkPainter extends CustomPainter {
  _InkPainter(this.args);

  final EffectStageArgs args;

  @override
  void paint(Canvas canvas, Size size) {
    final fs = _fontSize(size);
    final palette = _InkPalette(args.colors);
    final paper = _Paper(args, fs);
    paper.paint(canvas, size);

    final current = args.lineIndex.clamp(0, args.lyrics.lines.length - 1);
    final lines = <_LineLayout>[];
    if (current > 0) {
      lines.add(_layoutLine(args.lyrics.lines[current - 1], current - 1, size, fs));
    }
    lines.add(_layoutLine(args.lyrics.lines[current], current, size, fs));

    for (final line in lines) {
      final presence = _presence(line, current, args.time);
      if (presence <= 0.001) continue;
      _paintLine(canvas, line, presence, fs, palette);
    }
  }

  double _fontSize(Size size) {
    final base = args.preview
        ? math.min(size.width * 0.085, size.height * 0.19)
        : math.min(size.width * 0.072, size.height * 0.16);
    final scale = args.preview ? 1.0 : args.settings.textScale;
    return (base * scale).clamp(11.0, 62.0).toDouble();
  }

  double _presence(_LineLayout line, int current, double t) {
    if (line.index == current) {
      final appear = _smoothstep(line.line.start - 0.35, line.line.start, t);
      final leave = _smoothstep(line.line.end - 0.175, line.line.end + 0.85, t);
      return appear * (1 - leave);
    }
    final leave = _smoothstep(line.line.end - 0.175, line.line.end + 0.85, t);
    return 1 - leave;
  }

  void _paintLine(Canvas canvas, _LineLayout line, double presence, double fs, _InkPalette palette) {
    final t = args.time;
    final tails = <_Tail>[];
    final blots = <_Blot>[];
    for (final word in line.words) {
      if (t <= word.word.start) continue;
      final seed = _seed(line.index, word.index);
      tails.add(_Tail.build(word, t, fs, seed));
      blots.add(_Blot.build(word, t, fs, seed));
    }

    // Tails sit under the wash, so the pool reads as the source of the blot.
    for (final tail in tails) {
      canvas.drawPath(
        tail.halo,
        Paint()
          ..color = palette.dilute.withValues(alpha: 0.30 * presence)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, fs * 0.035),
      );
      canvas.drawPath(
        tail.strokes,
        Paint()
          ..color = palette.body.withValues(alpha: 0.72 * presence)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.7, fs * 0.018)
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawPath(
        tail.strokes,
        Paint()
          ..color = palette.rim.withValues(alpha: 0.22 * presence)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.4, fs * 0.006)
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawPath(tail.drops, Paint()..color = palette.dense.withValues(alpha: 0.92 * presence));
      canvas.drawPath(tail.lights, Paint()..color = Colors.white.withValues(alpha: 0.55 * presence));
    }

    for (final blot in blots) {
      canvas.drawPath(
        blot.fringe,
        Paint()
          ..color = palette.dilute.withValues(alpha: 0.30 * presence)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, fs * 0.028),
      );
      canvas.drawPath(
        blot.hairs,
        Paint()
          ..color = palette.dilute.withValues(alpha: 0.42 * presence)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.5, fs * 0.012)
          ..strokeCap = StrokeCap.round,
      );
      final wash = presence * (1 - 0.18 * blot.dryness);
      canvas.drawPath(
        blot.body,
        Paint()
          ..shader = LinearGradient(
            colors: [
              palette.dense.withValues(alpha: 0.96 * wash),
              palette.body.withValues(alpha: 0.93 * wash),
            ],
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
          ).createShader(Rect.fromLTRB(blot.left, 0, blot.right, 1)),
      );

      canvas.save();
      canvas.clipPath(blot.body);
      canvas.drawPath(
        blot.rim,
        Paint()
          ..color = palette.rim.withValues(alpha: 0.55 * presence)
          ..style = PaintingStyle.stroke
          ..strokeWidth = fs * 0.13
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, fs * 0.04),
      );
      canvas.drawPath(
        blot.body,
        Paint()
          ..color = palette.rim.withValues(alpha: 0.85 * presence)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.0, fs * 0.026),
      );
      canvas.drawPath(
        blot.tide,
        Paint()
          ..color = palette.rim.withValues(alpha: 0.28 * presence)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.6, fs * 0.014),
      );
      canvas.drawPath(blot.grains, Paint()..color = palette.grain.withValues(alpha: 0.34 * presence));

      if (blot.wet > 0.01) {
        canvas.drawPath(
          blot.body,
          Paint()..color = Colors.white.withValues(alpha: 0.30 * blot.wet * presence),
        );
        canvas.saveLayer(Offset.zero & args.canvas, Paint());
        canvas.drawPath(
          blot.body,
          Paint()..color = Colors.white.withValues(alpha: 0.18 * blot.wet * presence),
        );
        canvas.drawPath(
          blot.body,
          Paint()
            ..shader = LinearGradient(
              colors: [
                palette.iridA.withValues(alpha: 0.10 * presence),
                palette.iridB.withValues(alpha: 0.16 * presence),
                palette.iridA.withValues(alpha: 0.08 * presence),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ).createShader(Offset.zero & args.canvas),
        );
        canvas.restore();
      }
      if (blot.dryness > 0.01) {
        canvas.drawPath(
          blot.body,
          Paint()
            ..color = palette.dryEdge.withValues(alpha: 0.20 * blot.dryness * presence)
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.5, fs * 0.012),
        );
      }
      canvas.restore();

      canvas.drawPath(blot.drops, Paint()..color = palette.dense.withValues(alpha: 0.95 * presence));
      canvas.drawPath(
        blot.drops,
        Paint()
          ..color = palette.rim.withValues(alpha: 0.80 * presence)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.5, fs * 0.012),
      );
      canvas.drawPath(blot.dropLights, Paint()..color = Colors.white.withValues(alpha: 0.70 * presence));
    }

    // Crisp pigment letters. Unlit letters are a soft dry brown; each letter takes the ink at its
    // sung moment, then dries back slightly.
    for (final word in line.words) {
      final dur = math.max(word.word.end - word.word.start, 0.1);
      final dryness = _smoothstep(word.word.end + 0.15, word.word.end + 2.4, t);
      for (final glyph in word.glyphs) {
        final at = word.word.start + (glyph.x / math.max(word.width, 1)) * dur * 0.92;
        final lit = _attack(t - at);
        final unlitAlpha = presence * (0.42 + 0.18 * lit) * (1 - 0.16 * dryness);
        _paintGlyph(canvas, glyph, word, palette.offInk.withValues(alpha: unlitAlpha));
        if (t > word.word.start) {
          final alpha = presence * (0.55 + 0.45 * lit) * (1 - 0.20 * dryness);
          _paintGlyph(canvas, glyph, word, palette.onInk.withValues(alpha: alpha));
        }
      }
    }
  }

  void _paintGlyph(Canvas canvas, _Glyph glyph, _WordLayout word, Color color) {
    final painter = TextPainter(
      text: TextSpan(text: glyph.text, style: glyph.style.copyWith(color: color)),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, Offset(word.left + glyph.x, word.centerY - painter.height / 2));
  }

  _LineLayout _layoutLine(LyricLine line, int index, Size size, double fs) {
    final style = TextStyle(
      fontSize: fs,
      fontFamily: args.settings.font.family,
      fontWeight: FontWeight.w700,
      height: 1.08,
    );
    final maxWidth = size.width * 0.74;
    final space = _measure(' ', style).width;
    final widths = line.words.map((w) => _measure(w.display.isEmpty ? ' ' : w.display, style).width).toList();
    final rows = <List<int>>[[]];
    var rowWidth = 0.0;
    for (var i = 0; i < widths.length; i++) {
      final add = rows.last.isEmpty ? widths[i] : widths[i] + space;
      if (rowWidth + add > maxWidth && rows.last.isNotEmpty) {
        rows.add([i]);
        rowWidth = widths[i];
      } else {
        rows.last.add(i);
        rowWidth += add;
      }
    }
    final lineHeight = fs * 1.5;
    final words = <_WordLayout>[];
    for (var r = 0; r < rows.length; r++) {
      final row = rows[r];
      final total = row.fold<double>(0, (sum, i) => sum + widths[i]) + space * math.max(0, row.length - 1);
      var x = -total / 2;
      for (final i in row) {
        final w = line.words[i];
        final left = size.width / 2 + x;
        final centerY = size.height / 2 + (r - (rows.length - 1) / 2) * lineHeight;
        words.add(_WordLayout(
          word: w,
          index: i,
          left: left,
          centerY: centerY,
          width: widths[i],
          glyphs: _glyphs(w.display.isEmpty ? ' ' : w.display, style, widths[i]),
        ));
        x += widths[i] + space;
      }
    }
    return _LineLayout(index: index, line: line, words: words);
  }

  List<_Glyph> _glyphs(String text, TextStyle style, double wordWidth) {
    final glyphs = <_Glyph>[];
    var total = 0.0;
    for (final rune in text.runes) {
      final ch = String.fromCharCode(rune);
      final width = _measure(ch, style).width;
      glyphs.add(_Glyph(text: ch, x: total, width: width, style: style));
      total += width;
    }
    final scale = total > 0 ? wordWidth / total : 1.0;
    var x = 0.0;
    for (var i = 0; i < glyphs.length; i++) {
      final g = glyphs[i];
      glyphs[i] = _Glyph(text: g.text, x: x, width: g.width * scale, style: style);
      x += g.width * scale;
    }
    return glyphs;
  }

  TextPainter _measure(String text, TextStyle style) => TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
      )..layout();

  int _seed(int line, int word) => (line * 977 + word * 131 + 17) & 0x7fffffff;

  @override
  bool shouldRepaint(covariant _InkPainter oldDelegate) =>
      oldDelegate.args.time != args.time ||
      oldDelegate.args.lineIndex != args.lineIndex ||
      oldDelegate.args.canvas != args.canvas ||
      oldDelegate.args.colors != args.colors ||
      oldDelegate.args.settings.reduceMotion != args.settings.reduceMotion ||
      oldDelegate.args.settings.textScale != args.settings.textScale ||
      oldDelegate.args.settings.font != args.settings.font;
}

class _LineLayout {
  const _LineLayout({required this.index, required this.line, required this.words});
  final int index;
  final LyricLine line;
  final List<_WordLayout> words;
}

class _WordLayout {
  const _WordLayout({
    required this.word,
    required this.index,
    required this.left,
    required this.centerY,
    required this.width,
    required this.glyphs,
  });
  final LyricWord word;
  final int index;
  final double left;
  final double centerY;
  final double width;
  final List<_Glyph> glyphs;
}

class _Glyph {
  const _Glyph({required this.text, required this.x, required this.width, required this.style});
  final String text;
  final double x;
  final double width;
  final TextStyle style;
}

class _Tail {
  _Tail({required this.strokes, required this.halo, required this.drops, required this.lights});

  final Path strokes;
  final Path halo;
  final Path drops;
  final Path lights;

  factory _Tail.build(_WordLayout word, double t, double fs, int seed) {
    final strokes = Path();
    final halo = Path();
    final drops = Path();
    final lights = Path();
    final age = t - word.word.start;
    final grow = _easeOutCubic(_clamp01(age / 0.30));
    final h = _hash3(seed, 501, 0);
    final left = word.left - fs * 0.08;
    final tailLen = fs * (0.32 + 0.58 * h.$1) * grow;
    for (var bristle = 0; bristle < 6; bristle++) {
      final y = word.centerY + (bristle - 2.5) * fs * 0.034;
      final endX = left - tailLen * (0.62 + 0.38 * h.$2);
      final endY = y + (h.$3 - 0.5) * fs * 0.16 + (bristle - 2.5) * fs * 0.012;
      final path = Path()
        ..moveTo(left, y)
        ..quadraticBezierTo(left - tailLen * 0.45, y + (h.$3 - 0.5) * fs * 0.10, endX, endY);
      strokes.addPath(path, Offset.zero);
    }
    final pool = Rect.fromCenter(center: Offset(left, word.centerY), width: fs * 0.26, height: fs * 0.20);
    halo.addOval(pool.inflate(fs * 0.05));
    drops.addOval(pool);
    if (grow > 0.7) {
      lights.addOval(Rect.fromLTWH(pool.left + fs * 0.035, pool.top + fs * 0.035, fs * 0.055, fs * 0.035));
    }
    return _Tail(strokes: strokes, halo: halo, drops: drops, lights: lights);
  }
}

class _Blot {
  _Blot({
    required this.body,
    required this.fringe,
    required this.tide,
    required this.rim,
    required this.hairs,
    required this.grains,
    required this.drops,
    required this.dropLights,
    required this.left,
    required this.right,
    required this.wet,
    required this.dryness,
  });

  final Path body;
  final Path fringe;
  final Path tide;
  final Path rim;
  final Path hairs;
  final Path grains;
  final Path drops;
  final Path dropLights;
  final double left;
  final double right;
  final double wet;
  final double dryness;

  factory _Blot.build(_WordLayout word, double t, double fs, int seed) {
    final age = t - word.word.start;
    final dur = math.max(word.word.end - word.word.start, 0.1);
    final land = _attack(age);
    final creep = math.sqrt(_clamp01(age / 2.6));
    final g = land * (1 + 0.06 * creep);
    final progress = word.word.progressAt(t);
    final xa = -fs * 0.05;
    final span = word.width + fs * 0.08;
    final xb = xa + span * progress;
    final top = fs * 0.50 * g;
    final bottom = fs * 0.60 * g;
    final step = math.max(1.3, fs * 0.05);
    final bodyPts = <Offset>[];
    final fringePts = <Offset>[];
    final hairPath = Path();
    final grainPath = Path();
    final dropPath = Path();
    final lightPath = Path();

    double hTop(double x) => top * (1 + 0.10 * _noise1(x / (fs * 1.1), seed));
    double hBot(double x) => bottom * (1 + 0.10 * _noise1(x / (fs * 0.9) + 31.7, seed));

    var x = xa;
    while (x < xb) {
      bodyPts.add(Offset(word.left + x, word.centerY - hTop(x)));
      fringePts.add(Offset(word.left + x, word.centerY - hTop(x) - fs * 0.035 * g));
      x += step;
    }
    // Rounded front cap.
    for (var i = 1; i < 8; i++) {
      final a = -math.pi / 2 + math.pi * i / 8;
      final rx = hTop(xb) * 0.7;
      bodyPts.add(Offset(word.left + xb + math.cos(a) * rx, word.centerY + math.sin(a) * hTop(xb)));
      fringePts.add(Offset(word.left + xb + math.cos(a) * (rx + fs * 0.035), word.centerY + math.sin(a) * (hTop(xb) + fs * 0.035)));
    }
    var xbStep = xb;
    while (xbStep > xa) {
      bodyPts.add(Offset(word.left + xbStep, word.centerY + hBot(xbStep)));
      fringePts.add(Offset(word.left + xbStep, word.centerY + hBot(xbStep) + fs * 0.035 * g));
      xbStep -= step;
    }
    // Rounded back cap.
    for (var i = 1; i < 8; i++) {
      final a = math.pi / 2 + math.pi * i / 8;
      final rx = hBot(xa) * 0.7;
      bodyPts.add(Offset(word.left + xa + math.cos(a) * rx, word.centerY + math.sin(a) * hBot(xa)));
      fringePts.add(Offset(word.left + xa + math.cos(a) * (rx + fs * 0.035), word.centerY + math.sin(a) * (hBot(xa) + fs * 0.035)));
    }

    final body = _closedCurve(bodyPts);
    final fringe = _closedCurve(fringePts);
    final tide = _closedCurve(bodyPts.map((p) => Offset(
          word.left + (p.dx - word.left) * 0.92,
          word.centerY + (p.dy - word.centerY) * 0.86,
        )).toList());
    final rim = body;

    // Capillary fibres at fixed points along the settled edges.
    for (var i = 0; i < bodyPts.length; i += 3) {
      final h = _hash3(seed, i, 77);
      if (h.$1 > 0.16) continue;
      final p = bodyPts[i];
      final len = fs * (0.04 + 0.13 * h.$2) * g;
      final ang = (p.dy < word.centerY ? -1.0 : 1.0) * (0.5 + h.$3 * 0.9);
      hairPath
        ..moveTo(p.dx, p.dy)
        ..quadraticBezierTo(
          p.dx + math.cos(ang) * len * 0.5,
          p.dy + math.sin(ang) * len * 0.5,
          p.dx + math.cos(ang) * len,
          p.dy + math.sin(ang) * len,
        );
    }

    // Granulation inside the wash.
    final count = (word.width / (fs * 0.06)).clamp(8, 70).toInt();
    for (var i = 0; i < count; i++) {
      final h = _hash3(seed, i, 91);
      final gx = word.left + xa - fs * 0.45 + h.$1 * (word.width + fs * 0.9);
      if (gx > word.left + xb + fs * 0.4) continue;
      final r = fs * (0.006 + 0.016 * h.$3 * h.$3);
      grainPath.addOval(Rect.fromCenter(
        center: Offset(gx, word.centerY + (h.$2 - 0.45) * fs * 1.1),
        width: r * 2,
        height: r * 1.6,
      ));
    }

    // Satellite drops thrown from the landing.
    final h0 = _hash3(seed, 900, 0);
    final n = word.index == 0 ? 2 + (h0.$1 * 3).floor() : (h0.$1 * h0.$1 * 3.2).floor();
    for (var i = 0; i < n; i++) {
      final h = _hash3(seed, 910 + i, 0);
      final th = word.index == 0
          ? math.pi + (h.$1 - 0.5) * 2.6
          : (h.$1 < 0.5 ? -1 : 1) * math.pi / 2 + (h.$2 - 0.5) * 1.2;
      final dist = fs * (0.55 + 0.45 * h.$2);
      final r = fs * (0.012 + 0.05 * math.pow(h.$3, 2.5)) * land;
      if (r <= 0.25) continue;
      final c = Offset(word.left + xa + math.cos(th) * dist, word.centerY + math.sin(th) * dist * 0.9);
      dropPath.addOval(Rect.fromCenter(center: c, width: r * 2.5, height: r * 2));
      if (r > 1.1) {
        lightPath.addOval(Rect.fromLTWH(c.dx - r * 0.55, c.dy - r * 0.6, r * 0.55, r * 0.4));
      }
    }

    final wet = land * (1 - _smoothstep(dur * 0.5, dur + 1.6, age));
    final dryness = _smoothstep(word.word.end + 0.15, word.word.end + 2.4, t);
    return _Blot(
      body: body,
      fringe: fringe,
      tide: tide,
      rim: rim,
      hairs: hairPath,
      grains: grainPath,
      drops: dropPath,
      dropLights: lightPath,
      left: word.left + xa - fs * 0.3,
      right: word.left + xb + fs * 0.4,
      wet: wet,
      dryness: dryness,
    );
  }
}

class _Paper {
  _Paper(this.args, this.fs);
  final EffectStageArgs args;
  final double fs;

  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final tint = args.albumBackground?.light.color ?? args.colors.highlight.color;
    final base = Color.lerp(const Color(0xFFF7F0E3), tint, 0.075)!;
    final warm = Color.lerp(const Color(0xFFE7D9C2), tint, 0.10)!;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          colors: [base, warm],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(rect),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.08, -0.20),
          radius: 0.72,
          colors: [Colors.white.withValues(alpha: 0.20), Colors.white.withValues(alpha: 0)],
        ).createShader(rect),
    );

    final detail = args.settings.reduceMotion || args.preview ? 0.55 : 1.0;
    final fibres = Path();
    final fibreCount = (92 * detail).round();
    for (var i = 0; i < fibreCount; i++) {
      final h = _hash3(i, 0, 17);
      final x = h.$1 * size.width;
      final y = h.$2 * size.height;
      final len = fs * (0.16 + 0.55 * h.$3);
      final bend = (h.$1 - 0.5) * fs * 0.16;
      fibres
        ..moveTo(x, y)
        ..quadraticBezierTo(x + len * 0.5, y - bend * 0.6, x + len, y + bend);
    }
    canvas.drawPath(
      fibres,
      Paint()
        ..color = const Color(0xFF7A6650).withValues(alpha: 0.16)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.35, fs * 0.005)
        ..strokeCap = StrokeCap.round,
    );

    final tooth = Path();
    final grainCount = (190 * detail).round();
    for (var i = 0; i < grainCount; i++) {
      final h = _hash3(i, 1, 29);
      final r = fs * (0.004 + 0.010 * h.$3);
      tooth.addOval(Rect.fromLTWH(h.$1 * size.width, h.$2 * size.height, r * 2, r * 1.4));
    }
    canvas.drawPath(tooth, Paint()..color = const Color(0xFF5C4938).withValues(alpha: 0.13));

    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: Alignment.center,
          radius: 0.78,
          colors: [Colors.transparent, const Color(0xFF1E140D).withValues(alpha: 0.30)],
          stops: const [0.52, 1.0],
        ).createShader(rect),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..color = const Color(0xFF4D3826).withValues(alpha: 0.16)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.5, fs * 0.012),
    );
  }
}

class _InkPalette {
  _InkPalette(LyricColors colors) {
    final h = colors.highlight.color;
    final mx = math.max(h.r, math.max(h.g, h.b));
    final mn = math.min(h.r, math.min(h.g, h.b));
    final sat = mx > 0 ? (mx - mn) / mx : 0.0;
    final base = sat < 0.1 ? const Color(0xFFDCE0EA) : h;
    Color layer(double k, [double paper = 0.97]) => Color.fromARGB(
          255,
          (paper * math.pow(base.r, k) * 255).round().clamp(0, 255),
          (paper * math.pow(base.g, k) * 255).round().clamp(0, 255),
          (paper * math.pow(base.b, k) * 255).round().clamp(0, 255),
        );
    body = layer(0.8);
    dense = layer(1.2);
    rim = layer(2.6, 0.9);
    dilute = layer(0.55);
    grain = layer(3.4, 0.75);
    offInk = layer(0.9);
    dryEdge = layer(2.0, 0.82);
    final hsv = HSVColor.fromColor(base);
    iridA = hsv.withHue((hsv.hue + 25) % 360).withSaturation(0.55).withValue(0.98).toColor();
    iridB = hsv.withHue((hsv.hue + 335) % 360).withSaturation(0.55).withValue(0.98).toColor();
    final deep = layer(6, 0.28);
    const paper = Color(0xFFFBF8F3);
    onInk = _contrast(deep, body) >= _contrast(paper, body) ? deep : paper;
  }

  late final Color body;
  late final Color dense;
  late final Color rim;
  late final Color dilute;
  late final Color grain;
  late final Color offInk;
  late final Color dryEdge;
  late final Color iridA;
  late final Color iridB;
  late final Color onInk;
}

double _contrast(Color a, Color b) {
  final x = a.computeLuminance();
  final y = b.computeLuminance();
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

double _attack(double age) => age <= 0 ? 0 : 1 - math.exp(-age / 0.035);

double _clamp01(double x) => x.clamp(0.0, 1.0);

double _smoothstep(double e0, double e1, double x) {
  if (e1 == e0) return x < e0 ? 0 : 1;
  final t = _clamp01((x - e0) / (e1 - e0));
  return t * t * (3 - 2 * t);
}

double _easeOutCubic(double t) {
  final u = 1 - _clamp01(t);
  return 1 - u * u * u;
}

double _noise1(double x, int seed) {
  final i = x.floor();
  final f = x - i;
  final u = f * f * (3 - 2 * f);
  return _hash3(seed, i, 0).$1 * (1 - u) + _hash3(seed, i + 1, 0).$1 * u;
}

(double, double, double) _hash3(int a, int b, int c) {
  var z = 0x9E3779B9 ^ (a * 0x85EBCA6B) ^ (b * 0xC2B2AE35) ^ (c * 0x27D4EB2F);
  z = (z ^ (z >> 15)) * 0x2C1B3C6D;
  z = (z ^ (z >> 12)) * 0x297A2D39;
  z = z ^ (z >> 15);
  final x = z & 0x7fffffff;
  final y = (z * 1103515245 + 12345) & 0x7fffffff;
  final w = (y * 1103515245 + 12345) & 0x7fffffff;
  return (x / 0x7fffffff, y / 0x7fffffff, w / 0x7fffffff);
}

Path _closedCurve(List<Offset> pts) {
  final path = Path();
  if (pts.length < 3) return path;
  Offset mid(Offset a, Offset b) => Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
  path.moveTo(mid(pts.last, pts.first).dx, mid(pts.last, pts.first).dy);
  for (var i = 0; i < pts.length; i++) {
    final next = mid(pts[i], pts[(i + 1) % pts.length]);
    path.quadraticBezierTo(pts[i].dx, pts[i].dy, next.dx, next.dy);
  }
  path.close();
  return path;
}
