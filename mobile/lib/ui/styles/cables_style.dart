import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../color_utils.dart';
import 'effect_stage.dart';

/// Cables: a tangled bundle of braided cable pulls taut into crisp block letters.
/// Each word is built from the same 5x7 cable-stroke alphabet on macOS and mobile.
class CablesStage extends StatelessWidget {
  const CablesStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox.expand(
        child: CustomPaint(painter: _CablesPainter(args)),
      ),
    );
  }
}

const Map<String, List<String>> _glyphs = {
  'A': ['01110', '10001', '10001', '11111', '10001', '10001', '10001'],
  'B': ['11110', '10001', '10001', '11110', '10001', '10001', '11110'],
  'C': ['01111', '10000', '10000', '10000', '10000', '10000', '01111'],
  'D': ['11110', '10001', '10001', '10001', '10001', '10001', '11110'],
  'E': ['11111', '10000', '10000', '11110', '10000', '10000', '11111'],
  'F': ['11111', '10000', '10000', '11110', '10000', '10000', '10000'],
  'G': ['01111', '10000', '10000', '10000', '10011', '10001', '01111'],
  'H': ['10001', '10001', '10001', '11111', '10001', '10001', '10001'],
  'I': ['11111', '00100', '00100', '00100', '00100', '00100', '11111'],
  'J': ['00111', '00010', '00010', '00010', '00010', '10010', '01100'],
  'K': ['10001', '10010', '10100', '11000', '10100', '10010', '10001'],
  'L': ['10000', '10000', '10000', '10000', '10000', '10000', '11111'],
  'M': ['10001', '11011', '10101', '10101', '10001', '10001', '10001'],
  'N': ['10001', '11001', '10101', '10011', '10001', '10001', '10001'],
  'O': ['01110', '10001', '10001', '10001', '10001', '10001', '01110'],
  'P': ['11110', '10001', '10001', '11110', '10000', '10000', '10000'],
  'Q': ['01110', '10001', '10001', '10001', '10101', '10010', '01101'],
  'R': ['11110', '10001', '10001', '11110', '10100', '10010', '10001'],
  'S': ['01111', '10000', '10000', '01110', '00001', '00001', '11110'],
  'T': ['11111', '00100', '00100', '00100', '00100', '00100', '00100'],
  'U': ['10001', '10001', '10001', '10001', '10001', '10001', '01110'],
  'V': ['10001', '10001', '10001', '10001', '10001', '01010', '00100'],
  'W': ['10001', '10001', '10001', '10101', '10101', '11011', '10001'],
  'X': ['10001', '10001', '01010', '00100', '01010', '10001', '10001'],
  'Y': ['10001', '10001', '01010', '00100', '00100', '00100', '00100'],
  'Z': ['11111', '00001', '00010', '00100', '01000', '10000', '11111'],
  '0': ['01110', '10001', '10011', '10101', '11001', '10001', '01110'],
  '1': ['00100', '01100', '00100', '00100', '00100', '00100', '01110'],
  '2': ['01110', '10001', '00001', '00010', '00100', '01000', '11111'],
  '3': ['11110', '00001', '00001', '01110', '00001', '00001', '11110'],
  '4': ['00010', '00110', '01010', '10010', '11111', '00010', '00010'],
  '5': ['11111', '10000', '11110', '00001', '00001', '10001', '01110'],
  '6': ['00110', '01000', '10000', '11110', '10001', '10001', '01110'],
  '7': ['11111', '00001', '00010', '00100', '01000', '01000', '01000'],
  '8': ['01110', '10001', '10001', '01110', '10001', '10001', '01110'],
  '9': ['01110', '10001', '10001', '01111', '00001', '00010', '01100'],
  '-': ['00000', '00000', '00000', '11111', '00000', '00000', '00000'],
  "'": ['00100', '00100', '00000', '00000', '00000', '00000', '00000'],
  '!': ['00100', '00100', '00100', '00100', '00100', '00000', '00100'],
  '?': ['01110', '10001', '00001', '00110', '00100', '00000', '00100'],
  '.': ['00000', '00000', '00000', '00000', '00000', '00110', '00110'],
  ',': ['00000', '00000', '00000', '00000', '00110', '00110', '00100'],
  ':': ['00000', '00110', '00110', '00000', '00110', '00110', '00000'],
  '/': ['00001', '00001', '00010', '00100', '01000', '10000', '10000'],
  '&': ['01100', '10010', '10100', '01000', '10101', '10010', '01101'],
};

const List<String> _fallbackGlyph = [
  '11111',
  '10001',
  '10001',
  '10001',
  '10001',
  '10001',
  '11111',
];

List<String> _glyphFor(String ch) => _glyphs[ch] ?? _fallbackGlyph;

double _clamp01(double x) => x.clamp(0.0, 1.0);
double _smooth(double a, double b, double x) {
  if (a == b) return x < a ? 0 : 1;
  final t = _clamp01((x - a) / (b - a));
  return t * t * (3 - 2 * t);
}

double _outCubic(double t) {
  final u = 1 - _clamp01(t);
  return 1 - u * u * u;
}

double _inOutCubic(double t) {
  final x = _clamp01(t);
  return x < 0.5 ? 4 * x * x * x : 1 - math.pow(-2 * x + 2, 3) / 2;
}

Offset _mix(Offset a, Offset b, double k) => Offset(a.dx + (b.dx - a.dx) * k, a.dy + (b.dy - a.dy) * k);

class _CableRun {
  const _CableRun({
    required this.a,
    required this.b,
    required this.tangleA,
    required this.tangleB,
    required this.tangleC1,
    required this.tangleC2,
    required this.delay,
    required this.width,
    required this.wobble,
    required this.seed,
  });

  final Offset a;
  final Offset b;
  final Offset tangleA;
  final Offset tangleB;
  final Offset tangleC1;
  final Offset tangleC2;
  final double delay;
  final double width;
  final double wobble;
  final double seed;
}

class _CableWord {
  const _CableWord({
    required this.start,
    required this.end,
    required this.center,
    required this.origin,
    required this.width,
    required this.height,
    required this.cell,
    required this.runs,
  });

  final double start;
  final double end;
  final Offset center;
  final Offset origin;
  final double width;
  final double height;
  final double cell;
  final List<_CableRun> runs;
}

class _CableLine {
  const _CableLine({
    required this.enter,
    required this.exit,
    required this.center,
    required this.words,
  });

  final double enter;
  final double exit;
  final Offset center;
  final List<_CableWord> words;
}

class _BackCable {
  const _BackCable({
    required this.p0,
    required this.c1,
    required this.c2,
    required this.p3,
    required this.width,
    required this.phase,
    required this.speed,
    required this.hot,
  });

  final Offset p0;
  final Offset c1;
  final Offset c2;
  final Offset p3;
  final double width;
  final double phase;
  final double speed;
  final bool hot;
}

class _CablesDocument {
  const _CablesDocument({required this.lines, required this.back, required this.unit});

  final List<_CableLine> lines;
  final List<_BackCable> back;
  final double unit;
}

const double _enterLead = 0.55;
const double _assemblyTime = 0.54;
const double _stagger = 0.024;
const double _exitTime = 0.62;

final Map<String, _CablesDocument> _documents = <String, _CablesDocument>{};

_CablesDocument _documentFor(EffectStageArgs a) {
  final calm = a.settings.reduceMotion || (a.preview && !a.settings.showPreviewAnimations);
  final key = '${identityHashCode(a.lyrics)}|${a.canvas.width.round()}x${a.canvas.height.round()}|'
      '${a.settings.textScale.toStringAsFixed(2)}|${a.preview ? 1 : 0}|${calm ? 1 : 0}';
  final hit = _documents[key];
  if (hit != null) return hit;
  final doc = _buildDocument(a, calm);
  _documents[key] = doc;
  if (_documents.length > 12) _documents.remove(_documents.keys.first);
  return doc;
}

_CablesDocument _buildDocument(EffectStageArgs a, bool calm) {
  final W = a.canvas.width.toDouble();
  final H = a.canvas.height.toDouble();
  final unit = math.max(math.min(W / 1512, H / 560), 0.16);
  final safeTop = 18.0;
  final safeH = math.max(120.0, H - safeTop - 20.0);
  final contentW = W * 0.86;
  final sizeScale = a.settings.textScale.clamp(0.6, 1.6);
  final lines = <_CableLine>[];

  for (var li = 0; li < a.lyrics.lines.length; li++) {
    final line = a.lyrics.lines[li];
    final words = line.words.where((w) => w.display.isNotEmpty).toList();
    if (words.isEmpty) continue;
    final nextStart = li + 1 < a.lyrics.lines.length ? a.lyrics.lines[li + 1].start : double.infinity;
    final enter = line.start - _enterLead;
    final lastEnd = words.last.end;
    final naturalExit = math.max(line.end, lastEnd + 0.55);
    final exit = nextStart.isFinite ? math.min(nextStart - _enterLead, naturalExit) : naturalExit;
    final safeExit = math.max(exit, line.start + 0.2);

    final desired = math.max(6.5, math.min(W / 46, H / 38) * sizeScale);
    var cell = desired;
    var rows = <List<LyricWord>>[];
    var rowWidths = <double>[];
    for (var attempt = 0; attempt < 7; attempt++) {
      rows = [];
      rowWidths = [];
      var current = <LyricWord>[];
      var currentWidth = 0.0;
      final gap = cell * 2.4;
      for (final w in words) {
        final ww = _columns(w.display) * cell;
        final add = current.isEmpty ? ww : gap + ww;
        if (current.isNotEmpty && currentWidth + add > contentW) {
          rows.add(current);
          rowWidths.add(currentWidth);
          current = [w];
          currentWidth = ww;
        } else {
          current.add(w);
          currentWidth += add;
        }
      }
      if (current.isNotEmpty) {
        rows.add(current);
        rowWidths.add(currentWidth);
      }
      final totalH = rows.length * 7 * cell + math.max(0, rows.length - 1) * cell * 1.8;
      if (rows.length <= 3 && totalH <= safeH * 0.76) break;
      cell *= 0.88;
    }
    final totalH = rows.length * 7 * cell + math.max(0, rows.length - 1) * cell * 1.8;
    final lineCY = safeTop + math.max(safeH * 0.12, (safeH - totalH) * 0.46);
    final gap = cell * 2.4;
    final built = <_CableWord>[];
    var wordCounter = 0;
    for (var ri = 0; ri < rows.length; ri++) {
      var x = (W - rowWidths[ri]) / 2;
      final y = lineCY + ri * (7 * cell + cell * 1.8);
      for (final w in rows[ri]) {
        final chars = _wordGlyphs(w.display);
        final ww = _wordCell(w.display, cell);
        final height = 7 * cell;
        final center = Offset(x + ww / 2, y + height / 2);
        final runs = <_CableRun>[];
        final rng = math.Random((li * 97 + wordCounter * 13 + 7) & 0x7fffffff);
        var colCursor = 0;
        var runIndex = 0;
        for (final ch in chars) {
          final rowsOfGlyph = _glyphFor(ch);
          final gx = x + colCursor * cell;
          final gy = y;
          for (var r = 0; r < 7; r++) {
            final row = rowsOfGlyph[r];
            var c = 0;
            while (c < 5) {
              if (row[c] == '1') {
                final c0 = c;
                while (c < 5 && row[c] == '1') {
                  c++;
                }
                final c1 = c - 1;
                final a = Offset(gx + c0 * cell, gy + (r + 0.5) * cell);
                final b = Offset(gx + (c1 + 1) * cell, a.dy);
                runs.add(_makeRun(a, b, rng, cell, center, runIndex, W, H, unit));
                runIndex++;
              } else {
                c++;
              }
            }
          }
          for (var c = 0; c < 5; c++) {
            var r = 0;
            while (r < 7) {
              if (rowsOfGlyph[r][c] == '1') {
                final r0 = r;
                while (r < 7 && rowsOfGlyph[r][c] == '1') {
                  r++;
                }
                final r1 = r - 1;
                final a = Offset(gx + (c + 0.5) * cell, gy + r0 * cell);
                final b = Offset(a.dx, gy + (r1 + 1) * cell);
                runs.add(_makeRun(a, b, rng, cell, center, runIndex, W, H, unit));
                runIndex++;
              } else {
                r++;
              }
            }
          }
          colCursor += 6;
        }
        built.add(_CableWord(
          start: w.start,
          end: w.end,
          center: center,
          origin: Offset(x, y),
          width: ww,
          height: height,
          cell: cell,
          runs: runs,
        ));
        x += ww + gap;
        wordCounter++;
      }
    }
    lines.add(_CableLine(
      enter: enter,
      exit: safeExit,
      center: Offset(W / 2, lineCY + totalH / 2),
      words: built,
    ));
  }

  final rng = math.Random((0xCAB1E5 ^ (a.lyrics.lines.length * 7919)) & 0x7fffffff);
  final count = calm ? 3 : (a.preview ? 5 : 9);
  final back = <_BackCable>[];
  for (var i = 0; i < count; i++) {
    final y = H * (i % 3 == 0 ? 0.12 + rng.nextDouble() * 0.18 : 0.68 + rng.nextDouble() * 0.24);
    final p0 = Offset(-W * 0.05, y + (rng.nextDouble() * 2 - 1) * 0.08 * H);
    final p3 = Offset(W * 1.05, y + (rng.nextDouble() * 2 - 1) * 0.12 * H);
    final c1 = Offset(W * (0.2 + rng.nextDouble() * 0.22), y + (rng.nextDouble() * 2 - 1) * 0.24 * H);
    final c2 = Offset(W * (0.58 + rng.nextDouble() * 0.24), y + (rng.nextDouble() * 2 - 1) * 0.24 * H);
    back.add(_BackCable(
      p0: p0,
      c1: c1,
      c2: c2,
      p3: p3,
      width: math.max(1.1, (2.2 + rng.nextDouble() * 3.8) * unit),
      phase: rng.nextDouble() * 6.28,
      speed: 0.11 + rng.nextDouble() * 0.14,
      hot: i % 4 == 0,
    ));
  }
  return _CablesDocument(lines: lines, back: back, unit: math.max(unit, 0.5));
}

_CableRun _makeRun(Offset a, Offset b, math.Random rng, double cell, Offset wordCenter,
    int runIndex, double W, double H, double unit) {
  final spreadX = W * (0.22 + 0.10 * rng.nextDouble());
  final spreadY = H * (0.18 + 0.09 * rng.nextDouble());
  Offset rnd(double sx, double sy) => Offset(
        wordCenter.dx + (rng.nextDouble() * 2 - 1) * sx,
        wordCenter.dy + (rng.nextDouble() * 2 - 1) * sy,
      );
  final tA = rnd(spreadX, spreadY);
  final tB = rnd(spreadX, spreadY);
  final tC1 = rnd(spreadX, spreadY * 1.3);
  final tC2 = rnd(spreadX, spreadY * 1.3);
  final delay = (runIndex % 7) * _stagger + rng.nextDouble() * 0.09;
  final width = math.max(1.06, (cell * 0.155 + 0.54) * math.max(unit, 0.45));
  return _CableRun(
    a: a,
    b: b,
    tangleA: tA,
    tangleB: tB,
    tangleC1: tC1,
    tangleC2: tC2,
    delay: delay,
    width: width,
    wobble: (rng.nextDouble() * 2 - 1) * cell * 0.38,
    seed: rng.nextDouble() * 6.28,
  );
}

List<String> _wordGlyphs(String word) {
  final chars = word.toUpperCase().split('').where((c) => c.trim().isNotEmpty).toList();
  return chars.isEmpty ? ['?'] : chars;
}

int _columns(String word) {
  final n = _wordGlyphs(word).length;
  return math.max(1, n * 5 + math.max(0, n - 1));
}

double _wordCell(String word, double cell) => _columns(word) * cell;

class _CablesPainter extends CustomPainter {
  _CablesPainter(this.args) : doc = _documentFor(args);

  final EffectStageArgs args;
  final _CablesDocument doc;

  @override
  void paint(Canvas canvas, Size size) {
    final t = args.time;
    final calm = args.settings.reduceMotion || (args.preview && !args.settings.showPreviewAnimations);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    _drawBack(canvas, t, calm);
    final current = _activeLine(t);
    if (current > 0) _drawLine(canvas, doc.lines[current - 1], t, calm);
    if (current >= 0) _drawLine(canvas, doc.lines[current], t, calm);
    canvas.restore();
  }

  int _activeLine(double t) {
    var lo = 0;
    var hi = doc.lines.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (doc.lines[mid].enter <= t) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo - 1;
  }

  void _drawBack(Canvas canvas, double t, bool calm) {
    final c = args.colors;
    final ice = const Color(0xFF6BB8FF);
    final accent = c.highlight.color;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    for (var i = 0; i < doc.back.length; i++) {
      final bc = doc.back[i];
      final sway = calm ? 0.0 : math.sin(t * bc.speed * 2.1 + bc.phase) * 10 * doc.unit;
      final sway2 = calm ? 0.0 : math.cos(t * bc.speed * 1.6 + bc.phase * 1.7) * 8 * doc.unit;
      final path = Path()
        ..moveTo(bc.p0.dx, bc.p0.dy)
        ..cubicTo(bc.c1.dx, bc.c1.dy + sway, bc.c2.dx, bc.c2.dy + sway2, bc.p3.dx, bc.p3.dy);
      final base = Color.lerp(i.isEven ? ice : c.secondary.color, accent, bc.hot ? 0.34 : 0.12)!;
      paint
        ..color = base.withValues(alpha: 0.045)
        ..strokeWidth = bc.width * 2.2;
      canvas.drawPath(path, paint);
      paint
        ..color = base.withValues(alpha: 0.18)
        ..strokeWidth = bc.width;
      canvas.drawPath(path, paint);
      paint
        ..color = Color.lerp(base, Colors.white, 0.35)!.withValues(alpha: 0.16)
        ..strokeWidth = math.max(0.55, bc.width * 0.22);
      canvas.drawPath(path, paint);
    }
  }

  void _drawLine(Canvas canvas, _CableLine line, double t, bool calm) {
    final enterK = _smooth(line.enter - 0.06, line.enter + 0.28, t);
    final exitK = _smooth(line.exit, line.exit + _exitTime, t);
    if (t < line.enter - 0.08 || t > line.exit + _exitTime + 0.08) return;
    final fade = enterK * (1 - exitK);
    if (fade <= 0.004) return;

    final c = args.colors;
    final cold = Color.lerp(c.secondary.color, c.text.color, 0.22)!;
    final hot = c.highlight.color;
    final white = Colors.white;
    final shift = 20.0 * _inOutCubic(exitK) * doc.unit;
    final scale = 1.0 - 0.035 * _inOutCubic(exitK);
    final lc = line.center;
    Offset tx(Offset q) => Offset(
          lc.dx + (q.dx - lc.dx) * scale,
          lc.dy + (q.dy - lc.dy) * scale + shift,
        );

    // Soft pooled light behind each word.
    for (final w in line.words) {
      final pre = _smooth(w.start - 0.62, w.start - 0.35, t);
      final lit = _smooth(w.start - 0.05, w.start + 0.25, t);
      final halo = pre * (0.35 + 0.65 * lit) * fade;
      if (halo <= 0.01) continue;
      final center = tx(w.center);
      final radius = math.max(w.width * 0.66 * scale, w.cell * 7);
      final rect = Rect.fromCircle(center: center, radius: radius);
      final paint = Paint()
        ..shader = RadialGradient(colors: [
          hot.withValues(alpha: 0.11 * halo),
          hot.withValues(alpha: 0.035 * halo),
          hot.withValues(alpha: 0),
        ]).createShader(rect);
      canvas.drawCircle(center, radius, paint);
    }

    final shadowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    final glowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    final corePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    final hiPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    final braidPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    final dotPaint = Paint()..style = PaintingStyle.fill;
    final fillPaint = Paint()..style = PaintingStyle.fill;
    final linePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    for (final w in line.words) {
      final base = w.start - 0.42;
      final appear = _smooth(w.start - 0.64, w.start - 0.38, t);
      if (appear <= 0.004) continue;
      final lit = _smooth(w.start - 0.06, w.start + 0.25, t);
      final activeEnd = math.max(w.end, w.start + 0.14);
      final active = _smooth(w.start - 0.06, w.start + 0.10, t) * (1 - _smooth(activeEnd - 0.03, activeEnd + 0.25, t));
      final wordFade = appear * fade;
      final cell = w.cell * scale;
      final wordCY = lc.dy + (w.center.dy - lc.dy) * scale + shift;
      final origin = Offset(tx(w.center).dx - w.width * scale / 2, wordCY - w.height * scale / 2);

      final baseCol = Color.lerp(cold, c.text.color, (0.35 + 0.65 * lit).clamp(0.0, 1.0))!;
      final cableCol = Color.lerp(baseCol, hot, (0.18 + 0.36 * active).clamp(0.0, 1.0))!;
      final glowCol = Color.lerp(hot, c.text.color, (0.10 + 0.28 * lit).clamp(0.0, 1.0))!;

      for (final run in w.runs) {
        final local = _clamp01((t - base - run.delay) / _assemblyTime);
        final assembled = _outCubic(local);
        final exitLocal = _clamp01((t - line.exit - run.delay * 0.35) / (_exitTime * 0.72));
        final progress = assembled * (1 - _inOutCubic(exitLocal));
        final a = tx(run.a);
        final b = tx(run.b);
        final start = _mix(tx(run.tangleA), a, progress);
        final end = _mix(tx(run.tangleB), b, progress);
        final lineC1 = Offset(a.dx + (b.dx - a.dx) / 3, a.dy + (b.dy - a.dy) / 3);
        final lineC2 = Offset(a.dx + (b.dx - a.dx) * 2 / 3, a.dy + (b.dy - a.dy) * 2 / 3);
        final c1 = _mix(tx(run.tangleC1), lineC1, progress);
        final c2 = _mix(tx(run.tangleC2), lineC2, progress);
        final sag = (1 - progress) * progress * 4 * run.wobble * (calm ? 0.25 : 1);
        final swayY = progress > 0.97 && !calm ? math.sin(t * 1.8 + run.seed) * 0.35 * doc.unit * progress : 0.0;
        final path = Path()
          ..moveTo(start.dx, start.dy)
          ..cubicTo(c1.dx, c1.dy + sag + swayY, c2.dx, c2.dy - sag + swayY, end.dx, end.dy);

        final wK = run.width * (0.72 + 0.28 * progress) * math.max(scale, 0.5);
        final glowA = ((0.07 + 0.20 * lit + 0.12 * active) * wordFade * (0.35 + 0.65 * progress)).clamp(0.0, 1.0);

        shadowPaint
          ..color = Colors.black.withValues(alpha: (0.34 * wordFade).clamp(0.0, 1.0))
          ..strokeWidth = wK + 2.2;
        canvas.drawPath(path, shadowPaint);
        glowPaint
          ..color = glowCol.withValues(alpha: glowA)
          ..strokeWidth = wK * 3.1;
        canvas.drawPath(path, glowPaint);
        corePaint
          ..color = cableCol.withValues(alpha: ((0.50 + 0.50 * progress) * wordFade).clamp(0.0, 1.0))
          ..strokeWidth = wK;
        canvas.drawPath(path, corePaint);
        hiPaint
          ..color = white.withValues(alpha: ((0.22 + 0.34 * lit + 0.16 * active) * wordFade).clamp(0.0, 1.0))
          ..strokeWidth = math.max(0.55, wK * 0.27);
        canvas.drawPath(path, hiPaint);

        // Braided jacket: short dark beads along locked strands.
        if (!calm && progress > 0.975 && wK > 0.9) {
          final len = (b - a).distance;
          final segments = (len / math.max(1.0, wK * 1.8)).floor().clamp(0, 7);
          if (segments > 0) {
            braidPaint
              ..color = const Color(0x5905080D).withValues(alpha: 0.36 * wordFade)
              ..strokeWidth = math.max(0.5, wK * 0.44);
            final dir = (b - a) / math.max(len, 0.001);
            for (var k = 1; k <= segments; k++) {
              final q = _mix(a, b, k / (segments + 1));
              final off = Offset(-dir.dy, dir.dx) * (wK * 0.16 * (k.isOdd ? 1 : -1));
              canvas.drawCircle(q + off, math.max(0.45, wK * 0.2), braidPaint);
            }
          }
        }

        // Tiny sparks when the strand locks.
        final lockAge = t - (base + run.delay + _assemblyTime);
        if (!calm && lockAge > 0 && lockAge < 0.42) {
          final s = math.sin(_clamp01(lockAge / 0.42) * math.pi);
          final sparkCenter = _mix(start, end, 0.5);
          for (var k = 0; k < 4; k++) {
            final angle = run.seed + k * 1.9 + lockAge * 4;
            final reach = (2.5 + k * 2.2) * doc.unit * (1 + lockAge * 2.2);
            final sp = Offset(
              sparkCenter.dx + math.cos(angle) * reach * 2.1,
              sparkCenter.dy + math.sin(angle) * reach * 1.4,
            );
            dotPaint.color = Color.lerp(glowCol, white, 0.55)!.withValues(alpha: (0.86 * s * wordFade).clamp(0.0, 1.0));
            canvas.drawCircle(sp, math.max(0.5, (1.35 - k * 0.16) * doc.unit), dotPaint);
          }
        }
      }

      // Pressure clamps and compact plugs at each end of the assembled word.
      if (lit > 0.02 && exitK < 0.7) {
        final clampAlpha = (lit * fade * (1 - exitK)).clamp(0.0, 1.0);
        final left = Offset(origin.dx - cell * 1.0, wordCY);
        final right = Offset(origin.dx + w.width * scale + cell * 1.0, wordCY);
        for (final entry in [(0, left), (1, right)]) {
          final side = entry.$1;
          final point = entry.$2;
          final cw = cell * 2.1;
          final ch = cell * 2.7;
          final rect = RRect.fromRectAndRadius(
            Rect.fromCenter(center: point, width: cw, height: ch),
            Radius.circular(cell * 0.52),
          );
          fillPaint.color = const Color(0xEB0A0F14).withValues(alpha: 0.92 * clampAlpha);
          canvas.drawRRect(rect, fillPaint);
          linePaint
            ..color = Color.lerp(hot, c.text.color, 0.35)!.withValues(alpha: 0.72 * clampAlpha)
            ..strokeWidth = math.max(0.72, cell * 0.12);
          canvas.drawRRect(rect, linePaint);
          for (var k = 0; k < 2; k++) {
            final py = rect.top + rect.height * (k == 0 ? 0.31 : 0.69);
            final pr = math.max(0.8, cell * 0.15);
            final px = point.dx + (side == 0 ? -cw * 0.18 : cw * 0.18);
            dotPaint.color = Color.lerp(hot, white, 0.2)!.withValues(alpha: 0.88 * clampAlpha);
            canvas.drawCircle(Offset(px, py), pr, dotPaint);
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CablesPainter oldDelegate) {
    return oldDelegate.args.time != args.time ||
        oldDelegate.args.lineIndex != args.lineIndex ||
        oldDelegate.args.canvas != args.canvas ||
        oldDelegate.args.colors != args.colors ||
        oldDelegate.args.settings.reduceMotion != args.settings.reduceMotion;
  }
}
