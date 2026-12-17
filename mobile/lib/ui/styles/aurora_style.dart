import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/album_colors.dart';
import '../../core/models.dart';
import '../color_utils.dart';
import 'effect_stage.dart';

/// Northern lights coloured by the active album or manual Color match palette. Three folded,
/// ray-textured curtains derive their primary and companion tones from the lyric highlight,
/// secondary and album background, with an album-tinted night sky, horizon haze, snow motes and
/// bloom. Every sung word sends a ripple up the curtain above it while the text wipes on with a
/// hot luminous rim.
class AuroraStage extends StatelessWidget {
  const AuroraStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: args.canvas.width,
      height: args.canvas.height,
      child: RepaintBoundary(
        child: CustomPaint(painter: _AuroraPainter(args)),
      ),
    );
  }
}

class _AuroraPainter extends CustomPainter {
  _AuroraPainter(this.args);

  final EffectStageArgs args;

  static const double _enter = 0.55;
  static const double _exit = 0.7;
  static const int _segCount = 4;
  static const int _segLevels = 3;
  static const List<double> _segFrac = [0.0, 0.07, 0.27, 0.56, 1.0];
  static const List<double> _segAlpha = [0.7, 0.42, 0.2, 0.09];
  static const List<double> _segLevel = [0.4, 0.68, 1.0];
  static const List<double> _sheetAlpha = [0.28, 0.16, 0.09];

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 1 || h <= 1) return;

    final palette = _AuroraPalette(args.colors, args.albumBackground);
    final reduce = args.settings.reduceMotion;
    final detail = reduce ? 0.52 : (args.preview ? 0.62 : 1.0);
    final sceneT = reduce ? 0.0 : args.time;
    final seed = _lyricsSeed(args.lyrics);
    final unit = (math.min(w, h) / 620).clamp(0.55, 1.4).toDouble();
    final fs = _fontSize(size);
    final layouts = _visibleLayouts(size, fs);
    final energy = _energy(args, args.time);
    final pulses = _pulses(layouts, w, unit);

    _paintSky(canvas, size, palette);
    _paintStars(canvas, size, seed, sceneT, detail, palette, unit);
    _paintHorizonHaze(canvas, size, sceneT, detail, palette, unit);
    _paintTwinkles(canvas, size, sceneT, detail, seed, palette, unit);

    const specs = [
      _CurtainSpec(hem: 0.63, height: 0.12, gain: 0.32, spacing: 10.5, rho: 0.20, salt: 3, phase: 4.2, maxRays: 70),
      _CurtainSpec(hem: 0.55, height: 0.17, gain: 0.50, spacing: 7.5, rho: 0.30, salt: 2, phase: 2.1, maxRays: 95),
      _CurtainSpec(hem: 0.43, height: 0.36, gain: 1.00, spacing: 6.0, rho: 0.45, salt: 1, phase: 0.0, maxRays: 140),
    ];
    final built = [
      for (final spec in specs)
        _buildCurtain(spec, size, sceneT, seed, unit, pulses, palette, energy, detail),
    ];
    _paintCurtains(canvas, specs, built, palette, unit, energy);

    _paintVeil(canvas, size, palette, energy, unit);
    _paintIce(canvas, size, sceneT, detail, seed, palette, unit, foreground: false);
    _paintLyrics(canvas, size, layouts, palette, fs, unit);
    _paintIce(canvas, size, sceneT, detail, seed, palette, unit, foreground: true);
  }

  double _fontSize(Size size) {
    final base = args.preview
        ? math.min(size.width * 0.085, size.height * 0.19)
        : math.min(size.width * 0.072, size.height * 0.16);
    final scale = args.preview ? 1.0 : args.settings.textScale;
    return (base * scale).clamp(11.0, 62.0).toDouble();
  }

  TextStyle _baseStyle(double fs) => TextStyle(
        fontSize: fs,
        fontFamily: args.settings.font.family,
        fontWeight: FontWeight.w700,
        height: 1.08,
      );

  // MARK: Layout

  List<_LineLayout> _visibleLayouts(Size size, double fs) {
    final lines = args.lyrics.lines;
    if (lines.isEmpty) return [];
    final current = args.lineIndex.clamp(0, lines.length - 1);
    final from = math.max(0, current - 1);
    final to = math.min(lines.length - 1, current + 1);
    final out = <_LineLayout>[];
    final t = args.time;
    for (var i = from; i <= to; i++) {
      final line = lines[i];
      final nextStart = i + 1 < lines.length ? lines[i + 1].start : null;
      final lastWordEnd = line.words.isEmpty
          ? line.end
          : line.words.map((w) => w.end).reduce(math.max);
      final lineEnd = nextStart ?? math.max(line.end, lastWordEnd);
      final leaveAt = lineEnd - _enter * 0.5;
      if (t < line.start - _enter || t >= leaveAt + _exit) continue;
      final appear = _smoothstep(line.start - _enter, line.start, t);
      final leave = _smoothstep(leaveAt, leaveAt + _exit, t);
      final presence = appear * (1 - leave);
      if (presence <= 0.002) continue;
      final shift = (1 - _outCubic(appear)) * fs * 1.25 * 0.95 -
          _outCubic(leave) * fs * 1.25 * 0.95;
      out.add(_layoutLine(line, i, size, fs, presence, shift));
    }
    out.sort((a, b) => a.index.compareTo(b.index));
    return out;
  }

  _LineLayout _layoutLine(LyricLine line, int index, Size size, double fs, double presence, double shift) {
    final style = _baseStyle(fs);
    final spaceWidth = _textWidth(' ', style);
    final maxWidth = size.width * 0.86;
    final rows = <List<_WordGeom>>[];
    var row = <_WordGeom>[];
    var cursor = 0.0;
    for (var i = 0; i < line.words.length; i++) {
      final word = line.words[i];
      final text = word.display;
      if (text.isEmpty) continue;
      final width = _textWidth(text, style);
      if (row.isNotEmpty && cursor + spaceWidth + width > maxWidth) {
        rows.add(row);
        row = <_WordGeom>[];
        cursor = 0.0;
      }
      if (row.isNotEmpty) cursor += spaceWidth;
      row.add(_WordGeom(word: word, index: i, text: text, x: cursor, y: 0, width: width));
      cursor += width;
    }
    if (row.isNotEmpty) rows.add(row);
    if (rows.isEmpty) {
      final width = _textWidth(line.displayText, style);
      if (line.displayText.isNotEmpty) {
        rows.add([_WordGeom(word: null, index: 0, text: line.displayText, x: 0, y: 0, width: width)]);
      }
    }

    final lineHeight = fs * 1.25;
    final totalHeight = rows.length * lineHeight;
    final top = size.height * 0.62 + shift - totalHeight / 2;
    final placed = <_WordGeom>[];
    for (var r = 0; r < rows.length; r++) {
      final cells = rows[r];
      final rowWidth = cells.last.x + cells.last.width;
      final x0 = (size.width - rowWidth) / 2;
      final y = top + r * lineHeight + (lineHeight - fs * 1.08) / 2;
      for (final cell in cells) {
        placed.add(cell.moveTo(x0 + cell.x, y));
      }
    }
    return _LineLayout(
      line: line,
      index: index,
      presence: presence,
      words: placed,
      lineHeight: lineHeight,
    );
  }

  double _textWidth(String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    return painter.width;
  }

  TextPainter _textPainter(String text, TextStyle style) => TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();

  // MARK: Sky and atmosphere

  void _paintSky(Canvas canvas, Size size, _AuroraPalette palette) {
    final night = palette.night;
    final midSky = _mixc(night, palette.upper, 0.10);
    final horizon = _mixc(night, palette.lower, 0.12);
    final rect = Offset.zero & size;
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [night, midSky, horizon, night],
        stops: const [0.0, 0.45, 0.78, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, paint);

    // A faint album-tinted patch near the upper centre gives the sky depth before the curtains.
    canvas.drawRect(
      rect,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(
          center: const Alignment(-0.15, -0.55),
          radius: 0.9,
          colors: [_alpha(palette.upper, 0.065), _alpha(palette.upper, 0)],
        ).createShader(rect),
    );
  }

  void _paintStars(Canvas canvas, Size size, int seed, double t, double detail, _AuroraPalette palette, double unit) {
    final w = size.width;
    final h = size.height;
    final count = (math.min(180.0, math.max(40.0, w * h / 5200)) * detail).round();
    final faint = List.generate(4, (_) => Path());
    for (var i = 0; i < count; i++) {
      final a = _hashD(i, 3, 71, seed);
      final b = _hashD(i, 5, 71, seed);
      final c = _hashD(i, 7, 71, seed);
      final m = _hashD(i, 11, 71, seed);
      final tint = _hashD(i, 13, 71, seed);
      final y = h * 0.64 * b;
      final fade = 1 - _smoothstep(0.35, 0.64, b);
      final mag = m * m * m;
      final r = math.max(0.5, (0.5 + 1.25 * mag) * unit);
      final x = a * w;
      if (mag > 0.55 && c > 0.4) {
        final cool = _mixc(const Color(0xFFD1E0FF), palette.hot, 0.34);
        final warm = _mixc(const Color(0xFFFFEDD1), palette.upper, 0.32);
        final col = _alpha(tint < 0.5 ? cool : warm, fade);
        final halo = r * 3.4;
        final rect = Rect.fromCircle(center: Offset(x, y), radius: halo);
        canvas.drawRect(
          rect,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = RadialGradient(colors: [_alpha(col, 0.24), _alpha(col, 0)]).createShader(rect),
        );
        canvas.drawCircle(Offset(x, y), r, Paint()..color = _alpha(col, 0.95));
      } else {
        final level = ((mag * 0.6 + c * 0.4) * 4 * fade).floor().clamp(0, 3);
        faint[level].addOval(Rect.fromCircle(center: Offset(x, y), radius: r));
      }
    }
    for (var level = 0; level < 4; level++) {
      canvas.drawPath(
        faint[level],
        Paint()..color = _alpha(const Color(0xFFE6EDFF), 0.22 + 0.17 * level),
      );
    }
    // Keep the static-looking sky gently alive with a handful of brighter breathing stars.
    final twinkleCount = ((w > 700 ? 26 : 18) * detail).round();
    for (var i = 0; i < twinkleCount; i++) {
      final a = _hashD(i, 8, 41, seed);
      final b = _hashD(i, 12, 41, seed);
      final c = _hashD(i, 19, 41, seed);
      final x = a * w;
      final y = h * (0.08 + 0.52 * b);
      final phase = t * (0.35 + 0.55 * c) + a * 6.283 + b * 3.1;
      final tw = math.pow(math.max(0.0, math.sin(phase)), 7).toDouble();
      if (tw <= 0.015) continue;
      final r = (0.6 + 1.15 * c * c) * unit;
      final cool = _mixc(const Color(0xFFD1E6FF), palette.hot, 0.32);
      final warm = _mixc(const Color(0xFFFFEBD1), palette.upper, 0.30);
      final col = _alpha(b < 0.55 ? cool : warm, 0.58 * tw * detail);
      canvas.drawCircle(Offset(x, y), r, Paint()..blendMode = BlendMode.plus..color = col);
      if (tw > 0.55) {
        final arm = r * 4.2;
        final glint = Paint()
          ..blendMode = BlendMode.plus
          ..color = _alpha(col, 0.38 * tw)
          ..strokeWidth = math.max(0.5, 0.65 * unit)
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset(x - arm, y), Offset(x + arm, y), glint);
        canvas.drawLine(Offset(x, y - arm), Offset(x, y + arm), glint);
      }
    }
    // A quiet dust band along the horizon keeps the lower sky from going flat.
    final band = Paint()
      ..blendMode = BlendMode.plus
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 22 * unit)
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [_alpha(palette.lower, 0), _alpha(palette.lower, 0.055 * detail), _alpha(palette.lower, 0)],
      ).createShader(Rect.fromLTWH(0, h * 0.42, w, h * 0.28));
    canvas.drawRect(Rect.fromLTWH(0, h * 0.42, w, h * 0.28), band);
  }

  void _paintHorizonHaze(Canvas canvas, Size size, double t, double detail, _AuroraPalette palette, double unit) {
    final w = size.width;
    final h = size.height;
    final y = h * 0.66;
    final rect = Rect.fromLTWH(-w * 0.1, y, w * 1.2, h * 0.24);
    canvas.drawRect(
      rect,
      Paint()
        ..blendMode = BlendMode.plus
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 24 * unit)
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _alpha(palette.lower, 0),
            _alpha(palette.lower, 0.14 * detail),
            _alpha(palette.upper, 0.07 * detail),
            _alpha(palette.lower, 0),
          ],
          stops: const [0.0, 0.42, 0.72, 1.0],
        ).createShader(rect),
    );
    final breathe = 0.5 + 0.5 * math.sin(t * 0.09 + 1.7);
    canvas.drawOval(
      Rect.fromLTWH(w * 0.12, y - h * 0.04, w * 0.76, h * 0.14),
      Paint()
        ..blendMode = BlendMode.plus
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 42 * unit)
        ..color = _alpha(palette.glow, (0.025 + 0.025 * breathe) * detail),
    );
  }

  void _paintTwinkles(Canvas canvas, Size size, double t, double detail, int seed, _AuroraPalette palette, double unit) {
    final w = size.width;
    final h = size.height;
    final count = ((w > 700 ? 26 : 18) * detail).round();
    if (count <= 0) return;
    for (var i = 0; i < count; i++) {
      final a = _hashD(i, 23, 53, seed);
      final b = _hashD(i, 29, 53, seed);
      final c = _hashD(i, 31, 53, seed);
      final x = a * w;
      final y = h * (0.08 + 0.52 * b);
      final phase = t * (0.35 + 0.55 * c) + a * 6.283 + b * 3.1;
      final tw = math.pow(math.max(0.0, math.sin(phase)), 7).toDouble();
      if (tw <= 0.015) continue;
      final r = (0.55 + 1.15 * c * c) * unit;
      final cool = _mixc(const Color(0xFFD1E6FF), palette.hot, 0.32);
      final warm = _mixc(const Color(0xFFFFEBD1), palette.upper, 0.30);
      final col = _alpha(b < 0.55 ? cool : warm, 0.55 * tw * detail);
      canvas.drawCircle(Offset(x, y), r, Paint()..blendMode = BlendMode.plus..color = col);
      if (tw > 0.55) {
        final arm = r * 4.2;
        final glint = Paint()
          ..blendMode = BlendMode.plus
          ..color = _alpha(col, 0.35 * tw)
          ..strokeWidth = math.max(0.45, 0.6 * unit)
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset(x - arm, y), Offset(x + arm, y), glint);
        canvas.drawLine(Offset(x, y - arm), Offset(x, y + arm), glint);
      }
    }
  }

  void _paintVeil(Canvas canvas, Size size, _AuroraPalette palette, double energy, double unit) {
    final w = size.width;
    final h = size.height;
    final cy = h * 0.62;
    // A soft dark pocket behind the lyric block keeps sung and unsung words legible over bright curtains.
    final pocket = Rect.fromLTWH(w * 0.10, cy - h * 0.12, w * 0.80, h * 0.24);
    canvas.drawOval(
      pocket,
      Paint()
        ..color = _alpha(_mixc(palette.night, Colors.black, 0.35), 0.34)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 26 * unit),
    );
    final rect = Rect.fromLTWH(w * 0.08, cy - h * 0.14, w * 0.84, h * 0.28);
    canvas.drawOval(
      rect,
      Paint()
        ..blendMode = BlendMode.plus
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 26 * unit)
        ..shader = RadialGradient(
          colors: [
            _alpha(palette.glow, 0.12 + 0.05 * energy),
            _alpha(palette.lower, 0.05),
            _alpha(palette.upper, 0.02),
            _alpha(palette.glow, 0),
          ],
          stops: const [0.0, 0.45, 0.72, 1.0],
        ).createShader(rect),
    );
  }

  // MARK: Curtains

  List<_Pulse> _pulses(List<_LineLayout> layouts, double w, double unit) {
    final out = <_Pulse>[];
    for (final layout in layouts) {
      for (final geom in layout.words) {
        final word = geom.word;
        if (word == null) continue;
        final age = args.time - word.start;
        if (age <= 0 || age >= 1.35) continue;
        final a = (1 - math.exp(-age / 0.04)) *
            math.exp(-age / 0.55) *
            (1 - _smoothstep(0.95, 1.35, age));
        out.add(_Pulse(x: geom.x + geom.width / 2, alpha: a, sigma: (110 + 520 * age) * unit));
      }
    }
    return out;
  }

  double _energy(EffectStageArgs a, double t) {
    final lines = a.lyrics.lines;
    if (lines.isEmpty) return 0;
    final current = a.lineIndex.clamp(0, lines.length - 1);
    var e = 0.0;
    for (var i = math.max(0, current - 1); i <= math.min(lines.length - 1, current + 1); i++) {
      for (final word in lines[i].words) {
        final age = t - word.start;
        if (age < 0 || age >= 0.55 * 6) continue;
        e += _smoothstep(0, 0.09, age) * math.exp(-age / 0.55);
      }
    }
    return 1.6 * (1 - math.exp(-e / 1.6));
  }

  _BuiltCurtain _buildCurtain(
    _CurtainSpec c,
    Size size,
    double t,
    int seed,
    double unit,
    List<_Pulse> pulses,
    _AuroraPalette palette,
    double beatEnergy,
    double detail,
  ) {
    final w = size.width;
    final h = size.height;
    final y0 = h * c.hem;
    final h0 = h * c.height;
    final baseDs = math.max(c.spacing * unit, 2.0);
    final cap = math.max(18, (c.maxRays * detail).round());
    final n = math.min((1.2 * w / baseDs).ceil(), cap);
    final ds = 1.2 * w / n;
    final seedC = (seed + c.salt * 0x9E3779B9) & 0xFFFFFFFF;
    const modes = [
      _Fold(0.042, 0.62, 0.012),
      _Fold(0.0115, 0.24, -0.03),
      _Fold(0.0017, 0.09, 0.055),
    ];

    final rays = List.generate(_segCount * _segLevels, (_) => Path());
    final hemTop = <Offset>[];
    final hemBottom = <Offset>[];
    final fringeTop = <Offset>[];
    final fringeBottom = <Offset>[];
    final base = <Offset>[];
    final tops = List.generate(3, (_) => <Offset>[]);
    final filaments = Path();

    for (var i = 0; i < n; i++) {
      final j1 = _hashD(i, c.salt, 31, seedC);
      final r2 = _hashD(i, c.salt, 37, seedC);
      final r3 = _hashD(i, c.salt, 41, seedC);
      final r4 = _hashD(i, c.salt, 43, seedC);
      final r5 = _hashD(i, c.salt, 47, seedC);
      final s = -0.10 * w + (i + 0.85 * (j1 - 0.5)) * ds;
      var x = s;
      var yh = y0;
      for (var k = 0; k < modes.length; k++) {
        final m = modes[k];
        final kappa = 2 * math.pi / (m.wavelength * w);
        final th = kappa * (s - m.speed * w * t) + c.phase * (k + 1) + c.salt * 1.3;
        x += m.amplitude * w * math.sin(th);
        yh -= m.amplitude * w * c.rho * math.cos(th);
      }
      final sx = s / w - 0.5;
      yh += h * 0.06 * sx * sx * 4 + 5 * unit * math.sin(s / w * 7.1 + t * 0.23 + c.phase);

      final patch = _smoothstep(0.12, 0.88, _valueNoise(s / w * 3.4 - t * 0.045 + c.salt * 7.7, seedC));
      final flick = _valueNoise(t * (0.32 + 0.3 * r5) + i * 17.31, (seedC + 99) & 0xFFFFFFFF);
      var swell = 0.0;
      for (final q in pulses) {
        final d = (x - q.x) / q.sigma;
        swell += q.alpha * math.exp(-d * d);
      }
      final env = 0.18 + 0.82 * patch;
      final bright = env * (0.45 + 0.85 * flick * flick) * (1 + 0.9 * swell + 0.35 * beatEnergy);
      final persp = (1 + 1.6 * (y0 - yh) / h).clamp(0.6, 1.5).toDouble();
      final rayHeight = h0 *
          (0.42 + 0.78 * r2) *
          persp *
          (0.75 + 0.25 * env) *
          (1 + 0.22 * swell + 0.16 * beatEnergy);
      final rayWidth = (1.6 + 5.5 * r3 * r3) * unit * math.min(bright, 1.8);
      final bodyHeight = h0 * persp * (0.35 + 0.65 * env) * (1 + 0.2 * swell);

      base.add(Offset(x, yh + 0.5 * unit));
      for (var k = 0; k < 3; k++) {
        final f = [0.12, 0.38, 0.8][k];
        final top = yh - bodyHeight * f * (0.6 + 0.4 * math.min(bright, 1.4));
        tops[k].add(Offset(x, top));
      }

      final bb = math.min(bright, 1.6);
      final th = (0.15 + 1.4 * bb * bb) * unit;
      hemTop.add(Offset(x, yh - th));
      hemBottom.add(Offset(x, yh + 0.4 * unit));
      fringeTop.add(Offset(x, yh + 0.4 * unit));
      fringeBottom.add(Offset(x, yh + (0.4 + 2.6 * math.min(bright, 1.4)) * unit));

      if (rayWidth <= 0.12) continue;
      final lean = -(x - w / 2) / w * 0.10;
      final level = r4 < 0.45 ? 0 : (r4 < 0.85 ? 1 : 2);
      for (var seg = 0; seg < _segCount; seg++) {
        final ya = yh - rayHeight * _segFrac[seg];
        final yb = yh - rayHeight * _segFrac[seg + 1];
        final xa = x + lean * rayHeight * _segFrac[seg];
        final xb = x + lean * rayHeight * _segFrac[seg + 1];
        final wa = rayWidth;
        final wb = seg == _segCount - 1 ? rayWidth * 0.15 : rayWidth;
        final path = rays[seg * _segLevels + level];
        path.moveTo(xa - wa / 2, ya);
        path.lineTo(xb - wb / 2, yb);
        path.lineTo(xb + wb / 2, yb);
        path.lineTo(xa + wa / 2, ya);
        path.close();
      }
      if (i % 2 == 0) {
        final fx = x + lean * rayHeight * 0.30;
        filaments.moveTo(fx, yh - 0.4 * unit);
        filaments.lineTo(fx + lean * rayHeight * 0.58, yh - rayHeight * 0.94);
      }
    }

    Path band(List<Offset> top, List<Offset> bottom) {
      final p = Path();
      if (top.isEmpty) return p;
      p.moveTo(top.first.dx, top.first.dy);
      for (var i = 1; i < top.length; i++) {
        p.lineTo(top[i].dx, top[i].dy);
      }
      for (var i = bottom.length - 1; i >= 0; i--) {
        p.lineTo(bottom[i].dx, bottom[i].dy);
      }
      p.close();
      return p;
    }

    final hem = band(hemTop, hemBottom);
    final fringe = band(fringeTop, fringeBottom);
    final sheets = [for (var k = 0; k < 3; k++) band(tops[k], base)];
    return _BuiltCurtain(
      rays: rays,
      hem: hem,
      fringe: fringe,
      sheets: sheets,
      filaments: filaments,
    );
  }

  void _paintCurtains(
    Canvas canvas,
    List<_CurtainSpec> specs,
    List<_BuiltCurtain> built,
    _AuroraPalette palette,
    double unit,
    double energy,
  ) {
    final surge = 1 + 0.55 * energy.clamp(0.0, 1.7).toDouble();
    // Pass 1: wide diffuse bloom from the sheets and hot hems.
    final glow = Paint()
      ..blendMode = BlendMode.plus
      ..style = PaintingStyle.fill
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 10 * unit);
    for (var i = 0; i < specs.length; i++) {
      final c = specs[i];
      final b = built[i];
      final gain = c.gain * palette.gain;
      final cols = palette.segSets[i % palette.segSets.length];
      final hem = palette.hemColors[i % palette.hemColors.length];
      glow.color = _alpha(hem, (0.65 * surge * gain).clamp(0.0, 1.0));
      canvas.drawPath(b.hem, glow);
      for (var k = 0; k < b.sheets.length; k++) {
        final idx = math.min(k + 1, cols.length - 1);
        glow.color = _alpha(cols[idx], (_sheetAlpha[k] * surge * gain).clamp(0.0, 1.0));
        canvas.drawPath(b.sheets[k], glow);
      }
    }

    // Pass 2: crisp rays, hem, fringe and fine field-aligned filaments.
    final fill = Paint()
      ..blendMode = BlendMode.plus
      ..style = PaintingStyle.fill;
    for (var i = 0; i < specs.length; i++) {
      final c = specs[i];
      final b = built[i];
      final gain = c.gain * palette.gain;
      final cols = palette.segSets[i % palette.segSets.length];
      final hem = palette.hemColors[i % palette.hemColors.length];
      final fringe = palette.fringeColors[i % palette.fringeColors.length];
      for (var seg = 0; seg < _segCount; seg++) {
        for (var lv = 0; lv < _segLevels; lv++) {
          fill.color = _alpha(cols[seg], (_segAlpha[seg] * _segLevel[lv] * surge * gain).clamp(0.0, 1.0));
          canvas.drawPath(b.rays[seg * _segLevels + lv], fill);
        }
      }
      fill.color = _alpha(fringe, (0.24 * surge * gain).clamp(0.0, 1.0));
      canvas.drawPath(b.fringe, fill);
      fill.color = _alpha(hem, (0.72 * surge * gain).clamp(0.0, 1.0));
      canvas.drawPath(b.hem, fill);

      final filament = Paint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.55, 0.8 * unit)
        ..strokeCap = StrokeCap.round
        ..color = _alpha(cols[0], (0.15 * surge * gain).clamp(0.0, 1.0));
      canvas.drawPath(b.filaments, filament);
    }
  }

  // MARK: Ice

  void _paintIce(
    Canvas canvas,
    Size size,
    double t,
    double detail,
    int seed,
    _AuroraPalette palette,
    double unit, {
    required bool foreground,
  }) {
    final w = size.width;
    final h = size.height;
    final count = ((foreground ? 26 : 44) * detail).round();
    if (count <= 0) return;
    for (var i = 0; i < count; i++) {
      final a = _hashD(i, foreground ? 9 : 4, 23, seed);
      final b = _hashD(i, foreground ? 15 : 6, 23, seed);
      final c = _hashD(i, foreground ? 21 : 8, 23, seed);
      final speed = (foreground ? 0.020 : 0.010) + 0.014 * c;
      final drift = (foreground ? 12.0 : 7.0) * unit * (0.4 + c);
      var x = a * w +
          math.sin(t * (0.10 + 0.08 * b) + c * 6.283) * drift +
          t * 5 * unit * (0.2 + c);
      x = x.remainder(w);
      if (x < 0) x += w;
      var y = (b * h + t * speed * h).remainder(h);
      if (y < 0) y += h;
      final r = (foreground ? 0.75 : 0.45) * (0.55 + 1.5 * c * c) * unit;
      final alpha = (foreground ? 0.26 : 0.14) * (0.45 + 0.55 * a) * detail;
      final col = _alpha(_mixc(const Color(0xFFC7E6FF), palette.lower, 0.34), alpha);
      canvas.drawCircle(Offset(x, y), r, Paint()..blendMode = BlendMode.plus..color = col);
      if (foreground && c > 0.72) {
        final halo = r * 4.5;
        canvas.drawCircle(
          Offset(x, y),
          halo,
          Paint()
            ..blendMode = BlendMode.plus
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, halo * 0.65)
            ..color = _alpha(col, 0.10),
        );
      }
    }
  }

  // MARK: Lyrics

  void _paintLyrics(
    Canvas canvas,
    Size size,
    List<_LineLayout> layouts,
    _AuroraPalette palette,
    double fs,
    double unit,
  ) {
    final style = _baseStyle(fs);
    for (final layout in layouts) {
      final presence = layout.presence;
      for (final geom in layout.words) {
        final word = geom.word;
        final age = word == null ? 1.0 : args.time - word.start;
        final on = word == null ? 1.0 : (age <= 0 ? 0.0 : 1 - math.exp(-age / 0.055));
        final progress = word?.progressAt(args.time) ?? 1.0;
        final feather = math.max(4.0, 9.0 * unit);
        final edge = geom.x + geom.width * progress + feather * on;

        final unlitColor = _alpha(args.colors.secondary.color, 0.62 * presence);
        final litColor = _alpha(args.colors.text.color, presence);
        final fullRect = Rect.fromLTWH(geom.x, geom.y, geom.width, fs * 1.08);

        final unlit = _textPainter(geom.text, style.copyWith(color: unlitColor));
        final lit = _textPainter(
          geom.text,
          style.copyWith(
            color: litColor,
            shadows: [
              Shadow(
                color: _alpha(palette.hot, 0.70 * on * presence),
                blurRadius: fs * 0.42,
              ),
              Shadow(
                color: _alpha(palette.glow, 0.55 * on * presence),
                blurRadius: fs * 0.20,
              ),
            ],
          ),
        );

        if (on <= 0 || edge < geom.x + geom.width) {
          unlit.paint(canvas, Offset(geom.x, geom.y));
        }
        if (on > 0) {
          canvas.save();
          canvas.clipRect(Rect.fromLTRB(geom.x - 4, geom.y - fs * 0.45, edge, geom.y + fullRect.height + fs * 0.45));
          lit.paint(canvas, Offset(geom.x, geom.y));
          // A second, tighter pass adds a crisp white-hot edge around the lit glyphs.
          final rim = _textPainter(
            geom.text,
            style.copyWith(
              color: _alpha(palette.hot, 0.20 * on * presence),
              shadows: [Shadow(color: _alpha(palette.hot, 0.30 * on * presence), blurRadius: fs * 0.08)],
            ),
          );
          rim.paint(canvas, Offset(geom.x, geom.y));
          canvas.restore();
        }
      }
    }
  }

  @override
  bool shouldRepaint(_AuroraPainter oldDelegate) {
    final a = oldDelegate.args;
    final b = args;
    return a.time != b.time ||
        a.lineIndex != b.lineIndex ||
        a.lyrics != b.lyrics ||
        a.colors != b.colors ||
        a.albumBackground != b.albumBackground ||
        a.canvas != b.canvas ||
        a.preview != b.preview ||
        a.settings.reduceMotion != b.settings.reduceMotion ||
        a.settings.textScale != b.settings.textScale ||
        a.settings.font != b.settings.font;
  }
}

class _LineLayout {
  const _LineLayout({
    required this.line,
    required this.index,
    required this.presence,
    required this.words,
    required this.lineHeight,
  });

  final LyricLine line;
  final int index;
  final double presence;
  final List<_WordGeom> words;
  final double lineHeight;
}

class _WordGeom {
  const _WordGeom({
    required this.word,
    required this.index,
    required this.text,
    required this.x,
    required this.y,
    required this.width,
  });

  final LyricWord? word;
  final int index;
  final String text;
  final double x;
  final double y;
  final double width;

  _WordGeom moveTo(double nx, double ny) => _WordGeom(
        word: word,
        index: index,
        text: text,
        x: nx,
        y: ny,
        width: width,
      );
}

class _CurtainSpec {
  const _CurtainSpec({
    required this.hem,
    required this.height,
    required this.gain,
    required this.spacing,
    required this.rho,
    required this.salt,
    required this.phase,
    required this.maxRays,
  });

  final double hem;
  final double height;
  final double gain;
  final double spacing;
  final double rho;
  final int salt;
  final double phase;
  final int maxRays;
}

class _Fold {
  const _Fold(this.amplitude, this.wavelength, this.speed);
  final double amplitude;
  final double wavelength;
  final double speed;
}

class _Pulse {
  const _Pulse({required this.x, required this.alpha, required this.sigma});
  final double x;
  final double alpha;
  final double sigma;
}

class _BuiltCurtain {
  const _BuiltCurtain({
    required this.rays,
    required this.hem,
    required this.fringe,
    required this.sheets,
    required this.filaments,
  });

  final List<Path> rays;
  final Path hem;
  final Path fringe;
  final List<Path> sheets;
  final Path filaments;
}

/// Aurora colors built from the active Color match palette: the album highlight is the primary
/// curtain, and the strongest distinct tone from the lyric secondary, album light or album surface
/// becomes the companion curtain. No fixed rainbow is mixed in, so an album's own colors fill the
/// sky, curtains, hems, bloom and ice. Neutral artwork stays a soft silver aurora.
class _AuroraPalette {
  _AuroraPalette(LyricColors colors, AlbumBackground? background) {
    final highlight = _opaque(colors.highlight.color);
    final secondary = _opaque(colors.secondary.color);
    final bgLight = background == null ? null : _opaque(background.light.color);
    final bgSurface = background == null ? null : _opaque(background.surface.color);
    final shadow = background == null ? const Color(0xFF050812) : _opaque(background.shadow.color);

    final hsvH = _colorHsv(highlight);
    final hsvS = _colorHsv(secondary);
    final bgHsv = <({double h, double s, double v})>[
      if (bgLight != null) _colorHsv(bgLight),
      if (bgSurface != null) _colorHsv(bgSurface),
    ];
    var primaryHue = hsvH.h;
    var primarySat = hsvH.s;
    if (primarySat < 0.12) {
      ({double h, double s, double v})? pick;
      for (final cand in bgHsv) {
        if (cand.s >= 0.12) {
          pick = cand;
          break;
        }
      }
      if (pick != null) {
        primaryHue = pick.h;
        primarySat = pick.s;
      } else if (hsvS.s >= 0.12) {
        primaryHue = hsvS.h;
        primarySat = hsvS.s;
      } else {
        primaryHue = 0.58;
        primarySat = 0.12;
      }
    }
    final colorful = primarySat >= 0.22 || hsvS.s >= 0.22 || bgHsv.any((c) => c.s >= 0.22);
    final lowerSat = colorful ? primarySat.clamp(0.62, 0.94).toDouble() : 0.12;

    // Prefer the album's own secondary or background color for the companion curtain.
    double? companionHue;
    var companionBaseSat = 0.0;
    var bestScore = -1.0;
    final candidates = <({double h, double s, double v})>[hsvS, ...bgHsv];
    for (final cand in candidates) {
      final diff = _hueDelta(primaryHue, cand.h).abs();
      final score = cand.s * (0.55 + 0.75 * diff) + 0.10 * cand.v + (diff > 0.04 ? 0.08 : 0);
      if (cand.s >= 0.10 && score > bestScore) {
        bestScore = score;
        companionHue = cand.h;
        companionBaseSat = cand.s;
      }
    }
    if (companionHue == null) {
      final shift = primaryHue < 0.5 ? 0.14 : -0.14;
      companionHue = _hueLerp(primaryHue, _wrap(primaryHue + shift), 1.0);
      companionBaseSat = colorful ? math.max(primarySat * 0.82, 0.58) : 0.08;
    }
    final cHue = companionHue;
    final companionSat = colorful ? companionBaseSat.clamp(0.58, 0.90).toDouble() : 0.10;

    lower = _hsv(primaryHue, lowerSat, 1.0);
    upper = _hsv(cHue, companionSat, 0.95);
    hot = _mixc(lower, Colors.white, 0.42);
    fringe = _hsv(cHue, (companionSat * 0.95).clamp(0.42, 0.90).toDouble(), 0.92);
    glow = _mixc(_mixc(lower, upper, 0.30), Colors.white, 0.22);

    final mid = _hsv(
      _hueLerp(primaryHue, cHue, 0.50),
      ((lowerSat + companionSat) * 0.5).clamp(0.0, 1.0).toDouble(),
      0.97,
    );
    final whiteHot = _mixc(const Color(0xFFFFFDFF), hot, 0.20);
    seg = [hot, lower, _mixc(lower, mid, 0.55), _mixc(mid, upper, 0.58)];

    // Three curtains cut from the same album colors: companion, blend and main sheet.
    segSets = [
      [
        whiteHot,
        _mixc(upper, lower, 0.35),
        _hsv(cHue, math.min(companionSat + 0.06, 1.0), 0.82),
        _mixc(upper, whiteHot, 0.25),
      ],
      [
        whiteHot,
        _mixc(lower, Colors.white, 0.08),
        _mixc(lower, upper, 0.42),
        _mixc(upper, lower, 0.25),
      ],
      seg,
    ];
    hemColors = [
      _mixc(upper, whiteHot, 0.25),
      _mixc(lower, upper, 0.45),
      _mixc(lower, whiteHot, 0.20),
    ];
    fringeColors = [
      upper,
      _mixc(upper, lower, 0.35),
      _mixc(upper, whiteHot, 0.18),
    ];

    final base = _mixc(shadow, const Color(0xFF010203), 0.55);
    final tint = _hsv(cHue, 0.55, 0.10);
    var sky = _mixc(base, tint, 0.42);
    if (sky.computeLuminance() > 0.10) sky = _mixc(sky, const Color(0xFF010203), 0.55);
    night = sky;
    gain = math.pow(0.62 / math.max(lower.computeLuminance(), 0.12), 0.5).toDouble().clamp(0.8, 1.5);
  }

  late final Color lower;
  late final Color hot;
  late final Color upper;
  late final Color fringe;
  late final Color glow;
  late final Color night;
  late final List<Color> seg;
  late final List<List<Color>> segSets;
  late final List<Color> hemColors;
  late final List<Color> fringeColors;
  late final double gain;

  static Color _hsv(double h, double s, double v) => HSVColor.fromAHSV(
        1,
        (h * 360) % 360,
        s.clamp(0.0, 1.0),
        v.clamp(0.0, 1.0),
      ).toColor();
}

({double h, double s, double v}) _colorHsv(Color c) {
  final hsv = HSVColor.fromColor(c);
  return (h: hsv.hue / 360.0, s: hsv.saturation, v: hsv.value);
}

Color _opaque(Color c) => c.withValues(alpha: 1.0);

Color _mixc(Color a, Color b, double t) => Color.lerp(a, b, t.clamp(0.0, 1.0))!;

// MARK: Deterministic helpers

int _mix32(int value) {
  var n = value & 0xFFFFFFFF;
  n = ((n ^ (n >> 16)) * 0x45D9F3B) & 0xFFFFFFFF;
  n = ((n ^ (n >> 16)) * 0x45D9F3B) & 0xFFFFFFFF;
  return (n ^ (n >> 16)) & 0xFFFFFFFF;
}

double _hashD(int a, int b, int c, int seed) {
  final h = _mix32((a * 374761393 + b * 668265263 + c * 2147483647 + seed * 1274126177) & 0xFFFFFFFF);
  return h / 4294967295.0;
}

double _valueNoise(double x, int seed) {
  final i = x.floor();
  final f = x - i;
  final u = f * f * (3 - 2 * f);
  return _hashD(i, 0, 0, seed) * (1 - u) + _hashD(i + 1, 0, 0, seed) * u;
}

int _lyricsSeed(Lyrics lyrics) {
  var h = 2166136261;
  final source = lyrics.source + (lyrics.lines.isNotEmpty ? lyrics.lines.first.text : '');
  for (final c in source.codeUnits) {
    h ^= c;
    h = (h * 16777619) & 0xFFFFFFFF;
  }
  return h;
}

double _wrap(double h) => h - h.floorToDouble();

double _hueDelta(double a, double b) {
  var d = _wrap(b - a);
  if (d > 0.5) d -= 1;
  return d;
}

double _hueLerp(double a, double b, double f) {
  final short = _hueDelta(a, b);
  final long = short > 0 ? short - 1 : short + 1;
  bool crossesOlive(double d) {
    for (var k = 1; k < 20; k++) {
      final x = _wrap(a + d * k / 20);
      if (x > 0.12 && x < 0.24) return true;
    }
    return false;
  }

  final d = crossesOlive(short) && !crossesOlive(long) ? long : short;
  return _wrap(a + d * f);
}

Color _alpha(Color c, double a) => c.withValues(alpha: a.clamp(0.0, 1.0));

double _clamp01(double x) => x.clamp(0.0, 1.0);

double _smoothstep(double e0, double e1, double x) {
  if (e1 == e0) return x < e0 ? 0 : 1;
  final t = _clamp01((x - e0) / (e1 - e0));
  return t * t * (3 - 2 * t);
}

double _outCubic(double t) {
  final u = 1 - _clamp01(t);
  return 1 - u * u * u;
}
