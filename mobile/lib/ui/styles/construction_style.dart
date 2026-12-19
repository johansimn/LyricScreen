import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../color_utils.dart';
import 'effect_stage.dart';
import 'mac_kit.dart' show FrameAnimating, FrameDemand, FrameIdle, MacShownFrame, lowerBound, macDemandDue;

/// Construction: a twilight construction site where each lyric word is built from a cluster of
/// rising towers. A 5x7 architectural window font lights facade windows in the exact shape of
/// the letters as each word is sung. Blueprint lines, lattice cranes, scaffolding, dust and
/// warning beacons give the scene depth without competing with the words.
class ConstructionStage extends StatefulWidget {
  const ConstructionStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  State<ConstructionStage> createState() => _ConstructionStageState();
}

/// The stage's picture and frame demand at song time t, for tests.
@visibleForTesting
({void Function(Canvas canvas, Size size, double t) paint, FrameDemand Function(double t) demand}) debugConstructionFrames(EffectStageArgs args) {
  final scene = _sceneFor(args);
  return (
    paint: (canvas, size, t) => _ConstructionPainter(args.atTime(t), MacShownFrame()).paint(canvas, size),
    demand: (t) => scene.demand(t, args.settings.reduceMotion),
  );
}

class _ConstructionStageState extends State<ConstructionStage> {
  final _shown = MacShownFrame();

  @override
  Widget build(BuildContext context) {
    final args = widget.args;
    if (args.line.words.isEmpty) {
      return Center(
        child: Text(
          args.line.displayText,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: args.colors.text.color,
            fontSize: 24,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }
    return Semantics(
      label: args.line.displayText,
      child: SizedBox(
        width: args.canvas.width,
        height: args.canvas.height,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _ConstructionPainter(args, _shown),
            size: args.canvas,
          ),
        ),
      ),
    );
  }
}

// Cached scene layout: the skyline, built-out site frames, cranes and particles are expensive
// to compute, so repaint frames reuse the immutable plan instead of rebuilding it every tick.
final Map<String, _ConstructionScene> _constructionScenes = <String, _ConstructionScene>{};

_ConstructionScene _sceneFor(EffectStageArgs a) {
  final reduce = a.settings.reduceMotion;
  final key = '${identityHashCode(a.lyrics)}|${a.canvas.width.round()}x${a.canvas.height.round()}|'
      '${a.settings.textScale.toStringAsFixed(2)}|${a.preview ? 1 : 0}|${reduce ? 1 : 0}';
  final hit = _constructionScenes[key];
  if (hit != null) return hit;
  final scene = _ConstructionScene(a);
  _constructionScenes[key] = scene;
  if (_constructionScenes.length > 12) _constructionScenes.remove(_constructionScenes.keys.first);
  return scene;
}

class _ConstructionPainter extends CustomPainter {
  _ConstructionPainter(this.args, this.shown) : _scene = _sceneFor(args);

  final EffectStageArgs args;
  final _ConstructionScene _scene;
  final MacShownFrame shown;

  @override
  void paint(Canvas canvas, Size size) {
    final t = args.time;
    shown.t = t;
    final unit = _scene.unit;
    final W = size.width;
    final H = size.height;
    final reduceMotion = args.settings.reduceMotion;

    _drawBackground(canvas, t, unit, W, H);
    _drawSiteFrames(canvas, t, unit, reduceMotion);
    _drawCranes(canvas, t, unit, reduceMotion);

    final starts = _scene.lineStarts;
    final current = _lastIndex(starts, t);
    if (current > 0) {
      _drawLine(
        canvas,
        _scene.lines[current - 1],
        true,
        t,
        unit,
        W,
        H,
        reduceMotion,
      );
    }
    if (current >= 0 && current < _scene.lines.length) {
      _drawLine(
        canvas,
        _scene.lines[current],
        false,
        t,
        unit,
        W,
        H,
        reduceMotion,
      );
    }
    _drawForeground(canvas, t, unit, reduceMotion);
  }

  void _drawBackground(
    Canvas canvas,
    double t,
    double unit,
    double W,
    double H,
  ) {
    final c = args.colors;
    final bg = args.albumBackground;
    final deep = Color.lerp(
      const Color(0xFF05070C),
      bg?.shadow.color ?? const Color(0xFF060910),
      0.45,
    )!;
    final mid = Color.lerp(
      const Color(0xFF0C121A),
      bg?.surface.color ?? const Color(0xFF101923),
      0.35,
    )!;
    final rect = Rect.fromLTWH(0, 0, W, H);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [deep, mid, Color.lerp(deep, c.secondary.color, 0.10)!],
        ).createShader(rect),
    );

    final horizon = _scene.horizon;
    final hazeRect = Rect.fromLTWH(0, horizon - H * 0.32, W, H * 0.50);
    canvas.drawRect(
      hazeRect,
      Paint()
        ..shader = RadialGradient(
          center: Alignment(0, 0.72),
          radius: 0.95,
          colors: [
            _alpha(c.highlight.color, 0.20),
            _alpha(c.secondary.color, 0.08),
            _alpha(c.secondary.color, 0.0),
          ],
        ).createShader(hazeRect),
    );

    // Blueprint drafting grid, datum line and dimension ticks.
    final gridStep = math.max(22.0, 46.0 * unit);
    final gridPaint = Paint()
      ..color = _alpha(
        Color.lerp(const Color(0xFF8CBDEB), c.highlight.color, 0.20)!,
        0.095,
      )
      ..strokeWidth = 0.7
      ..style = PaintingStyle.stroke;
    final grid = Path();
    for (double y = horizon % gridStep; y < H; y += gridStep) {
      grid.moveTo(0, y);
      grid.lineTo(W, y);
    }
    for (double x = (W % gridStep) * 0.5; x < W; x += gridStep) {
      grid.moveTo(x, 0);
      grid.lineTo(x, H);
    }
    canvas.drawPath(grid, gridPaint);

    canvas.drawLine(
      Offset(0, horizon),
      Offset(W, horizon),
      Paint()
        ..color = _alpha(c.secondary.color, 0.30)
        ..strokeWidth = 1.1,
    );
    for (double tick = 0; tick <= W; tick += gridStep * 4) {
      canvas.drawLine(
        Offset(tick, horizon - 5 * unit),
        Offset(tick, horizon + 7 * unit),
        Paint()
          ..color = _alpha(c.highlight.color, 0.28)
          ..strokeWidth = 0.9,
      );
    }

    // Distant skyline with small lit windows.
    final drift = args.settings.reduceMotion
        ? 0.0
        : math.sin(t * 0.055) * 3.0 * unit;
    final body = Color.lerp(const Color(0xFF09111A), c.secondary.color, 0.14)!;
    final rim = _alpha(c.highlight.color, 0.16);
    final farWin = _alpha(c.highlight.color, 0.38);
    final bodies = Path();
    final windows = Path();
    for (final b in _scene.ambient) {
      final x0 = b.x + drift * (0.4 + 0.6 * _hash01(b.seed, 1));
      bodies.addRect(Rect.fromLTRB(x0, b.top, x0 + b.width, horizon));
      final ww = math.max(1.2, b.width / math.max(1, b.columns) * 0.42);
      final wh = math.max(1.2, (horizon - b.top) / math.max(1, b.rows) * 0.32);
      for (var r = 0; r < b.rows; r++) {
        for (var col = 0; col < b.columns; col++) {
          if (_hash01(b.seed, r * 97 + col * 31 + 5) <= 0.56) continue;
          final wx = x0 + (col + 0.30) * b.width / math.max(1, b.columns);
          final wy =
              b.top + (r + 0.35) * (horizon - b.top) / math.max(1, b.rows);
          windows.addRect(Rect.fromLTWH(wx, wy, ww, wh));
        }
      }
    }
    canvas.drawPath(bodies, Paint()..color = _alpha(body, 0.82));
    canvas.drawPath(
      bodies,
      Paint()
        ..color = rim
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7,
    );
    canvas.drawPath(windows, Paint()..color = farWin);

    final lower = Rect.fromLTWH(0, horizon, W, H - horizon);
    canvas.drawRect(
      lower,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _alpha(Color.lerp(deep, c.secondary.color, 0.10)!, 0.74),
            _alpha(deep, 0.96),
          ],
        ).createShader(lower),
    );
  }

  void _drawSiteFrames(Canvas canvas, double t, double unit, bool reduceMotion) {
    if (_scene.siteFrames.isEmpty) return;
    final c = args.colors;
    final u = math.max(unit, 0.55);
    final warm = Color.lerp(const Color(0xFFFFB85C), c.highlight.color, 0.35)!;
    final concrete = Color.lerp(const Color(0xFF0A0E14), c.secondary.color, 0.12)!;
    final steel = Color.lerp(const Color(0xFF8CA6BD), c.secondary.color, 0.30)!;
    final glass = Color.lerp(const Color(0xFF122231), c.secondary.color, 0.22)!;
    final glassCool = Color.lerp(const Color(0xFF85C8FF), c.highlight.color, 0.24)!;
    final horizon = _scene.horizon;
    final guardRect = _scene.safeRect.inflate(6 * u);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final frame in _scene.siteFrames) {
      final baseY = horizon + _scene.height * 0.032;
      final x0 = frame.x - frame.width * 0.5;
      final top = baseY - frame.height;
      final w = frame.width;
      final h = frame.height;
      final capH = math.max(6 * u, h * 0.08);
      final frameBox = Rect.fromLTRB(x0 - 4 * u, top - capH - 2 * u, x0 + w + 4 * u, baseY + 2 * u);
      if (frameBox.inflate(8 * u).overlaps(guardRect)) continue;
      final bay = w / math.max(1, frame.bays);
      final floorH = h / math.max(1, frame.floors);
      // Lower floors are built out with glass, cladding and lit windows; upper floors stay open
      // steel and scaffold, so the site reads as a tall build well under way.
      final builtRatio = 0.56 + 0.32 * _hash01(frame.seed, 911);
      final builtFloors = math.max(2, math.min(frame.floors - 1, (frame.floors * builtRatio).floor()));
      final openFloors = math.max(1, frame.floors - builtFloors);
      final builtTop = top + openFloors * floorH;
      final inset = w * 0.08;
      // Dark unfinished concrete mass behind the open frame.
      final mass = Rect.fromLTWH(x0 + inset, top + h * 0.12, w - inset * 2, h * 0.88);
      canvas.drawRect(mass, Paint()..color = _alpha(concrete, 0.74));
      final builtRect = Rect.fromLTWH(
        x0 + inset * 0.55,
        builtTop,
        w - inset * 1.1,
        math.max(1.0, baseY - builtTop),
      );
      if (builtRect.width > 1 && builtRect.height > 1) {
        canvas.drawRect(
          builtRect,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                _alpha(glass, 0.86),
                _alpha(Color.lerp(glass, c.highlight.color, 0.10)!, 0.66),
                _alpha(concrete, 0.90),
              ],
            ).createShader(builtRect),
        );
        final closeWindows = Path();
        final warmWindows = Path();
        final coolWindows = Path();
        final mullions = Path();
        final wCols = math.max(4, frame.bays * 2);
        final wRows = builtFloors * 2;
        final cellW = builtRect.width / wCols;
        final cellH = builtRect.height / math.max(1, wRows);
        for (var col = 0; col <= wCols; col++) {
          final mx = builtRect.left + col * cellW;
          mullions
            ..moveTo(mx, builtRect.top)
            ..lineTo(mx, builtRect.bottom);
        }
        for (var r = 0; r < wRows; r++) {
          for (var col = 0; col < wCols; col++) {
            final hsh = _hash01(frame.seed, r * 131 + col * 17 + 3);
            if (hsh <= 0.46) continue;
            final wr = Rect.fromLTWH(
              builtRect.left + (col + 0.22) * cellW,
              builtRect.top + (r + 0.22) * cellH,
              math.max(1.1, cellW * 0.56),
              math.max(1.1, cellH * 0.46),
            );
            if (hsh > 0.78) {
              closeWindows.addRect(wr);
            } else if (hsh > 0.62) {
              warmWindows.addRect(wr);
            } else {
              coolWindows.addRect(wr);
            }
          }
        }
        canvas.drawPath(closeWindows, Paint()..color = _alpha(warm, 0.24));
        canvas.drawPath(warmWindows, Paint()..color = _alpha(warm, 0.64));
        canvas.drawPath(coolWindows, Paint()..color = _alpha(glassCool, 0.46));
        stroke
          ..color = _alpha(steel, 0.12)
          ..strokeWidth = 0.55;
        canvas.drawPath(mullions, stroke);
      }
      final slabs = Path();
      final columns = Path();
      final braces = Path();
      final netting = Path();
      for (var b = 0; b <= frame.bays; b++) {
        final cx = x0 + b * bay;
        columns
          ..moveTo(cx, top)
          ..lineTo(cx, baseY);
      }
      final netCols = frame.bays * 2;
      for (var col = 0; col <= netCols; col++) {
        final nx = x0 + w * col / math.max(1, netCols);
        netting
          ..moveTo(nx, top)
          ..lineTo(nx, builtTop);
      }
      for (var f = 0; f < openFloors; f++) {
        final ny = top + f * floorH + floorH * 0.5;
        netting
          ..moveTo(x0, ny)
          ..lineTo(x0 + w, ny);
      }
      for (var f = 0; f <= frame.floors; f++) {
        final yy = top + f * floorH;
        slabs
          ..moveTo(x0, yy)
          ..lineTo(x0 + w, yy);
      }
      for (var f = 0; f < frame.floors; f++) {
        for (var b = 0; b < frame.bays; b++) {
          final threshold = f < openFloors ? 0.48 : 0.68;
          if (_hash01(frame.seed, f * 37 + b * 11 + 5) <= threshold) continue;
          final bx0 = x0 + b * bay;
          final by0 = top + f * floorH;
          braces
            ..moveTo(bx0, by0)
            ..lineTo(bx0 + bay, by0 + floorH)
            ..moveTo(bx0 + bay, by0)
            ..lineTo(bx0, by0 + floorH);
        }
      }
      stroke
        ..color = _alpha(steel, 0.22)
        ..strokeWidth = 0.85;
      canvas.drawPath(slabs, stroke);
      stroke
        ..color = _alpha(steel, 0.18)
        ..strokeWidth = 0.8;
      canvas.drawPath(columns, stroke);
      stroke
        ..color = _alpha(warm, 0.15)
        ..strokeWidth = 0.65;
      canvas.drawPath(braces, stroke);
      stroke
        ..color = _alpha(steel, 0.15)
        ..strokeWidth = 0.55;
      canvas.drawPath(netting, stroke);
      // Scaffold cage outlines at the top of each unfinished frame.
      final scaffold = Path()
        ..addRect(Rect.fromLTWH(x0 - 2 * u, top - capH, w + 4 * u, capH));
      final scafBays = math.max(2, frame.bays + 1);
      for (var b = 0; b <= scafBays; b++) {
        final cx = x0 - 2 * u + (w + 4 * u) * b / scafBays;
        scaffold
          ..moveTo(cx, top - capH)
          ..lineTo(cx, top);
      }
      stroke
        ..color = _alpha(steel, 0.24)
        ..strokeWidth = 0.7;
      canvas.drawPath(scaffold, stroke);
      // Rooftop plant, mast and red aircraft beacon.
      final roofH = math.max(4 * u, h * 0.035);
      final roofBox = Rect.fromLTWH(x0 + w * 0.34, top - capH - roofH, w * 0.28, roofH);
      canvas.drawRect(
        roofBox,
        Paint()..color = _alpha(Color.lerp(concrete, steel, 0.32)!, 0.90),
      );
      final mastX = x0 + w * 0.62;
      final mastTopY = roofBox.top - h * 0.11;
      stroke
        ..color = _alpha(steel, 0.55)
        ..strokeWidth = math.max(0.7, 1.0 * u);
      canvas.drawLine(Offset(mastX, roofBox.top), Offset(mastX, mastTopY), stroke);
      final beaconP = Offset(mastX, mastTopY);
      final blink = reduceMotion
          ? 0.55
          : 0.25 + 0.75 * math.pow(math.max(0.0, math.sin(t * 2.2 + (frame.seed % 13))), 5).toDouble();
      final beaconR = math.max(1.2, 2.2 * u);
      canvas.drawCircle(
        beaconP,
        beaconR * 3.8,
        Paint()
          ..shader = RadialGradient(colors: [
            _alpha(const Color(0xFFFF4D3A), 0.42 * blink),
            _alpha(const Color(0xFFFF4D3A), 0.0),
          ]).createShader(Rect.fromCircle(center: beaconP, radius: beaconR * 3.8)),
      );
      canvas.drawCircle(
        beaconP,
        beaconR,
        Paint()..color = _alpha(const Color(0xFFFF5E3D), 0.45 + 0.55 * blink),
      );
      // Work lights hang from the upper floors, pulsing gently.
      for (var k = 0; k < 3; k++) {
        final seed = k * 53 + 9;
        final lx = x0 + w * (0.20 + 0.60 * _hash01(frame.seed, seed));
        final ly = top + h * (0.14 + 0.34 * _hash01(frame.seed, seed + 1));
        final pulse = reduceMotion
            ? 0.6
            : 0.55 + 0.45 * math.sin(t * (0.9 + 0.5 * k) + (frame.seed % 7));
        final r = math.max(1.0, 1.35 * u);
        final glowR = math.max(5 * u, 10 * u);
        final center = Offset(lx, ly);
        canvas.drawCircle(
          center,
          glowR,
          Paint()
            ..shader = RadialGradient(colors: [
              _alpha(warm, 0.22 * pulse),
              _alpha(warm, 0.0),
            ]).createShader(Rect.fromCircle(center: center, radius: glowR)),
        );
        canvas.drawCircle(
          center,
          r,
          Paint()..color = _alpha(Color.lerp(warm, const Color(0xFFFFFFFF), 0.45)!, 0.45 + 0.5 * pulse),
        );
      }
    }
  }

  void _drawCranes(Canvas canvas, double t, double unit, bool reduceMotion) {
    final c = args.colors;
    final steel = Color.lerp(const Color(0xFF9EB3C2), c.secondary.color, 0.28)!;
    final warn = Color.lerp(const Color(0xFFFF6E38), c.highlight.color, 0.30)!;
    final m = reduceMotion ? 0.0 : 1.0;
    for (final crane in _scene.cranes) {
      final sway = m * 0.014 * math.sin(t * 0.33 + crane.phase);
      final mastTop = Offset(crane.baseX, crane.baseY - crane.mastHeight);
      final jibEnd = Offset(
        mastTop.dx + crane.direction * crane.jib * math.cos(sway),
        mastTop.dy - math.sin(sway).abs() * crane.jib * 0.32,
      );
      final counter = Offset(
        mastTop.dx - crane.direction * crane.jib * 0.26,
        mastTop.dy + math.sin(sway).abs() * crane.jib * 0.08,
      );
      final mastW = math.max(5.0, 12 * unit);
      final mastPaint = Paint()
        ..color = _alpha(steel, 0.72)
        ..strokeWidth = 1.05 * math.max(unit, 0.6)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      final mast = Path();
      mast.moveTo(crane.baseX - mastW, crane.baseY);
      mast.lineTo(mastTop.dx - mastW * 0.62, mastTop.dy);
      mast.moveTo(crane.baseX + mastW, crane.baseY);
      mast.lineTo(mastTop.dx + mastW * 0.62, mastTop.dy);
      final bays = math.max(5, (crane.mastHeight / (20 * unit)).floor());
      for (var bay = 0; bay <= bays; bay++) {
        final f = bay / bays;
        final yy = _lerp(crane.baseY, mastTop.dy, f);
        final hw = _lerp(mastW, mastW * 0.62, f);
        mast.moveTo(crane.baseX - hw, yy);
        mast.lineTo(crane.baseX + hw, yy);
        if (bay < bays) {
          final ny = _lerp(crane.baseY, mastTop.dy, (bay + 1) / bays);
          mast.moveTo(crane.baseX - hw, yy);
          mast.lineTo(crane.baseX + hw * 0.84, ny);
          mast.moveTo(crane.baseX + hw, yy);
          mast.lineTo(crane.baseX - hw * 0.84, ny);
        }
      }
      canvas.drawPath(mast, mastPaint);

      final boom = Path()
        ..moveTo(counter.dx, counter.dy)
        ..lineTo(mastTop.dx, mastTop.dy)
        ..lineTo(jibEnd.dx, jibEnd.dy)
        ..moveTo(mastTop.dx, mastTop.dy)
        ..lineTo(
          mastTop.dx - crane.direction * crane.jib * 0.12,
          mastTop.dy - crane.mastHeight * 0.20,
        )
        ..lineTo(mastTop.dx + crane.direction * crane.jib * 0.62, jibEnd.dy)
        ..moveTo(
          mastTop.dx - crane.direction * crane.jib * 0.12,
          mastTop.dy - crane.mastHeight * 0.20,
        )
        ..lineTo(counter.dx, counter.dy);
      canvas.drawPath(
        boom,
        Paint()
          ..color = _alpha(steel, 0.62)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.3 * math.max(unit, 0.6)
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );

      final along = 0.72 + m * 0.035 * math.sin(t * 0.27 + crane.phase * 1.7);
      final trolley = Offset(
        mastTop.dx + (jibEnd.dx - mastTop.dx) * along,
        mastTop.dy + (jibEnd.dy - mastTop.dy) * along,
      );
      final hookSway = m * 0.024 * math.sin(t * 0.62 + crane.phase);
      final hook = Offset(
        trolley.dx + math.sin(hookSway) * crane.hookDrop,
        trolley.dy +
            crane.hookDrop * (0.78 + 0.06 * math.sin(t * 0.5 + crane.phase)),
      );
      canvas.drawLine(
        trolley,
        hook,
        Paint()
          ..color = _alpha(steel, 0.55)
          ..strokeWidth = 0.9 * math.max(unit, 0.55),
      );
      final hookR = math.max(2.0, 4.2 * unit);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            hook.dx - hookR,
            hook.dy - hookR * 0.7,
            hookR * 2,
            hookR * 1.7,
          ),
          const Radius.circular(1.5),
        ),
        Paint()..color = _alpha(steel, 0.8),
      );
      final slings = Path()
        ..moveTo(hook.dx, hook.dy + hookR)
        ..lineTo(hook.dx - hookR * 2.1, hook.dy + hookR * 4.3)
        ..moveTo(hook.dx, hook.dy + hookR)
        ..lineTo(hook.dx + hookR * 2.1, hook.dy + hookR * 4.3);
      canvas.drawPath(
        slings,
        Paint()
          ..color = _alpha(warn, 0.42)
          ..strokeWidth = 0.9
          ..style = PaintingStyle.stroke,
      );

      final blink = reduceMotion
          ? 0.62
          : 0.38 +
                0.62 *
                    math.pow(math.max(0.0, math.sin(t * 2.1 + crane.phase)), 6);
      final br = math.max(2.0, 3.6 * unit);
      final beaconRect = Rect.fromCircle(center: mastTop, radius: br * 4);
      canvas.drawCircle(
        mastTop,
        br * 4,
        Paint()
          ..shader = RadialGradient(
            colors: [_alpha(warn, 0.55 * blink), _alpha(warn, 0.0)],
          ).createShader(beaconRect),
      );
      canvas.drawCircle(
        mastTop,
        br,
        Paint()
          ..color = _alpha(
            Color.lerp(warn, Colors.white, 0.36)!,
            0.45 + 0.55 * blink,
          ),
      );
    }
  }

  void _drawLine(
    Canvas canvas,
    _LinePlan line,
    bool previous,
    double t,
    double unit,
    double W,
    double H,
    bool reduceMotion,
  ) {
    final appear = _smoothstep(line.enter, line.enter + 0.38, t);
    final exitK = _easeInOutCubic(
      (t - line.exit) / _ConstructionScene.exitTime,
    );
    if (appear <= 0 || exitK >= 1) return;
    final alpha = appear * (1 - exitK) * (previous ? 0.72 : 1.0);
    final shift =
        (previous
            ? -14 *
                  unit *
                  (0.4 +
                      0.6 *
                          _easeOutCubic(
                            ((t - line.enter) / 0.8).clamp(0.0, 1.0),
                          ))
            : 0.0) -
        exitK * 16 * unit;

    final c = args.colors;
    final bodyTop = Color.lerp(
      const Color(0xFF16212B),
      c.secondary.color,
      0.22,
    )!;
    final bodyBottom = Color.lerp(
      const Color(0xFF070B10),
      c.secondary.color,
      0.10,
    )!;
    final edge = _alpha(c.highlight.color, 0.30);
    final glass = Color.lerp(const Color(0xFF1A2636), c.secondary.color, 0.20)!;
    final hot = Color.lerp(const Color(0xFFFFF2D0), c.text.color, 0.50)!;
    final warm = Color.lerp(const Color(0xFFFFC266), c.highlight.color, 0.36)!;
    final white = const Color(0xFFFFFBF0);
    final warn = Color.lerp(const Color(0xFFFF5C33), c.highlight.color, 0.24)!;

    canvas.saveLayer(
      Rect.fromLTWH(0, 0, W, H),
      Paint()..color = Colors.white.withValues(alpha: alpha.clamp(0.0, 1.0)),
    );
    canvas.translate(0, shift);

    for (final word in line.words) {
      final cell = word.cell;
      final cols = word.cols;
      final activeWord =
          word.start <= t && t < math.max(word.end, word.start + 0.2);
      final revealSpan = math.max(
        0.20,
        math.min(0.92, (word.end - word.start) * 0.92),
      );

      // Ground shadow.
      final wordW = cols * cell;
      final shadowCenter = Offset(
        word.x + wordW * 0.5,
        word.baseline + cell * 0.42,
      );
      final shadowRect = Rect.fromCircle(
        center: shadowCenter,
        radius: math.max(wordW * 0.52, cell * 2),
      );
      canvas.drawOval(
        Rect.fromLTWH(
          word.x - cell * 0.6,
          word.baseline - cell * 0.08,
          wordW + cell * 1.2,
          cell * 1.0,
        ),
        Paint()
          ..shader = RadialGradient(
            colors: [const Color(0x7A000000), const Color(0x00000000)],
          ).createShader(shadowRect),
      );

      final towerBody = Path();
      final towerHighlight = Path();
      final scaffold = Path();
      final unlit = Path();
      final litLow = Path();
      final litMid = Path();
      final litHigh = Path();
      final litGlow = Path();
      final beacons = <(Offset, double)>[];
      final sparks = <(Offset, double, double)>[];

      for (final tower in word.towers) {
        final age = t - word.riseStart - tower.c0 * 0.025;
        final rise = _spring(age, 0.58, 0.78);
        if (rise <= 0.005) continue;
        final r = rise.clamp(0.0, 1.0);
        final topRisen = word.baseline - (word.baseline - tower.top) * r;
        final x0 = word.x + tower.c0 * cell - cell * 0.055;
        final x1 = word.x + tower.c1 * cell + cell * 0.055;
        towerBody.addRect(Rect.fromLTRB(x0, topRisen, x1, word.baseline));
        towerHighlight
          ..moveTo(x0, topRisen)
          ..lineTo(x1, topRisen)
          ..moveTo(x1, topRisen)
          ..lineTo(x1, word.baseline);
        final seamX = (x0 + x1) * 0.5;
        towerHighlight
          ..moveTo(seamX, topRisen + cell * 0.12)
          ..lineTo(seamX, word.baseline);
        if (tower.antenna > 0) {
          towerHighlight
            ..moveTo(seamX, topRisen)
            ..lineTo(seamX, topRisen - tower.antenna * r);
        }
        if (tower.beacon) {
          beacons.add((Offset(seamX, topRisen - cell * 0.10), tower.phase));
        }

        final scaffoldA = (1 - _smoothstep(0.72, 1.0, r)) * 0.80;
        if (scaffoldA > 0.02) {
          final sx0 = x0 - cell * 0.12;
          final sx1 = x1 + cell * 0.12;
          final capTop = topRisen - cell * 0.55;
          for (var k = 0; k <= 2; k++) {
            final yy = _lerp(capTop, topRisen, k / 2);
            scaffold
              ..moveTo(sx0, yy)
              ..lineTo(sx1, yy);
            if (k < 2) {
              final ny = _lerp(capTop, topRisen, (k + 1) / 2);
              scaffold
                ..moveTo(sx0, yy)
                ..lineTo(sx1, ny)
                ..moveTo(sx1, yy)
                ..lineTo(sx0, ny);
            }
          }
          scaffold
            ..moveTo(sx0, topRisen)
            ..lineTo(sx0, capTop)
            ..moveTo(sx1, topRisen)
            ..lineTo(sx1, capTop);
        }

        for (var col = tower.c0; col < tower.c1; col++) {
          final colFrac = col / math.max(cols, 1);
          for (var row = 0; row < word.rows; row++) {
            final win = cell * 0.58;
            final wx = word.x + col * cell + (cell - win) * 0.5;
            final wyUnrisen = word.gridTop + row * cell + (cell - win) * 0.5;
            final wy = word.baseline - (word.baseline - wyUnrisen) * r;
            final wh = win * r;
            final rect = Rect.fromLTWH(wx, wy, win, wh);
            final corner = Radius.circular(math.max(0.6, cell * 0.08));
            final idx = row * cols + col;
            final isLetter = idx < word.bits.length && word.bits[idx];
            if (!isLetter) {
              unlit.addRRect(RRect.fromRectAndRadius(rect, corner));
              continue;
            }
            final threshold = colFrac * revealSpan + row * 0.008;
            final age = t - (word.start + threshold);
            final on = _smoothstep(-0.025, 0.105, age);
            if (on <= 0.002) {
              unlit.addRRect(RRect.fromRectAndRadius(rect, corner));
              continue;
            }
            final flickerSeed = _hash01(word.seed, row * 131 + col * 17 + 5);
            final flash =
                math.exp(-math.max(age, 0.0) * 5.8) *
                (0.6 +
                    0.4 *
                        math.sin(math.max(age, 0.0) * 39 + flickerSeed * 6.28));
            final strength =
                (on * (activeWord ? 1.0 : 0.86) + math.max(flash, 0.0) * 0.26)
                    .clamp(0.0, 1.0);
            if (strength >= 0.72) {
              litHigh.addRRect(RRect.fromRectAndRadius(rect, corner));
            } else if (strength >= 0.32) {
              litMid.addRRect(RRect.fromRectAndRadius(rect, corner));
            } else {
              litLow.addRRect(RRect.fromRectAndRadius(rect, corner));
            }
            litGlow.addRRect(
              RRect.fromRectAndRadius(
                rect.inflate(cell * 0.10),
                Radius.circular(math.max(1, cell * 0.16)),
              ),
            );
            if (!reduceMotion && age >= 0 && age < 0.42) {
              final sp = _easeOutCubic(age / 0.42);
              sparks.add((
                Offset(
                  rect.center.dx + (flickerSeed - 0.5) * cell * 1.3 * sp,
                  rect.top - cell * (0.1 + 1.15 * sp),
                ),
                1 - sp,
                cell * 0.055 * (1 - 0.4 * sp),
              ));
            }
          }
        }
      }

      // Scaffold lattice sits behind the facade, so it never crosses the letter windows.
      if (scaffold.getBounds().width > 0) {
        canvas.drawPath(
          scaffold,
          Paint()
            ..color = _alpha(
              Color.lerp(const Color(0xFFF7B93E), c.highlight.color, 0.35)!,
              0.46,
            )
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.55, 0.75 * unit),
        );
      }

      // Tower bodies with a vertical facade gradient.
      canvas.drawPath(
        towerBody,
        Paint()
          ..shader =
              LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [bodyTop, bodyBottom],
              ).createShader(
                Rect.fromLTRB(0, word.gridTop - cell, W, word.baseline),
              ),
      );
      canvas.drawPath(
        towerHighlight,
        Paint()
          ..color = _alpha(edge, 0.42)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.6, 0.85 * unit),
      );
      canvas.drawPath(unlit, Paint()..color = _alpha(glass, 0.42));
      canvas.drawPath(
        unlit,
        Paint()
          ..color = _alpha(edge, 0.12)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.4, 0.45 * unit),
      );

      // Bloom, glazing and hot glints.
      if (litGlow.getBounds().width > 0) {
        canvas.drawPath(
          litGlow,
          Paint()
            ..color = _alpha(warm, 0.50)
            ..maskFilter = MaskFilter.blur(
              BlurStyle.normal,
              math.max(3.0, cell * 0.55),
            ),
        );
      }
      canvas.drawPath(litLow, Paint()..color = _alpha(warm, 0.48));
      canvas.drawPath(litMid, Paint()..color = _alpha(warm, 0.84));
      canvas.drawPath(litHigh, Paint()..color = _alpha(hot, 0.97));
      if (litHigh.getBounds().width > 0) {
        canvas.save();
        canvas.translate(-cell * 0.10, -cell * 0.11);
        canvas.drawPath(litHigh, Paint()..color = _alpha(white, 0.38));
        canvas.restore();
      }

      for (final (pt, phase) in beacons) {
        final blink = reduceMotion
            ? 0.55
            : 0.25 +
                  0.75 * math.pow(math.max(0.0, math.sin(t * 2.4 + phase)), 5);
        final r = math.max(1.4, 2.6 * unit);
        final glowRect = Rect.fromCircle(center: pt, radius: r * 4);
        canvas.drawCircle(
          pt,
          r * 4,
          Paint()
            ..shader = RadialGradient(
              colors: [_alpha(warn, 0.40 * blink), _alpha(warn, 0.0)],
            ).createShader(glowRect),
        );
        canvas.drawCircle(
          pt,
          r,
          Paint()
            ..color = _alpha(
              Color.lerp(warn, white, 0.25)!,
              0.35 + 0.65 * blink,
            ),
        );
      }
      for (final (pt, life, r) in sparks) {
        canvas.drawCircle(
          pt,
          r,
          Paint()..color = _alpha(Color.lerp(warm, white, 0.55)!, 0.80 * life),
        );
      }
    }

    // Drafting baseline and ticks beneath the word row.
    if (line.words.isNotEmpty) {
      final first = line.words.first;
      final x0 = line.words.map((w) => w.x).reduce(math.min) - first.cell * 1.2;
      final x1 =
          line.words.map((w) => w.x + w.cols * w.cell).reduce(math.max) +
          first.cell * 1.2;
      final yy = first.baseline + first.cell * 0.42;
      final basePaint = Paint()
        ..color = _alpha(c.highlight.color, 0.22)
        ..strokeWidth = math.max(0.6, 0.8 * unit);
      canvas.drawLine(Offset(x0, yy), Offset(x1, yy), basePaint);
      for (double tick = x0; tick <= x1; tick += math.max(18, 42 * unit)) {
        canvas.drawLine(
          Offset(tick, yy - 3 * unit),
          Offset(tick, yy + 4 * unit),
          basePaint..color = _alpha(c.highlight.color, 0.24),
        );
      }
    }

    canvas.restore();
  }

  void _drawForeground(
    Canvas canvas,
    double t,
    double unit,
    bool reduceMotion,
  ) {
    if (reduceMotion || _scene.specks.isEmpty) return;
    final c = args.colors;
    final warm = Color.lerp(const Color(0xFFFFC770), c.highlight.color, 0.30)!;
    final cool = Color.lerp(const Color(0xFF8CBFEF), c.secondary.color, 0.24)!;
    final warmDust = Path();
    final coolDust = Path();
    final W = _scene.width;
    final H = _scene.height;
    for (final speck in _scene.specks) {
      final driftX = math.sin(t * speck.speed * 0.7 + speck.phase) * 28 * unit;
      final travel = (t * speck.speed * 13 * unit) % (H * 0.78);
      var yy = speck.y - travel;
      if (yy < H * 0.10) yy += H * 0.78;
      final xx = (speck.x + driftX) % W;
      final fade = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(t * 1.3 + speck.phase));
      final r = speck.size * (0.7 + 0.3 * fade);
      final rect = Rect.fromCircle(center: Offset(xx, yy), radius: r);
      if (speck.warm) {
        warmDust.addOval(rect);
      } else {
        coolDust.addOval(rect);
      }
    }
    canvas.drawPath(coolDust, Paint()..color = _alpha(cool, 0.24));
    canvas.drawPath(warmDust, Paint()..color = _alpha(warm, 0.36));
  }

  @override
  bool shouldRepaint(covariant _ConstructionPainter oldDelegate) {
    if (!identical(oldDelegate._scene, _scene) ||
        oldDelegate.args.lineIndex != args.lineIndex ||
        oldDelegate.args.canvas != args.canvas ||
        oldDelegate.args.colors != args.colors ||
        oldDelegate.args.settings.reduceMotion != args.settings.reduceMotion ||
        oldDelegate.args.settings.textScale != args.settings.textScale) {
      return true;
    }
    // The Mac's frame driver: sleep while ConstructionStyle.demand says nothing moves.
    final last = shown.t;
    final rm = args.settings.reduceMotion;
    return last == null || macDemandDue((at) => _scene.demand(at, rm), rm, last, args.time);
  }
}

// MARK: - Scene layout

class _ConstructionScene {
  _ConstructionScene(this.args) {
    final W = args.canvas.width;
    final H = args.canvas.height;
    width = W;
    height = H;
    horizon = H * 0.82;
    unit = math.max(math.min(math.min(W / 720, H / 700), 1.35), 0.24);
    final baseCell = math.max(
      7.5,
      math.min(24.0, 17.5 * unit * args.settings.textScale.clamp(0.7, 1.35)),
    );
    final preview = args.preview;

    final lineCells = <double>[];
    for (final line in args.lyrics.lines) {
      final widths = line.words.map((w) => _Glyph.columnCount(w.text)).toList();
      if (widths.isEmpty) {
        lineCells.add(baseCell);
        continue;
      }
      int rowCount(double cell) {
        final maxCols = math.max(8, (W * 0.86 / math.max(cell, 1)).floor());
        var rows = 1;
        var used = 0;
        for (final cols in widths) {
          final gap = used == 0 ? 0 : 4;
          if (used > 0 && used + gap + cols > maxCols) {
            rows++;
            used = cols;
          } else {
            used += gap + cols;
          }
        }
        return rows;
      }

      var chosen = baseCell;
      while (chosen > 4.25) {
        final rows = rowCount(chosen);
        if (rows <= 2 && rows * chosen * 9.1 <= H * 0.88) break;
        chosen -= 0.25;
      }
      lineCells.add(math.max(4.0, chosen));
    }

    var seedCounter = 0;
    for (var li = 0; li < args.lyrics.lines.length; li++) {
      final line = args.lyrics.lines[li];
      final cell = lineCells[li];
      final maxCols = math.max(12, (W * 0.86 / math.max(cell, 1)).floor());
      final wordCols = line.words
          .map((w) => _Glyph.columnCount(w.text))
          .toList();
      final packed = <List<int>>[<int>[]];
      var used = 0;
      for (var wi = 0; wi < wordCols.length; wi++) {
        final gap = packed.last.isEmpty ? 0 : 4;
        if (used + gap + wordCols[wi] > maxCols && packed.last.isNotEmpty) {
          packed.add(<int>[wi]);
          used = wordCols[wi];
        } else {
          packed.last.add(wi);
          used += gap + wordCols[wi];
        }
      }
      final rows = packed.length;
      final slot = cell * 9.1;
      final blockH = rows * slot;
      final centerY = H * 0.48;
      final blockTop = centerY - blockH * 0.5 + cell * 0.25;
      final hasNext = li + 1 < args.lyrics.lines.length;
      final nextStart = hasNext ? args.lyrics.lines[li + 1].start : null;
      final lastEnd = line.words.isNotEmpty ? line.words.last.end : line.start;
      final lineEnd = nextStart != null
          ? math.max(line.start + 1.4, math.min(line.end, nextStart - 0.55))
          : math.max(
              lastEnd + 0.9,
              math.min(line.end, args.lyrics.lines.last.start + lastEnd + 5),
            );
      final enter = line.start - riseLead;
      final exit = math.max(lineEnd, line.start + 0.6);
      final words = <_WordPlan>[];
      for (var rowIndex = 0; rowIndex < rows; rowIndex++) {
        final rowWords = packed[rowIndex];
        final totalCols =
            rowWords.fold<int>(0, (a, b) => a + wordCols[b]) +
            4 * math.max(rowWords.length - 1, 0);
        var x = W * 0.5 - totalCols * cell * 0.5;
        final gridTop = blockTop + rowIndex * slot;
        final baseline = gridTop + cell * 7.28;
        for (var wordIndex = 0; wordIndex < rowWords.length; wordIndex++) {
          final wi = rowWords[wordIndex];
          final word = line.words[wi];
          final cols = wordCols[wi];
          final bits = _Glyph.bits(word.text);
          final towers = <_TowerSpec>[];
          var c0 = 0;
          while (c0 < cols) {
            final c1 = math.min(cols, c0 + 2);
            final seed = _hashInt(0x434F4E53, seedCounter++);
            towers.add(
              _TowerSpec(
                c0: c0,
                c1: c1,
                top: gridTop - cell * _lerp(0.28, 0.88, _hash01(seed, 3)),
                phase: _hash01(seed, 5) * math.pi * 2,
                beacon: _hash01(seed, 7) < 0.42,
                antenna: _hash01(seed, 11) < 0.28
                    ? cell * _lerp(0.55, 1.35, _hash01(seed, 13))
                    : 0,
              ),
            );
            c0 += 2;
          }
          final lead = wordIndex == 0 ? enter + 0.08 : word.start - 0.78;
          final riseStart = math.min(
            lead,
            math.max(enter + 0.02, word.start - 0.72),
          );
          words.add(
            _WordPlan(
              start: word.start,
              end: word.end,
              cols: cols,
              rows: 7,
              bits: bits,
              x: x,
              gridTop: gridTop,
              baseline: baseline,
              cell: cell,
              riseStart: riseStart,
              seed: _hashInt(0x57524C44, li * 977 + wi * 43 + 11),
              towers: towers,
            ),
          );
          x += (cols + 4) * cell;
        }
      }
      lines.add(
        _LinePlan(
          index: li,
          start: line.start,
          end: lineEnd,
          enter: enter,
          exit: exit,
          words: words,
        ),
      );
    }
    lineStarts = lines.map((l) => l.enter).toList()..sort();
    events = [
      for (final l in lines) ...[
        l.enter,
        l.exit,
        for (final w in l.words) ...[w.start - 0.1, w.end],
      ],
    ]..sort();

    // Protected lyric box: background site frames are kept outside it so they never cover words.
    var minX = double.infinity, maxX = -double.infinity;
    var minY = double.infinity, maxY = -double.infinity;
    for (final line in lines) {
      for (final w in line.words) {
        minX = math.min(minX, w.x - w.cell * 0.85);
        maxX = math.max(maxX, w.x + w.cols * w.cell + w.cell * 0.85);
        minY = math.min(minY, w.gridTop - w.cell * 2.65);
        maxY = math.max(maxY, w.baseline + w.cell * 0.95);
      }
    }
    if (!minX.isFinite) {
      minX = W * 0.28;
      maxX = W * 0.72;
      minY = H * 0.30;
      maxY = H * 0.66;
    }
    safeRect = Rect.fromLTRB(
      math.max(4.0, minX - 10 * unit),
      math.max(4.0, minY - 8 * unit - 34 * unit),
      math.min(W - 4.0, maxX + 10 * unit),
      math.min(H - 4.0, maxY + 8 * unit),
    );
    final safeGuard = safeRect.inflate(8 * unit);

    // Distant skyline: many more, taller towers for a full built-out city.
    final ambientCount = preview ? 20 : 44;
    final randSeedBase = _hashInt(0x534B59, 0);
    for (var i = 0; i < ambientCount; i++) {
      final seed = _hashInt(randSeedBase, i * 19 + 3);
      final x = W * (i + _lerp(-0.36, 0.36, _hash01(seed, 1))) / ambientCount;
      final widthB = W / ambientCount * _lerp(0.66, 1.36, _hash01(seed, 2));
      final hB =
          (preview ? 88.0 : 144.0) * unit * _lerp(0.34, 1.12, _hash01(seed, 4));
      ambient.add(
        _AmbientTower(
          x: x - widthB * 0.5,
          width: widthB,
          top: horizon - hB,
          columns: math.max(3, (widthB / (11 * unit)).floor()),
          rows: math.max(3, (hB / (14 * unit)).floor()),
          seed: seed,
          beacon: i % 4 == 0,
        ),
      );
    }

    // Midground built-out concrete and glass frames packed into side lanes, never over lyrics.
    final siteWanted = preview ? 4 : 10;
    final lanesPerSide = math.max(1, (siteWanted + 1) ~/ 2);
    for (var i = 0; i < siteWanted; i++) {
      final onLeft = i.isEven;
      final lane = i ~/ 2;
      final zoneX0 = onLeft ? W * 0.010 : safeGuard.right + 6 * unit;
      final zoneX1 = onLeft ? safeGuard.left - 6 * unit : W * 0.990;
      final zoneW = zoneX1 - zoneX0;
      if (zoneW <= 22 * unit) continue;
      final laneW = zoneW / lanesPerSide;
      final seed = _hashInt(0x53495445, (i + 1) * 29);
      final width = math.min(
        laneW * 0.86,
        math.max(22 * unit, W * _lerp(0.052, 0.095, _hash01(seed, 1))),
      );
      if (width < 16 * unit) continue;
      final jitter = _lerp(-0.14, 0.14, _hash01(seed, 2));
      final laneCenter = zoneX0 + (lane + 0.5 + jitter) / lanesPerSide * zoneW;
      final cx = math.min(math.max(laneCenter, zoneX0 + width * 0.5), zoneX1 - width * 0.5);
      final height = H * _lerp(0.18, 0.33, _hash01(seed, 3));
      final baseY = horizon + H * 0.032;
      final frameRect = Rect.fromLTRB(
        cx - width * 0.5 - 2 * unit,
        baseY - height - math.max(6 * unit, height * 0.08),
        cx + width * 0.5 + 2 * unit,
        baseY,
      );
      if (frameRect.inflate(8 * unit).overlaps(safeGuard) ||
          frameRect.left < 0 ||
          frameRect.right > W) {
        continue;
      }
      siteFrames.add(
        _SiteFrame(
          x: cx,
          width: width,
          height: height,
          floors: math.max(5, (height / (22 * unit)).floor()),
          bays: math.max(3, (width / (20 * unit)).floor()),
          seed: seed,
        ),
      );
    }

    final craneBaseY = math.min(H - 18 * unit, horizon + H * 0.018);
    cranes.add(
      _CraneSpec(
        baseX: W * 0.095,
        baseY: craneBaseY,
        mastHeight: math.min(H * 0.48, 276 * unit),
        jib: math.min(W * 0.25, 332 * unit),
        direction: 1,
        phase: 0.4,
        hookDrop: math.min(H * 0.25, 118 * unit),
      ),
    );
    cranes.add(
      _CraneSpec(
        baseX: W * 0.905,
        baseY: craneBaseY,
        mastHeight: math.min(H * 0.40, 224 * unit),
        jib: math.min(W * 0.22, 292 * unit),
        direction: -1,
        phase: 2.1,
        hookDrop: math.min(H * 0.21, 98 * unit),
      ),
    );
    // Extra far-side cranes fill out the skyline and echo the Mac scene's five-crane site.
    cranes.add(
      _CraneSpec(
        baseX: W * 0.032,
        baseY: craneBaseY,
        mastHeight: math.min(H * 0.34, 190 * unit),
        jib: math.min(W * 0.13, 168 * unit),
        direction: 1,
        phase: 5.1,
        hookDrop: math.min(H * 0.10, 64 * unit),
      ),
    );
    cranes.add(
      _CraneSpec(
        baseX: W * 0.968,
        baseY: craneBaseY,
        mastHeight: math.min(H * 0.30, 166 * unit),
        jib: math.min(W * 0.12, 150 * unit),
        direction: -1,
        phase: 1.3,
        hookDrop: math.min(H * 0.09, 52 * unit),
      ),
    );

    if (!args.settings.reduceMotion) {
      final speckCount = preview ? 22 : 76;
      final r = _hashInt(0x53504543, 0);
      for (var i = 0; i < speckCount; i++) {
        final seed = _hashInt(r, i * 23 + 7);
        specks.add(
          _Speck(
            x: _hash01(seed, 1) * W,
            y: _lerp(H * 0.14, H * 0.9, _hash01(seed, 2)),
            size: _lerp(0.65, 2.3, _hash01(seed, 3)) * math.max(unit, 0.55),
            speed: _lerp(0.18, 0.92, _hash01(seed, 4)),
            phase: _hash01(seed, 5) * math.pi * 2,
            warm: _hash01(seed, 6) < 0.42,
          ),
        );
      }
    }
  }

  final EffectStageArgs args;
  late final double width;
  late final double height;
  late final double unit;
  late final double horizon;
  late final Rect safeRect;
  final lines = <_LinePlan>[];
  late final List<double> lineStarts;

  /// Every line's enter and exit and every word's start and end, sorted (for demand).
  late final List<double> events;

  /// ConstructionStyle.demand: 120 fps while towers rise, windows ignite or a line hands over;
  /// 30 fps for crane and dust ambience; sleep between lines.
  FrameDemand demand(double t, bool reduceMotion) {
    final i = lowerBound(events, t - 1.05);
    if (i < events.length && events[i] <= t + 0.55) return const FrameAnimating(120);
    final visible = lines.any((l) => t >= l.enter && t < l.exit + exitTime);
    if (visible && !reduceMotion) return const FrameAnimating(30);
    return FrameIdle(i < events.length ? events[i] : null);
  }
  final ambient = <_AmbientTower>[];
  final siteFrames = <_SiteFrame>[];
  final cranes = <_CraneSpec>[];
  final specks = <_Speck>[];

  static const double riseLead = 0.95;
  static const double exitTime = 0.78;
}

// MARK: - Models

class _TowerSpec {
  const _TowerSpec({
    required this.c0,
    required this.c1,
    required this.top,
    required this.phase,
    required this.beacon,
    required this.antenna,
  });
  final int c0;
  final int c1;
  final double top;
  final double phase;
  final bool beacon;
  final double antenna;
}

class _WordPlan {
  const _WordPlan({
    required this.start,
    required this.end,
    required this.cols,
    required this.rows,
    required this.bits,
    required this.x,
    required this.gridTop,
    required this.baseline,
    required this.cell,
    required this.riseStart,
    required this.seed,
    required this.towers,
  });
  final double start;
  final double end;
  final int cols;
  final int rows;
  final List<bool> bits;
  final double x;
  final double gridTop;
  final double baseline;
  final double cell;
  final double riseStart;
  final int seed;
  final List<_TowerSpec> towers;
}

class _LinePlan {
  const _LinePlan({
    required this.index,
    required this.start,
    required this.end,
    required this.enter,
    required this.exit,
    required this.words,
  });
  final int index;
  final double start;
  final double end;
  final double enter;
  final double exit;
  final List<_WordPlan> words;
}

class _SiteFrame {
  const _SiteFrame({
    required this.x,
    required this.width,
    required this.height,
    required this.floors,
    required this.bays,
    required this.seed,
  });
  final double x;
  final double width;
  final double height;
  final int floors;
  final int bays;
  final int seed;
}

class _AmbientTower {
  const _AmbientTower({
    required this.x,
    required this.width,
    required this.top,
    required this.columns,
    required this.rows,
    required this.seed,
    required this.beacon,
  });
  final double x;
  final double width;
  final double top;
  final int columns;
  final int rows;
  final int seed;
  final bool beacon;
}

class _CraneSpec {
  const _CraneSpec({
    required this.baseX,
    required this.baseY,
    required this.mastHeight,
    required this.jib,
    required this.direction,
    required this.phase,
    required this.hookDrop,
  });
  final double baseX;
  final double baseY;
  final double mastHeight;
  final double jib;
  final double direction;
  final double phase;
  final double hookDrop;
}

class _Speck {
  const _Speck({
    required this.x,
    required this.y,
    required this.size,
    required this.speed,
    required this.phase,
    required this.warm,
  });
  final double x;
  final double y;
  final double size;
  final double speed;
  final double phase;
  final bool warm;
}

// MARK: - Architecture 5x7 window font

class _Glyph {
  static const Map<String, List<int>> _glyphs = {
    'A': [0x0E, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11],
    'B': [0x1E, 0x11, 0x11, 0x1E, 0x11, 0x11, 0x1E],
    'C': [0x0E, 0x11, 0x10, 0x10, 0x10, 0x11, 0x0E],
    'D': [0x1E, 0x11, 0x11, 0x11, 0x11, 0x11, 0x1E],
    'E': [0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x1F],
    'F': [0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x10],
    'G': [0x0E, 0x11, 0x10, 0x17, 0x11, 0x11, 0x0F],
    'H': [0x11, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11],
    'I': [0x1F, 0x04, 0x04, 0x04, 0x04, 0x04, 0x1F],
    'J': [0x07, 0x02, 0x02, 0x02, 0x02, 0x12, 0x0C],
    'K': [0x11, 0x12, 0x14, 0x18, 0x14, 0x12, 0x11],
    'L': [0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x1F],
    'M': [0x11, 0x1B, 0x15, 0x15, 0x11, 0x11, 0x11],
    'N': [0x11, 0x19, 0x15, 0x13, 0x11, 0x11, 0x11],
    'O': [0x0E, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E],
    'P': [0x1E, 0x11, 0x11, 0x1E, 0x10, 0x10, 0x10],
    'Q': [0x0E, 0x11, 0x11, 0x11, 0x15, 0x12, 0x0D],
    'R': [0x1E, 0x11, 0x11, 0x1E, 0x14, 0x12, 0x11],
    'S': [0x0F, 0x10, 0x10, 0x0E, 0x01, 0x01, 0x1E],
    'T': [0x1F, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04],
    'U': [0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E],
    'V': [0x11, 0x11, 0x11, 0x11, 0x11, 0x0A, 0x04],
    'W': [0x11, 0x11, 0x11, 0x15, 0x15, 0x15, 0x0A],
    'X': [0x11, 0x11, 0x0A, 0x04, 0x0A, 0x11, 0x11],
    'Y': [0x11, 0x11, 0x0A, 0x04, 0x04, 0x04, 0x04],
    'Z': [0x1F, 0x01, 0x02, 0x04, 0x08, 0x10, 0x1F],
    '0': [0x0E, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0E],
    '1': [0x04, 0x0C, 0x04, 0x04, 0x04, 0x04, 0x0E],
    '2': [0x0E, 0x11, 0x01, 0x02, 0x04, 0x08, 0x1F],
    '3': [0x1E, 0x01, 0x01, 0x0E, 0x01, 0x01, 0x1E],
    '4': [0x02, 0x06, 0x0A, 0x12, 0x1F, 0x02, 0x02],
    '5': [0x1F, 0x10, 0x1E, 0x01, 0x01, 0x11, 0x0E],
    '6': [0x06, 0x08, 0x10, 0x1E, 0x11, 0x11, 0x0E],
    '7': [0x1F, 0x01, 0x02, 0x04, 0x08, 0x08, 0x08],
    '8': [0x0E, 0x11, 0x11, 0x0E, 0x11, 0x11, 0x0E],
    '9': [0x0E, 0x11, 0x11, 0x0F, 0x01, 0x02, 0x0C],
    "'": [0x04, 0x04, 0, 0, 0, 0, 0],
    '\u2019': [0x04, 0x04, 0, 0, 0, 0, 0],
    '-': [0, 0, 0, 0x1F, 0, 0, 0],
    '!': [0x04, 0x04, 0x04, 0x04, 0x04, 0, 0x04],
    '?': [0x0E, 0x11, 0x01, 0x02, 0x04, 0, 0x04],
    '.': [0, 0, 0, 0, 0, 0, 0x04],
    ',': [0, 0, 0, 0, 0, 0x04, 0x08],
    '&': [0x0C, 0x12, 0x14, 0x08, 0x15, 0x12, 0x0D],
  };

  static String _normalize(String text) =>
      text.toUpperCase().replaceAll(RegExp(r'\s+'), '');

  static int columnCount(String text) {
    final n = _normalize(text).length;
    return math.max(1, n * 6 - 1);
  }

  static List<bool> bits(String text) {
    final chars = _normalize(text).split('');
    final cols = columnCount(text);
    final result = List<bool>.filled(cols * 7, false);
    if (chars.isEmpty) return result;
    var colOffset = 0;
    for (var ci = 0; ci < chars.length; ci++) {
      final rows = _glyphs[chars[ci]] ?? _glyphs['?']!;
      for (var col = 0; col < 5; col++) {
        final bit = 1 << (4 - col);
        for (var row = 0; row < 7; row++) {
          if ((rows[row] & bit) != 0) {
            result[row * cols + colOffset + col] = true;
          }
        }
      }
      colOffset += 6;
    }
    return result;
  }
}

// MARK: - Math helpers

Color _alpha(Color c, double a) =>
    c.withValues(alpha: (c.a * a).clamp(0.0, 1.0));
double _lerp(double a, double b, double t) => a + (b - a) * t;
double _clamp01(double x) => x.clamp(0.0, 1.0);
double _smoothstep(double e0, double e1, double x) {
  if (e1 == e0) return x < e0 ? 0.0 : 1.0;
  final t = _clamp01((x - e0) / (e1 - e0));
  return t * t * (3 - 2 * t);
}

double _easeOutCubic(double t) {
  final u = 1 - _clamp01(t);
  return 1 - u * u * u;
}

double _easeInOutCubic(double t) {
  final x = _clamp01(t);
  return x < 0.5 ? 4 * x * x * x : 1 - math.pow(-2 * x + 2, 3) / 2;
}

double _spring(double age, double response, double damping) {
  if (age <= 0) return 0;
  final w0 = 2 * math.pi / response;
  final wd = w0 * math.sqrt(math.max(1 - damping * damping, 1e-6));
  return 1 -
      math.exp(-damping * w0 * age) *
          (math.cos(wd * age) + damping * w0 / wd * math.sin(wd * age));
}

int _lastIndex(List<double> a, double x) {
  var lo = 0;
  var hi = a.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (a[mid] <= x) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo - 1;
}

int _hashInt(int seed, int salt) {
  var x = (seed * 374761393 + salt * 668265263 + 0x5BD1E995) & 0x7fffffff;
  x = ((x ^ (x >> 13)) * 1274126177) & 0x7fffffff;
  x = x ^ (x >> 16);
  return x & 0x7fffffff;
}

double _hash01(int seed, int salt) {
  final x = _hashInt(seed, salt);
  return (x & 0xffffff) / 0xffffff;
}
