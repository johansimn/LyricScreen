import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/album_colors.dart';
import '../../core/models.dart';
import 'effect_stage.dart';

/// Mobile Constellation renderer. Mirrors the macOS scene: a layered night sky, shooting stars,
/// astrolabe rings, and words built from connected 5×7 constellation letterforms. Stars drift as
/// loose clusters before each word ignites, snap into letter shapes on the sung beat, flare with
/// a nova pulse and drift away with the finished line.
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

    _paintBackdrop(canvas, size, bg, t, reduce, preview);
    final current = args.lineIndex.clamp(0, args.lyrics.lines.length - 1);

    final lines = <_LineFig>[];
    if (current > 0) {
      final prev = _layoutLine(args.lyrics.lines[current - 1], current - 1, size);
      if (prev != null) lines.add(prev);
    }
    final cur = _layoutLine(args.lyrics.lines[current], current, size);
    if (cur != null) lines.add(cur);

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

      Offset pointOf(int index) {
        final n = wf.nodes[index];
        final angle = n.seed * math.pi * 2 + wi * 0.71;
        final float = (0.55 + 0.8 * math.sin(t * 0.55 + n.seed * 12.0)) * scatter * cell * 2.4;
        return Offset(
          n.base.dx + dx + math.cos(angle) * float,
          n.base.dy + dy + math.sin(angle) * float * 0.72,
        );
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
        final baseR = (node.junction ? 0.19 : 0.115) * cell * (0.84 + 0.22 * (node.seed - 0.5) * 2);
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
        final orbit = math.max(wf.width * 0.62, wf.height * 0.72);
        canvas.save();
        canvas.translate(wf.center.dx + dx, wf.center.dy + dy);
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

        final novaR = math.max(wf.width, wf.height) * (0.42 + 0.30 * flare);
        canvas.save();
        canvas.translate(wf.center.dx + dx, wf.center.dy + dy);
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
        final reach = _easeOutCubic(a) * math.max(wf.width * 0.62, wf.height * 1.2);
        for (var k = 0; k < 18; k++) {
          final phase = k * 2.399963 + wi * 1.3;
          final speed = 0.55 + 0.45 * math.sin(k * 1.7 + wi).abs();
          final rr = reach * speed;
          final p = Offset(
            wf.center.dx + dx + math.cos(phase) * rr,
            wf.center.dy + dy + math.sin(phase) * rr * 0.72,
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
    final maxH = H * 0.56;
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
    final centerY = math.min(math.max(H * 0.48, topLimit), math.max(topLimit, H - 18 - blockH / 2));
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
