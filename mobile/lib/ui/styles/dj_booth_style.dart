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

    // Crowd: five dense rows behind the desk, plus a larger foreground row after the booth.
    final crowd = _crowdFor(w, h, quality, args.preview);
    _drawCrowd(canvas, crowd, size, beatPhase, hit, energy, motion, 0.0);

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

    // Foreground crowd jumps in front of the desk.
    _drawCrowd(canvas, crowd, size, beatPhase, hit, energy, motion, 1.0);

    // Lens confetti.
    _drawConfetti(canvas, size, motion, quality, hot, cyan, gold, violet);

    // Booth screen last so the lyrics sit on top of the club, under a light glass sheen.
    _drawScreen(canvas, screenRect, beat, hit, hot, violet, cyan, fontFamily, intensity);
  }

  List<_CrowdPerson> _crowdFor(double w, double h, double quality, bool preview) =>
      _crowdFromCache(w, h, quality, preview);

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

  void _drawCrowd(Canvas canvas, List<_CrowdPerson> people, Size size, double beatPhase, double hit,
      double energy, double motion, double foreground) {
    final c = args.colors;
    final bg = args.albumBackground;
    final crowdPalette = _crowdPaletteFor(
      bg?.shadow.color ?? const Color(0xFF0A0714),
      bg?.surface.color ?? const Color(0xFF17102E),
      bg?.light.color ?? const Color(0xFF9B8CAC),
      c.highlight.color,
      c.secondary.color,
    );
    final rows = crowdPalette.rows;
    final tints = crowdPalette.tints;
    final crowdLight = crowdPalette.light;
    final drive = math.min(energy, 1.35);
    // Beat-gated club bounce: relaxed groove between beats, crisp upward punch on the beat & hits.
    final beatTransient = math.max(
      hit * 0.92,
      math.pow(math.max(0.0, math.sin(beatPhase - 0.35)), 5.0).toDouble(),
    );
    final crowdBounce = (0.14 + 0.92 * beatTransient) * (0.65 + 0.55 * math.min(1.0, drive));
    for (final p in people) {
      // Rows 0..4 fill the floor behind the booth; row 5 is the foreground silhouette row.
      final isFront = p.row >= 5;
      if ((foreground > 0.5) != isFront) continue;
      final personalBeat = math.pow(math.max(0.0, math.sin(beatPhase + p.phase * 0.65 - 0.30)), 5.0).toDouble();
      final grooveNod = 0.5 + 0.5 * math.sin(beatPhase * 0.5 + p.phase * 1.4);
      final jump = motion *
          (grooveNod * 0.12 + personalBeat * 0.88 * (0.45 + 0.75 * math.max(hit, beatTransient))) *
          p.amp *
          crowdBounce;
      final sway = motion * math.sin(beatPhase * 0.5 + p.phase * 1.4) * p.lean * (0.42 + 0.52 * math.min(1.0, drive));
      final sideStep = motion * math.sin(beatPhase * 0.5 + p.phase * 1.9) * p.width * 0.045 * math.min(drive, 1.0);
      final x = p.x + sway + sideStep;
      final baseY = p.baseY;
      final headY = baseY - p.height * 0.72 - jump;
      final bodyW = p.width * (1.0 + 0.05 * hit + 0.035 * drive);
      final row = p.row.clamp(0, rows.length - 1).toInt();
      final rowK = 0.50 + 0.50 * row / math.max(1, rows.length - 1);
      final tintCol = tints[((p.tint * (tints.length - 1)).round() + row) % tints.length];
      final rimColor = mixColor(tintCol, crowdLight, 0.28);
      final tintMix = (0.34 + 0.26 * (1 - p.tint)) * (0.60 + 0.40 * rowK);
      final dark = mixColor(
        mixColor(rows[row], tintCol, tintMix),
        crowdLight,
        0.05 * drive + 0.10 * hit * rowK,
      );
      final rim = withA(rimColor, (0.18 + 0.42 * hit + 0.28 * drive) * rowK);
      final armColor = mixColor(dark, rimColor, 0.16 + 0.26 * hit * rowK + 0.10 * drive);
      // Raised arms pocket smoothly between beats and stab higher on actual beats & drops.
      if (p.arms > 0) {
        for (var arm = 0; arm < p.arms; arm++) {
          final side = p.arms == 2 ? (arm == 0 ? -1.0 : 1.0) : (p.armPhase > 3.14 ? 1.0 : -1.0);
          final shoulder = Offset(x + side * bodyW * 0.43, headY + p.height * 0.19);
          final pump = 0.22 * grooveNod + 0.78 * personalBeat;
          final reach = p.height *
              ((0.14 + 0.38 * pump * (0.45 + 0.90 * math.max(beatTransient, hit))) * (0.72 + 0.28 * motion) +
                  (p.arms == 2 ? 0.04 : 0));
          final wave = math.sin(beatPhase * 0.5 + p.armPhase + arm * 1.2) *
              p.width *
              0.14 *
              p.armSway *
              motion *
              (0.55 + 0.45 * drive);
          final hand = Offset(x + side * bodyW * 0.68 + wave, headY - reach - (p.light ? p.height * 0.05 : 0) - jump * 0.14);
          canvas.drawLine(
            shoulder,
            hand,
            Paint()
              ..color = armColor
              ..strokeWidth = math.max(2.6, p.height * 0.074)
              ..strokeCap = StrokeCap.round,
          );
          canvas.drawCircle(hand, math.max(2.0, p.height * 0.052), Paint()..color = armColor);
          if (p.light) {
            final flare = (0.66 + 0.34 * pump) * (0.78 + 0.72 * drive);
            final glowCol = mixColor(tintCol, crowdLight, 0.40);
            canvas.drawCircle(
              hand,
              math.max(6.0, p.height * 0.16 * (0.65 + 0.60 * pump + 0.30 * drive)),
              Paint()
                ..blendMode = BlendMode.plus
                ..color = withA(glowCol, 0.32 * flare),
            );
            canvas.drawCircle(hand, math.max(2.0, p.height * 0.062), Paint()..color = withA(const Color(0xFFFFFBEF), 0.96));
            canvas.drawCircle(hand, math.max(1.0, p.height * 0.028), Paint()..color = withA(mixColor(tintCol, Colors.white, 0.50), 0.95));
          }
        }
      } else {
        // Swaying elbows at the sides, pumping with the beat.
        final wave = math.sin(beatPhase + p.armPhase) * p.height * 0.085 * motion * (0.85 + 0.55 * drive);
        for (final side in [-1.0, 1.0]) {
          final shoulder = Offset(x + side * bodyW * 0.38, headY + p.height * 0.20);
          final hand = Offset(x + side * (bodyW * (0.56 + 0.18 * hit + 0.06 * drive)) + wave, headY + p.height * (0.26 + 0.07 * math.sin(beatPhase + p.armPhase + side)));
          canvas.drawLine(
            shoulder,
            hand,
            Paint()
              ..color = armColor
              ..strokeWidth = math.max(2.4, p.height * 0.072)
              ..strokeCap = StrokeCap.round,
          );
        }
      }
      // Torso silhouette, wider and leaning with the jump.
      final torso = Path()
        ..moveTo(x - bodyW * 0.46, baseY)
        ..quadraticBezierTo(x - bodyW * 0.50, headY + p.height * 0.26, x - bodyW * 0.30, headY + p.height * 0.17)
        ..quadraticBezierTo(x, headY + p.height * 0.06, x + bodyW * 0.30, headY + p.height * 0.17)
        ..quadraticBezierTo(x + bodyW * 0.50, headY + p.height * 0.26, x + bodyW * 0.46, baseY)
        ..close();
      canvas.drawPath(torso, Paint()..color = dark);
      canvas.drawPath(
        torso,
        Paint()
          ..color = rim
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.2, p.height * 0.020),
      );
      // Head and optional hat.
      final headR = p.height * 0.145;
      final headCenter = Offset(x + math.sin(beatPhase * 0.5 + p.phase) * headR * 0.10, headY);
      canvas.drawCircle(headCenter, headR, Paint()..color = dark);
      canvas.drawArc(
        Rect.fromCircle(center: headCenter, radius: headR),
        -math.pi * 0.95,
        math.pi * 0.9,
        false,
        Paint()
          ..color = rim
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.2, headR * 0.20),
      );
      if (p.hat) {
        canvas.drawOval(
          Rect.fromCenter(center: Offset(headCenter.dx, headY - headR * 0.55), width: headR * 2.4, height: headR * 0.55),
          Paint()..color = dark,
        );
      }
      // Small bouncing phone lights for the row behind the booth.
      if (p.light && p.arms == 0) {
        final glow = Offset(x + bodyW * 0.38, headY - p.height * (0.04 + 0.06 * personalBeat));
        final flare = (0.66 + 0.34 * grooveNod) * (0.78 + 0.72 * drive);
        canvas.drawCircle(glow, math.max(2.2, headR * 0.38), Paint()..color = withA(const Color(0xFFFFFBEF), 0.95));
        canvas.drawCircle(
          glow,
          math.max(5.0, headR * 1.5),
          Paint()
            ..blendMode = BlendMode.plus
            ..color = withA(mixColor(tintCol, crowdLight, 0.40), 0.24 * flare),
        );
      }
    }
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

class _CrowdPalette {
  const _CrowdPalette({required this.rows, required this.tints, required this.light});
  final List<Color> rows;
  final List<Color> tints;
  final Color light;
}

// Album-matched crowd palette cache: computed once per color-match/album background, so the
// per-frame crowd draw does no color mixing or list allocation for the six depth rows.
final Map<int, _CrowdPalette> _crowdPaletteCache = <int, _CrowdPalette>{};

_CrowdPalette _crowdPaletteFor(Color shadow, Color surface, Color albumLight, Color accent, Color second) {
  final key = Object.hash(shadow, surface, albumLight, accent, second);
  final hit = _crowdPaletteCache[key];
  if (hit != null) return hit;
  final deep = mixColor(mixColor(shadow, const Color(0xFF0D0818), 0.35), accent, 0.10);
  // Six album-matched depth rows. Shadow and surface keep the silhouettes dark; highlight,
  // secondary and the album light carry the shirt tones and rims, so the crowd changes with
  // the album or manual color match instead of staying fixed magenta/cyan.
  final rows = [
    mixColor(mixColor(shadow, surface, 0.30), mixColor(mixColor(albumLight, accent, 0.50), second, 0.25), 0.46),
    mixColor(mixColor(shadow, surface, 0.38), mixColor(accent, second, 0.35), 0.42),
    mixColor(mixColor(shadow, surface, 0.42), mixColor(mixColor(accent, second, 0.40), albumLight, 0.18), 0.42),
    mixColor(mixColor(shadow, surface, 0.26), mixColor(accent, second, 0.45), 0.38),
    mixColor(mixColor(shadow, second, 0.32), accent, 0.18),
    mixColor(deep, mixColor(accent, second, 0.40), 0.20),
  ];
  final tints = [
    accent,
    second,
    mixColor(albumLight, const Color(0xFFFFFFFF), 0.18),
    mixColor(accent, second, 0.45),
    mixColor(second, albumLight, 0.35),
    mixColor(accent, albumLight, 0.38),
  ];
  final palette = _CrowdPalette(
    rows: rows,
    tints: tints,
    light: mixColor(albumLight, const Color(0xFFFFFFFF), 0.22),
  );
  _crowdPaletteCache[key] = palette;
  if (_crowdPaletteCache.length > 16) _crowdPaletteCache.remove(_crowdPaletteCache.keys.first);
  return palette;
}

// Precomputed crowd layout cache. Repaint frames reuse the same immutable pose list so a dense
// six-row crowd costs no heap allocation per frame.
final Map<String, List<_CrowdPerson>> _crowdCache = <String, List<_CrowdPerson>>{};

List<_CrowdPerson> _crowdFromCache(double w, double h, double quality, bool preview) {
  final key = '${w.toStringAsFixed(1)}x${h.toStringAsFixed(1)}|${quality.toStringAsFixed(2)}|${preview ? 1 : 0}';
  final hit = _crowdCache[key];
  if (hit != null) return hit;
  final built = _buildCrowdList(w, h, quality, preview);
  _crowdCache[key] = built;
  if (_crowdCache.length > 12) _crowdCache.remove(_crowdCache.keys.first);
  return built;
}

List<_CrowdPerson> _buildCrowdList(double w, double h, double quality, bool preview) {
  const seed = 1337;
  final rows = <_CrowdPerson>[];
  const divis = [36.0, 41.0, 47.0, 53.0, 60.0, 67.0];
  const baseRows = [0.48, 0.54, 0.60, 0.67, 0.75, 0.86];
  const heightRows = [0.215, 0.235, 0.255, 0.275, 0.295, 0.315];
  const previewCap = 114;
  for (var row = 0; row < 6; row++) {
    final divisor = math.max(20.0, divis[row] * math.max(math.min(w / 1512, h / 560), 0.55));
    final n = math.max(5, (w / divisor * quality * 0.95).round());
    for (var i = 0; i < n; i++) {
      if (preview && rows.length >= previewCap) break;
      final slot = i + (hashUnit(row * 31 + i, 1, 2, seed) - 0.5) * 0.84;
      final x = (slot + 0.5) / n * w;
      final ph = hashUnit(i, row, 5, seed);
      final height = h * heightRows[row] * (0.92 + 0.16 * ph);
      final baseY = h * baseRows[row] + (hashUnit(i, row, 6, seed) - 0.5) * h * 0.032;
      rows.add(_CrowdPerson(
        x: x,
        baseY: baseY,
        height: height,
        width: height * (0.42 + 0.10 * hashUnit(i, row, 7, seed)),
        phase: (hashUnit(i, row, 8, seed) - 0.5) * 0.68,
        amp: height * (0.14 + 0.11 * hashUnit(i, row, 9, seed)),
        lean: height * (0.04 + 0.075 * hashUnit(i, row, 15, seed)),
        arms: hashUnit(i, row, 10, seed) < 0.86 ? (hashUnit(i, row, 11, seed) < 0.66 ? 2 : 1) : 0,
        armPhase: hashUnit(i, row, 12, seed) * math.pi * 2,
        armSway: 0.55 + 0.80 * hashUnit(i, row, 16, seed),
        row: row,
        hat: hashUnit(i, row, 13, seed) < 0.28,
        light: hashUnit(i, row, 17, seed) < 0.24,
        tint: hashUnit(i, row, 14, seed),
      ));
    }
  }
  return rows;
}

class _CrowdPerson {
  const _CrowdPerson({
    required this.x,
    required this.baseY,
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
  final double baseY;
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
