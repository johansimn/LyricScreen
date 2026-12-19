import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/style_catalog.dart';
import 'effect_stage.dart';
import 'glyph_fx.dart';
import 'mac_kit.dart' show FrameAnimating, FrameDemand, FrameIdle, MacShownFrame, macDemandDue;
import 'stained_glass_nave.dart';

/// Stained Glass: every word is cut from leaded jewel glass. Shards spiral in and slot into the
/// letter shapes, molten lead traces around each piece, then light floods through the glass from
/// behind. The sung word blazes as the light passes through it and sung words stay lit. At the end
/// of the line the window cracks and the shards fall away, tumbling and glinting. Behind it all: a
/// dark nave lit only through its rose and lancets (baked per pixel, see stained_glass_nave.dart),
/// with coloured shafts and dust that glints only in them. Every frame is a pure function of song
/// time.
///
/// Flutter twin of the macOS `StainedGlassStyle`: same palette, light model, cut rules, flight,
/// lead, sweep, brightness, crack and fall timings, and the same baked nave (bit for bit, baked off
/// the UI isolate; the stage repaints when it lands). A shard is its letter's text clipped to a
/// convex cell (Flutter has no glyph outlines to intersect), and the lead between shards is the
/// dark letter showing through the gap between neighbouring cells.
class StainedGlassStage extends StatefulWidget {
  const StainedGlassStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  State<StainedGlassStage> createState() => _StainedGlassStageState();
}

/// The stage's picture and frame demand at song time t, for tests. The nave is baked on the
/// calling isolate here (and decoded asynchronously), so it lands within the tests' first settle.
@visibleForTesting
({void Function(Canvas canvas, Size size, double t) paint, FrameDemand Function(double t) demand}) debugStainedGlassFrames(EffectStageArgs args) {
  final p = _glassPrepared(args, bakeHere: true);
  final rm = args.settings.reduceMotion;
  return (
    paint: (canvas, size, t) => _GlassPainter(p, t, rm, args.preview, MacShownFrame()).paint(canvas, size),
    demand: (t) => p.demand(t, reduceMotion: rm, lowPower: args.preview),
  );
}

class _StainedGlassStageState extends State<StainedGlassStage> {
  final _shown = MacShownFrame();

  @override
  Widget build(BuildContext context) {
    final args = widget.args;
    final p = _glassPrepared(args);
    return SizedBox(
      width: args.canvas.width,
      height: args.canvas.height,
      child: RepaintBoundary(
        child: CustomPaint(
          size: args.canvas,
          painter: _GlassPainter(p, args.time, args.settings.reduceMotion, args.preview, _shown),
        ),
      ),
    );
  }
}

// MARK: - Model

/// One piece of glass: a convex cell of a letter, in canvas coordinates.
class _Shard {
  const _Shard({
    required this.cell,
    required this.path,
    required this.inset,
    required this.pivot,
    required this.jewel,
    required this.letter,
    required this.delay,
    required this.fromX,
    required this.fromY,
    required this.fromRot,
    required this.fromScale,
    required this.swirl,
    required this.fallDelay,
    required this.vx,
    required this.vy,
    required this.spin,
    required this.flipRate,
    required this.glints,
    required this.group,
  });

  final List<Offset> cell;
  final Path path;
  final Path inset; // the cell less half a lead came on every side
  final Offset pivot;
  final int jewel, letter;
  // Entrance: where it flies in from (relative to home), spin, size and a spiral swirl.
  final double delay, fromX, fromY, fromRot, fromScale, swirl;
  // Exit: when it breaks loose and how it falls.
  final double fallDelay, vx, vy, spin, flipRate;
  final bool glints;

  /// Which way its streaks run (0 or 1).
  final int group;
}

class _GlassLetter {
  _GlassLetter({
    required this.text,
    required this.left,
    required this.y,
    required this.box,
    required this.row,
    required this.word,
    required this.start,
  });

  final String text;
  final double left, y; // text origin: advance left, word centre
  final Rect box;
  final int row, word;
  final double start; // when its shards start to fly in
  double ignite = 0; // when the light sweeping the line reaches it
  double get x0 => box.left;
  double get x1 => box.right;
}

class _GlassWord {
  const _GlassWord({
    required this.text,
    required this.start,
    required this.end,
    required this.left,
    required this.x0,
    required this.x1,
    required this.y,
    required this.sparkles,
    required this.phase,
  });

  final String text;
  final double start, end, left, x0, x1, y;
  final List<Offset> sparkles;
  final double phase;
}

class _GlassRow {
  _GlassRow({required this.minX, required this.maxX, required this.y, required this.first, required this.last});

  final double minX, maxX, y;
  final int first, last; // letter range [first, last)
  double sweep0 = 0, sweep1 = 0;
  final List<int> words = [];
}

class _Crack {
  const _Crack(this.path, this.delay, this.grow);
  final Path path;
  final double delay, grow;
}

class _GlassLine {
  const _GlassLine({
    required this.enter,
    required this.assembled,
    required this.sweepEnd,
    required this.exit,
    required this.shards,
    required this.letters,
    required this.words,
    required this.rows,
    required this.cracks,
    required this.impact,
  });

  final double enter, assembled, sweepEnd, exit;
  final List<_Shard> shards;
  final List<_GlassLetter> letters;
  final List<_GlassWord> words;
  final List<_GlassRow> rows;
  final List<_Crack> cracks;
  final Offset impact;
  double get gone => exit + _fallLife + 0.1;
}

/// A speck of dust drifting through the nave; it only shows where a shaft lights it.
class _Mote {
  const _Mote(this.u, this.v, this.phase, this.speed, this.size, this.wander);
  final double u, v, phase, speed, size, wander;
}

/// The baked nave, its shafts, the dust's light field and the glass textures, filled in when the
/// bake lands; the painter repaints then.
class _GlassAssets extends ChangeNotifier {
  ui.Image? plate, shafts;
  Float32List? field;
  int fieldW = 0, fieldH = 0;
  double fieldScale = 1;
  List<Paint> texture = const [];

  void land(GlassNaveOutput o, double texSize) {
    var pending = 2 + o.tex.length;
    final tex = List<ui.Image?>.filled(o.tex.length, null);
    void done() {
      if (--pending > 0) return;
      field = o.field;
      fieldW = o.fieldW;
      fieldH = o.fieldH;
      fieldScale = o.fieldScale;
      final k = texSize / o.texN;
      texture = [
        for (var g = 0; g < tex.length; g++)
          if (tex[g] != null)
            Paint()
              ..shader = ui.ImageShader(
                tex[g]!,
                TileMode.repeated,
                TileMode.repeated,
                Float64List.fromList([
                  k, 0, 0, 0, //
                  0, k, 0, 0, //
                  0, 0, 1, 0, //
                  g == 0 ? 0 : texSize * 0.37, g == 0 ? 0 : texSize * 0.61, 0, 1,
                ]),
                filterQuality: FilterQuality.low,
              ),
      ];
      notifyListeners();
    }

    ui.decodeImageFromPixels(o.plate, o.plateW, o.plateH, ui.PixelFormat.rgba8888, (img) {
      plate = img;
      done();
    });
    ui.decodeImageFromPixels(o.shaft, o.fieldW, o.fieldH, ui.PixelFormat.rgba8888, (img) {
      shafts = img;
      done();
    });
    for (var g = 0; g < o.tex.length; g++) {
      ui.decodeImageFromPixels(o.tex[g], o.texN, o.texN, ui.PixelFormat.rgba8888, (img) {
        tex[g] = img;
        done();
      });
    }
  }
}

class _GlassPalette {
  _GlassPalette._(this.jewels, this.trans, this.sun, this.stone, this.gold, this.white, this.highlight);

  factory _GlassPalette.of(EffectStageArgs a) {
    final hi = fxOpaque(fxFromRgba(a.colors.highlight));
    final bg = a.albumBackground;
    List<Color> js;
    if (bg != null) {
      // Matched to the album: its hue leads, an analogue deepens it, a classic partner (cobalt for
      // warm covers, ruby for cool ones), silver-stain gold, a pale glass tinted by the cover's
      // light and one accent complete the window.
      final album = fxSaturated(fxOpaque(fxFromRgba(bg.light)), 0.5, 1);
      var ha = _hue(album);
      final warm = ha < 0.17 || ha > 0.80;
      // Glass has its own gamut: greens fire towards emerald, yellows towards amber.
      if (ha > 0.17 && ha < 0.47) ha += (0.37 - ha) * 0.45;
      if (ha > 0.11 && ha <= 0.17) ha += (0.10 - ha) * 0.5;
      final primary = fxHsv(ha, 0.88, 0.88);
      final secondary = fxHsv(_wrap(ha + 0.06), 0.92, 0.74);
      final partner = warm ? fxRgb(0.12, 0.30, 0.95) : fxRgb(0.90, 0.10, 0.20);
      final gold = fxMix(fxRgb(1.0, 0.72, 0.18), album, 0.18);
      final pale = fxMix(fxRgb(0.95, 0.93, 0.86), fxOpaque(fxFromRgba(bg.light)), 0.32);
      final accent = fxHsv(_wrap(ha + 0.36), 0.70, 0.78);
      js = [primary, secondary, partner, gold, pale, accent];
    } else {
      // The classic window: cobalt and ruby, emerald, pot-metal yellow, white and violet, nudged
      // towards the chosen highlight.
      final tint = fxSaturated(hi, 0.45, 1);
      js = [
        for (final c in [
          fxRgb(0.12, 0.30, 0.98),
          fxRgb(0.92, 0.10, 0.20),
          fxRgb(0.10, 0.66, 0.38),
          fxRgb(1.0, 0.70, 0.16),
          fxRgb(0.94, 0.92, 0.84),
          fxRgb(0.58, 0.28, 0.90),
        ])
          fxMix(c, tint, 0.16),
      ];
    }
    final tr = <double>[
      for (final j in js) ...[math.pow(j.r, 2.2).toDouble(), math.pow(j.g, 2.2).toDouble(), math.pow(j.b, 2.2).toDouble()],
    ];
    var sunC = fxRgb(1.0, 0.93, 0.80);
    if (bg != null) {
      final l = fxOpaque(fxFromRgba(bg.light));
      final m = math.max(fxMax3(l), 0.01);
      sunC = fxMix(sunC, Color.from(alpha: 1, red: l.r / m, green: l.g / m, blue: l.b / m), 0.25);
    }
    final sun = [sunC.r, sunC.g, sunC.b];
    var stoneC = fxRgb(0.62, 0.58, 0.53);
    if (bg != null) {
      final st = fxOpaque(fxFromRgba(bg.surface));
      final m = math.max(fxMax3(st), 0.01);
      stoneC = fxMix(stoneC, Color.from(alpha: 1, red: st.r / m * 0.62, green: st.g / m * 0.62, blue: st.b / m * 0.62), 0.30);
    }
    final stone = [math.pow(stoneC.r, 2.2).toDouble(), math.pow(stoneC.g, 2.2).toDouble(), math.pow(stoneC.b, 2.2).toDouble()];
    final light = fxMix(fxRgb(1, 0.98, 0.93), fxOpaque(fxFromRgba(a.colors.text)), 0.20);
    return _GlassPalette._(
      [for (var j = 0; j < 6; j++) _light(tr, sun, j, 1.0)],
      tr,
      sun,
      stone,
      fxMix(fxRgb(1.0, 0.82, 0.50), hi, 0.30),
      light,
      hi,
    );
  }

  /// The six glasses (primary, secondary, partner, gold, pale, accent) as they look lit.
  final List<Color> jewels;

  /// The same glasses as linear transmittance (r, g, b per jewel), for the light model.
  final List<double> trans;

  /// The light behind the glass and the stone it falls on, linear.
  final List<double> sun, stone;
  final Color gold, white, highlight;
  final Color lead = fxRgb(0.028, 0.026, 0.034);
  final Color pewter = fxRgb(0.70, 0.70, 0.74);

  /// How often each glass is cut into the lyrics.
  static const List<double> weights = [0.30, 0.22, 0.13, 0.16, 0.07, 0.12];

  static double _wrap(double h) => h - h.floorToDouble();

  static double _hue(Color c) {
    final mx = fxMax3(c), mn = fxMin3(c), d = mx - mn;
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

  /// The film curve of the nave for one channel.
  static double _film(double x) => math.pow(1 - math.exp(-math.max(x, 0.0) * 1.08), 1 / 2.2).toDouble();

  /// Glass j lit from behind with brightness b: transmittance times light, tone-mapped, so a
  /// blazing pane saturates towards white while deep glass keeps its colour. Cast glass is thick:
  /// its colour runs deeper than the jewel's (tr^1.3, as in the nave).
  static Color _light(List<double> tr, List<double> sun, int j, double b) {
    final k = math.max(b, 0.0) * 2.5;
    double ch(int c) => _film((math.pow(tr[j * 3 + c], 1.3) * 0.94 + 0.018) * k * sun[c]);
    return Color.from(alpha: 1, red: ch(0), green: ch(1), blue: ch(2));
  }

  Color shade(int j, double b) => _light(trans, sun, j, b);
}

class _GlassPrepared {
  const _GlassPrepared({
    required this.lines,
    required this.enters,
    required this.busy,
    required this.assets,
    required this.motes,
    required this.palette,
    required this.font,
    required this.baseline,
    required this.fontSize,
    required this.unit,
    required this.width,
    required this.height,
    required this.seed,
  });

  final List<_GlassLine> lines;
  final List<double> enters;

  /// Building, singing and breaking (from, to), sorted by start: full frame rate on the Mac.
  final List<(double, double)> busy;
  final _GlassAssets assets;
  final List<_Mote> motes;
  final _GlassPalette palette;
  final GlyphFont font;
  final double baseline, fontSize, unit, width, height;
  final int seed;

  /// StainedGlassStyle.demand: full rate in a busy span, the dust's rate between them (asleep
  /// with Reduce Motion), asleep before the first line and after the last one is gone.
  FrameDemand demand(double t, {required bool reduceMotion, required bool lowPower}) {
    if (lines.isEmpty) return const FrameIdle(null);
    final first = lines.first, last = lines.last;
    if (t < first.enter - 0.05) return FrameIdle(first.enter - 0.05);
    if (t > last.gone + 0.1) return const FrameIdle(null);
    final fast = reduceMotion ? 30.0 : (lowPower ? 60.0 : 120.0);
    var next = double.infinity;
    for (final (from, to) in busy) {
      if (from > t) {
        next = math.min(next, from);
        break;
      }
      if (t < to) return FrameAnimating(fast);
    }
    if (reduceMotion) return FrameIdle(next.isFinite ? next : null);
    return FrameAnimating(lowPower ? 20 : 30);
  }
}

// Timing (seconds).
const double _enterLead = 0.80; // the first shards fly this long before the line starts
const double _flight = 0.42; // one shard's flight
const double _shardJitter = 0.08; // spread of shard launches within a letter
const double _letterSpread = 0.26; // first to last letter launch across a line
const double _leadTrace = 0.18; // lead traced around a landed letter
const double _sweepTime = 0.34; // the light crossing a freshly built line
const double _exitLead = 1.00; // a line breaks this long before the next one starts
const double _crackTime = 0.13;
const double _fallLife = 1.25;

/// A line's schedule, for tests: (enter, assembled, exit, gone, shard count).
@visibleForTesting
List<({double enter, double assembled, double exit, double gone, int shards})> debugStainedGlassSchedule(
    EffectStageArgs args) {
  final p = _glassPrepared(args);
  return [
    for (final l in p.lines)
      (enter: l.enter, assembled: l.assembled, exit: l.exit, gone: l.gone, shards: l.shards.length),
  ];
}

// MARK: - Preparation

final Map<String, _GlassPrepared> _glassCache = <String, _GlassPrepared>{};

_GlassPrepared _glassPrepared(EffectStageArgs a, {bool bakeHere = false}) {
  final c = a.colors, bg = a.albumBackground;
  final key = '${identityHashCode(a.lyrics)}|${a.lyrics.lines.length}|${a.canvas.width.toStringAsFixed(1)}x'
      '${a.canvas.height.toStringAsFixed(1)}|${a.settings.textScale.toStringAsFixed(3)}|${a.preview}|${a.fullScreen}|'
      '${a.topInset.toStringAsFixed(1)}|${a.settings.font.name}|${c.text.argb}|${c.highlight.argb}|${bg?.shadow.argb}|'
      '${bg?.surface.argb}|${bg?.light.argb}';
  final hit = _glassCache[key];
  if (hit != null) return hit;
  final built = _prepareGlass(a, bakeHere: bakeHere);
  if (_glassCache.length >= 4) _glassCache.remove(_glassCache.keys.first);
  _glassCache[key] = built;
  return built;
}

_GlassPrepared _prepareGlass(EffectStageArgs args, {required bool bakeHere}) {
  final W = math.max(args.canvas.width, 1.0), H = math.max(args.canvas.height, 1.0);
  // The Mac's surfaces: Full Screen (content scale capped, under the safe area) or the preview
  // surface (window stage and tiles); tiles take the light paths.
  final full = args.fullScreen;
  final lowPower = args.preview;
  final top = full ? args.topInset : 0.0;
  final h = math.max(H - top, 1.0);
  final pal = _GlassPalette.of(args);

  // Heavy serif capitals read as carved cathedral lettering; the black weight leaves room for glass.
  // EffectBuilder's size: round(baseSize * unit * sizeScale), the same unit for the motion.
  final choice = args.settings.font == LyricFontChoice.sfPro ? LyricFontChoice.newYork : args.settings.font;
  final fs = macEffectFontSize(full ? 104 : 86, args.canvas, preview: !full, sizeScale: args.settings.textScale);
  final font = GlyphFont(size: fs, family: choice.family, weight: FontWeight.w900);
  final layout = buildGlyphLayout(args.lyrics, font, maxRow: W * 0.78, lineSpacing: 1.22);
  // StainedGlassStyle.songSeed: from the laid-out words and their onsets, so both platforms cut
  // and colour the same glass.
  var seed = 0x51A1E5;
  for (final line in layout.lines) {
    for (final w in line.words) {
      seed = (seed ^ fxStableHash(w.text)) * 0x100000001b3;
      seed ^= (w.start * 1000).round();
    }
  }
  final unit = macEffectUnit(args.canvas, preview: !full);
  final cx = W * 0.5;
  final cy = top + h * (full ? 0.56 : 0.57);

  final cutCache = <String, List<List<List<Offset>>>>{};
  final lines = <_GlassLine>[];
  const weights = _GlassPalette.weights;

  for (var li = 0; li < layout.lines.length; li++) {
    final line = layout.lines[li];
    final rng = FxRandom(seed, li * 7919 + 0x57A1);
    final firstStart = line.words.isEmpty ? line.start : line.words.first.start;
    final enter = math.min(line.start, firstStart) - _enterLead;
    final nextStart = li + 1 < layout.lines.length ? layout.lines[li + 1].start : double.infinity;
    // Break just before the next line flies in, but let the last word finish if it can.
    var exit = math.min(nextStart - _exitLead, line.lastWordEnd + 4.0);
    if (exit < line.lastWordEnd + 0.05) exit = math.min(line.lastWordEnd + 0.05, nextStart - 0.55);
    exit = math.max(exit, enter + 1.3);

    var letterCount = 0;
    for (final w in line.words) {
      letterCount += w.shape.letters.where((l) => l.visible).length;
    }
    final stagger = letterCount > 1 ? math.min(0.045, _letterSpread / (letterCount - 1)) : 0.0;

    final shards = <_Shard>[];
    final letters = <_GlassLetter>[];
    final words = <_GlassWord>[];
    var k = 0;

    // Where the crack starts: the middle of the line.
    final impactWord = math.max(0, math.min(line.words.length - 1, line.words.length ~/ 2 + (rng.unit() < 0.5 ? 0 : -1)));
    var impact = Offset(cx, cy);
    if (impactWord < line.words.length) {
      final w = line.words[impactWord];
      final o = layout.origin(line, w, cx, cy);
      impact = Offset(o.dx + w.width * 0.45, o.dy);
    }
    var lineMinX = double.infinity, lineMaxX = double.negativeInfinity;
    for (final w in line.words) {
      final vis = w.shape.letters.where((l) => l.visible);
      if (vis.isEmpty) continue;
      final o = layout.origin(line, w, cx, cy);
      lineMinX = math.min(lineMinX, o.dx + vis.first.box.left);
      lineMaxX = math.max(lineMaxX, o.dx + vis.last.box.right);
    }
    if (!lineMinX.isFinite) {
      lineMinX = cx - 1;
      lineMaxX = cx + 1;
    }
    final lineWidth = math.max(lineMaxX - lineMinX, fs);
    final halfLead = math.max(0.9, fs * 0.030) / 2;

    for (final w in line.words) {
      final vis = w.shape.letters.where((l) => l.visible).toList();
      if (vis.isEmpty) continue;
      final o = layout.origin(line, w, cx, cy);
      final pieces = cutCache.putIfAbsent(w.text, () {
        final cutRng = FxRandom(seed ^ fxStableHash(w.text), 0xC07);
        return [for (final l in vis) _cut(l.box, _wantedCells(l.text, l.box, fs), fs, lowPower, cutRng)];
      });
      final sparkles = <Offset>[];
      var wx0 = double.infinity, wx1 = double.negativeInfinity;
      for (var lk = 0; lk < vis.length; lk++) {
        final letter = vis[lk];
        final lStart = enter + k * stagger;
        // Each letter draws from its own stream, so a letter cut into a different number of cells
        // (font metrics differ a little between platforms) changes only itself.
        final lrng = FxRandom(seed, li * 7919 + 0x57A1 + (k + 1) * 0x100000001b3);
        var perm = _weightedOrder(weights, lrng);
        if (perm.isEmpty) perm = [0];
        final box = letter.box.shift(o);
        for (var pi = 0; pi < pieces[lk].length; pi++) {
          final cell = [for (final q in pieces[lk][pi]) q + o];
          final cb = _polyBounds(cell).intersect(box.inflate(1));
          final pivot = cb.isEmpty ? _polyBounds(cell).center : cb.center;
          if (pi == 0) sparkles.add(Offset(cb.left + cb.width * 0.3, cb.top + cb.height * 0.3));
          final jewel = perm[pi % perm.length];

          // Fly in from a ring around the word, a little from above, spiralling into place.
          final outward = math.atan2(pivot.dy - cy + fs * 0.2, (pivot.dx - cx) * 0.45);
          final ang = outward + lrng.range(-1.25, 1.25);
          final dist = fs * lrng.range(2.0, 4.2);
          final fromX = math.cos(ang) * dist;
          final fromY = -math.sin(ang).abs() * dist * 0.85 - fs * 0.30;

          // Break outward from the impact and fall.
          final side = (pivot.dx - impact.dx) / lineWidth;
          final fallDelay = (pivot.dx - impact.dx).abs() / lineWidth * 0.14 + lrng.range(0, 0.05);
          final vx = (side * 150 + lrng.range(-55, 55)) * unit;
          final vy = lrng.range(-100, 60) * unit;
          final flipRate = lrng.range(5, 10) * (lrng.unit() < 0.5 ? -1 : 1);
          shards.add(_Shard(
            cell: cell,
            path: _polyPath(cell),
            inset: _polyPath(_insetPoly(cell, halfLead)),
            pivot: pivot,
            jewel: jewel,
            letter: letters.length,
            delay: lrng.range(0, _shardJitter),
            fromX: fromX,
            fromY: fromY,
            fromRot: lrng.range(-3.0, 3.0),
            fromScale: lrng.range(0.30, 0.62),
            swirl: lrng.range(-1.3, 1.3),
            fallDelay: fallDelay,
            vx: vx,
            vy: vy,
            spin: lrng.range(-4.5, 4.5),
            flipRate: flipRate,
            glints: lrng.unit() < 0.45,
            group: lrng.unit() < 0.5 ? 0 : 1,
          ));
        }
        wx0 = math.min(wx0, box.left);
        wx1 = math.max(wx1, box.right);
        letters.add(_GlassLetter(
          text: letter.text,
          left: o.dx + letter.x0,
          y: o.dy,
          box: box,
          row: w.row,
          word: words.length,
          start: lStart,
        ));
        k++;
      }
      words.add(_GlassWord(
        text: w.text,
        start: w.start,
        end: w.end,
        left: o.dx,
        x0: wx0,
        x1: wx1,
        y: o.dy,
        sparkles: sparkles,
        phase: rng.unit(),
      ));
    }

    // Rows.
    final rows = <_GlassRow>[];
    var r0 = 0;
    while (r0 < letters.length) {
      final row = letters[r0].row;
      var r1 = r0;
      while (r1 < letters.length && letters[r1].row == row) {
        r1++;
      }
      var minX = double.infinity, maxX = double.negativeInfinity;
      for (var i = r0; i < r1; i++) {
        minX = math.min(minX, letters[i].x0);
        maxX = math.max(maxX, letters[i].x1);
      }
      final gr = _GlassRow(minX: minX, maxX: math.max(maxX, minX + 1), y: words[letters[r0].word].y, first: r0, last: r1);
      for (var i = r0; i < r1; i++) {
        if (!gr.words.contains(letters[i].word)) gr.words.add(letters[i].word);
      }
      rows.add(gr);
      r0 = r1;
    }

    // Cracks race out from the impact along every row, with short branches.
    final cracks = <_Crack>[];
    for (final row in rows) {
      final startX = math.min(math.max(impact.dx, row.minX), row.maxX);
      final rowDelay = (row.y - impact.dy).abs() / math.max(layout.lineHeight, 1) * 0.05;
      for (final dir in const [-1.0, 1.0]) {
        final endX = dir < 0 ? row.minX - fs * 0.15 : row.maxX + fs * 0.15;
        final length = (endX - startX).abs();
        if (length <= fs * 0.2) continue;
        final path = Path();
        var p = Offset(startX, row.y + rng.range(-0.12, 0.12) * fs);
        path.moveTo(p.dx, p.dy);
        final points = <Offset>[];
        while ((p.dx - startX).abs() < length) {
          final step = fs * rng.range(0.22, 0.48);
          final nx = p.dx + dir * step;
          final ny = row.y + rng.range(-0.30, 0.30) * fs;
          p = Offset(dir < 0 ? math.max(nx, endX) : math.min(nx, endX), ny);
          path.lineTo(p.dx, p.dy);
          points.add(p);
        }
        cracks.add(_Crack(path, rowDelay, _crackTime));
        // Branches.
        for (var pi = 0; pi < points.length; pi++) {
          if (pi % 2 != 1) continue;
          final q = points[pi];
          final b = Path()..moveTo(q.dx, q.dy);
          var bp = q;
          final up = rng.unit() < 0.5 ? -1.0 : 1.0;
          for (var s = 0; s < 2; s++) {
            bp = Offset(bp.dx + dir * fs * rng.range(0.05, 0.22), bp.dy + up * fs * rng.range(0.12, 0.26));
            b.lineTo(bp.dx, bp.dy);
          }
          final along = (q.dx - startX).abs() / length;
          cracks.add(_Crack(b, rowDelay + along * _crackTime, 0.07));
        }
      }
    }

    // Once everything is in place, light sweeps the line in reading order, row by row.
    final lastLaunch = enter + math.max(letterCount - 1, 0) * stagger;
    final assembled = lastLaunch + _shardJitter + _flight + _leadTrace + 0.02;
    final sweepStart = lastLaunch + _shardJitter + _flight + _leadTrace * 0.45;
    var totalW = 0.0;
    for (final r in rows) {
      totalW += r.maxX - r.minX;
    }
    totalW = math.max(totalW, 1);
    var cum = 0.0;
    for (final r in rows) {
      final rw = r.maxX - r.minX;
      r.sweep0 = sweepStart + _sweepTime * cum / totalW;
      r.sweep1 = sweepStart + _sweepTime * (cum + rw) / totalW;
      cum += rw;
      for (var i = r.first; i < r.last; i++) {
        final mid = (letters[i].x0 + letters[i].x1) / 2;
        final f = (mid - r.minX) / math.max(rw, 1);
        letters[i].ignite = r.sweep0 + (r.sweep1 - r.sweep0) * f;
      }
    }
    lines.add(_GlassLine(
      enter: enter,
      assembled: assembled,
      sweepEnd: sweepStart + _sweepTime,
      exit: exit,
      shards: shards,
      letters: letters,
      words: words,
      rows: rows,
      cracks: cracks,
      impact: impact,
    ));
  }

  // The nave, baked once per canvas and palette off the UI isolate; dust that glints only in the
  // shafts.
  final assets = _GlassAssets();
  final input = GlassNaveInput(
    width: W,
    height: H,
    top: top,
    unit: unit,
    lowPower: lowPower,
    jewels: pal.trans,
    sun: pal.sun,
    stone: pal.stone,
    textY: cy,
  );
  final texSize = fs * 1.15;
  if (bakeHere) {
    assets.land(bakeGlassNave(input), texSize);
  } else {
    Isolate.run(() => bakeGlassNave(input)).then((o) => assets.land(o, texSize), onError: (Object _) {});
  }
  final mrng = FxRandom(seed, 0xD057);
  final moteCount = lowPower ? 0 : (full ? 260 : 190);
  final motes = <_Mote>[
    for (var i = 0; i < moteCount; i++)
      _Mote(mrng.unit(), mrng.unit(), mrng.range(0, 6.283), mrng.range(0.5, 1.6), mrng.range(0.55, 1.7) * math.max(unit, 0.5),
          mrng.range(6, 22)),
  ];

  final busy = <(double, double)>[
    for (final l in lines) ...[
      (l.enter - 0.05, math.max(l.assembled, l.sweepEnd) + 0.5),
      for (final w in l.words) (w.start - 0.08, w.end + 0.55),
      (l.exit - 0.02, l.gone),
    ],
  ]..sort((a, b) => a.$1.compareTo(b.$1));

  return _GlassPrepared(
    lines: lines,
    enters: [for (final l in lines) l.enter],
    busy: busy,
    assets: assets,
    motes: motes,
    palette: pal,
    font: font,
    baseline: layout.baseline,
    fontSize: fs,
    unit: unit,
    width: W,
    height: H,
    seed: seed,
  );
}

/// Jewel indices in a weighted random order (no repeats).
List<int> _weightedOrder(List<double> weights, FxRandom rng) {
  final left = List<int>.generate(weights.length, (i) => i);
  final out = <int>[];
  while (left.isNotEmpty) {
    var total = 0.0;
    for (final j in left) {
      total += weights[j];
    }
    var r = rng.unit() * total;
    var pick = left.length - 1;
    for (var i = 0; i < left.length; i++) {
      r -= weights[left[i]];
      if (r <= 0) {
        pick = i;
        break;
      }
    }
    out.add(left.removeAt(pick));
  }
  return out;
}

// MARK: - Cutting letters into glass

/// How many cells a letter is cut into: its box height times a nominal width for its kind of
/// character, so the count does not hang on font metrics. StainedGlassStyle.wantedCells.
int _wantedCells(String ch, Rect box, double fs) {
  final c = ch.isEmpty ? 0 : ch.codeUnitAt(0);
  final double em;
  if (ch.isEmpty) {
    em = box.width / math.max(fs, 1);
  } else if ("iljtfrI1!.,:;'|".contains(ch)) {
    em = 0.32;
  } else if ('mwMW'.contains(ch) || c > 0x2E80) {
    em = 0.85;
  } else if ((c >= 0x41 && c <= 0x5A) || (c >= 0x30 && c <= 0x39)) {
    em = 0.68;
  } else {
    em = 0.52;
  }
  return (box.height / math.max(fs, 1) * em / 0.085).round();
}

/// Splits a letter's ink box (padded to take in serifs and overshoot) into a few convex cells: the
/// biggest cell is split by a diagonal line (never along a stem or a bar, so no slivers there) until
/// there are enough. Done once per distinct word. StainedGlassStyle.cells: the same box (the Mac
/// lays its cuts out on this estimate too), the same draws, so both cut the same glass.
List<List<Offset>> _cut(Rect box, int wanted, double fs, bool lowPower, FxRandom rng) {
  final pad = math.max(2.0, fs * 0.06);
  final cells = <List<Offset>>[
    [
      Offset(box.left - pad, box.top - pad),
      Offset(box.right + pad, box.top - pad),
      Offset(box.right + pad, box.bottom + pad),
      Offset(box.left - pad, box.bottom + pad),
    ],
  ];
  if (box.width <= 0.5 || box.height <= 0.5) return cells;
  final target = lowPower ? math.min(3, math.max(2, wanted)) : math.max(2, math.min(5, wanted));
  var tries = 0;
  while (cells.length < target && tries < 24) {
    tries++;
    var idx = 0;
    var best = -1.0;
    for (var i = 0; i < cells.length; i++) {
      final a = _polyArea(cells[i]);
      if (a > best) {
        best = a;
        idx = i;
      }
    }
    final cell = cells[idx];
    final cb = _polyBounds(cell);
    final c = _polyCentroid(cell);
    final p0 = Offset(c.dx + rng.range(-0.18, 0.18) * cb.width, c.dy + rng.range(-0.18, 0.18) * cb.height);
    final slant = rng.range(-1, 1);
    final a = (cb.height > cb.width ? 0.0 : math.pi / 2) + (slant < 0 ? -1 : 1) * (0.38 + 0.42 * slant.abs());
    final n = Offset(-math.sin(a), math.cos(a));
    final (l, r) = _split(cell, p0, n);
    if (l.length < 3 || r.length < 3 || _polyArea(l) <= best * 0.18 || _polyArea(r) <= best * 0.18) continue;
    cells[idx] = l;
    cells.add(r);
  }
  return cells;
}

(List<Offset>, List<Offset>) _split(List<Offset> poly, Offset p, Offset n) {
  final a = <Offset>[], b = <Offset>[];
  for (var i = 0; i < poly.length; i++) {
    final cur = poly[i], nxt = poly[(i + 1) % poly.length];
    final dc = (cur.dx - p.dx) * n.dx + (cur.dy - p.dy) * n.dy;
    final dn = (nxt.dx - p.dx) * n.dx + (nxt.dy - p.dy) * n.dy;
    if (dc >= 0) a.add(cur);
    if (dc <= 0) b.add(cur);
    if ((dc > 0 && dn < 0) || (dc < 0 && dn > 0)) {
      final s = dc / (dc - dn);
      final q = Offset(cur.dx + (nxt.dx - cur.dx) * s, cur.dy + (nxt.dy - cur.dy) * s);
      a.add(q);
      b.add(q);
    }
  }
  return (a, b);
}

double _polyArea(List<Offset> p) {
  var s = 0.0;
  for (var i = 0; i < p.length; i++) {
    final a = p[i], b = p[(i + 1) % p.length];
    s += a.dx * b.dy - b.dx * a.dy;
  }
  return s.abs() * 0.5;
}

Offset _polyCentroid(List<Offset> p) {
  var x = 0.0, y = 0.0;
  for (final q in p) {
    x += q.dx;
    y += q.dy;
  }
  final n = math.max(p.length, 1);
  return Offset(x / n, y / n);
}

Rect _polyBounds(List<Offset> p) {
  var minX = double.infinity, minY = double.infinity, maxX = double.negativeInfinity, maxY = double.negativeInfinity;
  for (final q in p) {
    minX = math.min(minX, q.dx);
    minY = math.min(minY, q.dy);
    maxX = math.max(maxX, q.dx);
    maxY = math.max(maxY, q.dy);
  }
  return Rect.fromLTRB(minX, minY, maxX, maxY);
}

Path _polyPath(List<Offset> p) {
  final path = Path();
  if (p.isEmpty) return path;
  path.moveTo(p[0].dx, p[0].dy);
  for (var i = 1; i < p.length; i++) {
    path.lineTo(p[i].dx, p[i].dy);
  }
  path.close();
  return path;
}

/// A convex polygon with every edge moved inward by [d].
List<Offset> _insetPoly(List<Offset> poly, double d) {
  final n = poly.length;
  if (n < 3 || d <= 0) return poly;
  // Orientation: positive area means the interior is to the left of each edge in y-down space.
  var s = 0.0;
  for (var i = 0; i < n; i++) {
    final a = poly[i], b = poly[(i + 1) % n];
    s += a.dx * b.dy - b.dx * a.dy;
  }
  final sign = s >= 0 ? 1.0 : -1.0;
  final c = _polyCentroid(poly);
  final lines = <(Offset, Offset)>[]; // point, direction
  for (var i = 0; i < n; i++) {
    final a = poly[i], b = poly[(i + 1) % n];
    final dir = b - a;
    final len = dir.distance;
    if (len < 1e-6) {
      lines.add((a, Offset.zero));
      continue;
    }
    final normal = Offset(-dir.dy / len, dir.dx / len) * sign; // inward
    lines.add((a + normal * d, dir / len));
  }
  final out = <Offset>[];
  for (var i = 0; i < n; i++) {
    final (p1, d1) = lines[(i - 1 + n) % n];
    final (p2, d2) = lines[i];
    final den = d1.dx * d2.dy - d1.dy * d2.dx;
    if (den.abs() < 1e-6 || d1 == Offset.zero || d2 == Offset.zero) {
      final v = c - poly[i];
      final l = v.distance;
      out.add(l > d ? poly[i] + v / l * d : c);
      continue;
    }
    final t = ((p2.dx - p1.dx) * d2.dy - (p2.dy - p1.dy) * d2.dx) / den;
    var q = p1 + d1 * t;
    // Very sharp corners can overshoot; keep the vertex inside the original cell's reach.
    if ((q - poly[i]).distance > d * 6) {
      final v = c - poly[i];
      final l = v.distance;
      q = l > d ? poly[i] + v / l * d : c;
    }
    out.add(q);
  }
  return out;
}

// MARK: - Painting

class _GlassPainter extends CustomPainter {
  _GlassPainter(this.p, this.t, this.reduce, this.lowPower, this.shown) : super(repaint: p.assets);

  final _GlassPrepared p;
  final double t;
  final bool reduce, lowPower;
  final MacShownFrame shown;

  _GlassPalette get pal => p.palette;
  double get fs => p.fontSize;

  @override
  bool shouldRepaint(covariant _GlassPainter old) {
    if (old.p != p || old.reduce != reduce || old.lowPower != lowPower) return true;
    // The Mac's frame driver: sleep while StainedGlassStyle.demand says nothing moves.
    final last = shown.t;
    return last == null || macDemandDue((at) => p.demand(at, reduceMotion: reduce, lowPower: lowPower), reduce, last, t);
  }

  static final Paint _add = Paint()..blendMode = BlendMode.plus;

  /// How strongly the sun shines through at t (0...1): clouds drift across it now and then.
  static double _sunlight(double t, bool reduce) {
    if (reduce) return 0.55;
    final a = math.sin(t * 0.23 + 0.7) * math.cos(t * 0.071 + 0.3);
    final b = math.sin(t * 0.137 + 2.1);
    return 0.5 + 0.35 * a + 0.15 * b;
  }

  @override
  void paint(Canvas canvas, Size size) {
    shown.t = t;
    final W = p.width, H = p.height;
    final full = Rect.fromLTWH(0, 0, W, H);
    final assets = p.assets;
    final plate = assets.plate;
    if (plate != null) {
      canvas.drawImageRect(plate, Rect.fromLTWH(0, 0, plate.width.toDouble(), plate.height.toDouble()), full,
          Paint()..filterQuality = FilterQuality.medium);
    } else {
      canvas.drawRect(full, Paint()..color = fxRgb(0.02, 0.018, 0.024));
    }

    // Lines on stage, oldest first.
    final onStage = <_GlassLine>[];
    final current = fxLastIndex(p.enters, t);
    if (current >= 0) {
      for (var i = math.max(0, current - 2); i <= current; i++) {
        if (t < p.lines[i].gone) onStage.add(p.lines[i]);
      }
    }

    // Song energy from recent word onsets lifts the light a little (not with Reduce Motion, whose
    // frames sleep between words).
    var energy = 0.0;
    if (!reduce) {
      for (final l in onStage) {
        for (final w in l.words) {
          if (w.start <= t && t - w.start < 2.5) {
            final age = t - w.start;
            energy += fxSmoothstep(0, 0.06, age) * math.exp(-age / 0.55);
          }
        }
      }
      energy = math.min(energy, 1.2);
    }

    // The air only moves while the stage is awake (demand sleeps before and after the song).
    final ta = p.lines.isEmpty ? t : math.min(math.max(t, p.lines.first.enter - 0.05), p.lines.last.gone + 0.1);
    final light = _sunlight(ta, reduce);
    final shafts = assets.shafts;
    if (shafts != null) {
      final k = math.min(1.0, 0.70 + 0.30 * light + 0.10 * math.min(energy, 1.0));
      canvas.drawImageRect(shafts, Rect.fromLTWH(0, 0, shafts.width.toDouble(), shafts.height.toDouble()), full,
          Paint()
            ..blendMode = BlendMode.plus
            ..filterQuality = FilterQuality.medium
            ..color = Color.fromRGBO(0, 0, 0, k));
    }
    if (!lowPower) _drawDust(canvas, ta, 0.6 + 0.4 * light);

    for (final line in onStage) {
      _drawLine(canvas, line);
    }
  }

  static final List<double> _fieldOut = [0, 0, 0];

  /// Dust rising slowly through the nave, invisible in the dark, glinting in the colour of the
  /// shaft it drifts through as it tumbles.
  void _drawDust(Canvas canvas, double t, double light) {
    final field = p.assets.field;
    if (field == null) return;
    final W = p.width, H = p.height, u = p.unit;
    final a = p.assets;
    final paint = Paint()..blendMode = BlendMode.plus;
    final f = _fieldOut;
    for (final m in p.motes) {
      final rise = reduce ? 0.0 : t * m.speed * 3.2 * u;
      var y = m.v * H - rise;
      y -= (y / H).floorToDouble() * H;
      final drift = reduce ? 0.0 : math.sin(t * 0.21 * m.speed + m.phase) * m.wander * u + math.sin(t * 0.53 + m.phase * 3) * 2.5 * u;
      final x = m.u * W + drift;
      glassFieldAt(field, a.fieldW, a.fieldH, a.fieldScale, x, y, f);
      final lum = 0.2126 * f[0] + 0.7152 * f[1] + 0.0722 * f[2];
      if (lum <= 0.003) continue;
      final tw = reduce ? 0.55 : math.pow(0.5 + 0.5 * math.sin(t * (1.3 + m.speed * 2.2) + m.phase * 2), 3).toDouble();
      final b = math.min(1.0, lum * 16) * (0.18 + 0.82 * tw) * light;
      if (b <= 0.025) continue;
      final mx = math.max(math.max(f[0], f[1]), math.max(f[2], 1e-5));
      final r = m.size * (0.75 + 0.45 * tw);
      paint.color = Color.from(
        alpha: b,
        red: (f[0] / mx + 1) * 0.5,
        green: (f[1] / mx + 1) * 0.5,
        blue: (f[2] / mx + 1) * 0.5,
      );
      canvas.drawOval(Rect.fromLTRB(x - r, y - r, x + r, y + r), paint);
    }
  }

  /// Brightness of each letter's glass: dark while it is built, a flare as light floods through,
  /// dim but readable until sung, lit once sung, blazing while being sung.
  List<double> _letterBrightness(_GlassLine l) {
    final out = List<double>.filled(l.letters.length, 0.56);
    final feather = fs * 0.35;
    for (var i = 0; i < l.letters.length; i++) {
      final lt = l.letters[i];
      final a = t - lt.ignite;
      final on = fxSmoothstep(-0.02, 0.12, a);
      final flare = reduce ? 0.0 : fxSmoothstep(-0.03, 0.05, a) * (1 - fxSmoothstep(0.06, 0.42, a));
      var b = 0.42 + (0.62 - 0.42) * on + 0.62 * flare;
      final w = l.words[lt.word];
      if (t >= w.start) {
        final prog = fxClamp01((t - w.start) / math.max(w.end - w.start, 0.1));
        final edge = w.x0 - feather + (w.x1 - w.x0 + feather * 2) * prog;
        final lit = fxSmoothstep(lt.x0 - feather, lt.x0 + feather, edge);
        final active = 1 - fxSmoothstep(w.end, w.end + 0.45, t);
        final shimmer = reduce ? 0.0 : 0.05 * math.sin(t * 1.9 - lt.x0 * 0.02);
        b += ((1.0 - 0.62) + 0.14 * active + shimmer) * lit * math.max(on, 0.3);
      }
      out[i] = b;
    }
    return out;
  }

  void _text(Canvas canvas, String text, double left, double y, Color color, {double? stroke, BlendMode blend = BlendMode.srcOver}) =>
      paintGlyphText(canvas, text, p.font, Offset(left, y), p.baseline, color: color, stroke: stroke, blend: blend);

  /// The words of a row as a mask: everything drawn inside [content] survives only on the glass.
  void _masked(Canvas canvas, _GlassLine l, _GlassRow row, Rect bounds, void Function() content,
      {BlendMode blend = BlendMode.srcOver, double alpha = 1}) {
    canvas.saveLayer(bounds, Paint()
      ..blendMode = blend
      ..color = Color.fromRGBO(0, 0, 0, alpha));
    content();
    canvas.saveLayer(bounds, Paint()..blendMode = BlendMode.dstIn);
    for (final wi in row.words) {
      final w = l.words[wi];
      _text(canvas, w.text, w.left, w.y, const Color(0xFF000000));
    }
    canvas.restore();
    canvas.restore();
  }

  Rect _rowBounds(_GlassRow row) => Rect.fromLTRB(row.minX - fs, row.y - fs * 1.2, row.maxX + fs, row.y + fs * 1.2);

  /// Where the ignition light is on a row (x) and how strong it is, while it crosses.
  (double, double)? _sweep(_GlassRow row) {
    if (t <= row.sweep0 - 0.08 || t >= row.sweep1 + 0.14) return null;
    final f = (t - row.sweep0) / math.max(row.sweep1 - row.sweep0, 0.01);
    final k = fxSmoothstep(row.sweep0 - 0.08, row.sweep0, t) * (1 - fxSmoothstep(row.sweep1, row.sweep1 + 0.14, t));
    return (row.minX + (row.maxX - row.minX) * f, k);
  }

  /// A bright band of light passing through the glass itself.
  void _sweepThrough(Canvas canvas, _GlassLine l, _GlassRow row) {
    final s = _sweep(row);
    if (s == null || s.$2 <= 0.01) return;
    final (bx, k) = s;
    final bounds = _rowBounds(row);
    _masked(canvas, l, row, bounds, () {
      canvas.drawRect(
        bounds,
        Paint()
          ..shader = ui.Gradient.linear(Offset(bx - fs * 1.5, row.y), Offset(bx + fs * 0.35, row.y), [
            const Color(0x00000000),
            fxAlpha(pal.gold, 0.24 * k),
            fxAlpha(fxMix(pal.white, pal.gold, 0.40), 0.62 * k),
            const Color(0x00000000),
          ], [
            0,
            0.62,
            0.86,
            1,
          ]),
      );
    }, blend: BlendMode.plus);
  }

  /// Gradient stops across a row: each letter's brightness held flat over the letter.
  List<(double, double)> _rowStops(_GlassRow row, _GlassLine l, List<double> bright) {
    final span = math.max(row.maxX - row.minX, 1.0);
    final out = <(double, double)>[];
    var prev = 0.0;
    for (var i = row.first; i < row.last; i++) {
      final lt = l.letters[i];
      final a = math.max(prev, math.min(1.0, (lt.x0 - row.minX) / span + 0.002));
      final z = math.max(a, math.min(1.0, (lt.x1 - row.minX) / span - 0.002));
      out.add((a, bright[i]));
      out.add((z, bright[i]));
      prev = z;
    }
    return out;
  }

  /// Glass of one row, inside the letters: lead behind, each jewel's cells filled across the row
  /// with every letter's brightness (StainedGlassStyle.fillRow), the glass darkening towards its
  /// cames, the antique-glass texture, then the heavy came around every letter with its sheen and
  /// the light sweep. [landed] filters shards (building), [inset] gives a shard's cell (narrower
  /// gaps while the lead is still being traced), [trace] how far each letter's came is traced.
  void _drawRow(Canvas canvas, _GlassLine l, _GlassRow row, List<double> bright,
      {required double alpha, bool Function(_Shard s)? landed, Path Function(_Shard s)? inset, List<double>? trace}) {
    final shards = [
      for (final s in l.shards)
        if (s.letter >= row.first && s.letter < row.last && (landed == null || landed(s))) s,
    ];
    if (shards.isEmpty) return;
    final lw = math.max(0.9, fs * 0.030);
    final bounds = _rowBounds(row);
    final stops = _rowStops(row, l, bright);
    final from = Offset(row.minX, row.y), to = Offset(row.maxX, row.y);
    final textures = p.assets.texture;
    _masked(canvas, l, row, bounds, () {
      // Lead behind the glass, showing in the gaps between cells.
      final cells = Path();
      for (final s in shards) {
        cells.addPath(s.path, Offset.zero);
      }
      final lead = Paint()..color = pal.lead;
      if (landed == null) {
        canvas.drawRect(bounds, lead);
      } else {
        canvas.drawPath(cells, lead);
      }
      // Glass, one fill per jewel.
      for (var j = 0; j < pal.jewels.length; j++) {
        final glass = Path();
        var any = false;
        for (final s in shards) {
          if (s.jewel != j) continue;
          glass.addPath(inset == null ? s.inset : inset(s), Offset.zero);
          any = true;
        }
        if (!any) continue;
        canvas.drawPath(
          glass,
          Paint()
            ..shader = ui.Gradient.linear(from, to, [for (final st in stops) pal.shade(j, st.$2)], [for (final st in stops) st.$1]),
        );
      }
      // Darker towards the cames: along the cuts and inside the letters' edges.
      final edge = Color.fromRGBO(0, 0, 0, 0.10);
      canvas.drawPath(
        cells,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = lw * 2.6
          ..strokeJoin = StrokeJoin.round
          ..color = edge,
      );
      for (final wi in row.words) {
        final w = l.words[wi];
        _text(canvas, w.text, w.left, w.y, edge, stroke: lw * 2.6);
      }
      // Antique glass: streaks turned each group's way, seeds.
      if (textures.length == 2) {
        for (var g = 0; g < 2; g++) {
          final glass = Path();
          var any = false;
          for (final s in shards) {
            if (s.group != g) continue;
            glass.addPath(s.path, Offset.zero);
            any = true;
          }
          if (any) canvas.drawPath(glass, textures[g]);
        }
      }
      // A dull sheen along the upper side of the cuts.
      canvas.drawPath(
        cells.shift(Offset(-fs * 0.004, -fs * 0.007)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.4, fs * 0.008)
          ..strokeJoin = StrokeJoin.round
          ..color = fxAlpha(pal.pewter, 0.15),
      );
    }, alpha: alpha);
    // The heavy came around every letter (traced on while building).
    final drawn = <int>{for (final s in shards) s.letter};
    final outline = math.max(1.1, fs * 0.044);
    for (final i in drawn) {
      final lt = l.letters[i];
      final f = trace == null ? 1.0 : trace[i];
      if (f <= 0) continue;
      canvas.save();
      if (f < 1) canvas.clipPath(_sector(lt.box, f));
      _text(canvas, lt.text, lt.left, lt.y, fxAlpha(pal.lead, alpha), stroke: outline);
      _text(canvas, lt.text, lt.left - fs * 0.007, lt.y - fs * 0.013, fxAlpha(pal.pewter, 0.12 * alpha), stroke: math.max(0.4, fs * 0.009));
      canvas.restore();
    }
    _sweepThrough(canvas, l, row);
  }

  /// A pie slice around [box] covering the first [f] of a turn clockwise from the top.
  Path _sector(Rect box, double f) {
    final c = box.center;
    final r = math.max(box.width, box.height) + fs;
    return Path()
      ..moveTo(c.dx, c.dy)
      ..arcTo(Rect.fromCircle(center: c, radius: r), -math.pi / 2, 2 * math.pi * f, false)
      ..close();
  }

  Offset _sectorTip(Rect box, double f) {
    final a = -math.pi / 2 + 2 * math.pi * f;
    return box.center + Offset(math.cos(a) * box.width * 0.5, math.sin(a) * box.height * 0.5);
  }

  void _drawLine(Canvas canvas, _GlassLine l) {
    if (t >= l.exit) {
      _drawBreaking(canvas, l);
      return;
    }
    final bright = _letterBrightness(l);

    // Halation: light spilling around the word being sung, and a faint one around lit glass.
    for (final w in l.words) {
      if (t < w.start - 0.05) continue;
      final active = fxSmoothstep(w.start - 0.05, w.start + 0.08, t) * (1 - fxSmoothstep(w.end, w.end + 0.5, t));
      final lit = fxSmoothstep(w.start, w.end + 0.3, t);
      final a = 0.16 * active + 0.05 * lit;
      if (a <= 0.002) continue;
      fxEllipseGlow(canvas, Offset((w.x0 + w.x1) / 2, w.y), (w.x1 - w.x0) * 0.5 + fs * 0.9, fs * 0.95,
          [fxAlpha(fxMix(pal.highlight, pal.gold, 0.4), a), const Color(0x00000000)], blend: BlendMode.plus);
    }
    // Light crossing the freshly built line: a soft shaft behind the glass ...
    for (final row in l.rows) {
      final s = _sweep(row);
      if (s == null || s.$2 <= 0.01) continue;
      fxEllipseGlow(canvas, Offset(s.$1, row.y), fs * 1.25, fs * 1.05,
          [fxAlpha(fxMix(pal.gold, pal.white, 0.4), 0.30 * s.$2), const Color(0x00000000)], blend: BlendMode.plus);
    }

    if (t >= l.assembled) {
      // Settled.
      for (final row in l.rows) {
        _drawRow(canvas, l, row, bright, alpha: 1);
      }
      _drawSung(canvas, l);
      return;
    }

    // Building: landed shards per row, flying shards one by one.
    final halfLead = math.max(0.9, fs * 0.030) / 2;
    final trace = List<double>.filled(l.letters.length, 0);
    for (var i = 0; i < l.letters.length; i++) {
      final land = l.letters[i].start + _shardJitter + _flight;
      trace[i] = reduce ? (t >= land ? 1.0 : 0.0) : fxClamp01((t - land) / _leadTrace);
    }
    bool isLanded(_Shard s) {
      final e = (t - (l.letters[s.letter].start + s.delay)) / _flight;
      return e > 0 && (e >= 1 || reduce);
    }

    final fade = reduce ? fxSmoothstep(l.enter, l.enter + 0.45, t) : 1.0;
    for (final row in l.rows) {
      _drawRow(canvas, l, row, bright,
          alpha: fade,
          landed: isLanded,
          inset: (s) => trace[s.letter] >= 1 ? s.inset : _polyPath(_insetPoly(s.cell, halfLead * trace[s.letter])),
          trace: trace);
    }
    // Flying shards, a flash as each lands, and the solder spark tracing the lead.
    for (final s in l.shards) {
      final lt = l.letters[s.letter];
      final t0 = lt.start + s.delay;
      final e = (t - t0) / _flight;
      if (e <= 0) continue;
      if (e >= 1 || reduce) {
        if (!reduce && t - (t0 + _flight) < 0.08) {
          canvas.save();
          canvas.clipPath(s.path);
          _text(canvas, lt.text, lt.left, lt.y, fxAlpha(pal.white, 0.80), stroke: math.max(0.8, fs * 0.022), blend: BlendMode.plus);
          canvas.restore();
        }
        continue;
      }
      canvas.save();
      _applyFlight(canvas, s, e);
      canvas.clipPath(s.path);
      _text(canvas, lt.text, lt.left, lt.y, pal.shade(s.jewel, 0.46));
      _text(canvas, lt.text, lt.left, lt.y, fxAlpha(pal.white, 0.60), stroke: math.max(0.5, fs * 0.013));
      canvas.restore();
    }
    final sparks = Path();
    var anySpark = false;
    for (var i = 0; i < l.letters.length; i++) {
      final f = trace[i];
      if (f > 0 && f < 1 && !reduce) {
        sparks.addPath(_star(_sectorTip(l.letters[i].box, f), fs * 0.11), Offset.zero);
        anySpark = true;
      }
    }
    if (anySpark) {
      canvas.drawPath(sparks, Paint()
        ..blendMode = BlendMode.plus
        ..color = fxMix(pal.gold, pal.white, 0.6));
    }
    _drawSung(canvas, l);
  }

  void _applyFlight(Canvas canvas, _Shard s, double e) {
    final k = easeOutCubicFx(e);
    final rem = 1 - k;
    final ang = s.swirl * rem;
    final ox = (s.fromX * math.cos(ang) - s.fromY * math.sin(ang)) * rem;
    final oy = (s.fromX * math.sin(ang) + s.fromY * math.cos(ang)) * rem;
    final rot = s.fromRot * rem;
    final pop = easeOutBackFx(e, 1.5);
    final sc = s.fromScale + (1 - s.fromScale) * pop;
    canvas.translate(s.pivot.dx + ox, s.pivot.dy + oy);
    canvas.rotate(rot);
    canvas.scale(sc, sc);
    canvas.translate(-s.pivot.dx, -s.pivot.dy);
  }

  /// Light passing through the word being sung, and glints on the sung glass.
  void _drawSung(Canvas canvas, _GlassLine l) {
    final stars = Path();
    var any = false;
    for (final w in l.words) {
      if (t < w.start - 0.02) continue;
      final active = 1 - fxSmoothstep(w.end, w.end + 0.40, t);
      if (active > 0.01) {
        final prog = fxClamp01((t - w.start) / math.max(w.end - w.start, 0.1));
        final c = Offset(w.x0 + (w.x1 - w.x0) * prog, w.y - fs * 0.05);
        final bounds = Rect.fromLTRB(w.x0 - fs, w.y - fs * 1.2, w.x1 + fs, w.y + fs * 1.2);
        canvas.saveLayer(bounds, _add);
        canvas.drawRect(
          bounds,
          Paint()
            ..shader = ui.Gradient.radial(c, fs * 1.25, [
              fxAlpha(fxMix(pal.white, pal.gold, 0.55), 0.30 * active),
              fxAlpha(pal.gold, 0.10 * active),
              const Color(0x00000000),
            ], [
              0,
              0.5,
              1,
            ]),
        );
        _text(canvas, w.text, w.left, w.y, const Color(0xFF000000), blend: BlendMode.dstIn);
        canvas.restore();
      }
      if (reduce || t <= w.end || w.sparkles.isEmpty) continue;
      // Occasional glints on sung glass.
      final period = 2.4 + w.phase * 1.6;
      final local = (t + w.phase * period) % period;
      const life = 0.42;
      if (local < life) {
        final cycle = ((t + w.phase * period) / period).floor();
        final pick = fxHash3(cycle, (w.phase * 1000).floor(), w.sparkles.length, p.seed).$1;
        final at = w.sparkles[math.min(w.sparkles.length - 1, (pick * w.sparkles.length).floor())];
        final s = fs * 0.20 * math.sin(math.pi * local / life);
        stars.addPath(_star(at, s), Offset.zero);
        any = true;
      }
    }
    if (any) {
      canvas.drawPath(stars, Paint()
        ..blendMode = BlendMode.plus
        ..color = pal.white);
    }
  }

  Path _star(Offset c, double s) {
    final k = s * 0.16;
    return Path()
      ..moveTo(c.dx, c.dy - s)
      ..lineTo(c.dx + k, c.dy - k)
      ..lineTo(c.dx + s, c.dy)
      ..lineTo(c.dx + k, c.dy + k)
      ..lineTo(c.dx, c.dy + s)
      ..lineTo(c.dx - k, c.dy + k)
      ..lineTo(c.dx - s, c.dy)
      ..lineTo(c.dx - k, c.dy - k)
      ..close();
  }

  /// The exit: cracks race across the line, then the shards break loose and fall, tumbling,
  /// glinting and losing their light as they leave the window.
  void _drawBreaking(Canvas canvas, _GlassLine l) {
    final tau = t - l.exit;
    final alpha = reduce ? 1 - fxSmoothstep(0.15, 0.75, tau) : 1 - fxSmoothstep(0.40, 1.05, tau);
    if (alpha <= 0.003) return;
    final flash = fxSmoothstep(0.0, 0.05, tau) * (1 - fxSmoothstep(0.08, 0.36, tau));
    final b = (reduce ? 1.0 - 0.6 * fxSmoothstep(0.0, 0.6, tau) : 1.0 - 0.62 * fxSmoothstep(0.12, 0.62, tau)) + 0.35 * flash;
    // Text painters are cached per colour: steps too fine to see keep them reused frame to frame.
    final bq = (b * 40).roundToDouble() / 40, aq = (alpha * 48).roundToDouble() / 48;
    final shades = [for (var j = 0; j < pal.jewels.length; j++) fxAlpha(pal.shade(j, bq), aq)];
    final g = 3000 * p.unit;
    final H = p.height;
    final leadW = math.max(0.8, fs * 0.034);
    for (final s in l.shards) {
      final lt = l.letters[s.letter];
      final ft = tau - 0.06 - s.fallDelay;
      var glint = false;
      canvas.save();
      if (reduce || ft <= 0) {
        if (!reduce && tau > 0.03) {
          // Trembling while the crack spreads.
          final shake = fs * 0.010 * fxSmoothstep(0.03, 0.08, tau);
          canvas.translate(shake * math.sin(tau * 95 + s.spin * 7), shake * math.cos(tau * 83 + s.flipRate));
        }
      } else {
        final dx = s.vx * ft;
        final dy = s.vy * ft + 0.5 * g * ft * ft;
        if (s.pivot.dy + dy - fs * 0.8 > H) {
          canvas.restore();
          continue;
        }
        final flip = math.cos(s.flipRate * ft);
        final sx = flip.abs() < 0.10 ? (flip < 0 ? -0.10 : 0.10) : flip;
        canvas.translate(s.pivot.dx + dx, s.pivot.dy + dy);
        canvas.rotate(s.spin * ft);
        canvas.scale(sx, 1);
        canvas.translate(-s.pivot.dx, -s.pivot.dy);
        glint = s.glints && ft > 0.08 && flip.abs() > 0.985;
      }
      canvas.clipPath(s.path);
      _text(canvas, lt.text, lt.left, lt.y, fxAlpha(pal.lead, aq));
      canvas.save();
      canvas.clipPath(s.inset);
      _text(canvas, lt.text, lt.left, lt.y, shades[s.jewel]);
      canvas.restore();
      _text(canvas, lt.text, lt.left, lt.y, fxAlpha(pal.lead, aq), stroke: leadW);
      if (glint) _text(canvas, lt.text, lt.left, lt.y, fxAlpha(pal.white, 0.75 * aq), blend: BlendMode.plus);
      canvas.restore();
    }

    // Bright cracks and the burst of light at the point of impact.
    final crackAlpha = 1 - fxSmoothstep(0.12, 0.30, tau);
    if (crackAlpha > 0.01) {
      final cracks = Path();
      for (final c in l.cracks) {
        final f = fxClamp01((tau - c.delay) / c.grow);
        if (f <= 0) continue;
        cracks.addPath(f < 1 ? fxTrimmed(c.path, f) : c.path, Offset.zero);
      }
      Paint crack(Color c, double w) => Paint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = c;
      canvas.drawPath(cracks, crack(fxAlpha(pal.gold, 0.45 * crackAlpha), math.max(1.5, fs * 0.07)));
      canvas.drawPath(cracks, crack(fxAlpha(pal.white, 0.95 * crackAlpha), math.max(0.7, fs * 0.020)));
      final br = fs * (0.8 + 1.4 * fxSmoothstep(0, 0.2, tau));
      canvas.drawCircle(
        l.impact,
        br,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(l.impact, br,
              [fxAlpha(pal.white, 0.55 * flash), fxAlpha(pal.gold, 0.18 * flash), const Color(0x00000000)], [0, 0.5, 1]),
      );
    }
  }
}
