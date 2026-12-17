import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/album_colors.dart';
import '../../core/models.dart';
import 'effect_stage.dart';

/// Mobile Constellation renderer, mirrored 1:1 with the Mac scene: a layered night sky,
/// shooting stars, astrolabe rings, and words built from connected 5×7 constellation letterforms.
/// Stars drift as loose clusters before each word ignites, snap into letter shapes on the sung
/// beat, POP UP LARGER with a springy overshoot and nova flare, and drift away with the finished
/// line. Above the lyrics a common real constellation (Orion, Ursa Major, Cassiopeia, Leo,
/// Scorpius, Cygnus, Lyra and more) cycles across the sky, with a bright star-thread running from
/// its terminal star down to the lyric words at its lower end.
class ConstellationStage extends StatelessWidget {
  const ConstellationStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: args.canvas.width,
      height: args.canvas.height,
      child: RepaintBoundary(
        child: CustomPaint(painter: _ConstellationPainter(args)),
      ),
    );
  }
}

class _Node {
  const _Node({required this.base, required this.seed, required this.degree});
  final Offset base;
  final double seed;
  final int degree;
  bool get junction => degree != 2;
}

class _Edge {
  const _Edge(this.a, this.b, this.delay);
  final int a;
  final int b;
  final double delay;
}

class _ConstStar {
  const _ConstStar(this.x, this.y, this.mag);
  final double x;
  final double y;
  final double mag;
}

class _ConstEdge {
  const _ConstEdge(this.a, this.b);
  final int a;
  final int b;
}

class _Constellation {
  const _Constellation(this.name, this.subtitle, this.hue, this.stars, this.edges);
  final String name;
  final String subtitle;
  final double hue;
  final List<_ConstStar> stars;
  final List<_ConstEdge> edges;
}

/// 17 common, recognizable constellations shared 1:1 with the Mac scene.
const List<_Constellation> _catalog = <_Constellation>[
  _Constellation('ARIES', 'THE RAM', 0.58,
      <_ConstStar>[_ConstStar(0.1, -0.04, 0.18), _ConstStar(-0.26, -0.28, 0.48), _ConstStar(-0.54, -0.44, 0.68), _ConstStar(0.48, -0.36, 0.76), _ConstStar(0.88, 0.04, 0.8), _ConstStar(0.62, 0.42, 0.88), _ConstStar(0.26, 0.24, 0.86)],
      <_ConstEdge>[_ConstEdge(0, 1), _ConstEdge(1, 2), _ConstEdge(1, 3), _ConstEdge(3, 4), _ConstEdge(4, 5), _ConstEdge(5, 0), _ConstEdge(0, 6)]),
  _Constellation('TAURUS', 'THE BULL', 0.7,
      <_ConstStar>[_ConstStar(0, 0.08, 0.12), _ConstStar(0.4, -0.16, 0.58), _ConstStar(0.62, -0.3, 0.54), _ConstStar(0.5, -0.5, 0.6), _ConstStar(-0.34, -0.22, 0.52), _ConstStar(-0.62, -0.36, 0.56), _ConstStar(0.72, -0.92, 0.42), _ConstStar(-0.94, -0.82, 0.68), _ConstStar(0.24, 0.42, 0.86), _ConstStar(-0.2, 0.54, 0.9), _ConstStar(0.48, 0.34, 0.88), _ConstStar(0.08, -0.52, 0.82)],
      <_ConstEdge>[_ConstEdge(0, 1), _ConstEdge(1, 2), _ConstEdge(2, 3), _ConstEdge(0, 4), _ConstEdge(4, 5), _ConstEdge(3, 6), _ConstEdge(5, 7), _ConstEdge(0, 8), _ConstEdge(0, 9), _ConstEdge(1, 10), _ConstEdge(4, 11)]),
  _Constellation('GEMINI', 'THE TWINS', 0.54,
      <_ConstStar>[_ConstStar(0.34, -0.86, 0.34), _ConstStar(0.04, -0.42, 0.24), _ConstStar(-0.16, 0.84, 0.44), _ConstStar(-0.04, 0.22, 0.58), _ConstStar(0.38, 0.06, 0.64), _ConstStar(-0.44, 0.26, 0.68), _ConstStar(-0.54, 0.56, 0.78), _ConstStar(0.6, 0.54, 0.78), _ConstStar(0.12, 0.56, 0.82), _ConstStar(-0.64, -0.06, 0.82)],
      <_ConstEdge>[_ConstEdge(0, 1), _ConstEdge(1, 3), _ConstEdge(3, 2), _ConstEdge(0, 4), _ConstEdge(4, 3), _ConstEdge(1, 5), _ConstEdge(5, 6), _ConstEdge(4, 7), _ConstEdge(3, 8), _ConstEdge(1, 9)]),
  _Constellation('CANCER', 'THE CRAB', 0.5,
      <_ConstStar>[_ConstStar(-0.76, 0.36, 0.72), _ConstStar(0.14, 0.26, 0.52), _ConstStar(0.06, -0.14, 0.58), _ConstStar(0.72, -0.52, 0.78), _ConstStar(-0.52, -0.56, 0.78), _ConstStar(0.86, 0.16, 0.88), _ConstStar(-0.18, -0.82, 0.86), _ConstStar(0.44, 0.72, 0.84)],
      <_ConstEdge>[_ConstEdge(0, 1), _ConstEdge(1, 2), _ConstEdge(2, 4), _ConstEdge(1, 5), _ConstEdge(1, 3), _ConstEdge(2, 6), _ConstEdge(1, 7)]),
  _Constellation('LEO', 'THE LION', 0.72,
      <_ConstStar>[_ConstStar(-0.86, 0.48, 0.14), _ConstStar(-0.5, 0.22, 0.62), _ConstStar(-0.28, -0.04, 0.28), _ConstStar(-0.04, -0.22, 0.62), _ConstStar(-0.18, -0.48, 0.68), _ConstStar(-0.42, -0.68, 0.54), _ConstStar(0.22, -0.28, 0.44), _ConstStar(0.48, -0.12, 0.54), _ConstStar(0.92, -0.2, 0.24), _ConstStar(0.66, 0.28, 0.82), _ConstStar(0.2, 0.5, 0.86)],
      <_ConstEdge>[_ConstEdge(0, 1), _ConstEdge(1, 2), _ConstEdge(2, 3), _ConstEdge(3, 4), _ConstEdge(4, 5), _ConstEdge(2, 6), _ConstEdge(6, 7), _ConstEdge(7, 8), _ConstEdge(3, 6), _ConstEdge(6, 9), _ConstEdge(6, 10)]),
  _Constellation('VIRGO', 'THE MAIDEN', 0.47,
      <_ConstStar>[_ConstStar(0.34, 0.74, 0.14), _ConstStar(-0.04, 0.26, 0.34), _ConstStar(-0.1, 0.02, 0.66), _ConstStar(-0.66, -0.4, 0.48), _ConstStar(-0.36, -0.24, 0.62), _ConstStar(0.44, 0.02, 0.68), _ConstStar(0.84, -0.42, 0.54), _ConstStar(0.98, -0.68, 0.56), _ConstStar(-0.22, 0.32, 0.74), _ConstStar(0.5, 0.46, 0.74), _ConstStar(0.06, 0.52, 0.82)],
      <_ConstEdge>[_ConstEdge(0, 1), _ConstEdge(1, 2), _ConstEdge(2, 4), _ConstEdge(4, 3), _ConstEdge(2, 8), _ConstEdge(1, 9), _ConstEdge(2, 5), _ConstEdge(5, 6), _ConstEdge(6, 7), _ConstEdge(1, 10)]),
  _Constellation('LIBRA', 'THE SCALES', 0.52,
      <_ConstStar>[_ConstStar(-0.44, -0.72, 0.48), _ConstStar(-0.72, -0.24, 0.52), _ConstStar(0.64, 0.56, 0.62), _ConstStar(0.14, 0.12, 0.68), _ConstStar(0.3, -0.16, 0.76), _ConstStar(0.44, 0.82, 0.78), _ConstStar(-0.18, 0.64, 0.84), _ConstStar(0.86, 0.06, 0.84)],
      <_ConstEdge>[_ConstEdge(0, 1), _ConstEdge(0, 4), _ConstEdge(1, 3), _ConstEdge(4, 3), _ConstEdge(3, 2), _ConstEdge(3, 5), _ConstEdge(2, 5), _ConstEdge(1, 6), _ConstEdge(2, 7)]),
  _Constellation('SCORPIUS', 'THE SCORPION', 0.86,
      <_ConstStar>[_ConstStar(-0.04, 0.04, 0.12), _ConstStar(-0.26, -0.56, 0.42), _ConstStar(0.06, -0.46, 0.48), _ConstStar(0.26, -0.22, 0.68), _ConstStar(-0.44, -0.7, 0.62), _ConstStar(0.06, -0.14, 0.74), _ConstStar(0.24, 0.3, 0.58), _ConstStar(0.16, 0.56, 0.52), _ConstStar(0.06, 0.78, 0.58), _ConstStar(0.36, 0.88, 0.52), _ConstStar(0.64, 0.82, 0.62), _ConstStar(0.84, 0.6, 0.42), _ConstStar(0.86, 0.34, 0.62), _ConstStar(0.74, 0.04, 0.52), _ConstStar(0.6, -0.12, 0.28), _ConstStar(0.52, -0.24, 0.58)],
      <_ConstEdge>[_ConstEdge(4, 1), _ConstEdge(1, 2), _ConstEdge(2, 3), _ConstEdge(3, 0), _ConstEdge(2, 5), _ConstEdge(0, 6), _ConstEdge(6, 7), _ConstEdge(7, 8), _ConstEdge(8, 9), _ConstEdge(9, 10), _ConstEdge(10, 11), _ConstEdge(11, 12), _ConstEdge(12, 13), _ConstEdge(13, 14), _ConstEdge(14, 15), _ConstEdge(0, 5), _ConstEdge(0, 3)]),
  _Constellation('SAGITTARIUS', 'THE ARCHER', 0.62,
      <_ConstStar>[_ConstStar(-0.16, -0.46, 0.42), _ConstStar(-0.46, -0.1, 0.52), _ConstStar(-0.56, 0.34, 0.28), _ConstStar(-0.1, 0.2, 0.42), _ConstStar(0.26, -0.18, 0.32), _ConstStar(0.42, -0.02, 0.58), _ConstStar(0.18, -0.38, 0.56), _ConstStar(0.56, 0.3, 0.58), _ConstStar(0.12, 0.52, 0.62), _ConstStar(0.56, -0.48, 0.52), _ConstStar(0.74, -0.2, 0.68), _ConstStar(0.68, -0.62, 0.62), _ConstStar(0.9, -0.42, 0.8)],
      <_ConstEdge>[_ConstEdge(1, 2), _ConstEdge(2, 3), _ConstEdge(3, 1), _ConstEdge(3, 8), _ConstEdge(1, 0), _ConstEdge(0, 6), _ConstEdge(6, 4), _ConstEdge(4, 5), _ConstEdge(5, 7), _ConstEdge(4, 7), _ConstEdge(7, 8), _ConstEdge(0, 1), _ConstEdge(4, 9), _ConstEdge(9, 11), _ConstEdge(11, 10), _ConstEdge(10, 12), _ConstEdge(5, 10)]),
  _Constellation('CAPRICORNUS', 'THE SEA GOAT', 0.56,
      <_ConstStar>[_ConstStar(-0.72, -0.4, 0.52), _ConstStar(-0.54, -0.5, 0.64), _ConstStar(0.22, -0.32, 0.48), _ConstStar(0.42, -0.18, 0.32), _ConstStar(-0.24, -0.04, 0.72), _ConstStar(-0.46, 0.1, 0.62), _ConstStar(-0.04, 0.2, 0.52), _ConstStar(0.16, 0.42, 0.68), _ConstStar(0.46, 0.56, 0.72), _ConstStar(-0.36, 0.52, 0.68), _ConstStar(0.3, 0.06, 0.84)],
      <_ConstEdge>[_ConstEdge(0, 1), _ConstEdge(1, 4), _ConstEdge(4, 5), _ConstEdge(5, 6), _ConstEdge(6, 8), _ConstEdge(8, 2), _ConstEdge(2, 3), _ConstEdge(6, 7), _ConstEdge(5, 9), _ConstEdge(9, 7), _ConstEdge(4, 10), _ConstEdge(10, 6)]),
  _Constellation('AQUARIUS', 'THE WATER BEARER', 0.51,
      <_ConstStar>[_ConstStar(-0.76, -0.2, 0.38), _ConstStar(-0.36, -0.3, 0.42), _ConstStar(-0.6, 0.38, 0.72), _ConstStar(-0.1, 0.68, 0.62), _ConstStar(-0.28, -0.56, 0.68), _ConstStar(-0.2, 0.02, 0.52), _ConstStar(0.12, -0.32, 0.68), _ConstStar(0.3, -0.48, 0.72), _ConstStar(0.55, -0.38, 0.68), _ConstStar(0.84, 0.04, 0.78), _ConstStar(0.56, 0.26, 0.72), _ConstStar(0.32, 0.52, 0.68), _ConstStar(0.86, 0.46, 0.86)],
      <_ConstEdge>[_ConstEdge(0, 1), _ConstEdge(1, 4), _ConstEdge(1, 6), _ConstEdge(6, 7), _ConstEdge(7, 8), _ConstEdge(8, 9), _ConstEdge(1, 5), _ConstEdge(5, 0), _ConstEdge(5, 2), _ConstEdge(2, 3), _ConstEdge(5, 10), _ConstEdge(9, 10), _ConstEdge(10, 11), _ConstEdge(3, 11), _ConstEdge(9, 12)]),
  _Constellation('PISCES', 'THE FISH', 0.49,
      <_ConstStar>[_ConstStar(0.05, 0.45, 0.42), _ConstStar(-0.66, -0.42, 0.44), _ConstStar(-0.78, -0.15, 0.62), _ConstStar(-0.1, -0.68, 0.68), _ConstStar(-0.45, -0.72, 0.62), _ConstStar(0.28, 0.15, 0.68), _ConstStar(0.6, 0.25, 0.72), _ConstStar(0.78, 0.55, 0.68), _ConstStar(0.55, 0.82, 0.78), _ConstStar(0.15, 0.92, 0.68)],
      <_ConstEdge>[_ConstEdge(0, 1), _ConstEdge(1, 2), _ConstEdge(1, 3), _ConstEdge(3, 4), _ConstEdge(0, 5), _ConstEdge(5, 6), _ConstEdge(6, 7), _ConstEdge(7, 8), _ConstEdge(8, 9)]),
  _Constellation('ORION', 'THE HUNTER', 0.56,
      <_ConstStar>[_ConstStar(-0.42, -0.62, 0.14), _ConstStar(0.42, -0.58, 0.34), _ConstStar(-0.18, 0, 0.44), _ConstStar(0, 0.02, 0.34), _ConstStar(0.18, 0.04, 0.44), _ConstStar(-0.36, 0.68, 0.4), _ConstStar(0.42, 0.72, 0.1), _ConstStar(0.02, -0.3, 0.58), _ConstStar(-0.3, 0.3, 0.52), _ConstStar(0.02, -0.78, 0.66), _ConstStar(0.64, -0.2, 0.78), _ConstStar(-0.76, -0.06, 0.8)],
      <_ConstEdge>[_ConstEdge(0, 7), _ConstEdge(7, 1), _ConstEdge(0, 2), _ConstEdge(1, 4), _ConstEdge(2, 3), _ConstEdge(3, 4), _ConstEdge(2, 5), _ConstEdge(4, 6), _ConstEdge(5, 6), _ConstEdge(3, 8), _ConstEdge(2, 8), _ConstEdge(1, 7), _ConstEdge(7, 9), _ConstEdge(0, 11), _ConstEdge(1, 10)]),
  _Constellation('URSA MAJOR', 'THE GREAT BEAR', 0.57,
      <_ConstStar>[_ConstStar(-0.84, -0.42, 0.28), _ConstStar(-0.72, 0.1, 0.38), _ConstStar(-0.36, 0.2, 0.44), _ConstStar(-0.22, -0.18, 0.54), _ConstStar(0.12, -0.25, 0.28), _ConstStar(0.42, -0.2, 0.34), _ConstStar(0.8, -0.05, 0.34), _ConstStar(-0.96, 0.28, 0.74), _ConstStar(0.1, -0.62, 0.78), _ConstStar(0.08, -0.12, 0.84), _ConstStar(0.66, 0.42, 0.86), _ConstStar(-0.5, 0.6, 0.84), _ConstStar(0.36, -0.68, 0.72)],
      <_ConstEdge>[_ConstEdge(0, 1), _ConstEdge(1, 2), _ConstEdge(2, 3), _ConstEdge(3, 0), _ConstEdge(3, 4), _ConstEdge(4, 5), _ConstEdge(5, 6), _ConstEdge(1, 7), _ConstEdge(4, 8), _ConstEdge(5, 12), _ConstEdge(6, 10), _ConstEdge(1, 11), _ConstEdge(2, 11), _ConstEdge(4, 9)]),
  _Constellation('CASSIOPEIA', 'THE QUEEN', 0.78,
      <_ConstStar>[_ConstStar(-0.78, -0.38, 0.48), _ConstStar(-0.36, 0.1, 0.24), _ConstStar(0.02, -0.38, 0.3), _ConstStar(0.42, 0.18, 0.48), _ConstStar(0.82, -0.3, 0.54), _ConstStar(-0.1, 0.56, 0.82), _ConstStar(0.52, 0.68, 0.82), _ConstStar(0.24, -0.08, 0.86)],
      <_ConstEdge>[_ConstEdge(0, 1), _ConstEdge(1, 2), _ConstEdge(2, 3), _ConstEdge(3, 4), _ConstEdge(1, 5), _ConstEdge(3, 6), _ConstEdge(2, 7)]),
  _Constellation('CYGNUS', 'THE SWAN', 0.56,
      <_ConstStar>[_ConstStar(-0.2, -0.86, 0.14), _ConstStar(0.02, 0.02, 0.38), _ConstStar(0.68, -0.1, 0.44), _ConstStar(-0.62, -0.08, 0.54), _ConstStar(0.12, 0.88, 0.38), _ConstStar(-0.08, 0.52, 0.76), _ConstStar(0.56, 0.24, 0.72), _ConstStar(0.5, 0.5, 0.82), _ConstStar(-0.34, 0.74, 0.8)],
      <_ConstEdge>[_ConstEdge(0, 1), _ConstEdge(1, 4), _ConstEdge(3, 1), _ConstEdge(1, 2), _ConstEdge(2, 6), _ConstEdge(6, 7), _ConstEdge(7, 4), _ConstEdge(1, 5), _ConstEdge(5, 8), _ConstEdge(8, 4)]),
  _Constellation('LYRA', 'THE LYRE', 0.62,
      <_ConstStar>[_ConstStar(0, -0.78, 0.1), _ConstStar(-0.28, -0.28, 0.62), _ConstStar(-0.22, 0.02, 0.58), _ConstStar(-0.05, 0.35, 0.62), _ConstStar(-0.35, 0.65, 0.52), _ConstStar(0.25, 0.55, 0.46), _ConstStar(0.18, 0.18, 0.62), _ConstStar(0.22, -0.2, 0.58), _ConstStar(0.44, -0.44, 0.82), _ConstStar(0.38, 0.74, 0.86)],
      <_ConstEdge>[_ConstEdge(0, 1), _ConstEdge(1, 2), _ConstEdge(2, 3), _ConstEdge(2, 4), _ConstEdge(4, 3), _ConstEdge(3, 5), _ConstEdge(5, 6), _ConstEdge(6, 2), _ConstEdge(1, 7), _ConstEdge(7, 6), _ConstEdge(7, 8), _ConstEdge(5, 9)]),
];

class _WordInput {
  const _WordInput(this.word, this.chars);
  final LyricWord word;
  final List<String> chars;
}

class _WordFig {
  const _WordFig({
    required this.word,
    required this.center,
    required this.cell,
    required this.nodes,
    required this.edges,
    required this.width,
    required this.height,
  });

  final LyricWord word;
  final Offset center;
  final double cell;
  final List<_Node> nodes;
  final List<_Edge> edges;
  final double width;
  final double height;
}

class _LineFig {
  const _LineFig({
    required this.index,
    required this.start,
    required this.end,
    required this.words,
    required this.drift,
  });

  final int index;
  final double start;
  final double end;
  final List<_WordFig> words;
  final Offset drift;
}

class _Placement {
  const _Placement(this.wordIndex, this.row, this.startCol);
  final int wordIndex;
  final int row;
  final int startCol;
}

class _ConstellationPainter extends CustomPainter {
  _ConstellationPainter(this.args);

  final EffectStageArgs args;

  static const double _appearLead = 0.5;
  static const double _leave = 0.9;
  static const double _flare = 0.62;
  static final double _flareFloor = math.exp(-5.2 * _flare);
  static const double _cyclePeriod = 8.5;

  static const Color _ice = Color(0xFF9ED7FF);
  static const Color _white = Color(0xFFF4FAFF);

  @override
  void paint(Canvas canvas, Size size) {
    final t = args.time;
    final reduce = args.settings.reduceMotion;
    final preview = args.preview;
    final bg = args.albumBackground;
    final W = size.width;
    final H = size.height;

    final current = args.lineIndex.clamp(0, args.lyrics.lines.length - 1);

    // Lay out the lyric words first so the constellation's star-thread can end exactly
    // above the words of the current line.
    final lines = <_LineFig>[];
    if (current > 0) {
      final prev = _layoutLine(args.lyrics.lines[current - 1], current - 1, size);
      if (prev != null) lines.add(prev);
    }
    final cur = _layoutLine(args.lyrics.lines[current], current, size);
    if (cur != null) lines.add(cur);
    double? lyricTop;
    if (cur != null) {
      for (final wf in cur.words) {
        for (final node in wf.nodes) {
          final y = node.base.dy - 5.0 * math.max(math.min(W / 1512.0, H / 560.0), 0.18);
          if (lyricTop == null || y < lyricTop) lyricTop = y;
        }
      }
    }

    _paintBackdrop(canvas, size, bg, t, reduce, preview);
    _paintConstellationCycle(canvas, size, t, reduce, lyricTop: lyricTop);

    for (final line in lines) {
      _paintLine(canvas, size, line, current, t, reduce);
    }

    // Intro / quiet rest: three breathing stars joined by a faint dashed thread.
    final first = args.lyrics.lines.isNotEmpty ? args.lyrics.lines.first : null;
    if (first != null && t < first.start - _appearLead && current == 0) {
      _paintRest(canvas, size, t, first.start);
    }
    if (W <= 0 || H <= 0) return;
  }

  // MARK: Sky

  void _paintBackdrop(Canvas canvas, Size size, AlbumBackground? bg, double t, bool reduce, bool preview) {
    final W = size.width;
    final H = size.height;
    final shadow = bg != null ? _rgba(bg.shadow) : const Color(0xFF050718);
    final surface = bg != null ? _rgba(bg.surface) : const Color(0xFF17133F);
    final top = Color.lerp(surface, const Color(0xFF040611), 0.56)!;
    final bottom = Color.lerp(shadow, const Color(0xFF03040C), 0.48)!;
    final rect = Rect.fromLTWH(0, 0, W, H);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [top, bottom],
        ).createShader(rect),
    );

    final accent = _rgba(args.colors.highlight);
    final rose = Color.lerp(const Color(0xFFFF9AD1), accent, 0.25)!;
    final center = Offset(W * 0.5, H * 0.48);
    final coreR = math.min(W, H) * 0.56;
    canvas.drawCircle(
      center,
      coreR,
      Paint()
        ..shader = RadialGradient(
          colors: [rose.withValues(alpha: 0.10), _ice.withValues(alpha: 0.04), Colors.transparent],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: coreR)),
    );

    // Soft nebula clouds, deterministic per index.
    final clouds = preview || reduce ? 4 : 6;
    for (var i = 0; i < clouds; i++) {
      final cx = W * (0.08 + 0.84 * _hash(i, 5));
      final cy = H * (0.08 + 0.78 * _hash(i, 6));
      final radius = math.min(W, H) * (0.24 + 0.24 * _hash(i, 7));
      final c = Color.lerp(_ice, rose, _hash(i, 8))!
          .withValues(alpha: (0.07 + 0.07 * _hash(i, 9)) * (reduce ? 0.7 : 1.0));
      final c0 = Offset(cx + math.sin(t * 0.03 + i * 1.7) * W * 0.012, cy);
      canvas.drawCircle(
        c0,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [c, c.withValues(alpha: c.a * 0.35), Colors.transparent],
            stops: const [0.0, 0.48, 1.0],
          ).createShader(Rect.fromCircle(center: c0, radius: radius)),
      );
    }

    _paintMilkyWay(canvas, size, t, reduce, preview);
    if (!reduce && !preview) _paintAstrolabe(canvas, size, t);
    _paintStars(canvas, size, t, reduce, preview);
    if (!reduce) _paintMeteor(canvas, size, t, preview);
  }

  void _paintMilkyWay(Canvas canvas, Size size, double t, bool reduce, bool preview) {
    final W = size.width;
    final H = size.height;
    final drift = reduce ? 0.0 : math.sin(t * 0.05) * 4.0;
    final count = preview || reduce ? 120 : 260;
    final rose = Color.lerp(const Color(0xFFFF9AD1), _rgba(args.colors.highlight), 0.22)!;
    for (var i = 0; i < count; i++) {
      final u = _hash(i, 61);
      final scatter = (_hash(i, 62) + _hash(i, 63) - 1.0) * H * 0.16;
      final x = drift + W * (u * 1.1 - 0.05);
      final y = H * (0.66 - 0.36 * u) + scatter + math.sin(u * 6.4) * H * 0.045 + math.cos(t * 0.03 + u * 4) * 1.5;
      final brightness = math.pow(_hash(i, 64), 2.2).toDouble();
      final r = (0.35 + 1.45 * brightness) * (W / 412.0).clamp(0.55, 1.7);
      final col = Color.lerp(_ice, rose, _hash(i, 65))!.withValues(alpha: 0.12 + 0.30 * brightness);
      canvas.drawCircle(Offset(x, y), r, Paint()..color = col);
    }
  }

  void _paintStars(Canvas canvas, Size size, double t, bool reduce, bool preview) {
    final W = size.width;
    final H = size.height;
    final unit = math.max(W / 412.0, 0.55);
    final count = preview ? 72 : (reduce ? 78 : 156);
    final rose = Color.lerp(const Color(0xFFFF9AD1), _rgba(args.colors.highlight), 0.25)!;
    for (var i = 0; i < count; i++) {
      final depth = _hash(i, 21);
      final brightness = math.pow(_hash(i, 22), 1.7).toDouble();
      final r = (0.45 + 1.55 * brightness) * unit * (0.72 + depth * 0.62);
      final phase = _hash(i, 24) * math.pi * 2;
      final speed = 0.72 + _hash(i, 25) * 1.15;
      final dx = reduce ? 0.0 : math.sin(t * 0.045 + depth * 2.2) * (1.6 + 4.2 * depth) * unit;
      final dy = reduce ? 0.0 : math.cos(t * 0.038 + depth * 1.7) * (1.0 + 2.6 * depth) * unit;
      final x = _wrap(_hash(i, 23) * W + dx, W);
      final y = _wrap(_hash(i, 26) * H + dy, H);
      final tw = reduce ? 0.68 : 0.55 + 0.45 * math.pow(math.max(0.0, math.sin(t * speed + phase)), 2.3).toDouble();
      final tint = Color.lerp(_ice, rose, _hash(i, 27))!;
      final c = Color.lerp(_white, tint, 0.36)!.withValues(alpha: ((0.34 + 0.56 * (1 - depth)) * tw).clamp(0.0, 1.0));
      final pos = Offset(x, y);
      if (brightness > 0.55 || depth < 0.24) {
        final glowR = r * (3.2 + 2.0 * tw);
        canvas.drawCircle(
          pos,
          glowR,
          Paint()
            ..shader = RadialGradient(
              colors: [tint.withValues(alpha: 0.28 * tw), Colors.transparent],
            ).createShader(Rect.fromCircle(center: pos, radius: glowR)),
        );
      }
      canvas.drawCircle(pos, r * (0.82 + 0.30 * tw), Paint()..color = c);
      if (brightness > 0.70 && tw > 0.62) {
        final arm = r * (4.0 + 2.2 * tw);
        final p = Paint()
          ..color = tint.withValues(alpha: 0.30 * tw)
          ..strokeWidth = math.max(0.5, r * 0.36)
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset(x - arm, y), Offset(x + arm, y), p);
        canvas.drawLine(Offset(x, y - arm), Offset(x, y + arm), p);
      }
    }
  }

  void _paintAstrolabe(Canvas canvas, Size size, double t) {
    final W = size.width;
    final H = size.height;
    final center = Offset(W * 0.5, H * 0.48);
    final base = math.min(W, H);
    final r1 = base * 0.36;
    final r2 = base * 0.47;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-0.18 + 0.018 * math.sin(t * 0.07));
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.7, base * 0.0017)
      ..color = _ice.withValues(alpha: 0.11);
    canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: r1 * 2, height: r1 * 1.56), ring);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: r2 * 2, height: r2 * 1.88),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.6, base * 0.0014)
        ..color = const Color(0xFFFF9AD1).withValues(alpha: 0.08),
    );
    for (var k = 0; k < 12; k++) {
      final a = k * math.pi / 6;
      final inner = r1 * 0.99;
      final outer = r1 * (k % 3 == 0 ? 1.055 : 1.025);
      final p = Paint()
        ..color = _ice.withValues(alpha: k % 3 == 0 ? 0.24 : 0.12)
        ..strokeWidth = math.max(0.7, base * 0.0018)
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(math.cos(a) * inner, math.sin(a) * inner * 0.78),
        Offset(math.cos(a) * outer, math.sin(a) * outer * 0.78),
        p,
      );
    }
    canvas.restore();
  }

  void _paintMeteor(Canvas canvas, Size size, double t, bool preview) {
    final period = preview ? 11.0 : 8.4;
    const base = 2.6;
    final k = ((t - base) / period).floor();
    if (k < 0) return;
    final age = (t - base) - k * period;
    if (age < 0 || age >= 1.2) return;
    final a = (age / 1.2).clamp(0.0, 1.0);
    final W = size.width;
    final H = size.height;
    final sx = W * (0.16 + 0.75 * _hash(k, 31));
    final sy = H * (0.04 + 0.54 * _hash(k, 32));
    final dx = -W * (0.10 + 0.12 * _hash(k, 33));
    final dy = H * (0.09 + 0.11 * _hash(k, 34));
    final head = Offset(sx + dx * a, sy + dy * a);
    final tail = Offset(sx + dx * math.max(0.0, a - 0.34), sy + dy * math.max(0.0, a - 0.34));
    final fade = math.sin(math.pi * a);
    final paint = Paint()
      ..shader = LinearGradient(
        colors: [Colors.transparent, _ice.withValues(alpha: 0.72 * fade), _white.withValues(alpha: 0.95 * fade)],
      ).createShader(Rect.fromPoints(tail, head))
      ..strokeWidth = math.max(1.4, size.shortestSide * 0.0045)
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(tail, head, paint);
    final glowR = math.max(4.0, size.shortestSide * 0.024);
    canvas.drawCircle(
      head,
      glowR,
      Paint()
        ..shader = RadialGradient(
          colors: [_white.withValues(alpha: 0.86 * fade), _ice.withValues(alpha: 0.2 * fade), Colors.transparent],
        ).createShader(Rect.fromCircle(center: head, radius: glowR)),
    );
  }

  // MARK: Constellation figures

  void _paintLine(Canvas canvas, Size size, _LineFig fig, int currentLine, double t, bool reduce) {
    final appear = _smoothstep(fig.start - _appearLead, fig.start + 0.32, t);
    final gone = ((t - fig.end) / _leave).clamp(0.0, 1.0);
    if (appear <= 0 || gone >= 1) return;
    final fade = (1 - gone) * (1 - gone);
    final eased = _easeInOutCubic(gone);
    final dx = fig.drift.dx * eased;
    final dy = fig.drift.dy * eased;
    final accent = Color.lerp(_rgba(args.colors.highlight), _ice, 0.38)!;
    final textTint = _rgba(args.colors.text);

    for (var wi = 0; wi < fig.words.length; wi++) {
      final wf = fig.words[wi];
      final age = t - wf.word.start;
      final nextStart = wi + 1 < fig.words.length ? math.min(fig.words[wi + 1].word.start, fig.end) : fig.end;
      final ignite = _smoothstep(-0.18, 0.26, age);
      final scatter = 1 - _easeOutCubic(((age + 0.22) / 0.52).clamp(0.0, 1.0));
      final cur = _smoothstep(-0.06, 0.10, age) * (1 - _smoothstep(nextStart - 0.06, nextStart + 0.12, t));
      final flare = math.max(0.0, (math.exp(-math.max(age, 0.0) * 4.6) - _flareFloor) / (1 - _flareFloor));
      final cell = wf.cell;
      final wordAppear = appear * (0.30 + 0.70 * ignite);
      if (wordAppear <= 0.004) continue;

      // Pop: grow from small to a springy overshoot on ignition, then stay larger and
      // largest on the word currently being sung. Mirrors the Mac spring exactly.
      final spring = reduce ? 1.0 : _spring(age + 0.10, response: 0.40, damping: 0.56);
      final popScale = reduce
          ? (1.0 + 0.05 * cur)
          : math.min(1.34, math.max(0.42, 0.56 + 0.48 * spring) * (1 + 0.12 * cur + 0.10 * flare));
      final centerX = wf.center.dx + dx;
      final centerY = wf.center.dy + dy;

      Offset pointOf(int index) {
        final n = wf.nodes[index];
        final angle = n.seed * math.pi * 2 + wi * 0.71;
        final float = (0.55 + 0.8 * math.sin(t * 0.55 + n.seed * 12.0)) * scatter * cell * 2.4;
        final lx = n.base.dx + math.cos(angle) * float - wf.center.dx;
        final ly = n.base.dy + math.sin(angle) * float * 0.72 - wf.center.dy;
        return Offset(centerX + lx * popScale, centerY + ly * popScale);
      }

      // Faint chart lines that anticipate the whole word before it lights.
      if (wf.edges.length > 2 && ignite < 0.98) {
        final faint = Paint()
          ..color = accent.withValues(alpha: 0.10 * wordAppear * fade)
          ..strokeWidth = math.max(0.6, cell * 0.06)
          ..strokeCap = StrokeCap.round;
        for (final edge in wf.edges) {
          canvas.drawLine(pointOf(edge.a), pointOf(edge.b), faint);
        }
      }

      // Links grow from star to star once the word ignites.
      if (wf.edges.isNotEmpty) {
        final visible = <(_Edge, double)>[];
        for (final edge in wf.edges) {
          final q = ((t - (wf.word.start + 0.05 + edge.delay)) / 0.34).clamp(0.0, 1.0);
          if (q > 0) visible.add((edge, q));
        }
        if (visible.isNotEmpty) {
          final glow = Paint()
            ..color = accent.withValues(alpha: (0.32 * wordAppear * fade * (0.55 + 0.45 * cur)).clamp(0.0, 1.0))
            ..strokeWidth = math.max(1.2, cell * 0.30)
            ..strokeCap = StrokeCap.round
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(1.5, cell * 0.32));
          for (final item in visible) {
            final a = pointOf(item.$1.a);
            final b = pointOf(item.$1.b);
            final q = _easeOutCubic(item.$2);
            final tip = Offset(a.dx + (b.dx - a.dx) * q, a.dy + (b.dy - a.dy) * q);
            canvas.drawLine(a, tip, glow);
          }
          final core = Paint()
            ..color = Color.lerp(_ice, accent, (0.55 + 0.38 * cur).clamp(0.0, 1.0))!
                .withValues(alpha: ((0.72 + 0.24 * cur) * wordAppear * fade).clamp(0.0, 1.0))
            ..strokeWidth = math.max(0.75, cell * 0.105)
            ..strokeCap = StrokeCap.round;
          for (final item in visible) {
            final a = pointOf(item.$1.a);
            final b = pointOf(item.$1.b);
            final q = _easeOutCubic(item.$2);
            final tip = Offset(a.dx + (b.dx - a.dx) * q, a.dy + (b.dy - a.dy) * q);
            canvas.drawLine(a, tip, core);
            if (item.$2 < 1 && !reduce) {
              final rr = math.max(1.3, cell * 0.22 * math.sin(item.$2 * math.pi));
              canvas.drawCircle(
                tip,
                rr,
                Paint()..color = _white.withValues(alpha: 0.85 * math.sin(item.$2 * math.pi) * fade),
              );
            }
          }
        }
      }

      // Stars on every lit cell; junctions get larger glints and warm halos.
      for (var ni = 0; ni < wf.nodes.length; ni++) {
        final node = wf.nodes[ni];
        final c = pointOf(ni);
        final delay = ((node.base.dx - wf.center.dx) / math.max(wf.width, 1) + 0.5) * 0.16;
        final lit = _smoothstep(-0.14 + delay, 0.20 + delay, age);
        final twinkle = reduce ? 0.86 : 0.80 + 0.20 * math.sin(t * 1.9 + node.seed * 9.0 + wi);
        final baseR = (node.junction ? 0.19 : 0.115) * cell * popScale * (0.84 + 0.22 * (node.seed - 0.5) * 2);
        final r = baseR * (0.72 + 0.46 * lit) * (0.90 + 0.28 * cur) * twinkle;
        final tint = Color.lerp(Color.lerp(textTint, accent, (0.35 + 0.4 * cur).clamp(0.0, 1.0)), _white, 0.25)!;
        final alpha = (wordAppear * fade * (0.52 + 0.48 * lit)).clamp(0.0, 1.0);
        final glowR = r * (3.0 + 2.2 * lit + 1.4 * cur + 1.6 * flare);
        canvas.drawCircle(
          c,
          glowR,
          Paint()
            ..shader = RadialGradient(
              colors: [
                accent.withValues(alpha: (0.40 * alpha * (0.55 + 0.45 * cur)).clamp(0.0, 1.0)),
                _ice.withValues(alpha: (0.10 * alpha).clamp(0.0, 1.0)),
                Colors.transparent,
              ],
              stops: const [0.0, 0.48, 1.0],
            ).createShader(Rect.fromCircle(center: c, radius: glowR)),
        );
        canvas.drawCircle(c, r, Paint()..color = tint.withValues(alpha: alpha));
        if (node.junction || (cur > 0.25 && ni % 3 == 0)) {
          final arm = math.max(2.4, r * (2.6 + 2.8 * flare + 1.2 * cur));
          final glint = Paint()
            ..color = tint.withValues(alpha: (0.58 * alpha).clamp(0.0, 1.0))
            ..strokeWidth = math.max(0.65, cell * 0.055)
            ..strokeCap = StrokeCap.round;
          canvas.drawLine(Offset(c.dx - arm, c.dy), Offset(c.dx + arm, c.dy), glint);
          canvas.drawLine(Offset(c.dx, c.dy - arm), Offset(c.dx, c.dy + arm), glint);
        }
      }

      // Active word astrolabe orbit and nova arc.
      if (cur > 0.01 && !reduce) {
        final orbit = math.max(wf.width * 0.62, wf.height * 0.72) * popScale;
        canvas.save();
        canvas.translate(centerX, centerY);
        canvas.rotate(-0.24 + 0.07 * math.sin(t * 0.8 + wi));
        canvas.drawOval(
          Rect.fromCenter(center: Offset.zero, width: orbit * 2, height: orbit * 0.92),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.75, cell * 0.10)
            ..color = accent.withValues(alpha: (0.34 * cur * fade).clamp(0.0, 1.0)),
        );
        for (var k = 0; k < 2; k++) {
          final angle = t * (k == 0 ? 0.82 : -0.58) + (wi * 2 + k) * 2.1;
          final q = Offset(math.cos(angle) * orbit * 1.24, math.sin(angle) * orbit * 0.46);
          final dotR = math.max(1.4, cell * 0.24);
          canvas.drawCircle(
            q,
            dotR,
            Paint()..color = Color.lerp(_white, _ice, 0.35)!.withValues(alpha: (cur * fade * 0.94).clamp(0.0, 1.0)),
          );
        }
        canvas.restore();

        final novaR = math.max(wf.width, wf.height) * (0.42 + 0.30 * flare) * popScale;
        canvas.save();
        canvas.translate(centerX, centerY);
        canvas.rotate(0.22);
        final nova = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.1, cell * 0.16)
          ..color = accent.withValues(alpha: (0.62 * cur * fade).clamp(0.0, 1.0));
        canvas.drawArc(
          Rect.fromCenter(center: Offset.zero, width: novaR * 2, height: novaR * 1.08),
          t * 0.35,
          math.pi * 0.72,
          false,
          nova,
        );
        canvas.drawArc(
          Rect.fromCenter(center: Offset.zero, width: novaR * 2, height: novaR * 1.08),
          t * 0.35 + math.pi,
          math.pi * 0.52,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(1.0, cell * 0.12)
            ..color = _ice.withValues(alpha: (0.42 * cur * fade).clamp(0.0, 1.0)),
        );
        canvas.restore();
      }

      // Ignition sparks around the word on its first beat.
      if (!reduce && age >= 0 && age < _flare) {
        final a = (age / _flare).clamp(0.0, 1.0);
        final decay = (1 - a) * (1 - a) * fade;
        final reach = _easeOutCubic(a) * math.max(wf.width * 0.62, wf.height * 1.2) * popScale;
        for (var k = 0; k < 18; k++) {
          final phase = k * 2.399963 + wi * 1.3;
          final speed = 0.55 + 0.45 * math.sin(k * 1.7 + wi).abs();
          final rr = reach * speed;
          final p = Offset(
            centerX + math.cos(phase) * rr,
            centerY + math.sin(phase) * rr * 0.72,
          );
          final pr = (k % 4 == 0 ? 0.18 : 0.085) * cell;
          canvas.drawCircle(
            p,
            pr,
            Paint()..color = Color.lerp(_white, accent, 0.36)!.withValues(alpha: decay.clamp(0.0, 1.0)),
          );
        }
      }
    }
  }


  // MARK: Real constellations above the words

  void _paintConstellationCycle(Canvas canvas, Size size, double t, bool reduce, {double? lyricTop}) {
    final W = size.width;
    final H = size.height;
    final count = _catalog.length;
    if (count == 0 || W <= 0 || H <= 0) return;
    final unit = math.max(math.min(W / 1512.0, H / 560.0), 0.18);
    final raw = math.max(t, 0.0) / _cyclePeriod;
    final idx = ((raw.floor() % count) + count) % count;
    final local = (raw - raw.floorToDouble()) * _cyclePeriod;
    final prevIdx = ((idx - 1) % count + count) % count;
    final cross = reduce ? 1.0 : _smoothstep(0.0, 1.05, local);
    final energy = reduce ? 0.0 : 0.55 + 0.45 * math.sin(t * 2.2);
    final center = Offset(W * 0.5, H * 0.29);
    final radius = math.min(W * 0.36, H * 0.28);
    final baseRot = -0.16 + 0.025 * math.sin(t * 0.06);

    if (cross < 0.999) {
      _paintRealConstellation(canvas, _catalog[prevIdx], prevIdx, center, radius,
          baseRot - 0.04 - cross * 0.03, (1 - cross) * 0.82, 1.0, t, energy, reduce, unit);
    }
    final edgeDraw = _smoothstep(0.12, 2.3, local);
    _paintRealConstellation(canvas, _catalog[idx], idx, center, radius,
        baseRot + (1 - cross) * 0.04, cross, edgeDraw, t, energy, reduce, unit);
    if (cross <= 0.01) return;
    final c = _catalog[idx];
    if (c.stars.length <= 1) return;

    // Terminal star: lowest star of the current figure. A bright star-thread runs from that
    // end of the constellation down to the lyric words below.
    final cr = math.cos(baseRot), sr = math.sin(baseRot);
    const squash = 0.60;
    var terminal = center;
    var bestY = -double.infinity;
    for (final star in c.stars) {
      final x = star.x * radius;
      final y = star.y * radius * squash;
      final pt = Offset(center.dx + x * cr - y * sr, center.dy + x * sr + y * cr);
      if (pt.dy > bestY) {
        bestY = pt.dy;
        terminal = pt;
      }
    }
    final lyricY = H * 0.72;
    final topY = lyricTop ?? (lyricY - 54.0 * unit);
    final targetY = math.max(terminal.dy + 24.0 * unit, math.min(topY - 8.0 * unit, H - 12.0 * unit));
    final target = Offset(W * 0.5, targetY);
    final accent = Color.lerp(_rgba(args.colors.highlight), _ice, 0.40)!;
    final mid = Offset(
      (terminal.dx + target.dx) * 0.5 + 12 * unit * math.sin(t * 0.7),
      (terminal.dy + target.dy) * 0.5,
    );
    final thread = Path()
      ..moveTo(terminal.dx, terminal.dy)
      ..quadraticBezierTo(mid.dx, mid.dy, target.dx, target.dy);
    canvas.drawPath(
      thread,
      Paint()
        ..color = accent.withValues(alpha: (_clamp(0.32 * cross)).clamp(0.0, 1.0))
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.8, 3.4 * unit)
        ..strokeCap = StrokeCap.round
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(2.0, 4.0 * unit)),
    );
    canvas.drawPath(
      thread,
      Paint()
        ..shader = LinearGradient(colors: [
          _white.withValues(alpha: _clamp(0.78 * cross)),
          accent.withValues(alpha: _clamp(0.60 * cross)),
        ]).createShader(Rect.fromPoints(terminal, target))
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.9, 1.35 * unit)
        ..strokeCap = StrokeCap.round,
    );
    if (!reduce) {
      final bead = ((t * 0.24) % 1.0);
      final inv = 1 - bead;
      final bx = inv * inv * terminal.dx + 2 * inv * bead * mid.dx + bead * bead * target.dx;
      final by = inv * inv * terminal.dy + 2 * inv * bead * mid.dy + bead * bead * target.dy;
      final bp = Offset(bx, by);
      final br = math.max(2.0, 3.0 * unit);
      canvas.drawCircle(
        bp,
        br * 2.4,
        Paint()
          ..shader = RadialGradient(colors: [
            _white.withValues(alpha: _clamp(0.95 * cross)),
            accent.withValues(alpha: _clamp(0.35 * cross)),
            Colors.transparent,
          ]).createShader(Rect.fromCircle(center: bp, radius: br * 2.4)),
      );
    }
    final tipR = math.max(1.8, 2.6 * unit);
    canvas.drawCircle(target, tipR, Paint()..color = _white.withValues(alpha: _clamp(0.85 * cross)));

    // Atlas label: real constellation name and meaning.
    final labelAlpha = _clamp(0.86 * cross);
    final accentText = Color.lerp(_rgba(args.colors.highlight), _ice, 0.48)!;
    final labelY = math.max(16.0 * unit, 12.0) + 6.0 * unit;
    final namePainter = TextPainter(
      text: TextSpan(
        text: '${c.name}  ·  ${c.subtitle}',
        style: TextStyle(
          color: Color.fromARGB((labelAlpha * 255).round(), 230, 242, 255),
          fontSize: math.max(9.5, 12.4 * unit),
          fontWeight: FontWeight.w600,
          letterSpacing: 2.0 * unit,
          fontFamily: 'monospace',
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    namePainter.paint(canvas, Offset(W * 0.5 - namePainter.width / 2, labelY));
    namePainter.dispose();
    final subPainter = TextPainter(
      text: TextSpan(
        text: '${(idx + 1).toString().padLeft(2, '0')} / ${count.toString().padLeft(2, '0')}',
        style: TextStyle(
          color: accentText.withValues(alpha: labelAlpha * 0.76),
          fontSize: math.max(7.0, 8.6 * unit),
          fontWeight: FontWeight.w500,
          letterSpacing: 1.5 * unit,
          fontFamily: 'monospace',
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    subPainter.paint(canvas, Offset(W * 0.5 - subPainter.width / 2, labelY + 14.0 * unit));
    subPainter.dispose();
  }

  void _paintRealConstellation(Canvas canvas, _Constellation c, int index, Offset center,
      double radius, double rotation, double alpha, double edgeProgress, double t, double energy,
      bool reduce, double unit) {
    if (alpha <= 0.004 || c.stars.length <= 1) return;
    final cr = math.cos(rotation), sr = math.sin(rotation);
    const squash = 0.60;
    final accentBase = Color.lerp(
      HSVColor.fromAHSV(1, (c.hue * 360.0).clamp(0.0, 360.0), 0.52, 1).toColor(),
      _rgba(args.colors.highlight),
      0.34,
    )!;

    // Faint field stars around the stick figure give the chart depth.
    final fieldCount = reduce ? 10 : 20;
    for (var i = 0; i < fieldCount; i++) {
      final a = _hash(i * 3 + 17, 617 + index);
      final b = _hash(i * 3 + 18, 619 + index);
      final d = _hash(i * 3 + 19, 623 + index);
      final ang = a * math.pi * 2;
      final dist = (0.28 + 0.95 * math.sqrt(b)) * radius;
      final fx = center.dx + math.cos(ang) * dist;
      final fy = center.dy + math.sin(ang) * dist * squash * 0.88;
      final r = (0.36 + 1.0 * d * d) * math.max(unit, 0.55);
      final pt = Offset(fx, fy);
      if (d > 0.66) {
        canvas.drawCircle(pt, r, Paint()..color = accentBase.withValues(alpha: _clamp(0.28 * alpha)));
      } else {
        canvas.drawCircle(pt, r, Paint()..color = _ice.withValues(alpha: _clamp(0.16 * alpha)));
      }
    }

    final points = <Offset>[];
    for (final s in c.stars) {
      final x = s.x * radius;
      final y = s.y * radius * squash;
      points.add(Offset(center.dx + x * cr - y * sr, center.dy + x * sr + y * cr));
    }

    // Star links trace in progressively with an additive glow.
    final visible = <(Offset, Offset, double)>[];
    final edgeCount = math.max(c.edges.length, 1);
    for (var ei = 0; ei < c.edges.length; ei++) {
      final e = c.edges[ei];
      if (e.a >= points.length || e.b >= points.length) continue;
      final delay = 0.12 + ei / edgeCount * 1.30;
      final q = _clamp((edgeProgress * 2.4 - delay) / 0.72);
      if (q <= 0.01) continue;
      final eased = _easeOutCubic(q);
      final a = points[e.a];
      final b = points[e.b];
      final tip = Offset(a.dx + (b.dx - a.dx) * eased, a.dy + (b.dy - a.dy) * eased);
      visible.add((a, tip, eased));
    }
    if (visible.isNotEmpty) {
      final glow = Paint()
        ..color = accentBase.withValues(alpha: _clamp(0.28 * alpha * (1 + 0.24 * energy)))
        ..strokeWidth = math.max(2.0, 3.4 * unit)
        ..strokeCap = StrokeCap.round
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(1.8, 3.4 * unit));
      for (final v in visible) {
        canvas.drawLine(v.$1, v.$2, glow);
      }
      final core = Paint()
        ..strokeWidth = math.max(0.75, 1.15 * unit)
        ..strokeCap = StrokeCap.round;
      for (final v in visible) {
        final q = v.$3;
        core.shader = LinearGradient(colors: [
          _ice.withValues(alpha: _clamp(0.68 * alpha)),
          accentBase.withValues(alpha: _clamp((0.94 + 0.08 * energy) * alpha * q)),
        ]).createShader(Rect.fromPoints(v.$1, v.$2));
        canvas.drawLine(v.$1, v.$2, core);
        if (q < 0.999 && !reduce) {
          final r = math.max(1.4, 2.2 * unit) * math.sin(q * math.pi);
          canvas.drawCircle(v.$2, r, Paint()..color = _white.withValues(alpha: _clamp(0.88 * alpha)));
        }
      }
    }

    // Stars: magnitude drives size, halo and cross flare; lyric energy makes them sparkle.
    for (var si = 0; si < c.stars.length; si++) {
      final star = c.stars[si];
      final pt = points[si];
      final bright = math.pow(1 - star.mag.clamp(0.0, 1.0), 1.55).toDouble();
      final seed = si * 1.618 + index * 2.37;
      final tw = reduce ? 0.86 : 0.78 + 0.22 * math.sin(t * (1.2 + 0.9 * bright) + seed * 5.1);
      final lit = _smoothstep(0.12 + si / math.max(c.stars.length, 1) * 0.75, 1.2, edgeProgress * 2.4);
      final appear = 0.28 + 0.72 * lit;
      final r = (1.0 + 3.9 * bright) *
          math.max(unit, 0.68) *
          (0.78 + 0.30 * tw) *
          (0.80 + 0.22 * appear);
      final tint = Color.lerp(_ice, accentBase, 0.34)!;
      final a = _clamp(alpha * appear * (0.72 + 0.28 * bright) * (1 + 0.14 * energy));
      final haloR = r * (4.2 + 3.2 * bright + 1.6 * energy);
      canvas.drawCircle(
        pt,
        haloR,
        Paint()
          ..shader = RadialGradient(
            colors: [
              tint.withValues(alpha: _clamp(0.34 * a)),
              accentBase.withValues(alpha: _clamp(0.12 * a)),
              Colors.transparent,
            ],
            stops: const [0.0, 0.5, 1.0],
          ).createShader(Rect.fromCircle(center: pt, radius: haloR)),
      );
      canvas.drawCircle(
        pt,
        r,
        Paint()
          ..color = Color.lerp(_white, tint, 0.20 + 0.15 * (1 - bright))!
              .withValues(alpha: _clamp(a * 1.15)),
      );
      if (bright > 0.42) {
        final arm = r * (3.0 + 4.2 * bright + 1.4 * energy * (0.4 + 0.6 * tw));
        final cross = Paint()
          ..color = Color.lerp(_white, tint, 0.25)!.withValues(alpha: _clamp(0.58 * a))
          ..strokeWidth = math.max(0.7, 0.85 * unit)
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset(pt.dx - arm, pt.dy), Offset(pt.dx + arm, pt.dy), cross);
        final vert = Paint()
          ..color = Color.lerp(_white, tint, 0.30)!.withValues(alpha: _clamp(0.48 * a))
          ..strokeWidth = math.max(0.65, 0.72 * unit)
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset(pt.dx, pt.dy - arm * 0.82), Offset(pt.dx, pt.dy + arm * 0.82), vert);
      }
    }
  }

  void _paintRest(Canvas canvas, Size size, double t, double until) {
    final fade = _smoothstep(until - 1.6, until - 0.9, t) * (1 - _smoothstep(until - 0.45, until - 0.1, t));
    if (fade <= 0) return;
    final center = Offset(size.width / 2, size.height / 2);
    final gap = math.min(size.width, size.height) * 0.075;
    final points = <Offset>[];
    final accent = _rgba(args.colors.highlight);
    final text = _rgba(args.colors.text);
    for (var k = 0; k < 3; k++) {
      final phase = args.settings.reduceMotion ? 0.62 : 0.5 + 0.5 * math.sin((t * 1.3 - k * 0.3) * math.pi * 2);
      final c = Offset(center.dx + (k - 1) * gap, center.dy + (k == 1 ? -gap * 0.34 : 0));
      points.add(c);
      final r = (2.2 + 2.2 * phase) * (size.width / 412).clamp(0.6, 1.8);
      canvas.drawCircle(
        c,
        r * 3.2,
        Paint()
          ..shader = RadialGradient(
            colors: [accent.withValues(alpha: 0.34 * phase * fade), Colors.transparent],
          ).createShader(Rect.fromCircle(center: c, radius: r * 3.2)),
      );
      canvas.drawCircle(c, r * 0.62, Paint()..color = text.withValues(alpha: (0.42 + 0.58 * phase) * fade));
    }
    final thread = Paint()
      ..color = accent.withValues(alpha: 0.20 * fade)
      ..strokeWidth = math.max(0.7, size.width * 0.0016)
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(points[0], points[1], thread);
    canvas.drawLine(points[1], points[2], thread);
  }

  // MARK: Layout

  _LineFig? _layoutLine(LyricLine line, int lineIndex, Size size) {
    final words = _timedWords(line);
    if (words.isEmpty) return null;
    final W = size.width;
    final H = size.height;
    final maxW = W * 0.86;
    final maxH = H * 0.40;
    final widths = words.map((w) => w.chars.isEmpty ? 0 : w.chars.length * 6 - 1).toList();
    final longest = math.max(1, widths.fold<int>(1, math.max));
    final scale = args.preview ? 1.0 : args.settings.textScale.clamp(0.75, 1.6);
    final baseCell = math.min(W / 32.0, H / 21.0) * scale;
    var cell = math.max(2.0, math.min(baseCell, maxW / longest));

    var placements = <_Placement>[];
    var rowWidths = <int>[];
    var rowCount = 1;
    while (cell >= 2.0) {
      placements = <_Placement>[];
      rowWidths = <int>[];
      final maxCols = math.max(1, (maxW / cell).floor());
      var row = 0;
      var col = 0;
      var widest = 0;
      for (var i = 0; i < widths.length; i++) {
        final wCols = widths[i];
        if (col > 0 && col + 2 + wCols > maxCols) {
          rowWidths.add(widest);
          row++;
          col = 0;
          widest = 0;
        }
        if (col > 0) col += 2;
        placements.add(_Placement(i, row, col));
        col += wCols;
        widest = math.max(widest, col);
      }
      rowWidths.add(widest);
      rowCount = row + 1;
      final totalH = rowCount * 8.0 * cell - cell;
      final totalW = (rowWidths.isNotEmpty ? rowWidths.reduce(math.max) : 1) * cell;
      if (rowCount <= 3 && totalH <= maxH && totalW <= maxW + 0.5) break;
      cell *= 0.92;
    }

    final rowHeight = 8.0 * cell;
    final blockH = rowCount * rowHeight - cell;
    final topLimit = 18.0 + blockH / 2;
    // Words sit at the lower tip/end of the real constellation hanging above them.
    final centerY = math.min(math.max(H * 0.72, topLimit), math.max(topLimit, H - 18 - blockH / 2));
    final figures = <_WordFig>[];

    for (final p in placements) {
      final input = words[p.wordIndex];
      if (input.chars.isEmpty) continue;
      final colWidth = widths[p.wordIndex];
      final rowWidth = rowWidths[math.min(p.row, rowWidths.length - 1)];
      final rowLeft = W / 2 - rowWidth * cell / 2;
      final originX = rowLeft + p.startCol * cell;
      final originY = centerY + (p.row - (rowCount - 1) / 2) * rowHeight - 3.5 * cell;

      final cells = <int, Offset>{};
      final cellRC = <int, (int, int)>{};
      var globalCol = 0;
      for (final ch in input.chars) {
        if (ch != ' ') {
          final bitmap = _glyph(ch);
          for (var r = 0; r < 7; r++) {
            final bits = bitmap[r];
            for (var c = 0; c < 5; c++) {
              if ((bits & (1 << (4 - c))) != 0) {
                final key = r * 1000 + globalCol + c;
                cells[key] = Offset(originX + (globalCol + c) * cell, originY + r * cell);
                cellRC[key] = (r, globalCol + c);
              }
            }
          }
        }
        globalCol += 6;
      }
      final keys = cells.keys.toList()..sort();
      final indexOf = <int, int>{for (var i = 0; i < keys.length; i++) keys[i]: i};
      final edges = <_Edge>[];
      final edgeKeys = <int>{};
      final degrees = List<int>.filled(keys.length, 0);
      const dirs = [(1, 0), (0, 1), (1, 1), (1, -1)];
      for (final key in keys) {
        final aIndex = indexOf[key];
        final rc = cellRC[key];
        if (aIndex == null || rc == null) continue;
        for (final d in dirs) {
          final nKey = (rc.$1 + d.$2) * 1000 + rc.$2 + d.$1;
          final bIndex = indexOf[nKey];
          if (bIndex == null) continue;
          final lo = math.min(aIndex, bIndex);
          final hi = math.max(aIndex, bIndex);
          final edgeKey = lo * 10000 + hi;
          if (!edgeKeys.add(edgeKey)) continue;
          final delay = (rc.$2 + d.$1) / math.max(colWidth, 1) * 0.24;
          edges.add(_Edge(aIndex, bIndex, delay));
          degrees[aIndex]++;
          degrees[bIndex]++;
        }
      }
      final nodes = <_Node>[];
      for (var i = 0; i < keys.length; i++) {
        final key = keys[i];
        final base = cells[key]!;
        final seed = ((key * 73 + p.wordIndex * 17 + p.row * 31) % 997) / 997.0;
        nodes.add(_Node(base: base, seed: seed, degree: degrees[i]));
      }
      final wordWidth = colWidth * cell;
      final center = Offset(originX + (wordWidth - cell) / 2, originY + 3 * cell);
      figures.add(_WordFig(
        word: input.word,
        center: center,
        cell: cell,
        nodes: nodes,
        edges: edges,
        width: wordWidth,
        height: 7 * cell,
      ));
    }

    final drift = Offset(
      (_hash(lineIndex, 101) - 0.5) * 48 * (W / 412).clamp(0.55, 1.6),
      (lineIndex.isEven ? -1 : 1) * 34 * (H / 760).clamp(0.55, 1.6),
    );
    final lastEnd = words.last.word.end;
    var end = math.max(line.end, lastEnd + 0.34);
    if (lineIndex == args.lyrics.lines.length - 1 && line.end > lastEnd) {
      end = math.max(words.last.word.start + 0.3, math.min(end, line.end));
    }
    return _LineFig(index: lineIndex, start: line.start, end: end, words: figures, drift: drift);
  }

  List<_WordInput> _timedWords(LyricLine line) {
    if (line.words.isNotEmpty) {
      return line.words
          .map((w) => _WordInput(w, w.display.toUpperCase().split('')))
          .where((w) => w.chars.isNotEmpty)
          .toList();
    }
    final text = line.text.trim();
    if (text.isEmpty) return const [];
    final parts = text.split(RegExp(r'\s+'));
    final span = math.max(line.end - line.start, 0.4);
    final step = span / math.max(parts.length, 1);
    final out = <_WordInput>[];
    for (var i = 0; i < parts.length; i++) {
      if (parts[i].isEmpty) continue;
      final word = LyricWord(
        text: parts[i],
        start: line.start + step * i,
        end: line.start + step * (i + 1),
      );
      out.add(_WordInput(word, word.display.toUpperCase().split('')));
    }
    return out;
  }

  static const Map<String, List<int>> _glyphs = {
    'A': [14, 17, 17, 31, 17, 17, 17],
    'B': [30, 17, 17, 30, 17, 17, 30],
    'C': [14, 17, 16, 16, 16, 17, 14],
    'D': [30, 17, 17, 17, 17, 17, 30],
    'E': [31, 16, 16, 30, 16, 16, 31],
    'F': [31, 16, 16, 30, 16, 16, 16],
    'G': [14, 17, 16, 23, 17, 17, 15],
    'H': [17, 17, 17, 31, 17, 17, 17],
    'I': [31, 4, 4, 4, 4, 4, 31],
    'J': [7, 2, 2, 2, 18, 18, 12],
    'K': [17, 18, 20, 24, 20, 18, 17],
    'L': [16, 16, 16, 16, 16, 16, 31],
    'M': [17, 27, 21, 21, 17, 17, 17],
    'N': [17, 25, 21, 19, 17, 17, 17],
    'O': [14, 17, 17, 17, 17, 17, 14],
    'P': [30, 17, 17, 30, 16, 16, 16],
    'Q': [14, 17, 17, 17, 21, 18, 13],
    'R': [30, 17, 17, 30, 20, 18, 17],
    'S': [15, 16, 16, 14, 1, 1, 30],
    'T': [31, 4, 4, 4, 4, 4, 4],
    'U': [17, 17, 17, 17, 17, 17, 14],
    'V': [17, 17, 17, 17, 17, 10, 4],
    'W': [17, 17, 17, 21, 21, 27, 17],
    'X': [17, 17, 10, 4, 10, 17, 17],
    'Y': [17, 17, 10, 4, 4, 4, 4],
    'Z': [31, 1, 2, 4, 8, 16, 31],
    '0': [14, 17, 19, 21, 25, 17, 14],
    '1': [4, 12, 4, 4, 4, 4, 14],
    '2': [14, 17, 1, 2, 4, 8, 31],
    '3': [30, 1, 1, 14, 1, 1, 30],
    '4': [2, 6, 10, 18, 31, 2, 2],
    '5': [31, 16, 30, 1, 1, 17, 14],
    '6': [6, 8, 16, 30, 17, 17, 14],
    '7': [31, 1, 2, 4, 8, 8, 8],
    '8': [14, 17, 17, 14, 17, 17, 14],
    '9': [14, 17, 17, 15, 1, 2, 12],
    "'": [4, 4, 8, 0, 0, 0, 0],
    '’': [4, 4, 8, 0, 0, 0, 0],
    '-': [0, 0, 0, 31, 0, 0, 0],
    '–': [0, 0, 0, 31, 0, 0, 0],
    '—': [0, 0, 0, 31, 0, 0, 0],
    '.': [0, 0, 0, 0, 0, 6, 6],
    '·': [0, 0, 0, 0, 0, 6, 6],
    ',': [0, 0, 0, 0, 6, 6, 12],
    '!': [4, 4, 4, 4, 4, 0, 4],
    '?': [14, 17, 1, 2, 4, 0, 4],
    ':': [0, 6, 6, 0, 6, 6, 0],
    ';': [0, 6, 6, 0, 6, 6, 12],
    '&': [12, 18, 20, 8, 21, 18, 13],
    '+': [0, 4, 4, 31, 4, 4, 0],
    '/': [1, 2, 2, 4, 8, 8, 16],
    '(': [2, 4, 8, 8, 8, 4, 2],
    '[': [2, 4, 8, 8, 8, 4, 2],
    '{': [2, 4, 8, 8, 8, 4, 2],
    ')': [8, 4, 2, 2, 2, 4, 8],
    ']': [8, 4, 2, 2, 2, 4, 8],
    '}': [8, 4, 2, 2, 2, 4, 8],
  };

  static List<int> _glyph(String ch) =>
      _glyphs[ch] ?? const [31, 17, 17, 17, 17, 17, 31];

  // MARK: Utilities

  @override
  bool shouldRepaint(covariant _ConstellationPainter oldDelegate) {
    return oldDelegate.args.time != args.time ||
        oldDelegate.args.lineIndex != args.lineIndex ||
        oldDelegate.args.canvas != args.canvas ||
        oldDelegate.args.preview != args.preview;
  }

  static Color _rgba(RGBA c, [double alpha = 1]) {
    final a = (c.a * alpha).clamp(0.0, 1.0);
    return Color.fromARGB(
      (a * 255).round(),
      (c.r.clamp(0.0, 1.0) * 255).round(),
      (c.g.clamp(0.0, 1.0) * 255).round(),
      (c.b.clamp(0.0, 1.0) * 255).round(),
    );
  }

  static double _wrap(double value, double limit) {
    if (limit <= 0) return 0;
    final v = value.remainder(limit);
    return v < 0 ? v + limit : v;
  }

  static double _clamp(double x) => x < 0 ? 0 : (x > 1 ? 1 : x);

  static double _smoothstep(double e0, double e1, double x) {
    if (e1 == e0) return x < e0 ? 0 : 1;
    final t = _clamp((x - e0) / (e1 - e0));
    return t * t * (3 - 2 * t);
  }

  static double _spring(double age, {double response = 0.42, double damping = 0.72}) {
    if (age <= 0) return 0;
    final w0 = 2 * math.pi / response;
    final wd = w0 * math.sqrt(math.max(1 - damping * damping, 1e-6));
    return 1 - math.exp(-damping * w0 * age) * (math.cos(wd * age) + damping * w0 / wd * math.sin(wd * age));
  }

  static double _easeOutCubic(double t) {
    final u = 1 - _clamp(t);
    return 1 - u * u * u;
  }

  static double _easeInOutCubic(double t) {
    final x = _clamp(t);
    return x < 0.5 ? 4 * x * x * x : 1 - math.pow(-2 * x + 2, 3) / 2;
  }

  static double _hash(int i, [int salt = 0]) {
    var x = ((i + 1) * 0x9E3779B1 + salt * 0x85EBCA77) & 0xFFFFFFFF;
    x ^= x >> 16;
    x = (x * 0x7FEB352D) & 0xFFFFFFFF;
    x ^= x >> 15;
    x = (x * 0x846CA68B) & 0xFFFFFFFF;
    x ^= x >> 16;
    return (x & 0xFFFFFF) / 0xFFFFFF;
  }
}
