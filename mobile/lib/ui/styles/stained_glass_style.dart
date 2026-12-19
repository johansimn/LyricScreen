import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/style_catalog.dart';
import 'effect_stage.dart';
import 'glyph_fx.dart';
import 'mac_kit.dart' show FrameAnimating, FrameDemand, FrameIdle, MacShownFrame, macDemandDue;

/// Stained Glass: every word is cut from leaded jewel glass. Shards of ruby, cobalt, amber and
/// emerald spiral in and slot into the letter shapes, molten lead traces around each piece, then
/// light floods through the glass from behind. The sung word blazes as the light passes through it
/// and sung words stay lit. At the end of the line the window cracks and the shards fall away,
/// tumbling and glinting. Behind it all: a dim cathedral nave with a rose window, lancets, a god-ray
/// and drifting dust (baked once). Every frame is a pure function of song time.
///
/// Flutter twin of the macOS `StainedGlassStyle`: same palette knots, cut rules, flight, lead,
/// sweep, brightness, crack and fall timings. A shard is its letter's text clipped to a convex
/// cell (Flutter has no glyph outlines to intersect), and the lead between shards is the dark
/// letter showing through the gap between neighbouring cells.
class StainedGlassStage extends StatefulWidget {
  const StainedGlassStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  State<StainedGlassStage> createState() => _StainedGlassStageState();
}

/// The stage's picture and frame demand at song time t, for tests.
@visibleForTesting
({void Function(Canvas canvas, Size size, double t) paint, FrameDemand Function(double t) demand}) debugStainedGlassFrames(EffectStageArgs args) {
  final p = _glassPrepared(args);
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
  List<Color> streakColors = const [];
  List<double> streakStops = const [];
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

class _Mote {
  const _Mote(this.u, this.v, this.phase, this.speed, this.size, this.bright);
  final double u, v, phase, speed, size;
  final bool bright;
}

class _GlassPalette {
  _GlassPalette._(this.knots, this.jewels, this.gold, this.white, this.highlight, this.stoneTop, this.stoneMid,
      this.stoneBottom, this.stoneLine);

  factory _GlassPalette.of(EffectStageArgs a) {
    final hi = fxOpaque(fxFromRgba(a.colors.highlight));
    final tint = fxSaturated(hi, 0.45, 1);
    final bg = a.albumBackground;
    final base = [
      fxRgb(0.14, 0.34, 0.98), // cobalt
      fxRgb(0.94, 0.13, 0.24), // ruby
      fxRgb(1.00, 0.68, 0.16), // amber
      fxRgb(0.12, 0.74, 0.44), // emerald
      fxRgb(0.64, 0.30, 0.96), // violet
      fxRgb(0.14, 0.74, 0.88), // aqua
    ];
    var js = [for (final c in base) fxMix(c, tint, 0.16)];
    if (bg != null) {
      final album = fxSaturated(fxOpaque(fxFromRgba(bg.light)), 0.45, 1);
      js = [for (final c in js) fxMix(c, album, 0.12)];
    }
    final light = fxMix(fxRgb(1, 0.98, 0.93), fxOpaque(fxFromRgba(a.colors.text)), 0.20);
    final g = fxMix(fxRgb(1.0, 0.82, 0.50), hi, 0.30);
    final black = fxRgb(0.018, 0.016, 0.032);
    final knots = [
      for (final j in js)
        [
          fxMix(j, black, 0.86),
          fxMix(j, black, 0.58),
          fxMix(fxMix(j, black, 0.26), light, 0.05),
          fxMix(j, light, 0.17),
          fxMix(fxMix(j, light, 0.42), g, 0.10),
        ],
    ];
    final shadow = bg != null ? fxOpaque(fxFromRgba(bg.shadow)) : fxRgb(0.040, 0.036, 0.075);
    final surface = bg != null ? fxOpaque(fxFromRgba(bg.surface)) : fxRgb(0.070, 0.062, 0.115);
    return _GlassPalette._(
      knots,
      js,
      g,
      light,
      hi,
      fxMix(shadow, fxRgb(0.045, 0.042, 0.080), 0.55),
      fxMix(fxMix(surface, fxRgb(0.050, 0.046, 0.085), 0.55), shadow, 0.35),
      fxMix(shadow, fxRgb(0.012, 0.011, 0.022), 0.62),
      fxMix(surface, fxRgb(0.30, 0.28, 0.36), 0.45),
    );
  }

  /// Per jewel, the glass colour at each brightness knot (dark, unlit, dim, lit, blazing).
  final List<List<Color>> knots;
  final List<Color> jewels;
  final Color gold, white, highlight;
  final Color stoneTop, stoneMid, stoneBottom, stoneLine;
  final Color lead = fxRgb(0.028, 0.026, 0.040);
  final Color pewter = fxRgb(0.74, 0.74, 0.82);

  static const List<double> knotB = [0, 0.32, 0.56, 1.0, 1.4];

  Color shade(int j, double b) {
    final k = knots[j];
    if (b <= 0) return k[0];
    if (b >= knotB[4]) return k[4];
    var i = 0;
    while (i < 3 && b > knotB[i + 1]) {
      i++;
    }
    return fxMix(k[i], k[i + 1], (b - knotB[i]) / (knotB[i + 1] - knotB[i]));
  }
}

class _GlassPrepared {
  const _GlassPrepared({
    required this.lines,
    required this.enters,
    required this.busy,
    required this.plate,
    required this.plateScale,
    required this.rose,
    required this.roseR,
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
  final ui.Image? plate;
  final double plateScale;
  final Offset rose;
  final double roseR;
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

_GlassPrepared _glassPrepared(EffectStageArgs a) {
  final c = a.colors, bg = a.albumBackground;
  final key = '${identityHashCode(a.lyrics)}|${a.lyrics.lines.length}|${a.canvas.width.toStringAsFixed(1)}x'
      '${a.canvas.height.toStringAsFixed(1)}|${a.settings.textScale.toStringAsFixed(3)}|${a.preview}|'
      '${a.settings.font.name}|${c.text.argb}|${c.highlight.argb}|${bg?.shadow.argb}|${bg?.surface.argb}|'
      '${bg?.light.argb}';
  final hit = _glassCache[key];
  if (hit != null) return hit;
  final built = _prepareGlass(a);
  if (_glassCache.length >= 4) _glassCache.remove(_glassCache.keys.first);
  _glassCache[key] = built;
  return built;
}

_GlassPrepared _prepareGlass(EffectStageArgs args) {
  final W = math.max(args.canvas.width, 1.0), H = math.max(args.canvas.height, 1.0);
  final full = !args.preview;
  final lowPower = args.preview;
  const top = 0.0;
  final h = math.max(H - top, 1.0);
  final pal = _GlassPalette.of(args);
  final seed = fxSongSeed(args.lyrics);

  // Heavy serif capitals read as carved cathedral lettering; the black weight leaves room for glass.
  final choice = args.settings.font == LyricFontChoice.sfPro ? LyricFontChoice.newYork : args.settings.font;
  final base = args.preview ? math.min(W * 0.112, H * 0.23) : math.min(W * 0.10, H * 0.20);
  final fs = (base * (args.preview ? 1.0 : args.settings.textScale)).clamp(12.0, 104.0).toDouble();
  final font = GlyphFont(size: fs, family: choice.family, weight: FontWeight.w900);
  final layout = buildGlyphLayout(args.lyrics, font, maxRow: W * 0.78, lineSpacing: 1.22);
  final unit = fs / (full ? 104 : 86);
  final cx = W * 0.5;
  final cy = top + h * (full ? 0.56 : 0.57);

  final cutCache = <String, List<List<List<Offset>>>>{};
  final lines = <_GlassLine>[];
  // Classic window palette: mostly cobalt and ruby with amber, emerald and violet accents.
  const weights = [0.27, 0.24, 0.17, 0.13, 0.11, 0.08];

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
    final halfLead = math.max(0.9, fs * 0.038) / 2;

    for (final w in line.words) {
      final vis = w.shape.letters.where((l) => l.visible).toList();
      if (vis.isEmpty) continue;
      final o = layout.origin(line, w, cx, cy);
      final pieces = cutCache.putIfAbsent(w.text, () {
        final cutRng = FxRandom(seed ^ fxStableHash(w.text), 0xC07);
        return [for (final l in vis) _cut(l.box, fs, lowPower, cutRng)];
      });
      final sparkles = <Offset>[];
      var wx0 = double.infinity, wx1 = double.negativeInfinity;
      for (var lk = 0; lk < vis.length; lk++) {
        final letter = vis[lk];
        final lStart = enter + k * stagger;
        var perm = _weightedOrder(weights, rng);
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
          final ang = outward + rng.range(-1.25, 1.25);
          final dist = fs * rng.range(2.0, 4.2);
          final fromX = math.cos(ang) * dist;
          final fromY = -math.sin(ang).abs() * dist * 0.85 - fs * 0.30;

          // Break outward from the impact and fall.
          final side = (pivot.dx - impact.dx) / lineWidth;
          final fallDelay = (pivot.dx - impact.dx).abs() / lineWidth * 0.14 + rng.range(0, 0.05);
          final vx = (side * 150 + rng.range(-55, 55)) * unit;
          final vy = rng.range(-100, 60) * unit;
          final flipRate = rng.range(5, 10) * (rng.unit() < 0.5 ? -1 : 1);
          shards.add(_Shard(
            cell: cell,
            path: _polyPath(cell),
            inset: _polyPath(_insetPoly(cell, halfLead)),
            pivot: pivot,
            jewel: jewel,
            letter: letters.length,
            delay: rng.range(0, _shardJitter),
            fromX: fromX,
            fromY: fromY,
            fromRot: rng.range(-3.0, 3.0),
            fromScale: rng.range(0.30, 0.62),
            swirl: rng.range(-1.3, 1.3),
            fallDelay: fallDelay,
            vx: vx,
            vy: vy,
            spin: rng.range(-4.5, 4.5),
            flipRate: flipRate,
            glints: rng.unit() < 0.45,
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
    for (final r in rows) {
      final count = math.max(4, ((r.maxX - r.minX) / (fs * 0.22)).floor());
      final colors = <Color>[], stops = <double>[];
      for (var i = 0; i <= count; i++) {
        final a = rng.unit() < 0.45 ? rng.range(0.03, 0.10) : 0.0;
        colors.add(fxAlpha(pal.white, a));
        stops.add(i / count);
      }
      r.streakColors = colors;
      r.streakStops = stops;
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

  // The nave: a rose window high in the middle, lancets on both sides, dust in the light.
  final rose = Offset(W * 0.5, top + h * 0.12);
  final roseR = math.min(W * 0.10, h * 0.16);
  final plateScale = math.min(2.0, 2048.0 / math.max(W, H));
  final plate = _makePlate(W, H, top, rose, roseR, pal, unit, seed, plateScale);
  final mrng = FxRandom(seed, 0xD057);
  final moteCount = lowPower ? 16 : (full ? 44 : 32);
  final motes = <_Mote>[
    for (var i = 0; i < moteCount; i++)
      _Mote(mrng.range(-0.5, 0.5), mrng.range(0.05, 1.0), mrng.range(0, 6.283), mrng.range(0.10, 0.32),
          mrng.range(0.7, 1.9) * math.max(unit, 0.5), i % 4 == 0),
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
    plate: plate,
    plateScale: plateScale,
    rose: rose,
    roseR: roseR,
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

/// Splits a letter's box into a few convex cells with straight cuts. Done once per distinct word.
List<List<Offset>> _cut(Rect box, double fs, bool lowPower, FxRandom rng) {
  if (box.width <= 0.5 || box.height <= 0.5) return [];
  final area = box.width * box.height;
  final wanted = (area / (fs * fs * 0.085)).round();
  final target = lowPower ? math.min(3, math.max(2, wanted)) : math.max(2, math.min(6, wanted));
  const pad = 2.0;
  final cells = <List<Offset>>[
    [
      Offset(box.left - pad, box.top - pad),
      Offset(box.right + pad, box.top - pad),
      Offset(box.right + pad, box.bottom + pad),
      Offset(box.left - pad, box.bottom + pad),
    ],
  ];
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
    final a = (cb.height > cb.width ? 0.0 : math.pi / 2) + rng.range(-0.62, 0.62);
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

// MARK: - The nave (baked once)

ui.Image? _makePlate(double W, double H, double top, Offset rose, double roseR, _GlassPalette pal, double unit,
    int seed, double scale) {
  if (W <= 1 || H <= 1) return null;
  final recorder = ui.PictureRecorder();
  final cg = Canvas(recorder);
  cg.scale(scale);
  final h = H - top;
  final u = math.max(unit, 0.3);
  final rng = FxRandom(seed, 0xCA7ED);
  final full = Rect.fromLTWH(0, 0, W, H);

  Paint grad(Offset a, Offset b, List<Color> colors, [List<double>? stops]) =>
      Paint()..shader = ui.Gradient.linear(a, b, colors, stops);
  Paint stroke(Color c, double w) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..color = c;

  // Stone.
  cg.drawRect(full, grad(Offset.zero, Offset(0, H), [pal.stoneTop, pal.stoneMid, pal.stoneBottom], [0, 0.55, 1]));
  // Faint ashlar courses.
  final course = math.max(16.0, 44 * u);
  final ashlar = Path();
  var yy = top + course * 0.5;
  var ci = 0;
  while (yy < H) {
    ashlar
      ..moveTo(0, yy)
      ..lineTo(W, yy);
    var xx = ci.isEven ? 0.0 : course * 1.1;
    while (xx < W) {
      ashlar
        ..moveTo(xx, yy)
        ..lineTo(xx, yy + course);
      xx += course * 2.2;
    }
    yy += course;
    ci++;
  }
  cg.drawPath(ashlar, stroke(fxAlpha(pal.stoneLine, 0.05), math.max(0.6, 1.0 * u)));

  Path archPath(double x0, double x1, double yTop, double yBottom) {
    final w = x1 - x0, xm = (x0 + x1) / 2;
    final spring = yTop + w * 0.95;
    return Path()
      ..moveTo(x0, yBottom)
      ..lineTo(x0, spring)
      ..cubicTo(x0, spring - w * 0.55, xm - w * 0.20, yTop + w * 0.20, xm, yTop)
      ..cubicTo(xm + w * 0.20, yTop + w * 0.20, x1, spring - w * 0.55, x1, spring)
      ..lineTo(x1, yBottom)
      ..close();
  }

  // Lancet windows: quarry glazing with jewel medallions, dim, glowing faintly.
  void lancet(double xc, double w, double yTop, double yBottom, double dim) {
    final x0 = xc - w / 2, x1 = xc + w / 2;
    final arch = archPath(x0, x1, yTop, yBottom);
    cg.drawPath(
      arch,
      Paint()
        ..color = fxAlpha(fxMix(pal.gold, pal.jewels[0], 0.55), 0.26 * dim)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.45),
    );
    cg.drawPath(arch, Paint()..color = pal.stoneTop);

    cg.save();
    cg.clipPath(arch);
    cg.drawRect(
      Rect.fromLTRB(x0, yTop, x1, yBottom),
      grad(Offset(0, yTop), Offset(0, yBottom), [pal.shade(0, 0.62 * dim), pal.shade(0, 0.42 * dim), pal.shade(4, 0.30 * dim)],
          [0, 0.5, 1]),
    );
    // Medallions down the middle.
    final mr = w * 0.30;
    var my = yTop + w * 0.95;
    var mi = 0;
    const order = [1, 2, 3, 1, 4, 2];
    while (my < yBottom - mr) {
      final j = order[mi % 6];
      final rect = Rect.fromLTWH(xc - mr, my - mr, mr * 2, mr * 2);
      cg.drawOval(rect, Paint()..color = pal.shade(j, (0.42 + 0.08 * rng.unit()) * dim));
      cg.drawOval(rect.deflate(mr * 0.42), Paint()..color = pal.shade(2, 0.46 * dim));
      my += mr * 2.9;
      mi++;
    }
    // Diamond quarries.
    final quarries = Path();
    final step = w * 0.26;
    var d = -h;
    while (d < h * 2) {
      quarries
        ..moveTo(x0, yTop + d)
        ..lineTo(x1, yTop + d + w * 0.9)
        ..moveTo(x1, yTop + d)
        ..lineTo(x0, yTop + d + w * 0.9);
      d += step;
    }
    cg.drawPath(quarries, stroke(fxAlpha(pal.lead, 0.85), math.max(0.6, w * 0.016)));
    // Medallion leads.
    my = yTop + w * 0.95;
    final mlead = stroke(fxAlpha(pal.lead, 0.85), math.max(0.8, w * 0.026));
    while (my < yBottom - mr) {
      final rect = Rect.fromLTWH(xc - mr, my - mr, mr * 2, mr * 2);
      cg.drawOval(rect, mlead);
      cg.drawOval(rect.deflate(mr * 0.42), mlead);
      my += mr * 2.9;
    }
    // Iron saddle bars.
    final bars = Path();
    var by = yTop + w * 1.2;
    while (by < yBottom) {
      bars
        ..moveTo(x0, by)
        ..lineTo(x1, by);
      by += w * 1.15;
    }
    cg.drawPath(bars, stroke(pal.lead, math.max(1, w * 0.035)));
    // Daylight is brighter towards the top of the opening.
    cg.drawRect(
      Rect.fromLTRB(x0, yTop, x1, yBottom),
      grad(Offset(0, yTop), Offset(0, yTop + (yBottom - yTop) * 0.6), [fxAlpha(pal.white, 0.16 * dim), fxAlpha(pal.white, 0)])
        ..blendMode = BlendMode.plus,
    );
    cg.restore();
    // Stone frame and mullion.
    cg.drawPath(arch, stroke(fxMix(pal.stoneMid, pal.stoneLine, 0.25), math.max(2, w * 0.10)));
    cg.drawPath(arch, stroke(fxAlpha(pal.stoneLine, 0.22), math.max(0.6, w * 0.014)));
  }

  // Light falling from the side windows onto the floor.
  for (final side in const [-1.0, 1.0]) {
    final xc = W * 0.5 + side * W * 0.43;
    final beam = Path()
      ..moveTo(xc - W * 0.035, top + h * 0.18)
      ..lineTo(xc + W * 0.035, top + h * 0.26)
      ..lineTo(xc - side * W * 0.22, H)
      ..lineTo(xc - side * W * 0.36, H)
      ..close();
    cg.drawPath(
      beam,
      grad(Offset(xc, top + h * 0.2), Offset(xc - side * W * 0.3, H),
          [fxAlpha(fxMix(pal.gold, pal.jewels[0], 0.35), 0.075), fxAlpha(pal.gold, 0.02), fxAlpha(pal.gold, 0)], [0, 0.6, 1])
        ..blendMode = BlendMode.plus,
    );
  }

  // Windows: tall outer lancets, smaller ones further back.
  final outerW = math.min(W * 0.07, h * 0.16);
  lancet(W * 0.068, outerW, top + h * 0.10, top + h * 0.82, 0.36);
  lancet(W * 0.932, outerW, top + h * 0.10, top + h * 0.82, 0.36);
  final innerW = outerW * 0.70;
  lancet(W * 0.185, innerW, top + h * 0.24, top + h * 0.74, 0.24);
  lancet(W * 0.815, innerW, top + h * 0.24, top + h * 0.74, 0.24);

  // Rose window.
  final R = roseR;
  final c = rose;
  cg.drawCircle(
    c,
    R * 1.04,
    Paint()
      ..color = fxAlpha(pal.gold, 0.20)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, R * 0.45),
  );
  cg.drawCircle(c, R * 1.04, Paint()..color = pal.stoneTop);
  cg.drawCircle(c, R * 0.97, Paint()..color = pal.shade(0, 0.18));
  const petals = 12;
  final petalLeads = Path();
  for (var i = 0; i < petals; i++) {
    final a = i / petals * 2 * math.pi - math.pi / 2;
    final dir = Offset(math.cos(a), math.sin(a)), perp = Offset(-math.sin(a), math.cos(a));
    final r0 = R * 0.26, r1 = R * 0.74, hw = R * 0.115;
    final pa = c + dir * r0, pb = c + dir * r1;
    final m = (pa + pb) / 2;
    final petal = Path()
      ..moveTo(pa.dx, pa.dy)
      ..quadraticBezierTo(m.dx + perp.dx * hw * 2, m.dy + perp.dy * hw * 2, pb.dx, pb.dy)
      ..quadraticBezierTo(m.dx - perp.dx * hw * 2, m.dy - perp.dy * hw * 2, pa.dx, pa.dy)
      ..close();
    cg.drawPath(petal, Paint()..color = pal.shade(i.isEven ? 1 : 0, 0.23));
    petalLeads.addPath(petal, Offset.zero);
    // Little roundels between the petals.
    final b2 = a + math.pi / petals;
    final rc = Offset(c.dx + math.cos(b2) * R * 0.85, c.dy + math.sin(b2) * R * 0.85);
    final rr = R * 0.075;
    cg.drawCircle(rc, rr, Paint()..color = pal.shade(i % 3 == 0 ? 3 : 4, 0.22));
    petalLeads.addOval(Rect.fromCircle(center: rc, radius: rr));
  }
  cg.drawCircle(c, R * 0.20, Paint()..color = pal.shade(2, 0.30));
  // Leads.
  for (var i = 0; i < petals; i++) {
    final a = i / petals * 2 * math.pi - math.pi / 2 + math.pi / petals;
    petalLeads
      ..moveTo(c.dx + math.cos(a) * R * 0.22, c.dy + math.sin(a) * R * 0.22)
      ..lineTo(c.dx + math.cos(a) * R * 0.76, c.dy + math.sin(a) * R * 0.76);
  }
  cg.drawPath(petalLeads, stroke(pal.lead, math.max(0.8, R * 0.018)));
  // Stone tracery rings.
  for (final (r, wdt) in const [(0.21, 0.035), (0.77, 0.04), (0.95, 0.05), (1.02, 0.07)]) {
    cg.drawCircle(c, R * r, stroke(fxMix(pal.stoneMid, pal.stoneLine, 0.25), math.max(1, R * wdt)));
  }
  // Light through the rose, brightest at the hub.
  cg.drawCircle(
    c,
    R,
    Paint()
      ..blendMode = BlendMode.plus
      ..shader = ui.Gradient.radial(
          c, R, [fxAlpha(fxMix(pal.white, pal.gold, 0.4), 0.13), fxAlpha(pal.gold, 0.03), fxAlpha(pal.gold, 0)], [0, 0.55, 1]),
  );

  // Floor: coloured light pools from the windows.
  const pools = [1, 0, 2, 3, 4, 1];
  for (var i = 0; i < 6; i++) {
    final side = i.isEven ? -1.0 : 1.0;
    final px = W * 0.5 + side * W * (0.16 + 0.07 * (i ~/ 2)) + rng.range(-0.02, 0.02) * W;
    final py = top + h * (0.93 + 0.03 * rng.unit());
    final pr = W * 0.06;
    final j = pools[i];
    cg.save();
    cg.translate(px, py);
    cg.scale(1, 0.28);
    cg.drawCircle(
      Offset.zero,
      pr,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(Offset.zero, pr, [fxAlpha(pal.jewels[j], 0.08), fxAlpha(pal.jewels[j], 0)]),
    );
    cg.restore();
  }

  // Vignette.
  final vc = Offset(W * 0.5, top + h * 0.5);
  cg.drawRect(
    full,
    Paint()
      ..shader = ui.Gradient.radial(
          vc, math.max(W, H) * 0.72, const [Color(0x00000000), Color(0x2E000000), Color(0x8C000000)], [0, 0.6, 1]),
  );

  final picture = recorder.endRecording();
  try {
    return picture.toImageSync((W * scale).ceil(), (H * scale).ceil());
  } catch (_) {
    return null;
  } finally {
    picture.dispose();
  }
}

// MARK: - Painting

class _GlassPainter extends CustomPainter {
  _GlassPainter(this.p, this.t, this.reduce, this.lowPower, this.shown);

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

  @override
  void paint(Canvas canvas, Size size) {
    shown.t = t;
    final W = p.width, H = p.height;
    final plate = p.plate;
    if (plate != null) {
      canvas.drawImageRect(
        plate,
        Rect.fromLTWH(0, 0, plate.width.toDouble(), plate.height.toDouble()),
        Rect.fromLTWH(0, 0, plate.width / p.plateScale, plate.height / p.plateScale),
        Paint()..filterQuality = FilterQuality.medium,
      );
    } else {
      canvas.drawRect(Rect.fromLTWH(0, 0, W, H), Paint()..color = pal.stoneBottom);
    }

    // Lines on stage, oldest first.
    final onStage = <_GlassLine>[];
    final current = fxLastIndex(p.enters, t);
    if (current >= 0) {
      for (var i = math.max(0, current - 2); i <= current; i++) {
        if (t < p.lines[i].gone) onStage.add(p.lines[i]);
      }
    }

    // Song energy from recent word onsets lifts the window light.
    var energy = 0.0;
    for (final l in onStage) {
      for (final w in l.words) {
        if (w.start <= t && t - w.start < 2.5) {
          final age = t - w.start;
          energy += fxSmoothstep(0, 0.06, age) * math.exp(-age / 0.55);
        }
      }
    }
    energy = math.min(energy, 1.2);

    _drawLightAndDust(canvas, energy);
    for (final line in onStage) {
      _drawLine(canvas, line);
    }
  }

  void _drawLightAndDust(Canvas canvas, double energy) {
    final W = p.width, H = p.height;
    final c = p.rose, R = p.roseR;
    // The rose breathes with the singing.
    final glowR = R * 1.7;
    canvas.drawCircle(
      c,
      glowR,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(c, glowR, [
          fxAlpha(fxMix(pal.gold, pal.white, 0.3), 0.04 + 0.08 * energy),
          fxAlpha(fxMix(pal.gold, pal.white, 0.3), 0.04 + 0.08 * energy),
          fxAlpha(pal.gold, 0.025 + 0.03 * energy),
          const Color(0x00000000),
        ], [
          0,
          0.2 / 1.7,
          (0.2 / 1.7 + 1) / 2,
          1,
        ]),
    );
    // A soft god-ray from the rose down through the lyrics.
    final sway = reduce ? 0.0 : math.sin(t * 0.11) * W * 0.018;
    final pulse = reduce ? 0.0 : 0.012 * math.sin(t * 0.7);
    final ray = Path()
      ..moveTo(c.dx - R * 0.55, c.dy + R * 0.35)
      ..lineTo(c.dx + R * 0.55, c.dy + R * 0.35)
      ..lineTo(W * 0.5 + sway + W * 0.25, H)
      ..lineTo(W * 0.5 + sway - W * 0.25, H)
      ..close();
    canvas.drawPath(
      ray,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.linear(Offset(c.dx, c.dy + R * 0.35), Offset(W * 0.5 + sway, H), [
          fxAlpha(fxMix(pal.gold, pal.white, 0.3), 0.075 + pulse + 0.03 * energy),
          fxAlpha(pal.gold, 0.03 + 0.012 * energy),
          const Color(0x00000000),
        ], [
          0,
          0.5,
          1,
        ]),
    );
    if (lowPower) return;
    // Dust drifting in the beam.
    final dim = Path(), bright = Path();
    final top = c.dy + R * 0.6;
    for (final m in p.motes) {
      final fall = reduce ? 0.0 : t * m.speed * 0.04;
      var v = (m.v + fall) % 1.0;
      if (v < 0) v += 1;
      final y = top + (H - top) * v;
      final spread = R * 0.55 + (W * 0.25 - R * 0.55) * v;
      final x = W * 0.5 + sway * v + m.u * spread * 1.7 + (reduce ? 0 : math.sin(t * m.speed * 2.1 + m.phase) * 14 * p.unit);
      final tw = reduce ? 0.6 : 0.5 + 0.5 * math.sin(t * (0.9 + m.speed * 3) + m.phase * 2);
      final r = m.size * (0.7 + 0.5 * tw);
      final rect = Rect.fromCircle(center: Offset(x, y), radius: r);
      if (m.bright || tw > 0.8) {
        bright.addOval(rect);
      } else {
        dim.addOval(rect);
      }
    }
    canvas.drawPath(dim, Paint()
      ..blendMode = BlendMode.plus
      ..color = fxAlpha(fxMix(pal.gold, pal.white, 0.5), 0.18 + 0.10 * energy));
    canvas.drawPath(bright, Paint()
      ..blendMode = BlendMode.plus
      ..color = fxAlpha(pal.white, 0.42 + 0.15 * energy));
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
  void _masked(Canvas canvas, _GlassLine l, _GlassRow row, Rect bounds, void Function() content, {BlendMode blend = BlendMode.srcOver}) {
    canvas.saveLayer(bounds, Paint()..blendMode = blend);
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

  void _glaze(Canvas canvas, _GlassRow row, double alpha) {
    final y = row.y;
    canvas.drawRect(
      _rowBounds(row),
      Paint()
        ..shader = ui.Gradient.linear(Offset(0, y - fs * 0.48), Offset(0, y + fs * 0.42), [
          fxAlpha(pal.white, 0.13 * alpha),
          fxAlpha(pal.white, 0.04 * alpha),
          const Color(0x00000000),
          Color.fromRGBO(0, 0, 0, 0.14 * alpha),
        ], [
          0,
          0.30,
          0.48,
          1,
        ]),
    );
    if (row.streakColors.isNotEmpty) {
      canvas.drawRect(
        _rowBounds(row),
        Paint()
          ..shader = ui.Gradient.linear(Offset(row.minX - fs * 0.3, row.y - fs * 0.5), Offset(row.maxX + fs * 0.3, row.y + fs * 0.5),
              row.streakColors, row.streakStops),
      );
    }
  }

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

  /// Glass of one row: dark lead behind, each jewel's cells clipped over the letters, glaze,
  /// streaks, lead around the letters and the light sweep. [landed] filters shards (building),
  /// [inset] gives a shard's cell (narrower gaps while the lead is still being traced).
  void _drawRow(Canvas canvas, _GlassLine l, _GlassRow row, List<double> bright,
      {required double alpha, bool Function(_Shard s)? landed, Path Function(_Shard s)? inset, List<double>? trace}) {
    final shards = [
      for (final s in l.shards)
        if (s.letter >= row.first && s.letter < row.last && (landed == null || landed(s))) s,
    ];
    if (shards.isEmpty) return;
    final all = Path();
    for (final s in shards) {
      all.addPath(s.path, Offset.zero);
    }
    final halfLead = math.max(0.9, fs * 0.038) / 2;
    canvas.save();
    if (landed != null) canvas.clipPath(all);
    // Lead behind the glass, showing in the gaps between cells.
    final drawn = <int>{};
    for (final s in shards) {
      if (drawn.add(s.letter)) {
        final lt = l.letters[s.letter];
        _text(canvas, lt.text, lt.left, lt.y, fxAlpha(pal.lead, alpha), stroke: halfLead * 2);
        _text(canvas, lt.text, lt.left, lt.y, fxAlpha(pal.lead, alpha));
      }
    }
    // Glass, one clip per jewel.
    for (var j = 0; j < pal.jewels.length; j++) {
      final clip = Path();
      final letters = <int>{};
      for (final s in shards) {
        if (s.jewel != j) continue;
        clip.addPath(inset == null ? s.inset : inset(s), Offset.zero);
        letters.add(s.letter);
      }
      if (letters.isEmpty) continue;
      canvas.save();
      canvas.clipPath(clip);
      for (final i in letters) {
        final lt = l.letters[i];
        _text(canvas, lt.text, lt.left, lt.y, fxAlpha(pal.shade(j, bright[i]), alpha));
      }
      canvas.restore();
    }
    // Glaze and hand-blown streaks.
    _masked(canvas, l, row, _rowBounds(row), () => _glaze(canvas, row, alpha));
    // Lead came around every letter (traced on while building).
    for (final i in drawn) {
      final lt = l.letters[i];
      final f = trace == null ? 1.0 : trace[i];
      if (f <= 0) continue;
      canvas.save();
      if (f < 1) canvas.clipPath(_sector(lt.box, f));
      _text(canvas, lt.text, lt.left, lt.y, fxAlpha(pal.lead, alpha), stroke: halfLead * 2);
      _text(canvas, lt.text, lt.left, lt.y, fxAlpha(pal.pewter, 0.20 * alpha), stroke: math.max(0.4, fs * 0.008));
      canvas.restore();
    }
    canvas.restore();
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

    // Light spilling around the word being sung.
    for (final w in l.words) {
      if (t < w.start - 0.05 || t >= w.end + 0.5) continue;
      final active = fxSmoothstep(w.start - 0.05, w.start + 0.08, t) * (1 - fxSmoothstep(w.end, w.end + 0.5, t));
      fxEllipseGlow(canvas, Offset((w.x0 + w.x1) / 2, w.y), (w.x1 - w.x0) * 0.5 + fs * 0.9, fs * 0.95,
          [fxAlpha(fxMix(pal.highlight, pal.gold, 0.4), 0.16 * active), const Color(0x00000000)], blend: BlendMode.plus);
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
    final halfLead = math.max(0.9, fs * 0.038) / 2;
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
      _text(canvas, lt.text, lt.left, lt.y, fxAlpha(pal.lead, alpha));
      canvas.save();
      canvas.clipPath(s.inset);
      _text(canvas, lt.text, lt.left, lt.y, fxAlpha(pal.shade(s.jewel, b), alpha));
      canvas.restore();
      _text(canvas, lt.text, lt.left, lt.y, fxAlpha(pal.lead, alpha), stroke: leadW);
      if (glint) _text(canvas, lt.text, lt.left, lt.y, fxAlpha(pal.white, 0.75 * alpha), blend: BlendMode.plus);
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
