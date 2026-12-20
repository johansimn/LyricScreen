import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/album_colors.dart';
import '../../core/models.dart';
import '../color_utils.dart';
import 'effect_stage.dart';
import 'glyph_fx.dart' show FxRandom;
import 'mac_kit.dart';

/// Construction, ported from ConstructionStyle.swift: a twilight construction site where each
/// lyric word is built from a cluster of rising towers. A 5x7 architectural window font lights the
/// facade windows in the exact shape of the letters as each word is sung. Blueprint lines, lattice
/// cranes, scaffolding, dust and warning beacons give the scene depth; a neon-lit city, wet ground,
/// hazard tape, barriers, cones and site props make it read as a building site, all kept clear of
/// the lyric box.
///
/// Pure function of song time: the skyline layout, backing towers, glyph masks and particles are
/// built once (`prepare`); spring rises, window ignition, crane sway and exit fades are all
/// closed-form in t.
class ConstructionStage extends StatefulWidget {
  const ConstructionStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  State<ConstructionStage> createState() => _ConstructionStageState();
}

/// The stage's picture and frame demand at song time t, for tests.
@visibleForTesting
({void Function(Canvas canvas, Size size, double t) paint, FrameDemand Function(double t) demand}) debugConstructionFrames(EffectStageArgs args) {
  final env = MacEnv.of(args);
  final scene = _sceneFor(args, env);
  return (
    paint: (canvas, size, t) => _ConstructionPainter(args.atTime(t), env, scene, MacShownFrame()).paint(canvas, size),
    demand: (t) => scene.demand(t, env.reduceMotion),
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
          style: TextStyle(color: args.colors.text.color, fontSize: 24, fontWeight: FontWeight.w700),
        ),
      );
    }
    final env = MacEnv.of(args);
    return Semantics(
      label: args.line.displayText,
      child: SizedBox(
        width: args.canvas.width,
        height: args.canvas.height,
        child: RepaintBoundary(
          child: CustomPaint(painter: _ConstructionPainter(args, env, _sceneFor(args, env), _shown), size: args.canvas),
        ),
      ),
    );
  }
}

// The skyline, site frames, cranes and particles are laid out once per song and stage
// environment, so repaint frames reuse the immutable plan.
final Map<String, _Scene> _scenes = <String, _Scene>{};

_Scene _sceneFor(EffectStageArgs a, MacEnv env) {
  final lyrics = a.lyrics;
  final duration = a.duration ?? (lyrics.lines.isEmpty ? 0.0 : lyrics.lines.last.end + 4);
  final key = '${identityHashCode(lyrics)}|$duration|${env.canvas.width.toStringAsFixed(1)}x${env.canvas.height.toStringAsFixed(1)}|'
      '${env.sizeScale.toStringAsFixed(3)}|${env.fullScreen}|${env.reduceMotion}|${env.lowPower}|${env.seed}|${env.topInset.toStringAsFixed(1)}';
  final hit = _scenes.remove(key);
  if (hit != null) return _scenes[key] = hit;
  final scene = _Scene.prepare(MacTimeline.of(lyrics, duration), env);
  _scenes[key] = scene;
  if (_scenes.length > 12) _scenes.remove(_scenes.keys.first);
  return scene;
}

// MARK: - Plan

class _TowerSpec {
  const _TowerSpec(this.c0, this.c1, this.top, this.phase, this.beacon, this.antenna);
  final int c0, c1;
  final double top; // unrisen top, canvas coordinates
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
  final double start, end;
  final int cols, rows;
  final List<bool> bits; // row-major, cols * rows
  final double x; // left edge of the glyph grid
  final double gridTop, baseline, cell, riseStart;
  final int seed;
  final List<_TowerSpec> towers;
}

class _LinePlan {
  const _LinePlan(this.index, this.start, this.end, this.enter, this.exit, this.words);
  final int index;
  final double start, end, enter, exit;
  final List<_WordPlan> words;
}

class _AmbientTower {
  const _AmbientTower(this.x, this.width, this.top, this.columns, this.rows, this.seed, this.beacon, this.crown, this.antenna);
  final double x, width, top;
  final int columns, rows, seed;
  final bool beacon;
  final int crown;
  final double antenna;
}

class _Star {
  const _Star(this.x, this.y, this.size, this.phase, this.twinkle);
  final double x, y, size, phase, twinkle;
}

class _SiteFrame {
  const _SiteFrame(this.x, this.width, this.height, this.floors, this.bays, this.seed);
  final double x, width, height;
  final int floors, bays, seed;
}

class _LightPole {
  const _LightPole(this.x, this.baseY, this.height, this.lean, this.phase);
  final double x, baseY, height, lean, phase;
}

class _WeldFlash {
  const _WeldFlash(this.x, this.y, this.phase, this.rate);
  final double x, y, phase, rate;
}

class _UmedaSpec {
  const _UmedaSpec(this.centerX, this.baseY, this.towerWidth, this.gap, this.height);
  final double centerX, baseY, towerWidth, gap, height;
}

class _CraneSpec {
  const _CraneSpec(this.baseX, this.baseY, this.mastHeight, this.jib, this.direction, this.phase, this.hookDrop);
  final double baseX, baseY, mastHeight, jib;
  final double direction; // -1 left, +1 right
  final double phase, hookDrop;
}

class _Speck {
  const _Speck(this.x, this.y, this.size, this.speed, this.phase, this.warm);
  final double x, y, size, speed, phase;
  final bool warm;
}

class _Scene {
  _Scene({
    required this.lines,
    required this.ambient,
    required this.cranes,
    required this.specks,
    required this.events,
    required this.starts,
    required this.unit,
    required this.width,
    required this.height,
    required this.stars,
    required this.siteFrames,
    required this.lightPoles,
    required this.welds,
    required this.umeda,
    required this.safeRect,
    required this.seed,
  });

  final List<_LinePlan> lines;
  final List<_AmbientTower> ambient;
  final List<_CraneSpec> cranes;
  final List<_Speck> specks;
  final List<double> events;
  final List<double> starts;
  final double unit;
  final double width, height;
  final List<_Star> stars;
  final List<_SiteFrame> siteFrames;
  final List<_LightPole> lightPoles;
  final List<_WeldFlash> welds;
  final _UmedaSpec umeda;

  /// Protected rectangle covering every lyric tower (including roof gear and baselines).
  /// Background structures, cranes and props are placed outside this box so nothing crosses the
  /// words.
  final Rect safeRect;
  final int seed;

  static const riseLead = 0.95;
  static const exitTime = 0.78;

  static _Scene prepare(MacTimeline tl, MacEnv env) {
    final W = env.W, H = env.H;
    final unit = math.max(math.min(math.min(W / 1512, H / 560), env.maxContentScale), 0.17);
    final immersive = env.fullScreen;
    final preview = !env.fullScreen; // the phone's window stage and tiles are the Mac's preview surface
    final baseCell = math.max(7.5, math.min(26.0, 18.6 * unit * env.sizeScale));
    const wordGap = 5;
    const rowSlot = 9.4;
    final maxWidthFraction = immersive ? 0.86 : 0.88;
    final topInset = env.topInset;

    // Choose the largest cell size that fits each line in at most two rows and within the
    // canvas height. Longer lines wrap instead of shrinking into unreadably small windows.
    final lineCells = <double>[];
    for (final line in tl.lines) {
      final widths = [for (final w in line.words) _Glyph.columnCount(w.text)];
      if (widths.isEmpty) {
        lineCells.add(baseCell);
        continue;
      }
      int rowCount(double cell) {
        final maxCols = math.max(8, (W * maxWidthFraction / math.max(cell, 1)).floor());
        var rows = 1, used = 0;
        for (final cols in widths) {
          final gap = used == 0 ? 0 : wordGap;
          if (used > 0 && used + gap + cols > maxCols) {
            rows += 1;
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
        if (rows <= 2 && rows * chosen * rowSlot <= (H - topInset) * 0.80) break;
        chosen -= 0.25;
      }
      lineCells.add(math.max(4.0, chosen));
    }

    final lines = <_LinePlan>[];
    final events = <double>[];
    final starts = <double>[];
    for (var li = 0; li < tl.lines.length; li++) {
      final line = tl.lines[li];
      final cell = lineCells[li];
      final maxCols = math.max(12, (W * maxWidthFraction / math.max(cell, 1)).floor());
      final wordCols = [for (final w in line.words) _Glyph.columnCount(w.text)];
      final packed = <List<int>>[<int>[]];
      var used = 0;
      for (var wi = 0; wi < wordCols.length; wi++) {
        final cols = wordCols[wi];
        final gap = packed.last.isEmpty ? 0 : wordGap;
        if (used + gap + cols > maxCols && packed.last.isNotEmpty) {
          packed.add([wi]);
          used = cols;
        } else {
          packed.last.add(wi);
          used += gap + cols;
        }
      }
      final rows = packed.length;
      final slot = cell * rowSlot;
      final blockH = rows * slot;
      final centerY = topInset + (H - topInset) * 0.48;
      final blockTop = centerY - blockH * 0.5 + cell * 0.12;
      final nextStart = li + 1 < tl.lines.length ? tl.lines[li + 1].start : null;
      final lastEnd = line.words.isEmpty ? line.start : line.words.last.end;
      final lineEnd = nextStart != null
          ? math.max(line.start + 1.4, math.min(line.end, nextStart - 0.55))
          : math.max(lastEnd + 0.9, math.min(line.end, tl.duration - 0.45));
      final enter = line.start - riseLead;
      final exit = math.max(lineEnd, line.start + 0.6);
      final words = <_WordPlan>[];
      for (var rowIndex = 0; rowIndex < packed.length; rowIndex++) {
        final rowWords = packed[rowIndex];
        final totalCols = rowWords.fold<int>(0, (s, i) => s + wordCols[i]) + wordGap * math.max(rowWords.length - 1, 0);
        var x = W * 0.5 - totalCols * cell * 0.5;
        final gridTop = blockTop + rowIndex * slot;
        final baseline = gridTop + cell * 7.28;
        for (var wordIndex = 0; wordIndex < rowWords.length; wordIndex++) {
          final wi = rowWords[wordIndex];
          final word = line.words[wi];
          final cols = wordCols[wi];
          final rng = FxRandom(env.seed, li * 131 + wi * 17 + 7);
          final towers = <_TowerSpec>[];
          var c0 = 0;
          while (c0 < cols) {
            final c1 = math.min(cols, c0 + 2);
            final topLift = cell * rng.range(0.28, 0.88);
            final hasBeacon = rng.unit() < 0.42;
            final antenna = rng.unit() < 0.28 ? cell * rng.range(0.55, 1.35) : 0.0;
            towers.add(_TowerSpec(c0, c1, gridTop - topLift, rng.range(0, 6.28), hasBeacon, antenna));
            c0 += 2;
          }
          final lead = wordIndex == 0 ? enter + 0.08 : word.start - 0.78;
          final riseStart = math.min(lead, math.max(enter + 0.02, word.start - 0.72));
          words.add(_WordPlan(
            start: word.start,
            end: word.end,
            cols: cols,
            rows: 7,
            bits: _Glyph.bits(word.text),
            x: x,
            gridTop: gridTop,
            baseline: baseline,
            cell: cell,
            riseStart: riseStart,
            seed: env.seed + li * 977 + wi * 43 + 11,
            towers: towers,
          ));
          x += (cols + wordGap) * cell;
        }
      }
      lines.add(_LinePlan(li, line.start, lineEnd, enter, exit, words));
      starts.add(enter);
      events
        ..add(enter)
        ..add(exit);
      for (final w in line.words) {
        events
          ..add(w.start - 0.1)
          ..add(w.end);
      }
    }
    starts.sort();

    // Distant skyline: layered, low-contrast silhouettes along the horizon, with tiny warm
    // windows. A second row of darker nearer buildings gives the city real depth.
    final rand = FxRandom(env.seed, 0x434F4E53);
    final horizon = H * 0.84;
    final ambientCount = immersive ? 54 : (preview ? 20 : 36);
    final ambient = <_AmbientTower>[];
    for (var i = 0; i < ambientCount; i++) {
      final x = W * (i + rand.range(-0.36, 0.36)) / ambientCount;
      final width = W / ambientCount * rand.range(0.62, 1.34);
      final h = (immersive ? 236 : 136) * unit * rand.range(0.32, 1.12);
      final seed = rand.next();
      final crown = rand.range(0, 3.99).truncate();
      final antenna = rand.unit() < 0.28 ? 12 * unit * rand.range(0.6, 1.8) : 0.0;
      ambient.add(_AmbientTower(x, width, horizon - h, math.max(2, (width / (12 * unit)).truncate()), math.max(2, (h / (16 * unit)).truncate()),
          seed, i % 4 == 0, crown, antenna));
    }

    // Buildable sky: a sparse field of stars above the city glow.
    final starCount = immersive ? 116 : (preview ? 28 : 70);
    final stars = <_Star>[
      for (var i = 0; i < starCount; i++)
        _Star(rand.range(0, W), rand.range(H * 0.02, H * 0.56), rand.range(0.45, 1.35) * math.max(unit, 0.6), rand.range(0, 6.28),
            rand.range(0.35, 1.35)),
    ];

    // Protected lyric box: every word's towers, roof gear, antenna and baseline.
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
      minX = W * 0.32;
      maxX = W * 0.68;
      minY = H * 0.30;
      maxY = H * 0.66;
    }
    final safeX0 = math.max(4.0, minX - 10 * unit);
    final safeX1 = math.min(W - 4, maxX + 10 * unit);
    // Reserve room above the words for the outgoing line's handover lift (up to ~40u).
    final safeY0 = math.max(topInset + 2, minY - 8 * unit - 34 * unit);
    final safeY1 = math.min(H - 4, maxY + 8 * unit);
    final safeRect = Rect.fromLTWH(safeX0, safeY0, math.max(8, safeX1 - safeX0), math.max(8, safeY1 - safeY0));
    final safeGuard = safeRect.inflate(8 * unit);

    // Midground: a dense row of tall, built-out concrete and glass frames packed into the side
    // margins in lanes, never across the lyric block.
    final siteWanted = immersive ? 8 : (preview ? 3 : 6);
    final lanesPerSide = math.max(1, (siteWanted + 1) ~/ 2);
    final siteFrames = <_SiteFrame>[];
    for (var i = 0; i < siteWanted; i++) {
      final onLeft = i.isEven;
      final lane = i ~/ 2;
      final zoneX0 = onLeft ? W * 0.010 : safeGuard.right + 6 * unit;
      final zoneX1 = onLeft ? safeGuard.left - 6 * unit : W * 0.990;
      final zoneW = zoneX1 - zoneX0;
      if (!(zoneW > 22 * unit)) continue;
      final laneW = zoneW / lanesPerSide;
      final width = math.min(laneW * 0.86, math.max(22 * unit, W * rand.range(0.052, 0.095)));
      if (!(width >= 16 * unit)) continue;
      final jitter = rand.range(-0.14, 0.14);
      final laneCenter = zoneX0 + (lane + 0.5 + jitter) / lanesPerSide * zoneW;
      final cx = math.min(math.max(laneCenter, zoneX0 + width * 0.5), zoneX1 - width * 0.5);
      final height = H * (0.18 + 0.15 * rand.unit());
      final baseY = horizon + H * 0.032;
      final rect = Rect.fromLTWH(cx - width * 0.5 - 2 * unit, baseY - height - math.max(6 * unit, height * 0.08), width + 4 * unit,
          height + math.max(6 * unit, height * 0.08));
      if (rect.overlaps(safeGuard) || rect.left < 0 || rect.right > W) continue;
      siteFrames.add(_SiteFrame(cx, width, height, math.max(5, (height / (22 * unit)).truncate()), math.max(3, (width / (20 * unit)).truncate()),
          rand.next()));
    }

    // Site light poles stay in the side margins. Their beams point outward/up, away from the
    // protected lyric box.
    final lightPoles = <_LightPole>[
      if (W * 0.045 < safeGuard.left - 10 * unit) _LightPole(W * 0.045, H * 0.965, math.min(H * 0.34, 190 * unit), -0.06, 0.3),
      if (W * 0.955 > safeGuard.right + 10 * unit) _LightPole(W * 0.955, H * 0.965, math.min(H * 0.31, 174 * unit), 0.06, 2.4),
    ];

    // Welding flashes tucked near the low steelwork at the edges, outside the lyric box.
    final welds = <_WeldFlash>[];
    const weldPhase = [0.2, 2.6, 4.4, 1.1, 3.5, 5.2], weldRate = [2.2, 1.8, 2.6, 2.0, 2.4, 2.9];
    final weldX = [W * 0.08, W * 0.14, W * 0.22, W * 0.78, W * 0.86, W * 0.94];
    for (var i = 0; i < weldX.length; i++) {
      final pt = Offset(weldX[i], H * (0.70 + 0.11 * rand.unit()));
      if (safeGuard.contains(pt)) continue;
      welds.add(_WeldFlash(pt.dx, pt.dy, weldPhase[i], weldRate[i]));
    }

    // The Umeda Sky Building: two slim towers linked by a circular rooftop observatory ring.
    final umedaHeight = math.min(H * 0.285, (immersive ? 205 : 146) * unit);
    final umedaTower = math.max(11 * unit, math.min(W * 0.021, (immersive ? 32 : 27) * unit));
    final umeda = _UmedaSpec(W * 0.845, horizon + H * 0.006, umedaTower, umedaTower * 0.82, umedaHeight);

    // Lattice tower cranes flank the site. Their jibs and trolleys ride above the protected lyric
    // box, and hooks drop only in the clear air above it, so nothing crosses the words.
    final craneBaseY = math.min(H - 18 * unit, horizon + H * 0.018);
    final craneTopY = math.max(topInset + 12 * unit, safeGuard.top - math.max(14 * unit, H * 0.035));
    final cranes = <_CraneSpec>[];
    final leftCraneX = math.min(W * 0.075, math.max(W * 0.03, safeGuard.left * 0.42));
    final rightCraneX = math.max(W * 0.925, math.min(W * 0.97, safeGuard.right + (W - safeGuard.right) * 0.42));
    if (leftCraneX < safeGuard.left - 9 * unit) {
      final mastH = math.max(H * 0.14, craneBaseY - craneTopY);
      final hookRoom = math.max(0.0, safeGuard.top - 8 * unit - (craneTopY + 14 * unit));
      cranes.add(_CraneSpec(leftCraneX, craneBaseY, mastH, math.min(W * 0.25, 332 * unit), 1, 0.4,
          math.min(math.min(H * 0.25, 118 * unit), hookRoom * 0.82)));
    }
    if (rightCraneX > safeGuard.right + 9 * unit) {
      final mastH = math.max(H * 0.14, craneBaseY - (craneTopY - H * 0.02));
      final hookRoom = math.max(0.0, safeGuard.top - 8 * unit - ((craneTopY - H * 0.02) + 14 * unit));
      cranes.add(_CraneSpec(rightCraneX, craneBaseY, mastH, math.min(W * 0.22, 292 * unit), -1, 2.1,
          math.min(math.min(H * 0.21, 98 * unit), hookRoom * 0.82)));
    }
    // A smaller distant crane in whichever side margin has room, still outside the lyric box.
    final smallX = (safeGuard.left > W * 0.23) ? W * 0.19 : (W - safeGuard.right > W * 0.23 ? W * 0.81 : -1.0);
    if (smallX > 0 && (smallX < safeGuard.left - 8 * unit || smallX > safeGuard.right + 8 * unit)) {
      final mastH = math.max(H * 0.10, craneBaseY - (craneTopY + H * 0.12));
      final hookRoom = math.max(0.0, safeGuard.top - 8 * unit - (craneTopY + H * 0.12 + 10 * unit));
      cranes.add(_CraneSpec(smallX, craneBaseY, mastH, math.min(W * 0.15, 196 * unit), smallX < W * 0.5 ? 1 : -1, 4.3,
          math.min(H * 0.12, hookRoom * 0.75)));
    }
    // Two extra far-side tower cranes silhouette the wider built-out site. Their mast tops stay
    // above the lyric box's top edge so no steel can cross the words.
    for (final (x, side, heightFrac, jibW, phase) in [(W * 0.030, true, 0.64, 0.12, 5.1), (W * 0.970, false, 0.58, 0.11, 1.3)]) {
      if (side && x > safeGuard.left - 10 * unit) continue;
      if (!side && x < safeGuard.right + 10 * unit) continue;
      final candidateTop = craneTopY + H * (1 - heightFrac) * 0.22;
      final backTop = math.min(candidateTop, safeGuard.top - 16 * unit);
      if (!(backTop > topInset + 6 * unit)) continue;
      final mastH = math.max(H * 0.08, craneBaseY - backTop);
      final hookRoom = math.max(0.0, safeGuard.top - 8 * unit - (backTop + 12 * unit));
      cranes.add(_CraneSpec(x, craneBaseY, mastH, math.min(W * jibW, 170 * unit), side ? 1 : -1, phase, math.min(H * 0.09, hookRoom * 0.70)));
    }

    // Rising dust and weld sparks. Reduced on battery and when motion is reduced.
    final speckCount = env.reduceMotion ? 0 : (env.lowPower ? 34 : (immersive ? 156 : (preview ? 28 : 80)));
    final specks = <_Speck>[];
    for (var i = 0; i < speckCount; i++) {
      final x = rand.range(0, W), y = rand.range(H * 0.12, H * 0.92);
      final size = rand.range(0.65, 2.5) * math.max(unit, 0.55);
      final speed = rand.range(0.18, 0.96), phase = rand.range(0, 6.28);
      specks.add(_Speck(x, y, size, speed, phase, rand.unit() < 0.48));
    }

    return _Scene(
      lines: lines,
      ambient: ambient,
      cranes: cranes,
      specks: specks,
      events: events..sort(),
      starts: starts,
      unit: unit,
      width: W,
      height: H,
      stars: stars,
      siteFrames: siteFrames,
      lightPoles: lightPoles,
      welds: welds,
      umeda: umeda,
      safeRect: safeRect,
      seed: env.seed,
    );
  }

  /// ConstructionStyle.demand: 120 fps while towers rise, windows ignite or a line hands over;
  /// 30 fps for crane/dust ambience; sleep between lines.
  FrameDemand demand(double t, bool reduceMotion) {
    final i = lowerBound(events, t - 1.05);
    if (i < events.length && events[i] <= t + 0.55) return const FrameAnimating(120);
    final visible = lines.any((l) => t >= l.enter && t < l.exit + exitTime);
    if (visible && !reduceMotion) return const FrameAnimating(30);
    return FrameIdle(i < events.length ? events[i] : null);
  }

  /// The seed as the Mac's UInt64, modulo [m].
  int seedMod(int m) => _umod(seed, m);
}

// MARK: - Drawing

const _clear = RGBA(0, 0, 0, 0);
const _white = RGBA(1, 1, 1);

Paint _fill(RGBA c) => Paint()..color = c.color;

Paint _stroke(RGBA c, double width, {StrokeCap cap = StrokeCap.butt, StrokeJoin join = StrokeJoin.miter}) => Paint()
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = cap
  ..strokeJoin = join
  ..color = c.color;

/// A SwiftUI gradient's stops as Flutter colours. SwiftUI interpolates premultiplied, so a fully
/// transparent stop has no colour of its own: it fades each neighbour out in that neighbour's own
/// colour (Flutter would fade toward its black and darken the glow). Colours are evenly spaced
/// unless [stops] are given.
(List<Color>, List<double>) _premul(List<RGBA> colors, List<double>? stops) {
  final at = stops ?? [for (var i = 0; i < colors.length; i++) colors.length == 1 ? 0.0 : i / (colors.length - 1)];
  final out = <Color>[], pos = <double>[];
  for (var i = 0; i < colors.length; i++) {
    final c = colors[i];
    if (c.a > 0) {
      out.add(c.color);
      pos.add(at[i]);
      continue;
    }
    final prev = i > 0 && colors[i - 1].a > 0 ? colors[i - 1] : null;
    final next = i + 1 < colors.length && colors[i + 1].a > 0 ? colors[i + 1] : null;
    for (final n in [prev ?? next, if (prev != null && next != null) next]) {
      out.add((n ?? c).alpha(0).color);
      pos.add(at[i]);
    }
  }
  return (out, pos);
}

/// `.linearGradient(Gradient(colors:), startPoint:, endPoint:)`.
Shader _linear(Offset a, Offset b, List<RGBA> colors, [List<double>? stops]) {
  final (cs, at) = _premul(colors, stops);
  return ui.Gradient.linear(a, b, cs, at);
}

/// `.radialGradient(Gradient(colors:), center:, startRadius: 0, endRadius:)`.
Shader _radial(Offset c, double r, List<RGBA> colors, [List<double>? stops]) {
  final (cs, at) = _premul(colors, stops);
  return macRadial(c, 0, r, cs, at);
}

Path _circle(Offset c, double r) => Path()..addOval(Rect.fromCircle(center: c, radius: r));

/// `Path(roundedRect:cornerRadius:)`, whose corners SwiftUI makes continuous.
Path _round(Rect r, double radius) => macContinuousRect(r, radius);

RRect _rr(Rect r, double radius) => RRect.fromRectAndRadius(r, Radius.circular(radius));

class _ConstructionPainter extends CustomPainter {
  _ConstructionPainter(this.args, this.env, this.p, this.shown);

  final EffectStageArgs args;
  final MacEnv env;
  final _Scene p;
  final MacShownFrame shown;

  LyricColors get c => env.colors;

  @override
  void paint(Canvas canvas, Size size) {
    final t = args.time;
    shown.t = t;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    _drawBackground(canvas, t);
    _drawCranes(canvas, t);
    _drawBackdropWash(canvas);
    final current = _lastIndex(p.starts, t);
    if (current > 0) _drawLine(canvas, p.lines[current - 1], true, t);
    if (current >= 0) _drawLine(canvas, p.lines[current], false, t);
    _drawForeground(canvas, t);
    canvas.restore();
  }

  // MARK: Scene

  void _drawBackground(Canvas canvas, double t) {
    final bg = env.album;
    final deep = const RGBA(0.014, 0.022, 0.038).mix(bg?.shadow ?? const RGBA(0.02, 0.03, 0.05), 0.42);
    final mid = const RGBA(0.048, 0.072, 0.108).mix(bg?.surface ?? const RGBA(0.06, 0.09, 0.13), 0.35);
    final dusk = const RGBA(0.10, 0.075, 0.10).mix(c.highlight, 0.18);
    final glow = c.highlight.alpha(0.22);
    final W = p.width, H = p.height;
    final u = p.unit;

    // Deep twilight sky, warmer at the horizon where the city lights scatter.
    canvas.drawRect(Rect.fromLTWH(0, 0, W, H),
        Paint()..shader = _linear(Offset(W * 0.5, 0), Offset(W * 0.5, H), [deep, mid, deep.mix(dusk, 0.42), deep], const [0, 0.42, 0.78, 1]));

    // Stars sit behind the city haze and dissolve toward the horizon.
    _drawStars(canvas, t);

    // Horizon haze behind the skyline.
    final horizon = H * 0.84;
    canvas.drawRect(Rect.fromLTWH(0, horizon - H * 0.34, W, H * 0.54),
        Paint()..shader = _radial(Offset(W * 0.5, horizon * 0.84), W * 0.58, [glow, c.secondary.alpha(0.10), _clear]));

    // Blueprint grid: fine drafting lines, a stronger datum and dimension ticks.
    final gridStep = math.max(22.0, 46 * u);
    final grid = Path();
    for (var y = horizon % gridStep; y < H; y += gridStep) {
      grid
        ..moveTo(0, y)
        ..lineTo(W, y);
    }
    for (var x = (W % gridStep) * 0.5; x < W; x += gridStep) {
      grid
        ..moveTo(x, 0)
        ..lineTo(x, H);
    }
    canvas.drawPath(grid, _stroke(const RGBA(0.55, 0.74, 0.94).mix(c.highlight, 0.20).alpha(0.085), 0.7));
    canvas.drawLine(Offset(0, horizon), Offset(W, horizon), _stroke(c.secondary.alpha(0.34), 1.1));
    final tickPaint = _stroke(c.highlight.alpha(0.26), 0.9);
    for (var tick = 0.0; tick <= W; tick += gridStep * 4) {
      canvas.drawLine(Offset(tick, horizon - 5 * u), Offset(tick, horizon + 7 * u), tickPaint);
    }

    // Distant skyline: varied crowns and antennas, with tiny lit windows.
    final drift = env.reduceMotion ? 0.0 : math.sin(t * 0.055) * 3.0 * u;
    final body = const RGBA(0.032, 0.048, 0.070).mix(c.secondary, 0.14);
    final bodyNear = const RGBA(0.024, 0.036, 0.054).mix(c.secondary, 0.10);
    final rim = c.highlight.alpha(0.16);
    final farWin = c.highlight.alpha(0.36);
    final bodies = Path(), bodiesNear = Path(), roofs = Path(), antennas = Path(), farWindows = Path();
    for (var i = 0; i < p.ambient.length; i++) {
      final b = p.ambient[i];
      final x0 = b.x + drift * (0.4 + 0.6 * _hash01(b.seed, 1));
      final rect = Rect.fromLTWH(x0, b.top, b.width, horizon - b.top);
      (i % 3 == 0 ? bodiesNear : bodies).addRect(rect);
      // Roof shapes: flat, stepped shoulder or a slim crown block.
      switch (b.crown) {
        case 1:
          roofs.addRect(Rect.fromLTWH(x0 + b.width * 0.16, b.top - 8 * u, b.width * 0.68, 8 * u));
        case 2:
          roofs.addRect(Rect.fromLTWH(x0 + b.width * 0.3, b.top - 15 * u, b.width * 0.4, 15 * u));
        case 3:
          roofs
            ..addRect(Rect.fromLTWH(x0, b.top - 5 * u, b.width * 0.22, 5 * u))
            ..addRect(Rect.fromLTWH(x0 + b.width * 0.78, b.top - 5 * u, b.width * 0.22, 5 * u));
      }
      if (b.antenna > 0) {
        final ax = x0 + b.width * (0.35 + 0.3 * _hash01(b.seed, 7));
        antennas
          ..moveTo(ax, b.top - (b.crown == 2 ? 15 * u : 0))
          ..lineTo(ax, b.top - b.antenna);
      }
      final ww = b.width / math.max(b.columns, 1) * 0.40;
      final wh = (horizon - b.top) / math.max(b.rows, 1) * 0.30;
      for (var r = 0; r < b.rows; r++) {
        for (var col = 0; col < b.columns; col++) {
          if (!(_hash01(b.seed, r * 97 + col * 31 + 5) > 0.58)) continue;
          final wx = x0 + (col + 0.30) * b.width / math.max(b.columns, 1);
          final wy = b.top + (r + 0.35) * (horizon - b.top) / math.max(b.rows, 1);
          farWindows.addRect(Rect.fromLTWH(wx, wy, math.max(1.2, ww), math.max(1.2, wh)));
        }
      }
    }
    canvas.drawPath(bodies, _fill(body.alpha(0.84)));
    canvas.drawPath(bodiesNear, _fill(bodyNear.alpha(0.88)));
    canvas.drawPath(roofs, _fill(body.alpha(0.86)));
    canvas.drawPath(antennas, _stroke(rim, 0.75));
    canvas.drawPath(bodies, _stroke(rim, 0.65));
    canvas.drawPath(farWindows, _fill(farWin));

    // A low horizon gradient anchors the site.
    canvas.drawRect(Rect.fromLTWH(0, horizon, W, H - horizon),
        Paint()..shader = _linear(Offset(W * 0.5, horizon), Offset(W * 0.5, H), [deep.mix(c.secondary, 0.12).alpha(0.72), deep.alpha(0.97)]));

    // Cyberpunk layer over the skyline: neon signs, holo billboards, coloured rim light and
    // rain. Rain and billboards are kept out of the protected lyric box.
    _drawCyberpunkSky(canvas, t, horizon);
    // Site ground: receding slab joints, hoarding, wet neon reflections and steel frames.
    _drawSiteGround(canvas, horizon);
    _drawCyberpunkGround(canvas, t, horizon);
    _drawSiteFrames(canvas, t, horizon);
    // The Umeda Sky Building, tucked into the skyline on the right, after the unfinished site
    // frames so its twin towers and Floating Garden ring stay visible.
    _drawUmeda(canvas, t, drift);
    // Unmistakable construction props (site sign, hard hat, barriers, cones, excavator) live only
    // in clear space outside the lyric box.
    _drawConstructionProps(canvas, t);
    _drawLightPoles(canvas, t);
    _drawWeldFlashes(canvas, t);
  }

  void _drawStars(Canvas canvas, double t) {
    if (p.stars.isEmpty) return;
    final low = Path(), mid = Path(), high = Path();
    for (final s in p.stars) {
      final tw = env.reduceMotion ? 0.6 : 0.5 + 0.5 * math.sin(t * s.twinkle + s.phase);
      final r = math.max(0.45, s.size * (0.72 + 0.42 * tw));
      final rect = Rect.fromCircle(center: Offset(s.x, s.y), radius: r);
      (tw > 0.72 ? high : (tw > 0.36 ? mid : low)).addOval(rect);
    }
    canvas.drawPath(low, _fill(const RGBA(0.75, 0.84, 1.0).alpha(0.22)));
    canvas.drawPath(mid, _fill(c.text.alpha(0.42)));
    canvas.drawPath(high, _fill(const RGBA(1.0, 0.93, 0.82).alpha(0.78)));
  }

  void _drawUmeda(Canvas canvas, double t, double drift) {
    final um = p.umeda;
    final tw = um.towerWidth, gap = um.gap, h = um.height;
    if (!(tw > 1 && h > 4)) return;
    final top = um.baseY - h;
    final ringW0 = (tw * 2 + gap) * 1.12;
    final halfRing = ringW0 * 0.5 + 6;
    var cx = math.min(math.max(um.centerX + drift * 0.30, halfRing + 4), p.width - halfRing - 4);
    // Slide the landmark into the nearest side margin if the lyric box reaches its usual spot;
    // skip it entirely if neither margin is wide enough for it to clear the words.
    if (cx + halfRing > p.safeRect.left && cx - halfRing < p.safeRect.right) {
      final rightCx = p.safeRect.right + halfRing + 8;
      final leftCx = p.safeRect.left - halfRing - 8;
      if (rightCx <= p.width - halfRing - 2) {
        cx = rightCx;
      } else if (leftCx >= halfRing + 2) {
        cx = leftCx;
      } else {
        return;
      }
    }
    final leftX = cx - gap * 0.5 - tw;
    final rightX = cx + gap * 0.5;
    final uu = math.max(p.unit, 0.55);
    final secondary = c.secondary;
    final body = const RGBA(0.048, 0.068, 0.094).mix(secondary, 0.15);
    final bodyLit = const RGBA(0.065, 0.086, 0.112).mix(c.highlight, 0.07);
    final rim = c.highlight.alpha(0.30);
    final coolRim = const RGBA(0.55, 0.73, 0.92).alpha(0.22);

    // Two slim shafts, each with a light edge and fine mullions.
    final towers = Path(), litEdges = Path(), mullions = Path(), windows = Path();
    final floors = math.max(7, (h / (11 * uu)).truncate());
    for (final (side, tx) in [(0, leftX), (1, rightX)]) {
      final inset = 1.2 * uu;
      towers.addRect(Rect.fromLTWH(tx, top + 2 * uu, tw, um.baseY - top - 2 * uu));
      // Crown shoulder on the outside edge of each tower.
      final shoulderW = tw * 0.34;
      final sx = side == 0 ? tx : tx + tw - shoulderW;
      towers.addRect(Rect.fromLTWH(sx, top - 5 * uu, shoulderW, 7 * uu));
      litEdges
        ..moveTo(tx + inset, top + 2 * uu)
        ..lineTo(tx + inset, um.baseY);
      if (side == 1) {
        litEdges
          ..moveTo(tx + tw - inset, top + 2 * uu)
          ..lineTo(tx + tw - inset, um.baseY);
      }
      for (var col = 0; col < 3; col++) {
        final mx = tx + tw * (col + 1) / 4;
        mullions
          ..moveTo(mx, top + 5 * uu)
          ..lineTo(mx, um.baseY - 2 * uu);
      }
      for (var r = 0; r < floors; r++) {
        final fy = top + 8 * uu + r * (um.baseY - top - 12 * uu) / math.max(floors, 1);
        mullions
          ..moveTo(tx, fy)
          ..lineTo(tx + tw, fy);
        for (var col = 0; col < 3; col++) {
          if (!(_hash01(env.seed + 0x554D454441, side * 137 + r * 31 + col * 7 + 3) > 0.56)) continue;
          final wx = tx + tw * (col + 0.26) / 3.2;
          windows.addRect(Rect.fromLTWH(wx, fy + 2.2 * uu, tw / 5.2, math.max(1.2, 3.8 * uu)));
        }
      }
    }
    canvas.drawPath(towers, Paint()..shader = _linear(Offset(0, top), Offset(0, um.baseY), [bodyLit, body]));
    canvas.drawPath(towers, _stroke(coolRim, 0.7));
    canvas.drawPath(mullions, _stroke(secondary.alpha(0.24), 0.55));
    canvas.drawPath(litEdges, _stroke(rim, 0.8));
    canvas.drawPath(windows, _fill(c.highlight.alpha(0.55)));

    // The Floating Garden: a ring bridge linking both tower crowns.
    final ringW = (tw * 2 + gap) * 1.12;
    final ringH = math.max(tw * 0.54, 9 * uu);
    final ringC = Offset(cx, top + ringH * 0.66);
    final ringRect = Rect.fromCenter(center: ringC, width: ringW, height: ringH);
    final ringLine = math.max(1.8 * uu, tw * 0.27);
    final ring = Path()..addOval(ringRect);
    canvas.drawPath(ring, _stroke(body.alpha(0.10), ringLine + 2.4 * uu));
    canvas.drawPath(ring, _stroke(bodyLit.alpha(0.96), ringLine));
    canvas.drawPath(ring, _stroke(rim.alpha(0.48), 0.9 * uu));
    canvas.drawPath(Path()..addOval(ringRect.deflate(ringLine * 0.58)), _stroke(coolRim.alpha(0.42), 0.65 * uu));
    // A narrow connecting deck just below the ring.
    final deckY = ringC.dy + ringH * 0.34;
    final deck = _round(Rect.fromLTWH(leftX - 2.5 * uu, deckY, rightX + tw - leftX + 5 * uu, math.max(1.6 * uu, 3.2 * uu)), 1 * uu);
    canvas.drawPath(deck, _fill(bodyLit.alpha(0.92)));
    canvas.drawPath(deck, _stroke(rim.alpha(0.38), 0.6));
    // Tiny warm lamps dotted around the ring give the silhouette its signature glow.
    final lamps = Path();
    for (var i = 0; i < 11; i++) {
      final ang = math.pi * 0.08 + i / 10 * math.pi * 0.84;
      final pt = Offset(ringC.dx + math.cos(ang) * ringW * 0.47, ringC.dy + math.sin(ang) * ringH * 0.52);
      lamps.addOval(Rect.fromCircle(center: pt, radius: 1.0 * uu));
    }
    canvas.drawPath(lamps, _fill(c.highlight.alpha(0.62)));
    // Slow aviation beacon at the crown.
    final blink = env.reduceMotion ? 0.55 : 0.30 + 0.70 * math.pow(math.max(0.0, math.sin(t * 1.7 + 1.2)), 5);
    final bp = Offset(cx, ringC.dy - ringH * 0.5 - 2.5 * uu);
    final br = math.max(1.3, 2.2 * uu);
    canvas.drawPath(_circle(bp, br * 3.4), Paint()..shader = _radial(bp, br * 3.4, [RGBA(1.0, 0.32, 0.2, 0.34 * blink), _clear]));
    canvas.drawPath(_circle(bp, br), _fill(RGBA(1.0, 0.42, 0.28, 0.55 + 0.45 * blink)));
  }

  void _drawSiteGround(Canvas canvas, double horizon) {
    final W = p.width, H = p.height;
    final u = math.max(p.unit, 0.55);
    // Receding slab joints on the ground plane.
    final joints = Path();
    final vanish = Offset(W * 0.5, horizon - H * 0.08);
    for (var i = -5; i <= 5; i++) {
      final bx = W * 0.5 + i * W * 0.16;
      joints
        ..moveTo(vanish.dx, vanish.dy)
        ..lineTo(bx, H);
    }
    for (var k = 1; k <= 3; k++) {
      final f = k / 4.0;
      final yy = horizon + (H - horizon) * f * f;
      joints
        ..moveTo(0, yy)
        ..lineTo(W, yy);
    }
    canvas.drawPath(joints, _stroke(c.secondary.alpha(0.11), 0.7));

    // Site hoarding fence along the horizon.
    final fence = Path();
    final fenceY = horizon + 2.5 * u;
    final fenceH = math.max(6 * u, H * 0.022);
    fence
      ..moveTo(0, fenceY)
      ..lineTo(W, fenceY);
    final posts = math.max(12, (W / (44 * u)).truncate());
    for (var i = 0; i <= posts; i++) {
      final x = W * i / posts;
      fence
        ..moveTo(x, fenceY - fenceH)
        ..lineTo(x, fenceY + 2 * u);
    }
    fence
      ..moveTo(0, fenceY - fenceH)
      ..lineTo(W, fenceY - fenceH);
    canvas.drawPath(fence, _stroke(const RGBA(0.50, 0.62, 0.72).mix(c.secondary, 0.25).alpha(0.25), 0.8));
  }

  void _drawSiteFrames(Canvas canvas, double t, double horizon) {
    if (p.siteFrames.isEmpty) return;
    final u = math.max(p.unit, 0.55);
    final warm = const RGBA(1.0, 0.72, 0.36).mix(c.highlight, 0.35);
    final concrete = const RGBA(0.035, 0.05, 0.068).mix(c.secondary, 0.12);
    final steel = const RGBA(0.55, 0.65, 0.74).mix(c.secondary, 0.30);
    for (final frame in p.siteFrames) {
      final baseY = horizon + p.height * 0.030;
      final x0 = frame.x - frame.width * 0.5;
      final top = baseY - frame.height;
      final w = frame.width, h = frame.height;
      final capH0 = math.max(6 * u, h * 0.08);
      final frameBox = Rect.fromLTWH(x0 - 4 * u, top - capH0 - 2 * u, w + 8 * u, h + capH0 + 4 * u);
      if (Rect.fromLTRB(frameBox.left - 8 * u, frameBox.top - 6 * u, frameBox.right + 8 * u, frameBox.bottom + 6 * u).overlaps(p.safeRect)) continue;
      final bay = w / math.max(frame.bays, 1);
      final floorH = h / math.max(frame.floors, 1);
      // Lower floors are already built out: glass curtain wall, cladding and lit windows. The
      // upper floors stay open steel and scaffold, so the site looks well under way.
      final builtRatio = 0.56 + 0.32 * _hash01(frame.seed, 911);
      final builtFloors = math.max(2, math.min(frame.floors - 1, (frame.floors * builtRatio).truncate()));
      final openFloors = math.max(1, frame.floors - builtFloors);
      final builtTop = top + openFloors * floorH;
      final inset = w * 0.08;
      final glass = const RGBA(0.07, 0.12, 0.17).mix(c.secondary, 0.22);
      final glassLitCool = const RGBA(0.52, 0.78, 1.0).mix(c.highlight, 0.24);
      // Dark unfinished mass behind the open frame.
      canvas.drawPath(_round(Rect.fromLTWH(x0 + inset, top + h * 0.12, w - inset * 2, h * 0.88), 1),
          Paint()..shader = _linear(Offset(0, top), Offset(0, baseY), [concrete.mix(c.secondary, 0.12).alpha(0.62), concrete.alpha(0.78)]));
      final builtRect = Rect.fromLTWH(x0 + inset * 0.55, builtTop, w - inset * 1.1, math.max(1, baseY - builtTop));
      canvas.drawPath(
          _round(builtRect, 1.5),
          Paint()
            ..shader = _linear(builtRect.topLeft, builtRect.bottomRight,
                [glass.alpha(0.82), glass.mix(c.highlight, 0.10).alpha(0.62), concrete.alpha(0.90)]));
      // Lit window grid across every completed floor.
      final closeWindows = Path(), warmWindows = Path(), coolWindows = Path(), mullions = Path();
      final wCols = math.max(4, frame.bays * 2);
      final wRows = builtFloors * 2;
      final cellW = builtRect.width / wCols;
      final cellH = builtRect.height / math.max(wRows, 1);
      for (var col = 0; col <= wCols; col++) {
        final mx = builtRect.left + col * cellW;
        mullions
          ..moveTo(mx, builtRect.top)
          ..lineTo(mx, builtRect.bottom);
      }
      for (var r = 0; r < wRows; r++) {
        for (var col = 0; col < wCols; col++) {
          final hsh = _hash01(frame.seed, r * 131 + col * 17 + 3);
          if (!(hsh > 0.46)) continue;
          final wr = Rect.fromLTWH(builtRect.left + (col + 0.22) * cellW, builtRect.top + (r + 0.22) * cellH, math.max(1.1, cellW * 0.56),
              math.max(1.1, cellH * 0.46));
          (hsh > 0.78 ? closeWindows : (hsh > 0.62 ? warmWindows : coolWindows)).addRect(wr);
        }
      }
      canvas.drawPath(closeWindows, _fill(warm.alpha(0.24)));
      canvas.drawPath(warmWindows, _fill(warm.alpha(0.64)));
      canvas.drawPath(coolWindows, _fill(glassLitCool.alpha(0.46)));
      canvas.drawPath(mullions, _stroke(steel.alpha(0.12), 0.55));
      final slabs = Path(), columns = Path(), braces = Path(), netting = Path();
      for (var b = 0; b <= frame.bays; b++) {
        final cx = x0 + b * bay;
        columns
          ..moveTo(cx, top)
          ..lineTo(cx, baseY);
      }
      // Open upper floors get denser cross-bracing and safety netting.
      final netCols = frame.bays * 2;
      for (var col = 0; col <= netCols; col++) {
        final nx = x0 + w * col / math.max(netCols, 1);
        netting
          ..moveTo(nx, top)
          ..lineTo(nx, builtTop);
      }
      for (var f = 0; f < openFloors; f++) {
        final ny = top + f * floorH;
        netting
          ..moveTo(x0, ny + floorH * 0.5)
          ..lineTo(x0 + w, ny + floorH * 0.5);
      }
      for (var f = 0; f <= frame.floors; f++) {
        final yy = top + f * floorH;
        slabs
          ..moveTo(x0, yy)
          ..lineTo(x0 + w, yy);
      }
      // A few open bays get cross-bracing; the rest stay concrete slabs.
      for (var f = 0; f < frame.floors; f++) {
        for (var b = 0; b < frame.bays; b++) {
          final threshold = f < openFloors ? 0.48 : 0.68;
          if (!(_hash01(frame.seed, f * 37 + b * 11 + 5) > threshold)) continue;
          final bx0 = x0 + b * bay, by0 = top + f * floorH;
          braces
            ..moveTo(bx0, by0)
            ..lineTo(bx0 + bay, by0 + floorH)
            ..moveTo(bx0 + bay, by0)
            ..lineTo(bx0, by0 + floorH);
        }
      }
      canvas.drawPath(slabs, _stroke(steel.alpha(0.22), 0.85));
      canvas.drawPath(columns, _stroke(steel.alpha(0.18), 0.8));
      canvas.drawPath(braces, _stroke(warm.alpha(0.15), 0.65));
      canvas.drawPath(netting, _stroke(steel.alpha(0.15), 0.55));
      // Scaffold cage outlines at the top of each unfinished frame.
      final capH = math.max(6 * u, h * 0.08);
      final scaffold = Path()..addRect(Rect.fromLTWH(x0 - 2 * u, top - capH, w + 4 * u, capH));
      final scafBays = math.max(2, frame.bays + 1);
      for (var b = 0; b <= scafBays; b++) {
        final cx = x0 - 2 * u + (w + 4 * u) * b / scafBays;
        scaffold
          ..moveTo(cx, top - capH)
          ..lineTo(cx, top);
      }
      canvas.drawPath(scaffold, _stroke(steel.alpha(0.24), 0.7));
      // Rooftop plant and a slim antenna crown the frame, with a red aircraft beacon.
      final roofH = math.max(4 * u, h * 0.035);
      final roofBox = Rect.fromLTWH(x0 + w * 0.34, top - capH - roofH, w * 0.28, roofH);
      canvas.drawPath(_round(roofBox, 1), _fill(concrete.mix(steel, 0.32).alpha(0.9)));
      final mastX = x0 + w * 0.62;
      canvas.drawLine(Offset(mastX, roofBox.top), Offset(mastX, roofBox.top - h * 0.11), _stroke(steel.alpha(0.55), math.max(0.7, 1.0 * u)));
      final beaconP = Offset(mastX, roofBox.top - h * 0.11);
      final beaconBlink = env.reduceMotion ? 0.55 : 0.25 + 0.75 * math.pow(math.max(0.0, math.sin(t * 2.2 + _umod(frame.seed, 13))), 5);
      final beaconR = math.max(1.2, 2.2 * u);
      canvas.drawPath(_circle(beaconP, beaconR * 3.8), Paint()..shader = _radial(beaconP, beaconR * 3.8, [RGBA(1.0, 0.28, 0.18, 0.42 * beaconBlink), _clear]));
      canvas.drawPath(_circle(beaconP, beaconR), _fill(RGBA(1.0, 0.38, 0.24, 0.45 + 0.55 * beaconBlink)));
      // Work lights hang from the upper floors, pulsing gently.
      for (var k = 0; k < 3; k++) {
        final seed = k * 53 + 9;
        final lx = x0 + w * (0.20 + 0.60 * _hash01(frame.seed, seed));
        final ly = top + h * (0.14 + 0.34 * _hash01(frame.seed, seed + 1));
        final pulse = env.reduceMotion ? 0.6 : 0.55 + 0.45 * math.sin(t * (0.9 + 0.5 * k) + _umod(frame.seed, 7));
        final r = math.max(1.0, 1.35 * u);
        final glowR = math.max(5 * u, 10 * u);
        final at = Offset(lx, ly);
        canvas.drawPath(_circle(at, glowR), Paint()..shader = _radial(at, glowR, [warm.alpha(0.22 * pulse), _clear]));
        canvas.drawPath(_circle(at, r), _fill(warm.mix(_white, 0.45).alpha(0.45 + 0.5 * pulse)));
      }
    }
  }

  void _drawLightPoles(Canvas canvas, double t) {
    if (p.lightPoles.isEmpty) return;
    final u = math.max(p.unit, 0.55);
    final steel = const RGBA(0.45, 0.55, 0.65).mix(c.secondary, 0.35);
    final lamp = const RGBA(1.0, 0.86, 0.58).mix(c.highlight, 0.32);
    final sweep = env.reduceMotion ? 0.0 : 0.05 * math.sin(t * 0.22);
    for (final pole in p.lightPoles) {
      final base = Offset(pole.x, pole.baseY);
      final head = Offset(pole.x + pole.lean * pole.height, pole.baseY - pole.height);
      final flick = env.reduceMotion ? 1.0 : 0.86 + 0.14 * math.sin(t * 0.75 + pole.phase);
      canvas.drawLine(base, head, _stroke(steel.alpha(0.55), 1.2 * math.max(u, 0.7)));
      // Tiny crossbar and lamp housing.
      canvas.drawLine(Offset(head.dx - 5 * u, head.dy), Offset(head.dx + 5 * u, head.dy), _stroke(steel.alpha(0.6), 1.1 * math.max(u, 0.7)));

      // A low, soft beam aimed outward off the side of the frame, strictly away from the
      // protected lyric box.
      final leftPole = pole.x < p.width * 0.5;
      final ang = (leftPole ? math.pi - 0.26 : 0.26) + sweep * (leftPole ? -1 : 1);
      final reach = pole.height * 1.55;
      final edgeA = Offset(head.dx + math.cos(ang - 0.15) * reach, head.dy + math.sin(ang - 0.15) * reach);
      final edgeB = Offset(head.dx + math.cos(ang + 0.15) * reach, head.dy + math.sin(ang + 0.15) * reach);
      final coneBox = Rect.fromLTRB(math.min(head.dx, math.min(edgeA.dx, edgeB.dx)), math.min(head.dy, math.min(edgeA.dy, edgeB.dy)),
          math.max(head.dx, math.max(edgeA.dx, edgeB.dx)), math.max(head.dy, math.max(edgeA.dy, edgeB.dy)));
      if (!coneBox.overlaps(p.safeRect.inflate(6 * u))) {
        final cone = Path()
          ..moveTo(head.dx, head.dy)
          ..lineTo(edgeA.dx, edgeA.dy)
          ..lineTo(edgeB.dx, edgeB.dy)
          ..close();
        canvas.drawPath(
            cone,
            Paint()
              ..shader = _linear(head, Offset((edgeA.dx + edgeB.dx) * 0.5, (edgeA.dy + edgeB.dy) * 0.5),
                  [lamp.alpha(0.13 * flick), lamp.alpha(0.025 * flick), _clear]));
      }
      final glowR = math.max(18 * u, pole.height * 0.16);
      canvas.drawPath(_circle(head, glowR), Paint()..shader = _radial(head, glowR, [lamp.alpha(0.34 * flick), lamp.alpha(0.10 * flick), _clear]));
      canvas.drawPath(_round(Rect.fromLTWH(head.dx - 5.5 * u, head.dy - 2.2 * u, 11 * u, 4.4 * u), 1.2 * u), _fill(lamp.mix(_white, 0.5).alpha(0.82 * flick)));
    }
  }

  void _drawWeldFlashes(Canvas canvas, double t) {
    if (env.reduceMotion || env.lowPower || p.welds.isEmpty) return;
    final u = math.max(p.unit, 0.55);
    final weldGuard = Rect.fromLTRB(p.safeRect.left - 36 * u, p.safeRect.top - 32 * u, p.safeRect.right + 36 * u, p.safeRect.bottom + 32 * u);
    for (final weld in p.welds) {
      final wave = math.sin(t * weld.rate * 2 * math.pi + weld.phase);
      final flash = math.pow(math.max(0.0, wave), 22).toDouble();
      if (!(flash > 0.015)) continue;
      final pt = Offset(weld.x, weld.y);
      if (weldGuard.contains(pt)) continue;
      final glowR = math.max(16 * u, 30 * u * (0.45 + 0.55 * flash));
      canvas.drawPath(_circle(pt, glowR),
          Paint()..shader = _radial(pt, glowR, [RGBA(0.78, 0.88, 1.0, 0.42 * flash), RGBA(1.0, 0.74, 0.38, 0.14 * flash), _clear]));
      final arm = math.max(3.5 * u, 11 * u * flash);
      final star = Path()
        ..moveTo(pt.dx - arm, pt.dy)
        ..lineTo(pt.dx + arm, pt.dy)
        ..moveTo(pt.dx, pt.dy - arm)
        ..lineTo(pt.dx, pt.dy + arm);
      canvas.drawPath(star, _stroke(const RGBA(0.92, 0.96, 1.0, 0.80), math.max(0.7, 1.2 * u)));
      canvas.drawPath(_circle(pt, math.max(1.0, 2.0 * u)), _fill(_white));
    }
  }

  // MARK: Hazard graphics and cyberpunk background

  /// A high-visibility panel with diagonal hazard stripes: barriers, fencing tape, the site sign
  /// border and crane hooks, so every part of the site reads as construction.
  void _drawHazardBar(Canvas canvas, Rect rect, RGBA base, RGBA stripe, double unit) {
    if (!(rect.width > 0.6 && rect.height > 0.6)) return;
    final shape = _round(rect, math.min(rect.height * 0.22, 3.5 * unit));
    canvas.drawPath(shape, _fill(base));
    canvas.save();
    canvas.clipPath(shape);
    final stripes = Path();
    final step = math.max(5.0 * unit, rect.height * 1.15);
    final slant = rect.height * 0.92;
    for (var x = rect.left - slant - step; x < rect.right + slant + step; x += step) {
      stripes
        ..moveTo(x, rect.bottom)
        ..lineTo(x + slant, rect.top)
        ..lineTo(x + slant + step * 0.48, rect.top)
        ..lineTo(x + step * 0.48, rect.bottom)
        ..close();
    }
    canvas.drawPath(stripes, _fill(stripe));
    canvas.restore();
    canvas.drawPath(shape, _stroke(const RGBA(0, 0, 0, 0.46), math.max(0.55, 0.8 * unit)));
  }

  void _drawCyberpunkSky(Canvas canvas, double t, double horizon) {
    final W = p.width, H = p.height;
    final u = math.max(p.unit, 0.55);
    final top = env.topInset;
    const cyan = RGBA(0.10, 0.86, 1.0);
    const magenta = RGBA(1.0, 0.18, 0.72);
    const violet = RGBA(0.52, 0.28, 1.0);
    const white = RGBA(0.95, 0.98, 1.0);
    final safe = p.safeRect.inflate(10 * u);
    final motion = env.reduceMotion ? 0.0 : 1.0;
    final breathe = env.reduceMotion ? 0.65 : 0.5 + 0.5 * math.sin(t * 0.55);

    // Coloured side haze: magenta from the left, cyan from the right, violet across the horizon.
    canvas.drawRect(Rect.fromLTWH(0, horizon - H * 0.55, W * 0.52, H * 0.64),
        Paint()..shader = _radial(Offset(0, horizon * 0.85), W * 0.46, [magenta.alpha(0.15 + 0.05 * breathe), violet.alpha(0.06), magenta.alpha(0)]));
    canvas.drawRect(Rect.fromLTWH(W * 0.48, horizon - H * 0.55, W * 0.52, H * 0.64),
        Paint()..shader = _radial(Offset(W, horizon * 0.85), W * 0.46, [cyan.alpha(0.15 + 0.05 * breathe), violet.alpha(0.05), cyan.alpha(0)]));
    canvas.drawRect(
        Rect.fromLTWH(0, horizon - H * 0.16, W, H * 0.20),
        Paint()
          ..shader = _linear(Offset(0, horizon - H * 0.16), Offset(0, horizon + H * 0.04),
              [_clear, magenta.alpha(0.09 + 0.03 * breathe), cyan.alpha(0.08 + 0.03 * breathe), _clear]));

    // Vertical neon signs bolted to the skyline towers. They stay outside the lyric box.
    final drift = motion * math.sin(t * 0.055) * 3.0 * u;
    for (var i = 0; i < p.ambient.length; i += 2) {
      final b = p.ambient[i];
      if (!(b.top < horizon - 16 * u)) continue;
      final x0 = b.x + drift * (0.4 + 0.6 * _hash01(b.seed, 1));
      final h1 = _hash01(b.seed, 23);
      final h2 = _hash01(b.seed, 29);
      final signW = math.max(3.2 * u, math.min(7.5 * u, b.width * 0.15));
      final signH = math.max(16 * u, math.min(horizon - b.top - 8 * u, (30 + 58 * h1) * u));
      final sx = x0 + b.width * (0.20 + 0.55 * h2);
      final sy = b.top + math.max(4 * u, (horizon - b.top) * 0.12);
      final rect = Rect.fromLTWH(sx, sy, signW, signH);
      if (!(rect.left > 2 && rect.right < W - 2) || rect.inflate(5 * u).overlaps(safe)) continue;
      final col = i % 4 == 0 ? magenta : (i % 4 == 2 ? cyan : const RGBA(1.0, 0.62, 0.16));
      final flick = env.reduceMotion ? 0.86 : 0.68 + 0.32 * math.sin(t * (1.1 + 1.3 * h1) + i * 1.7).abs();
      canvas.drawPath(_round(rect, 1.2 * u), _fill(const RGBA(0.02, 0.025, 0.045, 0.84)));
      canvas.drawPath(_round(rect.inflate(2.2 * u), 2.2 * u), _fill(col.alpha(0.12 * flick)));
      canvas.drawPath(_round(rect, 1.2 * u), _stroke(col.alpha(0.62 * flick), math.max(0.65, 0.95 * u)));
      // Stacked neon glyph blocks run down the sign like vertical East-Asian lettering.
      final glyphs = Path(), bars = Path();
      final glyphCount = math.max(2, (signH / (8 * u)).truncate());
      for (var k = 0; k < glyphCount; k++) {
        final gy = rect.top + (k + 0.5) * signH / glyphCount;
        final gw = signW * 0.56;
        final gh = math.min(signH / glyphCount * 0.52, 4.6 * u);
        final off = (k.isEven ? -1 : 1) * signW * 0.08;
        final gr = Rect.fromLTWH(rect.center.dx + off - gw * 0.5, gy - gh * 0.5, gw, gh);
        if (k % 3 == 2) {
          glyphs.addOval(Rect.fromLTRB(gr.left + gw * 0.18, gr.top, gr.right - gw * 0.18, gr.bottom));
        } else {
          glyphs.addRect(gr);
        }
        bars
          ..moveTo(rect.left + 0.7 * u, gy + gh * 0.72)
          ..lineTo(rect.right - 0.7 * u, gy + gh * 0.72);
      }
      canvas.drawPath(glyphs, _fill(col.mix(white, 0.45).alpha(0.82 * flick)));
      canvas.drawPath(bars, _stroke(col.alpha(0.30 * flick), math.max(0.4, 0.55 * u)));
    }

    // Holographic billboards in the upper corners, only where they clear the lyric box.
    final panelW = math.min(W * 0.155, 208 * u);
    final panelH = math.min(H * 0.215, 98 * u);
    for (final side in const [-1, 1]) {
      final px = side < 0 ? W * 0.032 : W - W * 0.032 - panelW;
      final py = top + H * 0.095;
      final rect = Rect.fromLTWH(px, py, panelW, panelH);
      if (!(panelW > 80 * u && rect.top > top + 4 && rect.bottom < horizon - 14 * u) || rect.inflate(8 * u).overlaps(safe)) continue;
      final accent = side < 0 ? cyan : magenta;
      final sub = side < 0 ? magenta : cyan;
      final flick = motion == 0 ? 0.9 : 0.76 + 0.24 * math.sin(t * 0.9 + side).abs();
      final panel = _round(rect, 3 * u);
      canvas.drawPath(_round(rect.inflate(5 * u), 5 * u), _fill(accent.alpha(0.08 * flick)));
      canvas.drawPath(panel, Paint()..shader = _linear(rect.topLeft, rect.bottomRight, const [RGBA(0.02, 0.07, 0.14, 0.80), RGBA(0.10, 0.025, 0.18, 0.72)]));
      canvas.drawPath(panel, _stroke(accent.alpha(0.62 * flick), math.max(0.75, 1.15 * u)));
      // Scanline texture.
      final scan = Path();
      for (var sy = rect.top + 3 * u; sy < rect.bottom - 2 * u; sy += 4.2 * u) {
        scan
          ..moveTo(rect.left + 2 * u, sy)
          ..lineTo(rect.right - 2 * u, sy);
      }
      canvas.drawPath(scan, _stroke(white.alpha(0.075), math.max(0.4, 0.55 * u)));
      // Large abstract ad glyphs.
      final adGlyphs = Path();
      final inner = Rect.fromLTRB(rect.left + 12 * u, rect.top + 11 * u, rect.right - 12 * u, rect.bottom - 11 * u);
      const colsB = 4, rowsB = 2;
      final cellW = inner.width / (colsB * 2);
      final cellH = inner.height / (rowsB * 2 + 1);
      for (var r = 0; r < rowsB; r++) {
        for (var cc = 0; cc < colsB; cc++) {
          final h = _hash01(p.seed + side + 3, r * 17 + cc * 5 + 3);
          if (!(h > 0.28)) continue;
          final rw = cellW * (1.0 + 0.6 * h);
          adGlyphs.addRRect(_rr(Rect.fromLTWH(inner.left + cc * cellW * 2, inner.top + r * cellH * 2.1 + cellH * 0.2, rw, cellH * 1.25), 1.2 * u));
        }
      }
      canvas.drawPath(adGlyphs, _fill(accent.mix(white, 0.35).alpha(0.36 * flick)));
      // A moving scan sweep inside the billboard.
      final sweepPhase = motion == 0 ? 0.5 : (t * 0.23 + (side < 0 ? 0.0 : 0.5)) % 1.0;
      final sweepY = rect.top + 3 * u + (rect.height - 6 * u) * sweepPhase;
      canvas.drawRect(Rect.fromLTWH(rect.left + 2 * u, sweepY, rect.width - 4 * u, math.max(1.2, 1.8 * u)), _fill(accent.mix(white, 0.6).alpha(0.28 * flick)));
      MacText.draw(canvas, side < 0 ? 'OSAKA // 24H' : 'SITE 04 // BUILD', MacFont.system(math.max(7.5, 10.5 * u), weight: FontWeight.w700, mono: true),
          sub.mix(white, 0.35).alpha(0.82).color, Offset(rect.right - 7 * u, rect.bottom - 7 * u),
          anchor: const MacAnchor(1, 1));
      // Corner brackets.
      final brackets = Path();
      final arm = 9 * u;
      for (final (cx, cy, dx, dy) in [
        (rect.left, rect.top, 1.0, 1.0),
        (rect.right, rect.top, -1.0, 1.0),
        (rect.left, rect.bottom, 1.0, -1.0),
        (rect.right, rect.bottom, -1.0, -1.0),
      ]) {
        brackets
          ..moveTo(cx + dx * arm, cy)
          ..lineTo(cx, cy)
          ..lineTo(cx, cy + dy * arm);
      }
      canvas.drawPath(brackets, _stroke(sub.alpha(0.7 * flick), math.max(0.8, 1.3 * u)));
    }

    // Rain streaks across the exposed sky, skipping every drop that would cross the lyrics.
    if (!env.reduceMotion) {
      final count = env.lowPower ? 26 : 72;
      final rain = Path(), rainBright = Path();
      final seed97 = p.seedMod(97);
      for (var i = 0; i < count; i++) {
        final a = _frac(i * 0.6180339 + seed97 * 0.013);
        final b = _frac(i * 0.381966 + 0.37);
        final cc = _frac(i * 0.754877 + 0.11);
        final speed = 0.26 + 0.34 * cc;
        final yy = _rem(b + t * speed, 1.0) * (H + 30) - 15;
        final xx = _rem(a * W + yy * 0.16 + math.sin(t * 0.5 + cc * 9) * 5 * u, W + 40) - 20;
        final len = (8 + 24 * cc) * u;
        final drop = Rect.fromLTWH(math.min(xx, xx + len * 0.16) - 2 * u, math.min(yy, yy - len) - 2 * u, (len * 0.16).abs() + 4 * u, len + 4 * u);
        if (drop.overlaps(safe)) continue;
        (i % 4 == 0 ? rainBright : rain)
          ..moveTo(xx, yy)
          ..lineTo(xx + len * 0.16, yy - len);
      }
      canvas.drawPath(rain, _stroke(cyan.mix(white, 0.45).alpha(0.15), math.max(0.5, 0.8 * u), cap: StrokeCap.round));
      canvas.drawPath(rainBright, _stroke(white.mix(magenta, 0.20).alpha(0.24), math.max(0.6, 1.0 * u), cap: StrokeCap.round));
    }
  }

  void _drawCyberpunkGround(Canvas canvas, double t, double horizon) {
    final W = p.width, H = p.height;
    final u = math.max(p.unit, 0.55);
    const cyan = RGBA(0.10, 0.86, 1.0);
    const magenta = RGBA(1.0, 0.18, 0.72);
    const amber = RGBA(1.0, 0.68, 0.20);
    final safe = p.safeRect.inflate(8 * u);
    final motion = env.reduceMotion ? 0.0 : 1.0;

    // Wet reflective ground: vertical neon smears running from the horizon to the bottom edge.
    final streakCount = env.lowPower ? 7 : 13;
    final seed53 = p.seedMod(53);
    for (var i = 0; i < streakCount; i++) {
      final h1 = _frac(i * 0.6180339 + seed53 * 0.031);
      final h2 = _frac(i * 0.4142135 + 0.22);
      final h3 = _frac(i * 0.7320508 + 0.61);
      final x = W * (0.03 + 0.94 * h1);
      final width = (8 + 24 * h2) * u;
      final rect = Rect.fromLTWH(x - width * 0.5, horizon + 4 * u, width, H - horizon - 2 * u);
      if (rect.overlaps(safe)) continue;
      final col = i % 3 == 0 ? magenta : (i % 3 == 1 ? cyan : amber);
      final shimmer = env.reduceMotion ? 0.8 : 0.72 + 0.28 * math.sin(t * (0.7 + h3) + i * 1.3);
      final topAlpha = (0.11 + 0.08 * h3) * shimmer;
      canvas.drawPath(
          _round(rect, width * 0.5),
          Paint()
            ..shader = _linear(Offset(rect.center.dx, rect.top), Offset(rect.center.dx, rect.bottom),
                [col.alpha(topAlpha), col.alpha(topAlpha * 0.55), col.alpha(0)], const [0, 0.45, 1]));
      // Bright broken reflection dashes.
      final glints = Path();
      const dashes = 5;
      for (var k = 0; k < dashes; k++) {
        final fy = rect.top + rect.height * (0.12 + 0.76 * k / dashes);
        final gw = width * (0.22 + 0.35 * _frac(h2 + k * 0.7));
        final wobble = motion * math.sin(t * 1.2 + k * 2.1 + i) * 1.6 * u;
        glints.addRRect(_rr(Rect.fromLTWH(x - gw * 0.5, fy + wobble, gw, math.max(1.0, 1.5 * u)), 1));
      }
      canvas.drawPath(glints, _fill(col.mix(_white, 0.55).alpha(0.28 * shimmer)));
    }

    // Puddles catching cyan and magenta light.
    final puddleCount = env.lowPower ? 4 : 7;
    final seed31 = p.seedMod(31);
    for (var i = 0; i < puddleCount; i++) {
      final h1 = _frac(i * 0.5698403 + seed31 * 0.043);
      final h2 = _frac(i * 0.438447 + 0.17);
      final rx = (34 + 66 * h2) * u;
      final ry = (5 + 9 * h2) * u;
      final cx = W * (0.06 + 0.88 * h1);
      final cy = horizon + (H - horizon) * (0.26 + 0.62 * h1);
      final rect = Rect.fromLTWH(cx - rx, cy - ry, rx * 2, ry * 2);
      if (!(rect.top > horizon) || Rect.fromLTRB(rect.left - 6 * u, rect.top - 4 * u, rect.right + 6 * u, rect.bottom + 4 * u).overlaps(safe)) continue;
      final col = i.isEven ? magenta : cyan;
      canvas.drawOval(rect, Paint()..shader = _radial(Offset(cx, cy), rx, [const RGBA(0.02, 0.03, 0.05, 0.46), col.alpha(0.17), col.alpha(0)]));
      canvas.drawOval(Rect.fromLTRB(rect.left + rx * 0.12, rect.top + ry * 0.25, rect.right - rx * 0.12, rect.bottom - ry * 0.25),
          _stroke(col.mix(_white, 0.5).alpha(0.34), math.max(0.55, 0.8 * u)));
    }

    // Hazard-taped hoarding along the horizon: yellow/black stripes clipped to the clear margins
    // outside the protected lyric box make the construction boundary unmistakable.
    final tapeH = math.max(3.2 * u, 4.6 * u);
    final tapeY = horizon - 1.8 * u;
    final leftEnd = math.min(safe.left - 4 * u, W);
    if (leftEnd > 18 * u) {
      _drawHazardBar(canvas, Rect.fromLTWH(0, tapeY, leftEnd, tapeH), const RGBA(1.0, 0.76, 0.10), const RGBA(0.05, 0.055, 0.07), u);
    }
    final rightStart = math.max(safe.right + 4 * u, 0.0);
    if (W - rightStart > 18 * u) {
      _drawHazardBar(canvas, Rect.fromLTWH(rightStart, tapeY, W - rightStart, tapeH), const RGBA(1.0, 0.76, 0.10), const RGBA(0.05, 0.055, 0.07), u);
    }
  }

  // MARK: Unmistakable construction props

  void _drawConstructionProps(Canvas canvas, double t) {
    final W = p.width, H = p.height;
    final u = math.max(p.unit, 0.55);
    final top = env.topInset;
    final safe = p.safeRect.inflate(8 * u);
    final hiVis = const RGBA(1.0, 0.78, 0.10).mix(c.highlight, 0.16);
    final orange = const RGBA(1.0, 0.42, 0.10).mix(c.highlight, 0.12);
    const dark = RGBA(0.045, 0.05, 0.065);
    final steel = const RGBA(0.42, 0.50, 0.60).mix(c.secondary, 0.25);
    const cyan = RGBA(0.12, 0.86, 1.0);

    final occupied = <Rect>[];
    bool free(Rect r) =>
        r.left >= 2 && r.right <= W - 2 && r.top >= top + 2 && r.bottom <= H - 2 && !r.overlaps(safe) && !occupied.any((o) => o.overlaps(r));

    // 1. A compact excavator in whichever bottom corner has clear room: an immediate "active
    // construction" silhouette that cranes alone cannot give.
    final exScale = math.max(18 * u, math.min(38 * u, H * 0.068));
    final exW = exScale * 3.7, exH = exScale * 2.55;
    final exBaseY = H - 6 * u;
    for (final exX in [W - 10 * u - exW, 10 * u]) {
      final box = Rect.fromLTWH(exX - 4 * u, exBaseY - exH - 3 * u, exW + 8 * u, exH + 6 * u);
      if (!free(box)) continue;
      _drawExcavator(canvas, exX, exBaseY, exScale, t, hiVis, dark, steel, cyan, const RGBA(1.0, 0.52, 0.14));
      occupied.add(box);
      break;
    }

    // 2. The big "CONSTRUCTION" site sign, fitted into the first clear corner.
    final wantedBW = math.min(W * 0.19, 252 * u);
    final bh = math.max(42 * u, math.min(62 * u, H * 0.094));
    final leftRoom = safe.left - W * 0.022;
    final rightRoom = W * 0.978 - safe.right;
    var placedSign = false;
    for (final bottomBand in const [true, false]) {
      for (final onLeft in const [true, false]) {
        final room = onLeft ? leftRoom : rightRoom;
        final bw = math.min(wantedBW, room - 4 * u);
        if (!(bw >= 150 * u)) continue;
        final bx = onLeft ? W * 0.022 : W * 0.978 - bw;
        final by = bottomBand ? H - bh - 32 * u : top + 18 * u;
        final postExtra = bottomBand ? 34 * u : 22 * u;
        final boxTop = by - bh * 0.34 - 5 * u;
        final boxBottom = bottomBand ? H - 5 * u : by + bh + postExtra + 2 * u;
        final box = Rect.fromLTWH(bx - 3 * u, boxTop, bw + 6 * u, math.max(8, boxBottom - boxTop));
        if (!(box.bottom <= H - 2 * u) || !free(box)) continue;
        placedSign = true;
        occupied.add(box);
        // Scaffold posts.
        final posts = Path();
        final pw = math.max(2.6 * u, 3.8 * u);
        final postTop = by + bh - 2 * u;
        final postBot = bottomBand ? H - 6 * u : by + bh + postExtra;
        for (final px in [bx + bw * 0.12, bx + bw * 0.88]) {
          posts.addRRect(_rr(Rect.fromLTWH(px - pw * 0.5, postTop, pw, math.max(2, postBot - postTop)), 1));
        }
        canvas.drawPath(posts, _fill(dark.mix(steel, 0.35)));
        canvas.drawPath(posts, _stroke(steel.alpha(0.65), math.max(0.5, 0.75 * u)));
        final board = Rect.fromLTWH(bx, by, bw, bh);
        // Hazard-striped steel frame.
        _drawHazardBar(canvas, board, hiVis, dark, u);
        final inset = math.max(3.5 * u, bh * 0.085);
        final inner = board.deflate(inset);
        final innerPath = _round(inner, 2.5 * u);
        canvas.drawPath(innerPath, Paint()..shader = _linear(inner.topLeft, inner.bottomRight, const [RGBA(0.055, 0.06, 0.075, 0.97), RGBA(0.025, 0.03, 0.045, 0.97)]));
        canvas.drawPath(innerPath, _stroke(const RGBA(0, 0, 0, 0.55), math.max(0.6, 0.9 * u)));
        // Glowing hazard triangle icon on the left of the board.
        final triSize = math.min(inner.height * 0.62, 22 * u);
        final triC = Offset(inner.left + triSize * 0.75 + 3 * u, inner.center.dy);
        final tri = Path()
          ..moveTo(triC.dx, triC.dy - triSize * 0.52)
          ..lineTo(triC.dx + triSize * 0.54, triC.dy + triSize * 0.44)
          ..lineTo(triC.dx - triSize * 0.54, triC.dy + triSize * 0.44)
          ..close();
        canvas.drawPath(tri, _fill(hiVis));
        canvas.drawPath(tri, _stroke(dark, math.max(0.8, 1.2 * u)));
        final textX = triC.dx + triSize * 0.78;
        final availTextW = math.max(20, inner.right - textX - 5 * u);
        final titleSize = math.min(bh * 0.32, availTextW * 0.115);
        final subSize = math.max(6.5, titleSize * 0.45);
        MacText.draw(canvas, 'CONSTRUCTION', MacFont.system(math.max(7.5, titleSize), weight: FontWeight.w800, rounded: true),
            hiVis.mix(_white, 0.55).color, Offset(textX, inner.top + inner.height * 0.36),
            anchor: MacAnchor.leading);
        MacText.draw(canvas, 'SITE 04  ·  HARD HAT AREA', MacFont.system(subSize, weight: FontWeight.w700, mono: true),
            cyan.mix(_white, 0.35).alpha(0.88).color, Offset(textX, inner.bottom - inner.height * 0.23),
            anchor: MacAnchor.leading);
        // Blinking amber beacon on the top-right corner of the sign.
        final lamp = Offset(board.right - 5 * u, board.top + 1 * u);
        final blink = env.reduceMotion ? 0.65 : 0.30 + 0.70 * math.pow(math.max(0.0, math.sin(t * 2.6 + (onLeft ? 0.0 : 1.4))), 5);
        canvas.drawPath(_circle(lamp, 11 * u), Paint()..shader = _radial(lamp, 11 * u, [RGBA(1.0, 0.62, 0.14, 0.42 * blink), _clear]));
        canvas.drawPath(_circle(lamp, 2.6 * u), _fill(const RGBA(1.0, 0.80, 0.32).alpha(0.55 + 0.45 * blink)));
        // Yellow hard hat perched on the top-left of the site sign.
        _drawHardHat(canvas, Offset(board.left + bh * 0.24, board.top + bh * 0.02), math.max(24 * u, bh * 0.50), hiVis, dark, c.highlight);
        break;
      }
      if (placedSign) break;
    }

    // 3. High-visibility site hoarding barriers across the bottom corners, clear of lyrics.
    final railH = math.max(7.5 * u, 10.5 * u);
    final barrierY = H - 25 * u - railH;
    final maxBarrierW = math.min(210 * u, W * 0.16);
    for (final onLeft in const [true, false]) {
      final margin = onLeft ? safe.left - 4 * u : W - safe.right - 4 * u;
      final bw = math.min(maxBarrierW, margin * 0.86);
      if (!(bw > 66 * u)) continue;
      final bx = onLeft ? W * 0.012 : W * 0.988 - bw;
      final boxTop = barrierY - railH * 1.20;
      final box = Rect.fromLTWH(bx - 3 * u, boxTop, bw + 6 * u, H - 4 * u - boxTop);
      if (!free(box)) continue;
      // Posts.
      final posts = Path();
      final postW = math.max(2.2 * u, 3.4 * u);
      for (final px in [bx + bw * 0.10, bx + bw * 0.90]) {
        posts.addRRect(_rr(Rect.fromLTWH(px - postW * 0.5, barrierY - railH * 0.55, postW, H - barrierY - 6 * u), 1.2 * u));
      }
      canvas.drawPath(posts, _fill(dark.mix(steel, 0.32)));
      canvas.drawPath(posts, _stroke(steel.alpha(0.7), math.max(0.55, 0.8 * u)));
      // Two hazard rails.
      for (var k = 0; k < 2; k++) {
        final ry = barrierY - railH * 0.30 + k * railH * 0.94;
        _drawHazardBar(canvas, Rect.fromLTWH(bx, ry, bw, railH * 0.72), hiVis, dark, u);
      }
      // Amber reflectors on the top rail.
      for (final k in const [0.20, 0.50, 0.80]) {
        final rp = Offset(bx + bw * k, barrierY - railH * 0.18);
        final blink = env.reduceMotion ? 0.7 : 0.55 + 0.45 * math.sin(t * 2.2 + k * 6);
        canvas.drawPath(_circle(rp, 4.0 * u), Paint()..shader = _radial(rp, 4.0 * u, [RGBA(1.0, 0.68, 0.18, 0.34 * blink), _clear]));
        canvas.drawPath(_circle(rp, 1.5 * u), _fill(const RGBA(1.0, 0.80, 0.32).alpha(0.65 + 0.35 * blink)));
      }
      occupied.add(box);
    }

    // 4. Orange traffic cones with reflective collars along the clear bottom edges.
    final coneS = math.max(17 * u, math.min(30 * u, H * 0.055));
    final coneBaseY = H - 7 * u;
    final placedConeXs = <double>[];
    for (final rawX in [W * 0.030, W * 0.078, safe.left - 15 * u, safe.right + 15 * u, W * 0.922, W * 0.970]) {
      final cx = math.min(math.max(rawX, 10 * u), W - 10 * u);
      if (!placedConeXs.every((x) => (x - cx).abs() > coneS * 1.8)) continue;
      final box = Rect.fromLTWH(cx - coneS * 0.72, coneBaseY - coneS * 1.16, coneS * 1.44, coneS * 1.24);
      if (!free(box)) continue;
      placedConeXs.add(cx);
      _drawTrafficCone(canvas, cx, coneBaseY, coneS, orange, dark);
    }

    // 5. Yellow hard hat resting on a cable drum, a universal construction signifier.
    final hatW = math.max(34 * u, math.min(64 * u, H * 0.115));
    for (final (hx, hy) in [
      (W * 0.955, H - 36 * u),
      (W * 0.045, H - 36 * u),
      (safe.right + hatW * 0.9, H - 36 * u),
      (safe.left - hatW * 0.9, H - 36 * u),
    ]) {
      final box = Rect.fromLTWH(hx - hatW * 0.82, hy - hatW * 0.62, hatW * 1.64, hatW * 1.02);
      if (!free(box)) continue;
      // Cable drum under the hat.
      final drumW = hatW * 1.18, drumH = hatW * 0.46;
      final drum = Rect.fromLTWH(hx - drumW * 0.5, hy - drumH * 0.22, drumW, drumH);
      canvas.drawPath(_round(drum, 3 * u), Paint()..shader = _linear(drum.topLeft, drum.bottomRight, [steel.mix(dark, 0.45), dark]));
      canvas.drawPath(_round(drum, 3 * u), _stroke(hiVis.alpha(0.35), math.max(0.6, 0.9 * u)));
      final cable = Path();
      for (var k = 0; k < 3; k++) {
        final yy = drum.top + drumH * (0.26 + 0.24 * k);
        cable
          ..moveTo(drum.left + 3 * u, yy)
          ..lineTo(drum.right - 3 * u, yy);
      }
      canvas.drawPath(cable, _stroke(const RGBA(0.08, 0.09, 0.11), math.max(1.2, 2 * u)));
      _drawHardHat(canvas, Offset(hx, hy - drumH * 0.46), hatW, hiVis, dark, c.highlight);
      occupied.add(box);
      break;
    }
  }

  void _drawExcavator(Canvas canvas, double x, double baseY, double s, double t, RGBA hiVis, RGBA dark, RGBA steel, RGBA cyan, RGBA amber) {
    final u = math.max(s / 34, 0.5);
    // Tracks.
    final track = Rect.fromLTWH(x, baseY - s * 0.44, s * 2.36, s * 0.44);
    final trackPath = _round(track, s * 0.22);
    canvas.drawPath(trackPath, Paint()..shader = _linear(Offset(0, track.top), Offset(0, track.bottom), [steel.mix(dark, 0.45), dark]));
    canvas.drawPath(trackPath, _stroke(steel.alpha(0.45), math.max(0.6, 0.9 * u)));
    final wheels = Path();
    for (var k = 0; k < 5; k++) {
      final wx = track.left + track.width * (0.12 + 0.19 * k);
      wheels.addOval(Rect.fromCircle(center: Offset(wx, track.center.dy), radius: s * 0.13));
    }
    canvas.drawPath(wheels, _fill(steel.mix(dark, 0.25)));
    // Body and cab.
    final body = Rect.fromLTWH(x + s * 0.28, baseY - s * 1.42, s * 1.34, s * 1.02);
    final bodyPath = _round(body, s * 0.16);
    canvas.drawPath(bodyPath, Paint()..shader = _linear(body.topLeft, body.bottomRight, [hiVis.mix(_white, 0.18), hiVis.mix(dark, 0.34)]));
    canvas.drawPath(bodyPath, _stroke(dark.alpha(0.7), math.max(0.7, 1.0 * u)));
    final cab = Rect.fromLTWH(x + s * 0.52, baseY - s * 2.02, s * 0.88, s * 0.72);
    final cabPath = _round(cab, s * 0.12);
    canvas.drawPath(cabPath, _fill(hiVis.mix(dark, 0.12)));
    canvas.drawPath(cabPath, _stroke(dark.alpha(0.75), math.max(0.65, 0.95 * u)));
    final window = Rect.fromLTWH(cab.left + cab.width * 0.16, cab.top + cab.height * 0.16, cab.width * 0.68, cab.height * 0.56);
    canvas.drawPath(
        _round(window, s * 0.07),
        Paint()
          ..shader = _linear(window.topLeft, window.bottomRight,
              [cyan.mix(const RGBA(0.02, 0.04, 0.08), 0.60).alpha(0.92), cyan.mix(const RGBA(0.04, 0.02, 0.10), 0.78).alpha(0.86)]));
    canvas.drawPath(_round(window, s * 0.07), _stroke(cyan.alpha(0.55), math.max(0.5, 0.75 * u)));
    // Counterweight stripe at the back.
    _drawHazardBar(canvas, Rect.fromLTWH(x + s * 0.10, baseY - s * 0.94, s * 0.32, s * 0.24), hiVis, dark, u);
    // Boom, stick and bucket, with dark jackets and hydraulic cylinder.
    final shoulder = Offset(x + s * 1.48, baseY - s * 1.28);
    final elbow = Offset(x + s * 2.35, baseY - s * 2.25);
    final wrist = Offset(x + s * 3.20, baseY - s * 1.62);
    final bucketTip = Offset(x + s * 3.46, baseY - s * 0.80);
    final armW = math.max(2.6, s * 0.24);
    final arm = Path()
      ..moveTo(shoulder.dx, shoulder.dy)
      ..lineTo(elbow.dx, elbow.dy)
      ..lineTo(wrist.dx, wrist.dy)
      ..lineTo(bucketTip.dx, bucketTip.dy);
    canvas.drawPath(arm, _stroke(dark.alpha(0.92), armW + 2.2 * u, cap: StrokeCap.round, join: StrokeJoin.round));
    canvas.drawPath(arm, _stroke(hiVis.mix(_white, 0.08), armW, cap: StrokeCap.round, join: StrokeJoin.round));
    // Hydraulic ram along the boom.
    canvas.drawLine(Offset(x + s * 1.62, baseY - s * 1.10), Offset(x + s * 2.20, baseY - s * 1.98), _stroke(steel.alpha(0.95), math.max(1.5, s * 0.075), cap: StrokeCap.round));
    // Bucket.
    final bucket = Path()
      ..moveTo(wrist.dx - s * 0.16, wrist.dy - s * 0.06)
      ..lineTo(wrist.dx + s * 0.34, wrist.dy + s * 0.06)
      ..lineTo(bucketTip.dx, bucketTip.dy)
      ..quadraticBezierTo(wrist.dx + s * 0.08, wrist.dy + s * 0.76, wrist.dx + s * 0.02, wrist.dy + s * 0.42)
      ..close();
    canvas.drawPath(bucket, Paint()..shader = _linear(wrist, bucketTip, [steel.mix(dark, 0.35), dark]));
    canvas.drawPath(bucket, _stroke(hiVis.alpha(0.75), math.max(0.7, 0.95 * u)));
    // Beacon flash on the cab roof.
    final beacon = Offset(cab.center.dx + s * 0.15, cab.top - s * 0.12);
    final blink = 0.35 + 0.65 * math.pow(math.max(0.0, math.sin(t * 3.0 + 0.7)), 5);
    canvas.drawPath(_circle(beacon, s * 0.36), Paint()..shader = _radial(beacon, s * 0.36, [amber.alpha(0.48 * blink), _clear]));
    canvas.drawPath(_circle(beacon, s * 0.075), _fill(amber.mix(_white, 0.5).alpha(0.65 + 0.35 * blink)));
  }

  void _drawTrafficCone(Canvas canvas, double x, double baseY, double s, RGBA orange, RGBA dark) {
    final u = math.max(s / 28, 0.5);
    final base = _round(Rect.fromLTWH(x - s * 0.62, baseY - s * 0.18, s * 1.24, s * 0.22), s * 0.07);
    canvas.drawPath(base, _fill(dark.mix(orange, 0.22)));
    canvas.drawPath(base, _stroke(const RGBA(0, 0, 0, 0.5), math.max(0.55, 0.8 * u)));
    final cone = Path()
      ..moveTo(x - s * 0.40, baseY - s * 0.16)
      ..lineTo(x - s * 0.10, baseY - s * 0.98)
      ..quadraticBezierTo(x, baseY - s * 1.06, x + s * 0.10, baseY - s * 0.98)
      ..lineTo(x + s * 0.40, baseY - s * 0.16)
      ..close();
    canvas.drawPath(cone, Paint()..shader = _linear(Offset(x - s * 0.4, baseY - s * 0.9), Offset(x + s * 0.4, baseY), [orange.mix(_white, 0.22), orange.mix(dark, 0.22)]));
    canvas.drawPath(cone, _stroke(const RGBA(0, 0, 0, 0.42), math.max(0.5, 0.75 * u)));
    // White reflective collars clipped to the cone.
    canvas.save();
    canvas.clipPath(cone);
    canvas.drawRect(Rect.fromLTWH(x - s, baseY - s * 0.72, s * 2, s * 0.16), _fill(const RGBA(0.96, 0.98, 1.0, 0.86)));
    canvas.drawRect(Rect.fromLTWH(x - s, baseY - s * 0.48, s * 2, s * 0.12), _fill(const RGBA(0.96, 0.98, 1.0, 0.72)));
    canvas.restore();
    // Tiny glint + warm glow so cones pop against the wet ground.
    final g = Offset(x, baseY - s * 0.52);
    canvas.drawPath(_circle(g, s * 0.85), Paint()..shader = _radial(g, s * 0.85, [orange.alpha(0.16), _clear]));
  }

  void _drawHardHat(Canvas canvas, Offset center, double width, RGBA hiVis, RGBA dark, RGBA accent) {
    final w = width;
    final u = math.max(w / 58, 0.45);
    final topY = center.dy - w * 0.42;
    final baseY = center.dy + w * 0.06;
    final cx = center.dx;
    // Dome.
    final dome = Path()
      ..moveTo(cx - w * 0.43, baseY)
      ..cubicTo(cx - w * 0.43, topY + w * 0.10, cx - w * 0.24, topY, cx, topY)
      ..cubicTo(cx + w * 0.24, topY, cx + w * 0.43, topY + w * 0.10, cx + w * 0.43, baseY)
      ..close();
    canvas.drawPath(
        dome,
        Paint()
          ..shader = _linear(Offset(cx - w * 0.25, topY), Offset(cx + w * 0.25, baseY), [hiVis.mix(_white, 0.48), hiVis, hiVis.mix(dark, 0.30)],
              const [0, 0.52, 1]));
    canvas.drawPath(dome, _stroke(dark.alpha(0.72), math.max(0.7, 1.0 * u)));
    // Brim, wider than the dome, with a small front peak.
    final brim = Path()
      ..moveTo(cx - w * 0.56, baseY - w * 0.015)
      ..quadraticBezierTo(cx, baseY + w * 0.045, cx + w * 0.56, baseY - w * 0.015)
      ..quadraticBezierTo(cx + w * 0.20, baseY + w * 0.11, cx + w * 0.44, baseY + w * 0.085)
      ..lineTo(cx - w * 0.44, baseY + w * 0.085)
      ..quadraticBezierTo(cx - w * 0.20, baseY + w * 0.11, cx - w * 0.56, baseY - w * 0.015)
      ..close();
    canvas.drawPath(brim, Paint()..shader = _linear(Offset(cx - w * 0.55, baseY), Offset(cx + w * 0.55, baseY + w * 0.08), [hiVis.mix(_white, 0.34), hiVis.mix(dark, 0.22)]));
    canvas.drawPath(brim, _stroke(dark.alpha(0.72), math.max(0.65, 0.95 * u)));
    // Crown ridges running over the top.
    final ridges = Path();
    for (final off in const [-0.22, 0.0, 0.22]) {
      ridges
        ..moveTo(cx + w * off * 0.55, topY + w * 0.02)
        ..quadraticBezierTo(cx + w * off * 1.15, (topY + baseY) * 0.5, cx + w * off, baseY - w * 0.03);
    }
    canvas.drawPath(ridges, _stroke(hiVis.mix(dark, 0.32).alpha(0.72), math.max(0.55, 0.85 * u)));
    // Specular highlight along the upper-left of the dome.
    final shine = Path()
      ..moveTo(cx - w * 0.30, baseY - w * 0.12)
      ..quadraticBezierTo(cx - w * 0.31, topY + w * 0.18, cx - w * 0.06, topY + w * 0.08);
    canvas.drawPath(shine, _stroke(const RGBA(1, 1, 1, 0.42), math.max(1.1, 1.8 * u), cap: StrokeCap.round));
    // Small accent lamp / badge on the front.
    final badge = Offset(cx + w * 0.05, baseY - w * 0.16);
    canvas.drawPath(_circle(badge, w * 0.26), Paint()..shader = _radial(badge, w * 0.26, [hiVis.alpha(0.35), _clear]));
    final plate = _round(Rect.fromLTWH(cx - w * 0.085, baseY - w * 0.25, w * 0.17, w * 0.16), w * 0.03);
    canvas.drawPath(plate, _fill(dark.alpha(0.78)));
    canvas.drawPath(plate, _stroke(accent.mix(_white, 0.3).alpha(0.75), math.max(0.5, 0.75 * u)));
  }

  void _drawBackdropWash(Canvas canvas) {
    // A deep pool of dusk behind the protected lyric block keeps the windows crisp over the busy
    // site. Shaped around the actual lyric box rather than a generic centre.
    final r = p.safeRect;
    final center = r.center;
    final reach = math.sqrt(r.width * r.width * 0.25 + r.height * r.height * 0.25);
    canvas.drawRect(
        Rect.fromLTWH(0, 0, p.width, p.height),
        Paint()
          ..shader = _radial(center, math.max(reach * 1.42, 40), const [
            RGBA(0.008, 0.012, 0.026, 0.56),
            RGBA(0.008, 0.012, 0.026, 0.42),
            RGBA(0.008, 0.012, 0.026, 0.14),
            RGBA(0.008, 0.012, 0.026, 0),
          ], const [0, 0.58, 0.82, 1]));
    // A faint cool rim just outside the text box, so the wash never leaves a hard edge.
    final soft = Rect.fromLTRB(r.left - 16 * p.unit, r.top - 12 * p.unit, r.right + 16 * p.unit, r.bottom + 12 * p.unit);
    canvas.drawPath(
        macContinuousRect(soft, 26 * math.max(p.unit, 0.6)),
        Paint()
          ..shader = _radial(soft.center, math.max(soft.width, soft.height) * 0.68,
              const [RGBA(0.01, 0.015, 0.03, 0.30), RGBA(0.01, 0.015, 0.03, 0.16), RGBA(0.01, 0.015, 0.03, 0)]));
  }

  void _drawCranes(Canvas canvas, double t) {
    final steel = const RGBA(0.62, 0.70, 0.76).mix(c.secondary, 0.28);
    final warn = const RGBA(1.0, 0.43, 0.22).mix(c.highlight, 0.30);
    const cyanRim = RGBA(0.15, 0.86, 1.0);
    const magentaRim = RGBA(1.0, 0.22, 0.76);
    final unit = p.unit;
    final u = math.max(unit, 0.55);
    final safe = p.safeRect.inflate(8 * u);
    final m = env.reduceMotion ? 0.0 : 1.0;
    for (final crane in p.cranes) {
      // Last line of defence: a crane mast never stands inside the lyric box.
      if (!(crane.baseX < safe.left - 4 * u || crane.baseX > safe.right + 4 * u)) continue;
      final sway = m * 0.014 * math.sin(t * 0.33 + crane.phase);
      final mastTop = Offset(crane.baseX, crane.baseY - crane.mastHeight);
      // The whole boom must sit above the lyric box's top edge so no jib or tie cable can ever
      // cross the words.
      if (!(mastTop.dy < safe.top - 2 * u)) continue;
      final jibEnd = Offset(mastTop.dx + crane.direction * crane.jib * math.cos(sway), mastTop.dy - math.sin(sway).abs() * crane.jib * 0.32);
      final counter = Offset(mastTop.dx - crane.direction * crane.jib * 0.26, mastTop.dy + math.sin(sway).abs() * crane.jib * 0.08);

      // Mast: two uprights with crossed lattice braces.
      final mastW = math.max(5.0, 12 * unit);
      final mast = Path()
        ..moveTo(crane.baseX - mastW, crane.baseY)
        ..lineTo(mastTop.dx - mastW * 0.62, mastTop.dy)
        ..moveTo(crane.baseX + mastW, crane.baseY)
        ..lineTo(mastTop.dx + mastW * 0.62, mastTop.dy);
      final bays = math.max(5, (crane.mastHeight / (20 * unit)).truncate());
      for (var bay = 0; bay <= bays; bay++) {
        final f = bay / bays;
        final yy = lerpD(crane.baseY, mastTop.dy, f);
        final hw = lerpD(mastW, mastW * 0.62, f);
        mast
          ..moveTo(crane.baseX - hw, yy)
          ..lineTo(crane.baseX + hw, yy);
        if (bay < bays) {
          final ny = lerpD(crane.baseY, mastTop.dy, (bay + 1) / bays);
          mast
            ..moveTo(crane.baseX - hw, yy)
            ..lineTo(crane.baseX + hw * 0.84, ny)
            ..moveTo(crane.baseX + hw, yy)
            ..lineTo(crane.baseX - hw * 0.84, ny);
        }
      }
      // Jib, counter-jib and tie cables.
      final apex = Offset(mastTop.dx - crane.direction * crane.jib * 0.12, mastTop.dy - crane.mastHeight * 0.20);
      final boom = Path()
        ..moveTo(counter.dx, counter.dy)
        ..lineTo(mastTop.dx, mastTop.dy)
        ..lineTo(jibEnd.dx, jibEnd.dy)
        ..moveTo(mastTop.dx, mastTop.dy)
        ..lineTo(apex.dx, apex.dy)
        ..lineTo(mastTop.dx + crane.direction * crane.jib * 0.62, jibEnd.dy)
        ..moveTo(apex.dx, apex.dy)
        ..lineTo(counter.dx, counter.dy);
      canvas.drawPath(boom, _stroke(steel.alpha(0.62), 1.3 * math.max(unit, 0.6), cap: StrokeCap.round, join: StrokeJoin.round));
      canvas.drawPath(mast, _stroke(steel.alpha(0.72), 1.05 * math.max(unit, 0.6)));
      // Neon rim lights along the crane's steelwork.
      canvas.drawPath(
          mast,
          _stroke(_white, 2.1 * u, cap: StrokeCap.round)
            ..shader = _linear(Offset(crane.baseX, crane.baseY), mastTop, [cyanRim.alpha(0.0), cyanRim.alpha(0.36), magentaRim.alpha(0.34)]));
      canvas.drawPath(
          boom,
          _stroke(_white, 2.0 * u, cap: StrokeCap.round, join: StrokeJoin.round)
            ..shader = _linear(counter, jibEnd, [magentaRim.alpha(0.32), cyanRim.alpha(0.26)]));

      // Trolley and hanging hook cable, gently swaying. They drop only in clear air above the
      // protected lyric box.
      final along = 0.72 + m * 0.035 * math.sin(t * 0.27 + crane.phase * 1.7);
      final trolley = Offset(mastTop.dx + (jibEnd.dx - mastTop.dx) * along, mastTop.dy + (jibEnd.dy - mastTop.dy) * along);
      final hookSway = m * 0.024 * math.sin(t * 0.62 + crane.phase);
      final hook = Offset(trolley.dx + math.sin(hookSway) * crane.hookDrop, trolley.dy + crane.hookDrop * (0.78 + 0.06 * math.sin(t * 0.5 + crane.phase)));
      final hookR = math.max(2.0, 4.2 * unit);
      final hookBox = Rect.fromLTWH(math.min(trolley.dx, hook.dx) - hookR * 3.0, math.min(trolley.dy, hook.dy) - hookR,
          (hook.dx - trolley.dx).abs() + hookR * 6.0, (hook.dy - trolley.dy).abs() + hookR * 6.0);
      if (!safe.overlaps(hookBox)) {
        canvas.drawLine(trolley, hook, _stroke(steel.alpha(0.55), 0.9 * u));
        canvas.drawPath(_round(Rect.fromLTWH(hook.dx - hookR, hook.dy - hookR * 0.7, hookR * 2, hookR * 1.7), 1.5), _fill(steel.alpha(0.8)));
        // Hazard-taped hook and slings make the lifting gear read as construction.
        _drawHazardBar(canvas, Rect.fromLTWH(hook.dx - hookR * 1.3, hook.dy - hookR * 0.2, hookR * 2.6, hookR * 0.85), const RGBA(1.0, 0.78, 0.10),
            const RGBA(0.05, 0.05, 0.06), u);
        final slings = Path()
          ..moveTo(hook.dx, hook.dy + hookR)
          ..lineTo(hook.dx - hookR * 2.1, hook.dy + hookR * 4.3)
          ..moveTo(hook.dx, hook.dy + hookR)
          ..lineTo(hook.dx + hookR * 2.1, hook.dy + hookR * 4.3);
        canvas.drawPath(slings, _stroke(warn.alpha(0.55), 0.9 * u));
      }

      // Warning beacon at the mast head.
      final blink = env.reduceMotion ? 0.62 : 0.38 + 0.62 * math.pow(math.max(0.0, math.sin(t * 2.1 + crane.phase)), 6);
      final br = math.max(2.0, 3.6 * unit);
      canvas.drawPath(_circle(mastTop, br * 4), Paint()..shader = _radial(mastTop, br * 4, [warn.alpha(0.55 * blink), _clear]));
      canvas.drawPath(_circle(mastTop, br), _fill(warn.mix(_white, 0.36).alpha(0.45 + 0.55 * blink)));
    }
  }

  // MARK: Lyric towers

  void _drawLine(Canvas canvas, _LinePlan line, bool previous, double t) {
    final appear = smoothstep(line.enter, line.enter + 0.38, t);
    final exitK = Ease.inOutCubic((t - line.exit) / _Scene.exitTime);
    if (!(appear > 0 && exitK < 1)) return;
    // GraphicsContext opacity: every drawing operation of the line carries it.
    final alpha = appear * (1 - exitK) * (previous ? 0.72 : 1.0);
    final unit = p.unit;
    final drop = previous ? -14 * unit : 0.0;
    final scaleShift = previous ? -10 * unit * Ease.outCubic(clamp01((t - line.enter) / 0.8)) : 0.0;
    RGBA o(RGBA x) => x.alpha(alpha);

    canvas.save();
    canvas.translate(0, drop + scaleShift - exitK * 16 * unit);

    final bodyTop = const RGBA(0.085, 0.12, 0.17).mix(c.secondary, 0.22);
    final bodyBottom = const RGBA(0.028, 0.042, 0.062).mix(c.secondary, 0.10);
    final edge = c.highlight.alpha(0.30);
    final glass = const RGBA(0.10, 0.15, 0.21).mix(c.secondary, 0.20);
    final hot = const RGBA(1.0, 0.95, 0.82).mix(c.text, 0.50);
    final warm = const RGBA(1.0, 0.76, 0.40).mix(c.highlight, 0.36);
    const white = RGBA(1.0, 0.98, 0.92);
    final warn = const RGBA(1.0, 0.36, 0.20).mix(c.highlight, 0.24);

    for (final word in line.words) {
      final cell = word.cell;
      final cols = word.cols;
      final activeWord = word.start <= t && t < math.max(word.end, word.start + 0.2);
      final revealSpan = math.max(0.20, math.min(0.92, (word.end - word.start) * 0.92));

      // Ground shadow under each word cluster.
      final wordW = cols * cell;
      canvas.drawOval(
          Rect.fromLTWH(word.x - cell * 0.6, word.baseline - cell * 0.08, wordW + cell * 1.2, cell * 1.0),
          Paint()..shader = _radial(Offset(word.x + wordW * 0.5, word.baseline + cell * 0.4), wordW * 0.52, [o(const RGBA(0, 0, 0, 0.48)), _clear]));

      final towerBody = Path(), towerHighlight = Path(), scaffold = Path(), unlit = Path();
      final litLow = Path(), litMid = Path(), litHigh = Path(), litGlow = Path();
      final beacons = <(Offset, double)>[];
      final sparks = <(Offset, double, double)>[];
      var anyScaffold = false, anyGlow = false, anyHigh = false;

      for (final tower in word.towers) {
        final age = t - word.riseStart - tower.c0 * 0.025;
        final rise = Ease.spring(age, response: 0.58, damping: 0.78);
        final r = clamp01(rise);
        if (!(r > 0.005)) continue;
        final topRisen = word.baseline - (word.baseline - tower.top) * r;
        final x0 = word.x + tower.c0 * cell - cell * 0.055;
        final x1 = word.x + tower.c1 * cell + cell * 0.055;
        towerBody.addRect(Rect.fromLTWH(x0, topRisen, x1 - x0, word.baseline - topRisen));
        // Lit edge along the roof and the right facade, for volume.
        towerHighlight
          ..moveTo(x0, topRisen)
          ..lineTo(x1, topRisen)
          ..moveTo(x1, topRisen)
          ..lineTo(x1, word.baseline);
        // A thin vertical seam between paired columns.
        final seamX = (x0 + x1) * 0.5;
        towerHighlight
          ..moveTo(seamX, topRisen + cell * 0.12)
          ..lineTo(seamX, word.baseline);
        if (tower.antenna > 0) {
          towerHighlight
            ..moveTo(seamX, topRisen)
            ..lineTo(seamX, topRisen - tower.antenna * r);
        }
        if (tower.beacon) beacons.add((Offset(seamX, topRisen - cell * 0.10), tower.phase));

        // A short scaffold cap sits above the roof while a tower rises. It never crosses the
        // letter windows, so the word stays crisp.
        final scaffoldA = (1 - smoothstep(0.72, 1.0, r)) * 0.80;
        if (scaffoldA > 0.02) {
          anyScaffold = true;
          final sx0 = x0 - cell * 0.12, sx1 = x1 + cell * 0.12;
          final capTop = topRisen - cell * 0.55;
          for (var k = 0; k <= 2; k++) {
            final yy = lerpD(capTop, topRisen, k / 2);
            scaffold
              ..moveTo(sx0, yy)
              ..lineTo(sx1, yy);
            if (k < 2) {
              final ny = lerpD(capTop, topRisen, (k + 1) / 2);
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

        // Windows in this tower's columns.
        final corner = Radius.circular(cell * 0.08);
        for (var col = tower.c0; col < tower.c1; col++) {
          final colFrac = col / math.max(cols, 1);
          for (var row = 0; row < word.rows; row++) {
            final win = cell * 0.58;
            final wx = word.x + col * cell + (cell - win) * 0.5;
            final wyUnrisen = word.gridTop + row * cell + (cell - win) * 0.5;
            final wy = word.baseline - (word.baseline - wyUnrisen) * r;
            final rect = Rect.fromLTWH(wx, wy, win, win * r);
            final idx = row * cols + col;
            final isLetter = idx < word.bits.length && word.bits[idx];
            if (!isLetter) {
              unlit.addRRect(RRect.fromRectAndRadius(rect, corner));
              continue;
            }
            final threshold = colFrac * revealSpan + row * 0.008;
            final age = t - (word.start + threshold);
            final on = smoothstep(-0.025, 0.105, age);
            if (!(on > 0.002)) {
              unlit.addRRect(RRect.fromRectAndRadius(rect, corner));
              continue;
            }
            // Brief ignition flicker: each window finds its contact at a slightly different beat.
            final flickerSeed = _hash01(word.seed, row * 131 + col * 17 + 5);
            final flash = math.exp(-math.max(age, 0.0) * 5.8) * (0.6 + 0.4 * math.sin(math.max(age, 0.0) * 39 + flickerSeed * 6.28));
            final strength = clamp01(on * (activeWord ? 1.0 : 0.86) + math.max(flash, 0.0) * 0.26);
            if (strength >= 0.72) {
              litHigh.addRRect(RRect.fromRectAndRadius(rect, corner));
              anyHigh = true;
            } else if (strength >= 0.32) {
              litMid.addRRect(RRect.fromRectAndRadius(rect, corner));
            } else {
              litLow.addRRect(RRect.fromRectAndRadius(rect, corner));
            }
            litGlow.addRRect(RRect.fromRectAndRadius(rect.inflate(cell * 0.10), Radius.circular(cell * 0.16)));
            anyGlow = true;
            if (!env.reduceMotion && age >= 0 && age < 0.42) {
              final sp = Ease.outCubic(age / 0.42);
              sparks.add((Offset(rect.center.dx + (flickerSeed - 0.5) * cell * 1.3 * sp, rect.top - cell * (0.1 + 1.15 * sp)), 1 - sp, cell * 0.055 * (1 - 0.4 * sp)));
            }
          }
        }
      }

      // Scaffold lattice sits behind the facade, so it never crosses the letter windows.
      if (anyScaffold) {
        canvas.drawPath(scaffold, _stroke(o(const RGBA(0.98, 0.72, 0.27).mix(c.highlight, 0.35).alpha(0.46)), math.max(0.55, 0.75 * unit)));
      }

      // Tower bodies, with a top-to-bottom facade gradient.
      canvas.drawPath(towerBody, Paint()..shader = _linear(Offset(0, word.gridTop - cell), Offset(0, word.baseline), [o(bodyTop), o(bodyBottom)]));
      canvas.drawPath(towerHighlight, _stroke(o(edge.alpha(0.42)), math.max(0.6, 0.85 * unit)));
      canvas.drawPath(unlit, _fill(o(glass.alpha(0.42))));
      canvas.drawPath(unlit, _stroke(o(edge.alpha(0.12)), math.max(0.4, 0.45 * unit)));

      // Soft bloom from all ignited windows (a layer with a shadow filter: the fill and its glow),
      // then crisp glazing in three intensities.
      if (anyGlow) {
        canvas.drawPath(litGlow, macGlow(warm.alpha(0.55 * 0.26 * alpha).color, math.max(2.5, cell * 0.52)));
        canvas.drawPath(litGlow, _fill(o(warm.alpha(0.26))));
      }
      canvas.drawPath(litLow, _fill(o(warm.alpha(0.48))));
      canvas.drawPath(litMid, _fill(o(warm.alpha(0.84))));
      canvas.drawPath(litHigh, _fill(o(hot.alpha(0.97))));
      // A small white-hot highlight at the upper-left of each bright window.
      if (anyHigh) {
        canvas.save();
        canvas.translate(-cell * 0.10, -cell * 0.11);
        canvas.drawPath(litHigh, _fill(white.alpha(0.38 * alpha)));
        canvas.restore();
      }

      // Roof beacons and antenna tips.
      for (final (pt, phase) in beacons) {
        final blink = env.reduceMotion ? 0.55 : 0.25 + 0.75 * math.pow(math.max(0.0, math.sin(t * 2.4 + phase)), 5);
        final r = math.max(1.4, 2.6 * unit);
        canvas.drawPath(_circle(pt, r * 4), Paint()..shader = _radial(pt, r * 4, [o(warn.alpha(0.40 * blink)), _clear]));
        canvas.drawPath(_circle(pt, r), _fill(o(warn.mix(white, 0.25).alpha(0.35 + 0.65 * blink))));
      }
      for (final (pt, life, r) in sparks) {
        canvas.drawPath(_circle(pt, r), _fill(o(warm.mix(white, 0.55).alpha(0.80 * life))));
      }
    }

    // A faint drafting baseline under the line.
    if (line.words.isNotEmpty) {
      final first = line.words.first;
      final x0 = line.words.map((w) => w.x).reduce(math.min) - first.cell * 1.2;
      final x1 = line.words.map((w) => w.x + w.cols * w.cell).reduce(math.max) + first.cell * 1.2;
      final yy = first.baseline + first.cell * 0.42;
      canvas.drawLine(Offset(x0, yy), Offset(x1, yy), _stroke(o(c.highlight.alpha(0.22)), math.max(0.6, 0.8 * unit)));
      final tick = _stroke(o(c.highlight.alpha(0.24)), 0.7);
      for (var x = x0; x <= x1; x += math.max(18, 42 * unit)) {
        canvas.drawLine(Offset(x, yy - 3 * unit), Offset(x, yy + 4 * unit), tick);
      }
    }
    canvas.restore();
  }

  void _drawForeground(Canvas canvas, double t) {
    if (env.reduceMotion || p.specks.isEmpty) return;
    final warm = const RGBA(1.0, 0.78, 0.44).mix(c.highlight, 0.30);
    final cool = const RGBA(0.55, 0.75, 0.95).mix(c.secondary, 0.24);
    final warmDust = Path(), coolDust = Path();
    final W = p.width, H = p.height;
    final keepOut = p.safeRect.inflate(4 * p.unit);
    for (final speck in p.specks) {
      final driftX = math.sin(t * speck.speed * 0.7 + speck.phase) * 28 * p.unit;
      final travel = _rem(t * speck.speed * 13 * p.unit, H * 0.78);
      final yy = speck.y - travel;
      final wrappedY = yy < H * 0.10 ? yy + H * 0.78 : yy;
      final xx = _rem(speck.x + driftX, W);
      final fade = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(t * 1.3 + speck.phase));
      final r = speck.size * (0.7 + 0.3 * fade);
      final rect = Rect.fromLTWH(xx - r, wrappedY - r, r * 2, r * 2);
      // Foreground dust never drifts across the lyric box.
      if (rect.overlaps(keepOut)) continue;
      (speck.warm ? warmDust : coolDust).addOval(rect);
    }
    canvas.drawPath(coolDust, _fill(cool.alpha(0.24)));
    canvas.drawPath(warmDust, _fill(warm.alpha(0.36)));
  }

  @override
  bool shouldRepaint(covariant _ConstructionPainter oldDelegate) {
    if (!identical(oldDelegate.p, p) || oldDelegate.args.lineIndex != args.lineIndex || oldDelegate.env.key != env.key) return true;
    // The Mac's frame driver: sleep while ConstructionStyle.demand says nothing moves.
    final last = shown.t;
    final rm = env.reduceMotion;
    return last == null || macDemandDue((at) => p.demand(at, rm), rm, last, args.time);
  }
}

// MARK: - 5x7 architectural window font

abstract final class _Glyph {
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

  /// The word's characters (uppercased, whitespace dropped), as Swift Characters.
  static List<String> _chars(String text) => [for (final ch in text.toUpperCase().characters) if (ch.trim().isNotEmpty) ch];

  static int columnCount(String text) => math.max(1, _chars(text).length * 6 - 1);

  static List<bool> bits(String text) {
    final chars = _chars(text);
    final cols = columnCount(text);
    final result = List<bool>.filled(cols * 7, false);
    if (chars.isEmpty) return result;
    for (var ci = 0; ci < chars.length; ci++) {
      final rows = _glyphs[chars[ci]] ?? _glyphs['?']!;
      for (var col = 0; col < 5; col++) {
        final bit = 1 << (4 - col);
        for (var row = 0; row < 7; row++) {
          if ((rows[row] & bit) != 0) result[row * cols + ci * 6 + col] = true;
        }
      }
    }
    return result;
  }
}

// MARK: - Helpers

int _lastIndex(List<double> a, double x) {
  var lo = 0, hi = a.length;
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

/// ConstructionStyle.hash01: SplitMix64 of seed + salt.
double _hash01(int seed, int salt) {
  var z = seed + salt * 0x9E3779B97F4A7C15;
  z = (z ^ (z >>> 30)) * 0xBF58476D1CE4E5B9;
  z = (z ^ (z >>> 27)) * 0x94D049BB133111EB;
  z = z ^ (z >>> 31);
  return (z >>> 11) / 9007199254740992.0;
}

/// `x % m` for x read as a UInt64 (Swift's seed arithmetic).
int _umod(int x, int m) => x >= 0 ? x % m : (BigInt.from(x).toUnsigned(64) % BigInt.from(m)).toInt();

double _frac(double x) => x - x.floorToDouble();

/// Swift's `truncatingRemainder(dividingBy:)`.
double _rem(double x, double m) => x.remainder(m);
