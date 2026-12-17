import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/album_colors.dart';
import '../../core/models.dart';
import '../color_utils.dart';
import 'effect_stage.dart';

/// Dot Matrix: a physical split-flap departures board set at Tokyo Narita (NRT).
///
/// A black anodised chassis holds a smoked-glass window. Every cell is a real card
/// face with a hinge seam and pins. Words are set in a 5x7 pixel face; each letter's
/// cards flip over with a damped overshoot in step with the voice, then settle into
/// a warm overdriven glow with bloom, glass reflections and a faint mechanical jitter.
/// The header and rotating flight strip use a compact 3x5 pixel face showing Tokyo
/// Narita, the local clock and real airlines, destinations, times, gates and statuses.
class MatrixStage extends StatefulWidget {
  const MatrixStage({super.key, required this.args});

  final EffectStageArgs args;

  @override
  State<MatrixStage> createState() => _MatrixStageState();
}

class _MatrixStageState extends State<MatrixStage> {
  _MatrixBoard? _board;

  @override
  Widget build(BuildContext context) {
    final args = widget.args;
    final existing = _board;
    if (existing == null ||
        !identical(existing.lyrics, args.lyrics) ||
        existing.canvas != args.canvas ||
        existing.textScale != args.settings.textScale ||
        existing.preview != args.preview ||
        existing.reduceMotion != args.settings.reduceMotion) {
      _board = _MatrixBoard.build(
        lyrics: args.lyrics,
        canvas: args.canvas,
        textScale: args.settings.textScale,
        preview: args.preview,
        reduceMotion: args.settings.reduceMotion,
      );
    }
    final board = _board!;
    return SizedBox(
      width: args.canvas.width,
      height: args.canvas.height,
      child: RepaintBoundary(
        child: CustomPaint(painter: _MatrixPainter(args, board)),
      ),
    );
  }
}

class _MatrixPainter extends CustomPainter {
  _MatrixPainter(this.args, this.board);

  final EffectStageArgs args;
  final _MatrixBoard board;

  @override
  void paint(Canvas canvas, Size size) {
    final t = args.time;
    final pal = _MatrixPalette(args.colors, args.albumBackground);
    final rich = !args.preview && !args.settings.reduceMotion;

    canvas.save();
    // The board itself is the world; anything outside the chassis is clipped softly by the
    // parent stage backdrop, not by this painter.
    _drawChassis(canvas, pal, rich);
    _drawFlapGrid(canvas, pal, rich);
    _drawDepartures(canvas, pal, t);

    final claims = board.claims(t);
    final flipDuration = args.settings.reduceMotion ? 0.10 : 0.18;
    final lit = Path();
    final hot = Path();
    final flips = <_FlipCell>[];
    final detail = rich ? 1.0 : 0.65;

    for (var row = 0; row < board.rows; row++) {
      for (var col = 0; col < board.cols; col++) {
        final claim = claims[row * board.cols + col];
        if (claim == null) continue;
        final now = t >= claim.on && t < claim.off;
        final before = (t - flipDuration) >= claim.on && (t - flipDuration) < claim.off;
        final change = now ? claim.on : claim.off;
        final age = t - change;
        final flipping = age >= 0 && age < flipDuration && now != before;
        if (!now && !flipping) continue;
        final rect = board.flapRect(col, row);
        if (flipping) {
          final progress = _clamp01(age / flipDuration);
          final angle = math.pi * _easeOutBack(progress);
          final jitter = (_hash3(col, row, (t * 60).floor()) - 0.5) * board.pitch * 0.035;
          flips.add(_FlipCell(
            rect: rect,
            angle: angle,
            oldLit: before,
            newLit: now,
            jitter: jitter,
          ));
        } else if (now) {
          lit.addRRect(RRect.fromRectAndRadius(
            rect,
            Radius.circular(board.pitch * 0.13),
          ));
          final inset = board.pitch * 0.20;
          hot.addRRect(RRect.fromRectAndRadius(
            rect.deflate(inset).translate(0, -inset * 0.15),
            Radius.circular(board.pitch * 0.085),
          ));
        }
      }
    }

    _drawFlaps(canvas, pal, lit, hot, flips, t, detail);
    _drawGlass(canvas, pal, t, rich);
    canvas.restore();
  }

  void _drawChassis(Canvas canvas, _MatrixPalette pal, bool rich) {
    final frame = board.frame;
    final window = board.window;
    final bezel = board.bezel;
    final pitch = board.pitch;
    final hair = math.max(0.7, pitch * 0.09);
    final outerRad = Radius.circular(bezel * 1.05);

    // Deep contact shadow under the chassis.
    canvas.drawRRect(
      RRect.fromRectAndRadius(frame.shift(const Offset(0, 12)), outerRad),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.62)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 26),
    );

    // Anodised frame lit from above.
    final frameRect = frame;
    canvas.drawRRect(
      RRect.fromRectAndRadius(frameRect, outerRad),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [pal.frameTop, pal.frameBottom],
        ).createShader(frameRect),
    );

    // Chamfer highlight on the top edge.
    final chamfer = frame.deflate(hair * 0.5);
    canvas.drawRRect(
      RRect.fromRectAndRadius(chamfer, Radius.circular(math.max(1, bezel * 1.05 - hair * 0.5))),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = hair
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0, 0.35, 1],
          colors: [
            Colors.white.withValues(alpha: 0.24),
            Colors.white.withValues(alpha: 0.055),
            Colors.white.withValues(alpha: 0.018),
          ],
        ).createShader(frame),
    );

    // Inner extrusion edge.
    final innerFrame = frame.deflate(bezel * 0.22);
    canvas.drawRRect(
      RRect.fromRectAndRadius(innerFrame, Radius.circular(math.max(1, bezel * 0.82))),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.2, hair * 1.2)
        ..color = Colors.black.withValues(alpha: 0.40),
    );

    // Recessed window housing.
    final winRRect = RRect.fromRectAndRadius(window, Radius.circular(math.max(1, pitch * 0.45)));
    canvas.drawRRect(winRRect, Paint()..color = const Color(0xFF020202));
    canvas.drawRRect(
      winRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.6, hair * 2)
        ..color = Colors.black.withValues(alpha: 0.94),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(window.inflate(hair * 1.5), Radius.circular(math.max(1, pitch * 0.45) + hair * 1.5)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = hair
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0.10)],
        ).createShader(window),
    );

    // Four recessed screws with machined slots.
    final sr = math.max(2.2, bezel * 0.20);
    final inset = bezel * 0.48;
    final corners = [
      Offset(frame.left + inset, frame.top + inset),
      Offset(frame.right - inset, frame.top + inset),
      Offset(frame.left + inset, frame.bottom - inset),
      Offset(frame.right - inset, frame.bottom - inset),
    ];
    for (final c in corners) {
      final screw = Rect.fromCircle(center: c, radius: sr);
      canvas.drawOval(screw, Paint()..color = pal.edge);
      canvas.drawOval(
        screw,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.7, hair * 0.8)
          ..color = pal.screw,
      );
      canvas.drawLine(
        Offset(c.dx - sr * 0.55, c.dy),
        Offset(c.dx + sr * 0.55, c.dy),
        Paint()
          ..strokeWidth = math.max(0.6, hair * 0.7)
          ..strokeCap = StrokeCap.round
          ..color = Colors.black.withValues(alpha: 0.72),
      );
      if (rich) {
        canvas.drawOval(
          Rect.fromLTWH(c.dx - sr * 0.22, c.dy - sr * 0.28, sr * 0.22, sr * 0.22),
          Paint()..color = Colors.white.withValues(alpha: 0.16),
        );
      }
    }

    // Etched maker's plate below the window.
    if (bezel > 7) {
      final plate = Rect.fromCenter(
        center: Offset(frame.center.dx, frame.bottom - bezel * 0.78),
        width: bezel * 4.8,
        height: bezel * 0.38,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(plate, Radius.circular(plate.height * 0.25)),
        Paint()..color = Colors.black.withValues(alpha: 0.30),
      );
      final tp = TextPainter(
        text: TextSpan(
          text: 'LYRICSCREEN  /  DEPARTURES',
          style: TextStyle(
            color: const Color(0xB8B8B8B4),
            fontSize: math.max(4.5, bezel * 0.22),
            fontWeight: FontWeight.w600,
            fontFamily: 'monospace',
            letterSpacing: 0.6,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout(maxWidth: plate.width - 4);
      tp.paint(canvas, Offset(plate.center.dx - tp.width / 2, plate.center.dy - tp.height / 2));
    }
  }

  void _drawFlapGrid(Canvas canvas, _MatrixPalette pal, bool rich) {
    final pitch = board.pitch;
    final rad = math.max(0.6, pitch * 0.13);
    final faces = Path();
    final seams = Path();
    final pins = Path();
    final bevel = Path();
    final bevelInset = math.max(0.35, pitch * 0.055);

    for (var row = 0; row < board.rows; row++) {
      for (var col = 0; col < board.cols; col++) {
        final r = board.flapRect(col, row);
        final rr = RRect.fromRectAndRadius(r, Radius.circular(rad));
        faces.addRRect(rr);
        seams.moveTo(r.left + rad, r.center.dy);
        seams.lineTo(r.right - rad, r.center.dy);
        if (rich && pitch >= 4.5) {
          final pr = math.max(0.45, pitch * 0.038);
          for (final x in [r.left + r.width * 0.11, r.right - r.width * 0.11]) {
            pins.addOval(Rect.fromCircle(center: Offset(x, r.center.dy), radius: pr));
          }
        }
        if (pitch >= 3.2) {
          final b = r.deflate(bevelInset);
          bevel.moveTo(b.left + rad, b.top);
          bevel.lineTo(b.right - rad, b.top);
          bevel.moveTo(b.left + rad, b.bottom);
          bevel.lineTo(b.right - rad, b.bottom);
        }
      }
    }

    final window = board.window;
    final winRRect = RRect.fromRectAndRadius(window, Radius.circular(math.max(1, pitch * 0.45)));
    canvas.drawRRect(winRRect, Paint()..color = const Color(0xFF020203));

    final top = _mix(pal.off, const Color(0xFF424247), 0.16);
    final bottom = _mix(pal.back, Colors.black, 0.18);
    canvas.drawPath(
      faces,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, pal.off, bottom],
        ).createShader(window),
    );

    if (pitch >= 3.2) {
      canvas.drawPath(
        bevel,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.35, pitch * 0.028)
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(alpha: 0.11),
              Colors.white.withValues(alpha: 0.035),
              Colors.black.withValues(alpha: 0.42),
            ],
          ).createShader(window),
      );
    }

    canvas.drawPath(
      seams,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.4, pitch * 0.045)
        ..color = pal.edge.withValues(alpha: 0.72),
    );
    if (rich && pitch >= 4.5) {
      canvas.drawPath(pins, Paint()..color = Colors.black.withValues(alpha: 0.55));
      canvas.drawPath(
        pins,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.3, pitch * 0.018)
          ..color = Colors.white.withValues(alpha: 0.08),
      );
    }

    // Lip shadow across the top rows.
    final sh = pitch * 2.2;
    canvas.drawRect(
      Rect.fromLTWH(window.left, window.top, window.width, sh),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.black.withValues(alpha: 0.62), Colors.black.withValues(alpha: 0)],
        ).createShader(Rect.fromLTWH(window.left, window.top, window.width, sh)),
    );
    // Recessed dividers separate the header, lyric stage and NRT departures strip.
    final sep = math.max(1.0, pitch * 0.55);
    final lyricRows = board.lyricRows;
    for (final y in [
      window.top + _MatrixBoard.headerRows * pitch,
      window.top + (_MatrixBoard.headerRows + lyricRows) * pitch,
    ]) {
      final rect = Rect.fromLTWH(window.left + pitch * 0.8, y - sep / 2, window.width - pitch * 1.6, sep);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(sep / 2)),
        Paint()..color = _mix(pal.back, Colors.black, 0.35),
      );
      canvas.drawLine(
        Offset(rect.left + sep, y - sep / 2),
        Offset(rect.right - sep, y - sep / 2),
        Paint()
          ..strokeWidth = math.max(0.4, pitch * 0.045)
          ..color = pal.led.withValues(alpha: 0.10),
      );
    }
    canvas.drawRRect(
      winRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.2, pitch * 0.20)
        ..color = Colors.black.withValues(alpha: 0.90),
    );
  }

  ({Color ink, Color hot}) _nrtColors(_NRTKind kind, _MatrixPalette pal) {
    const amber = Color(0xFFFF9E40);
    const red = Color(0xFFFF473D);
    final gate = _mix(pal.hot, amber, 0.28);
    final delayed = _mix(pal.led, amber, 0.55);
    final cancelled = _mix(pal.led, red, 0.65);
    return switch (kind) {
      _NRTKind.onTime => (ink: pal.led.withValues(alpha: 0.62), hot: pal.led.withValues(alpha: 0.14)),
      _NRTKind.boarding => (
          ink: _mix(pal.led, Colors.white, 0.18).withValues(alpha: 0.82),
          hot: pal.hot.withValues(alpha: 0.36),
        ),
      _NRTKind.gateClosed => (ink: gate.withValues(alpha: 0.74), hot: gate.withValues(alpha: 0.24)),
      _NRTKind.departed => (
          ink: _mix(pal.led, Colors.white, 0.15).withValues(alpha: 0.42),
          hot: pal.led.withValues(alpha: 0.05),
        ),
      _NRTKind.delayed => (ink: delayed.withValues(alpha: 0.76), hot: delayed.withValues(alpha: 0.28)),
      _NRTKind.cancelled => (ink: cancelled.withValues(alpha: 0.66), hot: cancelled.withValues(alpha: 0.22)),
    };
  }

  _DepartureColumns _departureColumns() {
    const gap = 3;
    const base = _MatrixBoard.margin + 1;
    final avail = board.cols - base - (_MatrixBoard.margin + 1);
    final codeW = _nrtCodeW;
    final destFullW = _nrtDestFullW;
    final destShortW = _nrtDestShortW;
    final iataW = _nrtIataW;
    final timeW = _nrtTimeW;
    final gateW = _nrtGateW;
    final statusW = _nrtStatusW;
    final fullNeed = codeW + destFullW + timeW + gateW + statusW + gap * 4;
    final shortNeed = codeW + destShortW + timeW + statusW + gap * 3;
    final compactNeed = codeW + iataW + timeW + statusW + gap * 3;
    final minimalNeed = iataW + timeW + statusW + gap * 2;
    if (avail >= fullNeed) {
      final d = base + codeW + gap;
      final t = d + destFullW + gap;
      final g = t + timeW + gap;
      return _DepartureColumns(_DepartureMode.full, base, d, t, g, g + gateW + gap);
    }
    if (avail >= shortNeed) {
      final d = base + codeW + gap;
      final t = d + destShortW + gap;
      return _DepartureColumns(_DepartureMode.short, base, d, t, -1, t + timeW + gap);
    }
    if (avail >= compactNeed) {
      final d = base + codeW + gap;
      final t = d + iataW + gap;
      return _DepartureColumns(_DepartureMode.compact, base, d, t, -1, t + timeW + gap);
    }
    if (avail >= minimalNeed) {
      final t = base + iataW + gap;
      return _DepartureColumns(_DepartureMode.minimal, -1, base, t, -1, t + timeW + gap);
    }
    return const _DepartureColumns(_DepartureMode.card, 0, 0, 0, 0, 0);
  }

  void _drawDepartures(Canvas canvas, _MatrixPalette pal, double t) {
    final schedule = _nrtDepartures(t);
    final headerInk = _mix(pal.led, const Color(0xFFFFF7E0), 0.14).withValues(alpha: 0.66);
    final headerHot = pal.hot.withValues(alpha: 0.28);
    final labelInk = pal.led.withValues(alpha: 0.42);
    final labelHot = pal.led.withValues(alpha: 0.06);
    const margin = _MatrixBoard.margin;
    final avail = board.cols - 2 * (margin + 1);

    void paintRun(String text, int col, int row, Color ink, Color hot, bool mini) {
      final paths = board._legendPaths(text, col, row, mini);
      if (paths.base.getBounds().isEmpty) return;
      canvas.drawPath(
        paths.base,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [_mix(ink, Colors.white, 0.10), _mix(ink, Colors.black, 0.14)],
          ).createShader(board.window),
      );
      canvas.drawPath(paths.hot, Paint()..color = hot);
    }

    // Header: Tokyo Narita title, NRT code / departures label and live local clock.
    const title = 'TOKYO NARITA';
    const depTitle = 'NRT DEPARTURES';
    final clock = schedule.clock;
    final local = 'LOCAL $clock';
    final codeClock = 'NRT $clock';
    final wTitle = _nrtTitleW;
    final wDep = _nrtDepTitleW;
    final wClock = _pixelLegendWidth(clock);
    final wLocal = _pixelLegendWidth(local);
    final wCodeClock = _pixelLegendWidth(codeClock);
    if (avail >= wTitle + 8 + wDep + 8 + wLocal) {
      paintRun(title, margin + 1, 3, headerInk, headerHot, false);
      paintRun(depTitle, (board.cols - wDep) ~/ 2, 3, headerInk, headerHot, false);
      paintRun(local, board.cols - margin - 1 - wLocal, 3, headerInk, headerHot, false);
    } else if (avail >= wTitle + 4 + wCodeClock) {
      paintRun(title, margin + 1, 3, headerInk, headerHot, false);
      paintRun(codeClock, board.cols - margin - 1 - wCodeClock, 3, headerInk, headerHot, false);
    } else if (avail >= wDep + 4 + wClock) {
      paintRun(depTitle, margin + 1, 3, headerInk, headerHot, false);
      paintRun(clock, board.cols - margin - 1 - wClock, 3, headerInk, headerHot, false);
    } else {
      final miniDep = _nrtMiniDepW;
      final miniClock = _nrtMiniClockW;
      final miniNrt = _nrtMiniNrtW;
      if (avail >= miniDep + 3 + miniClock) {
        paintRun(depTitle, margin + 1, 4, headerInk, headerHot, true);
        paintRun(clock, board.cols - margin - 1 - miniClock, 4, headerInk, headerHot, true);
      } else if (avail >= miniNrt + 3 + miniClock) {
        paintRun('NRT', margin + 1, 4, headerInk, headerHot, true);
        paintRun(clock, board.cols - margin - 1 - miniClock, 4, headerInk, headerHot, true);
      } else {
        paintRun('NRT', math.max(0, (board.cols - miniNrt) ~/ 2), 4, headerInk, headerHot, true);
      }
    }

    final lay = _departureColumns();
    final footerTop = board.footerTop;
    if (lay.mode == _DepartureMode.card) {
      final pool = schedule.rows.take(6).toList();
      if (pool.isEmpty) return;
      final idx = (math.max(0.0, t) ~/ 5) % pool.length;
      final r = pool[idx];
      final line1 = '${r.flight.code}  ${r.flight.iata}';
      final line2 = '${r.time}  G${r.flight.gate}';
      final line3 = r.shortStatus;
      final neutralInk = pal.led.withValues(alpha: 0.60);
      final neutralHot = pal.led.withValues(alpha: 0.08);
      final codeInk = _mix(pal.led, pal.hot, 0.06).withValues(alpha: 0.64);
      final st = _nrtColors(r.kind, pal);
      paintRun(line1, math.max(0, (board.cols - _miniLegendWidth(line1)) ~/ 2), footerTop + 10,
          codeInk, pal.led.withValues(alpha: 0.10), true);
      paintRun(line2, math.max(0, (board.cols - _miniLegendWidth(line2)) ~/ 2), footerTop + 20,
          neutralInk, neutralHot, true);
      paintRun(line3, math.max(0, (board.cols - _miniLegendWidth(line3)) ~/ 2), footerTop + 30,
          st.ink, st.hot, true);
      return;
    }

    final labelRow = footerTop + 2;
    switch (lay.mode) {
      case _DepartureMode.full:
        paintRun('FLIGHT', lay.codeCol, labelRow, labelInk, labelHot, true);
        paintRun('DESTINATION', lay.destCol, labelRow, labelInk, labelHot, true);
        paintRun('TIME', lay.timeCol, labelRow, labelInk, labelHot, true);
        paintRun('GATE', lay.gateCol, labelRow, labelInk, labelHot, true);
        paintRun('STATUS', lay.statusCol, labelRow, labelInk, labelHot, true);
        break;
      case _DepartureMode.short:
      case _DepartureMode.compact:
        paintRun('FLIGHT', lay.codeCol, labelRow, labelInk, labelHot, true);
        paintRun('DEST', lay.destCol, labelRow, labelInk, labelHot, true);
        paintRun('TIME', lay.timeCol, labelRow, labelInk, labelHot, true);
        paintRun('STATUS', lay.statusCol, labelRow, labelInk, labelHot, true);
        break;
      case _DepartureMode.minimal:
        paintRun('DEST', lay.destCol, labelRow, labelInk, labelHot, true);
        paintRun('TIME', lay.timeCol, labelRow, labelInk, labelHot, true);
        paintRun('STATUS', lay.statusCol, labelRow, labelInk, labelHot, true);
        break;
      case _DepartureMode.card:
        break;
    }

    final rows = schedule.rows.take(4).toList();
    for (var i = 0; i < rows.length; i++) {
      final r = rows[i];
      final row = footerTop + 11 + i * 8;
      final dim = i == rows.length - 1 && rows.length == 4 ? 0.94 : 1.0;
      final codeInk = _mix(pal.led, pal.hot, 0.06).withValues(alpha: 0.62 * dim);
      final codeHot = pal.led.withValues(alpha: 0.10 * dim);
      final neutralInk = pal.led.withValues(alpha: 0.56 * dim);
      final neutralHot = pal.led.withValues(alpha: 0.07 * dim);
      final st = _nrtColors(r.kind, pal);
      final stInk = _fade(st.ink, dim);
      final stHot = _fade(st.hot, dim);
      switch (lay.mode) {
        case _DepartureMode.full:
          paintRun(r.flight.code, lay.codeCol, row, codeInk, codeHot, true);
          paintRun(r.flight.city, lay.destCol, row, neutralInk, neutralHot, true);
          paintRun(r.time, lay.timeCol, row, neutralInk, neutralHot, true);
          paintRun(r.flight.gate, lay.gateCol, row, neutralInk, neutralHot, true);
          paintRun(r.status, lay.statusCol, row, stInk, stHot, true);
          break;
        case _DepartureMode.short:
          paintRun(r.flight.code, lay.codeCol, row, codeInk, codeHot, true);
          paintRun(r.flight.short, lay.destCol, row, neutralInk, neutralHot, true);
          paintRun(r.time, lay.timeCol, row, neutralInk, neutralHot, true);
          paintRun(r.status, lay.statusCol, row, stInk, stHot, true);
          break;
        case _DepartureMode.compact:
          paintRun(r.flight.code, lay.codeCol, row, codeInk, codeHot, true);
          paintRun(r.flight.iata, lay.destCol, row, neutralInk, neutralHot, true);
          paintRun(r.time, lay.timeCol, row, neutralInk, neutralHot, true);
          paintRun(r.status, lay.statusCol, row, stInk, stHot, true);
          break;
        case _DepartureMode.minimal:
          paintRun(r.flight.iata, lay.destCol, row, neutralInk, neutralHot, true);
          paintRun(r.time, lay.timeCol, row, neutralInk, neutralHot, true);
          paintRun(r.status, lay.statusCol, row, stInk, stHot, true);
          break;
        case _DepartureMode.card:
          break;
      }
    }
  }

  void _drawFlaps(Canvas canvas, _MatrixPalette pal, Path lit, Path hot,
      List<_FlipCell> flips, double t, double detail) {
    final pitch = board.pitch;
    if (lit.getBounds().isEmpty == false) {
      // Ambient light spilling around the board.
      canvas.saveLayer(Offset.zero & args.canvas, Paint());
      canvas.drawPath(
        lit,
        Paint()
          ..color = pal.led.withValues(alpha: 0.15)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, pitch * 4.8),
      );
      canvas.restore();

      // Lit card faces with a physical top-to-bottom light falloff.
      canvas.drawPath(
        lit,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              _mix(pal.led, Colors.white, 0.13),
              pal.led,
              _mix(pal.led, Colors.black, 0.22),
            ],
          ).createShader(board.window),
      );
      canvas.drawPath(
        lit,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.4, pitch * 0.026)
          ..color = _mix(pal.led, Colors.white, 0.58).withValues(alpha: 0.30),
      );

      // Hot centre.
      canvas.saveLayer(Offset.zero & args.canvas, Paint());
      canvas.drawPath(
        hot,
        Paint()
          ..color = pal.hot.withValues(alpha: 0.76)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(0.6, pitch * 0.22)),
      );
      canvas.restore();

      // Close halo in the glass.
      canvas.saveLayer(Offset.zero & args.canvas, Paint());
      canvas.drawPath(
        lit,
        Paint()
          ..color = pal.led.withValues(alpha: 0.28)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, pitch * 0.68),
      );
      canvas.restore();

      // Wide bloom, restricted to the glass area. Preview/reduced quality uses one pass.
      canvas.save();
      canvas.clipRRect(RRect.fromRectAndRadius(
        board.window.inflate(pitch * 2.2),
        Radius.circular(math.max(1, pitch * 0.5)),
      ));
      canvas.drawPath(
        lit,
        Paint()
          ..color = pal.led.withValues(alpha: 0.21 * detail)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, pitch * 3.0),
      );
      canvas.restore();

      // A slow specular glint sweeps across the lit letters, like light moving over glass.
      canvas.save();
      canvas.clipPath(lit);
      final sweep = ((math.sin(t * 0.55) + 1) * 0.5) * (board.window.width * 1.5) - board.window.width * 0.25;
      final glintRect = Rect.fromLTWH(board.window.left + sweep, board.window.top, board.window.width * 0.18, board.window.height);
      canvas.drawRect(
        glintRect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [
              Colors.white.withValues(alpha: 0),
              Colors.white.withValues(alpha: 0.15 * detail),
              Colors.white.withValues(alpha: 0),
            ],
          ).createShader(glintRect),
      );
      canvas.restore();
    }

    for (final flip in flips) {
      _drawFlip(canvas, pal, flip);
    }
  }

  void _drawFlip(Canvas canvas, _MatrixPalette pal, _FlipCell flip) {
    final pitch = board.pitch;
    final rect = flip.rect.translate(flip.jitter, 0);
    final cx = rect.center.dx;
    final cy = rect.center.dy;
    final angle = flip.angle;
    final scaleY = math.max(0.035, math.cos(angle).abs());
    final oldFace = angle <= math.pi / 2;
    final litFace = oldFace ? flip.oldLit : flip.newLit;
    final edgeOn = 1 - scaleY;
    final rad = math.max(0.6, pitch * 0.13);
    final card = RRect.fromRectAndRadius(rect, Radius.circular(rad));

    final shadow = rect.shift(Offset(0, pitch * (0.12 + 0.16 * edgeOn)));
    canvas.drawRRect(
      RRect.fromRectAndRadius(shadow, Radius.circular(rad)),
      Paint()..color = Colors.black.withValues(alpha: 0.42 * edgeOn + 0.10),
    );

    canvas.save();
    canvas.translate(cx, cy);
    canvas.scale(1, scaleY);
    canvas.translate(-cx, -cy);

    if (litFace) {
      final bright = _mix(pal.led, Colors.white, 0.20 * scaleY);
      final low = _mix(pal.led, Colors.black, 0.22 + 0.35 * edgeOn);
      canvas.drawRRect(
        card,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [bright, low],
          ).createShader(rect),
      );
      final hotRect = rect.deflate(pitch * 0.20);
      canvas.drawRRect(
        RRect.fromRectAndRadius(hotRect, Radius.circular(rad * 0.55)),
        Paint()..color = pal.hot.withValues(alpha: 0.38 + 0.34 * scaleY),
      );
    } else {
      final face = _mix(pal.off, pal.back, 0.34 + 0.35 * edgeOn);
      canvas.drawRRect(
        card,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [_mix(face, Colors.white, 0.05), _mix(face, Colors.black, 0.24)],
          ).createShader(rect),
      );
    }

    canvas.drawLine(
      Offset(rect.left + rad, rect.center.dy),
      Offset(rect.right - rad, rect.center.dy),
      Paint()
        ..strokeWidth = math.max(0.4, pitch * 0.05)
        ..color = Colors.black.withValues(alpha: 0.62),
    );
    canvas.drawRRect(
      card,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.4, pitch * 0.028)
        ..color = litFace
            ? _mix(pal.led, Colors.white, 0.55).withValues(alpha: 0.35)
            : Colors.black.withValues(alpha: 0.44),
    );
    canvas.restore();
  }

  void _drawGlass(Canvas canvas, _MatrixPalette pal, double t, bool rich) {
    final window = board.window;
    final pitch = board.pitch;
    final winRRect = RRect.fromRectAndRadius(window, Radius.circular(math.max(1, pitch * 0.45)));
    canvas.save();
    canvas.clipRRect(winRRect);

    // Broad top sheen.
    canvas.drawRect(
      window,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0, 0.42, 0.44],
          colors: [
            Colors.white.withValues(alpha: 0.060),
            Colors.white.withValues(alpha: 0.016),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(window),
    );

    // Diagonal reflection streak across the left third.
    final streak = Path()
      ..moveTo(window.left - window.width * 0.05, window.top)
      ..lineTo(window.left + window.width * 0.26, window.top)
      ..lineTo(window.left + window.width * 0.02, window.bottom)
      ..lineTo(window.left - window.width * 0.18, window.bottom)
      ..close();
    canvas.drawPath(
      streak,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [pal.glass.withValues(alpha: 0.11), pal.glass.withValues(alpha: 0)],
        ).createShader(window),
    );

    // A moving soft reflection bar adds life to the glass.
    if (rich) {
      final sweep = ((math.sin(t * 0.25) + 1) * 0.5) * (window.width * 1.4) - window.width * 0.2;
      final x0 = window.left + sweep;
      final band = Path()
        ..moveTo(x0, window.top)
        ..lineTo(x0 + window.width * 0.11, window.top)
        ..lineTo(x0 - window.width * 0.04, window.bottom)
        ..lineTo(x0 - window.width * 0.15, window.bottom)
        ..close();
      final bandRect = Rect.fromLTWH(x0 - window.width * 0.15, window.top, window.width * 0.26, window.height);
      canvas.drawPath(
        band,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [
              Colors.white.withValues(alpha: 0),
              pal.glass.withValues(alpha: 0.055),
              Colors.white.withValues(alpha: 0),
            ],
          ).createShader(bandRect),
      );

      // Fine anti-reflective coating glints.
      final glints = Path();
      for (var i = 0; i < 4; i++) {
        final x = window.left + window.width * (0.55 + i * 0.11);
        glints.moveTo(x, window.top);
        glints.lineTo(x + window.width * 0.30, window.bottom);
      }
      canvas.drawPath(
        glints,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.5, pitch * 0.03)
          ..color = Colors.white.withValues(alpha: 0.022),
      );
    }

    // Corner vignette inside the glass.
    canvas.drawRect(
      window,
      Paint()
        ..shader = RadialGradient(
          center: Alignment.center,
          radius: 0.9,
          colors: [Colors.black.withValues(alpha: 0), Colors.black.withValues(alpha: 0.18)],
          stops: const [0.58, 1.0],
        ).createShader(window),
    );
    canvas.restore();

    canvas.drawRRect(
      winRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, pitch * 0.16)
        ..color = Colors.black.withValues(alpha: 0.86),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(window.deflate(pitch * 0.10), Radius.circular(math.max(1, pitch * 0.40))),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.45, pitch * 0.035)
        ..color = Colors.white.withValues(alpha: 0.06),
    );
  }

  @override
  bool shouldRepaint(covariant _MatrixPainter oldDelegate) =>
      oldDelegate.args.time != args.time ||
      oldDelegate.args.lineIndex != args.lineIndex ||
      !identical(oldDelegate.args.lyrics, args.lyrics) ||
      oldDelegate.args.canvas != args.canvas ||
      oldDelegate.args.colors != args.colors ||
      oldDelegate.args.settings.reduceMotion != args.settings.reduceMotion ||
      oldDelegate.args.settings.textScale != args.settings.textScale ||
      oldDelegate.args.preview != args.preview;
}

class _FlipCell {
  const _FlipCell({
    required this.rect,
    required this.angle,
    required this.oldLit,
    required this.newLit,
    required this.jitter,
  });

  final Rect rect;
  final double angle;
  final bool oldLit;
  final bool newLit;
  final double jitter;
}

enum _NRTKind { onTime, boarding, gateClosed, departed, delayed, cancelled }

class _NRTFlight {
  const _NRTFlight(
    this.code,
    this.city,
    this.short,
    this.iata,
    this.minute,
    this.gate, {
    this.delay = 0,
    this.cancelled = false,
  });

  final String code;
  final String city;
  final String short;
  final String iata;
  final int minute;
  final String gate;
  final int delay;
  final bool cancelled;
}

_NRTFlight _nrt(String code, String city, String short, String iata, String time, String gate,
    {int delay = 0, bool cancelled = false}) {
  final parts = time.split(':');
  final minute = int.parse(parts[0]) * 60 + int.parse(parts[1]);
  return _NRTFlight(code, city, short, iata, minute, gate, delay: delay, cancelled: cancelled);
}

/// A daily departures board for Tokyo Narita (NRT), matching the Swift schedule. Times advance
/// with the song clock from 09:41 local; recently departed rows drop off, upcoming flights
/// rotate in, and gates close, board and depart at believable times.
final List<_NRTFlight> _nrtFlights = [
  _nrt('JL 25', 'HONG KONG', 'HONG KONG', 'HKG', '09:25', '94'),
  _nrt('NH 871', 'MANILA', 'MANILA', 'MNL', '09:38', '54'),
  _nrt('KE 704', 'SEOUL INCHEON', 'SEOUL', 'ICN', '09:45', '72'),
  _nrt('OZ 102', 'SEOUL INCHEON', 'SEOUL', 'ICN', '09:50', '81'),
  _nrt('SQ 11', 'SINGAPORE', 'SINGAPORE', 'SIN', '10:00', '42'),
  _nrt('CX 501', 'HONG KONG', 'HONG KONG', 'HKG', '10:05', '63'),
  _nrt('TG 677', 'BANGKOK', 'BANGKOK', 'BKK', '10:15', '91'),
  _nrt('CI 101', 'TAIPEI', 'TAIPEI', 'TPE', '10:20', '27'),
  _nrt('MU 272', 'SHANGHAI PUDONG', 'SHANGHAI', 'PVG', '10:30', '33'),
  _nrt('PR 431', 'MANILA', 'MANILA', 'MNL', '10:35', '64', cancelled: true),
  _nrt('JL 43', 'LONDON HEATHROW', 'LONDON', 'LHR', '10:45', '84', delay: 25),
  _nrt('NH 203', 'FRANKFURT', 'FRANKFURT', 'FRA', '10:55', '76'),
  _nrt('AF 275', 'PARIS CDG', 'PARIS', 'CDG', '11:05', '71'),
  _nrt('BA 6', 'LONDON HEATHROW', 'LONDON', 'LHR', '11:15', '74'),
  _nrt('LH 716', 'FRANKFURT', 'FRANKFURT', 'FRA', '11:25', '77'),
  _nrt('LX 161', 'ZURICH', 'ZURICH', 'ZRH', '11:35', '83'),
  _nrt('UA 78', 'NEW YORK JFK', 'NEW YORK', 'JFK', '11:45', '113'),
  _nrt('DL 120', 'LOS ANGELES', 'LOS ANGELES', 'LAX', '12:00', '112'),
  _nrt('AC 4', 'VANCOUVER', 'VANCOUVER', 'YVR', '12:15', '93'),
  _nrt('HA 457', 'HONOLULU', 'HONOLULU', 'HNL', '12:30', '96'),
  _nrt('EK 319', 'DUBAI', 'DUBAI', 'DXB', '12:45', '62'),
  _nrt('QR 807', 'DOHA', 'DOHA', 'DOH', '13:00', '66'),
  _nrt('TK 53', 'ISTANBUL', 'ISTANBUL', 'IST', '13:15', '68'),
  _nrt('AY 74', 'HELSINKI', 'HELSINKI', 'HEL', '13:30', '82'),
  _nrt('QF 26', 'SYDNEY', 'SYDNEY', 'SYD', '13:45', '71'),
  _nrt('NZ 90', 'AUCKLAND', 'AUCKLAND', 'AKL', '14:00', '77'),
  _nrt('AI 307', 'DELHI', 'DELHI', 'DEL', '14:15', '53'),
  _nrt('KL 862', 'AMSTERDAM', 'AMSTERDAM', 'AMS', '14:30', '65'),
  _nrt('AZ 785', 'ROME FIUMICINO', 'ROME', 'FCO', '14:45', '67'),
  _nrt('NH 106', 'LOS ANGELES', 'LOS ANGELES', 'LAX', '15:05', '111'),
  _nrt('UA 32', 'SAN FRANCISCO', 'SAN FRANCISCO', 'SFO', '16:30', '31'),
  _nrt('DL 166', 'SEATTLE', 'SEATTLE', 'SEA', '16:55', '32'),
  _nrt('JL 62', 'LOS ANGELES', 'LOS ANGELES', 'LAX', '17:05', '112'),
  _nrt('NH 10', 'LOS ANGELES', 'LOS ANGELES', 'LAX', '17:20', '113'),
  _nrt('AA 176', 'DALLAS FORT WORTH', 'DALLAS', 'DFW', '17:30', '35'),
  _nrt('TG 641', 'BANGKOK', 'BANGKOK', 'BKK', '17:45', '92'),
  _nrt('CX 505', 'HONG KONG', 'HONG KONG', 'HKG', '18:05', '64'),
  _nrt('KE 706', 'SEOUL INCHEON', 'SEOUL', 'ICN', '18:20', '73'),
  _nrt('SQ 12', 'SINGAPORE', 'SINGAPORE', 'SIN', '18:30', '43'),
  _nrt('OZ 104', 'SEOUL INCHEON', 'SEOUL', 'ICN', '18:50', '82'),
  _nrt('LH 714', 'MUNICH', 'MUNICH', 'MUC', '20:40', '78'),
  _nrt('AF 293', 'PARIS CDG', 'PARIS', 'CDG', '20:55', '72'),
  _nrt('EK 317', 'DUBAI', 'DUBAI', 'DXB', '21:00', '63'),
  _nrt('QR 809', 'DOHA', 'DOHA', 'DOH', '21:30', '67'),
  _nrt('TK 51', 'ISTANBUL', 'ISTANBUL', 'IST', '21:45', '69'),
];

const int _nrtBaseMinute = 9 * 60 + 41;

String _nrtClock(double minutes) {
  final total = minutes.floor();
  final m = ((total % 1440) + 1440) % 1440;
  return '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
}

String _nrtTimeString(int minute) {
  final m = ((minute % 1440) + 1440) % 1440;
  return '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
}

double _nrtNowMinutes(double t) => _nrtBaseMinute + math.max(0.0, t) / 60.0;

class _NRTDeparture {
  const _NRTDeparture({
    required this.flight,
    required this.effective,
    required this.time,
    required this.status,
    required this.shortStatus,
    required this.kind,
  });

  final _NRTFlight flight;
  final int effective;
  final String time;
  final String status;
  final String shortStatus;
  final _NRTKind kind;
}

_NRTDeparture _nrtDeparture(_NRTFlight f, double now) {
  final eff = f.minute + f.delay;
  final time = _nrtTimeString(f.cancelled ? f.minute : eff);
  if (f.cancelled) {
    return _NRTDeparture(
      flight: f,
      effective: eff,
      time: time,
      status: 'CANCELLED',
      shortStatus: 'CANCELLED',
      kind: _NRTKind.cancelled,
    );
  }
  final delta = eff - now;
  if (f.delay > 0 && delta > 12) {
    return _NRTDeparture(
      flight: f,
      effective: eff,
      time: time,
      status: 'DELAYED',
      shortStatus: 'DELAYED',
      kind: _NRTKind.delayed,
    );
  }
  if (delta > 12) {
    return _NRTDeparture(
      flight: f,
      effective: eff,
      time: time,
      status: 'ON TIME',
      shortStatus: 'ON TIME',
      kind: _NRTKind.onTime,
    );
  }
  if (delta > 5) {
    return _NRTDeparture(
      flight: f,
      effective: eff,
      time: time,
      status: 'BOARDING',
      shortStatus: 'BOARDING',
      kind: _NRTKind.boarding,
    );
  }
  if (delta > 0) {
    return _NRTDeparture(
      flight: f,
      effective: eff,
      time: time,
      status: 'GATE CLOSED',
      shortStatus: 'CLOSED',
      kind: _NRTKind.gateClosed,
    );
  }
  return _NRTDeparture(
    flight: f,
    effective: eff,
    time: time,
    status: 'DEPARTED',
    shortStatus: 'DEPARTED',
    kind: _NRTKind.departed,
  );
}

({String clock, List<_NRTDeparture> rows}) _nrtDepartures(double t) {
  final now = _nrtNowMinutes(t);
  var rows = [
    for (final f in _nrtSortedFlights)
      if ((f.minute + f.delay) >= now - 8) _nrtDeparture(f, now),
  ];
  if (rows.isEmpty) {
    rows = [
      for (final f in _nrtSortedFlights.skip(math.max(0, _nrtSortedFlights.length - 4)))
        _NRTDeparture(
          flight: f,
          effective: f.minute + f.delay,
          time: _nrtTimeString(f.minute + f.delay),
          status: 'DEPARTED',
          shortStatus: 'DEPARTED',
          kind: _NRTKind.departed,
        ),
    ];
  }
  return (clock: _nrtClock(now), rows: rows);
}

final List<_NRTFlight> _nrtSortedFlights = [..._nrtFlights]..sort((a, b) {
    final ae = a.minute + a.delay;
    final be = b.minute + b.delay;
    if (ae != be) return ae.compareTo(be);
    return a.code.compareTo(b.code);
  });

final int _nrtCodeW = [
  _miniLegendWidth('FLIGHT'),
  ..._nrtFlights.map((f) => _miniLegendWidth(f.code)),
].reduce(math.max);

final int _nrtDestFullW = [
  _miniLegendWidth('DESTINATION'),
  ..._nrtFlights.map((f) => _miniLegendWidth(f.city)),
].reduce(math.max);

final int _nrtDestShortW = [
  _miniLegendWidth('DEST'),
  ..._nrtFlights.map((f) => _miniLegendWidth(f.short)),
].reduce(math.max);

final int _nrtIataW = [
  _miniLegendWidth('DEST'),
  ..._nrtFlights.map((f) => _miniLegendWidth(f.iata)),
].reduce(math.max);

final int _nrtTimeW = math.max(_miniLegendWidth('TIME'), _miniLegendWidth('09:41'));

final int _nrtGateW = [
  _miniLegendWidth('GATE'),
  ..._nrtFlights.map((f) => _miniLegendWidth(f.gate)),
].reduce(math.max);

final int _nrtStatusW = [
  _miniLegendWidth('STATUS'),
  ...const ['ON TIME', 'BOARDING', 'GATE CLOSED', 'DEPARTED', 'DELAYED', 'CANCELLED']
      .map((t) => _miniLegendWidth(t)),
].reduce(math.max);

final int _nrtTitleW = _pixelLegendWidth('TOKYO NARITA');
final int _nrtDepTitleW = _pixelLegendWidth('NRT DEPARTURES');
final int _nrtMiniDepW = _miniLegendWidth('NRT DEPARTURES');
final int _nrtMiniClockW = _miniLegendWidth('09:41');
final int _nrtMiniNrtW = _miniLegendWidth('NRT');

class _LegendPaths {
  const _LegendPaths(this.base, this.hot);
  final Path base;
  final Path hot;
}

enum _DepartureMode { full, short, compact, minimal, card }

class _DepartureColumns {
  const _DepartureColumns(this.mode, this.codeCol, this.destCol, this.timeCol, this.gateCol, this.statusCol);
  final _DepartureMode mode;
  final int codeCol;
  final int destCol;
  final int timeCol;
  final int gateCol;
  final int statusCol;
}

int _pixelLegendWidth(String text) {
  var x = 0;
  var any = false;
  for (final rune in text.runes) {
    final ch = String.fromCharCode(rune);
    if (ch.trim().isEmpty) {
      x += 2;
      continue;
    }
    final g = _pixelGlyph(ch);
    if (any) x += 1;
    x += g.width;
    any = true;
  }
  return x;
}

int _miniLegendWidth(String text) {
  var x = 0;
  var any = false;
  for (final rune in text.runes) {
    final ch = String.fromCharCode(rune);
    if (ch.trim().isEmpty) {
      x += 2;
      continue;
    }
    final g = _miniGlyph(ch);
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

_PixelGlyph? _miniGlyph(String ch) {
  final direct = _miniGlyphCache[ch];
  if (direct != null) return direct;
  return _miniGlyphCache[ch.toUpperCase()];
}

const _miniGlyphSpecs = <String, String>{
  'A': '.#./#.#/###/#.#/#.#', 'B': '##./#.#/##./#.#/##.',
  'C': '.##/#../#../#../.##', 'D': '##./#.#/#.#/#.#/##.',
  'E': '###/#../##./#../###', 'F': '###/#../##./#../#..',
  'G': '.##/#../#.#/#.#/.##', 'H': '#.#/#.#/###/#.#/#.#',
  'I': '###/.#./.#./.#./###', 'J': '..#/..#/..#/#.#/.#.',
  'K': '#.#/#.#/##./#.#/#.#', 'L': '#../#../#../#../###',
  'M': '#...#/##.##/#.#.#/#...#/#...#', 'N': '#..#/##.#/#.##/#..#/#..#',
  'O': '###/#.#/#.#/#.#/###', 'P': '##./#.#/##./#../#..',
  'Q': '###/#.#/#.#/###/..#', 'R': '##./#.#/##./#.#/#.#',
  'S': '.##/#../.#./..#/##.', 'T': '###/.#./.#./.#./.#.',
  'U': '#.#/#.#/#.#/#.#/###', 'V': '#.#/#.#/#.#/#.#/.#.',
  'W': '#...#/#...#/#.#.#/##.##/#...#', 'X': '#.#/#.#/.#./#.#/#.#',
  'Y': '#.#/#.#/.#./.#./.#.', 'Z': '###/..#/.#./#../###',
  '0': '###/#.#/#.#/#.#/###', '1': '.#./##./.#./.#./###',
  '2': '##./..#/.#./#../###', '3': '##./..#/.#./..#/##.',
  '4': '#.#/#.#/###/..#/..#', '5': '###/#../##./..#/##.',
  '6': '.##/#../###/#.#/###', '7': '###/..#/.#./.#./.#.',
  '8': '###/#.#/###/#.#/###', '9': '###/#.#/###/..#/##.',
  ':': './#/./#/.', '-': '.../.../###/.../...',
  '.': '////#', '/': '..#/..#/.#./#../#..',
  ',': '////.#/#.', "'": '#/#',
};

final Map<String, _PixelGlyph> _miniGlyphCache = {
  for (final e in _miniGlyphSpecs.entries) e.key: _parseGlyph(e.value),
};

Color _fade(Color c, double k) => c.withValues(alpha: (c.a * k).clamp(0.0, 1.0));

class _MatrixPalette {
  _MatrixPalette(LyricColors colors, AlbumBackground? album) {
    final c = colors.highlight.color;
    final hsv = HSVColor.fromColor(c);
    Color led;
    if (hsv.saturation < 0.16) {
      led = const Color(0xFFFFEDCC);
    } else {
      final sat = hsv.saturation < 0.55 ? 0.55 : hsv.saturation;
      led = hsv.withSaturation(sat).withValue(1.0).toColor();
      final lhsv = HSVColor.fromColor(led);
      if (lhsv.saturation > 0.92) {
        led = _mix(led, Colors.white, (lhsv.saturation - 0.92) * 0.6);
      }
    }
    final lum = led.computeLuminance();
    if (lum < 0.42) led = _mix(led, Colors.white, (0.42 - lum) / (1 - lum));
    this.led = led.withValues(alpha: 1);

    final tint = colors.text.color.withValues(alpha: 1);
    hot = _mix(this.led, _mix(tint, Colors.white, 0.5), 0.62);
    off = _mix(const Color(0xFF101012), this.led, 0.035);
    back = _mix(const Color(0xFF050506), this.led, 0.018);
    edge = const Color(0xFF030304);
    final ambient = album?.light.color ?? const Color(0xFF808085);
    frameTop = _mix(const Color(0xFF2A2A2C), ambient, 0.08);
    frameBottom = _mix(const Color(0xFF0D0D0E), album?.shadow.color ?? Colors.black, 0.10);
    glass = _mix(const Color(0xFF9EAEC7), ambient, 0.16);
    screw = _mix(const Color(0xFF4D4D52), ambient, 0.10);
  }

  late final Color led;
  late final Color hot;
  late final Color off;
  late final Color back;
  late final Color edge;
  late final Color frameTop;
  late final Color frameBottom;
  late final Color glass;
  late final Color screw;
}

class _MatrixBoard {
  _MatrixBoard({
    required this.lyrics,
    required this.canvas,
    required this.textScale,
    required this.preview,
    required this.reduceMotion,
    required this.pitch,
    required this.cols,
    required this.rows,
    required this.originX,
    required this.originY,
    required this.window,
    required this.frame,
    required this.bezel,
    required this.lines,
  });

  final Lyrics lyrics;
  final Size canvas;
  final double textScale;
  final bool preview;
  final bool reduceMotion;
  final double pitch;
  final int cols;
  final int rows;
  final double originX;
  final double originY;
  final Rect window;
  final Rect frame;
  final double bezel;
  final List<_PlacedLine> lines;

  static const int margin = 3;
  static const int slotStride = 11;
  static const int letterGap = 1;
  static const int wordGap = 3;
  static const int headerRows = 12;
  static const int footerRows = 44;

  int get lyricRows => rows - headerRows - footerRows;
  int get footerTop => headerRows + lyricRows;

  final Map<String, _LegendPaths> _legendCache = {};

  _LegendPaths _legendPaths(String text, int col, int capRow, bool mini) {
    final key = '${mini ? 'm' : 'l'}|$col|$capRow|$text';
    final hit = _legendCache[key];
    if (hit != null) return hit;
    final rad = math.max(0.6, pitch * 0.13);
    final base = Path();
    final hot = Path();
    var x = col;
    var any = false;
    for (final rune in text.runes) {
      final ch = String.fromCharCode(rune);
      if (ch.trim().isEmpty) {
        x += 2;
        continue;
      }
      final glyph = mini ? _miniGlyph(ch) : _pixelGlyph(ch);
      if (glyph == null) {
        x += 3;
        continue;
      }
      if (any) x += 1;
      for (final d in glyph.dots) {
        final c = x + d.c;
        final r = capRow + d.r;
        if (c < 0 || c >= cols || r < 0 || r >= rows) continue;
        final rect = flapRect(c, r);
        base.addRRect(RRect.fromRectAndRadius(rect, Radius.circular(rad)));
        final inset = pitch * 0.18;
        hot.addRRect(RRect.fromRectAndRadius(
          Rect.fromLTRB(rect.left + inset, rect.top + inset * 1.15, rect.right - inset, rect.bottom - inset * 1.15),
          Radius.circular(rad * 0.5),
        ));
      }
      x += glyph.width;
      any = true;
    }
    final res = _LegendPaths(base, hot);
    if (_legendCache.length > 900) _legendCache.clear();
    _legendCache[key] = res;
    return res;
  }

  static _MatrixBoard build({
    required Lyrics lyrics,
    required Size canvas,
    required double textScale,
    required bool preview,
    required bool reduceMotion,
  }) {
    final baseSize = preview
        ? math.min(canvas.width / 48, canvas.height / 36)
        : math.min(canvas.width / 44, canvas.height / 58);
    var pitch = (baseSize * (0.86 + 0.14 * textScale.clamp(0.6, 1.6))).clamp(2.0, 10.5).toDouble();
    if (reduceMotion) pitch *= 1.08;

    final maxW = canvas.width * (preview ? 0.92 : 0.90);
    final availH = canvas.height * (preview ? 0.92 : 0.88);

    // Very long words are clipped to a readable run of split-flap cells, so an
    // 80-character word or a tiny preview tile cannot starve the layout loop.
    final hardMaxCols = math.max(24, ((maxW - 8.0) / 2.0).floor());
    final maxWordCols = math.max(1, math.min(hardMaxCols - margin * 2 - 2, 96));

    // The longest single word dictates the minimum number of columns.
    var maxWordDots = 8;
    for (final line in lyrics.lines) {
      for (final w in line.words) {
        maxWordDots = math.max(maxWordDots, _wordDots(w.display, maxCols: maxWordCols).width);
      }
    }
    maxWordDots = math.min(maxWordDots, maxWordCols);

    var bestPitch = math.max(0.5, pitch);
    var bestBezel = 4.0;
    var bestCols = hardMaxCols;
    var bestRows = 1;
    var bestPlaced = <_PlacedLine>[];
    for (var attempt = 0; attempt < 32; attempt++) {
      final tryBezel = math.max(4.0, (pitch * 1.6).roundToDouble());
      final tryCols = math.max(1, ((maxW - tryBezel * 2) / pitch).floor());
      if (tryCols < maxWordDots + margin * 2 + 2) {
        pitch = math.max(0.5, pitch * 0.88);
        continue;
      }
      final wrapped = <_PlacedLine>[];
      var maxRows = 1;
      var fitsWords = true;
      for (var li = 0; li < lyrics.lines.length; li++) {
        final line = lyrics.lines[li];
        final words = <_WordDots>[];
        for (final w in line.words) {
          final wd = _wordDots(w.display, maxCols: maxWordCols);
          if (wd.width > tryCols - margin * 2) fitsWords = false;
          words.add(wd);
        }
        if (!fitsWords) break;
        final rowOf = _wrap(words.map((w) => w.width).toList(), tryCols - margin * 2);
        final lineRows = rowOf.isEmpty ? 1 : rowOf.last + 1;
        maxRows = math.max(maxRows, lineRows);
        wrapped.add(_PlacedLine(lineIndex: li, rows: rowOf, rowCount: lineRows, line: line));
      }
      if (!fitsWords) {
        pitch = math.max(0.5, pitch * 0.88);
        continue;
      }
      final slots = maxRows.clamp(1, 8);
      final tryLyricRows = slots * slotStride + 1;
      final tryRows = headerRows + tryLyricRows + footerRows;
      final h = tryRows * pitch + tryBezel * 2;
      bestPitch = pitch;
      bestBezel = tryBezel;
      bestCols = tryCols;
      bestRows = tryRows;
      bestPlaced = wrapped;
      if (h <= availH || attempt == 31 || pitch <= 0.5) break;
      pitch = math.max(0.5, pitch * 0.9);
    }
    final bezel = bestBezel;
    final cols = bestCols;
    final rows = bestRows;
    final placed = bestPlaced;
    pitch = bestPitch;

    final ww = cols * pitch;
    final wh = rows * pitch;
    final cx = canvas.width / 2;
    final cy = canvas.height / 2;
    final window = Rect.fromLTWH((cx - ww / 2).roundToDouble(), (cy - wh / 2).roundToDouble(), ww, wh);
    final frame = window.inflate(bezel);
    final originX = window.left + pitch / 2;
    final originY = window.top + pitch / 2;

    final lyricRows = rows - headerRows - footerRows;
    for (final pl in placed) {
      final words = <_WordDots>[];
      for (final w in pl.line.words) {
        words.add(_wordDots(w.display, maxCols: maxWordCols));
      }
      final nRows = pl.rowCount;
      final block = nRows * slotStride - 1;
      final top = headerRows + ((lyricRows - block) / 2).floor() + 1;
      final rowWidth = List<int>.filled(nRows, 0);
      for (var i = 0; i < words.length; i++) {
        rowWidth[pl.rows[i]] += (rowWidth[pl.rows[i]] > 0 ? wordGap : 0) + words[i].width;
      }
      final x = rowWidth.map((w) => ((cols - w) / 2).floor()).toList();
      final placedWords = <_PlacedWord>[];
      for (var i = 0; i < pl.line.words.length; i++) {
        final r = pl.rows[i];
        placedWords.add(_PlacedWord(
          wordIndex: i,
          word: pl.line.words[i],
          col: x[r],
          row: top + r * slotStride,
          width: words[i].width,
          dots: words[i].dots,
        ));
        x[r] += words[i].width + wordGap;
      }
      pl.words = placedWords;
    }

    return _MatrixBoard(
      lyrics: lyrics,
      canvas: canvas,
      textScale: textScale,
      preview: preview,
      reduceMotion: reduceMotion,
      pitch: pitch,
      cols: cols,
      rows: rows,
      originX: originX,
      originY: originY,
      window: window,
      frame: frame,
      bezel: bezel,
      lines: placed,
    );
  }

  Rect flapRect(int col, int row) {
    final cx = originX + col * pitch;
    final cy = originY + row * pitch;
    final w = pitch * 0.78;
    final h = pitch * 0.72;
    return Rect.fromCenter(center: Offset(cx, cy), width: w, height: h);
  }

  static double scanDuration(List<LyricLine> lines, int i) {
    if (i <= 0) return 0.3;
    final prev = lines[i - 1];
    if (prev.words.isEmpty) return 0.3;
    final last = prev.words.last;
    return math.min(0.3, math.max(0.06, (lines[i].start - last.start) * 0.5));
  }

  Map<int, _BoardClaim> claims(double t) {
    final newest = _lineAt(t, 0.3);
    if (newest < 0) return const {};
    final out = <int, _BoardClaim>{};
    for (var li = math.max(0, newest - 2); li <= newest; li++) {
      final line = lyrics.lines[li];
      final d = scanDuration(lyrics.lines, li);
      final pl = lines[li];
      for (final pw in pl.words!) {
        final word = pw.word;
        final n = math.max(pw.width, 1);
        final dur = math.max(word.end - word.start, 0.1);
        for (final dot in pw.dots) {
          final bc = pw.col + dot.c;
          final br = pw.row + dot.r;
          if (bc < 0 || bc >= cols || br < 0 || br >= rows) continue;
          final frac = n <= 2 ? 0.0 : math.max(0, dot.c - 1) / (n - 2);
          final wordOn = word.start + frac * dur * 0.92;
          final scanOn = line.start - d + d * (bc + 1) / cols;
          out[br * cols + bc] = _BoardClaim(
            on: math.max(wordOn, scanOn),
            off: line.end,
            line: li,
          );
        }
      }
    }
    return out;
  }

  int _lineAt(double t, double lead) {
    var lo = 0, hi = lyrics.lines.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (lyrics.lines[mid].start - lead <= t) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo - 1;
  }

  static _WordDots _wordDots(String text, {int? maxCols}) {
    final dots = <_Dot>[];
    var x = 0, any = false;
    for (final rune in text.runes) {
      final ch = String.fromCharCode(rune);
      if (ch.trim().isEmpty) continue;
      final glyph = _pixelGlyph(ch);
      if (any) x += letterGap;
      for (final d in glyph.dots) {
        dots.add(_Dot(x + d.c, d.r));
      }
      x += glyph.width;
      any = true;
    }
    if (maxCols != null && x > maxCols) {
      final clipped = dots.where((d) => d.c < maxCols).toList();
      return _WordDots(maxCols, clipped);
    }
    return _WordDots(x, dots);
  }

  static List<int> _wrap(List<int> widths, int cols) {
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
}

class _BoardClaim {
  const _BoardClaim({required this.on, required this.off, required this.line});
  final double on;
  final double off;
  final int line;
}

class _PlacedLine {
  _PlacedLine({required this.lineIndex, required this.rows, required this.rowCount, required this.line});
  final int lineIndex;
  final List<int> rows;
  final int rowCount;
  final LyricLine line;
  List<_PlacedWord>? words;
}

class _PlacedWord {
  _PlacedWord({
    required this.wordIndex,
    required this.word,
    required this.col,
    required this.row,
    required this.width,
    required this.dots,
  });
  final int wordIndex;
  final LyricWord word;
  final int col;
  final int row;
  final int width;
  final List<_Dot> dots;
}

class _Dot {
  const _Dot(this.c, this.r);
  final int c;
  final int r;
}

class _WordDots {
  const _WordDots(this.width, this.dots);
  final int width;
  final List<_Dot> dots;
}

class _PixelGlyph {
  const _PixelGlyph(this.width, this.dots);
  final int width;
  final List<_Dot> dots;
}

_PixelGlyph _parseGlyph(String spec) {
  final rows = spec.split('/');
  final dots = <_Dot>[];
  var width = 0;
  for (var r = 0; r < rows.length; r++) {
    final row = rows[r];
    if (row.length > width) width = row.length;
    for (var c = 0; c < row.length; c++) {
      if (row[c] == '#') dots.add(_Dot(c, r));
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

const _accentBase = <String, String>{
  'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a',
  'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e',
  'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i',
  'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o',
  'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u',
  'ñ': 'n', 'ç': 'c', 'ý': 'y', 'ÿ': 'y', 'ß': 'b',
  'À': 'A', 'Á': 'A', 'Â': 'A', 'Ã': 'A', 'Ä': 'A', 'Å': 'A',
  'È': 'E', 'É': 'E', 'Ê': 'E', 'Ë': 'E',
  'Ì': 'I', 'Í': 'I', 'Î': 'I', 'Ï': 'I',
  'Ò': 'O', 'Ó': 'O', 'Ô': 'O', 'Õ': 'O', 'Ö': 'O',
  'Ù': 'U', 'Ú': 'U', 'Û': 'U', 'Ü': 'U',
  'Ñ': 'N', 'Ç': 'C', 'Ý': 'Y',
  '’': "'", '‘': "'", '`': "'", '´': "'",
  '“': '"', '”': '"', '„': '"', '‐': '-',
};

final Map<String, _PixelGlyph> _glyphCache = {
  for (final e in _glyphSpecs.entries) e.key: _parseGlyph(e.value),
};

_PixelGlyph _pixelGlyph(String ch) {
  final direct = _glyphCache[ch];
  if (direct != null) return direct;
  final base = _accentBase[ch];
  if (base != null) return _glyphCache[base] ?? _glyphCache['?']!;
  return _glyphCache['?']!;
}

Color _mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;

double _clamp01(double x) => x.clamp(0.0, 1.0);

double _easeOutBack(double t) {
  const s = 1.70158;
  final u = _clamp01(t);
  final x = u * u * (2 - u) - 1;
  return 1 + x * x * ((s + 1) * x + s);
}

double _hash3(int a, int b, int c) {
  var z = 0x9E3779B9 ^ (a * 0x85EBCA6B) ^ (b * 0xC2B2AE35) ^ (c * 0x27D4EB2F);
  z = (z ^ (z >> 15)) * 0x2C1B3C6D;
  z = (z ^ (z >> 12)) * 0x297A2D39;
  z = z ^ (z >> 15);
  final x = z & 0x7fffffff;
  return x / 0x7fffffff;
}
