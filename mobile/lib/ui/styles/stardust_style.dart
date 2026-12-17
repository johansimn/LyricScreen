import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../color_utils.dart';
import 'effect_stage.dart';

/// Stardust: a living cosmic dust field. Depth-sorted stars, volumetric nebula haze and lens
/// bokeh sit behind the lyric grains. Every grain of a word orbits in from loose dust, condenses
/// onto the real glyphs (masked from a jittered particle field in the selected font), shimmers
/// and lights left-to-right with the voice, then lifts into a spiral breeze when the line ends.
class StardustStage extends StatelessWidget {
  const StardustStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: args.canvas.width,
      height: args.canvas.height,
      child: RepaintBoundary(
        child: CustomPaint(
          size: args.canvas,
          painter: _StardustPainter(args),
        ),
      ),
    );
  }
}

// Layout cache: measuring every line of a song is expensive, while the geometry is fixed for a
// given song, canvas width, font size, font family and preview state.
final Map<String, _StardustLayout> _stardustLayoutCache = {};

class _StardustLayout {
  _StardustLayout({
    required this.lines,
    required this.fontSize,
    required this.lineHeight,
    required this.spaceWidth,
  });

  final List<_StardustLine> lines;
  final double fontSize;
  final double lineHeight;
  final double spaceWidth;
}

class _StardustLine {
  _StardustLine({
    required this.index,
    required this.line,
    required this.start,
    required this.end,
    required this.lastWordEnd,
    required this.words,
    required this.rows,
  });

  final int index;
  final LyricLine line;
  final double start;
  final double end;
  final double lastWordEnd;
  final List<_StardustWord> words;
  final int rows;

  double get dissolveStart => math.min(end, math.max(lastWordEnd - 0.1, end - 0.4));
}

class _StardustWord {
  _StardustWord({
    required this.word,
    required this.index,
    required this.x,
    required this.width,
    required this.row,
    required this.painter,
  });

  final LyricWord word;
  final int index;
  final double x;
  final double width;
  final int row;
  final TextPainter painter;
}

class _StardustPainter extends CustomPainter {
  _StardustPainter(this.args);

  final EffectStageArgs args;

  static const double _enter = 1.4;
  static const double _push = 0.85;
  static const double _blowTime = 1.25;
  static const double _blowSpread = 0.45;
  static const int _temps = 3;
  static const int _levels = 8;

  double get _time => args.time;

  @override
  void paint(Canvas canvas, Size size) {
    final lyrics = args.lyrics;
    if (lyrics.lines.isEmpty) return;

    final fs = _fontSize(size);
    final layout = _layoutFor(size, fs);
    if (layout.lines.isEmpty) return;

    final t = _time;
    final last = _lastLine(layout.lines, t);
    if (last < 0) return;

    final stage = <_StardustLine>[];
    var sceneVis = 0.0;
    for (var j = math.max(0, last - 4); j <= last; j++) {
      final l = layout.lines[j];
      final ds = l.dissolveStart;
      if (t < l.start - _enter || t > ds + _blowSpread + _blowTime + 0.05) continue;
      stage.add(l);
      final entry = _smoothstep(l.start - _enter, l.start - _enter + 1.0, t);
      final exit = _smoothstep(ds, ds + 1.7, t);
      sceneVis = math.max(sceneVis, entry * (1 - exit));
    }
    if (stage.isEmpty) return;

    final reduce = args.settings.reduceMotion;
    final motion = reduce ? 0.28 : 1.0;
    final detail = args.preview ? 0.62 : (reduce ? 0.58 : 1.0);
    final w = size.width;
    final h = size.height;
    final unit = math.max(math.min(w / 1512, h / 560), 0.16);
    final cy = h * 0.5;

    final white = Colors.white;
    final warm = const Color(0xFFFFD4A3);
    final cool = const Color(0xFFB3D4FF);
    final textCol = args.colors.text.color;
    final flare = _saturate(args.colors.highlight.color);
    final unlitCol = [
      _mix(textCol, cool, 0.22),
      textCol,
      _mix(textCol, warm, 0.20),
    ];
    final litCol = [
      _mix(_mix(flare, white, 0.55), cool, 0.12),
      _mix(flare, white, 0.50),
      _mix(_mix(flare, white, 0.42), warm, 0.14),
    ];
    final bokehBase = args.albumBackground == null
        ? _mix(flare, white, 0.35)
        : _mix(args.albumBackground!.light.color, flare, 0.50);
    final nebulaA = args.albumBackground == null
        ? _mix(flare, cool, 0.35)
        : _mix(args.albumBackground!.light.color, flare, 0.35);
    final nebulaB = args.albumBackground == null
        ? _mix(flare, warm, 0.25)
        : _mix(args.albumBackground!.surface.color, flare, 0.28);

    final seed = _songSeed();

    // A soft gravitational well behind every forming word gives the dust somewhere to fall into.
    _paintNebula(canvas, size, cy, t, motion, sceneVis, detail, nebulaA, nebulaB);
    _paintStars(canvas, size, cy, t, motion, sceneVis, detail, unit, seed, white, cool);
    _paintBokeh(canvas, size, cy, t, motion, sceneVis, detail, unit, seed, bokehBase, warm, cool);

    // Oldest lines first so the new line settles on top.
    for (final line in stage) {
      final lift = _liftFor(layout, line, t);
      final lineAppear = _smoothstep(line.start - _enter, line.start - _enter + 1.0, t);
      if (lineAppear <= 0.001) continue;
      for (final word in line.words) {
        _paintWord(
          canvas: canvas,
          size: size,
          fs: fs,
          line: line,
          word: word,
          lift: lift,
          lineAppear: lineAppear,
          t: t,
          cy: cy,
          unit: unit,
          motion: motion,
          detail: detail,
          seed: seed,
          textCol: textCol,
          highlight: flare,
          warm: warm,
          cool: cool,
          white: white,
          unlitCol: unlitCol,
          litCol: litCol,
        );
      }
    }

    _paintVignette(canvas, size);
  }

  double _fontSize(Size size) {
    final base = args.preview
        ? math.min(size.width * 0.100, size.height * 0.20)
        : math.min(size.width * 0.085, size.height * 0.17);
    final scale = args.preview ? 1.0 : args.settings.textScale;
    return (base * scale).clamp(13.0, 72.0).toDouble();
  }

  int _songSeed() {
    final hex = args.colors.highlight.hex.replaceFirst('#', '');
    final palette = int.tryParse(hex, radix: 16) ?? 0;
    return ((args.lyrics.lines.length * 977) ^ palette ^ 0x51A7) & 0x7fffffff;
  }

  _StardustLayout _layoutFor(Size size, double fs) {
    final key = '${identityHashCode(args.lyrics)}|${size.width.round()}|'
        '${fs.toStringAsFixed(1)}|${args.settings.font.name}|${args.preview}';
    final hit = _stardustLayoutCache[key];
    if (hit != null) return hit;

    final style = TextStyle(
      fontSize: fs,
      fontFamily: args.settings.font.family,
      fontWeight: FontWeight.w700,
      height: 1.0,
      color: Colors.white,
    );
    final spaceTp = TextPainter(
      text: TextSpan(text: ' ', style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    final space = spaceTp.width;
    spaceTp.dispose();
    final maxRow = size.width * (args.preview ? 0.78 : 0.74);
    final lineHeight = fs * 1.3;

    final lines = <_StardustLine>[];
    for (var li = 0; li < args.lyrics.lines.length; li++) {
      final line = args.lyrics.lines[li];
      final sourceWords = line.words.isNotEmpty
          ? line.words
          : <LyricWord>[
              LyricWord(text: line.displayText, start: line.start, end: line.end),
            ];
      if (sourceWords.isEmpty) continue;

      final painters = <TextPainter>[];
      final widths = <double>[];
      for (final word in sourceWords) {
        final label = word.display.isEmpty ? ' ' : word.display;
        final tp = TextPainter(
          text: TextSpan(text: label, style: style),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        painters.add(tp);
        widths.add(tp.width);
      }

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

      final placed = List<_StardustWord?>.filled(sourceWords.length, null);
      for (var r = 0; r < rows.length; r++) {
        final row = rows[r];
        final total = row.fold<double>(0, (sum, i) => sum + widths[i]) +
            space * math.max(0, row.length - 1);
        var x = -total / 2;
        for (final i in row) {
          placed[i] = _StardustWord(
            word: sourceWords[i],
            index: i,
            x: x,
            width: widths[i],
            row: r,
            painter: painters[i],
          );
          x += widths[i] + space;
        }
      }

      final lastEnd = sourceWords.last.end;
      var end = line.end;
      if (li + 1 == args.lyrics.lines.length) {
        end = math.max(end, lastEnd + 1.0);
      }
      lines.add(_StardustLine(
        index: li,
        line: line,
        start: line.start,
        end: math.max(end, lastEnd),
        lastWordEnd: lastEnd,
        words: placed.whereType<_StardustWord>().toList(),
        rows: rows.length,
      ));
    }

    final out = _StardustLayout(
      lines: lines,
      fontSize: fs,
      lineHeight: lineHeight,
      spaceWidth: space,
    );
    if (_stardustLayoutCache.length > 8) {
      _stardustLayoutCache.remove(_stardustLayoutCache.keys.first);
    }
    _stardustLayoutCache[key] = out;
    return out;
  }

  int _lastLine(List<_StardustLine> lines, double t) {
    var lo = 0;
    var hi = lines.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (lines[mid].start - _enter <= t) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo - 1;
  }

  double _liftFor(_StardustLayout layout, _StardustLine line, double t) {
    var lift = 0.0;
    final pos = line.index;
    for (var j = 1; j <= 4; j++) {
      final nextPos = pos + j;
      if (nextPos >= layout.lines.length) break;
      final prevRows = layout.lines[nextPos - 1].rows.toDouble();
      final nextRows = layout.lines[nextPos].rows.toDouble();
      final d = (prevRows + nextRows) / 2 * layout.lineHeight;
      lift += d * _easeInOutCubic((t - (layout.lines[nextPos].start - _push - 0.05)) / _push);
    }
    return lift;
  }

  void _paintNebula(Canvas canvas, Size size, double cy, double t, double motion, double vis,
      double detail, Color nebulaA, Color nebulaB) {
    final w = size.width;
    final h = size.height;
    final seed = _songSeed();
    final count = detail < 0.7 ? 3 : 4;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (var i = 0; i < count; i++) {
      final a = _rnd(i, 701, 4, seed);
      final b = _rnd(i, 702, 4, seed);
      final c = _rnd(i, 703, 4, seed);
      final d = _rnd(i, 704, 4, seed);
      final e = _rnd(i, 705, 4, seed);
      final r = (w * (0.22 + 0.22 * c) + h * 0.1) * (args.preview ? 1.0 : 1.15);
      final drift = t * (0.008 + 0.012 * d) * motion;
      final x = w * (0.12 + 0.76 * a) + math.sin(drift + e * 9) * w * 0.06;
      final y = cy + (b - 0.5) * h * 0.55 + math.cos(drift * 0.8 + c * 7) * h * 0.04;
      final tint = i.isEven ? nebulaA : nebulaB;
      final alpha = (0.045 + 0.050 * e) * vis * (args.preview ? 0.72 : 1.0);
      final paint = Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(Offset(x, y), r, [
          tint.withValues(alpha: alpha * 0.9),
          tint.withValues(alpha: alpha * 0.55),
          tint.withValues(alpha: alpha * 0.18),
          tint.withValues(alpha: 0),
        ], const [0.0, 0.35, 0.72, 1.0]);
      canvas.drawCircle(Offset(x, y), r, paint);
    }
    canvas.restore();
  }

  void _paintStars(Canvas canvas, Size size, double cy, double t, double motion, double vis,
      double detail, double unit, int seed, Color white, Color cool) {
    final w = size.width;
    final h = size.height;
    final count = (220 * detail).round();
    final paths = List<Path>.generate(4, (_) => Path());
    for (var i = 0; i < count; i++) {
      final a = _rnd(i, 811, 5, seed);
      final b = _rnd(i, 812, 5, seed);
      final c = _rnd(i, 813, 5, seed);
      final d = _rnd(i, 814, 5, seed);
      final e = _rnd(i, 815, 5, seed);
      final g = _rnd(i, 816, 5, seed);
      final depth = math.min(2, (e * 3).floor());
      final speed = (0.8 + 2.8 * d) * motion;
      final span = w + 40;
      var x = ((a * span + t * speed * unit) % span) - 20;
      if (x < -20) x += span;
      final y = cy +
          (b - 0.5) * h * 1.05 +
          math.sin(t * (0.12 + 0.2 * c) * motion + g * 18) * (2 + 4 * depth.toDouble()) * unit;
      final twinkle = 0.55 + 0.45 * math.sin(t * (0.9 + 2.1 * d) * motion + c * 37);
      final alpha = (0.12 + 0.38 * c) * twinkle * vis * (0.55 + 0.15 * depth);
      final r = (0.35 + 1.1 * c * c) * unit * (0.65 + 0.25 * depth);
      if (alpha <= 0.02 || r <= 0.1) continue;
      final lv = math.min(3, (alpha * 4).round()).clamp(1, 3);
      paths[lv].addOval(Rect.fromCircle(center: Offset(x, y), radius: r));
    }
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (var lv = 1; lv < 4; lv++) {
      canvas.drawPath(
        paths[lv],
        Paint()
          ..blendMode = BlendMode.plus
          ..color = _mix(white, cool, 0.18).withValues(alpha: (lv / 4) * 0.55 * vis),
      );
    }
    // Two slow shooting stars with long tapered tails.
    for (var i = 0; i < 2; i++) {
      final a = _rnd(i, 821, 2, seed);
      final b = _rnd(i, 822, 2, seed);
      final c = _rnd(i, 823, 2, seed);
      final phase = ((t * (0.045 + 0.025 * a) + b * 0.73 + i * 0.41) % 1.0 + 1.0) % 1.0;
      if (phase >= 0.11) continue;
      final k = phase / 0.11;
      final x0 = w * (0.08 + 0.84 * c);
      final y0 = cy - h * (0.18 + 0.25 * a);
      final dx = w * 0.22;
      final dy = h * 0.10;
      final head = Offset(x0 + dx * k, y0 + dy * k);
      final tail = Offset(head.dx - dx * 0.22, head.dy - dy * 0.22);
      final paint = Paint()
        ..blendMode = BlendMode.plus
        ..strokeWidth = math.max(0.7, 1.1 * unit)
        ..shader = ui.Gradient.linear(tail, head, [
          white.withValues(alpha: 0),
          white.withValues(alpha: 0.55 * vis),
        ]);
      canvas.drawLine(tail, head, paint);
    }
    canvas.restore();
  }

  void _paintBokeh(Canvas canvas, Size size, double cy, double t, double motion, double vis,
      double detail, double unit, int seed, Color base, Color warm, Color cool) {
    final count = (14 * detail).round().clamp(5, 14);
    final w = size.width;
    final minH = math.min(size.height * 0.95, size.height * 0.95);
    for (var i = 0; i < count; i++) {
      final a = _rnd(i, 911, 3, seed);
      final b = _rnd(i, 912, 3, seed);
      final c = _rnd(i, 913, 3, seed);
      final d = _rnd(i, 914, 3, seed);
      final e = _rnd(i, 915, 3, seed);
      final r = (7 + 34 * c * c) * unit * (args.preview ? 1.0 : 1.25);
      final span = w + 4 * r;
      var x = ((a * span + t * (1.8 + 5.5 * d) * unit * motion) % span) - 2 * r;
      if (x < -2 * r) x += span;
      final y = cy +
          (b - 0.5) * minH +
          math.sin(t * 0.21 * motion + e * 12) * 10 * unit;
      final tint = e < 0.33
          ? _mix(base, cool, 0.35)
          : (e > 0.70 ? _mix(base, warm, 0.35) : base);
      final a0 = (0.04 + 0.07 * b * (1 - c)) * vis;
      final paint = Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(Offset(x, y), r, [
          tint.withValues(alpha: a0 * 0.58),
          tint.withValues(alpha: a0 * 0.72),
          tint.withValues(alpha: a0),
          tint.withValues(alpha: 0),
        ], const [0.0, 0.76, 0.93, 1.0]);
      canvas.drawCircle(Offset(x, y), r, paint);
    }
  }

  void _paintWord({
    required Canvas canvas,
    required Size size,
    required double fs,
    required _StardustLine line,
    required _StardustWord word,
    required double lift,
    required double lineAppear,
    required double t,
    required double cy,
    required double unit,
    required double motion,
    required double detail,
    required int seed,
    required Color textCol,
    required Color highlight,
    required Color warm,
    required Color cool,
    required Color white,
    required List<Color> unlitCol,
    required List<Color> litCol,
  }) {
    final li = line.index;
    final wi = word.index;
    final w = word.word;
    final duration = math.max(w.end - w.start, 0.1);
    final formEnd = math.min(w.start - 0.04, line.start + 0.1 + 0.14 * wi);
    final lead = 0.3 * fs;
    final ox = size.width / 2 + word.x;
    final oy = cy + (word.row - (line.rows - 1) / 2) * (fs * 1.3) - lift;
    final appear = lineAppear * _smoothstep(line.start - _enter, line.start - _enter + 0.7, t);
    if (appear <= 0.001) return;

    final ds = line.dissolveStart;
    final g0 = formEnd - 0.78;
    final form = _easeInOutCubic((t - g0) / 0.46);
    final blWord = _smoothstep(ds + _blowSpread * 0.5,
        ds + _blowSpread * 0.5 + _blowTime * 0.6, t);
    final haze = form * (1 - blWord);
    if (haze <= 0.001) return;

    // Soft seamless deep-space contrast falloff + gravitational well behind each word.
    final wellCenter = Offset(ox + word.width / 2, oy);
    final rx = math.max(word.width * 0.95, fs * 2.2);
    final ry = fs * 1.45;
    canvas.save();
    canvas.translate(wellCenter.dx, wellCenter.dy);
    canvas.scale(1.0, ry / math.max(1.0, rx));
    canvas.drawCircle(
      Offset.zero,
      rx,
      Paint()
        ..shader = ui.Gradient.radial(Offset.zero, rx, [
          const Color(0xFF03050C).withValues(alpha: 0.34 * appear * haze),
          const Color(0xFF03050C).withValues(alpha: 0.14 * appear * haze),
          const Color(0x0003050C),
        ], const [0.0, 0.45, 1.0]),
    );
    canvas.restore();
    final wellR = math.max(word.width * 0.7, fs * 2.2);
    canvas.drawCircle(
      wellCenter,
      wellR,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(wellCenter, wellR, [
          highlight.withValues(alpha: 0.050 * appear * haze),
          highlight.withValues(alpha: 0.024 * appear * haze),
          highlight.withValues(alpha: 0),
        ], const [0.0, 0.55, 1.0]),
    );

    final textOffset = Offset(ox, oy - word.painter.height / 2);
    final top = oy - fs * 0.72;
    final rectHeight = fs * 1.45;

    _paintLooseDust(
      canvas: canvas,
      fs: fs,
      word: word,
      line: line,
      ox: ox,
      oy: oy,
      center: wellCenter,
      appear: appear,
      formEnd: formEnd,
      ds: ds,
      t: t,
      motion: motion,
      detail: detail,
      seed: seed,
      unlitCol: unlitCol,
      litCol: litCol,
      warm: warm,
      white: white,
    );

    // Condensed grains, masked to the real glyphs of the selected font.
    final blLayer = _smoothstep(ds, ds + _blowSpread + _blowTime, t);
    if (form > 0.01 && blLayer < 0.99) {
      final bounds = Rect.fromLTRB(
        ox - fs * 0.55,
        oy - fs * 1.25,
        ox + word.width + fs * 0.55,
        oy + fs * 1.05,
      );
      final pitch = fs * 0.046 * (args.preview ? 1.14 : 1.0) * (motion < 0.5 ? 1.12 : 1.0);
      final cols = math.max(1, (word.width / pitch).ceil());
      final rows = math.max(1, (rectHeight / pitch).ceil());
      final skip = detail < 0.7 ? 2 : 1; // keep every cell in preview, thin by parity in low quality
      final unlitPaths = List<Path>.generate(_temps * _levels, (_) => Path());
      final litPaths = List<Path>.generate(_temps * _levels, (_) => Path());
      final bloomPaths = List<Path>.generate(4, (_) => Path());
      final glintPath = Path();
      var glintCount = 0;

      for (var gy = 0; gy < rows; gy++) {
        for (var gx = 0; gx < cols; gx++) {
          final cell = gy * cols + gx;
          if (skip > 1 && ((gx + gy) & 1) == 1) continue;
          final h1 = _rnd(li, wi, 1000 + cell * 9, seed);
          final h2 = _rnd(li, wi, 1001 + cell * 9, seed);
          final h3 = _rnd(li, wi, 1002 + cell * 9, seed);
          final h4 = _rnd(li, wi, 1003 + cell * 9, seed);
          final x = ox + (gx + 0.5 + (h1 - 0.5) * 0.62) * pitch;
          final y = top + (gy + 0.5 + (h2 - 0.5) * 0.62) * pitch;
          final size = math.min(math.pow(1 - h4 * 0.995, -0.42).toDouble(), 3.0);
          final mag = ((size - 1) / 1.4).clamp(0.0, 1.0);
          final temp = h3 < 0.30 ? 0 : (h3 > 0.72 ? 2 : 1);
          final rel = ((x - ox) / math.max(word.width, 1)).clamp(0.0, 1.0);
          final tr = w.start + duration * ((rel - lead / math.max(word.width, 1)) /
                  (1 - lead / math.max(word.width, 1)).clamp(0.01, 1.0))
              .clamp(0.0, 1.0);
          final lit = _attack(t - tr);
          final heat = lit * math.exp(-math.max(t - tr, 0) / 0.3);
          final shimmer =
              0.86 + 0.14 * math.sin(t * (1.5 + 2.4 * h2) * motion + h1 * 40 + (x + y) * 0.018);
          final dim = 0.55 + 0.45 * h2;
          final r0 = fs * 0.020 * size * (0.9 + 0.25 * heat);
          final focal = 0.78 + 0.22 * h2;

          final aU = (0.44 + 0.46 * mag) * shimmer * (1 - lit) * dim * focal * form * (1 - blLayer);
          if (aU > 0.02) {
            final lv = (aU * 7).round().clamp(1, _levels - 1);
            _addGrain(unlitPaths[temp * _levels + lv], x, y, r0);
          }
          if (lit > 0.015) {
            final aL = math.min(1.0, 0.88 + 0.24 * mag + 0.35 * heat) *
                shimmer *
                dim *
                focal *
                lit *
                form *
                (1 - blLayer);
            if (aL > 0.02) {
              final lv = (aL * 7).round().clamp(1, _levels - 1);
              _addGrain(litPaths[temp * _levels + lv], x, y, r0 * (1 + 0.18 * heat));
              final bAmt = lit * (0.28 + 0.38 * mag + 0.7 * heat) * form * (1 - blLayer);
              if (bAmt > 0.06) {
                final blvl = (bAmt * 3).round().clamp(0, 3);
                bloomPaths[blvl].addOval(Rect.fromCircle(center: Offset(x, y), radius: r0 * 3.8));
              }
              if (h1 < 0.035 && size > 1.2 && glintCount < 22) {
                final tw = math.pow(math.max(0.0, math.sin(t * (0.8 + 1.3 * h4) * motion + h1 * 50)),
                    40).toDouble();
                final gi = (heat * 1.15 + lit * tw * 0.7) * form * (1 - blLayer);
                if (gi > 0.05) {
                  final len = (fs * (0.14 + 0.16 * (size / 3))) * (0.7 + 0.3 * gi);
                  _addGlint(glintPath, x, y, len, math.max(0.45, 0.7 * unit));
                  glintCount++;
                }
              }
            }
          }
        }
      }

      // Draw into a transparent layer, then mask it with the real text glyphs via dstIn.
      canvas.saveLayer(bounds, Paint());
      for (var temp = 0; temp < _temps; temp++) {
        for (var lv = 1; lv < _levels; lv++) {
          if (!unlitPaths[temp * _levels + lv].getBounds().isEmpty) {
            canvas.drawPath(
              unlitPaths[temp * _levels + lv],
              Paint()
                ..blendMode = BlendMode.plus
                ..color = unlitCol[temp]
                    .withValues(alpha: (lv / (_levels - 1)) * 0.78 * form * (1 - blLayer)),
            );
          }
          if (!litPaths[temp * _levels + lv].getBounds().isEmpty) {
            canvas.drawPath(
              litPaths[temp * _levels + lv],
              Paint()
                ..blendMode = BlendMode.plus
                ..color = litCol[temp]
                    .withValues(alpha: (lv / (_levels - 1)) * 0.96 * form * (1 - blLayer)),
            );
          }
        }
      }
      for (var lv = 0; lv < 4; lv++) {
        final bp = bloomPaths[lv];
        if (bp.getBounds().isEmpty) continue;
        canvas.drawPath(
          bp,
          Paint()
            ..blendMode = BlendMode.plus
            ..color = highlight.withValues(alpha: 0.38 * (lv + 1) / 4 * form * (1 - blLayer))
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, fs * 0.09),
        );
      }
      if (!glintPath.getBounds().isEmpty) {
        canvas.drawPath(
          glintPath,
          Paint()
            ..blendMode = BlendMode.plus
            ..color = white.withValues(alpha: 0.68 * form * (1 - blLayer))
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, fs * 0.035),
        );
        canvas.drawPath(
          glintPath,
          Paint()
            ..blendMode = BlendMode.plus
            ..color = _mix(highlight, white, 0.55).withValues(alpha: 0.85 * form * (1 - blLayer)),
        );
      }

      // Mask layer: keep particles only where the text glyphs have alpha.
      canvas.saveLayer(bounds, Paint()..blendMode = BlendMode.dstIn);
      word.painter.paint(canvas, textOffset);
      canvas.restore();
      canvas.restore();
    }

    // Cohesive luminous cosmic core beneath the dense sparkling stardust grains for high legibility.
    if (haze > 0.01) {
      final reveal = ((t - w.start) / duration).clamp(0.0, 1.0);
      final unlitText = _mix(textCol, cool, 0.25);
      final litText = _mix(highlight, white, 0.45);
      final outlinePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, fs * 0.045)
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.black.withValues(alpha: 0.45 * haze * appear);
      final strokePainter = TextPainter(
        text: TextSpan(text: word.painter.text?.toPlainText() ?? '', style: word.painter.text?.style?.copyWith(color: null, foreground: outlinePaint)),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      strokePainter.paint(canvas, textOffset);
      _paintTintedText(canvas, word.painter, unlitText.withValues(alpha: 0.42 * haze * appear), textOffset);
      if (reveal > 0.001) {
        canvas.save();
        final edge = ox - fs * 0.08 + (word.width + fs * 0.16) * reveal;
        canvas.clipRect(Rect.fromLTRB(ox - fs * 0.4, oy - fs * 1.2, edge, oy + fs * 1.2));
        _paintTintedText(
          canvas,
          word.painter,
          litText.withValues(alpha: 0.72 * haze * appear),
          textOffset,
        );
        canvas.restore();
      }
    }

    _paintBlowAway(
      canvas: canvas,
      fs: fs,
      word: word,
      line: line,
      ox: ox,
      oy: oy,
      top: top,
      appear: appear,
      ds: ds,
      t: t,
      motion: motion,
      detail: detail,
      seed: seed,
      highlight: highlight,
      white: white,
      warm: warm,
      cool: cool,
      unlitCol: unlitCol,
      litCol: litCol,
    );
  }

  void _paintLooseDust({
    required Canvas canvas,
    required double fs,
    required _StardustWord word,
    required _StardustLine line,
    required double ox,
    required double oy,
    required Offset center,
    required double appear,
    required double formEnd,
    required double ds,
    required double t,
    required double motion,
    required double detail,
    required int seed,
    required List<Color> unlitCol,
    required List<Color> litCol,
    required Color warm,
    required Color white,
  }) {
    final li = line.index;
    final wi = word.index;
    final count = (26 * detail).round().clamp(8, 26);
    final w = word.word;
    final lead = 0.3 * fs;
    final shutter = 1.0 / 60 * motion;

    for (var i = 0; i < count; i++) {
      final a = _rnd(li, wi, 2000 + i * 5, seed);
      final b = _rnd(li, wi, 2001 + i * 5, seed);
      final c = _rnd(li, wi, 2002 + i * 5, seed);
      final d = _rnd(li, wi, 2003 + i * 5, seed);
      final ang = a * 2 * math.pi;
      final g0 = formEnd - 0.78 + 0.32 * c;
      final blow0 = ds + _blowSpread * a;

      ({Offset pos, double f}) place(double tt) {
        final k = _easeInOutCubic((tt - g0) / 0.46);
        final swirl = (1 - k) * (1.1 + 1.8 * b) + tt * 0.12 * motion;
        final looseR = (1 - k) * (0.55 + 1.9 * b);
        final wx = math.cos(ang + swirl) * fs * looseR * 1.35;
        final wy = math.sin(ang + swirl) * fs * looseR * 0.62 + fs * 0.35 * (1 - k);
        final bl = _smoothstep(blow0, blow0 + _blowTime, tt);
        final b2 = bl * bl;
        final blowAng = ang + bl * (2.4 + 1.8 * c);
        final blowR = b2 * fs * (1.4 + 2.8 * b) * motion;
        final curl = math.sin(bl * 3.4 + a * 11) * fs * 0.28 * bl;
        final x = center.dx + wx + math.cos(blowAng) * blowR + curl * 0.4;
        final y = center.dy + wy + math.sin(blowAng) * blowR * 0.62 -
            b2 * fs * (0.6 + 1.8 * c) * motion + curl;
        return (pos: Offset(x, y), f: k);
      }

      final placed = place(t);
      final p1 = placed.pos;
      final f = placed.f;
      final p0 = place(t - shutter).pos;
      final bl = _smoothstep(blow0, blow0 + _blowTime, t);
      if (bl >= 0.999) continue;
      final vis = appear * (1 - bl) * (1 - bl) * (0.28 + 0.72 * f) * (1 - 0.8 * f);
      if (vis <= 0.01) continue;
      final rel = ((p1.dx - ox) / math.max(word.width, 1)).clamp(0.0, 1.0);
      final tr = w.start + math.max(w.end - w.start, 0.1) *
          ((rel - lead / math.max(word.width, 1)) /
                  (1 - lead / math.max(word.width, 1)).clamp(0.01, 1.0))
              .clamp(0.0, 1.0);
      final lit = _attack(t - tr);
      final temp = c < 0.3 ? 0 : (c > 0.72 ? 2 : 1);
      final col = _mix(unlitCol[temp], litCol[temp], lit * 0.85);
      final shimmer = 0.78 + 0.22 * math.sin(t * (1.4 + 2.2 * b) * motion + d * 31);
      final alpha = (0.24 + 0.44 * c) * vis * shimmer;
      final r = fs * 0.0125 * (0.7 + 1.1 * d) * (0.8 + 0.4 * lit);
      final paint = Paint()
        ..blendMode = BlendMode.plus
        ..color = col.withValues(alpha: alpha.clamp(0.0, 1.0));
      final dx = p1.dx - p0.dx;
      final dy = p1.dy - p0.dy;
      if (dx * dx + dy * dy > (r * 1.8) * (r * 1.8)) {
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.55, r * 0.9)
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(p0, p1, paint);
      } else {
        canvas.drawCircle(p1, r, paint);
      }
      // A tiny fraction of loose grains catch a warm/cool sparkle.
      if (d > 0.86) {
        canvas.drawCircle(
          p1,
          r * 2.6,
          Paint()
            ..blendMode = BlendMode.plus
            ..color = _mix(col, warm, 0.35).withValues(alpha: alpha * 0.14),
        );
      }
    }
  }

  void _paintBlowAway({
    required Canvas canvas,
    required double fs,
    required _StardustWord word,
    required _StardustLine line,
    required double ox,
    required double oy,
    required double top,
    required double appear,
    required double ds,
    required double t,
    required double motion,
    required double detail,
    required int seed,
    required Color highlight,
    required Color white,
    required Color warm,
    required Color cool,
    required List<Color> unlitCol,
    required List<Color> litCol,
  }) {
    final li = line.index;
    final wi = word.index;
    final count = (36 * detail).round().clamp(12, 36);
    final shutter = 1.0 / 60 * motion;
    final w = word.word;
    final dur = math.max(w.end - w.start, 0.1);

    for (var i = 0; i < count; i++) {
      final a = _rnd(li, wi, 4000 + i * 6, seed);
      final b = _rnd(li, wi, 4001 + i * 6, seed);
      final c = _rnd(li, wi, 4002 + i * 6, seed);
      final d = _rnd(li, wi, 4003 + i * 6, seed);
      final blow0 = ds + _blowSpread * a;
      final bl = _smoothstep(blow0, blow0 + _blowTime, t);
      if (bl <= 0.001 || bl >= 0.999) continue;
      final bx = ox + a * word.width;
      final by = top + b * fs * 1.2;
      final ang = a * 2 * math.pi + bl * (2.4 + 1.8 * c);
      final r = bl * bl * fs * (1.4 + 2.8 * b) * motion;
      final curl = math.sin(bl * 3.4 + a * 11) * fs * 0.28 * bl;
      final x = bx + math.cos(ang) * r + curl * 0.4;
      final y = by + math.sin(ang) * r * 0.62 - bl * bl * fs * (0.6 + 1.8 * c) * motion + curl;
      final p1 = Offset(x, y);
      final blPrev = _smoothstep(blow0, blow0 + _blowTime, t - shutter);
      final rPrev = blPrev * blPrev * fs * (1.4 + 2.8 * b) * motion;
      final angPrev = a * 2 * math.pi + blPrev * (2.4 + 1.8 * c);
      final curlPrev = math.sin(blPrev * 3.4 + a * 11) * fs * 0.28 * blPrev;
      final p0 = Offset(
        bx + math.cos(angPrev) * rPrev + curlPrev * 0.4,
        by + math.sin(angPrev) * rPrev * 0.62 -
            blPrev * blPrev * fs * (0.6 + 1.8 * c) * motion +
            curlPrev,
      );
      final rel = (a * 1.0).clamp(0.0, 1.0);
      final tr = w.start + dur * rel;
      final lit = _attack(t - tr) * math.exp(-math.max(t - tr, 0) / 4.0);
      final temp = c < 0.3 ? 0 : (c > 0.72 ? 2 : 1);
      final col = _mix(
        _mix(unlitCol[temp], litCol[temp], 0.55 + 0.35 * lit),
        c < 0.5 ? warm : cool,
        0.12,
      );
      final alpha = appear *
          (4 * bl * (1 - bl)) *
          (0.45 + 0.45 * d) *
          (0.55 + 0.45 * lit);
      final rad = fs * 0.014 * (0.7 + 1.3 * b) * (0.7 + 0.5 * bl);
      final paint = Paint()
        ..blendMode = BlendMode.plus
        ..color = col.withValues(alpha: alpha.clamp(0.0, 1.0));
      final dx = p1.dx - p0.dx;
      final dy = p1.dy - p0.dy;
      if (dx * dx + dy * dy > (rad * 1.5) * (rad * 1.5)) {
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.5, rad * 0.85)
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(p0, p1, paint);
      } else {
        canvas.drawCircle(p1, rad, paint);
      }
      if (d < 0.18) {
        canvas.drawCircle(
          p1,
          rad * 2.4,
          Paint()
            ..blendMode = BlendMode.plus
            ..color = _mix(highlight, white, 0.4).withValues(alpha: alpha * 0.20),
        );
      }
    }
  }

  void _paintTintedText(Canvas canvas, TextPainter tp, Color color, Offset offset) {
    if (color.a <= 0.001) return;
    final bounds = Rect.fromLTWH(offset.dx, offset.dy, tp.width, tp.height).inflate(16);
    canvas.saveLayer(bounds, Paint()..colorFilter = ColorFilter.mode(color, BlendMode.srcIn));
    tp.paint(canvas, offset);
    canvas.restore();
  }

  void _paintVignette(Canvas canvas, Size size) {
    final paint = Paint()
      ..shader = ui.Gradient.radial(
        Offset(size.width * 0.5, size.height * 0.5),
        math.max(size.width, size.height) * 0.72,
        [
          Colors.black.withValues(alpha: 0),
          Colors.black.withValues(alpha: 0),
          Colors.black.withValues(alpha: 0.24),
          Colors.black.withValues(alpha: 0.58),
        ],
        const [0.0, 0.36, 0.74, 1.0],
      );
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(covariant _StardustPainter oldDelegate) =>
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

void _addGrain(Path path, double x, double y, double r) {
  if (r < 0.85) {
    final s = r * 1.77;
    path.addRect(Rect.fromCenter(center: Offset(x, y), width: s, height: s));
  } else {
    path.addOval(Rect.fromCircle(center: Offset(x, y), radius: r));
  }
}

void _addGlint(Path path, double x, double y, double len, double q) {
  final lh = len;
  final lv = len * 0.78;
  path.moveTo(x + lh, y);
  path.lineTo(x + q, y + q);
  path.lineTo(x, y + lv);
  path.lineTo(x - q, y + q);
  path.lineTo(x - lh, y);
  path.lineTo(x - q, y - q);
  path.lineTo(x, y - lv);
  path.lineTo(x + q, y - q);
  path.close();
}

Color _mix(Color a, Color b, double t) => Color.lerp(a, b, t.clamp(0.0, 1.0))!;

Color _saturate(Color c) {
  final hsv = HSVColor.fromColor(c);
  return hsv.withSaturation(math.max(hsv.saturation, 0.35)).withValue(1).toColor();
}

double _smoothstep(double e0, double e1, double x) {
  if (e1 == e0) return x < e0 ? 0 : 1;
  final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

double _easeInOutCubic(double x) {
  final t = x.clamp(0.0, 1.0);
  return t < 0.5 ? 4 * t * t * t : (1 - math.pow(-2 * t + 2, 3) / 2).toDouble();
}

double _attack(double age) => age <= 0 ? 0 : 1 - math.exp(-age / 0.03);

double _rnd(int a, int b, int c, int seed) {
  var h = (seed ^ (a * 0x9e3779b1) ^ (b * 0x85ebca6b) ^ (c * 0xc2b2ae35)) & 0xffffffff;
  h ^= h >> 16;
  h = (h * 0x7feb352d) & 0xffffffff;
  h ^= h >> 15;
  h = (h * 0x846ca68b) & 0xffffffff;
  h ^= h >> 16;
  return (h & 0xffffff) / 0xffffff;
}
