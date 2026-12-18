import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../color_utils.dart';
import 'effect_stage.dart';
import 'style_paint_utils.dart';

/// DJ Booth: a neon-lit club stage with a live DJ, spinning decks, club beams, speakers,
/// confetti and a jumping crowd while the lyric lines roll across the booth screen.
class DJBoothStage extends StatelessWidget {
  const DJBoothStage({super.key, required this.args});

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
            painter: _DJBoothPainter(args),
          ),
        ),
      ),
    );
  }
}

class _DJBoothPainter extends CustomPainter {
  _DJBoothPainter(this.args);

  final EffectStageArgs args;
  static const double bpm = 124.0;

  double get _t => args.time;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w < 2 || h < 2) return;
    final c = args.colors;
    final bg = args.albumBackground;
    final reduce = args.settings.reduceMotion;
    final motion = reduce ? 0.22 : 1.0;
    final quality = args.preview ? 0.68 : (reduce ? 0.55 : 1.0);
    final fontFamily = args.settings.font.family;

    final beats = _t * (bpm / 60.0);
    final beatPhase = beats * 2 * math.pi;
    final beat = 0.5 + 0.5 * math.sin(beatPhase);
    final hit = math.pow(beat, 2.4).toDouble();

    // Energy follows the line's sung words, and the phrase routine adds a drop every 16 beats.
    var energy = 0.0;
    if (args.lineIndex >= 0 && args.lineIndex < args.lyrics.lines.length) {
      for (final word in args.lyrics.lines[args.lineIndex].words) {
        final age = _t - word.start;
        if (age >= -0.10 && age < 1.2) {
          energy = math.max(energy, math.exp(-math.max(0, age) / 0.28));
        }
      }
    }
    final phrasePos = beats % 16.0;
    final phraseDrop = phrasePos < 3.2
        ? smoothstep(0, 0.05, phrasePos) * math.exp(-math.max(0, phrasePos - 0.06) / 0.62)
        : 0.0;
    final energyDrop = smoothstep(0.64, 1.28, energy) * 0.60;
    final drop = math.min(1.0, math.max(phraseDrop, math.max(energyDrop, hit * 0.12 * (0.4 + 0.6 * energy))));
    final groove = motion * (0.42 + 0.58 * math.min(1.0, energy + 0.18));
    final dropLift = smoothstep(0.06, 0.40, drop) * motion;
    final intensity = (0.72 + 0.42 * energy) * (reduce ? 0.75 : 1.0);
    final phraseIdx = (beats / 16).floor();
    final move = ((phraseIdx % 4) + 4) % 4;
    final swayPhase = beatPhase * 0.5;
    final bodySway = motion * (size.width / 412) * (math.sin(swayPhase) * (2.0 + 5.2 * groove) + math.sin(beatPhase * 2) * 2.6 * drop);
    final headTilt = motion *
        (math.sin(swayPhase + 0.9) * (0.055 + 0.105 * groove) +
            math.sin(beatPhase + 0.35) * 0.075 * (0.30 + hit) +
            drop * math.sin(beatPhase * 2 + 0.3) * 0.115 +
            (move == 1 ? math.sin(beatPhase * 0.5) * 0.045 : 0));

    // Palette: album-tinted deep club wall with hot pink, violet and cyan club lights.
    final bgTop = mixColor(const Color(0xFF080512), bg?.shadow.color ?? const Color(0xFF12081E), 0.40);
    final bgMid = mixColor(const Color(0xFF1B1030), bg?.surface.color ?? const Color(0xFF291247), 0.36);
    final bgBottom = mixColor(const Color(0xFF050309), bg?.shadow.color ?? const Color(0xFF000000), 0.45);
    final hot = mixColor(const Color(0xFFFF4FD8), c.highlight.color, 0.35);
    final violet = mixColor(const Color(0xFF8B5CF6), c.secondary.color, 0.28);
    final cyan = mixColor(const Color(0xFF36E7FF), c.text.color, 0.18);
    final gold = const Color(0xFFFFD166);
    final rect = Rect.fromLTWH(0, 0, w, h);

    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [bgTop, bgMid, bgBottom],
        ).createShader(rect),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -0.20),
          radius: 0.95,
          colors: [withA(hot, 0.20 * intensity), withA(violet, 0.10 * intensity), Colors.transparent],
          stops: const [0, 0.55, 1],
        ).createShader(rect),
    );

    // Club light beams sweep out from the rig above the screen.
    _drawBeams(canvas, size, beat, motion, hot, violet, cyan, intensity, quality);
    _drawLasers(canvas, size, hot, cyan, reduce);

    // Booth screen geometry.
    final screenW = w * 0.86;
    final screenH = math.min(h * 0.30, w * 0.54);
    final screenRect = Rect.fromLTWH((w - screenW) / 2, h * 0.075, screenW, screenH);
    _drawSideLights(canvas, size, screenRect, beat, hit, motion, hot, violet, cyan, intensity);

    // Speakers flank the DJ booth.
    final deskTop = h * 0.725;
    final k = math.max(w / 412, 0.55);
    _drawSpeaker(canvas, Offset(w * 0.09, deskTop - h * 0.12), w * 0.14, h * 0.25, beat, k, hot, violet);
    _drawSpeaker(canvas, Offset(w * 0.91, deskTop - h * 0.12), w * 0.14, h * 0.25, beat, k, cyan, violet);

    // Crowd: five rows of dark, rim-lit silhouettes between the screen and the desk.
    _drawCrowd(canvas, _crowdFor(args, w, h), beatPhase, energy, motion);

    // DJ body, head and headphones.
    final cx = w * 0.5 + bodySway;
    final headR = math.max(10.0, w * 0.072);
    final headY = deskTop - headR * 3.15 + dropLift * headR * 0.35;
    _drawDJBody(canvas, cx, headY, headR, deskTop, headTilt, hot, violet, cyan, intensity);

    // Decks and mixer on top of the desk.
    final deckW = w * 0.22;
    _drawDesk(canvas, cx, deskTop, w, h, k, hot, violet, beat);
    _drawDeck(canvas, Offset(cx - w * 0.275, deskTop - h * 0.006), deckW, h * 0.11, _t, 1.0,
        motion, hot, cyan, beat, args.settings.font.family);
    _drawDeck(canvas, Offset(cx + w * 0.275, deskTop - h * 0.006), deckW, h * 0.11, _t, -1.0,
        motion, violet, hot, beat, args.settings.font.family);
    _drawMixer(canvas, Offset(cx, deskTop - h * 0.010), w * 0.19, h * 0.105, beat, hit, hot, cyan, violet);

    // DJ arms reach to the decks, then shoot up on a drop.
    _drawArms(canvas, cx, headY, headR, deskTop, w, h, dropLift, beat, move, groove, motion, hot, violet, cyan);


    // Lens confetti.
    _drawConfetti(canvas, size, motion, quality, hot, cyan, gold, violet);

    // Booth screen last so the lyrics sit on top of the club, under a light glass sheen.
    _drawScreen(canvas, screenRect, beat, hit, hot, violet, cyan, fontFamily, intensity);
  }


  void _drawBeams(Canvas canvas, Size size, double beat, double motion, Color hot, Color violet, Color cyan,
      double intensity, double quality) {
    final w = size.width;
    final h = size.height;
    final count = (5 * quality).round().clamp(3, 6);
    final originY = -h * 0.02;
    for (var i = 0; i < count; i++) {
      final f = (i + 0.5) / count;
      final x = w * (0.07 + 0.86 * f);
      final sweep = math.sin(_t * (0.38 + 0.18 * i) + i * 1.7) * w * 0.18 * motion;
      final spread = w * (0.10 + 0.04 * (i % 2)) * (0.88 + 0.18 * beat);
      final tip = Offset(x + sweep, h * 0.92);
      final col = [hot, violet, cyan][i % 3];
      final path = Path()
        ..moveTo(x - w * 0.012, originY)
        ..lineTo(x + w * 0.012, originY)
        ..lineTo(tip.dx + spread, tip.dy)
        ..lineTo(tip.dx - spread, tip.dy)
        ..close();
      final paint = Paint()
        ..blendMode = BlendMode.plus
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [withA(col, 0.30 * intensity), withA(col, 0.08), Colors.transparent],
          stops: const [0, 0.45, 1],
        ).createShader(Rect.fromLTWH(0, originY, w, h));
      canvas.drawPath(path, paint);
    }
  }

  void _drawLasers(Canvas canvas, Size size, Color hot, Color cyan, bool reduce) {
    final w = size.width;
    final h = size.height;
    if (reduce) return;
    final origin = Offset(w * 0.5, h * 0.085);
    final count = 6;
    for (var i = 0; i < count; i++) {
      final side = i.isEven ? -1.0 : 1.0;
      final angle = side * (0.10 + 0.36 * ((i ~/ 2 + 1) / 4)) +
          math.sin(_t * (0.5 + 0.15 * i) + i * 1.3) * 0.35;
      final len = w * 0.80;
      final end = Offset(origin.dx + math.sin(angle) * len, origin.dy + math.cos(angle) * len * 0.72);
      final col = i % 3 == 0 ? cyan : hot;
      canvas.drawLine(
        origin,
        end,
        Paint()
          ..blendMode = BlendMode.plus
          ..color = withA(col, 0.30)
          ..strokeWidth = 1.3
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  void _drawSideLights(Canvas canvas, Size size, Rect screen, double beat, double hit, double motion,
      Color hot, Color violet, Color cyan, double intensity) {
    final w = size.width;
    final k = math.max(w / 412, 0.55);
    final barW = math.max(3.0, 5.0 * k);
    for (final side in [-1.0, 1.0]) {
      final x = side < 0 ? screen.left - barW * 2.4 : screen.right + barW * 0.8;
      final n = 11;
      for (var i = 0; i < n; i++) {
        final f = i / (n - 1);
        final level = 0.18 + 0.60 * math.sin(_t * (2.2 + i * 0.17) + i * 0.9 + (side > 0 ? 1.3 : 0)).abs() * (0.55 + 0.45 * beat);
        final bh = screen.height * level;
        final y = screen.top + f * (screen.height - bh);
        final col = i.isEven ? cyan : violet;
        final r = Rect.fromLTWH(x, y, barW, bh);
        canvas.drawRRect(
          RRect.fromRectAndRadius(r, Radius.circular(barW / 2)),
          Paint()
            ..blendMode = BlendMode.plus
            ..color = withA(mixColor(col, hot, 0.25 + 0.35 * hit), 0.62 * intensity),
        );
      }
    }
  }

  void _drawSpeaker(Canvas canvas, Offset center, double width, double height, double beat, double k, Color a, Color b) {
    final rect = Rect.fromCenter(center: center, width: width, height: height);
    final cabinet = roundedRectPath(rect, width * 0.14);
    canvas.drawPath(
      cabinet,
      Paint()
        ..shader = LinearGradient(
          colors: [const Color(0xFF201832), const Color(0xFF090711)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(rect),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(width * 0.14)),
      Paint()
        ..color = withA(a, 0.42)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, 1.4 * k),
    );
    for (var i = 0; i < 2; i++) {
      final cy = center.dy + (i == 0 ? -height * 0.19 : height * 0.18);
      final r = width * (i == 0 ? 0.27 : 0.34);
      final pulse = 1 + 0.035 * beat;
      canvas.drawCircle(
        Offset(center.dx, cy),
        r * pulse,
        Paint()..color = const Color(0xFF06050B),
      );
      canvas.drawCircle(
        Offset(center.dx, cy),
        r * 0.78 * pulse,
        Paint()..color = const Color(0xFF191428),
      );
      canvas.drawCircle(
        Offset(center.dx, cy),
        r * 0.25,
        Paint()..color = withA(mixColor(a, b, 0.4), 0.55 + 0.30 * beat),
      );
      canvas.drawCircle(
        Offset(center.dx, cy),
        r * pulse,
        Paint()
          ..color = withA(mixColor(a, b, 0.3), 0.32)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.0, 1.5 * k),
      );
    }
  }

  void _drawCrowd(Canvas canvas, _Crowd crowd, double beatPhase, double energy, double motion) {
    final rowsN = crowd.rows.length, tintsN = crowd.tints.length;
    if (crowd.people.isEmpty || rowsN == 0 || tintsN == 0) return;
    final drive = math.min(energy, 1.35);
    // One soft, rounded pulse per beat shared by the floor: a smooth sine on the tempo. Nobody
    // snaps; the motion is all curves (macOS DJBoothStyle.drawCrowd without live audio).
    final pulse = math.pow(0.5 + 0.5 * math.sin(beatPhase - 0.6), 2).toDouble();
    final flash = pulse * 0.6;
    final push = 0.75 + 0.25 * math.min(1.0, drive);
    final swayPhase = beatPhase * 0.25;

    // Each row is gathered into one path per tint and drawn back to front with a few fills.
    final bodies = List.generate(tintsN, (_) => Path());
    final arms = List.generate(tintsN, (_) => Path());
    final hands = List.generate(tintsN, (_) => Path());
    final used = List.filled(tintsN, false);
    final armUsed = List.filled(tintsN, false);
    var halo = Path(), bulb = Path(), bulbCore = Path();
    var lights = false;

    void flush(int row) {
      final r = row.clamp(0, rowsN - 1).toInt();
      final rowK = rowsN > 1 ? 0.5 + 0.5 * r / (rowsN - 1) : 1.0;
      final rowH = r < crowd.rowHeights.length ? crowd.rowHeights[r] : 40.0;
      // Rim light first, bodies on top: only the outer silhouette of the row keeps its rim,
      // so neighbours hide each other's outlines instead of reading as a line drawing.
      final bodyColors = List<Color>.filled(tintsN, const Color(0xFF000000));
      final rimColors = List<Color>.filled(tintsN, const Color(0xFF000000));
      final rimW = math.max(1.4, rowH * 0.036);
      for (var ti = 0; ti < tintsN; ti++) {
        if (!used[ti]) continue;
        final tintCol = crowd.tints[ti];
        final frac = tintsN > 1 ? ti / (tintsN - 1) : 0.0;
        final tintMix = (0.05 + 0.07 * (1 - frac)) * (0.70 + 0.30 * rowK);
        bodyColors[ti] = mixColor(mixColor(crowd.rows[r], tintCol, tintMix), crowd.light, 0.03 * drive + 0.05 * flash * rowK);
        rimColors[ti] = mixColor(tintCol, crowd.light, 0.28);
        final rimA = (0.22 + 0.34 * flash + 0.14 * drive) * (0.50 + 0.50 * rowK);
        canvas.drawPath(
          bodies[ti],
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = rimW
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..color = withA(rimColors[ti], rimA),
        );
      }
      for (var ti = 0; ti < tintsN; ti++) {
        if (used[ti]) canvas.drawPath(bodies[ti], Paint()..color = bodyColors[ti]);
      }
      for (var ti = 0; ti < tintsN; ti++) {
        if (!armUsed[ti]) continue;
        final armColor = mixColor(bodyColors[ti], rimColors[ti], 0.06 + 0.12 * flash * rowK + 0.04 * drive);
        canvas.drawPath(
          arms[ti],
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(2.0, rowH * 0.066)
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..color = armColor,
        );
        canvas.drawPath(hands[ti], Paint()..color = armColor);
      }
      for (var ti = 0; ti < tintsN; ti++) {
        bodies[ti] = Path();
        arms[ti] = Path();
        hands[ti] = Path();
        used[ti] = false;
        armUsed[ti] = false;
      }
      if (lights) {
        // Phone lights held aloft: two additive discs and a white core, no gradients.
        canvas.drawPath(halo, Paint()
          ..blendMode = BlendMode.plus
          ..color = withA(crowd.light, 0.035 + 0.035 * pulse));
        canvas.drawPath(bulb, Paint()
          ..blendMode = BlendMode.plus
          ..color = withA(crowd.light, 0.10 + 0.08 * pulse));
        canvas.drawPath(bulbCore, Paint()..color = withA(const Color(0xFFFFF7F2), 0.95));
        halo = Path();
        bulb = Path();
        bulbCore = Path();
        lights = false;
      }
    }

    var row = crowd.people.first.row;
    for (final person in crowd.people) {
      if (person.row != row) {
        flush(row);
        row = person.row;
      }
      final h = person.height, w = person.width;
      final nod = 0.5 + 0.5 * math.sin(beatPhase * 0.5 + person.phase * 1.4);
      final personal = math.pow(0.5 + 0.5 * math.sin(beatPhase - 0.6 + person.phase * 0.5), 2).toDouble();
      final jump = person.amp * motion * (0.22 * nod + 0.78 * personal * push);
      final sway = math.sin(swayPhase + person.phase * 1.4) * person.lean * (0.5 + 0.3 * math.min(1.0, drive)) * motion;
      final top = person.top - jump;
      final cx = person.x + sway;
      final headR = h * 0.160;
      final ti = math.min(tintsN - 1, math.max(0, (person.tint * (tintsN - 1) + 0.5).floor()));

      final shoulderY = top + headR * 2.22;
      final body = Path()
        ..moveTo(cx - w * 0.56, top + h * 1.3)
        ..cubicTo(cx - w * 0.56, top + h * 0.72, cx - w * 0.55, shoulderY + h * 0.02, cx - w * 0.50, shoulderY + h * 0.10)
        ..quadraticBezierTo(cx - w * 0.36, shoulderY - h * 0.04, cx - w * 0.17, shoulderY - h * 0.02)
        ..lineTo(cx + w * 0.17, shoulderY - h * 0.02)
        ..quadraticBezierTo(cx + w * 0.36, shoulderY - h * 0.04, cx + w * 0.50, shoulderY + h * 0.10)
        ..cubicTo(cx + w * 0.55, shoulderY + h * 0.02, cx + w * 0.56, top + h * 0.72, cx + w * 0.56, top + h * 1.3)
        ..close()
        ..addOval(Rect.fromLTWH(cx - headR * 0.96, top, headR * 1.92, headR * 2.22));
      if (person.hat) {
        body.addRRect(RRect.fromRectAndRadius(
            Rect.fromLTWH(cx - headR * 1.10, top - headR * 0.16, headR * 2.20, headR * 0.82), Radius.circular(headR * 0.7)));
      }
      bodies[ti].addPath(body, Offset.zero);
      used[ti] = true;

      // Raised arms rise a little on the beat and wave slowly.
      if (person.arms <= 0) continue;
      final pump = 0.3 * nod + 0.7 * personal;
      for (var ai = 0; ai < person.arms; ai++) {
        final side = person.arms == 2 ? (ai == 0 ? -1.0 : 1.0) : (person.armPhase > 3.14 ? -1.0 : 1.0);
        final shoulder = Offset(cx + side * w * 0.43, shoulderY + h * 0.04);
        final reach = (0.16 + 0.22 * pump * push) * (0.75 + 0.25 * motion) + (person.arms == 2 ? 0.03 : 0);
        final handY = top - h * reach - (person.light ? h * 0.04 : 0);
        final wave = math.sin(swayPhase * 2 + person.armPhase + ai * 1.2) * w * 0.10 * person.armSway * motion;
        final hand = Offset(cx + side * (w * 0.68 + wave), handY);
        arms[ti]
          ..moveTo(shoulder.dx, shoulder.dy)
          ..quadraticBezierTo(cx + side * (w * 0.66 + wave * 0.4), top + headR * 0.48, hand.dx, hand.dy);
        hands[ti].addOval(Rect.fromCircle(center: hand, radius: math.max(1.5, h * 0.050)));
        armUsed[ti] = true;
        if (person.light && ai == 0) {
          final r = math.max(1.2, h * 0.040);
          halo.addOval(Rect.fromCircle(center: hand, radius: r * 2.6));
          bulb.addOval(Rect.fromCircle(center: hand, radius: r * 1.45));
          bulbCore.addOval(Rect.fromCircle(center: hand, radius: r));
          lights = true;
        }
      }
    }
    flush(row);
  }

  void _drawDJBody(Canvas canvas, double cx, double headY, double headR, double deskTop, double headTilt,
      Color hot, Color violet, Color cyan, double intensity) {
    final shoulderW = headR * 2.75;
    final torsoTop = headY + headR * 1.25;
    final torso = Path()
      ..moveTo(cx - shoulderW, deskTop + 4)
      ..quadraticBezierTo(cx - shoulderW * 0.96, torsoTop + headR * 0.25, cx - headR * 0.82, torsoTop)
      ..lineTo(cx + headR * 0.82, torsoTop)
      ..quadraticBezierTo(cx + shoulderW * 0.96, torsoTop + headR * 0.25, cx + shoulderW, deskTop + 4)
      ..close();
    canvas.drawPath(
      torso,
      Paint()
        ..shader = LinearGradient(
          colors: [const Color(0xFF1C1630), const Color(0xFF0A0814)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(Rect.fromLTRB(cx - shoulderW, torsoTop, cx + shoulderW, deskTop)),
    );
    // Glowing jacket shoulders and chain.
    canvas.drawPath(
      Path()
        ..moveTo(cx - shoulderW * 0.92, torsoTop + headR * 0.48)
        ..quadraticBezierTo(cx - headR * 1.2, torsoTop + headR * 0.28, cx - headR * 0.68, torsoTop + headR * 0.2),
      Paint()
        ..color = withA(hot, 0.55 * intensity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.5, headR * 0.12)
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawPath(
      Path()
        ..moveTo(cx + shoulderW * 0.92, torsoTop + headR * 0.48)
        ..quadraticBezierTo(cx + headR * 1.2, torsoTop + headR * 0.28, cx + headR * 0.68, torsoTop + headR * 0.2),
      Paint()
        ..color = withA(cyan, 0.55 * intensity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.5, headR * 0.12)
        ..strokeCap = StrokeCap.round,
    );
    // Neck.
    canvas.drawRect(
      Rect.fromCenter(center: Offset(cx, torsoTop - headR * 0.1), width: headR * 0.62, height: headR * 0.55),
      Paint()..color = const Color(0xFF8E5B45),
    );

    // Head, tilted slightly with the beat.
    canvas.save();
    canvas.translate(cx, headY);
    canvas.rotate(headTilt);
    final skin = const Color(0xFFD89A73);
    canvas.drawCircle(Offset.zero, headR, Paint()..color = skin);
    // Backwards cap.
    canvas.drawArc(
      Rect.fromCircle(center: Offset(0, -headR * 0.10), radius: headR * 1.04),
      math.pi * 1.05,
      math.pi * 0.92,
      true,
      Paint()..color = hot,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(headR * 0.82, -headR * 0.30), width: headR * 0.9, height: headR * 0.30),
        Radius.circular(headR * 0.12),
      ),
      Paint()..color = mixColor(hot, const Color(0xFF000000), 0.32),
    );
    // Headphones band and ear cups.
    canvas.drawArc(
      Rect.fromCircle(center: Offset.zero, radius: headR * 1.10),
      math.pi * 1.04,
      math.pi * 0.92,
      false,
      Paint()
        ..color = const Color(0xFF10101A)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2.0, headR * 0.20),
    );
    for (final side in [-1.0, 1.0]) {
      final cup = Rect.fromCenter(
        center: Offset(side * headR * 1.05, headR * 0.05),
        width: headR * 0.42,
        height: headR * 0.82,
      );
      canvas.drawRRect(RRect.fromRectAndRadius(cup, Radius.circular(headR * 0.18)), Paint()..color = const Color(0xFF161322));
      canvas.drawCircle(
        Offset(side * headR * 1.14, headR * 0.05),
        headR * 0.16,
        Paint()..color = withA(side < 0 ? cyan : hot, 0.72),
      );
    }
    // Sunglasses.
    final glasses = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(0, -headR * 0.08), width: headR * 1.74, height: headR * 0.48),
      Radius.circular(headR * 0.18),
    );
    canvas.drawRRect(glasses, Paint()..color = const Color(0xFF09070F));
    canvas.drawLine(
      Offset(-headR * 0.12, -headR * 0.10),
      Offset(headR * 0.12, -headR * 0.10),
      Paint()
        ..color = const Color(0xFF2B2440)
        ..strokeWidth = math.max(1.0, headR * 0.08),
    );
    canvas.drawLine(
      Offset(-headR * 0.46, -headR * 0.16),
      Offset(-headR * 0.20, -headR * 0.20),
      Paint()
        ..color = withA(const Color(0xFFFFFFFF), 0.42)
        ..strokeWidth = math.max(1.0, headR * 0.06)
        ..strokeCap = StrokeCap.round,
    );
    // Smile.
    canvas.drawArc(
      Rect.fromCircle(center: Offset(0, headR * 0.34), radius: headR * 0.36),
      0.25,
      math.pi - 0.5,
      false,
      Paint()
        ..color = const Color(0xFF5C2C28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.4, headR * 0.09)
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();
  }

  void _drawDesk(Canvas canvas, double cx, double deskTop, double w, double h, double k, Color hot,
      Color violet, double beat) {
    final deskW = w * 0.86;
    final deskH = h * 0.25;
    final rect = Rect.fromLTWH(cx - deskW / 2, deskTop, deskW, deskH);
    final body = RRect.fromRectAndRadius(rect, Radius.circular(14 * k));
    canvas.drawRRect(
      body,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [const Color(0xFF231A38), const Color(0xFF0C0816)],
        ).createShader(rect),
    );
    // Neon front edge and screen reflection.
    canvas.drawLine(
      Offset(rect.left + 14 * k, deskTop + 2),
      Offset(rect.right - 14 * k, deskTop + 2),
      Paint()
        ..color = withA(hot, 0.58)
        ..strokeWidth = math.max(1.6, 2.2 * k)
        ..strokeCap = StrokeCap.round,
    );
    final stripeRect = Rect.fromLTWH(rect.left + rect.width * 0.08, rect.bottom - rect.height * 0.32,
        rect.width * 0.84, rect.height * 0.11);
    canvas.drawRRect(
      RRect.fromRectAndRadius(stripeRect, Radius.circular(4 * k)),
      Paint()..color = withA(violet, 0.22 + 0.14 * beat),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(stripeRect, Radius.circular(4 * k)),
      Paint()
        ..color = withA(hot, 0.52)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.9, 1.2 * k),
    );
    final label = textPainterFor('LIVE MIX', size: math.max(7.0, 10.0 * k), weight: FontWeight.w800, color: withA(Colors.white, 0.72), letterSpacing: 2.2 * k);
    label.paint(canvas, Offset(stripeRect.center.dx - label.width / 2, stripeRect.center.dy - label.height / 2));
    label.dispose();
  }

  void _drawDeck(Canvas canvas, Offset center, double w, double h, double t, double side,
      double motion, Color glow, Color accent, double beat, String? fontFamily) {
    final rect = Rect.fromCenter(center: center, width: w, height: h);
    final body = RRect.fromRectAndRadius(rect, Radius.circular(h * 0.20));
    canvas.drawRRect(body, Paint()..color = const Color(0xFF12101C));
    canvas.drawRRect(
      body,
      Paint()
        ..color = withA(glow, 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
    final platterC = Offset(center.dx - w * 0.06, center.dy);
    final platterR = h * 0.37;
    canvas.drawCircle(platterC, platterR, Paint()..color = const Color(0xFF05050A));
    for (var i = 1; i <= 3; i++) {
      canvas.drawCircle(
        platterC,
        platterR * (0.36 + i * 0.19),
        Paint()
          ..color = withA(const Color(0xFF4B4860), 0.50)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8,
      );
    }
    final spin = t * (5.2 * (0.25 + 0.75 * motion)) * side;
    final labelRect = Rect.fromCircle(center: platterC, radius: platterR * 0.30);
    canvas.drawCircle(platterC, platterR * 0.30, Paint()..color = withA(glow, 0.78));
    canvas.drawArc(
      labelRect,
      spin,
      math.pi * 1.3,
      false,
      Paint()
        ..color = withA(accent, 0.88)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
    canvas.drawCircle(platterC, math.max(1.4, platterR * 0.07), Paint()..color = const Color(0xFF0B0A12));
    // Strobe ring on beat.
    canvas.drawCircle(
      platterC,
      platterR * (1.06 + 0.05 * beat),
      Paint()
        ..color = withA(glow, 0.30 + 0.32 * beat)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );
    // Tonearm.
    final pivot = Offset(center.dx + w * 0.32, center.dy - h * 0.24);
    final needle = Offset(platterC.dx + platterR * 0.40, platterC.dy - platterR * 0.18);
    canvas.drawLine(
      pivot,
      needle,
      Paint()
        ..color = const Color(0xFFD7D6E6)
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(pivot, 3.0, Paint()..color = const Color(0xFF8F8BA8));
    final label = textPainterFor('DECK ${side < 0 ? 'B' : 'A'}', size: math.max(6.0, h * 0.11), weight: FontWeight.w700, color: withA(Colors.white, 0.55), fontFamily: fontFamily, letterSpacing: 1.0);
    label.paint(canvas, Offset(center.dx + w * 0.16, center.dy + h * 0.24));
    label.dispose();
  }

  void _drawMixer(Canvas canvas, Offset center, double w, double h, double beat, double hit, Color hot, Color cyan,
      Color violet) {
    final rect = Rect.fromCenter(center: center, width: w, height: h);
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(h * 0.14));
    canvas.drawRRect(rrect, Paint()..color = const Color(0xFF151120));
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = withA(violet, 0.50)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    // Pads.
    final pads = 4;
    for (var i = 0; i < pads; i++) {
      final x = rect.left + rect.width * (0.16 + i * 0.23);
      final y = rect.top + rect.height * 0.28;
      final col = i.isEven ? hot : cyan;
      final lit = (math.sin(_t * 5 + i * 1.7) * 0.5 + 0.5) > 0.42 ? 0.85 : 0.35;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(x, y), width: rect.width * 0.15, height: rect.height * 0.22),
          Radius.circular(2),
        ),
        Paint()..color = withA(col, lit * (0.65 + 0.35 * hit)),
      );
    }
    // Crossfader and knobs.
    final trackY = rect.top + rect.height * 0.68;
    canvas.drawLine(
      Offset(rect.left + rect.width * 0.16, trackY),
      Offset(rect.right - rect.width * 0.16, trackY),
      Paint()
        ..color = withA(Colors.white, 0.35)
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );
    final fx = rect.left + rect.width * (0.5 + 0.18 * math.sin(_t * 1.3));
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(fx, trackY), width: rect.width * 0.12, height: rect.height * 0.16), Radius.circular(2)),
      Paint()..color = const Color(0xFFE6E2F5),
    );
    for (var i = 0; i < 2; i++) {
      final kx = rect.left + rect.width * (i == 0 ? 0.30 : 0.70);
      final ky = rect.top + rect.height * 0.66;
      canvas.drawCircle(Offset(kx, ky), rect.height * 0.09, Paint()..color = withA(cyan, 0.68 + 0.25 * beat));
    }
  }

  void _drawArms(Canvas canvas, double cx, double headY, double headR, double deskTop, double w, double h,
      double dropLift, double beat, int move, double groove, double motion, Color hot, Color violet, Color cyan) {
    final shoulderY = headY + headR * 1.8;
    for (final side in [-1.0, 1.0]) {
      final shoulder = Offset(cx + side * headR * 2.2, shoulderY);
      final deckHand = Offset(cx + side * w * 0.27, deskTop - h * 0.03);
      final pumpHand = Offset(
        cx + side * (headR * 3.6 + 8 * math.sin(beat * 2 + side)),
        headY - headR * (1.25 + 1.15 * dropLift) - 10 * beat,
      );
      final raised = dropLift.clamp(0.0, 1.0) * (side > 0 ? 1.0 : 0.82) + (move == 1 ? 0.35 * beat : 0.0);
      final hand = Offset.lerp(deckHand, pumpHand, raised.clamp(0.0, 1.0))!;
      final elbow = Offset(
        (shoulder.dx + hand.dx) / 2 + side * headR * (0.9 + 0.5 * raised),
        (shoulder.dy + hand.dy) / 2 + headR * (0.75 - 0.55 * raised),
      );
      final sleeve = Paint()
        ..color = const Color(0xFF1B1530)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(6.0, headR * 0.58)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final arm = Path()
        ..moveTo(shoulder.dx, shoulder.dy)
        ..lineTo(elbow.dx, elbow.dy)
        ..lineTo(hand.dx, hand.dy);
      canvas.drawPath(arm, sleeve);
      canvas.drawPath(
        arm,
        Paint()
          ..color = withA(side < 0 ? cyan : hot, 0.25 + 0.25 * dropLift)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawCircle(hand, math.max(4.0, headR * 0.38), Paint()..color = const Color(0xFFD89A73));
      // Headphone cable flick.
      if (raised > 0.4) {
        canvas.drawLine(
          Offset(hand.dx, hand.dy + 2),
          Offset(hand.dx + side * 4, hand.dy + headR * 1.2),
          Paint()
            ..color = withA(Colors.white, 0.32)
            ..strokeWidth = 1.1,
        );
      }
    }
  }

  void _drawConfetti(Canvas canvas, Size size, double motion, double quality, Color hot, Color cyan, Color gold, Color violet) {
    final w = size.width;
    final h = size.height;
    final count = (22 * quality).round().clamp(8, 34);
    for (var i = 0; i < count; i++) {
      final speed = 0.022 + 0.05 * hashUnit(i, 1, 2, 77);
      final phase = hashUnit(i, 2, 3, 77);
      final life = (_t * speed * motion + phase) % 1.0;
      final x = w * hashUnit(i, 3, 4, 77) + math.sin(_t * 0.9 + i) * w * 0.04 * motion;
      final y = h * life;
      final col = [hot, cyan, gold, violet][i % 4];
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(_t * (0.8 + hashUnit(i, 5, 6, 77) * 2.0) + i);
      canvas.drawRect(
        Rect.fromCenter(center: Offset.zero, width: math.max(2.4, w * 0.010), height: math.max(1.2, w * 0.0045)),
        Paint()..color = withA(col, 0.72 * (1 - math.pow(life, 5))),
      );
      canvas.restore();
    }
  }

  void _drawScreen(Canvas canvas, Rect rect, double beat, double hit, Color hot, Color violet, Color cyan,
      String? fontFamily, double intensity) {
    final radius = math.max(8.0, rect.height * 0.11);
    // Outer neon glow ring.
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.inflate(math.max(1.5, rect.height * 0.015)), Radius.circular(radius + 2)),
      Paint()
        ..color = withA(violet, 0.50)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, rect.height * 0.018),
    );
    final body = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    canvas.drawRRect(
      body,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            withA(mixColor(const Color(0xFF160D2E), hot, 0.10), 0.94),
            withA(mixColor(const Color(0xFF080614), violet, 0.12), 0.94),
          ],
        ).createShader(rect),
    );
    canvas.drawRRect(
      body,
      Paint()
        ..color = withA(mixColor(hot, cyan, 0.35 + 0.2 * beat), (0.55 + 0.25 * hit) * clamp01(intensity))
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.2, rect.height * 0.022),
    );
    // Faint scanlines.
    final scan = Paint()
      ..color = withA(Colors.white, 0.035)
      ..strokeWidth = 1;
    for (double y = rect.top + 6; y < rect.bottom - 4; y += 5) {
      canvas.drawLine(Offset(rect.left + 8, y), Offset(rect.right - 8, y), scan);
    }
    // Glass reflection.
    final sheen = Path()
      ..moveTo(rect.left + rect.width * 0.05, rect.top)
      ..lineTo(rect.left + rect.width * 0.32, rect.top)
      ..lineTo(rect.left + rect.width * 0.16, rect.bottom)
      ..lineTo(rect.left, rect.bottom)
      ..lineTo(rect.left, rect.top + rect.height * 0.24)
      ..close();
    canvas.drawPath(
      sheen,
      Paint()
        ..shader = LinearGradient(
          colors: [withA(Colors.white, 0.10), Colors.transparent],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(rect),
    );

    // ON AIR tiny label and equalizer at the top-left of the screen.
    final label = textPainterFor('ON AIR', size: math.max(7.0, rect.height * 0.085), weight: FontWeight.w800, color: withA(const Color(0xFFFF6B8B), 0.92), letterSpacing: 1.6);
    label.paint(canvas, Offset(rect.left + rect.width * 0.045, rect.top + rect.height * 0.065));
    label.dispose();
    final eqBase = rect.top + rect.height * 0.15;
    for (var i = 0; i < 5; i++) {
      final bh = rect.height * (0.025 + 0.045 * ((math.sin(_t * (4.2 + i * 0.7) + i) * 0.5 + 0.5) * (0.5 + 0.5 * beat)));
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(rect.right - rect.width * (0.055 + i * 0.028), eqBase - bh, rect.width * 0.013, bh),
          const Radius.circular(1),
        ),
        Paint()..color = withA(cyan, 0.75),
      );
    }

    // Lyrics.
    final lines = wrapLyrics(
      args.lyrics,
      fontSize: math.max(13.0, math.min(rect.width * 0.105, rect.height * 0.23) * (args.preview ? 1.0 : args.settings.textScale)),
      maxWidth: rect.width * 0.86,
      fontFamily: fontFamily,
      weight: FontWeight.w800,
    );
    if (lines.isEmpty) return;
    var current = -1;
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].start - 0.30 <= _t) {
        current = i;
      } else {
        break;
      }
    }
    if (current < 0) {
      // Before the first line: show the first line dimly.
      final first = lines.first;
      final fs = math.max(12.0, math.min(rect.width * 0.10, rect.height * 0.21));
      paintWrappedLine(
        canvas,
        first,
        centerX: rect.center.dx,
        centerY: rect.center.dy + rect.height * 0.03,
        fontSize: fs,
        lineHeight: fs * 1.18,
        lit: const Color(0xFFD8CCFF),
        unlit: withA(const Color(0xFFBDAEE6), 0.34),
        accent: hot,
        time: _t,
        opacity: 0.55,
        fontFamily: fontFamily,
        weight: FontWeight.w800,
        glow: false,
        shadowY: 0,
      );
      return;
    }
    final cur = lines[current];
    final next = current + 1 < lines.length ? lines[current + 1] : null;
    final enter = smoothstep(cur.start - 0.30, cur.start - 0.04, _t);
    final exit = smoothstep(cur.end - 0.10, cur.end + 0.28, _t);
    final switchAt = next == null ? double.infinity : math.min(cur.end - 0.08, next.start - 0.22);
    final leave = next == null ? 0.0 : smoothstep(switchAt, switchAt + 0.34, _t);
    final baseFs = math.max(13.0, math.min(rect.width * 0.105, rect.height * 0.23) * (args.preview ? 1.0 : args.settings.textScale));
    final cy = rect.center.dy + rect.height * 0.035;
    if (current > 0) {
      final prev = lines[current - 1];
      if (_t < prev.end + 0.45) {
        final prevLeave = smoothstep(cur.start - 0.24, cur.start + 0.26, _t);
        if (prevLeave < 0.995) {
          paintWrappedLine(
            canvas,
            prev,
            centerX: rect.center.dx,
            centerY: cy - easeInOutCubic(prevLeave) * baseFs * 1.10,
            fontSize: baseFs,
            lineHeight: baseFs * 1.18,
            lit: withA(const Color(0xFFF6EEFF), 0.90),
            unlit: withA(const Color(0xFFBDAEE6), 0.48),
            accent: hot,
            time: _t,
            opacity: (1 - prevLeave) * 0.55,
            fontFamily: fontFamily,
            weight: FontWeight.w800,
            glow: false,
          );
        }
      }
    }
    final alpha = enter * (1 - exit) * (next == null ? 1.0 : (1 - leave));
    if (alpha > 0.01) {
      final rise = (1 - easeOutCubic(enter)) * baseFs * 0.55 - exit * baseFs * 0.65 - leave * baseFs * 0.42;
      paintWrappedLine(
        canvas,
        cur,
        centerX: rect.center.dx,
        centerY: cy + rise,
        fontSize: baseFs,
        lineHeight: baseFs * 1.18,
        lit: withA(const Color(0xFFFBF5FF), 1.0),
        unlit: withA(const Color(0xFFCBBEFA), 0.56),
        accent: mixColor(hot, cyan, 0.35),
        time: _t,
        opacity: alpha,
        fontFamily: fontFamily,
        weight: FontWeight.w800,
        glow: true,
        shadowY: 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DJBoothPainter oldDelegate) =>
      oldDelegate.args.time != args.time ||
      oldDelegate.args.lineIndex != args.lineIndex ||
      oldDelegate.args.canvas != args.canvas;
}

/// The crowd for one canvas and palette: people laid out row by row (back to front) plus the
/// album-matched row colours and tints, built once and reused every frame.
class _Crowd {
  const _Crowd({required this.people, required this.rows, required this.tints, required this.light, required this.rowHeights});
  final List<_CrowdPerson> people;
  final List<Color> rows;
  final List<Color> tints;
  final Color light;
  final List<double> rowHeights;
}

final Map<String, _Crowd> _crowdCache = <String, _Crowd>{};

Color _rgb(double r, double g, double b) => Color.from(alpha: 1, red: r, green: g, blue: b);

/// Hue rotated / saturation raised like the Swift `RGBA.hueShifted` and `RGBA.saturated`.
Color _hsvAdjust(Color c, {double turns = 0, double? minS, double? value}) {
  final hsv = HSVColor.fromColor(c);
  final h = (hsv.hue / 360 + turns) % 1.0;
  final s = minS == null ? hsv.saturation : math.max(hsv.saturation, minS);
  final v = value ?? (minS == null ? hsv.value : math.max(hsv.value, 0.6));
  return HSVColor.fromAHSV(1, (h < 0 ? h + 1 : h) * 360, s.clamp(0.0, 1.0), v.clamp(0.0, 1.0)).toColor();
}

_Crowd _crowdFor(EffectStageArgs args, double w, double h) {
  final c = args.colors;
  final bg = args.albumBackground;
  final key = '${w.toStringAsFixed(1)}x${h.toStringAsFixed(1)}|${args.preview}|${c.highlight.argb}|${c.secondary.argb}|'
      '${bg?.shadow.argb}|${bg?.surface.argb}|${bg?.light.argb}';
  final hit = _crowdCache[key];
  if (hit != null) return hit;

  // Palette (macOS BoothPalette): the crowd is directly album-matched. Shadow and surface form
  // the dark silhouette; highlight, secondary and the album light carry the shirt tones and rims.
  Color op(Color x) => x.withValues(alpha: 1);
  final hi = op(c.highlight.color);
  final second = op(c.secondary.color);
  final shadow = bg != null ? op(bg.shadow.color) : _rgb(0.04, 0.025, 0.08);
  final surface = bg != null ? op(bg.surface.color) : _rgb(0.07, 0.05, 0.11);
  final albumLight = bg != null ? op(bg.light.color) : _rgb(0.55, 0.50, 0.62);
  final hiHsv = HSVColor.fromColor(hi);
  final hot = hiHsv.saturation < 0.18 ? _rgb(1.0, 0.20, 0.62) : _hsvAdjust(hi, minS: 0.66, value: 1);
  final cyan = mixColor(_hsvAdjust(_hsvAdjust(hi, turns: 0.42), minS: 0.66, value: 1), _hsvAdjust(second, minS: 0.45, value: 1), 0.36);
  final bgBottom = mixColor(mixColor(mixColor(shadow, surface, 0.35), hot, 0.13), cyan, 0.05);
  final crowdFar = mixColor(mixColor(mixColor(mixColor(shadow, surface, 0.30), albumLight, 0.22), hi, 0.32), second, 0.14);
  final crowdMid = mixColor(mixColor(mixColor(mixColor(shadow, surface, 0.42), hi, 0.24), second, 0.22), albumLight, 0.10);
  final crowdNear = mixColor(mixColor(mixColor(shadow, _rgb(0.012, 0.010, 0.020), 0.30), hi, 0.14), second, 0.14);
  final crowdDeep = mixColor(mixColor(shadow, _rgb(0.010, 0.008, 0.015), 0.45), hi, 0.08);
  final crowdSecond = mixColor(second, albumLight, 0.12);
  final crowdLight = mixColor(mixColor(albumLight, const Color(0xFFFFFFFF), 0.20), hi, 0.10);
  // Silhouettes sit well below the stage light: album-tinted but dark, a little hazier at the
  // back, so the floor reads as people in a club instead of a bright wall of figures.
  final night = mixColor(bgBottom, _rgb(0.012, 0.010, 0.022), 0.5);
  final rows = [
    mixColor(crowdFar, night, 0.68),
    mixColor(mixColor(crowdFar, crowdMid, 0.6), night, 0.74),
    mixColor(mixColor(crowdMid, crowdNear, 0.4), night, 0.79),
    mixColor(crowdNear, night, 0.83),
    mixColor(mixColor(crowdNear, crowdDeep, 0.48), night, 0.87),
  ];
  final tints = [
    hi,
    crowdSecond,
    crowdLight,
    mixColor(hi, crowdSecond, 0.45),
    mixColor(crowdSecond, crowdLight, 0.35),
    mixColor(hi, crowdLight, 0.35),
  ];

  // Five depth rows between the booth screen and the desk. Sparse enough that the floor reads as
  // people rather than a wall, and laid out row by row (back to front) so a frame batches each
  // row into a few fills. About a third of the floor really jumps; the rest nod and sway.
  const seed = 1337;
  final density = args.preview ? 0.55 : 0.74;
  const divisors = [44.0, 50.0, 57.0, 64.0, 72.0];
  // Feet / torso line of each row on the phone layout, and the figure heights.
  const baseRows = [0.48, 0.54, 0.60, 0.67, 0.75];
  const heightRows = [0.215, 0.235, 0.255, 0.275, 0.295];
  const previewCap = 80;
  final scale = math.max(math.min(w / 1512, h / 560), 0.7);
  final people = <_CrowdPerson>[];
  final rowHeights = <double>[];
  for (var row = 0; row < baseRows.length; row++) {
    rowHeights.add(h * heightRows[row]);
    final divisor = math.max(20.0, divisors[row] * scale);
    final n = math.max(7, (w / divisor * density).floor());
    for (var i = 0; i < n; i++) {
      if (args.preview && people.length >= previewCap) break;
      double u(int k) => hashUnit(i, row, k, seed);
      final slot = i + (u(1) - 0.5) * 0.76;
      final x = (slot + 0.5) / n * w;
      final height = h * heightRows[row] * (0.93 + 0.14 * u(5));
      final feet = h * baseRows[row] + (u(6) - 0.5) * h * 0.028;
      final jumper = u(9) < 0.34;
      final raises = u(10) < 0.30;
      people.add(_CrowdPerson(
        x: x,
        top: feet - height * 0.865,
        height: height,
        width: height * (0.42 + 0.10 * u(7)),
        phase: (u(8) - 0.5) * 0.60,
        amp: height * (jumper ? 0.055 + 0.030 * u(18) : 0.018 + 0.014 * u(18)),
        lean: height * (0.018 + 0.027 * u(15)),
        armPhase: u(12) * 6.283,
        armSway: 0.45 + 0.55 * u(16),
        arms: raises ? (u(11) < 0.45 ? 2 : 1) : 0,
        row: row,
        hat: u(13) < 0.24,
        light: raises && u(17) < 0.30,
        tint: u(14),
      ));
    }
  }
  final crowd = _Crowd(people: people, rows: rows, tints: tints, light: crowdLight, rowHeights: rowHeights);
  _crowdCache[key] = crowd;
  if (_crowdCache.length > 12) _crowdCache.remove(_crowdCache.keys.first);
  return crowd;
}

/// Crowd for tests: (people, rows, raised-arm share).
@visibleForTesting
({int people, int rows, double raised}) debugDJCrowd(EffectStageArgs args) {
  final c = _crowdFor(args, args.canvas.width, args.canvas.height);
  final raised = c.people.isEmpty ? 0.0 : c.people.where((p) => p.arms > 0).length / c.people.length;
  return (people: c.people.length, rows: c.people.map((p) => p.row).toSet().length, raised: raised);
}

class _CrowdPerson {
  const _CrowdPerson({
    required this.x,
    required this.top,
    required this.height,
    required this.width,
    required this.phase,
    required this.amp,
    required this.lean,
    required this.arms,
    required this.armPhase,
    required this.armSway,
    required this.row,
    required this.hat,
    required this.light,
    required this.tint,
  });

  final double x;
  final double top; // top of the head at rest
  final double height;
  final double width;
  final double phase;
  final double amp;
  final double lean;
  final int arms;
  final double armPhase;
  final double armSway;
  final int row;
  final bool hat;
  final bool light;
  final double tint;
}
