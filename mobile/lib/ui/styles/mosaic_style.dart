import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'effect_stage.dart';
import 'glyph_fx.dart';
import 'mac_kit.dart' show FrameDemand, MacShownFrame, macDemandDue;

/// Mosaic: tesserae cut from the typeset letters. A compact rosette opens into the lyric, sung
/// words glint, and at the end of the line the tiles turn inward and rejoin at the centre.
///
/// Flutter twin of the macOS `MosaicStyle` (1.1.27). The Mac intersects each glyph outline with a
/// grid of cells; Flutter has no glyph outlines, so each letter is rendered once into a white
/// mask atlas and every tile is a textured quad that samples its cell of that mask. All the tiles
/// of a line go to the GPU in one `drawVertices` call. Frames are a pure function of song time.
class MosaicStage extends StatefulWidget {
  const MosaicStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  State<MosaicStage> createState() => _MosaicStageState();
}

/// The stage's picture and frame demand at song time t, for tests.
@visibleForTesting
({void Function(Canvas canvas, Size size, double t) paint, FrameDemand Function(double t) demand}) debugMosaicFrames(EffectStageArgs args) {
  final p = _mosaicPrepared(args, 1);
  final rm = args.settings.reduceMotion;
  return (
    paint: (canvas, size, t) => _MosaicPainter(p, t, rm, args.preview, MacShownFrame()).paint(canvas, size),
    demand: (t) => p.score.demand(t, reduceMotion: rm, lowPower: args.preview),
  );
}

class _MosaicStageState extends State<MosaicStage> {
  final _shown = MacShownFrame();

  @override
  Widget build(BuildContext context) {
    final args = widget.args;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    final p = _mosaicPrepared(args, dpr);
    return SizedBox(
      width: args.canvas.width,
      height: args.canvas.height,
      child: RepaintBoundary(
        child: CustomPaint(
          size: args.canvas,
          painter: _MosaicPainter(p, args.time, args.settings.reduceMotion, args.preview, _shown),
        ),
      ),
    );
  }
}

class _Tile {
  const _Tile(this.src, this.center, this.half, this.tone, this.seed, this.spin);

  /// The tile's cell in the mask atlas, in atlas pixels.
  final Rect src;

  /// Cell centre relative to the word's left edge and its row's centre line.
  final Offset center;

  /// Half the cell's size, in points.
  final Size half;
  final int tone;
  final double seed, spin;
}

class _MosaicPrepared {
  const _MosaicPrepared({
    required this.score,
    required this.words,
    required this.atlas,
    required this.atlasScale,
    required this.background,
    required this.stone,
    required this.lit,
    required this.flecks,
    required this.W,
    required this.H,
  });

  final MaterialScore score;
  final Map<String, List<_Tile>> words;
  final ui.Image? atlas;
  final double atlasScale;
  final Color background;
  final List<Color> stone, lit;
  final List<Path> flecks;
  final double W, H;
}

final Map<String, _MosaicPrepared> _mosaicCache = <String, _MosaicPrepared>{};

_MosaicPrepared _mosaicPrepared(EffectStageArgs a, double dpr) {
  final c = a.colors, bg = a.albumBackground;
  final key = '${identityHashCode(a.lyrics)}|${a.lyrics.lines.length}|${a.canvas.width.toStringAsFixed(1)}x'
      '${a.canvas.height.toStringAsFixed(1)}|${a.settings.textScale.toStringAsFixed(3)}|${a.preview}|'
      '${a.settings.font.name}|$dpr|${c.highlight.argb}|${c.secondary.argb}|${bg?.shadow.argb}';
  final hit = _mosaicCache[key];
  if (hit != null) return hit;
  final built = _prepareMosaic(a, dpr);
  if (_mosaicCache.length >= 3) {
    final old = _mosaicCache.remove(_mosaicCache.keys.first);
    old?.atlas?.dispose();
  }
  _mosaicCache[key] = built;
  return built;
}

class _Cut {
  const _Cut(this.box, this.cells);
  final Rect box; // the letter's ink box, letter-local
  final List<Rect> cells; // inset cells, letter-local
}

_MosaicPrepared _prepareMosaic(EffectStageArgs args, double dpr) {
  final W = math.max(args.canvas.width, 1.0), H = math.max(args.canvas.height, 1.0);
  final lowPower = args.preview;
  final fs = macEffectFontSize(90, args.canvas, preview: !args.fullScreen, sizeScale: args.settings.textScale);
  final font = macLyricFont(fs, args.settings.font.family);
  final layout = buildGlyphLayout(args.lyrics, font, maxRow: W * 0.81, lineSpacing: 1.24);
  final score = MaterialScore.build(args.lyrics, layout, args.canvas);
  final songSeed = fxSongSeed(args.lyrics);
  final pitch = fs * (lowPower ? 0.183 : 0.123);

  // Cut each distinct letter once: a grid over its ink box, each cell inset by a thin gap that
  // leaves the edges of the glass visible.
  final alphabet = <String, _Cut>{};
  _Cut cut(GlyphLetter l) {
    final hit = alphabet[l.text];
    if (hit != null) return hit;
    // The ink box is estimated (Flutter has no glyph bounds): grow it a little so no ink is lost.
    final box = l.box.shift(Offset(-l.x0, 0)).inflate(fs * 0.025);
    final rows = math.max(1, (box.height / pitch).round());
    final cols = math.max(1, (box.width / pitch).round());
    final dx = box.width / cols, dy = box.height / rows;
    final gap = math.min(dx, dy) * 0.037;
    final cells = <Rect>[
      for (var y = 0; y < rows; y++)
        for (var x = 0; x < cols; x++)
          Rect.fromLTWH(box.left + x * dx, box.top + y * dy, dx, dy).deflate(gap),
    ];
    return alphabet[l.text] = _Cut(box, cells);
  }

  for (final line in layout.lines) {
    for (final w in line.words) {
      for (final l in w.shape.letters) {
        if (l.visible) cut(l);
      }
    }
  }

  // Pack the letters into one white mask atlas.
  final atlasScale = math.min(3.0, math.max(1.0, dpr));
  const pad = 2.0;
  final slots = <String, Offset>{};
  var x = pad, y = pad, rowH = 0.0;
  const maxW = 2048.0;
  for (final e in alphabet.entries) {
    final w = e.value.box.width * atlasScale, h = e.value.box.height * atlasScale;
    if (x + w + pad > maxW && x > pad) {
      x = pad;
      y += rowH + pad;
      rowH = 0;
    }
    slots[e.key] = Offset(x, y);
    x += w + pad;
    rowH = math.max(rowH, h);
  }
  final atlasW = math.max(1, maxW.ceil()), atlasH = math.max(1, (y + rowH + pad).ceil());
  ui.Image? atlas;
  if (alphabet.isNotEmpty && atlasH <= 8192) {
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    for (final e in alphabet.entries) {
      final o = slots[e.key]!;
      final box = e.value.box;
      canvas.save();
      canvas.translate(o.dx, o.dy);
      canvas.scale(atlasScale);
      // Letter-local (0 = the letter's left advance edge, 0 = the word's centre line).
      paintGlyphText(canvas, e.key, font, Offset(-box.left, -box.top), layout.baseline);
      canvas.restore();
    }
    final pic = rec.endRecording();
    atlas = pic.toImageSync(atlasW, atlasH);
    pic.dispose();
  }

  final words = <String, List<_Tile>>{};
  for (final line in layout.lines) {
    for (var i = 0; i < line.words.length; i++) {
      final w = line.words[i];
      if (words.containsKey(w.text)) continue;
      final tiles = <_Tile>[];
      final seed = fxStableHash(w.text) ^ songSeed;
      for (final l in w.shape.letters) {
        if (!l.visible) continue;
        final c = alphabet[l.text]!;
        final o = slots[l.text]!;
        for (final cell in c.cells) {
          final (h0, h1, h2) = fxHash3(tiles.length, i, 2, seed);
          final src = Rect.fromLTWH(
            o.dx + (cell.left - c.box.left) * atlasScale,
            o.dy + (cell.top - c.box.top) * atlasScale,
            cell.width * atlasScale,
            cell.height * atlasScale,
          );
          tiles.add(_Tile(src, Offset(l.x0 + cell.center.dx, cell.center.dy), Size(cell.width / 2, cell.height / 2),
              math.min(6, (h0 * 7).floor()), h1, (h2 - 0.5) * 3.7));
        }
      }
      words[w.text] = tiles;
    }
  }

  final secondary = fxOpaque(fxFromRgba(args.colors.secondary));
  final highlight = fxOpaque(fxFromRgba(args.colors.highlight));
  final cool = fxMix(fxRgb(0.19, 0.48, 0.73), secondary, 0.26);
  final ivory = fxRgb(0.92, 0.98, 1);
  final amber = fxMix(highlight, fxRgb(1, 0.78, 0.46), 0.28);
  final stone = [
    cool,
    fxMix(cool, fxRgb(0.14, 0.88, 0.78), 0.64),
    fxMix(cool, ivory, 0.36),
    fxRgb(0.60, 0.73, 0.98),
    fxMix(cool, ivory, 0.64),
    fxRgb(0.66, 0.96, 0.94),
    ivory,
  ];
  final lit = [for (var k = 0; k < 7; k++) fxMix(amber, fxRgb(1, 1, 0.97), 0.13 + k * 0.135)];
  final shadow = args.albumBackground != null ? fxOpaque(fxFromRgba(args.albumBackground!.shadow)) : fxRgb(0, 0, 0);
  final dark = fxMix(fxRgb(0.016, 0.031, 0.060), shadow, 0.36);
  final flecks = [Path(), Path(), Path()];
  final rng = FxRandom(songSeed, 0xDEF);
  for (var i = 0; i < (lowPower ? 36 : 104); i++) {
    final fx = rng.range(0, W), fy = rng.range(0, H);
    final s = fs * rng.range(0.017, 0.088);
    flecks[i % 3].addRect(Rect.fromLTWH(fx, fy, s, s));
  }

  return _MosaicPrepared(
    score: score,
    words: words,
    atlas: atlas,
    atlasScale: atlasScale,
    background: dark,
    stone: stone,
    lit: lit,
    flecks: flecks,
    W: W,
    H: H,
  );
}

/// Line → tile placements for one frame, exposed for tests: (word text, tile count, placed share).
@visibleForTesting
({int lines, int tiles, double placed}) debugMosaicFrame(EffectStageArgs args, double t) {
  final p = _mosaicPrepared(args, 1);
  var tiles = 0, placedSum = 0.0;
  var lines = 0;
  for (final line in p.score.active(t)) {
    if (t >= line.gone) continue;
    lines++;
    final (open, close) = line.progress(t);
    for (final w in line.source.words) {
      for (final tile in p.words[w.text] ?? const <_Tile>[]) {
        final along = fxClamp01(tile.center.dx / math.max(1, w.width));
        final delay = 0.18 * tile.seed + 0.10 * along;
        final flip = fxSmoothstep(delay, 0.70 + delay, open);
        final turn = fxSmoothstep(0.25 - delay * 0.8, 0.99 - delay * 0.8, close);
        placedSum += args.settings.reduceMotion ? 1 : flip * (1 - turn);
        tiles++;
      }
    }
  }
  return (lines: lines, tiles: tiles, placed: tiles == 0 ? 0 : placedSum / tiles);
}

class _MosaicPainter extends CustomPainter {
  _MosaicPainter(this.p, this.t, this.rm, this.lowPower, this.shown);

  final _MosaicPrepared p;
  final double t;
  final bool rm, lowPower;
  final MacShownFrame shown;

  @override
  bool shouldRepaint(covariant _MosaicPainter old) {
    if (old.p != p || old.rm != rm || old.lowPower != lowPower) return true;
    // The Mac's frame driver: sleep while MosaicStyle.demand (MaterialLyrics) says nothing moves.
    final last = shown.t;
    return last == null || macDemandDue((at) => p.score.demand(at, reduceMotion: rm, lowPower: lowPower), rm, last, t);
  }

  @override
  void paint(Canvas canvas, Size size) {
    shown.t = t;
    final score = p.score;
    final fs = score.layout.fontSize;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.radial(score.center, math.max(p.W, p.H) * 0.61, [fxMix(p.background, p.stone[0], 0.20), p.background]),
    );
    for (var k = 0; k < p.flecks.length; k++) {
      canvas.drawPath(p.flecks[k], Paint()..color = fxAlpha(p.stone[k], 0.026 * (k + 1)));
    }
    final atlas = p.atlas;
    if (atlas == null) {
      canvas.restore();
      return;
    }
    final shader = ImageShader(atlas, TileMode.clamp, TileMode.clamp, Float64List.fromList(const [
      1, 0, 0, 0, //
      0, 1, 0, 0, //
      0, 0, 1, 0, //
      0, 0, 0, 1, //
    ]));
    final paint = Paint()
      ..shader = shader
      ..filterQuality = FilterQuality.medium;
    const white = Color(0xFFFFFFFF);
    final stroke = math.max(0.2, fs * 0.0035);

    for (final line in score.active(t)) {
      if (t >= line.gone) continue;
      final (open, close) = line.progress(t);
      final opacity = fxSmoothstep(0, 0.26, open) * (1 - fxSmoothstep(0.7, 1, close));
      if (opacity <= 0.002) continue;
      // 21 colour buckets, drawn in order as on the Mac: 7 stones, 7 lit, 7 glints (one colour).
      final buckets = List.generate(21, (_) => <(_Tile, List<double>)>[]);
      for (final w in line.source.words) {
        final row = score.layout.rowY(line.source, w.row, 0);
        final hot = fxSmoothstep(w.start - 0.1, w.start + 0.04, t) * (1 - fxSmoothstep(w.end, w.end + 0.16, t));
        final progress = fxClamp01((t - w.start) / math.max(0.1, w.end - w.start));
        for (final tile in p.words[w.text] ?? const <_Tile>[]) {
          final x = w.x + tile.center.dx;
          final y = row + tile.center.dy;
          final along = fxClamp01(tile.center.dx / math.max(1, w.width));
          final delay = 0.18 * tile.seed + 0.10 * along;
          final flip = fxSmoothstep(delay, 0.70 + delay, open);
          final turn = fxSmoothstep(0.25 - delay * 0.8, 0.99 - delay * 0.8, close);
          final placed = rm ? 1.0 : flip * (1 - turn);
          final angle = (1 - placed) * tile.spin + turn * (1 - turn) * 1.5;
          final radius = fs * (0.12 + 0.52 * tile.seed) * (1 - placed);
          final bow = placed * (1 - placed) * tile.spin;
          final dx = x * placed + radius * math.cos(tile.spin * 5) - y * bow * 0.47;
          final dy = y * placed + radius * math.sin(tile.spin * 5) + fs * bow * 2.4;
          final glint = math.max(0.0, 1 - (progress - along).abs() * 6) * hot;
          final lift = rm ? 0.0 : glint * 0.047 * fs;
          final scale = 0.41 + 0.59 * placed;
          final sx = scale * (1 - 0.62 * math.sin(math.pi * placed));
          final m = [
            sx * math.cos(angle), sx * math.sin(angle), //
            -scale * math.sin(angle), scale * math.cos(angle), //
            dx, dy - lift,
          ];
          final index = tile.tone + (glint > 0.54 ? 14 : (hot > 0.22 && along <= progress + 0.15 ? 7 : 0));
          buckets[index].add((tile, m));
        }
      }

      final positions = <double>[];
      final uvs = <double>[];
      final colors = <int>[];
      // One quad (two triangles) of a tile, grown by [grow] points on each side, its corners tinted
      // by [tint] (which can depend on the corner's height in the line).
      void quad(_Tile tile, List<double> m, double grow, Offset shift, Color Function(double y) tint) {
        final hw = tile.half.width + grow, hh = tile.half.height + grow;
        final gx = grow * p.atlasScale;
        final s = tile.src;
        final corners = [(-hw, -hh, s.left - gx, s.top - gx), (hw, -hh, s.right + gx, s.top - gx), (hw, hh, s.right + gx, s.bottom + gx), (-hw, hh, s.left - gx, s.bottom + gx)];
        final pts = <(double, double, double, double, int)>[];
        for (final (lx, ly, u, v) in corners) {
          final px = m[0] * lx + m[2] * ly + m[4] + shift.dx;
          final py = m[1] * lx + m[3] * ly + m[5] + shift.dy;
          pts.add((px, py, u, v, tint(py).toARGB32()));
        }
        for (final k in const [0, 1, 2, 0, 2, 3]) {
          final (px, py, u, v, c) = pts[k];
          positions
            ..add(px)
            ..add(py);
          uvs
            ..add(u)
            ..add(v);
          colors.add(c);
        }
      }

      for (var i = 0; i < buckets.length; i++) {
        if (buckets[i].isEmpty) continue;
        final color = i < 7 ? p.stone[i] : (i < 14 ? p.lit[i - 7] : fxRgb(1, 1, 0.96));
        final shadow = fxAlpha(fxMix(color, p.background, 0.58), opacity);
        final frost = fxMix(color, white, i < 14 ? 0.26 : 0);
        final edge = fxAlpha(white, 0.36 * opacity);
        Color fill(double py) {
          // The Mac fills with a linear gradient from y = -0.45 fs (frost) to 0.35 fs (colour).
          final k = fxClamp01((py + 0.45 * fs) / (0.80 * fs));
          return fxAlpha(fxMix(frost, color, k), opacity);
        }

        for (final (tile, m) in buckets[i]) {
          quad(tile, m, 0, Offset(0, fs * 0.018), (_) => shadow);
        }
        for (final (tile, m) in buckets[i]) {
          quad(tile, m, stroke / 2, Offset.zero, (_) => edge);
        }
        for (final (tile, m) in buckets[i]) {
          quad(tile, m, 0, Offset.zero, fill);
        }
      }
      if (positions.isEmpty) continue;
      canvas.save();
      canvas.translate(score.center.dx, score.center.dy);
      canvas.scale(line.scale, line.scale);
      final vertices = ui.Vertices.raw(
        VertexMode.triangles,
        Float32List.fromList(positions),
        textureCoordinates: Float32List.fromList(uvs),
        colors: Int32List.fromList(colors),
      );
      canvas.drawVertices(vertices, BlendMode.modulate, paint);
      vertices.dispose();
      canvas.restore();
    }
    canvas.restore();
  }
}
