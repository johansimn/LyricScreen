import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/demo_content.dart';
import '../../core/models.dart';
import 'effect_stage.dart';
import 'glyph_fx.dart';
import 'mac_kit.dart';
import 'phone_kit.dart';

/// Constellation: every lyric line is traced across the sky as a real constellation (Cancer,
/// Orion, Ursa Major and the rest). As the line approaches its whole star map shows faintly, with
/// its name ("CANCER · THE CRAB") at the foot of the sky. Each sung word ignites the next star along
/// the figure's own edges with a nova, a fine line links it to the previous star, and the word
/// appears beside it big and bright, shrinking back as the next star fires: the constellation grows
/// word by word. When the line is over the figure dims and drifts away over the nebula, dust and
/// (in Full Screen) galaxy sky.
///
/// Port of ConstellationStyle.swift (the real-constellation version). Pure function of song time:
/// layout happens once per song and canvas; flares, line draws and fades are closed-form in t, and
/// the painter repaints only when the Mac's demand() says something moves.
class ConstellationStage extends StatefulWidget {
  const ConstellationStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  State<ConstellationStage> createState() => _ConstellationStageState();
}

class _ConstellationStageState extends State<ConstellationStage> {
  final _shown = MacShownFrame();

  @override
  Widget build(BuildContext context) {
    final args = widget.args;
    final p = _constellationPrepared(args);
    return SizedBox(
      width: args.canvas.width,
      height: args.canvas.height,
      child: RepaintBoundary(
        child: CustomPaint(
          size: args.canvas,
          painter: _ConstellationPainter(p, args.time, args.settings.reduceMotion, _shown),
        ),
      ),
    );
  }
}

/// The stage's picture and frame demand at song time t, for tests.
@visibleForTesting
({void Function(Canvas canvas, Size size, double t) paint, FrameDemand Function(double t) demand}) debugConstellationFrames(EffectStageArgs args) {
  final p = _constellationPrepared(args);
  final rm = args.settings.reduceMotion;
  return (
    paint: (canvas, size, t) => _ConstellationPainter(p, t, rm, MacShownFrame()).paint(canvas, size),
    demand: p.schedule.demand,
  );
}

/// The laid-out figures, for tests: the caption, timing, words, the stars they ignite, their label
/// centres at rest, the whole star map, and each word's label scale at song time t (0 before it).
@visibleForTesting
List<
        ({
          String caption,
          double start,
          double end,
          double leave,
          List<String> words,
          List<Offset> stars,
          List<Offset> labels,
          List<Offset> guideStars,
          List<double> Function(double t) labelScales,
        })>
    debugConstellationFigures(EffectStageArgs args) {
  final p = _constellationPrepared(args);
  final rm = args.settings.reduceMotion;
  return [
    for (final f in p.figures)
      (
        caption: f.caption,
        start: f.start,
        end: f.end,
        leave: f.leave,
        words: [for (final s in f.stars) s.word.text],
        stars: [for (final s in f.stars) s.p],
        labels: [for (final s in f.stars) s.p + s.labelOffset],
        guideStars: [for (final g in f.guideStars) g.p],
        labelScales: (t) => [
              for (var j = 0; j < f.stars.length; j++)
                t < f.stars[j].word.start ? 0.0 : _labelPose(f, j, t, rm).scale,
            ],
      ),
  ];
}

class _Word {
  const _Word(this.text, this.start, this.end);
  final String text;
  final double start, end;
}

/// `Constellation`: a real figure in normalized coordinates (y down), each star with its magnitude.
class _Constellation {
  const _Constellation(this.name, this.subtitle, this.hue, this.stars, this.edges);
  final String name, subtitle;
  final double hue;
  final List<(double, double, double)> stars; // x, y, magnitude
  final List<(int, int)> edges;
}

/// `ConstellationStyle.catalog`.
const List<_Constellation> _catalog = [
  _Constellation('ARIES', 'THE RAM', 0.58, [
    (0.10, -0.04, 0.18), (-0.26, -0.28, 0.48), (-0.54, -0.44, 0.68),
    (0.48, -0.36, 0.76), (0.88, 0.04, 0.80), (0.62, 0.42, 0.88),
    (0.26, 0.24, 0.86),
  ], [(0, 1), (1, 2), (1, 3), (3, 4), (4, 5), (5, 0), (0, 6)]),
  _Constellation('CANCER', 'THE CRAB', 0.50, [
    (-0.76, 0.36, 0.72), (0.14, 0.26, 0.52), (0.06, -0.14, 0.58),
    (0.72, -0.52, 0.78), (-0.52, -0.56, 0.78), (0.86, 0.16, 0.88),
    (-0.18, -0.82, 0.86), (0.44, 0.72, 0.84),
  ], [(0, 1), (1, 2), (2, 4), (1, 5), (1, 3), (2, 6), (1, 7)]),
  _Constellation('LIBRA', 'THE SCALES', 0.52, [
    (-0.44, -0.72, 0.48), (-0.72, -0.24, 0.52), (0.64, 0.56, 0.62),
    (0.14, 0.12, 0.68), (0.30, -0.16, 0.76), (0.44, 0.82, 0.78),
    (-0.18, 0.64, 0.84), (0.86, 0.06, 0.84),
  ], [(0, 1), (0, 4), (1, 3), (4, 3), (3, 2), (3, 5), (2, 5), (1, 6), (2, 7)]),
  _Constellation('CASSIOPEIA', 'THE QUEEN', 0.78, [
    (-0.78, -0.38, 0.48), (-0.36, 0.10, 0.24), (0.02, -0.38, 0.30),
    (0.42, 0.18, 0.48), (0.82, -0.30, 0.54), (-0.10, 0.56, 0.82),
    (0.52, 0.68, 0.82), (0.24, -0.08, 0.86),
  ], [(0, 1), (1, 2), (2, 3), (3, 4), (1, 5), (3, 6), (2, 7)]),
  _Constellation('CYGNUS', 'THE SWAN', 0.56, [
    (-0.20, -0.86, 0.14), (0.02, 0.02, 0.38), (0.68, -0.10, 0.44),
    (-0.62, -0.08, 0.54), (0.12, 0.88, 0.38), (-0.08, 0.52, 0.76),
    (0.56, 0.24, 0.72), (0.50, 0.50, 0.82), (-0.34, 0.74, 0.80),
  ], [(0, 1), (1, 4), (3, 1), (1, 2), (2, 6), (6, 7), (7, 4), (1, 5), (5, 8), (8, 4)]),
  _Constellation('LYRA', 'THE LYRE', 0.62, [
    (0.00, -0.78, 0.10), (-0.28, -0.28, 0.62), (-0.22, 0.02, 0.58),
    (-0.05, 0.35, 0.62), (-0.35, 0.65, 0.52), (0.25, 0.55, 0.46),
    (0.18, 0.18, 0.62), (0.22, -0.20, 0.58), (0.44, -0.44, 0.82),
    (0.38, 0.74, 0.86),
  ], [(0, 1), (1, 2), (2, 3), (2, 4), (4, 3), (3, 5), (5, 6), (6, 2), (1, 7), (7, 6), (7, 8), (5, 9)]),
  _Constellation('GEMINI', 'THE TWINS', 0.54, [
    (0.34, -0.86, 0.34), (0.04, -0.42, 0.24), (-0.16, 0.84, 0.44),
    (-0.04, 0.22, 0.58), (0.38, 0.06, 0.64), (-0.44, 0.26, 0.68),
    (-0.54, 0.56, 0.78), (0.60, 0.54, 0.78), (0.12, 0.56, 0.82),
    (-0.64, -0.06, 0.82),
  ], [(0, 1), (1, 3), (3, 2), (0, 4), (4, 3), (1, 5), (5, 6), (4, 7), (3, 8), (1, 9)]),
  _Constellation('PISCES', 'THE FISH', 0.49, [
    (0.05, 0.45, 0.42), (-0.66, -0.42, 0.44), (-0.78, -0.15, 0.62),
    (-0.10, -0.68, 0.68), (-0.45, -0.72, 0.62), (0.28, 0.15, 0.68),
    (0.60, 0.25, 0.72), (0.78, 0.55, 0.68), (0.55, 0.82, 0.78),
    (0.15, 0.92, 0.68),
  ], [(0, 1), (1, 2), (1, 3), (3, 4), (0, 5), (5, 6), (6, 7), (7, 8), (8, 9)]),
  _Constellation('CAPRICORNUS', 'THE SEA GOAT', 0.56, [
    (-0.72, -0.40, 0.52), (-0.54, -0.50, 0.64), (0.22, -0.32, 0.48),
    (0.42, -0.18, 0.32), (-0.24, -0.04, 0.72), (-0.46, 0.10, 0.62),
    (-0.04, 0.20, 0.52), (0.16, 0.42, 0.68), (0.46, 0.56, 0.72),
    (-0.36, 0.52, 0.68), (0.30, 0.06, 0.84),
  ], [(0, 1), (1, 4), (4, 5), (5, 6), (6, 8), (8, 2), (2, 3), (6, 7), (5, 9), (9, 7), (4, 10), (10, 6)]),
  _Constellation('LEO', 'THE LION', 0.72, [
    (-0.86, 0.48, 0.14), (-0.50, 0.22, 0.62), (-0.28, -0.04, 0.28),
    (-0.04, -0.22, 0.62), (-0.18, -0.48, 0.68), (-0.42, -0.68, 0.54),
    (0.22, -0.28, 0.44), (0.48, -0.12, 0.54), (0.92, -0.20, 0.24),
    (0.66, 0.28, 0.82), (0.20, 0.50, 0.86),
  ], [(0, 1), (1, 2), (2, 3), (3, 4), (4, 5), (2, 6), (6, 7), (7, 8), (3, 6), (6, 9), (6, 10)]),
  _Constellation('VIRGO', 'THE MAIDEN', 0.47, [
    (0.34, 0.74, 0.14), (-0.04, 0.26, 0.34), (-0.10, 0.02, 0.66),
    (-0.66, -0.40, 0.48), (-0.36, -0.24, 0.62), (0.44, 0.02, 0.68),
    (0.84, -0.42, 0.54), (0.98, -0.68, 0.56), (-0.22, 0.32, 0.74),
    (0.50, 0.46, 0.74), (0.06, 0.52, 0.82),
  ], [(0, 1), (1, 2), (2, 4), (4, 3), (2, 8), (1, 9), (2, 5), (5, 6), (6, 7), (1, 10)]),
  _Constellation('TAURUS', 'THE BULL', 0.70, [
    (0.00, 0.08, 0.12), (0.40, -0.16, 0.58), (0.62, -0.30, 0.54),
    (0.50, -0.50, 0.60), (-0.34, -0.22, 0.52), (-0.62, -0.36, 0.56),
    (0.72, -0.92, 0.42), (-0.94, -0.82, 0.68), (0.24, 0.42, 0.86),
    (-0.20, 0.54, 0.90), (0.48, 0.34, 0.88), (0.08, -0.52, 0.82),
  ], [(0, 1), (1, 2), (2, 3), (0, 4), (4, 5), (3, 6), (5, 7), (0, 8), (0, 9), (1, 10), (4, 11)]),
  _Constellation('ORION', 'THE HUNTER', 0.56, [
    (-0.42, -0.62, 0.14), (0.42, -0.58, 0.34), (-0.18, 0.00, 0.44),
    (0.00, 0.02, 0.34), (0.18, 0.04, 0.44), (-0.36, 0.68, 0.40),
    (0.42, 0.72, 0.10), (0.02, -0.30, 0.58), (-0.30, 0.30, 0.52),
    (0.02, -0.78, 0.66), (0.64, -0.20, 0.78), (-0.76, -0.06, 0.80),
  ], [(0, 7), (7, 1), (0, 2), (1, 4), (2, 3), (3, 4), (2, 5), (4, 6), (5, 6), (3, 8), (2, 8), (1, 7), (7, 9), (0, 11), (1, 10)]),
  _Constellation('PEGASUS', 'THE WINGED HORSE', 0.60, [
    (-0.42, -0.34, 0.34), (0.24, -0.38, 0.28), (0.28, 0.22, 0.38),
    (-0.38, 0.26, 0.40), (-0.78, -0.56, 0.46), (-0.92, -0.22, 0.62),
    (-0.66, 0.58, 0.58), (0.56, -0.66, 0.44), (0.84, -0.44, 0.56),
    (0.56, 0.48, 0.52), (0.88, 0.36, 0.66), (-0.10, -0.68, 0.70),
  ], [(0, 1), (1, 2), (2, 3), (3, 0), (0, 4), (4, 5), (3, 6), (1, 7), (7, 8), (2, 9), (9, 10), (0, 11)]),
  _Constellation('URSA MAJOR', 'THE GREAT BEAR', 0.57, [
    (-0.84, -0.42, 0.28), (-0.72, 0.10, 0.38), (-0.36, 0.20, 0.44),
    (-0.22, -0.18, 0.54), (0.12, -0.25, 0.28), (0.42, -0.20, 0.34),
    (0.80, -0.05, 0.34), (-0.96, 0.28, 0.74), (0.10, -0.62, 0.78),
    (0.08, -0.12, 0.84), (0.66, 0.42, 0.86), (-0.50, 0.60, 0.84),
    (0.36, -0.68, 0.72),
  ], [(0, 1), (1, 2), (2, 3), (3, 0), (3, 4), (4, 5), (5, 6), (1, 7), (4, 8), (5, 12), (6, 10), (1, 11), (2, 11), (4, 9)]),
  _Constellation('SAGITTARIUS', 'THE ARCHER', 0.62, [
    (-0.16, -0.46, 0.42), (-0.46, -0.10, 0.52), (-0.56, 0.34, 0.28),
    (-0.10, 0.20, 0.42), (0.26, -0.18, 0.32), (0.42, -0.02, 0.58),
    (0.18, -0.38, 0.56), (0.56, 0.30, 0.58), (0.12, 0.52, 0.62),
    (0.56, -0.48, 0.52), (0.74, -0.20, 0.68), (0.68, -0.62, 0.62),
    (0.90, -0.42, 0.80),
  ], [(1, 2), (2, 3), (3, 1), (3, 8), (1, 0), (0, 6), (6, 4), (4, 5), (5, 7), (4, 7), (7, 8), (0, 1), (4, 9), (9, 11), (11, 10), (10, 12), (5, 10)]),
  _Constellation('AQUARIUS', 'THE WATER BEARER', 0.51, [
    (-0.76, -0.20, 0.38), (-0.36, -0.30, 0.42), (-0.60, 0.38, 0.72),
    (-0.10, 0.68, 0.62), (-0.28, -0.56, 0.68), (-0.20, 0.02, 0.52),
    (0.12, -0.32, 0.68), (0.30, -0.48, 0.72), (0.55, -0.38, 0.68),
    (0.84, 0.04, 0.78), (0.56, 0.26, 0.72), (0.32, 0.52, 0.68),
    (0.86, 0.46, 0.86),
  ], [(0, 1), (1, 4), (1, 6), (6, 7), (7, 8), (8, 9), (1, 5), (5, 0), (5, 2), (2, 3), (5, 10), (9, 10), (10, 11), (3, 11), (9, 12)]),
  _Constellation('DRACO', 'THE DRAGON', 0.59, [
    (-0.84, 0.16, 0.34), (-0.72, -0.18, 0.38), (-0.56, -0.44, 0.42),
    (-0.46, -0.14, 0.48), (-0.30, 0.22, 0.52), (-0.12, 0.46, 0.44),
    (0.14, 0.34, 0.54), (0.34, 0.02, 0.40), (0.28, -0.34, 0.46),
    (0.50, -0.54, 0.32), (0.76, -0.42, 0.48), (0.88, -0.68, 0.26),
    (0.68, -0.78, 0.44), (-0.08, -0.02, 0.64),
  ], [(0, 1), (1, 2), (2, 3), (3, 0), (3, 4), (4, 5), (5, 6), (6, 7), (7, 8), (8, 9), (9, 10), (10, 11), (11, 12), (12, 9), (7, 13)]),
  _Constellation('SCORPIUS', 'THE SCORPION', 0.86, [
    (-0.04, 0.04, 0.12), (-0.26, -0.56, 0.42), (0.06, -0.46, 0.48),
    (0.26, -0.22, 0.68), (-0.44, -0.70, 0.62), (0.06, -0.14, 0.74),
    (0.24, 0.30, 0.58), (0.16, 0.56, 0.52), (0.06, 0.78, 0.58),
    (0.36, 0.88, 0.52), (0.64, 0.82, 0.62), (0.84, 0.60, 0.42),
    (0.86, 0.34, 0.62), (0.74, 0.04, 0.52), (0.60, -0.12, 0.28),
    (0.52, -0.24, 0.58),
  ], [(4, 1), (1, 2), (2, 3), (3, 0), (2, 5), (0, 6), (6, 7), (7, 8), (8, 9), (9, 10), (10, 11), (11, 12), (12, 13), (13, 14), (14, 15), (0, 5), (0, 3)]),
];

class _GuideStar {
  const _GuideStar(this.p, this.size);
  final Offset p;
  final double size;
}

class _Star {
  const _Star(this.word, this.p, this.labelOffset, this.maxFitScale, this.size);
  final _Word word;
  final Offset p;

  /// The label's centre relative to the star, at rest.
  final Offset labelOffset;
  final double maxFitScale;
  final double size;
}

class _Figure {
  _Figure(this.name, this.subtitle, this.start, this.end, this.leave, this.guideStars, this.guideEdges, this.stars,
      this.drift, this.edgeDashes);
  final String name, subtitle;
  final double start; // line start
  double end;
  double leave;
  final List<_GuideStar> guideStars;
  final List<(int, int)> guideEdges;
  final List<_Star> stars;
  final Offset drift; // where it drifts while fading out

  /// Each guide edge, dashed as the Mac strokes it ([1.8u, 5u]); the figure only moves as a whole.
  final List<Path> edgeDashes;
  late final String caption = '$name · $subtitle';
}

class _Speck {
  const _Speck(this.p, this.r, this.phase, this.tint);
  final Offset p;
  final double r, phase, tint;
}

class _Meteor {
  const _Meteor(this.time, this.start, this.drift);
  final double time;
  final Offset start, drift;
}

/// The nebula plate is generated off the UI isolate and decoded asynchronously; the painter
/// repaints once it is ready.
class _Nebula extends ChangeNotifier {
  ui.Image? image;

  void set(ui.Image value) {
    image = value;
    notifyListeners();
  }
}

class _Prepared {
  _Prepared({
    required this.figures,
    required this.specks,
    required this.dustPlate,
    required this.dustForeground,
    required this.galaxyPlate,
    required this.nebula,
    required this.meteors,
    required this.fontSize,
    required this.font,
    required this.badgeFont,
    required this.unit,
    required this.starts,
    required this.schedule,
    required this.rests,
    required this.immersive,
    required this.lowPower,
    required this.size,
    required this.text,
    required this.highlight,
    required this.top,
  });

  final List<_Figure> figures;
  final List<_Speck> specks;
  final ui.Image? dustPlate;
  final Path dustForeground;
  final ui.Image? galaxyPlate;
  final _Nebula nebula;
  final List<_Meteor> meteors;
  final double fontSize;
  final GlyphFont font;

  /// The caption's `.system(size: max(9, fontSize * 0.34), weight: .semibold, design: .monospaced)`.
  final MacFont badgeFont;
  final double unit;
  final List<double> starts;

  /// ConstellationStyle's demand(): its animation spans, flattened.
  final PhoneSchedule schedule;
  final List<(double, double)> rests;

  /// The Mac's `env.surface == .fullScreen` (galaxy, meteors, more stars) and `env.lowPower` (tiles).
  final bool immersive, lowPower;
  final Size size;
  final Color text, highlight;

  /// The Mac's topInset (Full Screen's safe area): the scene's frame starts below it.
  final double top;
  late final List<double> meteorTimes = [for (final m in meteors) m.time];
}

const double _appearLead = 0.5; // upcoming stars fade in this long before the line
const double _flare = 0.6; // a star's ignition
const double _linkTime = 0.25; // the line to the previous star draws in this long
const double _leave = 0.9; // a finished figure dims and drifts this long
final double _flareFloor = math.exp(-5.5 * _flare);

/// Swift `clamped(_:_:)`: `min(max(x, lo), hi)` (never throws when lo > hi).
double _clamped(double x, double lo, double hi) => math.min(math.max(x, lo), hi);

/// A star's ignition flare: exp decay, shifted so it reaches exactly 0 when its demand span ends
/// (no endless sub-pixel creep while the stage sleeps).
double _flareAt(double age, bool rm) =>
    rm ? 0.0 : math.max(0.0, (math.exp(-math.max(age, 0) * 5.5) - _flareFloor) / (1 - _flareFloor));

/// A sung word's label at song time t: the newest word pops up biggest (a spring and the flare's
/// bloom), then shrinks as the next star fires, earlier words of a long figure a little smaller.
/// [hero] is how much it is still the newest word.
({double scale, double hero}) _labelPose(_Figure f, int j, double t, bool rm) {
  final s = f.stars[j];
  final age = t - s.word.start;
  final hasNext = j + 1 < f.stars.length;
  final next = hasNext ? math.min(f.stars[j + 1].word.start, f.end) : f.end;
  final pop = rm ? 1.0 : springFx(age + 0.08, response: 0.28, damping: 0.58);
  final handoffOut = hasNext ? fxSmoothstep(next - 0.04, next + 0.22, t) : fxSmoothstep(f.end - 0.12, f.end + 0.25, t);
  final hero = 1.0 - handoffOut;
  final olderShrink = hasNext ? math.max(0.58, 0.72 - 0.03 * math.max(0, f.stars.length - 1 - j)) : 0.66;
  final dynamicScale = hero * (1.46 * (0.72 + 0.28 * pop) + 0.06 * _flareAt(age, rm)) + handoffOut * olderShrink;
  return (scale: s.maxFitScale * dynamicScale, hero: hero);
}

// MARK: - Prepare

final Map<String, _Prepared> _cache = <String, _Prepared>{};

_Prepared _constellationPrepared(EffectStageArgs a) {
  final c = a.colors;
  final key = '${identityHashCode(a.lyrics)}|${a.lyrics.lines.length}|${a.canvas.width.toStringAsFixed(1)}x'
      '${a.canvas.height.toStringAsFixed(1)}|${a.settings.textScale.toStringAsFixed(3)}|${a.settings.font.name}|'
      '${a.preview}|${a.fullScreen}|${a.duration}|${a.settings.reduceMotion}|${c.text.argb}|${c.highlight.argb}|'
      '${a.topInset.toStringAsFixed(1)}';
  final hit = _cache[key];
  if (hit != null) return hit;
  final built = _prepare(a);
  if (_cache.length >= 3) _cache.remove(_cache.keys.first);
  _cache[key] = built;
  return built;
}

List<_Word> _lineWords(LyricLine line) {
  final words = [
    for (final w in line.words)
      if (w.display.isNotEmpty) _Word(w.display, w.start, w.end),
  ];
  if (words.isNotEmpty || line.words.isNotEmpty) return words;
  // A line without word timing: spread its words over the line, as the Mac timeline does.
  final parts = line.text.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
  if (parts.isEmpty) return const [];
  final step = math.max(line.end - line.start, 0.4) / parts.length;
  return [
    for (var i = 0; i < parts.length; i++) _Word(parts[i], line.start + step * i, line.start + step * (i + 1)),
  ];
}

_Prepared _prepare(EffectStageArgs args) {
  final W = math.max(args.canvas.width, 1.0), H = math.max(args.canvas.height, 1.0);
  final top = math.min(math.max(0.0, args.topInset), H * 0.85);
  final height = math.max(1.0, H - top);
  final immersive = args.fullScreen;
  final lowPower = args.preview;
  final rm = args.settings.reduceMotion;
  // The demo song's ID is "style-preview" on the Mac, so its figures are the Mac's (as MacEnv.of).
  final seed = identical(args.lyrics, StyleSample.lyrics) ? macStableHash('style-preview') : fxSongSeed(args.lyrics);
  final text = fxFromRgba(args.colors.text);
  final highlight = fxFromRgba(args.colors.highlight);

  // Mac: min(height * 0.086, max(10, 38 * min(W / 1100, height / 550) * sizeScale)). A phone in
  // portrait is narrow, so the width term uses 640 to keep the labels legible; at the Mac's own
  // canvas size both give the same type. The unit follows the type, so decorations keep the Mac's
  // proportions to the words.
  final typeScale = math.min(W / 640, height / 550);
  final sizeScale = args.preview ? 1.0 : args.settings.textScale.clamp(0.75, 1.6).toDouble();
  final baseSize = math.min(height * 0.086, math.max(10.0, 38 * typeScale));
  final fontSize = math.min(height * 0.086, math.max(10.0, 38 * typeScale * sizeScale));
  final unit = math.max(baseSize / 38.7, 0.18);
  final font = GlyphFont(size: fontSize, family: args.settings.font.family, weight: FontWeight.w700);
  final badgeFont = MacFont.system(math.max(9.0, fontSize * 0.34), weight: FontWeight.w600, mono: true).tracking(1.8);

  final lines = args.lyrics.lines;
  final duration = args.duration ?? args.lyrics.estimatedDuration ?? (lines.isEmpty ? 0.0 : lines.last.end);

  // Static noise and star geometry, built once per song and canvas.
  final sky = FxRandom(seed, 21);
  final speckCount = lowPower ? 24 : (immersive ? 104 : 55);
  final specks = [
    for (var i = 0; i < speckCount; i++)
      _Speck(Offset(sky.range(0, W), sky.range(0, H)), sky.range(0.52, 1.65) * math.max(unit, 0.5),
          sky.range(0, math.pi * 2), sky.unit()),
  ];
  final nebula = _Nebula();
  _makeNebula(nebula, Size(W, H), seed, highlight, preview: args.preview);
  final dust = List<Path>.generate(5, (_) => Path());
  final dustCount = immersive ? 2400 : 940;
  for (var i = 0; i < dustCount; i++) {
    final along = sky.unit();
    final scatter = (sky.unit() + sky.unit() - 1) * H * 0.36;
    final x = W * along;
    final y = i % 4 == 0 ? H * sky.unit() : H * (0.72 - 0.43 * along) + scatter + math.sin(along * 6.0) * H * 0.09;
    final r = (0.26 + 1.25 * math.pow(sky.unit(), 3.9)) * math.max(unit, 0.49);
    dust[i % dust.length].addOval(Rect.fromCircle(center: Offset(x, y), radius: r));
  }
  final galaxy = List<Path>.generate(5, (_) => Path());
  if (immersive) {
    for (var i = 0; i < 3400; i++) {
      final arm = (i % 4) * math.pi / 2;
      final r = math.pow(sky.unit(), 1.1).toDouble();
      final spread = (sky.unit() + sky.unit() - 1) * (0.15 + 0.69 * r);
      final angle = arm + r * 5.4 + spread;
      final x = math.cos(angle) * r * W * 0.46;
      final y = math.sin(angle) * r * H * 0.24;
      const rotation = -0.27;
      final center = Offset(W * 0.54 + x * math.cos(rotation) - y * math.sin(rotation),
          H * 0.52 + x * math.sin(rotation) + y * math.cos(rotation));
      final size = (0.31 + 1.29 * math.pow(sky.unit(), 3.5)) * math.max(unit, 0.5);
      galaxy[i % galaxy.length].addOval(Rect.fromCircle(center: center, radius: size));
    }
  }
  final galaxyInk = [
    fxRgb(0.35, 0.53, 1), fxRgb(0.64, 0.39, 1), fxRgb(0.99, 0.56, 0.66),
    fxRgb(0.52, 0.80, 1), fxRgb(0.94, 0.82, 0.94),
  ];
  final meteors = <_Meteor>[];
  var nextMeteor = sky.range(2.4, 4.8);
  while (immersive && !rm && nextMeteor < math.min(duration, 3600)) {
    final start = Offset(W * sky.range(0.21, 0.88), H * sky.range(0.05, 0.57));
    final drift = Offset(-W * sky.range(0.09, 0.17), H * sky.range(0.09, 0.20));
    meteors.add(_Meteor(nextMeteor, start, drift));
    nextMeteor += sky.range(5.6, 9.8);
  }

  final figures = <_Figure>[];
  final safeLeft = W * 0.14;
  final safeRight = W * 0.86;
  final safeTop = top + height * 0.17;
  final safeBottom = top + height * 0.83;
  final safeSpanX = math.max(40.0, safeRight - safeLeft);
  final safeSpanY = math.max(40.0, safeBottom - safeTop);

  /// Pick a real constellation sized appropriately for `n` words, avoiding immediate repeats.
  var lastConstellation = '';
  _Constellation pickConstellation(int n, int figureIndex, FxRandom rng) {
    final candidates = [for (final c in _catalog) if (c.stars.length >= n) c];
    final List<_Constellation> pool;
    if (candidates.isEmpty) {
      pool = (_catalog.toList()..sort((a, b) => b.stars.length.compareTo(a.stars.length))).take(3).toList();
    } else if (n <= 7) {
      final compact = [for (final c in candidates) if (c.stars.length <= 10) c];
      pool = compact.isEmpty ? candidates : compact;
    } else if (n <= 11) {
      final mid = [for (final c in candidates) if (c.stars.length <= 13) c];
      pool = mid.isEmpty ? candidates : mid;
    } else {
      pool = candidates;
    }
    final nonRepeat = [for (final c in pool) if (c.name != lastConstellation) c];
    final source = nonRepeat.isEmpty ? pool : nonRepeat;
    final picked = source[(figureIndex + (rng.unit() * source.length).floor()) % source.length];
    lastConstellation = picked.name;
    return picked;
  }

  double hypot(double x, double y) => math.sqrt(x * x + y * y);

  /// Connected traversal along real constellation edges, starting near the upper-left / brightest anchor.
  List<int> traverseStars(_Constellation c, int count) {
    final total = c.stars.length;
    if (total == 0) return const [];
    final adj = List.generate(total, (_) => <int>[]);
    for (final (a, b) in c.edges) {
      if (a < total && b < total) {
        adj[a].add(b);
        adj[b].add(a);
      }
    }
    double anchor(int i) => c.stars[i].$1 + c.stars[i].$2 * 0.55;
    var startIdx = 0;
    for (var i = 1; i < total; i++) {
      if (anchor(i) < anchor(startIdx)) startIdx = i;
    }
    final visited = <int>{startIdx};
    final order = [startIdx];
    var current = startIdx;
    double distance(int i) => hypot(c.stars[i].$1 - c.stars[current].$1, c.stars[i].$2 - c.stars[current].$2);
    while (order.length < math.min(count, total)) {
      final neighbors = [for (final n in adj[current]) if (!visited.contains(n)) n];
      final pool = neighbors.isNotEmpty ? neighbors : [for (var i = 0; i < total; i++) if (!visited.contains(i)) i];
      if (pool.isEmpty) break;
      // The first nearest one, as Swift's `min(by:)`.
      var chosen = pool.first;
      for (final n in pool.skip(1)) {
        if (distance(n) < distance(chosen)) chosen = n;
      }
      visited.add(chosen);
      order.add(chosen);
      current = chosen;
    }
    return order;
  }

  for (final line in lines) {
    final words = _lineWords(line);
    if (words.isEmpty) continue;
    var first = 0;
    while (first < words.length) {
      final fi = figures.length;
      final rng = FxRandom(seed, 100 + fi);
      final chunkMax = math.min(15, words.length - first);
      final c = pickConstellation(chunkMax, fi, rng);
      final count = math.min(chunkMax, c.stars.length);
      final limit = first + count;

      // Project normalized constellation coords cleanly into the stage with a gentle per-figure shift and tilt.
      final xs = [for (final st in c.stars) st.$1], ys = [for (final st in c.stars) st.$2];
      final minSX = xs.reduce(math.min), maxSX = xs.reduce(math.max);
      final minSY = ys.reduce(math.min), maxSY = ys.reduce(math.max);
      final spanSX = math.max(0.35, maxSX - minSX);
      final spanSY = math.max(0.35, maxSY - minSY);
      final rot = rng.range(-0.10, 0.10);
      final cosR = math.cos(rot), sinR = math.sin(rot);
      final shiftX = rng.range(-0.04, 0.04) * W;
      final shiftY = (fi.isEven ? -0.025 : 0.025) * height;

      final guideStars = <_GuideStar>[];
      for (final (sx, sy, mag) in c.stars) {
        final nx = ((sx - minSX) / spanSX) - 0.5;
        final ny = ((sy - minSY) / spanSY) - 0.5;
        final rx = nx * cosR - ny * sinR;
        final ry = nx * sinR + ny * cosR;
        final pt = Offset(
          _clamped(W * 0.5 + shiftX + rx * safeSpanX, safeLeft, safeRight),
          _clamped(top + height * 0.50 + shiftY + ry * safeSpanY, safeTop, safeBottom),
        );
        guideStars.add(_GuideStar(pt, math.max(0.75, 1.35 - mag * 0.55)));
      }

      var sumX = 0.0, sumY = 0.0;
      for (final g in guideStars) {
        sumX += g.p.dx;
        sumY += g.p.dy;
      }
      final cen = Offset(sumX / math.max(1, guideStars.length), sumY / math.max(1, guideStars.length));
      final walk = traverseStars(c, count);

      final placedRects = <Rect>[];
      final stars = <_Star>[];
      for (var idx = 0; idx < count; idx++) {
        final gs = guideStars[walk[idx % walk.length]];
        final word = words[first + idx];
        final measuredW = math.max(1.0, measureGlyphWord(word.text, font).width);
        const heroScaleMax = 1.48;
        final maxAllowedW = W * 0.42;
        final fitScale = math.min(1.0, maxAllowedW / math.max(1.0, measuredW * heroScaleMax));

        // Evaluate candidate offsets around the star to avoid edges and previously placed words.
        final dyMag = fontSize * 0.96;
        final candidates = [
          Offset(0, -dyMag),
          Offset(0, dyMag),
          Offset(measuredW * 0.34, -dyMag * 0.78),
          Offset(-measuredW * 0.34, -dyMag * 0.78),
          Offset(measuredW * 0.34, dyMag * 0.78),
          Offset(-measuredW * 0.34, dyMag * 0.78),
        ];
        var bestOffset = gs.p.dy < cen.dy ? candidates[0] : candidates[1];
        var bestPenalty = double.infinity;
        final estW = measuredW * 0.85 * fitScale;
        final estH = fontSize * 0.95 * fitScale;
        for (final off in candidates) {
          final lx = gs.p.dx + off.dx;
          final ly = gs.p.dy + off.dy;
          final rect = Rect.fromLTWH(lx - estW * 0.5, ly - estH * 0.5, estW, estH);
          var penalty = 0.0;
          if (rect.left < W * 0.04) penalty += (W * 0.04 - rect.left) * 8;
          if (rect.right > W * 0.96) penalty += (rect.right - W * 0.96) * 8;
          if (rect.top < top + 12) penalty += (top + 12 - rect.top) * 8;
          if (rect.bottom > H - 12) penalty += (rect.bottom - (H - 12)) * 8;
          // `rect.insetBy(dx: -8, dy: -6)`.
          final grown = Rect.fromLTRB(rect.left - 8, rect.top - 6, rect.right + 8, rect.bottom + 6);
          for (final pr in placedRects) {
            if (!pr.overlaps(grown)) continue;
            final inter = pr.intersect(grown);
            penalty += inter.width * inter.height * 0.25;
          }
          final awayScore = (lx - gs.p.dx) * (gs.p.dx - cen.dx) + (ly - gs.p.dy) * (gs.p.dy - cen.dy);
          if (awayScore > 0) penalty -= 18;
          if (penalty < bestPenalty) {
            bestPenalty = penalty;
            bestOffset = off;
          }
        }
        final lx = _clamped(gs.p.dx + bestOffset.dx, W * 0.08 + estW * 0.45, W * 0.92 - estW * 0.45);
        final ly = _clamped(gs.p.dy + bestOffset.dy, top + estH * 0.7, H - estH * 0.7);
        placedRects.add(Rect.fromLTWH(lx - estW * 0.5, ly - estH * 0.5, estW, estH));
        stars.add(_Star(word, gs.p, Offset(lx - gs.p.dx, ly - gs.p.dy), fitScale, gs.size));
      }

      final last = words[limit - 1];
      var end = limit < words.length ? words[limit].start : math.max(line.end, last.end);
      if (limit == words.length && line.end > duration && last.end < duration) {
        end = math.max(last.end, duration - _leave);
      }
      final shift = fi.isEven ? -1.0 : 1.0;
      final drift = Offset(rng.range(-0.02, 0.02) * W, shift * height * 0.045);
      final edgeDashes = [
        for (final (a, b) in c.edges)
          if (a < guideStars.length && b < guideStars.length)
            _dashed(
              Path()
                ..moveTo(guideStars[a].p.dx, guideStars[a].p.dy)
                ..lineTo(guideStars[b].p.dx, guideStars[b].p.dy),
              1.8 * unit,
              5.0 * unit,
            ),
      ];
      figures.add(_Figure(c.name, c.subtitle, words[first].start, end, _leave, guideStars, c.edges, stars, drift,
          edgeDashes));
      first = limit;
    }
  }
  for (var i = 0; i + 1 < figures.length; i++) {
    final onset = figures[i + 1].start;
    figures[i].end = math.min(figures[i].end, onset);
    // Fade before another phrase takes the same lane, even in a fast section.
    if (i + 2 < figures.length) {
      final room = (figures[i + 2].start - onset) * 0.8;
      figures[i].leave = math.max(0.015, math.min(_leave, room));
    }
  }

  // Animation spans and quiet rests (intro, instrumental gaps), for demand() and the idle dots.
  final spans = <(double, double, double)>[];
  final rests = <(double, double)>[];
  var previousEnd = 0.0;
  for (final f in figures) {
    spans.add((f.start - _appearLead, f.start + 0.2, 60));
    for (final st in f.stars) {
      spans.add((st.word.start - _linkTime, st.word.start + _flare, lowPower || rm ? 60 : 120));
      if (!rm) spans.add((st.word.start + _flare, st.word.start + 1.23, 60));
    }
    spans.add((f.end - 0.05, f.end + f.leave, 60));
    // The intro rest starts with the song (its dots fade in from there).
    final restFrom = previousEnd;
    if (f.start - _appearLead - restFrom > 1.0) {
      rests.add((restFrom, f.start - _appearLead));
      spans.add((restFrom, f.start - _appearLead, 30));
    }
    previousEnd = f.end + f.leave;
  }
  if (figures.isNotEmpty) {
    final last = figures.last;
    rests.add((last.end + last.leave, double.infinity));
    spans.add((last.end + last.leave, math.max(last.end + last.leave + 1, duration + 2), 30));
  }
  spans.addAll([for (final m in meteors) (m.time, m.time + 1.18, 60)]);
  if (!rm) spans.add((0, math.max(duration, 0.1), lowPower ? 24 : 30));

  final ice = fxRgb(0.64, 0.86, 1.0);
  final rose = fxMix(fxRgb(1.0, 0.58, 0.8), highlight, 0.22);
  final dustPlate = _rasterizePlate(Size(W, H), (canvas) {
    for (var i = 0; i < dust.length - 1; i++) {
      final depth = i / (dust.length - 1);
      canvas.drawPath(dust[i], Paint()..color = _a(fxMix(ice, rose, depth * 0.65), 0.27 + depth * 0.47));
    }
  });
  final galaxyPlate = immersive
      ? _rasterizePlate(Size(W, H), (canvas) {
          for (var i = 0; i < galaxy.length; i++) {
            final depth = (i + 1).toDouble();
            final tint = fxMix(galaxyInk[i], highlight, 0.19);
            canvas.drawPath(galaxy[i], Paint()..color = _a(tint, 0.28 + 0.075 * depth));
          }
        })
      : null;

  return _Prepared(
    figures: figures,
    specks: specks,
    dustPlate: dustPlate,
    dustForeground: dust.last,
    galaxyPlate: galaxyPlate,
    nebula: nebula,
    meteors: meteors,
    fontSize: fontSize,
    font: font,
    badgeFont: badgeFont,
    unit: unit,
    starts: [for (final f in figures) f.start],
    schedule: PhoneSchedule(spans),
    rests: rests,
    immersive: immersive,
    lowPower: lowPower,
    size: Size(W, H),
    text: text,
    highlight: highlight,
    top: top,
  );
}

ui.Image? _rasterizePlate(Size size, void Function(Canvas) draw) {
  if (size.width <= 1 || size.height <= 1) return null;
  final scale = math.min(2.0, 3072.0 / math.max(size.width, size.height));
  final pxW = math.max(1, (size.width * scale).round());
  final pxH = math.max(1, (size.height * scale).round());
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.scale(pxW / size.width, pxH / size.height);
  draw(canvas);
  final picture = recorder.endRecording();
  final image = picture.toImageSync(pxW, pxH);
  picture.dispose();
  return image;
}

// MARK: - Nebula plate (NebulaTexture.swift)

void _makeNebula(_Nebula target, Size size, int seed, Color accent, {required bool preview}) {
  // The Mac renders 1.25 px per point (up to 2048); a phone plate is capped lower so it is quick
  // to generate. The sheets are soft, so the plate is drawn scaled up.
  final cap = preview ? 360 : 1024;
  final width = math.max(120, math.min(cap, (size.width * 1.25).round()));
  final height = math.max(90, math.min((cap * 1.6).round(), (width * size.height / math.max(size.width, 1)).round()));
  final ar = accent.r, ag = accent.g, ab = accent.b;
  Isolate.run(() => nebulaPlatePixels(width, height, seed, ar, ag, ab)).then((pixels) {
    ui.decodeImageFromPixels(pixels, width, height, ui.PixelFormat.rgba8888, target.set);
  }, onError: (Object _) {});
}

Uint8List nebulaPlatePixels(int width, int height, int seed, double ar, double ag, double ab) {
  double mix(double a, double b, double t) => a + (b - a) * t;
  final violet = [mix(0.45, ar, 0.23), mix(0.22, ag, 0.23), mix(0.88, ab, 0.23)];
  final lagoon = [mix(0.07, ar, 0.18), mix(0.59, ag, 0.18), mix(0.79, ab, 0.18)];
  final hot = [mix(0.94, ar, 0.25), mix(0.42, ag, 0.25), mix(0.69, ab, 0.25)];
  const night = [0.015, 0.025, 0.056];
  final phase = (seed & 0xffff) / 65536 * 4;
  final pixels = Uint8List(width * height * 4);
  for (var row = 0; row < height; row++) {
    final y = row / (height - 1);
    for (var col = 0; col < width; col++) {
      final x = col / (width - 1);
      final curve = 0.73 - 0.45 * x + math.sin(x * 5.4 + phase) * 0.095;
      final warp = _octave(x * 4.4 + 11, y * 4.6, seed) - 0.5;
      final broad = _octave(x * 5.9 + warp * 2.2, y * 5.0 + phase, seed + 49);
      final detail = _octave(x * 16 + warp * 3.7, y * 18 - phase, seed + 95);
      final distance = (y - curve) + warp * 0.19;
      final blue = math.exp(-math.pow((distance - 0.057) * 5.1, 2)) * (0.20 + 0.70 * broad);
      final purple = math.exp(-math.pow((distance + 0.12) * 5.0, 2)) * (0.23 + 0.73 * detail);
      final filament = 0.10 + 0.90 * math.pow(fxClamp01((detail - 0.36) * 1.56), 1.3);
      final bends = distance + 0.020 * math.sin(x * 15 + phase) + (detail - 0.5) * 0.07;
      final spine = math.exp(-math.pow((bends + 0.022) * 17, 2)) * filament * (0.2 + broad * 0.8);
      final dust = 1 - 0.67 * math.exp(-math.pow((bends - 0.04) * 32, 2)) * fxSmoothstep(0.31, 0.69, broad);
      final atlas = (0.33 + 0.67 * math.sin(math.pi * (0.11 + x * 0.85))) * dust;
      final opacity = fxClamp01(0.20 + atlas * (blue * 0.50 + purple * 0.49 + spine * 0.36));
      final bt = blue / math.max(blue + purple, 0.001);
      final luminance = math.min(0.94, atlas * (blue * 0.46 + purple * 0.46 + spine * 0.50));
      final i = (row * width + col) * 4;
      for (var k = 0; k < 3; k++) {
        final band = mix(mix(violet[k], lagoon[k], bt), hot[k], spine * 0.50);
        final tone = mix(night[k], band, luminance);
        pixels[i + k] = (fxClamp01(tone * opacity) * 255).toInt();
      }
      pixels[i + 3] = (opacity * 255).toInt();
    }
  }
  return pixels;
}

double _octave(double x, double y, int seed) {
  var sum = 0.0;
  var gain = 0.57;
  var u = x, v = y;
  for (var i = 0; i < 4; i++) {
    final ix = u.floor(), iy = v.floor();
    final a = fxSmoothstep(0, 1, u - ix), b = fxSmoothstep(0, 1, v - iy);
    final salt = seed + i * 2915;
    final h00 = _noiseHash(ix, iy, salt), h10 = _noiseHash(ix + 1, iy, salt);
    final h01 = _noiseHash(ix, iy + 1, salt), h11 = _noiseHash(ix + 1, iy + 1, salt);
    final edgeA = h00 + (h10 - h00) * a;
    final edgeB = h01 + (h11 - h01) * a;
    sum += (edgeA + (edgeB - edgeA) * b) * gain;
    gain *= 0.49;
    u = u * 2.03 + 13.1;
    v = v * 2.01 - 7.3;
  }
  return sum;
}

double _noiseHash(int x, int y, int seed) {
  var bits = x * 0x9E3779B97F4A7C15 + y * 0xBF58476D1CE4E5B9 + seed;
  bits = (bits ^ (bits >>> 30)) * 0xBF58476D1CE4E5B9;
  bits = (bits ^ (bits >>> 27)) * 0x94D049BB133111EB;
  return ((bits ^ (bits >>> 31)) & 0xffff) / 65535;
}

// MARK: - Drawing helpers

/// Swift `RGBA.alpha`: multiplies the colour's alpha.
Color _a(Color c, double x) => c.withValues(alpha: fxClamp01(c.a * x));

Color _clear(Color c) => c.withValues(alpha: 0);

Paint _radial(Offset c, double r, List<Color> colors, [List<double>? stops]) => Paint()
  ..shader = ui.Gradient.radial(c, math.max(r, 0.001), colors,
      stops ?? [for (var i = 0; i < colors.length; i++) i / (colors.length - 1)]);

Paint _linear(Offset a, Offset b, List<Color> colors) => Paint()
  ..shader = ui.Gradient.linear(
      a, (b - a).distance < 0.01 ? a + const Offset(0.01, 0) : b, colors,
      [for (var i = 0; i < colors.length; i++) i / (colors.length - 1)]);

Path _dashed(Path source, double on, double off) {
  final out = Path();
  for (final m in source.computeMetrics()) {
    var d = 0.0;
    while (d < m.length) {
      out.addPath(m.extractPath(d, math.min(d + on, m.length)), Offset.zero);
      d += on + off;
    }
  }
  return out;
}

final Path _lensStar = () {
  const points = [(0.0, -1.0), (0.10, -0.16), (0.78, 0.0), (0.09, 0.10), (0.0, 1.0), (-0.09, 0.10), (-0.78, 0.0),
    (-0.10, -0.16)];
  return Path()
    ..addPolygon([for (final p in points) Offset(p.$1, p.$2)], true);
}();

Float64List _rotation(double angle) {
  final c = math.cos(angle), s = math.sin(angle);
  return Float64List.fromList([c, s, 0, 0, -s, c, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]);
}

final Map<String, TextPainter> _labelCache = <String, TextPainter>{};

TextPainter _label(String text, GlyphFont font, Color color, double shadowBlur) {
  final key = '${font.key}|$text|${color.toARGB32()}|${shadowBlur.toStringAsFixed(2)}';
  final hit = _labelCache.remove(key);
  if (hit != null) {
    _labelCache[key] = hit;
    return hit;
  }
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: font.style(color: color).copyWith(shadows: [
        // SwiftUI's shadow filter follows the drawn text's own opacity.
        Shadow(color: Colors.black.withValues(alpha: 0.90 * color.a), offset: const Offset(0, 1.5), blurRadius: shadowBlur),
      ]),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  if (_labelCache.length >= 240) _labelCache.remove(_labelCache.keys.first)?.dispose();
  _labelCache[key] = painter;
  return painter;
}


// MARK: - Painter

class _ConstellationPainter extends CustomPainter {
  _ConstellationPainter(this.p, this.t, this.rm, this.shown) : super(repaint: p.nebula);

  final _Prepared p;
  final double t;
  final bool rm;
  final MacShownFrame shown;

  static final Color _ice = fxRgb(0.64, 0.86, 1.0);
  static final Color _white = fxRgb(0.91, 0.97, 1);
  static final Color _icy = fxRgb(0.48, 0.78, 1.0);

  @override
  void paint(Canvas canvas, Size size) {
    shown.t = t;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final nebula = p.nebula.image;
    if (nebula != null) {
      canvas.drawImageRect(
        nebula,
        Rect.fromLTWH(0, 0, nebula.width.toDouble(), nebula.height.toDouble()),
        Offset.zero & size,
        Paint()..filterQuality = FilterQuality.medium,
      );
    }
    _drawSky(canvas, size);
    final figures = p.figures;
    final current = fxLastIndex(p.starts, t);
    if (current > 0) _drawFigure(canvas, size, figures[current - 1]);
    if (current >= 0) _drawFigure(canvas, size, figures[current]);
    if (current + 1 < figures.length && t >= p.starts[current + 1] - _appearLead) {
      _drawFigure(canvas, size, figures[current + 1]);
    }
    for (final rest in p.rests) {
      if (t >= rest.$1 && t < rest.$2) {
        _drawRest(canvas, size, rest.$1, rest.$2);
        break;
      }
    }
    canvas.restore();
  }

  void _drawSky(Canvas canvas, Size size) {
    final rose = fxMix(fxRgb(1.0, 0.58, 0.8), p.highlight, 0.22);
    final width = size.width, height = size.height;
    final dustPlate = p.dustPlate;
    if (dustPlate != null) {
      final dx = rm ? 0.0 : math.sin(t * 0.085) * 1.8 * p.unit;
      final dy = rm ? 0.0 : math.cos(t * 0.071) * 1.1 * p.unit;
      canvas.drawImageRect(dustPlate, Rect.fromLTWH(0, 0, dustPlate.width.toDouble(), dustPlate.height.toDouble()),
          Rect.fromLTWH(dx, dy, width, height), Paint()..filterQuality = FilterQuality.medium);
    }
    canvas.save();
    if (!rm) canvas.translate(math.sin(t * 0.085) * 4.0 * p.unit, math.cos(t * 0.071) * 2.4 * p.unit);
    canvas.drawPath(p.dustForeground, Paint()..color = _a(fxMix(_ice, rose, 0.65), 0.74));
    canvas.restore();
    if (p.immersive) {
      final core = Offset(width * 0.54, height * 0.52);
      final s = math.max(p.unit, 0.5);
      final galaxyPlate = p.galaxyPlate;
      if (galaxyPlate != null) {
        final gx = rm ? 0.0 : 4.2 * math.sin(t * 0.072 + 3);
        final gy = rm ? 0.0 : 2.4 * math.cos(t * 0.065 + 3);
        canvas.drawImageRect(galaxyPlate,
            Rect.fromLTWH(0, 0, galaxyPlate.width.toDouble(), galaxyPlate.height.toDouble()),
            Rect.fromLTWH(gx, gy, width, height), Paint()..filterQuality = FilterQuality.medium);
      }
      final radius = math.min(width, height) * 0.24;
      final from = (s * 2 / radius).clamp(0.0, 0.9).toDouble();
      canvas.drawCircle(core, radius, _radial(core, radius,
          [_a(rose, 0.19), _a(rose, 0.19), _a(_ice, 0.085), _clear(_ice)], [0, from, from + (1 - from) / 2, 1]));
    }
    // The Mac's glow threshold is 1.2 pt at unit 1; on a phone the same share of specks glows.
    final glowAbove = 1.2 * math.max(p.unit, 0.5);
    for (final star in p.specks) {
      final amplitude = rm ? 0.56 : (0.5 + 0.5 * math.sin(t * (1.0 + star.tint) + star.phase));
      final light = fxMix(_ice, rose, star.tint);
      final glow = star.r * (2.5 + 2 * amplitude);
      if (star.r > glowAbove) {
        canvas.drawCircle(star.p, glow, _radial(star.p, glow, [_a(light, 0.43 + amplitude * 0.26), _clear(light)]));
        canvas.save();
        canvas.translate(star.p.dx, star.p.dy);
        canvas.scale(glow * 0.9, glow * 1.24);
        canvas.drawPath(_lensStar, Paint()..color = _a(light, 0.41 + amplitude * 0.49));
        canvas.restore();
      }
      canvas.drawCircle(star.p, star.r * (0.80 + amplitude * 0.18),
          Paint()..color = _a(fxMix(_white, light, 0.23), 0.60 + 0.35 * amplitude));
    }
    final mi = fxLastIndex(p.meteorTimes, t);
    if (mi >= 0 && t < p.meteors[mi].time + 1.18) {
      final meteor = p.meteors[mi];
      final age = fxClamp01((t - meteor.time) / 1.18);
      final head = meteor.start + meteor.drift * age;
      final tail = meteor.start + meteor.drift * math.max(0, age - 0.39);
      final light = math.sin(math.pi * age);
      canvas.drawLine(tail, head, _linear(tail, head, [_clear(_ice), _a(_ice, 0.84 * light)])
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8 * math.max(p.unit, 0.6)
        ..strokeCap = StrokeCap.round);
      canvas.drawCircle(head, 2.1 * math.max(p.unit, 0.6), Paint()..color = _a(_white, light));
    }
  }

  void _drawFigure(Canvas canvas, Size size, _Figure f) {
    final appear = fxSmoothstep(f.start - _appearLead, f.start + 0.2, t);
    final gone = fxClamp01((t - f.end) / f.leave);
    if (appear <= 0 || gone >= 1) return;
    final fade = (1 - gone) * (1 - gone);
    final shift = rm ? 0.0 : easeInOutCubicFx(gone);
    final shiftBy = f.drift * shift;
    Offset at(_Star s) => s.p + shiftBy;

    final u = p.unit;
    final icy = _icy;
    final ambient = fxMix(icy, p.highlight, 0.45);
    final accent = fxMix(p.highlight, icy, 0.40);

    // Reveal the real constellation skeleton as a subtle star map across all its edges and stars.
    final edgePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.75, 1.0 * u)
      ..strokeCap = StrokeCap.round
      ..color = _a(ambient, 0.30 * appear * fade);
    canvas.save();
    canvas.translate(shiftBy.dx, shiftBy.dy);
    for (final edge in f.edgeDashes) {
      canvas.drawPath(edge, edgePaint);
    }
    canvas.restore();
    final guidePaint = Paint()..color = _a(icy, 0.42 * appear * fade);
    for (final gs in f.guideStars) {
      canvas.drawCircle(gs.p + shiftBy, math.max(1.3, 1.75 * gs.size * math.max(u, 0.55)), guidePaint);
    }

    // Subtle astronomical chart header for the active real constellation.
    if (appear > 0.05) {
      MacText.draw(canvas, f.caption, p.badgeFont, _a(icy, 0.34 * appear * fade),
          Offset(size.width * 0.5, size.height - math.max(18, p.fontSize * 0.65)));
    }

    // A solo word still has a little star trail leading to its endpoint.
    if (f.stars.length == 1) {
      final star = f.stars.first;
      final c = at(star);
      final trailDx = size.width * 0.117;
      final trailDy = size.height * (star.labelOffset.dy < 0 ? 0.05 : -0.05);
      final a = Offset(c.dx - trailDx * 1.85, c.dy - trailDy * 0.32);
      final b = Offset(c.dx - trailDx, c.dy + trailDy);
      final flight = rm ? 1.0 : fxSmoothstep(f.start - 0.35, f.start, t);
      final trail = Path()
        ..moveTo(a.dx, a.dy);
      final mid = a + (b - a) * math.min(1, flight * 2);
      trail.lineTo(mid.dx, mid.dy);
      if (flight > 0.5) {
        final q = b + (c - b) * (flight * 2 - 1);
        trail.lineTo(q.dx, q.dy);
      }
      canvas.drawPath(trail, _linear(a, c, [_a(icy, 0.23 * fade * appear), _a(ambient, 0.78 * fade * appear)])
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, u * 1.45));
      canvas.drawCircle(a, math.max(1, u * 1.7), Paint()..color = _a(icy, 0.55 * fade * appear));
      canvas.drawCircle(b, math.max(1, u * 2.4), Paint()..color = _a(icy, 0.85 * fade * appear * flight));
    }

    // Links between ignited stars.
    for (var j = 1; j < f.stars.length; j++) {
      final s = f.stars[j];
      // Travel during the preceding syllable. The tip reaches the new star exactly at onset,
      // including fast lyrics with less than 250 ms between words.
      final flight = math.min(_linkTime, s.word.start - f.stars[j - 1].word.start);
      final q = rm || flight <= 0 ? (t >= s.word.start ? 1.0 : 0.0) : fxClamp01(1 + (t - s.word.start) / flight);
      if (q <= 0) continue;
      final a = at(f.stars[j - 1]), b = at(s);
      final tip = a + (b - a) * fxSmoothstep(0, 1, q);
      canvas.drawLine(a, tip, Paint()
        ..color = _a(accent, 0.13 * fade)
        ..strokeWidth = math.max(1.5, 6.2 * u)
        ..strokeCap = StrokeCap.round);
      canvas.drawLine(a, tip, _linear(a, tip, [_a(icy, 0.32 * fade), _a(accent, 0.87 * fade)])
        ..strokeWidth = math.max(0.8, 1.2 * u)
        ..strokeCap = StrokeCap.round);
      if (!rm && q < 1) {
        final r = math.max(1.0, 2.8 * u * math.sin(q * math.pi));
        canvas.drawCircle(tip, r, Paint()..color = _a(accent, fade * math.sin(q * math.pi)));
      }
      if (!rm && !p.lowPower) {
        final life = math.min(4.0, math.max(1.2, f.end - s.word.start));
        final a0 = t - s.word.start;
        final intensity = fxSmoothstep(0.05, 0.16, a0) * (1 - fxSmoothstep(life * 0.5, life, a0)) * fade;
        if (intensity > 0.015) {
          final axis = b - a;
          final normal = Offset(-axis.dy, axis.dx) * (0.10 + 0.08 * math.sin(t * 2 + j));
          final control = (a + tip) * 0.5 + normal;
          final ribbon = Path()
            ..moveTo(a.dx, a.dy)
            ..quadraticBezierTo(control.dx, control.dy, tip.dx, tip.dy);
          canvas.drawPath(
            ribbon,
            _linear(a, tip, [_clear(icy), _a(icy, intensity * 0.72), _a(accent, intensity * 0.84), _clear(accent)])
              ..style = PaintingStyle.stroke
              ..strokeWidth = math.max(0.75, u * 1.91)
              ..strokeCap = StrokeCap.round,
          );
        }
      }
    }

    final labels = <(String, Color, Offset, double)>[];
    for (var j = 0; j < f.stars.length; j++) {
      final s = f.stars[j];
      final c = at(s);
      final age = t - s.word.start;
      // Ignition ramps in over 70 ms (the faint point hands over to the star), not in one frame.
      final ign = fxSmoothstep(-0.04, 0.03, age);
      final faintR = 1.6 * math.max(u, 0.6);
      if (ign < 1) {
        // Not yet sung: a faint point, so the figure's shape is anticipated.
        canvas.drawCircle(c, faintR, Paint()..color = _a(p.text, 0.28 * appear * fade * (1 - ign)));
        if (ign <= 0) continue;
      }
      // The sung star is "current" until the next word (or the line's end): eased both ways, so
      // tint, glow and label hand over smoothly instead of switching in one frame.
      final next = j + 1 < f.stars.length ? math.min(f.stars[j + 1].word.start, f.end) : f.end;
      final cur = fxSmoothstep(-0.04, 0.06, age) * (1 - fxSmoothstep(next - 0.04, next + 0.08, t));
      final tint = fxMix(fxMix(p.text, icy, 0.17), p.highlight, cur);
      final flare = _flareAt(age, rm);
      final r = (3.2 + 4.5 * flare) * s.size * math.max(u, 0.5);
      if (!rm && !p.lowPower && age > 0 && age < 1.23) {
        _nova(canvas, c, tint, ambient, age, math.max(u, 0.5), j, fade);
      }
      if (cur > 0.008 && !rm && !p.lowPower) {
        final orbitR = (p.fontSize * 0.52 + 5 * u * flare) * (0.80 + 0.14 * s.size);
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.rotate(-0.43 + 0.15 * math.sin(t + j));
        final ringW = orbitR * 2.4;
        final ring = Path()..addOval(Rect.fromLTWH(-ringW / 2, -orbitR * 0.52, ringW, orbitR * 1.04));
        canvas.drawPath(
          _dashed(ring, u * 2.2, u * 3.1),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.6, u * 0.92)
            ..color = _a(ambient, cur * fade * 0.42),
        );
        for (var k = 0; k < 2; k++) {
          final angle = t * (k == 0 ? 1.60 : -1.10) + (j * 2 + k * 3);
          final q = Offset(math.cos(angle) * orbitR * 1.2, math.sin(angle) * orbitR * 0.52);
          canvas.drawCircle(q, math.max(1.3, 2.0 * u), Paint()..color = _a(icy, cur * fade * 0.96));
        }
        canvas.restore();
      }
      // Glow.
      final glowR = r * (4.6 + 3.3 * cur);
      canvas.drawCircle(c, glowR, _radial(c, glowR, [
        _a(tint, (0.30 + 0.32 * cur) * fade * ign),
        _a(ambient, (0.08 + 0.13 * cur) * fade * ign),
        _clear(ambient),
      ]));
      // Core.
      final core = faintR * 2 + (r - faintR * 2) * ign;
      canvas.drawCircle(c, core * 0.5, Paint()..color = _a(fxMix(fxRgb(1, 1, 1), tint, 0.35), fade * ign));
      // Twinkle spikes while igniting (fading out smoothly instead of cutting off at 5 %).
      final spikeA = 0.8 * flare * fade * ign * fxSmoothstep(0.05, 0.12, flare);
      if (spikeA > 0.003) {
        final len = r * (2.2 + 3 * flare);
        final star = Path();
        for (var i = 0; i < 16; i++) {
          final angle = i * math.pi / 8;
          final reach = i % 4 == 0 ? len : (i % 2 == 0 ? len * 0.53 : r * 0.52);
          final point = Offset(c.dx + math.cos(angle) * reach, c.dy + math.sin(angle) * reach);
          if (i == 0) {
            star.moveTo(point.dx, point.dy);
          } else {
            star.lineTo(point.dx, point.dy);
          }
        }
        star.close();
        canvas.drawPath(star, _radial(c, len, [fxRgb(1, 1, 1, spikeA), _a(tint, spikeA), _clear(tint)]));
        if (!rm) {
          final spread = easeOutCubicFx(age / _flare);
          final waveR = math.max(u, 0.4) * (7 + spread * 38);
          canvas.drawCircle(c, waveR, Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = _a(tint, 0.42 * spikeA * (1 - spread)));
        }
      }
      // The newest word pops up biggest with a hero bloom, then shrinks smaller as the next star
      // fires across the constellation.
      if (age < 0) continue;
      final pose = _labelPose(f, j, t, rm);
      final alpha = (0.64 + 0.36 * pose.hero) * fxSmoothstep(-0.02, 0.065, age) * fade;
      final labelTint = fxMix(tint, fxRgb(1, 1, 1), 0.35 * pose.hero);
      final anchor = c + s.labelOffset * (0.85 + 0.22 * pose.hero);
      labels.add((s.word.text, _a(labelTint, alpha), anchor, pose.scale));
    }
    // Paint shrunken earlier words first so the big newest word always renders cleanly on top.
    labels.sort((a, b) => a.$4.compareTo(b.$4));
    final blur = math.max(2.0, p.fontSize * 0.095);
    for (final (text, color, point, scale) in labels) {
      if (color.a <= 0.002) continue;
      final painter = _label(text, p.font, color, blur);
      canvas.save();
      canvas.translate(point.dx, point.dy);
      canvas.scale(scale, scale);
      painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
      canvas.restore();
    }
  }

  void _nova(Canvas canvas, Offset center, Color tint, Color ice, double age, double unit, int index, double fade) {
    final decay = fade * 0.68 * (1 - fxSmoothstep(0.04, 1.23, age));
    for (var k = 0; k < 3; k++) {
      final local = fxClamp01((age - k * 0.10) / 1.07);
      if (local <= 0) continue;
      final size = (7 + 95 * easeOutCubicFx(local)) * unit;
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(k * math.pi / 3.6 - 0.28);
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.94 + decay * 0.9
        ..shader = ui.Gradient.sweep(
          Offset.zero,
          [_clear(ice), _a(ice, decay * 0.69), _clear(ice), _a(tint, decay * 0.81), _clear(tint)],
          const [0, 0.25, 0.5, 0.75, 1],
          TileMode.clamp,
          0,
          math.pi * 2,
          _rotation(age * 1.7),
        );
      canvas.drawOval(Rect.fromLTWH(-size, -size * 0.43, size * 2, size * 0.86), paint);
      canvas.restore();
    }
    final scattered = Path(), sparkles = Path();
    for (var i = 0; i < 24; i++) {
      final phase = i * 2.399963 + index * 1.77;
      final speed = 0.48 + 0.48 * (math.sin(i * 1.89 + index)).abs();
      final reach = easeOutCubicFx(age / 1.23) * speed * 108 * unit;
      final pt = center + Offset(math.cos(phase) * reach, math.sin(phase) * reach * 0.71);
      final q = center + (pt - center) * (0.91 + 0.06 * math.sin(i * 7.0));
      final r = (i % 5 == 0 ? 2.15 : 0.86) * unit;
      scattered
        ..moveTo(q.dx, q.dy)
        ..lineTo(pt.dx, pt.dy);
      sparkles.addOval(Rect.fromCircle(center: pt, radius: r));
    }
    canvas.drawPath(scattered, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.61, unit * 0.87)
      ..color = _a(tint, decay * 0.61));
    canvas.drawPath(sparkles, Paint()..color = _a(fxMix(ice, tint, 0.22), decay * 0.84));
  }

  /// Intro and instrumental gaps: three small stars breathing in turn.
  void _drawRest(Canvas canvas, Size size, double since, double until) {
    // Fades in, and out before the next figure starts to appear (no cut when the rest ends).
    final fadeIn = fxSmoothstep(since, since + 0.6, t) * (until.isFinite ? 1 - fxSmoothstep(until - 0.35, until, t) : 1);
    if (fadeIn <= 0) return;
    final centre = Offset(size.width / 2, (size.height + p.top) / 2);
    final gap = 26 * math.max(p.unit, 0.4);
    for (var k = 0; k < 3; k++) {
      final phase = rm ? 0.6 : 0.5 + 0.5 * math.sin((t * 1.4 - k * 0.33) * 2 * math.pi);
      final r = (2 + 2.2 * phase) * math.max(p.unit, 0.5);
      final c = Offset(centre.dx + (k - 1) * gap, centre.dy + (k == 1 ? -gap * 0.35 : 0));
      canvas.drawCircle(c, r * 3, _radial(c, r * 3, [_a(p.highlight, 0.35 * phase * fadeIn), _clear(p.highlight)]));
      canvas.drawCircle(c, r * 0.5, Paint()..color = _a(p.text, (0.4 + 0.6 * phase) * fadeIn));
    }
  }

  @override
  bool shouldRepaint(covariant _ConstellationPainter old) {
    if (old.p != p || old.rm != rm) return true;
    // The Mac's frame driver: sleep while ConstellationStyle.demand says nothing moves.
    final last = shown.t;
    return last == null || macDemandDue(p.schedule.demand, rm, last, t);
  }
}
