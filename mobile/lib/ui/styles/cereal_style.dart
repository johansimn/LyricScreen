import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/album_colors.dart';
import '../color_utils.dart';
import 'effect_stage.dart';
import 'style_paint_utils.dart';

/// Cereal: a curved ceramic breakfast bowl brimming with swirling creamy milk and bobbing cereal
/// rings, honey flakes, and marshmallows. Words and phrases float buoyantly UP out of the milk,
/// parting the surface into concentric ripples, cream splashes, and dripping milk glaze before
/// being swept away by a silver spoon.
///
/// Cross-platform Flutter twin of macOS `CerealStyle`.
class CerealStage extends StatelessWidget {
  const CerealStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) {
    final layout = _cerealLayoutFor(args);
    return SizedBox(
      width: args.canvas.width,
      height: args.canvas.height,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _CerealPainter(args: args, layout: layout),
        ),
      ),
    );
  }
}

class _FloatingBit {
  const _FloatingBit({
    required this.x,
    required this.depth,
    required this.r,
    required this.kind,
    required this.phase,
    required this.speed,
    required this.rot,
    required this.colorSlot,
  });

  final double x, depth, r, phase, speed, rot;
  final int kind, colorSlot;
}

class _MilkSwirl {
  const _MilkSwirl({
    required this.x,
    required this.depth,
    required this.rx,
    required this.phase,
    required this.speed,
  });

  final double x, depth, rx, phase, speed;
}

class _CerealLine {
  const _CerealLine({
    required this.index,
    required this.start,
    required this.end,
    required this.enter,
    required this.exit,
    required this.words,
    required this.rows,
  });

  final int index;
  final double start, end, enter, exit;
  final List<WrappedLyricWord> words;
  final int rows;
}

class _CerealLayout {
  const _CerealLayout({
    required this.lines,
    required this.pieces,
    required this.swirls,
    required this.unit,
    required this.fontSize,
    required this.width,
    required this.height,
    required this.seed,
  });

  final List<_CerealLine> lines;
  final List<_FloatingBit> pieces;
  final List<_MilkSwirl> swirls;
  final double unit, fontSize, width, height;
  final int seed;
}

class _CerealKey {
  const _CerealKey({
    required this.lyricsId,
    required this.lineCount,
    required this.firstText,
    required this.width,
    required this.height,
    required this.textScale,
    required this.preview,
    required this.fontName,
  });

  final int lyricsId, lineCount;
  final String firstText, fontName;
  final double width, height, textScale;
  final bool preview;

  @override
  bool operator ==(Object other) =>
      other is _CerealKey &&
      other.lyricsId == lyricsId &&
      other.lineCount == lineCount &&
      other.firstText == firstText &&
      other.fontName == fontName &&
      other.width == width &&
      other.height == height &&
      other.textScale == textScale &&
      other.preview == preview;

  @override
  int get hashCode =>
      Object.hash(lyricsId, lineCount, firstText, fontName, width, height, textScale, preview);
}

final Map<_CerealKey, _CerealLayout> _cerealLayoutCache = <_CerealKey, _CerealLayout>{};

const double _cerealEnterLead = 0.54;
const double _cerealExitTail = 0.68;
const double _cerealBpm = 108.0;

_CerealLayout _cerealLayoutFor(EffectStageArgs args) {
  final key = _CerealKey(
    lyricsId: identityHashCode(args.lyrics),
    lineCount: args.lyrics.lines.length,
    firstText: args.lyrics.lines.isEmpty ? '' : args.lyrics.lines.first.text,
    width: args.canvas.width,
    height: args.canvas.height,
    textScale: args.preview ? 1.0 : args.settings.textScale,
    preview: args.preview,
    fontName: args.settings.font.name,
  );
  final hit = _cerealLayoutCache[key];
  if (hit != null) return hit;

  final W = args.canvas.width;
  final H = args.canvas.height;
  final unit = math.max(math.min(W / 1512, H / 560), 0.18);
  final preview = args.preview;
  final reduce = args.settings.reduceMotion;

  final baseFs = preview ? math.min(W * 0.105, H * 0.21) : math.min(W * 0.092, H * 0.19);
  final fontSize = (baseFs * (preview ? 1.0 : args.settings.textScale)).clamp(16.0, 108.0).toDouble();

  final wrapped = wrapLyrics(
    args.lyrics,
    fontSize: fontSize,
    maxWidth: W * (preview ? 0.76 : 0.78),
    fontFamily: args.settings.font.family,
    weight: FontWeight.w900,
    letterSpacing: fontSize * 0.008,
  );

  final lines = <_CerealLine>[];
  for (var i = 0; i < wrapped.length; i++) {
    final wl = wrapped[i];
    if (wl.words.isEmpty) continue;
    final firstStart = wl.words.first.word.start;
    final lastWordEnd = wl.lastWordEnd;
    final enter = math.min(wl.start, firstStart) - _cerealEnterLead;
    final exit = i + 1 < wrapped.length
        ? math.max(wrapped[i + 1].start - 0.20, lastWordEnd + 0.18)
        : math.max(wl.end, lastWordEnd + 0.85);
    lines.add(_CerealLine(
      index: wl.index,
      start: wl.start,
      end: wl.end,
      enter: enter,
      exit: exit,
      words: wl.words,
      rows: wl.rows,
    ));
  }

  final seed = args.lyrics.lines.map((l) => l.text).join('|').hashCode ^ 0xCE9EA1;
  final pieceCount = reduce ? 10 : (preview ? 16 : 26);
  final pieces = <_FloatingBit>[];
  for (var i = 0; i < pieceCount; i++) {
    final ha = hashUnit(i, 11, 23, seed);
    final hb = hashUnit(i, 13, 29, seed);
    final hc = hashUnit(i, 17, 31, seed);
    pieces.add(_FloatingBit(
      x: (i + 0.18 + 0.64 * ha) / pieceCount,
      depth: hb * 0.84 + 0.08,
      r: (8.5 + 8.0 * hc) * math.max(unit, 0.56),
      kind: i % 5 == 0 ? 2 : (i % 3 == 0 ? 1 : 0),
      phase: ha * math.pi * 2,
      speed: 0.65 + 0.70 * hb,
      rot: (hc - 0.5) * 1.3,
      colorSlot: i % 4,
    ));
  }
  pieces.sort((a, b) => a.depth.compareTo(b.depth));

  final swirlCount = reduce ? 3 : 6;
  final swirls = <_MilkSwirl>[];
  for (var i = 0; i < swirlCount; i++) {
    final ha = hashUnit(i, 41, 43, seed);
    final hb = hashUnit(i, 47, 53, seed);
    swirls.add(_MilkSwirl(
      x: 0.10 + 0.80 * ha,
      depth: 0.18 + 0.70 * hb,
      rx: (36 + 58 * hb) * math.max(unit, 0.58),
      phase: ha * math.pi * 2,
      speed: 0.35 + 0.40 * hb,
    ));
  }

  final out = _CerealLayout(
    lines: lines,
    pieces: pieces,
    swirls: swirls,
    unit: unit,
    fontSize: fontSize,
    width: W,
    height: H,
    seed: seed,
  );
  if (_cerealLayoutCache.length >= 6) _cerealLayoutCache.remove(_cerealLayoutCache.keys.first);
  _cerealLayoutCache[key] = out;
  return out;
}

class _CerealPalette {
  _CerealPalette(LyricColors c, AlbumBackground? bg) {
    final h = c.highlight.color.withValues(alpha: 1.0);
    final sec = c.secondary.color.withValues(alpha: 1.0);
    final sh = (bg?.shadow.color ?? const Color(0xFF140D0A)).withValues(alpha: 1.0);
    final su = (bg?.surface.color ?? const Color(0xFF2A1A14)).withValues(alpha: 1.0);

    bgTop = mixColor(sh, const Color(0xFF140D0A), 0.56);
    bgBottom = mixColor(su, const Color(0xFF2A1C16), 0.52);
    sunGlow = mixColor(const Color(0xFFFFE0A8), h, 0.22);

    milkFoam = const Color(0xFFFFFEFA);
    milkTop = mixColor(const Color(0xFFFCF7EE), h, 0.025);
    milkMid = mixColor(const Color(0xFFF3ECE0), su, 0.045);
    milkDeep = mixColor(const Color(0xFFD6C9BD), sh, 0.10);
    creamShadow = mixColor(const Color(0xFFAE9F90), sh, 0.16);

    bowlRim = const Color(0xFFF7F2EA);
    final sat = HSVColor.fromColor(h).withSaturation(math.max(HSVColor.fromColor(h).saturation, 0.62)).withValue(0.92).toColor();
    bowlBand = mixColor(sat, const Color(0xFFEB7A47), 0.28);
    bowlInside = const Color(0xFFE0D6CB);

    oatLight = mixColor(const Color(0xFFFACF7A), h, 0.10);
    oatMid = mixColor(const Color(0xFFDB9438), h, 0.08);
    oatDark = const Color(0xFF754214);
    icing = const Color(0xFFFEFBF6);
    icingLit = mixColor(mixColor(icing, h, 0.48), const Color(0xFFFFF7D6), 0.25);

    sprinkleA = HSVColor.fromColor(h).withSaturation(0.75).withValue(1.0).toColor();
    sprinkleB = HSVColor.fromColor(sec).withSaturation(0.70).withValue(0.98).toColor();
    sprinkleC = mixColor(const Color(0xFFFF85B3), HSVColor.fromColor(h).withHue((HSVColor.fromColor(h).hue + 240) % 360).toColor(), 0.28);
  }

  late final Color bgTop, bgBottom, sunGlow;
  late final Color milkFoam, milkTop, milkMid, milkDeep, creamShadow;
  late final Color bowlRim, bowlBand, bowlInside;
  late final Color oatLight, oatMid, oatDark, icing, icingLit, sprinkleA, sprinkleB, sprinkleC;

  Color marshmallow(int slot) => switch (slot % 4) {
        0 => mixColor(sprinkleA, milkFoam, 0.36),
        1 => mixColor(sprinkleB, milkFoam, 0.40),
        2 => mixColor(sprinkleC, milkFoam, 0.38),
        _ => const Color(0xFFFFF0AD),
      };
}

class _SurfaceBreakthrough {
  const _SurfaceBreakthrough({
    required this.x,
    required this.width,
    required this.milkY,
    required this.progress,
    required this.splash,
    required this.alpha,
    required this.seedTag,
  });

  final double x, width, milkY, progress, splash, alpha;
  final int seedTag;
}

class _CerealPainter extends CustomPainter {
  const _CerealPainter({required this.args, required this.layout});

  final EffectStageArgs args;
  final _CerealLayout layout;

  double get _t => args.time;

  static double _spring(double age, {double response = 0.46, double damping = 0.64}) {
    if (age <= 0) return 0;
    final w0 = 2 * math.pi / response;
    final wd = w0 * math.sqrt(math.max(1 - damping * damping, 1e-6));
    return 1 - math.exp(-damping * w0 * age) * (math.cos(wd * age) + damping * w0 / wd * math.sin(wd * age));
  }

  double _milkYAt(double xN, double H, double frac, double ampScale, double speed, double phase,
      double t, double hit, double drive, bool reduce) {
    final base = H * frac;
    final amp = H * ampScale * (0.65 + 0.45 * drive + 0.40 * hit) * (reduce ? 0.3 : 1);
    return H -
        base -
        math.sin(xN * 6.8 + t * speed + phase) * amp -
        math.cos(xN * 12.2 - t * (speed * 0.65) + phase * 1.4) * amp * 0.45;
  }

  void _fillMilkBand(Canvas canvas, double W, double H, double u, _CerealPalette pal,
      double frac, double ampScale, double speed, double phase, double t, double hit, double drive,
      bool reduce, List<Color> colors, double rimAlpha) {
    const steps = 36;
    final pts = List<Offset>.generate(steps + 1, (s) {
      final xN = s / steps;
      return Offset(W * xN, _milkYAt(xN, H, frac, ampScale, speed, phase, t, hit, drive, reduce));
    });
    final pool = Path()
      ..moveTo(0, H + 8)
      ..lineTo(pts.first.dx, pts.first.dy);
    final crest = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 0; i < steps; i++) {
      final p0 = pts[math.max(0, i - 1)];
      final p1 = pts[i];
      final p2 = pts[i + 1];
      final p3 = pts[math.min(steps, i + 2)];
      final c1 = Offset(p1.dx + (p2.dx - p0.dx) / 6, p1.dy + (p2.dy - p0.dy) / 6);
      final c2 = Offset(p2.dx - (p3.dx - p1.dx) / 6, p2.dy - (p3.dy - p1.dy) / 6);
      pool.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
      crest.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
    }
    pool
      ..lineTo(W, H + 8)
      ..close();
    canvas.drawPath(
      pool,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: colors,
        ).createShader(Rect.fromLTRB(0, H * 0.64, W, H)),
    );
    canvas.drawPath(
      crest,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.8, 3.0 * u)
        ..strokeCap = StrokeCap.round
        ..color = withA(pal.milkFoam, rimAlpha),
    );
  }

  void _drawFloatingBits(Canvas canvas, double W, double H, double u, double t, _CerealPalette pal,
      double hit, double drive, double motion, bool reduce, double minDepth, double maxDepth) {
    for (final piece in layout.pieces) {
      if (piece.depth < minDepth || piece.depth >= maxDepth) continue;
      final bob = math.sin(t * (1.2 + piece.speed) + piece.phase) * 3.8 * u * motion + hit * 3.2 * u;
      final cx = W * piece.x + math.sin(t * 0.45 * piece.speed + piece.phase) * 5 * u * motion;
      final rx = piece.r * (0.85 + 0.35 * piece.depth);
      final ry = rx * 0.56;
      final surfY = _milkYAt(clamp01(cx / math.max(W, 1)), H, 0.34, 0.013, 0.85, 0.5, t, hit, drive, reduce);
      final cy = math.max(surfY + rx * 0.65, H - H * (0.25 - piece.depth * 0.16) - bob);
      final tilt = piece.rot + math.sin(t * 0.9 * piece.speed + piece.phase) * 0.14 * motion;

      canvas.save();
      canvas.translate(cx, cy);
      canvas.rotate(tilt);

      canvas.drawOval(
        Rect.fromLTRB(-rx * 0.95, ry * 0.18, rx * 0.95, ry * 1.23),
        Paint()..color = withA(pal.creamShadow, 0.32),
      );
      if (piece.kind == 0) {
        final ring = Path()
          ..fillType = PathFillType.evenOdd
          ..addOval(Rect.fromCenter(center: Offset.zero, width: rx * 2, height: ry * 2))
          ..addOval(Rect.fromCenter(center: Offset.zero, width: rx * 0.76, height: ry * 0.76));
        canvas.drawPath(
          ring,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [pal.oatLight, pal.oatMid],
            ).createShader(Rect.fromCenter(center: Offset.zero, width: rx * 2, height: ry * 2)),
        );
        canvas.drawOval(
          Rect.fromCenter(center: Offset.zero, width: rx * 2, height: ry * 2),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.8, 1.3 * u)
            ..color = withA(pal.oatDark, 0.45),
        );
      } else if (piece.kind == 1) {
        final rrect = RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset.zero, width: rx * 2.3, height: ry * 1.5), Radius.circular(rx * 0.45));
        canvas.drawRRect(
          rrect,
          Paint()
            ..shader = LinearGradient(colors: [pal.oatLight, pal.oatMid]).createShader(rrect.outerRect),
        );
        canvas.drawRRect(
          rrect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.7, 1.0 * u)
            ..color = withA(pal.icing, 0.55),
        );
      } else {
        final rrect = RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset.zero, width: rx * 1.7, height: ry * 1.7), Radius.circular(rx * 0.38));
        canvas.drawRRect(rrect, Paint()..color = pal.marshmallow(piece.colorSlot));
        canvas.drawRRect(
          rrect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.7, 1.1 * u)
            ..color = withA(pal.icing, 0.70),
        );
      }
      canvas.restore();
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final W = layout.width;
    final H = layout.height;
    final u = layout.unit;
    final fs = layout.fontSize;
    final t = _t;
    final reduce = args.settings.reduceMotion;
    final motion = reduce ? 0.25 : 1.0;
    final detail = reduce ? 0.55 : (args.preview ? 0.74 : 1.0);
    final pal = _CerealPalette(args.colors, args.albumBackground);
    final beatPhase = t * (_cerealBpm / 60.0) * 2 * math.pi;
    final hit = math.pow(0.5 + 0.5 * math.sin(beatPhase), 3.0).toDouble() * motion;
    var energy = 0.0;
    for (final line in layout.lines) {
      if (t < line.enter - 0.2 || t > line.exit + 1.8) continue;
      for (final w in line.words) {
        final age = t - w.word.start;
        if (age >= 0 && age < 1.8) energy += smoothstep(0, 0.09, age) * math.exp(-age / 0.34);
      }
    }
    final drive = math.min(1.25, 1.6 * (1 - math.exp(-energy / 1.6))) * motion;

    // 1. Morning backdrop & curved U-shaped porcelain bowl rim.
    final full = Offset.zero & size;
    canvas.drawRect(
      full,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [pal.bgTop, pal.bgBottom],
        ).createShader(full),
    );
    canvas.drawCircle(
      Offset(W * 0.22, H * 0.14),
      math.max(W, H) * 0.78,
      Paint()
        ..shader = RadialGradient(
          colors: [withA(pal.sunGlow, 0.16 + 0.06 * hit), Colors.transparent],
        ).createShader(Rect.fromCircle(center: Offset(W * 0.22, H * 0.14), radius: math.max(W, H) * 0.78)),
    );

    final bowlY = H * 0.64;
    final bowlLift = H * 0.095;
    final rimBack = Path()
      ..moveTo(-W * 0.04, bowlY - bowlLift)
      ..quadraticBezierTo(W * 0.5, bowlY + bowlLift * 0.85, W * 1.04, bowlY - bowlLift)
      ..lineTo(W * 1.04, H + 10)
      ..lineTo(-W * 0.04, H + 10)
      ..close();
    canvas.drawPath(
      rimBack,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [pal.bowlRim, pal.bowlInside],
        ).createShader(Rect.fromLTRB(0, bowlY - bowlLift, W, H * 0.78)),
    );
    final glaze = Path()
      ..moveTo(-W * 0.04, bowlY - bowlLift * 0.88)
      ..quadraticBezierTo(W * 0.5, bowlY + bowlLift * 0.88, W * 1.04, bowlY - bowlLift * 0.88);
    canvas.drawPath(
      glaze,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2.4, 4.6 * u)
        ..strokeCap = StrokeCap.round
        ..color = withA(pal.bowlBand, 0.88),
    );

    // 2. Back milk wave + background cereal pieces.
    _fillMilkBand(canvas, W, H, u, pal, 0.34, 0.013, 0.85, 0.5, t, hit, drive, reduce,
        [pal.milkFoam, pal.milkTop, pal.milkMid], 0.95);
    _drawFloatingBits(canvas, W, H, u, t, pal, hit, drive, motion, reduce, 0, 0.5);

    // 3. Buoyant frosted cereal letters floating up from the milk.
    final lineHeight = fs * 1.22;
    final cy = H * 0.38;
    final milkSurfaceBaseY = H * 0.69;
    final breakthroughs = <_SurfaceBreakthrough>[];

    for (final line in layout.lines) {
      if (t < line.enter - 0.55 || t > line.exit + _cerealExitTail + 0.12) continue;
      final appear = smoothstep(line.enter, line.enter + 0.45, t);
      final leaveLine = smoothstep(line.exit, line.exit + _cerealExitTail, t);
      final alpha = appear * (1 - leaveLine);
      if (alpha <= 0.004) continue;
      final rise = (1 - easeOutCubic(appear)) * lineHeight * 1.22;

      final scoopX = W * (-0.22 + 1.5 * leaveLine);
      if (!reduce && leaveLine > 0) {
        // The spoon passes behind the words. Its lip picks each one up in screen order.
        final bowl = Rect.fromCenter(center: Offset(scoopX, cy + fs * 0.49),
            width: W * 0.35, height: fs * 0.94);
        final handle = Offset(scoopX - W * 0.58, cy - H * 0.13);
        final metal = Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = fs * 0.27
          ..color = const Color(0xff8698aa);
        canvas.drawLine(handle, bowl.centerLeft, metal);
        canvas.drawLine(handle, bowl.centerLeft, metal..strokeWidth = fs * 0.14..color = const Color(0xffedf7ff));
        canvas.drawOval(bowl, Paint()..shader = const LinearGradient(
          begin: Alignment.topCenter, end: Alignment.bottomCenter,
          colors: [Color(0xffffffff), Color(0xff76889b), Color(0xffd6e2ed), Color(0xff60788f)],
        ).createShader(bowl));
        canvas.drawOval(bowl.deflate(fs * 0.093), Paint()..color = pal.milkFoam);
      }
      for (var wi = 0; wi < line.words.length; wi++) {
        final place = line.words[wi];
        final w = place.word;
        final age = t - w.start;
        final enter = smoothstep(-0.56, 0.14, age);
        if (enter <= 0.002) continue;
        final homeX = W * 0.5 + place.x + place.width * 0.5;
        final leave = reduce ? leaveLine : smoothstep(homeX - W * 0.11, homeX + W * 0.23, scoopX);
        final floatUp = _spring(age + 0.16);
        final floatOffset = reduce ? 0.0 : (1 - math.min(1.06, floatUp)) * (H * 0.45) - leave * leave * (H * 0.19);
        final bob = math.sin(t * 2.15 + wi * 1.55 + line.index * 0.6) * fs * 0.036 * (0.55 + 0.45 * drive) * (reduce ? 0.2 : 1);
        final rot = (math.sin(t * 1.65 + wi * 1.9) * 0.024 + leave * 0.11 * (wi.isEven ? 1 : -1)) * (reduce ? 0.15 : 1);

        final cxWord = reduce ? homeX : homeX + leave * W * 0.24;
        final cyWord = cy + rise + (place.row - (line.rows - 1) / 2) * lineHeight + floatOffset + bob;
        final wordAlpha = alpha * smoothstep(0, 0.26, enter) * math.pow(1 - easeInOutCubic(leave), 1.6);

        final enterBreak = smoothstep(-0.48, 0.08, age) * (1 - smoothstep(0.08, 0.65, age));
        if (enterBreak > 0.02) {
          final bProg = clamp01((age + 0.48) / 1.12);
          breakthroughs.add(_SurfaceBreakthrough(
            x: cxWord,
            width: math.max(place.width, fs * 1.4),
            milkY: _milkYAt(clamp01(cxWord / math.max(W, 1)), H, 0.27, 0.014, 0.96, 1.4, t, hit, drive, reduce),
            progress: bProg,
            splash: enterBreak,
            alpha: alpha,
            seedTag: line.index * 31 + wi,
          ));
        }

        final submergeDepth = clamp01((cyWord - milkSurfaceBaseY) / (fs * 0.95));
        final finalAlpha = wordAlpha * (1 - 0.78 * submergeDepth);
        if (finalAlpha <= 0.004) continue;

        final activeEnd = math.max(w.end, w.start + 0.16);
        final active = smoothstep(-0.06, 0.08, age) * (1 - smoothstep(activeEnd - 0.04, activeEnd + 0.24, t)) * (1 - leave);
        final scalePop = reduce ? 1.0 : 1.0 + 0.055 * active + 0.030 * hit;

        final baseStyle = TextStyle(
          fontSize: fs,
          height: 1.05,
          fontFamily: args.settings.font.family,
          fontWeight: FontWeight.w900,
          letterSpacing: fs * 0.008,
        );
        final strokeTp = TextPainter(
          text: TextSpan(
            text: w.display,
            style: baseStyle.copyWith(
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = math.max(1.8, fs * 0.082)
                ..strokeJoin = StrokeJoin.round
                ..color = withA(pal.oatDark, 0.95 * finalAlpha),
            ),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        final fillBounds = Rect.fromCenter(center: Offset.zero, width: strokeTp.width, height: strokeTp.height);
        final oatTp = TextPainter(
          text: TextSpan(
            text: w.display,
            style: baseStyle.copyWith(
              foreground: Paint()
                ..shader = LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    withA(pal.oatLight, finalAlpha),
                    withA(pal.oatMid, finalAlpha),
                    withA(mixColor(pal.oatDark, pal.oatMid, 0.55), finalAlpha),
                  ],
                ).createShader(fillBounds),
            ),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        final icingTp = TextPainter(
          text: TextSpan(
            text: w.display,
            style: baseStyle.copyWith(
              color: withA(w.progressAt(t) > 0.02 ? pal.icingLit : pal.icing, (0.76 + 0.22 * active) * finalAlpha),
            ),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();

        final pos = Offset(-oatTp.width * 0.5, -oatTp.height * 0.5);
        canvas.save();
        canvas.translate(cxWord, cyWord);
        canvas.rotate(rot);
        canvas.scale(scalePop);

        // Toasted crust rim + honey-oat interior.
        strokeTp.paint(canvas, pos.translate(0, fs * 0.045));
        strokeTp.paint(canvas, pos);
        oatTp.paint(canvas, pos);

        // Top glossy milk frosting cap clipped across upper half of letters.
        canvas.save();
        canvas.clipRect(Rect.fromLTRB(-oatTp.width * 0.6, -oatTp.height * 0.6, oatTp.width * 0.6, 0));
        icingTp.paint(canvas, pos);
        canvas.restore();

        // Creamy dripping milk glaze beads beneath surfaced words.
        final dripVis = clamp01(1 - math.max(0, age - 0.12) / 1.35) * finalAlpha;
        if (dripVis > 0.04) {
          for (var d = 0; d < 4; d++) {
            final da = hashUnit(wi, d, line.index + 7, layout.seed);
            final db = hashUnit(wi + 3, d, line.index + 11, layout.seed);
            final dx = (da - 0.5) * oatTp.width * 0.78;
            final len = fs * (0.16 + 0.22 * db) * dripVis;
            final drip = Path()
              ..moveTo(dx - fs * 0.036, fs * 0.22)
              ..quadraticBezierTo(dx - fs * 0.018, fs * 0.22 + len * 0.7, dx, fs * 0.22 + len)
              ..quadraticBezierTo(dx + fs * 0.018, fs * 0.22 + len * 0.7, dx + fs * 0.036, fs * 0.22)
              ..close();
            canvas.drawPath(drip, Paint()..color = withA(pal.milkFoam, 0.94 * dripVis));
          }
        }
        canvas.restore();

        strokeTp.dispose();
        oatTp.dispose();
        icingTp.dispose();
      }
    }

    // 4. Front milk wave + foreground swirls + floating bits + breakthrough splash ripples!
    _fillMilkBand(canvas, W, H, u, pal, 0.23, 0.015, 1.08, 2.3, t, hit, drive, reduce,
        [withA(pal.milkFoam, 0.96), pal.milkMid, pal.milkDeep], 0.98);
    for (final s in layout.swirls) {
      final sx = W * s.x + math.sin(t * s.speed + s.phase) * W * 0.025 * motion;
      final sy = H * (0.76 + 0.16 * s.depth);
      final sw = s.rx * (1 + 0.10 * hit);
      final sh = sw * 0.18;
      canvas.drawOval(
        Rect.fromCenter(center: Offset(sx, sy), width: sw * 2, height: sh * 2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.0, 2.0 * u)
          ..color = withA(pal.milkFoam, 0.55),
      );
    }
    _drawFloatingBits(canvas, W, H, u, t, pal, hit, drive, motion, reduce, 0.5, 1.01);

    if (!reduce) {
      for (final b in breakthroughs) {
        final prog = b.progress;
        if (prog <= 0.01 || prog >= 0.99) continue;
        final fade = math.sin(prog * math.pi) * b.alpha;
        for (var ring = 0; ring < 2; ring++) {
          final rp = clamp01(prog * 1.15 - ring * 0.18);
          if (rp <= 0.01) continue;
          final rx = b.width * (0.45 + 0.85 * rp);
          final ry = math.max(4 * u, rx * 0.22);
          canvas.drawOval(
            Rect.fromCenter(center: Offset(b.x, b.milkY), width: rx * 2, height: ry * 2),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = math.max(1.2, (2.6 - ring * 0.9) * u)
              ..color = withA(pal.milkFoam, 0.82 * (1 - rp) * b.alpha),
          );
        }
        if (b.splash > 0.05 && detail > 0.5) {
          for (var d = 0; d < 5; d++) {
            final ha = hashUnit(d, b.seedTag, 19, layout.seed);
            final hb = hashUnit(d, b.seedTag + 5, 29, layout.seed);
            final spreadX = (d / 4.0 - 0.5) * b.width * 0.95 + (ha - 0.5) * b.width * 0.2;
            final liftArc = math.sin(clamp01(b.splash) * math.pi) * (16 + 24 * hb) * u;
            final dx = b.x + spreadX * (0.45 + 0.55 * b.splash);
            final dy = b.milkY - liftArc - 2 * u;
            final dr = math.max(1.4, (2.4 + 2.8 * hb) * u * (1 - 0.35 * prog));
            canvas.drawCircle(Offset(dx, dy), dr, Paint()..color = withA(pal.milkFoam, 0.92 * fade));
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CerealPainter oldDelegate) =>
      oldDelegate.args.time != args.time ||
      oldDelegate.args.lineIndex != args.lineIndex ||
      oldDelegate.args.colors != args.colors ||
      oldDelegate.args.albumBackground != args.albumBackground ||
      oldDelegate.args.canvas != args.canvas ||
      oldDelegate.args.preview != args.preview ||
      oldDelegate.args.settings.reduceMotion != args.settings.reduceMotion ||
      oldDelegate.args.settings.textScale != args.settings.textScale ||
      oldDelegate.args.settings.font != args.settings.font;
}
