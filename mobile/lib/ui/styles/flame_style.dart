import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/album_colors.dart';
import '../../core/models.dart';
import '../color_utils.dart';
import 'effect_stage.dart';

/// Flame: white-hot lyric letters in a living bed of layered fire. The 120 bpm pulse (phase
/// locked to each line) and every word ignition drive flame height, bloom and embers; finished
/// lines burn down while the next line pre-heats.
class FlameStage extends StatelessWidget {
  const FlameStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: args.canvas.width,
      height: args.canvas.height,
      child: RepaintBoundary(
        child: CustomPaint(
          size: args.canvas,
          painter: _FlamePainter(args),
        ),
      ),
    );
  }
}

class _FlameLayout {
  const _FlameLayout({
    required this.index,
    required this.start,
    required this.exit,
    required this.words,
    required this.rows,
  });

  final int index;
  final double start;
  final double exit;
  final List<_FlameWord> words;
  final int rows;
}

class _FlameWord {
  const _FlameWord({
    required this.word,
    required this.x,
    required this.width,
    required this.row,
  });

  final LyricWord word;
  final double x;
  final double width;
  final int row;
}

class _FlamePainter extends CustomPainter {
  _FlamePainter(this.args);

  final EffectStageArgs args;
  static const double _enterLead = 0.42;
  static const double _exitTail = 1.05;
  static const double _bpm = 120;

  double get _time => args.time;

  @override
  void paint(Canvas canvas, Size size) {
    final lyrics = args.lyrics;
    if (lyrics.lines.isEmpty) return;

    final w = size.width;
    final h = size.height;
    final unit = math.max(math.min(w / 1512, h / 560), 0.18);
    final baseFont = args.preview
        ? math.min(w * 0.105, h * 0.22)
        : math.min(w * 0.100, h * 0.20);
    final scaledFont = baseFont * (args.preview ? 1.0 : args.settings.textScale);
    final fontSize = scaledFont.clamp(14.0, 96.0).toDouble();
    final lineHeight = fontSize * 1.28;
    final space = _measure(' ', fontSize).width;
    final maxRow = w * (args.preview ? 0.86 : 0.82);

    final layouts = <_FlameLayout>[];
    for (var li = 0; li < lyrics.lines.length; li++) {
      final line = lyrics.lines[li];
      if (line.words.isEmpty) continue;
      final widths = [for (final word in line.words) _measure(word.display, fontSize).width];
      final rows = <List<int>>[[]];
      var rowW = 0.0;
      for (var i = 0; i < widths.length; i++) {
        final add = rows.last.isEmpty ? widths[i] : widths[i] + space;
        if (rowW + add > maxRow && rows.last.isNotEmpty) {
          rows.add([i]);
          rowW = widths[i];
        } else {
          rows.last.add(i);
          rowW += add;
        }
      }
      final placed = List<_FlameWord?>.filled(line.words.length, null);
      for (var r = 0; r < rows.length; r++) {
        final row = rows[r];
        final total = row.fold<double>(0, (sum, i) => sum + widths[i]) + space * math.max(row.length - 1, 0);
        var x = -total / 2;
        for (final i in row) {
          placed[i] = _FlameWord(word: line.words[i], x: x, width: widths[i], row: r);
          x += widths[i] + space;
        }
      }
      final lastEnd = line.words.last.end;
      var exit = math.max(line.end, lastEnd + 0.35);
      if (li + 1 == lyrics.lines.length) {
        // On mobile the timeline has no duration field; keep the last line up long enough for
        // its fire to settle, then the stage holds the embers until the loop restarts.
        exit = math.max(exit, lastEnd + 1.0);
      }
      layouts.add(_FlameLayout(
        index: li,
        start: line.start,
        exit: exit,
        words: placed.whereType<_FlameWord>().toList(),
        rows: rows.length,
      ));
    }
    if (layouts.isEmpty) return;

    final current = _lineOnStage(layouts, _time);
    if (current < 0) return;

    final c = args.colors;
    final reduce = args.settings.reduceMotion;
    final motion = reduce ? 0.32 : 1.0;
    final quality = args.preview ? 0.58 : (reduce ? 0.48 : 1.0);
    final beat = _beatPulse(_time, layouts[current].start);

    final hot = _mix(const Color(0xFFFFF7E8), c.text.color, 0.17);
    final amber = _mix(const Color(0xFFFF8A33), c.highlight.color, 0.37);
    final ember = _mix(const Color(0xFFFF381C), c.highlight.color, 0.23);
    final rose = _mix(const Color(0xFFFF4D3D), c.secondary.color, 0.22);
    final smoke = _mix(const Color(0xFF331C17), c.secondary.color, 0.20);
    final unlit = _mix(c.text.color, c.secondary.color, 0.60).withValues(alpha: 0.30);

    _drawAtmosphere(canvas, size, unit, beat, motion, quality, amber, ember, hot, c);

    if (current > 0) {
      final prev = layouts[current - 1];
      if (_time < prev.exit + _exitTail) {
        _drawLine(canvas, size, prev, fontSize, lineHeight, unit, beat, motion, quality,
            hot, amber, ember, rose, smoke, unlit, c, lyrics);
      }
    }
    _drawLine(canvas, size, layouts[current], fontSize, lineHeight, unit, beat, motion, quality,
        hot, amber, ember, rose, smoke, unlit, c, lyrics);
  }

  int _lineOnStage(List<_FlameLayout> layouts, double t) {
    if (t < layouts.first.start - _enterLead) return -1;
    var lo = 0;
    var hi = layouts.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (layouts[mid].start - _enterLead <= t) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final i = lo - 1;
    if (i < 0 || t > layouts[i].exit + _exitTail) return -1;
    return i;
  }

  double _beatPulse(double t, double anchor) {
    final x = (t - anchor) * (_bpm / 60.0) * 2 * math.pi;
    final wave = 0.5 + 0.5 * math.cos(x);
    return wave * wave * wave;
  }

  double _ignitionBurst(LyricWord word, double t) {
    final age = t - word.start;
    if (age < -0.04) return 0;
    return math.exp(-math.max(age, 0) / 0.24) * _smoothstep(-0.04, 0.02, age);
  }

  double _wordHeat(LyricWord word, double t, double lineEnd) {
    final rise = _smoothstep(word.start - 0.22, word.start + 0.06, t);
    final fall = 1 - _smoothstep(math.max(word.end, word.start + 0.2), lineEnd + 0.8, t);
    return rise * fall;
  }

  void _drawAtmosphere(Canvas canvas, Size size, double unit, double beat, double motion,
      double quality, Color amber, Color ember, Color hot, LyricColors colors) {
    final w = size.width;
    final h = size.height;
    final center = Offset(w * 0.5, h * 0.56 + math.sin(_time * 0.7) * 3 * motion * unit);

    // Warm pool behind the words.
    final poolR = math.max(w, h) * (0.52 + 0.04 * beat);
    final poolPaint = Paint()
      ..shader = RadialGradient(colors: [
        amber.withValues(alpha: (0.22 + 0.10 * beat) * colors.highlight.a),
        ember.withValues(alpha: 0.085 + 0.04 * beat),
        ember.withValues(alpha: 0),
      ], stops: const [0, 0.42, 1]).createShader(Rect.fromCircle(center: center, radius: poolR));
    canvas.drawCircle(center, poolR, poolPaint);

    // Heat ribbons.
    final ribbons = math.max(2, (4 * quality).round());
    for (var i = 0; i < ribbons; i++) {
      final k = i + 1.0;
      final baseY = h * (0.30 + 0.115 * k);
      final path = Path()..moveTo(-w * 0.05, baseY);
      const steps = 29;
      for (var s = 1; s <= steps; s++) {
        final x = -w * 0.05 + w * 1.1 * s / steps;
        final phase = s / steps * 2 * math.pi * (1.1 + 0.15 * k);
        final y = baseY +
            math.sin(phase + _time * (0.38 + 0.07 * k) + k * 1.7) * h * 0.026 * motion +
            math.sin(phase * 2.3 - _time * 0.22 + k) * h * 0.009 * motion;
        path.lineTo(x, y);
      }
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = (1.1 + 0.8 * k) * math.max(unit, 0.6)
        ..shader = LinearGradient(colors: [
          Colors.transparent,
          (i.isEven ? amber : ember).withValues(alpha: 0.16 + 0.05 * beat),
          const Color(0xFFFFC780).withValues(alpha: 0.10),
          Colors.transparent,
        ], stops: const [0, 0.28, 0.62, 1]).createShader(
            Rect.fromLTWH(0, baseY - 2, w, 4));
      canvas.drawPath(path, paint);
    }

    // Ambient rising embers, batched into three brightness buckets.
    final count = (28 * quality).round().clamp(6, 40);
    final paths = [Path(), Path(), Path()];
    for (var i = 0; i < count; i++) {
      final a = _unit(i, 7, 11, args.lyrics.lines.length * 17 + 3);
      final b = _unit(i, 8, 12, args.lyrics.lines.length * 17 + 3);
      final c2 = _unit(i, 9, 13, args.lyrics.lines.length * 17 + 3);
      final period = 3.4 + 3.8 * a;
      final age = (_time * (0.65 + 0.35 * motion) + b * period) % period;
      final life = (age / period).clamp(0.0, 1.0);
      final x = w * (0.04 + 0.92 * b) + math.sin(_time * (0.34 + 0.25 * c2) + a * 13) * w * 0.03 * motion;
      final y = h * (0.94 - 0.94 * life) + math.sin(_time * 0.5 + c2 * 9) * 7 * unit * motion;
      final fade = math.sin(math.pi * life) * (0.44 + 0.46 * c2) * (0.65 + 0.35 * beat);
      if (fade <= 0.01) continue;
      final r = (0.55 + 1.75 * c2 * c2) * math.max(unit, 0.55) * (0.8 + 0.4 * fade);
      final bucket = (fade * 3).floor().clamp(0, 2);
      paths[bucket].addOval(Rect.fromCircle(center: Offset(x, y), radius: r));
      if (c2 > 0.72) {
        paths[bucket].addPolygon([
          Offset(x + math.sin(_time * 1.3 + a * 9) * r * 0.5, y + r * 3.6),
          Offset(x, y),
        ], false);
      }
    }
    final cols = [ember, amber, hot];
    for (var i = 0; i < paths.length; i++) {
      if (paths[i].getBounds().isEmpty) continue;
      canvas.drawPath(
          paths[i],
          Paint()
            ..blendMode = BlendMode.plus
            ..color = cols[i].withValues(alpha: 0.30 + 0.18 * i));
    }
  }

  void _drawLine(Canvas canvas, Size size, _FlameLayout line, double fontSize, double lineHeight,
      double unit, double beat, double motion, double quality, Color hot, Color amber, Color ember,
      Color rose, Color smoke, Color unlit, LyricColors colors, Lyrics lyrics) {
    final t = _time;
    final enter = _smoothstep(line.start - _enterLead, line.start - _enterLead + 0.48, t);
    final exit = _smoothstep(line.exit - 0.08, line.exit + _exitTail * 0.86, t);
    final opacity = enter * (1 - exit) * (1 - 0.18 * exit);
    if (opacity <= 0.008) return;

    final w = size.width;
    final cy = size.height * 0.50 - 22 * exit + 18 * (1 - enter);
    final scale = 0.955 + 0.045 * enter - 0.035 * exit;
    final centerX = w * 0.5;
    final halfGlyph = fontSize * 0.56;

    canvas.save();
    canvas.translate(centerX, cy);
    canvas.scale(scale);
    canvas.translate(-centerX, -cy);
    canvas.saveLayer(
      Rect.fromLTWH(-w * 0.25, -size.height * 0.25, w * 1.5, size.height * 1.5),
      Paint()..color = Colors.white.withValues(alpha: opacity),
    );

    final lineAge = t - line.start;
    final lineBurst = lineAge >= -0.04
        ? math.exp(-math.max(lineAge, 0) / 0.42) * _smoothstep(-0.04, 0.04, lineAge)
        : 0.0;
    final energy = (0.44 + 0.60 * beat + 0.60 * lineBurst) * enter * (1 - exit);

    // Soft line bloom.
    final haloR = math.max(w * 0.26, fontSize * 5.0);
    final haloCenter = Offset(centerX, cy - fontSize * 0.14);
    final haloPaint = Paint()
      ..shader = RadialGradient(colors: [
        amber.withValues(alpha: 0.20 + 0.09 * energy),
        ember.withValues(alpha: 0.065 + 0.035 * energy),
        ember.withValues(alpha: 0),
      ], stops: const [0, 0.45, 1]).createShader(Rect.fromCircle(center: haloCenter, radius: haloR));
    canvas.drawCircle(haloCenter, haloR, haloPaint);

    // Smoke wisps.
    final smokeLayers = (3 * quality).round().clamp(1, 3);
    for (var wi = 0; wi < line.words.length; wi++) {
      final fw = line.words[wi];
      if (t < fw.word.start - 0.22) continue;
      final heat = _wordHeat(fw.word, t, line.exit);
      if (heat <= 0.02) continue;
      final ox = centerX + fw.x;
      final oy = cy + (fw.row - (line.rows - 1) / 2) * lineHeight;
      final ageBase = math.max(0.0, t - fw.word.start);
      for (var k = 0; k < smokeLayers; k++) {
        final h1 = _unit(line.index, wi, 100 + k, args.lyrics.lines.length * 13 + 5);
        final h2 = _unit(line.index, wi, 110 + k, args.lyrics.lines.length * 13 + 5);
        final h3 = _unit(line.index, wi, 120 + k, args.lyrics.lines.length * 13 + 5);
        final rise = ((ageBase * (0.34 + 0.18 * h1) + h2 * 0.6) % 1.75) / 1.75;
        final a = math.sin(math.pi * rise) * 0.11 * heat * (1 - exit * 0.8);
        if (a <= 0.005) continue;
        final sx = ox + fw.width * (0.18 + 0.64 * h3) + math.sin(t * 0.8 + h1 * 12) * fontSize * 0.24 * rise * motion;
        final sy = oy - halfGlyph - fontSize * (0.45 + 1.85 * rise);
        final r = fontSize * (0.22 + 0.42 * rise) * (0.8 + 0.4 * h2);
        final rect = Rect.fromCenter(center: Offset(sx, sy), width: r * 2, height: r * 2.9);
        canvas.drawOval(
            rect,
            Paint()
              ..shader = RadialGradient(colors: [
                smoke.withValues(alpha: a),
                smoke.withValues(alpha: 0),
              ]).createShader(rect));
      }
    }

    // Flames behind and around the letters.
    for (var wi = 0; wi < line.words.length; wi++) {
      final fw = line.words[wi];
      if (t < fw.word.start - 0.24) continue;
      final heat = _wordHeat(fw.word, t, line.exit);
      if (heat <= 0.02) continue;
      final burst = _ignitionBurst(fw.word, t);
      final ox = centerX + fw.x;
      final oy = cy + (fw.row - (line.rows - 1) / 2) * lineHeight;
      final count = (13 * quality).round().clamp(4, 18);
      final wordEnergy = (0.66 + 0.34 * heat) * (0.72 + 0.48 * beat + 0.62 * burst);
      final outer = Path();
      final inner = Path();
      final tips = <Offset>[];

      for (var k = 0; k < count; k++) {
        final h1 = _unit(line.index, wi, 200 + k, args.lyrics.lines.length * 19 + 7);
        final h2 = _unit(line.index, wi, 230 + k, args.lyrics.lines.length * 19 + 7);
        final h3 = _unit(line.index, wi, 260 + k, args.lyrics.lines.length * 19 + 7);
        final u = (k + 0.5 + (h1 - 0.5) * 0.65) / count;
        final baseX = ox + fw.width * (0.03 + 0.94 * u.clamp(0.0, 1.0));
        final baseY = oy - halfGlyph * (0.62 + 0.34 * h3) + fontSize * 0.06;
        final flicker1 = math.sin(t * (5.2 + 3.4 * h2) + h1 * 21 + line.index * 1.3);
        final flicker2 = math.sin(t * (9.1 + 2.0 * h1) + h3 * 17 + 1.7);
        final flicker3 = math.cos(t * (13.4 + 2.8 * h3) + h2 * 11);
        final flick = 1 + motion * (0.19 * flicker1 + 0.095 * flicker2 + 0.055 * flicker3);
        final tall = fontSize * (0.64 + 0.74 * h2) * wordEnergy * flick;
        final width = fontSize * (0.16 + 0.14 * h3) * (0.76 + 0.44 * heat);
        final sway = (math.sin(t * (2.3 + 1.6 * h3) + h2 * 15) * fontSize * 0.16 +
                math.sin(t * 5.8 + h1 * 9) * fontSize * 0.055) *
                motion +
            burst * fontSize * 0.06 * (h1 - 0.5);
        final tip = Offset(baseX + sway, baseY - tall);
        _addTongue(outer, Offset(baseX, baseY), width * 1.28, tip);
        _addTongue(inner, Offset(baseX, baseY + fontSize * 0.06), width * 0.68,
            Offset(baseX + sway * 0.72, baseY - tall * 0.80));
        if (h1 > 0.58) tips.add(tip);
      }

      final outerRect = Rect.fromLTRB(ox - fw.width * 0.2, oy - fontSize * 1.8, ox + fw.width * 1.2, oy + halfGlyph);
      canvas.drawPath(
          outer,
          Paint()
            ..blendMode = BlendMode.plus
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(1.5, fontSize * 0.14))
            ..shader = LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [
                ember.withValues(alpha: 0.48 + 0.14 * wordEnergy),
                amber.withValues(alpha: 0.60 + 0.12 * wordEnergy),
                amber.withValues(alpha: 0),
              ],
              stops: const [0, 0.42, 1],
            ).createShader(outerRect));
      final innerRect = Rect.fromLTRB(ox, oy - fontSize * 1.3, ox + fw.width, oy + fontSize * 0.2);
      canvas.drawPath(
          inner,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [
                hot.withValues(alpha: 0.86 + 0.12 * heat),
                amber.withValues(alpha: 0.72),
                rose.withValues(alpha: 0),
              ],
              stops: const [0, 0.48, 1],
            ).createShader(innerRect));
      for (final tip in tips) {
        final r = math.max(0.8, fontSize * 0.025);
        canvas.drawOval(
            Rect.fromCenter(center: tip, width: r * 2, height: r * 3),
            Paint()
              ..blendMode = BlendMode.plus
              ..color = hot.withValues(alpha: 0.42 + 0.3 * wordEnergy));
      }
    }

    // Word embers.
    final buckets = [Path(), Path(), Path()];
    for (var wi = 0; wi < line.words.length; wi++) {
      final fw = line.words[wi];
      if (t < fw.word.start - 0.18) continue;
      final ox = centerX + fw.x;
      final oy = cy + (fw.row - (line.rows - 1) / 2) * lineHeight;
      final heat = _wordHeat(fw.word, t, line.exit);
      if (heat <= 0.01) continue;
      final burst = _ignitionBurst(fw.word, t);
      final count = (28 * quality).round().clamp(6, 28);
      for (var k = 0; k < count; k++) {
        final h1 = _unit(line.index, wi, 400 + k, args.lyrics.lines.length * 23 + 11);
        final h2 = _unit(line.index, wi, 450 + k, args.lyrics.lines.length * 23 + 11);
        final h3 = _unit(line.index, wi, 500 + k, args.lyrics.lines.length * 23 + 11);
        final period = 1.45 + 1.65 * h1;
        final ageBase = math.max(0.0, t - fw.word.start + 0.15);
        final age = (ageBase + h2 * period) % period;
        final life = (age / period).clamp(0.0, 1.0);
        final spawnX = ox + fw.width * (0.02 + 0.96 * h3) + (h1 - 0.5) * fontSize * 0.14;
        final drift = math.sin(age * (1.3 + 1.7 * h2) + h1 * 15 + wi) * fontSize * (0.16 + 0.22 * h2) * motion;
        final x = spawnX + drift * (0.35 + life);
        final y = oy - halfGlyph * 0.45 - age * fontSize * (0.48 + 0.55 * h2) +
            math.cos(age * 1.7 + h3 * 9) * fontSize * 0.05 * motion;
        final fade = math.sin(math.pi * life) * (0.70 + 0.30 * burst) * heat;
        if (fade < 0.015) continue;
        final r = fontSize * (0.018 + 0.034 * h1 * h1) * (0.8 + 0.5 * burst);
        final bucket = (fade * 3).floor().clamp(0, 2);
        buckets[bucket].addOval(Rect.fromCircle(center: Offset(x, y), radius: r));
        if (h3 > 0.52) {
          buckets[bucket].addPolygon([
            Offset(x + drift * 0.55, y + fontSize * (0.10 + 0.16 * h2)),
            Offset(x, y),
          ], false);
        }
      }
    }
    final emberCols = [rose, amber, hot];
    for (var i = 0; i < buckets.length; i++) {
      if (buckets[i].getBounds().isEmpty) continue;
      canvas.drawPath(
          buckets[i],
          Paint()
            ..blendMode = BlendMode.plus
            ..color = emberCols[i].withValues(alpha: 0.36 + 0.22 * i));
    }

    // Words: unlit silhouette, then white-hot karaoke wipe with bloom and a burning wick.
    for (final fw in line.words) {
      final word = fw.word;
      final ox = centerX + fw.x;
      final oy = cy + (fw.row - (line.rows - 1) / 2) * lineHeight;
      final top = oy - halfGlyph * 1.05;
      final lit = _smoothstep(word.start - 0.12, word.start + 0.05, t);
      final progress = lit <= 0 ? 0.0 : ((t - word.start + 0.08) / math.max(word.end - word.start, 0.12)).clamp(0.0, 1.0);
      final burst = _ignitionBurst(word, t);
      final heat = _wordHeat(word, t, line.exit);
      final rect = Rect.fromLTWH(ox, top, fw.width, halfGlyph * 2.1);

      // Unlit silhouette.
      final unlitPainter = _textPainter(word.display, fontSize, unlit);
      unlitPainter.paint(canvas, Offset(ox, oy - unlitPainter.height / 2));

      if (progress > 0.001) {
        final edge = ox - 10 + (fw.width + 20) * progress;
        final clipRect = Rect.fromLTRB(ox - 12, top - fontSize * 0.2, edge, top + halfGlyph * 2.3);

        canvas.save();
        canvas.clipRect(clipRect);
        // Warm bloom around the lit glyphs.
        final glowRadius = math.max(1.2, fontSize * (0.13 + 0.14 * beat + 0.20 * burst));
        final glowPainter = _textPainter(
            word.display,
            fontSize,
            amber.withValues(alpha: 0.68 + 0.25 * heat),
            maskFilter: MaskFilter.blur(BlurStyle.normal, glowRadius));
        glowPainter.paint(canvas, Offset(ox, oy - glowPainter.height / 2));

        // White-hot gradient core.
        final corePaint = Paint()
          ..shader = LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [
              hot,
              _mix(hot, amber, 0.22 + 0.15 * beat),
              _mix(colors.highlight.color, amber, 0.46),
            ],
            stops: const [0, 0.46, 1],
          ).createShader(rect);
        final corePainter = _textPainter(word.display, fontSize, Colors.white, foreground: corePaint);
        corePainter.paint(canvas, Offset(ox, oy - corePainter.height / 2));
        canvas.restore();

        // Burning wick at the karaoke edge.
        if (progress < 0.999) {
          final wx = edge.clamp(ox, ox + fw.width);
          final wr = fontSize * (0.10 + 0.05 * burst);
          final wickPaint = Paint()
            ..blendMode = BlendMode.plus
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(1, wr * 0.8))
            ..shader = RadialGradient(colors: [
              const Color(0xFFFFFAE8).withValues(alpha: 0.92),
              amber.withValues(alpha: 0.45),
              amber.withValues(alpha: 0),
            ]).createShader(Rect.fromCircle(center: Offset(wx, oy), radius: math.max(wr * 1.5, halfGlyph)));
          canvas.drawOval(
              Rect.fromCenter(center: Offset(wx, oy), width: wr * 2, height: halfGlyph * 1.6 + wr * 3.4),
              wickPaint);
        }
      }

      if (burst > 0.02 && !args.settings.reduceMotion) {
        final ringAge = t - word.start;
        if (ringAge >= 0 && ringAge < 0.42) {
          final r = fontSize * (0.24 + 1.25 * _easeOutCubic(ringAge / 0.42));
          final ringAlpha = (1 - _smoothstep(0.22, 0.42, ringAge)) * 0.36;
          final ringRect = Rect.fromCenter(center: Offset(ox + fw.width * 0.5, oy), width: r * 2, height: r * 1.28);
          canvas.drawOval(
              ringRect,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = math.max(0.8, fontSize * 0.035)
                ..color = amber.withValues(alpha: ringAlpha));
        }
      }
    }

    canvas.restore(); // line layer
    canvas.restore();
  }

  void _addTongue(Path path, Offset base, double width, Offset tip) {
    final left = Offset(base.dx - width, base.dy);
    final right = Offset(base.dx + width, base.dy);
    final dy = tip.dy - base.dy;
    final shoulderY = base.dy + dy * 0.28;
    final waistY = base.dy + dy * 0.56;
    final neckY = base.dy + dy * 0.80;
    final lean = tip.dx - base.dx;
    final waistL = Offset(base.dx - width * 0.48 + lean * 0.42, waistY);
    final waistR = Offset(base.dx + width * 0.48 + lean * 0.42, waistY);
    path.moveTo(left.dx, left.dy);
    path.cubicTo(
      left.dx - width * 0.44 + lean * 0.35,
      shoulderY,
      waistL.dx - width * 0.26,
      waistY - dy * 0.12,
      waistL.dx,
      waistL.dy,
    );
    path.cubicTo(
      waistL.dx + lean * 0.20,
      neckY,
      tip.dx - width * 0.24 + lean * 0.25,
      tip.dy - dy * 0.08,
      tip.dx,
      tip.dy,
    );
    path.cubicTo(
      tip.dx + width * 0.22 + lean * 0.15,
      tip.dy - dy * 0.08,
      waistR.dx + lean * 0.12,
      neckY,
      waistR.dx,
      waistR.dy,
    );
    path.cubicTo(
      waistR.dx + width * 0.28,
      waistY - dy * 0.12,
      right.dx + width * 0.42 + lean * 0.25,
      shoulderY,
      right.dx,
      right.dy,
    );
    path.quadraticBezierTo(base.dx, base.dy + width * 0.36, left.dx, left.dy);
    path.close();
  }

  TextPainter _textPainter(String text, double fontSize, Color color, {Paint? foreground, MaskFilter? maskFilter}) {
    var paint = foreground;
    if (paint == null && maskFilter != null) {
      paint = Paint()
        ..color = color
        ..maskFilter = maskFilter;
    } else if (paint != null && maskFilter != null) {
      paint.maskFilter = maskFilter;
    }
    final style = TextStyle(
      fontSize: fontSize,
      height: 1.08,
      fontFamily: args.settings.font.family,
      fontWeight: FontWeight.w700,
      color: paint == null ? color : null,
      foreground: paint,
    );
    return TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
  }

  Size _measure(String text, double fontSize) {
    return _textPainter(text, fontSize, Colors.white).size;
  }

  static Color _mix(Color a, Color b, double t) => Color.lerp(a, b, t.clamp(0.0, 1.0))!;

  static double _smoothstep(double e0, double e1, double x) {
    if (e1 == e0) return x < e0 ? 0 : 1;
    final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  static double _easeOutCubic(double x) {
    final u = 1 - x.clamp(0.0, 1.0);
    return 1 - u * u * u;
  }

  static double _unit(int a, int b, int c, int seed) {
    var h = (seed ^ (a * 374761393) ^ (b * 668265263) ^ (c * 2246822519)) & 0xFFFFFFFF;
    h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF;
    h = (h ^ (h >> 16)) & 0xFFFFFFFF;
    return h / 4294967295.0;
  }

  @override
  bool shouldRepaint(covariant _FlamePainter oldDelegate) {
    return oldDelegate.args.time != args.time ||
        oldDelegate.args.lineIndex != args.lineIndex ||
        oldDelegate.args.colors != args.colors ||
        oldDelegate.args.canvas != args.canvas ||
        oldDelegate.args.settings.reduceMotion != args.settings.reduceMotion ||
        oldDelegate.args.settings.textScale != args.settings.textScale ||
        oldDelegate.args.settings.font != args.settings.font;
  }
}
