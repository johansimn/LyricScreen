import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';

double clamp01(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

double smoothstep(double edge0, double edge1, double x) {
  if (edge1 <= edge0) return x < edge0 ? 0 : 1;
  final t = clamp01((x - edge0) / (edge1 - edge0));
  return t * t * (3 - 2 * t);
}

double easeInOutCubic(double t) {
  final x = clamp01(t);
  return x < 0.5 ? 4 * x * x * x : 1 - math.pow(-2 * x + 2, 3).toDouble() / 2;
}

double easeOutCubic(double t) => 1 - math.pow(1 - clamp01(t), 3).toDouble();

Color mixColor(Color a, Color b, double t) => Color.lerp(a, b, clamp01(t))!;

Color withA(Color c, double a) => c.withValues(alpha: clamp01(a));

/// Deterministic hash in 0...1. Used for repeatable crowds, sparks, flies and particles.
double hashUnit(int a, int b, int c, int seed) {
  var h = (seed ^ 0x9E3779B9) & 0xFFFFFFFF;
  h = (h * 0x85EBCA6B + a * 0x9E3779B1) & 0xFFFFFFFF;
  h = (h ^ (h >> 15)) & 0xFFFFFFFF;
  h = (h * 0xC2B2AE35 + b * 0x85EBCA6B) & 0xFFFFFFFF;
  h = (h ^ (h >> 13)) & 0xFFFFFFFF;
  h = (h * 0x27D4EB2F + c * 0x165667B1) & 0xFFFFFFFF;
  h = (h ^ (h >> 16)) & 0xFFFFFFFF;
  return (h & 0xFFFFFF) / 0x1000000;
}

TextPainter textPainterFor(
  String text, {
  double size = 18,
  FontWeight weight = FontWeight.w700,
  String? fontFamily,
  Color color = Colors.white,
  double letterSpacing = 0,
}) {
  return TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        color: color,
        fontSize: size,
        fontWeight: weight,
        fontFamily: fontFamily,
        letterSpacing: letterSpacing,
        height: 1.1,
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
}

class WrappedLyricWord {
  const WrappedLyricWord({
    required this.index,
    required this.word,
    required this.x,
    required this.width,
    required this.row,
  });

  final int index;
  final LyricWord word;
  final double x;
  final double width;
  final int row;
}

class WrappedLyricLine {
  const WrappedLyricLine({
    required this.index,
    required this.start,
    required this.end,
    required this.lastWordEnd,
    required this.words,
    required this.rows,
  });

  final int index;
  final double start;
  final double end;
  final double lastWordEnd;
  final List<WrappedLyricWord> words;
  final int rows;
}

/// Wraps each lyric line into centred rows of measured words.
List<WrappedLyricLine> wrapLyrics(
  Lyrics lyrics, {
  required double fontSize,
  required double maxWidth,
  String? fontFamily,
  FontWeight weight = FontWeight.w700,
  double letterSpacing = 0,
}) {
  final gap = fontSize * 0.34;
  final out = <WrappedLyricLine>[];
  for (var li = 0; li < lyrics.lines.length; li++) {
    final line = lyrics.lines[li];
    if (line.words.isEmpty) continue;
    final widths = <double>[];
    for (final w in line.words) {
      final tp = textPainterFor(
        w.display,
        size: fontSize,
        weight: weight,
        fontFamily: fontFamily,
        letterSpacing: letterSpacing,
      );
      widths.add(tp.width);
      tp.dispose();
    }
    final rows = <List<int>>[[]];
    var rowW = 0.0;
    for (var i = 0; i < widths.length; i++) {
      final add = rows.last.isEmpty ? widths[i] : widths[i] + gap;
      if (rowW + add > maxWidth && rows.last.isNotEmpty) {
        rows.add([i]);
        rowW = widths[i];
      } else {
        rows.last.add(i);
        rowW += add;
      }
    }
    final placed = <WrappedLyricWord>[];
    for (var r = 0; r < rows.length; r++) {
      final row = rows[r];
      var total = gap * math.max(row.length - 1, 0);
      for (final i in row) {
        total += widths[i];
      }
      var x = -total / 2;
      for (final i in row) {
        placed.add(WrappedLyricWord(
          index: i,
          word: line.words[i],
          x: x,
          width: widths[i],
          row: r,
        ));
        x += widths[i] + gap;
      }
    }
    placed.sort((a, b) => a.index.compareTo(b.index));
    out.add(WrappedLyricLine(
      index: li,
      start: line.start,
      end: line.end,
      lastWordEnd: line.words.last.end,
      words: placed,
      rows: rows.length,
    ));
  }
  return out;
}

/// Paints wrapped lyric text with karaoke fill, accent glow and an optional opacity.
void paintWrappedLine(
  Canvas canvas,
  WrappedLyricLine line, {
  required double centerX,
  required double centerY,
  required double fontSize,
  required double lineHeight,
  required Color lit,
  required Color unlit,
  required Color accent,
  double time = 0,
  double opacity = 1,
  String? fontFamily,
  FontWeight weight = FontWeight.w700,
  double letterSpacing = 0,
  bool glow = true,
  double? scale,
  double shadowY = 2,
}) {
  if (opacity <= 0.005) return;
  final rowTop = centerY - (line.rows - 1) / 2 * lineHeight;
  for (final w in line.words) {
    final text = w.word.display;
    final tpLit = textPainterFor(
      text,
      size: fontSize,
      weight: weight,
      fontFamily: fontFamily,
      color: lit,
      letterSpacing: letterSpacing,
    );
    final tpDim = textPainterFor(
      text,
      size: fontSize,
      weight: weight,
      fontFamily: fontFamily,
      color: unlit,
      letterSpacing: letterSpacing,
    );
    final x = centerX + w.x;
    final y = rowTop + w.row * lineHeight;
    final origin = Offset(x, y - tpLit.height / 2);

    canvas.save();
    if (scale != null && scale != 1) {
      final px = x + w.width / 2;
      final py = y;
      canvas.translate(px, py);
      canvas.scale(scale, scale);
      canvas.translate(-px, -py);
    }
    if (shadowY != 0) {
      canvas.saveLayer(null, Paint()..color = withA(const Color(0xFF000000), 0.36 * opacity));
      tpDim.paint(canvas, origin + Offset(0, shadowY));
      canvas.restore();
    }
    try {
      canvas.saveLayer(null, Paint()..color = withA(const Color(0xFFFFFFFF), opacity));
      tpDim.paint(canvas, origin);
      final progress = w.word.progressAt(time);
      if (progress > 0.001) {
        canvas.save();
        canvas.clipRect(Rect.fromLTWH(origin.dx - 2, origin.dy - 2, (w.width + 4) * progress, tpLit.height + 4));
        if (glow) {
          final tpGlow = textPainterFor(
            text,
            size: fontSize,
            weight: weight,
            fontFamily: fontFamily,
            color: withA(accent, 0.42),
            letterSpacing: letterSpacing,
          );
          tpGlow.paint(canvas, origin + const Offset(0, 1.2));
          tpGlow.dispose();
        }
        tpLit.paint(canvas, origin);
        canvas.restore();
      }
    } finally {
      canvas.restore();
      tpLit.dispose();
      tpDim.dispose();
    }
    canvas.restore();
  }
}

/// Simple rounded rect path helper.
Path roundedRectPath(Rect rect, double radius) => Path()..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));

/// A five-point star path centred at [c].
Path starPath(Offset c, double outer, double inner, {int points = 5, double rotation = -math.pi / 2}) {
  final path = Path();
  for (var i = 0; i < points * 2; i++) {
    final r = i.isEven ? outer : inner;
    final a = rotation + i * math.pi / points;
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
