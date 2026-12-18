import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'effect_stage.dart';
import 'glyph_fx.dart';

/// Cereal: looking down into a big bowl of milk on a gingham tablecloth. Every word pops up out of
/// the milk letter by letter as puffy toasted cereal (a splash crown, flying droplets and a ring
/// ripple where each letter breaches, the milk running off it as it springs into place). Words
/// that are still to come wait under the surface as faint shapes. While a word is sung the karaoke
/// edge frosts each letter with an album-coloured glaze and makes it hop. At the end of the line a
/// spoon dips in, sweeps along the line in reading order scooping the letters up, and lifts out of
/// frame dripping milk, while loops, flakes and puffs drift around the rim.
///
/// Flutter twin of the macOS `CerealStyle`. The bowl, the milk and every cereal piece (each letter
/// toasted, frosted and its milk shadow) are baked once into images; a frame draws one plate, a
/// few dozen sprites and a handful of batched paths. Everything is closed-form in song time.
class CerealStage extends StatelessWidget {
  const CerealStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) {
    final p = _cerealPrepared(args);
    return SizedBox(
      width: args.canvas.width,
      height: args.canvas.height,
      child: RepaintBoundary(
        child: CustomPaint(
          size: args.canvas,
          painter: _CerealPainter(p, args.time, args.settings.reduceMotion, args.preview),
        ),
      ),
    );
  }
}

// MARK: - Model

/// One baked cereal letter: a toasted sprite, a frosted sprite and the shadow / milk collar it
/// leaves on the surface. Rects are centred on the letter's ink box centre.
class _Sprite {
  const _Sprite({
    required this.text,
    required this.plain,
    required this.frosted,
    required this.surface,
    required this.rect,
    required this.surfaceRect,
    required this.textAt,
    required this.box,
  });

  final String text;
  final ui.Image? plain, frosted, surface;
  final Rect rect, surfaceRect;
  final Offset textAt; // where the letter's text origin sits relative to the box centre
  final Rect box;
}

/// A baked floating piece (loop, flake or puff), centred on 0.
class _Art {
  const _Art(this.image, this.rect);
  final ui.Image? image;
  final Rect rect;
}

class _Glyph {
  _Glyph({
    required this.sprite,
    required this.cx,
    required this.cy,
    required this.x0,
    required this.breach,
    required this.lit,
    required this.phase,
    required this.word,
    required this.order,
    required this.width,
    required this.height,
  });

  final int sprite;
  final double cx, cy; // box centre relative to the lyric block centre
  final double x0; // left edge relative to the word's left edge (karaoke)
  final double breach; // the letter breaks the surface
  final double lit; // the karaoke edge reaches it (hop)
  double capture = 0; // the spoon scoops it
  Offset pile = Offset.zero; // its spot in the spoon, in bowl radii
  double pileRot = 0;
  final double phase;
  final int word, order;
  final double width, height;
}

class _Word {
  const _Word(this.start, this.end, this.width, this.left, this.cy);
  final double start, end, width, left, cy;
}

class _Line {
  const _Line({
    required this.words,
    required this.glyphs,
    required this.enter,
    required this.plunge,
    required this.sweepStart,
    required this.sweepEnd,
    required this.liftEnd,
    required this.done,
    required this.sx0,
    required this.sx1,
    required this.tilt,
    required this.pileScale,
  });

  final List<_Word> words;
  final List<_Glyph> glyphs;
  final double enter, plunge, sweepStart, sweepEnd, liftEnd, done;
  final double sx0, sx1; // spoon bowl centre at the start / end of the sweep (from centre x)
  final double tilt, pileScale;
}

class _Floater {
  const _Floater(this.art, this.x, this.y, this.scale, this.size, this.wobble, this.phase);
  final int art;
  final double x, y, scale, size, wobble, phase;
}

class _Geometry {
  const _Geometry(this.cx, this.cy, this.rim, this.wall, this.belly, this.milk, this.lip, this.persp);
  final double cx, cy;
  final Rect rim, wall, belly, milk;
  final double lip, persp;
}

class _Spoon {
  const _Spoon(this.bowl, this.handle, this.silhouette, this.pool, this.rim, this.shine, this.bx, this.by, this.handleWidth,
      this.angle, this.extX, this.extY);
  final Path bowl, handle, silhouette, pool, rim, shine;
  final double bx, by, handleWidth;
  final double angle; // puts the handle toward the lower right
  final double extX, extY; // half extents of the rotated bowl
}

class _CerealPalette {
  _CerealPalette.of(EffectStageArgs a) {
    final h = fxOpaque(fxFromRgba(a.colors.highlight));
    final text = fxOpaque(fxFromRgba(a.colors.text));
    final second = fxOpaque(fxFromRgba(a.colors.secondary));
    final album = a.albumBackground;
    final mx = fxMax3(h);
    final sat = fxSaturation(h);
    const white = Color(0xFFFFFFFF);
    // Frosting carries the highlight; a grey highlight gets a strawberry glaze instead.
    final candy = sat < 0.14 ? fxMix(fxRgb(1.0, 0.50, 0.66), h, 0.22) : fxSaturated(h, 0.62, math.max(mx, 0.94));
    milk = fxMix(fxRgb(0.95, 0.94, 0.912), text, 0.03);
    glaze = candy;
    sugar = fxMix(white, text, 0.12);
    final Color bowlBase;
    if (album != null) {
      bowlBase = fxMix(fxSaturated(fxOpaque(fxFromRgba(album.light)), 0.34, 0.86), fxRgb(0.42, 0.60, 0.92), 0.25);
    } else {
      bowlBase = fxRgb(0.42, 0.60, 0.92);
    }
    bowl = bowlBase;
    bowlLight = fxMix(bowlBase, white, 0.45);
    bowlDeep = fxMix(bowlBase, fxRgb(0.04, 0.05, 0.14), 0.48);
    wall = fxMix(bowlBase, white, 0.70);
    stripe = fxMix(candy, white, 0.08);
    final shadow = album != null ? fxFromRgba(album.shadow) : fxRgb(0.17, 0.07, 0.07);
    clothBase = fxOpaque(fxMix(shadow, fxRgb(0.13, 0.06, 0.06), 0.35));
    clothCheck = fxOpaque(fxMix(album != null ? fxFromRgba(album.light) : fxRgb(0.98, 0.45, 0.40), candy, 0.18));
    steel = fxMix(fxRgb(0.70, 0.73, 0.79), bowlBase, 0.06);
    final alt = fxSaturated(second, 0.45, 0.95);
    final altSat = fxMax3(second) - fxMin3(second);
    ringGlazes = [
      candy,
      altSat > 0.12 ? alt : fxSaturated(fxHueShifted(candy, 0.10), 0.55, 0.95),
      fxSaturated(fxHueShifted(candy, -0.13), 0.55, 0.95),
    ];
  }

  late final Color milk, glaze, sugar;
  final Color milkLight = fxRgb(0.995, 0.99, 0.975);
  final Color milkShade = fxRgb(0.79, 0.82, 0.875);
  final Color milkDeep = fxRgb(0.48, 0.54, 0.67);
  final Color toastLight = fxRgb(0.98, 0.76, 0.44);
  final Color toast = fxRgb(0.87, 0.55, 0.21);
  final Color toastDeep = fxRgb(0.66, 0.36, 0.10);
  final Color crust = fxRgb(0.44, 0.21, 0.06);
  final Color ink = fxRgb(0.27, 0.12, 0.03);
  late final Color hint = fxMix(fxRgb(0.74, 0.58, 0.40), milkShade, 0.25);
  late final Color bowlLight, bowl, bowlDeep, wall, stripe, clothBase, clothCheck;
  final Color steelLight = fxRgb(0.97, 0.98, 1.0);
  late final Color steel;
  final Color steelDark = fxRgb(0.34, 0.37, 0.44);
  late final List<Color> ringGlazes;
}

class _CerealPrepared {
  const _CerealPrepared({
    required this.lines,
    required this.enters,
    required this.sprites,
    required this.arts,
    required this.floaters,
    required this.plate,
    required this.plateScale,
    required this.palette,
    required this.geo,
    required this.spoon,
    required this.font,
    required this.baseline,
    required this.W,
    required this.H,
    required this.fontSize,
    required this.unit,
    required this.exitDistance,
  });

  final List<_Line> lines;
  final List<double> enters;
  final List<_Sprite> sprites;
  final List<_Art> arts;
  final List<_Floater> floaters;
  final ui.Image? plate;
  final double plateScale;
  final _CerealPalette palette;
  final _Geometry geo;
  final _Spoon spoon;
  final GlyphFont font;
  final double baseline, W, H, fontSize, unit, exitDistance;
}

const double _lead = 0.62; // a word starts to breach this long before it is sung
const double _plungeTime = 0.30;
const double _liftTime = 0.62;
const double _captureTime = 0.26;
const double _handleDir = 0.64; // the spoon handle points this far below the horizontal, to the right

/// A line's schedule, for tests: (enter, sweep start, sweep end, done, captures in reading order).
@visibleForTesting
List<({double enter, double sweepStart, double sweepEnd, double done, List<double> captures})> debugCerealSchedule(
    EffectStageArgs args) {
  final p = _cerealPrepared(args);
  return [
    for (final l in p.lines)
      (
        enter: l.enter,
        sweepStart: l.sweepStart,
        sweepEnd: l.sweepEnd,
        done: l.done,
        captures: [for (final g in l.glyphs) g.capture],
      ),
  ];
}

// MARK: - Prepare

final Map<String, _CerealPrepared> _cerealCache = <String, _CerealPrepared>{};

_CerealPrepared _cerealPrepared(EffectStageArgs a) {
  final c = a.colors, bg = a.albumBackground;
  final key = '${identityHashCode(a.lyrics)}|${a.lyrics.lines.length}|${a.canvas.width.toStringAsFixed(1)}x'
      '${a.canvas.height.toStringAsFixed(1)}|${a.settings.textScale.toStringAsFixed(3)}|${a.preview}|'
      '${a.settings.reduceMotion}|${c.text.argb}|${c.highlight.argb}|${c.secondary.argb}|${bg?.shadow.argb}|'
      '${bg?.surface.argb}|${bg?.light.argb}';
  final hit = _cerealCache[key];
  if (hit != null) return hit;
  final built = _prepareCereal(a);
  if (_cerealCache.length >= 3) _cerealCache.remove(_cerealCache.keys.first);
  _cerealCache[key] = built;
  return built;
}

_CerealPrepared _prepareCereal(EffectStageArgs args) {
  final W = math.max(args.canvas.width, 1.0), H = math.max(args.canvas.height, 1.0);
  const top = 0.0;
  final availH = math.max(H - top, 1.0);
  final full = !args.preview;
  final lowPower = args.preview;
  final rm = args.settings.reduceMotion;
  final pal = _CerealPalette.of(args);
  final seed = fxSongSeed(args.lyrics);

  final base = args.preview ? math.min(W * 0.09, H * 0.17) : math.min(W * 0.075, H * 0.15);
  final fs = (base * (args.preview ? 1.0 : args.settings.textScale)).clamp(11.0, 96.0).toDouble();
  final font = GlyphFont(size: fs, family: 'SF Pro Rounded', weight: FontWeight.w800);
  final layout = buildGlyphLayout(args.lyrics, font, maxRow: W * 0.74, lineSpacing: 1.22);
  final u = fs / 76;

  // Bowl, seen from above at a slight angle: the far inner wall shows above the milk. (On a tall
  // phone the rim is kept wider than tall so the bowl still reads as seen from above.)
  final cx = W / 2, cy = top + availH * 0.5;
  final rimRy = math.min(availH * (full ? 0.545 : 0.565), W * 0.497 * 0.86);
  final rim = Rect.fromLTWH(cx - W * 0.497, cy - rimRy, W * 0.994, rimRy * 2);
  final lip = math.max(4.0, 22 * u);
  final wall = rim.deflate(lip);
  final milkRx = wall.width / 2 - 9 * u;
  final milkRy = wall.height / 2 - math.min(availH * 0.045, rimRy * 0.08);
  final milkCy = cy + math.min(availH * 0.030, rimRy * 0.055);
  final milk = Rect.fromLTWH(cx - milkRx, milkCy - milkRy, milkRx * 2, milkRy * 2);
  final belly = Rect.fromLTRB(rim.left + W * 0.010, rim.top, rim.right - W * 0.010, rim.bottom)
      .shift(Offset(0, math.min(availH * 0.075, rimRy * 0.14)));
  final geo = _Geometry(cx, cy, rim, wall, belly, milk, lip, (milkRy / milkRx).clamp(0.42, 0.78).toDouble());

  // Spoon: bowl radii follow the type so a whole line fits in one scoop.
  final bx = 1.85 * fs, by = 1.25 * fs;
  const angle = _handleDir - math.pi;
  final extX = math.sqrt(math.pow(bx * math.cos(angle), 2) + math.pow(by * math.sin(angle), 2));
  final extY = math.sqrt(math.pow(bx * math.sin(angle), 2) + math.pow(by * math.cos(angle), 2));
  final spoon = _spoonShape(bx, by, angle, extX, extY);

  final baseline = layout.baseline;
  final bakeScale = math.min(3.0, 460.0 / math.max(fs * 1.5, 1));
  final sprites = <_Sprite>[];
  final spriteKey = <String, int>{};
  int? sprite(GlyphLetter l) {
    final key = l.text;
    final hit = spriteKey[key];
    if (hit != null) return hit >= 0 ? hit : null;
    if (!l.visible) {
      spriteKey[key] = -1;
      return null;
    }
    sprites.add(_bakeLetter(l, font, baseline, fs, bakeScale, pal, seed + fxStableHash(key)));
    spriteKey[key] = sprites.length - 1;
    return sprites.length - 1;
  }

  final lines = <_Line>[];
  for (var li = 0; li < layout.lines.length; li++) {
    final line = layout.lines[li];
    final words = <_Word>[];
    final glyphs = <_Glyph>[];
    for (final w in line.words) {
      final rowY = layout.rowY(line, w.row, 0);
      final local = <(int, double, double, double)>[]; // sprite, x, y, x0
      for (final l in w.shape.letters) {
        final si = sprite(l);
        if (si == null) continue;
        local.add((si, l.box.center.dx, l.box.center.dy, l.box.left));
      }
      final n = local.length;
      final stagger = n > 1 ? math.min(0.05, 0.34 / (n - 1)) : 0.0;
      final dur = math.max(w.end - w.start, 0.1);
      final feather = 0.1 * fs;
      for (var k = 0; k < n; k++) {
        final (si, x, y, x0) = local[k];
        final edge = (x0 + feather) / (w.width + 2 * feather);
        final rng = FxRandom(seed, li * 977 + glyphs.length * 31 + 7);
        final b = sprites[si].box;
        glyphs.add(_Glyph(
          sprite: si,
          cx: w.x + x,
          cy: rowY + y,
          x0: x0,
          breach: w.start - _lead + k * stagger,
          lit: w.start + edge * dur,
          phase: rng.range(0, 6.283),
          word: words.length,
          order: k,
          width: b.width,
          height: b.height,
        ));
      }
      words.add(_Word(w.start, w.end, w.width, w.x, rowY));
    }
    if (glyphs.isEmpty) continue;

    // Exit: the spoon sweeps the line in reading order once it has been sung, finishing before
    // the next line takes over (or a couple of seconds after the last word in a long gap).
    final firstBreach = glyphs.map((g) => g.breach).reduce(math.min);
    final lastBreach = glyphs.map((g) => g.breach).reduce(math.max);
    final lastEnd = line.lastWordEnd;
    final left = glyphs.map((g) => g.cx - g.width / 2).reduce(math.min);
    final right = glyphs.map((g) => g.cx + g.width / 2).reduce(math.max);
    double sweepEnd;
    if (li + 1 < layout.lines.length) {
      final next = layout.lines[li + 1];
      final nextStart = math.min(next.start, next.words.isEmpty ? next.start : next.words.first.start);
      sweepEnd = math.min(math.max(lastEnd + 0.15, math.min(nextStart - 0.95, lastEnd + 2.6)), nextStart - 0.05);
    } else {
      sweepEnd = lastEnd + 1.5;
    }
    sweepEnd = math.max(sweepEnd, lastBreach + 0.75);
    final sweepDur = math.min(math.max(0.36 + 0.5 * (right - left) / (0.74 * W), 0.42), 0.88);
    final sweepStart = sweepEnd - sweepDur;
    final sx0 = left - 0.35 * extX, sx1 = right - 0.05 * extX;
    for (final g in glyphs) {
      final f = fxClamp01((g.cx - 0.95 * extX - sx0) / math.max(sx1 - sx0, 1));
      final swept = sweepStart + math.acos(1 - 2 * f) / math.pi * sweepDur;
      // A word still being sung (say on a second row) hops in once it is done.
      g.capture = math.min(math.max(swept, words[g.word].end + 0.04), sweepEnd + 0.12);
    }
    // Pile the letters into the spoon in capture order (a sunflower spiral fills the bowl).
    final order = List<int>.generate(glyphs.length, (i) => i)..sort((a, b) => glyphs[a].capture.compareTo(glyphs[b].capture));
    final n = order.length.toDouble();
    for (var k = 0; k < order.length; k++) {
      final gi = order[k];
      final rng = FxRandom(seed, li * 4099 + gi * 13 + 0x5B00);
      final r = math.sqrt((k + 0.5) / n) * 0.62;
      final a = k * 2.39996 + li;
      glyphs[gi].pile = Offset(r * math.cos(a), r * math.sin(a));
      glyphs[gi].pileRot = rng.range(-0.5, 0.5);
    }
    var areaSum = 0.0;
    for (final g in glyphs) {
      areaSum += g.width * g.height;
    }
    final avgArea = areaSum / n;
    final pileArea = math.pi * (0.62 * 0.95 * bx) * (0.62 * 0.9 * by);
    final pileScale = math.min(0.6, math.max(0.26, math.sqrt(pileArea * 0.95 / (n * math.max(avgArea, 1)))));
    final tiltRng = FxRandom(seed, li * 31 + 0x7117);
    final liftEnd = sweepEnd + _liftTime;
    final done = rm ? sweepStart + 0.6 : liftEnd + 0.95;
    lines.add(_Line(
      words: words,
      glyphs: glyphs,
      enter: firstBreach - 0.45,
      plunge: sweepStart - _plungeTime,
      sweepStart: sweepStart,
      sweepEnd: sweepEnd,
      liftEnd: liftEnd,
      done: done,
      sx0: sx0,
      sx1: sx1,
      tilt: tiltRng.range(-0.08, 0.08),
      pileScale: pileScale,
    ));
  }

  // Floating loops, flakes and puffs: clumped here and there (and against the bowl wall, where
  // cereal collects), always clear of the lyric block.
  const artScale = 2.0;
  final arts = <_Art>[];
  final ringR = 34 * u, flakeR = 30 * u, puffR = 18 * u;
  arts.add(_bakeRing(ringR, null, pal, artScale, seed + 1));
  for (var i = 0; i < pal.ringGlazes.length; i++) {
    arts.add(_bakeRing(ringR, pal.ringGlazes[i], pal, artScale, seed + 2 + i));
  }
  for (var i = 0; i < 3; i++) {
    arts.add(_bakeFlake(flakeR, pal, artScale, seed + 10 + i));
  }
  arts.add(_bakePuff(puffR, pal, artScale, seed + 20));
  final sizes = [ringR, ringR, ringR, ringR, flakeR, flakeR, flakeR, puffR];
  const kinds = [0, 4, 1, 7, 5, 0, 2, 6, 7, 3, 4, 0, 7, 1, 5, 2, 6, 7, 0, 3, 4, 7];
  final count = lowPower ? 12 : (full ? 30 : 22);
  var maxRows = 1;
  for (final l in layout.lines) {
    maxRows = math.max(maxRows, l.rows);
  }
  final boxW = (0.74 * W / 2 + 0.5 * fs) / (milk.width / 2);
  final boxH = (maxRows * layout.lineHeight / 2 + 0.55 * fs) / (milk.height / 2);
  final frng = FxRandom(seed, 0xF10A7);
  final floaters = <_Floater>[];
  var attempts = 0;
  while (floaters.length < count && attempts < 4000) {
    attempts++;
    final art = kinds[floaters.length % kinds.length];
    final scale = frng.range(0.82, 1.18);
    final size = sizes[art] * scale;
    Offset pt;
    final seeds = math.max(4, count ~/ 3);
    if (floaters.length < seeds && attempts < 80 * (floaters.length + 1)) {
      // Seed a clump in each sector of the bowl so the pieces spread all the way round.
      final a = (floaters.length + frng.range(-0.3, 0.3)) / seeds * 2 * math.pi + 0.4;
      final r = frng.range(0.55, 0.9) + (attempts % 50) * 0.01;
      pt = Offset(milk.center.dx + math.cos(a) * r * milk.width / 2, milk.center.dy + math.sin(a) * r * milk.height / 2);
    } else if (frng.unit() > 0.15 && floaters.isNotEmpty) {
      final near = floaters[(frng.unit() * floaters.length).floor() % floaters.length];
      final a = frng.range(0, 2 * math.pi), d = (near.size + size) * frng.range(0.95, 1.3);
      pt = Offset(near.x + math.cos(a) * d, near.y + math.sin(a) * d * 0.8);
    } else {
      final a = frng.range(0, 2 * math.pi), r = math.sqrt(frng.range(0.2, 1));
      pt = Offset(milk.center.dx + math.cos(a) * r * milk.width / 2, milk.center.dy + math.sin(a) * r * milk.height / 2);
    }
    final nx = (pt.dx - milk.center.dx) / (milk.width / 2), ny = (pt.dy - milk.center.dy) / (milk.height / 2);
    final th = math.atan2(ny, nx);
    final rho = math.sqrt(math.pow(math.cos(th) * milk.width / 2, 2) + math.pow(math.sin(th) * milk.height / 2, 2));
    if (math.sqrt(nx * nx + ny * ny) >= 1 - (size + 8 * u) / math.max(rho, 1)) continue;
    if (!(nx.abs() > boxW || (ny + (milkCy - cy) / (milk.height / 2)).abs() > boxH)) continue;
    if (pt.dy <= top + size || pt.dy >= H - size * 0.5) continue;
    var clash = false;
    for (final f in floaters) {
      final dx = f.x - pt.dx, dy = (f.y - pt.dy) / 0.85;
      if (math.sqrt(dx * dx + dy * dy) < (f.size + size) * 0.92) {
        clash = true;
        break;
      }
    }
    if (clash) continue;
    floaters.add(_Floater(art, pt.dx, pt.dy, scale, size, frng.range(0.6, 1.2), frng.range(0, 6.283)));
  }

  final plateScale = math.min(2.0, 2400.0 / math.max(W, H));
  final plate = _bakePlate(W, H, plateScale, geo, pal, u, seed);

  return _CerealPrepared(
    lines: lines,
    enters: [for (final l in lines) l.enter],
    sprites: sprites,
    arts: arts,
    floaters: floaters,
    plate: plate,
    plateScale: plateScale,
    palette: pal,
    geo: geo,
    spoon: spoon,
    font: font,
    baseline: baseline,
    W: W,
    H: H,
    fontSize: fs,
    unit: u,
    exitDistance: (availH * 0.5 + 2.4 * by) / math.sin(_handleDir),
  );
}

// MARK: - Spoon shape

_Spoon _spoonShape(double bx, double by, double angle, double extX, double extY) {
  // Bowl: an oval a little broader toward the tip (+x), narrowing into the neck (-x).
  final bowl = Path()
    ..moveTo(bx, 0)
    ..cubicTo(bx, by * 0.58, bx * 0.56, by, 0, by)
    ..cubicTo(-bx * 0.52, by, -bx, by * 0.44, -bx, 0)
    ..cubicTo(-bx, -by * 0.44, -bx * 0.52, -by, 0, -by)
    ..cubicTo(bx * 0.56, -by, bx, -by * 0.58, bx, 0)
    ..close();
  // Handle: a narrow neck, then a long gently widening stem running out of frame.
  final hw0 = 0.22 * by, hw1 = 0.12 * by, hw2 = 0.21 * by;
  final neck = -bx * 1.32, end = -bx * 10.5;
  final handle = Path()
    ..moveTo(-bx * 0.78, -hw0)
    ..cubicTo(-bx * 1.0, -hw0 * 0.8, -bx * 1.15, -hw1, neck, -hw1)
    ..lineTo(end, -hw2)
    ..quadraticBezierTo(end - hw2 * 2, 0, end, hw2)
    ..lineTo(neck, hw1)
    ..cubicTo(-bx * 1.15, hw1, -bx * 1.0, hw0 * 0.8, -bx * 0.78, hw0)
    ..close();
  final silhouette = Path()
    ..addPath(handle, Offset.zero)
    ..addPath(bowl, Offset.zero);
  Path scaled(Path p, double sx, double sy, double tx) =>
      p.transform(Float64List.fromList([sx, 0, 0, 0, 0, sy, 0, 0, 0, 0, 1, 0, tx, 0, 0, 1]));
  final pool = scaled(bowl, 0.80, 0.74, 0.05 * bx);
  final rim = scaled(bowl, 0.93, 0.91, 0.02 * bx);
  final shineBase = Path()..addOval(Rect.fromLTWH(-0.24 * bx, -0.075 * by, 0.48 * bx, 0.15 * by));
  final c = math.cos(0.42), s = math.sin(0.42);
  final shine = shineBase.transform(Float64List.fromList([c, s, 0, 0, -s, c, 0, 0, 0, 0, 1, 0, 0.38 * bx, -0.50 * by, 0, 1]));
  return _Spoon(bowl, handle, silhouette, pool, rim, shine, bx, by, hw2, angle, extX, extY);
}

// MARK: - Baking

Rect _pixelRect(Rect r, double s) => Rect.fromLTWH(r.left, r.top, (r.width * s).ceilToDouble() / s, (r.height * s).ceilToDouble() / s);

/// Rasterizes [draw] over [rect] at [s] pixels per point.
ui.Image? _bitmap(Rect rect, double s, void Function(Canvas c) draw) {
  if (rect.width <= 0.5 || rect.height <= 0.5) return null;
  final recorder = ui.PictureRecorder();
  final c = Canvas(recorder);
  c.scale(s);
  c.translate(-rect.left, -rect.top);
  draw(c);
  final picture = recorder.endRecording();
  try {
    return picture.toImageSync(math.max(1, (rect.width * s).round()), math.max(1, (rect.height * s).round()));
  } catch (_) {
    return null;
  } finally {
    picture.dispose();
  }
}

/// Something with a shape: a letter (drawn as text) or a path.
abstract class _Shape {
  Rect get box;
  void fill(Canvas c, Color color, {Offset at = Offset.zero, BlendMode blend = BlendMode.srcOver, double blur = 0});
  void stroke(Canvas c, Color color, double width, {double blur = 0});
}

class _TextShape implements _Shape {
  _TextShape(this.letter, this.font, this.baseline);
  final GlyphLetter letter;
  final GlyphFont font;
  final double baseline;

  @override
  Rect get box => letter.box;

  @override
  void fill(Canvas c, Color color, {Offset at = Offset.zero, BlendMode blend = BlendMode.srcOver, double blur = 0}) {
    final o = Offset(letter.x0, 0) + at;
    if (blur > 0) {
      paintGlyphTextWith(c, letter.text, font, o, baseline, Paint()
        ..color = color
        ..blendMode = blend
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur));
    } else {
      paintGlyphText(c, letter.text, font, o, baseline, color: color, blend: blend);
    }
  }

  @override
  void stroke(Canvas c, Color color, double width, {double blur = 0}) {
    final o = Offset(letter.x0, 0);
    if (blur > 0) {
      paintGlyphTextWith(c, letter.text, font, o, baseline, Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeJoin = StrokeJoin.round
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur));
    } else {
      paintGlyphText(c, letter.text, font, o, baseline, color: color, stroke: width);
    }
  }
}

class _PathShape implements _Shape {
  _PathShape(this.path);
  final Path path;

  @override
  Rect get box => path.getBounds();

  @override
  void fill(Canvas c, Color color, {Offset at = Offset.zero, BlendMode blend = BlendMode.srcOver, double blur = 0}) {
    final paint = Paint()
      ..color = color
      ..blendMode = blend;
    if (blur > 0) paint.maskFilter = MaskFilter.blur(BlurStyle.normal, blur);
    c.drawPath(at == Offset.zero ? path : path.shift(at), paint);
  }

  @override
  void stroke(Canvas c, Color color, double width, {double blur = 0}) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeJoin = StrokeJoin.round;
    if (blur > 0) paint.maskFilter = MaskFilter.blur(BlurStyle.normal, blur);
    c.drawPath(path, paint);
  }
}

/// A shadow cast inside [shape] by everything outside it, offset by (dx, dy). Drawn on top of
/// whatever the current layer holds, kept to the shape's own pixels by srcATop.
void _innerShadow(Canvas c, _Shape shape, Rect bounds, double dx, double dy, double blur, Color color) {
  c.saveLayer(bounds, Paint()..blendMode = BlendMode.srcATop);
  c.drawRect(bounds, Paint()..color = color);
  shape.fill(c, const Color(0xFF000000), at: Offset(dx, dy), blend: BlendMode.dstOut, blur: blur * 0.5);
  c.restore();
}

/// A puffy toasted piece of cereal in [shape]: a toasted side wall, a golden body that is darker
/// toward its edges, a lit rim, specks and a sheen. With [glaze] it is sugar-frosted.
void _cereal(Canvas c, _Shape shape, double fs, _CerealPalette pal, Color? glaze, int seed, {double wall = 0.065}) {
  final box = shape.box;
  final e = wall * fs;
  const steps = 8;
  for (var k = steps; k >= 1; k--) {
    final f = k / steps;
    shape.fill(c, fxMix(pal.crust, pal.toastDeep, 0.65 * (1 - f)), at: Offset(0.18 * e * f, e * f));
  }
  final w = box.width, h = box.height;
  final area = w * h / (fs * fs);
  final rng = FxRandom(seed, 0xC0FFEE);
  final bounds = box.inflate(fs * 0.3);
  c.saveLayer(bounds, Paint());
  shape.fill(c, const Color(0xFFFFFFFF));
  final grad = glaze != null
      ? [fxMix(glaze, const Color(0xFFFFFFFF), 0.42), glaze, fxMix(glaze, fxRgb(0.30, 0.10, 0.04), 0.30)]
      : [pal.toastLight, pal.toast, pal.toastDeep];
  c.drawRect(
    bounds,
    Paint()
      ..blendMode = BlendMode.srcIn
      ..shader = ui.Gradient.linear(box.topLeft, Offset(box.left + w * 0.25, box.bottom), grad, const [0, 0.5, 1]),
  );
  final atop = Paint()..blendMode = BlendMode.srcATop;
  if (glaze == null) {
    // Toasted specks and little puffed bubbles.
    final specks = (area * 46).floor() + 6;
    for (var i = 0; i < specks; i++) {
      final x = rng.range(box.left, box.right), y = rng.range(box.top, box.bottom);
      final r = rng.range(0.009, 0.024) * fs;
      c.drawOval(Rect.fromLTWH(x - r, y - r * 0.8, 2 * r, 1.6 * r), atop..color = fxAlpha(pal.crust, rng.range(0.22, 0.55)));
    }
    final bubbles = (area * 16).floor() + 3;
    for (var i = 0; i < bubbles; i++) {
      final x = rng.range(box.left, box.right), y = rng.range(box.top, box.bottom);
      final r = rng.range(0.012, 0.03) * fs;
      c.drawOval(Rect.fromLTWH(x - r, y - r * 0.8, 2 * r, 1.6 * r),
          atop..color = fxAlpha(fxMix(pal.toastLight, const Color(0xFFFFFFFF), 0.45), rng.range(0.30, 0.55)));
    }
  }
  // Puffy toasting: darker around every edge, a lit rim to the upper left, a deep one lower right.
  _innerShadow(c, shape, bounds, 0, 0, 0.085 * fs, fxAlpha(pal.crust, glaze == null ? 0.75 : 0.55));
  _innerShadow(c, shape, bounds, 0.028 * fs, 0.04 * fs, 0.03 * fs, fxRgb(1, 0.97, 0.88, glaze == null ? 0.75 : 0.9));
  _innerShadow(c, shape, bounds, -0.022 * fs, -0.032 * fs, 0.035 * fs, fxAlpha(pal.crust, 0.5));
  // Sheen.
  final sc = Offset(box.left + w * 0.32, box.top + h * 0.22);
  final sr = 0.32 * math.min(w, h) + 0.04 * fs;
  c.drawCircle(
    sc,
    sr,
    Paint()
      ..blendMode = BlendMode.srcATop
      ..shader = ui.Gradient.radial(sc, sr, [Color.fromRGBO(255, 255, 255, glaze == null ? 0.42 : 0.7), const Color(0x00FFFFFF)]),
  );
  if (glaze != null) {
    // Sugar crystals.
    final crystals = (area * 40).floor() + 6;
    for (var i = 0; i < crystals; i++) {
      final x = rng.range(box.left, box.right), y = rng.range(box.top, box.bottom);
      final r = rng.range(0.007, 0.016) * fs;
      c.drawCircle(Offset(x, y), r, atop..color = fxAlpha(pal.sugar, rng.range(0.55, 0.95)));
    }
    final sparkles = math.max(1, (area * 3).floor());
    final star = Path();
    for (var i = 0; i < sparkles; i++) {
      final x = rng.range(box.left + w * 0.2, box.right - w * 0.2);
      final y = rng.range(box.top + h * 0.15, box.bottom - h * 0.4);
      final r = rng.range(0.035, 0.055) * fs;
      star
        ..moveTo(x, y - r)
        ..quadraticBezierTo(x, y, x + r, y)
        ..quadraticBezierTo(x, y, x, y + r)
        ..quadraticBezierTo(x, y, x - r, y)
        ..quadraticBezierTo(x, y, x, y - r)
        ..close();
    }
    c.drawPath(star, atop..color = pal.sugar);
  }
  c.restore();
  shape.stroke(c, fxAlpha(pal.ink, 0.72), math.max(0.6, 0.02 * fs));
}

/// What a piece leaves on the milk: a soft shadow to the lower right and a bright milk collar.
void _surfaceMark(Canvas c, _Shape shape, double size, _CerealPalette pal) {
  shape.fill(c, fxAlpha(pal.milkDeep, 0.6), at: Offset(0.05 * size, 0.10 * size), blur: 0.035 * size);
  shape.stroke(c, pal.milkLight, 0.07 * size, blur: 0.0175 * size);
  shape.stroke(c, fxAlpha(pal.milkLight, 0.9), 0.07 * size);
}

_Sprite _bakeLetter(GlyphLetter l, GlyphFont font, double baseline, double fs, double s, _CerealPalette pal, int seed) {
  final box = l.box;
  final c = box.center;
  final shape = _TextShape(l, font, baseline);
  final rect = _pixelRect(box.inflate(0.10 * fs).shift(Offset(0.01 * fs, 0.035 * fs)), s);
  final srect = _pixelRect(box.inflate(0.24 * fs).shift(Offset(0.04 * fs, 0.06 * fs)), 1);
  final plain = _bitmap(rect, s, (cg) => _cereal(cg, shape, fs, pal, null, seed));
  final frosted = _bitmap(rect, s, (cg) => _cereal(cg, shape, fs, pal, pal.glaze, seed));
  final surface = _bitmap(srect, 1, (cg) => _surfaceMark(cg, shape, fs, pal));
  return _Sprite(
    text: l.text,
    plain: plain,
    frosted: frosted,
    surface: surface,
    rect: rect.shift(-c),
    surfaceRect: srect.shift(-c),
    textAt: Offset(l.x0, 0) - c,
    box: box,
  );
}

_Art _bakeRing(double r, Color? glaze, _CerealPalette pal, double s, int seed) {
  final half = r * 1.8;
  final rect = _pixelRect(Rect.fromLTWH(-half, -half, 2 * half, 2 * half), s);
  final hr = 0.40 * r;
  final hole = Rect.fromLTWH(-hr - 0.04 * r, -hr * 0.88 - 0.05 * r, 2 * hr, 1.76 * hr);
  final ring = Path()
    ..fillType = PathFillType.evenOdd
    ..addOval(Rect.fromLTWH(-r, -r * 0.9, 2 * r, 1.8 * r))
    ..addOval(hole);
  final size = r * 2.4;
  final image = _bitmap(rect, s, (cg) {
    final shape = _PathShape(ring);
    _surfaceMark(cg, shape, size, pal);
    _cereal(cg, shape, size, pal, glaze, seed, wall: 0.07);
  });
  return _Art(image, rect);
}

_Art _bakeFlake(double r, _CerealPalette pal, double s, int seed) {
  final rng = FxRandom(seed, 0xF1A);
  const n = 9;
  final pts = <Offset>[];
  for (var i = 0; i < n; i++) {
    final a = i / n * 2 * math.pi + rng.range(-0.18, 0.18);
    final rr = r * rng.range(0.68, 1.0);
    pts.add(Offset(math.cos(a) * rr, math.sin(a) * rr * 0.8));
  }
  Offset mid(Offset a, Offset b) => (a + b) / 2;
  final start = mid(pts[n - 1], pts[0]);
  final flake = Path()..moveTo(start.dx, start.dy);
  for (var i = 0; i < n; i++) {
    final m = mid(pts[i], pts[(i + 1) % n]);
    flake.quadraticBezierTo(pts[i].dx, pts[i].dy, m.dx, m.dy);
  }
  flake.close();
  final half = r * 1.8;
  final rect = _pixelRect(Rect.fromLTWH(-half, -half, 2 * half, 2 * half), s);
  final size = r * 2.2;
  final image = _bitmap(rect, s, (cg) {
    final shape = _PathShape(flake);
    _surfaceMark(cg, shape, size, pal);
    _cereal(cg, shape, size, pal, null, seed, wall: 0.04);
    // A curled ridge across the flake.
    final ridge = Path()
      ..moveTo(-0.55 * r, 0.15 * r)
      ..quadraticBezierTo(0, -0.35 * r, 0.5 * r, -0.1 * r);
    cg.drawPath(
      ridge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.12 * r
        ..strokeCap = StrokeCap.round
        ..color = fxAlpha(fxMix(pal.toastLight, const Color(0xFFFFFFFF), 0.3), 0.55),
    );
  });
  return _Art(image, rect);
}

_Art _bakePuff(double r, _CerealPalette pal, double s, int seed) {
  final puff = Path()..addOval(Rect.fromLTWH(-r, -r * 0.92, 2 * r, 1.84 * r));
  final half = r * 2.0;
  final rect = _pixelRect(Rect.fromLTWH(-half, -half, 2 * half, 2 * half), s);
  final size = r * 3.2;
  final image = _bitmap(rect, s, (cg) {
    final shape = _PathShape(puff);
    _surfaceMark(cg, shape, size, pal);
    _cereal(cg, shape, size, pal, null, seed, wall: 0.05);
  });
  return _Art(image, rect);
}

/// An elliptical radial gradient filling [rect] (colours run from the centre to the rim).
void _ellipseGradient(Canvas c, Rect rect, List<Color> colors, List<double> stops, {bool extend = false}) {
  if (rect.width <= 1 || rect.height <= 1) return;
  c.save();
  c.translate(rect.center.dx, rect.center.dy);
  c.scale(1, rect.height / rect.width);
  final r = rect.width / 2;
  final paint = Paint()..shader = ui.Gradient.radial(Offset.zero, r, colors, stops);
  if (extend) {
    c.drawRect(Rect.fromCircle(center: Offset.zero, radius: r * 4), paint);
  } else {
    c.drawCircle(Offset.zero, r, paint);
  }
  c.restore();
}

/// Shading that deepens over the last [band] points toward the rim of the ellipse in [rect] and
/// stays at [color] outside it: a cheap inner shadow for an ellipse clipped by the caller.
void _edgeShade(Canvas c, Rect rect, double band, Color color) {
  if (rect.width <= 1 || rect.height <= 1) return;
  _ellipseGradient(c, rect, [fxAlpha(color, 0), color], [math.max(0, 1 - 2 * band / rect.width), 1], extend: true);
}

/// The tablecloth, the bowl and the milk, baked once.
ui.Image? _bakePlate(double W, double H, double s, _Geometry geo, _CerealPalette pal, double u, int seed) {
  return _bitmap(Rect.fromLTWH(0, 0, W, H), s, (cg) {
    final rect = Rect.fromLTWH(0, 0, W, H);
    Paint stroke(Color c, double w) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..color = c;
    // Gingham tablecloth.
    cg.drawRect(rect, Paint()..color = pal.clothBase);
    final check = math.max(6.0, 30 * u);
    final checkPaint = Paint()..color = fxAlpha(pal.clothCheck, 0.20);
    var x = geo.cx - check * 0.5 - (geo.cx / (2 * check)).ceilToDouble() * 2 * check;
    while (x < W) {
      cg.drawRect(Rect.fromLTWH(x, 0, check, H), checkPaint);
      x += 2 * check;
    }
    var y = geo.cy - check * 0.5 - (geo.cy / (2 * check)).ceilToDouble() * 2 * check;
    while (y < H) {
      cg.drawRect(Rect.fromLTWH(0, y, W, check), checkPaint);
      y += 2 * check;
    }
    final vr = math.max(W, H);
    cg.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.radial(Offset(geo.cx, geo.cy), vr * 0.8, const [Color(0x00000000), Color(0x00000000), Color(0x80000000)],
            const [0, 0.35 / 0.8, 1]),
    );

    // Bowl: shadow on the cloth, the belly below the rim, the glazed lip with a painted band.
    final rimPath = Path()..addOval(geo.rim);
    final bellyPath = Path()..addOval(geo.belly);
    final shadowBox = geo.belly.shift(Offset(18 * u, 30 * u));
    final reach = 70 * u;
    _ellipseGradient(cg, shadowBox.inflate(reach), const [Color(0xB8000000), Color(0xB8000000), Color(0x00000000)],
        [0, 1 - 2 * reach / (shadowBox.width + 2 * reach), 1]);
    cg.save();
    cg.clipPath(bellyPath);
    cg.drawRect(geo.belly,
        Paint()..shader = ui.Gradient.linear(Offset(0, geo.belly.center.dy), Offset(0, geo.belly.bottom), [pal.bowl, pal.bowlDeep]));
    cg.restore();

    cg.save();
    cg.clipPath(rimPath);
    cg.drawRect(
      geo.rim,
      Paint()
        ..shader = ui.Gradient.linear(Offset(geo.rim.left + geo.rim.width * 0.2, geo.rim.top),
            Offset(geo.rim.right - geo.rim.width * 0.2, geo.rim.bottom), [pal.bowlLight, pal.bowl, pal.bowlDeep], const [0, 0.5, 1]),
    );
    cg.restore();
    final lip = geo.lip;
    final band = geo.rim.deflate(lip * 0.5);
    cg.drawOval(band, stroke(fxAlpha(pal.stripe, 0.92), lip * 0.26));
    for (final k in const [-1.0, 1.0]) {
      cg.drawOval(band.deflate(k * lip * 0.27), stroke(fxAlpha(pal.stripe, 0.55), math.max(0.5, lip * 0.06)));
    }
    // Glossy glaze highlight along the upper left of the rim.
    for (final (w, a) in const [(0.5, 0.10), (0.3, 0.18), (0.14, 0.5)]) {
      cg.drawArc(band, math.pi * 1.06, math.pi * 0.36, false,
          stroke(Color.fromRGBO(255, 255, 255, a), lip * w)..strokeCap = StrokeCap.round);
    }

    // Inner wall, darker under the lip.
    final wallPath = Path()..addOval(geo.wall);
    cg.save();
    cg.clipPath(wallPath);
    cg.drawRect(
      geo.wall,
      Paint()
        ..shader = ui.Gradient.linear(Offset(0, geo.wall.top), Offset(0, geo.milk.top + geo.milk.height * 0.3),
            [fxMix(pal.wall, const Color(0xFFFFFFFF), 0.35), pal.wall, pal.bowl], const [0, 0.5, 1]),
    );
    _edgeShade(cg, geo.wall.shift(Offset(4 * u, 12 * u)), 22 * u, fxAlpha(pal.bowlDeep, 0.5));
    cg.restore();

    // Milk: creamy, lighter toward the light, blue-grey where the wall shades it.
    final m = geo.milk;
    final milkPath = Path()..addOval(m);
    cg.save();
    cg.clipPath(milkPath);
    cg.save();
    cg.translate(m.center.dx - m.width * 0.14, m.top + m.height * 0.36);
    cg.scale(1, m.height / m.width);
    cg.drawRect(
      Rect.fromCircle(center: Offset.zero, radius: m.width * 2),
      Paint()
        ..shader = ui.Gradient.radial(
            Offset.zero, m.width * 0.66, [pal.milkLight, pal.milk, fxMix(pal.milk, pal.milkShade, 0.55)], const [0, 0.5, 1]),
    );
    cg.restore();
    // Faint cream swirls.
    final rng = FxRandom(seed, 0x5317);
    for (var i = 0; i < 5; i++) {
      final rr = 0.30 + 0.13 * i + rng.range(-0.03, 0.03);
      final a0 = rng.range(0, 2 * math.pi), span = rng.range(0.8, 1.6);
      final ox = rng.range(-0.04, 0.04) * m.width;
      final arcRect = Rect.fromCenter(center: Offset(m.center.dx + ox, m.center.dy), width: m.width * rr, height: m.height * rr);
      for (final (w, a) in const [(16.0, 0.10), (9.0, 0.14), (4.0, 0.18)]) {
        cg.drawArc(arcRect, a0, span, false, stroke(fxAlpha(pal.milkLight, a), math.max(1, w * u))..strokeCap = StrokeCap.round);
      }
    }
    _edgeShade(cg, m, 18 * u, fxAlpha(pal.milkShade, 0.75));
    _edgeShade(cg, m.shift(Offset(8 * u, 26 * u)), 40 * u, fxAlpha(pal.milkDeep, 0.42));
    cg.restore();
    // Meniscus where the milk meets the bowl.
    cg.drawOval(m.deflate(1.6 * u), stroke(fxAlpha(pal.milkLight, 0.95), math.max(0.7, 2.4 * u)));
    cg.drawOval(m.inflate(0.6 * u), stroke(fxAlpha(pal.bowlDeep, 0.35), math.max(0.5, 1.2 * u)));
  });
}

// MARK: - Painting

class _Ring {
  const _Ring(this.c, this.r, this.a);
  final Offset c;
  final double r, a;
}

class _Pose {
  const _Pose({
    required this.x,
    required this.y,
    required this.rot,
    required this.scale,
    required this.alpha,
    required this.frost,
    required this.coat,
    required this.lift,
    required this.sx,
    required this.sy,
    required this.salpha,
    required this.capture,
  });
  final double x, y, rot, scale, alpha, frost, coat, lift, sx, sy, salpha, capture;
}

class _SpoonPose {
  const _SpoonPose(this.c, this.twist, this.scale, this.alpha, this.height, this.submerge, this.speed);
  final Offset c;
  final double twist, scale, alpha, height, submerge, speed;
}

class _Drip {
  const _Drip(this.release, this.land, this.from, this.to);
  final double release, land;
  final Offset from, to;
}

Offset _rotate(Offset v, double a) {
  final c = math.cos(a), s = math.sin(a);
  return Offset(v.dx * c - v.dy * s, v.dx * s + v.dy * c);
}

double _hopCurve(double a) {
  if (a <= 0 || a >= 0.42) return 0;
  if (a < 0.30) return math.sin(math.pi * a / 0.30);
  return -0.18 * math.sin(math.pi * (a - 0.30) / 0.12); // a little dunk on landing
}

class _CerealPainter extends CustomPainter {
  _CerealPainter(this.p, this.t, this.rm, this.lowPower);

  final _CerealPrepared p;
  final double t;
  final bool rm, lowPower;

  _CerealPalette get pal => p.palette;

  @override
  bool shouldRepaint(covariant _CerealPainter old) => old.p != p || old.t != t || old.rm != rm || old.lowPower != lowPower;

  @override
  void paint(Canvas canvas, Size size) {
    final plate = p.plate;
    if (plate != null) {
      canvas.drawImageRect(plate, Rect.fromLTWH(0, 0, plate.width.toDouble(), plate.height.toDouble()),
          Rect.fromLTWH(0, 0, plate.width / p.plateScale, plate.height / p.plateScale), Paint()..filterQuality = FilterQuality.medium);
    } else {
      canvas.drawRect(Rect.fromLTWH(0, 0, p.W, p.H), Paint()..color = pal.clothBase);
    }
    _drawSheen(canvas);

    final onStage = <int>[];
    final current = fxLastIndex(p.enters, t);
    if (current >= 0) {
      for (var j = math.max(0, current - 2); j <= current; j++) {
        if (t < p.lines[j].done) onStage.add(j);
      }
    }
    if (!rm) {
      final rings = <_Ring>[];
      _ambientRings(rings);
      for (final j in onStage) {
        _lineRings(p.lines[j], rings);
      }
      _drawRings(canvas, rings);
    }
    _drawFloaters(canvas);
    for (final j in onStage) {
      _drawLine(canvas, p.lines[j]);
    }
    if (!rm) {
      for (final j in onStage) {
        _drawSpoon(canvas, p.lines[j]);
      }
    }
  }

  // MARK: Milk surface

  void _drawSheen(Canvas canvas) {
    final m = p.geo.milk, u = p.unit;
    final dx = rm ? 0.0 : math.sin(t * 0.11) * 22 * u;
    final dy = rm ? 0.0 : math.cos(t * 0.083) * 9 * u;
    final c = Offset(m.left + m.width * 0.31 + dx, m.top + m.height * 0.27 + dy);
    final rx = m.width * 0.21;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(-0.18);
    canvas.scale(1, p.geo.persp * 0.75);
    canvas.drawCircle(
      Offset.zero,
      rx,
      Paint()
        ..shader = ui.Gradient.radial(Offset.zero, rx, const [Color(0x9EFFFFFF), Color(0x38FFFFFF), Color(0x00FFFFFF)], const [0, 0.5, 1]),
    );
    canvas.restore();
  }

  Offset _floaterCenter(_Floater f, double at) {
    final u = p.unit;
    final dx = math.sin(at * 0.13 * f.wobble + f.phase) * 7 * u;
    final dy = math.cos(at * 0.11 * f.wobble + f.phase * 1.3) * 4 * u + math.sin(at * 1.1 * f.wobble + f.phase) * 1.8 * u;
    return Offset(f.x + dx, f.y + dy);
  }

  void _drawFloaters(Canvas canvas) {
    final paint = Paint()..filterQuality = FilterQuality.medium;
    for (final f in p.floaters) {
      final art = p.arts[f.art];
      final img = art.image;
      if (img == null) continue;
      final c = _floaterCenter(f, rm ? 0 : t);
      canvas.save();
      canvas.translate(c.dx, c.dy);
      // Pieces rock rather than spin, so their baked shadows keep falling to the lower right.
      canvas.rotate(rm ? 0 : math.sin(t * 0.37 * f.wobble + f.phase) * 0.32);
      canvas.scale(f.scale, f.scale);
      canvas.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), art.rect, paint);
      canvas.restore();
    }
  }

  void _ambientRings(List<_Ring> rings) {
    if (p.floaters.isEmpty) return;
    const period = 5.3, life = 3.0;
    for (var e = 0; e < 3; e++) {
      final off = e * 1.77;
      final cycle = ((t - off) / period).floor();
      final born = off + cycle * period;
      final a = t - born;
      if (a < 0 || a >= life) continue;
      final fi = (cycle * 7 + e * 5).abs() % p.floaters.length;
      final f = p.floaters[fi];
      final c = _floaterCenter(f, born);
      for (var k = 0; k < 2; k++) {
        final ak = a - k * 0.45;
        if (ak <= 0) continue;
        final q = ak / life;
        rings.add(_Ring(c, f.size * 1.1 + 1.5 * p.fontSize * easeOutCubicFx(q),
            0.42 * math.pow(1 - q, 1.4) * fxSmoothstep(0, 0.1, ak)));
      }
    }
  }

  void _lineRings(_Line l, List<_Ring> rings) {
    final fs = p.fontSize, geo = p.geo, s = p.spoon;
    for (final g in l.glyphs) {
      final a = t - g.breach;
      if (a <= 0) continue;
      final base = Offset(geo.cx + g.cx, geo.cy + g.cy + g.height * 0.22);
      if (a < 1.0) {
        rings.add(_Ring(base, g.width * 0.45 + 0.9 * fs * easeOutCubicFx(a), 0.5 * math.pow(1 - a, 1.4)));
      }
      final h = t - g.lit - 0.30;
      if (h > 0 && h < 0.85 && t < g.capture) {
        final k = h / 0.85;
        rings.add(_Ring(base, g.width * 0.40 + 0.5 * fs * easeOutCubicFx(k), 0.55 * math.pow(1 - k, 1.6)));
      }
    }
    // The spoon: a splash ring where it dips in, a wake along the sweep, one where it lifts out.
    final a0 = t - l.sweepStart;
    if (a0 > 0 && a0 < 1.3) {
      final k = a0 / 1.3;
      rings.add(_Ring(Offset(geo.cx + l.sx0, geo.cy), s.extX * 0.8 + 1.3 * fs * easeOutCubicFx(k), 0.85 * math.pow(1 - k, 1.5)));
    }
    final step = lowPower ? 0.24 : 0.16;
    for (var k = 1;; k++) {
      final tk = l.sweepStart + k * step;
      if (tk >= l.sweepEnd || tk >= t) break;
      final a = t - tk;
      final sp = a < 0.8 ? _spoonPose(l, tk) : null;
      if (sp != null) {
        final q = a / 0.8;
        rings.add(_Ring(sp.c, s.extX * 0.72 + 0.5 * fs * easeOutCubicFx(q), 0.28 * math.pow(1 - q, 1.5)));
      }
    }
    final a1 = t - l.sweepEnd;
    if (a1 > 0 && a1 < 1.2) {
      final q = a1 / 1.2;
      rings.add(_Ring(Offset(geo.cx + l.sx1, geo.cy), s.extX * 0.85 + 1.1 * fs * easeOutCubicFx(q), 0.7 * math.pow(1 - q, 1.5)));
    }
    for (var d = 0; d < 3; d++) {
      final drip = _drip(l, d);
      if (drip == null) continue;
      final a = t - drip.land;
      if (a > 0 && a < 0.8) {
        final q = a / 0.8;
        rings.add(_Ring(drip.to, 0.08 * fs + 0.5 * fs * easeOutCubicFx(q), 0.6 * math.pow(1 - q, 1.5)));
      }
    }
  }

  void _drawRings(Canvas canvas, List<_Ring> rings) {
    if (rings.isEmpty) return;
    // Fading rings share a stroke per alpha band: a lit crest and a shaded trough just inside it.
    const n = 6;
    final crest = List.generate(n, (_) => Path());
    final trough = List.generate(n, (_) => Path());
    final used = List.filled(n, false);
    final persp = p.geo.persp;
    final w = math.max(0.7, 2.0 * p.unit);
    for (final r in rings) {
      if (r.a <= 0.02) continue;
      final b = math.min(n - 1, (r.a * n).floor());
      final rect = Rect.fromLTWH(r.c.dx - r.r, r.c.dy - r.r * persp, 2 * r.r, 2 * r.r * persp);
      crest[b].addOval(rect);
      final inner = Rect.fromLTRB(rect.left + w * 1.2, rect.top + w * 1.2 * persp, rect.right - w * 1.2, rect.bottom - w * 1.2 * persp)
          .shift(Offset(0, w * 0.7));
      if (inner.width > 0 && inner.height > 0) trough[b].addOval(inner);
      used[b] = true;
    }
    for (var b = 0; b < n; b++) {
      if (!used[b]) continue;
      final a = (b + 0.5) / n;
      canvas.drawPath(
          trough[b],
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * 0.8
            ..color = fxAlpha(pal.milkDeep, 0.36 * a));
      canvas.drawPath(
          crest[b],
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * 0.75
            ..color = fxAlpha(pal.milkLight, math.min(1, 1.2 * a)));
    }
  }

  // MARK: Letters

  _Pose? _pose(_Glyph g, _Line l, double at, bool reduce) {
    final age = at - g.breach;
    if (age < 0) return null;
    final fs = p.fontSize, u = p.unit;
    final w = l.words[g.word];
    final restX = p.geo.cx + g.cx, restY = p.geo.cy + g.cy;
    final side = g.order.isEven ? -1.0 : 1.0;
    double rise, appear, settle;
    if (reduce) {
      rise = fxSmoothstep(0, 0.4, age);
      appear = rise;
      settle = 0;
    } else {
      rise = springFx(age, response: 0.46, damping: 0.48);
      appear = fxSmoothstep(0, 0.09, age);
      settle = fxSmoothstep(0.12, 0.9, age);
    }
    final bobY = math.sin(at * 1.3 + g.phase) * 2.4 * u * settle;
    final bobX = math.sin(at * 0.73 + g.phase * 1.7) * 1.3 * u * settle;
    var rot = reduce ? 0.0 : (1 - math.min(1.0, rise)) * 0.3 * side + math.sin(at * 0.95 + g.phase * 2.3) * 0.05 * settle;
    var scale = reduce ? 0.94 + 0.06 * rise : 0.45 + 0.55 * rise;
    final glow = fxSmoothstep(w.start - 0.08, w.start + 0.14, at) * (1 - fxSmoothstep(w.end, w.end + 0.4, at));
    final hop = reduce ? 0.0 : _hopCurve(at - g.lit);
    final lift = (0.07 * glow + 0.17 * hop) * fs;
    rot += hop * 0.12 * side;
    scale *= 1 + 0.07 * glow;
    final x = restX + bobX;
    var y = restY + (1 - rise) * (reduce ? 0.10 : 0.34) * fs + bobY - lift;
    final progress = at <= w.start ? 0.0 : fxClamp01((at - w.start) / math.max(w.end - w.start, 0.1));
    final f = 0.1 * fs;
    final edge = -f + (w.width + 2 * f) * progress;
    final frost = progress > 0 ? fxSmoothstep(g.x0 - f, g.x0 + f, edge) : 0.0;
    final coat = reduce ? 0.0 : 1 - fxSmoothstep(0, 0.42, age);
    var alpha = appear;
    if (reduce) {
      final fade = 1 - fxSmoothstep(l.sweepStart, l.sweepStart + 0.5, at);
      alpha *= fade;
      y += (1 - fade) * 0.12 * fs;
    }
    final capture = reduce ? 0.0 : easeInOutCubicFx(fxClamp01((at - g.capture) / _captureTime));
    final lifted = math.min(1.0, math.max(lift, 0) / (0.15 * fs));
    final sAlpha = appear * (1 - capture) * (1 - 0.75 * lifted) * (reduce ? alpha : 1);
    return _Pose(
      x: x,
      y: y,
      rot: rot,
      scale: scale,
      alpha: alpha,
      frost: frost,
      coat: coat,
      lift: lift,
      sx: x + math.max(lift, 0) * 0.15,
      sy: restY + bobY * 0.6 + math.max(lift, 0) * 0.2,
      salpha: sAlpha,
      capture: capture,
    );
  }

  void _image(Canvas canvas, ui.Image? img, Rect dst, double alpha) {
    if (img == null || alpha <= 0.003) return;
    canvas.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      dst,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Color.fromRGBO(0, 0, 0, fxClamp01(alpha)),
    );
  }

  void _drawLetter(Canvas canvas, int si, double x, double y, double rot, double scale, double alpha, double frost, double coat) {
    if (alpha <= 0.003) return;
    final sp = p.sprites[si];
    canvas.save();
    canvas.translate(x, y);
    if (rot != 0) canvas.rotate(rot);
    canvas.scale(scale, scale);
    if (frost < 0.995) _image(canvas, sp.plain, sp.rect, alpha);
    if (frost > 0.005) _image(canvas, sp.frosted, sp.rect, alpha * frost);
    if (coat > 0.01) {
      // Milk still running off the letter: a film that clears from the top down.
      final h = sp.box.height / 2;
      final milk = pal.milkLight;
      paintGlyphTextWith(
        canvas,
        sp.text,
        p.font,
        sp.textAt,
        p.baseline,
        Paint()
          ..shader = ui.Gradient.linear(Offset(0, -h), Offset(0, h),
              [fxAlpha(milk, coat * coat * 0.92 * alpha), fxAlpha(milk, math.sqrt(coat) * 0.96 * alpha)]),
      );
    }
    canvas.restore();
  }

  void _drawLine(Canvas canvas, _Line l) {
    final fs = p.fontSize, u = p.unit, geo = p.geo;

    // 1. Words still to come wait under the surface as faint shapes.
    final hintIn = fxSmoothstep(l.enter, l.enter + 0.45, t);
    if (hintIn > 0.01) {
      final c = fxAlpha(pal.hint, 0.11 * hintIn);
      for (final g in l.glyphs) {
        if (t >= g.breach) continue;
        final sp = p.sprites[g.sprite];
        final wob = rm ? 0.0 : math.sin(t * 1.7 + g.phase) * 1.5 * u;
        for (final o in [Offset(-1.2 * u, -0.8 * u), Offset(1.2 * u, 0.8 * u)]) {
          canvas.save();
          // Twice, a little apart, so the shapes look soft under the milk.
          canvas.translate(geo.cx + g.cx + wob + o.dx, geo.cy + g.cy + 0.09 * fs + o.dy);
          canvas.scale(0.93, 0.93);
          paintGlyphText(canvas, sp.text, p.font, sp.textAt, p.baseline, color: c);
          canvas.restore();
        }
      }
    }

    // 2. A glow of the highlight colour in the milk under the word being sung.
    for (final w in l.words) {
      final glow = fxSmoothstep(w.start - 0.08, w.start + 0.14, t) * (1 - fxSmoothstep(w.end, w.end + 0.4, t));
      if (glow <= 0.01) continue;
      final rx = w.width * 0.55 + 0.45 * fs;
      fxEllipseGlow(canvas, Offset(geo.cx + w.left + w.width / 2, geo.cy + w.cy + 0.12 * fs), rx, rx * math.max(geo.persp, 0.55),
          [fxAlpha(pal.glaze, 0.34 * glow), fxAlpha(pal.glaze, 0)]);
    }

    final poses = <(int, _Pose)>[];
    for (var i = 0; i < l.glyphs.length; i++) {
      final ps = _pose(l.glyphs[i], l, t, rm);
      if (ps != null && (ps.alpha > 0.003 || ps.salpha > 0.003)) poses.add((i, ps));
    }
    if (poses.isEmpty) return;

    // 3. Shadows and milk collars on the surface.
    for (final (i, ps) in poses) {
      if (ps.salpha <= 0.01) continue;
      final sp = p.sprites[l.glyphs[i].sprite];
      _image(canvas, sp.surface, sp.surfaceRect.shift(Offset(ps.sx, ps.sy)), ps.salpha);
    }

    // 4. The cereal letters (scooped ones are drawn with the spoon).
    for (final (i, ps) in poses) {
      if (ps.capture > 0) continue;
      _drawLetter(canvas, l.glyphs[i].sprite, ps.x, ps.y, ps.rot, ps.scale, ps.alpha, ps.frost, ps.coat);
    }

    // 5. Splash crowns: a ring of milk thrown up where each letter breaks the surface, then droplets.
    if (rm) return;
    final drops = Path();
    var anyDrop = false;
    final perLetter = lowPower ? 4 : 7;
    for (final (i, _) in poses) {
      final g = l.glyphs[i];
      final a = t - g.breach;
      if (a >= 0.56) continue;
      final baseX = geo.cx + g.cx, baseY = geo.cy + g.cy + g.height * 0.24;
      if (a < 0.2) {
        // The crown: a thin sheet of milk thrown up round the letter, breaking into points.
        final k = a / 0.2;
        final rx = g.width * 0.46 + 0.32 * fs * easeOutCubicFx(k);
        final crown = Rect.fromLTWH(baseX - rx, baseY - rx * geo.persp - 0.07 * fs * k, 2 * rx, 2 * rx * geo.persp);
        final width = 0.034 * fs * (1 - k) + 0.008 * fs;
        _dashedOval(canvas, crown.shift(Offset(0, width * 0.6)), width, 0.025 * fs, 0.06 * fs, i * 0.03 * fs,
            fxAlpha(pal.milkDeep, 0.20 * (1 - k)));
        _dashedOval(canvas, crown, width, 0.025 * fs, 0.06 * fs, i * 0.03 * fs, fxAlpha(pal.milkLight, 0.9 * (1 - k * k)));
      }
      for (var k = 0; k < perLetter; k++) {
        final (h1, h2, h3) = fxHash3(i, k, (l.enter * 16).floor(), 0xC3EA1);
        final th = (k + 0.6 * h1) / perLetter * 2 * math.pi;
        final r = g.width * 0.42 + 0.06 * fs + (0.9 + 0.8 * h2) * fs * a;
        final z = (1.45 + 0.7 * h3) * fs * a - 5.6 * fs * a * a;
        if (z <= -0.03 * fs) continue;
        final rad = (0.026 + 0.02 * h3) * fs * (1 - 0.55 * a / 0.56);
        final dx = math.cos(th) * r, dy = math.sin(th) * r * geo.persp - math.max(z, 0);
        drops.addOval(Rect.fromCircle(center: Offset(baseX + dx, baseY + dy), radius: rad));
        anyDrop = true;
      }
    }
    if (anyDrop) {
      canvas.drawPath(drops.shift(Offset(0.3 * u, 1.0 * u)), Paint()..color = fxAlpha(pal.milkDeep, 0.38));
      canvas.drawPath(drops, Paint()..color = pal.milkLight);
    }
  }

  /// A dashed ellipse stroke with round caps (Swift StrokeStyle dash on an ellipse).
  void _dashedOval(Canvas canvas, Rect r, double width, double dash, double gap, double phase, Color color) {
    if (color.a <= 0.003) return;
    final path = Path()..addOval(r);
    final out = Path();
    for (final m in path.computeMetrics()) {
      var d = -(phase % (dash + gap));
      while (d < m.length) {
        final a = math.max(0.0, d), b = math.min(m.length, d + dash);
        if (b > a) out.addPath(m.extractPath(a, b), Offset.zero);
        d += dash + gap;
      }
    }
    canvas.drawPath(
      out,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  // MARK: Spoon

  _SpoonPose? _spoonPose(_Line l, double at) {
    if (at < l.plunge || at > l.liftEnd) return null;
    final geo = p.geo, s = p.spoon;
    if (at < l.sweepStart) {
      // Dipping in from above: big and high, shrinking onto the milk.
      final k = fxClamp01((at - l.plunge) / math.max(l.sweepStart - l.plunge, 0.01));
      final e = easeOutCubicFx(k);
      final c = Offset(geo.cx + l.sx0 - (1 - e) * 0.45 * s.bx, geo.cy - (1 - e) * 0.55 * s.by);
      return _SpoonPose(c, -(1 - e) * 0.16, 1 + 0.45 * (1 - e), fxSmoothstep(0, 0.35, k), 1 - e, fxSmoothstep(0.65, 1, k), 0);
    }
    if (at < l.sweepEnd) {
      final k = (at - l.sweepStart) / math.max(l.sweepEnd - l.sweepStart, 0.01);
      final f = 0.5 - 0.5 * math.cos(math.pi * k);
      final c = Offset(geo.cx + l.sx0 + (l.sx1 - l.sx0) * f, geo.cy + math.sin(math.pi * k) * 0.10 * s.by);
      return _SpoonPose(c, math.sin(math.pi * k) * 0.07, 1, 1, 0, 1, math.sin(math.pi * k));
    }
    // Lifting out toward the eater: up (bigger), along the handle and out of frame.
    final k = fxClamp01((at - l.sweepEnd) / _liftTime);
    final e = k * k * (1.7 - 0.7 * k);
    final d = p.exitDistance * e;
    final c = Offset(geo.cx + l.sx1 + math.cos(_handleDir) * d,
        geo.cy + math.sin(_handleDir) * d - math.sin(math.pi * math.min(1, k * 1.6)) * 0.25 * s.by);
    return _SpoonPose(c, 0.22 * e, 1 + 0.55 * fxSmoothstep(0, 1, k), 1 - fxSmoothstep(0.80, 1, k), fxSmoothstep(0, 0.5, k),
        1 - fxSmoothstep(0, 0.28, k), 0);
  }

  Offset _shadowOffset(double height) {
    final k = (0.10 + 0.85 * height) * p.spoon.by;
    return Offset(k * 0.55, k);
  }

  _Drip? _drip(_Line l, int d) {
    final td = l.sweepEnd + 0.06 + 0.13 * d;
    final sp = _spoonPose(l, td);
    if (sp == null) return null;
    final s = p.spoon;
    final angle = s.angle + l.tilt + sp.twist;
    final down = _rotate(const Offset(0, 1), -angle);
    final spread = (d - 1) * 0.35;
    final local = Offset(down.dx * s.bx * 0.82 - down.dy * spread * s.bx, down.dy * s.by * 0.82 + down.dx * spread * s.by);
    final w = _rotate(local, angle);
    final from = Offset(sp.c.dx + w.dx * sp.scale, sp.c.dy + w.dy * sp.scale);
    final off = _shadowOffset(sp.height);
    return _Drip(td, td + 0.26, from, Offset(from.dx + off.dx, from.dy + off.dy + 0.2 * s.by));
  }

  void _drawSpoon(Canvas canvas, _Line l) {
    final s = p.spoon, u = p.unit, fs = p.fontSize;

    // Drips falling back from the lifted spoon.
    final drops = Path();
    var anyDrop = false;
    for (var d = 0; d < 3; d++) {
      final drip = _drip(l, d);
      if (drip == null) continue;
      final a = (t - drip.release) / (drip.land - drip.release);
      if (a < 0 || a >= 1) continue;
      final e = a * a;
      final x = drip.from.dx + (drip.to.dx - drip.from.dx) * e;
      final y = drip.from.dy + (drip.to.dy - drip.from.dy) * e;
      final r = 0.04 * fs;
      drops.addOval(Rect.fromLTWH(x - r * 0.8, y - r * 1.25, r * 1.6, r * 2.5));
      anyDrop = true;
    }
    void drawDrops() {
      if (!anyDrop) return;
      canvas.drawPath(drops.shift(Offset(0.5 * u, 1.5 * u)), Paint()..color = fxAlpha(pal.milkDeep, 0.5));
      canvas.drawPath(drops, Paint()..color = pal.milkLight);
    }

    final pose = _spoonPose(l, t);
    if (pose == null) {
      drawDrops();
      return;
    }
    final angle = s.angle + l.tilt + pose.twist;

    // Shadow on the milk: further off and fainter the higher the spoon is.
    final off = _shadowOffset(pose.height);
    canvas.save();
    canvas.translate(pose.c.dx + off.dx, pose.c.dy + off.dy);
    canvas.rotate(angle);
    canvas.scale(pose.scale, pose.scale);
    canvas.drawPath(s.silhouette, Paint()..color = fxAlpha(pal.milkDeep, pose.alpha * (0.30 - 0.15 * pose.height)));
    canvas.restore();

    // Bow wave pushed ahead of the bowl while it sweeps.
    if (pose.speed > 0.02) {
      final crest = Path(), trough = Path();
      for (var k = 0; k <= 14; k++) {
        final phi = -1.2 + 2.4 * k / 14;
        final a = Offset(pose.c.dx + math.cos(phi) * s.extX * 1.04, pose.c.dy + math.sin(phi) * s.extY * 1.02);
        final b = Offset(pose.c.dx + math.cos(phi) * (s.extX * 1.04 + 3.5 * u), pose.c.dy + math.sin(phi) * (s.extY * 1.02 + 3.5 * u));
        if (k == 0) {
          crest.moveTo(a.dx, a.dy);
          trough.moveTo(b.dx, b.dy);
        } else {
          crest.lineTo(a.dx, a.dy);
          trough.lineTo(b.dx, b.dy);
        }
      }
      canvas.drawPath(
          trough,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(1, 2.6 * u)
            ..strokeCap = StrokeCap.round
            ..color = fxAlpha(pal.milkDeep, 0.38 * pose.speed));
      canvas.drawPath(
          crest,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(1, 4.0 * u)
            ..strokeCap = StrokeCap.round
            ..color = fxAlpha(pal.milkLight, pose.speed));
    }

    canvas.save();
    canvas.translate(pose.c.dx, pose.c.dy);
    canvas.rotate(angle);
    canvas.scale(pose.scale, pose.scale);
    final a = pose.alpha;
    final hw = s.handleWidth;
    canvas.drawPath(
      s.handle,
      Paint()
        ..shader = ui.Gradient.linear(Offset(0, -hw), Offset(0, hw),
            [fxAlpha(pal.steelDark, a), fxAlpha(pal.steelLight, a), fxAlpha(pal.steel, a), fxAlpha(pal.steelDark, a)], const [0, 0.36, 0.68, 1]),
    );
    // The bowl is concave, so the side facing away from the light is the bright one.
    final toLight = _rotate(const Offset(-0.7071, -0.7071), -angle);
    canvas.drawPath(
      s.bowl,
      Paint()
        ..shader = ui.Gradient.linear(Offset(toLight.dx * s.bx, toLight.dy * s.by), Offset(-toLight.dx * s.bx, -toLight.dy * s.by),
            [fxAlpha(pal.steelDark, a), fxAlpha(pal.steel, a), fxAlpha(pal.steelLight, a)], const [0, 0.5, 1]),
    );
    canvas.drawPath(
        s.rim,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1, 2.6 * u)
          ..color = fxAlpha(pal.steelLight, 0.95 * a));
    canvas.drawPath(s.shine, Paint()..color = Color.fromRGBO(255, 255, 255, 0.6 * a));
    if (pose.submerge > 0.01) canvas.drawPath(s.bowl, Paint()..color = fxAlpha(pal.milk, 0.6 * pose.submerge * a));
    final pool = t >= l.sweepStart ? 1 - pose.submerge : 0.0;
    if (pool > 0.01) {
      final pa = a * pool;
      canvas.drawPath(
        s.pool,
        Paint()
          ..shader = ui.Gradient.linear(Offset(-toLight.dx * s.bx * 0.7, -toLight.dy * s.by * 0.7),
              Offset(toLight.dx * s.bx * 0.7, toLight.dy * s.by * 0.7),
              [fxAlpha(pal.milkLight, pa), fxAlpha(pal.milk, pa), fxAlpha(pal.milkShade, pa)], const [0, 0.5, 1]),
      );
    }
    canvas.restore();

    // Letters sliding into the spoon and riding in it.
    for (final gl in l.glyphs) {
      if (t < gl.capture) continue;
      final fp = _pose(gl, l, t, false);
      if (fp == null) continue;
      final cap = fp.capture;
      final local = Offset(gl.pile.dx * s.bx * 0.95, gl.pile.dy * s.by * 0.9);
      final wv = _rotate(local, angle);
      final tx = pose.c.dx + wv.dx * pose.scale, ty = pose.c.dy + wv.dy * pose.scale;
      final arc = math.sin(math.pi * cap) * 0.28 * fs;
      _drawLetter(
        canvas,
        gl.sprite,
        fp.x + (tx - fp.x) * cap,
        fp.y + (ty - fp.y) * cap - arc,
        fp.rot + (gl.pileRot + pose.twist - fp.rot) * cap,
        fp.scale + (l.pileScale * pose.scale - fp.scale) * cap,
        pose.alpha * fp.alpha,
        fp.frost,
        0,
      );
    }
    drawDrops();
  }
}
