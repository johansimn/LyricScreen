import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/album_colors.dart';
import '../../core/models.dart';
import 'effect_stage.dart';

/// Mosaic: luminous glass tiles fly in on curved, spinning paths and settle onto a
/// grout grid inside the letterforms. Sung words lift in a ripple of light, and
/// finished lines dissolve into an undulating tile wave while the next line forms.
///
/// This is the mobile twin of the macOS `MosaicStyle`: the same 5x7 tile
/// letterforms, wrapping rules, arrival choreography, ripples, glints and exit
/// wave. Layout is cached per lyric timeline and canvas; frames are a pure
/// function of song time.
class MosaicStage extends StatelessWidget {
  const MosaicStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) {
    final layout = _layoutFor(args);
    return SizedBox(
      width: args.canvas.width,
      height: args.canvas.height,
      child: CustomPaint(
        painter: _MosaicPainter(
          layout: layout,
          time: args.time,
          colors: args.colors,
          reduceMotion: args.settings.reduceMotion,
          preview: args.preview,
        ),
      ),
    );
  }
}

const int _glyphRows = 7;
const int _glyphCols = 5;

/// Compact 5x7 tiled alphabet shared with the macOS renderer.
const Map<String, List<int>> _glyphs = {
  'A': [14, 17, 17, 31, 17, 17, 17],
  'B': [30, 17, 17, 30, 17, 17, 30],
  'C': [15, 16, 16, 16, 16, 16, 15],
  'D': [30, 17, 17, 17, 17, 17, 30],
  'E': [31, 16, 16, 30, 16, 16, 31],
  'F': [31, 16, 16, 30, 16, 16, 16],
  'G': [15, 16, 16, 23, 17, 17, 15],
  'H': [17, 17, 17, 31, 17, 17, 17],
  'I': [31, 4, 4, 4, 4, 4, 31],
  'J': [7, 2, 2, 2, 2, 18, 12],
  'K': [17, 18, 20, 24, 20, 18, 17],
  'L': [16, 16, 16, 16, 16, 16, 31],
  'M': [17, 27, 21, 21, 17, 17, 17],
  'N': [17, 25, 21, 19, 17, 17, 17],
  'O': [14, 17, 17, 17, 17, 17, 14],
  'P': [30, 17, 17, 30, 16, 16, 16],
  'Q': [14, 17, 17, 17, 21, 18, 13],
  'R': [30, 17, 17, 30, 20, 18, 17],
  'S': [15, 16, 16, 14, 1, 1, 30],
  'T': [31, 4, 4, 4, 4, 4, 4],
  'U': [17, 17, 17, 17, 17, 17, 14],
  'V': [17, 17, 17, 17, 17, 10, 4],
  'W': [17, 17, 17, 21, 21, 21, 10],
  'X': [17, 17, 10, 4, 10, 17, 17],
  'Y': [17, 17, 10, 4, 4, 4, 4],
  'Z': [31, 1, 2, 4, 8, 16, 31],
  '0': [14, 17, 19, 21, 25, 17, 14],
  '1': [4, 12, 4, 4, 4, 4, 14],
  '2': [14, 17, 1, 2, 4, 8, 31],
  '3': [30, 1, 1, 14, 1, 1, 30],
  '4': [2, 6, 10, 18, 31, 2, 2],
  '5': [31, 16, 30, 1, 1, 17, 14],
  '6': [6, 8, 16, 30, 17, 17, 14],
  '7': [31, 1, 2, 4, 8, 8, 8],
  '8': [14, 17, 17, 14, 17, 17, 14],
  '9': [14, 17, 17, 15, 1, 2, 12],
  "'": [4, 4, 8, 0, 0, 0, 0],
  ',': [0, 0, 0, 0, 4, 4, 8],
  '.': [0, 0, 0, 0, 0, 6, 6],
  '!': [4, 4, 4, 4, 4, 0, 4],
  '?': [14, 17, 1, 2, 4, 0, 4],
  '-': [0, 0, 0, 31, 0, 0, 0],
  ':': [0, 6, 6, 0, 6, 6, 0],
  ';': [0, 6, 6, 0, 6, 8, 0],
  '&': [12, 18, 20, 8, 21, 18, 13],
  '/': [1, 2, 2, 4, 8, 8, 16],
  '+': [0, 4, 4, 31, 4, 4, 0],
  '"': [10, 10, 0, 0, 0, 0, 0],
  '(': [2, 4, 8, 8, 8, 4, 2],
  ')': [8, 4, 2, 2, 2, 4, 8],
  '=': [0, 0, 31, 0, 31, 0, 0],
  '_': [0, 0, 0, 0, 0, 0, 31],
  '*': [0, 21, 14, 31, 14, 21, 0],
};

class _Tile {
  const _Tile({
    required this.x,
    required this.y,
    required this.size,
    required this.word,
    required this.tone,
    required this.phase,
    required this.spinStart,
    required this.startDistance,
    required this.startAngle,
    required this.curve,
    required this.arriveStart,
    required this.arriveDuration,
  });

  final double x, y, size;
  final int word;
  final double tone, phase, spinStart, startDistance, startAngle, curve;
  final double arriveStart, arriveDuration;
}

class _MosaicWord {
  const _MosaicWord({
    required this.index,
    required this.start,
    required this.end,
    required this.centerX,
    required this.centerY,
    required this.glowRadius,
    required this.tiles,
  });

  final int index;
  final double start, end;
  final double centerX, centerY, glowRadius;
  final List<_Tile> tiles;
}

class _MosaicLine {
  const _MosaicLine({
    required this.start,
    required this.end,
    required this.enter,
    required this.exitStart,
    required this.exitDuration,
    required this.words,
  });

  final double start, end, enter, exitStart, exitDuration;
  final List<_MosaicWord> words;
}

class _Shard {
  const _Shard({
    required this.x,
    required this.y,
    required this.size,
    required this.angle,
    required this.tone,
    required this.phase,
    required this.driftX,
    required this.driftY,
  });

  final double x, y, size, angle, tone, phase, driftX, driftY;
}

class _MosaicLayout {
  const _MosaicLayout({
    required this.lines,
    required this.shards,
    required this.unit,
    required this.canvas,
  });

  final List<_MosaicLine> lines;
  final List<_Shard> shards;
  final double unit;
  final Size canvas;
}

class _Rng {
  _Rng(int seed) : _state = (seed & 0x7FFFFFFF) == 0 ? 0x1234567 : seed & 0x7FFFFFFF;

  int _state;

  double unit() {
    _state = (1103515245 * _state + 12345) & 0x7FFFFFFF;
    return _state / 0x80000000;
  }

  double range(double a, double b) => a + (b - a) * unit();
}

int _stableHash(String s) {
  var h = 0x811C9DC5;
  for (final rune in s.runes) {
    h ^= rune;
    h = (h * 0x01000193) & 0x7FFFFFFF;
  }
  return h;
}

int _wordColumns(String text) {
  var cols = 0;
  for (final rune in text.toUpperCase().runes) {
    final ch = String.fromCharCode(rune);
    if (ch == ' ') {
      cols += 2;
    } else if (_glyphs.containsKey(ch)) {
      cols += _glyphCols + 1;
    } else {
      cols += 2;
    }
  }
  return math.max(1, cols - 1);
}

List<(int, int)> _wordCells(String text) {
  final cells = <(int, int)>[];
  var cursor = 0;
  for (final rune in text.toUpperCase().runes) {
    final ch = String.fromCharCode(rune);
    if (ch == ' ') {
      cursor += 2;
      continue;
    }
    final rows = _glyphs[ch];
    if (rows == null) {
      cursor += 2;
      continue;
    }
    for (var r = 0; r < rows.length; r++) {
      final mask = rows[r];
      for (var c = 0; c < _glyphCols; c++) {
        if ((mask & (1 << (_glyphCols - 1 - c))) != 0) {
          cells.add((cursor + c, r));
        }
      }
    }
    cursor += _glyphCols + 1;
  }
  return cells;
}

class _WordSource {
  const _WordSource(this.text, this.start, this.end);
  final String text;
  final double start, end;
}

_MosaicLayout _layoutFor(EffectStageArgs args) {
  final key = _LayoutKey(
    lyrics: identityHashCode(args.lyrics),
    lineCount: args.lyrics.lines.length,
    firstText: args.lyrics.lines.isEmpty ? '' : args.lyrics.lines.first.text,
    width: args.canvas.width,
    height: args.canvas.height,
    textScale: args.settings.textScale,
    preview: args.preview,
  );
  final existing = _layoutCache[key];
  if (existing != null) return existing;
  final layout = _buildLayout(args);
  if (_layoutCache.length >= 4) {
    _layoutCache.remove(_layoutCache.keys.first);
  }
  _layoutCache[key] = layout;
  return layout;
}

class _LayoutKey {
  const _LayoutKey({
    required this.lyrics,
    required this.lineCount,
    required this.firstText,
    required this.width,
    required this.height,
    required this.textScale,
    required this.preview,
  });

  final int lyrics, lineCount;
  final double width, height, textScale;
  final String firstText;
  final bool preview;

  @override
  bool operator ==(Object other) =>
      other is _LayoutKey &&
      other.lyrics == lyrics &&
      other.lineCount == lineCount &&
      other.firstText == firstText &&
      other.width == width &&
      other.height == height &&
      other.textScale == textScale &&
      other.preview == preview;

  @override
  int get hashCode => Object.hash(lyrics, lineCount, firstText, width, height, textScale, preview);
}

final Map<_LayoutKey, _MosaicLayout> _layoutCache = {};

const double _enterLead = 0.78;
const double _exitLead = 0.22;
const double _exitDuration = 0.86;
const double _rowGapCols = 2.2;

_MosaicLayout _buildLayout(EffectStageArgs args) {
  final W = args.canvas.width;
  final H = args.canvas.height;
  final unit = math.max(math.min(W / 1512, H / 560), 0.18);
  final quality = args.settings.reduceMotion ? 0.62 : 1.0;
  final sizeScale = args.settings.textScale.clamp(0.65, 1.45).toDouble();
  final basePitch = math.max(3.0, math.min(W, H) * 0.0255 * sizeScale);
  final usableW = W * 0.82;

  final shards = <_Shard>[];
  final shardCount = args.preview ? 14 : math.max(8, ((W < 520 ? 32 : 52) * quality).round());
  final seed = _stableHash(args.lyrics.lines.map((l) => l.text).join('|'));
  final shardRng = _Rng(seed ^ 0x4D4F5341);
  for (var i = 0; i < shardCount; i++) {
    shards.add(_Shard(
      x: shardRng.range(-0.04, 1.04),
      y: shardRng.range(-0.04, 1.04),
      size: shardRng.range(5, 19) * math.max(unit, 0.55),
      angle: shardRng.range(-0.9, 0.9),
      tone: shardRng.unit(),
      phase: shardRng.range(0, math.pi * 2),
      driftX: shardRng.range(-16, 16),
      driftY: shardRng.range(-11, 11),
    ));
  }

  final lines = <_MosaicLine>[];
  for (var li = 0; li < args.lyrics.lines.length; li++) {
    final line = args.lyrics.lines[li];
    final lineRng = _Rng(_stableHash('${line.text}|$li|${line.start}') ^ 0x51A7);
    var sourceWords = <_WordSource>[
      for (final w in line.words) _WordSource(w.display, w.start, w.end),
    ];
    if (sourceWords.isEmpty) {
      final text = line.displayText;
      if (text.isNotEmpty) {
        sourceWords = [_WordSource(text, line.start, math.max(line.start + 0.7, line.end))];
      }
    }
    if (sourceWords.isEmpty) continue;

    final wordWidths = [for (final w in sourceWords) _wordColumns(w.text)];
    final widest = wordWidths.fold<int>(1, math.max);
    var pitch = basePitch;
    if (widest * pitch > usableW) pitch = usableW / widest;
    final maxCols = math.max(5, (usableW / math.max(pitch, 0.5)).floor());

    final rows = <List<int>>[];
    var current = <int>[];
    var currentCols = 0;
    for (var wi = 0; wi < wordWidths.length; wi++) {
      final cols = wordWidths[wi];
      final need = current.isEmpty ? cols : currentCols + 2 + cols;
      if (current.isNotEmpty && need > maxCols) {
        rows.add(current);
        current = [wi];
        currentCols = cols;
      } else {
        current.add(wi);
        currentCols = need;
      }
    }
    if (current.isNotEmpty) rows.add(current);

    final rowStep = _glyphRows * pitch + _rowGapCols * pitch;
    final totalH = rows.length * _glyphRows * pitch + math.max(rows.length - 1, 0) * _rowGapCols * pitch;
    final fit = math.min(1.0, (H * 0.76) / math.max(totalH, 1));
    final p = pitch * fit;
    final blockH = rows.length * _glyphRows * p + math.max(rows.length - 1, 0) * _rowGapCols * p;
    final blockTop = H * 0.5 - blockH / 2;
    final tileSize = math.max(1.5, p * 0.86);

    final firstStart = sourceWords.map((w) => w.start).reduce(math.min);
    final enter = firstStart - _enterLead;
    final exitStart = line.end - _exitLead;

    final words = <_MosaicWord>[];
    for (var wi = 0; wi < sourceWords.length; wi++) {
      final source = sourceWords[wi];
      final cols = wordWidths[wi];
      final cells = _wordCells(source.text);
      if (cells.isEmpty) continue;

      var rowIndex = 0;
      var slotStartCol = 0;
      for (var r = 0; r < rows.length; r++) {
        if (!rows[r].contains(wi)) continue;
        rowIndex = r;
        var cursor = 0;
        for (final item in rows[r]) {
          if (item == wi) break;
          cursor += wordWidths[item] + 2;
        }
        slotStartCol = cursor;
        break;
      }
      final row = rows[rowIndex];
      final rowCols = row.fold<int>(0, (a, b) => a + wordWidths[b]) + math.max(row.length - 1, 0) * 2;
      final rowStartX = W / 2 - rowCols * p / 2;
      final rowTop = blockTop + rowIndex * rowStep * fit;

      final tiles = <_Tile>[];
      var sumX = 0.0, sumY = 0.0;
      final denom = math.max(cols, 1);
      for (final cell in cells) {
        final col = cell.$1, rowCell = cell.$2;
        final x = rowStartX + (slotStartCol + col + 0.5) * p;
        final y = rowTop + (rowCell + 0.5) * p;
        final colNorm = col / denom;
        final arriveStart = source.start - 0.58 + 0.15 * colNorm + lineRng.range(-0.035, 0.055);
        final arriveDuration = lineRng.range(0.39, 0.47);
        tiles.add(_Tile(
          x: x,
          y: y,
          size: tileSize,
          word: wi,
          tone: lineRng.unit(),
          phase: lineRng.range(0, math.pi * 2),
          spinStart: lineRng.range(-2.6, 2.6),
          startDistance: lineRng.range(0.24, 0.62) * math.max(W, H),
          startAngle: lineRng.range(0, math.pi * 2),
          curve: lineRng.range(-1, 1),
          arriveStart: arriveStart,
          arriveDuration: arriveDuration,
        ));
        sumX += x;
        sumY += y;
      }
      if (tiles.isEmpty) continue;
      final cx = sumX / tiles.length;
      final cy = sumY / tiles.length;
      final glowRadius = math.max(7.5 * p, cols * p * 0.58);
      words.add(_MosaicWord(
        index: wi,
        start: source.start,
        end: source.end,
        centerX: cx,
        centerY: cy,
        glowRadius: glowRadius,
        tiles: tiles,
      ));
    }
    if (words.isEmpty) continue;
    lines.add(_MosaicLine(
      start: line.start,
      end: line.end,
      enter: enter,
      exitStart: exitStart,
      exitDuration: _exitDuration,
      words: words,
    ));
  }

  return _MosaicLayout(lines: lines, shards: shards, unit: unit, canvas: args.canvas);
}

class _MosaicPainter extends CustomPainter {
  const _MosaicPainter({
    required this.layout,
    required this.time,
    required this.colors,
    required this.reduceMotion,
    required this.preview,
  });

  final _MosaicLayout layout;
  final double time;
  final LyricColors colors;
  final bool reduceMotion;
  final bool preview;

  static double _clamp01(double x) => x.clamp(0.0, 1.0).toDouble();
  static double _smoothstep(double e0, double e1, double x) {
    final t = _clamp01((x - e0) / (e1 - e0));
    return t * t * (3 - 2 * t);
  }

  static double _outCubic(double t) {
    final u = 1 - _clamp01(t);
    return 1 - u * u * u;
  }

  static double _inOutCubic(double t) {
    final x = _clamp01(t);
    return x < 0.5 ? 4 * x * x * x : 1 - math.pow(-2 * x + 2, 3) / 2;
  }

  static double _outBack(double t, [double s = 1.70158]) {
    final u = _clamp01(t);
    final x = u * u * (2 - u) - 1;
    return 1 + x * x * ((s + 1) * x + s);
  }

  static Color _rgba(RGBA c, [double? alpha]) => Color.fromRGBO(
        (c.r.clamp(0.0, 1.0) * 255).round().clamp(0, 255).toInt(),
        (c.g.clamp(0.0, 1.0) * 255).round().clamp(0, 255).toInt(),
        (c.b.clamp(0.0, 1.0) * 255).round().clamp(0, 255).toInt(),
        (alpha ?? c.a).clamp(0.0, 1.0).toDouble(),
      );

  @override
  void paint(Canvas canvas, Size size) {
    if (layout.lines.isEmpty) return;
    final W = layout.canvas.width;
    final H = layout.canvas.height;
    _drawBackground(canvas, W, H);
    for (final line in layout.lines) {
      if (time < line.enter || time > line.exitStart + line.exitDuration) continue;
      _drawLine(canvas, line, W, H);
    }
  }

  void _drawBackground(Canvas canvas, double W, double H) {
    final center = Offset(W * 0.5, H * 0.5);
    final radius = math.max(W, H) * 0.62;
    final glowRect = Rect.fromCenter(center: center, width: radius * 2, height: radius * 1.44);
    final glowPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          _rgba(colors.highlight, 0.10),
          _rgba(colors.highlight, 0.035),
          _rgba(colors.highlight, 0.0),
        ],
      ).createShader(glowRect);
    canvas.drawOval(glowRect, glowPaint);

    for (final shard in layout.shards) {
      final drift = reduceMotion ? 0.0 : 1.0;
      final x = shard.x * W + math.sin(time * 0.16 + shard.phase) * shard.driftX * layout.unit * drift;
      final y = shard.y * H + math.cos(time * 0.13 + shard.phase * 1.7) * shard.driftY * layout.unit * drift;
      final sz = shard.size * (1 + 0.08 * math.sin(time * 0.3 + shard.phase));
      final angle = shard.angle + (reduceMotion ? 0.0 : math.sin(time * 0.11 + shard.phase) * 0.16);
      final base = colors.text.mix(colors.highlight, shard.tone * 0.7);
      final rect = Rect.fromCenter(center: Offset.zero, width: sz, height: sz);
      final rrect = RRect.fromRectAndRadius(rect, Radius.circular(sz * 0.18));
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(angle);
      canvas.drawRRect(
        rrect,
        Paint()..color = _rgba(base, 0.055 + 0.045 * shard.tone),
      );
      canvas.drawRRect(
        rrect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.7
          ..color = _rgba(base, 0.10),
      );
      canvas.restore();
    }
  }

  void _drawLine(Canvas canvas, _MosaicLine line, double W, double H) {
    final lineExit = _clamp01((time - line.exitStart) / line.exitDuration);
    final text = colors.text;
    final highlight = colors.highlight;
    final secondary = colors.secondary;
    final unit = layout.unit;

    for (final word in line.words) {
      final lit = _smoothstep(word.start - 0.10, word.start + 0.14, time);
      final age = math.max(0.0, time - word.start);
      final punch = math.exp(-age * 3.4) * _smoothstep(word.start - 0.03, word.start + 0.045, time);
      final held = 1 - 0.28 * _smoothstep(word.end - 0.08, word.end + 0.18, time);
      final energy = math.min(1.35, (lit * 0.58 + 0.22 * lit * held + 0.48 * punch) * (1 - lineExit * 0.8));

      if (energy > 0.015 && lineExit < 0.92) {
        final r = word.glowRadius * (1 + 0.22 * energy);
        final c = Offset(word.centerX, word.centerY);
        final rect = Rect.fromCenter(center: c, width: r * 2, height: r * 1.44);
        final glowPaint = Paint()
          ..shader = RadialGradient(
            colors: [
              _rgba(highlight, 0.22 * energy * (1 - lineExit)),
              _rgba(secondary, 0.07 * energy * (1 - lineExit)),
              _rgba(highlight, 0.0),
            ],
          ).createShader(rect);
        canvas.drawOval(rect, glowPaint);
      }

      for (final tile in word.tiles) {
        final progress = _clamp01((time - tile.arriveStart) / math.max(tile.arriveDuration, 0.01));
        final ghostAlpha = _smoothstep(line.enter, line.enter + 0.40, time) * 0.11 * (1 - lineExit);
        if (progress <= 0) {
          if (ghostAlpha > 0.004 && lineExit < 0.98) {
            final s = tile.size;
            final rect = Rect.fromCenter(center: Offset(tile.x, tile.y), width: s, height: s);
            final rrect = RRect.fromRectAndRadius(rect, Radius.circular(s * 0.15));
            canvas.drawRRect(rrect, Paint()..color = _rgba(text, ghostAlpha));
          }
          continue;
        }

        final fly = _outCubic(progress);
        final easeIn = _inOutCubic(progress);
        final perp = tile.startAngle + math.pi / 2;
        final curl = math.sin(easeIn * math.pi) * tile.curve * 58 * unit;
        final sx = tile.x + math.cos(tile.startAngle) * tile.startDistance;
        final sy = tile.y + math.sin(tile.startAngle) * tile.startDistance * 0.72;
        var x = sx + (tile.x - sx) * fly + math.cos(perp) * curl;
        var y = sy + (tile.y - sy) * fly + math.sin(perp) * curl * 0.72;
        var rotation = tile.spinStart * (1 - fly);

        final dx = tile.x - word.centerX, dy = tile.y - word.centerY;
        final dist = math.sqrt(dx * dx + dy * dy);
        final wavePhase = age * 7.2 - dist * 0.034;
        final waveEnv = math.exp(-math.max(age, 0) * 2.9) * _smoothstep(-0.02, 0.07, age);
        final pop = math.max(0.0, 0.5 + 0.5 * math.sin(wavePhase)) * waveEnv;
        rotation += math.sin(age * 4.2 + tile.phase) * 0.16 * pop;

        final glint = math.pow(
                math.max(0.0, math.sin(time * 1.15 + tile.phase * 1.6 + tile.x * 0.026 + tile.y * 0.017)), 13)
            .toDouble();

        var exitAlpha = 1.0;
        if (lineExit > 0) {
          final wave = _clamp01(lineExit * 1.55 - (tile.x / math.max(W, 1)) * 0.30 - tile.tone * 0.10);
          final waveEase = _inOutCubic(wave);
          x += waveEase * W * 0.22 + math.sin(tile.y * 0.018 + wave * 7.5 + tile.phase) * 24 * unit * wave;
          y -= waveEase * H * 0.30 + math.cos(tile.x * 0.015 + wave * 6.0 + tile.phase) * 17 * unit * wave;
          rotation += waveEase * tile.spinStart * 0.55;
          exitAlpha = math.pow(1 - wave, 1.25).toDouble();
        }
        if (exitAlpha <= 0.006) continue;

        final scale = (0.42 + 0.58 * _outBack(progress)) *
            (1 + 0.13 * pop + 0.035 * energy - 0.42 * (1 - exitAlpha));
        final alpha = (0.42 + 0.58 * progress) * (0.78 + 0.22 * lit) * exitAlpha * (0.84 + 0.16 * fly);

        final tone = tile.tone;
        final RGBA base;
        if (tone < 0.56) {
          base = text.mix(highlight, 0.08 + 0.28 * tone);
        } else if (tone < 0.86) {
          base = highlight.mix(text, 0.28 + 0.38 * ((tone - 0.56) / 0.30));
        } else {
          base = highlight.mix(secondary, 0.32 + 0.20 * (tone - 0.86) / 0.14);
        }
        final litWhite = base.mix(const RGBA(1, 1, 1), 0.10 + 0.16 * energy + 0.25 * pop + 0.10 * glint);
        final tileColor = _rgba(litWhite, math.min(1.0, alpha * (0.86 + 0.14 * progress) + 0.06 * glint));

        final s = tile.size * scale;
        final half = s / 2;
        final corner = s * 0.16;
        final rect = Rect.fromLTWH(-half, -half, s, s);
        final shape = RRect.fromRectAndRadius(rect, Radius.circular(corner));
        final shadowRect = RRect.fromRectAndRadius(
          Rect.fromLTWH(-half, -half + s * 0.16, s, s),
          Radius.circular(corner),
        );

        canvas.save();
        canvas.translate(x, y);
        if (rotation.abs() > 0.001) canvas.rotate(rotation);
        if ((scale - 1).abs() > 0.001) canvas.scale(scale, scale);

        canvas.drawRRect(shadowRect, Paint()..color = _rgba(const RGBA(0.01, 0.012, 0.025), 0.66 * alpha));
        canvas.drawRRect(shape, Paint()..color = tileColor);

        if (s > 2.2) {
          final inset = math.max(0.35, s * 0.085);
          final highlightPaint = Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = math.max(0.45, s * 0.055)
            ..color = _rgba(const RGBA(1, 1, 1), 0.42 * alpha);
          final top = Path()
            ..moveTo(-half + inset + corner * 0.65, -half + inset)
            ..lineTo(half - inset - corner * 0.65, -half + inset);
          canvas.drawPath(top, highlightPaint);

          final leftPaint = Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = math.max(0.40, s * 0.045)
            ..color = _rgba(const RGBA(1, 1, 1), 0.24 * alpha);
          final left = Path()
            ..moveTo(-half + inset, -half + inset + corner * 0.65)
            ..lineTo(-half + inset, half - inset - corner * 0.65);
          canvas.drawPath(left, leftPaint);

          final bottomPaint = Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = math.max(0.5, s * 0.07)
            ..color = _rgba(const RGBA(0, 0, 0), 0.36 * alpha);
          final bottom = Path()
            ..moveTo(-half + inset + corner * 0.65, half - inset)
            ..lineTo(half - inset - corner * 0.65, half - inset);
          canvas.drawPath(bottom, bottomPaint);

          final catchLight = math.max(0.04, glint * 0.62 + pop * 0.20 + energy * 0.09);
          if (catchLight > 0.045 && s > 3.0) {
            final gx = -half + s * 0.25;
            final gy = -half + s * 0.20;
            final glintPath = Path()
              ..moveTo(gx, gy + s * 0.26)
              ..lineTo(gx + s * 0.14, gy)
              ..lineTo(gx + s * 0.27, gy)
              ..lineTo(gx + s * 0.13, gy + s * 0.26)
              ..close();
            canvas.drawPath(
              glintPath,
              Paint()..color = _rgba(const RGBA(1, 1, 1), math.min(0.72, catchLight) * alpha),
            );
          }
        }

        if (progress < 1 && progress > 0.05 && !reduceMotion && s > 2.0) {
          final spark = (1 - progress) * (1 - progress);
          final speedX = math.cos(tile.startAngle) * tile.startDistance * (1 - fly) * 0.45;
          final speedY = math.sin(tile.startAngle) * tile.startDistance * 0.72 * (1 - fly) * 0.45;
          final tail = Path()
            ..moveTo(x + speedX * 0.08, y + speedY * 0.08)
            ..lineTo(x + speedX * 0.50, y + speedY * 0.50);
          canvas.drawPath(
            tail,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeCap = StrokeCap.round
              ..strokeWidth = math.max(0.5, s * 0.10)
              ..color = _rgba(litWhite, 0.26 * spark * alpha),
          );
        }
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MosaicPainter old) =>
      old.time != time ||
      old.layout != layout ||
      old.colors != colors ||
      old.reduceMotion != reduceMotion ||
      old.preview != preview;
}
