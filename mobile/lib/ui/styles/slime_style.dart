import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'effect_stage.dart';
import 'glyph_fx.dart';

/// Slime: every word is born from goo. A glob of album-coloured slime swells on the drippy
/// ceiling, lets go, falls and splats on the word's baseline, then pulls itself up out of the
/// puddle into fat bubble letters that firm up into glossy gel type. Sung words swell and jiggle
/// on their beat and brighten as the karaoke edge passes. When the line is done it melts: the
/// letters sag, turn back to goo, drip and pour down into the vat, which reaches up to slurp
/// them in. All motion is closed-form in song time.
///
/// Flutter twin of the macOS `SlimeStyle` (same palette, timings, springs, drips, splashes,
/// ceiling and vat). Letters are drawn as text rather than glyph outlines, so the gooey
/// thickening is a text stroke and the gel bands are masked text (see glyph_fx.dart).
class SlimeStage extends StatelessWidget {
  const SlimeStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) {
    final p = _slimePrepared(args);
    return SizedBox(
      width: args.canvas.width,
      height: args.canvas.height,
      child: RepaintBoundary(
        child: CustomPaint(size: args.canvas, painter: _SlimePainter(p, args.time)),
      ),
    );
  }
}

// MARK: - Model

class _GelLetter {
  const _GelLetter({
    required this.text,
    required this.x0,
    required this.box,
    required this.rise,
    required this.glint,
    required this.drip,
    required this.hangs,
    required this.meltDelay,
    required this.dripPeriod,
    required this.dripPhase,
  });

  final String text;
  final double x0; // word-local left of the letter's advance
  final Rect box; // word-local ink box
  final double rise; // 0 (left) ... 1 (right): formation stagger
  final Offset? glint; // a wet highlight dot
  final Offset? drip; // a point on the letter's bottom a drip can hang from
  final bool hangs; // carries a resting drip once formed
  final double meltDelay; // fraction of the melt
  final double dripPeriod, dripPhase;
}

class _GelWord {
  const _GelWord({
    required this.text,
    required this.start,
    required this.end,
    required this.ox,
    required this.oy,
    required this.width,
    required this.letters,
    required this.fall,
    required this.land,
    required this.globR,
    required this.dropX,
    required this.phase,
    required this.seed,
  });

  final String text;
  final double start, end;
  final double ox, oy; // left edge, vertical centre (canvas points)
  final double width;
  final List<_GelLetter> letters;
  final double fall; // the glob lets go of the ceiling
  final double land; // the glob hits the baseline
  final double globR, dropX, phase;
  final int seed;
}

class _GelLine {
  const _GelLine({
    required this.words,
    required this.begin,
    required this.meltStart,
    required this.meltDur,
    required this.cx,
    required this.halfWidth,
  });

  final List<_GelWord> words;
  final double begin, meltStart, meltDur, cx, halfWidth;
  double get gone => meltStart + meltDur;
}

class _CeilingDrip {
  const _CeilingDrip(this.x, this.neck, this.length, this.period, this.phase);
  final double x, neck, length, period, phase;
}

class _VatBubble {
  const _VatBubble(this.x, this.r, this.period, this.phase);
  final double x, r, period, phase;
}

class _SlimePalette {
  _SlimePalette._({
    required this.deep,
    required this.surface,
    required this.goo,
    required this.unlit,
    required this.lit,
    required this.hot,
    required this.rim,
    required this.shade,
    required this.light,
    required this.shadow,
    required this.ceilTop,
    required this.ceil,
    required this.ceilEdge,
    required this.vat,
    required this.vatBottom,
    required this.vatEdge,
    required this.lightBackdrop,
  });

  factory _SlimePalette.of(EffectStageArgs a) {
    final album = a.albumBackground;
    final signature = fxIsSignature(a.colors, album);
    final deep = album != null ? fxOpaque(fxFromRgba(album.shadow)) : fxRgb(0.020, 0.064, 0.044);
    final surface = album != null ? fxOpaque(fxFromRgba(album.surface)) : fxRgb(0.060, 0.170, 0.128);
    final lightBackdrop = fxLuminance(deep) > 0.5;
    const white = Color(0xFFFFFFFF), black = Color(0xFF000000);
    Color goo;
    if (signature) {
      goo = fxRgb(0.42, 0.96, 0.36); // classic slime green
    } else {
      final h = fxOpaque(fxFromRgba(a.colors.highlight));
      final mx = fxMax3(h);
      final sat = fxSaturation(h);
      if (lightBackdrop) {
        goo = h;
      } else if (sat < 0.12) {
        goo = fxMix(h, white, math.max(0, 0.82 - mx)); // a pale, silvery slime
      } else {
        goo = fxSaturated(h, math.max(0.50, math.min(sat, 0.85)), math.max(mx, 0.86));
      }
    }
    goo = fxOpaque(goo);
    final ink = fxOpaque(fxFromRgba(a.colors.text));
    return _SlimePalette._(
      deep: deep,
      surface: surface,
      goo: goo,
      unlit: fxMix(goo, deep, lightBackdrop ? 0.45 : 0.36),
      lit: goo,
      hot: lightBackdrop ? fxMix(goo, black, 0.18) : fxMix(goo, ink, 0.30),
      rim: fxMix(goo, black, 0.62),
      shade: fxMix(goo, black, 0.42),
      light: fxMix(goo, white, 0.50),
      shadow: lightBackdrop ? fxAlpha(black, 0.16) : fxAlpha(fxMix(deep, black, 0.6), 0.62),
      ceilTop: fxMix(goo, deep, 0.86),
      ceil: fxMix(goo, deep, 0.60),
      ceilEdge: fxMix(goo, deep, 0.22),
      vat: fxMix(goo, deep, 0.52),
      vatBottom: fxMix(goo, deep, 0.84),
      vatEdge: fxMix(goo, white, 0.18),
      lightBackdrop: lightBackdrop,
    );
  }

  final Color deep, surface, goo, unlit, lit, hot, rim, shade, light, shadow;
  final Color ceilTop, ceil, ceilEdge, vat, vatBottom, vatEdge;
  final Color spec = const Color(0xFFFFFFFF);
  final bool lightBackdrop;
}

class _SlimePrepared {
  const _SlimePrepared({
    required this.lines,
    required this.starts,
    required this.drips,
    required this.bubbles,
    required this.pal,
    required this.font,
    required this.W,
    required this.H,
    required this.top,
    required this.cy,
    required this.unit,
    required this.fontSize,
    required this.baseline,
    required this.ceilY,
    required this.ceilAmp,
    required this.vatY,
    required this.vatAmp,
    required this.rimW,
    required this.fallDur,
    required this.formDur,
    required this.reduceMotion,
    required this.lowPower,
  });

  final List<_GelLine> lines;
  final List<double> starts;
  final List<_CeilingDrip> drips;
  final List<_VatBubble> bubbles;
  final _SlimePalette pal;
  final GlyphFont font;
  final double W, H, top, cy, unit, fontSize;
  final double baseline; // word-local baseline y
  final double ceilY, ceilAmp, vatY, vatAmp, rimW, fallDur, formDur;
  final bool reduceMotion, lowPower;
}

const double _formLead = 0.78; // glob lets go this long before the word is sung
const double _bulgeLead = 0.26; // the glob swells on the ceiling before letting go
const double _settle = 0.80; // springs are at rest this long after landing

/// A line's schedule, for tests: (begin, first landing, melt start, gone).
@visibleForTesting
List<({double begin, double firstLand, double meltStart, double gone})> debugSlimeSchedule(EffectStageArgs args) {
  final p = _slimePrepared(args);
  return [
    for (final l in p.lines)
      (
        begin: l.begin,
        firstLand: l.words.map((w) => w.land).reduce(math.min),
        meltStart: l.meltStart,
        gone: l.gone,
      ),
  ];
}

// MARK: - Preparation

final Map<String, _SlimePrepared> _slimeCache = <String, _SlimePrepared>{};

String _stageKey(EffectStageArgs a) {
  final c = a.colors, bg = a.albumBackground;
  return '${identityHashCode(a.lyrics)}|${a.lyrics.lines.length}|${a.canvas.width.toStringAsFixed(1)}x'
      '${a.canvas.height.toStringAsFixed(1)}|${a.settings.textScale.toStringAsFixed(3)}|${a.preview}|'
      '${a.settings.reduceMotion}|${c.text.argb}|${c.highlight.argb}|${c.secondary.argb}|'
      '${bg?.shadow.argb}|${bg?.surface.argb}|${bg?.light.argb}';
}

_SlimePrepared _slimePrepared(EffectStageArgs args) {
  final key = _stageKey(args);
  final hit = _slimeCache[key];
  if (hit != null) return hit;
  final built = _prepare(args);
  if (_slimeCache.length >= 6) _slimeCache.remove(_slimeCache.keys.first);
  _slimeCache[key] = built;
  return built;
}

_SlimePrepared _prepare(EffectStageArgs args) {
  final W = math.max(args.canvas.width, 1.0), H = math.max(args.canvas.height, 1.0);
  const top = 0.0;
  final usable = math.max(H - top, 1.0);
  final full = !args.preview;
  final rm = args.settings.reduceMotion, low = args.preview;
  final pal = _SlimePalette.of(args);
  final seed = fxSongSeed(args.lyrics);

  // Mobile type size (the Mac's 96 / 80 pt at 1512 wide reads too small on a phone); every other
  // measure follows the type through `unit`, so the proportions match the Mac.
  final base = args.preview ? math.min(W * 0.105, H * 0.20) : math.min(W * 0.088, H * 0.18);
  final fs = (base * (args.preview ? 1.0 : args.settings.textScale)).clamp(12.0, 104.0).toDouble();
  final font = GlyphFont(size: fs, family: 'SF Pro Rounded', weight: FontWeight.w800);
  final layout = buildGlyphLayout(args.lyrics, font, maxRow: W * 0.78, lineSpacing: 1.22);
  final unit = fs / (full ? 96 : 80);
  final baseline = layout.baseline;
  final ceilDepth = usable * 0.058;
  final ceilY = top + ceilDepth;
  final vatY = top + usable * 0.885;
  final cy = top + usable * 0.47;
  final cx = W / 2;
  final fallDur = rm ? 0.16 : 0.32;
  final formDur = rm ? 0.34 : 0.44;

  final lines = <_GelLine>[];
  final starts = <double>[];
  var running = double.negativeInfinity;
  var prevMelt = double.negativeInfinity;
  for (var li = 0; li < layout.lines.length; li++) {
    final line = layout.lines[li];
    final words = <_GelWord>[];
    var minX = double.infinity, maxX = double.negativeInfinity;
    for (var wi = 0; wi < line.words.length; wi++) {
      final w = line.words[wi];
      final visible = w.shape.letters.where((l) => l.visible).toList();
      if (visible.isEmpty) continue;
      final o = layout.origin(line, w, cx, cy);
      minX = math.min(minX, o.dx);
      maxX = math.max(maxX, o.dx + w.width);
      final letters = <_GelLetter>[];
      for (var k = 0; k < visible.length; k++) {
        final g = visible[k];
        final (h0, h1, h2) = fxHash3(li, wi * 64 + k, 7, seed);
        final drip = _findDrip(g, fs);
        letters.add(_GelLetter(
          text: g.text,
          x0: g.x0,
          box: g.box,
          rise: w.width > 0 ? fxClamp01(g.box.center.dx / w.width) : 0,
          glint: _findGlint(g, fs),
          drip: drip,
          hangs: drip != null && h0 < (low ? 0.22 : 0.38),
          meltDelay: 0.03 * h1 +
              0.08 * fxClamp01((o.dx + g.box.center.dx - cx) / (W * 0.78) + 0.5) +
              0.09 * (line.rows - 1 - w.row) / math.max(line.rows - 1, 1),
          dripPeriod: 2.6 + 2.4 * h2,
          dripPhase: h0 * 7.3 + h1,
        ));
      }
      final (r0, r1, _) = fxHash3(li, wi, 3, seed);
      final globR = math.min(math.max(w.width * 0.19, fs * 0.22), fs * 0.40);
      // Wait for the previous line to start pouring away, but still form by the time it is sung.
      var fall = w.start - _formLead + (rm ? 0.2 : 0);
      fall = math.max(fall, math.min(prevMelt + 0.30, w.start - 0.36));
      words.add(_GelWord(
        text: w.text,
        start: w.start,
        end: w.end,
        ox: o.dx,
        oy: o.dy,
        width: w.width,
        letters: letters,
        fall: fall,
        land: fall + fallDur,
        globR: globR,
        dropX: o.dx + w.width / 2 + (r0 - 0.5) * 0.30 * w.width,
        phase: r1 * 6.283,
        seed: li * 131 + wi,
      ));
    }
    if (words.isEmpty) continue;
    final next = li + 1 < layout.lines.length ? layout.lines[li + 1].start : double.infinity;
    final lastStart = words.map((w) => w.start).reduce(math.max);
    double meltStart;
    if (next.isFinite && next - line.lastWordEnd < 4) {
      meltStart = math.min(math.max(next - 1.0, lastStart + 0.12), next - 0.6);
    } else {
      meltStart = math.max(line.lastWordEnd + 1.3, lastStart + 0.12);
    }
    meltStart = math.max(meltStart, words.map((w) => w.land).reduce(math.min) + 0.6);
    final meltDur = next.isFinite ? math.min(0.95, math.max(0.55, next + 0.05 - meltStart)) : 0.95;
    final begin = words.map((w) => w.fall).reduce(math.min) - _bulgeLead;
    running = math.max(running, begin);
    prevMelt = meltStart;
    starts.add(running);
    lines.add(_GelLine(
      words: words,
      begin: begin,
      meltStart: meltStart,
      meltDur: meltDur,
      cx: (minX + maxX) / 2,
      halfWidth: math.max(fs, (maxX - minX) / 2),
    ));
  }

  final rng = FxRandom(seed, 0x511AE);
  final dripCount = rm || low ? 4 : (full ? 7 : 6);
  final drips = <_CeilingDrip>[
    for (var i = 0; i < dripCount; i++)
      _CeilingDrip(
        (i + 0.2 + rng.range(0, 0.6)) / dripCount,
        rng.range(26, 42) * math.max(unit, 0.4),
        rng.range(0.9, 2.2) * ceilDepth,
        rng.range(3.4, 6.5),
        rng.unit(),
      ),
  ];
  final bubbleCount = low ? 3 : (full ? 7 : 5);
  final bubbles = <_VatBubble>[
    for (var i = 0; i < bubbleCount; i++)
      _VatBubble(
        (i + 0.15 + rng.range(0, 0.7)) / bubbleCount,
        rng.range(3, 8) * math.max(unit, 0.4),
        rng.range(2.6, 5.2),
        rng.unit(),
      ),
  ];

  return _SlimePrepared(
    lines: lines,
    starts: starts,
    drips: drips,
    bubbles: bubbles,
    pal: pal,
    font: font,
    W: W,
    H: H,
    top: top,
    cy: cy,
    unit: unit,
    fontSize: fs,
    baseline: baseline,
    ceilY: ceilY,
    ceilAmp: ceilDepth * 0.26,
    vatY: vatY,
    vatAmp: math.max(2, usable * 0.006),
    rimW: math.max(1.0, fs * 0.034),
    fallDur: fallDur,
    formDur: formDur,
    reduceMotion: rm,
    lowPower: low,
  );
}

/// A wet highlight inside the letter's upper body (Swift `findGlint` samples the outline; here
/// the ink box stands in for it).
Offset? _findGlint(GlyphLetter g, double fs) {
  final b = g.box;
  if (b.height < fs * 0.3 || b.width < fs * 0.12) return null;
  final fx = b.width < fs * 0.3 ? 0.5 : 0.26;
  return Offset(b.left + b.width * fx, b.top + b.height * 0.22);
}

/// A point on the letter's bottom a drip can hang from: centred, or on a leg for letters that
/// stand on two (Swift `findDrip`).
Offset? _findDrip(GlyphLetter g, double fs) {
  final b = g.box;
  if (b.width < fs * 0.08) return null;
  const legs = 'hmnkrpxAHKMNRXW';
  final f = legs.contains(g.text) ? 0.18 : 0.5;
  return Offset(b.left + b.width * f, b.bottom - fs * 0.05);
}

// MARK: - Shapes

/// A drip hanging from (x, y): a neck narrowing to a round bulb whose centre is `length` below.
Path _dripShape(double x, double y, double neck, double length, double bulb) {
  final p = Path();
  final r = math.max(bulb, 0.2);
  final l = math.max(length, 0.0);
  final by = y + l;
  final waist = math.min(neck * 0.5, r) * 0.62;
  p.moveTo(x - neck / 2, y);
  p.cubicTo(x - waist, y + l * 0.45, x - r, by - r * 0.9, x - r, by);
  p.cubicTo(x - r, by + r * 0.55, x - r * 0.55, by + r, x, by + r);
  p.cubicTo(x + r * 0.55, by + r, x + r, by + r * 0.55, x + r, by);
  p.cubicTo(x + r, by - r * 0.9, x + waist, y + l * 0.45, x + neck / 2, y);
  p.close();
  return p;
}

/// A falling drop: round bottom, a tail pointing up.
Path _teardrop(Offset c, double rx, double ry, double tail) {
  final p = Path();
  final tip = Offset(c.dx, c.dy - ry - tail);
  p.moveTo(tip.dx, tip.dy);
  p.cubicTo(c.dx - rx * 0.22, c.dy - ry - tail * 0.45, c.dx - rx, c.dy - ry * 0.75, c.dx - rx, c.dy);
  p.cubicTo(c.dx - rx, c.dy + ry * 0.55, c.dx - rx * 0.55, c.dy + ry, c.dx, c.dy + ry);
  p.cubicTo(c.dx + rx * 0.55, c.dy + ry, c.dx + rx, c.dy + ry * 0.55, c.dx + rx, c.dy);
  p.cubicTo(c.dx + rx, c.dy - ry * 0.75, c.dx + rx * 0.22, c.dy - ry - tail * 0.45, tip.dx, tip.dy);
  p.close();
  return p;
}

/// A strand of goo between two points, `w0`/`w1` thick at its ends and pinched to `pinch` of
/// that in the middle (0: about to snap).
Path _strand(double x0, double y0, double x1, double y1, double w0, double w1, double pinch, {bool horizontal = false}) {
  final p = Path();
  final mx = (x0 + x1) / 2, my = (y0 + y1) / 2;
  final hm = (w0 + w1) / 4 * math.max(0.0, pinch); // half-width at the middle
  final k = (w0 + w1) / 4 - 2 * hm;
  if (horizontal) {
    p.moveTo(x0, y0 - w0 / 2);
    p.quadraticBezierTo(mx, my + k, x1, y1 - w1 / 2);
    p.lineTo(x1, y1 + w1 / 2);
    p.quadraticBezierTo(mx, my - k, x0, y0 + w0 / 2);
  } else {
    p.moveTo(x0 - w0 / 2, y0);
    p.quadraticBezierTo(mx + k, my, x1 - w1 / 2, y1);
    p.lineTo(x1 + w1 / 2, y1);
    p.quadraticBezierTo(mx - k, my, x0 + w0 / 2, y0);
  }
  p.close();
  return p;
}

Rect _ell(double cx, double cy, double rx, double ry) => Rect.fromLTRB(cx - rx, cy - ry, cx + rx, cy + ry);

// MARK: - Painting

/// Something drawn as text under `world = local * (sx, sy) + (tx, ty)`.
class _Piece {
  const _Piece(this.text, this.x0, this.sx, this.sy, this.tx, this.ty, {this.extra, this.alpha = 1});

  final String text;
  final double x0;
  final double sx, sy, tx, ty;
  final Path? extra; // in local coordinates (a drip attached to a melting letter)
  final double alpha;

  Offset map(Offset p) => Offset(p.dx * sx + tx, p.dy * sy + ty);
}

class _SlimePainter extends CustomPainter {
  _SlimePainter(this.p, this.t);

  final _SlimePrepared p;
  final double t;

  @override
  bool shouldRepaint(covariant _SlimePainter old) => old.p != p || old.t != t;

  @override
  void paint(Canvas canvas, Size size) {
    _backdrop(canvas);
    final visible = _visibleLines();
    _drawCeilingDroplets(canvas);
    final splash = Path();
    var hasSplash = false;
    for (final li in visible) {
      hasSplash = _drawLine(canvas, p.lines[li], splash) || hasSplash;
    }
    if (hasSplash) {
      canvas.drawPath(
        splash,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = p.rimW * 0.9
          ..color = p.pal.rim,
      );
      canvas.drawPath(splash, Paint()..color = p.pal.unlit);
    }
    _drawCeiling(canvas);
    _drawVat(canvas);
  }

  // MARK: Backdrop

  void _backdrop(Canvas canvas) {
    final pal = p.pal;
    final W = p.W, H = p.H;
    const black = Color(0xFF000000);
    final lightBg = pal.lightBackdrop;
    final topC = lightBg ? fxMix(pal.deep, pal.surface, 0.3) : fxMix(pal.deep, black, 0.25);
    final midC = lightBg ? pal.deep : fxMix(pal.surface, pal.deep, 0.45);
    final botC = lightBg ? fxMix(pal.deep, pal.surface, 0.4) : fxMix(pal.deep, black, 0.15);
    final rect = Rect.fromLTWH(0, 0, W, H);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [topC, midC, botC],
          stops: const [0, 0.5, 1],
        ).createShader(rect),
    );
    // A soft album-coloured glow behind the lyrics.
    final glowA = lightBg ? 0.05 : 0.11;
    fxEllipseGlow(canvas, Offset(W / 2, p.cy), W * 0.52, W * 0.52 * 0.62,
        [fxAlpha(pal.goo, glowA), fxAlpha(pal.goo, glowA * 0.35), fxAlpha(pal.goo, 0)],
        stops: const [0, 0.55, 1]);
    // Vignette.
    if (!lightBg) {
      canvas.save();
      canvas.translate(W / 2, H / 2);
      canvas.scale(1, H / W);
      final r = W * 0.78;
      canvas.drawRect(
        Rect.fromLTRB(-W, -W, W, W),
        Paint()
          ..shader = RadialGradient(
            colors: const [Color(0x00000000), Color(0x00000000), Color(0x6B000000)],
            stops: const [0, 0.36 / 0.78, 1],
          ).createShader(Rect.fromCircle(center: Offset.zero, radius: r)),
      );
      canvas.restore();
    }
  }

  List<int> _visibleLines() {
    final i = fxLastIndex(p.starts, t);
    if (i < 0) return const [];
    return [
      for (var j = math.max(0, i - 3); j <= i; j++)
        if (t < p.lines[j].gone) j,
    ];
  }

  // MARK: Lyrics

  /// Draws one line; returns whether it added splash drops.
  bool _drawLine(Canvas canvas, _GelLine line, Path splash) {
    final melting = t >= line.meltStart;
    final pieces = <_Piece>[];
    final glints = <(_Piece, Offset, double, double)>[]; // piece, local point, radius scale, alpha
    final bands = <(_Piece, double, double)>[]; // piece, shade alpha, spec alpha
    var splashed = false;
    final fx = !p.lowPower && !p.reduceMotion;
    for (final w in line.words) {
      if (melting) {
        if (w.land + 0.1 < line.meltStart) {
          _drawMelting(canvas, line, w, pieces, bands, glints);
          if (fx) splashed = _addVatSplash(splash, line, w) || splashed;
        }
        continue;
      }
      if (t < w.fall - _bulgeLead) continue;
      if (t < w.land) {
        _drawGlob(canvas, w);
      } else if (t < w.land + _settle) {
        _drawForming(canvas, w, bands, glints);
        if (fx) splashed = _addSplash(splash, w) || splashed;
      } else {
        _drawHeld(canvas, w, bands, glints);
      }
    }
    _drawBands(canvas, bands);
    if (glints.isNotEmpty) {
      final gr = p.fontSize * 0.034;
      for (final (piece, at, rs, a) in glints) {
        final c = piece.map(at);
        final r = gr * rs;
        canvas.drawOval(_ell(c.dx, c.dy, r * 1.25, r * 0.85), Paint()..color = fxAlpha(p.pal.spec, a));
      }
    }
    return splashed;
  }

  /// How strongly a word is being sung (0...1).
  double _activity(_GelWord w) =>
      fxSmoothstep(w.start - 0.06, w.start + 0.08, t) * (1 - fxSmoothstep(w.end, w.end + 0.40, t));

  Color _bodyColor(_GelWord w, double at) {
    final prog = fxClamp01((at - w.start) / math.max(w.end - w.start, 0.1));
    final act = fxSmoothstep(w.start - 0.06, w.start + 0.08, at) * (1 - fxSmoothstep(w.end, w.end + 0.40, at));
    final lit = fxMix(p.pal.lit, p.pal.hot, act);
    return fxMix(p.pal.unlit, lit, prog);
  }

  /// One pass over pieces and world paths: a fill and/or a stroke [stroke] points wide in world
  /// space (divided into the piece's own scale by [div]).
  void _pass(
    Canvas canvas,
    List<_Piece> pieces,
    Path? world, {
    required Color color,
    Offset offset = Offset.zero,
    bool fill = true,
    double? stroke,
    double Function(double sx, double sy)? div,
  }) {
    final font = p.font;
    for (final x in pieces) {
      final c = fxAlpha(color, color.a * x.alpha);
      canvas.save();
      canvas.translate(x.tx + offset.dx, x.ty + offset.dy);
      canvas.scale(x.sx, x.sy);
      final ls = stroke == null ? null : stroke / (div ?? math.max)(x.sx.abs(), x.sy.abs()).clamp(0.04, 100.0);
      if (fill) paintGlyphText(canvas, x.text, font, Offset(x.x0, 0), p.baseline, color: c);
      if (ls != null && ls > 0.3) paintGlyphText(canvas, x.text, font, Offset(x.x0, 0), p.baseline, color: c, stroke: ls);
      final e = x.extra;
      if (e != null) {
        if (fill) canvas.drawPath(e, Paint()..color = c);
        if (ls != null && ls > 0.3) {
          canvas.drawPath(
            e,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = ls
              ..strokeJoin = StrokeJoin.round
              ..strokeCap = StrokeCap.round
              ..color = c,
          );
        }
      }
      canvas.restore();
    }
    if (world != null) {
      final path = offset == Offset.zero ? world : world.shift(offset);
      if (fill) canvas.drawPath(path, Paint()..color = color);
      if (stroke != null && stroke > 0.3) {
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke
            ..strokeJoin = StrokeJoin.round
            ..strokeCap = StrokeCap.round
            ..color = color,
        );
      }
    }
  }

  /// The gel's darker band inside every bottom edge and its specular streak a little inside
  /// every top edge, for a whole line at once (masked text: letter minus a shifted copy).
  void _drawBands(Canvas canvas, List<(_Piece, double, double)> bands) {
    if (bands.isEmpty) return;
    final fs = p.fontSize, font = p.font, b = p.baseline;
    final bounds = Rect.fromLTWH(0, 0, p.W, p.H);
    void each(void Function(_Piece x) f) {
      for (final (x, _, _) in bands) {
        canvas.save();
        canvas.translate(x.tx, x.ty);
        canvas.scale(x.sx, x.sy);
        f(x);
        canvas.restore();
      }
    }

    const mask = Color(0xFF000000);
    // Shade: the letter minus itself shifted up.
    if (bands.any((e) => e.$2 > 0.01)) {
      canvas.saveLayer(bounds, Paint());
      for (final (x, a, _) in bands) {
        if (a <= 0.01) continue;
        canvas.save();
        canvas.translate(x.tx, x.ty);
        canvas.scale(x.sx, x.sy);
        paintGlyphText(canvas, x.text, font, Offset(x.x0, 0), b, color: fxAlpha(p.pal.shade, a));
        canvas.restore();
      }
      each((x) => paintGlyphText(canvas, x.text, font, Offset(x.x0, -fs * 0.072), b, color: mask, blend: BlendMode.dstOut));
      canvas.restore();
    }
    // Spec: a band from the letter shifted down by d, minus it shifted by d + k, inside the letter.
    if (bands.any((e) => e.$3 > 0.01)) {
      final d = fs * 0.032, k = fs * 0.058;
      canvas.saveLayer(bounds, Paint());
      for (final (x, _, a) in bands) {
        if (a <= 0.01) continue;
        canvas.save();
        canvas.translate(x.tx, x.ty);
        canvas.scale(x.sx, x.sy);
        paintGlyphText(canvas, x.text, font, Offset(x.x0, d), b, color: fxAlpha(p.pal.spec, a));
        canvas.restore();
      }
      each((x) => paintGlyphText(canvas, x.text, font, Offset(x.x0, d + k), b, color: mask, blend: BlendMode.dstOut));
      canvas.saveLayer(bounds, Paint()..blendMode = BlendMode.dstIn);
      each((x) => paintGlyphText(canvas, x.text, font, Offset(x.x0, 0), b, color: mask));
      canvas.restore();
      canvas.restore();
    }
  }

  /// Fills a goo shape with a rim, a lighter core and a glint.
  void _gelBlob(Canvas canvas, Path body, Offset center, double rx, double ry, Color color, {double opacity = 1}) {
    final pal = p.pal;
    final rimW = math.max(1.6, 2.6 * p.unit);
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = rimW * 2
        ..strokeJoin = StrokeJoin.round
        ..color = fxAlpha(pal.rim, opacity),
    );
    canvas.drawPath(body, Paint()..color = fxAlpha(color, opacity));
    canvas.drawOval(Rect.fromLTWH(center.dx - rx * 0.78, center.dy - ry * 0.86, rx * 1.3, ry * 1.3),
        Paint()..color = fxAlpha(pal.light, 0.30 * opacity));
    canvas.drawOval(Rect.fromLTWH(center.dx - rx * 0.55, center.dy - ry * 0.62, rx * 0.46, ry * 0.30),
        Paint()..color = fxAlpha(pal.spec, 0.88 * opacity));
  }

  // A glob swelling on the ceiling, then falling with a strand that snaps.
  void _drawGlob(Canvas canvas, _GelWord w) {
    final pal = p.pal, r = w.globR;
    final cx = w.ox + w.width / 2;
    final landY = w.oy + p.baseline;
    if (p.reduceMotion) {
      // Reduced motion: the glob condenses just above its word.
      final k = fxSmoothstep(w.fall - _bulgeLead, w.land, t);
      final center = Offset(cx, landY - p.fontSize * 0.45 * (1 - k));
      final rr = r * (0.4 + 0.6 * k);
      _gelBlob(canvas, Path()..addOval(_ell(center.dx, center.dy, rr, rr)), center, rr, rr, pal.unlit, opacity: k);
      return;
    }
    final edge = _ceilingEdge(w.dropX);
    Path body;
    Offset center;
    double rx, ry;
    if (t < w.fall) {
      // Swelling drip on the ceiling.
      final b = fxSmoothstep(w.fall - _bulgeLead, w.fall, t);
      final br = r * (0.35 + 0.65 * b);
      final len = r * (0.15 + 1.15 * b);
      center = Offset(w.dropX, edge + len);
      body = _dripShape(w.dropX, edge - 4 * p.unit, r * (1.3 - 0.5 * b), len + 4 * p.unit, br);
      rx = br;
      ry = br;
    } else {
      final u = fxClamp01((t - w.fall) / p.fallDur);
      final y0 = edge + r * 1.3;
      final x = w.dropX + (cx - w.dropX) * fxSmoothstep(0, 1, u);
      final y = y0 + (landY - y0) * u * u;
      center = Offset(x, y);
      rx = r * (1 - 0.16 * u);
      ry = r * (1 + 0.34 * u);
      final tail = r * (0.5 + 0.9 * u);
      body = _teardrop(center, rx, ry, tail);
      // The strand back to the ceiling thins and snaps.
      const snap = 0.55;
      if (u < snap) {
        final k = u / snap;
        final topY = edge - 2;
        final botY = y - ry - tail * 0.7;
        if (botY > topY) {
          body.addPath(_strand(w.dropX, topY, x, botY, r * 0.85 * (1 - k * 0.6), r * 0.45 * (1 - k * 0.5), 1 - k), Offset.zero);
        }
      } else if (u < snap + 0.35) {
        // The upper stub springs back into the ceiling.
        final k = (u - snap) / 0.35;
        final len = r * 1.2 * (1 - easeOutCubicFx(k));
        body.addPath(_dripShape(w.dropX, edge - 2, r * 0.55, len, r * 0.18 * (1 - k)), Offset.zero);
      }
    }
    _gelBlob(canvas, body, center, rx, ry, pal.unlit);
  }

  // The puddle pulls itself up into letters.
  void _drawForming(Canvas canvas, _GelWord w, List<(_Piece, double, double)> bands,
      List<(_Piece, Offset, double, double)> glints) {
    final pal = p.pal, fs = p.fontSize;
    final rm = p.reduceMotion;
    final a = t - w.land;
    final spread = rm ? easeOutCubicFx(fxClamp01(a / 0.24)) : springFx(a, response: 0.34, damping: 0.50);
    const sx0 = 0.04;
    final sx = sx0 + (1 - sx0) * spread;
    final ax = w.ox + w.width / 2, ay = w.oy + p.baseline;
    final fw = fxClamp01(a / p.formDur);
    final sw0 = w.globR * 1.9;
    final sw = sw0 * (1 - fxSmoothstep(0.05, 1.0, fw));
    final bandA = fxSmoothstep(0.55, 1.0, fw);
    final glintA = fxSmoothstep(0.35, 0.85, fw);
    var syAvg = 0.0;
    final pieces = <_Piece>[];
    for (final l in w.letters) {
      final ai = a - 0.02 - 0.14 * l.rise;
      final ry = rm ? easeOutCubicFx(fxClamp01(ai / 0.28)) : springFx(ai, response: 0.40, damping: 0.46);
      final sy = 0.03 + 0.97 * ry;
      syAvg += sy;
      final piece = _Piece(l.text, l.x0, sx, sy, ax + (w.ox - ax) * sx, ay + (w.oy - ay) * sy);
      pieces.add(piece);
      if (glintA > 0.01 && l.glint != null) glints.add((piece, l.glint!, 1, 0.90 * glintA));
    }
    syAvg /= math.max(w.letters.length, 1);

    // Gooey bridges between neighbouring letters thin out and snap, and (because letters are
    // drawn as text here, not outlines) a puddle under them while they are still squashed.
    final world = Path();
    if (!p.lowPower && w.letters.length > 1) {
      final th = fs * 0.10 * (1 - fxSmoothstep(0.78, 0.97, fw));
      if (th > 0.4) {
        final pinch = 1 - fxSmoothstep(0.62, 0.90, fw);
        for (var i = 0; i < w.letters.length - 1; i++) {
          final l0 = w.letters[i], l1 = w.letters[i + 1];
          final x0 = l0.box.right - fs * 0.04;
          final x1 = l1.box.left + fs * 0.04;
          if (x1 <= x0 - fs * 0.02) continue;
          final yl = p.baseline - fs * 0.16;
          final pa = pieces[i].map(Offset(x0, yl));
          final pb = pieces[i + 1].map(Offset(x1, yl));
          world.addPath(_strand(pa.dx, pa.dy, pb.dx, pb.dy, th, th, pinch, horizontal: true), Offset.zero);
        }
      }
    }
    final puddle = sw * 0.5 * (1 - fxSmoothstep(0.05, 0.5, syAvg));
    if (puddle > 0.5) {
      final rx = sx * w.width / 2 + sw * 0.5;
      world.addOval(_ell(ax, ay - puddle * 0.3, rx, puddle));
    }

    final shadowOff = Offset(fs * 0.02, fs * 0.065);
    _pass(canvas, pieces, world, color: pal.shadow, offset: shadowOff, stroke: sw > 0.5 ? sw : null);
    _pass(canvas, pieces, world, color: pal.rim, fill: false, stroke: sw + p.rimW * 2);
    final col = _bodyColor(w, t);
    _pass(canvas, pieces, world, color: col, stroke: sw > 0.5 ? sw : null);
    // Lighter core while it is still goo.
    final gooey = sw0 > 0 ? sw / sw0 : 0.0;
    if (gooey > 0.08 && !p.lowPower) {
      final coreCol = fxMix(col, pal.light, 0.34 * gooey);
      _pass(canvas, pieces, world, color: coreCol, offset: Offset(-sw * 0.10, -sw * 0.16), stroke: sw * 0.42);
      // One big glint on the goo mass.
      final gr = fs * 0.034;
      final massW = sx * w.width + sw;
      final massTop = ay - syAvg * (p.baseline + fs * 0.36) - sw * 0.5;
      final gx = ax - massW * 0.32, gy = massTop + sw * 0.28 + fs * 0.05;
      final gw = math.min(massW * 0.22, fs * 0.5) * (0.6 + 0.4 * gooey), gh = math.max(gr * 1.6, sw * 0.16);
      canvas.drawOval(Rect.fromCenter(center: Offset(gx, gy), width: gw, height: gh),
          Paint()..color = fxAlpha(pal.spec, 0.80 * fxSmoothstep(0.08, 0.4, gooey)));
    }
    if (bandA > 0.01) {
      for (final x in pieces) {
        bands.add((x, 0.55 * bandA, 0.55 * bandA));
      }
    }
  }

  bool _addSplash(Path path, _GelWord w) {
    final tau = t - w.land;
    const life = 0.46;
    if (tau <= 0.025 || tau >= life) return false;
    final fs = p.fontSize;
    // A crown of droplets thrown up and out of the top of the splat.
    final x0 = w.ox + w.width / 2, y0 = w.oy + p.baseline - w.globR * 0.8;
    final g = 3000 * p.unit;
    var any = false;
    for (var k = 0; k < 5; k++) {
      final (h0, h1, h2) = fxHash3(w.seed, k, 11, 0x5A1);
      final dir = k % 2 == 0 ? -1.0 : 1.0;
      final vx = dir * (0.25 + 0.75 * h0) * (w.width * 1.2 + fs * 2.4);
      final vy = -(520 + 420 * h1) * p.unit;
      final x = x0 + dir * w.globR * 0.5 + vx * tau;
      final y = y0 + vy * tau + 0.5 * g * tau * tau;
      final r = fs * (0.034 + 0.030 * h2) * (1 - 0.7 * tau / life);
      if (r <= 0.3) continue;
      path.addOval(Rect.fromLTWH(x - r, y - r * 1.15, r * 2, r * 2.3));
      any = true;
    }
    return any;
  }

  /// Goo thrown up where a melting word pours into the vat.
  bool _addVatSplash(Path path, _GelLine line, _GelWord w) {
    final mid = w.letters[w.letters.length ~/ 2];
    final hit = line.meltStart + line.meltDur * (mid.meltDelay + 0.58 * 0.80);
    final tau = t - hit;
    const life = 0.55;
    if (tau <= 0 || tau >= life) return false;
    final fs = p.fontSize;
    final g = 2800 * p.unit;
    for (var k = 0; k < 5; k++) {
      final (h0, h1, h2) = fxHash3(w.seed, k, 29, 0x7A7);
      final x0 = w.ox + w.width * (0.15 + 0.7 * h0);
      final vx = (h1 - 0.5) * 2 * (90 + 0.35 * w.width) * p.unit;
      final vy = -(300 + 380 * h2) * p.unit;
      final x = x0 + vx * tau;
      final y = p.vatY + vy * tau + 0.5 * g * tau * tau;
      final r = fs * (0.03 + 0.03 * h2) * (1 - 0.6 * tau / life);
      path.addOval(Rect.fromLTWH(x - r, y - r * 1.2, r * 2, r * 2.4));
    }
    return true;
  }

  // Glossy gel letters at rest.
  void _drawHeld(Canvas canvas, _GelWord w, List<(_Piece, double, double)> bands,
      List<(_Piece, Offset, double, double)> glints) {
    final pal = p.pal, fs = p.fontSize;
    final rm = p.reduceMotion;
    final act = _activity(w);
    final ax = w.ox + w.width / 2, ay = w.oy + p.baseline;
    var sx = 1.0, sy = 1.0;
    if (!rm) {
      final wob = 0.007 * math.sin(t * 2.2 + w.phase);
      sx += wob;
      sy -= wob;
      final age = t - w.start;
      if (age > 0 && age < 1.0) {
        final j = math.sin(age * 2 * math.pi * 4.2) * math.exp(-age / 0.15) * 0.11;
        sy *= 1 + j;
        sx *= 1 - j * 0.55;
      }
    }
    final swell = 1 + 0.05 * act;
    sx *= swell;
    sy *= swell;

    // Glow behind the word being sung.
    if (act > 0.01) {
      final rx = w.width / 2 + fs * 0.55;
      fxEllipseGlow(canvas, Offset(ax, w.oy), rx, fs * 0.85,
          [fxAlpha(pal.goo, (pal.lightBackdrop ? 0.12 : 0.30) * act), fxAlpha(pal.goo, 0)]);
    }

    final piece = _Piece(w.text, 0, sx, sy, ax + (w.ox - ax) * sx, ay + (w.oy - ay) * sy);

    // Resting drips (and the droplets they let go of), in word-local coordinates.
    final drips = Path(), drops = Path();
    var hasDrips = false, hasDrops = false;
    final grow = fxSmoothstep(0, 1.0, t - (w.land + p.formDur));
    if (grow > 0) {
      for (final l in w.letters) {
        final d = l.drip;
        if (!l.hangs || d == null) continue;
        final lmin = fs * 0.06, lmax = fs * 0.30;
        double len;
        var bulb = fs * 0.050;
        if (rm) {
          len = lmin + 0.4 * (lmax - lmin);
        } else {
          final cyc = fxFract(t / l.dripPeriod + l.dripPhase);
          if (cyc < 0.86) {
            len = lmin + (lmax - lmin) * math.pow(cyc / 0.86, 1.7);
            bulb *= 0.8 + 0.35 * cyc;
          } else {
            final k = fxSmoothstep(0.86, 0.95, cyc);
            len = lmax * 0.55 + (lmin - lmax * 0.55) * k;
            bulb *= 0.55 + 0.45 * k;
            final tau = (cyc - 0.86) * l.dripPeriod;
            final dy = lmax + 0.5 * 4200 * p.unit * tau * tau;
            final r = fs * 0.048;
            drops.addOval(Rect.fromLTWH(d.dx - r, d.dy + dy - r * 1.2, r * 2, r * 2.4));
            hasDrops = true;
          }
        }
        len *= grow;
        bulb *= 0.4 + 0.6 * grow;
        drips.addPath(_dripShape(d.dx, d.dy, fs * 0.085, len, bulb), Offset.zero);
        hasDrips = true;
      }
    }

    final prog = fxClamp01((t - w.start) / math.max(w.end - w.start, 0.1));
    final lit = fxMix(pal.lit, pal.hot, act);
    final solid = prog >= 1 ? lit : (prog <= 0 ? pal.unlit : fxMix(pal.unlit, lit, prog));

    canvas.save();
    canvas.translate(piece.tx, piece.ty);
    canvas.scale(sx, sy);
    final font = p.font, b = p.baseline;
    final off = Offset(fs * 0.02, fs * 0.065);
    paintGlyphText(canvas, w.text, font, off, b, color: pal.shadow);
    if (hasDrips) canvas.drawPath(drips.shift(off), Paint()..color = pal.shadow);
    paintGlyphText(canvas, w.text, font, Offset.zero, b, color: pal.rim, stroke: math.max(2.0, fs * 0.068));
    if (hasDrips) {
      canvas.drawPath(
        drips,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = p.rimW * 2
          ..strokeJoin = StrokeJoin.round
          ..color = pal.rim,
      );
    }
    if (prog <= 0 || prog >= 1) {
      paintGlyphText(canvas, w.text, font, Offset.zero, b, color: prog <= 0 ? pal.unlit : lit);
    } else {
      final f = math.min(0.2, 10 / math.max(w.width, 1));
      final shader = LinearGradient(
        colors: [lit, lit, pal.unlit, pal.unlit],
        stops: [0, math.max(0, prog - f), math.min(1, prog + f), 1],
      ).createShader(Rect.fromLTWH(0, -fs, math.max(w.width, 1), fs * 2));
      paintGlyphTextWith(canvas, w.text, font, Offset.zero, b, Paint()..shader = shader);
    }
    if (hasDrips) canvas.drawPath(drips, Paint()..color = solid);
    if (hasDrops) canvas.drawPath(drops, Paint()..color = solid);
    canvas.restore();

    bands.add((piece, 0.55, 0.55 + 0.15 * act));
    for (final l in w.letters) {
      if (l.glint != null) glints.add((piece, l.glint!, 1, 0.90));
    }
  }

  // The line melts and pours down into the vat.
  void _drawMelting(Canvas canvas, _GelLine line, _GelWord w, List<_Piece> all,
      List<(_Piece, double, double)> bands, List<(_Piece, Offset, double, double)> glints) {
    final pal = p.pal, fs = p.fontSize;
    final rm = p.reduceMotion;
    final dur = line.meltDur;
    final mt = t - line.meltStart;
    final mw = fxClamp01(mt / dur);
    final span = dur * 0.80;
    final sw = fs * (0.10 * fxSmoothstep(0.20, 0.60, mw) + 0.16 * fxSmoothstep(0.50, 0.90, mw));
    final bandA = 1 - fxSmoothstep(0.15, 0.55, mw);
    final fade = rm ? 1 - fxSmoothstep(0.35, 1.0, mw) : 1 - fxSmoothstep(0.9, 1.0, mw);
    if (fade <= 0.003) return;
    final g = 5200 * p.unit;
    final pieces = <_Piece>[];
    final drops = Path();
    var hasDrops = false;
    final glintA = 0.85 * (1 - fxSmoothstep(0.6, 1.0, mw));
    for (final l in w.letters) {
      final mi = fxClamp01((mt - l.meltDelay * dur) / span);
      final sag = fxSmoothstep(0, 0.45, mi);
      final fk = math.pow(fxClamp01((mi - 0.22) / 0.78), 2).toDouble();
      final lx = w.ox + l.box.center.dx, ly = w.oy + l.box.top;
      final dist = (p.vatY + fs * 0.7 - ly) * (rm ? 0.18 : 1);
      final sy = 1 + 0.42 * sag + (rm ? 0.2 : 1.15) * fk;
      final sx = 1 + 0.07 * sag - 0.30 * fk;
      final tx = lx + sx * (w.ox - lx), ty = ly + dist * fk + sy * (w.oy - ly);
      Path? extra;
      final d = l.drip;
      if (d != null) {
        // Drips stretch out of the sagging letter, then let go and fall ahead of it.
        const detach = 0.5;
        final len = fs * (0.06 + 0.55 * math.min(sag, fxSmoothstep(0, detach, mi)) * (mi < detach ? 1 : 0.45));
        extra = _dripShape(d.dx, d.dy, fs * 0.09, len, fs * 0.055);
        if (mi > detach && !rm && (l.dripPhase % 1) < 0.5) {
          final tau = (mi - detach) * span;
          final tip = Offset(d.dx * sx + tx, (d.dy + fs * 0.61) * sy + ty);
          final y = tip.dy + 0.5 * g * tau * tau;
          final r = fs * 0.062;
          drops.addPath(_teardrop(Offset(tip.dx, y), r, r * 1.1, r * 1.3), Offset.zero);
          hasDrops = true;
        }
      }
      final piece = _Piece(l.text, l.x0, sx, sy, tx, ty, extra: extra, alpha: fade);
      pieces.add(piece);
      if (l.glint != null) glints.add((piece, l.glint!, 1 + sw * 0.08 / (fs * 0.034), glintA * fade));
    }
    all.addAll(pieces);
    final col = _bodyColor(w, line.meltStart);
    double geo(double a, double b) => math.sqrt(a * b);
    final world = hasDrops ? drops : null;
    _pass(canvas, pieces, null, color: pal.shadow, offset: Offset(fs * 0.02, fs * 0.065), stroke: sw > 0.5 ? sw : null, div: geo);
    _pass(canvas, pieces, null, color: pal.rim, fill: false, stroke: sw + p.rimW * 2, div: geo);
    if (world != null) _pass(canvas, const [], world, color: fxAlpha(pal.rim, fade), fill: false, stroke: p.rimW * 2);
    _pass(canvas, pieces, world, color: col, stroke: sw > 0.5 ? sw : null, div: geo);
    if (sw > 1 && !p.lowPower) {
      final coreCol = fxMix(col, pal.light, 0.28 * fxSmoothstep(0.2, 0.6, mw));
      _pass(canvas, pieces, null, color: coreCol, offset: Offset(-sw * 0.10, -sw * 0.16), stroke: sw * 0.42, div: geo);
    }
    if (bandA > 0.01) {
      for (final x in pieces) {
        bands.add((x, 0.55 * bandA * fade, 0.55 * bandA * fade));
      }
    }
  }

  // MARK: Ceiling and vat

  double _ceilingEdge(double x) {
    final tw = p.reduceMotion ? 0.0 : t;
    final u = x / math.max(p.W, 1);
    // Slow swell plus sagging lobes, like a thick layer of goo on the ceiling.
    final lobe = math.sin(u * 43.0 + 0.6 * math.sin(u * 7.0 + tw * 0.21));
    final sag = lobe > 0 ? lobe * lobe : 0.0;
    return p.ceilY +
        p.ceilAmp * (0.45 * math.sin(u * 9.4 + tw * 0.45 + 1.3) + 0.25 * math.sin(u * 21.0 - tw * 0.32) + 0.9 * sag - 0.3);
  }

  void _drawCeiling(Canvas canvas) {
    final pal = p.pal, W = p.W, u = p.unit;
    const n = 72;
    final pts = <Offset>[for (var i = 0; i <= n; i++) Offset(W * i / n, _ceilingEdge(W * i / n))];
    final edge = Path();
    fxSmoothCurve(edge, pts, start: true);
    final band = Path()
      ..moveTo(-2, -2)
      ..lineTo(-2, pts[0].dy);
    fxSmoothCurve(band, pts, start: false);
    band
      ..lineTo(W + 2, pts[n].dy)
      ..lineTo(W + 2, -2)
      ..close();
    final glints = Path(), streaks = Path();
    for (final d in p.drips) {
      final x = d.x * W;
      final e = _ceilingEdge(x);
      double len;
      var bulb = d.neck * 0.36;
      if (p.reduceMotion) {
        len = d.length * 0.6;
      } else {
        final cyc = fxFract(t / d.period + d.phase);
        if (cyc < 0.88) {
          len = d.length * (0.25 + 0.75 * math.pow(cyc / 0.88, 1.6));
          bulb *= 0.8 + 0.3 * cyc;
        } else {
          final k = fxSmoothstep(0.88, 0.97, cyc);
          len = d.length * (0.55 - 0.30 * k);
          bulb *= 0.6 + 0.2 * k;
        }
      }
      final m = 6 * math.max(u, 0.5);
      band.addPath(_dripShape(x, e - m, d.neck, len + m, bulb), Offset.zero);
      glints.addOval(Rect.fromLTWH(x - bulb * 0.62, e + len - bulb * 0.62, bulb * 0.56, bulb * 0.42));
      streaks.moveTo(x - d.neck * 0.20, e + 2);
      streaks.quadraticBezierTo(x - d.neck * 0.12, e + len * 0.6, x - bulb * 0.55, e + len - bulb * 0.2);
    }
    final bottom = p.ceilY + p.ceilAmp * 2;
    canvas.drawPath(
      band,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [pal.ceilTop, pal.ceil],
        ).createShader(Rect.fromLTRB(0, p.top, W, math.max(bottom, p.top + 1))),
    );
    canvas.drawPath(
      edge.shift(Offset(0, -2.2 * math.max(u, 0.5))),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 2.2 * u)
        ..strokeCap = StrokeCap.round
        ..color = fxAlpha(pal.ceilEdge, 0.75),
    );
    canvas.drawPath(
      streaks,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 2.0 * u)
        ..strokeCap = StrokeCap.round
        ..color = fxAlpha(pal.ceilEdge, 0.45),
    );
    canvas.drawPath(glints, Paint()..color = fxAlpha(pal.spec, 0.6));
  }

  void _drawCeilingDroplets(Canvas canvas) {
    if (p.reduceMotion) return;
    final drops = Path();
    var any = false;
    final g = 3000 * p.unit;
    for (final d in p.drips) {
      final cyc = fxFract(t / d.period + d.phase);
      if (cyc < 0.88) continue;
      final tau = (cyc - 0.88) * d.period;
      final x = d.x * p.W;
      final y = _ceilingEdge(x) + d.length + 0.5 * g * tau * tau;
      if (y >= p.vatY + 20) continue;
      final r = d.neck * 0.24;
      drops.addOval(Rect.fromLTWH(x - r, y - r * 1.3, r * 2, r * 2.6));
      any = true;
    }
    if (any) canvas.drawPath(drops, Paint()..color = fxAlpha(p.pal.ceilEdge, 0.8));
  }

  void _drawVat(Canvas canvas) {
    final pal = p.pal, W = p.W, H = p.H, u = p.unit, fs = p.fontSize;
    final tw = p.reduceMotion ? 0.0 : t;
    // Lines that are melting (or just melted) make the vat reach up and ripple.
    final bumps = <(double, double, double)>[];
    final i = fxLastIndex(p.starts, t);
    if (i >= 0) {
      for (var j = math.max(0, i - 4); j <= i; j++) {
        final l = p.lines[j];
        final mt = t - l.meltStart;
        if (mt <= 0 || mt >= l.meltDur + 1.6) continue;
        final mw = mt / l.meltDur;
        var a = fs * 0.42 * fxSmoothstep(0.25, 0.85, mw);
        if (mw > 0.85) {
          final tau = mt - l.meltDur * 0.85;
          a = fs * 0.42 * math.exp(-tau / 0.30) * math.cos(tau * 2 * math.pi * 1.7);
        }
        if (p.reduceMotion) a *= 0.3;
        bumps.add((l.cx, l.halfWidth * 0.75 + fs, a));
      }
    }
    const n = 30;
    final pts = <Offset>[];
    for (var k = 0; k <= n; k++) {
      final x = W * k / n;
      final xu = x / math.max(W, 1);
      var y = p.vatY + p.vatAmp * (0.55 * math.sin(xu * 7.1 - tw * 0.6) + 0.45 * math.sin(xu * 15.3 + tw * 0.85 + 2));
      for (final (bc, sigma, amp) in bumps) {
        final d = (x - bc) / sigma;
        y -= amp * math.exp(-d * d);
      }
      pts.add(Offset(x, y));
    }
    final surface = Path();
    fxSmoothCurve(surface, pts, start: true);
    final vat = Path()
      ..moveTo(-2, H + 2)
      ..lineTo(-2, pts[0].dy);
    fxSmoothCurve(vat, pts, start: false);
    vat
      ..lineTo(W + 2, pts[n].dy)
      ..lineTo(W + 2, H + 2)
      ..close();
    canvas.drawPath(
      vat,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [pal.vat, pal.vatBottom],
        ).createShader(Rect.fromLTRB(0, p.vatY - p.vatAmp, W, math.max(H, p.vatY - p.vatAmp + 1))),
    );
    canvas.drawPath(
      surface.shift(Offset(0, 1.6 * math.max(u, 0.5))),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 2.0 * u)
        ..strokeCap = StrokeCap.round
        ..color = fxAlpha(pal.vatEdge, 0.70),
    );
    canvas.drawPath(
      surface.shift(Offset(0, 9 * math.max(u, 0.5))),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2, 7 * u)
        ..strokeCap = StrokeCap.round
        ..color = fxAlpha(pal.vatEdge, 0.10),
    );
    // Bubbles rising through the vat and popping at the surface.
    if (p.reduceMotion) return;
    final rings = Path();
    final depth = math.max(H - p.vatY, 10.0);
    for (final b in p.bubbles) {
      final cyc = fxFract(t / b.period + b.phase);
      final x = b.x * W;
      final surf = p.vatY + p.vatAmp * 0.5;
      if (cyc < 0.8) {
        final y = surf + depth * 0.85 * (1 - cyc / 0.8) + b.r;
        final r = b.r * (0.6 + 0.4 * cyc / 0.8);
        rings.addOval(_ell(x, y, r, r));
      } else {
        final k = (cyc - 0.8) / 0.2;
        final r = b.r * (1 + 0.5 * k);
        if (k < 0.7) rings.addOval(Rect.fromLTWH(x - r, surf - r * 0.9, r * 2, r * 1.6));
      }
    }
    canvas.drawPath(
      rings,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, 1.3 * u)
        ..color = fxAlpha(pal.vatEdge, 0.45),
    );
  }
}
