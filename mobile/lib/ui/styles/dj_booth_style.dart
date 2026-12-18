// ignore_for_file: library_private_types_in_public_api
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../color_utils.dart';
import 'effect_stage.dart';
import 'fx_kit.dart';
import 'mac_kit.dart';

/// DJ Booth, ported from DJBoothStyle.swift: the view from behind the decks in a packed club. A
/// backlit lyric screen hangs above the booth; a crowd jumps to a steady beat; the DJ pumps the mix
/// over two decks and a glowing mixer while lasers, spotlights, speaker stacks and confetti keep
/// the room alive. Every movement is closed-form in song time.
class DJBoothStage extends StatelessWidget {
  const DJBoothStage({super.key, required this.args});
  final EffectStageArgs args;

  @override
  Widget build(BuildContext context) => MacStyleStage<DJBoothPrepared>(style: const DJBoothStyle(), args: args);
}

class _Person {
  _Person(this.x, this.baseY, this.height, this.width, this.phase, this.amp, this.lean, this.armPhase, this.armSway, this.arms, this.row, this.hat, this.light,
      this.tint);
  final double x, baseY, height, width, phase, amp, lean, armPhase, armSway;
  final int arms, row;
  final bool hat, light;
  final double tint;
}

class _Confetti {
  _Confetti(this.x, this.phase, this.fall, this.drift, this.size, this.spin, this.phaseSpin, this.color);
  final double x, phase, fall, drift, size, spin, phaseSpin;
  final int color;
}

class _Beam {
  _Beam(this.x, this.sweep, this.spread, this.phase, this.speed, this.color, this.width);
  final double x, sweep, spread, phase, speed;
  final int color;
  final double width;
}

class _Laser {
  _Laser(this.originX, this.originY, this.angle, this.sweep, this.phase, this.speed, this.color, this.width);
  final double originX, originY, angle, sweep, phase, speed;
  final int color;
  final double width;
}

class _Pal {
  _Pal(MacEnv env) {
    final h = env.colors.highlight.alpha(1);
    final second = env.colors.secondary.alpha(1);
    final shadow = env.album?.shadow ?? const RGBA(0.04, 0.025, 0.08);
    final surface = env.album?.surface ?? const RGBA(0.07, 0.05, 0.11);
    final albumLight = env.album?.light ?? const RGBA(0.55, 0.50, 0.62);
    final mx = math.max(h.r, math.max(h.g, h.b)), mn = math.min(h.r, math.min(h.g, h.b));
    final sat = mx > 0 ? (mx - mn) / mx : 0.0;
    hot = sat < 0.18 ? const RGBA(1.0, 0.20, 0.62) : h.saturated(0.66, value: 1);
    cyan = h.hueShifted(0.42).saturated(0.66, value: 1).mix(second.saturated(0.45, value: 1), 0.36);
    violet = h.hueShifted(0.70).saturated(0.60, value: 1).mix(hot, 0.10);
    warm = h.hueShifted(-0.08).saturated(0.42, value: 1).mix(const RGBA(1.0, 0.86, 0.62), 0.30);
    soft = second.mix(albumLight, 0.35).mix(white, 0.15);
    bgTop = shadow.mix(const RGBA(0.025, 0.018, 0.045), 0.42).alpha(1).opaque;
    bgMid = shadow.mix(surface, 0.60).mix(hot, 0.10).opaque;
    bgBottom = shadow.mix(surface, 0.35).mix(hot, 0.13).mix(cyan, 0.05).opaque;
    crowdFar = shadow.mix(surface, 0.30).mix(albumLight, 0.22).mix(h, 0.32).mix(second, 0.14).opaque;
    crowdMid = shadow.mix(surface, 0.42).mix(h, 0.24).mix(second, 0.22).mix(albumLight, 0.10).opaque;
    crowdNear = shadow.mix(const RGBA(0.012, 0.010, 0.020), 0.30).mix(h, 0.14).mix(second, 0.14).opaque;
    crowdAccent = h;
    crowdSecond = second.mix(albumLight, 0.12);
    crowdLight = albumLight.mix(const RGBA(1, 1, 1), 0.20).mix(h, 0.10);
    crowdDeep = shadow.mix(const RGBA(0.010, 0.008, 0.015), 0.45).mix(h, 0.08);
    jacketTop = shadow.mix(surface, 0.46).mix(hot, 0.08);
    jacketBottom = shadow.mix(const RGBA(0.015, 0.012, 0.024), 0.45);
  }
  late final RGBA hot, cyan, violet, warm, soft;
  final RGBA white = const RGBA(1.0, 0.97, 0.95);
  late final RGBA bgTop, bgMid, bgBottom, crowdFar, crowdMid, crowdNear, crowdAccent, crowdSecond, crowdLight, crowdDeep, jacketTop, jacketBottom;
  final RGBA deskTop = const RGBA(0.13, 0.10, 0.17), deskBottom = const RGBA(0.035, 0.025, 0.06);
  final RGBA metalTop = const RGBA(0.25, 0.23, 0.30), metalBottom = const RGBA(0.075, 0.065, 0.10), metalDark = const RGBA(0.035, 0.032, 0.048);
  final RGBA screenTop = const RGBA(0.035, 0.028, 0.07), screenBottom = const RGBA(0.018, 0.014, 0.040);
  final RGBA bezelTop = const RGBA(0.19, 0.17, 0.24), bezelBottom = const RGBA(0.055, 0.045, 0.075);
}

extension on RGBA {
  RGBA get opaque => RGBA(r, g, b, 1);
}

class _DJ {
  _DJ(this.beat, this.hit, this.energy, this.drop, this.dropLift, this.groove, this.motion, this.beatPhase, this.move, this.accentL, this.accentR, this.bodySway,
      this.bodyLean, this.headTilt, this.headSway);
  final double beat, hit, energy, drop, dropLift, groove, motion, beatPhase;
  final int move;
  final double accentL, accentR, bodySway, bodyLean, headTilt, headSway;
}

class DJBoothPrepared {
  DJBoothPrepared(this.layout, this.people, this.confetti, this.beams, this.lasers, this.pal, this.crowdRows, this.crowdTints, this.rowHeights, this.unit);
  final EffectLayout layout;
  final List<_Person> people;
  final List<_Confetti> confetti;
  final List<_Beam> beams;
  final List<_Laser> lasers;
  final _Pal pal;
  final List<RGBA> crowdRows, crowdTints;
  final List<double> rowHeights;
  final double unit;
  ui.Image? ledPlate;
}

const _clear = Color(0x00000000);

/// The laid-out crowd, for tests: how many people, depth rows, and the share with raised arms.
@visibleForTesting
({int people, int rows, double raised}) debugDJCrowd(EffectStageArgs args) {
  final p = const DJBoothStyle().prepare(MacTimeline.of(args.lyrics, args.duration ?? (args.lyrics.lines.isEmpty ? 0.0 : args.lyrics.lines.last.end + 4)), MacEnv.of(args));
  final raised = p.people.isEmpty ? 0.0 : p.people.where((q) => q.arms > 0).length / p.people.length;
  return (people: p.people.length, rows: p.people.map((q) => q.row).toSet().length, raised: raised);
}
Color _black(double a) => Color.fromRGBO(0, 0, 0, a.clamp(0.0, 1.0));
Color _white(double a) => Color.fromRGBO(255, 255, 255, a.clamp(0.0, 1.0));
Shader _lin(Offset a, Offset b, List<Color> c, [List<double>? s]) =>
    ui.Gradient.linear(a, b, c, s ?? [for (var i = 0; i < c.length; i++) c.length == 1 ? 0.0 : i / (c.length - 1)]);
RRect _rr(Rect r, double radius) => RRect.fromRectAndRadius(r, Radius.circular(radius));
double _lerp(double a, double b, double t) => a + (b - a) * t;

class DJBoothStyle extends MacStyle<DJBoothPrepared> {
  const DJBoothStyle();

  @override
  String get id => 'djBooth';

  static const bpm = 124.0, enterLead = 1.7, exitTail = 1.6;

  @override
  DJBoothPrepared prepare(MacTimeline tl, MacEnv env) {
    final W = env.W, H = env.H;
    final u = math.max(math.min(math.min(W / 1512, H / 560), 1.25), 0.16);
    final full = env.fullScreen;
    final pal = _Pal(env);
    final layout = EffectLayout.build(tl, env, FxOptions(baseSize: full ? 46 : 36.5, wrap: 0.68, lineSpacing: 1.16));
    const top = 0.0;
    final availH = H - top;
    final rng = SeededRandom(env.seed, 0xD1B007);
    final density = env.lowPower ? 0.55 : (full ? 0.74 : 0.70);
    final divisors = full ? const [44.0, 50, 57, 64, 72] : const [47.0, 54, 61, 69, 78];
    final baseRows = full ? const [0.37, 0.43, 0.495, 0.56, 0.63] : const [0.38, 0.44, 0.505, 0.575, 0.65];
    final heightRows = full ? const [0.21, 0.232, 0.256, 0.28, 0.305] : const [0.22, 0.243, 0.268, 0.295, 0.325];
    final people = <_Person>[];
    final rowHeights = <double>[];
    const previewCap = 80;
    for (var row = 0; row < baseRows.length; row++) {
      rowHeights.add(availH * heightRows[row]);
      final divisor = math.max(20.0, divisors[row] * math.max(u, 0.7));
      final n = math.max(7, (W / divisor * density).floor());
      for (var i = 0; i < n; i++) {
        final slot = i + rng.range(-0.38, 0.38);
        final x = (slot + 0.5) / n * W;
        final h = availH * heightRows[row] * rng.range(0.93, 1.07);
        final baseY = top + availH * baseRows[row] + rng.range(-0.014, 0.014) * availH;
        if (!full && people.length >= previewCap) break;
        final jumper = rng.unit() < 0.34;
        final raises = rng.unit() < 0.30;
        final width = h * rng.range(0.42, 0.52);
        final phase = rng.range(-0.30, 0.30);
        final amp = h * (jumper ? rng.range(0.055, 0.085) : rng.range(0.018, 0.032));
        final lean = h * rng.range(0.018, 0.045);
        final armPhase = rng.range(0, 6.283);
        final armSway = rng.range(0.45, 1.0);
        final arms = raises ? (rng.unit() < 0.45 ? 2 : 1) : 0;
        final hat = rng.unit() < 0.24;
        final light = raises && rng.unit() < 0.30;
        people.add(_Person(x, baseY, h, width, phase, amp, lean, armPhase, armSway, arms, row, hat, light, rng.unit()));
      }
    }
    final confetti = <_Confetti>[];
    final confettiCount = env.lowPower ? 12 : (env.reduceMotion ? 14 : (full ? 38 : 30));
    for (var i = 0; i < confettiCount; i++) {
      final x = rng.range(0, W), phase = rng.unit(), fall = rng.range(0.022, 0.062), drift = rng.range(-16, 16);
      final size = rng.range(2.6, 7.0) * math.max(u, 0.7), spin = rng.range(0.8, 2.8), phaseSpin = rng.range(0, 6.283);
      confetti.add(_Confetti(x, phase, fall, drift, size, spin, phaseSpin, i % 3));
    }
    final beams = <_Beam>[];
    final beamCount = env.lowPower ? 3 : (full ? 6 : 5);
    for (var i = 0; i < beamCount; i++) {
      final f = (i + 0.5) / beamCount;
      final sweep = W * rng.range(0.10, 0.22), spread = W * rng.range(0.09, 0.16), phase = rng.range(0, 6.283), speed = rng.range(0.32, 0.62);
      beams.add(_Beam(W * (0.07 + 0.86 * f), sweep, spread, phase, speed, i % 3, math.max(6, 12 * u)));
    }
    final lasers = <_Laser>[];
    for (var i = 0; i < (env.lowPower ? 4 : 8); i++) {
      final side = i.isEven ? -1.0 : 1.0;
      final angle = side * rng.range(0.08, 0.52), sweep = rng.range(0.18, 0.44), phase = rng.range(0, 6.283), speed = rng.range(0.38, 0.72);
      lasers.add(_Laser(W * 0.5 + side * W * 0.06, top + availH * 0.28, angle, sweep, phase, speed, i % 3, math.max(0.8, 1.25 * u)));
    }
    final night = pal.bgBottom.mix(const RGBA(0.012, 0.010, 0.022), 0.5);
    final crowdRows = [
      pal.crowdFar.mix(night, 0.68),
      pal.crowdFar.mix(pal.crowdMid, 0.6).mix(night, 0.74),
      pal.crowdMid.mix(pal.crowdNear, 0.4).mix(night, 0.79),
      pal.crowdNear.mix(night, 0.83),
      pal.crowdNear.mix(pal.crowdDeep, 0.48).mix(night, 0.87),
    ];
    final crowdTints = [
      pal.crowdAccent,
      pal.crowdSecond,
      pal.crowdLight,
      pal.crowdAccent.mix(pal.crowdSecond, 0.45),
      pal.crowdSecond.mix(pal.crowdLight, 0.35),
      pal.crowdAccent.mix(pal.crowdLight, 0.35),
    ];
    final prepared = DJBoothPrepared(layout, people, confetti, beams, lasers, pal, crowdRows, crowdTints, rowHeights, u);
    prepared.ledPlate = _ledPlate(_screenInner(_screenRect(W, H, u, top, full), u), u);
    return prepared;
  }

  static Rect _screenRect(double W, double H, double u, double top, bool full) {
    final availH = H - top;
    final sw = math.min(W * 0.84, 1260.0 * math.max(0.75, u));
    final sh = full ? math.min(availH * 0.36, 360.0 * math.max(u, 0.6)) : math.min(availH * 0.335, 198.0 * math.max(u, 0.6));
    return Rect.fromLTWH((W - sw) / 2, top + availH * 0.045, sw, sh);
  }

  static Rect _screenInner(Rect r, double u) => r.deflate(math.max(3, 5.0 * math.max(u, 0.72)));

  /// The LED dot grid over the inner glass, rasterized once in the inner rect's own coordinates.
  static ui.Image? _ledPlate(Rect inner, double u) {
    if (inner.width <= 2 || inner.height <= 2) return null;
    final scale = math.min(2.0, 4096.0 / math.max(inner.width, inner.height));
    final pxW = math.max(1, (inner.width * scale).round()), pxH = math.max(1, (inner.height * scale).round());
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.scale(pxW / inner.width, pxH / inner.height);
    final dots = Path();
    final stepX = math.max(5.0, 7.0 * math.max(u, 0.65)), stepY = math.max(4.0, 5.5 * math.max(u, 0.65));
    for (var ly = stepY * 0.5; ly < inner.height; ly += stepY) {
      for (var lx = stepX * 0.5; lx < inner.width; lx += stepX) {
        dots.addOval(Rect.fromCircle(center: Offset(lx, ly), radius: 0.45));
      }
    }
    c.drawPath(dots, Paint()..color = _black(0.16));
    final pic = rec.endRecording();
    final img = pic.toImageSync(pxW, pxH);
    pic.dispose();
    return img;
  }

  @override
  FrameDemand demand(DJBoothPrepared p, double t, MacEnv env) {
    final lines = p.layout.lines;
    if (lines.isEmpty) return const FrameIdle(null);
    final first = lines.map((l) => l.start).reduce(math.min);
    final lastEnd = lines.map((l) => l.end).reduce(math.max);
    if (t < first - enterLead) return FrameIdle(first - enterLead);
    if (t > lastEnd + exitTail) return const FrameIdle(null);
    if (env.reduceMotion) return const FrameAnimating(30);
    return FrameAnimating(env.lowPower ? 60 : 120);
  }

  @override
  void paint(Canvas canvas, Size size, DJBoothPrepared p, double t, MacEnv env) {
    final W = size.width, H = size.height, u = p.unit, pal = p.pal;
    final full = env.fullScreen;
    const top = 0.0;
    final availH = H - top;
    final motion = env.reduceMotion ? 0.22 : 1.0;
    final beats = t * (bpm / 60.0);
    final beatPhase = beats * 2 * math.pi;
    final lyric = math.min(EffectTiming.energy(p.layout, t, decay: 0.28), 1.5);
    final beat = 0.5 + 0.5 * math.sin(beatPhase);
    final hit = math.pow(beat, 2.4).toDouble();
    final energy = lyric;
    final intensity = (0.72 + 0.42 * energy) * (env.lowPower ? 0.8 : 1.0);
    final cx = W * 0.5;
    final deskTop = top + availH * 0.80;
    final k = math.max(u, 0.78) * (full ? 1.10 : 1.0);
    final phrasePos = beats.remainder(16);
    final phraseIdx = (beats / 16).floor();
    final phraseDrop = phrasePos < 3.2 ? smoothstep(0, 0.05, phrasePos) * math.exp(-math.max(0, phrasePos - 0.06) / 0.62) : 0.0;
    final energyDrop = smoothstep(0.64, 1.28, energy) * 0.60;
    final drop = math.min(1.0, math.max(phraseDrop, math.max(energyDrop, hit * 0.12 * (0.4 + 0.6 * energy))));
    final groove = motion * (0.42 + 0.58 * math.min(1, energy + 0.18));
    final move = ((phraseIdx % 4) + 4) % 4;
    final beatNum = beats.floor();
    final beatInBar = ((beatNum % 4) + 4) % 4;
    final barIdx = (beats / 4.0).floor();
    final accentR = beatInBar == 3 && (barIdx + move) % 2 == 0 ? hit : 0.0;
    final accentL = beatInBar == 1 && (barIdx + move) % 2 == 1 ? hit : 0.0;
    final dropLift = smoothstep(0.06, 0.40, drop) * motion;
    final swayPhase = beatPhase * 0.5;
    final bodySway = motion * k * (math.sin(swayPhase) * (2.0 + 5.2 * groove) + math.sin(beatPhase * 2.0) * 2.6 * drop + (move == 2 ? math.sin(swayPhase * 0.5) * 3.0 : 0));
    final bodyLean = motion * (math.sin(swayPhase + 0.5) * (0.022 + 0.048 * groove) + math.sin(beatPhase * 2.0) * 0.052 * drop + (move == 3 ? math.sin(swayPhase) * 0.040 : 0));
    final headTilt = motion *
        (math.sin(swayPhase + 0.9) * (0.055 + 0.105 * groove) +
            math.sin(beatPhase + 0.35) * 0.075 * (0.30 + hit) +
            drop * math.sin(beatPhase * 2.0 + 0.3) * 0.115 +
            (move == 1 ? math.sin(beatPhase * 0.5) * 0.045 : 0));
    final headSway = motion * k * (math.sin(swayPhase + 1.1) * (1.4 + 3.4 * groove) + hit * 1.1 * math.sin(beatPhase) + drop * math.sin(beatPhase * 2.0) * 3.2);
    final dj = _DJ(beat, hit, energy, drop, dropLift, groove, motion, beatPhase, move, accentL, accentR, bodySway, bodyLean, headTilt, headSway);

    final all = Offset.zero & size;
    canvas.drawRect(all, Paint()..shader = _lin(Offset.zero, Offset(0, H), [pal.bgTop.color, pal.bgMid.color, pal.bgBottom.color]));
    canvas.drawRect(all,
        Paint()..shader = macRadial(Offset(cx, top + availH * 0.32), 0, math.max(W, H) * 0.62, [pal.hot.alpha(0.20 * intensity).color, pal.violet.alpha(0.10 * intensity).color, _clear]));
    canvas.drawRect(all, Paint()..shader = macRadial(Offset(W * 0.78, top + availH * 0.58), 0, math.max(W, H) * 0.42, [pal.cyan.alpha(0.09 * intensity).color, _clear]));
    final screenRect = _screenRect(W, H, u, top, full);
    _drawSideLights(canvas, p, t, beat, hit, intensity, screenRect, env, W, H);
    _drawBeams(canvas, p, t, top, availH, motion, intensity);
    _drawLasers(canvas, p, t, motion, intensity, H);
    _drawSpeakers(canvas, p, availH, deskTop, screenRect, beat, motion, W);
    _drawCrowd(canvas, p, beatPhase, beat, hit, energy, motion);
    _drawConfetti(canvas, p, t, motion, screenRect, W, H);
    final headY = math.max(screenRect.bottom + 66 * k, deskTop - availH * 0.19);
    final hs = math.max(12.0, H * 0.046);
    final doubleTime = 0.5 + 0.5 * math.sin(beatPhase * 2.0).abs();
    final bob = ((0.55 + beat) * 3.4 + hit * 3.4 + drop * (5.0 + 3.5 * doubleTime) + accentR * 1.5) * k * motion;
    final djHeadY = headY - bob;
    _drawDJBody(canvas, p, cx, djHeadY, hs, deskTop, dj, accentR, accentL);
    _drawDesk(canvas, p, cx, deskTop, H, W, k, t, beat, intensity);
    final deckOffset = math.min(W * 0.215, 330 * k);
    final deckW = math.min(W * 0.105, 150 * k);
    final deckH = math.min(availH * 0.145, 82 * k);
    final mixerW = math.min(W * 0.14, 190 * k);
    final mixerH = math.min(availH * 0.105, 62 * k);
    _drawDeck(canvas, cx - deckOffset, deskTop, deckW, deckH, -1, t, beat, hit, motion, p, H);
    _drawDeck(canvas, cx + deckOffset, deskTop, deckW, deckH, 1, t, beat, hit, motion, p, H);
    _drawMixer(canvas, cx, deskTop, mixerW, mixerH, t, beat, hit, intensity, motion, p, H);
    _drawDJArms(canvas, p, cx, djHeadY, hs, deskTop, cx - deckOffset, cx + deckOffset, deckW, deckH, deckOffset, k, dj);
    if (drop > 0.03) {
      final flash = math.min(0.22, 0.16 * drop * motion);
      canvas.drawRect(Rect.fromLTWH(0, top, W, H - top),
          Paint()..shader = macRadial(Offset(cx, top + availH * 0.58), 0, math.max(W, H) * 0.72, [pal.hot.alpha(flash).color, pal.cyan.alpha(flash * 0.45).color, _clear]));
    }
    _drawScreen(canvas, p, t, env, screenRect, beat, beatPhase, motion, intensity, W);
  }

  // MARK: - Back wall, lights and speakers

  void _drawSideLights(Canvas canvas, DJBoothPrepared p, double t, double beat, double hit, double intensity, Rect screenRect, MacEnv env, double W, double H) {
    final u = p.unit, pal = p.pal;
    const top = 0.0;
    final availH = H - top;
    final deskTop = top + availH * 0.80;
    final tubeW = math.max(3.0, 5.0 * math.max(u, 0.6));
    final sides = [(W * 0.018, pal.cyan), (W * 0.982 - tubeW, pal.hot), (screenRect.left - 14 * u, pal.violet), (screenRect.right + 9 * u, pal.cyan)];
    for (var si = 0; si < sides.length; si++) {
      final (tx, color) = sides[si];
      const segs = 16;
      final y0 = screenRect.top + 4 * u;
      final span = math.min(deskTop - y0 - 20 * u, availH * 0.58);
      if (span <= 20) continue;
      final step = span / segs;
      for (var i = 0; i < segs; i++) {
        final frac = i / math.max(segs - 1, 1);
        final wave = 0.5 + 0.5 * math.sin(t * (1.6 + 0.25 * si) - frac * 5.0 + si);
        final lit = 0.22 + 0.75 * wave * wave * (0.55 + 0.45 * beat);
        final h = math.max(1.5, step * 0.56);
        canvas.drawRRect(_rr(Rect.fromLTWH(tx, y0 + i * step, tubeW, h), tubeW * 0.45), Paint()..color = color.alpha(0.55 * lit * intensity).color);
      }
      final halo = Rect.fromLTWH(tx - tubeW * 1.6, y0, tubeW * 4.2, span);
      canvas.drawRRect(_rr(halo, tubeW * 2), Paint()..shader = _lin(Offset(halo.center.dx, y0), Offset(halo.center.dx, y0 + span), [color.alpha(0.10 * intensity).color, _clear]));
    }
    canvas.drawLine(Offset(0, top + 10 * u), Offset(W, top + 10 * u), macStroke(pal.metalTop.alpha(0.22).color, math.max(1, 2 * u)));
    for (var i = 0; i < 12; i++) {
      final glow = 0.30 + 0.55 * hit * intensity;
      canvas.drawCircle(Offset(W * (i + 0.5) / 12, top + 10 * u), math.max(1, 2.1 * u), Paint()..color = (i.isEven ? pal.hot : pal.cyan).alpha(glow).color);
    }
    if (!env.fullScreen) {
      final h = top + availH * 0.16;
      canvas.drawRect(Rect.fromLTWH(0, 0, W, h), Paint()..shader = _lin(Offset.zero, Offset(0, h), [_black(0.35), _clear]));
    }
  }

  static RGBA _beamColor(int idx, _Pal pal) => switch (idx % 3) { 0 => pal.hot, 1 => pal.cyan, _ => pal.violet };

  void _drawBeams(Canvas canvas, DJBoothPrepared p, double t, double top, double availH, double motion, double intensity) {
    final pal = p.pal;
    final originY = top + availH * 0.02, floorY = top + availH * 0.92;
    for (final beam in p.beams) {
      final sway = math.sin(t * beam.speed + beam.phase) * beam.sweep * (0.35 + 0.65 * motion);
      final target = beam.x + sway;
      final sway2 = math.cos(t * beam.speed * 0.7 + beam.phase * 1.7) * beam.spread * 0.25 * motion;
      final color = _beamColor(beam.color, pal);
      final w0 = math.max(1.5, beam.width * 0.18);
      final spread = beam.spread * (0.86 + 0.14 * math.sin(t * 0.7 + beam.phase));
      final path = Path()
        ..moveTo(beam.x - w0, originY)
        ..lineTo(beam.x + w0, originY)
        ..lineTo(target + spread + sway2, floorY)
        ..lineTo(target - spread + sway2, floorY)
        ..close();
      canvas.drawPath(
          path,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = _lin(Offset(beam.x, originY), Offset(target, floorY), [color.alpha(0.20 * intensity).color, color.alpha(0.055 * intensity).color, _clear]));
    }
  }

  void _drawLasers(Canvas canvas, DJBoothPrepared p, double t, double motion, double intensity, double H) {
    final pal = p.pal;
    for (final laser in p.lasers) {
      final ang = laser.angle + math.sin(t * laser.speed + laser.phase) * laser.sweep * (0.35 + 0.65 * motion);
      final len = H * 0.95;
      final start = Offset(laser.originX, laser.originY);
      final end = Offset(laser.originX + math.sin(ang) * len, laser.originY + math.cos(ang) * len * 0.72);
      final c = _beamColor(laser.color, pal);
      canvas.drawLine(
          start,
          end,
          macStroke(_clear, laser.width, cap: StrokeCap.round)
            ..blendMode = BlendMode.plus
            ..shader = _lin(start, end, [c.alpha(0.34 * intensity).color, c.alpha(0.03).color]));
      canvas.drawCircle(start, laser.width * 1.5,
          Paint()
            ..blendMode = BlendMode.plus
            ..color = c.alpha(0.75 * intensity).color);
    }
  }

  void _drawSpeakers(Canvas canvas, DJBoothPrepared p, double availH, double deskTop, Rect screenRect, double beat, double motion, double W) {
    final u = p.unit, pal = p.pal;
    final spW = math.min(W * 0.062, 96.0 * math.max(u, 0.75));
    final spTop = screenRect.bottom + availH * 0.055;
    final spBottom = deskTop + availH * 0.02;
    final spH = math.max(40.0, spBottom - spTop);
    final pulse = 1 + 0.055 * beat * motion;
    for (final (side, x) in [(-1.0, screenRect.left - spW - 24 * u), (1.0, screenRect.right + 24 * u)]) {
      final rect = Rect.fromLTWH(x, spTop, spW, spH);
      final radius = math.max(4.0, spW * 0.10);
      canvas.drawRRect(_rr(rect.shift(Offset(0, 4 * u)), radius), Paint()..color = _black(0.35));
      canvas.drawRRect(_rr(rect, radius), Paint()..shader = _lin(Offset(x, spTop), Offset(x + spW, spTop + spH), [pal.metalTop.mix(pal.metalDark, 0.45).color, pal.metalDark.color]));
      canvas.drawRRect(_rr(rect, radius), macStroke(_white(0.12), math.max(0.7, 1 * u)));
      final inset = spW * 0.12;
      final cX = rect.center.dx;
      final tweeterR = spW * 0.16;
      final whistle = Offset(cX, spTop + spH * 0.14);
      canvas.drawCircle(whistle, tweeterR, Paint()..color = pal.metalDark.color);
      canvas.drawCircle(whistle, tweeterR, macStroke(pal.cyan.alpha(0.30 + 0.35 * beat).color, math.max(0.8, 1.2 * u)));
      final wooferR = (spW - inset * 2) * 0.43;
      for (var i = 0; i < 2; i++) {
        final cy = spTop + spH * (0.40 + 0.33 * i);
        final r = wooferR * pulse * (i == 1 ? 1.06 : 0.94);
        final center = Offset(cX, cy);
        canvas.drawCircle(center, r, Paint()..color = pal.metalDark.color);
        canvas.drawCircle(center, r * 0.78, Paint()..shader = macRadial(Offset(center.dx - r * 0.18, center.dy - r * 0.18), 0, r, [pal.metalBottom.color, pal.metalDark.color]));
        final ringColor = side < 0 ? pal.cyan : pal.hot;
        canvas.drawCircle(center, r * (0.96 + 0.06 * beat), macStroke(ringColor.alpha(0.22 + 0.45 * beat).color, math.max(1, 1.8 * u)));
        canvas.drawCircle(center, r * 0.22, Paint()..shader = macRadial(center, 0, r * 0.22, [pal.metalTop.color, pal.metalDark.color]));
      }
      canvas.drawCircle(Offset(rect.right - spW * 0.16, spTop + spH * 0.06), math.max(1.2, 2.0 * u), Paint()..color = (side < 0 ? pal.cyan : pal.hot).alpha(0.55 + 0.40 * beat).color);
    }
  }

  // MARK: - Crowd and confetti

  void _drawCrowd(Canvas canvas, DJBoothPrepared p, double beatPhase, double beat, double hit, double energy, double motion) {
    final pal = p.pal;
    final colors = p.crowdRows, tints = p.crowdTints;
    final rowsN = colors.length, tintsN = tints.length;
    if (p.people.isEmpty) return;
    final drive = math.min(energy, 1.35);
    final pulse = math.pow(0.5 + 0.5 * math.sin(beatPhase - 0.6), 2).toDouble();
    final flash = pulse * 0.6;
    final push = 0.75 + 0.25 * math.min(1, drive);
    final swayPhase = beatPhase * 0.25;
    var bodies = List.generate(tintsN, (_) => Path());
    var arms = List.generate(tintsN, (_) => Path());
    var hands = List.generate(tintsN, (_) => Path());
    final used = List.filled(tintsN, false), usedArms = List.filled(tintsN, false);
    var halo = Path(), bulb = Path(), bulbCore = Path();
    var anyBulb = false;

    void flush(int row) {
      final r = row.clamp(0, rowsN - 1);
      final rowK = rowsN > 1 ? 0.5 + 0.5 * r / (rowsN - 1) : 1.0;
      final rowH = r < p.rowHeights.length ? p.rowHeights[r] : 40.0;
      final bodyColors = List.filled(tintsN, const RGBA(0, 0, 0));
      final rimColors = List.filled(tintsN, const RGBA(0, 0, 0));
      final rimW = math.max(1.4, rowH * 0.036);
      for (var ti = 0; ti < tintsN; ti++) {
        if (!used[ti]) continue;
        final frac = tintsN > 1 ? ti / (tintsN - 1) : 0.0;
        final tintMix = (0.05 + 0.07 * (1 - frac)) * (0.70 + 0.30 * rowK);
        bodyColors[ti] = colors[r].mix(tints[ti], tintMix).mix(pal.crowdLight, 0.03 * drive + 0.05 * flash * rowK);
        rimColors[ti] = tints[ti].mix(pal.crowdLight, 0.28);
        final rimA = (0.22 + 0.34 * flash + 0.14 * drive) * (0.50 + 0.50 * rowK);
        canvas.drawPath(bodies[ti], macStroke(rimColors[ti].alpha(rimA).color, rimW, cap: StrokeCap.round, join: StrokeJoin.round));
      }
      for (var ti = 0; ti < tintsN; ti++) {
        if (used[ti]) canvas.drawPath(bodies[ti], Paint()..color = bodyColors[ti].color);
      }
      for (var ti = 0; ti < tintsN; ti++) {
        if (!usedArms[ti]) continue;
        final armColor = bodyColors[ti].mix(rimColors[ti], 0.06 + 0.12 * flash * rowK + 0.04 * drive);
        canvas.drawPath(arms[ti], macStroke(armColor.color, math.max(2, rowH * 0.066), cap: StrokeCap.round, join: StrokeJoin.round));
        canvas.drawPath(hands[ti], Paint()..color = armColor.color);
      }
      bodies = List.generate(tintsN, (_) => Path());
      arms = List.generate(tintsN, (_) => Path());
      hands = List.generate(tintsN, (_) => Path());
      used.fillRange(0, tintsN, false);
      usedArms.fillRange(0, tintsN, false);
      if (anyBulb) {
        canvas.drawPath(halo,
            Paint()
              ..blendMode = BlendMode.plus
              ..color = pal.crowdLight.alpha(0.035 + 0.035 * pulse).color);
        canvas.drawPath(bulb,
            Paint()
              ..blendMode = BlendMode.plus
              ..color = pal.crowdLight.alpha(0.10 + 0.08 * pulse).color);
        canvas.drawPath(bulbCore, Paint()..color = pal.white.alpha(0.95).color);
        halo = Path();
        bulb = Path();
        bulbCore = Path();
        anyBulb = false;
      }
    }

    var row = p.people.first.row;
    for (final person in p.people) {
      if (person.row != row) {
        flush(row);
        row = person.row;
      }
      final h = person.height, w = person.width;
      final nod = 0.5 + 0.5 * math.sin(beatPhase * 0.5 + person.phase * 1.4);
      final personal = math.pow(0.5 + 0.5 * math.sin(beatPhase - 0.6 + person.phase * 0.5), 2).toDouble();
      final jump = person.amp * motion * (0.22 * nod + 0.78 * personal * push);
      final sway = math.sin(swayPhase + person.phase * 1.4) * person.lean * (0.5 + 0.3 * math.min(1, drive)) * motion;
      final top = person.baseY - jump;
      final cx = person.x + sway;
      final headR = h * 0.160;
      final ti = (person.tint * (tintsN - 1) + 0.5).floor().clamp(0, tintsN - 1);
      final shoulderY = top + headR * 2.22;
      final body = Path()
        ..moveTo(cx - w * 0.56, top + h * 1.3)
        ..cubicTo(cx - w * 0.56, top + h * 0.72, cx - w * 0.55, shoulderY + h * 0.02, cx - w * 0.50, shoulderY + h * 0.10)
        ..quadraticBezierTo(cx - w * 0.36, shoulderY - h * 0.04, cx - w * 0.17, shoulderY - h * 0.02)
        ..lineTo(cx + w * 0.17, shoulderY - h * 0.02)
        ..quadraticBezierTo(cx + w * 0.36, shoulderY - h * 0.04, cx + w * 0.50, shoulderY + h * 0.10)
        ..cubicTo(cx + w * 0.55, shoulderY + h * 0.02, cx + w * 0.56, top + h * 0.72, cx + w * 0.56, top + h * 1.3)
        ..close()
        ..addOval(Rect.fromLTWH(cx - headR * 0.96, top, headR * 1.92, headR * 2.22));
      if (person.hat) body.addRRect(_rr(Rect.fromLTWH(cx - headR * 1.10, top - headR * 0.16, headR * 2.20, headR * 0.82), headR * 0.7));
      bodies[ti].addPath(body, Offset.zero);
      used[ti] = true;
      if (person.arms <= 0) continue;
      final pump = 0.3 * nod + 0.7 * personal;
      for (var ai = 0; ai < person.arms; ai++) {
        final side = person.arms == 2 ? (ai == 0 ? -1.0 : 1.0) : (person.armPhase > 3.14 ? -1.0 : 1.0);
        final shoulder = Offset(cx + side * w * 0.43, shoulderY + h * 0.04);
        final reach = (0.16 + 0.22 * pump * push) * (0.75 + 0.25 * motion) + (person.arms == 2 ? 0.03 : 0);
        final handY = top - h * reach - (person.light ? h * 0.04 : 0);
        final wave = math.sin(swayPhase * 2 + person.armPhase + ai * 1.2) * w * 0.10 * person.armSway * motion;
        final hand = Offset(cx + side * (w * 0.68 + wave), handY);
        arms[ti]
          ..moveTo(shoulder.dx, shoulder.dy)
          ..quadraticBezierTo(cx + side * (w * 0.66 + wave * 0.4), top + headR * 0.48, hand.dx, hand.dy);
        usedArms[ti] = true;
        hands[ti].addOval(Rect.fromCircle(center: hand, radius: math.max(1.5, h * 0.050)));
        if (person.light && ai == 0) {
          final r = math.max(1.2, h * 0.040);
          halo.addOval(Rect.fromCircle(center: hand, radius: r * 2.6));
          bulb.addOval(Rect.fromCircle(center: hand, radius: r * 1.45));
          bulbCore.addOval(Rect.fromCircle(center: hand, radius: r));
          anyBulb = true;
        }
      }
    }
    flush(row);
  }

  void _drawConfetti(Canvas canvas, DJBoothPrepared p, double t, double motion, Rect screenRect, double W, double H) {
    final pal = p.pal;
    final cols = [pal.hot, pal.cyan, pal.warm];
    for (final bit in p.confetti) {
      final cycle = (bit.phase + t * bit.fall * (0.45 + 0.55 * motion)).remainder(1.0);
      final y = cycle * (H + 30) - 15;
      if (y <= screenRect.bottom + 6) continue;
      final x = (bit.x + math.sin(t * 0.6 + bit.phaseSpin) * bit.drift * 2.2).remainder(W);
      final px = x < 0 ? x + W : x;
      final angle = bit.phaseSpin + t * bit.spin * motion;
      final s = bit.size;
      // CGAffineTransform(rotationAngle:).translatedBy: the rotation also turns the offset.
      canvas.save();
      canvas.rotate(angle);
      canvas.translate(px, y);
      canvas.drawRect(Rect.fromLTWH(-s, -s * 0.42, s * 2, s * 0.84),
          Paint()
            ..blendMode = BlendMode.plus
            ..color = cols[bit.color % 3].alpha(0.48 + 0.30 * math.sin(angle * 1.3).abs()).color);
      canvas.restore();
    }
  }

  // MARK: - DJ and booth

  void _drawDJBody(Canvas canvas, DJBoothPrepared p, double cx, double headY, double hs, double deskTop, _DJ dj, double accentR, double accentL) {
    final pal = p.pal;
    final shoulderY = headY + hs * 2.0;
    final bw = hs * 3.3;
    canvas.save();
    canvas.translate(dj.bodySway, 0);
    canvas.translate(cx, deskTop);
    canvas.rotate(dj.bodyLean);
    canvas.translate(-cx, -deskTop);
    final torso = Path()
      ..moveTo(cx - bw * 0.56, deskTop + 40)
      ..cubicTo(cx - bw * 0.56, deskTop - hs * 0.8, cx - bw * 0.55 + dj.bodyLean * hs * 1.5, shoulderY + hs * 0.8, cx - bw * 0.49, shoulderY + hs * 0.34)
      ..quadraticBezierTo(cx - hs * 1.20, shoulderY - hs * 0.08 - dj.hit * hs * 0.10, cx - hs * 0.52, headY + hs * 1.16)
      ..lineTo(cx + hs * 0.52, headY + hs * 1.16)
      ..quadraticBezierTo(cx + hs * 1.20, shoulderY - hs * 0.08 - dj.hit * hs * 0.10, cx + bw * 0.49, shoulderY + hs * 0.34)
      ..cubicTo(cx + bw * 0.55 - dj.bodyLean * hs * 1.5, shoulderY + hs * 0.8, cx + bw * 0.56, deskTop - hs * 0.8, cx + bw * 0.56, deskTop + 40)
      ..close();
    canvas.drawPath(torso, Paint()..shader = _lin(Offset(cx, headY), Offset(cx, deskTop), [pal.jacketTop.color, pal.jacketBottom.color]));
    canvas.drawOval(Rect.fromLTWH(cx - hs * 1.15, shoulderY - hs * 0.25, hs * 2.3, hs * 1.5),
        Paint()..shader = macRadial(Offset(cx, shoulderY + hs * 0.35), 0, hs * 1.5, [pal.hot.alpha(0.10 + 0.10 * dj.hit * dj.groove).color, _clear]));
    final rim = Path()
      ..moveTo(cx - bw * 0.49, shoulderY + hs * 0.34)
      ..quadraticBezierTo(cx - hs * 1.22, shoulderY - hs * 0.10, cx - hs * 0.60, headY + hs * 1.22)
      ..moveTo(cx + bw * 0.49, shoulderY + hs * 0.34)
      ..quadraticBezierTo(cx + hs * 1.22, shoulderY - hs * 0.10, cx + hs * 0.60, headY + hs * 1.22);
    final rimBoost = math.min(1.0, 0.18 + 0.24 * dj.hit + 0.22 * dj.drop + 0.14 * math.max(accentR, accentL));
    canvas.drawPath(rim, macStroke(pal.cyan.alpha(rimBoost).color, math.max(1, hs * 0.09)));
    canvas.drawPath(rim, macStroke(pal.hot.alpha(0.10 + 0.16 * dj.hit * dj.groove).color, math.max(0.7, hs * 0.045)));

    canvas.save();
    final pivot = Offset(cx + dj.headSway, headY + hs * 0.72);
    canvas.translate(pivot.dx, pivot.dy);
    canvas.rotate(dj.headTilt);
    canvas.translate(-pivot.dx, -pivot.dy);
    canvas.translate(dj.headSway, 0);
    final neck = Path()
      ..moveTo(cx - hs * 0.44, headY + hs * 1.64)
      ..lineTo(cx - hs * 0.38, headY + hs * 0.72)
      ..moveTo(cx + hs * 0.44, headY + hs * 1.64)
      ..lineTo(cx + hs * 0.38, headY + hs * 0.72);
    canvas.drawPath(neck, macStroke(pal.jacketBottom.color, hs * 0.76, cap: StrokeCap.round));
    canvas.drawOval(Rect.fromLTWH(cx - hs * 0.88, headY - hs * 1.0, hs * 1.76, hs * 2.10),
        Paint()..shader = _lin(Offset(cx, headY - hs), Offset(cx, headY + hs), [pal.crowdNear.mix(pal.jacketTop, 0.25).color, pal.crowdNear.mix(pal.jacketTop, 0.52).color]));
    final visorY = headY - hs * 0.12 - dj.hit * hs * 0.05;
    canvas.drawRRect(_rr(Rect.fromLTWH(cx - hs * 0.58, visorY, hs * 1.16, hs * 0.36), hs * 0.16), Paint()..color = const RGBA(0.03, 0.035, 0.06, 0.92).color);
    canvas.drawRRect(_rr(Rect.fromLTWH(cx - hs * 0.46, visorY + hs * 0.07, hs * 0.46, hs * 0.10), hs * 0.05), Paint()..color = pal.hot.alpha(0.34 + 0.26 * dj.hit + 0.22 * dj.drop).color);
    canvas.drawRRect(_rr(Rect.fromLTWH(cx + hs * 0.08, visorY + hs * 0.07, hs * 0.32, hs * 0.10), hs * 0.05), Paint()..color = pal.cyan.alpha(0.28 + 0.24 * dj.hit + 0.18 * dj.drop).color);
    final band = Path()
      ..moveTo(cx - hs * 1.02, headY - hs * 0.08)
      ..cubicTo(cx - hs * 0.82, headY - hs * 1.62, cx + hs * 0.82, headY - hs * 1.62, cx + hs * 1.02, headY - hs * 0.08);
    canvas.drawPath(band, macStroke(pal.metalTop.color, math.max(2.2, hs * 0.18), cap: StrokeCap.round));
    canvas.drawPath(band, macStroke(pal.hot.alpha(math.min(1, 0.52 + 0.30 * dj.beat + 0.25 * dj.drop)).color, math.max(0.8, hs * 0.055), cap: StrokeCap.round));
    for (final side in const [-1.0, 1.0]) {
      final cup = Rect.fromLTWH(cx + side * hs * 0.92 - hs * 0.22, headY - hs * 0.30, hs * 0.44, hs * 0.86);
      final rr = _rr(cup, hs * 0.18);
      canvas.drawRRect(rr, Paint()..shader = _lin(cup.topLeft, cup.bottomRight, [pal.metalTop.color, pal.metalDark.color]));
      canvas.drawRRect(rr, macStroke(pal.cyan.alpha(math.min(1, 0.32 + 0.30 * dj.beat + 0.26 * dj.drop)).color, math.max(0.8, hs * 0.06)));
      canvas.drawCircle(cup.center, hs * (0.10 + 0.035 * dj.hit + 0.05 * dj.drop), Paint()..color = pal.hot.alpha(math.min(1, 0.65 + 0.30 * dj.beat)).color);
    }
    canvas.drawOval(Rect.fromLTWH(cx - hs * 1.7, headY - hs * 2.0, hs * 3.4, hs * 1.3),
        Paint()..shader = macRadial(Offset(cx, headY - hs * 1.2), 0, hs * 1.7, [pal.hot.alpha(0.12 + 0.10 * dj.drop + 0.06 * dj.hit).color, _clear]));
    canvas.restore();
    canvas.restore();
  }

  void _drawDesk(Canvas canvas, DJBoothPrepared p, double cx, double deskTop, double H, double W, double k, double t, double beat, double intensity) {
    final pal = p.pal;
    final deskW = math.min(W * 0.70, 1100 * k);
    final rect = Rect.fromLTWH(cx - deskW / 2, deskTop, deskW, H - deskTop + 30);
    final radius = math.max(6.0, 14 * k);
    canvas.drawRRect(_rr(rect.shift(Offset(0, -6 * k)), radius), Paint()..color = _black(0.38));
    canvas.drawRRect(_rr(rect, radius), Paint()..shader = _lin(Offset(cx, deskTop), Offset(cx, H), [pal.deskTop.color, pal.deskBottom.color, _black(0.96)]));
    canvas.drawRRect(_rr(Rect.fromLTWH(rect.left, deskTop - 3 * k, rect.width, 8 * k), 4 * k),
        Paint()..shader = _lin(Offset(cx, deskTop - 3 * k), Offset(cx, deskTop + 5 * k), [pal.metalTop.alpha(0.85).color, pal.metalDark.alpha(0.85).color]));
    final stripY = deskTop + 13 * k;
    const bars = 34;
    final stripW = math.min(deskW * 0.62, 640 * k);
    final barGap = stripW / bars;
    for (var i = 0; i < bars; i++) {
      final f = i / (bars - 1);
      final envWave = 0.5 + 0.5 * math.sin(t * 2.4 + f * 5.5) * math.sin(t * 0.9 + f * 1.8);
      final level = (0.20 + 0.80 * envWave) * (0.65 + 0.35 * beat) * intensity;
      final bh = math.max(1.5, (5 + 15 * level) * k);
      final col = i.isEven ? pal.hot : pal.cyan;
      canvas.drawRRect(_rr(Rect.fromLTWH(cx - stripW / 2 + i * barGap, stripY, math.max(1.4, barGap * 0.52), bh), 1.5 * k),
          Paint()..color = col.alpha((0.30 + 0.58 * level) * 0.9).color);
    }
    final font = MacFont.system(math.max(5, 8.5 * k), weight: FontWeight.w600, mono: true).tracking(2.0 * k);
    MacText.draw(canvas, 'LYRICSCREEN · LIVE MIX', font, pal.white.alpha(0.24).color, Offset(cx, deskTop + 42 * k));
  }

  static double _envSpin(double t, double side) => -t * 2 * math.pi * (100.0 / 3.0) / 60 * (side < 0 ? 1.0 : 0.86) + side * 0.6;

  void _drawDeck(Canvas canvas, double cx, double deskTop, double w, double h, double side, double t, double beat, double hit, double motion, DJBoothPrepared p, double H) {
    final pal = p.pal, k = math.max(p.unit, 0.78) * (H > 700 ? 1.10 : 1.0);
    final rect = Rect.fromLTWH(cx - w / 2, deskTop - h, w, h);
    final radius = math.max(4.0, 9 * k);
    canvas.drawRRect(_rr(rect.shift(Offset(0, 4 * k)), radius), Paint()..color = _black(0.45));
    canvas.drawRRect(_rr(rect, radius), Paint()..shader = _lin(rect.topLeft, rect.bottomRight, [pal.metalTop.mix(pal.metalDark, 0.55).color, pal.metalDark.color]));
    canvas.drawRRect(_rr(rect, radius), macStroke(_white(0.13), math.max(0.7, 1.0 * k)));
    final platterR = math.min(w * 0.29, h * 0.43);
    final center = Offset(rect.center.dx, rect.center.dy - h * 0.04);
    final accent = side < 0 ? pal.cyan : pal.hot;
    canvas.drawCircle(center, platterR * 1.08, Paint()..color = _black(0.72));
    canvas.drawCircle(center, platterR * 1.06, macStroke(accent.alpha(0.28 + 0.35 * beat).color, math.max(0.8, 1.5 * k)));
    final spin = _envSpin(t, side) * (0.25 + 0.75 * motion);
    canvas.drawCircle(center, platterR,
        Paint()..shader = macRadial(Offset(center.dx - platterR * 0.25, center.dy - platterR * 0.25), 0, platterR, [pal.metalTop.mix(pal.metalDark, 0.35).color, pal.metalDark.color, _black(0.92)]));
    for (final ring in const [0.80, 0.60, 0.40]) {
      canvas.drawCircle(center, platterR * ring, macStroke(_white(0.055), math.max(0.5, 0.8 * k)));
    }
    final marks = Path();
    for (var i = 0; i < 8; i++) {
      final ang = spin + i / 8 * 2 * math.pi;
      marks
        ..moveTo(center.dx + math.cos(ang) * platterR * 0.62, center.dy + math.sin(ang) * platterR * 0.62)
        ..lineTo(center.dx + math.cos(ang) * platterR * 0.88, center.dy + math.sin(ang) * platterR * 0.88);
    }
    canvas.drawPath(marks, macStroke(pal.white.alpha(0.22).color, math.max(0.7, 1.2 * k), cap: StrokeCap.round));
    canvas.drawCircle(center, platterR * 0.26, Paint()..color = accent.alpha(0.75).color);
    canvas.drawCircle(center, platterR * 0.10, Paint()..color = _black(0.9));
    final padW = w * 0.13;
    final padY = rect.bottom - h * 0.20;
    for (var i = 0; i < 4; i++) {
      final lit = ((i + (t * 2.0).floor()) % 2 == 0) && beat > 0.3;
      canvas.drawRRect(_rr(Rect.fromLTWH(rect.left + w * 0.15 + i * (padW * 1.28), padY, padW, math.max(3, h * 0.12)), padW * 0.24),
          Paint()..color = (i.isEven ? pal.hot : pal.cyan).alpha(lit ? 0.85 : 0.28).color);
    }
    canvas.drawCircle(Offset(rect.right - w * 0.12, rect.top + h * 0.15), math.max(1.2, 2.1 * k), Paint()..color = accent.alpha(0.55 + 0.40 * hit).color);
  }

  void _drawMixer(Canvas canvas, double cx, double deskTop, double w, double h, double t, double beat, double hit, double intensity, double motion, DJBoothPrepared p, double H) {
    final pal = p.pal, k = math.max(p.unit, 0.78) * (H > 700 ? 1.10 : 1.0);
    final rect = Rect.fromLTWH(cx - w / 2, deskTop - h, w, h);
    final radius = math.max(4.0, 8 * k);
    canvas.drawRRect(_rr(rect.shift(Offset(0, 4 * k)), radius), Paint()..color = _black(0.45));
    canvas.drawRRect(_rr(rect, radius), Paint()..shader = _lin(rect.topLeft, rect.bottomRight, [pal.metalTop.mix(pal.metalDark, 0.5).color, pal.metalDark.color]));
    canvas.drawRRect(_rr(rect, radius), macStroke(_white(0.14), math.max(0.7, 1.0 * k)));
    final dispW = w * 0.42, dispH = h * 0.27;
    final disp = Rect.fromLTWH(rect.center.dx - dispW / 2, rect.top + h * 0.13, dispW, dispH);
    canvas.drawRRect(_rr(disp, dispH * 0.22), Paint()..color = const RGBA(0.02, 0.07, 0.09, 1).color);
    canvas.drawRRect(_rr(disp, dispH * 0.22), macStroke(pal.cyan.alpha(0.38).color, math.max(0.5, 0.8 * k)));
    final wave = Path();
    const n = 12;
    for (var i = 0; i <= n; i++) {
      final f = i / n;
      final x = disp.left + dispW * (0.06 + 0.56 * f);
      final amp = dispH * (0.18 + 0.28 * math.sin(t * 5.0 + f * 9.0 + i * 0.3).abs() * (0.55 + 0.45 * beat));
      final y = disp.center.dy + math.sin(t * 8.0 + f * 14.0) * amp;
      if (i == 0) {
        wave.moveTo(x, y);
      } else {
        wave.lineTo(x, y);
      }
    }
    canvas.drawPath(wave, macStroke(pal.cyan.alpha(0.8 * intensity).color, math.max(0.7, 1.2 * k), cap: StrokeCap.round));
    MacText.draw(canvas, '124', MacFont.system(math.max(4.5, dispH * 0.42), weight: FontWeight.w700, mono: true), pal.white.alpha(0.9).color,
        Offset(disp.right - dispW * 0.18, disp.center.dy));
    final stripTop = rect.top + h * 0.48, stripH = h * 0.36;
    for (var c = 0; c < 2; c++) {
      final x = rect.left + w * (0.24 + 0.22 * c);
      canvas.drawRRect(_rr(Rect.fromLTWH(x - 1.2 * k, stripTop, 2.4 * k, stripH), 1.2 * k), Paint()..color = _black(0.55));
      final fader = 0.35 + 0.42 * (0.5 + 0.5 * math.sin(t * (0.9 + 0.35 * c) + c * 1.7)) * (0.55 + 0.45 * beat);
      final capY = stripTop + stripH * (1 - fader);
      final cap = Rect.fromLTWH(x - w * 0.055, capY - h * 0.045, w * 0.11, h * 0.09);
      canvas.drawRRect(_rr(cap, h * 0.025), Paint()..shader = _lin(cap.topLeft, cap.bottomRight, [pal.white.mix(pal.cyan, 0.2).color, pal.metalTop.color]));
      final vx = x + w * 0.085;
      for (var seg = 0; seg < 5; seg++) {
        final level = 0.25 + 0.75 * (0.5 + 0.5 * math.sin(t * 3.0 + seg * 0.7 + c * 1.3)) * (0.55 + 0.45 * hit);
        final on = seg / 5.0 < level;
        final col = seg >= 4 ? pal.hot : (seg >= 3 ? pal.warm : pal.cyan);
        canvas.drawRRect(_rr(Rect.fromLTWH(vx, stripTop + stripH - (seg + 1) * stripH / 5.0, w * 0.035, stripH / 5.0 - 2 * k), 1 * k),
            Paint()..color = col.alpha(on ? 0.80 : 0.13).color);
      }
    }
    final cfW = w * 0.50, cfH = math.max(2.5, 4 * k);
    final cfRect = Rect.fromLTWH(rect.center.dx - cfW / 2, rect.bottom - h * 0.15, cfW, cfH);
    canvas.drawRRect(_rr(cfRect, cfH / 2), Paint()..color = _black(0.55));
    final cfPos = 0.5 + 0.38 * math.sin(t * 0.75) * motion;
    canvas.drawRRect(_rr(Rect.fromLTWH(cfRect.left + (cfW - w * 0.06) * cfPos, cfRect.top - h * 0.045, w * 0.06, cfH + h * 0.09), cfH * 0.6),
        Paint()..color = pal.white.mix(pal.hot, 0.25).color);
    for (var i = 0; i < 3; i++) {
      final kc = Offset(rect.left + w * (0.18 + 0.12 * i), rect.top + h * 0.14);
      final kr = math.max(1.8, h * 0.075);
      canvas.drawCircle(kc, kr, Paint()..shader = macRadial(kc, 0, h * 0.075, [pal.metalTop.color, pal.metalDark.color]));
      canvas.drawCircle(kc, kr, macStroke(_white(0.16), math.max(0.5, 0.7 * k)));
    }
  }

  static Offset _torsoPoint(Offset pt, double cx, double deskTop, _DJ dj) {
    final dx = pt.dx - cx, dy = pt.dy - deskTop;
    final c = math.cos(dj.bodyLean), s = math.sin(dj.bodyLean);
    return Offset(cx + dj.bodySway + dx * c - dy * s, deskTop + dx * s + dy * c);
  }

  void _drawDJArms(Canvas canvas, DJBoothPrepared p, double cx, double headY, double hs, double deskTop, double leftDeckX, double rightDeckX, double deckW, double deckH,
      double deckOffset, double k, _DJ dj) {
    final pal = p.pal;
    final shoulderY = headY + hs * 2.05;
    final armW = math.max(4.0, hs * 0.68);
    final skin = pal.crowdNear.mix(pal.jacketTop, 0.28).color;
    final motion = dj.motion, groove = dj.groove, beatPhase = dj.beatPhase;
    final leftScratch = math.sin(beatPhase * 2.0) * (5.0 + 6.0 * groove) * k * motion;
    final leftBounce = math.sin(beatPhase * 2.0).abs() * (2.0 + 3.2 * groove) * k * motion;
    final leftRest = Offset(leftDeckX + leftScratch + deckW * 0.16, deskTop - deckH * 0.52 - leftBounce - dj.hit * 2.6 * k * motion);
    final rightTapX = math.sin(beatPhase + 0.8) * (3.5 + 4.2 * groove) * k * motion;
    final rightRest = Offset(rightDeckX - deckW * 0.16 + rightTapX, deskTop - deckH * 0.52 - dj.hit * (3.4 + 2.0 * groove) * k * motion - dj.beat * 2.4 * k * motion);
    final sL = _torsoPoint(Offset(cx - hs * 1.22, shoulderY - dj.hit * hs * 0.10), cx, deskTop, dj);
    final sR = _torsoPoint(Offset(cx + hs * 1.22, shoulderY - dj.hit * hs * 0.10), cx, deskTop, dj);
    final dropPump = math.sin(beatPhase * 2.0) * 0.16 * dj.drop;
    final dropRight = dj.dropLift * (dj.move % 2 == 0 ? 1.0 : 0.26);
    final dropLeft = dj.dropLift * (dj.move % 2 == 1 ? 0.96 : 0.22);
    final rightLift = math.max(dj.accentR * (dj.move == 1 ? 0.88 : 0.72), dropRight * (0.86 + dropPump + (dj.move == 3 ? 0.10 : 0)));
    final leftLift = math.max(dj.accentL * (dj.move == 2 ? 0.70 : 0.55), dropLeft * (0.82 + dropPump * 0.55));
    final moveOut = math.max(0, dj.move - 1).toDouble();
    final rRaise = Offset(sR.dx + hs * (0.16 + 0.10 * moveOut), sR.dy - hs * (2.75 + 0.30 * dj.hit + 0.20 * dj.accentR));
    final lRaise = Offset(sL.dx - hs * (0.16 + (dj.move == 2 ? 0.18 : 0.0)), sL.dy - hs * (2.55 + 0.28 * dj.hit + 0.18 * dj.accentL));
    final rightHand = Offset(_lerp(rightRest.dx, rRaise.dx, rightLift), _lerp(rightRest.dy, rRaise.dy, rightLift));
    final leftHand = Offset(_lerp(leftRest.dx, lRaise.dx, leftLift), _lerp(leftRest.dy, lRaise.dy, leftLift));

    void drawArm(double side, Offset shoulder, Offset hand, double lift, bool isRight) {
      final workElbow = Offset(shoulder.dx + side * deckOffset * 0.34, shoulder.dy + hs * (2.15 + 0.15 * dj.hit));
      final upElbow = Offset(shoulder.dx + side * hs * (0.92 + 0.18 * dj.drop), shoulder.dy + hs * (0.58 - 0.20 * math.max(dj.accentR, dj.accentL) - 0.10 * dj.drop));
      final elbow = Offset(_lerp(workElbow.dx, upElbow.dx, lift), _lerp(workElbow.dy, upElbow.dy, lift));
      final arm = Path()
        ..moveTo(shoulder.dx, shoulder.dy)
        ..lineTo(elbow.dx, elbow.dy)
        ..lineTo(hand.dx, hand.dy);
      canvas.drawPath(arm, macStroke(pal.jacketBottom.alpha(0.55).color, armW * 1.14, cap: StrokeCap.round, join: StrokeJoin.round));
      canvas.drawPath(arm, macStroke(skin, armW, cap: StrokeCap.round, join: StrokeJoin.round));
      final rim = Path()
        ..moveTo(shoulder.dx, shoulder.dy - armW * 0.22)
        ..lineTo(elbow.dx, elbow.dy - armW * 0.22)
        ..lineTo(hand.dx, hand.dy - armW * 0.22);
      final rimA = math.min(1.0, 0.14 + 0.24 * dj.hit + 0.26 * lift + 0.24 * dj.drop);
      canvas.drawPath(rim, macStroke((isRight ? pal.cyan : pal.hot).alpha(rimA).color, math.max(0.8, armW * 0.14), cap: StrokeCap.round));
      final handR = armW * (0.54 + 0.08 * lift);
      canvas.drawCircle(hand, handR, Paint()..color = pal.crowdNear.mix(pal.jacketTop, 0.35).color);
      if (lift > 0.35) {
        final fist = lift > 0.72 || dj.dropLift > 0.45;
        if (fist) {
          for (var i = -1; i <= 1; i++) {
            canvas.drawCircle(Offset(hand.dx + side * i * handR * 0.42, hand.dy - handR * 0.50), handR * 0.31, Paint()..color = pal.crowdNear.mix(pal.jacketTop, 0.42).color);
          }
        } else {
          canvas.drawLine(Offset(hand.dx + side * handR * 0.15, hand.dy - handR * 0.35), Offset(hand.dx + side * handR * 0.62, hand.dy - handR * 1.65),
              macStroke(pal.crowdNear.mix(pal.jacketTop, 0.40).color, handR * 0.52, cap: StrokeCap.round));
        }
        final fx = hand.dx + side * handR * 0.45, fy = hand.dy - handR * 1.05;
        canvas.drawCircle(hand, handR * (2.6 + 1.4 * dj.hit),
            Paint()..shader = macRadial(hand, 0, handR * (3.2 + 1.4 * dj.hit), [(isRight ? pal.hot : pal.cyan).alpha(0.20 * lift * (0.55 + 0.35 * dj.hit)).color, _clear]));
        canvas.drawCircle(Offset(fx, fy), math.max(0.8, handR * 0.28), Paint()..color = pal.white.alpha(0.65 * lift * (0.55 + 0.45 * dj.hit)).color);
      }
      if (lift < 0.45) {
        final press = (1 - lift) * (dj.hit * 0.7 + 0.3 * groove);
        canvas.drawCircle(hand, handR * (1.10 + 0.42 * dj.hit), macStroke((isRight ? pal.cyan : pal.hot).alpha(0.20 + 0.36 * press).color, math.max(0.7, k * 0.9)));
        if (dj.hit > 0.55) {
          final ticks = Path();
          final tickR = handR * (1.8 + 0.8 * dj.hit);
          for (final a in const [0.0, math.pi * 0.5, math.pi, math.pi * 1.5]) {
            ticks
              ..moveTo(hand.dx + math.cos(a) * handR * 1.25, hand.dy + math.sin(a) * handR * 1.25)
              ..lineTo(hand.dx + math.cos(a) * tickR, hand.dy + math.sin(a) * tickR);
          }
          canvas.drawPath(ticks, macStroke(pal.white.alpha(0.38 * dj.hit).color, math.max(0.6, k * 0.75), cap: StrokeCap.round));
        }
      }
    }

    drawArm(-1, sL, leftHand, leftLift, false);
    drawArm(1, sR, rightHand, rightLift, true);
  }

  // MARK: - Lyric screen

  void _drawScreen(Canvas canvas, DJBoothPrepared p, double t, MacEnv env, Rect screenRect, double beat, double beatPhase, double motion, double intensity, double W) {
    final pal = p.pal, u = p.unit, layout = p.layout;
    final corner = math.max(9.0, math.min(22.0, screenRect.height * 0.075));
    final surface = _rr(screenRect, corner);
    canvas.drawRRect(_rr(Rect.fromLTRB(screenRect.left - 16 * u, screenRect.top - 10 * u, screenRect.right + 16 * u, screenRect.bottom + 10 * u), corner + 14 * u),
        Paint()..color = pal.hot.alpha(0.035 * intensity).color);
    canvas.drawRRect(_rr(Rect.fromLTRB(screenRect.left - 7 * u, screenRect.top - 4 * u, screenRect.right + 7 * u, screenRect.bottom + 4 * u), corner + 6 * u),
        Paint()..color = pal.hot.alpha(0.085 * intensity).color);
    canvas.drawRRect(_rr(screenRect.shift(Offset(0, 7 * u)), corner), Paint()..color = _black(0.42));
    canvas.drawRRect(surface, Paint()..shader = _lin(Offset(0, screenRect.top), Offset(0, screenRect.bottom), [pal.bezelTop.color, pal.bezelBottom.color]));
    canvas.drawRRect(_rr(screenRect.deflate(0.6), corner),
        macStroke(_clear, math.max(0.8, 1.1 * u))..shader = _lin(Offset(0, screenRect.top), Offset(0, screenRect.bottom), [pal.white.alpha(0.30).color, pal.white.alpha(0.05).color, _clear], const [0, 0.4, 1]));
    for (final (sx, sy, col) in [(screenRect.left + 9 * u, screenRect.top + 7 * u, pal.cyan), (screenRect.right - 9 * u, screenRect.top + 7 * u, pal.hot)]) {
      canvas.drawCircle(Offset(sx, sy), math.max(1.0, 1.6 * u), Paint()..color = col.alpha(0.50 + 0.35 * beat).color);
    }
    final bezel = math.max(3.0, 5.0 * math.max(u, 0.72));
    final inner = _screenInner(screenRect, u);
    final innerCorner = math.max(5.0, corner - bezel * 0.8);
    final innerRR = _rr(inner, innerCorner);
    canvas.drawRRect(innerRR, Paint()..shader = _lin(Offset(0, inner.top), Offset(0, inner.bottom), [pal.screenTop.color, pal.screenBottom.color]));
    final uu = math.max(u, 0.70);
    final padH = math.max(8.0, 14 * uu);
    final headerH = math.max(12.0, 18 * uu);
    final lyricRect = Rect.fromLTWH(inner.left + padH + 4 * u, inner.top + headerH + 2 * u, inner.width - 2 * (padH + 4 * u), inner.height - headerH - padH - 2 * u);
    final lyricCy = lyricRect.center.dy;

    canvas.save();
    canvas.clipRRect(innerRR);
    canvas.drawRect(Rect.fromLTWH(inner.left, inner.top, inner.width, inner.height * 0.42),
        Paint()..shader = _lin(Offset(0, inner.top), Offset(0, inner.top + inner.height * 0.42), [pal.cyan.alpha(0.06).color, _clear]));
    final scan = Path();
    for (var sy = inner.top + 3; sy < inner.bottom; sy += math.max(2.5, 4.0 * math.max(u, 0.65))) {
      scan
        ..moveTo(inner.left, sy)
        ..lineTo(inner.right, sy);
    }
    canvas.drawPath(scan, macStroke(_black(0.16), math.max(0.6, 0.8 * u)));
    canvas.drawRRect(innerRR, macStroke(_black(0.80), math.max(1.2, 2 * u)));
    final headerMid = inner.top + headerH * 0.55;
    final u7 = math.max(u, 0.7);
    final dotR = math.max(1.8, 2.8 * u7);
    final liveDot = Offset(inner.left + padH + dotR, headerMid);
    canvas.drawCircle(liveDot, dotR * (2.3 + 0.5 * beat), Paint()..color = pal.hot.alpha(0.14 + 0.12 * beat).color);
    canvas.drawCircle(liveDot, dotR, Paint()..color = pal.hot.alpha(0.75 + 0.25 * beat).color);
    MacText.draw(canvas, 'LIVE', MacFont.system(math.max(7, 10.5 * u7), weight: FontWeight.w800, mono: true).tracking(1.2 * u7), pal.white.alpha(0.88).color,
        Offset(liveDot.dx + dotR + 6 * u7, headerMid), anchor: MacAnchor.leading);
    MacText.draw(canvas, 'DJ BOOTH · LYRIC SCREEN', MacFont.system(math.max(6, 9.5 * u7), weight: FontWeight.w600, mono: true).tracking(1.6 * u7), pal.white.alpha(0.44).color,
        Offset(inner.center.dx + 8 * u, headerMid));
    final beatDotsX = inner.right - padH - 34 * u7;
    final phase = (t * bpm / 60.0).remainder(4);
    for (var i = 0; i < 4; i++) {
      final on = phase.floor() == i;
      final c = on ? pal.hot : pal.metalTop;
      final r = math.max(1.4, 2.0 * u7) * (on ? 1.0 + 0.25 * beat : 1.0);
      canvas.drawCircle(Offset(beatDotsX + i * 8 * u7, headerMid), r, Paint()..color = c.alpha(on ? 0.95 : 0.38).color);
    }
    MacText.draw(canvas, '${bpm.toInt()} BPM', MacFont.system(math.max(6, 9.5 * u7), weight: FontWeight.w600, mono: true), pal.white.alpha(0.58).color,
        Offset(inner.right - padH, headerMid + 14 * u7), anchor: MacAnchor.trailing);
    canvas.drawLine(Offset(inner.left + padH, inner.top + headerH), Offset(inner.right - padH, inner.top + headerH), macStroke(pal.white.alpha(0.11).color, math.max(0.5, 0.8 * u)));

    canvas.save();
    canvas.clipRRect(_rr(lyricRect, math.max(2, 4 * u)));
    final lines = layout.lines;
    var drewLine = false;
    if (lines.isNotEmpty) {
      final cur = layout.line(t, lead: 0.28);
      final isLast = cur == lines.length - 1;
      if (cur >= 0 && t <= lines[cur].end + 0.46) {
        final line = lines[cur];
        final enter = smoothstep(line.start - 0.28, line.start - 0.02, t);
        final exit = isLast ? smoothstep(line.end - 0.08, line.end + 0.42, t) : 0.0;
        final alpha = enter * (1 - exit);
        if (alpha > 0.006) {
          drewLine = true;
          final y = lyricCy + (1 - Ease.outCubic(enter)) * layout.lineHeight * 0.80 - exit * layout.lineHeight * 0.62;
          _drawLyricLine(canvas, line, p, t, env, y, alpha, layout.fontSize, W);
        }
        if (cur > 0) {
          final prev = lines[cur - 1];
          final leaveStart = math.min(line.start - 0.25, prev.end - 0.03);
          final leave = smoothstep(leaveStart, leaveStart + 0.34, t);
          if (leave < 0.995) {
            drewLine = true;
            _drawLyricLine(canvas, prev, p, t, env, lyricCy - Ease.inOutCubic(leave) * layout.lineHeight * 0.92, 1 - leave, layout.fontSize, W);
          }
        }
        if (cur + 1 < lines.length) {
          final next = lines[cur + 1];
          final nextText = next.words.map((w) => w.text).join(' ');
          final tickerH = math.max(18.0, layout.fontSize * 0.62);
          final tickerRect = Rect.fromLTWH(lyricRect.left, lyricRect.bottom - tickerH, lyricRect.width, tickerH);
          canvas.save();
          canvas.clipRRect(_rr(tickerRect, math.max(2, 3 * u)));
          final tickerSize = math.max(8.0, layout.fontSize * 0.42);
          final tickerFont = MacFont.system(tickerSize, weight: FontWeight.w600, rounded: true);
          final tw = MacText.measure(nextText, tickerFont).width;
          final gap = lyricRect.width * 0.30;
          final span = math.max(tw + gap, 1.0);
          final speed = 26.0 * u7;
          final offset = (t * speed).remainder(span);
          final baseX = lyricRect.right - offset;
          for (var kk = 0; kk < 2; kk++) {
            final x = baseX + kk * span;
            if (x > lyricRect.left - tw && x < lyricRect.right) {
              MacText.draw(canvas, nextText, tickerFont, env.colors.secondary.alpha(0.42).color, Offset(x, tickerRect.center.dy), anchor: MacAnchor.leading);
            }
          }
          canvas.drawLine(Offset(lyricRect.left, tickerRect.top), Offset(lyricRect.right, tickerRect.top), macStroke(pal.white.alpha(0.08).color, math.max(0.5, 0.7 * u)));
          MacText.draw(canvas, 'NEXT', MacFont.system(math.max(6, 8.5 * u7), weight: FontWeight.w700, mono: true).tracking(1.2), pal.cyan.alpha(0.55).color,
              Offset(lyricRect.left + 2 * u, tickerRect.top - 7 * u7), anchor: MacAnchor.leading);
          canvas.restore();
        }
      }
    }
    if (!drewLine) _drawIdleScreen(canvas, p, t, beat, lyricRect, motion);
    canvas.restore();
    final led = p.ledPlate;
    if (led != null) {
      canvas.drawImageRect(led, Rect.fromLTWH(0, 0, led.width.toDouble(), led.height.toDouble()), inner, Paint()..filterQuality = FilterQuality.low);
    }
    canvas.drawRRect(innerRR, macStroke(pal.white.alpha(0.10).color, math.max(0.6, 0.9 * u)));
    canvas.restore();
  }

  void _drawLyricLine(Canvas canvas, ELine line, DJBoothPrepared p, double t, MacEnv env, double cy, double alpha, double fontSize, double W) {
    final layout = p.layout, pal = p.pal;
    final cx = W * 0.5;
    final eAlpha = math.max(0.0, alpha);
    final feather = math.max(4.0, fontSize * 0.20);
    for (final w in line.words) {
      final origin = layout.origin(line, w, cx, cy);
      final progress = w.progress(t);
      final age = t - w.start;
      final current = t >= w.start - 0.02 && t < w.end + 0.12;
      final lit = (current ? env.colors.highlight.mix(pal.white, 0.28) : env.colors.text).alpha(eAlpha);
      final unlit = env.colors.secondary.alpha(0.48 * eAlpha);
      final glowAmount = age >= 0 && progress > 0 ? math.exp(-age / 0.34) : 0.0;
      if (glowAmount > 0.035) {
        final g = env.colors.highlight.mix(pal.white, 0.15);
        final a = (current ? 0.30 : 0.18) * glowAmount * eAlpha;
        final c = Offset(origin.dx + w.width / 2, origin.dy);
        final rx = w.width * 0.5 + fontSize * 0.55, ry = fontSize * 0.75;
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.scale(rx, ry);
        canvas.drawCircle(Offset.zero, 1,
            Paint()
              ..blendMode = BlendMode.plus
              ..shader = ui.Gradient.radial(Offset.zero, 1, [g.alpha(a).color, g.alpha(a * 0.4).color, g.alpha(0).color], const [0, 0.5, 1]));
        canvas.restore();
      }
      if (progress <= 0) {
        layout.drawWord(canvas, w.text, origin, unlit.color);
      } else if (progress >= 1) {
        layout.drawWord(canvas, w.text, origin, lit.color);
      } else {
        final edge = origin.dx - feather + (w.width + feather * 2) * progress;
        final box = Rect.fromLTWH(origin.dx - fontSize, origin.dy - fontSize, w.width + fontSize * 2, fontSize * 2);
        canvas.saveLayer(box, Paint());
        layout.drawWord(canvas, w.text, origin, const Color(0xFFFFFFFF));
        canvas.drawRect(
            box,
            Paint()
              ..blendMode = BlendMode.srcIn
              ..shader = ui.Gradient.linear(Offset(edge - feather, 0), Offset(edge + feather, 0), [lit.color, unlit.color]));
        canvas.restore();
      }
    }
  }

  void _drawIdleScreen(Canvas canvas, DJBoothPrepared p, double t, double beat, Rect rect, double motion) {
    final pal = p.pal, u6 = math.max(p.unit, 0.6);
    final cx = rect.center.dx, cy = rect.center.dy;
    MacText.draw(canvas, 'DJ BOOTH', MacFont.system(math.max(14, 34 * u6), weight: FontWeight.w900, rounded: true).tracking(3 * u6), pal.white.alpha(0.86).color, Offset(cx, cy - 16 * u6));
    MacText.draw(canvas, 'LIVE FROM THE DECKS', MacFont.system(math.max(6, 10 * u6), weight: FontWeight.w600, mono: true).tracking(2.4 * u6), pal.cyan.alpha(0.62).color, Offset(cx, cy + 14 * u6));
    const bars = 21;
    final barW = math.max(2.0, 4 * u6), gap = barW * 1.3;
    final totalW = bars * gap;
    final baseY = cy + 48 * u6;
    for (var i = 0; i < bars; i++) {
      final f = i / (bars - 1);
      final envWave = 0.5 + 0.5 * math.sin(t * 3.1 + f * 9.0) * math.sin(t * 1.2 + f * 2.5);
      final level = envWave * (0.65 + 0.35 * beat) * (0.55 + 0.45 * motion);
      final bh = math.max(1.5, (4 + 20 * level) * u6);
      final col = i % 3 == 0 ? pal.cyan : (i % 3 == 1 ? pal.hot : pal.violet);
      canvas.drawRRect(_rr(Rect.fromLTWH(cx - totalW / 2 + i * gap, baseY - bh, barW, bh), barW * 0.4), Paint()..color = col.alpha(0.42 + 0.46 * level).color);
    }
  }
}
