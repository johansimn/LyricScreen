import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../color_utils.dart';
import 'effect_stage.dart';
import 'fx_kit.dart';
import 'mac_kit.dart';

/// Departures, ported from MatrixFX.swift: a physical split-flap departures board. A black
/// anodised chassis with a smoked-glass window holds a lattice of card flaps; the lyric is set in
/// a 5x7 pixel face between a fixed DEPARTURES header and four fixed flight rows. Every letter
/// turns card by card in step with the voice; old lines fold away as the next line flips in.
class MatrixStage extends StatefulWidget {
  const MatrixStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  State<MatrixStage> createState() => _MatrixStageState();
}

/// The stage's picture and frame demand at song time t, for tests.
@visibleForTesting
({void Function(Canvas canvas, Size size, double t) paint, FrameDemand Function(double t) demand}) debugMatrixFrames(EffectStageArgs args) {
  final env = MacEnv.of(args);
  final board = _MatrixBoard.make(_matrixLayout(args, env), env);
  return (
    paint: (canvas, size, t) => _MatrixPainter(args.atTime(t), env, board, MacShownFrame()).paint(canvas, size),
    demand: (t) => board?.demand(t) ?? const FrameIdle(null),
  );
}

/// MatrixFX.options: the EffectBuilder layout the board is sized from (64 pt, the user's lyric
/// font), with MatrixFX.spans.
EffectLayout _matrixLayout(EffectStageArgs args, MacEnv env) {
  final lyrics = args.lyrics;
  final duration = args.duration ?? (lyrics.lines.isEmpty ? 0.0 : lyrics.lines.last.end + 4);
  return EffectLayout.build(
    MacTimeline.of(lyrics, duration),
    env,
    const FxOptions(baseSize: 64, wrap: 0.84, lineSpacing: 1.22),
    spans: _matrixSpans,
  );
}

/// MatrixFX.spans: each line's refresh scan, every word turning its cards and settling, and the
/// scan that clears a line before a gap.
List<EffectSpan> _matrixSpans(List<ELine> lines) {
  final out = <EffectSpan>[];
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    final d = _Scan.duration(lines, i);
    out.add(EffectSpan(l.start - d - 0.03, l.start + 0.06, 120));
    for (final w in l.words) {
      out.add(EffectSpan(w.start - 0.02, math.max(w.end, w.start + 0.1) + 0.8, 120));
    }
    if (_Scan.clears(lines, i)) out.add(EffectSpan(l.end - 0.03, l.end + _Scan.out + 0.06, 120));
  }
  return out;
}

class _MatrixStageState extends State<MatrixStage> {
  String? _key;
  _MatrixBoard? _board;
  final _shown = MacShownFrame();

  @override
  Widget build(BuildContext context) {
    final args = widget.args;
    final env = MacEnv.of(args);
    // The board is the same for the whole song (MatrixPlateCache): rebuilt only when the song
    // or anything the layout reads changes, not for a colour change.
    final key = '${identityHashCode(args.lyrics)}|${args.duration}|${env.canvas.width.toStringAsFixed(1)}x'
        '${env.canvas.height.toStringAsFixed(1)}|${env.font.name}|${env.sizeScale.toStringAsFixed(3)}|${env.fullScreen}|'
        '${env.reduceMotion}|${env.lowPower}|${env.seed}|${env.topInset.toStringAsFixed(1)}';
    if (key != _key) {
      _key = key;
      _board = _MatrixBoard.make(_matrixLayout(args, env), env);
    }
    return SizedBox(
      width: args.canvas.width,
      height: args.canvas.height,
      child: RepaintBoundary(
        child: CustomPaint(painter: _MatrixPainter(args, env, _board, _shown)),
      ),
    );
  }
}

class _MatrixPainter extends CustomPainter {
  _MatrixPainter(this.args, this.env, this.board, this.shown);

  final EffectStageArgs args;
  final MacEnv env;
  final _MatrixBoard? board;
  final MacShownFrame shown;

  @override
  void paint(Canvas canvas, Size size) {
    final t = args.time;
    shown.t = t;
    final b = board;
    if (b == null) return;
    final pal = _MatrixPalette(env);
    canvas.drawPicture(b.plate(pal));

    // Every cell is a physical split-flap. Claims are built oldest-to-newest so a new line takes
    // over a cell from the old one; the old face stays visible until its flap turns.
    final claims = b.claims(t);
    final flipDuration = env.reduceMotion ? 0.10 : 0.18;
    final lit = Path();
    final hot = Path();
    final flips = <_FlipCell>[];
    // Only the cells of the current and trailing lyrics, in stable row order.
    for (final index in claims.keys.toList()..sort()) {
      final claim = claims[index]!;
      final row = index ~/ b.cols, col = index % b.cols;
      final now = t >= claim.on && t < claim.off;
      final before = (t - flipDuration) >= claim.on && (t - flipDuration) < claim.off;
      final change = now ? claim.on : claim.off;
      final age = t - change;
      final flipping = age >= 0 && age < flipDuration && now != before;
      if (!now && !flipping) continue;
      final rect = b.flapRect(col, row);
      if (flipping) {
        final progress = clamp01(age / flipDuration);
        final angle = math.pi * Ease.outBack(progress);
        final jitter = (hash3(col, row, (t * 60).truncate(), b.seed).$1 - 0.5) * b.pitch * 0.035;
        flips.add(_FlipCell(rect: rect, angle: angle, oldLit: before, newLit: now, jitter: jitter));
      } else if (now) {
        lit.addRRect(RRect.fromRectAndRadius(rect, Radius.circular(b.pitch * 0.18)));
        final inset = b.pitch * 0.20;
        hot.addRRect(RRect.fromRectAndRadius(
          Rect.fromLTRB(rect.left + inset, rect.top + inset * 1.25, rect.right - inset, rect.bottom - inset * 1.25),
          Radius.circular(b.pitch * 0.10),
        ));
      }
    }
    b.drawFlaps(canvas, pal, lit, hot, flips, claims.isNotEmpty);
    b.drawGlass(canvas, pal);
  }

  @override
  bool shouldRepaint(covariant _MatrixPainter oldDelegate) {
    if (!identical(oldDelegate.board, board) ||
        oldDelegate.args.lineIndex != args.lineIndex ||
        !identical(oldDelegate.args.lyrics, args.lyrics) ||
        oldDelegate.args.canvas != args.canvas ||
        oldDelegate.args.colors != args.colors ||
        oldDelegate.args.albumBackground != args.albumBackground ||
        oldDelegate.env.key != env.key) {
      return true;
    }
    final b = board;
    if (b == null) return false;
    // The Mac's frame driver: sleep while the Effects demand over MatrixFX.spans says nothing moves.
    final last = shown.t;
    return last == null || macDemandDue(b.demand, env.reduceMotion, last, args.time);
  }
}

// MARK: - Line refresh

abstract final class _Scan {
  static const out = 0.3;

  /// The refresh scan of line i: 0.3 s, shortened so it never starts before the previous line's
  /// last word has been sung (it always ends exactly on the line's start).
  static double duration(List<ELine> lines, int i) {
    if (i <= 0 || lines[i - 1].words.isEmpty) return 0.3;
    final last = lines[i - 1].words.last;
    return math.min(0.3, math.max(0.06, (lines[i].start - last.start) * 0.5));
  }

  /// A line followed by a long instrumental gap is scanned off at its end (otherwise the next
  /// line's refresh replaces it).
  static bool clears(List<ELine> lines, int i) => i + 1 >= lines.length || lines[i].end < lines[i + 1].start - 1e-6;
}

// MARK: - Colour

class _MatrixPalette {
  _MatrixPalette._(this.key, this.led, this.hot, this.off, this.back, this.edge, this.frameTop, this.frameBottom, this.glass, this.screw);

  factory _MatrixPalette(MacEnv env) {
    final c = env.colors.highlight;
    final mx = math.max(c.r, math.max(c.g, c.b)), mn = math.min(c.r, math.min(c.g, c.b));
    final s = mx > 0 ? (mx - mn) / mx : 0.0;
    RGBA led;
    if (s < 0.16) {
      led = const RGBA(1, 0.93, 0.80); // warm white lamps
    } else {
      led = c.saturated(0.55, value: 1);
      final sat = math.max(led.r, math.max(led.g, led.b)) - math.min(led.r, math.min(led.g, led.b));
      if (sat > 0.92) led = led.mix(const RGBA(1, 1, 1), (sat - 0.92) * 0.6); // never neon-pure
    }
    // Dark hues (deep blue, red) still have to read on a black panel.
    final lum = led.luminance;
    if (lum < 0.42) led = led.mix(const RGBA(1, 1, 1), (0.42 - lum) / (1 - lum));
    led = RGBA(led.r, led.g, led.b, 1);
    final text = env.colors.text;
    final tint = RGBA(text.r, text.g, text.b, 1);
    final hot = led.mix(tint.mix(const RGBA(1, 1, 1), 0.5), 0.62);
    final off = const RGBA(0.062, 0.061, 0.066).mix(led, 0.035);
    final back = const RGBA(0.018, 0.018, 0.021).mix(led, 0.018);
    const edge = RGBA(0.012, 0.012, 0.014);
    final album = env.album;
    final ambient = album?.light ?? const RGBA(0.5, 0.5, 0.52);
    final frameTop = const RGBA(0.165, 0.165, 0.172).mix(ambient, 0.08);
    final frameBottom = const RGBA(0.052, 0.052, 0.056).mix(album?.shadow ?? const RGBA(0, 0, 0), 0.10);
    final glass = const RGBA(0.62, 0.68, 0.78).mix(ambient, 0.16);
    final screw = const RGBA(0.30, 0.30, 0.32).mix(ambient, 0.10);
    return _MatrixPalette._('${c.argb}|${text.argb}|${album?.light.argb}|${album?.shadow.argb}', led, hot, off, back, edge, frameTop,
        frameBottom, glass, screw);
  }

  final String key;
  final RGBA led; // the lit flap face
  final RGBA hot; // the over-driven centre of a lit flap
  final RGBA off; // an unlit flap face
  final RGBA back; // the back of a flap, seen mid-turn
  final RGBA edge; // the flap's cut edge and hinge shadow
  final RGBA frameTop, frameBottom;
  final RGBA glass;
  final RGBA screw;
}

/// One cell's current claim: when it turns on, when it turns off, and which line owns it.
class _BoardClaim {
  const _BoardClaim({required this.on, required this.off, required this.line});
  final double on;
  final double off;
  final int line;
}

/// A flap caught mid-turn. [angle] runs 0...pi: old face at 0, new face at pi.
class _FlipCell {
  const _FlipCell({required this.rect, required this.angle, required this.oldLit, required this.newLit, required this.jitter});
  final Rect rect;
  final double angle;
  final bool oldLit;
  final bool newLit;
  final double jitter;
}

/// A top-to-bottom gradient over [r]; without [stops] the colours are evenly spaced, as SwiftUI's
/// `Gradient(colors:)`.
Shader _vertical(Rect r, List<RGBA> colors, [List<double>? stops]) => ui.Gradient.linear(Offset(0, r.top), Offset(0, r.bottom),
    [for (final c in colors) c.color], stops ?? [for (var i = 0; i < colors.length; i++) i / (colors.length - 1)]);

Paint _strokePaint(Color c, double width) => Paint()
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..color = c;

const _white = RGBA(1, 1, 1);
const _black = RGBA(0, 0, 0);

// MARK: - The board

class _MatrixBoard {
  _MatrixBoard._({
    required this.p,
    required this.reduceMotion,
    required this.pitch,
    required this.cols,
    required this.rows,
    required this.slots,
    required this.originX,
    required this.originY,
    required this.window,
    required this.frame,
    required this.bezel,
    required this.lyricAreaRows,
  });

  final EffectLayout p;
  final bool reduceMotion;
  final double pitch;
  final int cols, rows, slots;
  final double originX, originY; // centre of cell (0, 0)
  final Rect window;
  final Rect frame;
  final double bezel;
  final int lyricAreaRows; // rows reserved for the lyric slot(s)
  late final List<List<_PlacedWord>> placements = [for (final l in p.lines) _Layout.place(l, this)];

  /// A slot is 10 rows (accent row, 7 cap rows, 2 descender rows) plus one row of space.
  static const slotStride = 11;
  static const margin = 3; // columns kept clear at each side
  static const headerRows = 12; // fixed DEPARTURES header strip
  static const footerRows = 44; // fixed four-row flight strip

  int get lyricTop => headerRows; // first row of the lyric zone (below the fixed header)
  int get footerTop => headerRows + lyricAreaRows; // first row of the fixed destination strip
  int get seed => p.seed;

  /// The panel is the same for the whole song: sized from the canvas and the longest wrapped line
  /// (MatrixFX's Board.make). Null when the canvas is too small for a board.
  static _MatrixBoard? make(EffectLayout p, MacEnv env) {
    final top = env.topInset;
    final availH = (p.H - top) * 0.9;
    final maxW = p.W * (env.fullScreen ? 0.86 : 0.9);
    // Battery Saver / Reduce Motion (and gallery tiles) use a slightly coarser flap grid, keeping
    // the same crisp 5x7 letters while cutting cell count and per-frame cost by about a third.
    var pitch = p.fontSize * 0.112 * (env.fullScreen ? 1.22 : 1) * ((env.lowPower || env.reduceMotion) ? 1.18 : 1);
    // Reserve space for the full header and all four codes even at large text sizes.
    final pitchLimit = math.max(0.5, (maxW - 6) / 72);
    pitch = math.min(pitch, pitchLimit);
    for (var attempt = 0; attempt < 12; attempt++) {
      final pr = math.min(pitchLimit, pitch >= 3 ? pitch.roundToDouble() : math.max(pitch, 0.5));
      final bezel = math.max((pr * 1.6).roundToDouble(), 3.0);
      final cols = ((maxW - bezel * 2) / pr).truncate();
      if (cols <= 12) return null;
      final slots = math.min(6, math.max(1, _Layout.maxRows(p, cols - margin * 2)));
      final lyricRows = slots * slotStride + 1;
      final rows = headerRows + lyricRows + footerRows;
      final h = rows * pr + bezel * 2;
      if (h <= availH || attempt == 11 || pr <= 0.5) {
        final ww = cols * pr, wh = rows * pr;
        final cx = p.W / 2, cy = top + (p.H - top) * 0.5; // p.centreY(env)
        final win = Rect.fromLTWH((cx - ww / 2).roundToDouble(), (cy - wh / 2).roundToDouble(), ww, wh);
        return _MatrixBoard._(
          p: p,
          reduceMotion: env.reduceMotion,
          pitch: pr,
          cols: cols,
          rows: rows,
          slots: slots,
          originX: win.left + pr / 2,
          originY: win.top + pr / 2,
          window: win,
          frame: win.inflate(bezel),
          bezel: bezel,
          lyricAreaRows: lyricRows,
        );
      }
      pitch = math.min(pitch * 0.88, pr * (availH - bezel * 2) / rows);
    }
    return null;
  }

  /// EffectsStyle.demand for Departures: its spans, no ambient floor.
  FrameDemand demand(double t) => EffectTiming.demand(p, t, reduceMotion: reduceMotion);

  Rect flapRect(int col, int row) {
    final cx = originX + col * pitch, cy = originY + row * pitch;
    final w = pitch * 0.78, h = pitch * 0.72;
    return Rect.fromLTWH(cx - w / 2, cy - h / 2, w, h);
  }

  /// The newest claim for every board cell. Old lines stay claimed until their end so their flaps
  /// can turn off; a newer line overwrites the same cell and keeps it lit.
  Map<int, _BoardClaim> claims(double t) {
    final newest = p.line(t);
    if (newest < 0) return const {};
    final out = <int, _BoardClaim>{};
    for (var li = math.max(0, newest - 2); li <= newest; li++) {
      final line = p.lines[li];
      final d = _Scan.duration(p.lines, li);
      if (!(t < line.end + 0.18)) continue;
      for (final pw in placements[li]) {
        final word = line.words[pw.word];
        if (word.start > t) continue;
        final n = math.max(pw.width, 1);
        final dur = math.min(0.32, math.max(0.0, word.end - word.start - 0.05));
        for (final dot in pw.dots) {
          final bc = pw.col + dot.c;
          final br = pw.row + dot.r;
          if (bc < 0 || bc >= cols || br < lyricTop || br >= footerTop) continue;
          final frac = n <= 2 ? 0.0 : math.max(0, dot.c - 1) / (n - 2);
          final wordOn = word.start + frac * dur * 0.92;
          final scanOn = line.start - d + d * (bc + 1) / cols;
          final on = math.max(wordOn, scanOn);
          if (on > t) continue;
          out[br * cols + bc] = _BoardClaim(on: on, off: line.end, line: li);
        }
      }
    }
    return out;
  }

  // MARK: Static plate

  String? _plateKey;
  ui.Picture? _plate;

  /// The chassis and unlit flap grid do not change over a song: recorded once per palette, so
  /// every frame only draws the moving flaps, light and glass (MatrixPlateCache).
  ui.Picture plate(_MatrixPalette pal) {
    final hit = _plate;
    if (hit != null && _plateKey == pal.key) return hit;
    hit?.dispose();
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    drawChassis(canvas, pal);
    drawFlapGrid(canvas, pal);
    _plateKey = pal.key;
    return _plate = rec.endRecording();
  }

  // MARK: Chassis

  void drawChassis(Canvas canvas, _MatrixPalette pal) {
    final u = p.unit;
    final hair = math.max(u, 0.5);
    final outer = macContinuousRect(frame, bezel * 1.05);
    final win = macContinuousRect(window, math.max(pitch * 0.45, 1));
    // Contact and ambient shadow under the board.
    canvas.drawPath(outer.shift(Offset(0, 12 * u)), macGlow(const Color(0x9E000000), 26 * u));
    canvas.drawPath(outer, macFill(const Color(0xFF000000)));
    // Anodised frame, lit from above.
    canvas.drawPath(outer, Paint()..shader = _vertical(frame, [pal.frameTop, pal.frameBottom]));
    // Chamfer catching the light on the top edge, fading down the sides.
    canvas.drawPath(
      macContinuousRect(frame.deflate(hair * 0.5), bezel * 1.05 - hair * 0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = hair
        ..shader = _vertical(frame, [_white.alpha(0.24), _white.alpha(0.055), _white.alpha(0.018)], const [0, 0.35, 1]),
    );
    // A second, inner chamfer gives the extrusion a real edge.
    canvas.drawPath(macContinuousRect(frame.deflate(bezel * 0.22), bezel * 0.82), _strokePaint(_black.alpha(0.38).color, math.max(hair * 1.2, 1)));
    // The window: a step down into the black housing.
    canvas.drawPath(win, macFill(const RGBA(0.008, 0.008, 0.010).color));
    canvas.drawPath(win, _strokePaint(_black.alpha(0.92).color, 2 * hair));
    // Lower lip of the opening catches a little light.
    canvas.drawPath(
      macContinuousRect(window.inflate(hair * 1.5), math.max(pitch * 0.45, 1) + hair * 1.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = hair
        ..shader = _vertical(window, [_white.alpha(0), _white.alpha(0.10)]),
    );
    // Four recessed screws, each with a machined slot and a tiny specular.
    final sr = math.max(bezel * 0.20, 2.2);
    final inset = bezel * 0.48;
    for (final c in [
      Offset(frame.left + inset, frame.top + inset),
      Offset(frame.right - inset, frame.top + inset),
      Offset(frame.left + inset, frame.bottom - inset),
      Offset(frame.right - inset, frame.bottom - inset),
    ]) {
      final screw = Rect.fromCircle(center: c, radius: sr);
      canvas.drawOval(screw, macFill(pal.edge.color));
      canvas.drawOval(screw, _strokePaint(pal.screw.color, math.max(hair * 0.8, 0.8)));
      canvas.drawLine(Offset(c.dx - sr * 0.55, c.dy), Offset(c.dx + sr * 0.55, c.dy), _strokePaint(_black.alpha(0.72).color, math.max(hair * 0.7, 0.7)));
      canvas.drawOval(Rect.fromLTWH(c.dx - sr * 0.22, c.dy - sr * 0.28, sr * 0.22, sr * 0.22), macFill(_white.alpha(0.16).color));
    }
    // A shallow machined groove under the glass (the departures-board labels live inside the
    // display itself).
    if (bezel > 8) {
      final groove = Rect.fromLTWH(frame.center.dx - bezel * 1.6, frame.bottom - bezel * 0.56, bezel * 3.2, math.max(1.2, bezel * 0.08));
      canvas.drawPath(macContinuousRect(groove, groove.height / 2), macFill(_black.alpha(0.32).color));
      canvas.drawPath(
        macContinuousRect(groove.shift(Offset(0, math.max(0.6, bezel * 0.06))), groove.height / 2),
        _strokePaint(_white.alpha(0.045).color, math.max(0.4, bezel * 0.025)),
      );
    }
  }

  // MARK: Physical split-flap grid

  /// Every cell has a physical card face, a horizontal hinge seam and two hinge pins, whether it
  /// is currently claimed or not. One path holds all faces so the whole board draws in a few
  /// passes.
  void drawFlapGrid(Canvas canvas, _MatrixPalette pal) {
    final rad = math.max(0.6, pitch * 0.13);
    final faces = Path();
    final seams = Path();
    final pins = Path();
    for (var row = 0; row < rows; row++) {
      for (var col = 0; col < cols; col++) {
        final r = flapRect(col, row);
        faces.addRRect(RRect.fromRectAndRadius(r, Radius.circular(rad)));
        seams
          ..moveTo(r.left + rad, r.center.dy)
          ..lineTo(r.right - rad, r.center.dy);
        if (pitch >= 4.5) {
          final pr = math.max(0.45, pitch * 0.038);
          for (final x in [r.left + r.width * 0.11, r.right - r.width * 0.11]) {
            pins.addOval(Rect.fromCircle(center: Offset(x, r.center.dy), radius: pr));
          }
        }
      }
    }

    final win = macContinuousRect(window, math.max(pitch * 0.45, 1));
    canvas.drawPath(win, macFill(const RGBA(0.008, 0.008, 0.011).color));
    // Card faces: cool charcoal at the top, warmer black at the bottom, with album ambient.
    final top = pal.off.mix(const RGBA(0.26, 0.26, 0.29), 0.16);
    final bottom = pal.back.mix(_black, 0.18);
    canvas.drawPath(faces, Paint()..shader = _vertical(window, [top, pal.off, bottom]));

    // Top edge chamfer on every flap gives the lattice depth without separate fills.
    if (pitch >= 3.2) {
      final bevel = Path();
      final inset = math.max(0.35, pitch * 0.055);
      for (var row = 0; row < rows; row++) {
        for (var col = 0; col < cols; col++) {
          final r = flapRect(col, row).deflate(inset);
          bevel
            ..moveTo(r.left + rad, r.top)
            ..lineTo(r.right - rad, r.top)
            ..moveTo(r.left + rad, r.bottom)
            ..lineTo(r.right - rad, r.bottom);
        }
      }
      canvas.drawPath(
        bevel,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.35, pitch * 0.028)
          ..shader = _vertical(window, [_white.alpha(0.11), _white.alpha(0.035), _black.alpha(0.42)]),
      );
    }

    canvas.drawPath(seams, _strokePaint(pal.edge.alpha(0.72).color, math.max(0.4, pitch * 0.045)));
    if (pitch >= 4.5) {
      canvas.drawPath(pins, macFill(_black.alpha(0.55).color));
      canvas.drawPath(pins, _strokePaint(_white.alpha(0.08).color, math.max(0.3, pitch * 0.018)));
    }

    // Lip shadow from the frame falling onto the top rows.
    final sh = pitch * 2.2;
    final lip = Rect.fromLTWH(window.left, window.top, window.width, sh);
    canvas.drawRect(lip, Paint()..shader = _vertical(lip, [_black.alpha(0.62), _black.alpha(0)]));
    // Fixed board furniture: header labels, zone dividers and the city / airport strip.
    drawLegend(canvas, pal);
    // Inner edge of the smoked-glass window.
    canvas.drawPath(win, _strokePaint(_black.alpha(0.90).color, math.max(1.2, pitch * 0.20)));
  }

  // MARK: Fixed departures-board legend

  /// Width in board columns of a fixed 5x7 label. Spaces are two cells wide; letters are one cell
  /// apart, so the legend stays compact enough to fit four flight rows on any canvas.
  static int legendWidth(String text) {
    var x = 0;
    var any = false;
    for (final rune in text.runes) {
      final ch = String.fromCharCode(rune);
      if (ch.trim().isEmpty) {
        x += 2;
        continue;
      }
      final g = _pixelGlyph(ch);
      if (g == null) {
        x += 3;
        continue;
      }
      if (any) x += 1;
      x += g.width;
      any = true;
    }
    return x;
  }

  (Path, Path) legendPath(String text, int col, int capRow) {
    final rad = math.max(0.6, pitch * 0.13);
    final base = Path(), hot = Path();
    var x = col;
    var any = false;
    for (final rune in text.runes) {
      final ch = String.fromCharCode(rune);
      if (ch.trim().isEmpty) {
        x += 2;
        continue;
      }
      final g = _pixelGlyph(ch);
      if (g == null) {
        x += 3;
        continue;
      }
      if (any) x += 1;
      for (final d in g.dots) {
        final c = x + d.c, r = capRow + d.r;
        if (c < 0 || c >= cols || r < 0 || r >= rows) continue;
        final rect = flapRect(c, r);
        base.addRRect(RRect.fromRectAndRadius(rect, Radius.circular(rad)));
        final inset = pitch * 0.18;
        hot.addRRect(RRect.fromRectAndRadius(
          Rect.fromLTRB(rect.left + inset, rect.top + inset * 1.15, rect.right - inset, rect.bottom - inset * 1.15),
          Radius.circular(rad * 0.5),
        ));
      }
      x += g.width;
      any = true;
    }
    return (base, hot);
  }

  void drawLegend(Canvas canvas, _MatrixPalette pal) {
    // Recessed dividers separate the header, lyric stage and city strip without adding clutter.
    final sep = math.max(1.0, pitch * 0.55);
    for (final y in [window.top + headerRows * pitch, window.top + (headerRows + lyricAreaRows) * pitch]) {
      final rect = Rect.fromLTWH(window.left + pitch * 0.8, y - sep / 2, window.width - pitch * 1.6, sep);
      canvas.drawPath(macContinuousRect(rect, sep / 2), macFill(pal.back.mix(_black, 0.35).color));
      canvas.drawLine(Offset(rect.left + sep, y - sep / 2), Offset(rect.right - sep, y - sep / 2),
          _strokePaint(pal.led.alpha(0.10).color, math.max(0.4, pitch * 0.045)));
    }

    void run(String text, int col, int row, RGBA color, RGBA hot) {
      final (base, hotPath) = legendPath(text, col, row);
      if (base.getBounds().isEmpty) return;
      canvas.drawPath(base, Paint()..shader = _vertical(window, [color.mix(_white, 0.10), color.mix(_black, 0.14)]));
      canvas.drawPath(hotPath, macFill(hot.color));
    }

    final headerInk = pal.led.mix(const RGBA(1, 0.97, 0.88), 0.14).alpha(0.66);
    final headerHot = pal.hot.alpha(0.28);
    run('DEPARTURES', margin + 1, 3, headerInk, headerHot);
    final free = cols - 2 * (margin + 1) - legendWidth('DEPARTURES') - 3;
    final clock = free >= legendWidth('LOCAL 09:41') ? 'LOCAL 09:41' : (free >= legendWidth('09:41') ? '09:41' : '');
    run(clock, cols - margin - 1 - legendWidth(clock), 3, headerInk, headerHot);

    // Stacked flight strip: real IATA codes, 24-hour times and the statuses a departures board
    // actually uses. Codes, times and statuses each align in their own column so the four rows
    // read as one mechanical board rather than centred captions.
    final flights = [
      ('SNA', '09:41', 'ON TIME', pal.led, 0.12),
      ('LAX', '10:05', 'DELAYED', pal.hot.mix(const RGBA(1.0, 0.62, 0.25), 0.25), 0.34),
      ('NRT', '10:20', 'BOARDING', pal.led, 0.30),
      ('COK', '10:35', 'DEPARTED', pal.led.mix(_white, 0.20), 0.10),
    ];
    const rowStep = 9;
    // Keep all four codes on compact previews. Drop the clock column before a narrow board can
    // put two fields on the same flaps.
    const codeCol = margin + 2;
    final usable = cols - 2 * codeCol;
    final codeEnd = codeCol + flights.map((f) => legendWidth(f.$1)).reduce(math.max);
    final statusCol = cols - codeCol - flights.map((f) => legendWidth(f.$3)).reduce(math.max);
    final showStatus = statusCol >= codeEnd + 3;
    final timeLimit = (showStatus ? statusCol - 3 : cols - codeCol) - legendWidth('09:41');
    final timeCol = math.min(timeLimit, math.max(codeEnd + 4, margin + usable * 3 ~/ 10));
    final showTime = timeCol >= codeEnd + 3;
    for (var i = 0; i < flights.length; i++) {
      final (code, time, status, accent, hotK) = flights[i];
      final row = footerTop + 4 + i * rowStep;
      final dim = i == flights.length - 1 ? 0.72 : 1.0;
      final ink = accent.alpha(0.56 * dim);
      final hot = (hotK <= 0.14 && status != 'ON TIME' ? pal.hot : accent).alpha(hotK * dim);
      run(code, codeCol, row, identical(accent, pal.led) ? pal.led.mix(pal.hot, 0.08).alpha(0.62 * dim) : ink, hot);
      if (showTime) run(time, timeCol, row, ink, hot);
      if (showStatus) run(status, statusCol, row, ink, hot);
    }
  }

  // MARK: Moving flaps

  /// Lit cards, hot centres, halos, wide bloom and every flap currently caught mid-turn. Each
  /// light is a GraphicsContext.drawLayer (plusLighter inside, one fill each), so it is composited
  /// normally over the board.
  void drawFlaps(Canvas canvas, _MatrixPalette pal, Path lit, Path hot, List<_FlipCell> flips, bool any) {
    if (any && !lit.getBounds().isEmpty) {
      // Ambient spill on the surrounding glass and chassis.
      canvas.drawPath(lit, macFill(pal.led.alpha(0.15).color)..maskFilter = MaskFilter.blur(BlurStyle.normal, pitch * 4.8));
      // Lit card faces. The gradient gives each row the same physical light falloff.
      canvas.drawPath(lit, Paint()..shader = _vertical(window, [pal.led.mix(_white, 0.13), pal.led, pal.led.mix(_black, 0.22)]));
      // Top edge catches the light, bottom edge stays dark like a real printed card.
      canvas.drawPath(lit, _strokePaint(pal.led.mix(_white, 0.58).alpha(0.30).color, math.max(0.4, pitch * 0.026)));
      // Hot centre: the overdriven part of the face.
      canvas.drawPath(hot, macFill(pal.hot.alpha(0.76).color)..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(0.6, pitch * 0.22)));
      // Close halo in the glass.
      canvas.drawPath(lit, macFill(pal.led.alpha(0.28).color)..maskFilter = MaskFilter.blur(BlurStyle.normal, pitch * 0.68));
      // Wide, faint bloom; only strong light reaches far.
      canvas.save();
      canvas.clipPath(macContinuousRect(window.inflate(pitch * 2.2), math.max(pitch * 0.5, 1)));
      canvas.drawPath(lit, macFill(pal.led.alpha(0.21).color)..maskFilter = MaskFilter.blur(BlurStyle.normal, pitch * 3.0));
      canvas.restore();
    }
    for (final flip in flips) {
      _drawFlip(canvas, pal, flip);
    }
  }

  /// A card caught mid-turn around its horizontal hinge: the old face folds edge-on, the new face
  /// snaps over with a slight mechanical overshoot, and the edge-on card darkens under its own
  /// shadow. [_FlipCell.angle] is 0...pi (old face -> new face).
  void _drawFlip(Canvas canvas, _MatrixPalette pal, _FlipCell flip) {
    final rect = flip.rect.translate(flip.jitter, 0);
    final cx = rect.center.dx, cy = rect.center.dy;
    final angle = flip.angle;
    final scaleY = math.max(0.035, math.cos(angle).abs());
    final oldFace = angle <= math.pi / 2;
    final litFace = oldFace ? flip.oldLit : flip.newLit;
    final edgeOn = 1 - scaleY;
    final rad = math.max(0.6, pitch * 0.13);
    final card = macContinuousRect(rect, rad);

    // Contact shadow under the turned card.
    final shadow = rect.translate(0, pitch * (0.12 + 0.16 * edgeOn));
    canvas.drawPath(macContinuousRect(shadow, rad), macFill(_black.alpha(0.42 * edgeOn + 0.10).color));

    canvas.save();
    canvas.translate(cx, cy);
    canvas.scale(1, scaleY);
    canvas.translate(-cx, -cy);
    if (litFace) {
      final bright = pal.led.mix(_white, 0.20 * scaleY);
      final low = pal.led.mix(_black, 0.22 + 0.35 * edgeOn);
      canvas.drawPath(card, Paint()..shader = _vertical(rect, [bright, low]));
      final hotRect = Rect.fromLTRB(rect.left + pitch * 0.20, rect.top + pitch * 0.18, rect.right - pitch * 0.20, rect.bottom - pitch * 0.18);
      canvas.drawPath(macContinuousRect(hotRect, rad * 0.55), macFill(pal.hot.alpha(0.38 + 0.34 * scaleY).color));
    } else {
      final face = pal.off.mix(pal.back, 0.34 + 0.35 * edgeOn);
      canvas.drawPath(card, Paint()..shader = _vertical(rect, [face.mix(_white, 0.05), face.mix(_black, 0.24)]));
    }
    // Hinge seam across the middle and the cut edge of the card.
    canvas.drawLine(Offset(rect.left + rad, rect.center.dy), Offset(rect.right - rad, rect.center.dy),
        _strokePaint(_black.alpha(0.62).color, math.max(0.4, pitch * 0.05)));
    canvas.drawPath(
        card, _strokePaint(litFace ? pal.led.mix(_white, 0.55).alpha(0.35).color : _black.alpha(0.44).color, math.max(0.4, pitch * 0.028)));
    canvas.restore();
  }

  // MARK: Glass

  void drawGlass(Canvas canvas, _MatrixPalette pal) {
    final win = macContinuousRect(window, math.max(pitch * 0.45, 1));
    final plus = Paint()..blendMode = BlendMode.plus;
    canvas.save();
    canvas.clipPath(win);
    // A plusLighter drawLayer: the sheen, streak and coating glints add up inside the layer.
    canvas.saveLayer(window, Paint());
    // Broad top sheen over the smoked glass.
    canvas.drawRect(
        window,
        Paint.from(plus)
          ..shader = _vertical(window, [_white.alpha(0.060), _white.alpha(0.016), _white.alpha(0)], const [0, 0.42, 0.44]));
    // A diagonal glass reflection streak across the left third.
    final streak = Path()
      ..moveTo(window.left - window.width * 0.05, window.top)
      ..lineTo(window.left + window.width * 0.26, window.top)
      ..lineTo(window.left + window.width * 0.02, window.bottom)
      ..lineTo(window.left - window.width * 0.18, window.bottom)
      ..close();
    canvas.drawPath(
        streak,
        Paint.from(plus)
          ..shader = ui.Gradient.linear(window.topLeft, window.bottomRight, [pal.glass.alpha(0.11).color, pal.glass.alpha(0).color]));
    // Fine diagonal reflection lines give the glass a real anti-reflective coating feel.
    if (pitch >= 3.5) {
      final glints = Path();
      for (var i = 0; i < 4; i++) {
        final x = window.left + window.width * (0.55 + i * 0.11);
        glints
          ..moveTo(x, window.top)
          ..lineTo(x + window.width * 0.30, window.bottom);
      }
      canvas.drawPath(glints, _strokePaint(_white.alpha(0.022).color, math.max(0.5, pitch * 0.03))..blendMode = BlendMode.plus);
    }
    canvas.restore();
    // Subtle corner vignette inside the glass, applied normally so it can darken.
    canvas.drawRect(
        window,
        Paint()
          ..shader = macRadial(window.center, math.min(window.width, window.height) * 0.25, math.max(window.width, window.height) * 0.72,
              [_black.alpha(0).color, _black.alpha(0.18).color]));
    canvas.restore();
    canvas.drawPath(win, _strokePaint(_black.alpha(0.86).color, math.max(1.0, pitch * 0.16)));
    canvas.drawPath(macContinuousRect(window.deflate(pitch * 0.10), math.max(pitch * 0.40, 1)),
        _strokePaint(_white.alpha(0.06).color, math.max(0.45, pitch * 0.035)));
  }
}

// MARK: - Setting lines in the pixel face

class _Dot {
  const _Dot(this.c, this.r);
  final int c;
  final int r;
}

class _PlacedWord {
  const _PlacedWord(this.word, this.col, this.row, this.width, this.dots);
  final int word;
  final int col; // board column of the word's first column
  final int row; // board row of its cap line
  final int width;
  final List<_Dot> dots;
}

abstract final class _Layout {
  static const letterGap = 1;
  static const wordGap = 3;

  /// A word past any board's width is cut here, so a degenerate "word" (thousands of characters
  /// without a space) cannot cost a frame thousands of dots; real words are never this long.
  static const maxWordCols = 1200;

  static final Map<String, (int, List<_Dot>)> _cache = {};

  /// The word in board dots (relative to its first column and the cap line). A character the
  /// pixel face lacks shows as its '?' (the Mac samples the font there).
  static (int, List<_Dot>) word(String text) {
    final hit = _cache[text];
    if (hit != null) return hit;
    final dots = <_Dot>[];
    var x = 0;
    var any = false;
    for (final rune in text.runes) {
      final ch = String.fromCharCode(rune);
      if (ch.trim().isEmpty) continue;
      final g = _pixelGlyph(ch) ?? _pixelGlyph('?')!;
      if (any) x += letterGap;
      if (x + g.width > maxWordCols) break;
      for (final d in g.dots) {
        dots.add(_Dot(x + d.c, d.r));
      }
      x += g.width;
      any = true;
    }
    if (_cache.length > 4000) _cache.clear();
    return _cache[text] = (x, dots);
  }

  /// Greedy wrap: the row of each word.
  static List<int> wrap(List<int> widths, int cols) {
    final rows = <int>[];
    var row = 0, x = 0;
    for (final w in widths) {
      if (x > 0 && x + wordGap + w > cols) {
        row += 1;
        x = 0;
      }
      x += (x > 0 ? wordGap : 0) + w;
      rows.add(row);
    }
    return rows;
  }

  static int maxRows(EffectLayout p, int cols) {
    var m = 1;
    for (final line in p.lines) {
      if (line.words.isEmpty) continue;
      final rows = wrap([for (final w in line.words) word(w.text).$1], cols);
      m = math.max(m, (rows.isEmpty ? 0 : rows.last) + 1);
    }
    return m;
  }

  /// Every word of a line placed on the board: rows centred horizontally, the block centred
  /// vertically (whole cells only).
  static List<_PlacedWord> place(ELine line, _MatrixBoard b) {
    final words = [for (final w in line.words) word(w.text)];
    final rowOf = wrap([for (final w in words) w.$1], b.cols - _MatrixBoard.margin * 2);
    final nRows = (rowOf.isEmpty ? 0 : rowOf.last) + 1;
    final block = nRows * _MatrixBoard.slotStride - 1;
    final top = b.lyricTop + (b.lyricAreaRows - block) ~/ 2 + 1; // cap line of the first row (the row above is accents)
    final rowWidth = List<int>.filled(nRows, 0);
    for (var i = 0; i < words.length; i++) {
      rowWidth[rowOf[i]] += (rowWidth[rowOf[i]] > 0 ? wordGap : 0) + words[i].$1;
    }
    final x = [for (final w in rowWidth) (b.cols - w) ~/ 2];
    final out = <_PlacedWord>[];
    for (var i = 0; i < words.length; i++) {
      final r = rowOf[i];
      out.add(_PlacedWord(i, x[r], top + r * _MatrixBoard.slotStride, words[i].$1, words[i].$2));
      x[r] += words[i].$1 + wordGap;
    }
    return out;
  }
}

// MARK: - The pixel face

/// A 5x7 dot-matrix face with 2-row descenders: rows 0...6 from cap line to baseline, 7...8 below,
/// -1 above (accents). Proportional, like the fonts programmed into real destination boards.
class _PixelGlyph {
  const _PixelGlyph(this.width, this.dots);
  final int width;
  final List<_Dot> dots;
}

_PixelGlyph _parseGlyph(String spec, [int rowStart = 0]) {
  final rows = spec.split('/');
  final dots = <_Dot>[];
  var width = 0;
  for (var r = 0; r < rows.length; r++) {
    final row = rows[r];
    if (row.length > width) width = row.length;
    for (var c = 0; c < row.length; c++) {
      if (row[c] == '#') dots.add(_Dot(c, r + rowStart));
    }
  }
  return _PixelGlyph(width, dots);
}

const _glyphSpecs = <String, String>{
  'A': '.###./#...#/#...#/#####/#...#/#...#/#...#',
  'B': '####./#...#/#...#/####./#...#/#...#/####.',
  'C': '.###./#...#/#..../#..../#..../#...#/.###.',
  'D': '###../#..#./#...#/#...#/#...#/#..#./###..',
  'E': '#####/#..../#..../####./#..../#..../#####',
  'F': '#####/#..../#..../####./#..../#..../#....',
  'G': '.###./#...#/#..../#.###/#...#/#...#/.####',
  'H': '#...#/#...#/#...#/#####/#...#/#...#/#...#',
  'I': '###/.#./.#./.#./.#./.#./###',
  'J': '..###/...#./...#./...#./...#./#..#./.##..',
  'K': '#...#/#..#./#.#../##.../#.#../#..#./#...#',
  'L': '#..../#..../#..../#..../#..../#..../#####',
  'M': '#...#/##.##/#.#.#/#.#.#/#...#/#...#/#...#',
  'N': '#...#/#...#/##..#/#.#.#/#..##/#...#/#...#',
  'O': '.###./#...#/#...#/#...#/#...#/#...#/.###.',
  'P': '####./#...#/#...#/####./#..../#..../#....',
  'Q': '.###./#...#/#...#/#...#/#.#.#/#..#./.##.#',
  'R': '####./#...#/#...#/####./#.#../#..#./#...#',
  'S': '.###./#...#/#..../.###./....#/#...#/.###.',
  'T': '#####/..#../..#../..#../..#../..#../..#..',
  'U': '#...#/#...#/#...#/#...#/#...#/#...#/.###.',
  'V': '#...#/#...#/#...#/#...#/#...#/.#.#./..#..',
  'W': '#...#/#...#/#...#/#.#.#/#.#.#/#.#.#/.#.#.',
  'X': '#...#/#...#/.#.#./..#../.#.#./#...#/#...#',
  'Y': '#...#/#...#/.#.#./..#../..#../..#../..#..',
  'Z': '#####/....#/...#./..#../.#.../#..../#####',
  'a': '//.###./....#/.####/#...#/.####',
  'b': '#..../#..../#.##./##..#/#...#/#...#/####.',
  'c': '//.###./#..../#..../#...#/.###.',
  'd': '....#/....#/.##.#/#..##/#...#/#...#/.####',
  'e': '//.###./#...#/#####/#..../.###.',
  'f': '..##/.#../.#../####/.#../.#../.#..',
  'g': '//.####/#...#/#...#/#...#/.####/....#/.###.',
  'h': '#..../#..../#.##./##..#/#...#/#...#/#...#',
  'i': '.#./.../##./.#./.#./.#./###',
  'j': '...#/..../..##/...#/...#/...#/...#/#..#/.##.',
  'k': '#.../#.../#..#/#.#./##../#.#./#..#',
  'l': '##./.#./.#./.#./.#./.#./###',
  'm': '//##.#./#.#.#/#.#.#/#.#.#/#.#.#',
  'n': '//#.##./##..#/#...#/#...#/#...#',
  'o': '//.###./#...#/#...#/#...#/.###.',
  'p': '//####./#...#/#...#/#...#/####./#..../#....',
  'q': '//.####/#...#/#...#/#...#/.####/....#/....#',
  'r': '//#.##./##..#/#..../#..../#....',
  's': '//.####/#..../.###./....#/####.',
  't': '/.#../####/.#../.#../.#../..##',
  'u': '//#...#/#...#/#...#/#..##/.##.#',
  'v': '//#...#/#...#/#...#/.#.#./..#..',
  'w': '//#...#/#...#/#.#.#/#.#.#/.#.#.',
  'x': '//#...#/.#.#./..#../.#.#./#...#',
  'y': '//#...#/#...#/#...#/#...#/.####/....#/.###.',
  'z': '//#####/...#./..#../.#.../#####',
  'ı': '//##./.#./.#./.#./###',
  'ø': '//.###./#..##/#.#.#/##..#/.###.',
  'Ø': '.####/#..##/#.#.#/#.#.#/#.#.#/##..#/####.',
  'ç': '//.###./#..../#..../#...#/.###./..#../.##..',
  'Ç': '.###./#...#/#..../#..../#..../#...#/.###./..#../.##..',
  'ß': '.##../#..#./#.#../#..#./#...#/#...#/#.##.',
  'Å': '..#../.#.#./..#../.#.#./#...#/#####/#...#/#...#',
  '0': '.###./#...#/#..##/#.#.#/##..#/#...#/.###.',
  '1': '.#./##./.#./.#./.#./.#./###',
  '2': '.###./#...#/....#/...#./..#../.#.../#####',
  '3': '#####/...#./..#../...#./....#/#...#/.###.',
  '4': '...#./..##./.#.#./#..#./#####/...#./...#.',
  '5': '#####/#..../####./....#/....#/#...#/.###.',
  '6': '..##./.#.../#..../####./#...#/#...#/.###.',
  '7': '#####/....#/...#./..#../.#.../.#.../.#...',
  '8': '.###./#...#/#...#/.###./#...#/#...#/.###.',
  '9': '.###./#...#/#...#/.####/....#/...#./.##..',
  '.': '//////#',
  ',': '//////.#/#.',
  '!': '#/#/#/#/#//#',
  '?': '.###./#...#/....#/...#./..#..//..#..',
  "'": '#/#',
  '"': '#.#/#.#',
  '-': '///###',
  '–': '///#####',
  '—': '///#####',
  ':': '//#///#',
  ';': '//.#///.#/#.',
  '(': '..#/.#./#../#../#../.#./..#',
  ')': '#../.#./..#/..#/..#/.#./#..',
  '[': '##/#./#./#./#./#./##',
  ']': '##/.#/.#/.#/.#/.#/##',
  '&': '.##../#..#./#.#../.#.../#.#.#/#..#./.##.#',
  '/': '....#/....#/...#./..#../.#.../#..../#....',
  '*': '/..#../#.#.#/.###./#.#.#/..#..',
  '+': '/..#../..#../#####/..#../..#..',
  '=': '//#####//#####',
  '%': '##..#/##..#/...#./..#../.#.../#..##/#..##',
  '#': '.#.#./.#.#./#####/.#.#./#####/.#.#./.#.#.',
  r'$': '..#../.####/#.#../.###./..#.#/####./..#..',
  '@': '.###./#...#/#.###/#.#.#/#.##./#..../.####',
  '_': '///////#####',
  '…': '//////#.#.#',
};

_PixelGlyph? _pixelGlyph(String ch) => _glyphTable[ch];

final Map<String, _PixelGlyph> _glyphTable = () {
  final t = <String, _PixelGlyph>{for (final e in _glyphSpecs.entries) e.key: _parseGlyph(e.value)};
  // Typographic quotes share the straight ones' dots.
  for (final (alias, base) in const [('’', "'"), ('‘', "'"), ('`', "'"), ('´', "'"), ('“', '"'), ('”', '"'), ('„', '"'), ('‐', '-')]) {
    t[alias] = t[base]!;
  }
  // Accented letters: lowercase marks sit on rows -1...0 (a clear row above the x-height);
  // capitals use a 6-row form under a 1-row mark.
  const lowerMarks = <String, (int, String)>{
    'acute': (-1, '..#/.#.'), 'grave': (-1, '#../.#.'), 'circ': (-1, '.#./#.#'),
    'uml': (0, '#.#'), 'tilde': (-1, '.#.#/#.#.'), 'ring': (-1, '.#./#.#/.#.'),
  };
  const upperMarks = <String, String>{'acute': '..#', 'grave': '#..', 'circ': '.#.', 'uml': '#.#', 'tilde': '#.##', 'ring': '.#.'};
  const caps6 = <String, String>{
    'A': '.###./#...#/#...#/#####/#...#/#...#', 'E': '#####/#..../####./#..../#..../#####',
    'I': '###/.#./.#./.#./.#./###', 'O': '.###./#...#/#...#/#...#/#...#/.###.',
    'U': '#...#/#...#/#...#/#...#/#...#/.###.', 'N': '#...#/##..#/#.#.#/#..##/#...#/#...#',
    'Y': '#...#/#...#/.#.#./..#../..#../..#..',
  };
  _PixelGlyph compose(_PixelGlyph base, _PixelGlyph mark) {
    final dx = (base.width - mark.width) ~/ 2;
    return _PixelGlyph(base.width, [...base.dots, for (final d in mark.dots) _Dot(d.c + dx, d.r)]);
  }

  const accented = [
    ('à', 'a', 'grave'), ('á', 'a', 'acute'), ('â', 'a', 'circ'), ('ã', 'a', 'tilde'), ('ä', 'a', 'uml'), ('å', 'a', 'ring'),
    ('è', 'e', 'grave'), ('é', 'e', 'acute'), ('ê', 'e', 'circ'), ('ë', 'e', 'uml'),
    ('ì', 'ı', 'grave'), ('í', 'ı', 'acute'), ('î', 'ı', 'circ'), ('ï', 'ı', 'uml'),
    ('ò', 'o', 'grave'), ('ó', 'o', 'acute'), ('ô', 'o', 'circ'), ('õ', 'o', 'tilde'), ('ö', 'o', 'uml'),
    ('ù', 'u', 'grave'), ('ú', 'u', 'acute'), ('û', 'u', 'circ'), ('ü', 'u', 'uml'),
    ('ñ', 'n', 'tilde'), ('ý', 'y', 'acute'), ('ÿ', 'y', 'uml'),
    ('À', 'A', 'grave'), ('Á', 'A', 'acute'), ('Â', 'A', 'circ'), ('Ã', 'A', 'tilde'), ('Ä', 'A', 'uml'),
    ('È', 'E', 'grave'), ('É', 'E', 'acute'), ('Ê', 'E', 'circ'), ('Ë', 'E', 'uml'),
    ('Ì', 'I', 'grave'), ('Í', 'I', 'acute'), ('Î', 'I', 'circ'), ('Ï', 'I', 'uml'),
    ('Ò', 'O', 'grave'), ('Ó', 'O', 'acute'), ('Ô', 'O', 'circ'), ('Õ', 'O', 'tilde'), ('Ö', 'O', 'uml'),
    ('Ù', 'U', 'grave'), ('Ú', 'U', 'acute'), ('Û', 'U', 'circ'), ('Ü', 'U', 'uml'),
    ('Ñ', 'N', 'tilde'), ('Ý', 'Y', 'acute'),
  ];
  for (final (ch, base, mark) in accented) {
    final cap = caps6[base], m = upperMarks[mark];
    if (cap != null && m != null) {
      t[ch] = compose(_parseGlyph(cap, 1), _parseGlyph(m, -1));
    } else {
      final b = t[base], lm = lowerMarks[mark];
      if (b != null && lm != null) t[ch] = compose(b, _parseGlyph(lm.$2, lm.$1));
    }
  }
  return t;
}();
