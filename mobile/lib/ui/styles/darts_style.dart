import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../color_utils.dart';
import 'effect_stage.dart';
import 'style_paint_utils.dart';

/// Darts: a steel-tip dart arcs in from the lower left and buries itself in a proper
/// 20-sector pub dartboard. The lyric line is printed along the barrel of the giant dart
/// and lights karaoke-style while the score pops and previous darts stay as markers.
class DartsStage extends StatelessWidget {
  const DartsStage({super.key, required this.args});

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
            painter: _DartsPainter(args),
          ),
        ),
      ),
    );
  }
}

class _TargetSpec {
  const _TargetSpec(this.sector, this.radius, this.label, this.score);

  /// Index into [DartsPainter.boardNumbers], or -1 for the bull.
  final int sector;
  final double radius;
  final String label;
  final int score;
}

class _DartsPainter extends CustomPainter {
  _DartsPainter(this.args);

  final EffectStageArgs args;

  static const List<int> boardNumbers = [20, 1, 18, 4, 13, 6, 10, 15, 2, 17, 3, 19, 7, 16, 8, 11, 14, 9, 12, 5];
  static const List<_TargetSpec> targets = [
    _TargetSpec(-1, 0.0, 'BULLSEYE', 50),
    _TargetSpec(0, 0.57, 'TRIPLE 20', 60),
    _TargetSpec(2, 0.96, 'DOUBLE 18', 36),
    _TargetSpec(11, 0.57, 'TRIPLE 19', 57),
    _TargetSpec(-1, 0.115, 'OUTER BULL', 25),
    _TargetSpec(13, 0.96, 'DOUBLE 16', 32),
    _TargetSpec(9, 0.57, 'TRIPLE 17', 51),
    _TargetSpec(0, 0.80, 'SINGLE 20', 20),
    _TargetSpec(7, 0.96, 'DOUBLE 15', 30),
    _TargetSpec(2, 0.57, 'TRIPLE 18', 54),
  ];
  static const double flightTime = 0.66;
  static const double impactLead = 0.09;
  static const double afterglow = 0.42;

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
    final motion = reduce ? 0.28 : 1.0;
    final quality = args.preview ? 0.68 : (reduce ? 0.55 : 1.0);
    final u = math.max(w / 412, 0.5);

    // Palette.
    final coverShadow = bg?.shadow.color ?? const Color(0xFF09070A);
    final coverSurface = bg?.surface.color ?? const Color(0xFF141014);
    final coverLight = bg?.light.color ?? const Color(0xFF8F8078);
    final hot = mixColor(const Color(0xFFE04B3C), c.highlight.color, 0.48);
    final warm = mixColor(const Color(0xFFFFC66B), c.highlight.color, 0.30);
    final cool = mixColor(const Color(0xFF5C8FA8), c.secondary.color, 0.42);
    final cream = mixColor(const Color(0xFFF7E8C9), coverLight, 0.12);
    final ink = mixColor(const Color(0xFF0C090A), coverShadow, 0.42);
    final wallTop = mixColor(coverShadow, coverSurface, 0.56);
    final wallBottom = mixColor(coverShadow, cool, 0.16);
    final wood = mixColor(const Color(0xFF6E4328), hot, 0.08);
    final woodDark = mixColor(coverShadow, const Color(0xFF2A1810), 0.5);
    final floor = mixColor(coverShadow, woodDark, 0.52);
    final green = mixColor(const Color(0xFF1F7A4D), hot, 0.18);
    final red = mixColor(const Color(0xFFC93434), hot, 0.40);
    final steelLight = mixColor(const Color(0xFFE8EDF2), coverLight, 0.20);
    final steelDark = mixColor(const Color(0xFF333A45), coverShadow, 0.30);
    final bodies = [
      mixColor(hot, cream, 0.12),
      mixColor(cool, cream, 0.14),
      mixColor(mixColor(const Color(0xFFB76A3C), cool, 0.30), cream, 0.10),
      mixColor(warm, hot, 0.24),
    ];

    final boardC = Offset(w * 0.725, h * 0.275);
    final boardR = math.min(w * 0.205, h * 0.132).clamp(26.0, 190.0).toDouble();
    final floorY = h * 0.80;
    final wainscotTop = h * 0.66;
    final rect = Rect.fromLTWH(0, 0, w, h);

    // Backdrop.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [wallTop, mixColor(wallTop, wallBottom, 0.55), wallBottom],
        ).createShader(rect),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(
          center: Alignment((boardC.dx / w - 0.15) * 2 - 1, (boardC.dy / h - 0.2) * 2 - 1),
          radius: 0.85,
          colors: [withA(warm, 0.16), withA(hot, 0.05), Colors.transparent],
        ).createShader(rect),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(
          center: const Alignment(-0.7, -0.45),
          radius: 0.8,
          colors: [withA(cool, 0.08), Colors.transparent],
        ).createShader(rect),
    );

    // Brick courses.
    final brick = math.max(16.0, 30 * u);
    final courses = Paint()
      ..color = withA(Colors.white, 0.032)
      ..strokeWidth = 1;
    var row = 0;
    for (double y = 0; y < floorY; y += brick * 0.55) {
      canvas.drawLine(Offset(0, y), Offset(w, y), courses);
      var x = row.isEven ? 0.0 : brick;
      while (x < w) {
        canvas.drawLine(Offset(x, y), Offset(x, math.min(y + brick * 0.55, floorY)), courses);
        x += brick * 2;
      }
      row++;
    }

    // Wainscot and floor.
    canvas.drawRect(
      Rect.fromLTWH(0, wainscotTop, w, floorY - wainscotTop),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [withA(wood, 0.56), withA(woodDark, 0.88)],
        ).createShader(Rect.fromLTWH(0, wainscotTop, w, floorY - wainscotTop)),
    );
    final plank = Paint()
      ..color = withA(woodDark, 0.55)
      ..strokeWidth = 1;
    final plankStep = math.max(34.0, 68 * u);
    for (double x = 0; x <= w; x += plankStep) {
      canvas.drawLine(Offset(x, wainscotTop), Offset(x, floorY), plank);
    }
    canvas.drawLine(
      Offset(0, wainscotTop),
      Offset(w, wainscotTop),
      Paint()
        ..color = withA(warm, 0.24)
        ..strokeWidth = math.max(1.2, 1.8 * u),
    );
    final floorRect = Rect.fromLTWH(0, floorY, w, h - floorY);
    canvas.drawRect(
      floorRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [mixColor(floor, warm, 0.08), ink],
        ).createShader(floorRect),
    );
    final vanish = Offset(w * 0.5, h * 0.30);
    final floorLines = Paint()
      ..color = withA(Colors.white, 0.045)
      ..strokeWidth = 0.9;
    for (var i = -6; i <= 6; i++) {
      canvas.drawLine(Offset(vanish.dx, floorY), Offset(w * 0.5 + i * w * 0.18, h), floorLines);
    }
    final ocheY = floorY + (h - floorY) * 0.42;
    canvas.drawLine(
      Offset(w * 0.04, ocheY),
      Offset(boardC.dx - boardR * 1.15, ocheY),
      Paint()
        ..color = withA(cream, 0.22)
        ..strokeWidth = math.max(1.2, 1.8 * u)
        ..strokeCap = StrokeCap.round,
    );

    // Pendant lamps.
    final lamps = [
      (boardC.dx, h * 0.095, 1.15, 0.15),
      (w * 0.19, h * 0.125, 0.85, 0.075),
    ];
    for (var li = 0; li < lamps.length; li++) {
      final lamp = lamps[li];
      final lampX = lamp.$1;
      final lampY = lamp.$2;
      final cordTop = (lampX + math.sin(_t * 0.42 + li * 1.7) * 2.0 * u * motion, 0.0);
      canvas.drawLine(
        Offset(cordTop.$1, cordTop.$2),
        Offset(lampX, lampY),
        Paint()
          ..color = withA(steelDark, 0.72)
          ..strokeWidth = math.max(1.0, 1.3 * u),
      );
      final shadeW = boardR * (li == 0 ? 0.52 : 0.40);
      final shadeH = shadeW * 0.42;
      final shade = Path()
        ..moveTo(lampX - shadeW * 0.20, lampY - shadeH * 0.45)
        ..lineTo(lampX + shadeW * 0.20, lampY - shadeH * 0.45)
        ..lineTo(lampX + shadeW, lampY + shadeH * 0.55)
        ..lineTo(lampX - shadeW, lampY + shadeH * 0.55)
        ..close();
      canvas.drawPath(shade, Paint()..color = mixColor(steelDark, ink, 0.35));
      canvas.drawLine(
        Offset(lampX, 0),
        Offset(lampX, lampY),
        Paint()..color = withA(steelDark, 0.6)..strokeWidth = 1,
      );
      // Light cone.
      final cone = Path()
        ..moveTo(lampX - shadeW * 0.7, lampY + shadeH * 0.55)
        ..lineTo(lampX + shadeW * 0.7, lampY + shadeH * 0.55)
        ..lineTo(lampX + boardR * lamp.$3, lampY + h * 0.60)
        ..lineTo(lampX - boardR * lamp.$3, lampY + h * 0.60)
        ..close();
      canvas.drawPath(
        cone,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [withA(warm, lamp.$4), withA(warm, lamp.$4 * 0.25), Colors.transparent],
            stops: const [0, 0.45, 1],
          ).createShader(Rect.fromLTWH(lampX - boardR * lamp.$3, lampY, boardR * lamp.$3 * 2, h * 0.60)),
      );
      canvas.drawOval(
        Rect.fromCenter(center: Offset(lampX, lampY + shadeH * 0.55), width: shadeW * 1.35, height: shadeH * 0.22),
        Paint()..color = withA(const Color(0xFFFFE6B8), 0.85),
      );
    }

    // Shot data for lines near the current one.
    final baseFs = (w * 0.0625).clamp(12.0, 27.0).toDouble() * (args.preview ? 1.0 : args.settings.textScale.clamp(0.85, 1.25));
    final fs = baseFs.clamp(11.5, 32.0).toDouble();
    final lineHeight = fs * 1.14;
    final barrelLen = (w * 0.62).clamp(108.0, 350.0).toDouble();
    final wrapped = wrapLyrics(
      lyrics,
      fontSize: fs,
      maxWidth: barrelLen - fs * 0.95,
      fontFamily: args.settings.font.family,
      weight: FontWeight.w800,
    );
    final wrappedByLine = {for (final l in wrapped) l.index: l};

    var currentIdx = args.lineIndex.clamp(0, lyrics.lines.length - 1);
    for (var i = lyrics.lines.length - 1; i >= 0; i--) {
      if (lyrics.lines[i].start - impactLead <= _t) {
        currentIdx = i;
        break;
      }
    }

    // Stuck scoring markers for earlier lines.
    for (var j = math.max(0, currentIdx - 7); j < currentIdx; j++) {
      final spec = targets[j % targets.length];
      final tp = _targetPoint(spec, boardC, boardR);
      if (_t >= lyrics.lines[j].start - impactLead) {
        _drawMarker(canvas, tp, j, bodies, steelLight, cream, u, _t);
      }
    }

    // Board.
    _drawBoard(canvas, boardC, boardR, u, cream, ink, red, green, wood, woodDark, steelLight, motion, hot, warm);

    // Active impact ring and sparks.
    final activeSpec = targets[currentIdx % targets.length];
    final activeTarget = _targetPoint(activeSpec, boardC, boardR);
    final activeImpact = lyrics.lines[currentIdx].start - impactLead;
    final impactAge = _t - activeImpact;
    if (impactAge >= 0 && impactAge < 0.8 * (0.5 + 0.5 * motion)) {
      final k = clamp01(impactAge / (0.8 * (0.5 + 0.5 * motion)));
      final ringColor = bodies[currentIdx % bodies.length];
      canvas.drawCircle(
        activeTarget,
        boardR * (0.12 + 0.80 * easeOutCubic(k)),
        Paint()
          ..color = withA(ringColor, (1 - k) * 0.62)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.6, boardR * 0.045 * (1 - k * 0.6)),
      );
      final sparkCount = (7 * quality).round().clamp(3, 8);
      for (var s = 0; s < sparkCount; s++) {
        final a = (s / sparkCount) * math.pi * 2 + hashUnit(currentIdx, s, 3, 5150) * 0.7;
        final dist = boardR * (0.10 + 0.55 * easeOutCubic(k)) * (0.6 + 0.6 * hashUnit(currentIdx, s, 4, 5150));
        final sp = activeTarget + Offset(math.cos(a) * dist, math.sin(a) * dist + boardR * 0.25 * k * k);
        canvas.drawCircle(
          sp,
          math.max(1.0, boardR * 0.032 * (1 - k * 0.7)),
          Paint()..color = withA(s < 3 ? cream : warm, (1 - k) * 0.88),
        );
      }
    }

    // Giant darts in flight / stuck / leaving.
    for (var j = math.max(0, currentIdx - 1); j <= math.min(lyrics.lines.length - 1, currentIdx + 1); j++) {
      final line = lyrics.lines[j];
      final spec = targets[j % targets.length];
      final target = _targetPoint(spec, boardC, boardR);
      final impact = line.start - impactLead;
      final flightStart = impact - flightTime;
      final nextImpact = j + 1 < lyrics.lines.length ? lyrics.lines[j + 1].start - impactLead : null;
      final exitStart = nextImpact != null
          ? math.max(nextImpact - 0.02, impact + 0.14)
          : math.max(math.max(line.end, line.words.isNotEmpty ? line.words.last.end : line.end) + 0.45, impact + 0.90);
      final end = exitStart + (nextImpact != null ? afterglow : 0.60);
      if (_t < flightStart || _t > end) continue;

      final wrappedLine = wrappedByLine[j];
      final maxRowWidth = _maxRowWidth(wrappedLine);
      final rows = wrappedLine?.rows ?? 1;
      final desiredH = math.max(fs * 1.95, (rows * lineHeight + fs * 0.56) / 0.78);
      final barrelH = math.min(desiredH, h * 0.32);
      final tipLen = math.max(7.0, boardR * 0.155);
      final widthLen = math.max(maxRowWidth + fs * 0.95, fs * 3.6);
      final barrelLength = math.max(fs * 2.2, math.min(widthLen, barrelLen));
      final textScale = math.min(
        1.0,
        math.max(0.35, math.min((barrelLength - fs * 0.80) / math.max(maxRowWidth, 1), barrelH / math.max(desiredH, 1))),
      );
      final textCenterX = -tipLen - barrelLength * 0.5 - barrelH * 0.05;

      // Launch lower-left and arc up before dropping nose-first on the target.
      final start = Offset(-w * 0.20, math.min(h * 0.93, target.dy + h * 0.25));
      final c2 = Offset(target.dx - 88 * u, target.dy + 28 * u);
      final c1 = Offset(w * 0.02, math.min(h * 0.86, target.dy + h * 0.34));
      final finalRotation = math.atan2(target.dy - c2.dy, target.dx - c2.dx);

      var tip = target;
      var rotation = finalRotation;
      var alpha = 1.0;
      if (_t < impact) {
        final k = clamp01((_t - flightStart) / flightTime);
        final e = easeInOutCubic(k) * 0.72 + k * 0.28;
        tip = _quad(start, c1, c2, target, e);
        final d = _quadDeriv(start, c1, c2, target, e);
        rotation = math.atan2(d.dy, d.dx);
        alpha = smoothstep(0.0, 0.12, k);
      } else {
        final age = _t - impact;
        final release = motion * (0.025 + 0.02 * reduceFactor);
        final recoil = -math.sin(age * 38) * math.exp(-age * 9.5) * fs * release;
        final vibrate = math.sin(age * 30 + 0.4) * math.exp(-age * 11) * 0.022 * motion;
        final exitK = easeInOutCubic(clamp01((_t - exitStart) / math.max(end - exitStart, 0.01)));
        final slide = exitK * fs * 0.35;
        final dir = Offset(math.cos(finalRotation), math.sin(finalRotation));
        tip = target + dir * (recoil - slide) + Offset(-slide * 0.20, -slide * 0.10);
        rotation = finalRotation + vibrate - exitK * 0.05;
        alpha = 1 - smoothstep(0.35, 1.0, exitK);
      }
      alpha *= smoothstep(0.0, 0.08, _t - flightStart);
      if (alpha <= 0.01) continue;
      _drawDart(
        canvas,
        tip: tip,
        rotation: rotation,
        alpha: alpha,
        tipLen: tipLen,
        barrelLen: barrelLength,
        barrelH: barrelH,
        textCenterX: textCenterX,
        fontSize: fs,
        lineHeight: lineHeight,
        textScale: textScale,
        wrappedLine: wrappedLine,
        accent: bodies[j % bodies.length],
        warm: warm,
        ink: ink,
        cream: cream,
        steelLight: steelLight,
        steelDark: steelDark,
        u: u,
        textTime: _t,
      );
    }

    // Score panel top-left.
    _drawScorePanel(canvas, size, currentIdx, lyrics, bodies, cream, warm, ink, u, motion);

    // Soft vignette to frame the stage.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          radius: 1.0,
          colors: [Colors.transparent, withA(Colors.black, 0.34)],
          stops: const [0.62, 1],
        ).createShader(rect),
    );
  }

  double get reduceFactor => args.settings.reduceMotion ? 0.30 : 1.0;

  Offset _targetPoint(_TargetSpec spec, Offset boardC, double boardR) {
    if (spec.sector < 0) {
      return boardC + Offset(math.sin(spec.radius * 6.0) * 0.0, -spec.radius * boardR);
    }
    final angle = -math.pi / 2 + spec.sector * (2 * math.pi / 20);
    return Offset(
      boardC.dx + math.cos(angle) * boardR * spec.radius,
      boardC.dy + math.sin(angle) * boardR * spec.radius,
    );
  }

  double _maxRowWidth(WrappedLyricLine? line) {
    if (line == null || line.words.isEmpty) return 0;
    var widest = 0.0;
    for (var r = 0; r < line.rows; r++) {
      var minX = double.infinity;
      var maxX = -double.infinity;
      for (final w in line.words) {
        if (w.row != r) continue;
        if (w.x < minX) minX = w.x;
        if (w.x + w.width > maxX) maxX = w.x + w.width;
      }
      if (maxX > minX) widest = math.max(widest, maxX - minX);
    }
    return widest;
  }

  Offset _quad(Offset p0, Offset p1, Offset p2, Offset p3, double t) {
    final u = 1 - t;
    return p0 * (u * u * u) + p1 * (3 * u * u * t) + p2 * (3 * u * t * t) + p3 * (t * t * t);
  }

  Offset _quadDeriv(Offset p0, Offset p1, Offset p2, Offset p3, double t) {
    final u = 1 - t;
    return (p1 - p0) * (3 * u * u) + (p2 - p1) * (6 * u * t) + (p3 - p2) * (3 * t * t);
  }

  void _drawBoard(Canvas canvas, Offset boardC, double boardR, double u, Color cream, Color ink, Color red,
      Color green, Color wood, Color woodDark, Color steelLight, double motion, Color hot, Color warm) {
    // Backboard and halo.
    final outerR = boardR * 1.16;
    canvas.drawCircle(
      boardC,
      outerR * 1.18,
      Paint()
        ..blendMode = BlendMode.plus
        ..color = withA(warm, 0.08),
    );
    canvas.drawCircle(boardC + Offset(3.5 * u, 5 * u), outerR, Paint()..color = withA(Colors.black, 0.40));
    canvas.drawCircle(boardC, outerR, Paint()..color = mixColor(woodDark, ink, 0.25));
    canvas.drawCircle(
      boardC,
      outerR,
      Paint()
        ..color = withA(steelLight, 0.30)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.2, boardR * 0.026),
    );
    canvas.drawCircle(boardC, boardR * 1.055, Paint()..color = ink);

    // Sector wedges. Ring boundaries match standard board proportions.
    const ringFractions = [0.105, 0.585, 0.635, 0.945, 1.0];
    final sectorStep = 2 * math.pi / 20;
    final creamSector = mixColor(cream, const Color(0xFFF4E6CA), 0.5);
    final blackSector = const Color(0xFF1C1714);
    final redSector = mixColor(const Color(0xFFD13636), hot, 0.30);
    final greenSector = mixColor(const Color(0xFF268B51), green, 0.60);
    for (var i = 0; i < 20; i++) {
      final mid = -math.pi / 2 + i * sectorStep;
      final a0 = mid - sectorStep / 2;
      final even = i.isEven;
      for (var r = 0; r < 4; r++) {
        final col = switch (r) {
          0 => even ? creamSector : blackSector,
          1 => even ? redSector : greenSector,
          2 => even ? creamSector : blackSector,
          _ => even ? redSector : greenSector,
        };
        final r0 = boardR * ringFractions[r];
        final r1 = boardR * ringFractions[r + 1];
        final path = Path()
          ..moveTo(boardC.dx + math.cos(a0) * r0, boardC.dy + math.sin(a0) * r0)
          ..arcTo(Rect.fromCircle(center: boardC, radius: r0), a0, sectorStep, false)
          ..lineTo(boardC.dx + math.cos(a0 + sectorStep) * r1, boardC.dy + math.sin(a0 + sectorStep) * r1)
          ..arcTo(Rect.fromCircle(center: boardC, radius: r1), a0 + sectorStep, -sectorStep, false)
          ..close();
        canvas.drawPath(path, Paint()..color = col);
      }
    }
    // Bull rings.
    canvas.drawCircle(boardC, boardR * 0.105, Paint()..color = greenSector);
    canvas.drawCircle(boardC, boardR * 0.052, Paint()..color = redSector);

    // Spider wires.
    final wire = Paint()
      ..color = withA(steelLight, 0.72)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.6, boardR * 0.012);
    for (var i = 0; i < 20; i++) {
      final a0 = -math.pi / 2 + (i - 0.5) * sectorStep;
      canvas.drawLine(
        Offset(boardC.dx + math.cos(a0) * boardR * 0.105, boardC.dy + math.sin(a0) * boardR * 0.105),
        Offset(boardC.dx + math.cos(a0) * boardR, boardC.dy + math.sin(a0) * boardR),
        wire,
      );
    }
    for (final f in ringFractions) {
      canvas.drawCircle(boardC, boardR * f, wire);
    }
    canvas.drawCircle(boardC, boardR * 0.052, wire);

    // Numbers on the backboard ring.
    for (var i = 0; i < 20; i++) {
      final angle = -math.pi / 2 + i * sectorStep;
      final p = Offset(boardC.dx + math.cos(angle) * boardR * 1.085, boardC.dy + math.sin(angle) * boardR * 1.085);
      final tp = textPainterFor(
        '${boardNumbers[i]}',
        size: math.max(6.0, boardR * 0.165),
        weight: FontWeight.w800,
        color: cream,
      );
      tp.paint(canvas, Offset(p.dx - tp.width / 2, p.dy - tp.height / 2));
      tp.dispose();
    }
    // Glass gloss on the board.
    canvas.drawCircle(
      boardC,
      boardR,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.45),
          radius: 1.0,
          colors: [withA(Colors.white, 0.11), Colors.transparent],
        ).createShader(Rect.fromCircle(center: boardC, radius: boardR)),
    );
  }

  void _drawMarker(Canvas canvas, Offset target, int index, List<Color> bodies, Color steelLight, Color cream,
      double u, double t) {
    final accent = bodies[index % bodies.length];
    final angle = -0.32;
    final len = math.max(9.0, 12.0 * u);
    final tail = target - Offset(math.cos(angle), math.sin(angle)) * len;
    canvas.drawLine(
      target,
      tail,
      Paint()
        ..color = withA(steelLight, 0.78)
        ..strokeWidth = math.max(1.6, 2.4 * u)
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(target, math.max(1.6, 2.2 * u), Paint()..color = steelLight);
    final fin = Path()
      ..moveTo(tail.dx, tail.dy)
      ..lineTo(tail.dx - 7 * u, tail.dy - 3 * u)
      ..lineTo(tail.dx - 5 * u, tail.dy + 4 * u)
      ..close();
    canvas.drawPath(fin, Paint()..color = withA(accent, 0.90));
    canvas.drawCircle(target, math.max(2.0, 3.0 * u), Paint()..color = withA(cream, 0.18));
  }

  void _drawDart(
    Canvas canvas, {
    required Offset tip,
    required double rotation,
    required double alpha,
    required double tipLen,
    required double barrelLen,
    required double barrelH,
    required double textCenterX,
    required double fontSize,
    required double lineHeight,
    required double textScale,
    required WrappedLyricLine? wrappedLine,
    required Color accent,
    required Color warm,
    required Color ink,
    required Color cream,
    required Color steelLight,
    required Color steelDark,
    required double u,
    required double textTime,
  }) {
    final bh = barrelH;
    final tailX = -tipLen - barrelLen;
    final tailH = bh * 0.78;
    final finLen = math.max(fontSize * 0.9, bh * 0.80);

    canvas.save();
    canvas.translate(tip.dx, tip.dy);
    canvas.rotate(rotation);
    // Shadow.
    final shadowPath = Path()
      ..addRRect(RRect.fromRectAndRadius(
        Rect.fromLTWH(tailX + bh * 0.10 + 3 * u, -bh * 0.42 + 5 * u, barrelLen + tipLen * 0.8, bh * 0.84),
        Radius.circular(bh * 0.20),
      ));
    canvas.drawPath(shadowPath, Paint()..color = withA(Colors.black, 0.30 * alpha));

    // Flight fins (top, bottom, side ridge).
    final finCol = mixColor(accent, cream, 0.18);
    final finDark = mixColor(finCol, ink, 0.36);
    for (final top in [true, false]) {
      final s = top ? -1.0 : 1.0;
      final fin = Path()
        ..moveTo(tailX + bh * 0.16, s * tailH * 0.40)
        ..lineTo(tailX - finLen * 0.58, s * (tailH * 0.50 + finLen * 0.52))
        ..lineTo(tailX - finLen * 0.96, s * (tailH * 0.50 + finLen * 0.30))
        ..lineTo(tailX - finLen * 0.20, s * tailH * 0.10)
        ..close();
      canvas.drawPath(
        fin,
        Paint()
          ..shader = LinearGradient(
            colors: [withA(mixColor(finCol, cream, 0.25), alpha), withA(finDark, alpha)],
            begin: Alignment(top ? -0.2 : 0.2, top ? 1 : -1),
            end: Alignment(top ? 0.5 : -0.5, top ? -1 : 1),
          ).createShader(Rect.fromLTWH(tailX - finLen, top ? -tailH - finLen : 0, finLen + bh, finLen + tailH)),
      );
      canvas.drawPath(
        fin,
        Paint()
          ..color = withA(cream, 0.38 * alpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.6, 0.9 * u),
      );
    }
    final sideFin = Path()
      ..moveTo(tailX + bh * 0.10, -bh * 0.06)
      ..lineTo(tailX - finLen * 0.82, -bh * 0.14)
      ..lineTo(tailX - finLen * 0.86, bh * 0.10)
      ..lineTo(tailX + bh * 0.10, bh * 0.06)
      ..close();
    canvas.drawPath(sideFin, Paint()..color = withA(mixColor(finCol, ink, 0.30), alpha));
    canvas.drawPath(
      sideFin,
      Paint()
        ..color = withA(cream, 0.24 * alpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.5, 0.8 * u),
    );

    // Steel tip cone.
    final tipR = math.max(2.2, bh * 0.080);
    final tipPath = Path()
      ..moveTo(0, 0)
      ..lineTo(-tipLen, -tipR)
      ..lineTo(-tipLen, tipR)
      ..close();
    canvas.drawPath(
      tipPath,
      Paint()
        ..shader = LinearGradient(
          colors: [withA(steelDark, alpha), withA(steelLight, alpha)],
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
        ).createShader(Rect.fromLTWH(-tipLen, -tipR, tipLen, tipR * 2)),
    );
    canvas.drawCircle(const Offset(0, 0), math.max(0.8, 1.1 * u), Paint()..color = withA(Colors.white, 0.80 * alpha));

    // Brass barrel with rounded shoulders.
    final tailRound = math.min(bh * 0.30, barrelLen * 0.16);
    final barrel = Path()
      ..moveTo(-tipLen, -bh * 0.40)
      ..quadraticBezierTo(-tipLen + bh * 0.10, -bh * 0.5, -tipLen + bh * 0.24, -bh * 0.5)
      ..lineTo(tailX + tailRound, -tailH * 0.5)
      ..quadraticBezierTo(tailX, -tailH * 0.5, tailX, -tailH * 0.5 + tailRound)
      ..lineTo(tailX, tailH * 0.5 - tailRound)
      ..quadraticBezierTo(tailX, tailH * 0.5, tailX + tailRound, tailH * 0.5)
      ..lineTo(-tipLen - bh * 0.24, bh * 0.5)
      ..quadraticBezierTo(-tipLen - bh * 0.10, bh * 0.5, -tipLen, bh * 0.40)
      ..close();
    canvas.drawPath(
      barrel,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            withA(mixColor(accent, cream, 0.34), alpha),
            withA(accent, alpha),
            withA(mixColor(accent, ink, 0.56), alpha),
          ],
          stops: const [0, 0.42, 1],
        ).createShader(Rect.fromLTWH(tailX, -bh * 0.5, barrelLen + tipLen, bh)),
    );
    canvas.drawPath(
      barrel,
      Paint()
        ..color = withA(cream, 0.34 * alpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.7, 1.0 * u),
    );
    // Upper gloss stripe.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(tailX + bh * 0.42, -bh * 0.39, math.max(0.0, barrelLen - bh * 1.20), bh * 0.105),
        Radius.circular(bh * 0.055),
      ),
      Paint()
        ..shader = LinearGradient(
          colors: [withA(cream, 0.28 * alpha), withA(cream, 0.05 * alpha)],
        ).createShader(Rect.fromLTWH(tailX, -bh * 0.39, barrelLen, bh * 0.11)),
    );
    // Grip rings near the tip.
    final ringStart = -tipLen - bh * 0.30;
    final ringGap = math.max(2.0, bh * 0.105);
    for (var k = 0; k < 5; k++) {
      final rx = ringStart - k * ringGap;
      if (rx <= tailX + bh * 0.62) break;
      canvas.drawLine(
        Offset(rx, -bh * 0.41),
        Offset(rx, bh * 0.41),
        Paint()
          ..color = withA(ink, 0.42 * alpha)
          ..strokeWidth = math.max(1.0, bh * 0.032)
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawLine(
        Offset(rx - math.max(1.0, bh * 0.045), -bh * 0.39),
        Offset(rx - math.max(1.0, bh * 0.045), bh * 0.37),
        Paint()
          ..color = withA(cream, 0.30 * alpha)
          ..strokeWidth = math.max(0.6, bh * 0.020)
          ..strokeCap = StrokeCap.round,
      );
    }
    // Two engraved bands framing the text panel.
    final bandX0 = tailX + bh * 0.66;
    final bandX1 = textCenterX < 0 ? math.min(-tipLen - bh * 0.42, bandX0 + 1) : -tipLen - bh * 0.42;
    for (final bx in [bandX0, bandX1]) {
      canvas.drawLine(
        Offset(bx, -tailH * 0.36),
        Offset(bx, tailH * 0.36),
        Paint()
          ..color = withA(mixColor(accent, ink, 0.55), 0.55 * alpha)
          ..strokeWidth = math.max(1.2, bh * 0.045),
      );
    }

    // Lyric words printed on the barrel.
    if (wrappedLine != null && textScale > 0.01) {
      canvas.save();
      canvas.translate(textCenterX, 0);
      canvas.scale(textScale, textScale);
      canvas.translate(-textCenterX, 0);
      // Text is clipped to the inner barrel panel.
      final panelClip = RRect.fromRectAndRadius(
        Rect.fromLTRB(tailX + bh * 0.72, -bh * 0.41, -tipLen - bh * 0.50, bh * 0.41),
        Radius.circular(bh * 0.14),
      );
      canvas.clipRRect(panelClip);
      paintWrappedLine(
        canvas,
        wrappedLine,
        centerX: textCenterX,
        centerY: 0,
        fontSize: fontSize,
        lineHeight: lineHeight,
        lit: withA(const Color(0xFFFFFBF2), 1.0),
        unlit: withA(const Color(0xFF39281A), 0.64),
        accent: warm,
        time: textTime,
        opacity: alpha,
        fontFamily: args.settings.font.family,
        weight: FontWeight.w800,
        glow: false,
        shadowY: 0,
      );
      canvas.restore();
    }
    canvas.restore();
  }

  void _drawScorePanel(Canvas canvas, Size size, int currentIdx, Lyrics lyrics, List<Color> bodies, Color cream,
      Color warm, Color ink, double u, double motion) {
    final w = size.width;
    // Cumulative score through the current shot.
    var cumulative = 0;
    for (var i = 0; i <= currentIdx; i++) {
      cumulative += targets[i % targets.length].score;
    }
    final spec = targets[currentIdx % targets.length];
    final x = w * 0.055;
    final y = size.height * 0.075;
    final panel = Rect.fromLTWH(x, y, math.max(74.0, 112 * u), math.max(46.0, 68 * u));
    canvas.drawRRect(
      RRect.fromRectAndRadius(panel, Radius.circular(9 * u)),
      Paint()..color = withA(ink, 0.58),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(panel, Radius.circular(9 * u)),
      Paint()
        ..color = withA(cream, 0.16)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );
    final label = textPainterFor(
      'SCORE',
      size: math.max(6.5, 8.5 * u),
      weight: FontWeight.w800,
      color: withA(cream, 0.62),
      letterSpacing: 1.6 * u,
      fontFamily: args.settings.font.family,
    );
    label.paint(canvas, Offset(panel.left + 8 * u, panel.top + 6 * u));
    label.dispose();
    final score = textPainterFor(
      '$cumulative',
      size: math.max(18.0, 26 * u),
      weight: FontWeight.w900,
      color: withA(warm, 0.98),
      fontFamily: args.settings.font.family,
    );
    score.paint(canvas, Offset(panel.left + 8 * u, panel.top + 17 * u));
    score.dispose();

    // Active target chip under the panel.
    final chipLabel = textPainterFor(
      '${spec.label}  +${spec.score}',
      size: math.max(6.8, 8.8 * u),
      weight: FontWeight.w800,
      color: withA(bodies[currentIdx % bodies.length], 0.96),
      letterSpacing: 0.5,
      fontFamily: args.settings.font.family,
    );
    final chipRect = Rect.fromLTWH(x, panel.bottom + 5 * u, chipLabel.width + 14 * u, chipLabel.height + 7 * u);
    canvas.drawRRect(
      RRect.fromRectAndRadius(chipRect, Radius.circular(chipRect.height / 2)),
      Paint()..color = withA(ink, 0.46),
    );
    chipLabel.paint(canvas, Offset(chipRect.left + 7 * u, chipRect.top + 3.5 * u));
    chipLabel.dispose();

    // Small arrow hint pointing to the board on the first beat.
    if (!args.preview) {
      final pulse = 0.5 + 0.5 * math.sin(_t * 2.2) * motion;
      final tip = Offset(panel.right + 10 * u, panel.top + 32 * u);
      final arrow = Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(tip.dx + 10 * u, tip.dy - 5 * u)
        ..lineTo(tip.dx + 10 * u, tip.dy + 5 * u)
        ..close();
      canvas.drawPath(arrow, Paint()..color = withA(cream, 0.18 + 0.22 * pulse));
    }
  }

  @override
  bool shouldRepaint(covariant _DartsPainter oldDelegate) =>
      oldDelegate.args.time != args.time ||
      oldDelegate.args.lineIndex != args.lineIndex ||
      oldDelegate.args.canvas != args.canvas;
}
