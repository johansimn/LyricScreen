import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/album_colors.dart';
import '../color_utils.dart';
import 'effect_stage.dart';
import 'style_paint_utils.dart';

/// Slime: a glossy, gooey album-matched takeover. Thick translucent slime oozes in layered
/// blobs, hanging drips, a breathing bottom puddle and popping bubbles. Each lyric word rises
/// as an inflated wet letterform that springs, wobbles and stretches on the beat, catches white
/// speculars, drips slime from its lower edge, and fills with bright wet light as it is sung.
///
/// This is the Flutter twin of the macOS `SlimeStyle`: same palette derivation, blob/drip/bubble
/// counts, springy pop curve, drip rules, bubble pops and karaoke gloss. Layout is cached per
/// lyric timeline and canvas; frames are a pure function of song time.
class SlimeStage extends StatelessWidget {
  const SlimeStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) {
    final layout = _slimeLayoutFor(args);
    return SizedBox(
      width: args.canvas.width,
      height: args.canvas.height,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _SlimePainter(args: args, layout: layout),
        ),
      ),
    );
  }
}

class _SlimeBlob {
  const _SlimeBlob({
    required this.x,
    required this.y,
    required this.r,
    required this.phase,
    required this.speed,
    required this.slot,
    required this.depth,
  });

  final double x, y, r, phase, speed, depth;
  final int slot;
}

class _SlimeDrip {
  const _SlimeDrip({
    required this.x,
    required this.length,
    required this.width,
    required this.phase,
    required this.speed,
    required this.slot,
  });

  final double x, length, width, phase, speed;
  final int slot;
}

class _SlimeBubble {
  const _SlimeBubble({
    required this.x,
    required this.y,
    required this.r,
    required this.phase,
    required this.speed,
    required this.slot,
  });

  final double x, y, r, phase, speed;
  final int slot;
}

class _SlimeLine {
  const _SlimeLine({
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

class _SlimeLayout {
  const _SlimeLayout({
    required this.lines,
    required this.blobs,
    required this.drips,
    required this.bubbles,
    required this.unit,
    required this.fontSize,
    required this.width,
    required this.height,
    required this.seed,
    required this.firstEvent,
    required this.lastEvent,
  });

  final List<_SlimeLine> lines;
  final List<_SlimeBlob> blobs;
  final List<_SlimeDrip> drips;
  final List<_SlimeBubble> bubbles;
  final double unit, fontSize, width, height;
  final int seed;
  final double firstEvent, lastEvent;
}

class _SlimeKey {
  const _SlimeKey({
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
      other is _SlimeKey &&
      other.lyricsId == lyricsId &&
      other.lineCount == lineCount &&
      other.firstText == firstText &&
      other.fontName == fontName &&
      other.width == width &&
      other.height == height &&
      other.textScale == textScale &&
      other.preview == preview;

  @override
  int get hashCode => Object.hash(
      lyricsId, lineCount, firstText, fontName, width, height, textScale, preview);
}

final Map<_SlimeKey, _SlimeLayout> _slimeLayoutCache = <_SlimeKey, _SlimeLayout>{};

class _SlimeRng {
  _SlimeRng(int seed)
      : _state = (seed & 0x7FFFFFFF) == 0 ? 0x51A1E5 : seed & 0x7FFFFFFF;

  int _state;

  double unit() {
    _state = (1103515245 * _state + 12345) & 0x7FFFFFFF;
    return _state / 0x80000000;
  }

  double range(double a, double b) => a + (b - a) * unit();
}

int _slimeHash(String s) {
  var h = 0x811C9DC5;
  for (final rune in s.runes) {
    h ^= rune;
    h = (h * 0x01000193) & 0x7FFFFFFF;
  }
  return h;
}

const double _slimeEnterLead = 0.42;
const double _slimeExitTail = 0.62;
const double _slimeBpm = 116.0;

_SlimeLayout _slimeLayoutFor(EffectStageArgs args) {
  final key = _SlimeKey(
    lyricsId: identityHashCode(args.lyrics),
    lineCount: args.lyrics.lines.length,
    firstText: args.lyrics.lines.isEmpty ? '' : args.lyrics.lines.first.text,
    width: args.canvas.width,
    height: args.canvas.height,
    textScale: args.preview ? 1.0 : args.settings.textScale,
    preview: args.preview,
    fontName: args.settings.font.name,
  );
  final hit = _slimeLayoutCache[key];
  if (hit != null) return hit;
  final built = _buildSlimeLayout(args);
  if (_slimeLayoutCache.length >= 6) {
    _slimeLayoutCache.remove(_slimeLayoutCache.keys.first);
  }
  _slimeLayoutCache[key] = built;
  return built;
}

_SlimeLayout _buildSlimeLayout(EffectStageArgs args) {
  final W = args.canvas.width;
  final H = args.canvas.height;
  final unit = math.max(math.min(W / 1512, H / 560), 0.18);
  final preview = args.preview;
  final reduce = args.settings.reduceMotion;

  final baseFs = preview
      ? math.min(W * 0.105, H * 0.20)
      : math.min(W * 0.088, H * 0.18);
  final fontSize = (baseFs * (preview ? 1.0 : args.settings.textScale)).clamp(16.0, 104.0).toDouble();

  final wrapped = wrapLyrics(
    args.lyrics,
    fontSize: fontSize,
    maxWidth: W * (preview ? 0.76 : 0.78),
    fontFamily: args.settings.font.family,
    weight: FontWeight.w800,
    letterSpacing: fontSize * 0.005,
  );

  final lines = <_SlimeLine>[];
  double firstEvent = double.infinity;
  double lastEvent = -double.infinity;
  for (var i = 0; i < wrapped.length; i++) {
    final wl = wrapped[i];
    if (wl.words.isEmpty) continue;
    final firstStart = wl.words.first.word.start;
    final lastWordEnd = wl.lastWordEnd;
    final enter = math.min(wl.start, firstStart) - _slimeEnterLead;
    double exit;
    if (i + 1 < wrapped.length) {
      final nextStart = wrapped[i + 1].start;
      exit = math.max(nextStart - 0.22, lastWordEnd + 0.18);
    } else {
      exit = math.max(wl.end, lastWordEnd + 0.85);
    }
    lines.add(_SlimeLine(
      index: wl.index,
      start: wl.start,
      end: wl.end,
      enter: enter,
      exit: exit,
      words: wl.words,
      rows: wl.rows,
    ));
    if (enter - 0.45 < firstEvent) firstEvent = enter - 0.45;
    if (exit + _slimeExitTail + 0.65 > lastEvent) lastEvent = exit + _slimeExitTail + 0.65;
  }
  if (lines.isEmpty) {
    firstEvent = 0;
    lastEvent = 1;
  }

  final seed = _slimeHash(args.lyrics.lines.map((l) => l.text).join('|')) ^ 0x51A1E5;
  final rng = _SlimeRng(seed);

  final blobCount = reduce ? 16 : (preview ? 20 : 34);
  final blobs = <_SlimeBlob>[];
  for (var i = 0; i < blobCount; i++) {
    final near = i % 3 == 0;
    final depth = near ? rng.range(0.68, 1.0) : rng.range(0.0, 0.62);
    blobs.add(_SlimeBlob(
      x: rng.range(-0.08, 1.08),
      y: rng.range(-0.08, 1.08),
      r: (near ? rng.range(48, 128) : rng.range(95, 260)) * math.max(unit, 0.62),
      phase: rng.range(0, math.pi * 2),
      speed: rng.range(0.55, 1.35),
      slot: i % 4,
      depth: depth,
    ));
  }

  final dripCount = reduce ? 8 : (preview ? 9 : 15);
  final drips = <_SlimeDrip>[];
  for (var i = 0; i < dripCount; i++) {
    drips.add(_SlimeDrip(
      x: rng.range(0.025, 0.975),
      length: rng.range(0.085, 0.245) * H,
      width: rng.range(9, 25) * math.max(unit, 0.55),
      phase: rng.range(0, math.pi * 2),
      speed: rng.range(0.55, 1.25),
      slot: i % 4,
    ));
  }

  final bubbleCount = reduce ? 10 : (preview ? 12 : 32);
  final bubbles = <_SlimeBubble>[];
  for (var i = 0; i < bubbleCount; i++) {
    bubbles.add(_SlimeBubble(
      x: rng.range(0.03, 0.97),
      y: rng.range(0.06, 0.94),
      r: rng.range(3.0, 12.5) * math.max(unit, 0.58),
      phase: rng.range(0, math.pi * 2),
      speed: rng.range(0.55, 1.5),
      slot: i % 4,
    ));
  }

  return _SlimeLayout(
    lines: lines,
    blobs: blobs,
    drips: drips,
    bubbles: bubbles,
    unit: unit,
    fontSize: fontSize,
    width: W,
    height: H,
    seed: seed,
    firstEvent: firstEvent,
    lastEvent: lastEvent,
  );
}

// MARK: - Palette

class _SlimePalette {
  _SlimePalette(LyricColors c, AlbumBackground? bg) {
    final h = _opaque(c.highlight.color);
    final second = _opaque(c.secondary.color);
    final shadowBase = bg != null ? _opaque(bg.shadow.color) : const Color(0xFF07110D);
    final surfaceBase = bg != null ? _opaque(bg.surface.color) : const Color(0xFF0E2118);
    final albumLight = bg != null ? _opaque(bg.light.color) : const Color(0xFF8FAD94);

    final hsv = HSVColor.fromColor(h);
    gooA = _mix(hsv.withSaturation(math.max(hsv.saturation, 0.62)).withValue(1).toColor(),
        const Color(0xFF40FF6B), 0.05);
    final secondHsv = HSVColor.fromColor(second);
    gooB = _mix(
        _mix(secondHsv.withSaturation(math.max(secondHsv.saturation, 0.55)).withValue(1).toColor(),
            hsv.withHue((hsv.hue + 130) % 360).toColor(), 0.28),
        surfaceBase,
        0.14);
    gooMid = _mix(gooA, gooB, 0.42);
    gooLight = _mix(_mix(gooA, const Color(0xFFE6FFD1), 0.52), albumLight, 0.18);
    gooHot = _mix(_mix(gooA, const Color(0xFFFFF58C), 0.20), Colors.white, 0.18);
    gooDeep = _mix(_mix(_mix(shadowBase, gooA, 0.18), const Color(0xFF05120A), 0.42), shadowBase, 0.0);
    deep = _mix(shadowBase, const Color(0xFF030806), 0.48);
    shadow = _mix(shadowBase, gooDeep, 0.34);
    surface = _mix(surfaceBase, gooB, 0.18);
    light = _mix(albumLight, gooLight, 0.34);
    spec = const Color(0xFFFFFEF7);
    rim = _mix(gooLight, spec, 0.35);
    unlit = _mix(gooDeep, gooB, 0.32);
  }

  late final Color deep, shadow, surface, light;
  late final Color gooA, gooB, gooMid, gooLight, gooDeep, gooHot, spec, rim, unlit;

  Color goo(int slot) {
    switch (slot % 4) {
      case 0:
        return gooA;
      case 1:
        return gooB;
      case 2:
        return gooMid;
      default:
        return _mix(gooHot, gooA, 0.45);
    }
  }
}

Color _opaque(Color c) => c.withValues(alpha: 1.0);
Color _mix(Color a, Color b, double t) => Color.lerp(a, b, t.clamp(0.0, 1.0))!;
Color _alpha(Color c, double a) => c.withValues(alpha: a.clamp(0.0, 1.0));

// MARK: - Painter

class _SlimePainter extends CustomPainter {
  _SlimePainter({required this.args, required this.layout});

  final EffectStageArgs args;
  final _SlimeLayout layout;

  double get _t => args.time;

  static double _spring(double age, {double response = 0.34, double damping = 0.52}) {
    if (age <= 0) return 0;
    final w0 = 2 * math.pi / response;
    final wd = w0 * math.sqrt(math.max(1 - damping * damping, 1e-6));
    return 1 -
        math.exp(-damping * w0 * age) *
            (math.cos(wd * age) + damping * w0 / wd * math.sin(wd * age));
  }

  static double _energy(_SlimeLayout layout, double t) {
    var e = 0.0;
    for (final line in layout.lines) {
      if (t < line.enter - 0.2 || t > line.exit + 1.8) continue;
      for (final w in line.words) {
        final age = t - w.word.start;
        if (age >= 0 && age < 1.9) {
          e += smoothstep(0, 0.09, age) * math.exp(-age / 0.32);
        }
      }
    }
    return 1.6 * (1 - math.exp(-e / 1.6));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final W = layout.width;
    final H = layout.height;
    final u = layout.unit;
    final fs = layout.fontSize;
    final t = _t;
    final reduce = args.settings.reduceMotion;
    final motion = reduce ? 0.24 : 1.0;
    final lowPower = args.preview || reduce;
    final pal = _SlimePalette(args.colors, args.albumBackground);

    final beatPhase = t * (_slimeBpm / 60.0) * 2 * math.pi;
    final beatWave = 0.5 + 0.5 * math.sin(beatPhase);
    final hit = math.pow(beatWave, 3.0).toDouble() * motion;
    final energy = _energy(layout, t) * motion;
    final drive = math.min(1.25, energy);

    // Deep wet backdrop with an album-coloured pool breathing behind the words.
    final full = Offset.zero & Size(W, H);
    canvas.drawRect(
      full,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [pal.deep, pal.shadow, _mix(pal.deep, pal.surface, 0.42)],
        ).createShader(full),
    );
    final poolCenter = Offset(W * 0.5, H * 0.47);
    final poolR = math.max(W, H) * 0.74;
    canvas.drawCircle(
      poolCenter,
      poolR,
      Paint()
        ..shader = RadialGradient(
          colors: [
            _alpha(pal.gooA, 0.16 + 0.06 * drive + 0.04 * hit),
            _alpha(pal.gooB, 0.06 + 0.04 * drive),
            Colors.transparent,
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: poolCenter, radius: poolR)),
    );

    // 1. Soft background blobs.
    for (final blob in layout.blobs) {
      if (blob.depth >= 0.66) continue;
      final cx = W * blob.x + math.sin(t * 0.19 * blob.speed + blob.phase) * blob.r * 0.24 * motion;
      final cy = H * blob.y + math.cos(t * 0.15 * blob.speed + blob.phase * 1.3) * blob.r * 0.17 * motion;
      final pulse = 1 +
          0.10 * math.sin(t * 0.43 * blob.speed + blob.phase * 1.7) * motion +
          0.17 * hit +
          0.11 * drive * blob.depth;
      final r = blob.r * pulse;
      final c = Offset(cx, cy);
      final col = pal.goo(blob.slot);
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [_alpha(col, 0.46), _alpha(pal.gooDeep, 0.30), _alpha(col, 0)],
            stops: const [0.0, 0.58, 1.0],
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }

    // 2. Hanging top drips.
    for (var i = 0; i < layout.drips.length; i++) {
      if (lowPower && i >= 7) break;
      _drawTopDrip(canvas, layout.drips[i], W, H, u, t, pal, drive, hit, reduce);
    }

    // 3. Bottom slime puddle.
    _drawPuddle(canvas, W, H, u, t, pal, drive, hit, reduce);

    // 4. Glossy foreground blobs.
    for (var i = 0; i < layout.blobs.length; i++) {
      if (i % 3 != 0) continue;
      final blob = layout.blobs[i];
      final cx = W * blob.x + math.sin(t * 0.17 * blob.speed + blob.phase) * blob.r * 0.20 * motion;
      final cy = H * blob.y + math.cos(t * 0.13 * blob.speed + blob.phase * 1.4) * blob.r * 0.15 * motion;
      final pulse = 1 +
          0.085 * math.sin(t * 0.41 * blob.speed + blob.phase) * motion +
          0.18 * hit +
          0.08 * drive;
      final rx = blob.r * 1.30 * pulse;
      final ry = blob.r * 0.78 * pulse;
      final angle = math.sin(t * 0.16 * blob.speed + blob.phase) * 0.20 * motion + i * 0.9;
      final col = pal.goo(blob.slot);
      _drawGlossyBlob(canvas, Offset(cx, cy), rx, ry, angle, col, pal, u, hit, lowPower);
    }

    // 5. Background bubbles.
    _drawBubbles(canvas, W, H, u, t, pal, hit, reduce, lowPower, foreground: false);

    // 6. Lyric words rising from spawning slime splotches and melting back into slime.
    final lineHeight = fs * 1.18;
    final lineCY = H * 0.50;
    for (final line in layout.lines) {
      if (t < line.enter - 0.55 || t > line.exit + _slimeExitTail + 0.12) continue;
      final appear = smoothstep(line.enter, line.enter + 0.45, t);
      final leave = smoothstep(line.exit, line.exit + _slimeExitTail, t);
      final lineAlpha = appear * (1 - leave);
      if (lineAlpha <= 0.004) continue;
      final rise = (1 - easeOutCubic(appear)) * lineHeight * 1.38 -
          easeOutCubic(leave) * lineHeight * 1.38;
      _drawLine(canvas, line, lineCY + rise, lineHeight, lineAlpha, leave, fs, u, t, pal, motion,
          hit, drive, reduce, lowPower);
    }

    // 7. Foreground bubbles.
    _drawBubbles(canvas, W, H, u, t, pal, hit, reduce, lowPower, foreground: true);
  }

  // MARK: Background pieces

  Path _blobPath(Offset center, double rx, double ry, double rotation) {
    final p = Path()..addOval(Rect.fromCenter(center: Offset.zero, width: rx * 2, height: ry * 2));
    final m = Matrix4.identity()
      ..translateByDouble(center.dx, center.dy, 0, 1)
      ..rotateZ(rotation);
    return p.transform(m.storage);
  }

  void _drawTopDrip(Canvas canvas, _SlimeDrip drip, double W, double H, double u, double t,
      _SlimePalette pal, double energy, double hit, bool reduce) {
    final x = W * drip.x + math.sin(t * 0.33 * drip.speed + drip.phase) * 11 * u * (reduce ? 0.25 : 1);
    final stretch = 0.50 +
        0.18 * math.sin(t * 0.44 * drip.speed + drip.phase) * (reduce ? 0.3 : 1) +
        0.32 * math.min(energy, 1.25) +
        0.15 * hit;
    final len = drip.length * (reduce ? 0.70 : 1.0) * stretch;
    final w = drip.width * (0.86 + 0.17 * math.sin(t * 0.57 + drip.phase));
    final bulb = w * 0.47;
    final yEnd = len;
    final col = pal.goo(drip.slot);
    final wobble = reduce ? 0.0 : math.sin(t * 0.9 + drip.phase) * w * 0.10;

    final path = Path()
      ..moveTo(x - w * 0.44, -14)
      ..quadraticBezierTo(x - w * 0.52, yEnd * 0.34, x - w * 0.36 + wobble, yEnd * 0.68)
      ..cubicTo(x - w * 0.40 + wobble, yEnd * 0.86, x - bulb * 0.94, yEnd - bulb * 0.62,
          x - bulb, yEnd)
      ..cubicTo(x - bulb, yEnd + bulb * 0.94, x + bulb, yEnd + bulb * 0.94, x + bulb, yEnd)
      ..cubicTo(x + bulb * 0.94, yEnd - bulb * 0.62, x + w * 0.40 + wobble, yEnd * 0.86,
          x + w * 0.36 + wobble, yEnd * 0.68)
      ..quadraticBezierTo(x + w * 0.52, yEnd * 0.34, x + w * 0.44, -14)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _alpha(col, 0.92),
            _alpha(pal.gooMid, 0.94),
            _alpha(pal.gooDeep, 0.96),
          ],
        ).createShader(Rect.fromLTWH(x - w, 0, w * 2, yEnd + bulb)),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, 1.2 * u)
        ..color = _alpha(pal.gooLight, 0.30),
    );
    final streak = Path()
      ..moveTo(x - w * 0.20, yEnd * 0.10 + 8)
      ..quadraticBezierTo(x - w * 0.22 + wobble, yEnd * 0.68, x - bulb * 0.36, yEnd - bulb * 0.34);
    canvas.drawPath(
      streak,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = math.max(1.0, w * 0.12)
        ..color = _alpha(pal.spec, 0.34 + 0.14 * hit),
    );
    canvas.drawCircle(
        Offset(x - bulb * 0.28, yEnd - bulb * 0.32),
        math.max(1.2, bulb * 0.26),
        Paint()..color = _alpha(pal.spec, 0.66));
  }

  void _drawGlossyBlob(Canvas canvas, Offset center, double rx, double ry, double angle, Color col,
      _SlimePalette pal, double u, double hit, bool lowPower) {
    final path = _blobPath(center, rx, ry, angle);
    final hi = Offset(center.dx - rx * 0.26, center.dy - ry * 0.34);
    canvas.drawPath(
      path,
      Paint()
        ..shader = RadialGradient(
          colors: [
            _alpha(pal.gooLight, 0.92),
            _alpha(col, 0.95),
            _alpha(pal.gooMid, 0.94),
            _alpha(pal.gooDeep, 0.96),
          ],
          stops: const [0.0, 0.32, 0.70, 1.0],
        ).createShader(Rect.fromCircle(center: hi, radius: math.max(rx, ry) * 1.38)),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.2, 2.0 * u)
        ..color = _alpha(pal.gooDeep, 0.58),
    );
    final specC = Offset(center.dx - rx * 0.34, center.dy - ry * 0.44);
    canvas.drawPath(
      _blobPath(specC, rx * 0.28, ry * 0.10, angle - 0.22),
      Paint()..color = _alpha(pal.spec, (0.42 + 0.20 * hit) * (lowPower ? 0.75 : 1.0)),
    );
    if (!lowPower) {
      canvas.drawCircle(
        Offset(center.dx + rx * 0.24, center.dy - ry * 0.28),
        math.max(1.2, ry * 0.055),
        Paint()..color = _alpha(pal.spec, 0.34 + 0.22 * hit),
      );
    }
  }

  void _drawPuddle(Canvas canvas, double W, double H, double u, double t, _SlimePalette pal,
      double drive, double hit, bool reduce) {
    final base = H * 0.052;
    final amp = H * (0.022 + 0.026 * math.min(drive, 1.25) + 0.014 * hit) * (reduce ? 0.35 : 1.0);
    const steps = 28;
    final pool = Path()..moveTo(0, H);
    final lip = Path()..moveTo(0, H - base);
    for (var s = 0; s <= steps; s++) {
      final x = W * s / steps;
      final y = H -
          base -
          math.sin(s * 0.86 + t * 0.62) * amp -
          math.sin(s * 0.41 - t * 0.37 + 1.3) * amp * 0.56;
      pool.lineTo(x, y);
      if (s > 0) lip.lineTo(x, y);
    }
    pool
      ..lineTo(W, H)
      ..close();
    canvas.drawPath(
      pool,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _alpha(pal.gooA, 0.80),
            _alpha(pal.gooMid, 0.92),
            _alpha(pal.gooDeep, 0.98),
          ],
        ).createShader(Rect.fromLTWH(0, H * 0.82, W, H * 0.18)),
    );
    canvas.drawPath(
      lip,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = math.max(1.2, 2.0 * u)
        ..color = _alpha(pal.gooLight, 0.38 + 0.20 * hit),
    );
    canvas.drawPath(
      _blobPath(Offset(W * 0.34, H - base * 0.86), W * 0.18, math.max(1.6, 3.2 * u), -0.05),
      Paint()..color = _alpha(pal.spec, 0.18 + 0.12 * hit),
    );
    canvas.drawPath(
      _blobPath(Offset(W * 0.70, H - base * 0.48), W * 0.10, math.max(1.3, 2.6 * u), 0.04),
      Paint()..color = _alpha(pal.spec, 0.14 + 0.10 * hit),
    );
  }

  void _drawBubbles(Canvas canvas, double W, double H, double u, double t, _SlimePalette pal,
      double hit, bool reduce, bool lowPower, {required bool foreground}) {
    for (var i = 0; i < layout.bubbles.length; i++) {
      final isForeground = i % 5 == 0;
      if (isForeground != foreground) continue;
      if (lowPower && i.isOdd) continue;
      final bubble = layout.bubbles[i];
      final x = W * bubble.x +
          math.sin(t * 0.47 * bubble.speed + bubble.phase) * W * 0.016 * (reduce ? 0.25 : 1);
      final y = H * bubble.y +
          math.cos(t * 0.34 * bubble.speed + bubble.phase * 1.3) * H * 0.022 * (reduce ? 0.25 : 1);
      final bob = math.sin(t * 1.4 * bubble.speed + bubble.phase) * bubble.r * 0.16 * (reduce ? 0.2 : 1);
      final r = bubble.r *
          (foreground ? 1.25 : 0.92) *
          (1 + 0.20 * hit * math.sin(t * 2.6 + bubble.phase) + 0.08 * hit);
      final c = Offset(x, y + bob);
      final col = pal.goo(bubble.slot);
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [_alpha(pal.gooLight, 0.42), _alpha(col, 0.22), _alpha(pal.gooDeep, 0.24)],
            stops: const [0.0, 0.55, 1.0],
          ).createShader(Rect.fromCircle(center: Offset(c.dx - r * 0.25, c.dy - r * 0.30), radius: r * 1.25)),
      );
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.7, 1.1 * u)
          ..color = _alpha(pal.gooLight, 0.46 + 0.16 * hit),
      );
      canvas.drawCircle(
        Offset(c.dx - r * 0.30, c.dy - r * 0.32),
        math.max(0.6, r * 0.24),
        Paint()..color = _alpha(pal.spec, 0.72),
      );
      if (i % 3 == 0 && hit > 0.25 && !reduce) {
        final ring = r * (1.25 + 0.95 * hit);
        final a = (hit - 0.25) * 0.95;
        canvas.drawCircle(
          c,
          ring,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.8, 1.4 * u * (1.15 - 0.5 * hit))
            ..color = _alpha(pal.gooLight, a),
        );
      }
    }
  }

  // MARK: Lyrics

  TextPainter _tp(String text, double fs, Paint foreground, {List<Shadow>? shadows}) {
    final style = TextStyle(
      fontSize: fs,
      height: 1.04,
      fontFamily: args.settings.font.family,
      fontWeight: FontWeight.w900,
      letterSpacing: fs * 0.008,
      foreground: foreground,
      shadows: shadows,
    );
    return TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
  }

  Path _fluidGlobPath(Offset center, double rx, double ry, double rot, int lobes, double t, double phase,
      double wobbleAmp) {
    final steps = math.max(18, lobes * 5);
    final cosR = math.cos(rot), sinR = math.sin(rot);
    final pts = <Offset>[];
    for (var i = 0; i < steps; i++) {
      final a = i / steps * math.pi * 2;
      final wave = 1.0 +
          math.sin(a * lobes + t * 2.4 + phase) * wobbleAmp +
          math.cos(a * (lobes + 2) - t * 1.7 + phase * 1.4) * (wobbleAmp * 0.55);
      final lx = math.cos(a) * rx * wave;
      final ly = math.sin(a) * ry * wave;
      pts.add(Offset(center.dx + lx * cosR - ly * sinR, center.dy + lx * sinR + ly * cosR));
    }
    final p = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 0; i < steps; i++) {
      final cur = pts[i];
      final nxt = pts[(i + 1) % steps];
      final mid = Offset((cur.dx + nxt.dx) * 0.5, (cur.dy + nxt.dy) * 0.5);
      p.quadraticBezierTo(cur.dx, cur.dy, mid.dx, mid.dy);
    }
    p.close();
    return p;
  }

  void _drawLine(Canvas canvas, _SlimeLine line, double lineCY, double lineHeight, double alpha,
      double lineLeave, double fs, double u, double t, _SlimePalette pal, double motion, double hit,
      double drive, bool reduce, bool lowPower) {
    final stageMelt = clamp01(lineLeave * 1.55);
    for (var wi = 0; wi < line.words.length; wi++) {
      final place = line.words[wi];
      final word = place.word;
      final age = t - word.start;
      final enter = smoothstep(-0.48, 0.14, age);
      final approach = reduce ? 1.0 : smoothstep(-0.48, -0.32, age);
      if (enter <= 0.002) continue;
      final melt = reduce ? lineLeave : clamp01(stageMelt - wi * 0.03);
      final coag = easeOutCubic(enter);
      final spawnSplotch = math.sin(clamp01((age + 0.50) / 0.68) * math.pi);
      final meltSplotch = math.sin(melt * math.pi);
      final splotchStrength = math.max(spawnSplotch * 1.08, meltSplotch * 1.15);

      final activeEnd = math.max(word.end, word.start + 0.16);
      final active = smoothstep(-0.06, 0.10, age) *
          (1 - smoothstep(activeEnd - 0.05, activeEnd + 0.24, t)) *
          (1 - melt);
      final wordEnergy =
          smoothstep(0, 0.08, age) * math.exp(-math.max(age, 0.0) / 0.32) * (1 - melt);
      final spring = _spring(age + 0.06);
      final basePop = (0.62 + 0.38 * spring).clamp(0.38, 1.24).toDouble();
      final phase = place.index * 1.31 + line.index * 0.7;
      final stretch = reduce
          ? 0.0
          : math.sin(t * 5.0 + phase) * (0.018 + 0.024 * active + 0.016 * hit * drive);
      final coagX = 1.28 - 0.28 * coag + 0.32 * easeInOutCubic(melt);
      final coagY = (0.58 + 0.42 * coag) * (1 - 0.28 * easeInOutCubic(melt));
      final scaleX = (basePop * coagX * (1 + 0.042 * active + 0.025 * hit + stretch * 0.45))
          .clamp(0.38, 1.30)
          .toDouble();
      final scaleY = (basePop * coagY * (1 + 0.105 * active + 0.045 * hit - stretch * 0.75))
          .clamp(0.34, 1.26)
          .toDouble();
      final bob = math.sin(t * 2.1 + place.index * 1.65 + line.index * 0.6) *
          fs *
          0.018 *
          (0.35 + 0.65 * drive) *
          (reduce ? 0.2 : 1.0);
      final gravityDrop = easeInOutCubic(melt) * fs * 0.86 - (1 - coag) * fs * 0.16;
      final morphWidth = reduce ? 0.0 : ((1 - coag) * 0.56 + easeOutCubic(melt) * 0.52) * fs;
      final enterRot = reduce ? 0.0 : (1 - smoothstep(-0.55, 0.24, age)) * -0.048;
      final wobbleRot = reduce
          ? 0.0
          : math.sin(t * 2.3 + place.index * 1.8) * 0.014 * (0.35 + 0.65 * drive + 0.5 * active);
      final wordAlpha = alpha * smoothstep(0.0, 0.35, enter) * (1 - easeInOutCubic(melt));

      final center = Offset(
        layout.width * 0.5 + place.x + place.width * 0.5,
        lineCY + (place.row - (line.rows - 1) / 2) * lineHeight + gravityDrop,
      );

      // Per-letter slime spawn cocoons & elastic umbilical slime tethers pulling straight into forming letters!
      final runeCount = math.max(1, word.display.trim().runes.length);
      if (!reduce && approach > 0.002 && (splotchStrength > 0.02 || melt > 0.04 || enter < 0.96)) {
        final tetherGain = math.max(splotchStrength, math.max(1 - enter, melt));
        final H = layout.height;
        final spanW = math.max(place.width, fs * 0.8);
        for (var li = 0; li < math.min(runeCount, 8); li++) {
          final ha = hashUnit(wi, li, line.index + 53, 0x51A1C);
          final hb = hashUnit(wi, li + 17, line.index + 59, 0x51A1C);
          final frac = (li + 0.5) / math.min(runeCount, 8);
          final lx = center.dx - spanW * 0.5 + spanW * frac;
          final ly = center.dy + bob;
          final podRx = math.max(spanW / runeCount * 0.82, fs * 0.34) * (0.45 + 0.62 * tetherGain);
          final podRy = fs * (0.40 + 0.46 * tetherGain);
          final anchorTop = ha < 0.5;
          final anchorY = anchorTop ? H * 0.05 : H * 0.95;
          final anchorX = lx + (hb - 0.5) * fs * 1.2;
          final pull = anchorTop
              ? clamp01(1 - enter * 0.92 + melt * 0.55)
              : clamp01(melt * 0.95 + (1 - enter) * 0.85);
          if (pull > 0.05 && !lowPower) {
            final rootHalf = fs * (0.18 + 0.14 * hb) * pull;
            final waistHalf = math.max(1.6, fs * 0.032 * pull);
            final cupHalf = podRx * 0.48 * pull;
            final sway = math.sin(t * 2.2 + ha * 6.28) * fs * 0.14 * motion;
            final midY = (anchorY + ly) * 0.52;
            final midX = (anchorX + lx) * 0.5 + sway;
            final tendril = Path()
              ..moveTo(anchorX - rootHalf, anchorY)
              ..cubicTo(
                anchorX - rootHalf * 0.35,
                anchorY + (midY - anchorY) * 0.45,
                midX - waistHalf,
                midY,
                lx - cupHalf,
                ly,
              )
              ..lineTo(lx + cupHalf, ly)
              ..cubicTo(
                midX + waistHalf,
                midY,
                anchorX + rootHalf * 0.35,
                anchorY + (midY - anchorY) * 0.45,
                anchorX + rootHalf,
                anchorY,
              )
              ..close();
            canvas.drawPath(
              tendril,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = math.max(1.0, fs * 0.035)
                ..strokeJoin = StrokeJoin.round
                ..color = _alpha(pal.gooDeep, 0.68 * alpha * pull * approach),
            );
            canvas.drawPath(
              tendril,
              Paint()
                ..shader = LinearGradient(
                  colors: [
                    _alpha(pal.gooA, 0.86 * alpha * pull * approach),
                    _alpha(mixColor(pal.gooLight, pal.gooA, 0.35), 0.92 * alpha * pull * approach),
                  ],
                ).createShader(Rect.fromPoints(Offset(anchorX, anchorY), Offset(lx, ly))),
            );
          }
          final pod = _fluidGlobPath(
            Offset(lx, ly),
            podRx,
            podRy,
            (hb - 0.5) * 0.4,
            4,
            t * 1.3,
            li * 2.1 + wi,
            0.22 * motion,
          );
          canvas.drawPath(
            pod,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = math.max(1.0, fs * 0.03)
              ..strokeJoin = StrokeJoin.round
              ..color = _alpha(pal.gooDeep, 0.45 * tetherGain * alpha * approach),
          );
          canvas.drawPath(
            pod,
            Paint()
              ..shader = RadialGradient(
                colors: [
                  _alpha(mixColor(pal.gooLight, pal.gooA, 0.35), 0.66 * tetherGain * alpha * approach),
                  _alpha(pal.gooA, 0.56 * tetherGain * alpha * approach),
                  _alpha(pal.gooDeep, 0.18 * tetherGain * alpha * approach),
                ],
              ).createShader(Rect.fromCircle(center: Offset(lx - podRx * 0.22, ly - podRy * 0.22), radius: math.max(podRx, podRy))),
          );
        }
      }

      // Per-word spawning / dissolving organic slime splotch directly behind & feeding the word!
      if (splotchStrength > 0.02) {
        final sRx = math.max(place.width * 0.64, fs * 0.92) * (0.58 + 0.52 * splotchStrength);
        final sRy = fs * 0.72 * (0.52 + 0.58 * splotchStrength);
        final splotch = _fluidGlobPath(
          center,
          sRx,
          sRy,
          ((wi % 3) - 1) * 0.14,
          5,
          t * 1.15,
          wi * 1.9 + line.index * 0.7,
          0.18 * motion,
        );
        canvas.drawPath(
          splotch,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = RadialGradient(
              colors: [
                _alpha(pal.gooA, 0.32 * splotchStrength * alpha),
                _alpha(pal.gooLight, 0.14 * splotchStrength * alpha),
                Colors.transparent,
              ],
            ).createShader(Rect.fromCircle(center: center, radius: sRx * 1.1)),
        );
        canvas.drawPath(
          splotch,
          Paint()
            ..shader = RadialGradient(
              colors: [
                _alpha(pal.gooLight, 0.42 * splotchStrength * alpha),
                _alpha(pal.gooA, 0.34 * splotchStrength * alpha),
                _alpha(pal.gooDeep, 0.08 * splotchStrength * alpha),
              ],
            ).createShader(Rect.fromCircle(
              center: Offset(center.dx - sRx * 0.2, center.dy - sRy * 0.2),
              radius: sRx * 1.05,
            )),
        );
      }

      if (wordAlpha <= 0.004) continue;

      final probe = _tp(word.display, fs, Paint()..color = Colors.white);
      final wordW = probe.width;
      final wordH = probe.height;
      probe.dispose();
      if (wordW <= 0.1) continue;

      canvas.save();
      canvas.translate(center.dx, center.dy + bob);
      canvas.rotate(enterRot + wobbleRot);
      canvas.scale(scaleX, scaleY);

      final top = -wordH / 2;
      final origin = Offset(-wordW / 2, top);

      // Viscous gooey outer morph coat: wraps emerging/melting letters in liquid surface tension.
      if (morphWidth > fs * 0.03) {
        final morphAlpha = wordAlpha * clamp01(morphWidth / (fs * 0.26)) * 0.92;
        final morphTp = _tp(
          word.display,
          fs,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = morphWidth
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                _alpha(_mix(pal.gooLight, pal.gooHot, 0.26), morphAlpha),
                _alpha(pal.gooA, morphAlpha),
                _alpha(pal.gooDeep, morphAlpha),
              ],
            ).createShader(Rect.fromLTWH(-wordW / 2, top, wordW, wordH)),
        );
        morphTp.paint(canvas, origin);
        morphTp.dispose();
      }

      // Slime drips sagging from the bottom edge of the word (intensifying as it melts away).
      final dripN = lowPower ? 2 : 3;
      for (var k = 0; k < dripN; k++) {
        final h0 = hashUnit(place.index, k, line.index + 17, 0x511AE);
        final h1 = hashUnit(place.index + 7, k, line.index + 19, 0x511AE);
        final h2 = hashUnit(place.index + 13, k, line.index + 23, 0x511AE);
        final dx = (h0 - 0.5) * wordW * 0.80;
        final dw = fs * (0.046 + 0.056 * h2) * (1 + 0.65 * melt);
        final len = fs *
            (0.16 + 0.42 * h1) *
            (0.46 + 0.54 * math.min(drive, 1.25) + 0.30 * hit + 0.16 * wordEnergy + 2.1 * melt + 0.6 * (1 - enter)) *
            (reduce ? 0.36 : 1.0);
        _drawLocalDrip(canvas, dx, wordH * 0.30, len, dw, pal,
            wordAlpha * (0.72 + 0.24 * active),
            stretch * 4 + (reduce ? 0.0 : math.sin(t * 2.8 + h0 * 6.283) * 0.10));
      }

      // Active glow behind the wet letters.
      if (active > 0.02 && !lowPower) {
        final glow = _tp(
          word.display,
          fs,
          Paint()
            ..color = _alpha(pal.gooA, 0.50 * active * wordAlpha)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, fs * 0.28),
        );
        glow.paint(canvas, origin);
        glow.dispose();
      }

      // Dark wet contact shadow.
      final shadowTp = _tp(
        word.display,
        fs,
        Paint()..color = Colors.black.withValues(alpha: 0.42 * wordAlpha),
      );
      shadowTp.paint(canvas, origin + Offset(0, fs * 0.055));
      shadowTp.dispose();

      // Gooey body: album-tinted vertical gradient with a deep rim.
      final fillTp = _tp(
        word.display,
        fs,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              _alpha(pal.gooLight, 0.96 * wordAlpha),
              _alpha(pal.gooA, 0.98 * wordAlpha),
              _alpha(pal.gooB, 0.96 * wordAlpha),
              _alpha(pal.gooDeep, 0.98 * wordAlpha),
            ],
            stops: const [0.0, 0.28, 0.68, 1.0],
          ).createShader(Rect.fromLTWH(-wordW / 2, top, wordW, wordH)),
      );
      fillTp.paint(canvas, origin);
      fillTp.dispose();

      // Wet specular sheen across the top.
      final glossTp = _tp(
        word.display,
        fs,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              _alpha(pal.spec, (0.46 + 0.22 * active + 0.12 * hit) * wordAlpha),
              _alpha(pal.gooLight, 0.15 * wordAlpha),
              _alpha(pal.spec, 0),
            ],
            stops: const [0.0, 0.38, 0.58],
          ).createShader(Rect.fromLTWH(-wordW / 2, top, wordW, wordH)),
      );
      glossTp.paint(canvas, origin);
      glossTp.dispose();

      // Dark wet outline keeps the slime lip crisp on bright covers.
      final outlineTp = _tp(
        word.display,
        fs,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.1, fs * 0.050)
          ..strokeJoin = StrokeJoin.round
          ..color = _alpha(pal.gooDeep, 0.78 * wordAlpha),
      );
      outlineTp.paint(canvas, origin);
      outlineTp.dispose();

      // Small trapped gloss bubbles on the word.
      if (!lowPower) {
        final bN = reduce ? 2 : 4;
        for (var k = 0; k < bN; k++) {
          final b0 = hashUnit(k, place.index + 3, line.index + 41, 0xB0BB1E);
          final b1 = hashUnit(k + 5, place.index + 3, line.index + 43, 0xB0BB1E);
          final b2 = hashUnit(k + 9, place.index + 3, line.index + 47, 0xB0BB1E);
          final bx = (b0 - 0.5) * wordW * 0.78;
          final by = top + wordH * (0.24 + 0.50 * b1);
          final br = fs * (0.018 + 0.030 * b2) * (1 + 0.22 * hit * math.sin(t * 3 + b0 * 9));
          canvas.drawCircle(Offset(bx, by), br, Paint()..color = _alpha(pal.gooLight, 0.26 * wordAlpha));
          canvas.drawCircle(
            Offset(bx, by),
            br,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = math.max(0.6, br * 0.28)
              ..color = _alpha(pal.spec, 0.52 * wordAlpha),
          );
          canvas.drawCircle(Offset(bx - br * 0.30, by - br * 0.32), br * 0.26,
              Paint()..color = _alpha(pal.spec, 0.75 * wordAlpha));
        }
      }

      // Specular glints.
      final glintN = lowPower ? 1 : 2;
      for (var k = 0; k < glintN; k++) {
        final g0 = hashUnit(place.index, k, line.index + 73, 0x61A55);
        final g1 = hashUnit(place.index + 11, k, line.index + 79, 0x61A55);
        final gx = (g0 - 0.5) * wordW * 0.68;
        final gy = top + wordH * (0.16 + 0.18 * g1);
        final gs = fs * (0.055 + 0.035 * g1);
        canvas.save();
        canvas.translate(gx, gy);
        canvas.rotate(-0.35);
        canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: gs * 3.0, height: gs * 1.08),
            Paint()..color = _alpha(pal.spec, (0.62 + 0.22 * active) * wordAlpha));
        canvas.restore();
      }

      // Karaoke light wipe: wet bright slime spreads across the sung portion.
      final progress = age > 0 ? word.progressAt(t) : 0.0;
      if (progress > 0.001) {
        canvas.save();
        canvas.clipRect(Rect.fromLTWH(-wordW / 2 - fs * 0.14, top - fs * 0.12,
            (wordW + fs * 0.28) * progress, wordH + fs * 0.24));
        final litTp = _tp(
          word.display,
          fs,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                _alpha(pal.spec, (0.38 + 0.25 * active) * wordAlpha),
                _alpha(pal.gooLight, (0.30 + 0.22 * active) * wordAlpha),
                _alpha(pal.gooHot, 0.18 * wordAlpha),
              ],
              stops: const [0.0, 0.42, 1.0],
            ).createShader(Rect.fromLTWH(-wordW / 2, top, wordW, wordH)),
        );
        litTp.paint(canvas, origin);
        litTp.dispose();
        canvas.restore();
      }

      canvas.restore();

      // Nova-like ring and slime droplet spray when the word pops in.
      if (!reduce && age >= 0 && age < 0.46) {
        final a = clamp01(age / 0.46);
        final decay = (1 - a) * (1 - a);
        final ringR = math.max(wordW * 0.62, fs * 0.72) * (0.72 + 0.48 * easeOutCubic(a));
        canvas.drawOval(
          Rect.fromCenter(center: center, width: ringR * 2, height: fs * 0.72),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(1.2, fs * 0.038 * (1 - 0.45 * a))
            ..color = _alpha(pal.gooLight, (0.50 + 0.35 * active) * decay * wordAlpha),
        );
        final reach = easeOutCubic(a) * fs * 1.25;
        for (var k = 0; k < 8; k++) {
          final ph = k * 2.399963 + place.index * 1.3 + line.index * 0.4;
          final speed = 0.55 + 0.45 * (math.sin(k * 1.7 + place.index)).abs();
          final rr = reach * speed;
          final drop = Offset(center.dx + math.cos(ph) * rr * 1.15,
              center.dy + math.sin(ph) * rr * 0.70 - fs * 0.10);
          final dr = fs * (k % 3 == 0 ? 0.065 : 0.040) * (1 - 0.45 * a);
          canvas.drawCircle(drop, dr,
              Paint()..color = _alpha(_mix(pal.gooLight, pal.spec, 0.35), 0.86 * decay * wordAlpha));
        }
      }
    }
  }

  void _drawLocalDrip(Canvas canvas, double x, double y, double length, double width,
      _SlimePalette pal, double alpha, double wobble) {
    if (length <= 0.5 || alpha <= 0.004) return;
    final bulb = width * 0.55;
    final end = y + length;
    final path = Path()
      ..moveTo(x - width * 0.45, y - width * 0.25)
      ..quadraticBezierTo(x - width * 0.44 + wobble * 0.3, y + length * 0.48,
          x - width * 0.32 + wobble, end - bulb)
      ..cubicTo(x - width * 0.32 + wobble, end - bulb * 0.50, x - bulb * 0.92, end - bulb * 0.70,
          x - bulb, end)
      ..cubicTo(x - bulb, end + bulb * 0.92, x + bulb, end + bulb * 0.92, x + bulb, end)
      ..cubicTo(x + bulb * 0.92, end - bulb * 0.70, x + width * 0.32 + wobble, end - bulb * 0.50,
          x + width * 0.32 + wobble, end - bulb)
      ..quadraticBezierTo(x + width * 0.44 + wobble * 0.3, y + length * 0.48, x + width * 0.45,
          y - width * 0.25)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _alpha(pal.gooLight, 0.72 * alpha),
            _alpha(pal.gooA, 0.88 * alpha),
            _alpha(pal.gooB, 0.86 * alpha),
            _alpha(pal.gooDeep, 0.92 * alpha),
          ],
        ).createShader(Rect.fromLTWH(x - width, y, width * 2, end + bulb - y)),
    );
    canvas.drawCircle(
      Offset(x - bulb * 0.25, end - bulb * 0.22),
      math.max(0.6, bulb * 0.28),
      Paint()..color = _alpha(pal.spec, 0.66 * alpha),
    );
  }

  @override
  bool shouldRepaint(covariant _SlimePainter oldDelegate) =>
      oldDelegate.args.time != args.time ||
      oldDelegate.args.lineIndex != args.lineIndex ||
      oldDelegate.args.canvas != args.canvas ||
      oldDelegate.args.preview != args.preview ||
      oldDelegate.layout != layout;
}
