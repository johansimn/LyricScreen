import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../../core/style_catalog.dart';
import '../color_utils.dart';
import 'effect_stage.dart';
import 'style_paint_utils.dart';

/// Stained Glass: a grand backlit rose window fills the frame. Concentric leaded glass shards
/// are coloured from the album / colour-match palette; each sung word ignites the panes around
/// it, beams sweep the glass, lead lines sparkle on the beat, and the words sit in embossed
/// leaded glass with a springy pop reveal, karaoke light-fill and caustic halo.
///
/// Mobile twin of the macOS `StainedGlassStyle`: same ring geometry, palette rules, word timing,
/// shard ignition and pop scale. Geometry is cached per lyric timeline and canvas.
class StainedGlassStage extends StatelessWidget {
  const StainedGlassStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) {
    final layout = _layoutFor(args);
    return SizedBox(
      width: args.canvas.width,
      height: args.canvas.height,
      child: RepaintBoundary(
        child: CustomPaint(
          size: args.canvas,
          painter: _StainedGlassPainter(args, layout),
        ),
      ),
    );
  }
}

const double _enterLead = 0.55;
const double _exitTail = 0.95;
const List<double> _ringRadii = [0.10, 0.21, 0.34, 0.49, 0.66, 0.86, 1.08, 1.34];
const List<int> _ringSectors = [6, 10, 14, 18, 24, 28, 32, 38];
const int _glassSeed = 0x57A1ED;

class _Shard {
  const _Shard({
    required this.path,
    required this.center,
    required this.slot,
    required this.tone,
    required this.bias,
  });

  final Path path;
  final Offset center;
  final int slot;
  final double tone;
  final double bias;
}

class _Glint {
  const _Glint(this.x, this.y, this.phase, this.size, this.tone);
  final double x, y, phase, size, tone;
}

class _Beam {
  const _Beam(this.angle, this.halfWidth, this.phase, this.speed, this.tone, this.strength);
  final double angle, halfWidth, phase, speed, strength;
  final int tone;
}

class _Mote {
  const _Mote(this.x, this.y, this.phase, this.speed, this.size, this.tone);
  final double x, y, phase, speed, size, tone;
}

class _StainedLine {
  const _StainedLine({
    required this.index,
    required this.start,
    required this.exit,
    required this.wrapped,
  });

  final int index;
  final double start;
  final double exit;
  final WrappedLyricLine wrapped;
}

class _StainedLayout {
  const _StainedLayout({
    required this.lines,
    required this.shards,
    required this.dimPaths,
    required this.leadPath,
    required this.rings,
    required this.beams,
    required this.motes,
    required this.glints,
    required this.w,
    required this.h,
    required this.unit,
    required this.center,
    required this.radius,
    required this.fontSize,
    required this.lineHeight,
  });

  final List<_StainedLine> lines;
  final List<_Shard> shards;
  final List<Path> dimPaths;
  final Path leadPath;
  final List<Path> rings;
  final List<_Beam> beams;
  final List<_Mote> motes;
  final List<_Glint> glints;
  final double w, h, unit, fontSize, lineHeight, radius;
  final Offset center;
}

final Map<String, _StainedLayout> _stainedLayoutCache = <String, _StainedLayout>{};

double _stainedFontSize(EffectStageArgs args) {
  final w = args.canvas.width;
  final h = args.canvas.height;
  final base = args.preview ? math.min(w * 0.112, h * 0.23) : math.min(w * 0.108, h * 0.22);
  final scaled = base * (args.preview ? 1.0 : args.settings.textScale);
  return scaled.clamp(14.0, 102.0).toDouble();
}

_StainedLayout _layoutFor(EffectStageArgs args) {
  final w = args.canvas.width;
  final h = args.canvas.height;
  final fs = _stainedFontSize(args);
  final key = '${w.toStringAsFixed(1)}x${h.toStringAsFixed(1)}|${fs.toStringAsFixed(2)}|'
      '${args.settings.font.name}|${args.preview ? 1 : 0}|${identityHashCode(args.lyrics)}';
  final hit = _stainedLayoutCache[key];
  if (hit != null) return hit;

  final unit = math.max(math.min(w / 1512, h / 560), 0.18);
  final center = Offset(w * 0.5, h * 0.52);
  final dx = math.max(center.dx, w - center.dx);
  final dy = math.max(center.dy, h - center.dy);
  final radius = math.sqrt(dx * dx + dy * dy) * 1.06;
  final lineHeight = fs * 1.18;

  final stainedFamily = args.settings.font == LyricFontChoice.sfPro ? 'serif' : args.settings.font.family;
  final wrappedLines = wrapLyrics(
    args.lyrics,
    fontSize: fs,
    maxWidth: w * 0.76,
    fontFamily: stainedFamily,
    weight: FontWeight.w900,
  );
  final lines = <_StainedLine>[];
  for (var i = 0; i < wrappedLines.length; i++) {
    final wrapped = wrappedLines[i];
    final original = args.lyrics.lines[wrapped.index];
    final lastWordEnd = wrapped.lastWordEnd;
    final exit = i + 1 == wrappedLines.length
        ? math.max(original.end, lastWordEnd + 1.0)
        : math.max(original.end, lastWordEnd + 0.35);
    lines.add(_StainedLine(index: wrapped.index, start: original.start, exit: exit, wrapped: wrapped));
  }

  // Leaded rose-window shards: concentric staggered rings, with a diagonal cut through some
  // panes. Detail drops in preview so tiles keep the same silhouette at lower cost.
  final detail = args.preview ? 0.62 : 1.0;
  final dimPaths = List<Path>.generate(6, (_) => Path());
  final leadPath = Path();
  final shards = <_Shard>[];
  final seed = _glassSeed ^ w.round() ^ (h.round() << 7);

  Offset polar(double r, double a) => Offset(center.dx + math.cos(a) * r, center.dy + math.sin(a) * r);

  void addShard(List<Offset> pts, int ring, int sector, double tone, double bias) {
    if (pts.length < 3) return;
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    var cx = 0.0, cy = 0.0;
    for (final p in pts) {
      cx += p.dx;
      cy += p.dy;
    }
    for (var i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].dx, pts[i].dy);
    }
    path.close();
    final centroid = Offset(cx / pts.length, cy / pts.length);
    final slot = ((sector + ring * 2 + (tone * 4).floor()) % 6 + 6) % 6;
    shards.add(_Shard(
      path: path,
      center: centroid,
      slot: slot,
      tone: tone,
      bias: bias.clamp(0.0, 1.0).toDouble(),
    ));
    dimPaths[slot].addPath(path, Offset.zero);
    leadPath.addPath(path, Offset.zero);
  }

  var previousOuter = 0.032;
  for (var ring = 0; ring < _ringRadii.length; ring++) {
    final fullSectors = _ringSectors[ring];
    final sectors = math.max(5, (fullSectors * detail).round());
    final step = 2 * math.pi / sectors;
    final offset = ring.isEven ? 0.0 : step * 0.5;
    final rIn = ring == 0 ? 0.032 : previousOuter;
    final rOut = _ringRadii[ring];
    for (var i = 0; i < sectors; i++) {
      final a = hashUnit(ring, i, 17, seed);
      final b = hashUnit(ring, i, 53, seed);
      final c = hashUnit(ring, i, 91, seed);
      final d = hashUnit(ring, i, 127, seed);
      final e = hashUnit(ring, i, 163, seed);
      final f = hashUnit(ring, i, 199, seed);
      final a0 = offset + i * step + (a - 0.5) * step * 0.22;
      final a1 = offset + (i + 1) * step + (b - 0.5) * step * 0.22;
      final jrIn = math.max(0.012, rIn + (ring == 0 ? 0.0 : (c - 0.5) * 0.016));
      final jrOut = rOut + (d - 0.5) * 0.030;
      final p0 = polar(jrIn * radius, a0);
      final p1 = polar(jrIn * radius, a1);
      final p2 = polar(jrOut * radius, a1);
      final p3 = polar(jrOut * radius, a0);
      final radial = (jrIn + jrOut) * 0.5 / 1.34;
      final bias = radial * 0.62 + (i / sectors) * 0.38;
      final split = ring >= 2 && sectors >= 12 && (i + ring) % 3 == 0 && !args.preview;
      if (split) {
        final mid = polar((jrIn + jrOut) * 0.5 * radius, (a0 + a1) * 0.5 + (f - 0.5) * 0.06);
        addShard([p0, p1, p2, mid], ring, i, e, bias);
        addShard([p0, mid, p3], ring, i + sectors, 1 - e, bias);
      } else {
        addShard([p0, p1, p2, p3], ring, i, e, bias);
      }
    }
    previousOuter = rOut;
  }

  final rings = [0.21, 0.49, 0.86]
      .map((r) => Path()..addOval(Rect.fromCircle(center: center, radius: radius * r)))
      .toList();

  final glints = <_Glint>[];
  final glintStep = args.preview ? 4 : 3;
  for (var ri = 0; ri < _ringRadii.length; ri += 2) {
    final sectors = _ringSectors[ri];
    final step = 2 * math.pi / sectors;
    for (var i = 0; i < sectors; i += glintStep) {
      final a = hashUnit(ri, i, 73, seed);
      final b = hashUnit(ri, i, 109, seed);
      final c = hashUnit(ri, i, 139, seed);
      final angle = i * step + (a - 0.5) * step * 0.1;
      final rr = _ringRadii[ri] + (b - 0.5) * 0.02;
      final pt = polar(rr * radius, angle);
      glints.add(_Glint(pt.dx, pt.dy, c * 2 * math.pi, 0.7 + 0.8 * a, b));
    }
  }

  final reduce = args.settings.reduceMotion;
  final beamCount = reduce ? 3 : (args.preview ? 4 : 6);
  final beams = <_Beam>[];
  for (var i = 0; i < beamCount; i++) {
    final h1 = hashUnit(i, 1, 211, seed);
    final h2 = hashUnit(i, 2, 223, seed);
    final h3 = hashUnit(i, 3, 227, seed);
    final h4 = hashUnit(i, 4, 229, seed);
    beams.add(_Beam(
      i / beamCount * 2 * math.pi + (h1 - 0.5) * 0.40,
      0.050 + 0.055 * h2,
      h3 * 2 * math.pi,
      0.14 + 0.20 * h4,
      i % 3,
      0.62 + 0.38 * h1,
    ));
  }

  final moteCount = args.preview ? 20 : (reduce ? 14 : 38);
  final motes = <_Mote>[];
  for (var i = 0; i < moteCount; i++) {
    final a = hashUnit(i, 5, 233, seed);
    final b = hashUnit(i, 6, 239, seed);
    final c = hashUnit(i, 7, 241, seed);
    final d = hashUnit(i, 8, 251, seed);
    motes.add(_Mote(
      0.04 + 0.92 * a,
      0.04 + 0.92 * b,
      c * 2 * math.pi,
      0.16 + 0.36 * d,
      0.55 + 1.30 * hashUnit(i, 9, 257, seed),
      hashUnit(i, 10, 263, seed),
    ));
  }

  final layout = _StainedLayout(
    lines: lines,
    shards: shards,
    dimPaths: dimPaths,
    leadPath: leadPath,
    rings: rings,
    beams: beams,
    motes: motes,
    glints: glints,
    w: w,
    h: h,
    unit: unit,
    center: center,
    radius: radius,
    fontSize: fs,
    lineHeight: lineHeight,
  );
  _stainedLayoutCache[key] = layout;
  if (_stainedLayoutCache.length > 12) {
    _stainedLayoutCache.remove(_stainedLayoutCache.keys.first);
  }
  return layout;
}

Color _opaque(Color c) => c.withValues(alpha: 1.0);

Color _alpha(Color c, double a) => c.withValues(alpha: a.clamp(0.0, 1.0).toDouble());

Color _mix(Color a, Color b, double t) => Color.lerp(a, b, t.clamp(0.0, 1.0))!;

Color _hueShift(Color c, double degrees) {
  final hsl = HSLColor.fromColor(c);
  return hsl.withHue((hsl.hue + degrees) % 360).toColor();
}

Color _saturate(Color c, double minS, [double? value]) {
  final hsl = HSLColor.fromColor(c);
  var out = hsl.withSaturation(math.max(hsl.saturation, minS));
  if (value != null) {
    // Raise dark colours toward a vivid jewel tone while keeping very bright colours from clipping.
    final lift = value >= 1.0 ? 0.56 : 0.50 + 0.12 * value;
    out = out.withLightness(math.max(out.lightness, lift).clamp(0.0, 0.80).toDouble());
  }
  return out.toColor();
}

class _GlassPalette {
  _GlassPalette(EffectStageArgs args)
      : shadow = args.albumBackground != null
            ? _opaque(args.albumBackground!.shadow.color)
            : const Color(0xFF09080F),
        surface = args.albumBackground != null
            ? _opaque(args.albumBackground!.surface.color)
            : const Color(0xFF161221),
        light = args.albumBackground != null
            ? _opaque(args.albumBackground!.light.color)
            : const Color(0xFF857896) {
    final rawH = _opaque(args.colors.highlight.color);
    primary = _saturate(rawH, 0.62, 1.0);
    final rawSecond = _opaque(args.colors.secondary.color);
    secondary = rawSecond.computeLuminance() < 0.16
        ? _saturate(_hueShift(primary, 0.42 * 360), 0.58, 0.98)
        : _saturate(rawSecond, 0.55, 1.0);
    rose = _saturate(_hueShift(primary, -0.075 * 360), 0.60, 1.0);
    teal = _saturate(_hueShift(secondary, 0.06 * 360), 0.55, 1.0);
    gold = _mix(const Color(0xFFFFD473), primary, 0.24);
    white = const Color(0xFFFBF6EC);
    deep = _mix(shadow, const Color(0xFF050408), 0.46);
    final accent = _mix(_saturate(light, 0.45, 0.96), primary, 0.42);
    jewels = [primary, secondary, rose, teal, gold, accent];
  }

  final Color shadow, surface, light;
  late final Color deep, white, primary, secondary, rose, teal, gold;
  late final List<Color> jewels;
}

class _VisibleLine {
  const _VisibleLine({
    required this.line,
    required this.enter,
    required this.leave,
    required this.presence,
    required this.shift,
  });

  final _StainedLine line;
  final double enter, leave, presence, shift;
}

class _WordLight {
  const _WordLight({
    required this.lineIndex,
    required this.word,
    required this.wordIndex,
    required this.center,
    required this.width,
    required this.presence,
    required this.heat,
    required this.burst,
    required this.active,
    required this.age,
    required this.progress,
  });

  final int lineIndex;
  final LyricWord word;
  final int wordIndex;
  final Offset center;
  final double width, presence, heat, burst, active, age, progress;
}

class _StainedGlassPainter extends CustomPainter {
  _StainedGlassPainter(this.args, this.layout);

  final EffectStageArgs args;
  final _StainedLayout layout;

  double get _time => args.time;

  double _spring(double age, double response, double damping) {
    if (age <= 0) return 0;
    final w0 = 2 * math.pi / response;
    final wd = w0 * math.sqrt(math.max(1 - damping * damping, 1e-6));
    return 1 -
        math.exp(-damping * w0 * age) * (math.cos(wd * age) + damping * w0 / wd * math.sin(wd * age));
  }

  List<_VisibleLine> _visibleLines(double t) {
    final out = <_VisibleLine>[];
    for (final line in layout.lines) {
      final enter = smoothstep(line.start - _enterLead, line.start, t);
      final leaveAt = line.exit - _enterLead * 0.5;
      if (t < line.start - _enterLead || t >= leaveAt + _exitTail) continue;
      final leave = smoothstep(leaveAt, leaveAt + _exitTail, t);
      final presence = enter * (1 - leave);
      final shift = (1 - easeOutCubic(enter)) * layout.lineHeight * 0.42 -
          easeOutCubic(leave) * layout.lineHeight * 0.42;
      out.add(_VisibleLine(line: line, enter: enter, leave: leave, presence: presence, shift: shift));
    }
    return out;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final W = layout.w;
    final H = layout.h;
    final t = _time;
    final reduce = args.settings.reduceMotion;
    final motion = reduce ? 0.30 : 1.0;
    final u = math.max(layout.unit, 0.55);
    final pal = _GlassPalette(args);
    final fullRect = Rect.fromLTWH(0, 0, W, H);
    final cy = layout.center.dy;
    final beat = math.pow(0.5 + 0.5 * math.cos(t * 4 * math.pi), 3.0).toDouble();

    final currentIndex = args.lineIndex.clamp(0, math.max(layout.lines.length - 1, 0)).toInt();
    var energySum = 0.0;
    if (layout.lines.isNotEmpty) {
      final firstLine = currentIndex > 0 ? currentIndex - 1 : 0;
      final lastLine = math.min(layout.lines.length - 1, currentIndex + 1);
      for (var li = firstLine; li <= lastLine; li++) {
        for (final w in layout.lines[li].wrapped.words) {
          final age = t - w.word.start;
          if (age >= -0.05 && age < 2.5) {
            energySum += smoothstep(0, 0.09, age) * math.exp(-math.max(age, 0.0) / 0.42);
          }
        }
      }
    }
    final energy = math.min(1.55, 1.6 * (1 - math.exp(-energySum / 1.6)));

    final visible = _visibleLines(t);
    final lightsByLine = <List<_WordLight>>[];
    final allLights = <_WordLight>[];
    for (final v in visible) {
      final wrapped = v.line.wrapped;
      final rowTop = cy + v.shift - (wrapped.rows - 1) / 2 * layout.lineHeight;
      final rowLights = <_WordLight>[];
      for (final w in wrapped.words) {
        final origin = Offset(W * 0.5 + w.x, rowTop + w.row * layout.lineHeight);
        final center = Offset(origin.dx + w.width / 2, origin.dy);
        final age = t - w.word.start;
        final ignite = smoothstep(-0.20, 0.10, age);
        final keep = 0.52 + 0.48 * math.exp(-math.max(age, 0.0) / 1.2);
        final burst = age >= -0.06
            ? math.exp(-math.max(age, 0.0) / 0.34) * smoothstep(-0.06, 0.03, age)
            : 0.0;
        final activeEnd = math.max(w.word.end, w.word.start + 0.16);
        final active = smoothstep(-0.08, 0.06, age) * (1 - smoothstep(activeEnd, activeEnd + 0.26, t));
        final l = _WordLight(
          lineIndex: v.line.index,
          word: w.word,
          wordIndex: w.index,
          center: center,
          width: w.width,
          presence: v.presence,
          heat: ignite * keep * v.presence,
          burst: burst * v.presence,
          active: active * v.presence,
          age: age,
          progress: w.word.progressAt(t),
        );
        rowLights.add(l);
        allLights.add(l);
      }
      lightsByLine.add(rowLights);
    }

    // 1. Deep stone / dark glass ground.
    canvas.drawRect(
      fullRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [pal.deep, _mix(pal.shadow, pal.surface, 0.32), pal.deep],
        ).createShader(fullRect),
    );

    // Soft backlight behind the rose: stronger on the beat and sung words.
    final backR = math.max(W, H) * (0.56 + 0.035 * beat + 0.03 * math.min(energy, 1.2));
    canvas.drawOval(
      Rect.fromCircle(center: layout.center, radius: backR),
      Paint()
        ..shader = RadialGradient(
          colors: [
            _alpha(pal.primary, 0.12 + 0.07 * beat + 0.05 * energy),
            _alpha(pal.secondary, 0.07 + 0.04 * beat),
            _alpha(pal.secondary, 0),
          ],
        ).createShader(Rect.fromCircle(center: layout.center, radius: backR)),
    );

    // 2. Dim leaded glass: batched by jewel slot.
    final detail = args.preview ? 0.82 : 1.0;
    for (var slot = 0; slot < layout.dimPaths.length; slot++) {
      final jewel = pal.jewels[slot % pal.jewels.length];
      final dim = _alpha(_mix(_mix(pal.shadow, pal.surface, 0.28), jewel, 0.24 + 0.05 * beat), 0.90 * detail);
      canvas.drawPath(layout.dimPaths[slot], Paint()..color = dim);
    }

    // 3. Ignited shards: words light the panes around them; each arriving line also sends a
    // gentle radial wave through the window.
    final beamRX = math.max(W * 0.32, 320 * u);
    final beamRY = math.max(H * 0.25, 240 * u);
    for (final shard in layout.shards) {
      var lit = 0.0;
      for (final l in allLights) {
        if (l.heat <= 0.004 && l.burst <= 0.004) continue;
        final dx = (shard.center.dx - l.center.dx) / beamRX;
        final dy = (shard.center.dy - l.center.dy) / beamRY;
        final g = math.exp(-(dx * dx + dy * dy) * 1.55);
        lit = math.max(lit, l.heat * (0.34 + 0.66 * g) + l.burst * g * 0.42);
      }
      for (final v in visible) {
        final wave = smoothstep(v.line.start - 0.45, v.line.start + 1.0, t + shard.bias * 0.35);
        lit = math.max(lit, wave * 0.24 * v.presence);
      }
      lit = math.min(1.35, lit);
      if (lit <= 0.02) continue;
      final jewel = pal.jewels[shard.slot % pal.jewels.length];
      final glass = _mix(jewel, pal.white, 0.06 + 0.22 * math.min(lit, 1.0));
      final a = math.min(1.0, 0.18 + 0.72 * lit) * detail;
      canvas.drawPath(shard.path, Paint()..color = _alpha(glass, a));
      if (lit > 0.52) {
        canvas.drawPath(
          shard.path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.55, 1.0 * u)
            ..strokeJoin = StrokeJoin.round
            ..color = _alpha(pal.white, 0.20 * math.min(lit - 0.52, 0.6) / 0.6),
        );
      }
    }

    // 4. Beams of coloured light sweeping through the glass.
    final beamTones = [pal.primary, pal.secondary, pal.gold];
    final beamAlpha = (0.055 + 0.085 * beat + 0.055 * energy) * (args.preview ? 0.85 : 1.0);
    for (final beam in layout.beams) {
      final a = beam.angle + (reduce ? 0.0 : math.sin(t * beam.speed + beam.phase) * 0.16) * motion;
      final spread = beam.halfWidth * (1 + 0.10 * beat);
      final len = layout.radius * 1.45;
      final tipL = Offset(layout.center.dx + math.cos(a - spread) * len,
          layout.center.dy + math.sin(a - spread) * len);
      final tipR = Offset(layout.center.dx + math.cos(a + spread) * len,
          layout.center.dy + math.sin(a + spread) * len);
      final path = Path()
        ..moveTo(layout.center.dx, layout.center.dy)
        ..lineTo(tipL.dx, tipL.dy)
        ..lineTo(tipR.dx, tipR.dy)
        ..close();
      final tone = beamTones[beam.tone % beamTones.length];
      final a0 = beamAlpha * beam.strength * (reduce ? 0.75 : 1.0);
      canvas.drawPath(
        path,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = LinearGradient(
            colors: [
              _alpha(_mix(tone, pal.white, 0.22), a0 * 1.35),
              _alpha(tone, a0 * 0.62),
              _alpha(tone, 0),
            ],
          ).createShader(Rect.fromPoints(layout.center, tipR)),
      );
    }

    // 5. Lead came, structural rose rings, dust motes and glints.
    final leadPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.4, 2.35 * u)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = _alpha(pal.deep, 0.95);
    canvas.drawPath(layout.leadPath, leadPaint);
    for (final ring in layout.rings) {
      canvas.drawPath(
        ring,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(2.0, 3.6 * u)
          ..color = _alpha(pal.deep, 0.94),
      );
      canvas.drawPath(
        ring,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.6, 0.95 * u)
          ..color = _alpha(_mix(pal.gold, pal.white, 0.45), 0.10 + 0.09 * beat + 0.06 * energy),
      );
    }
    canvas.drawPath(
      layout.leadPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.45, 0.7 * u)
        ..color = _alpha(pal.white, 0.035 + 0.075 * beat + 0.04 * energy),
    );

    if (!reduce) {
      for (final mote in layout.motes) {
        final driftX = math.sin(t * mote.speed + mote.phase) * W * 0.045 * motion;
        final driftY = math.cos(t * mote.speed * 0.82 + mote.phase * 1.3) * H * 0.035 * motion;
        final x = mote.x * W + driftX;
        final y = mote.y * H + driftY;
        final tw = 0.45 + 0.55 * math.pow(math.max(0.0, math.sin(t * (0.8 + mote.speed) + mote.phase * 2.1)), 2.0).toDouble();
        final tone = beamTones[(mote.tone * (beamTones.length - 1) + 0.5).floor() % beamTones.length];
        final r = mote.size * u * (0.82 + 0.28 * tw);
        final a = (0.16 + 0.50 * energy + 0.20 * beat) * tw * motion;
        canvas.drawCircle(Offset(x, y), r, Paint()..color = _alpha(_mix(tone, pal.white, 0.5), a));
      }
    }

    for (final glint in layout.glints) {
      final tw = 0.5 + 0.5 * math.sin(t * (1.1 + glint.tone * 0.8) + glint.phase);
      final a = (0.16 + 0.46 * tw + 0.34 * beat + 0.22 * energy) * (reduce ? 0.6 : 1.0);
      final glowR = (2.4 + 3.4 * tw) * glint.size * u;
      final tone = _mix(beamTones[(glint.tone * 2.99).floor() % beamTones.length], pal.white, 0.55);
      canvas.drawCircle(
        Offset(glint.x, glint.y),
        glowR,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = RadialGradient(colors: [
            _alpha(tone, a * 0.55),
            _alpha(tone, 0),
          ]).createShader(Rect.fromCircle(center: Offset(glint.x, glint.y), radius: glowR)),
      );
      if (tw > 0.48 && !reduce) {
        final arm = (2.2 + 4.2 * tw) * glint.size * u;
        final paint = Paint()
          ..color = _alpha(tone, a * 0.72)
          ..strokeWidth = math.max(0.45, 0.72 * u)
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset(glint.x - arm, glint.y), Offset(glint.x + arm, glint.y), paint);
        canvas.drawLine(Offset(glint.x, glint.y - arm), Offset(glint.x, glint.y + arm), paint);
      }
    }

    // 6. Vignette pulls the eye to the lit glass and keeps the words crisp.
    final vignetteR = math.max(W, H) * 0.78;
    canvas.drawRect(
      fullRect,
      Paint()
        ..shader = RadialGradient(
          colors: [_alpha(pal.deep, 0), _alpha(pal.deep, 0.32), _alpha(pal.deep, 0.68)],
          stops: const [0.42, 0.78, 1.0],
        ).createShader(Rect.fromCircle(center: layout.center, radius: vignetteR)),
    );

    canvas.drawRect(fullRect, Paint()..color = _alpha(pal.deep, 0.52));

    // 7. Focused cathedral sunbeams aiming from the rose heart onto active lit words.
    for (final l in allLights) {
      if ((l.active <= 0.04 && l.burst <= 0.04) || l.presence <= 0.01) continue;
      final s = math.min(1.0, l.active * 0.22 + l.burst * 0.30) * l.presence;
      final dx = l.center.dx - layout.center.dx;
      final dy = l.center.dy - layout.center.dy;
      final dist = math.sqrt(dx * dx + dy * dy);
      final baseAng = math.atan2(dy, dx);
      final span = (l.width / math.max(40.0, dist + 120.0)).clamp(0.22, 0.55).toDouble();
      final len = math.max(dist + layout.fontSize * 3.5, layout.radius * 0.85);
      final cone = Path()
        ..moveTo(layout.center.dx, layout.center.dy)
        ..lineTo(layout.center.dx + math.cos(baseAng - span) * len, layout.center.dy + math.sin(baseAng - span) * len)
        ..lineTo(layout.center.dx + math.cos(baseAng + span) * len, layout.center.dy + math.sin(baseAng + span) * len)
        ..close();
      canvas.drawPath(
        cone,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = RadialGradient(
            colors: [
              _alpha(_mix(pal.gold, pal.white, 0.35), math.min(1.0, s * 0.54)),
              _alpha(pal.primary, math.min(1.0, s * 0.28)),
              Colors.transparent,
            ],
          ).createShader(Rect.fromCircle(center: layout.center, radius: len)),
      );
    }

    // 8. Words crafted out of faceted backlit cathedral stained glass & soldered lead cames.
    final fs = layout.fontSize;
    final wordFontFamily = args.settings.font == LyricFontChoice.sfPro ? 'serif' : args.settings.font.family;
    final unlitInk = _mix(_mix(pal.light, pal.primary, 0.20), pal.white, 0.36);
    final litColor = _mix(_mix(pal.primary, pal.white, 0.76), pal.gold, 0.18);

    for (var vi = 0; vi < visible.length; vi++) {
      final v = visible[vi];
      final lineLights = lightsByLine[vi];
      if (lineLights.isEmpty || v.presence <= 0.004) continue;
      final presence = v.presence;
      // Use the measured wrapped row extent for the scrim.
      double minX = double.infinity, maxX = -double.infinity;
      for (final w in v.line.wrapped.words) {
        minX = math.min(minX, w.x);
        maxX = math.max(maxX, w.x + w.width);
      }
      final blockW = math.max((maxX - minX) * 0.80, fs * 5.4);
      final blockCenter = Offset(W * 0.5, cy + v.shift);
      final scrimRect = Rect.fromCenter(center: blockCenter, width: blockW * 2, height: fs * 4.0);
      canvas.drawOval(
        scrimRect,
        Paint()
          ..shader = RadialGradient(colors: [
            _alpha(pal.deep, 0.76 * presence),
            _alpha(pal.deep, 0.38 * presence),
            _alpha(pal.deep, 0),
          ]).createShader(Rect.fromCircle(center: blockCenter, radius: blockW)),
      );

      for (final l in lineLights) {
        final strength = l.heat * 0.26 + l.burst * 0.50 + l.active * 0.22;
        if (strength <= 0.01) continue;
        final haloR = math.max(l.width * 0.92, fs * 2.15);
        final haloCol = _mix(pal.primary, pal.white, 0.22 + 0.18 * l.active);
        canvas.drawOval(
          Rect.fromCenter(center: l.center, width: haloR * 2, height: haloR * 1.44),
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = RadialGradient(colors: [
              _alpha(haloCol, strength * 0.62),
              _alpha(pal.gold, strength * 0.20),
              _alpha(pal.gold, 0),
            ]).createShader(Rect.fromCircle(center: l.center, radius: haloR)),
        );
      }

      for (final l in lineLights) {
        final assembled = reduce ? 1.0 : smoothstep(-0.52, -0.035, l.age);
        final broken = reduce ? 0.0 : v.leave;
        final alpha = l.presence * smoothstep(0.62, 1, assembled) * (1 - smoothstep(0, 0.29, broken));
        if (!reduce && ((assembled > 0 && assembled < 1) || broken > 0)) {
          // Reuse one text mask per word. Each triangular clip carries an actual
          // slice of the letterforms into position, then falls under gravity.
          final fade = l.presence * (broken > 0 ? smoothstep(0, 0.11, broken) : 1 - smoothstep(0.83, 1, assembled));
          final glass = _mix(pal.jewels[l.wordIndex % pal.jewels.length], pal.white, 0.55);
          final mask = TextPainter(
            text: TextSpan(text: l.word.display, style: TextStyle(fontFamily: wordFontFamily,
              fontSize: fs, height: 1.1, fontWeight: FontWeight.w900, color: _alpha(glass, fade))),
            textDirection: TextDirection.ltr, maxLines: 1,
          )..layout();
          final count = (mask.width / math.max(1.0, fs * 0.55)).ceil().clamp(2, args.preview ? 5 : 12);
          final step = mask.width / count;
          final rect = Rect.fromLTWH(-mask.width/2, -mask.height/2, mask.width, mask.height);
          for (var k = 0; k < count * 2; k++) {
            final seed = l.lineIndex * 101 + l.wordIndex;
            final spin = hashUnit(k, seed, 71, _glassSeed) * 2 - 1;
            final angle = hashUnit(k, seed, 73, _glassSeed) * math.pi * 2;
            final distance = (1 - assembled) * (0.5 + 0.5 * spin.abs());
            final dx = math.cos(angle) * distance * W * 0.52 + spin * broken * fs * 3;
            final dy = math.sin(angle) * distance * H * 0.45 + fs * (broken * broken * 7 - broken * 1.9);
            final x = rect.left + (k ~/ 2) * step;
            final a = Offset(x, rect.top);
            final b = Offset(x + step, rect.bottom);
            final shard = Path()..addPolygon([a, b, k.isEven ? Offset(a.dx,b.dy) : Offset(b.dx,a.dy)], true);
            final ink = pal.jewels[(k + seed) % pal.jewels.length];
            canvas.save();
            canvas.translate(l.center.dx + dx, l.center.dy + dy);
            canvas.rotate(spin * (distance * 1.7 + broken * 2.5));
            canvas.clipPath(shard);
            canvas.drawPath(shard, Paint()..color = _alpha(ink, fade * 0.28));
            mask.paint(canvas, rect.topLeft);
            canvas.restore();
          }
          mask.dispose();
        }
        if (alpha <= 0.004) continue;
        final display = l.word.display;
        final springPop = _spring(l.age + 0.16, 0.34, 0.56);
        final scale = (0.72 + 0.30 * springPop + 0.10 * l.active + 0.04 * l.burst).clamp(0.68, 1.24).toDouble();
        final on = smoothstep(-0.12, 0.08, l.age);

        List<TextPainter> painters = [];
        TextPainter tp({Color? color, Paint? foreground, double height = 1.1}) {
          final painter = TextPainter(
            text: TextSpan(
              text: display,
              style: TextStyle(
                fontSize: fs,
                height: height,
                fontFamily: wordFontFamily,
                fontWeight: FontWeight.w900,
                color: foreground == null ? color : null,
                foreground: foreground,
              ),
            ),
            textDirection: TextDirection.ltr,
            maxLines: 1,
          )..layout();
          painters.add(painter);
          return painter;
        }

        canvas.save();
        canvas.translate(l.center.dx, l.center.dy);
        canvas.scale(scale);
        canvas.translate(-l.center.dx, -l.center.dy);

        final unlitTp = tp(color: _alpha(unlitInk, 0.90 * alpha));
        final wordW = unlitTp.width;
        final wordH = unlitTp.height;
        final left = l.center.dx - wordW / 2;
        final top = l.center.dy - wordH / 2;

        // Contact shadow and bright embossed glass body outlined in dark leading.
        final shadowTp = tp(color: _alpha(pal.deep, 0.80 * alpha));
        shadowTp.paint(canvas, Offset(left, top + fs * 0.06));
        final outlineTp = tp(
          color: _alpha(pal.deep, 0.96 * alpha),
          foreground: Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(1.6, fs * 0.085)
            ..strokeJoin = StrokeJoin.round
            ..color = _alpha(pal.deep, 0.96 * alpha),
        );
        outlineTp.paint(canvas, Offset(left, top));
        // Faceted mosaic stained-glass interior & internal soldered lead cames masked to glyph shapes!
        final halfH = wordH * 0.54;
        final paneCount = math.max(3, display.length);
        final sliceW = wordW / paneCount;
        final wordLayerBounds = Rect.fromLTWH(left - fs * 0.4, top - fs * 0.3, wordW + fs * 0.8, wordH + fs * 0.6);
        final leadCamePath = Path();
        canvas.saveLayer(wordLayerBounds, Paint());
        final maskTp = tp(color: Colors.white.withValues(alpha: alpha));
        maskTp.paint(canvas, Offset(left, top));
        for (var pi = 0; pi < paneCount; pi++) {
          final px0 = left + pi * sliceW - fs * 0.03;
          final px1 = left + (pi + 1) * sliceW + fs * 0.03;
          final ha = hashUnit(l.lineIndex, l.wordIndex * 29 + pi, 0x91A5, _glassSeed);
          final hb = hashUnit(l.lineIndex, l.wordIndex * 31 + pi, 0x91A6, _glassSeed);
          final hc = hashUnit(l.lineIndex, l.wordIndex * 37 + pi, 0x91A7, _glassSeed);
          final midX = px0 + (px1 - px0) * (0.36 + 0.28 * ha);
          final midY = l.center.dy + (hb - 0.5) * halfH * 0.52;
          final apex = Offset(midX + (hc - 0.5) * (px1 - px0) * 0.26, l.center.dy - halfH);
          final nadir = Offset(midX - (hc - 0.5) * (px1 - px0) * 0.26, l.center.dy + halfH);
          final leftShoulder = Offset(px0, midY - halfH * (0.28 + 0.16 * ha));
          final rightShoulder = Offset(px1, midY - halfH * (0.22 + 0.16 * hc));
          final leftKnee = Offset(px0, midY + halfH * (0.26 + 0.14 * hb));
          final rightKnee = Offset(px1, midY + halfH * (0.22 + 0.16 * ha));
          final tlC = Offset(px0, l.center.dy - halfH);
          final trC = Offset(px1, l.center.dy - halfH);
          final blC = Offset(px0, l.center.dy + halfH);
          final brC = Offset(px1, l.center.dy + halfH);
          final centerPt = Offset(midX, midY);
          leadCamePath
            ..moveTo(tlC.dx, tlC.dy)
            ..lineTo(leftShoulder.dx, leftShoulder.dy)
            ..moveTo(apex.dx, apex.dy)
            ..lineTo(leftShoulder.dx, leftShoulder.dy)
            ..lineTo(rightKnee.dx, rightKnee.dy)
            ..lineTo(nadir.dx, nadir.dy)
            ..moveTo(apex.dx, apex.dy)
            ..lineTo(centerPt.dx, centerPt.dy)
            ..lineTo(nadir.dx, nadir.dy)
            ..moveTo(rightShoulder.dx, rightShoulder.dy)
            ..lineTo(leftKnee.dx, leftKnee.dy);
          final facets = <List<Offset>>[
            [tlC, apex, leftShoulder],
            [apex, centerPt, leftShoulder],
            [apex, trC, rightShoulder],
            [apex, rightShoulder, centerPt],
            [leftShoulder, centerPt, leftKnee],
            [rightShoulder, rightKnee, centerPt],
            [leftKnee, centerPt, nadir, blC],
            [centerPt, rightKnee, brC, nadir],
          ];
          final paneCenter = (pi + 0.5) / paneCount;
          final cellLit = on * clamp01((l.progress * 1.18 - paneCenter * 0.52 + 0.14) / 0.42);
          for (var qi = 0; qi < facets.length; qi++) {
            final pts = facets[qi];
            final qp = Path()..moveTo(pts[0].dx, pts[0].dy);
            for (final pt in pts.skip(1)) {
              qp.lineTo(pt.dx, pt.dy);
            }
            qp.close();
            final jewel = pal.jewels[(l.wordIndex + pi * 2 + qi * 3) % pal.jewels.length];
            final tone = 0.40 + 0.60 * ((ha + hb + qi * 0.21) % 1.0);
            final dormant = _mix(_mix(jewel, pal.white, 0.30 + 0.16 * tone), pal.deep, 0.16);
            final sunLit = _mix(_mix(jewel, pal.white, 0.62 * tone + 0.18 * l.active), pal.gold, 0.22 * l.burst);
            final col = _mix(dormant, sunLit, math.min(1.0, 0.18 * on + 0.82 * cellLit));
            canvas.drawPath(qp, Paint()..blendMode = BlendMode.srcATop..color = _alpha(col, alpha));
          }
        }
        canvas.drawPath(
          leadCamePath,
          Paint()
            ..blendMode = BlendMode.srcATop
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.8, fs * 0.032)
            ..color = _alpha(pal.deep, 0.88 * alpha),
        );
        canvas.restore();

        final baseWashTp = tp(color: _alpha(unlitInk, 0.12 * alpha));
        baseWashTp.paint(canvas, Offset(left, top));
        final leadStroke = tp(
          foreground: Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(1.3, fs * 0.068)
            ..strokeJoin = StrokeJoin.round
            ..color = _alpha(pal.deep, 0.94 * alpha),
        );
        leadStroke.paint(canvas, Offset(left, top));

        if (on > 0.005) {
          final lit = _mix(litColor, pal.white, 0.16 * l.active + 0.10 * l.burst);
          final feather = math.max(4.0, fs * 0.15);
          final edge = left - feather + (wordW + feather * 2) * l.progress;
          canvas.save();
          canvas.clipRect(Rect.fromLTRB(
            left - feather * 2,
            top - fs * 0.35,
            edge,
            top + wordH + fs * 0.35,
          ));
          final glowTp = tp(
            foreground: Paint()
              ..color = _alpha(lit, math.min(1.0, 0.44 * l.heat + 0.56 * l.burst + 0.28 * l.active) * alpha)
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(2.0, fs * 0.18)),
          );
          glowTp.paint(canvas, Offset(left, top));
          final bevelTp = tp(
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = math.max(0.55, fs * 0.026)
              ..strokeJoin = StrokeJoin.round
              ..color = _alpha(
                _mix(lit, pal.white, 0.42),
                (0.28 + 0.44 * l.active + 0.34 * l.burst) * alpha,
              ),
          );
          bevelTp.paint(canvas, Offset(left, top));
          canvas.restore();
        }

        // Ignition sparks fan out from the word when it is sung.
        if (!reduce && l.age >= 0 && l.age < 0.68) {
          final a = clamp01(l.age / 0.68);
          final fade = (1 - a) * (1 - a) * alpha;
          final reach = easeOutCubic(a) * math.max(wordW * 0.62, fs * 1.20);
          final sparkCol = _alpha(_mix(pal.gold, pal.white, 0.55), fade);
          for (var k = 0; k < 10; k++) {
            final ha = hashUnit(k, l.wordIndex + l.lineIndex * 17, 151, _glassSeed);
            final hb = hashUnit(k, l.wordIndex + l.lineIndex * 17, 157, _glassSeed);
            final hc = hashUnit(k, l.wordIndex + l.lineIndex * 17, 163, _glassSeed);
            final ang = k * 2 * math.pi / 10 + ha * 0.5 + l.lineIndex * 0.3;
            final dist = reach * (0.55 + 0.45 * hb);
            final p0 = Offset(
              l.center.dx + math.cos(ang) * dist,
              l.center.dy + math.sin(ang) * dist * 0.72,
            );
            final pr = (k % 3 == 0 ? 0.20 : 0.11) * fs * 0.20 * (0.6 + 0.6 * hc);
            canvas.drawCircle(p0, pr, Paint()..color = sparkCol);
          }
          final ringR = fs * (0.55 + 1.75 * easeOutCubic(a));
          canvas.drawOval(
            Rect.fromCenter(center: l.center, width: ringR * 2, height: ringR * 1.24 * scale),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = math.max(0.9, fs * 0.035)
              ..color = _alpha(_mix(pal.gold, pal.white, 0.35), 0.55 * fade),
          );
        }

        canvas.restore();
        for (final p in painters) {
          p.dispose();
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StainedGlassPainter oldDelegate) {
    return oldDelegate.args.time != args.time ||
        oldDelegate.args.lineIndex != args.lineIndex ||
        oldDelegate.args.colors != args.colors ||
        oldDelegate.args.albumBackground != args.albumBackground ||
        oldDelegate.args.canvas != args.canvas ||
        oldDelegate.args.preview != args.preview ||
        oldDelegate.args.settings.reduceMotion != args.settings.reduceMotion ||
        oldDelegate.args.settings.textScale != args.settings.textScale ||
        oldDelegate.args.settings.font != args.settings.font ||
        oldDelegate.layout != layout;
  }
}
