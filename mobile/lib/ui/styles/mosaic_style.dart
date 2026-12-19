import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'effect_stage.dart';
import 'glyph_fx.dart';
import 'mac_kit.dart' show FrameAnimating, FrameDemand, FrameIdle, MacShownFrame, macDemandDue;
import 'mosaic_wall.dart';

/// Mosaic: the lyrics are inlaid in a mosaic wall. Every letter is laid in courses of hand-cut
/// tesserae (marble and glass, now and then gold leaf) that run on from letter to letter, each cut
/// a little irregularly, set at its own slight tilt and bevelled into a dark grout bed. A line's
/// tesserae drop onto the wall and settle into their bed; the sung word lights up in smalti of the
/// highlight colour as a gleam runs along it; at the end of the line the tiles pop loose and fall
/// away, leaving the empty bed for a moment. Behind them the wall itself (mosaic_wall.dart, baked
/// once off the UI isolate) in colours taken from the album, its gold leaf glinting as the light
/// slowly moves.
///
/// Flutter twin of the macOS `MosaicStyle`. The Mac intersects each glyph outline with its
/// tesserae; Flutter has no glyph outlines, so each letter is rendered once into a white mask
/// atlas and every tessera is a textured quad (the same corners as on the Mac) that samples its
/// part of that mask. A line's tesserae, their shadows and bevels go to the GPU in two
/// `drawVertices` calls. Frames are a pure function of song time.
class MosaicStage extends StatefulWidget {
  const MosaicStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  State<MosaicStage> createState() => _MosaicStageState();
}

/// The stage's picture and frame demand at song time t, for tests. The wall is baked on the
/// calling isolate here (and decoded asynchronously), so it lands within the tests' first settle.
@visibleForTesting
({void Function(Canvas canvas, Size size, double t) paint, FrameDemand Function(double t) demand}) debugMosaicFrames(EffectStageArgs args) {
  final p = _mosaicPrepared(args, 1, bakeHere: true);
  final rm = args.settings.reduceMotion;
  return (
    paint: (canvas, size, t) => _MosaicPainter(p, t, rm, args.preview, MacShownFrame()).paint(canvas, size),
    demand: (t) => p.demand(t, reduceMotion: rm, lowPower: args.preview),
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

// MARK: - Model

/// One tessera of a letter.
class _Tile {
  const _Tile(this.corners, this.uv, this.center, this.tone, this.tilt, this.nx, this.ny, this.seed, this.spin);

  /// Its four corners (top-left, top-right, bottom-right, bottom-left) relative to its centre.
  final Float64List corners;

  /// The same corners in the mask atlas, in atlas pixels.
  final Float64List uv;

  /// Its centre, word-local.
  final Offset center;

  /// 0...5 marble or glass, 6 gold leaf.
  final int tone;

  /// How it faces the key light (0 away, 1 square on, 2 towards).
  final int tilt;

  /// Its tilt, for the moving glints.
  final double nx, ny;
  final double seed, spin;
}

/// The baked wall and its glinting gold, filled in when the bake lands; the painter repaints then.
class _WallAssets extends ChangeNotifier {
  ui.Image? plate;
  Float64List glints = Float64List(0);

  void land(MosaicWallOutput o) {
    ui.decodeImageFromPixels(o.plate, o.plateW, o.plateH, ui.PixelFormat.rgba8888, (img) {
      plate = img;
      glints = o.glints;
      notifyListeners();
    });
  }
}

class _MosaicPrepared {
  _MosaicPrepared({
    required this.score,
    required this.center,
    required this.font,
    required this.words,
    required this.atlas,
    required this.assets,
    required this.colors,
    required this.grout,
    required this.gleam,
    required this.pitch,
    required this.span,
    required this.W,
    required this.H,
  });

  final MaterialScore score;

  /// The Mac's centre of the lyrics (under the top inset).
  final Offset center;
  final GlyphFont font;
  final Map<String, List<_Tile>> words;
  final ui.Image? atlas;
  final _WallAssets assets;

  /// Bucket colours: (state * 7 + tone) * 3 + tilt, state 0 unsung, 1 sung.
  final List<Color> colors;
  final Color grout, gleam;
  final double pitch;
  final (double, double) span;
  final double W, H;

  /// MosaicStyle.demand: MaterialLyrics, and between lines the gold still glints as the light
  /// moves (frozen with Reduce Motion or low power).
  FrameDemand demand(double t, {required bool reduceMotion, required bool lowPower}) {
    final d = score.demand(t, reduceMotion: reduceMotion, lowPower: lowPower);
    if (d is FrameIdle && !reduceMotion && !lowPower) {
      if (t >= span.$1 && t <= span.$2) return const FrameAnimating(20);
      // Before the song the light starts moving at the span's start.
      if (t < span.$1) return FrameIdle(math.min(d.until ?? span.$1, span.$1));
    }
    return d;
  }
}

final Map<String, _MosaicPrepared> _mosaicCache = <String, _MosaicPrepared>{};

_MosaicPrepared _mosaicPrepared(EffectStageArgs a, double dpr, {bool bakeHere = false}) {
  final c = a.colors, bg = a.albumBackground;
  final key = '${identityHashCode(a.lyrics)}|${a.lyrics.lines.length}|${a.canvas.width.toStringAsFixed(1)}x'
      '${a.canvas.height.toStringAsFixed(1)}|${a.settings.textScale.toStringAsFixed(3)}|${a.preview}|${a.fullScreen}|'
      '${a.topInset.toStringAsFixed(1)}|${a.settings.font.name}|$dpr|${c.text.argb}|${c.highlight.argb}|'
      '${bg?.surface.argb}|${bg?.light.argb}';
  final hit = _mosaicCache[key];
  if (hit != null) return hit;
  final built = _prepareMosaic(a, dpr, bakeHere: bakeHere);
  if (_mosaicCache.length >= 3) {
    final old = _mosaicCache.remove(_mosaicCache.keys.first);
    old?.atlas?.dispose();
  }
  _mosaicCache[key] = built;
  return built;
}

// MARK: - Cutting

/// A letter laid in tesserae: courses of height [p] shared by the whole line (rows anchored at the
/// word's centre line), each course its own brick offset, each tessera its own width and its
/// corners cut inward by its own amounts (the grout between them). Quads (letter-local corners:
/// top-left, top-right, bottom-right, bottom-left) with their keys. MosaicStyle.tesserae.
List<(Float64List, int)> _tesserae(Rect box, double p, int key) {
  final out = <(Float64List, int)>[];
  final k0 = (box.top / p).floor(), k1 = (box.bottom / p).floor();
  if (k1 < k0) return out;
  for (var k = k0; k <= k1; k++) {
    final y0 = k * p, y1 = y0 + p;
    var x = -mosaicHash(key, k, 31) * p;
    var j = 0;
    while (x < box.right && j < 400) {
      final w = p * (0.80 + 0.45 * mosaicHash(key, k * 97 + j, 33));
      final x1 = x + w;
      if (x1 > box.left) {
        final id = (k + 64) * 512 + j;
        double jit(int s) => p * (0.045 + 0.07 * mosaicHash(key, id * 8 + s, 35));
        out.add((
          Float64List.fromList([
            x + jit(0), y0 + jit(1), x1 - jit(2), y0 + jit(3), //
            x1 - jit(4), y1 - jit(5), x + jit(6), y1 - jit(7),
          ]),
          id,
        ));
      }
      x = x1;
      j += 1;
    }
  }
  return out;
}

/// One distinct letter: its tesserae and the part of the atlas its mask is drawn in.
class _Cut {
  _Cut(this.quads, this.region);
  final List<(Float64List, int)> quads; // letter-local
  final Rect region; // letter-local, the mask's slot
  Offset slot = Offset.zero; // where the region sits in the atlas, atlas pixels
}

// MARK: - Palette

/// sRGB to linear.
List<double> _lin(Color c) => [
      math.pow(math.max(c.r, 0.0), 2.2).toDouble(),
      math.pow(math.max(c.g, 0.0), 2.2).toDouble(),
      math.pow(math.max(c.b, 0.0), 2.2).toDouble(),
    ];

double _hue(Color c) {
  final mx = math.max(c.r, math.max(c.g, c.b)), mn = math.min(c.r, math.min(c.g, c.b)), d = mx - mn;
  if (d <= 0) return 0;
  double h;
  if (mx == c.r) {
    h = (c.g - c.b) / d;
  } else if (mx == c.g) {
    h = (c.b - c.r) / d + 2;
  } else {
    h = (c.r - c.g) / d + 4;
  }
  h /= 6;
  return h < 0 ? h + 1 : h;
}

double _wrap(double h) => h - h.floorToDouble();

/// The wall's smalti (linear): field dark, mid, light; pale course; gold; accent; grout.
/// MosaicStyle.wallColors.
(List<double>, List<double>, List<double>, List<double>, List<double>) _wallColors(EffectStageArgs a) {
  final bg = a.albumBackground;
  if (bg != null) {
    final s = fxSaturated(fxOpaque(fxFromRgba(bg.surface)), 0.45, 0.55);
    final ls = _lin(s);
    final field = [ls[0] * 0.17, ls[1] * 0.17, ls[2] * 0.17, ls[0] * 0.30, ls[1] * 0.30, ls[2] * 0.30, //
        ls[0] * 0.50, ls[1] * 0.50, ls[2] * 0.50];
    final pl = _lin(fxSaturated(fxOpaque(fxFromRgba(bg.light)), 0.3, 0.75));
    final pale = [pl[0] * 0.22, pl[1] * 0.22, pl[2] * 0.22];
    final gold = _lin(fxMix(fxRgb(0.86, 0.66, 0.30), fxOpaque(fxFromRgba(bg.light)), 0.15));
    final ac = _lin(fxHsv(_wrap(_hue(s) + 0.5), 0.6, 0.45));
    return (field, pale, gold, [ac[0] * 0.5, ac[1] * 0.5, ac[2] * 0.5], [0.018, 0.016, 0.014]);
  }
  return (
    [0.010, 0.022, 0.060, 0.018, 0.040, 0.105, 0.035, 0.075, 0.17],
    [0.11, 0.15, 0.20],
    [0.62, 0.42, 0.12],
    [0.12, 0.025, 0.02],
    [0.018, 0.016, 0.014],
  );
}

/// The tesserae's colours: marble and glass in the lyric colour, smalti in the highlight colour,
/// gold leaf; each in three facings. MosaicStyle.tileColors.
List<Color> _tileColors(EffectStageArgs a) {
  final text = fxOpaque(fxFromRgba(a.colors.text));
  final hi = fxOpaque(fxFromRgba(a.colors.highlight));
  final album = a.albumBackground == null ? null : fxOpaque(fxFromRgba(a.albumBackground!.light));
  final marble = [
    for (final m in [
      fxRgb(0.86, 0.82, 0.74), fxRgb(0.91, 0.88, 0.81), fxRgb(0.72, 0.76, 0.80), //
      fxRgb(0.82, 0.74, 0.64), fxRgb(0.74, 0.80, 0.75), fxRgb(0.64, 0.65, 0.68),
    ])
      album == null ? fxMix(m, text, 0.22) : fxMix(fxMix(m, text, 0.22), album, 0.16),
  ];
  final hv = fxSaturated(hi, 0.55, 1);
  final h = _hue(hv);
  final smalti = [
    hv, fxHsv(h, 0.80, 0.78), fxMix(hv, fxRgb(1, 1, 1), 0.30), fxHsv(_wrap(h + 0.03), 0.92, 0.92), //
    fxHsv(_wrap(h - 0.03), 0.70, 0.96), fxMix(hv, fxRgb(1.0, 0.80, 0.42), 0.40),
  ];
  final goldDim = fxRgb(0.80, 0.64, 0.34), goldLit = fxMix(fxRgb(1.0, 0.84, 0.48), hi, 0.15);
  const facing = [0.80, 0.97, 1.10];
  final out = <Color>[];
  for (var state = 0; state < 2; state++) {
    for (var tone = 0; tone < 7; tone++) {
      final c = tone == 6 ? (state == 0 ? goldDim : goldLit) : (state == 0 ? marble[tone] : smalti[tone]);
      for (final f in facing) {
        out.add(fxRgb(math.min(1.0, c.r * f), math.min(1.0, c.g * f), math.min(1.0, c.b * f)));
      }
    }
  }
  return out;
}

// MARK: - Preparation

_MosaicPrepared _prepareMosaic(EffectStageArgs args, double dpr, {required bool bakeHere}) {
  final W = math.max(args.canvas.width, 1.0), H = math.max(args.canvas.height, 1.0);
  final full = args.fullScreen;
  final lowPower = args.preview;
  final top = full ? args.topInset : 0.0;
  final h = math.max(H - top, 1.0);
  final fs = macEffectFontSize(90, args.canvas, preview: !full, sizeScale: args.settings.textScale);
  final font = macLyricFont(fs, args.settings.font.family);
  final layout = buildGlyphLayout(args.lyrics, font, maxRow: W * 0.81, lineSpacing: 1.24);
  final score = MaterialScore.build(args.lyrics, layout, args.canvas);
  final center = Offset(W / 2, top + h * 0.5);
  final pitch = fs * (lowPower ? 0.17 : 0.118);
  // Seeded from the words and their onsets as laid out (StainedGlassStyle.songSeed on the Mac).
  var songSeed = 0x51A1E5;
  for (final line in layout.lines) {
    for (final w in line.words) {
      songSeed = (songSeed ^ fxStableHash(w.text)) * 0x100000001b3;
      songSeed ^= (w.start * 1000).round();
    }
  }

  // Each distinct letter cut once: the ink box is estimated (Flutter has no glyph bounds), grown
  // so no ink is lost; tesserae outside the ink sample nothing from the mask.
  final alphabet = <String, _Cut>{};
  for (final line in layout.lines) {
    for (final w in line.words) {
      for (final l in w.shape.letters) {
        if (!l.visible || alphabet.containsKey(l.text)) continue;
        final box = l.box.shift(Offset(-l.x0, 0)).inflate(fs * 0.05);
        final quads = _tesserae(box, pitch, fxStableHash(l.text));
        var region = box.inflate(2);
        for (final (q, _) in quads) {
          for (var i = 0; i < 8; i += 2) {
            region = region.expandToInclude(Rect.fromLTWH(q[i] - 1, q[i + 1] - 1, 2, 2));
          }
        }
        alphabet[l.text] = _Cut(quads, region);
      }
    }
  }

  // Pack the letters into one white mask atlas (scaled down if a song has very many letters).
  const pad = 2.0, maxW = 2048.0;
  var area = 0.0;
  for (final c in alphabet.values) {
    area += (c.region.width + pad) * (c.region.height + pad);
  }
  final atlasScale = math.min(math.min(3.0, math.max(1.0, dpr)), math.sqrt(maxW * 7000 / math.max(area * 1.25, 1)));
  var x = pad, y = pad, rowH = 0.0;
  for (final c in alphabet.values) {
    final w = c.region.width * atlasScale, hh = c.region.height * atlasScale;
    if (x + w + pad > maxW && x > pad) {
      x = pad;
      y += rowH + pad;
      rowH = 0;
    }
    c.slot = Offset(x, y);
    x += w + pad;
    rowH = math.max(rowH, hh);
  }
  final atlasW = maxW.ceil(), atlasH = math.max(1, (y + rowH + pad).ceil());
  ui.Image? atlas;
  if (alphabet.isNotEmpty && atlasH <= 8192) {
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    for (final e in alphabet.entries) {
      final c = e.value;
      canvas.save();
      canvas.translate(c.slot.dx, c.slot.dy);
      canvas.scale(atlasScale);
      // Letter-local (0 = the letter's left advance edge, 0 = the word's centre line).
      paintGlyphText(canvas, e.key, font, Offset(-c.region.left, -c.region.top), layout.baseline);
      canvas.restore();
    }
    final pic = rec.endRecording();
    atlas = pic.toImageSync(atlasW, atlasH);
    pic.dispose();
  }

  // Tiles per word, their looks hashed exactly as on the Mac.
  final words = <String, List<_Tile>>{};
  for (final line in layout.lines) {
    for (final w in line.words) {
      if (words.containsKey(w.text)) continue;
      final wordSeed = fxStableHash(w.text) ^ songSeed;
      final tiles = <_Tile>[];
      var li = 0;
      for (final l in w.shape.letters) {
        if (!l.visible) continue;
        final cut = alphabet[l.text]!;
        for (final (q, id) in cut.quads) {
          final cx = (q[0] + q[2] + q[4] + q[6]) / 4, cy = (q[1] + q[3] + q[5] + q[7]) / 4;
          final rel = Float64List(8), uv = Float64List(8);
          for (var i = 0; i < 8; i += 2) {
            rel[i] = q[i] - cx;
            rel[i + 1] = q[i + 1] - cy;
            uv[i] = cut.slot.dx + (q[i] - cut.region.left) * atlasScale;
            uv[i + 1] = cut.slot.dy + (q[i + 1] - cut.region.top) * atlasScale;
          }
          final tk = li * 1048576 + id;
          final h0 = mosaicHash(wordSeed, tk, 51);
          final nx = (mosaicHash(wordSeed, tk, 52) - 0.5) * 0.6;
          final ny = (mosaicHash(wordSeed, tk, 53) - 0.5) * 0.6;
          final facing = nx * -0.55 + ny * -0.83;
          tiles.add(_Tile(
            rel,
            uv,
            Offset(l.x0 + cx, cy),
            h0 < 0.12 ? 6 : math.min(5, ((h0 - 0.12) / 0.88 * 6).toInt()),
            facing < -0.07 ? 0 : (facing > 0.07 ? 2 : 1),
            nx,
            ny,
            mosaicHash(wordSeed, tk, 54),
            (mosaicHash(wordSeed, tk, 55) - 0.5) * 2,
          ));
        }
        li++;
      }
      words[w.text] = tiles;
    }
  }

  // The wall, baked once per canvas and palette, off the UI isolate.
  final (field, pale, gold, accent, grout) = _wallColors(args);
  final wallTile = math.max(fs * 0.085, 3.2);
  final input = MosaicWallInput(
    width: W,
    height: H,
    top: top,
    tile: wallTile,
    lowPower: lowPower,
    field: field,
    pale: pale,
    gold: gold,
    accent: accent,
    grout: grout,
    textY: center.dy,
    panel: _panel(score, center, W, h, fs, wallTile),
  );
  final assets = _WallAssets();
  if (bakeHere) {
    assets.land(bakeMosaicWall(input));
  } else {
    Isolate.run(() => bakeMosaicWall(input)).then(assets.land, onError: (Object _) {});
  }
  final first = score.lines.isEmpty ? 0.0 : score.lines.first.enter;
  final last = score.lines.isEmpty ? 0.0 : score.lines.last.gone;
  return _MosaicPrepared(
    score: score,
    center: center,
    font: font,
    words: words,
    atlas: atlas,
    assets: assets,
    colors: _tileColors(args),
    grout: fxRgb(0.075, 0.068, 0.062),
    gleam: fxMix(fxRgb(1, 0.97, 0.88), fxOpaque(fxFromRgba(args.colors.highlight)), 0.25),
    pitch: pitch,
    span: (first - 0.05, last + 0.1),
    W: W,
    H: H,
  );
}

/// The inscription tablet: room for the widest line and the most rows, inside the wall's border.
List<double> _panel(MaterialScore score, Offset center, double W, double h, double fs, double t) {
  var half = 0.0, tall = 0.0;
  for (final line in score.lines) {
    var w = 0.0;
    for (final wd in line.source.words) {
      w = math.max(w, math.max(wd.x.abs(), (wd.x + wd.width).abs()));
    }
    half = math.max(half, w * line.scale);
    tall = math.max(tall, line.source.rows * score.layout.lineHeight * line.scale);
  }
  final cx = W / 2, cy = center.dy;
  final hw = math.min(W / 2 - t * 11, math.max(half + fs * 0.55, W * 0.30));
  final hh = math.min(h / 2 - t * 7, math.max(tall / 2 + fs * 0.40, h * 0.17));
  return [cx - math.max(hw, t * 4), cy - math.max(hh, t * 4), cx + math.max(hw, t * 4), cy + math.max(hh, t * 4)];
}

// MARK: - Motion

/// Where the moving light's highlight falls in tilt space at t: a tessera tilted this way flashes.
(double, double) _gleamAt(double t) => (
      0.20 * math.sin(t * 0.19 + 0.4) + 0.08 * math.sin(t * 0.47),
      0.18 * math.cos(t * 0.15 + 1.1) + 0.06 * math.sin(t * 0.53 + 2),
    );

/// One tessera on its way in, at rest, or falling away: its offset, turn, scale and height.
class _Pose {
  double dx = 0, dy = 0, rot = 0, scale = 1, z = 0;
  bool shown = true;
}

void _pose(_Pose p, _Tile tile, double x, double along, double half, MaterialLine line, double t, double fs, bool reduce) {
  p
    ..dx = 0
    ..dy = 0
    ..rot = 0
    ..scale = 1
    ..z = 0
    ..shown = true;
  if (reduce) return;
  // Arrival: dropped onto the wall in reading order, then a small hop as it beds in.
  final span = math.max(line.ready - line.enter, 0.2);
  final drop = math.min(0.46, math.max(0.2, span * 0.62));
  final t0 = line.enter + math.max(0.0, span - drop + 0.12) * (0.62 * along + 0.38 * tile.seed);
  final e = (t - t0) / drop;
  if (e <= 0) {
    p.shown = false;
    return;
  }
  final a = tile.spin * 2.6;
  if (e < 1) {
    final z = 1 - e * e;
    final r = fs * (0.35 + 0.6 * tile.seed) * z;
    p.dx = math.cos(a) * r;
    p.dy = (math.sin(a) - 0.6) * r;
    p.rot = tile.spin * 1.3 * z;
    p.scale = 1 + 0.6 * z;
    p.z = z;
  } else {
    final tau = t - t0 - drop;
    final u = math.min(tau / 0.18, 1.0);
    p.z = 0.06 * math.sin(math.pi * u) * (1 - u);
    p.scale = 1 + 0.6 * p.z;
    p.rot = tile.spin * 0.06 * math.sin(tau * 38) * math.exp(-tau / 0.07);
  }
  // Departure: loosened from the middle of the line outwards, popped off and falling.
  if (t > line.release) {
    final span2 = math.max(line.gone - line.release, 0.1);
    final rel = math.min(1.0, x.abs() / math.max(half, 1.0));
    final tau = t - line.release - span2 * (0.25 * rel + 0.12 * tile.seed);
    if (tau > 0) {
      final pop = math.min(1.0, tau / 0.07) * 0.30;
      final side = x >= 0 ? 1.0 : -1.0;
      p.dx += (side * rel * 1.6 + (tile.seed - 0.5) * 0.8) * fs * tau;
      p.dy += -fs * (1.2 + 1.2 * tile.seed) * tau + 0.5 * fs * 22 * tau * tau;
      p.rot += tile.spin * 7 * tau;
      p.z = math.max(p.z, pop);
      p.scale = 1 + 0.5 * p.z;
    }
  }
}

double _halfWidth(MaterialLine line) {
  var half = 0.0;
  for (final w in line.source.words) {
    half = math.max(half, math.max(w.x.abs(), (w.x + w.width).abs()));
  }
  return line.source.words.isEmpty ? 1 : half;
}

/// Line → tile placements for one frame, exposed for tests: (lines on stage, tile count, share of
/// the tiles at rest in their bed).
@visibleForTesting
({int lines, int tiles, double placed}) debugMosaicFrame(EffectStageArgs args, double t) {
  final p = _mosaicPrepared(args, 1);
  final rm = args.settings.reduceMotion;
  final fs = p.score.layout.fontSize;
  final pose = _Pose();
  var tiles = 0, placedSum = 0.0;
  var lines = 0;
  for (final line in p.score.active(t)) {
    if (t >= line.gone) continue;
    lines++;
    final half = _halfWidth(line);
    for (final w in line.source.words) {
      for (final tile in p.words[w.text] ?? const <_Tile>[]) {
        final along = fxClamp01(tile.center.dx / math.max(1, w.width));
        _pose(pose, tile, w.x + tile.center.dx, along, half, line, t, fs, rm);
        placedSum += pose.shown ? 1 - math.min(1.0, pose.z / 0.06) : 0;
        tiles++;
      }
    }
  }
  return (lines: lines, tiles: tiles, placed: tiles == 0 ? 0 : placedSum / tiles);
}

// MARK: - Frame

/// The vertices of one frame's tesserae: quads (two triangles each) sampling the mask atlas.
class _Quads {
  final positions = <double>[];
  final uvs = <double>[];
  final colors = <int>[];

  /// A tile under [m] (a, b, c, d, tx, ty), shifted by (sx, sy), tinted [argb].
  void add(_Tile tile, Float64List m, double sx, double sy, int argb) {
    final q = tile.corners, uv = tile.uv;
    for (final k in const [0, 1, 2, 0, 2, 3]) {
      final lx = q[k * 2], ly = q[k * 2 + 1];
      positions
        ..add(m[0] * lx + m[2] * ly + m[4] + sx)
        ..add(m[1] * lx + m[3] * ly + m[5] + sy);
      uvs
        ..add(uv[k * 2])
        ..add(uv[k * 2 + 1]);
      colors.add(argb);
    }
  }

  void draw(Canvas canvas, Paint paint) {
    if (positions.isEmpty) return;
    final v = ui.Vertices.raw(
      VertexMode.triangles,
      Float32List.fromList(positions),
      textureCoordinates: Float32List.fromList(uvs),
      colors: Int32List.fromList(colors),
    );
    canvas.drawVertices(v, BlendMode.modulate, paint);
    v.dispose();
  }
}

int _argb(Color c, double alpha) => fxAlpha(c, alpha.clamp(0.0, 1.0)).toARGB32();

class _MosaicPainter extends CustomPainter {
  _MosaicPainter(this.p, this.t, this.rm, this.lowPower, this.shown) : super(repaint: p.assets);

  final _MosaicPrepared p;
  final double t;
  final bool rm, lowPower;
  final MacShownFrame shown;

  @override
  bool shouldRepaint(covariant _MosaicPainter old) {
    if (old.p != p || old.rm != rm || old.lowPower != lowPower) return true;
    // The Mac's frame driver: sleep while MosaicStyle.demand says nothing moves.
    final last = shown.t;
    return last == null || macDemandDue((at) => p.demand(at, reduceMotion: rm, lowPower: lowPower), rm, last, t);
  }

  @override
  void paint(Canvas canvas, Size size) {
    shown.t = t;
    final score = p.score;
    final fs = score.layout.fontSize;
    final full = Offset.zero & size;
    canvas.save();
    canvas.clipRect(full);
    final plate = p.assets.plate;
    if (plate != null) {
      canvas.drawImageRect(plate, Rect.fromLTWH(0, 0, plate.width.toDouble(), plate.height.toDouble()), full,
          Paint()..filterQuality = FilterQuality.medium);
    } else {
      canvas.drawRect(full, Paint()..color = fxRgb(0.02, 0.03, 0.05));
    }
    // The light moves only while the stage is awake.
    final ta = rm || lowPower ? p.span.$1 : math.min(math.max(t, p.span.$1), p.span.$2);
    final (hx, hy) = _gleamAt(ta);

    // Gold leaf on the wall catching the light.
    final soft = Path(), core = Path();
    final g = p.assets.glints;
    for (var i = 0; i + 5 < g.length; i += 6) {
      final dx = g[i + 3] - hx, dy = g[i + 4] - hy;
      final s = math.exp(-(dx * dx + dy * dy) / 0.0035);
      if (s > 0.25) {
        final x = g[i], y = g[i + 1], r = g[i + 2];
        final rr = r * (0.9 + 0.8 * s);
        soft.addOval(Rect.fromLTWH(x - rr, y - rr, rr * 2, rr * 2));
        if (s > 0.7) core.addOval(Rect.fromLTWH(x - r * 0.45, y - r * 0.45, r * 0.9, r * 0.9));
      }
    }
    canvas.drawPath(soft, Paint()
      ..color = fxRgb(1, 0.86, 0.55, 0.30)
      ..blendMode = BlendMode.plus);
    canvas.drawPath(core, Paint()
      ..color = fxRgb(1, 0.97, 0.88, 0.75)
      ..blendMode = BlendMode.plus);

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
    final additive = Paint()
      ..shader = shader
      ..filterQuality = FilterQuality.medium
      ..blendMode = BlendMode.plus;
    final pose = _Pose();
    final black = fxRgb(0, 0, 0), white = fxRgb(1, 1, 1);

    for (final line in score.active(t)) {
      if (t >= line.gone) continue;
      final (open, close) = line.progress(t);
      // The line fades in as its first tesserae drop, and out as the last ones fall.
      final opacity = rm
          ? fxSmoothstep(0, 0.26, open) * (1 - fxSmoothstep(0.7, 1, close))
          : fxSmoothstep(0, 0.26, open) *
              (1 - fxSmoothstep(0.45, 1, (t - line.release) / math.max(line.gone - line.release, 0.1)));
      if (opacity <= 0.002) continue;
      canvas.save();
      canvas.translate(p.center.dx, p.center.dy);
      canvas.scale(line.scale, line.scale);
      final half = _halfWidth(line);
      final pitch = p.pitch;

      // The grout bed: as the tiles arrive, and until they have gone (its alpha in 1/40 steps, so
      // the text painters stay cached).
      final bedAlpha = rm ? 1.0 : fxSmoothstep(0.0, 0.55, open) * (1 - fxSmoothstep(0.15, 0.85, close));
      final bed = (bedAlpha * opacity * 40).round() / 40;
      if (bedAlpha > 0.003 && bed > 0) {
        final c = fxAlpha(p.grout, bed);
        for (final w in line.source.words) {
          final row = score.layout.rowY(line.source, w.row, 0);
          paintGlyphText(canvas, w.text, p.font, Offset(w.x, row), score.layout.baseline, color: c);
        }
      }

      // Buckets: bodies per colour, settled tiles, tiles in the air (with their shadow offset),
      // the gleam and the glints.
      final bodies = List.generate(42, (_) => <(_Tile, Float64List)>[]);
      final settled = <(_Tile, Float64List)>[];
      final lifted = [<(_Tile, Float64List, double)>[], <(_Tile, Float64List, double)>[]];
      final hot = <(_Tile, Float64List)>[], glint = <(_Tile, Float64List)>[], glintCore = <(_Tile, Float64List)>[];
      for (final w in line.source.words) {
        final row = score.layout.rowY(line.source, w.row, 0);
        final heat = fxSmoothstep(w.start - 0.1, w.start + 0.04, t) * (1 - fxSmoothstep(w.end, w.end + 0.16, t));
        final progress = fxClamp01((t - w.start) / math.max(0.1, w.end - w.start));
        for (final tile in p.words[w.text] ?? const <_Tile>[]) {
          final x = w.x + tile.center.dx;
          final y = row + tile.center.dy;
          final along = fxClamp01(tile.center.dx / math.max(1, w.width));
          _pose(pose, tile, x, along, half, line, t, fs, rm);
          if (!pose.shown) continue;
          // The gleam running along the sung word lifts its tesserae a little.
          final gleam = math.max(0.0, 1 - (progress - along).abs() * 6) * heat;
          if (!rm) pose.z += gleam * 0.12;
          final co = math.cos(pose.rot) * pose.scale, si = math.sin(pose.rot) * pose.scale;
          final m = Float64List.fromList([co, si, -si, co, x + pose.dx, y + pose.dy - (rm ? 0 : gleam * 0.04 * fs)]);
          final sung = heat > 0.22 && along <= progress + 0.15;
          bodies[((sung ? 7 : 0) + tile.tone) * 3 + tile.tilt].add((tile, m));
          if (pose.z > 0.004) {
            lifted[pose.z > 0.25 ? 1 : 0].add((tile, m, fs * 0.16 * pose.z));
          } else {
            settled.add((tile, m));
          }
          if (gleam > 0.54) hot.add((tile, m));
          // The moving light on tesserae tilted its way (gold leaf flashes).
          final gx = tile.nx - hx, gy = tile.ny - hy;
          final s = math.exp(-(gx * gx + gy * gy) / (tile.tone == 6 ? 0.006 : 0.0035));
          if (s > 0.35) {
            glint.add((tile, m));
            if (s > 0.75 && tile.tone == 6) glintCore.add((tile, m));
          }
        }
      }

      final q = _Quads();
      // Shadows: settled tiles close to the bed, lifted ones further and softer.
      final sh = fs * 0.012;
      final shadow = _argb(black, 0.45 * opacity);
      for (final (tile, m) in settled) {
        q.add(tile, m, sh * 0.6, sh, shadow);
      }
      for (var k = 0; k < 2; k++) {
        final c = _argb(black, (k == 0 ? 0.35 : 0.18) * opacity);
        for (final (tile, m, off) in lifted[k]) {
          q.add(tile, m, off * 0.6, off, c);
        }
      }
      // Bevels: a dark lower rim and a light upper one where each tessera meets the grout.
      final dark = _argb(black, 0.55 * opacity), light = _argb(white, 0.30 * opacity);
      for (final b in bodies) {
        for (final (tile, m) in b) {
          q.add(tile, m, pitch * 0.030, pitch * 0.045, dark);
        }
      }
      for (final b in bodies) {
        for (final (tile, m) in b) {
          q.add(tile, m, -pitch * 0.025, -pitch * 0.035, light);
        }
      }
      for (var k = 0; k < bodies.length; k++) {
        if (bodies[k].isEmpty) continue;
        final c = _argb(p.colors[k], opacity);
        for (final (tile, m) in bodies[k]) {
          q.add(tile, m, 0, 0, c);
        }
      }
      q.draw(canvas, paint);

      final add = _Quads();
      final hc = _argb(p.gleam, 0.42 * opacity);
      for (final (tile, m) in hot) {
        add.add(tile, m, 0, 0, hc);
      }
      final gc = _argb(fxRgb(1, 0.95, 0.82), 0.22 * opacity);
      for (final (tile, m) in glint) {
        add.add(tile, m, 0, 0, gc);
      }
      final cc = _argb(fxRgb(1, 0.97, 0.9), 0.35 * opacity);
      for (final (tile, m) in glintCore) {
        add.add(tile, m, 0, 0, cc);
      }
      add.draw(canvas, additive);
      canvas.restore();
    }
    canvas.restore();
  }
}
